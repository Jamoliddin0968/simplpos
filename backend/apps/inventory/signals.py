from django.db.models.signals import post_save
from django.dispatch import receiver

from apps.catalog.models import Product

from .models import Stock


@receiver(post_save, sender=Product, dispatch_uid="inventory_create_stock")
def create_stock_row(sender, instance, created, raw=False, **kwargs):
    """Har bir yangi tovar uchun umumiy qoldiq qatori (0) ochiladi."""
    if created and not raw:
        Stock.objects.get_or_create(product=instance)
