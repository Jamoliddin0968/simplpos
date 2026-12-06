from django.db import models
from django.db.models import Q

from apps.core.models import CreatedModel, TimeStampedModel, money, qty, user_fk


class Supplier(TimeStampedModel):
    name = models.CharField(max_length=150, db_index=True)
    contact_person = models.CharField(max_length=150, blank=True)
    phone = models.CharField(max_length=20, blank=True)
    inn = models.CharField(max_length=20, blank=True)
    address = models.CharField(max_length=255, blank=True)
    debt_balance = money()  # musbat — biz qarzdormiz
    is_active = models.BooleanField(default=True)
    note = models.TextField(blank=True)

    class Meta:
        ordering = ["name"]

    def __str__(self):
        return self.name


class Purchase(TimeStampedModel):
    class Status(models.TextChoices):
        DRAFT = "draft", "Qoralama"
        RECEIVED = "received", "Qabul qilingan"
        CANCELLED = "cancelled", "Bekor qilingan"

    number = models.CharField(max_length=30, unique=True)
    supplier = models.ForeignKey(Supplier, on_delete=models.PROTECT, related_name="purchases")
    invoice_number = models.CharField(max_length=50, blank=True)
    invoice_date = models.DateField(null=True, blank=True)
    status = models.CharField(max_length=10, choices=Status.choices, default=Status.DRAFT)
    total_amount = money()
    received_by = user_fk(null=True)
    received_at = models.DateTimeField(null=True, blank=True)
    created_by = user_fk()
    note = models.TextField(blank=True)

    class Meta:
        ordering = ["-id"]

    def __str__(self):
        return self.number


class PurchaseItem(models.Model):
    purchase = models.ForeignKey(Purchase, on_delete=models.CASCADE, related_name="items")
    product = models.ForeignKey("catalog.Product", on_delete=models.PROTECT, related_name="purchase_items")
    package = models.ForeignKey("catalog.ProductPackage", on_delete=models.PROTECT, related_name="+")
    quantity = qty()
    base_quantity = qty()
    cost_price = money()  # bitta qadoq narxi
    total = money()
    batch_number = models.CharField(max_length=50, blank=True)
    expiry_date = models.DateField(null=True, blank=True)
    new_retail_price = money(null=True, blank=True)  # asosiy qadoq uchun

    class Meta:
        constraints = [
            models.CheckConstraint(condition=Q(quantity__gt=0), name="purchase_item_qty_positive"),
            # Manfiy tannarx kirim summasini manfiy qiladi: ta'minotchi qarzi kamayadi, partiya manfiy tannarx oladi
            models.CheckConstraint(condition=Q(cost_price__gte=0), name="purchase_item_cost_non_negative"),
            # Yangi chakana narx 0 yoki manfiy bo'lsa jonli narx buziladi
            models.CheckConstraint(
                condition=Q(new_retail_price__isnull=True) | Q(new_retail_price__gt=0),
                name="purchase_item_retail_price_positive",
            ),
        ]


class SupplierPayment(TimeStampedModel):
    class Status(models.TextChoices):
        ACTIVE = "active", "Faol"
        CANCELLED = "cancelled", "Bekor qilingan"

    number = models.CharField(max_length=30, unique=True)
    supplier = models.ForeignKey(Supplier, on_delete=models.PROTECT, related_name="payments")
    purchase = models.ForeignKey(Purchase, on_delete=models.PROTECT, null=True, blank=True, related_name="payments")
    payment_method = models.ForeignKey("cashbox.PaymentMethod", on_delete=models.PROTECT, related_name="+")
    shift = models.ForeignKey("cashbox.Shift", on_delete=models.PROTECT, null=True, blank=True, related_name="supplier_payments")
    amount = money()
    paid_by = user_fk()
    status = models.CharField(max_length=10, choices=Status.choices, default=Status.ACTIVE)
    note = models.CharField(max_length=255, blank=True)

    class Meta:
        ordering = ["-id"]
        constraints = [models.CheckConstraint(condition=Q(amount__gt=0), name="supplier_payment_positive")]

    def __str__(self):
        return self.number


class SupplierReturn(TimeStampedModel):
    class Status(models.TextChoices):
        DRAFT = "draft", "Qoralama"
        COMPLETED = "completed", "Yakunlangan"
        CANCELLED = "cancelled", "Bekor qilingan"

    number = models.CharField(max_length=30, unique=True)
    supplier = models.ForeignKey(Supplier, on_delete=models.PROTECT, related_name="returns")
    purchase = models.ForeignKey(Purchase, on_delete=models.PROTECT, null=True, blank=True, related_name="returns")
    status = models.CharField(max_length=10, choices=Status.choices, default=Status.DRAFT)
    total_amount = money()
    reason = models.CharField(max_length=255)
    created_by = user_fk()
    completed_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ["-id"]

    def __str__(self):
        return self.number


class SupplierReturnItem(models.Model):
    supplier_return = models.ForeignKey(SupplierReturn, on_delete=models.CASCADE, related_name="items")
    product = models.ForeignKey("catalog.Product", on_delete=models.PROTECT, related_name="+")
    batch = models.ForeignKey("inventory.Batch", on_delete=models.PROTECT, related_name="+")
    base_quantity = qty()
    cost_price = money(max_digits=16, decimal_places=4)  # partiyaning birlik tannarxi (4 xona)
    total = money()

    class Meta:
        constraints = [models.CheckConstraint(condition=Q(base_quantity__gt=0), name="supplier_return_qty_positive")]


class SupplierTransaction(CreatedModel):
    class Type(models.TextChoices):
        PURCHASE = "purchase", "Kirim"
        PAYMENT = "payment", "To'lov"
        RETURN = "return", "Qaytarish"
        PAYMENT_CANCEL = "payment_cancel", "To'lov bekor qilindi"
        ADJUSTMENT = "adjustment", "Tuzatish"
        OPENING_BALANCE = "opening_balance", "Boshlang'ich qoldiq"

    supplier = models.ForeignKey(Supplier, on_delete=models.PROTECT, related_name="transactions")
    type = models.CharField(max_length=20, choices=Type.choices)
    amount = money()  # + bizning qarzimiz oshadi
    balance_after = money()
    document_type = models.CharField(max_length=30, blank=True)
    document_id = models.BigIntegerField(null=True, blank=True)
    user = user_fk()
    note = models.CharField(max_length=255, blank=True)

    class Meta:
        ordering = ["id"]
        indexes = [models.Index(fields=["supplier", "created_at"])]
