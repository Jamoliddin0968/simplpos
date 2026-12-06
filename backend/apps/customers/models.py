from django.db import models
from django.db.models import Q

from apps.core.models import CreatedModel, TimeStampedModel, money, user_fk


class Customer(TimeStampedModel):
    full_name = models.CharField(max_length=150, db_index=True)
    phone = models.CharField(max_length=20, unique=True)
    extra_phone = models.CharField(max_length=20, blank=True)
    address = models.CharField(max_length=255, blank=True)
    price_type = models.ForeignKey("catalog.PriceType", on_delete=models.PROTECT, null=True, blank=True, related_name="+")
    debt_balance = money()  # musbat — mijoz qarzdor, manfiy — avans
    debt_limit = money(null=True, blank=True)
    default_debt_days = models.PositiveIntegerField(null=True, blank=True)
    telegram_chat_id = models.CharField(max_length=50, blank=True)
    sms_enabled = models.BooleanField(default=True)
    is_active = models.BooleanField(default=True)
    note = models.TextField(blank=True)

    class Meta:
        ordering = ["full_name"]

    def __str__(self):
        return f"{self.full_name} ({self.phone})"


class CustomerPayment(TimeStampedModel):
    class Status(models.TextChoices):
        ACTIVE = "active", "Faol"
        CANCELLED = "cancelled", "Bekor qilingan"

    number = models.CharField(max_length=30, unique=True)
    customer = models.ForeignKey(Customer, on_delete=models.PROTECT, related_name="payments")
    payment_method = models.ForeignKey("cashbox.PaymentMethod", on_delete=models.PROTECT, related_name="+")
    shift = models.ForeignKey("cashbox.Shift", on_delete=models.PROTECT, null=True, blank=True, related_name="customer_payments")
    amount = money()
    received_by = user_fk()
    status = models.CharField(max_length=10, choices=Status.choices, default=Status.ACTIVE)
    note = models.CharField(max_length=255, blank=True)

    class Meta:
        ordering = ["-id"]
        constraints = [models.CheckConstraint(condition=Q(amount__gt=0), name="customer_payment_positive")]

    def __str__(self):
        return self.number


class DebtAllocation(CreatedModel):
    """Kreditning qarzga FIFO taqsimoti.

    Manba (bittasi): to'lov yoki qarzni kamaytiruvchi tuzatish (manfiy ADJUSTMENT/OPENING_BALANCE).
    Maqsad (bittasi): nasiya chek yoki qarzni oshiruvchi tuzatish / boshlang'ich qoldiq.
    Tuzatishlar ham taqsimotda qatnashadi, aks holda boshlang'ich qarzga to'langan pul keyingi nasiya
    chekni "to'langan" qilib qo'yardi.
    """

    customer_payment = models.ForeignKey(
        CustomerPayment, on_delete=models.CASCADE, null=True, blank=True, related_name="allocations"
    )
    credit_transaction = models.ForeignKey(
        "CustomerTransaction", on_delete=models.CASCADE, null=True, blank=True, related_name="credit_allocations"
    )
    sale = models.ForeignKey("sales.Sale", on_delete=models.PROTECT, null=True, blank=True, related_name="debt_allocations")
    debt_transaction = models.ForeignKey(
        "CustomerTransaction", on_delete=models.PROTECT, null=True, blank=True, related_name="debt_allocations"
    )
    amount = money()

    class Meta:
        constraints = [
            models.CheckConstraint(
                condition=Q(customer_payment__isnull=False, credit_transaction__isnull=True)
                | Q(customer_payment__isnull=True, credit_transaction__isnull=False),
                name="debt_allocation_one_source",
            ),
            models.CheckConstraint(
                condition=Q(sale__isnull=False, debt_transaction__isnull=True)
                | Q(sale__isnull=True, debt_transaction__isnull=False),
                name="debt_allocation_one_target",
            ),
            models.CheckConstraint(condition=Q(amount__gt=0), name="debt_allocation_positive"),
        ]


class CustomerTransaction(CreatedModel):
    class Type(models.TextChoices):
        SALE_DEBT = "sale_debt", "Nasiya savdo"
        PAYMENT = "payment", "To'lov"
        SALE_RETURN = "sale_return", "Qaytarish"
        SALE_CANCEL = "sale_cancel", "Chek bekor qilindi"
        PAYMENT_CANCEL = "payment_cancel", "To'lov bekor qilindi"
        ADJUSTMENT = "adjustment", "Tuzatish"
        OPENING_BALANCE = "opening_balance", "Boshlang'ich qoldiq"

    customer = models.ForeignKey(Customer, on_delete=models.PROTECT, related_name="transactions")
    type = models.CharField(max_length=20, choices=Type.choices)
    amount = money()  # + qarz oshadi, − kamayadi
    balance_after = money()
    document_type = models.CharField(max_length=30, blank=True)
    document_id = models.BigIntegerField(null=True, blank=True)
    user = user_fk()
    note = models.CharField(max_length=255, blank=True)

    class Meta:
        ordering = ["id"]
        indexes = [models.Index(fields=["customer", "created_at"])]


class NotificationLog(CreatedModel):
    class Channel(models.TextChoices):
        SMS = "sms", "SMS"
        TELEGRAM = "telegram", "Telegram"

    class Type(models.TextChoices):
        DEBT_REMINDER = "debt_reminder", "Qarz eslatmasi"
        DEBT_OVERDUE = "debt_overdue", "Muddati o'tgan qarz"
        PAYMENT_RECEIVED = "payment_received", "To'lov qabul qilindi"

    class Status(models.TextChoices):
        PENDING = "pending", "Kutilmoqda"
        SENT = "sent", "Yuborildi"
        FAILED = "failed", "Xato"

    customer = models.ForeignKey(Customer, on_delete=models.CASCADE, related_name="notifications")
    sale = models.ForeignKey("sales.Sale", on_delete=models.SET_NULL, null=True, blank=True, related_name="+")
    channel = models.CharField(max_length=10, choices=Channel.choices)
    type = models.CharField(max_length=20, choices=Type.choices)
    message = models.TextField()
    status = models.CharField(max_length=10, choices=Status.choices, default=Status.PENDING)
    sent_at = models.DateTimeField(null=True, blank=True)
    error_message = models.TextField(blank=True)

    class Meta:
        ordering = ["-id"]
