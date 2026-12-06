"""Mijoz: hisob jurnali, qarz to'lovi va FIFO taqsimot."""

from datetime import date
from decimal import Decimal

from django.db import transaction
from django.db.models import F, Sum
from django.utils import timezone

from apps.cashbox.services import lock_open_shift, require_cashier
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


# Chek bilan bog'lanmagan, qo'lda kiritiladigan balans yozuvlari (FIFO taqsimotida qatnashadi)
BALANCE_TYPES = (CustomerTransaction.Type.ADJUSTMENT, CustomerTransaction.Type.OPENING_BALANCE)


def _credits(customer: Customer) -> list[tuple[str, object, Decimal]]:
    """Taqsimlanmagan kreditlar, eng eskisidan: to'lovlar va qarzni kamaytiruvchi tuzatishlar."""
    payments = (
        CustomerPayment.objects.filter(customer=customer, status=CustomerPayment.Status.ACTIVE)
        .annotate(allocated=Sum("allocations__amount"))
    )
    adjustments = (
        CustomerTransaction.objects.filter(customer=customer, type__in=BALANCE_TYPES, amount__lt=0)
        .annotate(allocated=Sum("credit_allocations__amount"))
    )
    rows = [("payment", p, r2(p.amount - D(p.allocated))) for p in payments]
    rows += [("transaction", t, r2(-t.amount - D(t.allocated))) for t in adjustments]
    rows = [r for r in rows if r[2] > 0]
    rows.sort(key=lambda r: (r[1].created_at, r[1].id))
    return rows


def _debts(customer: Customer) -> list[tuple[str, object, Decimal]]:
    """Ochiq qarzlar to'lash tartibida: muddati yaqinroq birinchi (tuzatish darhol to'lanadigan hisoblanadi),
    muddatsiz nasiya cheklar oxirida."""
    from apps.sales.models import SALE_ACTIVE_STATUSES, Sale

    sales = Sale.objects.select_for_update().filter(
        customer=customer, status__in=SALE_ACTIVE_STATUSES, debt_amount__gt=F("debt_paid_amount")
    )
    adjustments = (
        CustomerTransaction.objects.filter(customer=customer, type__in=BALANCE_TYPES, amount__gt=0)
        .annotate(allocated=Sum("debt_allocations__amount"))
    )
    rows = [("sale", s, r2(s.debt_amount - s.debt_paid_amount), s.debt_due_date) for s in sales]
    rows += [("transaction", t, r2(t.amount - D(t.allocated)), timezone.localdate(t.created_at)) for t in adjustments]
    rows = [r for r in rows if r[2] > 0]
    rows.sort(key=lambda r: (r[3] is None, r[3] or date.min, r[1].created_at, r[1].id))
    return [r[:3] for r in rows]


def allocate_fifo(customer: Customer):
    """Taqsimlanmagan kreditlarni (to'lov, qarzni kamaytiruvchi tuzatish) eng eski ochiq qarzlarga taqsimlaydi.
    Customer bloklangan bo'lishi kerak."""
    credits = _credits(customer)
    if not credits:
        return
    ci = 0
    for kind, debt, need in _debts(customer):
        paid = ZERO
        while need > 0 and ci < len(credits):
            source_kind, source, rest = credits[ci]
            part = min(need, rest)
            DebtAllocation.objects.create(
                customer_payment=source if source_kind == "payment" else None,
                credit_transaction=source if source_kind == "transaction" else None,
                sale=debt if kind == "sale" else None,
                debt_transaction=debt if kind == "transaction" else None,
                amount=part,
            )
            paid += part
            need -= part
            rest -= part
            credits[ci] = (source_kind, source, rest)
            if rest <= 0:
                ci += 1
        if kind == "sale" and paid:
            debt.debt_paid_amount += paid
            debt.save(update_fields=["debt_paid_amount", "updated_at"])
        if ci >= len(credits):
            break


@transaction.atomic
def receive_payment(customer: Customer, *, payment_method, amount, user, shift=None, note="") -> CustomerPayment:
    amount = r2(amount)
    if amount <= 0:
        raise BusinessError("Summa musbat bo'lishi kerak.")
    if shift is not None:
        # Smena berilsa, to'lov o'sha kassaning naqdiga qo'shiladi — faqat smenaning hozirgi kassiri qabul qiladi.
        # Smenasiz (back-office) to'lov avvalgidek ruxsat etiladi.
        shift = lock_open_shift(shift.pk)
        require_cashier(shift, user)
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
        if alloc.sale is not None:  # tuzatishga taqsimlangan qism uchun hech narsa yangilanmaydi
            alloc.sale.debt_paid_amount -= alloc.amount
            alloc.sale.save(update_fields=["debt_paid_amount", "updated_at"])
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
    if r2(amount) == 0:
        raise BusinessError("Tuzatish summasi nol bo'lmasligi kerak.")
    customer = lock_customer(customer.pk)
    if opening and customer.transactions.filter(type=CustomerTransaction.Type.OPENING_BALANCE).exists():
        raise BusinessError("Boshlang'ich qoldiq allaqachon kiritilgan. O'zgartirish uchun tuzatish kiriting.")
    ttype = CustomerTransaction.Type.OPENING_BALANCE if opening else CustomerTransaction.Type.ADJUSTMENT
    tx = post_transaction(customer, ttype, amount, user=user, note=note)
    # Musbat tuzatish — ochiq qarz (avans bo'lsa darhol yopiladi); manfiy — eng eski qarzlarni yopadi
    allocate_fifo(customer)
    return tx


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
