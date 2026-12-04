from decimal import Decimal

import pytest
from rest_framework.test import APIClient

pytestmark = pytest.mark.django_db


def client_for(user):
    c = APIClient()
    c.force_authenticate(user)
    return c


def test_login_returns_permissions(admin):
    r = APIClient().post("/api/v1/auth/login/", {"username": "boss", "password": "x123456"}, format="json")
    assert r.status_code == 200
    assert "product.manage" in r.json()["user"]["permissions"]


def test_user_management_respects_delegated_roles(admin, cashier):
    from apps.users.models import Permission, Role, User

    role = Role.objects.create(name="User operator", max_discount_percent=5)
    role.permissions.set([*cashier.role.permissions.all(), Permission.objects.get(code="user.manage")])
    operator = User.objects.create_user("operator", password="testpass", role=role)
    c = client_for(operator)
    privileged_role = Role.objects.get(name="Admin")

    assert c.patch(f"/api/v1/users/{admin.pk}/", {"full_name": "Changed"}, format="json").status_code == 403
    assert c.patch(f"/api/v1/users/{cashier.pk}/", {"role": privileged_role.pk}, format="json").status_code == 403
    assert c.patch(f"/api/v1/users/{cashier.pk}/", {"full_name": "Updated"}, format="json").status_code == 200


def test_role_management_cannot_delegate_unheld_permissions(seeded):
    from apps.users.models import Permission, Role, User

    role = Role.objects.create(name="Role operator", max_discount_percent=5)
    role.permissions.set(Permission.objects.filter(code__in=["role.manage", "product.view"]))
    operator = User.objects.create_user("role-operator", password="testpass", role=role)
    c = client_for(operator)
    assert c.post("/api/v1/roles/", {
        "name": "Excess privileges", "permissions": ["settings.manage"],
    }, format="json").status_code == 403
    assert c.post("/api/v1/roles/", {
        "name": "Excess discount", "permissions": ["product.view"], "max_discount_percent": "6",
    }, format="json").status_code == 403
    assert c.post("/api/v1/roles/", {
        "name": "Read only", "permissions": ["product.view"], "max_discount_percent": "5",
    }, format="json").status_code == 201


def test_cashier_cannot_manage_products_or_see_cost(cashier, shop):
    c = client_for(cashier)
    assert c.get("/api/v1/products/").status_code == 200
    assert "last_cost_price" not in c.get("/api/v1/products/").json()["results"][0]
    assert c.post("/api/v1/products/", {}, format="json").status_code == 403
    assert c.get("/api/v1/reports/profit/").status_code == 403


def test_product_create_with_packages_and_price_history(admin, seeded):
    from apps.catalog.models import PriceType, Unit

    c = client_for(admin)
    pt = PriceType.default().id
    payload = {
        "name": "Pepsi 1L",
        "unit": Unit.objects.get(short_name="dona").id,
        "packages": [
            {"name": "dona", "ratio": "1", "is_base": True, "barcodes": ["999001"], "prices": [{"price_type": pt, "price": "9000"}]},
            {"name": "yashik", "ratio": "12", "is_base": False, "barcodes": ["999012"], "prices": [{"price_type": pt, "price": "100000"}]},
        ],
    }
    r = c.post("/api/v1/products/", payload, format="json")
    assert r.status_code == 201, r.content
    pid = r.json()["id"]
    pkgs = r.json()["packages"]
    payload["packages"][0]["id"] = pkgs[0]["id"]
    payload["packages"][1]["id"] = pkgs[1]["id"]
    payload["packages"][0]["prices"][0]["price"] = "9500"
    r = c.put(f"/api/v1/products/{pid}/", payload, format="json")
    assert r.status_code == 200, r.content
    hist = c.get(f"/api/v1/products/{pid}/price_history/").json()["results"]
    assert {h["new_price"] for h in hist} >= {"9500.00"}
    scan = c.get("/api/v1/products/scan/?code=999012").json()
    assert scan["package_name"] == "yashik" and Decimal(str(scan["unit_price"])) == Decimal("100000")


def test_sale_over_http_with_manager_pin(shop, cashier, manager, cash):
    c = client_for(cashier)
    pkg = shop["cola"].packages.get(is_base=True)
    body = {
        "shift_id": shop["shift"].id,
        "items": [{"package_id": pkg.id, "quantity": "10", "discount_amount": "12000"}],
        "payments": [{"payment_method_id": cash.id, "amount": "108000"}],
    }
    r = c.post("/api/v1/sales/", body, format="json")
    assert r.status_code == 400 and r.json()["detail"].startswith("Chegirma limitdan")
    body.update(approver_username="menejer", approver_pin="0000")
    assert c.post("/api/v1/sales/", body, format="json").status_code == 400
    body["approver_pin"] = "1234"
    r = c.post("/api/v1/sales/", body, format="json")
    assert r.status_code == 201, r.content
    assert r.json()["total_amount"] == "108000.00"
    # X-hisobot
    rep = c.get(f"/api/v1/shifts/{shop['shift'].id}/report/").json()
    assert rep["sales_count"] == 1


def test_stock_balances_totals_and_cost_visibility(shop, admin, cashier):
    """Umumiy qoldiqlar: har tovar qoldig'i + jami; tannarx faqat stock.view_cost bilan."""
    url = "/api/v1/reports/stock-balances/"
    data = client_for(admin).get(url).json()
    rows = {r["name"]: r for r in data["results"]}
    # Sut: 5 x 7000 + 5 x 8000; Cola: 24 x 9000 (conftest shop)
    assert Decimal(rows["Sut"]["stock_quantity"]) == Decimal("10")
    assert Decimal(rows["Sut"]["cost_value"]) == Decimal("75000")
    assert Decimal(rows["Sut"]["retail_value"]) == Decimal("100000")
    assert Decimal(data["summary"]["cost_value"]) == Decimal("75000") + Decimal("216000")
    assert Decimal(data["summary"]["retail_value"]) == Decimal("100000") + Decimal("288000")
    assert data["summary"]["in_stock"] == 2

    only = client_for(admin).get(url, {"search": "Cola"}).json()
    assert [r["name"] for r in only["results"]] == ["Cola"]
    assert Decimal(only["summary"]["retail_value"]) == Decimal("288000")

    hidden = client_for(cashier).get(url).json()  # kassirda stock.view_cost yo'q
    assert hidden["summary"]["cost_value"] is None
    assert all(r["cost_value"] is None for r in hidden["results"])
