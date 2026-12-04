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
