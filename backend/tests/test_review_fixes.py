"""Backend ko'rib chiqishida topilgan yuqori xavfli muammolar uchun regressiya testlari."""

from datetime import date, timedelta
from decimal import Decimal
from types import SimpleNamespace

import pytest
from django.core.cache import cache
from rest_framework.exceptions import APIException
from rest_framework.test import APIClient

from apps.catalog.models import Category
from apps.customers.models import DebtAllocation
from apps.customers.services import adjust_balance, cancel_payment, receive_payment
from apps.promotions.services import _category_chain
from apps.suppliers.models import Supplier, SupplierReturn, SupplierReturnItem
from apps.suppliers.services import complete_supplier_return
from apps.users.permissions import HasRolePermission

from .conftest import make_product, stock_in
from .test_flows import sell

pytestmark = pytest.mark.django_db
D = Decimal


def client_for(user):
    c = APIClient()
    c.force_authenticate(user)
    return c


@pytest.fixture(autouse=True)
def clear_cache():
    cache.clear()  # PIN hisoblagichi testlar orasida to'planmasin
    yield
    cache.clear()


# ---------------- Tasdiqlash PIN'ini tanlab topish ----------------


def test_approver_pin_locks_after_repeated_failures(shop, cashier, manager):
    c = client_for(cashier)
    body = {
        "items": [{"package_id": shop["cola"].base_package.id, "quantity": "10", "discount_amount": "12000"}],
        "approver_username": "menejer",
    }
    for _ in range(5):
        r = c.post("/api/v1/sales/quote/", {**body, "approver_pin": "0000"}, format="json")
        assert r.status_code == 400 and "approver_pin" in r.json()
    # To'g'ri PIN ham blok muddati tugaguncha qabul qilinmaydi
    r = c.post("/api/v1/sales/quote/", {**body, "approver_pin": "1234"}, format="json")
    assert r.status_code == 400
    assert "Tasdiqlovchi login yoki PIN" in str(r.json()["approver_pin"])  # klientlar tasdiqlovchini tozalaydi
    cache.clear()  # blok muddati tugadi
    assert c.post("/api/v1/sales/quote/", {**body, "approver_pin": "1234"}, format="json").status_code == 200


def test_successful_pin_resets_failure_counter(shop, cashier, manager):
    c = client_for(cashier)
    body = {"items": [{"package_id": shop["cola"].base_package.id, "quantity": "1"}], "approver_username": "menejer"}
    for _ in range(4):
        c.post("/api/v1/sales/quote/", {**body, "approver_pin": "0000"}, format="json")
    assert c.post("/api/v1/sales/quote/", {**body, "approver_pin": "1234"}, format="json").status_code == 200
    for _ in range(4):
        c.post("/api/v1/sales/quote/", {**body, "approver_pin": "0000"}, format="json")
    assert c.post("/api/v1/sales/quote/", {**body, "approver_pin": "1234"}, format="json").status_code == 200


# ---------------- Huquqlar: xavfsiz sukut ----------------


def _allowed(perms, method="GET", action="list", codes=()):
    user = SimpleNamespace(is_authenticated=True, has_code=lambda code: code in codes)
    view = SimpleNamespace(action=action) if perms is ... else SimpleNamespace(action=action, required_perms=perms)
    return HasRolePermission().has_permission(SimpleNamespace(user=user, method=method), view)


def test_permission_denies_by_default():
    assert not _allowed(...)  # required_perms yozilmagan view
    assert not _allowed({"write": "x"})  # GET uchun mos kalit yo'q
    assert _allowed({"read": None})  # ataylab ochiq
    assert _allowed({"read": "a"}, codes={"a"})
    assert not _allowed({"read": "a"})
    assert _allowed({"list": None, "*": "a"})  # action kaliti birinchi
    assert not _allowed({"list": "b", "read": None})


def test_views_that_relied_on_open_default_still_work(shop, cashier, admin):
    c = client_for(cashier)
    assert c.get("/api/v1/payment-methods/").status_code == 200
    assert c.post("/api/v1/payment-methods/", {"name": "X", "type": "cash"}, format="json").status_code == 403
    assert c.get("/api/v1/reports/profit/").status_code == 403
    assert client_for(admin).get("/api/v1/reports/dashboard/").status_code == 200


# ---------------- Ta'minotchiga qaytarish ----------------


def test_supplier_return_rejects_batch_from_other_supplier(shop, admin):
    milk = shop["milk"]
    batch = milk.batches.first()
    other = Supplier.objects.create(name="Boshqa ta'minotchi")
    r = client_for(admin).post("/api/v1/supplier-returns/", {
        "supplier": other.pk, "reason": "test",
        "items": [{"product": milk.pk, "batch": batch.pk, "base_quantity": "1"}],
    }, format="json")
    assert r.status_code == 400

    # Qoralama to'g'ridan-to'g'ri yaratilgan bo'lsa ham, yakunlashda rad etiladi
    sr = SupplierReturn.objects.create(number="SR-T1", supplier=other, reason="test", created_by=admin)
    SupplierReturnItem.objects.create(supplier_return=sr, product=milk, batch=batch, base_quantity=1, cost_price=0, total=0)
    with pytest.raises(APIException):
        complete_supplier_return(sr, admin)
    other.refresh_from_db()
    assert other.debt_balance == 0


def test_supplier_return_rejects_batch_from_other_purchase(shop, admin):
    milk = shop["milk"]
    first = milk.batches.order_by("id").first()
    stock_in(admin, milk, [(3, 7500, date.today() + timedelta(days=20))])  # o'sha ta'minotchidan ikkinchi kirim
    second = milk.batches.order_by("-id").first()
    assert first.purchase_item.purchase_id != second.purchase_item.purchase_id
    r = client_for(admin).post("/api/v1/supplier-returns/", {
        "supplier": first.purchase_item.purchase.supplier_id, "purchase": first.purchase_item.purchase_id, "reason": "test",
        "items": [{"product": milk.pk, "batch": second.pk, "base_quantity": "1"}],
    }, format="json")
    assert r.status_code == 400


def test_supplier_return_of_own_batch_still_works(shop, admin):
    milk = shop["milk"]
    batch = milk.batches.first()
    supplier = batch.purchase_item.purchase.supplier
    r = client_for(admin).post("/api/v1/supplier-returns/", {
        "supplier": supplier.pk, "reason": "test", "items": [{"product": milk.pk, "batch": batch.pk, "base_quantity": "1"}],
    }, format="json")
    assert r.status_code == 201, r.content
    sr = complete_supplier_return(SupplierReturn.objects.get(pk=r.json()["id"]), admin)
    assert sr.status == SupplierReturn.Status.COMPLETED


def test_batch_filter_by_supplier(shop, admin):
    supplier_id = shop["milk"].batches.first().purchase_item.purchase.supplier_id
    c = client_for(admin)
    assert c.get(f"/api/v1/batches/?supplier={supplier_id}").json()["count"] == 3
    assert c.get(f"/api/v1/batches/?supplier={supplier_id + 999}").json()["count"] == 0


# ---------------- Kategoriya sikli ----------------


def test_category_cannot_become_its_own_descendant(seeded, admin):
    root = Category.objects.create(name="Ichimliklar")
    child = Category.objects.create(name="Gazli", parent=root)
    grandchild = Category.objects.create(name="Cola", parent=child)
    c = client_for(admin)
    assert c.patch(f"/api/v1/categories/{root.pk}/", {"parent": grandchild.pk}, format="json").status_code == 400
    assert c.patch(f"/api/v1/categories/{root.pk}/", {"parent": root.pk}, format="json").status_code == 400
    other = Category.objects.create(name="Boshqa")
    assert c.patch(f"/api/v1/categories/{grandchild.pk}/", {"parent": other.pk}, format="json").status_code == 200


def test_category_walkers_stop_on_existing_cycle(seeded):
    a = Category.objects.create(name="A")
    b = Category.objects.create(name="B", parent=a)
    Category.objects.filter(pk=a.pk).update(parent=b)  # bazada eski sikl
    product = make_product("Siklli tovar", 1000, category=b)
    assert _category_chain(product) == {a.pk, b.pk}
    assert sorted(a.descendant_ids()) == sorted([a.pk, b.pk])


# ---------------- Mijoz qarzi: boshlang'ich qoldiq va tuzatishlar ----------------


@pytest.fixture
def customer(shop):
    c = shop["customer"]
    c.debt_limit = None
    c.save()
    return c


def test_payment_goes_to_opening_balance_before_new_sale(shop, customer, admin, cashier, cash):
    adjust_balance(customer, D("100000"), user=admin, note="eski qarz", opening=True)
    receive_payment(customer, payment_method=cash, amount=D("30000"), user=cashier)
    sale = sell(shop, cashier, shop["cola"], 1, [], customer_id=customer.id)
    sale.refresh_from_db()
    customer.refresh_from_db()
    assert customer.debt_balance == D("82000")
    # Avval to'lov ochiq qolib, yangi nasiya chekni darhol "to'langan" qilardi
    assert sale.debt_paid_amount == 0
    alloc = DebtAllocation.objects.get()
    assert alloc.sale_id is None and alloc.debt_transaction.amount == D("100000") and alloc.amount == D("30000")


def test_negative_adjustment_closes_open_sale_debt(shop, customer, admin, cashier, cash):
    sale = sell(shop, cashier, shop["cola"], 1, [], customer_id=customer.id)
    adjust_balance(customer, D("-12000"), user=admin, note="kechildi")
    sale.refresh_from_db()
    customer.refresh_from_db()
    assert customer.debt_balance == 0
    assert sale.debt_remaining == 0  # avval abadiy "muddati o'tgan" bo'lib qolardi
    # Keyingi to'lov eski chekka emas, avansga ketadi
    payment = receive_payment(customer, payment_method=cash, amount=D("1000"), user=cashier)
    assert not payment.allocations.exists()


def test_advance_covers_positive_adjustment(shop, customer, admin, cashier, cash):
    receive_payment(customer, payment_method=cash, amount=D("5000"), user=cashier)  # avans
    adjust_balance(customer, D("8000"), user=admin, note="tuzatish")
    customer.refresh_from_db()
    assert customer.debt_balance == D("3000")
    assert DebtAllocation.objects.get().amount == D("5000")


def test_cancel_payment_allocated_to_adjustment(shop, customer, admin, cashier, cash):
    adjust_balance(customer, D("20000"), user=admin, note="eski qarz", opening=True)
    payment = receive_payment(customer, payment_method=cash, amount=D("20000"), user=cashier)
    cancel_payment(payment, user=admin, reason="xato")
    customer.refresh_from_db()
    assert customer.debt_balance == D("20000")
    assert not DebtAllocation.objects.exists()
    r = client_for(admin).get("/api/v1/customer-payments/").json()["results"][0]
    assert r["allocations"] == []


def test_zero_adjustment_rejected(shop, customer, admin):
    with pytest.raises(APIException):
        adjust_balance(customer, D("0"), user=admin, note="nol")
