from django.contrib.auth.hashers import check_password, make_password
from django.contrib.auth.models import AbstractUser
from django.db import models
from django.utils.functional import cached_property

from apps.core.models import TimeStampedModel, percent


class Permission(models.Model):
    """Tizim ruxsati. Ro'yxat `permissions_catalog.py` dan seed qilinadi."""

    code = models.CharField(max_length=64, unique=True)
    name = models.CharField(max_length=150)
    group = models.CharField(max_length=50)

    class Meta:
        ordering = ["group", "code"]

    def __str__(self):
        return self.code


class Role(TimeStampedModel):
    name = models.CharField(max_length=50, unique=True)
    max_discount_percent = percent()
    is_system = models.BooleanField(default=False)
    permissions = models.ManyToManyField(Permission, through="RolePermission", related_name="roles", blank=True)

    def __str__(self):
        return self.name


class RolePermission(models.Model):
    role = models.ForeignKey(Role, on_delete=models.CASCADE)
    permission = models.ForeignKey(Permission, on_delete=models.CASCADE)

    class Meta:
        constraints = [models.UniqueConstraint(fields=["role", "permission"], name="uniq_role_permission")]


class User(AbstractUser):
    full_name = models.CharField(max_length=150, blank=True)
    phone = models.CharField(max_length=20, blank=True)
    pin_hash = models.CharField(max_length=128, blank=True)
    role = models.ForeignKey(Role, on_delete=models.PROTECT, null=True, blank=True, related_name="users")

    def __str__(self):
        return self.full_name or self.username

    @cached_property
    def permission_codes(self) -> set[str]:
        if self.is_superuser:
            from .permissions_catalog import ALL_CODES

            return set(ALL_CODES)
        if not self.role_id:
            return set()
        return set(self.role.permissions.values_list("code", flat=True))

    def has_code(self, code: str) -> bool:
        return self.is_active and (self.is_superuser or code in self.permission_codes)

    @property
    def max_discount_percent(self):
        from decimal import Decimal

        if self.is_superuser:
            return Decimal("100")
        return self.role.max_discount_percent if self.role_id else Decimal("0")

    def set_pin(self, pin: str | None):
        self.pin_hash = make_password(pin) if pin else ""

    def check_pin(self, pin: str) -> bool:
        return bool(self.pin_hash) and check_password(pin, self.pin_hash)
