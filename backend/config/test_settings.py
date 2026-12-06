import os
from secrets import token_urlsafe

os.environ.setdefault("SECRET_KEY", token_urlsafe(64))

from .settings import *  # noqa: E402,F403

# Mavjud testlar bitta do'kon rejimida (public sxema). Ko'p do'kon tekshiruvlari: tests/test_shops.py
MULTI_SHOP = False

# Bir vaqtda bir nechta test jarayoni (masalan parallel ishlayotgan agentlar) bitta test bazasini
# talashmasligi uchun: POS_TEST_DB=test_pos_a pytest
if os.environ.get("POS_TEST_DB"):
    DATABASES["default"]["TEST"] = {"NAME": os.environ["POS_TEST_DB"]}  # noqa: F405
