"""Yangi do'kon ochish.

    python manage.py create_shop --code baraka --name "Baraka market" \
        --owner-username baraka --owner-password "..." [--owner-name "Ali Valiyev"] [--phone ...] [--demo]
"""

from django.core.management.base import BaseCommand, CommandError

from apps.core.exceptions import BusinessError
from apps.shops.models import Shop
from apps.shops.services import provision_shop


class Command(BaseCommand):
    help = "Yangi do'kon: alohida sxema, ma'lumotnomalar va egasi (Admin)."

    def add_arguments(self, parser):
        parser.add_argument("--code", required=True)
        parser.add_argument("--name", required=True)
        parser.add_argument("--owner-username", required=True)
        parser.add_argument("--owner-password", required=True)
        parser.add_argument("--owner-name", default="")
        parser.add_argument("--phone", default="")
        parser.add_argument("--demo", action="store_true", help="Demo tovarlar bilan")

    def handle(self, *args, **o):
        shop = Shop(
            code=o["code"].strip().lower(), name=o["name"], owner_username=o["owner_username"],
            owner_name=o["owner_name"], owner_phone=o["phone"],
        )
        try:
            provision_shop(shop, owner_password=o["owner_password"], demo=o["demo"])
        except BusinessError as e:
            raise CommandError(str(e.detail)) from e
        except Exception as e:  # noqa: BLE001 — validatsiya xatolari
            raise CommandError(str(e)) from e
        self.stdout.write(self.style.SUCCESS(f"Do'kon ochildi: {shop.name} ({shop.code}), login: {shop.owner_username}"))
