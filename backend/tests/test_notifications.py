"""Nasiya eslatmalari: navbatga qo'yish, takrorlanmaslik, Telegram/SMS yuborish (HTTP qatlami soxta)."""

import io
import json
import urllib.error
from datetime import timedelta
from decimal import Decimal
from unittest import mock

import pytest
from django.core.cache import cache
from django.core.management import call_command
from django.utils import timezone
from rest_framework.test import APIClient

from apps.core.models import Store
from apps.customers import notifications
from apps.customers.models import NotificationLog
from apps.sales.models import Sale
from apps.sales.services import create_sale

pytestmark = pytest.mark.django_db

Type = NotificationLog.Type
Channel = NotificationLog.Channel
Status = NotificationLog.Status
TOKEN = "123456:SECRET-bot-token"


@pytest.fixture(autouse=True)
def no_channels(settings):
    """Sukut: hech qaysi kanal sozlanmagan; testlar keraklisini yoqadi."""
    settings.TELEGRAM_BOT_TOKEN = ""
    settings.ESKIZ_EMAIL = ""
    settings.ESKIZ_PASSWORD = ""
    settings.ESKIZ_FROM = "4546"
    cache.delete(notifications.ESKIZ_TOKEN_CACHE_KEY)
    yield
    cache.delete(notifications.ESKIZ_TOKEN_CACHE_KEY)


@pytest.fixture
def telegram(settings):
    settings.TELEGRAM_BOT_TOKEN = TOKEN


@pytest.fixture
def eskiz(settings):
    settings.ESKIZ_EMAIL = "shop@example.com"
    settings.ESKIZ_PASSWORD = "eskiz-pass"


def debt_sale(shop, cashier, qty=1, due_in_days=1):
    """Nasiya chek (to'lovsiz) va muddatini bugundan `due_in_days` kunga suradi."""
    cola = shop["cola"]
    sale = create_sale(
        user=cashier, shift=shop["shift"], items=[{"package_id": cola.packages.get(is_base=True).id, "quantity": qty}],
        payments=[], customer_id=shop["customer"].id,
    )
    due = timezone.localdate() + timedelta(days=due_in_days)
    Sale.objects.filter(pk=sale.pk).update(debt_due_date=due)
    sale.refresh_from_db()
    return sale


def with_telegram(customer, chat_id="777"):
    customer.telegram_chat_id = chat_id
    customer.save(update_fields=["telegram_chat_id"])
    return customer


class FakeResponse(io.BytesIO):
    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()


def http_error(url, code, body):
    return urllib.error.HTTPError(url, code, "error", {}, io.BytesIO(json.dumps(body).encode()))


# ---------------- Navbatga qo'yish ----------------


def test_reminder_queued_days_before_due_without_duplicates(shop, cashier, telegram):
    customer = with_telegram(shop["customer"])
    Store.objects.update_or_create(pk=1, defaults={"name": "Baraka market", "debt_reminder_days_before": 2})
    sale = debt_sale(shop, cashier, qty=1, due_in_days=2)
    debt_sale(shop, cashier, qty=1, due_in_days=5)  # hali erta

    counts = notifications.queue_debt_reminders()
    assert counts[Type.DEBT_REMINDER] == 1 and counts[Type.DEBT_OVERDUE] == 0
    log = NotificationLog.objects.get()
    assert (log.customer_id, log.sale_id, log.channel, log.type, log.status) == (
        customer.id, sale.id, Channel.TELEGRAM, Type.DEBT_REMINDER, Status.PENDING
    )
    assert "Baraka market" in log.message
    assert "12 000 so'm" in log.message
    assert sale.debt_due_date.strftime("%d.%m.%Y") in log.message

    # Soatlik qayta ishga tushirish takrorlamaydi
    assert notifications.queue_debt_reminders()[Type.DEBT_REMINDER] == 0
    assert NotificationLog.objects.count() == 1


def test_overdue_respects_interval(shop, cashier, telegram):
    with_telegram(shop["customer"])
    Store.objects.update_or_create(pk=1, defaults={"overdue_reminder_interval_days": 3})
    sale = debt_sale(shop, cashier, qty=2, due_in_days=-5)
    today = timezone.localdate()

    assert notifications.queue_debt_reminders(today)[Type.DEBT_OVERDUE] == 1
    log = NotificationLog.objects.get()
    assert log.type == Type.DEBT_OVERDUE and log.sale_id == sale.id
    assert "24 000 so'm" in log.message and "o'tdi" in log.message

    assert notifications.queue_debt_reminders(today)[Type.DEBT_OVERDUE] == 0  # o'sha kun
    assert notifications.queue_debt_reminders(today + timedelta(days=1))[Type.DEBT_OVERDUE] == 0
    assert notifications.queue_debt_reminders(today + timedelta(days=2))[Type.DEBT_OVERDUE] == 0
    assert notifications.queue_debt_reminders(today + timedelta(days=3))[Type.DEBT_OVERDUE] == 1
    assert NotificationLog.objects.filter(type=Type.DEBT_OVERDUE).count() == 2


def test_failed_overdue_does_not_block_next_day(shop, cashier, telegram):
    with_telegram(shop["customer"])
    debt_sale(shop, cashier, due_in_days=-1)
    today = timezone.localdate()
    notifications.queue_debt_reminders(today)
    NotificationLog.objects.update(status=Status.FAILED)

    assert notifications.queue_debt_reminders(today)[Type.DEBT_OVERDUE] == 0  # bir kunda takror yo'q
    assert notifications.queue_debt_reminders(today + timedelta(days=1))[Type.DEBT_OVERDUE] == 1


def test_paid_cancelled_and_undated_debts_are_ignored(shop, cashier, telegram):
    with_telegram(shop["customer"])
    paid = debt_sale(shop, cashier, due_in_days=-2)
    Sale.objects.filter(pk=paid.pk).update(debt_paid_amount=paid.debt_amount)
    cancelled = debt_sale(shop, cashier, due_in_days=-2)
    Sale.objects.filter(pk=cancelled.pk).update(status=Sale.Status.CANCELLED)
    undated = debt_sale(shop, cashier, due_in_days=1)
    Sale.objects.filter(pk=undated.pk).update(debt_due_date=None)

    notifications.queue_debt_reminders()
    assert not NotificationLog.objects.exists()


def test_nothing_queued_without_configured_channel(shop, cashier, settings):
    customer = with_telegram(shop["customer"])
    debt_sale(shop, cashier, due_in_days=-1)

    # Hech qaysi kanal sozlanmagan
    notifications.queue_debt_reminders()
    assert not NotificationLog.objects.exists()

    # Faqat SMS sozlangan, lekin mijozga SMS o'chirilgan
    settings.ESKIZ_EMAIL, settings.ESKIZ_PASSWORD = "shop@example.com", "eskiz-pass"
    customer.sms_enabled = False
    customer.save(update_fields=["sms_enabled"])
    notifications.queue_debt_reminders()
    assert not NotificationLog.objects.exists()

    # Bot sozlangan, lekin mijozda chat ID yo'q -> ham kanal yo'q
    settings.TELEGRAM_BOT_TOKEN = TOKEN
    customer.telegram_chat_id = ""
    customer.save(update_fields=["telegram_chat_id"])
    notifications.queue_debt_reminders()
    assert not NotificationLog.objects.exists()

    # SMS yoqilsa — SMS kanali
    customer.sms_enabled = True
    customer.save(update_fields=["sms_enabled"])
    notifications.queue_debt_reminders()
    assert NotificationLog.objects.get().channel == Channel.SMS


def test_telegram_preferred_over_sms(shop, cashier, telegram, eskiz):
    with_telegram(shop["customer"])
    debt_sale(shop, cashier, due_in_days=1)
    notifications.queue_debt_reminders()
    assert list(NotificationLog.objects.values_list("channel", flat=True)) == [Channel.TELEGRAM]


# ---------------- Yuborish ----------------


def make_log(customer, channel, message="Salom"):
    return NotificationLog.objects.create(customer=customer, channel=channel, type=Type.DEBT_REMINDER, message=message)


def test_send_telegram_marks_sent(shop, telegram):
    customer = with_telegram(shop["customer"], "555")
    log = make_log(customer, Channel.TELEGRAM, "Qarz eslatmasi")
    calls = []

    def fake_urlopen(request, timeout):
        calls.append((request.full_url, json.loads(request.data), timeout))
        return FakeResponse(b'{"ok": true, "result": {}}')

    with mock.patch("urllib.request.urlopen", fake_urlopen):
        assert notifications.send_pending() == {"sent": 1, "failed": 0}

    log.refresh_from_db()
    assert log.status == Status.SENT and log.sent_at is not None and log.error_message == ""
    url, body, timeout = calls[0]
    assert url == f"https://api.telegram.org/bot{TOKEN}/sendMessage"
    assert body == {"chat_id": "555", "text": "Qarz eslatmasi"}
    assert timeout > 0
    # Qayta ishga tushirish yuborilganini qayta yubormaydi
    with mock.patch("urllib.request.urlopen", fake_urlopen):
        assert notifications.send_pending() == {"sent": 0, "failed": 0}
    assert len(calls) == 1


def test_send_telegram_failure_marks_failed_without_leaking_token(shop, telegram):
    customer = with_telegram(shop["customer"])
    log = make_log(customer, Channel.TELEGRAM)

    def fake_urlopen(request, timeout):
        raise http_error(request.full_url, 403, {"ok": False, "description": f"Forbidden: bot was blocked {TOKEN}"})

    with mock.patch("urllib.request.urlopen", fake_urlopen):
        assert notifications.send_pending() == {"sent": 0, "failed": 1}

    log.refresh_from_db()
    assert log.status == Status.FAILED and log.sent_at is None
    assert "403" in log.error_message and "blocked" in log.error_message
    assert TOKEN not in log.error_message


def test_send_network_error_marks_failed(shop, telegram):
    log = make_log(with_telegram(shop["customer"]), Channel.TELEGRAM)
    with mock.patch("urllib.request.urlopen", side_effect=urllib.error.URLError("timed out")):
        notifications.send_pending()
    log.refresh_from_db()
    assert log.status == Status.FAILED and "timed out" in log.error_message


def test_send_fails_when_channel_no_longer_configured(shop, settings):
    log = make_log(with_telegram(shop["customer"]), Channel.TELEGRAM)
    with mock.patch("urllib.request.urlopen") as urlopen:
        notifications.send_pending()
    urlopen.assert_not_called()
    log.refresh_from_db()
    assert log.status == Status.FAILED and "sozlanmagan" in log.error_message


def test_send_sms_via_eskiz_caches_token_and_refreshes_on_401(shop, eskiz):
    customer = shop["customer"]  # +998900000001
    logs = [make_log(customer, Channel.SMS, "Birinchi"), make_log(customer, Channel.SMS, "Ikkinchi")]
    calls = []
    tokens = iter(["tok-1", "tok-2"])
    expired = {"tok-1": False}

    def fake_urlopen(request, timeout):
        from urllib.parse import parse_qs

        body = {k: v[0] for k, v in parse_qs(request.data.decode()).items()}
        calls.append((request.full_url, body, request.get_header("Authorization")))
        if request.full_url.endswith("/auth/login"):
            return FakeResponse(json.dumps({"data": {"token": next(tokens)}}).encode())
        if request.get_header("Authorization") == "Bearer tok-1" and expired["tok-1"]:
            raise http_error(request.full_url, 401, {"message": "Expired"})
        return FakeResponse(b'{"id": "1", "status": "waiting"}')

    with mock.patch("urllib.request.urlopen", fake_urlopen):
        notifications.send_pending(limit=1)
        expired["tok-1"] = True  # keyingi yuborishda token eskirgan
        notifications.send_pending()

    for log in logs:
        log.refresh_from_db()
        assert log.status == Status.SENT, log.error_message

    urls = [c[0].rsplit("/api/", 1)[1] for c in calls]
    assert urls == ["auth/login", "message/sms/send", "message/sms/send", "auth/login", "message/sms/send"]
    assert calls[0][1] == {"email": "shop@example.com", "password": "eskiz-pass"}
    assert calls[1][1] == {"mobile_phone": "998900000001", "message": "Birinchi", "from": "4546"}
    assert calls[1][2] == "Bearer tok-1"
    assert calls[4][2] == "Bearer tok-2"
    assert cache.get(notifications.ESKIZ_TOKEN_CACHE_KEY) == "tok-2"


def test_send_sms_bad_phone_fails(shop, eskiz):
    customer = shop["customer"]
    customer.phone = "12345"
    customer.save(update_fields=["phone"])
    log = make_log(customer, Channel.SMS)
    with mock.patch("urllib.request.urlopen") as urlopen:
        notifications.send_pending()
    urlopen.assert_not_called()
    log.refresh_from_db()
    assert log.status == Status.FAILED and "Telefon" in log.error_message


# ---------------- To'lov xabari ----------------


def test_payment_received_queued_on_commit(shop, cashier, admin, cash, telegram, django_capture_on_commit_callbacks):
    customer = with_telegram(shop["customer"])
    debt_sale(shop, cashier, qty=3)  # 36 000 qarz
    client = APIClient()
    client.force_authenticate(admin)

    with django_capture_on_commit_callbacks(execute=False) as callbacks:
        r = client.post(f"/api/v1/customers/{customer.id}/pay/",
                        {"payment_method": cash.id, "amount": "10000"}, format="json")
        assert r.status_code == 201, r.content
    assert not NotificationLog.objects.exists()  # commit bo'lmaguncha xabar yo'q
    assert callbacks

    for callback in callbacks:
        callback()
    log = NotificationLog.objects.get()
    assert (log.type, log.channel, log.customer_id, log.sale_id) == (Type.PAYMENT_RECEIVED, Channel.TELEGRAM, customer.id, None)
    assert "10 000 so'm" in log.message and "26 000 so'm" in log.message


def test_payment_received_not_queued_without_channel(shop, cashier, admin, cash, django_capture_on_commit_callbacks):
    customer = shop["customer"]
    debt_sale(shop, cashier, qty=1)
    client = APIClient()
    client.force_authenticate(admin)
    with django_capture_on_commit_callbacks(execute=True):
        r = client.post(f"/api/v1/customers/{customer.id}/pay/",
                        {"payment_method": cash.id, "amount": "5000"}, format="json")
    assert r.status_code == 201
    assert not NotificationLog.objects.exists()


# ---------------- Buyruq ----------------


def test_command_queues_and_sends(shop, cashier, telegram):
    with_telegram(shop["customer"])
    debt_sale(shop, cashier, due_in_days=-1)
    out = io.StringIO()
    with mock.patch("urllib.request.urlopen", return_value=FakeResponse(b'{"ok": true}')):
        call_command("send_debt_reminders", stdout=out)
        call_command("send_debt_reminders", stdout=out)  # qayta ishga tushirish — takror yo'q
    log = NotificationLog.objects.get()
    assert log.status == Status.SENT
    assert "yuborildi 1" in out.getvalue()


def test_command_iterates_active_shop_schemas(monkeypatch):
    """Ko'p do'konli rejim: har faol do'kon o'z sxemasida, bittasining xatosi qolganlarini to'xtatmaydi."""
    from contextlib import contextmanager

    from django.core.management.base import CommandError

    from apps.customers.management.commands import send_debt_reminders as cmd
    from apps.shops.models import Shop

    for code, active in (("alfa", True), ("beta", True), ("gamma", False)):
        Shop.objects.create(code=code, name=code, schema_name=f"shop_{code}", owner_username=f"{code}_admin", is_active=active)
    seen = []

    @contextmanager
    def fake_use_schema(schema):
        seen.append(schema)
        yield

    def fake_queue(today=None):
        if seen[-1] == "shop_alfa":
            raise RuntimeError("boom")
        return {Type.DEBT_REMINDER: 0, Type.DEBT_OVERDUE: 0}

    monkeypatch.setattr(cmd, "is_enabled", lambda: True)
    monkeypatch.setattr(cmd, "use_schema", fake_use_schema)
    monkeypatch.setattr(notifications, "queue_debt_reminders", fake_queue)
    monkeypatch.setattr(notifications, "send_pending", lambda limit: {"sent": 0, "failed": 0})

    out, err = io.StringIO(), io.StringIO()
    with pytest.raises(CommandError, match="alfa"):
        call_command("send_debt_reminders", stdout=out, stderr=err)
    assert seen == ["public", "shop_alfa", "shop_beta"]
    assert "beta: navbatga" in out.getvalue() and "alfa: xato" in err.getvalue()

    seen.clear()
    call_command("send_debt_reminders", "--shop", "beta", stdout=io.StringIO())
    assert seen == ["public", "shop_beta"]
    with pytest.raises(CommandError):
        call_command("send_debt_reminders", "--shop", "gamma", stdout=io.StringIO())


def test_fmt_money():
    assert notifications.fmt_money(Decimal("1250000")) == "1 250 000"
    assert notifications.fmt_money(Decimal("1500.50")) == "1 500,50"
