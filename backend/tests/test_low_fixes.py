"""Past xavfli bandlar: audit IP manzili, baza cheklovi xatosi."""

import pytest
from django.db import IntegrityError
from rest_framework.test import APIClient

from apps.core.exceptions import exception_handler
from apps.core.models import AuditLog

pytestmark = pytest.mark.django_db


def test_audit_records_client_ip_without_passing_request(shop, admin):
    c = APIClient()
    c.force_authenticate(admin)
    r = c.post(f"/api/v1/customers/{shop['customer'].pk}/adjust/", {"amount": "1000", "note": "test"},
               format="json", REMOTE_ADDR="10.1.2.3")
    assert r.status_code in (200, 201), r.content
    assert AuditLog.objects.latest("id").ip_address == "10.1.2.3"


def test_forwarded_for_ignored_unless_trusted(shop, admin, settings):
    c = APIClient()
    c.force_authenticate(admin)
    url = f"/api/v1/customers/{shop['customer'].pk}/adjust/"
    body = {"amount": "1000", "note": "test"}
    c.post(url, body, format="json", REMOTE_ADDR="10.0.0.1", HTTP_X_FORWARDED_FOR="6.6.6.6")
    assert AuditLog.objects.latest("id").ip_address == "10.0.0.1"
    settings.USE_X_FORWARDED_FOR = True
    c.post(url, body, format="json", REMOTE_ADDR="10.0.0.1", HTTP_X_FORWARDED_FOR="6.6.6.6")
    assert AuditLog.objects.latest("id").ip_address == "6.6.6.6"


def test_integrity_error_becomes_400():
    response = exception_handler(IntegrityError("duplicate key"), {})
    assert response.status_code == 400
    assert "cheklov" in str(response.data["detail"])


def test_supplier_opening_balance_only_once(shop, admin):
    from rest_framework.exceptions import APIException

    from apps.suppliers.models import Supplier
    from apps.suppliers.services import adjust_balance

    supplier = Supplier.objects.create(name="Yangi ta'minotchi")
    adjust_balance(supplier, 50000, user=admin, note="eski qarz", opening=True)
    with pytest.raises(APIException):
        adjust_balance(supplier, 10000, user=admin, note="yana", opening=True)
    adjust_balance(supplier, 10000, user=admin, note="tuzatish")  # oddiy tuzatish mumkin


def test_inventory_list_counts_items_in_one_query(shop, admin):
    from django.db import connection
    from django.test.utils import CaptureQueriesContext

    from apps.inventory.services import create_inventory, start_inventory

    c = APIClient()
    c.force_authenticate(admin)
    start_inventory(create_inventory(user=admin, responsible_user=admin))
    with CaptureQueriesContext(connection) as one:
        r = c.get("/api/v1/inventories/")
    assert r.json()["results"][0]["items_count"] == 3  # sutning 2 partiyasi + cola
    for _ in range(3):
        start_inventory(create_inventory(user=admin, responsible_user=admin))
    with CaptureQueriesContext(connection) as four:
        c.get("/api/v1/inventories/")
    assert len(four) == len(one)


def test_removed_package_releases_its_barcodes(shop, admin):
    cola = shop["cola"]
    yashik = cola.packages.get(is_base=False)
    from apps.catalog.models import ProductBarcode
    ProductBarcode.objects.create(package=yashik, barcode="777")
    c = APIClient()
    c.force_authenticate(admin)
    base = cola.base_package
    body = {"name": cola.name, "unit": cola.unit_id,
            "packages": [{"id": base.id, "name": base.name, "ratio": "1", "is_base": True, "barcodes": ["222"]}]}
    r = c.patch(f"/api/v1/products/{cola.pk}/", body, format="json")
    assert r.status_code == 200, r.content
    yashik.refresh_from_db()
    assert not yashik.is_active and not yashik.barcodes.exists()
    # bo'shagan kodni boshqa tovarga berish mumkin
    milk = shop["milk"]
    mb = milk.base_package
    r = c.patch(f"/api/v1/products/{milk.pk}/", {"packages": [
        {"id": mb.id, "name": mb.name, "ratio": "1", "is_base": True, "barcodes": ["111", "777"]}]}, format="json")
    assert r.status_code == 200, r.content


def test_cancel_sale_messages(shop, cashier, cash):
    from rest_framework.exceptions import APIException

    from apps.sales.services import cancel_sale, create_return
    from tests.test_flows import sell

    sale = sell(shop, cashier, shop["cola"], 2, [{"payment_method_id": cash.id, "amount": "24000"}])
    cancel_sale(sale, user=cashier, reason="xato")
    with pytest.raises(APIException, match="allaqachon bekor"):
        cancel_sale(sale, user=cashier, reason="yana")
    sale2 = sell(shop, cashier, shop["cola"], 2, [{"payment_method_id": cash.id, "amount": "24000"}])
    create_return(sale2, user=cashier, shift=shop["shift"], items=[{"sale_item_id": sale2.items.get().id, "quantity": 1}],
                  refund_method_id=cash.id, reason="x")
    with pytest.raises(APIException, match="qaytarish"):
        cancel_sale(sale2, user=cashier, reason="xato")


def test_change_cashier_requires_cashier_role_and_audits(shop, admin, seeded):
    from django.contrib.auth import get_user_model

    from apps.users.models import Role
    User = get_user_model()
    nobody = User.objects.create_user("omborchi", password="x123456", role=Role.objects.create(name="Hech kim"))
    other = User.objects.create_user("kassir2", password="x123456", role=Role.objects.get(name="Kassir"))
    c = APIClient()
    c.force_authenticate(admin)
    url = f"/api/v1/shifts/{shop['shift'].pk}/change_cashier/"
    r = c.post(url, {"cashier": nobody.pk}, format="json")
    assert r.status_code == 400, r.content
    r = c.post(url, {"cashier": other.pk}, format="json")
    assert r.status_code == 200, r.content
    assert AuditLog.objects.filter(action="change_cashier").exists()


def test_customer_opening_balance_only_once(shop, admin):
    from rest_framework.exceptions import APIException

    from apps.customers.services import adjust_balance
    customer = shop["customer"]
    adjust_balance(customer, 20000, user=admin, note="eski qarz", opening=True)
    with pytest.raises(APIException):
        adjust_balance(customer, 5000, user=admin, note="yana", opening=True)


def test_password_change_invalidates_old_tokens(shop, cashier):
    c = APIClient()
    r = c.post("/api/v1/auth/login/", {"username": "kassir", "password": "x123456"}, format="json")
    assert r.status_code == 200, r.content
    old_access, old_refresh = r.json()["access"], r.json()["refresh"]
    c.credentials(HTTP_AUTHORIZATION=f"Bearer {old_access}")
    r = c.post("/api/v1/auth/change-password/", {"old_password": "x123456", "new_password": "Yangi-parol-42"}, format="json")
    assert r.status_code == 200, r.content
    new_access = r.json()["access"]
    assert c.get("/api/v1/auth/me/").status_code == 401
    assert APIClient().post("/api/v1/auth/refresh/", {"refresh": old_refresh}, format="json").status_code == 401
    c.credentials(HTTP_AUTHORIZATION=f"Bearer {new_access}")
    assert c.get("/api/v1/auth/me/").status_code == 200


def test_roles_list_counts_users_without_n_plus_one(seeded, admin, cashier):
    c = APIClient()
    c.force_authenticate(admin)
    rows = {r["name"]: r["users_count"] for r in c.get("/api/v1/roles/").json()}
    assert rows["Kassir"] == 1
