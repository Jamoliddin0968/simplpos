"""O'rta darajadagi tuzatishlar: boshqa kassadan qaytarish/to'lov, quote va sotuv orasida narx o'zgarishi,
bekor qilingan chek qarzi, fiskal navbat, N+1 so'rovlar va kichik validatsiyalar."""

from decimal import Decimal

import pytest
from django.db import connection
from django.test.utils import CaptureQueriesContext
from rest_framework.exceptions import APIException
from rest_framework.test import APIClient

from apps.cashbox.models import CashRegister, PaymentMethod
from apps.cashbox.services import _cash_method_id, change_cashier, expected_by_method, open_shift
from apps.catalog.models import PriceType, ProductPrice
from apps.customers.models import CustomerPayment
from apps.sales.models import FiscalReceipt, Sale
from apps.sales.services import cancel_sale, create_return

from .conftest import make_product, stock_in
from .test_flows import pkg, sell

pytestmark = pytest.mark.django_db
D = Decimal


def client_for(user):
    c = APIClient()
    c.force_authenticate(user)
    return c


@pytest.fixture
def other_shift(manager):
    """Boshqa kassa, uning smenasida menejer ishlayapti."""
    return open_shift(CashRegister.objects.create(name="2-kassa"), manager, D("50000"))


# 1. Boshqa kassadan qaytarish va mijoz to'lovi


def test_return_on_other_registers_shift_is_rejected(shop, cashier, manager, cash, other_shift):
    sale = sell(shop, cashier, shop["milk"], 2, [{"payment_method_id": cash.id, "amount": 20000}])
    item = sale.items.get()
    with pytest.raises(APIException, match="boshqa kassir"):
        create_return(sale, user=cashier, shift=other_shift, items=[{"sale_item_id": item.id, "quantity": 1}],
                      refund_method_id=cash.id, reason="test")

    # API orqali: menejer kassir smenasidagi kassadan pul qaytara olmaydi
    r = client_for(manager).post(f"/api/v1/sales/{sale.id}/return/", {
        "shift_id": shop["shift"].id, "items": [{"sale_item_id": item.id, "quantity": "1"}],
        "refund_method_id": cash.id, "reason": "test",
    }, format="json")
    assert r.status_code == 400
    assert "boshqa kassir" in r.json()["detail"]
    assert expected_by_method(shop["shift"])[cash.id] == D("120000")  # 100 000 + 20 000, qaytarish yo'q

    # O'z smenasida — ruxsat
    r = client_for(manager).post(f"/api/v1/sales/{sale.id}/return/", {
        "shift_id": other_shift.id, "items": [{"sale_item_id": item.id, "quantity": "1"}],
        "refund_method_id": cash.id, "reason": "test",
    }, format="json")
    assert r.status_code == 201
    assert expected_by_method(other_shift)[cash.id] == D("40000")


def test_customer_payment_shift_must_belong_to_active_cashier(shop, admin, cashier, cash, other_shift):
    customer = shop["customer"]
    c = client_for(cashier)
    r = c.post(f"/api/v1/customers/{customer.id}/pay/",
               {"payment_method": cash.id, "amount": "1000", "shift": other_shift.id}, format="json")
    assert r.status_code == 400
    assert "boshqa kassir" in r.json()["detail"]
    assert not CustomerPayment.objects.exists()

    # O'z smenasi — ruxsat
    r = c.post(f"/api/v1/customers/{customer.id}/pay/",
               {"payment_method": cash.id, "amount": "1000", "shift": shop["shift"].id}, format="json")
    assert r.status_code == 201
    # Back-office: smenasiz to'lov avvalgidek ishlaydi
    r = client_for(admin).post(f"/api/v1/customers/{customer.id}/pay/",
                               {"payment_method": cash.id, "amount": "500", "shift": None, "note": ""}, format="json")
    assert r.status_code == 201
    assert r.json()["shift"] is None


# 2. Quote va sotuv orasida narx o'zgarishi


def _sale_body(shop, product, qty, payments, **extra):
    return {"shift_id": shop["shift"].id, "items": [{"package_id": pkg(product).id, "quantity": str(qty)}],
            "payments": payments, **extra}


def test_expected_total_mismatch_is_rejected(shop, cashier, cash):
    c = client_for(cashier)
    cola = shop["cola"]
    quote = c.post("/api/v1/sales/quote/", {"items": [{"package_id": pkg(cola).id, "quantity": "2"}]}, format="json").json()
    assert D(str(quote["total"])) == D("24000")
    ProductPrice.objects.filter(package=pkg(cola), price_type=PriceType.default()).update(price=D("13000"))

    customer = shop["customer"]
    r = c.post("/api/v1/sales/", _sale_body(shop, cola, 2, [{"payment_method_id": cash.id, "amount": "24000"}],
                                            customer_id=customer.id, expected_total=str(quote["total"])), format="json")
    assert r.status_code == 400
    assert "Chek summasi o'zgardi" in r.json()["detail"]
    assert not Sale.objects.exists()
    customer.refresh_from_db()
    assert customer.debt_balance == 0

    r = c.post("/api/v1/sales/", _sale_body(shop, cola, 2, [{"payment_method_id": cash.id, "amount": "26000"}],
                                            expected_total="26000"), format="json")
    assert r.status_code == 201
    # Maydonsiz so'rovlar avvalgidek qabul qilinadi
    r = c.post("/api/v1/sales/", _sale_body(shop, cola, 1, [{"payment_method_id": cash.id, "amount": "13000"}]), format="json")
    assert r.status_code == 201


def test_expected_total_is_not_part_of_idempotency_fingerprint(shop, cashier, cash):
    c = client_for(cashier)
    body = _sale_body(shop, shop["cola"], 1, [{"payment_method_id": cash.id, "amount": "12000"}],
                      idempotency_key="1b4e28ba-2fa1-41d2-883f-0016d3cca427")
    first = c.post("/api/v1/sales/", {**body, "expected_total": "12000"}, format="json")
    assert first.status_code == 201
    # Qayta yuborishda quote yangilangan (boshqa summa) bo'lsa ham — o'sha chek qaytadi
    again = c.post("/api/v1/sales/", {**body, "expected_total": "13000"}, format="json")
    assert again.status_code == 200
    assert again.json()["id"] == first.json()["id"]
    assert Sale.objects.count() == 1


# 3. Bekor qilingan chek qarz sifatida ko'rinmasligi


def test_cancelled_sale_is_not_a_debt(shop, admin, cashier):
    customer = shop["customer"]
    cancelled = sell(shop, cashier, shop["cola"], 1, [], customer_id=customer.id)
    cancel_sale(cancelled, user=admin, reason="xato")
    partial = sell(shop, cashier, shop["cola"], 3, [], customer_id=customer.id)
    create_return(partial, user=cashier, shift=shop["shift"], items=[{"sale_item_id": partial.items.get().id, "quantity": 1}],
                  reason="qaytdi")
    partial.refresh_from_db()
    assert partial.status == Sale.Status.PARTIALLY_RETURNED
    assert partial.debt_remaining == D("24000")

    c = client_for(admin)
    ids = [s["id"] for s in c.get("/api/v1/sales/", {"has_debt": "true"}).json()["results"]]
    assert ids == [partial.id]
    debts = c.get(f"/api/v1/customers/{customer.id}/debts/").json()
    assert [(s["id"], s["debt_remaining"]) for s in debts] == [(partial.id, "24000.00")]
    detail = c.get(f"/api/v1/sales/{cancelled.id}/").json()
    assert detail["status"] == "cancelled"
    assert detail["debt_remaining"] == "0.00"


# 4. Fiskal navbat


def test_cancel_marks_pending_fiscal_receipt_cancelled(shop, admin, cashier, cash):
    sale = sell(shop, cashier, shop["milk"], 1, [{"payment_method_id": cash.id, "amount": 10000}])
    receipt = sale.fiscal_receipts.get()
    assert receipt.status == FiscalReceipt.Status.PENDING
    cancel_sale(sale, user=admin, reason="xato")
    receipt.refresh_from_db()
    assert receipt.status == FiscalReceipt.Status.CANCELLED
    assert not sale.fiscal_receipts.filter(type=FiscalReceipt.Type.REFUND).exists()


def test_cancel_after_fiscal_send_creates_refund(shop, admin, cashier, cash):
    sale = sell(shop, cashier, shop["milk"], 1, [{"payment_method_id": cash.id, "amount": 10000}])
    sale.fiscal_receipts.update(status=FiscalReceipt.Status.SENT)
    cancel_sale(sale, user=admin, reason="xato")
    assert sale.fiscal_receipts.get(type=FiscalReceipt.Type.SALE).status == FiscalReceipt.Status.SENT
    refund = sale.fiscal_receipts.get(type=FiscalReceipt.Type.REFUND)
    assert refund.status == FiscalReceipt.Status.PENDING


# 5. N+1 so'rovlar


def _count(fn):
    with CaptureQueriesContext(connection) as ctx:
        fn()
    return len(ctx.captured_queries)


@pytest.fixture
def many_products(admin, shop):
    products = []
    for i in range(6):
        p = make_product(f"Tovar {i}", 1000 + i, barcode=f"9900{i}")
        stock_in(admin, p, [(10, 500, None)])
        products.append(p)
    return products


def test_quote_query_count_does_not_grow_with_lines(cashier, many_products):
    c = client_for(cashier)
    package_ids = [pkg(p).id for p in many_products]  # o'lchovdan tashqarida

    def quote(n, by_barcode=False):
        items = [
            {"barcode": f"9900{i}", "quantity": "1"} if by_barcode and i % 2 else {"package_id": package_ids[i], "quantity": "2"}
            for i in range(n)
        ]
        r = c.post("/api/v1/sales/quote/", {"items": items}, format="json")
        assert r.status_code == 200, r.content
        assert len(r.json()["lines"]) == n
        assert r.json()["lines"][0]["stock_quantity"] is not None

    quote(1)  # foydalanuvchi ruxsatlari va h.k. keshlanadi
    assert _count(lambda: quote(2)) == _count(lambda: quote(6))
    assert _count(lambda: quote(2, by_barcode=True)) == _count(lambda: quote(6, by_barcode=True))


def test_quote_prices_match_catalog_rules(shop, cashier):
    """Narxlar bitta so'rovda olinsa ham resolve_price qoidasi saqlanadi (pog'ona, narx turi)."""
    from apps.catalog.services import resolve_price

    cola = shop["cola"]
    base = pkg(cola)
    ProductPrice.objects.create(package=base, price_type=PriceType.default(), min_quantity=D("10"), price=D("11000"))
    c = client_for(cashier)
    for qty, expected in (("1", "12000"), ("9", "12000"), ("10", "11000"), ("12", "11000")):
        line = c.post("/api/v1/sales/quote/", {"items": [{"package_id": base.id, "quantity": qty}]},
                      format="json").json()["lines"][0]
        assert D(line["unit_price"]) == D(expected) == resolve_price(base, PriceType.default(), D(qty))
    optom = PriceType.objects.get(is_default=False)
    shop["customer"].price_type = optom
    shop["customer"].save()
    ProductPrice.objects.create(package=base, price_type=optom, min_quantity=D("5"), price=D("10500"))
    for qty, expected in (("2", "12000"), ("5", "10500"), ("10", "10500")):
        line = c.post("/api/v1/sales/quote/", {"items": [{"package_id": base.id, "quantity": qty}],
                                               "customer_id": shop["customer"].id}, format="json").json()["lines"][0]
        assert D(line["unit_price"]) == D(expected) == resolve_price(base, optom, D(qty))


def test_sale_detail_endpoints_query_count_constant(shop, manager, cashier, cash, many_products):
    from apps.sales.api import SaleDetailSerializer, SaleViewSet

    c = client_for(cashier)

    package_ids = [pkg(p).id for p in many_products]

    def create(n):
        items = [{"package_id": package_ids[i], "quantity": "1"} for i in range(n)]
        total = sum((D(1000 + i) for i in range(n)), D(0))
        r = c.post("/api/v1/sales/", {"shift_id": shop["shift"].id, "items": items,
                                      "payments": [{"payment_method_id": cash.id, "amount": str(total)}]}, format="json")
        assert r.status_code == 201, r.content
        assert len(r.json()["items"]) == n
        return r.json()

    small, big = create(2), create(6)
    m = client_for(manager)

    def find(s):
        r = m.get("/api/v1/sales/find/", {"number": s["number"]})
        assert r.status_code == 200 and len(r.json()["items"]) in (2, 6)

    find(small)
    assert _count(lambda: find(small)) == _count(lambda: find(big))

    # create/cancel javobi xuddi shu yuklash yo'li bilan seriyalanadi (xizmat qismi qatorlarga bog'liq — kutilgan)
    def detail(s):
        SaleDetailSerializer(SaleViewSet._with_details(Sale.objects.all()).get(pk=s["id"])).data

    assert _count(lambda: detail(small)) == _count(lambda: detail(big))
    r = m.post(f"/api/v1/sales/{big['id']}/cancel/", {"reason": "test"}, format="json")
    assert r.status_code == 200
    assert r.json()["status"] == "cancelled" and len(r.json()["items"]) == 6


def test_shift_and_register_lists_query_count_constant(admin, cashier, register):
    c = client_for(admin)
    open_shift(register, cashier, D("0"))
    c.get("/api/v1/shifts/")
    c.get("/api/v1/cash-registers/")
    one_shift = _count(lambda: c.get("/api/v1/shifts/"))
    one_reg = _count(lambda: c.get("/api/v1/cash-registers/"))
    for i in range(3):
        open_shift(CashRegister.objects.create(name=f"K-{i}"), cashier, D("0"))
    data = c.get("/api/v1/shifts/").json()
    rows = data["results"] if isinstance(data, dict) else data
    assert all(r["active_cashier"]["id"] == cashier.id for r in rows)
    regs = c.get("/api/v1/cash-registers/").json()
    assert all(r["open_shift"] for r in regs)
    assert _count(lambda: c.get("/api/v1/shifts/")) == one_shift
    assert _count(lambda: c.get("/api/v1/cash-registers/")) == one_reg


# 6. Kichik validatsiyalar


def test_close_shift_and_handover_reject_negative_amounts(shop, admin, cashier, manager, cash):
    c = client_for(admin)
    shift = shop["shift"]
    r = c.post(f"/api/v1/shifts/{shift.id}/close/", {"actual": {str(cash.id): "-1"}}, format="json")
    assert r.status_code == 400
    r = c.post(f"/api/v1/shifts/{shift.id}/change_cashier/", {"cashier": manager.id, "handover_cash": "-5"}, format="json")
    assert r.status_code == 400
    r = c.post(f"/api/v1/shifts/{shift.id}/change_cashier/", {"cashier": manager.id, "handover_cash": "0"}, format="json")
    assert r.status_code == 200


def test_cash_method_prefers_active(shop, cash):
    shift = shop["shift"]
    assert _cash_method_id() == cash.id
    new_cash = PaymentMethod.objects.create(name="Naqd (yangi)", type=PaymentMethod.Type.CASH)
    PaymentMethod.objects.filter(pk=cash.pk).update(is_active=False)
    assert _cash_method_id() == new_cash.id
    assert expected_by_method(shift)[new_cash.id] == D("100000")
    # Faol naqd usul bo'lmasa — baribir naqd usullardan biri (ochilish naqdi yo'qolmasin)
    PaymentMethod.objects.filter(type=PaymentMethod.Type.CASH).update(is_active=False)
    assert _cash_method_id() == cash.id


def test_change_cashier_then_old_cashier_cannot_refund(shop, cashier, manager, cash):
    sale = sell(shop, cashier, shop["milk"], 1, [{"payment_method_id": cash.id, "amount": 10000}])
    change_cashier(shop["shift"], manager)
    with pytest.raises(APIException, match="boshqa kassir"):
        create_return(sale, user=cashier, shift=shop["shift"], items=[{"sale_item_id": sale.items.get().id, "quantity": 1}],
                      refund_method_id=cash.id, reason="test")
