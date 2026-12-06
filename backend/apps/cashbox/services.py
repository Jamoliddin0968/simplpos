"""Kassa: smena ochish/yopish, kassir almashishi, X/Z hisobot, kassa operatsiyalari."""

from collections import defaultdict
from decimal import Decimal

from django.db import IntegrityError, transaction
from django.db.models import Count, Sum
from django.utils import timezone

from apps.core.exceptions import BusinessError
from apps.core.utils import ZERO, D, r2

from .models import CashOperation, CashRegister, Expense, PaymentMethod, Shift, ShiftCashier, ShiftClosing


def current_shift(cash_register) -> Shift | None:
    return Shift.objects.filter(cash_register=cash_register, status=Shift.Status.OPEN).first()


def require_open_shift(shift: Shift):
    if shift.status != Shift.Status.OPEN:
        raise BusinessError("Smena yopilgan.")


def require_cashier(shift: Shift, user):
    """Smenada pul harakati faqat shu smenaning hozirgi kassiri nomidan bo'ladi
    (aks holda boshqa kassaning kutilgan naqdi o'zgarib qoladi)."""
    require_open_shift(shift)
    active = shift.active_cashier
    if active is None or active.id != user.id:
        raise BusinessError("Bu smenada hozir boshqa kassir ishlayapti.")


def lock_open_shift(shift_id: int) -> Shift:
    shift = Shift.objects.select_for_update().get(pk=shift_id)
    require_open_shift(shift)
    return shift


@transaction.atomic
def open_shift(cash_register: CashRegister, user, opening_cash=ZERO) -> Shift:
    register = CashRegister.objects.select_for_update().get(pk=cash_register.pk)
    if not register.is_active:
        raise BusinessError("Kassa faol emas.")
    if current_shift(register):
        raise BusinessError("Bu kassada ochiq smena bor.")
    now = timezone.now()
    try:
        with transaction.atomic():
            shift = Shift.objects.create(cash_register=register, opened_by=user, opened_at=now, opening_cash=r2(opening_cash))
    except IntegrityError:
        raise BusinessError("Bu kassada ochiq smena bor.")
    ShiftCashier.objects.create(shift=shift, cashier=user, started_at=now)
    return shift


def _require_synced_offline_shift(shift):
    from apps.sales.models import OfflineLease

    if OfflineLease.objects.filter(shift=shift, active=True).exists():
        raise BusinessError("Oflayn sotuvlarni yuboring va oflayn rejimni yakunlang.")


@transaction.atomic
def change_cashier(shift: Shift, new_cashier, handover_cash=None) -> ShiftCashier:
    shift = lock_open_shift(shift.pk)
    _require_synced_offline_shift(shift)
    now = timezone.now()
    active = shift.cashiers.filter(ended_at__isnull=True).first()
    if active:
        if active.cashier_id == new_cashier.id:
            raise BusinessError("Bu kassir hozir ishlayapti.")
        active.ended_at = now
        active.handover_cash = r2(handover_cash) if handover_cash is not None else None
        active.save()
    return ShiftCashier.objects.create(shift=shift, cashier=new_cashier, started_at=now)


def _cash_method_id():
    # Faol naqd usuli; faoli bo'lmasa — har qanday naqd usul (ochilish naqdi yo'qolmasin)
    cash = PaymentMethod.objects.filter(type=PaymentMethod.Type.CASH).order_by("-is_active", "id")
    m = cash.first()
    return m.id if m else None


def expected_by_method(shift: Shift) -> dict[int, Decimal]:
    from apps.customers.models import CustomerPayment
    from apps.sales.models import SALE_ACTIVE_STATUSES, SalePayment, SaleReturn
    from apps.suppliers.models import SupplierPayment

    res: dict[int, Decimal] = defaultdict(lambda: ZERO)
    cash_id = _cash_method_id()
    if cash_id:
        res[cash_id] += shift.opening_cash

    def add(qs, field, sign=1, method_field="payment_method_id"):
        for row in qs.values(method_field).annotate(s=Sum(field)):
            if row[method_field]:
                res[row[method_field]] += sign * D(row["s"])

    add(SalePayment.objects.filter(sale__shift=shift, sale__status__in=SALE_ACTIVE_STATUSES), "amount")
    add(CustomerPayment.objects.filter(shift=shift, status="active"), "amount")
    add(SaleReturn.objects.filter(shift=shift), "refund_amount", -1, "refund_method_id")
    add(SupplierPayment.objects.filter(shift=shift, status="active"), "amount", -1)
    add(Expense.objects.filter(shift=shift, status="active"), "amount", -1)
    if cash_id:
        ops = {r["type"]: D(r["s"]) for r in shift.cash_operations.values("type").annotate(s=Sum("amount"))}
        res[cash_id] += ops.get("in", ZERO) - ops.get("out", ZERO)
    for m in PaymentMethod.objects.filter(is_active=True):
        res.setdefault(m.id, ZERO)
    return {k: r2(v) for k, v in res.items()}


def shift_report(shift: Shift) -> dict:
    """X-hisobot (yopilgan smena uchun — Z-hisobot)."""
    from apps.customers.models import CustomerPayment
    from apps.sales.models import SALE_ACTIVE_STATUSES, OfflineLease, Sale, SaleReturn

    sales = Sale.objects.filter(shift=shift)
    done = sales.filter(status__in=SALE_ACTIVE_STATUSES)
    agg = done.aggregate(
        count=Count("id"),
        subtotal=Sum("subtotal"),
        items_discount=Sum("items_discount"),
        receipt_discount=Sum("receipt_discount"),
        total=Sum("total_amount"),
        vat=Sum("vat_amount"),
        debt=Sum("debt_amount"),
    )
    returns = SaleReturn.objects.filter(shift=shift).aggregate(
        count=Count("id"), total=Sum("total_amount"), refund=Sum("refund_amount")
    )
    methods = {m.id: m for m in PaymentMethod.objects.all()}
    closings = {c.payment_method_id: c for c in shift.closings.all()}
    expected = (
        {mid: closing.expected_amount for mid, closing in closings.items()}
        if shift.status == Shift.Status.CLOSED
        else expected_by_method(shift)
    )
    return {
        "shift_id": shift.id,
        "cash_register": shift.cash_register.name,
        "z_number": shift.z_number,
        "status": shift.status,
        "opened_at": shift.opened_at,
        "closed_at": shift.closed_at,
        "opening_cash": shift.opening_cash,
        "offline_active": OfflineLease.objects.filter(shift=shift, active=True).exists(),
        "offline_synced_count": sales.filter(offline_lease__isnull=False).count(),
        "sales_count": agg["count"] or 0,
        "cancelled_count": sales.filter(status=Sale.Status.CANCELLED).count(),
        "subtotal": D(agg["subtotal"]),
        "discount": D(agg["items_discount"]) + D(agg["receipt_discount"]),
        "total": D(agg["total"]),
        "vat": D(agg["vat"]),
        "debt_given": D(agg["debt"]),
        "returns_count": returns["count"] or 0,
        "returns_total": D(returns["total"]),
        "customer_payments": D(
            CustomerPayment.objects.filter(shift=shift, status="active").aggregate(s=Sum("amount"))["s"]
        ),
        "expenses": D(shift.expenses.filter(status="active").aggregate(s=Sum("amount"))["s"]),
        "cash_in": D(shift.cash_operations.filter(type="in").aggregate(s=Sum("amount"))["s"]),
        "cash_out": D(shift.cash_operations.filter(type="out").aggregate(s=Sum("amount"))["s"]),
        "by_method": [
            {
                "payment_method_id": mid,
                "payment_method": methods[mid].name if mid in methods else str(mid),
                "payment_method_type": methods[mid].type if mid in methods else None,
                "expected": amount,
                "actual": closings[mid].actual_amount if mid in closings else None,
                "difference": closings[mid].difference if mid in closings else None,
            }
            for mid, amount in sorted(expected.items())
        ],
        "cashiers": [
            {"cashier": str(c.cashier), "started_at": c.started_at, "ended_at": c.ended_at, "handover_cash": c.handover_cash}
            for c in shift.cashiers.select_related("cashier")
        ],
    }


@transaction.atomic
def close_shift(shift: Shift, user, actual_amounts: dict[int | str, Decimal], note="") -> Shift:
    shift = lock_open_shift(shift.pk)
    _require_synced_offline_shift(shift)
    expected = expected_by_method(shift)
    actual_by_method = {str(method_id): r2(value) for method_id, value in actual_amounts.items()}
    if actual_by_method.keys() != {str(method_id) for method_id in expected}:
        raise BusinessError("Hisobotdagi har bir to'lov usuli uchun haqiqiy summani kiriting.")
    for method_id, exp in expected.items():
        actual = actual_by_method[str(method_id)]
        ShiftClosing.objects.create(
            shift=shift, payment_method_id=method_id, expected_amount=exp, actual_amount=actual, difference=r2(actual - exp)
        )
    register = CashRegister.objects.select_for_update().get(pk=shift.cash_register_id)
    register.last_z_number += 1
    register.save(update_fields=["last_z_number", "updated_at"])
    now = timezone.now()
    shift.cashiers.filter(ended_at__isnull=True).update(ended_at=now)
    shift.z_number = register.last_z_number
    shift.status = Shift.Status.CLOSED
    shift.closed_by = user
    shift.closed_at = now
    if note:
        shift.note = note
    shift.save()
    return shift


@transaction.atomic
def cash_operation(shift: Shift, *, type, amount, reason, user) -> CashOperation:
    shift = lock_open_shift(shift.pk)
    return CashOperation.objects.create(shift=shift, type=type, amount=r2(amount), reason=reason, user=user)
