"""Qoldiq alohida modellarda: Stock (umumiy) va BatchStock (partiya bo'yicha)."""

from decimal import Decimal

import pytest
from django.db.models import Sum
from rest_framework.test import APIClient

from apps.inventory.models import BatchStock, Stock
from apps.sales.services import cancel_sale, create_sale

from .conftest import make_product

pytestmark = pytest.mark.django_db
D = Decimal


def _check_consistent(product):
    """Umumiy qoldiq = partiya qoldiqlari yig'indisi."""
    total = BatchStock.objects.filter(product=product).aggregate(s=Sum("quantity"))["s"] or D("0")
    assert Stock.objects.get(product=product).quantity == total
    return total


def test_new_product_gets_zero_stock_row(seeded):
    p = make_product("Yangi tovar", "1000")
    stock = Stock.objects.get(product=p)
    assert stock.quantity == D("0")
    assert p.stock_quantity == D("0")


def test_purchase_fills_stock_and_batch_stock(shop):
    milk = shop["milk"]
    assert _check_consistent(milk) == D("10")
    assert BatchStock.objects.filter(product=milk).count() == milk.batches.count() == 2
    for batch in milk.batches.select_related("stock"):
        assert batch.remaining_quantity == batch.stock.quantity == batch.initial_quantity


def test_sale_and_cancel_keep_both_models_in_sync(shop, cashier, cash):
    milk = shop["milk"]
    pkg = milk.packages.get(is_base=True)
    sale = create_sale(
        user=cashier, shift=shop["shift"], items=[{"package_id": pkg.id, "quantity": 7}],
        payments=[{"payment_method_id": cash.id, "amount": 70000, "received_amount": 70000}],
    )
    assert _check_consistent(milk) == D("3")
    # FEFO: muddati yaqin partiya to'liq tugagan
    assert BatchStock.objects.filter(product=milk, quantity=0).count() == 1

    cancel_sale(sale, user=cashier, reason="test")
    assert _check_consistent(milk) == D("10")


def test_api_exposes_stock_from_new_models(shop, admin):
    client = APIClient()
    client.force_authenticate(admin)
    milk = shop["milk"]
    r = client.get("/api/v1/products/", {"ordering": "-stock_quantity"})
    assert r.status_code == 200
    row = next(x for x in r.json()["results"] if x["id"] == milk.id)
    assert D(row["stock_quantity"]) == D("10")

    r = client.get("/api/v1/batches/", {"product": milk.id, "ordering": "remaining_quantity"})
    assert r.status_code == 200
    assert sum(D(b["remaining_quantity"]) for b in r.json()["results"]) == D("10")


# ---------------- Manfiy qoldiq: kirim qilinmasdan sotish ----------------


def _sell(shop, cashier, cash, product, qty, price):
    pkg = product.packages.get(is_base=True)
    amount = qty * price
    return create_sale(
        user=cashier, shift=shop["shift"], items=[{"package_id": pkg.id, "quantity": qty}],
        payments=[{"payment_method_id": cash.id, "amount": amount, "received_amount": amount}],
    )


def test_sale_more_than_stock_goes_negative(shop, cashier, cash):
    milk = shop["milk"]  # 10 ta, 2 partiya
    sale = _sell(shop, cashier, cash, milk, 13, 10000)
    assert _check_consistent(milk) == D("-3")
    # Yetishmagan qism bitta partiyaga manfiy yozilgan, sotuv qatori ham shu partiyani ko'rsatadi
    assert BatchStock.objects.filter(product=milk, quantity__lt=0).count() == 1
    item = sale.items.get()
    assert sum(b.base_quantity for b in item.batches.all()) == D("13")

    cancel_sale(sale, user=cashier, reason="test")
    assert _check_consistent(milk) == D("10")
    assert not BatchStock.objects.filter(product=milk, quantity__lt=0).exists()


def test_product_never_received_can_be_sold(shop, admin, cashier, cash):
    from apps.inventory.models import Batch

    p = make_product("Kirimsiz", "5000", last_cost_price=D("3000"))
    _sell(shop, cashier, cash, p, 2, 5000)
    assert _check_consistent(p) == D("-2")
    batch = p.batches.get()
    assert batch.source == Batch.Source.NO_RECEIPT
    assert batch.cost_price == D("3000")


def test_next_purchase_settles_negative_batch(shop, admin, cashier, cash):
    from apps.inventory.models import StockMovement

    from .conftest import stock_in

    p = make_product("Kirimsiz 2", "5000")
    _sell(shop, cashier, cash, p, 4, 5000)
    stock_in(admin, p, [(10, 3000, None)])
    assert _check_consistent(p) == D("6")
    # Manfiy partiya yopilgan, qolgan 6 ta yangi partiyada
    assert not BatchStock.objects.filter(product=p, quantity__lt=0).exists()
    assert sorted(BatchStock.objects.filter(product=p).values_list("quantity", flat=True)) == [D("0"), D("6")]
    assert StockMovement.objects.filter(product=p, type=StockMovement.Type.NEGATIVE_SETTLE).count() == 2

    # Keyingi sotuv FEFO bo'yicha yangi partiyadan oladi
    _sell(shop, cashier, cash, p, 6, 5000)
    assert _check_consistent(p) == D("0")
    assert not BatchStock.objects.filter(product=p, quantity__lt=0).exists()


def _batch_balances(product):
    return list(BatchStock.objects.filter(product=product).order_by("batch_id").values_list("quantity", flat=True))


def _two_batches_and_overdraft(shop, admin, cashier, cash, name):
    """2 partiya × 5; 1-chek 1-partiyani tugatadi, 2-chek 2-partiyani tugatib −2 ga tushiradi."""
    from .conftest import stock_in

    p = make_product(name, "5000")
    stock_in(admin, p, [(5, 3000, None)])
    stock_in(admin, p, [(5, 3000, None)])
    s1 = _sell(shop, cashier, cash, p, 5, 5000)
    _sell(shop, cashier, cash, p, 7, 5000)
    assert _batch_balances(p) == [D("0"), D("-2")]
    return p, s1


def test_cancel_sale_settles_negative_batch(shop, admin, cashier, cash):
    p, s1 = _two_batches_and_overdraft(shop, admin, cashier, cash, "Bekor + manfiy")
    cancel_sale(s1, user=cashier, reason="test")
    assert _check_consistent(p) == D("3")
    # Manfiy va musbat partiya yonma-yon qolmaydi
    assert _batch_balances(p) == [D("3"), D("0")]


def test_partial_return_settles_negative_batch(shop, admin, cashier, cash):
    from apps.sales.services import create_return

    p, s1 = _two_batches_and_overdraft(shop, admin, cashier, cash, "Qaytarish + manfiy")
    item = s1.items.get()
    create_return(s1, user=cashier, shift=shop["shift"], items=[{"sale_item_id": item.id, "quantity": 3}],
                  refund_method_id=cash.id, reason="test")
    assert _check_consistent(p) == D("1")
    assert _batch_balances(p) == [D("1"), D("0")]


def test_cancel_multi_batch_sale_restores_each_batch(shop, cashier, cash):
    """Yopish hamma qator qaytgandan keyin bo'ladi: har partiya o'z miqdoriga qaytadi."""
    milk = shop["milk"]  # 2 partiya × 5, muddatlari har xil
    sale = _sell(shop, cashier, cash, milk, 13, 10000)
    cancel_sale(sale, user=cashier, reason="test")
    for batch in milk.batches.select_related("stock"):
        assert batch.remaining_quantity == batch.initial_quantity


# ---------------- Inventarizatsiya ----------------


def _count(inv, product, actual):
    from apps.inventory.services import save_inventory_counts

    save_inventory_counts(inv, [{"id": inv.items.get(product=product).id, "actual_quantity": D(actual)}])


def test_overlapping_inventories_do_not_double_adjust(shop, admin):
    from apps.inventory.services import complete_inventory, create_inventory, start_inventory

    cola = shop["cola"]  # 24
    a = start_inventory(create_inventory(user=admin, responsible_user=admin))
    b = start_inventory(create_inventory(user=admin, responsible_user=admin))
    _count(a, cola, "20")
    _count(b, cola, "20")
    complete_inventory(a, admin)
    b = complete_inventory(b, admin)
    assert _check_consistent(cola) == D("20")
    assert b.items.get(product=cola).difference == D("0")
    assert b.shortage_amount == D("0")


def test_inventory_accounts_for_sales_during_count(shop, admin, cashier, cash):
    from apps.inventory.services import complete_inventory, create_inventory, start_inventory

    cola = shop["cola"]  # 24, tannarx 9000
    inv = start_inventory(create_inventory(user=admin, responsible_user=admin))
    _sell(shop, cashier, cash, cola, 4, 12000)
    _count(inv, cola, "18")
    inv = complete_inventory(inv, admin)
    assert _check_consistent(cola) == D("18")
    assert inv.shortage_amount == D("18000")


def test_inventory_line_without_batch_is_unique(shop, admin):
    from django.db import IntegrityError, transaction

    from apps.inventory.models import InventoryItem
    from apps.inventory.services import create_inventory

    inv = create_inventory(user=admin, responsible_user=admin)
    InventoryItem.objects.create(inventory=inv, product=shop["cola"])
    with pytest.raises(IntegrityError), transaction.atomic():
        InventoryItem.objects.create(inventory=inv, product=shop["cola"])
