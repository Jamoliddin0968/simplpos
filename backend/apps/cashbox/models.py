from django.db import models
from django.db.models import Q

from apps.core.models import CreatedModel, TimeStampedModel, money, user_fk


class CashRegister(TimeStampedModel):
    name = models.CharField(max_length=50, unique=True)
    fiscal_module_serial = models.CharField(max_length=50, blank=True)
    fiscal_terminal_id = models.CharField(max_length=50, blank=True)
    last_z_number = models.PositiveIntegerField(default=0)
    is_active = models.BooleanField(default=True)

    def __str__(self):
        return self.name


class PaymentMethod(TimeStampedModel):
    class Type(models.TextChoices):
        CASH = "cash", "Naqd"
        CARD = "card", "Karta"
        ONLINE = "online", "Onlayn"

    name = models.CharField(max_length=50, unique=True)
    type = models.CharField(max_length=10, choices=Type.choices)
    requires_reference = models.BooleanField(default=False)
    is_active = models.BooleanField(default=True)

    def __str__(self):
        return self.name


class Shift(TimeStampedModel):
    class Status(models.TextChoices):
        OPEN = "open", "Ochiq"
        CLOSED = "closed", "Yopilgan"

    cash_register = models.ForeignKey(CashRegister, on_delete=models.PROTECT, related_name="shifts")
    z_number = models.PositiveIntegerField(null=True, blank=True)
    status = models.CharField(max_length=10, choices=Status.choices, default=Status.OPEN)
    opened_by = user_fk()
    opened_at = models.DateTimeField()
    opening_cash = money()
    closed_by = user_fk(null=True)
    closed_at = models.DateTimeField(null=True, blank=True)
    note = models.TextField(blank=True)

    class Meta:
        ordering = ["-id"]
        constraints = [
            models.UniqueConstraint(fields=["cash_register"], condition=Q(status="open"), name="one_open_shift_per_register")
        ]

    def __str__(self):
        return f"{self.cash_register} smena #{self.pk}"

    @property
    def active_cashier(self):
        sc = self.cashiers.filter(ended_at__isnull=True).select_related("cashier").first()
        return sc.cashier if sc else None


class ShiftCashier(models.Model):
    shift = models.ForeignKey(Shift, on_delete=models.CASCADE, related_name="cashiers")
    cashier = user_fk()
    started_at = models.DateTimeField()
    ended_at = models.DateTimeField(null=True, blank=True)
    handover_cash = money(null=True, blank=True)

    class Meta:
        ordering = ["started_at"]
        constraints = [
            models.UniqueConstraint(fields=["shift"], condition=Q(ended_at__isnull=True), name="one_active_cashier_per_shift")
        ]


class ShiftClosing(models.Model):
    shift = models.ForeignKey(Shift, on_delete=models.CASCADE, related_name="closings")
    payment_method = models.ForeignKey(PaymentMethod, on_delete=models.PROTECT, related_name="+")
    expected_amount = money()
    actual_amount = money()
    difference = money()

    class Meta:
        constraints = [models.UniqueConstraint(fields=["shift", "payment_method"], name="uniq_shift_closing_method")]


class CashOperation(CreatedModel):
    class Type(models.TextChoices):
        IN = "in", "Kassaga kirim"
        OUT = "out", "Kassadan chiqim"

    shift = models.ForeignKey(Shift, on_delete=models.PROTECT, related_name="cash_operations")
    type = models.CharField(max_length=3, choices=Type.choices)
    amount = money()
    reason = models.CharField(max_length=255)
    user = user_fk()

    class Meta:
        ordering = ["-id"]
        constraints = [models.CheckConstraint(condition=Q(amount__gt=0), name="cash_op_amount_positive")]


class ExpenseCategory(TimeStampedModel):
    name = models.CharField(max_length=100)
    parent = models.ForeignKey("self", on_delete=models.PROTECT, null=True, blank=True, related_name="children")
    is_active = models.BooleanField(default=True)

    class Meta:
        ordering = ["name"]
        verbose_name_plural = "expense categories"

    def __str__(self):
        return self.name


class Expense(TimeStampedModel):
    class Status(models.TextChoices):
        ACTIVE = "active", "Faol"
        CANCELLED = "cancelled", "Bekor qilingan"

    category = models.ForeignKey(ExpenseCategory, on_delete=models.PROTECT, related_name="expenses")
    amount = money()
    payment_method = models.ForeignKey(PaymentMethod, on_delete=models.PROTECT, related_name="+")
    shift = models.ForeignKey(Shift, on_delete=models.PROTECT, null=True, blank=True, related_name="expenses")
    expense_date = models.DateField()
    description = models.CharField(max_length=255, blank=True)
    created_by = user_fk()
    status = models.CharField(max_length=10, choices=Status.choices, default=Status.ACTIVE)

    class Meta:
        ordering = ["-expense_date", "-id"]
        constraints = [models.CheckConstraint(condition=Q(amount__gt=0), name="expense_amount_positive")]
