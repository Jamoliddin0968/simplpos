from decimal import Decimal

from django.db import transaction
from django.db.models import F, Min, Q, Sum
from django.utils import timezone
from django_filters import rest_framework as df
from rest_framework import mixins, serializers, viewsets
from rest_framework.decorators import action
from rest_framework.response import Response

from apps.cashbox.models import PaymentMethod, Shift
from apps.core.utils import audit

from . import notifications, services
from .models import Customer, CustomerPayment, CustomerTransaction, NotificationLog
from apps.sales.models import SALE_ACTIVE_STATUSES


class CustomerSerializer(serializers.ModelSerializer):
    price_type_name = serializers.CharField(source="price_type.name", read_only=True, default=None)
    overdue_amount = serializers.DecimalField(max_digits=14, decimal_places=2, read_only=True, required=False)
    nearest_due_date = serializers.DateField(read_only=True, required=False)

    class Meta:
        model = Customer
        fields = [
            "id", "full_name", "phone", "extra_phone", "address", "price_type", "price_type_name", "debt_balance",
            "debt_limit", "default_debt_days", "telegram_chat_id", "sms_enabled", "is_active", "note",
            "overdue_amount", "nearest_due_date", "created_at",
        ]
        read_only_fields = ["debt_balance"]


class CustomerPaymentSerializer(serializers.ModelSerializer):
    customer_name = serializers.CharField(source="customer.full_name", read_only=True)
    payment_method_name = serializers.CharField(source="payment_method.name", read_only=True)
    received_by_name = serializers.CharField(source="received_by.__str__", read_only=True)
    allocations = serializers.SerializerMethodField()

    class Meta:
        model = CustomerPayment
        fields = [
            "id", "number", "created_at", "customer", "customer_name", "payment_method", "payment_method_name", "shift",
            "amount", "received_by", "received_by_name", "status", "note", "allocations",
        ]
        read_only_fields = ["number", "received_by", "status"]

    def get_allocations(self, obj):
        # sale_id bo'sh — to'lov chekka emas, boshlang'ich qoldiq yoki tuzatish qarziga taqsimlangan
        return [
            {
                "sale_id": a.sale_id,
                "sale_number": a.sale.number if a.sale_id else "Boshlang'ich qoldiq / tuzatish",
                "amount": str(a.amount),
            }
            for a in obj.allocations.all()
        ]


class CustomerTransactionSerializer(serializers.ModelSerializer):
    type_display = serializers.CharField(source="get_type_display", read_only=True)
    user_name = serializers.CharField(source="user.__str__", read_only=True)

    class Meta:
        model = CustomerTransaction
        fields = ["id", "created_at", "type", "type_display", "amount", "balance_after", "document_type", "document_id", "user_name", "note"]


class NotificationLogSerializer(serializers.ModelSerializer):
    customer_name = serializers.CharField(source="customer.full_name", read_only=True)

    class Meta:
        model = NotificationLog
        fields = "__all__"


class PaymentInSerializer(serializers.Serializer):
    payment_method = serializers.PrimaryKeyRelatedField(queryset=PaymentMethod.objects.filter(is_active=True))
    amount = serializers.DecimalField(max_digits=14, decimal_places=2, min_value=Decimal("0.01"))
    shift = serializers.PrimaryKeyRelatedField(queryset=Shift.objects.all(), required=False, allow_null=True)
    note = serializers.CharField(required=False, allow_blank=True, default="")


class AdjustInSerializer(serializers.Serializer):
    amount = serializers.DecimalField(max_digits=14, decimal_places=2)
    note = serializers.CharField()
    opening = serializers.BooleanField(default=False)


class CustomerFilter(df.FilterSet):
    has_debt = df.BooleanFilter(method="filter_has_debt")
    overdue = df.BooleanFilter(method="filter_overdue")

    class Meta:
        model = Customer
        fields = ["is_active", "price_type"]

    def filter_has_debt(self, qs, name, value):
        return qs.filter(debt_balance__gt=0) if value else qs.filter(debt_balance__lte=0)

    def filter_overdue(self, qs, name, value):
        return qs.filter(overdue_amount__gt=0) if value else qs


class CustomerViewSet(viewsets.ModelViewSet):
    serializer_class = CustomerSerializer
    filterset_class = CustomerFilter
    search_fields = ["full_name", "phone", "extra_phone"]
    ordering_fields = ["full_name", "debt_balance", "created_at", "nearest_due_date"]
    required_perms = {"read": "sale.create", "write": "customer.manage", "pay": "customer.payment",
                      "adjust": "customer.manage", "statement": "customer.manage", "debts": "sale.create"}

    def get_queryset(self):
        today = timezone.localdate()
        open_debt = Q(sales__status__in=SALE_ACTIVE_STATUSES, sales__debt_amount__gt=F("sales__debt_paid_amount"))
        return Customer.objects.select_related("price_type").annotate(
            overdue_amount=Sum(
                F("sales__debt_amount") - F("sales__debt_paid_amount"), filter=open_debt & Q(sales__debt_due_date__lt=today)
            ),
            nearest_due_date=Min("sales__debt_due_date", filter=open_debt),
        )

    def perform_destroy(self, instance):
        from apps.core.exceptions import BusinessError

        if instance.sales.exists() or instance.transactions.exists():
            raise BusinessError("Mijozda hujjatlar bor — o'chirib bo'lmaydi, nofaol qiling.")
        instance.delete()

    @action(detail=True, methods=["post"])
    def pay(self, request, pk=None):
        s = PaymentInSerializer(data=request.data)
        s.is_valid(raise_exception=True)
        d = s.validated_data
        payment = services.receive_payment(self.get_object(), payment_method=d["payment_method"], amount=d["amount"],
                                           user=request.user, shift=d.get("shift"), note=d.get("note", ""))
        # Mijozga "to'lov qabul qilindi" xabari — faqat to'lov bazaga yozilgach (ATOMIC_REQUESTS commit)
        transaction.on_commit(lambda: notifications.queue_payment_received_safely(payment))
        return Response(CustomerPaymentSerializer(payment).data, status=201)

    @action(detail=True, methods=["post"])
    def adjust(self, request, pk=None):
        s = AdjustInSerializer(data=request.data)
        s.is_valid(raise_exception=True)
        customer = self.get_object()
        tx = services.adjust_balance(customer, s.validated_data["amount"], user=request.user,
                                     note=s.validated_data["note"], opening=s.validated_data["opening"])
        audit(request.user, "adjust_balance", customer, new={"amount": str(tx.amount), "note": tx.note})
        return Response(CustomerTransactionSerializer(tx).data, status=201)

    @action(detail=True)
    def statement(self, request, pk=None):
        """Akt-sverka: ?date_from=YYYY-MM-DD&date_to=YYYY-MM-DD"""
        data = services.statement(self.get_object(), request.query_params.get("date_from"), request.query_params.get("date_to"))
        return Response(data)

    @action(detail=True)
    def debts(self, request, pk=None):
        """Ochiq nasiya cheklari."""
        from apps.sales.api import SaleListSerializer
        from apps.sales.models import Sale

        customer = self.get_object()
        qs = Sale.objects.filter(
            customer=customer, status__in=SALE_ACTIVE_STATUSES, debt_amount__gt=F("debt_paid_amount")
        ).order_by("debt_due_date", "id")
        return Response(SaleListSerializer(qs.select_related("cashier", "customer", "shift__cash_register"), many=True).data)


class CustomerPaymentViewSet(mixins.ListModelMixin, mixins.RetrieveModelMixin, viewsets.GenericViewSet):
    queryset = CustomerPayment.objects.select_related("customer", "payment_method", "received_by").prefetch_related("allocations__sale")
    serializer_class = CustomerPaymentSerializer
    filterset_fields = {"customer": ["exact"], "shift": ["exact"], "status": ["exact"], "created_at": ["date__gte", "date__lte"]}
    search_fields = ["number", "customer__full_name", "customer__phone"]
    required_perms = {"read": "customer.payment", "cancel": "customer.manage"}

    @action(detail=True, methods=["post"])
    def cancel(self, request, pk=None):
        payment = services.cancel_payment(self.get_object(), user=request.user, reason=request.data.get("reason", ""))
        audit(request.user, "cancel", payment)
        return Response(self.get_serializer(payment).data)


class NotificationLogViewSet(viewsets.ReadOnlyModelViewSet):
    queryset = NotificationLog.objects.select_related("customer")
    serializer_class = NotificationLogSerializer
    filterset_fields = ["customer", "status", "channel", "type"]
    required_perms = {"*": "customer.manage"}
