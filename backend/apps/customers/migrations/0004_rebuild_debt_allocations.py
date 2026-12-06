"""Qarz taqsimotlarini (DebtAllocation) yangi FIFO qoidasi bo'yicha noldan qayta qurish.

Eski mantiq faqat to'lov -> nasiya chek taqsimlardi. Yangi mantiq (`allocate_fifo`) tuzatish va boshlang'ich
qoldiqni ham kredit/qarz sifatida hisobga oladi, shuning uchun eski bazalarda chek bo'yicha
`debt_paid_amount` va ochiq qarzlar noto'g'ri bo'lishi mumkin.

Har mijoz uchun jurnal (CustomerTransaction) id tartibida qayta o'ynaladi: har voqeadan keyin xuddi jonli
kod kabi FIFO yuritiladi (o'sha paytda mavjud bo'lgan kredit va qarzlar bilan). Natija `allocate_fifo`
ketma-ket chaqirilgandagi bilan bir xil. Servislar import qilinmaydi — mantiq tarixiy modellar ustida
takrorlangan. Migratsiya har do'kon sxemasida `migrate_shops` orqali ishlaydi; qayta ishga tushirish xavfsiz.
"""

from collections import defaultdict
from datetime import date
from decimal import Decimal

from django.db import migrations
from django.db.models import Q
from django.utils import timezone

ZERO = Decimal("0")
SALE_ACTIVE_STATUSES = ("completed", "partially_returned", "returned")
BALANCE_TYPES = ("adjustment", "opening_balance")


class _Replay:
    """Bitta mijozning taqsimot holati xotirada. Kalitlar: ("payment"|"transaction", id) — kredit,
    ("sale"|"transaction", id) — qarz."""

    def __init__(self):
        self.credits = {}  # kalit -> (tartib kaliti, summa)
        self.debts = {}  # kalit -> (tartib kaliti, summa)
        self.used = defaultdict(lambda: ZERO)  # kredit kaliti -> taqsimlangan
        self.paid = defaultdict(lambda: ZERO)  # qarz kaliti -> to'langan (chek uchun qaytarish kamaytirishi ham)
        self.reduction = defaultdict(lambda: ZERO)  # chek id -> qaytarishda qarzdan ayrilgan summa
        self.allocations = []  # [kredit kaliti, qarz kaliti, summa]

    def add_credit(self, key, created_at, amount):
        self.credits[key] = ((created_at, key[1]), amount)

    def add_debt(self, key, due_date, created_at, amount):
        self.debts[key] = ((due_date is None, due_date or date.min, created_at, key[1]), amount)

    def release(self, *, credit=None, debt=None, limit=None):
        """Kredit yoki qarzga tegishli taqsimotlarni (eng oxirgisidan) bekor qiladi. Bekor qilingan summa."""
        released = ZERO
        for row in reversed(self.allocations):
            if limit is not None and released >= limit:
                break
            if (credit is not None and row[0] != credit) or (debt is not None and row[1] != debt):
                continue
            part = row[2] if limit is None else min(row[2], limit - released)
            row[2] -= part
            self.used[row[0]] -= part
            self.paid[row[1]] -= part
            released += part
        self.allocations = [row for row in self.allocations if row[2] > 0]
        return released

    def fifo(self):
        """`allocate_fifo` bilan bir xil: kreditlar yaratilish tartibida, qarzlar muddat tartibida."""
        credits = [(o, k, a - self.used[k]) for k, (o, a) in self.credits.items()]
        credits = sorted((c for c in credits if c[2] > 0), key=lambda c: c[0])
        if not credits:
            return
        debts = [(o, k, a - self.paid[k]) for k, (o, a) in self.debts.items()]
        debts = sorted((d for d in debts if d[2] > 0), key=lambda d: d[0])
        ci = 0
        for _, debt, need in debts:
            while need > 0 and ci < len(credits):
                order, credit, rest = credits[ci]
                part = min(need, rest)
                self.allocations.append([credit, debt, part])
                self.used[credit] += part
                self.paid[debt] += part
                need -= part
                rest -= part
                credits[ci] = (order, credit, rest)
                if rest <= 0:
                    ci += 1
            if ci >= len(credits):
                break


def rebuild_customer(apps, customer_id):
    Sale = apps.get_model("sales", "Sale")
    SaleReturn = apps.get_model("sales", "SaleReturn")
    CustomerPayment = apps.get_model("customers", "CustomerPayment")
    CustomerTransaction = apps.get_model("customers", "CustomerTransaction")
    DebtAllocation = apps.get_model("customers", "DebtAllocation")

    sales = {s.id: s for s in Sale.objects.filter(customer_id=customer_id)}
    payments = {p.id: p for p in CustomerPayment.objects.filter(customer_id=customer_id)}
    returns = {r.id: r for r in SaleReturn.objects.filter(sale__customer_id=customer_id)}
    state = _Replay()
    seen_sales, seen_payments = set(), set()

    def add_sale(sale):
        seen_sales.add(sale.id)
        key = ("sale", sale.id)
        state.add_debt(key, sale.debt_due_date, sale.created_at, sale.debt_amount)
        state.paid[key] += state.reduction[sale.id]

    def remove_sale(sale_id):
        key = ("sale", sale_id)
        released = state.release(debt=key)
        state.debts.pop(key, None)
        return released

    def remove_payment(payment_id):
        key = ("payment", payment_id)
        released = state.release(credit=key)
        state.credits.pop(key, None)
        return released

    for tx in CustomerTransaction.objects.filter(customer_id=customer_id).order_by("id"):
        if tx.type == "sale_debt":
            sale = sales.get(tx.document_id) if tx.document_type == "sale" else None
            if sale is not None and sale.debt_amount > 0 and sale.id not in seen_sales:
                add_sale(sale)
                state.fifo()
        elif tx.type == "payment":
            payment = payments.get(tx.document_id) if tx.document_type == "customer_payment" else None
            if payment is not None and payment.id not in seen_payments:
                seen_payments.add(payment.id)
                state.add_credit(("payment", payment.id), payment.created_at, payment.amount)
                state.fifo()
        elif tx.type == "payment_cancel":
            if tx.document_type == "customer_payment" and tx.document_id in payments:
                seen_payments.add(tx.document_id)
                remove_payment(tx.document_id)
                state.fifo()
        elif tx.type in BALANCE_TYPES:
            if tx.amount < 0:
                state.add_credit(("transaction", tx.id), tx.created_at, -tx.amount)
            elif tx.amount > 0:
                state.add_debt(("transaction", tx.id), timezone.localdate(tx.created_at), tx.created_at, tx.amount)
            state.fifo()
        elif tx.type == "sale_return":
            ret = returns.get(tx.document_id) if tx.document_type == "sale_return" else None
            if ret is None or ret.debt_reduction_amount <= 0:
                continue
            state.reduction[ret.sale_id] += ret.debt_reduction_amount
            key = ("sale", ret.sale_id)
            if key in state.debts:
                state.paid[key] += ret.debt_reduction_amount
                # Eski taqsimot bilan qaytarishda ayrilgan summa yangi taqsimot bilan qarzdan oshib ketsa,
                # ortiqcha to'lov chekdan bo'shatilib boshqa qarzlarga o'tadi.
                excess = state.paid[key] - state.debts[key][1]
                if excess > 0 and state.release(debt=key, limit=excess):
                    state.fifo()
        elif tx.type == "sale_cancel":
            # Jonli kodda taqsimotli chekni bekor qilib bo'lmaydi; yangi taqsimotda unga tushgan kredit qaytadi
            if tx.document_type == "sale" and tx.document_id in sales:
                seen_sales.add(tx.document_id)
                if remove_sale(tx.document_id):
                    state.fifo()

    # Jurnalda izi qolmagan hujjatlar (eski yoki qo'lda kiritilgan ma'lumot) — yakuniy holatiga keltiriladi
    for sale in sales.values():
        key = ("sale", sale.id)
        if sale.status in SALE_ACTIVE_STATUSES and sale.debt_amount > 0 and sale.id not in seen_sales:
            add_sale(sale)
        elif sale.status not in SALE_ACTIVE_STATUSES and key in state.debts:
            remove_sale(sale.id)
    for payment in payments.values():
        if payment.status == "active" and payment.id not in seen_payments:
            seen_payments.add(payment.id)
            state.add_credit(("payment", payment.id), payment.created_at, payment.amount)
        elif payment.status != "active" and ("payment", payment.id) in state.credits:
            remove_payment(payment.id)
    state.fifo()

    DebtAllocation.objects.filter(
        Q(customer_payment__customer_id=customer_id)
        | Q(credit_transaction__customer_id=customer_id)
        | Q(sale__customer_id=customer_id)
        | Q(debt_transaction__customer_id=customer_id)
    ).delete()
    DebtAllocation.objects.bulk_create(
        DebtAllocation(
            customer_payment_id=credit[1] if credit[0] == "payment" else None,
            credit_transaction_id=credit[1] if credit[0] == "transaction" else None,
            sale_id=debt[1] if debt[0] == "sale" else None,
            debt_transaction_id=debt[1] if debt[0] == "transaction" else None,
            amount=amount,
        )
        for credit, debt, amount in state.allocations
    )
    allocated = defaultdict(lambda: ZERO)
    for _, debt, amount in state.allocations:
        if debt[0] == "sale":
            allocated[debt[1]] += amount
    for sale in sales.values():
        paid = state.reduction[sale.id] + allocated[sale.id]
        if sale.debt_paid_amount != paid:
            Sale.objects.filter(pk=sale.pk).update(debt_paid_amount=paid)


def rebuild_all(apps, schema_editor):
    Customer = apps.get_model("customers", "Customer")
    for customer_id in Customer.objects.order_by("id").values_list("id", flat=True):
        rebuild_customer(apps, customer_id)


class Migration(migrations.Migration):

    dependencies = [
        ('customers', '0003_debt_allocation_balance_items'),
    ]

    operations = [
        migrations.RunPython(rebuild_all, migrations.RunPython.noop),
    ]
