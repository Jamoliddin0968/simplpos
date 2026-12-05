"""Boshlang'ich ma'lumotlar: ruxsatlar, rollar, birliklar, narx turlari, to'lov usullari, kassa, admin.

    python manage.py seed                  # faqat ma'lumotnomalar
    python manage.py seed --admin-password=... # + admin foydalanuvchi
    python manage.py seed --demo           # + demo tovarlar (sinash uchun)
"""

import os

from django.core.management.base import BaseCommand
from django.db import transaction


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
        from apps.core.bootstrap import bootstrap_reference_data, create_user, load_demo_data

        bootstrap_reference_data()

        if opts["admin_password"]:
            user, created = create_user(
                opts["admin_username"], opts["admin_password"], role_name="Admin", full_name="Administrator",
                superuser=True, staff=True,
            )
            if created:
                self.stdout.write(self.style.SUCCESS(f"Admin yaratildi: {user.username}"))
            if opts["admin_pin"] and not user.pin_hash:
                user.set_pin(opts["admin_pin"])
                user.save(update_fields=["pin_hash"])
                self.stdout.write(self.style.SUCCESS("Admin PIN o'rnatildi (chegirmani tasdiqlash uchun)."))

        if opts["cashier_password"]:
            user, created = create_user(opts["cashier_username"], opts["cashier_password"], role_name="Kassir", full_name="Kassir")
            if created:
                self.stdout.write(self.style.SUCCESS(f"Kassir yaratildi: {user.username}"))

        if opts["demo"] and load_demo_data():
            self.stdout.write(self.style.SUCCESS("Demo ma'lumotlar qo'shildi."))
        self.stdout.write(self.style.SUCCESS("Seed tayyor."))
