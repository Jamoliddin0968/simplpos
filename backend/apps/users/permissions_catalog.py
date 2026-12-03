"""Ruxsatlar ro'yxati (docs/talablar-va-modellar.md, 5-bo'lim)."""

PERMISSIONS: list[tuple[str, str, str]] = [
    # (code, name, group)
    ("product.view", "Tovarlarni ko'rish", "Katalog"),
    ("product.manage", "Tovarlarni boshqarish", "Katalog"),
    ("price.change", "Narxni o'zgartirish", "Katalog"),
    ("category.manage", "Kategoriya va birliklarni boshqarish", "Katalog"),
    ("sale.create", "Sotuv qilish", "Sotuv"),
    ("sale.discount", "Chegirma berish (limit doirasida)", "Sotuv"),
    ("sale.discount_unlimited", "Limitdan oshgan chegirmani tasdiqlash", "Sotuv"),
    ("sale.cancel", "Chekni bekor qilish", "Sotuv"),
    ("sale.return", "Qaytarish", "Sotuv"),
    ("sale.debt", "Nasiya berish", "Sotuv"),
    ("sale.view_all", "Barcha cheklarni ko'rish", "Sotuv"),
    ("promotion.manage", "Aksiyalarni boshqarish", "Sotuv"),
    ("shift.open", "Smena ochish", "Kassa"),
    ("shift.close", "Smena yopish", "Kassa"),
    ("cash.operation", "Kassa kirim/chiqim", "Kassa"),
    ("expense.create", "Xarajat yozish", "Kassa"),
    ("expense.manage", "Xarajatlarni boshqarish", "Kassa"),
    ("cashbox.manage", "Kassa va to'lov usullarini sozlash", "Kassa"),
    ("customer.manage", "Mijozlarni boshqarish", "Mijoz"),
    ("customer.payment", "Mijozdan qarz to'lovini qabul qilish", "Mijoz"),
    ("debt.limit_override", "Qarz limitidan oshirish", "Mijoz"),
    ("supplier.manage", "Ta'minotchilarni boshqarish", "Ta'minot"),
    ("purchase.create", "Kirim yaratish", "Ta'minot"),
    ("purchase.receive", "Kirimni qabul qilish", "Ta'minot"),
    ("supplier.payment", "Ta'minotchiga to'lov", "Ta'minot"),
    ("supplier.return", "Ta'minotchiga qaytarish", "Ta'minot"),
    ("inventory.manage", "Inventarizatsiya", "Ombor"),
    ("write_off.create", "Hisobdan chiqarish yaratish", "Ombor"),
    ("write_off.approve", "Hisobdan chiqarishni tasdiqlash", "Ombor"),
    ("stock.view_cost", "Tannarxni ko'rish", "Ombor"),
    ("report.sales", "Sotuv hisobotlari", "Hisobot"),
    ("report.profit", "Foyda hisobotlari", "Hisobot"),
    ("report.stock", "Ombor hisobotlari", "Hisobot"),
    ("report.cashier", "Kassir hisobotlari", "Hisobot"),
    ("user.manage", "Foydalanuvchilarni boshqarish", "Tizim"),
    ("role.manage", "Rollarni boshqarish", "Tizim"),
    ("settings.manage", "Sozlamalar", "Tizim"),
    ("audit.view", "Audit jurnalini ko'rish", "Tizim"),
]

ALL_CODES = [p[0] for p in PERMISSIONS]

DEFAULT_ROLES: dict[str, dict] = {
    "Admin": {"max_discount_percent": 100, "codes": ALL_CODES},
    "Menejer": {
        "max_discount_percent": 30,
        "codes": [c for c in ALL_CODES if c not in {"user.manage", "role.manage", "settings.manage"}],
    },
    "Kassir": {
        "max_discount_percent": 5,
        "codes": [
            "product.view",
            "sale.create",
            "sale.discount",
            "sale.debt",
            "shift.open",
            "shift.close",
            "cash.operation",
            "customer.payment",
        ],
    },
}
