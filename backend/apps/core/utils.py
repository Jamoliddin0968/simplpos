from decimal import ROUND_HALF_UP, Decimal

from django.forms.models import model_to_dict

CENT = Decimal("0.01")
MILLI = Decimal("0.001")
ZERO = Decimal("0")


def D(value) -> Decimal:
    if value is None:
        return ZERO
    return value if isinstance(value, Decimal) else Decimal(str(value))


def r2(value) -> Decimal:
    return D(value).quantize(CENT, rounding=ROUND_HALF_UP)


def r3(value) -> Decimal:
    return D(value).quantize(MILLI, rounding=ROUND_HALF_UP)


def vat_from_gross(total, vat_percent) -> Decimal:
    """QQS narx ichida: total × v / (100 + v)."""
    v = D(vat_percent)
    if not v:
        return ZERO
    return r2(D(total) * v / (Decimal("100") + v))


def snapshot(instance, fields=None) -> dict:
    data = model_to_dict(instance, fields=fields)
    return {k: (str(v) if isinstance(v, Decimal) else v) for k, v in data.items() if not hasattr(v, "read")}


def audit(user, action, instance=None, *, entity_type=None, entity_id=None, old=None, new=None, request=None):
    from .models import AuditLog

    ip = None
    if request is not None:
        ip = (request.META.get("HTTP_X_FORWARDED_FOR") or request.META.get("REMOTE_ADDR") or "").split(",")[0] or None
    AuditLog.objects.create(
        user=user if user and user.is_authenticated else None,
        action=action,
        entity_type=entity_type or (instance.__class__.__name__ if instance is not None else ""),
        entity_id=entity_id if entity_id is not None else getattr(instance, "pk", None),
        old_values=old,
        new_values=new,
        ip_address=ip,
    )
