from django.db import models
from django.db.models import Q

from apps.core.models import CreatedModel, TimeStampedModel, money, qty, user_fk


class Batch(TimeStampedModel):
    class Source(models.TextChoices):
        PURCHASE = "purchase", "Kirim"
        INVENTORY_SURPLUS = "inventory_surplus", "Inventarizatsiya ortiqchasi"
        OPENING_BALANCE = "opening_balance", "Boshlang'ich qoldiq"

    product = models.ForeignKey("catalog.Product", on_delete=models.PROTECT, related_name="batches")
    source = models.CharField(max_length=20, choices=Source.choices)
    purchase_item = models.OneToOneField(
        "suppliers.PurchaseItem", on_delete=models.PROTECT, null=True, blank=True, related_name="batch"
    )
    batch_number = models.CharField(max_length=50, blank=True)
    expiry_date = models.DateField(null=True, blank=True)
    cost_price = money()  # asosiy birlik tannarxi
    initial_quantity = qty()
    remaining_quantity = qty()
    received_at = models.DateTimeField()

    class Meta:
        ordering = ["product_id", "expiry_date", "received_at"]
        verbose_name_plural = "batches"
        constraints = [models.CheckConstraint(condition=Q(remaining_quantity__gte=0), name="batch_remaining_non_negative")]
        indexes = [models.Index(fields=["product", "expiry_date", "received_at"], name="batch_fefo_idx")]

    def __str__(self):
        return f"{self.product} #{self.pk} ({self.remaining_quantity})"


class StockMovement(CreatedModel):
    class Type(models.TextChoices):
        PURCHASE = "purchase", "Kirim"
        SALE = "sale", "Sotuv"
        SALE_CANCEL = "sale_cancel", "Sotuv bekor qilindi"
        SALE_RETURN = "sale_return", "Mijoz qaytardi"
        SUPPLIER_RETURN = "supplier_return", "Ta'minotchiga qaytarildi"
        INVENTORY = "inventory", "Inventarizatsiya"
        WRITE_OFF = "write_off", "Hisobdan chiqarish"
        OPENING_BALANCE = "opening_balance", "Boshlang'ich qoldiq"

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
    cost_price = money()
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
    difference = qty(null=True, blank=True)
    cost_price = money()
    difference_amount = money(null=True, blank=True)

    class Meta:
        constraints = [models.UniqueConstraint(fields=["inventory", "product", "batch"], name="uniq_inventory_line")]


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
    cost_price = money()
    total = money()

    class Meta:
        constraints = [models.CheckConstraint(condition=Q(quantity__gt=0), name="write_off_qty_positive")]
