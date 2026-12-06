"""Ta'minot: kirimni qabul qilish, to'lov, qaytarish, hisob jurnali."""

from decimal import Decimal

from django.db import transaction
from django.db.models import Sum
from django.utils import timezone

from apps.cashbox.services import lock_open_shift, require_cashier
from apps.catalog.models import PriceHistory, PriceType
from apps.catalog.services import set_price
from apps.core.exceptions import BusinessError
from apps.core.models import DocumentSequence
from apps.core.utils import ZERO, D, r2, r3
from apps.inventory.models import Batch, StockMovement
from apps.inventory.services import DocRef, add_batch, deduct_from_batch, lock_products

from .models import Purchase, Supplier, SupplierPayment, SupplierReturn, SupplierTransaction


def post_transaction(supplier: Supplier, ttype, amount, *, user, doc_type="", doc_id=None, note=""):
    amount = r2(amount)
    supplier.debt_balance = r2(supplier.debt_balance + amount)
    supplier.save(update_fields=["debt_balance", "updated_at"])
    return SupplierTransaction.objects.create(
        supplier=supplier, type=ttype, amount=amount, balance_after=supplier.debt_balance,
        document_type=doc_type, document_id=doc_id, user=user, note=note,
    )


def lock_supplier(pk) -> Supplier:
    return Supplier.objects.select_for_update().get(pk=pk)


def recalc_purchase(purchase: Purchase):
    for item in purchase.items.select_related("package"):
        item.base_quantity = r3(item.quantity * item.package.ratio)
        item.total = r2(item.quantity * item.cost_price)
        item.save(update_fields=["base_quantity", "total"])
    purchase.total_amount = r2(D(purchase.items.aggregate(s=Sum("total"))["s"]))
    purchase.save(update_fields=["total_amount", "updated_at"])


@transaction.atomic
def receive_purchase(purchase: Purchase, user) -> Purchase:
    purchase = Purchase.objects.select_for_update().get(pk=purchase.pk)
    if purchase.status != Purchase.Status.DRAFT:
        raise BusinessError("Faqat qoralama kirim qabul qilinadi.")
    if not purchase.items.exists():
        raise BusinessError("Kirimda qator yo'q.")
    recalc_purchase(purchase)
    items = list(purchase.items.select_related("package", "product").order_by("id"))
    products = lock_products([i.product_id for i in items])
    retail = PriceType.default()
    for item in items:
        if item.package.product_id != item.product_id:
            raise BusinessError("Qadoq boshqa tovarga tegishli.")
        product = products[item.product_id]
        base_cost = r2(item.cost_price / item.package.ratio)
        batch = add_batch(
            product, item.base_quantity, base_cost,
            source=Batch.Source.PURCHASE, mtype=StockMovement.Type.PURCHASE, user=user,
            doc=DocRef("purchase", purchase.id, item.id), purchase_item=item,
            batch_number=item.batch_number, expiry_date=item.expiry_date,
        )
        if item.batch_number != batch.batch_number:  # avtomatik raqam kirim hujjatida ham ko'rinsin
            item.batch_number = batch.batch_number
            item.save(update_fields=["batch_number"])
        product.last_cost_price = base_cost
        product.save(update_fields=["last_cost_price", "updated_at"])
        if item.new_retail_price is not None:
            set_price(
                product.base_package, retail, item.new_retail_price, user=user,
                source=PriceHistory.Source.PURCHASE, purchase=purchase,
            )
    purchase.status = Purchase.Status.RECEIVED
    purchase.received_by = user
    purchase.received_at = timezone.now()
    purchase.save()
    supplier = lock_supplier(purchase.supplier_id)
    post_transaction(supplier, SupplierTransaction.Type.PURCHASE, purchase.total_amount, user=user, doc_type="purchase", doc_id=purchase.id)
    return purchase


@transaction.atomic
def lock_draft_purchase(purchase: Purchase, message="Faqat qoralama kirim tahrirlanadi.") -> Purchase:
    """Qoralama kirimni bloklab qayta o'qiydi. Bloksiz nusxa bilan saqlash parallel `receive`
    natijasini (holat, qabul qilgan) qoralamaga qaytarib yuborardi."""
    purchase = Purchase.objects.select_for_update().get(pk=purchase.pk)
    if purchase.status != Purchase.Status.DRAFT:
        raise BusinessError(message)
    return purchase


@transaction.atomic
def cancel_purchase(purchase: Purchase, user) -> Purchase:
    """Qoralamani bekor qilish. Qabul qilingan kirim uchun — ta'minotchiga qaytarish qiling."""
    purchase = lock_draft_purchase(purchase, "Qabul qilingan kirimni bekor qilib bo'lmaydi — ta'minotchiga qaytarish qiling.")
    purchase.status = Purchase.Status.CANCELLED
    purchase.save(update_fields=["status", "updated_at"])
    return purchase


@transaction.atomic
def lock_draft_return(sr: SupplierReturn, message="Faqat qoralama tahrirlanadi.") -> SupplierReturn:
    """Qoralama qaytarishni bloklab qayta o'qiydi (yakunlangan hujjat qoralamaga qaytib, ikkinchi marta
    yakunlanmasligi uchun)."""
    sr = SupplierReturn.objects.select_for_update().get(pk=sr.pk)
    if sr.status != SupplierReturn.Status.DRAFT:
        raise BusinessError(message)
    return sr


@transaction.atomic
def cancel_supplier_return(sr: SupplierReturn, user) -> SupplierReturn:
    sr = lock_draft_return(sr, "Faqat qoralama bekor qilinadi.")
    sr.status = SupplierReturn.Status.CANCELLED
    sr.save(update_fields=["status", "updated_at"])
    return sr


@transaction.atomic
def adjust_balance(supplier: Supplier, amount, *, user, note, opening=False) -> SupplierTransaction:
    if r2(amount) == 0:
        raise BusinessError("Tuzatish summasi nol bo'lmasligi kerak.")
    supplier = lock_supplier(supplier.pk)
    if opening and supplier.transactions.filter(type=SupplierTransaction.Type.OPENING_BALANCE).exists():
        raise BusinessError("Boshlang'ich qoldiq allaqachon kiritilgan. O'zgartirish uchun tuzatish kiriting.")
    ttype = SupplierTransaction.Type.OPENING_BALANCE if opening else SupplierTransaction.Type.ADJUSTMENT
    return post_transaction(supplier, ttype, amount, user=user, note=note)


@transaction.atomic
def pay_supplier(supplier: Supplier, *, payment_method, amount, user, purchase=None, shift=None, note="") -> SupplierPayment:
    amount = r2(amount)
    if amount <= 0:
        raise BusinessError("Summa musbat bo'lishi kerak.")
    if purchase is not None:
        # Qabul qilingan kirim holati boshqa o'zgarmaydi, shuning uchun bloklash shart emas
        purchase = Purchase.objects.get(pk=purchase.pk)
        if purchase.supplier_id != supplier.id:
            raise BusinessError("Kirim boshqa ta'minotchiga tegishli.")
        if purchase.status != Purchase.Status.RECEIVED:
            raise BusinessError("To'lov faqat qabul qilingan kirimga bog'lanadi.")
    if shift is not None:
        # Naqd to'lov smena kassasidan chiqadi — faqat smenaning hozirgi kassiri yozadi, aks holda
        # boshqa kassirning Z-hisobotida kamomad chiqadi. Smenasiz (back-office) to'lov ruxsat etiladi.
        shift = lock_open_shift(shift.pk)
        require_cashier(shift, user)
    supplier = lock_supplier(supplier.pk)
    payment = SupplierPayment.objects.create(
        number=DocumentSequence.next("supplier_payment"),
        supplier=supplier, purchase=purchase, payment_method=payment_method, shift=shift,
        amount=amount, paid_by=user, note=note,
    )
    post_transaction(supplier, SupplierTransaction.Type.PAYMENT, -amount, user=user, doc_type="supplier_payment", doc_id=payment.id)
    return payment


@transaction.atomic
def cancel_supplier_payment(payment: SupplierPayment, user, reason="") -> SupplierPayment:
    if payment.shift_id is not None:
        lock_open_shift(payment.shift_id)
    payment = SupplierPayment.objects.select_for_update().get(pk=payment.pk)
    if payment.status != SupplierPayment.Status.ACTIVE:
        raise BusinessError("To'lov allaqachon bekor qilingan.")
    payment.status = SupplierPayment.Status.CANCELLED
    payment.save(update_fields=["status", "updated_at"])
    supplier = lock_supplier(payment.supplier_id)
    post_transaction(supplier, SupplierTransaction.Type.PAYMENT_CANCEL, payment.amount, user=user, doc_type="supplier_payment", doc_id=payment.id, note=reason)
    return payment


def check_return_batch(batch: Batch, *, product_id, supplier_id, purchase_id=None) -> None:
    """Ta'minotchiga faqat undan kirim qilingan partiya qaytariladi (boshqa ta'minotchi, inventarizatsiya
    ortiqchasi yoki kirimsiz sotuv partiyasi qaytarilsa, ta'minotchi qarzi asossiz kamayadi)."""
    if batch.product_id != product_id:
        raise BusinessError("Partiya tanlangan tovarga tegishli emas.")
    purchase_item = batch.purchase_item if batch.source == Batch.Source.PURCHASE else None
    if purchase_item is None or purchase_item.purchase.supplier_id != supplier_id:
        raise BusinessError(f"#{batch.id} partiya bu ta'minotchidan kirim qilinmagan.")
    if purchase_id is not None and purchase_item.purchase_id != purchase_id:
        raise BusinessError(f"#{batch.id} partiya tanlangan kirimga tegishli emas.")


@transaction.atomic
def complete_supplier_return(sr: SupplierReturn, user) -> SupplierReturn:
    sr = SupplierReturn.objects.select_for_update().get(pk=sr.pk)
    if sr.status != SupplierReturn.Status.DRAFT:
        raise BusinessError("Faqat qoralama yakunlanadi.")
    items = list(sr.items.select_related("batch__purchase_item__purchase"))
    if not items:
        raise BusinessError("Hujjatda qator yo'q.")
    if sr.purchase_id is not None:
        purchase = Purchase.objects.get(pk=sr.purchase_id)
        if purchase.supplier_id != sr.supplier_id or purchase.status != Purchase.Status.RECEIVED:
            raise BusinessError("Kirim bu ta'minotchiga tegishli emas yoki qabul qilinmagan.")
    products = lock_products([i.product_id for i in items])
    total = ZERO
    for item in items:
        check_return_batch(item.batch, product_id=item.product_id, supplier_id=sr.supplier_id, purchase_id=sr.purchase_id)
        batch = Batch.objects.select_for_update().get(pk=item.batch_id)
        item.cost_price = batch.cost_price
        item.total = r2(item.base_quantity * batch.cost_price)
        item.save(update_fields=["cost_price", "total"])
        deduct_from_batch(products[item.product_id], batch, item.base_quantity, mtype=StockMovement.Type.SUPPLIER_RETURN,
                          user=user, doc=DocRef("supplier_return", sr.id, item.id))
        total += item.total
    sr.total_amount = r2(total)
    sr.status = SupplierReturn.Status.COMPLETED
    sr.completed_at = timezone.now()
    sr.save()
    supplier = lock_supplier(sr.supplier_id)
    post_transaction(supplier, SupplierTransaction.Type.RETURN, -sr.total_amount, user=user, doc_type="supplier_return", doc_id=sr.id)
    return sr


def statement(supplier: Supplier, date_from=None, date_to=None) -> dict:
    qs = supplier.transactions.all()
    opening = ZERO
    if date_from:
        opening = D(qs.filter(created_at__date__lt=date_from).aggregate(s=Sum("amount"))["s"])
        qs = qs.filter(created_at__date__gte=date_from)
    if date_to:
        qs = qs.filter(created_at__date__lte=date_to)
    rows = list(qs.values("id", "created_at", "type", "amount", "balance_after", "document_type", "document_id", "note"))
    debit = sum((r["amount"] for r in rows if r["amount"] > 0), Decimal("0"))
    credit = sum((-r["amount"] for r in rows if r["amount"] < 0), Decimal("0"))
    return {"opening_balance": opening, "debit": debit, "credit": credit, "closing_balance": opening + debit - credit, "rows": rows}
