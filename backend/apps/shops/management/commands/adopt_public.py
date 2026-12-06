"""Bitta do'konli eski bazani ko'p do'konli tuzilishga o'tkazish (ma'lumot yo'qolmaydi).

Hozirgi `public` sxema (barcha jadval va ma'lumotlar bilan) `shop_<kod>` deb qayta nomlanadi, bo'sh `public`
yaratiladi va migratsiya qilinadi, do'kon va uning foydalanuvchilari loginlari katalogga yoziladi.

    python manage.py adopt_public --code demo --owner-username admin

Bir marta bajariladi. Oldin zaxira nusxa oling!
"""

from django.core.management import call_command
from django.core.management.base import BaseCommand, CommandError
from django.db import connection, transaction

from apps.shops.models import CODE_PATTERN, Shop, ShopAccount
from apps.shops.schema import PUBLIC, activate, is_enabled, schema_for, use_schema


class Command(BaseCommand):
    help = "Eski (bitta do'konli) public ma'lumotlarini alohida do'kon sxemasiga o'tkazadi."

    def add_arguments(self, parser):
        parser.add_argument("--code", required=True, help="Do'kon kodi, masalan: demo")
        parser.add_argument("--owner-username", required=True, help="Do'kon egasi (mavjud foydalanuvchi logini)")
        parser.add_argument("--name", default="", help="Do'kon nomi (berilmasa — sozlamalardagi nom)")

    def handle(self, *args, **o):
        import re

        if not is_enabled():
            raise CommandError("PostgreSQL va MULTI_SHOP=True kerak.")
        code = o["code"].strip().lower()
        if not re.match(CODE_PATTERN, code):
            raise CommandError("Kod: kichik lotin harflari, raqam va _ (harf bilan boshlanadi).")
        schema = schema_for(code)
        with connection.cursor() as c:
            c.execute("SELECT 1 FROM information_schema.schemata WHERE schema_name = %s", [schema])
            if c.fetchone():
                raise CommandError(f"'{schema}' sxemasi allaqachon bor.")
            c.execute("SELECT 1 FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'catalog_product'")
            if not c.fetchone():
                raise CommandError("public sxemada do'kon ma'lumotlari topilmadi.")

        with transaction.atomic():
            with connection.cursor() as c:
                c.execute(f"ALTER SCHEMA public RENAME TO {connection.ops.quote_name(schema)}")
                c.execute("CREATE SCHEMA public")
            activate(PUBLIC)
            call_command("migrate", interactive=False, verbosity=0)
            with use_schema(schema):
                call_command("migrate", interactive=False, verbosity=0)
                from apps.core.models import Store
                from apps.users.models import User

                store_name = o["name"] or Store.load().name
                users = list(User.objects.values_list("id", "username"))
                if not any(u == o["owner_username"] for _, u in users):
                    raise CommandError(f"'{o['owner_username']}' foydalanuvchisi topilmadi.")
                # Django admin endi faqat platforma uchun: do'kon foydalanuvchilariga staff kerak emas
                User.objects.filter(is_staff=True).update(is_staff=False)
            shop = Shop.objects.create(code=code, name=store_name, schema_name=schema, owner_username=o["owner_username"])
            for uid, username in users:
                ShopAccount.objects.create(shop=shop, user_id=uid, username=username)
        self.stdout.write(self.style.SUCCESS(
            f"Tayyor: {shop.name} ({code}), {len(users)} ta login. Platforma admini uchun: manage.py createsuperuser"
        ))
