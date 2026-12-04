from django.db import migrations


class Migration(migrations.Migration):
    """Umumiy qoldiq endi inventory.Stock modelida (inventory/0005 qiymatlarni ko'chirgan)."""

    dependencies = [
        ("catalog", "0002_initial"),
        ("inventory", "0005_stock_models"),
    ]

    operations = [
        migrations.RemoveField(model_name="product", name="stock_quantity"),
    ]
