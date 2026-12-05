"""Do'kon ochish, loginlar katalogi va barcha sxemalarni migratsiya qilish."""

from django.core.management import call_command
from django.db import transaction

from apps.core.exceptions import BusinessError

from .models import Shop, ShopAccount
from .schema import PUBLIC, create_schema, current_shop_code, is_enabled, schema_for, use_schema


def username_taken(username: str, *, user_id: int | None = None) -> bool:
    """Login boshqa do'konda (yoki shu do'konda boshqa foydalanuvchida) bandmi."""
    if not is_enabled():
        return False
    code = current_shop_code()
    with use_schema(PUBLIC):
        account = ShopAccount.objects.select_related("shop").filter(username=username).first()
    if account is None:
        return False
    return not (account.shop.code == code and user_id is not None and account.user_id == user_id)


def find_account(username: str) -> ShopAccount | None:
    with use_schema(PUBLIC):
        return ShopAccount.objects.select_related("shop").filter(username=username).first()


@transaction.atomic
def provision_shop(shop: Shop, *, owner_password: str, demo: bool = False) -> Shop:
    """Yangi do'kon: public'da yozuv, alohida sxema, jadvallar, ma'lumotnomalar va egasi (Admin)."""
    from apps.core.bootstrap import bootstrap_reference_data, create_user, load_demo_data

    if not is_enabled():
        raise BusinessError("Ko'p do'konli rejim o'chiq (PostgreSQL va MULTI_SHOP=True kerak).")
    if not owner_password or len(owner_password) < 6:
        raise BusinessError("Egasining paroli kamida 6 ta belgi bo'lishi kerak.")
    with use_schema(PUBLIC):
        if Shop.objects.filter(code=shop.code).exists():
            raise BusinessError(f"'{shop.code}' kodli do'kon allaqachon bor.")
        if ShopAccount.objects.filter(username=shop.owner_username).exists():
            raise BusinessError(f"'{shop.owner_username}' logini band — boshqa login tanlang.")
        shop.schema_name = schema_for(shop.code)
        shop.full_clean()
        shop.save()
        create_schema(shop.schema_name)
    with use_schema(shop.schema_name):
        call_command("migrate", interactive=False, verbosity=0)
        bootstrap_reference_data(store_name=shop.name)
        # Egasi — o'z do'konida to'liq huquqli (boshqa do'konlarga aloqasi yo'q); login katalogga signal orqali yoziladi
        create_user(
            shop.owner_username, owner_password, role_name="Admin",
            full_name=shop.owner_name or "Administrator", superuser=True,
        )
        if demo:
            load_demo_data()
    return shop


def set_owner_password(shop: Shop, password: str) -> None:
    from apps.users.models import User

    if not password or len(password) < 6:
        raise BusinessError("Parol kamida 6 ta belgi bo'lishi kerak.")
    with use_schema(shop.schema_name):
        user = User.objects.filter(username=shop.owner_username).first()
        if user is None:
            raise BusinessError("Do'kon egasi topilmadi.")
        user.set_password(password)
        user.is_active = True
        user.save(update_fields=["password", "is_active"])


def migrate_all(verbosity: int = 1, stdout=None) -> None:
    """Avval public, keyin har bir do'kon sxemasi."""
    call_command("migrate", interactive=False, verbosity=verbosity)
    if not is_enabled():
        return
    with use_schema(PUBLIC):
        shops = list(Shop.objects.order_by("id"))
    for shop in shops:
        if stdout:
            stdout.write(f"-> {shop.code} ({shop.schema_name})")
        with use_schema(shop.schema_name):
            call_command("migrate", interactive=False, verbosity=verbosity)
