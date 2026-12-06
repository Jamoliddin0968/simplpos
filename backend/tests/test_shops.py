"""Ko'p do'konli rejim: har do'kon alohida sxemada, kirish faqat login/parol bilan."""

import pytest
from django.db import connection
from django.test import override_settings
from rest_framework.test import APIClient

from apps.shops.models import Shop, ShopAccount
from apps.shops.schema import PUBLIC, activate, use_schema
from apps.shops.services import provision_shop

pytestmark = pytest.mark.skipif(connection.vendor != "postgresql", reason="Sxemalar faqat PostgreSQL'da")

MD5 = ["django.contrib.auth.hashers.MD5PasswordHasher"]


@pytest.fixture(scope="session")
def shops(django_db_setup, django_db_blocker):
    """Ikki do'kon bir marta ochiladi (sxema + migratsiya sekin)."""
    with django_db_blocker.unblock(), override_settings(MULTI_SHOP=True, PASSWORD_HASHERS=MD5):
        alfa = provision_shop(Shop(code="alfa", name="Alfa market", owner_username="alfa_admin"), owner_password="alfa12345")
        beta = provision_shop(Shop(code="beta", name="Beta savdo", owner_username="beta_admin"), owner_password="beta12345")
        activate(PUBLIC)
    return {"alfa": alfa, "beta": beta}


@pytest.fixture
def multi(settings, shops, db):
    from django.core.cache import cache

    cache.clear()  # login cheklovi (throttle) testlar orasida to'planmasin
    settings.MULTI_SHOP = True
    activate(PUBLIC)
    yield shops
    activate(PUBLIC)


def login(username, password):
    c = APIClient()
    r = c.post("/api/v1/auth/login/", {"username": username, "password": password}, format="json")
    return c, r


def client_for(username, password):
    c, r = login(username, password)
    assert r.status_code == 200, r.content
    c.credentials(HTTP_AUTHORIZATION=f"Bearer {r.data['access']}", HTTP_X_SHOP=r.data["user"]["shop"]["code"])
    return c, r.data


def product_payload(name, barcode):
    return {
        "name": name, "unit": 1, "packages": [{"name": "dona", "ratio": "1", "is_base": True, "barcodes": [barcode], "prices": []}],
    }


def test_provision_creates_schema_reference_data_and_owner(multi):
    from apps.cashbox.models import PaymentMethod
    from apps.core.models import Store
    from apps.users.models import Role, User

    with use_schema("shop_alfa"):
        assert Store.load().name == "Alfa market"
        assert Role.objects.filter(name="Admin").exists()
        assert PaymentMethod.objects.filter(name="Naqd").exists()
        assert User.objects.get(username="alfa_admin").is_superuser
    assert ShopAccount.objects.get(username="alfa_admin").shop.code == "alfa"


def test_login_finds_shop_by_username(multi):
    _, data = client_for("alfa_admin", "alfa12345")
    assert data["user"]["shop"] == {"code": "alfa", "name": "Alfa market"}
    _, data = client_for("beta_admin", "beta12345")
    assert data["user"]["shop"]["code"] == "beta"


def test_wrong_password_and_unknown_login(multi):
    assert login("alfa_admin", "notright")[1].status_code == 401
    assert login("hech_kim", "alfa12345")[1].status_code == 401


def test_data_is_isolated_between_shops(multi):
    alfa, _ = client_for("alfa_admin", "alfa12345")
    beta, _ = client_for("beta_admin", "beta12345")
    unit = alfa.get("/api/v1/units/").data
    unit_id = (unit["results"] if isinstance(unit, dict) else unit)[0]["id"]

    payload = product_payload("Alfa choy", "4000000000001") | {"unit": unit_id}
    assert alfa.post("/api/v1/products/", payload, format="json").status_code == 201
    names = [p["name"] for p in beta.get("/api/v1/products/").data["results"]]
    assert "Alfa choy" not in names
    # boshqa do'konda xuddi shu shtrix-kod ham bo'lishi mumkin
    assert beta.post("/api/v1/products/", payload | {"name": "Beta choy"}, format="json").status_code == 201
    assert [p["name"] for p in alfa.get("/api/v1/products/").data["results"]] == ["Alfa choy"]


def test_token_cannot_be_used_in_other_shop(multi):
    alfa, data = client_for("alfa_admin", "alfa12345")
    alfa.credentials(HTTP_AUTHORIZATION=f"Bearer {data['access']}", HTTP_X_SHOP="beta")
    assert alfa.get("/api/v1/auth/me/").status_code == 401
    r = APIClient().post("/api/v1/auth/refresh/", {"refresh": data["refresh"]}, format="json", HTTP_X_SHOP="beta")
    assert r.status_code == 401
    r = APIClient().post("/api/v1/auth/refresh/", {"refresh": data["refresh"]}, format="json", HTTP_X_SHOP="alfa")
    assert r.status_code == 200


def test_missing_or_unknown_shop_header(multi):
    _, data = client_for("alfa_admin", "alfa12345")
    c = APIClient()
    c.credentials(HTTP_AUTHORIZATION=f"Bearer {data['access']}")
    assert c.get("/api/v1/auth/me/").status_code == 401
    c.credentials(HTTP_AUTHORIZATION=f"Bearer {data['access']}", HTTP_X_SHOP="yoq")
    assert c.get("/api/v1/auth/me/").status_code == 404


def test_blocked_shop_cannot_login(multi):
    Shop.objects.filter(code="beta").update(is_active=False)
    assert login("beta_admin", "beta12345")[1].status_code == 403
    assert login("alfa_admin", "alfa12345")[1].status_code == 200


def test_usernames_are_unique_across_shops(multi):
    alfa, _ = client_for("alfa_admin", "alfa12345")
    r = alfa.post("/api/v1/users/", {"username": "beta_admin", "password": "x123456"}, format="json")
    assert r.status_code == 400
    assert "username" in r.data

    r = alfa.post("/api/v1/users/", {"username": "alfa_kassir", "password": "x123456", "full_name": "Kassir"}, format="json")
    assert r.status_code == 201, r.content
    _, data = client_for("alfa_kassir", "x123456")
    assert data["user"]["shop"]["code"] == "alfa"
    # o'z loginini saqlash (o'zgartirmasdan) — band deb hisoblanmaydi
    assert alfa.patch(f"/api/v1/users/{r.data['id']}/", {"username": "alfa_kassir"}, format="json").status_code == 200


def test_login_is_rate_limited(multi):
    codes = [login("alfa_admin", "notright")[1].status_code for _ in range(11)]
    assert codes[:10] == [401] * 10
    r = login("alfa_admin", "alfa12345")[1]
    assert r.status_code == 429
    assert "Urinishlar juda ko'p" in r.data["detail"]


def test_platform_endpoints_work_without_shop(multi):
    r = APIClient().post(
        "/api/v1/demo-requests/",
        {"name": "Ali", "phone": "+998901234567", "store": "Do'kon", "language": "uz", "consent": True},
        format="json",
    )
    assert r.status_code == 201
    assert APIClient().get("/api/v1/updates/windows-x64.json").status_code != 401


def test_shop_header_is_ignored_by_platform_admin(multi):
    """/admin/ — platforma paneli: X-Shop sarlavhasi bilan do'kon xodimi unga kira olmaydi."""
    from django.test import Client

    from apps.users.models import User

    with use_schema("shop_alfa"):
        User.objects.create_user("alfa_staff", password="staff12345", is_staff=True, is_superuser=True)
    r = Client().post(
        "/admin/login/?next=/admin/", {"username": "alfa_staff", "password": "staff12345"}, HTTP_X_SHOP="alfa",
    )
    # 302 bo'lsa — kirdi. 200 — forma qayta ko'rsatildi: login public sxemada qidirildi va topilmadi
    assert r.status_code == 200
