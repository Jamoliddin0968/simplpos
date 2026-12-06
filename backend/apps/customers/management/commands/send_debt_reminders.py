"""Nasiya eslatmalarini navbatga qo'yish va yuborish (Telegram / SMS).

    python manage.py send_debt_reminders                 # barcha faol do'konlar (yoki bitta do'konli rejim)
    python manage.py send_debt_reminders --shop baraka   # faqat bitta do'kon
    python manage.py send_debt_reminders --queue-only    # faqat navbatga qo'yish, yubormaslik

Qayta ishga tushirish xavfsiz: bir kunda bitta chek/tur/kanal uchun xabar takrorlanmaydi.
docker-compose.yml dagi `reminders` servisi buni har soatda ishga tushiradi.
"""

from django.core.management.base import BaseCommand, CommandError

from apps.customers import notifications
from apps.shops.models import Shop
from apps.shops.schema import PUBLIC, is_enabled, use_schema


class Command(BaseCommand):
    help = "Muddati yaqin/o'tgan nasiya va to'lov xabarlarini navbatga qo'yadi hamda yuboradi."

    def add_arguments(self, parser):
        parser.add_argument("--shop", help="Faqat shu do'kon kodi (ko'p do'konli rejimda)")
        parser.add_argument("--limit", type=int, default=200, help="Bir do'kondan bir martada yuboriladigan xabarlar soni")
        parser.add_argument("--queue-only", action="store_true", help="Faqat navbatga qo'yish")

    def handle(self, *args, **o):
        if not (notifications.telegram_configured() or notifications.sms_configured()):
            self.stdout.write("Telegram ham, SMS (Eskiz) ham sozlanmagan — yangi eslatmalar navbatga qo'yilmaydi.")

        if not is_enabled():
            if o["shop"]:
                raise CommandError("--shop faqat ko'p do'konli rejimda (MULTI_SHOP=True) ishlaydi.")
            self._run("-", o)
            return

        with use_schema(PUBLIC):
            shops = Shop.objects.filter(is_active=True).order_by("id")
            if o["shop"]:
                shops = shops.filter(code=o["shop"].strip().lower())
            shops = list(shops)
        if o["shop"] and not shops:
            raise CommandError(f"Faol do'kon topilmadi: {o['shop']}")

        failed = []
        for shop in shops:
            try:
                with use_schema(shop.schema_name):
                    self._run(shop.code, o)
            except Exception as exc:  # noqa: BLE001 — bitta do'kon xatosi qolganlarini to'xtatmasin
                failed.append(shop.code)
                self.stderr.write(f"{shop.code}: xato — {exc.__class__.__name__}: {exc}")
        if failed:
            raise CommandError(f"Xato bilan tugagan do'konlar: {', '.join(failed)}")

    def _run(self, label, o):
        queued = notifications.queue_debt_reminders()
        line = (
            f"{label}: navbatga — eslatma {queued[notifications.Type.DEBT_REMINDER]}, "
            f"muddati o'tgan {queued[notifications.Type.DEBT_OVERDUE]}"
        )
        if not o["queue_only"]:
            sent = notifications.send_pending(limit=o["limit"])
            line += f"; yuborildi {sent['sent']}, xato {sent['failed']}"
        self.stdout.write(line)
