from django.db import migrations


class Migration(migrations.Migration):
    """Bir vaqtda yozilgan ikki 0007 migratsiyasini birlashtiradi."""

    dependencies = [
        ("inventory", "0007_inventory_line_constraints"),
        ("inventory", "0007_inventoryitem_counted_expected_quantity_and_more"),
    ]

    operations = []
