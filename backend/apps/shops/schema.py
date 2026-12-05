"""Har do'konga alohida PostgreSQL sxemasi: `search_path` ni almashtirish.

* `public`      — platforma: do'konlar ro'yxati (Shop), loginlar katalogi (ShopAccount), platforma adminlari.
* `shop_<kod>`  — bitta do'konning barcha jadvallari (oddiy Django migratsiyalari bilan yaratiladi).

Biznes-kod sxemani bilmaydi: so'rov boshida middleware kerakli sxemani yoqadi, oxirida `public` ga qaytaradi.
SQLite'da yoki `MULTI_SHOP=False` bo'lsa hammasi o'chiq — tizim bitta do'kon sifatida ishlaydi.
"""

import re
from contextlib import contextmanager

from django.conf import settings
from django.db import connection

PUBLIC = "public"
PREFIX = "shop_"
_SCHEMA_RE = re.compile(r"^shop_[a-z][a-z0-9_]{1,29}$")


def is_enabled() -> bool:
    return bool(getattr(settings, "MULTI_SHOP", False)) and connection.vendor == "postgresql"


def schema_for(code: str) -> str:
    return f"{PREFIX}{code}"


def current_schema() -> str:
    return getattr(connection, "_pos_schema", PUBLIC)


def current_shop_code() -> str | None:
    """Joriy do'kon kodi; platforma (public) yoki bitta do'konli rejimda None."""
    if not is_enabled():
        return None
    schema = current_schema()
    return schema[len(PREFIX):] if schema.startswith(PREFIX) else None


def activate(schema: str) -> None:
    """Ulanishning `search_path` ini o'rnatadi (faqat shu sxema — boshqa do'kon jadvallari ko'rinmaydi)."""
    if not is_enabled():
        return
    if schema != PUBLIC and not _SCHEMA_RE.match(schema):
        raise ValueError(f"Noto'g'ri sxema nomi: {schema!r}")
    with connection.cursor() as cursor:
        cursor.execute("SELECT set_config('search_path', %s, false)", [schema])
    connection._pos_schema = schema
    # ContentType keshi sxemalar orasida farq qiladi (id lar har sxemada o'zicha)
    from django.contrib.contenttypes.models import ContentType

    ContentType.objects.clear_cache()


@contextmanager
def use_schema(schema: str):
    previous = current_schema()
    activate(schema)
    try:
        yield
    finally:
        activate(previous)


def create_schema(schema: str) -> None:
    if not _SCHEMA_RE.match(schema):
        raise ValueError(f"Noto'g'ri sxema nomi: {schema!r}")
    with connection.cursor() as cursor:
        cursor.execute(f"CREATE SCHEMA {connection.ops.quote_name(schema)}")
