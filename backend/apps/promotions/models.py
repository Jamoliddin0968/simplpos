from django.db import models
from django.db.models import Q

from apps.core.models import TimeStampedModel, money, qty


class Promotion(TimeStampedModel):
    class Type(models.TextChoices):
        PERCENT = "percent", "Foiz chegirma"
        FIXED_AMOUNT = "fixed_amount", "Summa chegirma"
        BUY_X_GET_Y = "buy_x_get_y", "N ta olsang M ta tekin"
        RECEIPT_THRESHOLD = "receipt_threshold", "Chek summasiga chegirma"
        BUNDLE = "bundle", "Komplekt narx"

    name = models.CharField(max_length=150)
    type = models.CharField(max_length=20, choices=Type.choices)
    # percent: foiz; fixed_amount: bitta qadoqdan ayriladigan summa;
    # receipt_threshold: foiz; bundle: komplekt narxi
    value = money()
    buy_quantity = qty(null=True, blank=True)
    free_quantity = qty(null=True, blank=True)
    min_receipt_amount = money(null=True, blank=True)
    starts_at = models.DateTimeField()
    ends_at = models.DateTimeField(null=True, blank=True)
    # Bir qatorga bir nechta aksiya to'g'ri kelsa — chegirmasi kattasi qo'llanadi; ustuvorlik faqat
    # chegirmalar teng bo'lganda tanlaydi (aksiyalar qo'shilib ketmaydi)
    priority = models.IntegerField(default=0)
    is_active = models.BooleanField(default=True)

    class Meta:
        ordering = ["-priority", "-id"]

    def __str__(self):
        return self.name


class PromotionItem(models.Model):
    promotion = models.ForeignKey(Promotion, on_delete=models.CASCADE, related_name="items")
    product = models.ForeignKey("catalog.Product", on_delete=models.CASCADE, null=True, blank=True, related_name="+")
    category = models.ForeignKey("catalog.Category", on_delete=models.CASCADE, null=True, blank=True, related_name="+")
    quantity = qty(null=True, blank=True)  # bundle uchun

    class Meta:
        constraints = [
            models.CheckConstraint(
                condition=(Q(product__isnull=False) & Q(category__isnull=True))
                | (Q(product__isnull=True) & Q(category__isnull=False)),
                name="promotion_item_product_xor_category",
            )
        ]
