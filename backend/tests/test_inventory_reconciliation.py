from concurrent.futures import ThreadPoolExecutor
from decimal import Decimal
from threading import Barrier

import pytest
from django.db import connection, connections
from rest_framework.test import APIClient

from apps.core.exceptions import BusinessError
from apps.inventory.models import Inventory, StockMovement
from apps.inventory.services import (
    complete_inventory, create_inventory, current_stock, save_inventory_counts, start_inventory,
)
from apps.sales.services import create_sale

from .conftest import stock_in

pytestmark = pytest.mark.django_db


def inventory_for(admin):
    return start_inventory(create_inventory(user=admin, responsible_user=admin))


def sell(shop, cashier, cash, product, amount):
    return create_sale(
        user=cashier, shift=shop['shift'],
        items=[{'package_id': product.base_package.id, 'quantity': 1}],
        payments=[{'payment_method_id': cash.id, 'amount': amount}],
    )


def test_sale_before_and_after_saved_count_stays_in_stock(shop, admin, cashier, cash):
    product = shop['cola']
    inv = inventory_for(admin)
    row = inv.items.get(product=product)
    sell(shop, cashier, cash, product, 12000)
    client = APIClient()
    client.force_authenticate(admin)
    response = client.post(
        f'/api/v1/inventories/{inv.id}/items/',
        [{'id': row.id, 'actual_quantity': '23'}], format='json',
    )
    assert response.status_code == 200
    row.refresh_from_db()
    assert row.counted_expected_quantity == Decimal('23')
    assert row.difference == 0
    sell(shop, cashier, cash, product, 12000)
    complete_inventory(inv, admin)
    assert current_stock(product) == Decimal('22')
    assert not StockMovement.objects.filter(document_type='inventory', document_id=inv.id).exists()


def test_receipt_after_count_preserves_counted_shortage(shop, admin):
    product = shop['cola']
    inv = inventory_for(admin)
    row = inv.items.get(product=product)
    save_inventory_counts(inv, [{'id': row.id, 'actual_quantity': Decimal('23')}])
    stock_in(admin, product, [(5, 9000, None)])
    complete_inventory(inv, admin)
    assert current_stock(product) == Decimal('28')
    row.refresh_from_db()
    assert row.difference == Decimal('-1')


def test_overlapping_inventory_applies_same_shortage_once(shop, admin):
    first, second = inventory_for(admin), inventory_for(admin)
    product = shop['cola']
    for inv in [first, second]:
        row = inv.items.get(product=product)
        save_inventory_counts(inv, [{'id': row.id, 'actual_quantity': Decimal('23')}])
    complete_inventory(first, admin)
    complete_inventory(second, admin)
    assert current_stock(product) == Decimal('23')
    assert not StockMovement.objects.filter(document_type='inventory', document_id=second.id).exists()


def test_batch_count_preserves_later_sales_and_other_inventory_adjustment(shop, admin, cashier, cash):
    first, second = inventory_for(admin), inventory_for(admin)
    product = shop['milk']
    batch = product.batches.order_by('expiry_date').first()
    for inv in [first, second]:
        row = inv.items.get(batch=batch)
        save_inventory_counts(inv, [{'id': row.id, 'actual_quantity': Decimal('4')}])
    sell(shop, cashier, cash, product, 10000)
    complete_inventory(first, admin)
    complete_inventory(second, admin)
    assert current_stock(product) == Decimal('8')
    batch.refresh_from_db()
    assert batch.remaining_quantity == Decimal('3')


def test_legacy_count_requires_recount_only_when_stock_moved(shop, admin, cashier, cash):
    inv = inventory_for(admin)
    product = shop['cola']
    row = inv.items.get(product=product)
    row.actual_quantity = Decimal('23')
    row.save(update_fields=['actual_quantity'])
    sell(shop, cashier, cash, product, 12000)
    with pytest.raises(BusinessError, match='qayta tekshiring'):
        complete_inventory(inv, admin)
    inv.refresh_from_db()
    assert inv.status == Inventory.Status.COUNTING
    assert current_stock(product) == Decimal('23')
    save_inventory_counts(inv, [{'id': row.id, 'actual_quantity': Decimal('23')}])
    complete_inventory(inv, admin)
    assert current_stock(product) == Decimal('23')


def test_cleared_count_clears_cutoff_and_closed_inventory_rejects_save(shop, admin):
    inv = inventory_for(admin)
    row = inv.items.get(product=shop['cola'])
    save_inventory_counts(inv, [{'id': row.id, 'actual_quantity': Decimal('23')}])
    save_inventory_counts(inv, [{'id': row.id, 'actual_quantity': None}])
    row.refresh_from_db()
    assert row.actual_quantity is row.counted_expected_quantity is row.counted_movement_id is None
    complete_inventory(inv, admin)
    with pytest.raises(BusinessError, match='sanash holatida emas'):
        save_inventory_counts(inv, [{'id': row.id, 'actual_quantity': Decimal('23')}])
    assert current_stock(shop['cola']) == Decimal('24')


@pytest.mark.django_db(transaction=True)
def test_concurrent_overlapping_inventory_completion_applies_shortage_once(shop, admin):
    if connection.vendor != 'postgresql':
        pytest.skip('Requires PostgreSQL row locks')
    product = shop['cola']
    inventories = [inventory_for(admin), inventory_for(admin)]
    for inv in inventories:
        row = inv.items.get(product=product)
        save_inventory_counts(inv, [{'id': row.id, 'actual_quantity': Decimal('23')}])
    ready = Barrier(2, timeout=5)

    def complete(inv):
        try:
            with connection.cursor() as cursor:
                cursor.execute("SET lock_timeout = '5s'")
            ready.wait()
            return complete_inventory(inv, admin).status
        finally:
            connections.close_all()

    with ThreadPoolExecutor(max_workers=2) as pool:
        assert list(pool.map(complete, inventories)) == [Inventory.Status.COMPLETED] * 2
    assert current_stock(product) == Decimal('23')
