import os
from datetime import timedelta
from pathlib import Path

import environ
from corsheaders.defaults import default_headers

BASE_DIR = Path(__file__).resolve().parent.parent

env = environ.Env(
    DEBUG=(bool, False),
    ALLOWED_HOSTS=(list, ["localhost", "127.0.0.1"]),
    CORS_ALLOWED_ORIGINS=(list, ["http://localhost:5173", "http://127.0.0.1:5173"]),
)
environ.Env.read_env(Path(os.environ.get("SIMPLPOS_ENV_FILE", BASE_DIR / ".env")))

SECRET_KEY = env("SECRET_KEY")
DEBUG = env("DEBUG")
ALLOWED_HOSTS = env("ALLOWED_HOSTS")
WINDOWS_UPDATE_DIR = env("SIMPLPOS_WINDOWS_UPDATE_DIR", default="")

INSTALLED_APPS = [
    "django.contrib.admin",
    "django.contrib.auth",
    "django.contrib.contenttypes",
    "django.contrib.sessions",
    "django.contrib.messages",
    "django.contrib.staticfiles",
    # third party
    "rest_framework",
    "rest_framework_simplejwt",
    "django_filters",
    "corsheaders",
    "drf_spectacular",
    # local
    "apps.shops",
    "apps.core",
    "apps.users",
    "apps.catalog",
    "apps.inventory",
    "apps.cashbox",
    "apps.promotions",
    "apps.sales",
    "apps.customers",
    "apps.suppliers",
]

MIDDLEWARE = [
    "django.middleware.security.SecurityMiddleware",
    "corsheaders.middleware.CorsMiddleware",
    # Do'kon sxemasini tanlaydi (X-Shop) — DB ga murojaat qiladigan middleware'lardan oldin
    "apps.shops.middleware.ShopMiddleware",
    # Joriy so'rov kontekstda: audit jurnali IP manzilni oladi
    "apps.core.middleware.RequestContextMiddleware",
    "django.contrib.sessions.middleware.SessionMiddleware",
    "django.middleware.common.CommonMiddleware",
    "django.middleware.csrf.CsrfViewMiddleware",
    "django.contrib.auth.middleware.AuthenticationMiddleware",
    "django.contrib.messages.middleware.MessageMiddleware",
    "django.middleware.clickjacking.XFrameOptionsMiddleware",
]

ROOT_URLCONF = "config.urls"

TEMPLATES = [
    {
        "BACKEND": "django.template.backends.django.DjangoTemplates",
        "DIRS": [],
        "APP_DIRS": True,
        "OPTIONS": {
            "context_processors": [
                "django.template.context_processors.request",
                "django.contrib.auth.context_processors.auth",
                "django.contrib.messages.context_processors.messages",
            ],
        },
    },
]

WSGI_APPLICATION = "config.wsgi.application"

# .env da DATABASE_URL=postgres://user:pass@localhost:5432/pos bering.
# Berilmasa lokal SQLite ishlatiladi (faqat tezkor ishga tushirish uchun).
DATABASES = {"default": env.db("DATABASE_URL", default=f"sqlite:///{BASE_DIR / 'db.sqlite3'}")}
DATABASES["default"]["ATOMIC_REQUESTS"] = True

# Throttle va PIN urinishlari hisoblagichi shu keshda. Bir nechta gunicorn worker bo'lsa umumiy kesh kerak
# (masalan CACHE_URL=filecache:///tmp/pos-cache), aks holda har worker o'zicha sanaydi.
CACHES = {"default": env.cache("CACHE_URL", default="locmemcache://")}

AUTH_USER_MODEL = "users.User"

AUTH_PASSWORD_VALIDATORS = [
    {"NAME": "django.contrib.auth.password_validation.MinimumLengthValidator", "OPTIONS": {"min_length": 6}},
]

LANGUAGE_CODE = "uz"
TIME_ZONE = "Asia/Tashkent"
USE_I18N = True
USE_TZ = True

STATIC_URL = "static/"
STATIC_ROOT = BASE_DIR / "staticfiles"

DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"

REST_FRAMEWORK = {
    "DEFAULT_AUTHENTICATION_CLASSES": ["apps.users.authentication.ShopJWTAuthentication"],
    "DEFAULT_THROTTLE_RATES": {"login": env("LOGIN_RATE", default="10/min")},
    "DEFAULT_PERMISSION_CLASSES": [
        "rest_framework.permissions.IsAuthenticated",
        "apps.users.permissions.HasRolePermission",
    ],
    "DEFAULT_FILTER_BACKENDS": [
        "django_filters.rest_framework.DjangoFilterBackend",
        "rest_framework.filters.SearchFilter",
        "apps.core.filters.AliasOrderingFilter",
    ],
    "DEFAULT_PAGINATION_CLASS": "apps.core.pagination.DefaultPagination",
    "DEFAULT_SCHEMA_CLASS": "drf_spectacular.openapi.AutoSchema",
    "EXCEPTION_HANDLER": "apps.core.exceptions.exception_handler",
    "COERCE_DECIMAL_TO_STRING": True,
}

SIMPLE_JWT = {
    "ACCESS_TOKEN_LIFETIME": timedelta(hours=12),
    "REFRESH_TOKEN_LIFETIME": timedelta(days=7),
}

SPECTACULAR_SETTINGS = {
    "TITLE": "POS API",
    "VERSION": "1.0.0",
    "COMPONENT_SPLIT_REQUEST": True,
}
if not DEBUG:
    # Production'da API sxemasi va Swagger faqat platforma adminlariga (/admin/ orqali kirgan staff)
    SPECTACULAR_SETTINGS |= {
        "SERVE_PERMISSIONS": ["rest_framework.permissions.IsAdminUser"],
        "SERVE_AUTHENTICATION": ["rest_framework.authentication.SessionAuthentication"],
    }

# Faqat ishonchli proksi (Caddy) ortida True: u X-Forwarded-For ni mijoz IP si bilan yozadi.
# Proksisiz (masalan Windows lokal o'rnatma) sarlavhani mijozning o'zi soxtalashtira oladi.
USE_X_FORWARDED_FOR = env.bool("USE_X_FORWARDED_FOR", default=False)

CORS_ALLOWED_ORIGINS = env("CORS_ALLOWED_ORIGINS")
CORS_ALLOW_HEADERS = (*default_headers, "x-shop")

# Ko'p do'konli rejim (server/SaaS): har do'kon alohida PostgreSQL sxemasida (apps/shops).
# Sukut bo'yicha o'chiq — bitta do'kon (masalan, Windows lokal o'rnatma). docker-compose.yml da yoqilgan.
MULTI_SHOP = env.bool("MULTI_SHOP", default=False)

# Mijozlarga nasiya eslatmalari (apps/customers/notifications.py, `manage.py send_debt_reminders`).
# Bo'sh qoldirilgan kanal uchun xabar navbatga qo'yilmaydi.
TELEGRAM_BOT_TOKEN = env("TELEGRAM_BOT_TOKEN", default="")
ESKIZ_EMAIL = env("ESKIZ_EMAIL", default="")
ESKIZ_PASSWORD = env("ESKIZ_PASSWORD", default="")
ESKIZ_FROM = env("ESKIZ_FROM", default="4546")

if MULTI_SHOP and "postgresql" not in DATABASES["default"]["ENGINE"]:
    # Aks holda rejim jimgina o'chib, barcha do'konlar bitta (SQLite) bazaga yozilardi
    from django.core.exceptions import ImproperlyConfigured

    raise ImproperlyConfigured("MULTI_SHOP=True faqat PostgreSQL bilan ishlaydi: DATABASE_URL ni bering.")

# ---------------- Production (DEBUG=False) ----------------
CSRF_TRUSTED_ORIGINS = env.list("CSRF_TRUSTED_ORIGINS", default=[])
if not DEBUG:
    # Caddy HTTPS'ni tugatadi va backend'ga X-Forwarded-Proto bilan uzatadi
    SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https")
    SESSION_COOKIE_SECURE = True
    CSRF_COOKIE_SECURE = True

LOGGING = {
    "version": 1,
    "disable_existing_loggers": False,
    "handlers": {"console": {"class": "logging.StreamHandler"}},
    "root": {"handlers": ["console"], "level": env("LOG_LEVEL", default="WARNING")},
}
