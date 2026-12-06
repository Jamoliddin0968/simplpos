"""A single device can record fully paid sales against reserved shop stock."""
import hashlib
import json
from collections import defaultdict
from datetime import timedelta

from django.db import IntegrityError, transaction
from django.db.models import Q
from django.utils import timezone
from rest_framework import serializers
from rest_framework.permissions import IsAuthenticated
from rest_framework.exceptions import PermissionDenied
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.cashbox.models import PaymentMethod, Shift
from apps.cashbox.services import require_cashier
from apps.catalog.models import PriceType, Product, ProductPackage
from apps.catalog.services import resolve_price
from apps.core.exceptions import BusinessError
from apps.core.utils import D, ZERO, r2, vat_from_gross
from apps.inventory.models import Stock
from apps.inventory.services import lock_products

from .api import PaymentInSerializer, SaleDetailSerializer
from .models import OfflineLease, OfflineStock, Sale
from .services import Line, Quote, create_sale


class LeaseInput(serializers.Serializer):
    lease_id = serializers.UUIDField()
    device = serializers.UUIDField()


class StartInput(LeaseInput):
    shift_id = serializers.IntegerField(min_value=1)


class OfflineItem(serializers.Serializer):
    package_id = serializers.IntegerField(min_value=1)
    quantity = serializers.IntegerField(min_value=1, max_value=999999)


class OfflineSaleInput(LeaseInput):
    key = serializers.UUIDField()
    sequence = serializers.IntegerField(min_value=1)
    occurred_at = serializers.DateTimeField()
    items = OfflineItem(many=True, allow_empty=False, max_length=100)
    payments = PaymentInSerializer(many=True, allow_empty=False, max_length=10)


class ReleaseInput(LeaseInput):
    last_sequence = serializers.IntegerField(min_value=0)


def _payload(lease):
    return {
        "id": str(lease.pk),
        "shift_id": lease.shift_id,
        "issued_at": lease.issued_at.isoformat(),
        "expires_at": lease.expires_at.isoformat(),
        "server_time": timezone.now().isoformat(),
        "accepted": lease.accepted,
        "catalog": lease.catalog,
        "methods": lease.methods,
        "stock": {str(product): str(amount) for product, amount in
                  lease.offlinestock_set.values_list("product_id", "remaining")},
    }


def _owned(lease, user, device):
    if lease is None or lease.cashier_id != user.pk or lease.device != device:
        raise BusinessError("Oflayn kassa sessiyasi topilmadi.")


def _lock_session(user, device, lease_id):
    # All switch, close and sync operations take the shift lock first.
    hint = OfflineLease.objects.filter(pk=lease_id).first()
    _owned(hint, user, device)
    shift = Shift.objects.select_for_update().get(pk=hint.shift_id)
    lease = OfflineLease.objects.select_for_update().get(pk=lease_id)
    return shift, lease


@transaction.atomic
def start(user, params):
    shift = Shift.objects.select_for_update().filter(pk=params["shift_id"]).first()
    if shift is None:
        raise BusinessError("Smena topilmadi.")
    require_cashier(shift, user)
    existing = OfflineLease.objects.filter(active=True).first()
    if existing:
        _owned(existing, user, params["device"])
        if existing.pk != params["lease_id"] or existing.shift_id != shift.pk:
            raise BusinessError("Boshqa oflayn smena hali yakunlanmagan.")
        return _payload(existing)
    now = timezone.now()
    expires = shift.opened_at + timedelta(hours=24)
    if now >= expires:
        raise BusinessError("Oflayn smena uchun 24 soatlik muddat tugagan.")
    products = lock_products(Product.objects.values_list("pk", flat=True))
    stock = dict(Stock.objects.filter(product_id__in=products, quantity__gt=0)
                 .values_list("product_id", "quantity"))
    default = PriceType.default()
    catalog = []
    packages = ProductPackage.objects.filter(
        product_id__in=stock, is_active=True, product__is_active=True,
        product__requires_marking=False, product__is_weighted=False,
    ).select_related("product").prefetch_related("barcodes").order_by("product__name", "id")
    for package in packages:
        try:
            price = resolve_price(package, default, 1)
        except BusinessError:
            continue
        if price <= 0 or package.ratio <= 0:
            continue
        catalog.append({
            "package_id": package.pk, "product_id": package.product_id,
            "name": package.product.name, "package": package.name,
            "price": str(price), "ratio": str(package.ratio),
            "vat_percent": str(package.product.vat_percent),
            "barcodes": [barcode.barcode for barcode in package.barcodes.all()],
        })
    if not catalog:
        raise BusinessError("Oflayn sotuv uchun narxli va qoldig‘i bor tovar topilmadi.")
    methods = list(PaymentMethod.objects.select_for_update().filter(is_active=True).filter(Q(type="cash", requires_reference=False) | Q(type="card"))
                   .order_by("id").values("id", "name", "type", "requires_reference"))
    for method in methods:
        if method["type"] == "card":
            method["requires_reference"] = True
    if not methods:
        raise BusinessError("Naqd yoki karta to‘lov usulini sozlang.")
    try:
        with transaction.atomic():
            lease = OfflineLease.objects.create(
                id=params["lease_id"], shift=shift, cashier=user, device=params["device"],
                issued_at=now, expires_at=expires, catalog=catalog, methods=methods,
            )
    except IntegrityError:
        raise BusinessError("Oflayn kassa allaqachon biriktirilgan. Qayta urining.")
    OfflineStock.objects.bulk_create([
        OfflineStock(lease=lease, product_id=pid, remaining=stock[pid])
        for pid in {row["product_id"] for row in catalog}
    ])
    return _payload(lease)


def offline_quote(lease, items, catalog):
    packages = ProductPackage.objects.select_related("product").in_bulk([item["package_id"] for item in items])
    lines = []
    needed = defaultdict(lambda: ZERO)
    for item in items:
        package = packages.get(item["package_id"])
        entry = catalog.get(item["package_id"])
        if package is None or entry is None or package.product_id != entry["product_id"]:
            raise BusinessError("Tovar oflayn katalogda topilmadi. Menejer bilan tekshiring.")
        line = Line(package=package, quantity=D(item["quantity"]),
                    offline_ratio=D(entry["ratio"]), offline_vat=D(entry["vat_percent"]),
                    unit_price=D(entry["price"]))
        line.net_total = line.total = line.gross
        line.vat_amount = vat_from_gross(line.net_total, line.offline_vat)
        needed[package.product_id] += line.base_quantity
        lines.append(line)
    lock_products(needed)
    reserves = {row.product_id: row for row in lease.offlinestock_set.filter(product_id__in=needed)}
    for product, amount in needed.items():
        reserve = reserves.get(product)
        if reserve is None or reserve.remaining < amount:
            raise BusinessError("Oflayn tovar qoldig‘i yetarli emas.")
        reserve.remaining -= amount
        reserve.save(update_fields=["remaining"])
    total = r2(sum((line.total for line in lines), ZERO))
    return Quote(
        lines, PriceType.default(), None, total, ZERO, None, ZERO,
        total, r2(sum((line.vat_amount for line in lines), ZERO)), False,
    )


@transaction.atomic
def upload(user, params, fingerprint):
    shift, lease = _lock_session(user, params["device"], params["lease_id"])
    previous = Sale.objects.filter(shift=shift, cashier=user, idempotency_key=params["key"]).first()
    if previous:
        if previous.offline_lease_id != lease.pk or previous.request_fingerprint != fingerprint:
            raise BusinessError("Amal identifikatori boshqa sotuvda ishlatilgan.")
        return previous
    require_cashier(shift, user)
    if not lease.active or params["sequence"] != lease.accepted + 1:
        raise BusinessError("Oflayn sotuv navbati mos kelmadi.")
    occurred = params["occurred_at"]
    if not lease.issued_at <= occurred < lease.expires_at or occurred > timezone.now() + timedelta(minutes=1):
        raise BusinessError("Sotuv vaqti oflayn smena muddatidan tashqarida.")
    sale = create_sale(
        user=user, shift=shift, items=params["items"], payments=params["payments"],
        idempotency_key=params["key"], request_fingerprint=fingerprint,
        offline_lease=lease, offline_occurred_at=occurred,
        offline_catalog={row["package_id"]: row for row in lease.catalog},
    )
    lease.accepted += 1
    lease.save(update_fields=["accepted"])
    return sale


@transaction.atomic
def release(user, params):
    _, lease = _lock_session(user, params["device"], params["lease_id"])
    if lease.accepted != params["last_sequence"]:
        raise BusinessError("Avval barcha oflayn sotuvlarni yuboring.")
    if lease.active:
        lease.active = False
        lease.save(update_fields=["active"])
    return {"released": True}


class OfflineView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request, action):
        if not request.user.has_code("sale.create") or not request.user.has_code("shift.open"):
            raise PermissionDenied()
        serializer = {"start": StartInput, "sale": OfflineSaleInput, "release": ReleaseInput}[action](data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data
        if action == "start":
            return Response(start(request.user, data))
        if action == "release":
            return Response(release(request.user, data))
        fingerprint = hashlib.sha256(json.dumps(serializer.data, sort_keys=True).encode()).hexdigest()
        return Response(SaleDetailSerializer(upload(request.user, data, fingerprint)).data)
