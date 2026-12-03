"""Boshlang'ich ma'lumotlar: ruxsatlar, rollar, birliklar, narx turlari, to'lov usullari, kassa, admin.

    python manage.py seed                  # faqat ma'lumotnomalar
    python manage.py seed --admin-password=... # + admin foydalanuvchi
    python manage.py seed --demo           # + demo tovarlar (sinash uchun)
"""

import os
from datetime import timedelta
from decimal import Decimal

from django.core.management.base import BaseCommand
from django.db import transaction
from django.utils import timezone


class Command(BaseCommand):
    help = "Boshlang'ich ma'lumotlarni yaratadi (qayta ishga tushirish xavfsiz)."

    def add_arguments(self, parser):
        parser.add_argument("--admin-username", default=os.environ.get("SEED_ADMIN_USERNAME", "admin"))
        parser.add_argument("--admin-password", default=os.environ.get("SEED_ADMIN_PASSWORD"))
        parser.add_argument("--admin-pin", default=os.environ.get("SEED_ADMIN_PIN"))
        parser.add_argument("--cashier-username", default=os.environ.get("SEED_CASHIER_USERNAME", "kassir"))
        parser.add_argument("--cashier-password", default=os.environ.get("SEED_CASHIER_PASSWORD"))
        parser.add_argument("--demo", action="store_true")

    @transaction.atomic
    def handle(self, *args, **opts):
        from apps.cashbox.models import CashRegister, ExpenseCategory, PaymentMethod
        from apps.catalog.models import PriceType, ScaleBarcodeFormat, Unit
        from apps.core.models import DEFAULT_PREFIXES, DocumentSequence, Store
        from apps.users.models import Permission, Role, User
        from apps.users.permissions_catalog import DEFAULT_ROLES, PERMISSIONS

        for code, name, group in PERMISSIONS:
            Permission.objects.update_or_create(code=code, defaults={"name": name, "group": group})
        for name, cfg in DEFAULT_ROLES.items():
            role, created = Role.objects.get_or_create(
                name=name, defaults={"max_discount_percent": cfg["max_discount_percent"], "is_system": True}
            )
            if created or name == "Admin":
                role.permissions.set(Permission.objects.filter(code__in=cfg["codes"]))

        Store.load()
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

        if opts["admin_password"]:
            user, created = User.objects.get_or_create(
                username=opts["admin_username"],
                defaults={"full_name": "Administrator", "is_superuser": True, "is_staff": True, "role": Role.objects.get(name="Admin")},
            )
            if created:
                user.set_password(opts["admin_password"])
                user.save()
                self.stdout.write(self.style.SUCCESS(f"Admin yaratildi: {user.username}"))
            if opts["admin_pin"] and not user.pin_hash:
                user.set_pin(opts["admin_pin"])
                user.save(update_fields=["pin_hash"])
                self.stdout.write(self.style.SUCCESS("Admin PIN o'rnatildi (chegirmani tasdiqlash uchun)."))

        if opts["cashier_password"]:
            user, created = User.objects.get_or_create(
                username=opts["cashier_username"],
                defaults={"full_name": "Kassir", "role": Role.objects.get(name="Kassir")},
            )
            if created:
                user.set_password(opts["cashier_password"])
                user.save()
                self.stdout.write(self.style.SUCCESS(f"Kassir yaratildi: {user.username}"))

        if opts["demo"]:
            self._demo()
        self.stdout.write(self.style.SUCCESS("Seed tayyor."))

    def _demo(self):
        from apps.catalog.models import Category, PriceType, Product, ProductBarcode, ProductPackage, ProductPrice, Unit
        from apps.customers.models import Customer
        from apps.suppliers.models import Supplier

        if Product.objects.exists():
            return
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
        self.stdout.write(self.style.SUCCESS("Demo ma'lumotlar qo'shildi."))
