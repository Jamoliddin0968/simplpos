"""Ombor: partiyalar, FEFO, qoldiq jurnali, inventarizatsiya, hisobdan chiqarish."""

from dataclasses import dataclass
from decimal import ROUND_HALF_UP, Decimal

from django.db import transaction
from django.db.models import F, Max, Sum
from django.utils import timezone

from apps.catalog.models import Product
from apps.core.exceptions import BusinessError
from apps.core.models import DocumentSequence
from apps.core.utils import ZERO, D, r2, r3

from .models import Batch, BatchStock, Inventory, InventoryItem, Stock, StockMovement, WriteOff

UNIT_COST_STEP = Decimal("0.0001")


def r4(value) -> Decimal:
    """Birlik tannarxi 4 xonagacha yaxlitlanadi (summalar esa `r2` bilan 2 xonada saqlanadi)."""
    return D(value).quantize(UNIT_COST_STEP, rounding=ROUND_HALF_UP)


@dataclass
class DocRef:
    type: str
    id: int
    item_id: int | None = None


def current_stock(product: Product) -> Decimal:
    """Tovarning umumiy qoldig'i bazadan (keshsiz)."""
    return D(Stock.objects.filter(product=product).values_list("quantity", flat=True).first())


def lock_products(product_ids) -> dict[int, Product]:
    """Mahsulotlarni id tartibida bloklaydi (deadlock bo'lmasligi uchun)."""
    ids = sorted(set(product_ids))
    return {p.id: p for p in Product.objects.select_for_update().filter(id__in=ids).order_by("id")}


def _move(
    product: Product, batch: Batch, quantity: Decimal, mtype: str, user, doc: DocRef, *, allow_negative: bool = False
) -> StockMovement:
    """Partiya qoldig'i (BatchStock) va umumiy qoldiqni (Stock) o'zgartiradi, jurnalga yozadi.

    Product oldindan bloklangan bo'lishi kerak (`lock_products`).
    Umumiy qoldiq manfiy bo'lishi mumkin (kirimsiz sotuv). Partiya esa faqat `allow_negative=True`
    bo'lganda (sotuv FEFO'si) manfiyga tushadi; aniq partiyadan chiqim (hisobdan chiqarish,
    ta'minotchiga qaytarish) partiyada bor miqdordan oshmaydi.
    """
    quantity = r3(quantity)
    batch_stock, _ = BatchStock.objects.select_for_update().get_or_create(batch=batch, defaults={"product": product})
    if not allow_negative and quantity < 0 and batch_stock.quantity + quantity < 0:
        raise BusinessError(f"'{product.name}' partiyasida yetarli qoldiq yo'q.")
    stock, _ = Stock.objects.select_for_update().get_or_create(product=product)
    if quantity < 0:
        from apps.sales.models import OfflineStock

        reserved = OfflineStock.objects.filter(
            product=product, lease__active=True
        ).values_list("remaining", flat=True).first()
        if reserved is not None and stock.quantity + quantity < reserved:
            raise BusinessError(f"'{product.name}' qoldig‘i oflayn kassa uchun band.")
    batch_stock.quantity = r3(batch_stock.quantity + quantity)
    batch_stock.save(update_fields=["quantity", "updated_at"])
    stock.quantity = r3(stock.quantity + quantity)
    stock.save(update_fields=["quantity", "updated_at"])
    # Obyektlardagi keshni yangilash: keyingi o'qishlar (product.stock_quantity, batch.remaining_quantity) to'g'ri bo'lsin
    batch.stock = batch_stock
    product.stock = stock
    return StockMovement.objects.create(
        product=product,
        batch=batch,
        type=mtype,
        quantity=quantity,
        balance_after=stock.quantity,
        cost_price=batch.cost_price,
        document_type=doc.type,
        document_id=doc.id,
        document_item_id=doc.item_id,
        user=user,
    )


def add_batch(
    product: Product,
    quantity,
    cost_price,
    *,
    source: str,
    mtype: str,
    user,
    doc: DocRef,
    purchase_item=None,
    batch_number: str = "",
    expiry_date=None,
) -> Batch:
    quantity = r3(quantity)
    if quantity <= 0:
        raise BusinessError("Miqdor musbat bo'lishi kerak.")
    if product.track_expiry and not expiry_date:
        raise BusinessError(f"'{product.name}' uchun yaroqlilik muddati majburiy.")
    # Partiya raqami berilmasa — avtomatik: P-000001, P-000002, ...
    batch_number = (batch_number or "").strip() or DocumentSequence.next("batch")
    batch = Batch.objects.create(
        product=product,
        source=source,
        purchase_item=purchase_item,
        batch_number=batch_number,
        expiry_date=expiry_date,
        cost_price=r4(cost_price),
        initial_quantity=quantity,
        received_at=timezone.now(),
    )
    _move(product, batch, quantity, mtype, user, doc)
    settle_negative_batches(product, user=user, doc=doc)
    return batch


def settle_negative_batches(product: Product, *, user, doc: DocRef) -> None:
    """Manfiy (kirimsiz sotilgan) partiyalarni musbat partiyalar hisobidan FEFO tartibida yopadi.

    Umumiy qoldiq o'zgarmaydi — faqat miqdor musbat partiyadan manfiy partiyaga o'tadi.
    Shunday qilib bir tovarda manfiy va musbat partiya yonma-yon qolmaydi: partiyalar ro'yxati,
    muddati yaqin tovarlar va tannarxdagi qiymat bor tovarni oshirib ko'rsatmaydi.

    Qoldiqni oshiradigan har bir hujjat oxirida chaqiriladi (kirim, chekni bekor qilish, qaytarish).
    Hujjatning barcha qatorlari partiyalarga qaytgandan keyin chaqirilishi kerak — aks holda
    hali o'z partiyasiga qaytmagan miqdor boshqa partiyaga o'tib ketadi.
    """
    negatives = list(
        BatchStock.objects.select_for_update()
        .filter(product=product, quantity__lt=0)
        .select_related("batch")
        .order_by("batch__received_at", "batch_id")
    )
    if not negatives:
        return
    sources = fefo_batches(product)
    for bs in negatives:
        need = -bs.quantity
        for src in sources:
            if need <= 0:
                break
            part = min(src.remaining_quantity, need)
            if part <= 0:
                continue
            _move(product, src, -part, StockMovement.Type.NEGATIVE_SETTLE, user, doc)
            _move(product, bs.batch, part, StockMovement.Type.NEGATIVE_SETTLE, user, doc)
            need -= part


def _overdraft_batch(product: Product) -> Batch:
    """Qoldiq yetmaganda yetishmagan qism yoziladigan partiya.

    Avval ochiq manfiy partiya, bo'lmasa eng oxirgi kirim partiyasi; tovar umuman kirim
    qilinmagan bo'lsa — oxirgi tannarx bilan yangi "Kirimsiz sotuv" partiyasi ochiladi.
    """
    bs = (
        BatchStock.objects.select_for_update()
        .filter(product=product, quantity__lt=0)
        .select_related("batch")
        .order_by("batch__received_at", "batch_id")
        .first()
    )
    if bs is not None:
        bs.batch.stock = bs
        return bs.batch
    batch = product.batches.order_by("-received_at", "-id").first()
    if batch is not None:
        return Batch.objects.select_for_update().get(pk=batch.pk)
    return Batch.objects.create(
        product=product,
        source=Batch.Source.NO_RECEIPT,
        batch_number=DocumentSequence.next("batch"),
        cost_price=r4(product.last_cost_price),
        initial_quantity=ZERO,
        received_at=timezone.now(),
    )


def fefo_batches(product: Product) -> list[Batch]:
    """Qoldig'i bor partiyalar FEFO tartibida (muddati yaqini birinchi); partiya qoldiqlari bloklanadi."""
    rows = (
        BatchStock.objects.select_for_update()
        .filter(product=product, quantity__gt=0)
        .select_related("batch")
        .order_by(F("batch__expiry_date").asc(nulls_last=True), "batch__received_at", "batch_id")
    )
    batches = []
    for bs in rows:
        bs.batch.stock = bs
        batches.append(bs.batch)
    return batches


def deduct_fefo(product: Product, quantity, *, mtype: str, user, doc: DocRef) -> list[tuple[Batch, Decimal]]:
    """FEFO bo'yicha ayiradi. Qaytaradi: [(partiya, olingan miqdor), ...].

    Qoldiq yetmasa ham to'xtamaydi (kirim qilinmasdan sotish mumkin): yetishmagan qism
    `_overdraft_batch()` partiyasiga manfiy qilib yoziladi va keyingi kirim bilan yopiladi.
    """
    need = r3(quantity)
    if need <= 0:
        raise BusinessError("Miqdor musbat bo'lishi kerak.")
    taken: list[tuple[Batch, Decimal]] = []
    for batch in fefo_batches(product):
        if need <= 0:
            break
        part = min(batch.remaining_quantity, need)
        _move(product, batch, -part, mtype, user, doc)
        taken.append((batch, part))
        need -= part
    if need > 0:
        batch = _overdraft_batch(product)
        _move(product, batch, -need, mtype, user, doc, allow_negative=True)
        for i, (b, part) in enumerate(taken):
            if b.pk == batch.pk:  # FEFO'da nolgacha olingan partiyaning o'zi bo'lsa — bitta qatorga qo'shamiz
                taken[i] = (batch, part + need)
                break
        else:
            taken.append((batch, need))
    return taken


def deduct_from_batch(product: Product, batch: Batch, quantity, *, mtype: str, user, doc: DocRef):
    """Aniq partiyadan chiqim (hisobdan chiqarish, ta'minotchiga qaytarish): partiyada bor miqdordan oshmaydi.

    Product oldindan bloklangan bo'lishi kerak (`lock_products`).
    """
    return _move(product, batch, -r3(quantity), mtype, user, doc)


def return_to_batch(product: Product, batch: Batch, quantity, *, mtype: str, user, doc: DocRef):
    batch = Batch.objects.select_for_update().get(pk=batch.pk)
    return _move(product, batch, r3(quantity), mtype, user, doc)


# ---------------- Hisobdan chiqarish ----------------


@transaction.atomic
def approve_write_off(write_off: WriteOff, user) -> WriteOff:
    wo = WriteOff.objects.select_for_update().get(pk=write_off.pk)
    if wo.status != WriteOff.Status.DRAFT:
        raise BusinessError("Faqat qoralama holatidagi hujjat tasdiqlanadi.")
    items = list(wo.items.select_related("batch"))
    if not items:
        raise BusinessError("Hujjatda qator yo'q.")
    products = lock_products([i.product_id for i in items])
    total = ZERO
    for item in items:
        if item.batch.product_id != item.product_id:
            raise BusinessError("Partiya boshqa tovarga tegishli.")
        product = products[item.product_id]
        batch = Batch.objects.select_for_update().get(pk=item.batch_id)
        item.cost_price = batch.cost_price
        item.total = r2(item.quantity * batch.cost_price)
        item.save(update_fields=["cost_price", "total"])
        deduct_from_batch(product, batch, item.quantity, mtype=StockMovement.Type.WRITE_OFF, user=user,
                          doc=DocRef("write_off", wo.id, item.id))
        total += item.total
    wo.status = WriteOff.Status.APPROVED
    wo.approved_by = user
    wo.approved_at = timezone.now()
    wo.total_amount = r2(total)
    wo.save()
    return wo


@transaction.atomic
def lock_draft_write_off(write_off: WriteOff, message="Faqat qoralama tahrirlanadi.") -> WriteOff:
    """Qoralama hujjatni bloklab qayta o'qiydi. Bloksiz nusxa bilan saqlash parallel `approve_write_off`
    tugashini kutib, tasdiqlangan hujjat ustidan yozib yuborardi (holat yoki qatorlar)."""
    wo = WriteOff.objects.select_for_update().get(pk=write_off.pk)
    if wo.status != WriteOff.Status.DRAFT:
        raise BusinessError(message)
    return wo


@transaction.atomic
def cancel_write_off(write_off: WriteOff, user) -> WriteOff:
    wo = lock_draft_write_off(write_off, "Faqat qoralama bekor qilinadi.")
    wo.status = WriteOff.Status.CANCELLED
    wo.save(update_fields=["status", "updated_at"])
    return wo


# ---------------- Inventarizatsiya ----------------


@transaction.atomic
def create_inventory(*, user, responsible_user, category=None, note="") -> Inventory:
    return Inventory.objects.create(
        number=DocumentSequence.next("inventory"),
        category=category,
        responsible_user=responsible_user,
        created_by=user,
        note=note,
    )


@transaction.atomic
def start_inventory(inventory: Inventory) -> Inventory:
    """Kutilgan qoldiq snapshot'ini oladi. Muddatli tovarlar partiya bo'yicha, qolganlari umumiy sanaladi."""
    inv = Inventory.objects.select_for_update().get(pk=inventory.pk)
    if inv.status != Inventory.Status.DRAFT:
        raise BusinessError("Inventarizatsiya allaqachon boshlangan.")
    products = Product.objects.filter(is_active=True)
    if inv.category_id:
        products = products.filter(category_id__in=inv.category.descendant_ids())
    products = lock_products(products.values_list("id", flat=True))
    lines = []
    for p in products.values():
        if p.track_expiry:
            # Manfiy partiyalar ham sanaladi — sanash natijasi ularni tuzatadi
            for b in p.batches.exclude(stock__quantity=0).filter(stock__isnull=False).select_related("stock"):
                lines.append(InventoryItem(inventory=inv, product=p, batch=b, expected_quantity=b.remaining_quantity, cost_price=b.cost_price))
        else:
            lines.append(InventoryItem(inventory=inv, product=p, expected_quantity=p.stock_quantity, cost_price=p.last_cost_price))
    InventoryItem.objects.bulk_create(lines)
    inv.status = Inventory.Status.COUNTING
    inv.started_at = timezone.now()
    inv.save()
    return inv


@transaction.atomic
def save_inventory_counts(inventory: Inventory, counts) -> None:
    inv = Inventory.objects.select_for_update().get(pk=inventory.pk)
    if inv.status != Inventory.Status.COUNTING:
        raise BusinessError("Inventarizatsiya sanash holatida emas.")
    items = {
        item.pk: item
        for item in inv.items.filter(pk__in=[row["id"] for row in counts])
    }
    lock_products([item.product_id for item in items.values()])
    for row in counts:
        item = items.get(row["id"])
        if item is None:
            continue
        item.actual_quantity = row.get("actual_quantity")
        item.counted_expected_quantity = item.counted_movement_id = None
        item.difference = item.difference_amount = None
        if item.actual_quantity is not None:
            if item.batch_id:
                stock = BatchStock.objects.filter(batch_id=item.batch_id)
            else:
                stock = Stock.objects.filter(product_id=item.product_id)
            item.counted_expected_quantity = D(stock.values_list("quantity", flat=True).first())
            item.counted_movement_id = (
                StockMovement.objects.filter(product_id=item.product_id).aggregate(last=Max("id"))["last"] or 0
            )
            item.difference = r3(item.actual_quantity - item.counted_expected_quantity)
            item.difference_amount = r2(item.difference * item.cost_price)
        item.save(update_fields=[
            "actual_quantity", "counted_expected_quantity", "counted_movement_id", "difference", "difference_amount",
        ])


def _inventory_difference(item: InventoryItem, inv: Inventory) -> Decimal:
    movements = StockMovement.objects.filter(product_id=item.product_id)
    if item.batch_id:
        movements = movements.filter(batch_id=item.batch_id)
    if item.counted_expected_quantity is None or item.counted_movement_id is None:
        # Old counts have no reliable movement cutoff. They remain usable when
        # stock has stayed unchanged since the original snapshot.
        if movements.filter(created_at__gte=inv.started_at).exists():
            raise BusinessError("Qoldiq o‘zgargan. Sanalgan miqdorni qayta tekshiring va saqlang.")
        return r3(item.actual_quantity - item.expected_quantity)
    # Ordinary sales and receipts after counting must stay in stock. A second
    # inventory can already have reconciled the same discrepancy, so account for
    # its correction before applying this count.
    corrections = movements.filter(
        id__gt=item.counted_movement_id, document_type="inventory",
    ).exclude(document_id=inv.pk).aggregate(total=Sum("quantity"))["total"]
    return r3(item.actual_quantity - item.counted_expected_quantity - D(corrections))


@transaction.atomic
def cancel_inventory(inventory: Inventory) -> Inventory:
    inv = Inventory.objects.select_for_update().get(pk=inventory.pk)
    if inv.status in (Inventory.Status.COMPLETED, Inventory.Status.CANCELLED):
        raise BusinessError("Yakunlangan inventarizatsiyani bekor qilib bo'lmaydi.")
    inv.status = Inventory.Status.CANCELLED
    inv.save(update_fields=["status", "updated_at"])
    return inv


@transaction.atomic
def complete_inventory(inventory: Inventory, user) -> Inventory:
    inv = Inventory.objects.select_for_update().get(pk=inventory.pk)
    if inv.status != Inventory.Status.COUNTING:
        raise BusinessError("Faqat sanalayotgan inventarizatsiya yakunlanadi.")
    items = list(inv.items.filter(actual_quantity__isnull=False))
    products = lock_products([i.product_id for i in items])
    shortage = surplus = ZERO
    for item in items:
        product = products[item.product_id]
        diff = _inventory_difference(item, inv)
        item.difference = diff
        item.difference_amount = r2(diff * item.cost_price)
        item.save(update_fields=["difference", "difference_amount"])
        if diff == 0:
            continue
        doc = DocRef("inventory", inv.id, item.id)
        if diff < 0:
            shortage += -item.difference_amount
            if item.batch_id:
                _move(product, Batch.objects.select_for_update().get(pk=item.batch_id), diff, StockMovement.Type.INVENTORY, user, doc)
            else:
                deduct_fefo(product, -diff, mtype=StockMovement.Type.INVENTORY, user=user, doc=doc)
        else:
            surplus += item.difference_amount
            # Partiya qatorida sanalgan miqdor shu partiyaning haqiqiy qoldig'i — manfiy partiyalar yopilmaydi
            if item.batch_id:
                _move(product, Batch.objects.select_for_update().get(pk=item.batch_id), diff, StockMovement.Type.INVENTORY, user, doc)
            else:
                add_batch(
                    product, diff, product.last_cost_price,
                    source=Batch.Source.INVENTORY_SURPLUS, mtype=StockMovement.Type.INVENTORY, user=user, doc=doc,
                    expiry_date=None if not product.track_expiry else timezone.localdate(),
                )
    inv.status = Inventory.Status.COMPLETED
    inv.completed_at = timezone.now()
    inv.shortage_amount = r2(shortage)
    inv.surplus_amount = r2(surplus)
    inv.save()
    return inv
