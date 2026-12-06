from decimal import Decimal

from django.db import models
from django.db.models import Q

from apps.core.models import CreatedModel, TimeStampedModel, money, percent, qty, user_fk


class Sale(TimeStampedModel):
    class Status(models.TextChoices):
        COMPLETED = "completed", "Yakunlangan"
        PARTIALLY_RETURNED = "partially_returned", "Qisman qaytarilgan"
        RETURNED = "returned", "To'liq qaytarilgan"
        CANCELLED = "cancelled", "Bekor qilingan"

    offline_lease = models.ForeignKey("OfflineLease", on_delete=models.PROTECT, null=True, blank=True)
    offline_occurred_at = models.DateTimeField(null=True, blank=True)
    number = models.CharField(max_length=30, unique=True)
    shift = models.ForeignKey("cashbox.Shift", on_delete=models.PROTECT, related_name="sales")
    cashier = user_fk(related_name="sales")
    customer = models.ForeignKey("customers.Customer", on_delete=models.PROTECT, null=True, blank=True, related_name="sales")
    price_type = models.ForeignKey("catalog.PriceType", on_delete=models.PROTECT, related_name="+")
    status = models.CharField(max_length=20, choices=Status.choices, default=Status.COMPLETED)
    subtotal = money()
    items_discount = money()
    receipt_discount = money()
    receipt_promotion = models.ForeignKey(
        "promotions.Promotion", on_delete=models.PROTECT, null=True, blank=True, related_name="+"
    )
    discount_approved_by = user_fk(null=True)
    total_amount = money()
    vat_amount = money()
    paid_amount = money()
    debt_amount = money()
    debt_paid_amount = money()
    debt_due_date = models.DateField(null=True, blank=True)
    cancelled_by = user_fk(null=True)
    cancelled_at = models.DateTimeField(null=True, blank=True)
    cancel_reason = models.CharField(max_length=255, blank=True)
    note = models.TextField(blank=True)
    idempotency_key = models.UUIDField(null=True, blank=True, editable=False)
    request_fingerprint = models.CharField(max_length=64, blank=True, editable=False)

    @property
    def occurred_at(self):
        return self.offline_occurred_at or self.created_at

    class Meta:
        ordering = ["-id"]
        constraints = [
            models.CheckConstraint(
                condition=Q(debt_amount=0) | Q(customer__isnull=False), name="debt_requires_customer"
            ),
            models.UniqueConstraint(
                fields=["shift", "cashier", "idempotency_key"], name="sale_checkout_idempotency"
            ),
        ]
        indexes = [models.Index(fields=["customer", "status", "debt_due_date"])]

    def __str__(self):
        return self.number

    @property
    def debt_remaining(self):
        # Bekor qilingan chekning qarzi mijoz balansidan chiqarilgan — qoldiq qarz yo'q
        if self.status == self.Status.CANCELLED:
            return Decimal("0")
        return self.debt_amount - self.debt_paid_amount


# Bekor qilinmagan (savdo hisobiga kiradigan) cheklar. Qaytarishlar alohida hujjat sifatida ayriladi.
SALE_ACTIVE_STATUSES = (Sale.Status.COMPLETED, Sale.Status.PARTIALLY_RETURNED, Sale.Status.RETURNED)


class SaleItem(models.Model):
    sale = models.ForeignKey(Sale, on_delete=models.CASCADE, related_name="items")
    product = models.ForeignKey("catalog.Product", on_delete=models.PROTECT, related_name="sale_items")
    package = models.ForeignKey("catalog.ProductPackage", on_delete=models.PROTECT, related_name="+")
    quantity = qty()
    ratio = qty()
    base_quantity = qty()
    unit_price = money()
    discount_amount = money()
    promotion = models.ForeignKey("promotions.Promotion", on_delete=models.PROTECT, null=True, blank=True, related_name="+")
    discount_approved_by = user_fk(null=True)
    total = money()
    net_total = money()  # chek chegirmasi ulushi ayrilgan (foyda va qaytarish uchun)
    cost_amount = money()
    returned_quantity = qty()
    ikpu_code = models.CharField(max_length=20, blank=True)
    ikpu_package_code = models.CharField(max_length=20, blank=True)
    vat_percent = percent()
    vat_amount = money()

    class Meta:
        constraints = [models.CheckConstraint(condition=Q(quantity__gt=0), name="sale_item_qty_positive")]


class SaleItemBatch(models.Model):
    sale_item = models.ForeignKey(SaleItem, on_delete=models.CASCADE, related_name="batches")
    batch = models.ForeignKey("inventory.Batch", on_delete=models.PROTECT, related_name="sale_lines")
    base_quantity = qty()
    cost_price = money(max_digits=16, decimal_places=4)  # partiyaning birlik tannarxi (4 xona)
    returned_quantity = qty()


class SaleItemMarking(models.Model):
    sale_item = models.ForeignKey(SaleItem, on_delete=models.CASCADE, related_name="markings")
    marking_code = models.CharField(max_length=255)
    sale_return_item = models.ForeignKey(
        "SaleReturnItem", on_delete=models.SET_NULL, null=True, blank=True, related_name="markings"
    )

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["marking_code"], condition=Q(sale_return_item__isnull=True), name="marking_sold_once"
            )
        ]


class SalePayment(CreatedModel):
    sale = models.ForeignKey(Sale, on_delete=models.CASCADE, related_name="payments")
    payment_method = models.ForeignKey("cashbox.PaymentMethod", on_delete=models.PROTECT, related_name="+")
    amount = money()
    received_amount = money(null=True, blank=True)
    change_amount = money()
    transaction_ref = models.CharField(max_length=100, blank=True)

    class Meta:
        constraints = [models.CheckConstraint(condition=Q(amount__gt=0), name="sale_payment_positive")]


class SaleReturn(CreatedModel):
    number = models.CharField(max_length=30, unique=True)
    sale = models.ForeignKey(Sale, on_delete=models.PROTECT, related_name="returns")
    shift = models.ForeignKey("cashbox.Shift", on_delete=models.PROTECT, related_name="sale_returns")
    user = user_fk()
    total_amount = money()
    debt_reduction_amount = money()
    refund_amount = money()
    refund_method = models.ForeignKey("cashbox.PaymentMethod", on_delete=models.PROTECT, null=True, blank=True, related_name="+")
    vat_amount = money()
    reason = models.CharField(max_length=255)

    class Meta:
        ordering = ["-id"]

    def __str__(self):
        return self.number

class SaleReturnItem(models.Model):
    sale_return = models.ForeignKey(SaleReturn, on_delete=models.CASCADE, related_name="items")
    sale_item = models.ForeignKey(SaleItem, on_delete=models.PROTECT, related_name="return_items")
    quantity = qty()
    base_quantity = qty()
    amount = money()
    cost_amount = money()
    vat_amount = money()


class FiscalReceipt(TimeStampedModel):
    """Fiskal cheklar navbati (outbox) — kelajakdagi OFD/fiskal modul integratsiyasi uchun.

    Hozircha hech narsa yuborilmaydi: yozuvlar PENDING holatida turadi. Yuborilmagan (PENDING) sotuv
    cheki bekor qilinsa CANCELLED bo'ladi; allaqachon yuborilgan (SENT) chek uchun REFUND yozuvi yaratiladi.
    """

    class Type(models.TextChoices):
        SALE = "sale", "Sotuv"
        REFUND = "refund", "Qaytarish"

    class Status(models.TextChoices):
        PENDING = "pending", "Kutilmoqda"
        SENT = "sent", "Yuborildi"
        FAILED = "failed", "Xato"
        CANCELLED = "cancelled", "Bekor qilingan"

    type = models.CharField(max_length=10, choices=Type.choices)
    sale = models.ForeignKey(Sale, on_delete=models.PROTECT, null=True, blank=True, related_name="fiscal_receipts")
    sale_return = models.ForeignKey(SaleReturn, on_delete=models.PROTECT, null=True, blank=True, related_name="fiscal_receipts")
    cash_register = models.ForeignKey("cashbox.CashRegister", on_delete=models.PROTECT, related_name="+")
    status = models.CharField(max_length=10, choices=Status.choices, default=Status.PENDING)
    fiscal_sign = models.CharField(max_length=50, blank=True)
    receipt_seq = models.CharField(max_length=30, blank=True)
    terminal_id = models.CharField(max_length=50, blank=True)
    qr_url = models.CharField(max_length=500, blank=True)
    fiscal_at = models.DateTimeField(null=True, blank=True)
    request_payload = models.JSONField(null=True, blank=True)
    response_payload = models.JSONField(null=True, blank=True)
    error_message = models.TextField(blank=True)
    attempts = models.PositiveIntegerField(default=0)

    class Meta:
        ordering = ["-id"]


class OfflineLease(models.Model):
    id = models.UUIDField(primary_key=True, editable=False)
    device = models.UUIDField()
    shift = models.ForeignKey("cashbox.Shift", on_delete=models.PROTECT)
    cashier = user_fk()
    issued_at = models.DateTimeField()
    expires_at = models.DateTimeField()
    active = models.BooleanField(default=True)
    accepted = models.PositiveIntegerField(default=0)
    catalog = models.JSONField()
    methods = models.JSONField()

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=["active"], condition=Q(active=True), name="one_active_offline_lease"),
        ]


class OfflineStock(models.Model):
    lease = models.ForeignKey(OfflineLease, on_delete=models.CASCADE)
    product = models.ForeignKey("catalog.Product", on_delete=models.PROTECT)
    remaining = qty()

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=["lease", "product"], name="unique_offline_stock"),
            models.CheckConstraint(condition=Q(remaining__gte=0), name="offline_stock_nonnegative"),
        ]
