from datetime import timedelta
from decimal import Decimal
from uuid import uuid4

import pytest
from django.utils import timezone
from rest_framework.test import APIClient

from apps.cashbox.services import open_shift
from apps.inventory.services import current_stock
from apps.sales.models import OfflineLease, Sale, SalePayment

from .conftest import make_product, stock_in

pytestmark = pytest.mark.django_db


def test_offline_reservation_pins_price_and_accepts_exact_retry_after_deadline(admin, cashier, register, cash):
    api = APIClient()
    api.force_authenticate(admin)
    product = make_product("Offline test", "11000.00", barcode="4780012345678")
    stock_in(admin, product, [(2, "6000.00", None)])
    shift = open_shift(register, admin)
    report_url = f"/api/v1/shifts/{shift.pk}/report/"
    report = api.get(report_url)
    assert report.status_code == 200
    assert report.data["offline_active"] is False
    assert report.data["offline_synced_count"] == 0
    assert next(row for row in report.data["by_method"] if row["payment_method_id"] == cash.pk)[
        "payment_method_type"
    ] == "cash"
    scope = {"lease_id": str(uuid4()), "device": str(uuid4())}
    start = api.post("/api/v1/offline/start/", {**scope, "shift_id": shift.pk}, format="json")
    assert start.status_code == 200, start.data
    assert Decimal(start.data["stock"][str(product.pk)]) == 2
    assert start.data["catalog"][0]["barcodes"] == ["4780012345678"]
    lease = OfflineLease.objects.get(pk=scope["lease_id"])
    assert lease.expires_at == shift.opened_at + timedelta(hours=24)
    report = api.get(report_url)
    assert report.data["offline_active"] is True
    assert report.data["offline_synced_count"] == 0

    duplicate_start = api.post("/api/v1/offline/start/", {**scope, "shift_id": shift.pk}, format="json")
    assert duplicate_start.status_code == 200
    assert OfflineLease.objects.count() == 1
    foreign = api.post("/api/v1/offline/start/", {**scope, "shift_id": shift.pk, "device": str(uuid4())}, format="json")
    assert foreign.status_code == 400

    item = {"package_id": product.base_package.pk, "quantity": 2}
    quote = api.post("/api/v1/sales/quote/", {"items": [item]}, format="json")
    assert quote.status_code == 400
    closer = api.post(f"/api/v1/shifts/{shift.pk}/close/", {"actual": {}}, format="json")
    assert closer.status_code == 400
    assert "oflayn" in str(closer.data).lower()
    product.base_package.prices.all().update(price="15000.00")

    occurred = timezone.now() - timedelta(hours=1)
    OfflineLease.objects.filter(pk=lease.pk).update(
        issued_at=occurred - timedelta(minutes=1), expires_at=occurred + timedelta(minutes=1),
    )
    payload = {
        **scope, "key": str(uuid4()), "sequence": 1, "occurred_at": occurred.isoformat(), "items": [item],
        "payments": [{"payment_method_id": cash.pk, "amount": "22000.00"}],
    }
    premature = api.post("/api/v1/offline/release/", {**scope, "last_sequence": 1}, format="json")
    assert premature.status_code == 400
    api.force_authenticate(cashier)
    assert api.post("/api/v1/offline/sale/", payload, format="json").status_code == 400
    api.force_authenticate(admin)
    invalid = api.post("/api/v1/offline/sale/", {**payload, "payments": []}, format="json")
    assert invalid.status_code == 400
    assert current_stock(product) == 2

    first = api.post("/api/v1/offline/sale/", payload, format="json")
    second = api.post("/api/v1/offline/sale/", payload, format="json")
    assert first.status_code == 200, first.data
    assert second.status_code == 200, second.data
    assert first.data["number"] == second.data["number"]
    assert Sale.objects.filter(shift=shift).count() == 1
    report = api.get(report_url)
    assert report.data["offline_active"] is True
    assert report.data["offline_synced_count"] == 1
    assert SalePayment.objects.get(sale__shift=shift).amount == 22000
    assert current_stock(product) == 0
    assert api.post("/api/v1/sales/quote/", {"items": [item]}, format="json").status_code == 400

    conflict = api.post("/api/v1/offline/sale/", {**payload, "sequence": 2}, format="json")
    assert conflict.status_code == 400
    expired = api.post(
        "/api/v1/offline/sale/",
        {**payload, "sequence": 2, "key": str(uuid4()), "occurred_at": timezone.now().isoformat()},
        format="json",
    )
    assert expired.status_code == 400
    assert "muddat" in str(expired.data)
    twice = {**scope, "last_sequence": 1}
    assert api.post("/api/v1/offline/release/", twice, format="json").data == {"released": True}
    assert api.post("/api/v1/offline/release/", twice, format="json").data == {"released": True}
    assert api.post("/api/v1/offline/sale/", payload, format="json").data["number"] == first.data["number"]
    assert not OfflineLease.objects.get(pk=lease.pk).active
    report = api.get(report_url)
    assert report.data["offline_active"] is False
    assert report.data["offline_synced_count"] == 1
