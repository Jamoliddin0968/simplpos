from decimal import Decimal

from django.contrib.auth import get_user_model
from django.db import transaction
from django.db.models import OuterRef, Prefetch, Subquery
from rest_framework import mixins, serializers, viewsets
from rest_framework.decorators import action
from rest_framework.response import Response

from apps.core.exceptions import BusinessError
from apps.core.utils import audit
from apps.users.permissions import AUTHENTICATED

from .models import CashOperation, CashRegister, Expense, ExpenseCategory, PaymentMethod, Shift, ShiftCashier
from .services import cash_operation, change_cashier, close_shift, current_shift, lock_open_shift, open_shift, shift_report

User = get_user_model()


class CashRegisterSerializer(serializers.ModelSerializer):
    open_shift = serializers.SerializerMethodField()

    class Meta:
        model = CashRegister
        fields = ["id", "name", "fiscal_module_serial", "fiscal_terminal_id", "last_z_number", "is_active", "open_shift"]
        read_only_fields = ["last_z_number"]

    def get_open_shift(self, obj):
        # Ro'yxatda har qator uchun alohida so'rov bo'lmasin: viewset `open_shift_pk` ni annotatsiya qiladi
        if hasattr(obj, "open_shift_pk"):
            return obj.open_shift_pk
        s = current_shift(obj)
        return s.id if s else None


class PaymentMethodSerializer(serializers.ModelSerializer):
    class Meta:
        model = PaymentMethod
        fields = ["id", "name", "type", "requires_reference", "is_active"]


class ShiftSerializer(serializers.ModelSerializer):
    cash_register_name = serializers.CharField(source="cash_register.name", read_only=True)
    opened_by_name = serializers.CharField(source="opened_by.__str__", read_only=True)
    closed_by_name = serializers.CharField(source="closed_by.__str__", read_only=True, default=None)
    active_cashier = serializers.SerializerMethodField()

    class Meta:
        model = Shift
        fields = [
            "id", "cash_register", "cash_register_name", "z_number", "status", "opened_by", "opened_by_name", "opened_at",
            "opening_cash", "closed_by", "closed_by_name", "closed_at", "note", "active_cashier",
        ]
        read_only_fields = fields

    def get_active_cashier(self, obj):
        # Viewset `active_cashiers` ni oldindan yuklaydi (har qator uchun so'rov bo'lmasin)
        if hasattr(obj, "active_cashiers"):
            c = obj.active_cashiers[0].cashier if obj.active_cashiers else None
        else:
            c = obj.active_cashier
        return {"id": c.id, "name": str(c)} if c else None


class OpenShiftSerializer(serializers.Serializer):
    cash_register = serializers.PrimaryKeyRelatedField(queryset=CashRegister.objects.all())
    opening_cash = serializers.DecimalField(max_digits=14, decimal_places=2, min_value=0, default=0)


class ChangeCashierSerializer(serializers.Serializer):
    cashier = serializers.PrimaryKeyRelatedField(queryset=User.objects.filter(is_active=True))
    handover_cash = serializers.DecimalField(max_digits=14, decimal_places=2, min_value=0, required=False, allow_null=True)


class CloseShiftSerializer(serializers.Serializer):
    actual = serializers.DictField(
        child=serializers.DecimalField(max_digits=14, decimal_places=2, min_value=0), help_text="{payment_method_id: summa}"
    )
    note = serializers.CharField(required=False, allow_blank=True)


class CashOperationSerializer(serializers.ModelSerializer):
    amount = serializers.DecimalField(max_digits=14, decimal_places=2, min_value=Decimal("0.01"))
    user_name = serializers.CharField(source="user.__str__", read_only=True)

    class Meta:
        model = CashOperation
        fields = ["id", "shift", "type", "amount", "reason", "user", "user_name", "created_at"]
        read_only_fields = ["user"]


class ExpenseCategorySerializer(serializers.ModelSerializer):
    class Meta:
        model = ExpenseCategory
        fields = ["id", "name", "parent", "is_active"]


class ExpenseSerializer(serializers.ModelSerializer):
    category_name = serializers.CharField(source="category.name", read_only=True)
    payment_method_name = serializers.CharField(source="payment_method.name", read_only=True)
    created_by_name = serializers.CharField(source="created_by.__str__", read_only=True)

    class Meta:
        model = Expense
        fields = [
            "id", "category", "category_name", "amount", "payment_method", "payment_method_name", "shift", "expense_date",
            "description", "created_by", "created_by_name", "status", "created_at",
        ]
        read_only_fields = ["created_by", "status"]

    def validate(self, attrs):
        if attrs["amount"] <= 0:
            raise serializers.ValidationError({"amount": "Summa musbat bo'lishi kerak."})
        return attrs


class CashRegisterViewSet(viewsets.ModelViewSet):
    queryset = CashRegister.objects.annotate(
        open_shift_pk=Subquery(
            Shift.objects.filter(cash_register=OuterRef("pk"), status=Shift.Status.OPEN).values("pk")[:1]
        )
    )
    serializer_class = CashRegisterSerializer
    pagination_class = None
    required_perms = {"read": "shift.open", "write": "cashbox.manage"}


class PaymentMethodViewSet(viewsets.ModelViewSet):
    queryset = PaymentMethod.objects.all()
    serializer_class = PaymentMethodSerializer
    pagination_class = None
    # O'qish har bir xodimga kerak (kassa va to'lov oynasi)
    required_perms = {"read": AUTHENTICATED, "write": "cashbox.manage"}


    @transaction.atomic
    def perform_destroy(self, instance):
        from apps.sales.models import OfflineLease

        method = PaymentMethod.objects.select_for_update().get(pk=instance.pk)
        lease = OfflineLease.objects.filter(active=True).first()
        if lease and any(item["id"] == method.pk for item in lease.methods):
            raise BusinessError("To‘lov usuli faol oflayn smenada ishlatilmoqda.")
        method.delete()


class ShiftViewSet(viewsets.ReadOnlyModelViewSet):
    queryset = Shift.objects.select_related("cash_register", "opened_by", "closed_by").prefetch_related(
        Prefetch(
            "cashiers",
            queryset=ShiftCashier.objects.filter(ended_at__isnull=True).select_related("cashier"),
            to_attr="active_cashiers",
        )
    )
    serializer_class = ShiftSerializer
    filterset_fields = {"cash_register": ["exact"], "status": ["exact"], "opened_at": ["date__gte", "date__lte"]}
    required_perms = {"read": "report.cashier", "open": "shift.open", "close": "shift.close", "current": "shift.open",
                      "change_cashier": "shift.open", "report": "shift.open"}

    @action(detail=False, methods=["post"])
    def open(self, request):
        s = OpenShiftSerializer(data=request.data)
        s.is_valid(raise_exception=True)
        shift = open_shift(s.validated_data["cash_register"], request.user, s.validated_data["opening_cash"])
        return Response(ShiftSerializer(shift).data, status=201)

    @action(detail=False)
    def current(self, request):
        register = CashRegister.objects.filter(pk=request.query_params.get("cash_register") or 0).first()
        if not register:
            raise BusinessError("cash_register parametri kerak.")
        shift = current_shift(register)
        return Response(ShiftSerializer(shift).data if shift else None)

    @action(detail=True, methods=["post"])
    def change_cashier(self, request, pk=None):
        s = ChangeCashierSerializer(data=request.data)
        s.is_valid(raise_exception=True)
        cashier = s.validated_data["cashier"]
        if not cashier.has_code("shift.open"):
            raise BusinessError("Tanlangan foydalanuvchida kassada ishlash huquqi yo'q.")
        shift = self.get_object()
        change_cashier(shift, cashier, s.validated_data.get("handover_cash"))
        audit(request.user, "change_cashier", shift,
              new={"cashier": cashier.pk, "handover_cash": str(s.validated_data.get("handover_cash") or "")})
        return Response(ShiftSerializer(self.get_object()).data)

    @action(detail=True)
    def report(self, request, pk=None):
        """X-hisobot (ochiq smena) yoki Z-hisobot (yopilgan smena)."""
        return Response(shift_report(self.get_object()))

    @action(detail=True, methods=["post"])
    def close(self, request, pk=None):
        s = CloseShiftSerializer(data=request.data)
        s.is_valid(raise_exception=True)
        shift = close_shift(self.get_object(), request.user, s.validated_data["actual"], s.validated_data.get("note", ""))
        audit(request.user, "close_shift", shift)
        return Response(shift_report(shift))


class CashOperationViewSet(mixins.ListModelMixin, mixins.CreateModelMixin, viewsets.GenericViewSet):
    queryset = CashOperation.objects.select_related("user")
    serializer_class = CashOperationSerializer
    filterset_fields = ["shift", "type"]
    required_perms = {"*": "cash.operation"}

    def perform_create(self, serializer):
        d = serializer.validated_data
        serializer.instance = cash_operation(d["shift"], type=d["type"], amount=d["amount"], reason=d["reason"], user=self.request.user)


class ExpenseCategoryViewSet(viewsets.ModelViewSet):
    queryset = ExpenseCategory.objects.all()
    serializer_class = ExpenseCategorySerializer
    pagination_class = None
    required_perms = {"read": "expense.create", "write": "expense.manage"}


class ExpenseViewSet(mixins.ListModelMixin, mixins.RetrieveModelMixin, mixins.CreateModelMixin, viewsets.GenericViewSet):
    queryset = Expense.objects.select_related("category", "payment_method", "created_by")
    serializer_class = ExpenseSerializer
    filterset_fields = {"category": ["exact"], "shift": ["exact"], "status": ["exact"], "expense_date": ["gte", "lte"]}
    search_fields = ["description"]
    required_perms = {"read": "expense.manage", "create": "expense.create", "cancel": "expense.manage"}

    @transaction.atomic
    def perform_create(self, serializer):
        shift = serializer.validated_data.get("shift")
        if shift is not None:
            lock_open_shift(shift.pk)
        serializer.save(created_by=self.request.user)

    @action(detail=True, methods=["post"])
    @transaction.atomic
    def cancel(self, request, pk=None):
        exp = self.get_object()
        if exp.shift_id is not None:
            lock_open_shift(exp.shift_id)
        exp = Expense.objects.select_for_update().get(pk=exp.pk)
        if exp.status == Expense.Status.CANCELLED:
            raise BusinessError("Xarajat allaqachon bekor qilingan.")
        exp.status = Expense.Status.CANCELLED
        exp.save(update_fields=["status", "updated_at"])
        audit(request.user, "cancel", exp)
        return Response(self.get_serializer(exp).data)
