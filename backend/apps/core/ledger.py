"""Kontragent (mijoz, ta'minotchi) hisob jurnalining umumiy mexanikasi.

Kontragent modelida `debt_balance` va `updated_at` maydonlari, jurnal modelida esa kontragentga FK,
`type` (ADJUSTMENT va OPENING_BALANCE turlari bilan), `amount`, `balance_after`, `document_type`,
`document_id`, `user`, `note`, `created_at` maydonlari bo'lishi kerak. Balans belgisi (kim kimga
qarzdor) va qo'shimcha ishlar (masalan, mijoz uchun FIFO taqsimot) chaqiruvchi servisda qoladi.
"""

from decimal import Decimal

from django.db import transaction
from django.db.models import Model, Sum

from .exceptions import BusinessError
from .utils import ZERO, D, r2


class Ledger:
    def __init__(self, party_model: type[Model], transaction_model: type[Model], party_field: str):
        self.party_model = party_model
        self.transaction_model = transaction_model
        self.party_field = party_field

    def lock(self, pk):
        return self.party_model.objects.select_for_update().get(pk=pk)

    def post(self, party, ttype, amount, *, user, doc_type="", doc_id=None, note=""):
        """Balansni o'zgartiradi va jurnalga yozadi. Kontragent bloklangan bo'lishi kerak."""
        amount = r2(amount)
        party.debt_balance = r2(party.debt_balance + amount)
        party.save(update_fields=["debt_balance", "updated_at"])
        return self.transaction_model.objects.create(
            **{self.party_field: party},
            type=ttype,
            amount=amount,
            balance_after=party.debt_balance,
            document_type=doc_type,
            document_id=doc_id,
            user=user,
            note=note,
        )

    @transaction.atomic
    def adjust(self, party, amount, *, user, note, opening=False):
        """Qo'lda tuzatish yoki boshlang'ich qoldiq (bir marta). Bloklangan kontragent va yozuvni qaytaradi."""
        if r2(amount) == 0:
            raise BusinessError("Tuzatish summasi nol bo'lmasligi kerak.")
        party = self.lock(party.pk)
        types = self.transaction_model.Type
        if opening and self.transaction_model.objects.filter(
            **{self.party_field: party}, type=types.OPENING_BALANCE
        ).exists():
            raise BusinessError("Boshlang'ich qoldiq allaqachon kiritilgan. O'zgartirish uchun tuzatish kiriting.")
        ttype = types.OPENING_BALANCE if opening else types.ADJUSTMENT
        return party, self.post(party, ttype, amount, user=user, note=note)

    def statement(self, party, date_from=None, date_to=None) -> dict:
        """Akt-sverka: davr boshidagi qoldiq, debet/kredit aylanmasi va jurnal qatorlari."""
        qs = self.transaction_model.objects.filter(**{self.party_field: party})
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
