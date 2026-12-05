import pytest
from django.utils import timezone
from rest_framework.test import APIClient

pytestmark = pytest.mark.django_db


@pytest.fixture
def api(admin):
    client = APIClient()
    client.force_authenticate(admin)
    return client


@pytest.mark.parametrize("query,field", [
    ("date_to=2026-02-30", "date_to"),
    ("date_from=bad", "date_from"),
    ("date_from=2026-12-04&date_to=2026-12-03", "date_to"),
])
def test_report_validates_period(api, query, field):
    response = api.get(f"/api/v1/reports/profit/?{query}")
    assert response.status_code == 400
    assert field in response.json()


@pytest.mark.parametrize("amount,expected", [("0", 400), ("-1", 400), ("0.01", 201)])
def test_cash_operation_requires_positive_amount(api, shop, amount, expected):
    response = api.post("/api/v1/cash-operations/", {
        "shift": shop["shift"].pk, "type": "in", "amount": amount, "reason": "QA count",
    }, format="json")
    assert response.status_code == expected


def test_inventory_validates_all_counts_before_saving(api, shop, admin):
    inventory = api.post("/api/v1/inventories/", {"responsible_user": admin.pk}, format="json")
    assert inventory.status_code == 201
    url = f"/api/v1/inventories/{inventory.json()['id']}"
    assert api.post(f"{url}/start/", {}, format="json").status_code == 200
    first, second = api.get(f"{url}/items/").json()["results"][:2]
    response = api.post(f"{url}/items/", [
        {"id": first["id"], "actual_quantity": "1"},
        {"id": second["id"], "actual_quantity": "abc"},
    ], format="json")
    assert response.status_code == 400
    assert all(row["actual_quantity"] is None for row in api.get(f"{url}/items/").json()["results"])

    for value in ("2.125", "", None):
        response = api.post(f"{url}/items/", [{"id": first["id"], "actual_quantity": value}], format="json")
        assert response.status_code == 200
        row = next(row for row in response.json()["results"] if row["id"] == first["id"])
        assert row["actual_quantity"] == (value or None)


@pytest.mark.parametrize("fields", [
    {"type": "receipt_threshold", "min_receipt_amount": "100.00"},
    {"type": "buy_x_get_y", "buy_quantity": "2.000", "free_quantity": "1.000"},
])
def test_promotion_can_be_disabled_with_partial_update(api, fields):
    response = api.post("/api/v1/promotions/", {
        "name": "QA promotion", "starts_at": timezone.now().isoformat(), "value": "10", **fields,
    }, format="json")
    assert response.status_code == 201
    updated = api.patch(f"/api/v1/promotions/{response.json()['id']}/", {"is_active": False}, format="json")
    assert updated.status_code == 200
    assert updated.json()["is_active"] is False
    for key, value in fields.items():
        assert updated.json()[key] == value


def test_customer_debts_distinguishes_missing_customer(api, shop):
    assert api.get(f"/api/v1/customers/{shop['customer'].pk}/debts/").json() == []
    assert api.get(f"/api/v1/customers/{shop['customer'].pk + 999}/debts/").status_code == 404


def test_supplier_return_partial_update_preserves_items(api, shop):
    product = shop["milk"]
    batch = product.batches.first()
    supplier_id = batch.purchase_item.purchase.supplier_id
    created = api.post("/api/v1/supplier-returns/", {
        "supplier": supplier_id,
        "reason": "QA draft",
        "items": [{"product": product.pk, "batch": batch.pk, "base_quantity": "1"}],
    }, format="json")
    assert created.status_code == 201
    url = f"/api/v1/supplier-returns/{created.json()['id']}/"
    updated = api.patch(url, {"reason": "QA updated"}, format="json")
    assert updated.status_code == 200
    assert updated.json()["reason"] == "QA updated"
    assert updated.json()["items"] == created.json()["items"]
    assert api.patch(url, {"items": []}, format="json").status_code == 400
