"""Barcha sxemalarni yangilash: avval public, keyin har bir do'kon. Har yangilanishda `migrate` o'rniga shuni ishlating."""

from django.core.management.base import BaseCommand

from apps.shops.services import migrate_all


class Command(BaseCommand):
    help = "public va barcha do'kon sxemalarida migratsiyalarni bajaradi."

    def handle(self, *args, **options):
        migrate_all(verbosity=options["verbosity"], stdout=self.stdout)
        self.stdout.write(self.style.SUCCESS("Barcha sxemalar yangilandi."))
