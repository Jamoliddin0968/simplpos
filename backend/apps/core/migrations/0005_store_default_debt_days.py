from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('core', '0004_remove_auditlog_cash_register'),
    ]

    operations = [
        migrations.AddField(
            model_name='store',
            name='default_debt_days',
            field=models.PositiveIntegerField(default=30),
        ),
    ]
