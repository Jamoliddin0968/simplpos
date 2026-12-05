"""Qoldiq alohida modellarga ko'chiriladi.

* Stock      — umumiy qoldiq (har tovar uchun bitta qator), avval Product.stock_quantity edi;
* BatchStock — partiya bo'yicha qoldiq, avval Batch.remaining_quantity edi.

Product.stock_quantity maydoni catalog/0003 da o'chiriladi (bu migratsiyadan keyin).
"""

from decimal import Decimal

import django.db.models.deletion
from django.db import migrations, models


def copy_balances(apps, schema_editor):
    Product = apps.get_model("catalog", "Product")
    Batch = apps.get_model("inventory", "Batch")
    Stock = apps.get_model("inventory", "Stock")
    BatchStock = apps.get_model("inventory", "BatchStock")

    BatchStock.objects.bulk_create(
        [BatchStock(batch_id=b.id, product_id=b.product_id, quantity=b.remaining_quantity) for b in Batch.objects.all()],
        batch_size=1000,
    )
    totals: dict[int, Decimal] = {}
    for b in Batch.objects.all().only("product_id", "remaining_quantity"):
        totals[b.product_id] = totals.get(b.product_id, Decimal("0")) + b.remaining_quantity
    # Umumiy qoldiq = partiyalar yig'indisi (asosiy manba partiyalar)
    Stock.objects.bulk_create(
        [Stock(product_id=pid, quantity=totals.get(pid, Decimal("0"))) for pid in Product.objects.values_list("id", flat=True)],
        batch_size=1000,
    )


def restore_balances(apps, schema_editor):
    Product = apps.get_model("catalog", "Product")
    Batch = apps.get_model("inventory", "Batch")
    BatchStock = apps.get_model("inventory", "BatchStock")
    Stock = apps.get_model("inventory", "Stock")
    for bs in BatchStock.objects.all():
        Batch.objects.filter(pk=bs.batch_id).update(remaining_quantity=bs.quantity)
    for s in Stock.objects.all():
        Product.objects.filter(pk=s.product_id).update(stock_quantity=s.quantity)


class Migration(migrations.Migration):

    dependencies = [
        ("catalog", "0002_initial"),
        ("inventory", "0004_stockmovement_status"),
    ]

    operations = [
        migrations.CreateModel(
            name="Stock",
            fields=[
                ("id", models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name="ID")),
                ("quantity", models.DecimalField(decimal_places=3, default=Decimal("0"), max_digits=12)),
                ("updated_at", models.DateTimeField(auto_now=True)),
                (
                    "product",
                    models.OneToOneField(on_delete=django.db.models.deletion.CASCADE, related_name="stock", to="catalog.product"),
                ),
            ],
            options={
                "constraints": [
                    models.CheckConstraint(condition=models.Q(("quantity__gte", 0)), name="stock_quantity_non_negative")
                ],
            },
        ),
        migrations.CreateModel(
            name="BatchStock",
            fields=[
                ("id", models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name="ID")),
                ("quantity", models.DecimalField(decimal_places=3, default=Decimal("0"), max_digits=12)),
                ("updated_at", models.DateTimeField(auto_now=True)),
                (
                    "batch",
                    models.OneToOneField(on_delete=django.db.models.deletion.CASCADE, related_name="stock", to="inventory.batch"),
                ),
                (
                    "product",
                    models.ForeignKey(
                        on_delete=django.db.models.deletion.CASCADE, related_name="batch_stocks", to="catalog.product"
                    ),
                ),
            ],
            options={
                "indexes": [models.Index(fields=["product", "quantity"], name="batch_stock_product_idx")],
                "constraints": [
                    models.CheckConstraint(condition=models.Q(("quantity__gte", 0)), name="batch_stock_non_negative")
                ],
            },
        ),
        migrations.RunPython(copy_balances, restore_balances),
        migrations.RemoveConstraint(model_name="batch", name="batch_remaining_non_negative"),
        migrations.RemoveField(model_name="batch", name="remaining_quantity"),
    ]
