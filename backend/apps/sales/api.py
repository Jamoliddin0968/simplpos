import hashlib
import json

from django.db import transaction
from django.db.models import F
from django.db.models.functions import Coalesce
from django_filters import rest_framework as df
from rest_framework import mixins, serializers, status, viewsets
from rest_framework.decorators import action
from rest_framework.generics import get_object_or_404
from rest_framework.response import Response

from apps.cashbox.models import Shift
from apps.core.exceptions import BusinessError
from apps.users.api import resolve_approver

from . import services
from .models import SALE_ACTIVE_STATUSES, OfflineLease, FiscalReceipt, Sale, SaleItem, SalePayment, SaleReturn, SaleReturnItem


class SaleItemSerializer(serializers.ModelSerializer):
    product_name = serializers.CharField(source="product.name", read_only=True)
    package_name = serializers.CharField(source="package.name", read_only=True)
    promotion_name = serializers.CharField(source="promotion.name", read_only=True, default=None)
    markings = serializers.SlugRelatedField(slug_field="marking_code", many=True, read_only=True)

    class Meta:
        model = SaleItem
        fields = [
            "id", "product", "product_name", "package", "package_name", "quantity", "ratio", "base_quantity", "unit_price",
            "discount_amount", "promotion", "promotion_name", "total", "net_total", "cost_amount", "returned_quantity", "ikpu_code",
            "vat_percent", "vat_amount", "markings",
        ]


class SalePaymentSerializer(serializers.ModelSerializer):
    payment_method_name = serializers.CharField(source="payment_method.name", read_only=True)

    class Meta:
        model = SalePayment
        fields = ["id", "payment_method", "payment_method_name", "amount", "received_amount", "change_amount", "transaction_ref"]


class SaleListSerializer(serializers.ModelSerializer):
    created_at = serializers.DateTimeField(source="occurred_at", read_only=True)
    received_at = serializers.DateTimeField(source="created_at", read_only=True)
    cashier_name = serializers.CharField(source="cashier.__str__", read_only=True)
    customer_name = serializers.CharField(source="customer.full_name", read_only=True, default=None)
    cash_register_name = serializers.CharField(source="shift.cash_register.name", read_only=True)
    debt_remaining = serializers.DecimalField(max_digits=14, decimal_places=2, read_only=True)

    class Meta:
        model = Sale
        fields = [
            "id", "number", "created_at", "received_at", "shift", "cash_register_name", "cashier", "cashier_name", "customer",
            "customer_name", "status", "subtotal", "items_discount", "receipt_discount", "total_amount", "vat_amount",
            "paid_amount", "debt_amount", "debt_paid_amount", "debt_remaining", "debt_due_date",
        ]


class SaleDetailSerializer(SaleListSerializer):
    items = SaleItemSerializer(many=True, read_only=True)
    payments = SalePaymentSerializer(many=True, read_only=True)
    price_type_name = serializers.CharField(source="price_type.name", read_only=True)
    receipt_promotion_name = serializers.CharField(source="receipt_promotion.name", read_only=True, default=None)
    discount_approved_by_name = serializers.CharField(source="discount_approved_by.__str__", read_only=True, default=None)
    cancelled_by_name = serializers.CharField(source="cancelled_by.__str__", read_only=True, default=None)
    returns = serializers.SerializerMethodField()

    class Meta(SaleListSerializer.Meta):
        fields = SaleListSerializer.Meta.fields + [
            "price_type", "price_type_name", "receipt_promotion", "receipt_promotion_name", "discount_approved_by",
            "discount_approved_by_name", "cancelled_by", "cancelled_by_name", "cancelled_at", "cancel_reason", "note",
            "items", "payments", "returns",
        ]

    def get_returns(self, obj):
        return [{"id": r.id, "number": r.number, "total_amount": str(r.total_amount), "created_at": r.created_at} for r in obj.returns.all()]


class LineInSerializer(serializers.Serializer):
    package_id = serializers.IntegerField(required=False)
    barcode = serializers.CharField(required=False)
    quantity = serializers.DecimalField(max_digits=12, decimal_places=3, required=False)
    discount_amount = serializers.DecimalField(max_digits=14, decimal_places=2, required=False, default=0)
    marking_codes = serializers.ListField(child=serializers.CharField(), required=False)


class PaymentInSerializer(serializers.Serializer):
    payment_method_id = serializers.IntegerField()
    amount = serializers.DecimalField(max_digits=14, decimal_places=2)
    received_amount = serializers.DecimalField(max_digits=14, decimal_places=2, required=False, allow_null=True)
    transaction_ref = serializers.CharField(required=False, allow_blank=True)


class QuoteInSerializer(serializers.Serializer):
    shift_id = serializers.IntegerField(required=False)
    items = LineInSerializer(many=True)
    customer_id = serializers.IntegerField(required=False, allow_null=True)
    receipt_discount = serializers.DecimalField(max_digits=14, decimal_places=2, required=False, default=0)
    approver_username = serializers.CharField(required=False, allow_blank=True)
    approver_pin = serializers.CharField(required=False, allow_blank=True, write_only=True)


class SaleInSerializer(QuoteInSerializer):
    shift_id = serializers.IntegerField()
    payments = PaymentInSerializer(many=True, required=False, default=list)
    debt_due_date = serializers.DateField(required=False, allow_null=True)
    note = serializers.CharField(required=False, allow_blank=True, default="")
    idempotency_key = serializers.UUIDField(required=False, write_only=True)
    # Kassada ko'rsatilgan (oxirgi quote) summa. Berilsa va server summasidan farq qilsa — `total_changed` xatosi.
    expected_total = serializers.DecimalField(max_digits=14, decimal_places=2, required=False, allow_null=True)


class ReturnLineSerializer(serializers.Serializer):
    sale_item_id = serializers.IntegerField()
    quantity = serializers.DecimalField(max_digits=12, decimal_places=3)
    marking_codes = serializers.ListField(child=serializers.CharField(), required=False)


class ReturnInSerializer(serializers.Serializer):
    shift_id = serializers.IntegerField()
    items = ReturnLineSerializer(many=True)
    refund_method_id = serializers.IntegerField(required=False, allow_null=True)
    reason = serializers.CharField()


class SaleReturnItemSerializer(serializers.ModelSerializer):
    product_name = serializers.CharField(source="sale_item.product.name", read_only=True)

    class Meta:
        model = SaleReturnItem
        fields = ["id", "sale_item", "product_name", "quantity", "base_quantity", "amount", "cost_amount", "vat_amount"]


class SaleReturnSerializer(serializers.ModelSerializer):
    sale_number = serializers.CharField(source="sale.number", read_only=True)
    user_name = serializers.CharField(source="user.__str__", read_only=True)
    refund_method_name = serializers.CharField(source="refund_method.name", read_only=True, default=None)
    items = SaleReturnItemSerializer(many=True, read_only=True)

    class Meta:
        model = SaleReturn
        fields = [
            "id", "number", "created_at", "sale", "sale_number", "shift", "user", "user_name", "total_amount",
            "debt_reduction_amount", "refund_amount", "refund_method", "refund_method_name", "vat_amount", "reason", "items",
        ]


class FiscalReceiptSerializer(serializers.ModelSerializer):
    class Meta:
        model = FiscalReceipt
        exclude = ["request_payload", "response_payload"]


def _quote_response(q):
    return {
        "price_type": q.price_type.name,
        "subtotal": q.subtotal,
        "items_discount": q.items_discount,
        "receipt_promotion": q.receipt_promotion.name if q.receipt_promotion else None,
        "receipt_discount": q.receipt_discount,
        "total": q.total,
        "vat_amount": q.vat_amount,
        "needs_approval": q.needs_approval,
        "lines": [
            {
                "product_id": l.product.id,
                "product_name": l.product.name,
                "package_id": l.package.id,
                "package_name": l.package.name,
                "quantity": l.quantity,
                "unit_price": l.unit_price,
                "promotion": l.promotion.name if l.promotion else None,
                "promo_discount": l.promo_discount,
                "manual_discount": l.manual_discount,
                "total": l.total,
                "stock_quantity": l.product.stock_quantity,
            }
            for l in q.lines
        ],
    }


class SaleFilter(df.FilterSet):
    date_from = df.DateFilter(field_name="sale_time", lookup_expr="date__gte")
    date_to = df.DateFilter(field_name="sale_time", lookup_expr="date__lte")
    has_debt = df.BooleanFilter(method="filter_has_debt")
    overdue = df.BooleanFilter(method="filter_overdue")

    class Meta:
        model = Sale
        fields = ["status", "cashier", "customer", "shift", "shift__cash_register"]

    def filter_has_debt(self, qs, name, value):
        # Bekor qilingan chekning qarzi mijozdan olib tashlangan — qarzdorlar ro'yxatida chiqmasin
        return qs.filter(status__in=SALE_ACTIVE_STATUSES, debt_amount__gt=F("debt_paid_amount")) if value else qs

    def filter_overdue(self, qs, name, value):
        from django.utils import timezone

        if not value:
            return qs
        return qs.filter(status__in=SALE_ACTIVE_STATUSES, debt_amount__gt=F("debt_paid_amount"), debt_due_date__lt=timezone.localdate())


class SaleViewSet(mixins.ListModelMixin, mixins.RetrieveModelMixin, viewsets.GenericViewSet):
    filterset_class = SaleFilter
    search_fields = ["number", "customer__full_name", "customer__phone"]
    ordering_fields = ["created_at", "total_amount"]
    required_perms = {"read": "sale.create", "create": "sale.create", "quote": "sale.create", "cancel": "sale.cancel",
                      "do_return": "sale.return", "find": "sale.return"}

    def get_queryset(self):
        qs = Sale.objects.select_related("cashier", "customer", "shift__cash_register", "price_type").annotate(
            sale_time=Coalesce("offline_occurred_at", "created_at"),
        )
        if self.action == "retrieve":
            qs = self._with_details(qs)
        if not self.request.user.has_code("sale.view_all"):
            qs = qs.filter(cashier=self.request.user)
        return qs

    @staticmethod
    def _with_details(qs):
        """SaleDetailSerializer uchun kerakli bog'lanishlar (har qator uchun alohida so'rov bo'lmasin)."""
        return qs.select_related(
            "cashier", "customer", "shift__cash_register", "price_type", "receipt_promotion", "discount_approved_by",
            "cancelled_by",
        ).prefetch_related("items__product", "items__package", "items__promotion", "items__markings",
                           "payments__payment_method", "returns")

    def _detail(self, sale_id):
        return self._with_details(Sale.objects.all()).get(pk=sale_id)

    def get_serializer_class(self):
        return SaleListSerializer if self.action == "list" else SaleDetailSerializer

    def _approver(self, data):
        return resolve_approver(data.get("approver_username"), data.get("approver_pin"))

    @action(detail=False, methods=["post"])
    def quote(self, request):
        """Chekni saqlamasdan hisoblash (narx, aksiya, chegirma)."""
        s = QuoteInSerializer(data=request.data)
        s.is_valid(raise_exception=True)
        d = s.validated_data
        if d.get("shift_id") and OfflineLease.objects.filter(shift_id=d["shift_id"], active=True).exists():
            raise BusinessError("Bu smena oflayn kassaga biriktirilgan.")
        q = services.calculate(user=request.user, items=d["items"], customer_id=d.get("customer_id"),
                               receipt_discount=d.get("receipt_discount", 0), approver=self._approver(d))
        return Response(_quote_response(q))

    @transaction.atomic
    def create(self, request):
        s = SaleInSerializer(data=request.data)
        s.is_valid(raise_exception=True)
        d = s.validated_data
        key = d.get("idempotency_key")
        shifts = Shift.objects.select_for_update() if key else Shift.objects.all()
        shift = shifts.filter(pk=d["shift_id"]).first()
        if not shift:
            raise BusinessError("Smena topilmadi.")
        fingerprint = ""
        if key:
            # Only store a fingerprint of data that affects the sale. Never include the approval PIN.
            # expected_total — mijoz tomonidagi tekshiruv, chek maʼlumoti emas: qayta yuborishda quote yangilangan
            # bo'lsa ham o'sha chek qaytarilsin.
            data = {k: v for k, v in s.data.items() if k != "expected_total"}
            fingerprint = hashlib.sha256(json.dumps(data, sort_keys=True).encode()).hexdigest()
            previous = Sale.objects.filter(shift=shift, cashier=request.user, idempotency_key=key).first()
            if previous:
                if previous.request_fingerprint != fingerprint:
                    return Response(
                        {"detail": "Bu amal identifikatori boshqa chek maʼlumotlari bilan ishlatilgan."},
                        status=status.HTTP_409_CONFLICT,
                    )
                return Response(SaleDetailSerializer(self._detail(previous.pk)).data, status=status.HTTP_200_OK)
        sale = services.create_sale(
            user=request.user, shift=shift, items=d["items"], payments=d.get("payments", []),
            customer_id=d.get("customer_id"), receipt_discount=d.get("receipt_discount", 0), approver=self._approver(d),
            debt_due_date=d.get("debt_due_date"), note=d.get("note", ""),
            idempotency_key=key, request_fingerprint=fingerprint, expected_total=d.get("expected_total"),
        )
        return Response(SaleDetailSerializer(self._detail(sale.pk)).data, status=201)

    @action(detail=True, methods=["post"])
    def cancel(self, request, pk=None):
        reason = (request.data.get("reason") or "").strip()
        if not reason:
            raise BusinessError("Bekor qilish sababini kiriting.")
        sale = services.cancel_sale(self.get_object(), user=request.user, reason=reason)
        return Response(SaleDetailSerializer(self._detail(sale.pk)).data)

    @action(detail=True, methods=["post"], url_path="return")
    def do_return(self, request, pk=None):
        s = ReturnInSerializer(data=request.data)
        s.is_valid(raise_exception=True)
        d = s.validated_data
        shift = Shift.objects.filter(pk=d["shift_id"]).first()
        if not shift:
            raise BusinessError("Smena topilmadi.")
        sale = get_object_or_404(Sale, pk=pk)  # qaytarishda boshqa kassir chekini ham topish kerak
        ret = services.create_return(sale, user=request.user, shift=shift, items=d["items"],
                                     refund_method_id=d.get("refund_method_id"), reason=d["reason"])
        return Response(SaleReturnSerializer(ret).data, status=201)

    @action(detail=False)
    def find(self, request):
        """Qaytarish uchun chekni raqami bo'yicha topish: ?number=S-000001"""
        sale = self._with_details(Sale.objects.filter(number=request.query_params.get("number", ""))).first()
        if not sale:
            raise BusinessError("Chek topilmadi.")
        return Response(SaleDetailSerializer(sale).data)


class SaleReturnViewSet(viewsets.ReadOnlyModelViewSet):
    queryset = SaleReturn.objects.select_related("sale", "user", "refund_method").prefetch_related("items__sale_item__product")
    serializer_class = SaleReturnSerializer
    filterset_fields = {"sale": ["exact"], "shift": ["exact"], "user": ["exact"], "created_at": ["date__gte", "date__lte"]}
    search_fields = ["number", "sale__number"]
    required_perms = {"*": "sale.return"}


class FiscalReceiptViewSet(viewsets.ReadOnlyModelViewSet):
    queryset = FiscalReceipt.objects.all()
    serializer_class = FiscalReceiptSerializer
    filterset_fields = ["status", "type", "cash_register"]
    required_perms = {"*": "sale.view_all"}
