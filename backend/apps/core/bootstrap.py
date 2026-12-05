"""Do'kon uchun boshlang'ich ma'lumotlar (har yangi do'kon sxemasida va `seed` buyrug'ida ishlatiladi)."""

from decimal import Decimal

from django.db import transaction


@transaction.atomic
def bootstrap_reference_data(store_name: str | None = None) -> None:
    """Ruxsatlar, rollar, birliklar, narx turlari, to'lov usullari, kassa... Qayta chaqirish xavfsiz."""
    from apps.cashbox.models import CashRegister, ExpenseCategory, PaymentMethod
    from apps.catalog.models import PriceType, ScaleBarcodeFormat, Unit
    from apps.core.models import DEFAULT_PREFIXES, DocumentSequence, Store
    from apps.users.models import Permission, Role
    from apps.users.permissions_catalog import DEFAULT_ROLES, PERMISSIONS

    for code, name, group in PERMISSIONS:
        Permission.objects.update_or_create(code=code, defaults={"name": name, "group": group})
    for name, cfg in DEFAULT_ROLES.items():
        role, created = Role.objects.get_or_create(
            name=name, defaults={"max_discount_percent": cfg["max_discount_percent"], "is_system": True}
        )
        if created or name == "Admin":
            role.permissions.set(Permission.objects.filter(code__in=cfg["codes"]))

    store = Store.load()
    if store_name and store.name != store_name:
        store.name = store_name
        store.save()
    for doc_type, prefix in DEFAULT_PREFIXES.items():
        DocumentSequence.objects.get_or_create(doc_type=doc_type, defaults={"prefix": prefix})

    for name, short, frac in [("dona", "dona", False), ("kilogramm", "kg", True), ("litr", "l", True), ("metr", "m", True)]:
        Unit.objects.get_or_create(name=name, defaults={"short_name": short, "allow_fraction": frac})
    if not PriceType.objects.exists():
        PriceType.objects.create(name="Chakana", is_default=True)
        PriceType.objects.create(name="Optom")
    ScaleBarcodeFormat.objects.get_or_create(prefix="21", defaults={"plu_length": 5, "value_length": 5, "divisor": 1000})

    for name, ptype, ref in [("Naqd", "cash", False), ("Uzcard", "card", False), ("Humo", "card", False),
                             ("Click", "online", True), ("Payme", "online", True)]:
        PaymentMethod.objects.get_or_create(name=name, defaults={"type": ptype, "requires_reference": ref})
    CashRegister.objects.get_or_create(name="1-kassa")
    for name in ["Ijara", "Oylik", "Kommunal", "Transport", "Xo'jalik", "Boshqa"]:
        ExpenseCategory.objects.get_or_create(name=name)


def create_user(username: str, password: str, *, role_name: str, full_name: str = "", superuser: bool = False,
                staff: bool = False, pin: str | None = None):
    """Foydalanuvchi yaratadi (bor bo'lsa — o'zgartirmaydi). Qaytaradi: (user, created)."""
    from apps.users.models import Role, User

    user, created = User.objects.get_or_create(
        username=username,
        defaults={"full_name": full_name, "is_superuser": superuser, "is_staff": staff, "role": Role.objects.get(name=role_name)},
    )
    if created:
        user.set_password(password)
        if pin:
            user.set_pin(pin)
        user.save()
    return user, created


@transaction.atomic
def load_demo_data() -> bool:
    """Sinash uchun demo tovarlar, ta'minotchilar, mijozlar. Tovar bor bo'lsa hech narsa qilmaydi."""
    from apps.catalog.models import Category, PriceType, Product, ProductBarcode, ProductPackage, ProductPrice, Unit
    from apps.customers.models import Customer
    from apps.suppliers.models import Supplier

    if Product.objects.exists():
        return False
    dona, kg = Unit.objects.get(short_name="dona"), Unit.objects.get(short_name="kg")
    retail, opt = PriceType.objects.get(name="Chakana"), PriceType.objects.get(name="Optom")
    drinks = Category.objects.create(name="Ichimliklar")
    dairy = Category.objects.create(name="Sut mahsulotlari")
    cig = Category.objects.create(name="Sigaretlar")
    fruit = Category.objects.create(name="Meva-sabzavot")

    def product(name, cat, unit, price, barcode, pack=None, **kw):
        p = Product.objects.create(name=name, category=cat, unit=unit, **kw)
        base = ProductPackage.objects.create(product=p, name=unit.short_name, ratio=1, is_base=True)
        if barcode:
            ProductBarcode.objects.create(package=base, barcode=barcode)
        ProductPrice.objects.create(package=base, price_type=retail, price=Decimal(price))
        ProductPrice.objects.create(package=base, price_type=opt, price=(Decimal(price) * Decimal("0.92")).quantize(Decimal("1")))
        if pack:
            pname, ratio, pprice, pcode = pack
            pk = ProductPackage.objects.create(product=p, name=pname, ratio=ratio)
            ProductBarcode.objects.create(package=pk, barcode=pcode)
            ProductPrice.objects.create(package=pk, price_type=retail, price=Decimal(pprice))
        return p

    product("Coca-Cola 1.5L", drinks, dona, 12000, "4780000000011", ("yashik", 6, 69000, "4780000000028"), min_stock=12)
    product("Suv Nestle 0.5L", drinks, dona, 3000, "4780000000035", ("yashik", 12, 33000, "4780000000042"), min_stock=24)
    product("Sut 1L", dairy, dona, 11000, "4780000000059", track_expiry=True, min_stock=10)
    product("Qatiq 0.5L", dairy, dona, 7000, "4780000000066", track_expiry=True)
    product("Marlboro Gold", cig, dona, 28000, "4780000000073", ("blok", 10, 270000, "4780000000080"), requires_marking=True)
    product("Olma", fruit, kg, 15000, None, is_weighted=True, plu_code="1")
    product("Banan", fruit, kg, 22000, None, is_weighted=True, plu_code="2")
    Supplier.objects.create(name="Coca-Cola Ichimligi Uzbekistan", phone="+998712000000")
    Supplier.objects.create(name="Nestle Uzbekistan", phone="+998712000001")
    Customer.objects.create(full_name="Aliyev Vali", phone="+998901112233", debt_limit=Decimal("1000000"), default_debt_days=14)
    Customer.objects.create(full_name="Optom do'kon", phone="+998901234567", price_type=opt, default_debt_days=7)
    return True
