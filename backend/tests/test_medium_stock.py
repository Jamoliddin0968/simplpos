"""O'rta darajali muammolar: ta'minot va ombor (narx cheklovlari, holat poygalari, tannarx ko'rinishi,
smena to'lovlari, ta'minotchi balansini tuzatish)."""

from decimal import Decimal

import pytest
from django.db import IntegrityError, transaction
from rest_framework.test import APIClient

from apps.cashbox.services import close_shift, expected_by_method
from apps.catalog.models import PriceType
from apps.core.exceptions import BusinessError
from apps.core.models import AuditLog
from apps.inventory.api import WriteOffSerializer
from apps.inventory.models import WriteOff, WriteOffItem
from apps.inventory.services import approve_write_off, cancel_write_off
from apps.suppliers.api import PurchaseSerializer, SupplierReturnSerializer
from apps.suppliers.models import (
    Purchase,
    PurchaseItem,
    Supplier,
    SupplierPayment,
    SupplierReturn,
    SupplierTransaction,
)
from apps.suppliers.services import (
    cancel_purchase,
    cancel_supplier_return,
    complete_supplier_return,
    pay_supplier,
    receive_purchase,
)
from apps.users.models import Permission, Role, User

pytestmark = pytest.mark.django_db
D = Decimal


def client_for(user):
    c = APIClient()
    c.force_authenticate(user)
    return c


def user_with(username, codes):
    role = Role.objects.create(name=f"role-{username}")
    role.permissions.set(Permission.objects.filter(code__in=codes))
    return User.objects.create_user(username, password="x123456", role=role)


def draft_purchase(user, product, *, supplier=None, cost="1000", qty="2", retail=None):
    supplier = supplier or Supplier.objects.get_or_create(name="Test supplier")[0]
    pur = Purchase.objects.create(number=f"MP-{Purchase.objects.count() + 1}", supplier=supplier, created_by=user)
    PurchaseItem.objects.create(
        purchase=pur, product=product, package=product.base_package, quantity=D(qty), base_quantity=D(qty),
        cost_price=D(cost), total=0, new_retail_price=retail,
    )
    return pur


def purchase_body(product, supplier, **item):
    return {
        "supplier": supplier.pk,
        "items": [{"product": product.pk, "package": product.base_package.pk, "quantity": "2", "cost_price": "1000", **item}],
    }


# ---------------- 1. Manfiy/nol narxlar ----------------


@pytest.mark.parametrize(
    "item, field",
    [({"cost_price": "-5000"}, "cost_price"), ({"new_retail_price": "0"}, "new_retail_price"),
     ({"new_retail_price": "-1"}, "new_retail_price")],
)
def test_purchase_rejects_negative_prices(shop, admin, item, field):
    supplier = Supplier.objects.create(name="Narx")
    r = client_for(admin).post("/api/v1/purchases/", purchase_body(shop["cola"], supplier, **item), format="json")
    assert r.status_code == 400, r.content
    assert field in str(r.json())
    assert not Purchase.objects.filter(supplier=supplier).exists()


def test_purchase_accepts_zero_cost_and_positive_retail(shop, admin):
    supplier = Supplier.objects.create(name="Bonus")
    body = purchase_body(shop["cola"], supplier, cost_price="0", new_retail_price="15000")
    r = client_for(admin).post("/api/v1/purchases/", body, format="json")
    assert r.status_code == 201, r.content
    assert D(r.json()["total_amount"]) == 0


def test_purchase_item_db_constraints(shop, admin):
    pur = draft_purchase(admin, shop["cola"])
    for kw in ({"cost_price": D("-1")}, {"new_retail_price": D("0")}, {"new_retail_price": D("-5")}):
        with pytest.raises(IntegrityError), transaction.atomic():
            PurchaseItem.objects.create(
                purchase=pur, product=shop["cola"], package=shop["cola"].base_package, quantity=1, base_quantity=1,
                **{"cost_price": D("1"), "total": 0, **kw},
            )


def test_receive_sets_valid_new_retail_price(shop, admin):
    cola = shop["cola"]
    receive_purchase(draft_purchase(admin, cola, retail=D("13000")), admin)
    price = cola.base_package.prices.get(price_type=PriceType.default(), min_quantity=1)
    assert price.price == D("13000")


# ---------------- 2. Holat poygalari (eskirgan nusxa bilan saqlash) ----------------


def _write_off(shop, admin):
    batch = shop["cola"].batches.first()
    r = client_for(admin).post("/api/v1/write-offs/", {
        "reason": "damaged", "items": [{"product": shop["cola"].pk, "batch": batch.pk, "quantity": "1"}],
    }, format="json")
    assert r.status_code == 201, r.content
    return WriteOff.objects.get(pk=r.json()["id"]), batch


def test_write_off_stale_update_after_approve_is_rejected(shop, admin):
    wo, batch = _write_off(shop, admin)
    stale = WriteOff.objects.get(pk=wo.pk)
    approve_write_off(wo, admin)
    s = WriteOffSerializer(stale, data={"note": "x", "items": [{"product": shop["cola"].pk, "batch": batch.pk, "quantity": "5"}]},
                           partial=True)
    assert s.is_valid(), s.errors
    with pytest.raises(BusinessError):
        s.save()
    wo.refresh_from_db()
    assert wo.status == WriteOff.Status.APPROVED and wo.note == ""
    assert list(WriteOffItem.objects.filter(write_off=wo).values_list("quantity", flat=True)) == [D("1")]


def test_write_off_stale_cancel_after_approve_is_rejected(shop, admin):
    wo, _ = _write_off(shop, admin)
    stale = WriteOff.objects.get(pk=wo.pk)
    approve_write_off(wo, admin)
    with pytest.raises(BusinessError):
        cancel_write_off(stale, admin)
    wo.refresh_from_db()
    assert wo.status == WriteOff.Status.APPROVED


def test_write_off_patch_and_cancel_draft_via_api(shop, admin):
    wo, _ = _write_off(shop, admin)
    c = client_for(admin)
    r = c.patch(f"/api/v1/write-offs/{wo.pk}/", {"note": "yangi"}, format="json")
    assert r.status_code == 200, r.content
    wo.refresh_from_db()
    assert wo.note == "yangi" and wo.status == WriteOff.Status.DRAFT and wo.items.count() == 1
    assert c.post(f"/api/v1/write-offs/{wo.pk}/cancel/").json()["status"] == "cancelled"
    assert c.post(f"/api/v1/write-offs/{wo.pk}/cancel/").status_code == 400


def test_purchase_stale_update_after_receive_is_rejected(shop, admin):
    pur = draft_purchase(admin, shop["cola"])
    stale = Purchase.objects.get(pk=pur.pk)
    receive_purchase(pur, admin)
    s = PurchaseSerializer(stale, data={"note": "x"}, partial=True)
    assert s.is_valid(), s.errors
    with pytest.raises(BusinessError):
        s.save()
    pur.refresh_from_db()
    assert pur.status == Purchase.Status.RECEIVED and pur.received_by_id == admin.pk and pur.note == ""


def test_purchase_patch_draft_keeps_other_fields(shop, admin):
    pur = draft_purchase(admin, shop["cola"])
    r = client_for(admin).patch(f"/api/v1/purchases/{pur.pk}/", {"note": "izoh"}, format="json")
    assert r.status_code == 200, r.content
    pur.refresh_from_db()
    assert pur.note == "izoh" and pur.status == Purchase.Status.DRAFT and pur.items.count() == 1


def test_purchase_stale_cancel_after_receive_and_cancel_audit(shop, admin):
    pur = draft_purchase(admin, shop["cola"])
    stale = Purchase.objects.get(pk=pur.pk)
    receive_purchase(pur, admin)
    with pytest.raises(BusinessError):
        cancel_purchase(stale, admin)
    pur.refresh_from_db()
    assert pur.status == Purchase.Status.RECEIVED

    draft = draft_purchase(admin, shop["cola"])
    r = client_for(admin).post(f"/api/v1/purchases/{draft.pk}/cancel/")
    assert r.status_code == 200 and r.json()["status"] == "cancelled"
    assert AuditLog.objects.filter(action="cancel", entity_type="Purchase", entity_id=draft.pk).exists()


def _supplier_return(shop, admin):
    batch = shop["milk"].batches.order_by("id").first()
    supplier = batch.purchase_item.purchase.supplier
    r = client_for(admin).post("/api/v1/supplier-returns/", {
        "supplier": supplier.pk, "reason": "test", "items": [{"product": shop["milk"].pk, "batch": batch.pk, "base_quantity": "1"}],
    }, format="json")
    assert r.status_code == 201, r.content
    return SupplierReturn.objects.get(pk=r.json()["id"]), supplier


def test_supplier_return_stale_update_cannot_revert_completed(shop, admin):
    sr, supplier = _supplier_return(shop, admin)
    debt_before = Supplier.objects.get(pk=supplier.pk).debt_balance
    stale = SupplierReturn.objects.get(pk=sr.pk)
    complete_supplier_return(sr, admin)
    s = SupplierReturnSerializer(stale, data={"reason": "boshqa"}, partial=True)
    assert s.is_valid(), s.errors
    with pytest.raises(BusinessError):
        s.save()
    sr.refresh_from_db()
    assert sr.status == SupplierReturn.Status.COMPLETED and sr.reason == "test"
    # Qayta yakunlash mumkin emas: qoldiq va qarz bir marta ayiriladi
    with pytest.raises(BusinessError):
        complete_supplier_return(stale, admin)
    supplier.refresh_from_db()
    assert supplier.debt_balance == debt_before - sr.total_amount
    assert SupplierTransaction.objects.filter(supplier=supplier, type="return").count() == 1


def test_supplier_return_stale_cancel_after_complete_is_rejected(shop, admin):
    sr, _ = _supplier_return(shop, admin)
    stale = SupplierReturn.objects.get(pk=sr.pk)
    complete_supplier_return(sr, admin)
    with pytest.raises(BusinessError):
        cancel_supplier_return(stale, admin)
    sr.refresh_from_db()
    assert sr.status == SupplierReturn.Status.COMPLETED


def test_supplier_return_complete_and_cancel_are_audited(shop, admin):
    c = client_for(admin)
    sr, _ = _supplier_return(shop, admin)
    r = c.patch(f"/api/v1/supplier-returns/{sr.pk}/", {"reason": "yangi sabab"}, format="json")
    assert r.status_code == 200, r.content
    assert r.json()["reason"] == "yangi sabab" and r.json()["status"] == "draft"
    assert c.post(f"/api/v1/supplier-returns/{sr.pk}/complete/").status_code == 200
    assert AuditLog.objects.filter(action="complete", entity_type="SupplierReturn", entity_id=sr.pk).exists()
    assert c.post(f"/api/v1/supplier-returns/{sr.pk}/cancel/").status_code == 400

    sr2, _ = _supplier_return(shop, admin)
    r = c.post(f"/api/v1/supplier-returns/{sr2.pk}/cancel/")
    assert r.status_code == 200 and r.json()["status"] == "cancelled"
    assert AuditLog.objects.filter(action="cancel", entity_type="SupplierReturn", entity_id=sr2.pk).exists()


# ---------------- 3. Tannarx faqat stock.view_cost bilan ----------------


@pytest.fixture
def storekeeper(seeded):
    return user_with("omborchi", ["report.stock", "inventory.manage", "write_off.create", "write_off.approve"])


def _cost_payloads(shop, admin, user):
    wo, _ = _write_off(shop, admin)
    approve_write_off(wo, admin)
    c = client_for(admin)
    inv = c.post("/api/v1/inventories/", {"responsible_user": admin.pk}, format="json").json()
    assert c.post(f"/api/v1/inventories/{inv['id']}/start/").status_code == 200
    u = client_for(user)
    return {
        "batch": u.get("/api/v1/batches/").json()["results"][0],
        "movement": u.get("/api/v1/stock-movements/").json()["results"][0],
        "inventory": u.get(f"/api/v1/inventories/{inv['id']}/").json(),
        "inventory_item": u.get(f"/api/v1/inventories/{inv['id']}/items/").json()["results"][0],
        "write_off": u.get(f"/api/v1/write-offs/{wo.pk}/").json(),
    }


COST_FIELDS = {
    "batch": {"cost_price"},
    "movement": {"cost_price"},
    "inventory": {"shortage_amount", "surplus_amount"},
    "inventory_item": {"cost_price", "difference_amount"},
    "write_off": {"total_amount"},
}


def test_cost_fields_hidden_without_view_cost(shop, admin, storekeeper):
    data = _cost_payloads(shop, admin, storekeeper)
    for key, fields in COST_FIELDS.items():
        assert not fields & data[key].keys(), (key, data[key])
    item = data["write_off"]["items"][0]
    assert "cost_price" not in item and "total" not in item and item["quantity"]
    assert data["batch"]["remaining_quantity"] is not None  # qolgan ma'lumot joyida


def test_cost_fields_visible_with_view_cost(shop, admin):
    data = _cost_payloads(shop, admin, admin)
    for key, fields in COST_FIELDS.items():
        assert fields <= data[key].keys(), (key, data[key])
    assert {"cost_price", "total"} <= data["write_off"]["items"][0].keys()


def test_storekeeper_without_cost_can_still_write_off(shop, admin, storekeeper):
    batch = shop["cola"].batches.first()
    c = client_for(storekeeper)
    r = c.post("/api/v1/write-offs/", {
        "reason": "damaged", "items": [{"product": shop["cola"].pk, "batch": batch.pk, "quantity": "1"}],
    }, format="json")
    assert r.status_code == 201, r.content
    assert "total_amount" not in r.json() and "cost_price" not in r.json()["items"][0]
    r = c.post(f"/api/v1/write-offs/{r.json()['id']}/approve/")
    assert r.status_code == 200 and r.json()["status"] == "approved"


# ---------------- 4. Smena to'lovi va bekor qilish huquqi ----------------


def test_supplier_payment_into_other_cashiers_shift_rejected(shop, admin, cash):
    supplier = Supplier.objects.create(name="Smena")
    r = client_for(admin).post(f"/api/v1/suppliers/{supplier.pk}/pay/", {
        "payment_method": cash.pk, "amount": "1000", "shift": shop["shift"].pk,
    }, format="json")
    assert r.status_code == 400, r.content
    assert not SupplierPayment.objects.filter(supplier=supplier).exists()
    supplier.refresh_from_db()
    assert supplier.debt_balance == 0


def test_supplier_payment_allowed_for_active_cashier_and_without_shift(shop, admin, cashier, cash):
    supplier = Supplier.objects.create(name="Smena2")
    p = pay_supplier(supplier, payment_method=cash, amount=1000, user=cashier, shift=shop["shift"])
    assert p.shift_id == shop["shift"].pk
    r = client_for(admin).post(f"/api/v1/suppliers/{supplier.pk}/pay/", {"payment_method": cash.pk, "amount": "500"}, format="json")
    assert r.status_code == 201, r.content
    supplier.refresh_from_db()
    assert supplier.debt_balance == D("-1500")


def test_supplier_payment_into_closed_shift_rejected(shop, cashier, cash):
    shift = close_shift(shop["shift"], cashier, expected_by_method(shop["shift"]))
    with pytest.raises(BusinessError):
        pay_supplier(Supplier.objects.create(name="Yopiq"), payment_method=cash, amount=1000, user=cashier, shift=shift)


def test_supplier_payment_cancel_requires_supplier_manage(shop, admin, cash):
    supplier = Supplier.objects.create(name="Bekor")
    payment = pay_supplier(supplier, payment_method=cash, amount=1000, user=admin)
    payer = user_with("tolovchi", ["supplier.payment"])
    c = client_for(payer)
    assert c.get("/api/v1/supplier-payments/").status_code == 200
    assert c.post(f"/api/v1/supplier-payments/{payment.pk}/cancel/").status_code == 403
    payment.refresh_from_db()
    assert payment.status == SupplierPayment.Status.ACTIVE
    r = client_for(admin).post(f"/api/v1/supplier-payments/{payment.pk}/cancel/")
    assert r.status_code == 200 and r.json()["status"] == "cancelled"


# ---------------- 5. To'lov faqat qabul qilingan kirimga ----------------


def test_pay_supplier_requires_received_purchase_of_same_supplier(shop, admin, cash):
    supplier = Supplier.objects.create(name="Kirim")
    draft = draft_purchase(admin, shop["cola"], supplier=supplier)
    with pytest.raises(BusinessError):
        pay_supplier(supplier, payment_method=cash, amount=1000, user=admin, purchase=draft)
    cancelled = cancel_purchase(draft_purchase(admin, shop["cola"], supplier=supplier), admin)
    with pytest.raises(BusinessError):
        pay_supplier(supplier, payment_method=cash, amount=1000, user=admin, purchase=cancelled)
    received = receive_purchase(draft_purchase(admin, shop["cola"], supplier=supplier), admin)
    other = Supplier.objects.create(name="Boshqa")
    with pytest.raises(BusinessError):
        pay_supplier(other, payment_method=cash, amount=1000, user=admin, purchase=received)
    assert not SupplierPayment.objects.exists()

    p = pay_supplier(supplier, payment_method=cash, amount=1000, user=admin, purchase=received)
    assert p.purchase_id == received.pk
    r = client_for(admin).post(f"/api/v1/suppliers/{supplier.pk}/pay/", {
        "payment_method": cash.pk, "amount": "100", "purchase": draft.pk,
    }, format="json")
    assert r.status_code == 400


# ---------------- 6. Ta'minotchi balansini tuzatish ----------------


def test_supplier_adjust_balance(shop, admin):
    supplier = Supplier.objects.create(name="Tuzatish")
    c = client_for(admin)
    assert c.post("/api/v1/suppliers/999999/adjust/", {"amount": "100", "note": "x"}, format="json").status_code == 404
    assert c.post(f"/api/v1/suppliers/{supplier.pk}/adjust/", {"amount": "0", "note": "x"}, format="json").status_code == 400
    assert not supplier.transactions.exists()

    r = c.post(f"/api/v1/suppliers/{supplier.pk}/adjust/", {"amount": "2500", "note": "akt-sverka"}, format="json")
    assert r.status_code == 201, r.content
    assert r.json()["type"] == "adjustment"
    r = c.post(f"/api/v1/suppliers/{supplier.pk}/adjust/", {"amount": "100", "note": "boshlang'ich", "opening": True}, format="json")
    assert r.json()["type"] == "opening_balance"
    supplier.refresh_from_db()
    assert supplier.debt_balance == D("2600")
    log = AuditLog.objects.filter(action="adjust_balance", entity_type="Supplier", entity_id=supplier.pk).order_by("id").first()
    assert log.new_values == {"amount": "2500.00", "note": "akt-sverka"}
