from django.db import transaction
from rest_framework import serializers, viewsets

from .models import Promotion, PromotionItem


class PromotionItemSerializer(serializers.ModelSerializer):
    product_name = serializers.CharField(source="product.name", read_only=True, default=None)
    category_name = serializers.CharField(source="category.name", read_only=True, default=None)

    class Meta:
        model = PromotionItem
        fields = ["id", "product", "product_name", "category", "category_name", "quantity"]

    def validate(self, attrs):
        if bool(attrs.get("product")) == bool(attrs.get("category")):
            raise serializers.ValidationError("Tovar yoki kategoriyadan bittasini tanlang.")
        return attrs


class PromotionSerializer(serializers.ModelSerializer):
    items = PromotionItemSerializer(many=True, required=False)
    type_display = serializers.CharField(source="get_type_display", read_only=True)

    class Meta:
        model = Promotion
        fields = [
            "id", "name", "type", "type_display", "value", "buy_quantity", "free_quantity", "min_receipt_amount",
            "starts_at", "ends_at", "priority", "is_active", "items", "created_at",
        ]

    def validate(self, attrs):
        def current(name, default=None):
            # PATCH da kelmagan maydon uchun bazadagi qiymat olinadi
            return attrs.get(name, getattr(self.instance, name, default))

        t = current("type")
        items = attrs.get("items")
        value = current("value")
        buy_quantity = current("buy_quantity")
        free_quantity = current("free_quantity")
        min_receipt_amount = current("min_receipt_amount")
        starts_at, ends_at = current("starts_at"), current("ends_at")
        # Manfiy N/M guruhni 0 qiladi (N + M = 0) — har bir sotuvda nolga bo'lish xatosi
        if buy_quantity is not None and buy_quantity <= 0:
            raise serializers.ValidationError({"buy_quantity": "N musbat bo'lishi kerak."})
        if free_quantity is not None and free_quantity <= 0:
            raise serializers.ValidationError({"free_quantity": "M musbat bo'lishi kerak."})
        if value is not None and value < 0:
            raise serializers.ValidationError({"value": "Qiymat manfiy bo'lmaydi."})
        if starts_at and ends_at and ends_at <= starts_at:
            raise serializers.ValidationError({"ends_at": "Tugash vaqti boshlanishdan keyin bo'lishi kerak."})
        if t == Promotion.Type.BUY_X_GET_Y and not (buy_quantity and free_quantity):
            raise serializers.ValidationError("N va M miqdorlarini kiriting.")
        if t == Promotion.Type.RECEIPT_THRESHOLD and min_receipt_amount is None:
            raise serializers.ValidationError({"min_receipt_amount": "Chek summasi chegarasini kiriting."})
        if t == Promotion.Type.BUNDLE and items is not None and any(
            not i.get("product") or not i.get("quantity") or i["quantity"] <= 0 for i in items
        ):
            raise serializers.ValidationError("Komplekt uchun har bir qatorda tovar va musbat miqdor bo'lishi kerak.")
        if t == Promotion.Type.BUNDLE and not (value and value > 0):
            # 0 narxli komplekt tovarlarni tekin qilib yuboradi
            raise serializers.ValidationError({"value": "Komplekt narxi musbat bo'lishi kerak."})
        if t in (Promotion.Type.PERCENT, Promotion.Type.RECEIPT_THRESHOLD) and value is not None and value > 100:
            raise serializers.ValidationError({"value": "Foiz 100 dan oshmaydi."})
        if t != Promotion.Type.RECEIPT_THRESHOLD and items is not None and not items:
            raise serializers.ValidationError({"items": "Kamida bitta tovar yoki kategoriya tanlang."})
        return attrs

    @transaction.atomic
    def create(self, validated):
        items = validated.pop("items", [])
        promo = Promotion.objects.create(**validated)
        PromotionItem.objects.bulk_create([PromotionItem(promotion=promo, **i) for i in items])
        return promo

    @transaction.atomic
    def update(self, instance, validated):
        items = validated.pop("items", None)
        for k, v in validated.items():
            setattr(instance, k, v)
        instance.save()
        if items is not None:
            instance.items.all().delete()
            PromotionItem.objects.bulk_create([PromotionItem(promotion=instance, **i) for i in items])
        return instance


class PromotionViewSet(viewsets.ModelViewSet):
    queryset = Promotion.objects.prefetch_related("items__product", "items__category")
    serializer_class = PromotionSerializer
    filterset_fields = ["type", "is_active"]
    search_fields = ["name"]
    required_perms = {"read": "product.view", "write": "promotion.manage"}
