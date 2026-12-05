from datetime import date, timedelta
from decimal import Decimal

import pytest
from django.utils import timezone
from rest_framework.exceptions import APIException

from apps.cashbox.services import close_shift, expected_by_method, open_shift
from apps.customers.services import receive_payment
from apps.inventory.models import WriteOff, WriteOffItem
from apps.inventory.services import approve_write_off, complete_inventory, create_inventory, start_inventory
from apps.promotions.models import Promotion, PromotionItem
from apps.sales.services import calculate, cancel_sale, create_return, create_sale

from .conftest import make_product, stock_in

pytestmark = pytest.mark.django_db
D = Decimal


def pkg(p, base=True):
    return p.packages.get(is_base=True) if base else p.packages.exclude(is_base=True).first()


def sell(shop, user, product, qty, payments, **kw):
    return create_sale(user=user, shift=shop["shift"], items=[{"package_id": pkg(product).id, "quantity": qty}], payments=payments, **kw)


def test_purchase_creates_batches_and_stock(shop):
    milk = shop["milk"]
    assert milk.stock_quantity == D("10")
    assert milk.batches.count() == 2
    assert milk.last_cost_price == D("8000")


def test_sale_uses_fefo_and_snapshot_cost(shop, cashier, cash):
    milk = shop["milk"]
    sale = sell(shop, cashier, milk, 7, [{"payment_method_id": cash.id, "amount": 70000, "received_amount": 100000}])
    item = sale.items.get()
    # avval muddati yaqin partiya (5 x 8000), keyin 2 x 7000
    assert item.cost_amount == D("54000")
    assert [(b.base_quantity, b.cost_price) for b in item.batches.order_by("id")] == [(D("5"), D("8000")), (D("2"), D("7000"))]
    milk.refresh_from_db()
    assert milk.stock_quantity == D("3")
    assert sale.payments.get().change_amount == D("30000")


def test_package_sale_deducts_base_units(shop, cashier, card):
    cola = shop["cola"]
    sale = create_sale(user=cashier, shift=shop["shift"], items=[{"package_id": pkg(cola, base=False).id, "quantity": 2}],
                       payments=[{"payment_method_id": card.id, "amount": 132000}])
    cola.refresh_from_db()
    assert cola.stock_quantity == D("12")
    assert sale.total_amount == D("132000")


def test_can_sell_more_than_stock(shop, cashier, cash):
    """Kirim qilinmasdan ham sotish mumkin: qoldiq manfiyga tushadi."""
    milk = shop["milk"]
    sell(shop, cashier, milk, 11, [{"payment_method_id": cash.id, "amount": 110000}])
    milk.refresh_from_db()
    assert milk.stock_quantity == D("-1")


def test_mixed_payment_and_debt_with_limit(shop, cashier, cash, card):
    c = shop["customer"]
    sale = sell(shop, cashier, shop["cola"], 5,
                [{"payment_method_id": cash.id, "amount": 10000}, {"payment_method_id": card.id, "amount": 20000}], customer_id=c.id)
    assert sale.debt_amount == D("30000")
    assert sale.debt_due_date == timezone.localdate() + timedelta(days=10)
    c.refresh_from_db()
    assert c.debt_balance == D("30000")
    with pytest.raises(APIException):  # limit 50 000 — yana 36 000 nasiya o'tmaydi
        sell(shop, cashier, shop["cola"], 3, [], customer_id=c.id)


def test_debt_requires_customer(shop, cashier, cash):
    with pytest.raises(APIException):
        sell(shop, cashier, shop["cola"], 1, [{"payment_method_id": cash.id, "amount": 5000}])


def test_payment_allocates_fifo_and_advance(shop, cashier, cash):
    c = shop["customer"]
    s1 = sell(shop, cashier, shop["cola"], 1, [], customer_id=c.id)
    s2 = sell(shop, cashier, shop["cola"], 2, [], customer_id=c.id)
    receive_payment(c, payment_method=cash, amount=D("20000"), user=cashier, shift=shop["shift"])
    s1.refresh_from_db()
    s2.refresh_from_db()
    assert s1.debt_remaining == 0
    assert s2.debt_paid_amount == D("8000")
    receive_payment(c, payment_method=cash, amount=D("26000"), user=cashier)  # 16 000 qarz + 10 000 avans
    c.refresh_from_db()
    assert c.debt_balance == D("-10000")
    s3 = sell(shop, cashier, shop["cola"], 1, [], customer_id=c.id)
    s3.refresh_from_db()
    assert s3.debt_paid_amount == D("10000")  # 10 000 avansdan yopildi
    assert s3.debt_remaining == D("2000")
    c.refresh_from_db()
    assert c.debt_balance == D("2000")


def test_return_goes_back_to_batch_and_reduces_debt_first(shop, cashier, cash):
    c, milk = shop["customer"], shop["milk"]
    sale = sell(shop, cashier, milk, 4, [{"payment_method_id": cash.id, "amount": 15000}], customer_id=c.id)
    assert sale.debt_amount == D("25000")
    item = sale.items.get()
    ret = create_return(sale, user=cashier, shift=shop["shift"], items=[{"sale_item_id": item.id, "quantity": 3}],
                        refund_method_id=cash.id, reason="sifatsiz")
    assert ret.total_amount == D("30000")
    assert ret.debt_reduction_amount == D("25000")
    assert ret.refund_amount == D("5000")
    milk.refresh_from_db()
    assert milk.stock_quantity == D("9")
    c.refresh_from_db()
    assert c.debt_balance == 0
    with pytest.raises(APIException):  # faqat 1 dona qoldi
        create_return(sale, user=cashier, shift=shop["shift"], items=[{"sale_item_id": item.id, "quantity": 2}],
                      refund_method_id=cash.id, reason="x")


def test_cancel_sale_restores_stock_and_debt(shop, cashier):
    c, cola = shop["customer"], shop["cola"]
    sale = sell(shop, cashier, cola, 2, [], customer_id=c.id)
    cancel_sale(sale, user=cashier, reason="xato")
    cola.refresh_from_db()
    c.refresh_from_db()
    assert cola.stock_quantity == D("24")
    assert c.debt_balance == 0


def test_discount_limit_requires_manager(shop, cashier, manager):
    line = [{"package_id": pkg(shop["cola"]).id, "quantity": 10, "discount_amount": 12000}]  # 10% > kassir limiti 5%
    with pytest.raises(APIException):
        calculate(user=cashier, items=line)
    q = calculate(user=cashier, items=line, approver=manager)
    assert q.total == D("108000") and q.needs_approval


def test_promotions_best_for_customer(shop, cashier):
    cola = shop["cola"]
    p1 = Promotion.objects.create(name="5%", type="percent", value=5, starts_at=timezone.now())
    PromotionItem.objects.create(promotion=p1, product=cola)
    p2 = Promotion.objects.create(name="2+1", type="buy_x_get_y", value=0, buy_quantity=2, free_quantity=1, starts_at=timezone.now())
    PromotionItem.objects.create(promotion=p2, product=cola)
    Promotion.objects.create(name="Chek 10%", type="receipt_threshold", value=10, min_receipt_amount=20000, starts_at=timezone.now())
    q = calculate(user=cashier, items=[{"package_id": pkg(cola).id, "quantity": 3}])
    line = q.lines[0]
    assert line.promotion == p2 and line.promo_discount == D("12000")
    assert q.receipt_discount == D("2400")
    assert q.total == D("21600")


def test_bundle_promotion(shop, cashier):
    cola, milk = shop["cola"], shop["milk"]
    promo = Promotion.objects.create(name="Komplekt", type="bundle", value=20000, starts_at=timezone.now())
    PromotionItem.objects.create(promotion=promo, product=cola, quantity=1)
    PromotionItem.objects.create(promotion=promo, product=milk, quantity=1)
    q = calculate(user=cashier, items=[{"package_id": pkg(cola).id, "quantity": 1}, {"package_id": pkg(milk).id, "quantity": 1}])
    assert q.total == D("20000")


def test_weighted_scale_barcode(shop, cashier, admin):
    apple = make_product("Olma", 15000, unit="kg", is_weighted=True, plu_code="7")
    stock_in(admin, apple, [(10, 9000, None)])
    q = calculate(user=cashier, items=[{"barcode": "2100007012500"}])  # 1.250 kg
    assert q.lines[0].quantity == D("1.250")
    assert q.total == D("18750")


def test_shift_close_expected_by_method(shop, cashier, cash, card, register):
    shift = shop["shift"]
    sell(shop, cashier, shop["cola"], 2, [{"payment_method_id": cash.id, "amount": 12000}, {"payment_method_id": card.id, "amount": 12000}])
    exp = expected_by_method(shift)
    assert exp[cash.id] == D("112000") and exp[card.id] == D("12000")
    closed = close_shift(shift, cashier, {**exp, cash.id: D("111000")})
    assert closed.z_number == 1
    assert closed.closings.get(payment_method=cash).difference == D("-1000")
    assert open_shift(register, cashier).status == "open"


def test_only_active_cashier_can_sell(shop, admin, cash):
    with pytest.raises(APIException):
        sell(shop, admin, shop["cola"], 1, [{"payment_method_id": cash.id, "amount": 12000}])


def test_write_off_and_inventory(shop, admin):
    milk, cola = shop["milk"], shop["cola"]
    batch = milk.batches.order_by("expiry_date").first()
    wo = WriteOff.objects.create(number="WO-T1", reason="expired", created_by=admin)
    WriteOffItem.objects.create(write_off=wo, product=milk, batch=batch, quantity=2, cost_price=0, total=0)
    approve_write_off(wo, admin)
    milk.refresh_from_db()
    assert milk.stock_quantity == D("8")

    inv = create_inventory(user=admin, responsible_user=admin)
    start_inventory(inv)
    line = inv.items.get(product=cola)
    line.actual_quantity = D("20")
    line.save()
    inv = complete_inventory(inv, admin)
    cola.refresh_from_db()
    assert cola.stock_quantity == D("20")
    assert inv.shortage_amount == D("36000")


def test_batch_number_generated_automatically(shop, admin):
    """Partiya raqami kiritilmasa — avtomatik P-000001...; qo'lda kiritilgani saqlanadi."""
    milk = shop["milk"]
    numbers = list(milk.batches.order_by("id").values_list("batch_number", flat=True))
    assert all(n.startswith("P-") for n in numbers)
    assert len(set(numbers)) == len(numbers)
    item = milk.batches.order_by("id").first().purchase_item
    assert item.batch_number == numbers[0]  # kirim hujjatida ham ko'rinadi

    from apps.suppliers.models import Purchase, PurchaseItem, Supplier
    from apps.suppliers.services import receive_purchase

    pur = Purchase.objects.create(number="T-manual", supplier=Supplier.objects.first(), created_by=admin)
    PurchaseItem.objects.create(
        purchase=pur, product=milk, package=milk.base_package, quantity=1, base_quantity=1, cost_price=7000,
        total=7000, batch_number="LOT-42", expiry_date=date.today() + timedelta(days=10),
    )
    receive_purchase(pur, admin)
    assert milk.batches.filter(batch_number="LOT-42").exists()


def test_sale_status_after_returns(shop, cashier, cash):
    cola = shop["cola"]
    sale = sell(shop, cashier, cola, 3, [{"payment_method_id": cash.id, "amount": 36000}])
    assert sale.status == "completed"
    item = sale.items.get()
    create_return(sale, user=cashier, shift=shop["shift"], items=[{"sale_item_id": item.id, "quantity": 1}],
                  refund_method_id=cash.id, reason="x")
    sale.refresh_from_db()
    assert sale.status == "partially_returned"
    create_return(sale, user=cashier, shift=shop["shift"], items=[{"sale_item_id": item.id, "quantity": 2}],
                  refund_method_id=cash.id, reason="x")
    sale.refresh_from_db()
    assert sale.status == "returned"
    with pytest.raises(APIException):
        create_return(sale, user=cashier, shift=shop["shift"], items=[{"sale_item_id": item.id, "quantity": 1}],
                      refund_method_id=cash.id, reason="x")
    # Qaytarilgan chek ham smena savdosida turadi (qaytarish alohida ayriladi)
    assert expected_by_method(shop["shift"])[cash.id] == D("100000") + D("36000") - D("36000")


def test_cancel_sale_marks_stock_movements_cancelled(shop, cashier):
    from apps.inventory.models import StockMovement

    cola = shop["cola"]
    sale = sell(shop, cashier, cola, 2, [], customer_id=shop["customer"].id)
    cancel_sale(sale, user=cashier, reason="xato")
    moves = StockMovement.objects.filter(document_type="sale", document_id=sale.id)
    assert moves.get(type="sale").status == "cancelled"
    assert moves.get(type="sale_cancel").status == "done"
