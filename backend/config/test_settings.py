import os
from secrets import token_urlsafe

os.environ.setdefault("SECRET_KEY", token_urlsafe(64))

from .settings import *  # noqa: E402,F403

# Mavjud testlar bitta do'kon rejimida (public sxema). Ko'p do'kon tekshiruvlari: tests/test_shops.py
MULTI_SHOP = False
