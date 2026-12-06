from decimal import Decimal

from django.conf import settings
from django.db import models

ZERO = Decimal("0")


def money(**kwargs):
    """Pul maydoni: decimal(14,2)."""
    kwargs.setdefault("max_digits", 14)
    kwargs.setdefault("decimal_places", 2)
    if not kwargs.get("null"):
        kwargs.setdefault("default", ZERO)
    return models.DecimalField(**kwargs)


def qty(**kwargs):
    """Miqdor maydoni: decimal(12,3)."""
    kwargs.setdefault("max_digits", 12)
    kwargs.setdefault("decimal_places", 3)
    if not kwargs.get("null"):
        kwargs.setdefault("default", ZERO)
    return models.DecimalField(**kwargs)


def percent(**kwargs):
    kwargs.setdefault("max_digits", 5)
    kwargs.setdefault("decimal_places", 2)
    kwargs.setdefault("default", ZERO)
    return models.DecimalField(**kwargs)


def user_fk(related_name="+", null=False, **kwargs):
    return models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.PROTECT,
        related_name=related_name,
        null=null,
        blank=null,
        **kwargs,
    )


class CreatedModel(models.Model):
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)

    class Meta:
        abstract = True


class TimeStampedModel(CreatedModel):
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        abstract = True


class Store(TimeStampedModel):
    """Do'kon sozlamalari — doim bitta yozuv (pk=1)."""

    name = models.CharField(max_length=150, default="Mening do'konim")
    legal_name = models.CharField(max_length=255, blank=True)
    inn = models.CharField(max_length=20, blank=True)
    is_vat_payer = models.BooleanField(default=False)
    address = models.CharField(max_length=255, blank=True)
    phone = models.CharField(max_length=20, blank=True)
    receipt_header = models.TextField(blank=True)
    receipt_footer = models.TextField(blank=True)
    expiry_warning_days = models.PositiveIntegerField(default=30)
    debt_reminder_days_before = models.PositiveIntegerField(default=1)
    overdue_reminder_interval_days = models.PositiveIntegerField(default=3)
    # Chekda ham, mijozda ham muddat bo'lmasa nasiya shuncha kundan keyin muddati o'tgan hisoblanadi
    default_debt_days = models.PositiveIntegerField(default=30)

    class Meta:
        verbose_name = "Do'kon sozlamalari"

    def __str__(self):
        return self.name

    def save(self, *args, **kwargs):
        self.pk = 1
        super().save(*args, **kwargs)

    @classmethod
    def load(cls) -> "Store":
        obj, _ = cls.objects.get_or_create(pk=1)
        return obj


DEFAULT_PREFIXES = {
    "sale": "S-",
    "sale_return": "R-",
    "purchase": "K-",
    "supplier_payment": "TP-",
    "supplier_return": "TQ-",
    "customer_payment": "MP-",
    "inventory": "INV-",
    "write_off": "WO-",
    "batch": "P-",
}


class DocumentSequence(models.Model):
    doc_type = models.CharField(max_length=30, unique=True)
    prefix = models.CharField(max_length=10, blank=True)
    next_number = models.PositiveBigIntegerField(default=1)
    padding = models.PositiveSmallIntegerField(default=6)

    def __str__(self):
        return f"{self.doc_type}: {self.prefix}{self.next_number}"

    @classmethod
    def next(cls, doc_type: str) -> str:
        """Ketma-ket hujjat raqami. Tranzaksiya ichida chaqiriladi."""
        cls.objects.get_or_create(doc_type=doc_type, defaults={"prefix": DEFAULT_PREFIXES.get(doc_type, "")})
        seq = cls.objects.select_for_update().get(doc_type=doc_type)
        number = seq.next_number
        seq.next_number = number + 1
        seq.save(update_fields=["next_number"])
        return f"{seq.prefix}{str(number).zfill(seq.padding)}"


class AuditLog(CreatedModel):
    user = user_fk(null=True)
    action = models.CharField(max_length=50)
    entity_type = models.CharField(max_length=50)
    entity_id = models.BigIntegerField(null=True, blank=True)
    old_values = models.JSONField(null=True, blank=True)
    new_values = models.JSONField(null=True, blank=True)
    ip_address = models.GenericIPAddressField(null=True, blank=True)  # RequestContextMiddleware orqali

    class Meta:
        ordering = ["-id"]
        indexes = [models.Index(fields=["entity_type", "entity_id"])]

    def __str__(self):
        return f"{self.action} {self.entity_type}#{self.entity_id}"


class DemoRequest(models.Model):
    name = models.CharField(max_length=100)
    phone = models.CharField(max_length=13)
    store = models.CharField(max_length=120, blank=True)
    language = models.CharField(max_length=2)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ("-created_at",)
