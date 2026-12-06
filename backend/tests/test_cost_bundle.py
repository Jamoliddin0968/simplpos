"""Birlik tannarxi 4 xonada (qadoqni bo'lishdagi qoldiq yo'qolmaydi) va bir-birini kesib o'tuvchi komplektlar."""

from decimal import Decimal

import pytest
from django.utils import timezone

from apps.inventory.models import WriteOff, WriteOffItem
from apps.inventory.services import approve_write_off
from apps.promotions.models import Promotion, PromotionItem
from apps.sales.services import calculate, create_sale
from apps.suppliers.models import Purchase, PurchaseItem, Supplier
from apps.suppliers.services import receive_purchase

from .conftest import make_product

pytestmark = pytest.mark.django_db
D = Decimal


def pkg(p, base=True):
    return p.packages.get(is_base=True) if base else p.packages.exclude(is_base=True).first()


def receive_box(user, product, boxes, box_cost):
    supplier, _ = Supplier.objects.get_or_create(name="Test supplier")
    pur = Purchase.objects.create(number=f"TB-{Purchase.objects.count() + 1}", supplier=supplier, created_by=user)
    box = pkg(product, base=False)
    PurchaseItem.objects.create(
        purchase=pur, product=product, package=box, quantity=D(boxes),
        base_quantity=D(boxes) * box.ratio, cost_price=D(box_cost), total=0,
    )
    return receive_purchase(pur, user)


def stock_value(product):
    return sum((b.remaining_quantity * b.cost_price for b in product.batches.select_related("stock")), D("0"))


# ---------------- Birlik tannarxi ----------------


def test_box_of_three_keeps_full_purchase_value(shop, admin, cashier, cash):
    juice = make_product("Sok", 4000, pack=("quti", 3, 12000))
    receive_box(admin, juice, 1, 10000)
    juice.refresh_from_db()
    batch = juice.batches.get()
    assert batch.cost_price == D("3333.3333")
    assert juice.last_cost_price == D("3333.3333")
    # Kirim summasi 10000 — ombordagi qiymat ham 10000.00 (avval 9999.99 bo'lardi)
    assert stock_value(juice).quantize(D("0.01")) == D("10000.00")

    sale = create_sale(user=cashier, shift=shop["shift"], items=[{"package_id": pkg(juice).id, "quantity": 3}],
                       payments=[{"payment_method_id": cash.id, "amount": 12000}])
    item = sale.items.get()
    assert item.cost_amount == D("10000.00")
    assert item.batches.get().cost_price == D("3333.3333")


def test_box_sold_one_by_one_cogs_within_cent(shop, admin, cashier, cash):
    juice = make_product("Sok", 4000, pack=("quti", 3, 12000))
    receive_box(admin, juice, 1, 10000)
    total = D("0")
    for _ in range(3):
        sale = create_sale(user=cashier, shift=shop["shift"], items=[{"package_id": pkg(juice).id, "quantity": 1}],
                           payments=[{"payment_method_id": cash.id, "amount": 4000}])
        total += sale.items.get().cost_amount
    # Har bir chek summasi 2 xonaga yaxlitlanadi: farq ko'pi bilan 1 tiyin
    assert abs(total - D("10000")) <= D("0.01")


def test_write_off_of_box_uses_full_value(shop, admin):
    juice = make_product("Sok", 4000, pack=("quti", 3, 12000))
    receive_box(admin, juice, 1, 10000)
    batch = juice.batches.get()
    wo = WriteOff.objects.create(number="WO-T1", reason="damaged", created_by=admin)
    WriteOffItem.objects.create(write_off=wo, product=juice, batch=batch, quantity=D("3"))
    wo = approve_write_off(wo, admin)
    assert wo.items.get().cost_price == D("3333.3333")
    assert wo.total_amount == D("10000.00")


# ---------------- Komplektlar ----------------


def _bundle(name, value, *products):
    promo = Promotion.objects.create(name=name, type="bundle", value=value, starts_at=timezone.now())
    for p in products:
        PromotionItem.objects.create(promotion=promo, product=p, quantity=1)
    return promo


def _quote(cashier, *products):
    return calculate(user=cashier, items=[{"package_id": pkg(p).id, "quantity": 1} for p in products])


def test_overlapping_bundles_only_better_one_applies_fully(shop, cashier):
    cola, milk = shop["cola"], shop["milk"]  # 12000, 10000
    bread = make_product("Non", 5000)
    better = _bundle("Cola+Sut", 18000, cola, milk)  # chegirma 4000
    # Keyin yaratilgan (ro'yxatda birinchi) komplekt sutni bo'lishadi: chegirma 3000
    _bundle("Sut+Non", 12000, milk, bread)
    q = _quote(cashier, cola, milk, bread)
    by_product = {line.product.id: line for line in q.lines}
    assert by_product[cola.id].promotion == better
    assert by_product[milk.id].promotion == better
    assert by_product[cola.id].promo_discount + by_product[milk.id].promo_discount == D("4000")
    # Yutqazgan komplektdan nonda "yarim" ulush qolmaydi
    assert by_product[bread.id].promotion is None
    assert by_product[bread.id].promo_discount == D("0")
    assert q.total == D("23000")


def test_overlapping_bundles_net_gain_counts_item_promos(shop, cashier):
    """Komplekt o'zi almashtiradigan oddiy aksiyalardan ortiq foydasi bo'yicha tanlanadi."""
    cola, milk = shop["cola"], shop["milk"]
    bread = make_product("Non", 5000)
    cola_promo = Promotion.objects.create(name="Cola -30%", type="percent", value=30, starts_at=timezone.now())
    PromotionItem.objects.create(promotion=cola_promo, product=cola)  # 3600
    _bundle("Cola+Sut", 18000, cola, milk)  # 4000 − 3600 = 400 sof foyda
    milk_bread = _bundle("Sut+Non", 12000, milk, bread)  # 3000 sof foyda
    q = _quote(cashier, cola, milk, bread)
    by_product = {line.product.id: line for line in q.lines}
    assert by_product[cola.id].promotion == cola_promo
    assert by_product[cola.id].promo_discount == D("3600")
    assert by_product[milk.id].promotion == milk_bread
    assert by_product[bread.id].promotion == milk_bread
    assert by_product[milk.id].promo_discount + by_product[bread.id].promo_discount == D("3000")
    assert q.total == D("27000") - D("3600") - D("3000")


def test_non_overlapping_bundles_both_apply(shop, cashier):
    cola, milk = shop["cola"], shop["milk"]
    bread = make_product("Non", 5000)
    water = make_product("Suv", 3000)
    first = _bundle("Cola+Sut", 20000, cola, milk)  # 2000
    second = _bundle("Non+Suv", 7000, bread, water)  # 1000
    q = _quote(cashier, cola, milk, bread, water)
    by_product = {line.product.id: line for line in q.lines}
    assert by_product[cola.id].promotion == first and by_product[milk.id].promotion == first
    assert by_product[bread.id].promotion == second and by_product[water.id].promotion == second
    assert q.total == D("30000") - D("3000")
