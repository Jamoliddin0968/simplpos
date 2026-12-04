"""Mijoz: hisob jurnali, qarz to'lovi va FIFO taqsimot."""

from decimal import Decimal

from django.db import transaction
from django.db.models import F, Sum

from apps.cashbox.services import lock_open_shift
from apps.core.exceptions import BusinessError
from apps.core.models import DocumentSequence
from apps.core.utils import ZERO, D, r2

from .models import Customer, CustomerPayment, CustomerTransaction, DebtAllocation


def post_transaction(customer: Customer, ttype: str, amount, *, user, doc_type="", doc_id=None, note="") -> CustomerTransaction:
    """Balansni o'zgartiradi va jurnalga yozadi. Customer bloklangan bo'lishi kerak."""
    amount = r2(amount)
    customer.debt_balance = r2(customer.debt_balance + amount)
    customer.save(update_fields=["debt_balance", "updated_at"])
    return CustomerTransaction.objects.create(
        customer=customer,
        type=ttype,
        amount=amount,
        balance_after=customer.debt_balance,
        document_type=doc_type,
        document_id=doc_id,
        user=user,
        note=note,
    )


def lock_customer(customer_id) -> Customer:
    return Customer.objects.select_for_update().get(pk=customer_id)


def allocate_fifo(customer: Customer):
    """To'lovlarning taqsimlanmagan qismini eng eski ochiq nasiya cheklariga taqsimlaydi."""
    from apps.sales.models import SALE_ACTIVE_STATUSES, Sale

    payments = (
        CustomerPayment.objects.filter(customer=customer, status=CustomerPayment.Status.ACTIVE)
        .annotate(allocated=Sum("allocations__amount"))
        .order_by("created_at", "id")
    )
    open_payments = [(p, r2(p.amount - D(p.allocated))) for p in payments]
    open_payments = [(p, rest) for p, rest in open_payments if rest > 0]
    if not open_payments:
        return
    sales = (
        Sale.objects.select_for_update()
        .filter(customer=customer, status__in=SALE_ACTIVE_STATUSES, debt_amount__gt=F("debt_paid_amount"))
        .order_by(F("debt_due_date").asc(nulls_last=True), "created_at", "id")
    )
    pi = 0
    for sale in sales:
        need = sale.debt_amount - sale.debt_paid_amount
        while need > 0 and pi < len(open_payments):
            payment, rest = open_payments[pi]
            part = min(need, rest)
            DebtAllocation.objects.create(customer_payment=payment, sale=sale, amount=part)
            sale.debt_paid_amount += part
            need -= part
            rest -= part
            open_payments[pi] = (payment, rest)
            if rest <= 0:
                pi += 1
        sale.save(update_fields=["debt_paid_amount", "updated_at"])
        if pi >= len(open_payments):
            break


@transaction.atomic
def receive_payment(customer: Customer, *, payment_method, amount, user, shift=None, note="") -> CustomerPayment:
    amount = r2(amount)
    if amount <= 0:
        raise BusinessError("Summa musbat bo'lishi kerak.")
    if shift is not None:
        shift = lock_open_shift(shift.pk)
    customer = lock_customer(customer.pk)
    payment = CustomerPayment.objects.create(
        number=DocumentSequence.next("customer_payment"),
        customer=customer,
        payment_method=payment_method,
        shift=shift,
        amount=amount,
        received_by=user,
        note=note,
    )
    post_transaction(customer, CustomerTransaction.Type.PAYMENT, -amount, user=user, doc_type="customer_payment", doc_id=payment.id)
    allocate_fifo(customer)
    return payment


@transaction.atomic
def cancel_payment(payment: CustomerPayment, *, user, reason="") -> CustomerPayment:
    if payment.shift_id is not None:
        lock_open_shift(payment.shift_id)
    payment = CustomerPayment.objects.select_for_update().get(pk=payment.pk)
    if payment.status != CustomerPayment.Status.ACTIVE:
        raise BusinessError("To'lov allaqachon bekor qilingan.")
    customer = lock_customer(payment.customer_id)
    for alloc in payment.allocations.select_related("sale"):
        sale = alloc.sale
        sale.debt_paid_amount -= alloc.amount
        sale.save(update_fields=["debt_paid_amount", "updated_at"])
    payment.allocations.all().delete()
    payment.status = CustomerPayment.Status.CANCELLED
    payment.save(update_fields=["status", "updated_at"])
    post_transaction(
        customer, CustomerTransaction.Type.PAYMENT_CANCEL, payment.amount, user=user,
        doc_type="customer_payment", doc_id=payment.id, note=reason,
    )
    allocate_fifo(customer)
    return payment


@transaction.atomic
def adjust_balance(customer: Customer, amount, *, user, note, opening=False):
    customer = lock_customer(customer.pk)
    ttype = CustomerTransaction.Type.OPENING_BALANCE if opening else CustomerTransaction.Type.ADJUSTMENT
    return post_transaction(customer, ttype, amount, user=user, note=note)


def statement(customer: Customer, date_from=None, date_to=None) -> dict:
    """Akt-sverka."""
    qs = customer.transactions.all()
    opening = ZERO
    if date_from:
        opening = D(qs.filter(created_at__date__lt=date_from).aggregate(s=Sum("amount"))["s"])
        qs = qs.filter(created_at__date__gte=date_from)
    if date_to:
        qs = qs.filter(created_at__date__lte=date_to)
    rows = list(qs.values("id", "created_at", "type", "amount", "balance_after", "document_type", "document_id", "note"))
    debit = sum((r["amount"] for r in rows if r["amount"] > 0), Decimal("0"))
    credit = sum((-r["amount"] for r in rows if r["amount"] < 0), Decimal("0"))
    return {
        "opening_balance": opening,
        "debit": debit,
        "credit": credit,
        "closing_balance": opening + debit - credit,
        "rows": rows,
    }
