from decimal import Decimal

from django.db import transaction
from rest_framework import mixins, serializers, viewsets
from rest_framework.decorators import action
from rest_framework.response import Response

from apps.cashbox.models import PaymentMethod, Shift
from apps.core.exceptions import BusinessError
from apps.core.models import DocumentSequence
from apps.core.utils import audit, r2, r3

from . import services
from .models import Purchase, PurchaseItem, Supplier, SupplierPayment, SupplierReturn, SupplierReturnItem, SupplierTransaction


class SupplierSerializer(serializers.ModelSerializer):
    class Meta:
        model = Supplier
        fields = ["id", "name", "contact_person", "phone", "inn", "address", "debt_balance", "is_active", "note", "created_at"]
        read_only_fields = ["debt_balance"]


class SupplierTransactionSerializer(serializers.ModelSerializer):
    type_display = serializers.CharField(source="get_type_display", read_only=True)

    class Meta:
        model = SupplierTransaction
        fields = ["id", "created_at", "type", "type_display", "amount", "balance_after", "document_type", "document_id", "note"]


class PurchaseItemSerializer(serializers.ModelSerializer):
    product_name = serializers.CharField(source="product.name", read_only=True)
    package_name = serializers.CharField(source="package.name", read_only=True)
    track_expiry = serializers.BooleanField(source="product.track_expiry", read_only=True)

    class Meta:
        model = PurchaseItem
        fields = [
            "id", "product", "product_name", "package", "package_name", "track_expiry", "quantity", "base_quantity",
            "cost_price", "total", "batch_number", "expiry_date", "new_retail_price",
        ]
        read_only_fields = ["base_quantity", "total"]
        extra_kwargs = {
            "cost_price": {"min_value": Decimal("0")},
            "new_retail_price": {"min_value": Decimal("0.01")},
        }

    def validate(self, attrs):
        if attrs["package"].product_id != attrs["product"].id:
            raise serializers.ValidationError("Qadoq tanlangan tovarga tegishli emas.")
        if attrs["quantity"] <= 0:
            raise serializers.ValidationError({"quantity": "Miqdor musbat bo'lishi kerak."})
        if attrs["product"].track_expiry and not attrs.get("expiry_date"):
            raise serializers.ValidationError({"expiry_date": f"'{attrs['product'].name}' uchun muddat majburiy."})
        return attrs


class PurchaseSerializer(serializers.ModelSerializer):
    items = PurchaseItemSerializer(many=True)
    supplier_name = serializers.CharField(source="supplier.name", read_only=True)
    created_by_name = serializers.CharField(source="created_by.__str__", read_only=True)
    received_by_name = serializers.CharField(source="received_by.__str__", read_only=True, default=None)
    paid_amount = serializers.SerializerMethodField()

    class Meta:
        model = Purchase
        fields = [
            "id", "number", "supplier", "supplier_name", "invoice_number", "invoice_date", "status", "total_amount",
            "paid_amount", "received_by", "received_by_name", "received_at", "created_by", "created_by_name", "note",
            "items", "created_at",
        ]
        read_only_fields = ["number", "status", "total_amount", "received_by", "received_at", "created_by"]

    def get_paid_amount(self, obj):
        return str(sum((p.amount for p in obj.payments.all() if p.status == "active"), r2(0)))

    def _save_items(self, purchase, items):
        purchase.items.all().delete()
        PurchaseItem.objects.bulk_create(
            [
                PurchaseItem(
                    purchase=purchase,
                    base_quantity=r3(i["quantity"] * i["package"].ratio),
                    total=r2(i["quantity"] * i["cost_price"]),
                    **i,
                )
                for i in items
            ]
        )
        services.recalc_purchase(purchase)

    @transaction.atomic
    def create(self, validated):
        items = validated.pop("items")
        if not items:
            raise BusinessError("Kamida bitta qator kerak.")
        purchase = Purchase.objects.create(number=DocumentSequence.next("purchase"), **validated)
        self._save_items(purchase, items)
        return purchase

    @transaction.atomic
    def update(self, instance, validated):
        # Bloklangan yangi nusxa: parallel `receive` holatni o'zgartirgan bo'lsa — rad etiladi,
        # va faqat tahrirlangan maydonlar yoziladi (holat, qabul qilgan ustidan yozilmaydi)
        instance = services.lock_draft_purchase(instance)
        items = validated.pop("items", None)
        for k, v in validated.items():
            setattr(instance, k, v)
        instance.save(update_fields=[*validated, "updated_at"])
        if items is not None:
            self._save_items(instance, items)
        return instance


class SupplierPaymentSerializer(serializers.ModelSerializer):
    supplier_name = serializers.CharField(source="supplier.name", read_only=True)
    payment_method_name = serializers.CharField(source="payment_method.name", read_only=True)
    purchase_number = serializers.CharField(source="purchase.number", read_only=True, default=None)
    paid_by_name = serializers.CharField(source="paid_by.__str__", read_only=True)

    class Meta:
        model = SupplierPayment
        fields = [
            "id", "number", "created_at", "supplier", "supplier_name", "purchase", "purchase_number", "payment_method",
            "payment_method_name", "shift", "amount", "paid_by", "paid_by_name", "status", "note",
        ]
        read_only_fields = ["number", "paid_by", "status"]


class SupplierReturnItemSerializer(serializers.ModelSerializer):
    product_name = serializers.CharField(source="product.name", read_only=True)
    batch_expiry = serializers.DateField(source="batch.expiry_date", read_only=True, default=None)

    class Meta:
        model = SupplierReturnItem
        fields = ["id", "product", "product_name", "batch", "batch_expiry", "base_quantity", "cost_price", "total"]
        read_only_fields = ["cost_price", "total"]


class SupplierReturnSerializer(serializers.ModelSerializer):
    items = SupplierReturnItemSerializer(many=True)
    supplier_name = serializers.CharField(source="supplier.name", read_only=True)

    class Meta:
        model = SupplierReturn
        fields = ["id", "number", "supplier", "supplier_name", "purchase", "status", "total_amount", "reason",
                  "created_by", "completed_at", "items", "created_at"]
        read_only_fields = ["number", "status", "total_amount", "created_by", "completed_at"]

    def validate(self, attrs):
        items = attrs.get("items")
        if items is None and self.partial:
            return attrs
        if not items:
            raise serializers.ValidationError({"items": "Kamida bitta qator kerak."})
        supplier = attrs.get("supplier", getattr(self.instance, "supplier", None))
        purchase = attrs["purchase"] if "purchase" in attrs else getattr(self.instance, "purchase", None)
        if purchase is not None and purchase.supplier_id != supplier.id:
            raise serializers.ValidationError({"purchase": "Kirim bu ta'minotchiga tegishli emas."})
        for i in items:
            try:
                services.check_return_batch(
                    i["batch"], product_id=i["product"].id, supplier_id=supplier.id,
                    purchase_id=purchase.id if purchase else None,
                )
            except BusinessError as e:
                raise serializers.ValidationError({"items": str(e.detail)})
        return attrs

    def _rows(self, sr, items):
        return [SupplierReturnItem(supplier_return=sr, cost_price=i["batch"].cost_price,
                                   total=r2(i["base_quantity"] * i["batch"].cost_price), **i) for i in items]

    @transaction.atomic
    def create(self, validated):
        items = validated.pop("items")
        sr = SupplierReturn.objects.create(number=DocumentSequence.next("supplier_return"), **validated)
        SupplierReturnItem.objects.bulk_create(self._rows(sr, items))
        sr.total_amount = r2(sum(i.total for i in sr.items.all()))
        sr.save(update_fields=["total_amount"])
        return sr

    @transaction.atomic
    def update(self, instance, validated):
        # Bloklangan yangi nusxa: yakunlangan qaytarish qoralamaga qaytib, ikkinchi marta yakunlanmasin
        instance = services.lock_draft_return(instance)
        items = validated.pop("items", None)
        fields = [*validated, "updated_at"]
        for k, v in validated.items():
            setattr(instance, k, v)
        if items is not None:
            instance.items.all().delete()
            SupplierReturnItem.objects.bulk_create(self._rows(instance, items))
            instance.total_amount = r2(sum(i.total for i in instance.items.all()))
            fields.append("total_amount")
        instance.save(update_fields=fields)
        return instance


class PaymentInSerializer(serializers.Serializer):
    payment_method = serializers.PrimaryKeyRelatedField(queryset=PaymentMethod.objects.filter(is_active=True))
    amount = serializers.DecimalField(max_digits=14, decimal_places=2, min_value=Decimal("0.01"))
    purchase = serializers.PrimaryKeyRelatedField(queryset=Purchase.objects.all(), required=False, allow_null=True)
    shift = serializers.PrimaryKeyRelatedField(queryset=Shift.objects.all(), required=False, allow_null=True)
    note = serializers.CharField(required=False, allow_blank=True, default="")


class SupplierViewSet(viewsets.ModelViewSet):
    queryset = Supplier.objects.all()
    serializer_class = SupplierSerializer
    filterset_fields = ["is_active"]
    search_fields = ["name", "phone", "inn", "contact_person"]
    ordering_fields = ["name", "debt_balance"]
    required_perms = {"read": "purchase.create", "write": "supplier.manage", "pay": "supplier.payment",
                      "statement": "supplier.manage", "adjust": "supplier.manage"}

    def perform_destroy(self, instance):
        if instance.purchases.exists() or instance.transactions.exists():
            raise BusinessError("Ta'minotchida hujjatlar bor — o'chirib bo'lmaydi, nofaol qiling.")
        instance.delete()

    @action(detail=True, methods=["post"])
    def pay(self, request, pk=None):
        s = PaymentInSerializer(data=request.data)
        s.is_valid(raise_exception=True)
        d = s.validated_data
        # Smena ochiqligi va foydalanuvchi uning faol kassiri ekanligi servisda (bloklangan holda) tekshiriladi
        p = services.pay_supplier(self.get_object(), payment_method=d["payment_method"], amount=d["amount"],
                                  user=request.user, purchase=d.get("purchase"), shift=d.get("shift"), note=d.get("note", ""))
        return Response(SupplierPaymentSerializer(p).data, status=201)

    @action(detail=True)
    def statement(self, request, pk=None):
        return Response(services.statement(self.get_object(), request.query_params.get("date_from"), request.query_params.get("date_to")))

    @action(detail=True, methods=["post"])
    def adjust(self, request, pk=None):
        from apps.customers.api import AdjustInSerializer

        s = AdjustInSerializer(data=request.data)
        s.is_valid(raise_exception=True)
        supplier = self.get_object()
        tx = services.adjust_balance(supplier, s.validated_data["amount"], user=request.user,
                                     note=s.validated_data["note"], opening=s.validated_data["opening"])
        audit(request.user, "adjust_balance", supplier, new={"amount": str(tx.amount), "note": tx.note})
        return Response(SupplierTransactionSerializer(tx).data, status=201)


class PurchaseViewSet(mixins.ListModelMixin, mixins.RetrieveModelMixin, mixins.CreateModelMixin, mixins.UpdateModelMixin, viewsets.GenericViewSet):
    queryset = Purchase.objects.select_related("supplier", "created_by", "received_by").prefetch_related(
        "items__product", "items__package", "payments"
    )
    serializer_class = PurchaseSerializer
    filterset_fields = {"supplier": ["exact"], "status": ["exact"], "created_at": ["date__gte", "date__lte"]}
    search_fields = ["number", "invoice_number", "supplier__name"]
    required_perms = {"*": "purchase.create", "receive": "purchase.receive"}

    def perform_create(self, serializer):
        serializer.save(created_by=self.request.user)

    @action(detail=True, methods=["post"])
    def receive(self, request, pk=None):
        p = services.receive_purchase(self.get_object(), request.user)
        audit(request.user, "receive", p)
        return Response(self.get_serializer(Purchase.objects.get(pk=p.pk)).data)

    @action(detail=True, methods=["post"])
    def cancel(self, request, pk=None):
        p = services.cancel_purchase(self.get_object(), request.user)
        audit(request.user, "cancel", p)
        return Response(self.get_serializer(p).data)


class SupplierPaymentViewSet(mixins.ListModelMixin, mixins.RetrieveModelMixin, viewsets.GenericViewSet):
    queryset = SupplierPayment.objects.select_related("supplier", "payment_method", "purchase", "paid_by")
    serializer_class = SupplierPaymentSerializer
    filterset_fields = {"supplier": ["exact"], "purchase": ["exact"], "status": ["exact"], "created_at": ["date__gte", "date__lte"]}
    search_fields = ["number", "supplier__name"]
    # To'lov qilish huquqi bekor qilishga yetmaydi (mijoz tomonida ham customer.manage)
    required_perms = {"*": "supplier.payment", "cancel": "supplier.manage"}

    @action(detail=True, methods=["post"])
    def cancel(self, request, pk=None):
        p = services.cancel_supplier_payment(self.get_object(), request.user, request.data.get("reason", ""))
        audit(request.user, "cancel", p)
        return Response(self.get_serializer(p).data)


class SupplierReturnViewSet(mixins.ListModelMixin, mixins.RetrieveModelMixin, mixins.CreateModelMixin, mixins.UpdateModelMixin, viewsets.GenericViewSet):
    queryset = SupplierReturn.objects.select_related("supplier").prefetch_related("items__product", "items__batch")
    serializer_class = SupplierReturnSerializer
    filterset_fields = ["supplier", "status", "purchase"]
    search_fields = ["number", "supplier__name"]
    required_perms = {"*": "supplier.return"}

    def perform_create(self, serializer):
        serializer.save(created_by=self.request.user)

    @action(detail=True, methods=["post"])
    def complete(self, request, pk=None):
        sr = services.complete_supplier_return(self.get_object(), request.user)
        audit(request.user, "complete", sr, new={"total": str(sr.total_amount)})
        return Response(self.get_serializer(sr).data)

    @action(detail=True, methods=["post"])
    def cancel(self, request, pk=None):
        sr = services.cancel_supplier_return(self.get_object(), request.user)
        audit(request.user, "cancel", sr)
        return Response(self.get_serializer(sr).data)
