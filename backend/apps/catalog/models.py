from decimal import Decimal

from django.db import models
from django.db.models import Q

from apps.core.models import CreatedModel, TimeStampedModel, money, percent, qty, user_fk


class Category(TimeStampedModel):
    name = models.CharField(max_length=100)
    parent = models.ForeignKey("self", on_delete=models.PROTECT, null=True, blank=True, related_name="children")
    is_active = models.BooleanField(default=True)

    class Meta:
        ordering = ["name"]
        verbose_name_plural = "categories"

    def __str__(self):
        return self.name

    def descendant_ids(self) -> list[int]:
        ids, seen, frontier = [self.id], {self.id}, [self.id]
        while frontier:
            children = Category.objects.filter(parent_id__in=frontier).values_list("id", flat=True)
            frontier = [c for c in children if c not in seen]  # bazada sikl bo'lsa ham to'xtaydi
            seen.update(frontier)
            ids.extend(frontier)
        return ids

    def ancestor_ids(self) -> set[int]:
        """O'zi va barcha ota kategoriyalari (sikl bo'lsa ham to'xtaydi)."""
        ids, cat = set(), self
        while cat is not None and cat.id not in ids:
            ids.add(cat.id)
            cat = cat.parent
        return ids


class Unit(TimeStampedModel):
    name = models.CharField(max_length=30, unique=True)
    short_name = models.CharField(max_length=10)
    allow_fraction = models.BooleanField(default=False)

    def __str__(self):
        return self.short_name


class Product(TimeStampedModel):
    name = models.CharField(max_length=200, db_index=True)
    sku = models.CharField(max_length=50, unique=True, null=True, blank=True)
    category = models.ForeignKey(Category, on_delete=models.PROTECT, null=True, blank=True, related_name="products")
    unit = models.ForeignKey(Unit, on_delete=models.PROTECT, related_name="products")
    is_weighted = models.BooleanField(default=False)
    plu_code = models.CharField(max_length=10, unique=True, null=True, blank=True)
    track_expiry = models.BooleanField(default=False)
    requires_marking = models.BooleanField(default=False)
    ikpu_code = models.CharField(max_length=20, blank=True)
    vat_percent = percent()
    min_stock = qty()
    last_cost_price = money(max_digits=16, decimal_places=4)  # asosiy birlik tannarxi (4 xona)
    description = models.TextField(blank=True)
    is_active = models.BooleanField(default=True)

    class Meta:
        ordering = ["name"]

    def __str__(self):
        return self.name

    @property
    def stock_quantity(self):
        """Umumiy qoldiq — `inventory.Stock` modelidan (ro'yxatlarda `select_related("stock")` qiling)."""
        stock = getattr(self, "stock", None)
        return stock.quantity if stock is not None else Decimal("0")

    @property
    def base_package(self):
        return self.packages.get(is_base=True)


class ProductPackage(TimeStampedModel):
    product = models.ForeignKey(Product, on_delete=models.CASCADE, related_name="packages")
    name = models.CharField(max_length=50)
    ratio = qty(default=Decimal("1"))
    is_base = models.BooleanField(default=False)
    ikpu_package_code = models.CharField(max_length=20, blank=True)
    is_active = models.BooleanField(default=True)

    class Meta:
        ordering = ["product_id", "ratio"]
        constraints = [
            models.UniqueConstraint(fields=["product"], condition=Q(is_base=True), name="one_base_package"),
            models.CheckConstraint(condition=Q(ratio__gt=0), name="package_ratio_positive"),
        ]

    def __str__(self):
        return f"{self.product.name} ({self.name})"


class ProductBarcode(CreatedModel):
    package = models.ForeignKey(ProductPackage, on_delete=models.CASCADE, related_name="barcodes")
    barcode = models.CharField(max_length=64, unique=True)

    def __str__(self):
        return self.barcode


class ScaleBarcodeFormat(TimeStampedModel):
    class ValueType(models.TextChoices):
        WEIGHT = "weight", "Og'irlik"
        PRICE = "price", "Summa"

    prefix = models.CharField(max_length=3, unique=True)
    plu_length = models.PositiveSmallIntegerField(default=5)
    value_type = models.CharField(max_length=10, choices=ValueType.choices, default=ValueType.WEIGHT)
    value_length = models.PositiveSmallIntegerField(default=5)
    divisor = models.PositiveIntegerField(default=1000)
    is_active = models.BooleanField(default=True)

    def __str__(self):
        return f"{self.prefix} ({self.get_value_type_display()})"


class PriceType(TimeStampedModel):
    name = models.CharField(max_length=50, unique=True)
    is_default = models.BooleanField(default=False)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=["is_default"], condition=Q(is_default=True), name="one_default_price_type")
        ]

    def __str__(self):
        return self.name

    @classmethod
    def default(cls) -> "PriceType":
        # Standart tur yo'qolib qolsa ham kassa 500 bermasin: birinchi narx turiga tushamiz
        pt = cls.objects.filter(is_default=True).first() or cls.objects.order_by("id").first()
        if pt is None:
            from apps.core.exceptions import BusinessError

            raise BusinessError("Standart narx turi belgilanmagan. Sozlamalarda narx turini qo'shing.")
        return pt


class ProductPrice(TimeStampedModel):
    package = models.ForeignKey(ProductPackage, on_delete=models.CASCADE, related_name="prices")
    price_type = models.ForeignKey(PriceType, on_delete=models.PROTECT, related_name="prices")
    min_quantity = qty(default=Decimal("1"))
    price = money()

    class Meta:
        ordering = ["package_id", "price_type_id", "min_quantity"]
        constraints = [
            models.UniqueConstraint(fields=["package", "price_type", "min_quantity"], name="uniq_price_tier"),
            models.CheckConstraint(condition=Q(price__gte=0), name="price_non_negative"),
        ]

    def __str__(self):
        return f"{self.package} {self.price_type} ≥{self.min_quantity}: {self.price}"


class PriceHistory(CreatedModel):
    class Source(models.TextChoices):
        MANUAL = "manual", "Qo'lda"
        PURCHASE = "purchase", "Kirim"

    product_price = models.ForeignKey(ProductPrice, on_delete=models.SET_NULL, null=True, related_name="history")
    package = models.ForeignKey(ProductPackage, on_delete=models.CASCADE, related_name="price_history")
    price_type = models.ForeignKey(PriceType, on_delete=models.PROTECT, related_name="+")
    min_quantity = qty(default=Decimal("1"))
    old_price = money(null=True, blank=True)
    new_price = money(null=True, blank=True)
    source = models.CharField(max_length=10, choices=Source.choices, default=Source.MANUAL)
    purchase = models.ForeignKey("suppliers.Purchase", on_delete=models.SET_NULL, null=True, blank=True, related_name="+")
    changed_by = user_fk()
    reason = models.CharField(max_length=255, blank=True)

    class Meta:
        ordering = ["-id"]
        verbose_name_plural = "price histories"
