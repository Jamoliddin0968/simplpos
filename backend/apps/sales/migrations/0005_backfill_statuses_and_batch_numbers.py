"""Mavjud ma'lumotlarni yangi maydonlarga moslash.

- Qaytarish qilingan cheklar: status "Qisman qaytarilgan" / "To'liq qaytarilgan".
- Bekor qilingan cheklarning asl sotuv harakatlari: status "Bekor qilingan".
- Raqamsiz partiyalar: avtomatik P-000001, ... (kirim hujjati qatoriga ham yoziladi).
"""

from django.db import migrations
from django.db.models import F


def forwards(apps, schema_editor):
    Sale = apps.get_model("sales", "Sale")
    SaleItem = apps.get_model("sales", "SaleItem")
    StockMovement = apps.get_model("inventory", "StockMovement")
    Batch = apps.get_model("inventory", "Batch")
    DocumentSequence = apps.get_model("core", "DocumentSequence")

    for sale in Sale.objects.filter(status="completed", returns__isnull=False).distinct():
        items = SaleItem.objects.filter(sale=sale)
        fully = not items.filter(returned_quantity__lt=F("quantity")).exists()
        sale.status = "returned" if fully else "partially_returned"
        sale.save(update_fields=["status"])

    cancelled_ids = list(Sale.objects.filter(status="cancelled").values_list("id", flat=True))
    StockMovement.objects.filter(document_type="sale", document_id__in=cancelled_ids, type="sale").update(status="cancelled")

    seq, _ = DocumentSequence.objects.get_or_create(doc_type="batch", defaults={"prefix": "P-"})
    for batch in Batch.objects.filter(batch_number="").select_related("purchase_item").order_by("id"):
        batch.batch_number = f"{seq.prefix}{seq.next_number:0{seq.padding}d}"
        seq.next_number += 1
        batch.save(update_fields=["batch_number"])
        if batch.purchase_item_id and not batch.purchase_item.batch_number:
            batch.purchase_item.batch_number = batch.batch_number
            batch.purchase_item.save(update_fields=["batch_number"])
    seq.save(update_fields=["next_number"])


class Migration(migrations.Migration):
    dependencies = [
        ("sales", "0004_alter_sale_status"),
        ("inventory", "0004_stockmovement_status"),
        ("core", "0002_initial"),
        ("suppliers", "0002_initial"),
    ]

    operations = [migrations.RunPython(forwards, migrations.RunPython.noop)]
