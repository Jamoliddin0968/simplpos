"""Do'kon foydalanuvchilari loginlarini public katalogda (ShopAccount) sinxron saqlash."""

from django.conf import settings
from django.db.models.signals import post_delete, post_save
from django.dispatch import receiver

from .schema import PUBLIC, current_shop_code, is_enabled, use_schema


def _shop_code():
    return current_shop_code() if is_enabled() else None


@receiver(post_save, sender=settings.AUTH_USER_MODEL, dispatch_uid="shops_sync_account")
def sync_account(sender, instance, raw=False, **kwargs):
    code = _shop_code()
    if raw or not code:
        return
    from .models import Shop, ShopAccount

    with use_schema(PUBLIC):
        shop = Shop.objects.get(code=code)
        ShopAccount.objects.update_or_create(shop=shop, user_id=instance.pk, defaults={"username": instance.username})


@receiver(post_delete, sender=settings.AUTH_USER_MODEL, dispatch_uid="shops_delete_account")
def delete_account(sender, instance, **kwargs):
    code = _shop_code()
    if not code:
        return
    from .models import ShopAccount

    with use_schema(PUBLIC):
        ShopAccount.objects.filter(shop__code=code, user_id=instance.pk).delete()
