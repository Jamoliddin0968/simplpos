from datetime import timedelta
from decimal import Decimal

from django.db import transaction
from django.db.models import Count
from django.utils import timezone
from django_filters import rest_framework as df
from rest_framework import mixins, serializers, viewsets
from rest_framework.decorators import action
from rest_framework.response import Response

from apps.core.models import DocumentSequence, Store
from apps.core.utils import r2

from .models import Batch, Inventory, InventoryItem, StockMovement, WriteOff, WriteOffItem
from .services import (
    approve_write_off,
    cancel_inventory,
    cancel_write_off,
    complete_inventory,
    create_inventory,
    lock_draft_write_off,
    save_inventory_counts,
    start_inventory,
)


class HideCostMixin:
    """`stock.view_cost` ruxsati bo'lmasa tannarx va undan hisoblangan summalar javobdan olib tashlanadi
    (catalog.api.ProductListSerializer bilan bir xil qoida). Ichki serializerlar ham `request`ni
    ildiz serializer kontekstidan oladi."""

    cost_fields: tuple[str, ...] = ()

    def to_representation(self, obj):
        data = super().to_representation(obj)
        request = self.context.get("request")
        if request and not request.user.has_code("stock.view_cost"):
            for f in self.cost_fields:
                data.pop(f, None)
        return data


class BatchSerializer(HideCostMixin, serializers.ModelSerializer):
    cost_fields = ("cost_price",)

    product_name = serializers.CharField(source="product.name", read_only=True)
    days_left = serializers.SerializerMethodField()

    class Meta:
        model = Batch
        fields = [
            "id", "product", "product_name", "source", "purchase_item", "batch_number", "expiry_date", "days_left",
            "cost_price", "initial_quantity", "remaining_quantity", "received_at",
        ]

    # Partiya qoldig'i — inventory.BatchStock modelidan
    remaining_quantity = serializers.DecimalField(max_digits=12, decimal_places=3, read_only=True)

    def get_days_left(self, obj):
        return (obj.expiry_date - timezone.localdate()).days if obj.expiry_date else None


class BatchFilter(df.FilterSet):
    available = df.BooleanFilter(method="filter_available")
    expiring = df.BooleanFilter(method="filter_expiring", label="Muddati yaqin yoki o'tgan")
    # Ta'minotchiga qaytarish uchun: faqat shu ta'minotchi / kirimdan kelgan partiyalar
    supplier = df.NumberFilter(field_name="purchase_item__purchase__supplier")
    purchase = df.NumberFilter(field_name="purchase_item__purchase")

    class Meta:
        model = Batch
        fields = ["product", "source"]

    def filter_available(self, qs, name, value):
        return qs.filter(stock__quantity__gt=0) if value else qs.exclude(stock__quantity__gt=0)

    def filter_expiring(self, qs, name, value):
        if not value:
            return qs
        limit = timezone.localdate() + timedelta(days=Store.load().expiry_warning_days)
        return qs.filter(stock__quantity__gt=0, expiry_date__lte=limit)


class BatchViewSet(viewsets.ReadOnlyModelViewSet):
    queryset = Batch.objects.select_related("product", "stock").order_by("expiry_date", "received_at")
    serializer_class = BatchSerializer
    filterset_class = BatchFilter
    search_fields = ["product__name", "batch_number"]
    ordering_fields = ["expiry_date", "received_at", "remaining_quantity"]
    ordering_aliases = {"remaining_quantity": "stock__quantity"}
    required_perms = {"*": "report.stock"}


class StockMovementSerializer(HideCostMixin, serializers.ModelSerializer):
    cost_fields = ("cost_price",)
    product_name = serializers.CharField(source="product.name", read_only=True)
    user_name = serializers.CharField(source="user.__str__", read_only=True)
    type_display = serializers.CharField(source="get_type_display", read_only=True)
    status_display = serializers.CharField(source="get_status_display", read_only=True)

    class Meta:
        model = StockMovement
        fields = [
            "id", "created_at", "product", "product_name", "batch", "type", "type_display", "status", "status_display",
            "quantity", "balance_after",
            "cost_price", "document_type", "document_id", "document_item_id", "user", "user_name",
        ]


class StockMovementViewSet(viewsets.ReadOnlyModelViewSet):
    queryset = StockMovement.objects.select_related("product", "user")
    serializer_class = StockMovementSerializer
    filterset_fields = {
        "product": ["exact"], "batch": ["exact"], "type": ["exact"], "status": ["exact"],
        "created_at": ["date__gte", "date__lte"],
    }
    search_fields = ["product__name"]
    required_perms = {"*": "report.stock"}


# ---------------- Inventarizatsiya ----------------


class InventoryItemSerializer(HideCostMixin, serializers.ModelSerializer):
    cost_fields = ("cost_price", "difference_amount")
    product_name = serializers.CharField(source="product.name", read_only=True)
    batch_expiry = serializers.DateField(source="batch.expiry_date", read_only=True, default=None)

    class Meta:
        model = InventoryItem
        fields = [
            "id", "product", "product_name", "batch", "batch_expiry", "expected_quantity", "actual_quantity",
            "difference", "cost_price", "difference_amount",
        ]
        read_only_fields = ["product", "batch", "expected_quantity", "difference", "cost_price", "difference_amount"]


class InventoryCountSerializer(serializers.Serializer):
    id = serializers.IntegerField(min_value=1)
    actual_quantity = serializers.DecimalField(
        max_digits=12, decimal_places=3, min_value=Decimal("0"), allow_null=True, required=False,
    )


class InventorySerializer(HideCostMixin, serializers.ModelSerializer):
    cost_fields = ("shortage_amount", "surplus_amount")
    responsible_user_name = serializers.CharField(source="responsible_user.__str__", read_only=True)
    category_name = serializers.CharField(source="category.name", read_only=True, default=None)
    items_count = serializers.SerializerMethodField()

    def get_items_count(self, obj) -> int:
        # Ro'yxatda annotate qilingan; yaratish/boshlash javobida — alohida so'rov
        return obj.items_count if hasattr(obj, "items_count") else obj.items.count()

    class Meta:
        model = Inventory
        fields = [
            "id", "number", "status", "category", "category_name", "responsible_user", "responsible_user_name",
            "started_at", "completed_at", "shortage_amount", "surplus_amount", "created_by", "note", "items_count", "created_at",
        ]
        read_only_fields = ["number", "status", "started_at", "completed_at", "shortage_amount", "surplus_amount", "created_by"]


class InventoryViewSet(mixins.ListModelMixin, mixins.RetrieveModelMixin, mixins.CreateModelMixin, viewsets.GenericViewSet):
    queryset = Inventory.objects.select_related("responsible_user", "category").annotate(items_count=Count("items")).order_by("-id")
    serializer_class = InventorySerializer
    filterset_fields = ["status"]
    required_perms = {"*": "inventory.manage"}

    def perform_create(self, serializer):
        d = serializer.validated_data
        serializer.instance = create_inventory(
            user=self.request.user, responsible_user=d["responsible_user"], category=d.get("category"), note=d.get("note", "")
        )

    @action(detail=True, methods=["post"])
    def start(self, request, pk=None):
        return Response(self.get_serializer(start_inventory(self.get_object())).data)

    @action(detail=True, methods=["get", "post"])
    def items(self, request, pk=None):
        """GET — qatorlar; POST [{id, actual_quantity}] — sanalgan miqdorlarni saqlash."""
        inv = self.get_object()
        if request.method == "POST":
            counts = InventoryCountSerializer(data=request.data, many=True)
            counts.is_valid(raise_exception=True)
            save_inventory_counts(inv, counts.validated_data)
        qs = inv.items.select_related("product", "batch").order_by("product__name")
        search = request.query_params.get("search")
        if search:
            qs = qs.filter(product__name__icontains=search)
        page = self.paginate_queryset(qs)
        return self.get_paginated_response(
            InventoryItemSerializer(page, many=True, context=self.get_serializer_context()).data
        )

    @action(detail=True, methods=["post"])
    def complete(self, request, pk=None):
        return Response(self.get_serializer(complete_inventory(self.get_object(), request.user)).data)

    @action(detail=True, methods=["post"])
    def cancel(self, request, pk=None):
        return Response(self.get_serializer(cancel_inventory(self.get_object())).data)


# ---------------- Hisobdan chiqarish ----------------


class WriteOffItemSerializer(HideCostMixin, serializers.ModelSerializer):
    cost_fields = ("cost_price", "total")
    product_name = serializers.CharField(source="product.name", read_only=True)
    batch_expiry = serializers.DateField(source="batch.expiry_date", read_only=True, default=None)

    class Meta:
        model = WriteOffItem
        fields = ["id", "product", "product_name", "batch", "batch_expiry", "quantity", "cost_price", "total"]
        read_only_fields = ["cost_price", "total"]


class WriteOffSerializer(HideCostMixin, serializers.ModelSerializer):
    cost_fields = ("total_amount",)
    items = WriteOffItemSerializer(many=True)
    created_by_name = serializers.CharField(source="created_by.__str__", read_only=True)
    approved_by_name = serializers.CharField(source="approved_by.__str__", read_only=True, default=None)

    class Meta:
        model = WriteOff
        fields = [
            "id", "number", "reason", "status", "total_amount", "created_by", "created_by_name", "approved_by",
            "approved_by_name", "approved_at", "note", "items", "created_at",
        ]
        read_only_fields = ["number", "status", "total_amount", "created_by", "approved_by", "approved_at"]

    def validate_items(self, items):
        if not items:
            raise serializers.ValidationError("Kamida bitta qator kerak.")
        for i in items:
            if i["batch"].product_id != i["product"].id:
                raise serializers.ValidationError("Partiya tanlangan tovarga tegishli emas.")
        return items

    @transaction.atomic
    def create(self, validated):
        items = validated.pop("items")
        wo = WriteOff.objects.create(number=DocumentSequence.next("write_off"), **validated)
        WriteOffItem.objects.bulk_create(
            [WriteOffItem(write_off=wo, cost_price=i["batch"].cost_price, total=r2(i["quantity"] * i["batch"].cost_price), **i) for i in items]
        )
        return wo

    @transaction.atomic
    def update(self, instance, validated):
        # Bloklangan yangi nusxa: parallel tasdiqlangan hujjat rad etiladi, faqat tahrirlangan maydonlar yoziladi
        instance = lock_draft_write_off(instance)
        items = validated.pop("items", None)
        for k, v in validated.items():
            setattr(instance, k, v)
        instance.save(update_fields=[*validated, "updated_at"])
        if items is not None:
            instance.items.all().delete()
            WriteOffItem.objects.bulk_create(
                [WriteOffItem(write_off=instance, cost_price=i["batch"].cost_price, total=r2(i["quantity"] * i["batch"].cost_price), **i) for i in items]
            )
        return instance


class WriteOffViewSet(mixins.ListModelMixin, mixins.RetrieveModelMixin, mixins.CreateModelMixin, mixins.UpdateModelMixin, viewsets.GenericViewSet):
    queryset = WriteOff.objects.select_related("created_by", "approved_by").prefetch_related("items__product", "items__batch")
    serializer_class = WriteOffSerializer
    filterset_fields = ["status", "reason"]
    search_fields = ["number"]
    required_perms = {"*": "write_off.create", "approve": "write_off.approve"}

    def perform_create(self, serializer):
        serializer.save(created_by=self.request.user)

    @action(detail=True, methods=["post"])
    def approve(self, request, pk=None):
        return Response(self.get_serializer(approve_write_off(self.get_object(), request.user)).data)

    @action(detail=True, methods=["post"])
    def cancel(self, request, pk=None):
        return Response(self.get_serializer(cancel_write_off(self.get_object(), request.user)).data)
