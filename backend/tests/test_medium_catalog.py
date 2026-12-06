"""Katalog va aksiyalar: o'rta darajadagi xatolar uchun regressiya testlari."""

from datetime import timedelta
from decimal import Decimal

import pytest
from django.utils import timezone
from rest_framework.exceptions import APIException
from rest_framework.test import APIClient

from apps.catalog.models import PriceType, ProductPackage, ScaleBarcodeFormat, Unit
from apps.catalog.services import find_by_code, resolve_price
from apps.promotions.models import Promotion, PromotionItem
from apps.sales.services import calculate
from apps.users.models import Permission, Role, User

from .conftest import make_product

pytestmark = pytest.mark.django_db
D = Decimal


def client_for(user):
    c = APIClient()
    c.force_authenticate(user)
    return c


def base_pkg(p):
    return p.packages.get(is_base=True)


# ---------------------------------------------------------------- 1. Aksiya qiymatlari


def promo_payload(**kw):
    data = {"name": "Test", "type": "percent", "value": "10", "starts_at": timezone.now().isoformat(), "items": []}
    data.update(kw)
    return data


@pytest.fixture
def promo_client(admin, shop):
    return client_for(admin)


def with_item(shop, **kw):
    return promo_payload(items=[{"product": shop["cola"].id}], **kw)


@pytest.mark.parametrize(
    "fields",
    [
        {"type": "buy_x_get_y", "value": "0", "buy_quantity": "2", "free_quantity": "-2"},
        {"type": "buy_x_get_y", "value": "0", "buy_quantity": "-1", "free_quantity": "1"},
        {"type": "buy_x_get_y", "value": "0", "buy_quantity": "0", "free_quantity": "1"},
        {"type": "fixed_amount", "value": "-100"},
        {"type": "percent", "value": "-5"},
        {"type": "percent", "value": "101"},
    ],
)
def test_promotion_rejects_bad_item_values(promo_client, shop, fields):
    r = promo_client.post("/api/v1/promotions/", with_item(shop, **fields), format="json")
    assert r.status_code == 400, r.content
    assert not Promotion.objects.exists()


def test_receipt_threshold_value_capped(promo_client):
    r = promo_client.post(
        "/api/v1/promotions/",
        promo_payload(type="receipt_threshold", value="150", min_receipt_amount="1000"),
        format="json",
    )
    assert r.status_code == 400, r.content
    ok = promo_client.post(
        "/api/v1/promotions/",
        promo_payload(type="receipt_threshold", value="100", min_receipt_amount="1000"),
        format="json",
    )
    assert ok.status_code == 201, ok.content


def test_percent_cap_uses_instance_value_on_patch(promo_client, shop):
    r = promo_client.post("/api/v1/promotions/", with_item(shop, type="fixed_amount", value="500"), format="json")
    assert r.status_code == 201, r.content
    pid = r.json()["id"]
    r = promo_client.patch(f"/api/v1/promotions/{pid}/", {"type": "percent"}, format="json")
    assert r.status_code == 400, r.content
    assert Promotion.objects.get(pk=pid).type == "fixed_amount"


def test_bundle_requires_positive_price(promo_client, shop):
    items = [{"product": shop["cola"].id, "quantity": "1"}, {"product": shop["milk"].id, "quantity": "1"}]
    r = promo_client.post("/api/v1/promotions/", promo_payload(type="bundle", value="0", items=items), format="json")
    assert r.status_code == 400, r.content
    bad_qty = [{"product": shop["cola"].id, "quantity": "-1"}]
    r = promo_client.post("/api/v1/promotions/", promo_payload(type="bundle", value="1000", items=bad_qty), format="json")
    assert r.status_code == 400, r.content
    r = promo_client.post("/api/v1/promotions/", promo_payload(type="bundle", value="15000", items=items), format="json")
    assert r.status_code == 201, r.content


def test_promotion_period_must_be_ordered(promo_client, shop):
    now = timezone.now()
    r = promo_client.post(
        "/api/v1/promotions/",
        with_item(shop, starts_at=now.isoformat(), ends_at=(now - timedelta(days=1)).isoformat()),
        format="json",
    )
    assert r.status_code == 400, r.content
    r = promo_client.post("/api/v1/promotions/", with_item(shop, starts_at=now.isoformat()), format="json")
    assert r.status_code == 201, r.content
    # PATCH faqat ends_at: boshlanish vaqti bazadan olinadi
    r = promo_client.patch(
        f"/api/v1/promotions/{r.json()['id']}/", {"ends_at": (now - timedelta(hours=1)).isoformat()}, format="json"
    )
    assert r.status_code == 400, r.content


def test_bad_promotions_in_db_do_not_break_sale(shop, cashier):
    """Validatsiyani chetlab bazaga tushgan noto'g'ri aksiyalar sotuvni 500 qilmasin."""
    cola = shop["cola"]
    now = timezone.now()
    bad = Promotion.objects.create(name="2-2", type="buy_x_get_y", value=0, buy_quantity=2, free_quantity=-2, starts_at=now)
    PromotionItem.objects.create(promotion=bad, product=cola)
    big = Promotion.objects.create(name="200%", type="percent", value=200, starts_at=now)
    PromotionItem.objects.create(promotion=big, product=cola)
    Promotion.objects.create(name="Chek 150%", type="receipt_threshold", value=150, min_receipt_amount=1, starts_at=now)
    q = calculate(user=cashier, items=[{"package_id": base_pkg(cola).id, "quantity": 3}])
    line = q.lines[0]
    assert line.promo_discount <= line.quantity * line.unit_price
    assert q.receipt_discount >= 0
    assert q.total >= 0


# ---------------------------------------------------------------- 2. price.change huquqi


@pytest.fixture
def product_manager(seeded):
    role = Role.objects.create(name="Tovarchi", max_discount_percent=0)
    role.permissions.set(Permission.objects.filter(code__in=["product.view", "product.manage"]))
    return User.objects.create_user("tovarchi", password="x123456", role=role)


def product_payload(pt):
    return {
        "name": "Pepsi 1L",
        "unit": Unit.objects.get(short_name="dona").id,
        "packages": [
            {"name": "dona", "ratio": "1", "is_base": True, "barcodes": ["777001"], "prices": [{"price_type": pt, "price": "9000"}]},
            {"name": "yashik", "ratio": "12", "is_base": False, "barcodes": ["777012"], "prices": [{"price_type": pt, "price": "100000"}]},
        ],
    }


def created_product(c, pt):
    r = c.post("/api/v1/products/", product_payload(pt), format="json")
    assert r.status_code == 201, r.content
    data = r.json()
    payload = product_payload(pt)
    for i, pk in enumerate(data["packages"]):
        payload["packages"][i]["id"] = pk["id"]
    return data["id"], payload


def test_product_manager_can_create_product_with_initial_prices(product_manager):
    pt = PriceType.default().id
    pid, payload = created_product(client_for(product_manager), pt)
    # o'zgarishsiz qayta saqlash ruxsat etiladi
    r = client_for(product_manager).patch(f"/api/v1/products/{pid}/", payload, format="json")
    assert r.status_code == 200, r.content


def test_new_base_package_with_price_needs_price_change(product_manager):
    pt = PriceType.default().id
    c = client_for(product_manager)
    pid, payload = created_product(c, pt)
    payload["packages"][0]["is_base"] = False
    payload["packages"].append(
        {"name": "arzon", "ratio": "1", "is_base": True, "barcodes": [], "prices": [{"price_type": pt, "price": "1"}]}
    )
    r = c.patch(f"/api/v1/products/{pid}/", payload, format="json")
    assert r.status_code == 400, r.content
    assert ProductPackage.objects.filter(product_id=pid).count() == 2
    assert resolve_price(ProductPackage.objects.get(product_id=pid, is_base=True), None, 1) == D("9000")


def test_ratio_change_on_priced_package_needs_price_change(product_manager):
    pt = PriceType.default().id
    c = client_for(product_manager)
    pid, payload = created_product(c, pt)
    payload["packages"][1]["ratio"] = "24"
    r = c.patch(f"/api/v1/products/{pid}/", payload, format="json")
    assert r.status_code == 400, r.content
    assert ProductPackage.objects.get(product_id=pid, name="yashik").ratio == D("12")


def test_price_change_holder_can_add_package_and_change_ratio(admin, product_manager):
    pt = PriceType.default().id
    pid, payload = created_product(client_for(product_manager), pt)
    payload["packages"][1]["ratio"] = "24"
    payload["packages"].append(
        {"name": "blok", "ratio": "6", "is_base": False, "barcodes": [], "prices": [{"price_type": pt, "price": "50000"}]}
    )
    r = client_for(admin).patch(f"/api/v1/products/{pid}/", payload, format="json")
    assert r.status_code == 200, r.content
    assert ProductPackage.objects.get(product_id=pid, name="yashik").ratio == D("24")
    assert ProductPackage.objects.filter(product_id=pid, name="blok").exists()


# ---------------------------------------------------------------- 3. Standart narx turi


def test_default_price_type_cannot_be_unset_or_deleted(admin):
    c = client_for(admin)
    default = PriceType.default()
    r = c.patch(f"/api/v1/price-types/{default.id}/", {"is_default": False}, format="json")
    assert r.status_code == 400, r.content
    r = c.delete(f"/api/v1/price-types/{default.id}/")
    assert r.status_code == 400, r.content
    default.refresh_from_db()
    assert default.is_default


def test_switching_default_price_type(admin):
    c = client_for(admin)
    old = PriceType.default()
    other = PriceType.objects.exclude(pk=old.pk).first()
    r = c.patch(f"/api/v1/price-types/{other.id}/", {"is_default": True}, format="json")
    assert r.status_code == 200, r.content
    old.refresh_from_db()
    assert not old.is_default and PriceType.default() == other
    # nomini o'zgartirish standartlikni buzmaydi
    assert c.patch(f"/api/v1/price-types/{other.id}/", {"name": "Asosiy"}, format="json").status_code == 200
    assert PriceType.default() == other


def test_resolve_price_without_default_type_does_not_crash(shop):
    PriceType.objects.update(is_default=False)
    assert resolve_price(base_pkg(shop["cola"]), None, 1) == D("12000")


def test_no_price_types_gives_business_error(db):
    PriceType.objects.all().delete()
    with pytest.raises(APIException):
        PriceType.default()


# ---------------------------------------------------------------- 4. Shtrix-kod va tarozi


def test_barcode_of_inactive_product_not_found(shop, cashier):
    milk = shop["milk"]
    milk.is_active = False
    milk.save(update_fields=["is_active"])
    with pytest.raises(APIException):
        find_by_code("111")
    r = client_for(cashier).get("/api/v1/products/scan/", {"code": "111"})
    assert r.status_code == 400


def test_scale_format_divisor_must_be_positive(admin):
    c = client_for(admin)
    r = c.post(
        "/api/v1/scale-formats/",
        {"prefix": "29", "plu_length": 5, "value_type": "weight", "value_length": 5, "divisor": 0},
        format="json",
    )
    assert r.status_code == 400, r.content


def test_zero_divisor_in_db_is_skipped(seeded):
    make_product("Olma", 15000, unit="kg", is_weighted=True, plu_code="7")
    ScaleBarcodeFormat.objects.create(prefix="29", plu_length=5, value_length=5, divisor=0)
    with pytest.raises(APIException):
        find_by_code("2900007012500")


def test_longer_scale_prefix_wins(seeded):
    apple = make_product("Olma", 15000, unit="kg", is_weighted=True, plu_code="7")
    ScaleBarcodeFormat.objects.create(prefix="210", plu_length=4, value_type="price", value_length=5, divisor=100)
    res = find_by_code("2100007012500")
    assert res.package.product_id == apple.id
    assert res.amount == D("12.50") and res.quantity is None


def test_scale_plu_miss_tries_next_format(seeded):
    pear = make_product("Nok", 20000, unit="kg", is_weighted=True, plu_code="1007")
    # "210" formati PLU 100 ni o'qiydi (yo'q) — keyin "21" formati PLU 1007 ni topadi
    ScaleBarcodeFormat.objects.create(prefix="210", plu_length=3, value_length=5, divisor=1000)
    res = find_by_code("2101007012500")
    assert res.package.product_id == pear.id
    assert res.quantity == D("1.250")
    with pytest.raises(APIException, match="PLU"):
        find_by_code("2109999012500")
