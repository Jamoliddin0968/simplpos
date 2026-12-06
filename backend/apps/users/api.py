import logging

from django.contrib.auth import get_user_model
from django.core.cache import cache
from drf_spectacular.utils import extend_schema, inline_serializer
from rest_framework import mixins, serializers, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import AuthenticationFailed, PermissionDenied
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView
from rest_framework_simplejwt.serializers import TokenObtainPairSerializer
from rest_framework.throttling import ScopedRateThrottle
from rest_framework_simplejwt.views import TokenObtainPairView, TokenRefreshView

from apps.core.utils import audit
from apps.shops.schema import activate, current_shop_code, is_enabled
from apps.shops.services import find_account, username_taken

from .authentication import ShopTokenRefreshSerializer

from .models import Permission, Role

User = get_user_model()
logger = logging.getLogger(__name__)


def require_delegated_role(actor, *, codes, discount_limit):
    if not actor.is_superuser and (
        not set(codes).issubset(actor.permission_codes) or discount_limit > actor.max_discount_percent
    ):
        raise PermissionDenied("Siz ushbu rolni boshqara olmaysiz.")


def require_role_access(actor, role):
    if role is not None:
        require_delegated_role(
            actor,
            codes=role.permissions.values_list("code", flat=True),
            discount_limit=role.max_discount_percent,
        )


class PermissionSerializer(serializers.ModelSerializer):
    class Meta:
        model = Permission
        fields = ["id", "code", "name", "group"]


class RoleSerializer(serializers.ModelSerializer):
    permissions = serializers.SlugRelatedField(slug_field="code", many=True, queryset=Permission.objects.all(), required=False)
    users_count = serializers.IntegerField(source="users.count", read_only=True)

    class Meta:
        model = Role
        fields = ["id", "name", "max_discount_percent", "is_system", "permissions", "users_count"]
        read_only_fields = ["is_system"]

    def validate(self, attrs):
        actor = self.context["request"].user
        require_role_access(actor, self.instance)
        permissions = attrs.get("permissions")
        if permissions is None:
            permissions = self.instance.permissions.all() if self.instance else ()
        require_delegated_role(
            actor,
            codes=(permission.code for permission in permissions),
            discount_limit=attrs.get("max_discount_percent", self.instance.max_discount_percent if self.instance else 0),
        )
        return attrs


class UserSerializer(serializers.ModelSerializer):
    password = serializers.CharField(write_only=True, required=False, min_length=6)
    pin = serializers.RegexField(r"^\d{4,8}$", write_only=True, required=False, allow_blank=True)
    role_name = serializers.CharField(source="role.name", read_only=True, default=None)
    has_pin = serializers.SerializerMethodField()

    class Meta:
        model = User
        fields = [
            "id", "username", "full_name", "phone", "role", "role_name", "is_active", "is_superuser",
            "last_login", "password", "pin", "has_pin",
        ]
        read_only_fields = ["is_superuser", "last_login"]

    def get_has_pin(self, obj):
        return bool(obj.pin_hash)

    def validate_username(self, value):
        # Login butun platformada unikal: kirishda do'kon shu login bo'yicha aniqlanadi
        if username_taken(value, user_id=self.instance.pk if self.instance else None):
            raise serializers.ValidationError("Bu login band. Boshqa login tanlang.")
        return value

    def validate(self, attrs):
        actor = self.context["request"].user
        if self.instance is not None:
            if not actor.is_superuser and (self.instance.is_superuser or self.instance.is_staff):
                raise PermissionDenied("Siz ushbu foydalanuvchini boshqara olmaysiz.")
            require_role_access(actor, self.instance.role)
        require_role_access(actor, attrs.get("role"))
        if not self.instance and not attrs.get("password"):
            raise serializers.ValidationError({"password": "Parol majburiy."})
        return attrs

    def _apply_secrets(self, user, password, pin):
        if password:
            user.set_password(password)
        if pin is not None:
            user.set_pin(pin)

    def create(self, validated):
        password, pin = validated.pop("password", None), validated.pop("pin", None)
        user = User(**validated)
        self._apply_secrets(user, password, pin)
        user.save()
        return user

    def update(self, instance, validated):
        password, pin = validated.pop("password", None), validated.pop("pin", None)
        for k, v in validated.items():
            setattr(instance, k, v)
        self._apply_secrets(instance, password, pin)
        instance.save()
        return instance


class MeSerializer(serializers.ModelSerializer):
    role_name = serializers.CharField(source="role.name", read_only=True, default=None)
    permissions = serializers.SerializerMethodField()
    max_discount_percent = serializers.DecimalField(max_digits=5, decimal_places=2, read_only=True)
    shop = serializers.SerializerMethodField()

    class Meta:
        model = User
        fields = [
            "id", "username", "full_name", "phone", "role", "role_name", "is_superuser", "permissions",
            "max_discount_percent", "shop",
        ]

    def get_permissions(self, obj) -> list[str]:
        return sorted(obj.permission_codes)

    def get_shop(self, obj):
        request = self.context.get("request")
        shop = getattr(request, "shop", None)
        return {"code": shop.code, "name": shop.name} if shop else None


class LoginSerializer(TokenObtainPairSerializer):
    @classmethod
    def get_token(cls, user):
        token = super().get_token(user)
        token["shop"] = current_shop_code()  # token faqat shu do'konda amal qiladi
        return token

    def validate(self, attrs):
        request = self.context["request"]
        if is_enabled():
            # Do'kon login bo'yicha aniqlanadi (do'kon kodi so'ralmaydi)
            account = find_account(attrs.get(self.username_field, ""))
            if account is None:
                raise AuthenticationFailed(self.error_messages["no_active_account"], "no_active_account")
            if not account.shop.is_active:
                raise PermissionDenied("Do'kon bloklangan. Administratorga murojaat qiling.")
            activate(account.shop.schema_name)  # so'rov oxirida middleware public'ga qaytaradi
            request.shop = account.shop
        data = super().validate(attrs)
        data["user"] = MeSerializer(self.user, context=self.context).data
        audit(self.user, "login", self.user)
        return data


class LoginView(TokenObtainPairView):
    serializer_class = LoginSerializer
    throttle_classes = [ScopedRateThrottle]
    throttle_scope = "login"


class RefreshView(TokenRefreshView):
    serializer_class = ShopTokenRefreshSerializer


class MeView(APIView):
    permission_classes = [IsAuthenticated]
    serializer_class = MeSerializer

    def get(self, request):
        return Response(MeSerializer(request.user, context={"request": request}).data)


class ChangePasswordView(APIView):
    permission_classes = [IsAuthenticated]

    @extend_schema(
        request=inline_serializer("ChangePasswordRequest", fields={
            "old_password": serializers.CharField(write_only=True, trim_whitespace=False),
            "new_password": serializers.CharField(write_only=True, trim_whitespace=False, min_length=6),
        }),
        responses=inline_serializer("ChangePasswordResult", fields={"ok": serializers.BooleanField()}),
    )
    def post(self, request):
        old, new = request.data.get("old_password", ""), request.data.get("new_password", "")
        if not request.user.check_password(old):
            return Response({"old_password": ["Joriy parol noto'g'ri."]}, status=status.HTTP_400_BAD_REQUEST)
        if len(new) < 6:
            return Response({"new_password": ["Kamida 6 ta belgi."]}, status=status.HTTP_400_BAD_REQUEST)
        request.user.set_password(new)
        request.user.save(update_fields=["password"])
        return Response({"ok": True})


PIN_MAX_FAILS = 5
PIN_LOCK_SECONDS = 15 * 60


def _pin_fail_key(username: str) -> str:
    return f"pin-fail:{current_shop_code() or '-'}:{username.strip().lower()}"


def resolve_approver(username, pin):
    """Menejer tasdig'i: username + PIN. Noto'g'ri bo'lsa ValidationError.

    PIN qisqa (4-8 raqam), shuning uchun tasdiqlovchi bo'yicha noto'g'ri urinishlar sanaladi:
    PIN_MAX_FAILS martadan keyin u PIN_LOCK_SECONDS ga bloklanadi. Hisoblagich keshda — so'rov
    tranzaksiyasi xato bilan bekor qilinsa ham saqlanib qoladi.
    """
    if not username:
        return None
    key = _pin_fail_key(username)
    if cache.get(key, 0) >= PIN_MAX_FAILS:
        raise serializers.ValidationError(
            # "Tasdiqlovchi login yoki PIN" iborasi bo'yicha klientlar tasdiqlovchini tozalaydi
            {"approver_pin": f"Tasdiqlovchi login yoki PIN ko'p marta noto'g'ri kiritildi. "
                             f"{PIN_LOCK_SECONDS // 60} daqiqadan keyin qayta urinib ko'ring."}
        )
    user = User.objects.filter(username=username, is_active=True).first()
    if not user or not user.check_pin(pin or ""):
        fails = cache.get(key, 0) + 1
        # Chegaraga yetganda blok muddati shu paytdan boshlanadi
        cache.set(key, fails, PIN_LOCK_SECONDS)
        logger.warning("Noto'g'ri tasdiqlash PIN: approver=%s urinish=%s", username, fails)
        raise serializers.ValidationError({"approver_pin": "Tasdiqlovchi login yoki PIN noto'g'ri."})
    cache.delete(key)
    return user


class PermissionViewSet(viewsets.ReadOnlyModelViewSet):
    queryset = Permission.objects.all()
    serializer_class = PermissionSerializer
    pagination_class = None
    required_perms = {"*": "role.manage"}


class RoleViewSet(viewsets.ModelViewSet):
    queryset = Role.objects.prefetch_related("permissions")
    serializer_class = RoleSerializer
    pagination_class = None
    required_perms = {"list": "user.manage", "retrieve": "user.manage", "write": "role.manage"}

    def perform_update(self, serializer):
        audit(self.request.user, "update", serializer.instance, new=self.request.data)
        serializer.save()

    def perform_destroy(self, instance):
        require_role_access(self.request.user, instance)
        if instance.is_system:
            from apps.core.exceptions import BusinessError

            raise BusinessError("Tizim rolini o'chirib bo'lmaydi.")
        instance.delete()


class UserViewSet(mixins.ListModelMixin, mixins.RetrieveModelMixin, mixins.CreateModelMixin, mixins.UpdateModelMixin, viewsets.GenericViewSet):
    queryset = User.objects.select_related("role").order_by("username")
    serializer_class = UserSerializer
    required_perms = {"*": "user.manage", "cashiers": "product.view"}
    filterset_fields = ["role", "is_active"]
    search_fields = ["username", "full_name", "phone"]

    def perform_create(self, serializer):
        user = serializer.save()
        audit(self.request.user, "create", user)

    def perform_update(self, serializer):
        user = serializer.save()
        audit(self.request.user, "update", user, new={k: v for k, v in self.request.data.items() if k not in ("password", "pin")})

    @action(detail=False)
    def cashiers(self, request):
        """Kassir tanlash uchun qisqa ro'yxat."""
        qs = User.objects.filter(is_active=True).order_by("full_name")
        return Response([{"id": u.id, "username": u.username, "full_name": str(u)} for u in qs])
