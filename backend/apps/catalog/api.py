from decimal import Decimal

from django.db import transaction
from django.db.models import Count, Prefetch, Q
from django_filters import rest_framework as df
from rest_framework import serializers, viewsets
from rest_framework.decorators import action
from rest_framework.response import Response

from apps.core.exceptions import BusinessError
from apps.core.utils import audit

from .models import Category, PriceHistory, PriceType, Product, ProductBarcode, ProductPackage, ProductPrice, ScaleBarcodeFormat, Unit
from .services import find_by_code, resolve_price, set_price

READ_WRITE = {"read": "product.view", "write": "category.manage"}


class CategorySerializer(serializers.ModelSerializer):
    parent_name = serializers.CharField(source="parent.name", read_only=True, default=None)
    products_count = serializers.IntegerField(read_only=True, required=False)

    class Meta:
        model = Category
        fields = ["id", "name", "parent", "parent_name", "is_active", "products_count"]

    def validate_parent(self, parent):
        # Sikl (A→B→A yoki o'ziga o'zi ota) kategoriya zanjirini aylanadigan kodni cheksiz aylantiradi
        if parent is not None and self.instance is not None and parent.id in self.instance.descendant_ids():
            raise serializers.ValidationError("Kategoriya o'ziga yoki o'zining ichki kategoriyasiga bog'lanmaydi.")
        return parent


class UnitSerializer(serializers.ModelSerializer):
    class Meta:
        model = Unit
        fields = ["id", "name", "short_name", "allow_fraction"]


class PriceTypeSerializer(serializers.ModelSerializer):
    class Meta:
        model = PriceType
        fields = ["id", "name", "is_default"]
        # one_default_price_type cheklovini DRF avtomatik tekshirib, standartni almashtirishni bloklardi;
        # eski standart perform_save da tushiriladi
        validators = []
        extra_kwargs = {"is_default": {"validators": []}}

    def validate_is_default(self, value):
        # Standart narx turisiz narx aniqlanmaydi; boshqa turni standart qilish orqali almashtiriladi
        if not value and self.instance is not None and self.instance.is_default:
            raise serializers.ValidationError(
                "Standart narx turini o'chirib bo'lmaydi. Boshqa narx turini standart qiling."
            )
        return value


class ScaleBarcodeFormatSerializer(serializers.ModelSerializer):
    class Meta:
        model = ScaleBarcodeFormat
        fields = ["id", "prefix", "plu_length", "value_type", "value_length", "divisor", "is_active"]

    def validate_divisor(self, value):
        # 0 bo'luvchi tarozi kodini o'qishda nolga bo'lish xatosini beradi
        if value is None or value < 1:
            raise serializers.ValidationError("Bo'luvchi kamida 1 bo'lishi kerak.")
        return value


class PriceSerializer(serializers.ModelSerializer):
    price_type_name = serializers.CharField(source="price_type.name", read_only=True)

    class Meta:
        model = ProductPrice
        fields = ["id", "price_type", "price_type_name", "min_quantity", "price"]
        read_only_fields = ["id"]


class PackageSerializer(serializers.ModelSerializer):
    id = serializers.IntegerField(required=False)
    barcodes = serializers.ListField(child=serializers.CharField(max_length=64), required=False, write_only=True)
    prices = PriceSerializer(many=True, required=False)

    class Meta:
        model = ProductPackage
        fields = ["id", "name", "ratio", "is_base", "ikpu_package_code", "is_active", "barcodes", "prices"]

    def to_representation(self, obj):
        data = super().to_representation(obj)
        data["barcodes"] = [b.barcode for b in obj.barcodes.all()]
        return data


class ProductListSerializer(serializers.ModelSerializer):
    category_name = serializers.CharField(source="category.name", read_only=True, default=None)
    unit_name = serializers.CharField(source="unit.short_name", read_only=True)
    retail_price = serializers.SerializerMethodField()
    barcode = serializers.SerializerMethodField()
    is_low = serializers.SerializerMethodField()
    # Umumiy qoldiq — inventory.Stock modelidan (Product.stock_quantity xususiyati)
    stock_quantity = serializers.DecimalField(max_digits=12, decimal_places=3, read_only=True)

    class Meta:
        model = Product
        fields = [
            "id", "name", "sku", "barcode", "category", "category_name", "unit", "unit_name", "is_weighted", "plu_code",
            "track_expiry", "requires_marking", "stock_quantity", "min_stock", "is_low", "last_cost_price",
            "retail_price", "vat_percent", "is_active",
        ]

    def _base(self, obj):
        return next((p for p in obj.packages.all() if p.is_base), None)

    def get_retail_price(self, obj):
        base = self._base(obj)
        if not base:
            return None
        prices = [p for p in base.prices.all() if p.price_type.is_default]
        return str(min(prices, key=lambda p: p.min_quantity).price) if prices else None

    def get_barcode(self, obj):
        base = self._base(obj)
        codes = [b.barcode for b in base.barcodes.all()] if base else []
        return codes[0] if codes else None

    def get_is_low(self, obj):
        return obj.min_stock > 0 and obj.stock_quantity < obj.min_stock

    def to_representation(self, obj):
        data = super().to_representation(obj)
        request = self.context.get("request")
        if request and not request.user.has_code("stock.view_cost"):
            data.pop("last_cost_price", None)
        return data


class ProductSerializer(ProductListSerializer):
    packages = PackageSerializer(many=True)

    class Meta(ProductListSerializer.Meta):
        fields = ProductListSerializer.Meta.fields + ["ikpu_code", "description", "packages", "created_at", "updated_at"]
        read_only_fields = ["last_cost_price", "created_at", "updated_at"]

    def validate_packages(self, packages):
        if sum(1 for p in packages if p.get("is_base")) != 1:
            raise serializers.ValidationError("Aynan bitta asosiy qadoq bo'lishi kerak.")
        for p in packages:
            if p.get("is_base") and Decimal(p.get("ratio", 1)) != 1:
                raise serializers.ValidationError("Asosiy qadoq nisbati 1 bo'lishi kerak.")
            if Decimal(p.get("ratio", 1)) <= 0:
                raise serializers.ValidationError("Nisbat musbat bo'lishi kerak.")
        codes = [c for p in packages for c in p.get("barcodes", [])]
        if len(codes) != len(set(codes)):
            raise serializers.ValidationError("Shtrix-kodlar takrorlangan.")
        return packages

    def validate(self, attrs):
        if attrs.get("is_weighted") and not attrs.get("plu_code") and not (self.instance and self.instance.plu_code):
            raise serializers.ValidationError({"plu_code": "Tortiladigan tovar uchun PLU kodi kerak."})
        return attrs

    @transaction.atomic
    def create(self, validated):
        packages = validated.pop("packages")
        product = Product.objects.create(**validated)
        # yangi tovarning boshlang'ich narxlari product.manage bilan kiritiladi
        self._save_packages(product, packages, creating=True)
        return product

    @transaction.atomic
    def update(self, instance, validated):
        packages = validated.pop("packages", None)
        for k, v in validated.items():
            setattr(instance, k, v)
        instance.save()
        if packages is not None:
            self._save_packages(instance, packages)
        return instance

    def _save_packages(self, product, packages, creating=False):
        user = self.context["request"].user
        can_change_price = user.has_code("price.change")
        existing = {p.id: p for p in product.packages.all()}
        # Olib tashlangan qadoqlar avval nofaol qilinadi va shtrix-kodlari bo'shatiladi: aks holda kodni
        # yangi qadoqqa o'tkazib bo'lmasdi ("boshqa tovarda bor"), skaner esa o'lik qadoqni topardi
        incoming_ids = {d.get("id") for d in packages if d.get("id")}
        for pid, pkg in existing.items():
            if pid not in incoming_ids:
                pkg.barcodes.all().delete()
                if pkg.is_active:
                    pkg.is_active = False
                    pkg.save(update_fields=["is_active"])
        # asosiy qadoq unique cheklovi uchun avval eskisini tushiramiz
        product.packages.filter(is_base=True).update(is_base=False)
        for data in packages:
            barcodes = data.pop("barcodes", None)
            prices = data.pop("prices", None)
            pid = data.pop("id", None)
            if pid and pid in existing:
                pkg = existing[pid]
                # Nisbat o'zgarsa birlik narxi ham o'zgaradi — bu ham narx o'zgarishi
                if (
                    "ratio" in data
                    and not can_change_price
                    and Decimal(data["ratio"]).quantize(Decimal("0.001")) != Decimal(pkg.ratio).quantize(Decimal("0.001"))
                    and pkg.prices.exists()
                ):
                    raise BusinessError("Narxli qadoq nisbatini o'zgartirishga ruxsatingiz yo'q (narxni o'zgartirish huquqi kerak).")
                for k, v in data.items():
                    setattr(pkg, k, v)
                pkg.save()
            else:
                pkg = ProductPackage.objects.create(product=product, **data)
            if barcodes is not None:
                # Ilgari nofaol qilingan qadoqlarda qolib ketgan kodlar ham bo'shatiladi
                ProductBarcode.objects.filter(barcode__in=barcodes, package__is_active=False).exclude(package=pkg).delete()
                taken = ProductBarcode.objects.filter(barcode__in=barcodes).exclude(package=pkg).first()
                if taken:
                    raise BusinessError(f"Shtrix-kod {taken.barcode} boshqa tovarda bor: {taken.package}.")
                pkg.barcodes.exclude(barcode__in=barcodes).delete()
                have = set(pkg.barcodes.values_list("barcode", flat=True))
                ProductBarcode.objects.bulk_create([ProductBarcode(package=pkg, barcode=c) for c in barcodes if c not in have])
            if prices is not None:
                self._save_prices(pkg, prices, user, creating=creating)

    def _save_prices(self, pkg, prices, user, creating=False):
        current = {(p.price_type_id, p.min_quantity): p.price for p in pkg.prices.all()}
        wanted = {(p["price_type"].id, Decimal(p.get("min_quantity") or 1).quantize(Decimal("0.001"))): p for p in prices}
        changed = any(current.get(k) != Decimal(v["price"]).quantize(Decimal("0.01")) for k, v in wanted.items()) or any(
            k not in wanted for k in current
        )
        # Faqat yangi tovarning boshlang'ich narxlari huquqsiz kiritiladi. Mavjud tovarga yangi qadoq
        # (masalan, yangi asosiy qadoq 1 so'mdan) qo'shish ham narx o'zgarishi hisoblanadi.
        if changed and not creating and not user.has_code("price.change"):
            raise BusinessError("Narxni o'zgartirishga ruxsatingiz yo'q.")
        for (pt_id, minq), p in wanted.items():
            set_price(pkg, p["price_type"], p["price"], user=user, min_quantity=minq)
        for (pt_id, minq) in current:
            if (pt_id, minq) not in wanted:
                set_price(pkg, PriceType.objects.get(pk=pt_id), None, user=user, min_quantity=minq)


class PriceHistorySerializer(serializers.ModelSerializer):
    package_name = serializers.CharField(source="package.name", read_only=True)
    price_type_name = serializers.CharField(source="price_type.name", read_only=True)
    changed_by_name = serializers.CharField(source="changed_by.__str__", read_only=True)

    class Meta:
        model = PriceHistory
        fields = [
            "id", "created_at", "package", "package_name", "price_type", "price_type_name", "min_quantity",
            "old_price", "new_price", "source", "purchase", "changed_by", "changed_by_name", "reason",
        ]


class CategoryViewSet(viewsets.ModelViewSet):
    queryset = Category.objects.select_related("parent").annotate(products_count=Count("products"))
    serializer_class = CategorySerializer
    required_perms = READ_WRITE
    pagination_class = None
    filterset_fields = ["parent", "is_active"]
    search_fields = ["name"]


class UnitViewSet(viewsets.ModelViewSet):
    queryset = Unit.objects.all()
    serializer_class = UnitSerializer
    required_perms = READ_WRITE
    pagination_class = None


class PriceTypeViewSet(viewsets.ModelViewSet):
    queryset = PriceType.objects.all()
    serializer_class = PriceTypeSerializer
    required_perms = READ_WRITE
    pagination_class = None

    @transaction.atomic
    def perform_save(self, serializer):
        if serializer.validated_data.get("is_default"):
            PriceType.objects.filter(is_default=True).update(is_default=False)
        elif not PriceType.objects.filter(is_default=True).exists():
            # standart tur umuman yo'q bo'lsa, saqlanayotgan tur standart bo'ladi
            serializer.validated_data["is_default"] = True
        serializer.save()

    perform_create = perform_update = perform_save

    def perform_destroy(self, instance):
        if instance.is_default:
            raise BusinessError("Standart narx turini o'chirib bo'lmaydi. Avval boshqa narx turini standart qiling.")
        instance.delete()


class ScaleBarcodeFormatViewSet(viewsets.ModelViewSet):
    queryset = ScaleBarcodeFormat.objects.all()
    serializer_class = ScaleBarcodeFormatSerializer
    required_perms = {"read": "product.view", "write": "settings.manage"}
    pagination_class = None


class ProductFilter(df.FilterSet):
    category = df.NumberFilter(method="filter_category")
    low_stock = df.BooleanFilter(method="filter_low")
    in_stock = df.BooleanFilter(method="filter_in_stock")

    class Meta:
        model = Product
        fields = ["is_active", "is_weighted", "track_expiry", "requires_marking", "unit"]

    def filter_category(self, qs, name, value):
        cat = Category.objects.filter(pk=value).first()
        return qs.filter(category_id__in=cat.descendant_ids()) if cat else qs.none()

    def filter_low(self, qs, name, value):
        from django.db.models import F

        return qs.filter(min_stock__gt=0, stock__quantity__lt=F("min_stock")) if value else qs

    def filter_in_stock(self, qs, name, value):
        return qs.filter(stock__quantity__gt=0) if value else qs.exclude(stock__quantity__gt=0)


class ProductViewSet(viewsets.ModelViewSet):
    required_perms = {"read": "product.view", "write": "product.manage", "scan": "product.view"}
    filterset_class = ProductFilter
    search_fields = ["name", "sku", "plu_code", "packages__barcodes__barcode"]
    ordering_fields = ["name", "stock_quantity", "created_at"]
    ordering_aliases = {"stock_quantity": "stock__quantity"}

    def get_queryset(self):
        prices = Prefetch("prices", queryset=ProductPrice.objects.select_related("price_type"))
        packages = Prefetch("packages", queryset=ProductPackage.objects.prefetch_related("barcodes", prices))
        return Product.objects.select_related("category", "unit", "stock").prefetch_related(packages).distinct()

    def get_serializer_class(self):
        return ProductListSerializer if self.action == "list" else ProductSerializer

    def perform_create(self, serializer):
        audit(self.request.user, "create", serializer.save())

    def perform_update(self, serializer):
        audit(self.request.user, "update", serializer.save())

    def perform_destroy(self, instance):
        if instance.movements.exists():
            raise BusinessError("Tovar harakatlari bor — o'chirib bo'lmaydi, nofaol qiling.")
        instance.delete()

    @action(detail=False)
    def scan(self, request):
        """GET /products/scan/?code=...&customer=... — kassa uchun tovar va narx."""
        result = find_by_code(request.query_params.get("code", ""))
        from apps.customers.models import Customer

        customer = Customer.objects.filter(pk=request.query_params.get("customer") or 0).first()
        pkg = result.package
        quantity = result.quantity or Decimal("1")
        price = resolve_price(pkg, customer.price_type if customer else None, quantity)
        if result.amount is not None:  # tarozi summasi
            quantity = (result.amount / price * pkg.ratio).quantize(Decimal("0.001")) if price else Decimal("1")
        return Response(
            {
                "product_id": pkg.product_id,
                "product_name": pkg.product.name,
                "package_id": pkg.id,
                "package_name": pkg.name,
                "ratio": pkg.ratio,
                "quantity": quantity,
                "unit_price": price,
                "stock_quantity": pkg.product.stock_quantity,
                "requires_marking": pkg.product.requires_marking,
                "is_weighted": pkg.product.is_weighted,
                "scale": result.quantity is not None or result.amount is not None,
            }
        )

    @action(detail=True)
    def price_history(self, request, pk=None):
        qs = PriceHistory.objects.filter(package__product_id=pk).select_related("package", "price_type", "changed_by")
        page = self.paginate_queryset(qs)
        return self.get_paginated_response(PriceHistorySerializer(page, many=True).data)
