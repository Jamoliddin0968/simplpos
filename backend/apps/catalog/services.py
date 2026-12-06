"""Katalog: shtrix-kod qidirish (tarozi bilan), narxni aniqlash, narxni o'zgartirish."""

from dataclasses import dataclass
from decimal import Decimal

from django.db import transaction
from django.db.models.functions import Length

from apps.core.exceptions import BusinessError
from apps.core.utils import D, r2, r3

from .models import PriceHistory, PriceType, ProductBarcode, ProductPackage, ProductPrice, ScaleBarcodeFormat


@dataclass
class ScanResult:
    package: ProductPackage
    quantity: Decimal | None = None  # tarozi kodidan o'qilgan miqdor (asosiy birlikda)
    amount: Decimal | None = None  # tarozi kodi summa bo'lsa


def find_by_code(code: str) -> ScanResult:
    code = (code or "").strip()
    bc = (
        ProductBarcode.objects.select_related("package__product")
        .filter(barcode=code, package__is_active=True, package__product__is_active=True)
        .first()
    )
    if bc:
        return ScanResult(package=bc.package)
    missed_plu = None
    # Uzunroq prefiks aniqroq: "220" formati "22" dan oldin tekshiriladi
    formats = ScaleBarcodeFormat.objects.filter(is_active=True).annotate(prefix_len=Length("prefix")).order_by("-prefix_len", "id")
    for fmt in formats:
        if not code.startswith(fmt.prefix) or not fmt.divisor or fmt.divisor < 1:
            continue
        start = len(fmt.prefix)
        plu = code[start : start + fmt.plu_length].lstrip("0") or "0"
        raw = code[start + fmt.plu_length : start + fmt.plu_length + fmt.value_length]
        if not raw.isdigit():
            continue
        pkg = (
            ProductPackage.objects.select_related("product")
            .filter(product__plu_code__in=[plu, plu.zfill(fmt.plu_length)], is_base=True, product__is_active=True)
            .first()
        )
        if not pkg:
            # boshqa format (qisqaroq prefiks) mos kelishi mumkin
            missed_plu = missed_plu or plu
            continue
        value = Decimal(raw) / Decimal(fmt.divisor)
        if fmt.value_type == ScaleBarcodeFormat.ValueType.WEIGHT:
            return ScanResult(package=pkg, quantity=r3(value))
        return ScanResult(package=pkg, amount=r2(value))
    if missed_plu is not None:
        raise BusinessError(f"PLU {missed_plu} bo'yicha tovar topilmadi.")
    raise BusinessError("Shtrix-kod bo'yicha tovar topilmadi.")


def resolve_price(package: ProductPackage, price_type: PriceType | None, quantity) -> Decimal:
    """Narx turi va miqdor pog'onasi bo'yicha narx. Topilmasa — standart (chakana) narx."""
    quantity = D(quantity)
    default = PriceType.default()
    for pt in [price_type, default] if price_type and price_type.id != default.id else [default]:
        tier = (
            ProductPrice.objects.filter(package=package, price_type=pt, min_quantity__lte=max(quantity, Decimal("0.001")))
            .order_by("-min_quantity")
            .first()
        )
        if tier:
            return tier.price
    # pog'ona miqdordan katta bo'lsa ham eng kichik chakana narxni olamiz
    tier = ProductPrice.objects.filter(package=package, price_type=default).order_by("min_quantity").first()
    if tier:
        return tier.price
    raise BusinessError(f"'{package}' uchun narx belgilanmagan.")


@transaction.atomic
def set_price(package, price_type, price, *, user, min_quantity=Decimal("1"), source=PriceHistory.Source.MANUAL, purchase=None, reason=""):
    price = r2(price) if price is not None else None
    obj = ProductPrice.objects.select_for_update().filter(package=package, price_type=price_type, min_quantity=min_quantity).first()
    old = obj.price if obj else None
    if price is None:
        if obj:
            obj.delete()
            obj = None
    elif obj:
        if obj.price == price:
            return obj
        obj.price = price
        obj.save(update_fields=["price", "updated_at"])
    else:
        obj = ProductPrice.objects.create(package=package, price_type=price_type, min_quantity=min_quantity, price=price)
    if old != price:
        PriceHistory.objects.create(
            product_price=obj,
            package=package,
            price_type=price_type,
            min_quantity=min_quantity,
            old_price=old,
            new_price=price,
            source=source,
            purchase=purchase,
            changed_by=user,
            reason=reason,
        )
    return obj
