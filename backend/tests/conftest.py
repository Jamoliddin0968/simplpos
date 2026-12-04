from datetime import date, timedelta
from decimal import Decimal

import pytest
from django.core.management import call_command

from apps.cashbox.models import CashRegister, PaymentMethod
from apps.cashbox.services import open_shift
from apps.catalog.models import PriceType, Product, ProductBarcode, ProductPackage, ProductPrice, Unit
from apps.customers.models import Customer
from apps.suppliers.models import Purchase, PurchaseItem, Supplier
from apps.suppliers.services import receive_purchase
from apps.users.models import Role, User


@pytest.fixture(autouse=True)
def fast_hasher(settings):
    settings.PASSWORD_HASHERS = ["django.contrib.auth.hashers.MD5PasswordHasher"]


@pytest.fixture
def seeded(db):
    # .env dagi demo admin/kassir test foydalanuvchilariga xalaqit bermasin
    call_command("seed", verbosity=0, admin_password=None, cashier_password=None, admin_pin=None)


@pytest.fixture
def admin(seeded):
    return User.objects.create_superuser("boss", password="x123456", full_name="Boss")


@pytest.fixture
def cashier(seeded):
    return User.objects.create_user("kassir", password="x123456", role=Role.objects.get(name="Kassir"))


@pytest.fixture
def manager(seeded):
    u = User.objects.create_user("menejer", password="x123456", role=Role.objects.get(name="Menejer"))
    u.set_pin("1234")
    u.save()
    return u


@pytest.fixture
def cash(seeded):
    return PaymentMethod.objects.get(name="Naqd")


@pytest.fixture
def card(seeded):
    return PaymentMethod.objects.get(name="Uzcard")


@pytest.fixture
def register(seeded):
    return CashRegister.objects.get(name="1-kassa")


def make_product(name, price, *, unit="dona", track_expiry=False, barcode=None, pack=None, **kw):
    p = Product.objects.create(name=name, unit=Unit.objects.get(short_name=unit), track_expiry=track_expiry, **kw)
    base = ProductPackage.objects.create(product=p, name=unit, ratio=1, is_base=True)
    ProductPrice.objects.create(package=base, price_type=PriceType.default(), price=Decimal(price))
    if barcode:
        ProductBarcode.objects.create(package=base, barcode=barcode)
    if pack:
        name_, ratio, pprice = pack
        pk = ProductPackage.objects.create(product=p, name=name_, ratio=ratio)
        ProductPrice.objects.create(package=pk, price_type=PriceType.default(), price=Decimal(pprice))
    return p


def stock_in(user, product, lines):
    """lines: [(miqdor, tannarx, muddat|None)] asosiy qadoqda."""
    supplier, _ = Supplier.objects.get_or_create(name="Test supplier")
    pur = Purchase.objects.create(number=f"T-{Purchase.objects.count() + 1}", supplier=supplier, created_by=user)
    for q, cost, exp in lines:
        PurchaseItem.objects.create(
            purchase=pur, product=product, package=product.base_package, quantity=Decimal(q),
            base_quantity=Decimal(q), cost_price=Decimal(cost), total=0, expiry_date=exp,
        )
    return receive_purchase(pur, user)


@pytest.fixture
def shop(admin, cashier, register):
    milk = make_product("Sut", 10000, track_expiry=True, barcode="111")
    cola = make_product("Cola", 12000, barcode="222", pack=("yashik", 6, 66000))
    today = date.today()
    stock_in(admin, milk, [(5, 7000, today + timedelta(days=30)), (5, 8000, today + timedelta(days=5))])
    stock_in(admin, cola, [(24, 9000, None)])
    shift = open_shift(register, cashier, Decimal("100000"))
    milk.refresh_from_db()
    cola.refresh_from_db()
    customer = Customer.objects.create(full_name="Vali", phone="+998900000001", debt_limit=Decimal("50000"), default_debt_days=10)
    return {"milk": milk, "cola": cola, "shift": shift, "customer": customer}
