# POS backend (Django + DRF)

Ma'lumotlar modeli va biznes qoidalari: [`../docs/talablar-va-modellar.md`](../docs/talablar-va-modellar.md).

## O'rnatish

```powershell
cd backend
uv venv --python 3.12 .venv
uv pip install --python .venv -r requirements-dev.txt   # ishga tushirish + pytest
copy .env.example .env      # kerak bo'lsa DATABASE_URL ni PostgreSQL ga o'zgartiring
.venv\Scripts\python manage.py migrate
.venv\Scripts\python manage.py seed            # ruxsatlar, rollar, birliklar, to'lov usullari, kassa, admin (.env dagi SEED_ADMIN_*)
.venv\Scripts\python manage.py seed --demo     # ixtiyoriy: demo tovarlar, mijozlar, ta'minotchilar
.venv\Scripts\python manage.py runserver 8000
```

- API: `http://localhost:8000/api/v1/`
- Swagger: `http://localhost:8000/api/docs/`
- Django admin (texnik): `http://localhost:8000/admin/`

Serverni ishga tushirish uchun `SECRET_KEY` majburiy. Production muhitida mustaqil tasodifiy kalit belgilang. `.env.example` dagi qiymat lokal ishga tushirish uchun.

## Testlar

```powershell
.venv\Scripts\python -m pytest
```

## Tuzilma

| App | Nima bor |
|---|---|
| `core` | Do'kon sozlamalari, hujjat raqamlari, audit jurnali, hisobotlar, `seed` buyrug'i |
| `users` | Foydalanuvchi, rol, ruxsatlar (`permissions_catalog.py`), JWT login, PIN |
| `catalog` | Kategoriya, birlik, tovar, qadoq, shtrix-kod, narx turlari/pog'onalari, narx tarixi, tarozi formati |
| `inventory` | Partiyalar (FEFO), qoldiq jurnali, inventarizatsiya, hisobdan chiqarish |
| `cashbox` | Kassa, to'lov usullari, smena (kassir almashishi, X/Z), kassa operatsiyalari, xarajatlar |
| `promotions` | Aksiyalar: foiz, summa, N+M, chek summasi, komplekt |
| `sales` | Chek, to'lovlar, markirovka, qaytarish, fiskal chek (integratsiya keyin) |
| `customers` | Mijoz, nasiya to'lovi (FIFO), akt-sverka jurnali, eslatmalar |
| `suppliers` | Ta'minotchi, kirim, to'lov, qaytarish, akt-sverka jurnali |

Biznes logika `apps/*/services.py` da, API `apps/*/api.py` da. Har bir pul/qoldiq o'zgarishi bitta tranzaksiyada jurnal bilan birga yoziladi.

## Ruxsatlar

Har bir viewset'da `required_perms` lug'ati bor: `{"read": ..., "write": ..., "<action>": ...}`. Kodlar ro'yxati — `apps/users/permissions_catalog.py`. Superuser hamma narsaga ruxsatga ega.

Sukut bo'yicha yopiq: `required_perms` yozilmagan yoki so'rovga mos kalit topilmagan view 403 qaytaradi. Faqat autentifikatsiya yetarli bo'lgan amal uchun qiymatni `AUTHENTICATED` (`apps.users.permissions`) qiling, masalan `{"read": AUTHENTICATED, "write": "cashbox.manage"}`.

Chegirmani tasdiqlovchi PIN noto'g'ri 5 marta kiritilsa, o'sha tasdiqlovchi 15 daqiqaga bloklanadi. Hisoblagich Django keshida: bir nechta gunicorn worker bo'lsa `CACHE_URL` bilan umumiy kesh bering (docker-compose'da `filecache:///tmp/pos-cache`).

## Nasiya eslatmalari (Telegram / SMS)

`apps/customers/notifications.py` xabarlarni `NotificationLog` ga yozadi va yuboradi:

- **Qarz eslatmasi** — chek muddatiga `Do'kon sozlamalari → debt_reminder_days_before` kun qolganda.
- **Muddati o'tgan qarz** — muddat o'tgach, har `overdue_reminder_interval_days` kunda bir marta (xato bilan tugagani ertasi kuni qayta urinadi).
- **To'lov qabul qilindi** — `POST /api/v1/customers/{id}/pay/` dan keyin (tranzaksiya commit bo'lgach) navbatga qo'yiladi.

Kanal: mijozda `telegram_chat_id` bo'lsa va bot sozlangan bo'lsa — Telegram, aks holda `sms_enabled` + telefon bo'lsa — SMS (Eskiz.uz). Sozlanmagan kanal uchun xabar navbatga qo'yilmaydi. Bir kunda bitta chek/tur/kanal uchun xabar takrorlanmaydi.

```powershell
# .env: TELEGRAM_BOT_TOKEN, ESKIZ_EMAIL, ESKIZ_PASSWORD, ESKIZ_FROM (sukut 4546)
.venv\Scripts\python manage.py send_debt_reminders               # navbatga qo'yish + yuborish (barcha faol do'konlar)
.venv\Scripts\python manage.py send_debt_reminders --shop baraka # bitta do'kon
.venv\Scripts\python manage.py send_debt_reminders --queue-only  # faqat navbatga qo'yish
```

Serverda `docker-compose.yml` dagi `reminders` servisi buyruqni har soatda ishga tushiradi. Eskiz'da SMS matn shablonlari moderatsiyadan o'tgan bo'lishi kerak; `4546` jo'natuvchisi faqat test uchun. Yuborish natijasi — `GET /api/v1/notifications/` (holat, xato matni).
