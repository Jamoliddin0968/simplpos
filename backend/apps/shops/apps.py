from django.apps import AppConfig


class ShopsConfig(AppConfig):
    default_auto_field = "django.db.models.BigAutoField"
    name = "apps.shops"
    verbose_name = "Do'konlar (platforma)"

    def ready(self):
        from . import signals  # noqa: F401
