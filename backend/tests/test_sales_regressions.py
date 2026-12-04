from concurrent.futures import ThreadPoolExecutor
from decimal import Decimal
from threading import Barrier
from uuid import uuid4

import pytest
from django.db import connection, connections
from rest_framework.test import APIClient

from apps.cashbox.models import Shift
from apps.core.exceptions import BusinessError
from apps.sales.models import FiscalReceipt, Sale
from apps.sales.services import calculate, create_return, create_sale

from .conftest import make_product, stock_in

pytestmark = pytest.mark.django_db


def test_checkout_replays_committed_sale_after_shift_closes(shop, cashier, cash):
    client = APIClient()
    client.force_authenticate(cashier)
    shift = shop["shift"]
    product = shop["cola"]
    body = {
        "idempotency_key": str(uuid4()),
        "shift_id": shift.id,
        "items": [{"package_id": product.base_package.id, "quantity": 1}],
        "payments": [{"payment_method_id": cash.id, "amount": 12000}],
    }

    created = client.post("/api/v1/sales/", body, format="json")
    assert created.status_code == 201, created.data
    Shift.objects.filter(pk=shift.pk).update(status=Shift.Status.CLOSED)
    replay = client.post("/api/v1/sales/", body, format="json")
    assert replay.status_code == 200, replay.data
    assert replay.data["id"] == created.data["id"]
    conflict = client.post("/api/v1/sales/", {**body, "note": "Updated"}, format="json")
    assert conflict.status_code == 409, conflict.data
    assert Sale.objects.count() == FiscalReceipt.objects.count() == 1
    product.refresh_from_db()
    assert product.stock_quantity == Decimal("23")


@pytest.mark.django_db(transaction=True)
def test_concurrent_checkouts_with_same_key_commit_once(shop, cashier, cash):
    if connection.vendor != "postgresql":
        pytest.skip("Requires PostgreSQL row locks")
    product = shop["cola"]
    body = {
        "idempotency_key": str(uuid4()),
        "shift_id": shop["shift"].id,
        "items": [{"package_id": product.base_package.id, "quantity": 1}],
        "payments": [{"payment_method_id": cash.id, "amount": 12000}],
    }
    ready = Barrier(2, timeout=5)

    def post_checkout():
        try:
            with connection.cursor() as cursor:
                cursor.execute("SET lock_timeout = '5s'")
            client = APIClient()
            client.force_authenticate(cashier)
            ready.wait()
            response = client.post("/api/v1/sales/", body, format="json")
            return response.status_code, response.data["id"]
        finally:
            connections.close_all()

    with ThreadPoolExecutor(max_workers=2) as pool:
        first, second = list(pool.map(lambda _: post_checkout(), range(2)))

    assert sorted([first[0], second[0]]) == [200, 201]
    assert first[1] == second[1]
    assert Sale.objects.count() == FiscalReceipt.objects.count() == 1
    product.refresh_from_db()
    assert product.stock_quantity == Decimal("23")


def test_full_fractional_return_reconciles_payments_cost_and_stock(shop, admin, cashier, cash):
    product = make_product(
        "Mayda", 10, unit="kg", is_weighted=True, pack=("Qadoq", Decimal("0.333"), 5)
    )
    stock_in(admin, product, [(Decimal("1"), 333, None)])
    package = product.packages.get(is_base=False)
    sale = create_sale(
        user=cashier, shift=shop["shift"], items=[{"package_id": package.id, "quantity": "0.004"}],
        payments=[{"payment_method_id": cash.id, "amount": "0.02"}],
    )
    sold = sale.items.get()
    returned = []
    for _ in range(4):
        result = create_return(
            sale, user=cashier, shift=shop["shift"], items=[{"sale_item_id": sold.id, "quantity": "0.001"}],
            refund_method_id=cash.id, reason="Qaytarish",
        )
        returned.append(result.items.get())

    assert [item.amount for item in returned] == [
        Decimal("0.01"), Decimal("0"), Decimal("0.01"), Decimal("0"),
    ]
    assert sum(item.base_quantity for item in returned) == sold.base_quantity == Decimal("0.001")
    assert sum(item.cost_amount for item in returned) == sold.cost_amount == Decimal("0.33")
    product.refresh_from_db()
    assert product.stock_quantity == Decimal("1")
    assert sold.batches.get().returned_quantity == sold.base_quantity


def test_receipt_discount_distribution_cannot_make_a_line_negative(shop, admin):
    product = make_product("Mayda", Decimal("0.01"))
    quote = calculate(
        user=admin, items=[{"package_id": product.base_package.id, "quantity": 1} for _ in range(4)],
        receipt_discount=Decimal("0.03"),
    )

    assert all(line.net_total >= 0 for line in quote.lines)
    assert sum(line.net_total for line in quote.lines) == quote.total == Decimal("0.01")


@pytest.mark.parametrize("line", [{"quantity": 0}, {"discount_amount": "-0.01"}])
def test_quote_rejects_invalid_line_values(shop, cashier, line):
    with pytest.raises(BusinessError):
        calculate(user=cashier, items=[{"package_id": shop["cola"].base_package.id, **line}])
