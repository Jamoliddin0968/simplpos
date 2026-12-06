"""Django admin — texnik xizmat uchun. Asosiy boshqaruv web admin panelda."""

from django.apps import apps
from django.contrib import admin
from django.contrib.auth.admin import UserAdmin as BaseUserAdmin

from apps.core.models import DemoRequest
from apps.shops.schema import is_enabled
from apps.users.models import User


@admin.register(User)
class UserAdmin(BaseUserAdmin):
    list_display = ["username", "full_name", "role", "is_active", "is_superuser"]
    fieldsets = BaseUserAdmin.fieldsets + (("POS", {"fields": ["full_name", "phone", "role"]}),)


class DemoRequestAdmin(admin.ModelAdmin):
    """Saytdan kelgan demo so'rovlar — platforma ma'lumoti (public sxema), har ikki rejimda ko'rinadi."""

    list_display = ["created_at", "name", "phone", "store", "language"]
    list_filter = ["language", "created_at"]
    search_fields = ["name", "phone", "store"]
    date_hierarchy = "created_at"
    readonly_fields = ["created_at"]

    def has_add_permission(self, request):
        return False


# Ko'p do'konli rejimda /admin/ — platforma paneli (public sxema): bu yerda do'konlarning biznes jadvallari
# yo'q (ular har do'kon sxemasida), shuning uchun faqat do'konlar, platforma adminlari va demo so'rovlar.
DATA_APPS = ["core", "users", "catalog", "inventory", "cashbox", "promotions", "sales", "customers", "suppliers"]
PLATFORM_MODELS = {DemoRequest: DemoRequestAdmin}


def register_models(site, *, multi_shop: bool) -> None:
    for model, model_admin in PLATFORM_MODELS.items():
        if not site.is_registered(model):
            site.register(model, model_admin)
    if multi_shop:
        return
    for app_label in DATA_APPS:
        for model in apps.get_app_config(app_label).get_models():
            if site.is_registered(model):
                continue
            field_names = [f.name for f in model._meta.fields][:8]
            site.register(model, type(f"{model.__name__}Admin", (admin.ModelAdmin,), {"list_display": field_names}))


register_models(admin.site, multi_shop=is_enabled())
