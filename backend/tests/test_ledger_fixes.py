"""Hisob jurnali: umumiy Ledger, eski FIFO taqsimotini qayta qurish va nasiya muddati."""

import importlib
from datetime import timedelta
from decimal import Decimal

import pytest
from django.apps import apps as django_apps
from django.utils import timezone
from rest_framework.exceptions import APIException

from apps.core.models import Store
from apps.customers.models import Customer, DebtAllocation
from apps.customers.services import adjust_balance, cancel_payment, receive_payment
from apps.sales.models import Sale
from apps.sales.services import create_return, create_sale

pytestmark = pytest.mark.django_db
D = Decimal

rebuild = importlib.import_module("apps.customers.migrations.0004_rebuild_debt_allocations")


def sell(shop, user, qty, *, customer, payments=(), **kw):
    package = shop["cola"].packages.get(is_base=True)
    return create_sale(
        user=user, shift=shop["shift"], items=[{"package_id": package.id, "quantity": qty}],
        payments=list(payments), customer_id=customer.id, **kw,
    )


def snapshot(customer):
    """Taqsimotlar (manba, maqsad) bo'yicha yig'indi va cheklarning to'langan summasi."""
    rows = {}
    allocations = DebtAllocation.objects.filter(
        sale__customer=customer
    ) | DebtAllocation.objects.filter(debt_transaction__customer=customer)
    for a in allocations:
        key = (a.customer_payment_id, a.credit_transaction_id, a.sale_id, a.debt_transaction_id)
        rows[key] = rows.get(key, D("0")) + a.amount
    paid = dict(Sale.objects.filter(customer=customer).values_list("id", "debt_paid_amount"))
    return rows, paid


def test_rebuild_matches_live_fifo(shop, admin, cashier, cash):
    customer = Customer.objects.create(full_name="Ali", phone="+998900000777")
    adjust_balance(customer, 40000, user=admin, note="eski qarz", opening=True)
    sale1 = sell(shop, cashier, 3, customer=customer)  # 36 000, mijoz/do'kon muddati
    first = receive_payment(customer, payment_method=cash, amount=50000, user=cashier)
    adjust_balance(customer, -5000, user=admin, note="chegirma")
    tomorrow = timezone.localdate() + timedelta(days=1)
    sale2 = sell(shop, cashier, 2, customer=customer, debt_due_date=tomorrow)  # 24 000, muddati yaqinroq
    receive_payment(customer, payment_method=cash, amount=30000, user=cashier)
    cancel_payment(first, user=admin, reason="xato")
    item = sale1.items.get()
    create_return(sale1, user=cashier, shift=shop["shift"], items=[{"sale_item_id": item.id, "quantity": 1}],
                  refund_method_id=cash.id, reason="qaytdi")
    last = receive_payment(customer, payment_method=cash, amount=10000, user=cashier)

    expected = snapshot(customer)
    assert any(key[3] is not None for key in expected[0])  # boshlang'ich qoldiqqa ham taqsimlangan
    assert any(key[1] is not None for key in expected[0])  # manfiy tuzatish kredit sifatida

    # Eski mantiq qoldirgan holat: faqat to'lov -> chek, noto'g'ri debt_paid_amount
    DebtAllocation.objects.all().delete()
    DebtAllocation.objects.create(customer_payment=last, sale=sale1, amount=D("10000"))
    Sale.objects.filter(pk=sale1.pk).update(debt_paid_amount=D("22000"))
    Sale.objects.filter(pk=sale2.pk).update(debt_paid_amount=D("0"))
    assert snapshot(customer) != expected

    rebuild.rebuild_all(django_apps, None)
    assert snapshot(customer) == expected
    rebuild.rebuild_all(django_apps, None)  # qayta ishga tushirish natijani o'zgartirmaydi
    assert snapshot(customer) == expected


def test_rebuild_moves_old_payment_to_opening_balance(shop, admin, cashier, cash):
    customer = Customer.objects.create(full_name="Soli", phone="+998900000778")
    adjust_balance(customer, 20000, user=admin, note="eski qarz", opening=True)
    sale = sell(shop, cashier, 1, customer=customer)  # 12 000
    payment = receive_payment(customer, payment_method=cash, amount=15000, user=cashier)
    # Eski mantiq: to'lov boshlang'ich qoldiqni ko'rmay chekni yopgan
    DebtAllocation.objects.all().delete()
    DebtAllocation.objects.create(customer_payment=payment, sale=sale, amount=D("12000"))
    Sale.objects.filter(pk=sale.pk).update(debt_paid_amount=D("12000"))

    rebuild.rebuild_all(django_apps, None)
    sale.refresh_from_db()
    assert sale.debt_paid_amount == D("0")  # to'lov avval muddati kelgan boshlang'ich qarzga ketadi
    alloc = DebtAllocation.objects.get()
    assert alloc.customer_payment_id == payment.id and alloc.debt_transaction is not None
    assert alloc.amount == D("15000")


def test_debt_due_date_falls_back_to_store_default(shop, cashier):
    customer = Customer.objects.create(full_name="Muddatsiz", phone="+998900000779")
    sale = sell(shop, cashier, 1, customer=customer)
    assert sale.debt_due_date == timezone.localdate() + timedelta(days=30)

    store = Store.load()
    store.default_debt_days = 7
    store.save()
    sale = sell(shop, cashier, 1, customer=customer)
    assert sale.debt_due_date == timezone.localdate() + timedelta(days=7)


def test_debt_due_date_priority_and_past_date(shop, cashier):
    customer = shop["customer"]  # default_debt_days=10
    sale = sell(shop, cashier, 1, customer=customer)
    assert sale.debt_due_date == timezone.localdate() + timedelta(days=10)

    explicit = timezone.localdate() + timedelta(days=3)
    sale = sell(shop, cashier, 1, customer=customer, debt_due_date=explicit)
    assert sale.debt_due_date == explicit

    with pytest.raises(APIException, match="o'tgan sana"):
        sell(shop, cashier, 1, customer=customer, debt_due_date=timezone.localdate() - timedelta(days=1))
