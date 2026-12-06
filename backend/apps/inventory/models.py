from django.db import models
from django.db.models import Q

from apps.core.models import CreatedModel, TimeStampedModel, money, qty, user_fk
from apps.core.utils import ZERO


class Batch(TimeStampedModel):
    class Source(models.TextChoices):
        PURCHASE = "purchase", "Kirim"
        INVENTORY_SURPLUS = "inventory_surplus", "Inventarizatsiya ortiqchasi"
        # Tovar hech qachon kirim qilinmagan holda sotilganda ochiladigan partiya (qoldig'i manfiy bo'ladi)
        NO_RECEIPT = "no_receipt", "Kirimsiz sotuv"

    product = models.ForeignKey("catalog.Product", on_delete=models.PROTECT, related_name="batches")
    source = models.CharField(max_length=20, choices=Source.choices)
    purchase_item = models.OneToOneField(
        "suppliers.PurchaseItem", on_delete=models.PROTECT, null=True, blank=True, related_name="batch"
    )
    batch_number = models.CharField(max_length=50, blank=True)
    expiry_date = models.DateField(null=True, blank=True)
    # Asosiy birlik tannarxi — 4 xona aniqlikda: qadoq narxini birlikka bo'lganda qoldiq yo'qolmasin
    # (10000 / 3 = 3333.3333; 3 dona × 3333.3333 → 10000.00). Summalar (total, amount) 2 xonada qoladi.
    cost_price = money(max_digits=16, decimal_places=4)
    initial_quantity = qty()
    received_at = models.DateTimeField()

    class Meta:
        ordering = ["product_id", "expiry_date", "received_at"]
        verbose_name_plural = "batches"
        indexes = [models.Index(fields=["product", "expiry_date", "received_at"], name="batch_fefo_idx")]

    def __str__(self):
        return f"{self.product} #{self.pk} ({self.remaining_quantity})"

    @property
    def remaining_quantity(self):
        """Partiya qoldig'i — `BatchStock` modelidan."""
        stock = getattr(self, "stock", None)
        return stock.quantity if stock is not None else ZERO


class Stock(models.Model):
    """Umumiy qoldiq: har bir tovar uchun bitta qator (barcha partiyalar yig'indisi).

    Faqat `inventory.services._move()` orqali o'zgaradi — har doim `BatchStock` bilan birga.
    Manfiy bo'lishi mumkin: tovar kirim qilinmasdan sotilsa (keyingi kirim bilan yopiladi).
    """

    product = models.OneToOneField("catalog.Product", on_delete=models.CASCADE, related_name="stock")
    quantity = qty()
    updated_at = models.DateTimeField(auto_now=True)

    def __str__(self):
        return f"{self.product}: {self.quantity}"


class BatchStock(models.Model):
    """Partiya bo'yicha qoldiq: har bir partiya uchun bitta qator.

    Faqat sotuv (FEFO) qoldiqdan ko'p bo'lganda manfiy bo'ladi; keyingi kirim uni yopadi.
    """

    batch = models.OneToOneField(Batch, on_delete=models.CASCADE, related_name="stock")
    product = models.ForeignKey("catalog.Product", on_delete=models.CASCADE, related_name="batch_stocks")
    quantity = qty()
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        indexes = [models.Index(fields=["product", "quantity"], name="batch_stock_product_idx")]

    def __str__(self):
        return f"{self.batch}: {self.quantity}"


class StockMovement(CreatedModel):
    class Type(models.TextChoices):
        PURCHASE = "purchase", "Kirim"
        SALE = "sale", "Sotuv"
        SALE_CANCEL = "sale_cancel", "Sotuv bekor qilindi"
        SALE_RETURN = "sale_return", "Mijoz qaytardi"
        SUPPLIER_RETURN = "supplier_return", "Ta'minotchiga qaytarildi"
        INVENTORY = "inventory", "Inventarizatsiya"
        WRITE_OFF = "write_off", "Hisobdan chiqarish"
        # Manfiy partiya musbat partiya hisobidan yopiladi: musbatdan − , manfiyga + (umumiy qoldiq o'zgarmaydi)
        NEGATIVE_SETTLE = "negative_settle", "Manfiy qoldiq yopildi"

    class Status(models.TextChoices):
        DONE = "done", "Bajarildi"
        # Hujjat bekor qilingan: qoldiq teskari harakat bilan qaytarilgan (masalan, "Sotuv bekor qilindi")
        CANCELLED = "cancelled", "Bekor qilingan"

    product = models.ForeignKey("catalog.Product", on_delete=models.PROTECT, related_name="movements")
    batch = models.ForeignKey(Batch, on_delete=models.PROTECT, related_name="movements")
    type = models.CharField(max_length=20, choices=Type.choices)
    status = models.CharField(max_length=10, choices=Status.choices, default=Status.DONE, db_index=True)
    quantity = qty()  # + kirim, − chiqim (asosiy birlikda)
    balance_after = qty()
    cost_price = money(max_digits=16, decimal_places=4)  # partiyadan nusxa (birlik tannarxi)
    document_type = models.CharField(max_length=30)
    document_id = models.BigIntegerField()
    document_item_id = models.BigIntegerField(null=True, blank=True)
    user = user_fk()

    class Meta:
        ordering = ["-id"]
        indexes = [
            models.Index(fields=["product", "created_at"]),
            models.Index(fields=["document_type", "document_id"]),
        ]


class Inventory(TimeStampedModel):
    class Status(models.TextChoices):
        DRAFT = "draft", "Qoralama"
        COUNTING = "counting", "Sanalmoqda"
        COMPLETED = "completed", "Yakunlangan"
        CANCELLED = "cancelled", "Bekor qilingan"

    number = models.CharField(max_length=30, unique=True)
    status = models.CharField(max_length=10, choices=Status.choices, default=Status.DRAFT)
    category = models.ForeignKey("catalog.Category", on_delete=models.PROTECT, null=True, blank=True, related_name="+")
    responsible_user = user_fk()
    started_at = models.DateTimeField(null=True, blank=True)
    completed_at = models.DateTimeField(null=True, blank=True)
    shortage_amount = money()
    surplus_amount = money()
    created_by = user_fk()
    note = models.TextField(blank=True)

    class Meta:
        ordering = ["-id"]
        verbose_name_plural = "inventories"

    def __str__(self):
        return self.number


class InventoryItem(models.Model):
    inventory = models.ForeignKey(Inventory, on_delete=models.CASCADE, related_name="items")
    product = models.ForeignKey("catalog.Product", on_delete=models.PROTECT, related_name="+")
    batch = models.ForeignKey(Batch, on_delete=models.PROTECT, null=True, blank=True, related_name="+")
    expected_quantity = qty()
    actual_quantity = qty(null=True, blank=True)
    # Stock and movement cutoff captured atomically when the counted amount is saved.
    counted_expected_quantity = qty(null=True, blank=True)
    counted_movement_id = models.BigIntegerField(null=True, blank=True)
    difference = qty(null=True, blank=True)
    cost_price = money(max_digits=16, decimal_places=4)  # birlik tannarxi
    difference_amount = money(null=True, blank=True)

    class Meta:
        # NULL bazada bir-biriga teng emas, shuning uchun partiyasiz qator uchun alohida cheklov kerak
        constraints = [
            models.UniqueConstraint(
                fields=["inventory", "product", "batch"], condition=Q(batch__isnull=False), name="uniq_inventory_line"
            ),
            models.UniqueConstraint(
                fields=["inventory", "product"], condition=Q(batch__isnull=True), name="uniq_inventory_line_no_batch"
            ),
        ]


class WriteOff(TimeStampedModel):
    class Reason(models.TextChoices):
        EXPIRED = "expired", "Muddati o'tgan"
        DAMAGED = "damaged", "Buzilgan"
        LOST = "lost", "Yo'qolgan"
        INTERNAL_USE = "internal_use", "Ichki ehtiyoj"
        OTHER = "other", "Boshqa"

    class Status(models.TextChoices):
        DRAFT = "draft", "Qoralama"
        APPROVED = "approved", "Tasdiqlangan"
        CANCELLED = "cancelled", "Bekor qilingan"

    number = models.CharField(max_length=30, unique=True)
    reason = models.CharField(max_length=15, choices=Reason.choices)
    status = models.CharField(max_length=10, choices=Status.choices, default=Status.DRAFT)
    total_amount = money()
    created_by = user_fk()
    approved_by = user_fk(null=True)
    approved_at = models.DateTimeField(null=True, blank=True)
    note = models.TextField(blank=True)

    class Meta:
        ordering = ["-id"]

    def __str__(self):
        return self.number


class WriteOffItem(models.Model):
    write_off = models.ForeignKey(WriteOff, on_delete=models.CASCADE, related_name="items")
    product = models.ForeignKey("catalog.Product", on_delete=models.PROTECT, related_name="+")
    batch = models.ForeignKey(Batch, on_delete=models.PROTECT, related_name="+")
    quantity = qty()
    cost_price = money(max_digits=16, decimal_places=4)  # birlik tannarxi
    total = money()

    class Meta:
        constraints = [models.CheckConstraint(condition=Q(quantity__gt=0), name="write_off_qty_positive")]
