"""Aksiyalar: har bir qatorga eng foydali bitta aksiya, komplekt, chek summasiga chegirma."""

from collections import defaultdict
from decimal import Decimal

from django.db.models import Q
from django.utils import timezone

from apps.core.utils import ZERO, D, r2

from .models import Promotion

HUNDRED = Decimal("100")


def active_promotions():
    now = timezone.now()
    return list(
        Promotion.objects.filter(is_active=True, starts_at__lte=now)
        .filter(Q(ends_at__isnull=True) | Q(ends_at__gte=now))
        .prefetch_related("items")
    )


def _category_chain(product) -> set[int]:
    return product.category.ancestor_ids() if product.category_id else set()


def _applies(promo: Promotion, product, cats: set[int]) -> bool:
    return any(i.product_id == product.id or (i.category_id and i.category_id in cats) for i in promo.items.all())


def _line_discount(promo: Promotion, line) -> Decimal:
    gross = line.quantity * line.unit_price
    disc = ZERO
    if promo.type == Promotion.Type.PERCENT:
        disc = gross * promo.value / HUNDRED
    elif promo.type == Promotion.Type.FIXED_AMOUNT:
        disc = promo.value * line.quantity
    elif promo.type == Promotion.Type.BUY_X_GET_Y and promo.buy_quantity and promo.free_quantity:
        group = promo.buy_quantity + promo.free_quantity
        if group <= 0 or promo.free_quantity <= 0:
            # Noto'g'ri sozlangan aksiya (manfiy N/M) sotuvni buzmasin
            return ZERO
        free = (line.quantity // group) * promo.free_quantity
        disc = free * line.unit_price
    # Chegirma 0 dan kam va qator summasidan ko'p bo'lmaydi
    return r2(min(max(disc, ZERO), max(gross, ZERO)))


def apply_line_promotions(lines, promos) -> None:
    """Har bir `line` da: product, quantity, unit_price, base_quantity. Natija: line.promotion, line.promo_discount."""
    item_promos = [p for p in promos if p.type in (Promotion.Type.PERCENT, Promotion.Type.FIXED_AMOUNT, Promotion.Type.BUY_X_GET_Y)]
    for line in lines:
        line.promotion, line.promo_discount = None, ZERO
        cats = _category_chain(line.product)
        for promo in item_promos:
            if not _applies(promo, line.product, cats):
                continue
            disc = _line_discount(promo, line)
            if disc > line.promo_discount:
                line.promotion, line.promo_discount = promo, disc

    # Komplekt: qatorlardagi oddiy aksiyalardan foydaliroq bo'lsa, o'rniga qo'llanadi.
    # Har bir komplekt faqat oddiy aksiyalar bilan solishtiriladi (sof foyda = komplekt chegirmasi −
    # u almashtiradigan oddiy chegirmalar). Keyin sof foydasi kattasidan boshlab qo'llanadi; qatorlari
    # allaqachon boshqa komplektga olingan komplekt o'tkazib yuboriladi — komplekt yarim qo'llanmaydi.
    by_product = defaultdict(list)
    for line in lines:
        by_product[line.product.id].append(line)
    candidates = []
    for promo in (p for p in promos if p.type == Promotion.Type.BUNDLE):
        parts = [i for i in promo.items.all() if i.product_id and i.quantity]
        if not parts:
            continue
        if any(p.product_id not in by_product for p in parts):
            continue
        count = min(
            sum((l.base_quantity for l in by_product[p.product_id]), ZERO) // p.quantity for p in parts
        )
        if count <= 0:
            continue
        involved = list({id(l): l for p in parts for l in by_product[p.product_id]}.values())
        regular = sum(
            (p.quantity * (by_product[p.product_id][0].unit_price / by_product[p.product_id][0].ratio) for p in parts), ZERO
        )
        gross_total = sum((l.quantity * l.unit_price for l in involved), ZERO)
        if gross_total <= 0:
            continue
        bundle_discount = min(r2((regular - promo.value) * count), r2(gross_total))
        gain = bundle_discount - sum((l.promo_discount for l in involved), ZERO)
        if gain <= 0:
            continue
        candidates.append((gain, promo, involved, bundle_discount, gross_total))

    # Barqaror saralash: foyda teng bo'lsa aksiyalar tartibi (ustuvorlik) saqlanadi
    candidates.sort(key=lambda c: c[0], reverse=True)
    claimed: set[int] = set()
    for _gain, promo, involved, bundle_discount, gross_total in candidates:
        if any(id(l) in claimed for l in involved):
            continue
        claimed.update(id(l) for l in involved)
        rest = bundle_discount
        for idx, line in enumerate(involved):
            share = rest if idx == len(involved) - 1 else r2(bundle_discount * line.quantity * line.unit_price / gross_total)
            line.promotion, line.promo_discount = promo, min(share, r2(line.quantity * line.unit_price))
            rest -= share


def best_receipt_promotion(amount, promos):
    best, best_disc = None, ZERO
    for p in promos:
        if p.type != Promotion.Type.RECEIPT_THRESHOLD or p.min_receipt_amount is None:
            continue
        if amount >= p.min_receipt_amount:
            # Foiz 0..100 oralig'ida: chegirma chek summasidan oshmaydi va manfiy bo'lmaydi
            disc = r2(min(max(D(amount) * p.value / HUNDRED, ZERO), max(D(amount), ZERO)))
            if disc > best_disc:
                best, best_disc = p, disc
    return best, best_disc
