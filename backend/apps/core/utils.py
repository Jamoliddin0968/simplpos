from decimal import ROUND_HALF_UP, Decimal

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


def audit(user, action, instance=None, *, entity_type=None, entity_id=None, old=None, new=None, request=None):
    from .middleware import client_ip, current_request
    from .models import AuditLog

    request = request or current_request()
    ip = client_ip(request) if request is not None else None
    AuditLog.objects.create(
        user=user if user and user.is_authenticated else None,
        action=action,
        entity_type=entity_type or (instance.__class__.__name__ if instance is not None else ""),
        entity_id=entity_id if entity_id is not None else getattr(instance, "pk", None),
        old_values=old,
        new_values=new,
        ip_address=ip,
    )
