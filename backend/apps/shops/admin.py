"""Platforma paneli (/admin/, public sxema): do'konlarni ochish, bloklash, egasi parolini tiklash."""

from django import forms
from django.contrib import admin, messages
from django.core.exceptions import ValidationError

from .models import Shop, ShopAccount
from .services import provision_shop, set_owner_password


class ShopForm(forms.ModelForm):
    owner_password = forms.CharField(
        label="Egasining paroli", required=False, min_length=6, widget=forms.PasswordInput(render_value=False),
        help_text="Yangi do'kon uchun majburiy. Mavjud do'konda to'ldirilsa — egasining paroli shu bilan almashadi.",
    )
    demo = forms.BooleanField(label="Demo tovarlar bilan", required=False, help_text="Faqat yangi do'kon ochishda.")

    class Meta:
        model = Shop
        fields = ["code", "name", "owner_username", "owner_name", "owner_phone", "is_active", "note"]

    def clean(self):
        data = super().clean()
        if not self.instance.pk:
            if not data.get("owner_password"):
                raise ValidationError({"owner_password": "Yangi do'kon uchun parol majburiy."})
            username = data.get("owner_username")
            if username and ShopAccount.objects.filter(username=username).exists():
                raise ValidationError({"owner_username": "Bu login band — boshqa login tanlang."})
        return data


@admin.register(Shop)
class ShopAdmin(admin.ModelAdmin):
    form = ShopForm
    list_display = ["name", "code", "owner_username", "owner_name", "owner_phone", "is_active", "created_at"]
    list_filter = ["is_active"]
    search_fields = ["name", "code", "owner_username", "owner_name", "owner_phone"]
    actions = ["block", "unblock"]

    def get_readonly_fields(self, request, obj=None):
        return ["code", "owner_username", "schema_name", "created_at"] if obj else []

    def get_fields(self, request, obj=None):
        fields = ["code", "name", "owner_username", "owner_password", "owner_name", "owner_phone", "is_active", "note"]
        return fields + ["schema_name", "created_at"] if obj else fields + ["demo"]

    def save_model(self, request, obj, form, change):
        password = form.cleaned_data.get("owner_password")
        if change:
            obj.save()
            if password:
                set_owner_password(obj, password)
                messages.success(request, f"{obj.owner_username} paroli yangilandi.")
        else:
            # Tekshiruvlar formada o'tgan; bu yerda sxema yaratiladi va jadvallar quriladi (bir necha soniya)
            provision_shop(obj, owner_password=password, demo=form.cleaned_data.get("demo", False))
            messages.success(request, f"Do'kon ochildi. Kirish: login {obj.owner_username} va berilgan parol.")

    def has_delete_permission(self, request, obj=None):
        return False  # ma'lumot yo'qolmasin: o'chirish o'rniga bloklang

    @admin.action(description="Bloklash (kira olmaydi)")
    def block(self, request, queryset):
        queryset.update(is_active=False)

    @admin.action(description="Blokdan chiqarish")
    def unblock(self, request, queryset):
        queryset.update(is_active=True)


@admin.register(ShopAccount)
class ShopAccountAdmin(admin.ModelAdmin):
    list_display = ["username", "shop", "user_id"]
    search_fields = ["username", "shop__code", "shop__name"]
    list_select_related = ["shop"]

    def has_add_permission(self, request):
        return False

    def has_change_permission(self, request, obj=None):
        return False

    def has_delete_permission(self, request, obj=None):
        return False
