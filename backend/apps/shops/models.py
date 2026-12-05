"""Platforma darajasidagi ma'lumotlar — doim `public` sxemada o'qiladi/yoziladi.

Har bir do'konning o'z ma'lumotlari (tovar, qoldiq, sotuv, xodimlar...) alohida PostgreSQL
sxemasida (`shop_<kod>`) saqlanadi; qarang: `apps/shops/schema.py`.
"""

from django.core.validators import RegexValidator
from django.db import models

CODE_PATTERN = r"^[a-z][a-z0-9_]{1,29}$"


class Shop(models.Model):
    code = models.CharField(
        "Kod",
        max_length=30,
        unique=True,
        validators=[RegexValidator(CODE_PATTERN, "Kichik lotin harflari, raqam va _ (harf bilan boshlanadi, 2-30 belgi).")],
        help_text="Ichki identifikator, masalan: baraka. Keyin o'zgartirib bo'lmaydi.",
    )
    name = models.CharField("Do'kon nomi", max_length=150)
    schema_name = models.CharField(max_length=63, unique=True, editable=False)
    owner_username = models.CharField("Egasining logini", max_length=150)
    owner_name = models.CharField("Egasining ismi", max_length=150, blank=True)
    owner_phone = models.CharField("Telefon", max_length=20, blank=True)
    is_active = models.BooleanField("Faol", default=True, help_text="O'chirilsa, do'kon xodimlari tizimga kira olmaydi.")
    note = models.TextField("Izoh", blank=True)
    created_at = models.DateTimeField("Yaratilgan", auto_now_add=True)

    class Meta:
        ordering = ["name"]
        verbose_name = "Do'kon"
        verbose_name_plural = "Do'konlar"

    def __str__(self):
        return f"{self.name} ({self.code})"


class ShopAccount(models.Model):
    """Login -> do'kon katalogi. Login butun platformada unikal: kirishda do'kon shundan aniqlanadi."""

    username = models.CharField(max_length=150, unique=True)
    shop = models.ForeignKey(Shop, on_delete=models.CASCADE, related_name="accounts")
    user_id = models.BigIntegerField()

    class Meta:
        constraints = [models.UniqueConstraint(fields=["shop", "user_id"], name="uniq_shop_account_user")]
        verbose_name = "Do'kon logini"
        verbose_name_plural = "Do'kon loginlari"

    def __str__(self):
        return f"{self.username} -> {self.shop.code}"
