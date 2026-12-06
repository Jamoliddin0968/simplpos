"""O'rta darajadagi tuzatishlar: hisobotlar, dashboard, parametrlar, login, sozlamalar, Django admin."""

import time
from datetime import timedelta
from decimal import Decimal
from types import SimpleNamespace

import pytest
from django.core.cache import cache
from django.db.models import Sum
from django.utils import timezone
from rest_framework.test import APIClient

from apps.catalog.models import Category
from apps.core.models import AuditLog, DemoRequest, Store
from apps.sales.models import Sale, SaleItem, SaleReturnItem
from apps.sales.services import create_return
from apps.users.models import Permission, Role, User

from .test_flows import sell

pytestmark = pytest.mark.django_db
D = Decimal
LOGIN = "/api/v1/auth/login/"


@pytest.fixture(autouse=True)
def clear_cache():
    cache.clear()  # login hisoblagichi testlar orasida to'planmasin
    yield
    cache.clear()


def client_for(user):
    c = APIClient()
    c.force_authenticate(user)
    return c


def user_with(codes, username="hisobotchi"):
    role = Role.objects.create(name=f"Rol {username}", max_discount_percent=0)
    role.permissions.set(Permission.objects.filter(code__in=codes))
    return User.objects.create_user(username, password="x123456", role=role)


def backdate(sale, days):
    Sale.objects.filter(pk=sale.pk).update(created_at=timezone.now() - timedelta(days=days))


def return_one(shop, user, sale, cash, qty=1):
    item = sale.items.get()
    return create_return(sale, user=user, shift=shop["shift"], items=[{"sale_item_id": item.id, "quantity": qty}],
                         refund_method_id=cash.id, reason="test")


def period_net(date_from, date_to):
    """Davrdagi jami sotuv − jami qaytarish (tekshiruv uchun mustaqil hisob)."""
    sold = SaleItem.objects.filter(
        sale__status__in=("completed", "partially_returned", "returned"),
        sale__created_at__date__range=(date_from, date_to),
    ).aggregate(s=Sum("net_total"))["s"] or D("0")
    returned = SaleReturnItem.objects.filter(
        sale_return__created_at__date__range=(date_from, date_to)
    ).aggregate(s=Sum("amount"))["s"] or D("0")
    return sold - returned


# ---------------- 1. Hisobotlarda qaytarishlar yo'qolmasin ----------------


def test_profit_report_subtracts_returns_of_sales_from_earlier_period(shop, admin, cashier, cash):
    milk, cola = shop["milk"], shop["cola"]
    old = sell(shop, cashier, milk, 2, [{"payment_method_id": cash.id, "amount": 20000}])
    backdate(old, 40)  # o'tgan oy sotilgan
    return_one(shop, cashier, old, cash)  # shu oy qaytarilgan
    sell(shop, cashier, cola, 1, [{"payment_method_id": cash.id, "amount": 12000}])

    data = client_for(admin).get("/api/v1/reports/profit/").json()
    rows = {r["name"]: r for r in data["rows"]}
    assert D(rows["Sut"]["quantity"]) == D("-1")
    assert D(rows["Sut"]["revenue"]) == D("-10000")
    assert D(rows["Cola"]["revenue"]) == D("12000")

    summary = data["summary"]
    assert D(summary["revenue"]) == D("2000")
    assert D(summary["revenue"]) == sum(D(r["revenue"]) for r in data["rows"])
    assert D(summary["cost"]) == sum(D(r["cost"]) for r in data["rows"])
    today = timezone.localdate()
    assert D(summary["revenue"]) == period_net(today - timedelta(days=29), today)


def test_profit_report_by_category_includes_return_only_category(shop, admin, cashier, cash):
    milk, cola = shop["milk"], shop["cola"]
    dairy = Category.objects.create(name="Sut mahsulotlari")
    milk.category = dairy
    milk.save(update_fields=["category"])
    old = sell(shop, cashier, milk, 2, [{"payment_method_id": cash.id, "amount": 20000}])
    backdate(old, 40)
    return_one(shop, cashier, old, cash)
    sell(shop, cashier, cola, 1, [{"payment_method_id": cash.id, "amount": 12000}])

    data = client_for(admin).get("/api/v1/reports/profit/?group_by=category").json()
    rows = {r["id"]: r for r in data["rows"]}
    assert rows[dairy.id]["name"] == "Sut mahsulotlari"
    assert D(rows[dairy.id]["revenue"]) == D("-10000")
    assert D(rows[None]["revenue"]) == D("12000")
    assert D(data["summary"]["revenue"]) == D("2000")


def test_profit_report_by_day_keeps_days_with_only_returns(shop, admin, cashier, cash):
    old = sell(shop, cashier, shop["milk"], 2, [{"payment_method_id": cash.id, "amount": 20000}])
    backdate(old, 40)
    return_one(shop, cashier, old, cash)

    data = client_for(admin).get("/api/v1/reports/profit/?group_by=day").json()
    assert [(r["id"], D(r["revenue"])) for r in data["rows"]] == [(str(timezone.localdate()), D("-10000"))]
    assert D(data["summary"]["revenue"]) == D("-10000")
    assert D(data["summary"]["gross_profit"]) == sum(D(r["profit"]) for r in data["rows"])


def test_abc_report_lists_return_only_products_last(shop, admin, cashier, cash):
    old = sell(shop, cashier, shop["milk"], 2, [{"payment_method_id": cash.id, "amount": 20000}])
    backdate(old, 120)  # ABC davri — 90 kun
    return_one(shop, cashier, old, cash)
    sell(shop, cashier, shop["cola"], 1, [{"payment_method_id": cash.id, "amount": 12000}])

    rows = client_for(admin).get("/api/v1/reports/abc/").json()["rows"]
    assert [r["name"] for r in rows] == ["Cola", "Sut"]
    assert D(rows[0]["share_percent"]) == D("100")
    assert rows[1]["abc"] == "C"
    assert D(rows[1]["revenue"]) == D("-10000")
    assert D(rows[1]["cumulative_percent"]) == D("100")


def test_cashier_report_includes_returns_by_user_without_sales(shop, admin, cashier, cash):
    old = sell(shop, cashier, shop["milk"], 2, [{"payment_method_id": cash.id, "amount": 20000}])
    backdate(old, 40)
    return_one(shop, cashier, old, cash)

    rows = client_for(admin).get("/api/v1/reports/cashiers/").json()["rows"]
    assert len(rows) == 1
    assert rows[0]["cashier_id"] == cashier.id
    assert rows[0]["sales_count"] == 0
    assert D(rows[0]["returns_total"]) == D("10000")


def test_report_money_and_quantity_are_decimal_strings(shop, admin, cashier, cash):
    """Hisobotlar Decimal'ni serializerlar kabi satr qilib qaytaradi (float emas): pul 2, miqdor 3 xona."""
    sell(shop, cashier, shop["cola"], 1, [{"payment_method_id": cash.id, "amount": 12000}])
    c = client_for(admin)

    dash = c.get("/api/v1/reports/dashboard/").json()
    for value in (dash["today"]["total"], dash["month"]["total"], dash["today_gross_profit"],
                  dash["debtors_total"], dash["chart"][-1]["total"]):
        assert isinstance(value, str) and len(value.split(".")[1]) == 2, value
    assert dash["today"]["total"] == "12000.00"
    assert isinstance(dash["today"]["count"], int) and isinstance(dash["debtors_count"], int)

    profit = c.get("/api/v1/reports/profit/").json()
    assert profit["summary"]["revenue"] == "12000.00"
    assert all(isinstance(v, str) and len(v.split(".")[1]) == 2 for v in profit["summary"].values())
    row = profit["rows"][0]
    for key in ("revenue", "cost", "profit", "margin_percent"):
        assert isinstance(row[key], str) and len(row[key].split(".")[1]) == 2, (key, row[key])
    assert row["quantity"] == "1.000"


# ---------------- 2. Dashboard: muddati o'tgan qarzlar ----------------


def test_dashboard_overdue_count_ignores_cancelled_sales(shop, admin, cashier):
    customer = shop["customer"]
    active = sell(shop, cashier, shop["cola"], 1, [], customer_id=customer.id)
    cancelled = sell(shop, cashier, shop["cola"], 1, [], customer_id=customer.id)
    past = timezone.localdate() - timedelta(days=3)
    Sale.objects.filter(pk__in=[active.pk, cancelled.pk]).update(debt_due_date=past)
    Sale.objects.filter(pk=cancelled.pk).update(status="cancelled")

    data = client_for(admin).get("/api/v1/reports/dashboard/").json()
    assert data["overdue_count"] == 1


# ---------------- 3. Ombor hisobotida tannarx faqat stock.view_cost bilan ----------------


def test_stock_report_hides_cost_without_view_cost(shop, admin):
    viewer = user_with(["report.stock"])
    hidden = client_for(viewer).get("/api/v1/reports/stock/").json()
    assert hidden["total_value"] is None
    assert hidden["by_category"] and all(c["value"] is None for c in hidden["by_category"])
    assert hidden["expiring"] and all(b["value"] is None for b in hidden["expiring"])

    shown = client_for(admin).get("/api/v1/reports/stock/").json()
    # 5×7000 + 5×8000 (sut) + 24×9000 (cola)
    assert D(shown["total_value"]) == D("291000")
    assert all(c["value"] is not None for c in shown["by_category"])
    assert all(b["value"] is not None for b in shown["expiring"])


# ---------------- 4. Noto'g'ri parametrlar — 400, 500 emas ----------------


@pytest.mark.parametrize("url,field", [
    ("/api/v1/reports/abc/?dead_days=abc", "dead_days"),
    ("/api/v1/reports/abc/?dead_days=0", "dead_days"),
    ("/api/v1/reports/abc/?dead_days=99999999999999999999999", "dead_days"),
    ("/api/v1/reports/stock-balances/?category=abc", "category"),
    ("/api/v1/reports/profit/?group_by=week", "group_by"),
    ("/api/v1/reports/profit/?date_from=2025-01-01&date_to=2026-12-01", "date_from"),
    ("/api/v1/reports/cashiers/?date_from=2000-01-01&date_to=2026-12-01", "date_from"),
])
def test_bad_report_params_return_400(admin, url, field):
    r = client_for(admin).get(url)
    assert r.status_code == 400, r.content
    assert field in r.json()


def test_report_period_up_to_limit_is_allowed(shop, admin):
    c = client_for(admin)
    assert c.get("/api/v1/reports/profit/?date_from=2025-01-01&date_to=2026-01-01").status_code == 200  # 366 kun
    assert c.get("/api/v1/reports/abc/?dead_days=3650").status_code == 200
    assert c.get("/api/v1/reports/stock-balances/?category=1").status_code == 200


# ---------------- 5. Login: login bo'yicha bloklash, bir xil javoblar ----------------


def login(username, password, ip="10.0.0.1"):
    return APIClient().post(LOGIN, {"username": username, "password": password}, format="json", REMOTE_ADDR=ip)


def test_unknown_username_and_wrong_password_look_the_same(admin):
    unknown, wrong = login("hech_kim", "x123456"), login("boss", "notright", ip="10.0.0.2")
    assert unknown.status_code == wrong.status_code == 401
    assert unknown.json() == wrong.json()


def test_login_locks_username_after_failures_from_many_ips(admin):
    # Har urinish boshqa IP dan — IP bo'yicha throttle ushlamaydi, login bo'yicha cheklov ushlaydi
    for i in range(10):
        assert login("boss", "notright", ip=f"10.1.0.{i}").status_code == 401
    r = login("boss", "x123456", ip="10.2.0.1")
    assert r.status_code == 429
    assert "Urinishlar juda ko'p" in r.json()["detail"]
    assert login(" BOSS ", "x123456", ip="10.2.0.2").status_code == 429  # kalit normallashtirilgan
    # Boshqa login bloklanmagan
    User.objects.create_user("boshqa", password="x123456")
    assert login("boshqa", "x123456", ip="10.2.0.3").status_code == 200


def test_login_lock_expires(admin, monkeypatch):
    for i in range(10):
        login("boss", "notright", ip=f"10.1.1.{i}")
    assert login("boss", "x123456", ip="10.2.1.1").status_code == 429
    later = time.time() + 15 * 60 + 5
    monkeypatch.setattr(time, "time", lambda: later)
    assert login("boss", "x123456", ip="10.2.1.2").status_code == 200


def test_successful_login_resets_failure_counter(admin):
    for i in range(9):
        assert login("boss", "notright", ip=f"10.3.0.{i}").status_code == 401
    assert login("boss", "x123456", ip="10.3.1.1").status_code == 200
    for i in range(9):
        assert login("boss", "notright", ip=f"10.3.2.{i}").status_code == 401
    assert login("boss", "x123456", ip="10.3.3.1").status_code == 200


def test_unknown_username_counts_towards_lock(seeded):
    for i in range(10):
        assert login("hech_kim", "x", ip=f"10.4.0.{i}").status_code == 401
    assert login("hech_kim", "x", ip="10.4.1.1").status_code == 429


@pytest.fixture
def fake_multi_shop(monkeypatch):
    """Ko'p do'konli login mantig'i (sxemalarsiz): do'kon katalogi va sxema almashtirish soxtalashtiriladi."""
    import apps.users.api as users_api

    state = {"active": True, "hashed": []}
    shop = SimpleNamespace(code="alfa", name="Alfa", schema_name="shop_alfa")
    monkeypatch.setattr(users_api, "is_enabled", lambda: True)
    monkeypatch.setattr(users_api, "activate", lambda schema: None)
    monkeypatch.setattr(users_api, "current_shop_code", lambda: "alfa")

    def find_account(username):
        if username != "boss":
            return None
        shop.is_active = state["active"]
        return SimpleNamespace(shop=shop)

    real_make_password = users_api.make_password
    monkeypatch.setattr(users_api, "find_account", find_account)
    monkeypatch.setattr(users_api, "make_password", lambda p: state["hashed"].append(p) or real_make_password(p))
    return state


def test_blocked_shop_is_revealed_only_after_correct_password(admin, fake_multi_shop):
    fake_multi_shop["active"] = False
    wrong = login("boss", "notright")
    assert wrong.status_code == 401
    assert wrong.json() == login("hech_kim", "notright", ip="10.0.0.9").json()
    r = login("boss", "x123456", ip="10.0.0.3")
    assert r.status_code == 403
    assert "bloklangan" in r.json()["detail"]
    assert "access" not in r.json()


def test_unknown_account_runs_dummy_password_hash(admin, fake_multi_shop):
    assert login("hech_kim", "parol123").status_code == 401
    assert fake_multi_shop["hashed"] == ["parol123"]
    r = login("boss", "x123456", ip="10.0.0.4")
    assert r.status_code == 200
    assert r.json()["user"]["shop"] == {"code": "alfa", "name": "Alfa"}
    assert fake_multi_shop["hashed"] == ["parol123"]  # mavjud login uchun soxta xesh yo'q


# ---------------- 5b. Parolni almashtirish ----------------


CHANGE = "/api/v1/auth/change-password/"


@pytest.mark.parametrize("payload,field", [
    ({"old_password": "x123456", "new_password": ["a"]}, "new_password"),
    ({"old_password": "x123456", "new_password": {"a": 1}}, "new_password"),
    ({"old_password": "x123456"}, "new_password"),
    ({"old_password": "x123456", "new_password": "12345"}, "new_password"),
    ({"old_password": "wrong", "new_password": "yangi-parol-1"}, "old_password"),
    ({"old_password": ["x"], "new_password": "yangi-parol-1"}, "old_password"),
])
def test_change_password_validation(cashier, payload, field):
    r = client_for(cashier).post(CHANGE, payload, format="json")
    assert r.status_code == 400, r.content
    assert field in r.json()
    cashier.refresh_from_db()
    assert cashier.check_password("x123456")


def test_change_password_uses_django_validators(cashier, settings):
    settings.AUTH_PASSWORD_VALIDATORS = [
        {"NAME": "django.contrib.auth.password_validation.NumericPasswordValidator"},
    ]
    r = client_for(cashier).post(CHANGE, {"old_password": "x123456", "new_password": "98765432"}, format="json")
    assert r.status_code == 400
    assert "new_password" in r.json()


def test_change_password_success_is_audited(cashier):
    r = client_for(cashier).post(CHANGE, {"old_password": "x123456", "new_password": "yangi-parol-1"}, format="json")
    assert r.status_code == 200
    cashier.refresh_from_db()
    assert cashier.check_password("yangi-parol-1")
    log = AuditLog.objects.get(action="change_password")
    assert log.user_id == cashier.id and log.entity_id == cashier.id
    assert "yangi-parol-1" not in str(log.new_values) + str(log.old_values)


# ---------------- 6. Sozlamalar: 403 va audit ----------------


def test_settings_update_requires_permission(cashier):
    r = client_for(cashier).put("/api/v1/settings/", {"name": "Boshqa"}, format="json")
    assert r.status_code == 403
    assert Store.load().name != "Boshqa"


def test_settings_update_is_audited_with_changed_fields(admin):
    c = client_for(admin)
    old_name = Store.load().name
    r = c.patch("/api/v1/settings/", {"name": "Yangi do'kon", "phone": Store.load().phone}, format="json")
    assert r.status_code == 200
    log = AuditLog.objects.get(entity_type="Store", action="update")
    assert log.old_values == {"name": old_name}
    assert log.new_values == {"name": "Yangi do'kon"}
    # O'zgarishsiz saqlash jurnalni to'ldirmaydi
    assert c.patch("/api/v1/settings/", {"name": "Yangi do'kon"}, format="json").status_code == 200
    assert AuditLog.objects.filter(entity_type="Store").count() == 1


# ---------------- 7. Demo so'rovlar Django admin'da ----------------


def test_demo_requests_registered_in_admin_in_both_modes():
    from django.contrib import admin
    from django.contrib.admin import AdminSite

    from apps.catalog.models import Product
    from apps.core.admin import register_models

    assert admin.site.is_registered(DemoRequest)
    platform = AdminSite(name="platform-test")
    register_models(platform, multi_shop=True)
    assert platform.is_registered(DemoRequest)
    assert not platform.is_registered(Product)  # do'kon sxemasidagi biznes jadvallar emas
    single = AdminSite(name="single-test")
    register_models(single, multi_shop=False)
    assert single.is_registered(DemoRequest) and single.is_registered(Product)
