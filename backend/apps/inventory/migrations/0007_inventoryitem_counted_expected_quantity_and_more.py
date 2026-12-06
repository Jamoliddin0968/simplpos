from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('inventory', '0006_allow_negative_stock'),
    ]

    operations = [
        migrations.AddField(
            model_name='inventoryitem',
            name='counted_expected_quantity',
            field=models.DecimalField(blank=True, decimal_places=3, max_digits=12, null=True),
        ),
        migrations.AddField(
            model_name='inventoryitem',
            name='counted_movement_id',
            field=models.BigIntegerField(blank=True, null=True),
        ),
    ]
