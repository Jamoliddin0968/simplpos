"""Mijozlarga nasiya eslatmalari: navbatga qo'yish (NotificationLog) va Telegram / SMS (Eskiz.uz) orqali yuborish.

* `queue_debt_reminders` — muddatiga N kun qolgan va muddati o'tgan ochiq nasiya cheklari uchun eslatma yozadi.
* `queue_payment_received` — qarz to'lovi qabul qilinganda (tranzaksiya commit bo'lgach) xabar yozadi.
* `send_pending` — kutilayotgan xabarlarni yuboradi va SENT / FAILED deb belgilaydi.

Kanal tanlovi: mijozda Telegram bo'lsa va bot sozlangan bo'lsa — Telegram (bepul), aks holda SMS.
Sozlanmagan kanal uchun xabar navbatga qo'yilmaydi. Tokenlar log va `error_message` ga yozilmaydi.
Yuborish buyrug'i: `manage.py send_debt_reminders` (har do'kon sxemasi uchun).
"""

import json
import logging
import re
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, time, timedelta
from decimal import Decimal

from django.conf import settings
from django.core.cache import cache
from django.db import transaction
from django.db.models import F, Q
from django.utils import timezone

from .models import Customer, CustomerPayment, NotificationLog

logger = logging.getLogger(__name__)

TELEGRAM_API = "https://api.telegram.org"
ESKIZ_API = "https://notify.eskiz.uz/api"
ESKIZ_TOKEN_CACHE_KEY = "notifications:eskiz_token"
ESKIZ_TOKEN_TTL = 25 * 24 * 3600  # Eskiz tokeni ~30 kun amal qiladi
HTTP_TIMEOUT = 15

Channel = NotificationLog.Channel
Type = NotificationLog.Type
Status = NotificationLog.Status


class NotificationError(Exception):
    """Yuborishdagi xato; matnida token bo'lmaydi."""


# ---------------- Kanallar ----------------


def telegram_configured() -> bool:
    return bool(getattr(settings, "TELEGRAM_BOT_TOKEN", ""))


def sms_configured() -> bool:
    return bool(getattr(settings, "ESKIZ_EMAIL", "") and getattr(settings, "ESKIZ_PASSWORD", ""))


def sms_phone(phone: str) -> str | None:
    """Eskiz formati: 998XXXXXXXXX. Noto'g'ri raqam uchun None."""
    digits = re.sub(r"\D", "", phone or "")
    if len(digits) == 9:
        digits = "998" + digits
    return digits if len(digits) == 12 and digits.startswith("998") else None


def channel_for(customer: Customer) -> str | None:
    """Mijoz uchun ishlatiladigan kanal (Telegram ustun), yo'q bo'lsa None."""
    if customer.telegram_chat_id and telegram_configured():
        return Channel.TELEGRAM
    if customer.sms_enabled and sms_phone(customer.phone) and sms_configured():
        return Channel.SMS
    return None


# ---------------- Matnlar ----------------


def fmt_money(value) -> str:
    value = Decimal(value or 0).quantize(Decimal("0.01"))
    whole = f"{int(value):,}".replace(",", " ")
    fraction = abs(value) % 1
    return f"{whole},{int(fraction * 100):02d}" if fraction else whole


def fmt_date(value) -> str:
    return value.strftime("%d.%m.%Y")


def _shop_name() -> str:
    from apps.core.models import Store

    return Store.load().name


def reminder_text(shop: str, sale, remaining) -> str:
    return (
        f"{shop}: hurmatli {sale.customer.full_name}, {sale.number} chek bo'yicha {fmt_money(remaining)} so'm "
        f"qarzingizni {fmt_date(sale.debt_due_date)} gacha to'lashingizni eslatamiz."
    )


def overdue_text(shop: str, sale, remaining) -> str:
    return (
        f"{shop}: hurmatli {sale.customer.full_name}, {sale.number} chek bo'yicha {fmt_money(remaining)} so'm "
        f"qarzingiz muddati {fmt_date(sale.debt_due_date)} da o'tdi. Iltimos, to'lovni amalga oshiring."
    )


def payment_text(shop: str, payment: CustomerPayment, balance) -> str:
    text = f"{shop}: {fmt_money(payment.amount)} so'm to'lovingiz qabul qilindi. Rahmat!"
    if balance > 0:
        text += f" Qolgan qarz: {fmt_money(balance)} so'm."
    return text


# ---------------- Navbatga qo'yish ----------------


def _day_start(day):
    return timezone.make_aware(datetime.combine(day, time.min))


def queue_debt_reminders(today=None) -> dict:
    """Ochiq nasiya cheklari uchun eslatmalarni yozadi. Qayta ishga tushirilsa takrorlamaydi.

    * DEBT_REMINDER — muddatgacha aynan `Store.debt_reminder_days_before` kun qolganda;
    * DEBT_OVERDUE — muddat o'tgan va oxirgi `Store.overdue_reminder_interval_days` kun ichida shu chek bo'yicha
      (xatosiz) eslatma bo'lmaganda.
    Bir kunda bitta chek/tur/kanal uchun bittadan ortiq yozuv bo'lmaydi.
    """
    from apps.core.models import Store
    from apps.sales.models import SALE_ACTIVE_STATUSES, Sale

    counts = {Type.DEBT_REMINDER: 0, Type.DEBT_OVERDUE: 0, "skipped_no_channel": 0}
    if not (telegram_configured() or sms_configured()):
        return counts

    today = today or timezone.localdate()
    store = Store.load()
    remind_date = today + timedelta(days=store.debt_reminder_days_before)
    interval = max(1, store.overdue_reminder_interval_days)

    sales = list(
        Sale.objects.select_related("customer")
        .filter(
            status__in=SALE_ACTIVE_STATUSES,
            debt_amount__gt=F("debt_paid_amount"),
            debt_due_date__isnull=False,
            customer__is_active=True,
        )
        .filter(Q(debt_due_date=remind_date) | Q(debt_due_date__lt=today))
        .order_by("debt_due_date", "id")
    )
    if not sales:
        return counts

    sale_ids = [s.id for s in sales]
    queued_today = set(
        NotificationLog.objects.filter(
            sale_id__in=sale_ids, type__in=[Type.DEBT_REMINDER, Type.DEBT_OVERDUE], created_at__gte=_day_start(today)
        ).values_list("sale_id", "type", "channel")
    )
    # Xato bilan tugaganlari intervalni band qilmaydi: ertasi kuni yana urinib ko'riladi
    recent_overdue = set(
        NotificationLog.objects.filter(
            sale_id__in=sale_ids,
            type=Type.DEBT_OVERDUE,
            created_at__gte=_day_start(today - timedelta(days=interval - 1)),
        )
        .exclude(status=Status.FAILED)
        .values_list("sale_id", flat=True)
    )

    shop = store.name
    logs = []
    for sale in sales:
        channel = channel_for(sale.customer)
        if channel is None:
            counts["skipped_no_channel"] += 1
            continue
        remaining = sale.debt_amount - sale.debt_paid_amount
        if sale.debt_due_date < today:
            ntype, message = Type.DEBT_OVERDUE, overdue_text(shop, sale, remaining)
            if sale.id in recent_overdue:
                continue
        else:
            ntype, message = Type.DEBT_REMINDER, reminder_text(shop, sale, remaining)
        if (sale.id, ntype, channel) in queued_today:
            continue
        queued_today.add((sale.id, ntype, channel))
        logs.append(NotificationLog(customer=sale.customer, sale=sale, channel=channel, type=ntype, message=message))
        counts[ntype] += 1
    NotificationLog.objects.bulk_create(logs)
    return counts


def queue_payment_received(payment: CustomerPayment) -> NotificationLog | None:
    """Qarz to'lovi haqida xabar. `transaction.on_commit` dan chaqiriladi (to'lov saqlangach)."""
    payment = CustomerPayment.objects.select_related("customer").get(pk=payment.pk)
    if payment.status != CustomerPayment.Status.ACTIVE:
        return None
    customer = payment.customer
    channel = channel_for(customer)
    if channel is None:
        return None
    return NotificationLog.objects.create(
        customer=customer,
        channel=channel,
        type=Type.PAYMENT_RECEIVED,
        message=payment_text(_shop_name(), payment, customer.debt_balance),
    )


def queue_payment_received_safely(payment: CustomerPayment) -> None:
    """API uchun: xabar yozishdagi xato to'lov javobini buzmasin."""
    try:
        queue_payment_received(payment)
    except Exception:  # noqa: BLE001
        logger.exception("To'lov xabarini navbatga qo'yib bo'lmadi (payment_id=%s)", payment.pk)


# ---------------- HTTP ----------------


def _scrub(text: str) -> str:
    for secret in (getattr(settings, "TELEGRAM_BOT_TOKEN", ""), cache.get(ESKIZ_TOKEN_CACHE_KEY) or "",
                   getattr(settings, "ESKIZ_PASSWORD", "")):
        if secret:
            text = text.replace(secret, "***")
    return text[:500]


def _http_post(url: str, *, data: dict | None = None, json_body: dict | None = None, headers: dict | None = None) -> dict:
    """POST so'rov; javob JSON. Xato bo'lsa NotificationError (holat kodi bilan)."""
    headers = dict(headers or {})
    if json_body is not None:
        body = json.dumps(json_body).encode()
        headers["Content-Type"] = "application/json"
    else:
        body = urllib.parse.urlencode(data or {}).encode()
        headers["Content-Type"] = "application/x-www-form-urlencoded"
    request = urllib.request.Request(url, data=body, headers=headers, method="POST")
    try:
        with urllib.request.urlopen(request, timeout=HTTP_TIMEOUT) as response:  # noqa: S310 — faqat https URL'lar
            raw = response.read()
    except urllib.error.HTTPError as exc:
        detail = ""
        try:
            detail = exc.read().decode("utf-8", "replace")
        except Exception:  # noqa: BLE001
            pass
        error = NotificationError(_scrub(f"HTTP {exc.code}: {detail}".strip()))
        error.status = exc.code
        raise error from None
    except (urllib.error.URLError, TimeoutError, OSError) as exc:
        reason = getattr(exc, "reason", exc)
        raise NotificationError(_scrub(f"Ulanish xatosi: {reason}")) from None
    try:
        return json.loads(raw or b"{}")
    except ValueError:
        return {}


def send_telegram(chat_id: str, text: str) -> None:
    token = settings.TELEGRAM_BOT_TOKEN
    data = _http_post(f"{TELEGRAM_API}/bot{token}/sendMessage", json_body={"chat_id": chat_id, "text": text})
    if data and not data.get("ok", True):
        raise NotificationError(_scrub(f"Telegram: {data.get('description', 'xato')}"))


def _eskiz_token(refresh: bool = False) -> str:
    token = None if refresh else cache.get(ESKIZ_TOKEN_CACHE_KEY)
    if token:
        return token
    data = _http_post(
        f"{ESKIZ_API}/auth/login", data={"email": settings.ESKIZ_EMAIL, "password": settings.ESKIZ_PASSWORD}
    )
    token = (data.get("data") or {}).get("token")
    if not token:
        raise NotificationError("Eskiz: token olinmadi")
    cache.set(ESKIZ_TOKEN_CACHE_KEY, token, ESKIZ_TOKEN_TTL)
    return token


def send_sms(phone: str, text: str) -> None:
    mobile = sms_phone(phone)
    if not mobile:
        raise NotificationError("Telefon raqami noto'g'ri")
    payload = {"mobile_phone": mobile, "message": text, "from": settings.ESKIZ_FROM}
    for attempt in (1, 2):
        token = _eskiz_token(refresh=attempt == 2)
        try:
            _http_post(f"{ESKIZ_API}/message/sms/send", data=payload, headers={"Authorization": f"Bearer {token}"})
            return
        except NotificationError as exc:
            # Muddati o'tgan token — bir marta yangilab qayta urinamiz
            if attempt == 1 and getattr(exc, "status", None) == 401:
                cache.delete(ESKIZ_TOKEN_CACHE_KEY)
                continue
            raise


# ---------------- Yuborish ----------------


def deliver(log: NotificationLog) -> None:
    """Bitta xabarni yuboradi; xato bo'lsa NotificationError."""
    customer = log.customer
    if log.channel == Channel.TELEGRAM:
        if not telegram_configured():
            raise NotificationError("Telegram bot sozlanmagan")
        if not customer.telegram_chat_id:
            raise NotificationError("Mijozda Telegram chat ID yo'q")
        send_telegram(customer.telegram_chat_id, log.message)
    elif log.channel == Channel.SMS:
        if not sms_configured():
            raise NotificationError("SMS (Eskiz) sozlanmagan")
        if not customer.sms_enabled:
            raise NotificationError("Mijozga SMS o'chirilgan")
        send_sms(customer.phone, log.message)
    else:
        raise NotificationError(f"Noma'lum kanal: {log.channel}")


def send_pending(limit: int = 100) -> dict:
    """Kutilayotgan xabarlarni yuboradi. Har xabar alohida qulflanadi — parallel ishga tushirish ikki marta yubormaydi."""
    counts = {"sent": 0, "failed": 0}
    ids = list(NotificationLog.objects.filter(status=Status.PENDING).order_by("id").values_list("id", flat=True)[:limit])
    for log_id in ids:
        with transaction.atomic():
            log = (
                NotificationLog.objects.select_for_update(skip_locked=True, of=("self",))
                .select_related("customer")
                .filter(pk=log_id, status=Status.PENDING)
                .first()
            )
            if log is None:
                continue
            try:
                deliver(log)
            except NotificationError as exc:
                log.status, log.error_message = Status.FAILED, str(exc)
                counts["failed"] += 1
            except Exception as exc:  # noqa: BLE001 — bitta xabar butun navbatni to'xtatmasin
                logger.exception("Xabarni yuborishda kutilmagan xato (notification_id=%s)", log.pk)
                log.status, log.error_message = Status.FAILED, _scrub(f"Kutilmagan xato: {exc.__class__.__name__}")
                counts["failed"] += 1
            else:
                log.status, log.error_message, log.sent_at = Status.SENT, "", timezone.now()
                counts["sent"] += 1
            log.save(update_fields=["status", "error_message", "sent_at"])
    return counts
