# POS — do'kon / market uchun kassa tizimi

| Qism | Papka | Texnologiya |
|---|---|---|
| Talablar va ma'lumotlar modeli | [`docs/`](docs/talablar-va-modellar.md) | — |
| Backend (API) | [`backend/`](backend/README.md) | Django 5.2, DRF, JWT, PostgreSQL |
| Web admin panel | [`admin/`](admin/README.md) | React, TypeScript, Vite, Ant Design |

## Ishga tushirish (lokal)

1. Backend (1-terminal):
   ```powershell
   cd backend
   .venv\Scripts\python manage.py runserver 8000
   ```
2. Admin panel (2-terminal):
   ```powershell
   cd admin
   npm run dev
   ```
3. Brauzerda `http://localhost:5173` ni oching. Login va parol `backend/.env` faylida (`SEED_ADMIN_USERNAME`, `SEED_ADMIN_PASSWORD`).

Birinchi marta o'rnatish bo'yicha batafsil ma'lumot `backend/README.md` va `admin/README.md` fayllarida.

## Kassa ekrani (POS)

`http://localhost:5173/pos` — kassir uchun to'liq ekranli sotuv oynasi (admin panel sarlavhasidagi **Kassa (POS)** tugmasi orqali ham ochiladi). `sale.create` ruxsati kerak.
Faqat sotuv ruxsatlari bor foydalanuvchi (masalan, standart **Kassir** roli) tizimga kirganda to'g'ridan-to'g'ri shu ekranga tushadi; boshqaruv ruxsatlari borlar (Admin, Menejer) — admin panel bosh sahifasiga.
Demo kassir va chegirmani tasdiqlash PIN-kodi `backend/.env` dagi `SEED_CASHIER_*`, `SEED_ADMIN_PIN` orqali `manage.py seed` bilan yaratiladi.

- Kassa tanlanadi (bitta bo'lsa avtomatik), smena ochiladi yoki boshqa kassirdan qabul qilinadi.
- Shtrix-kod skaneri klaviatura kabi ishlaydi: kod + Enter. Tarozi shtrix-kodi (masalan `21` + PLU + og'irlik) og'irlik bilan qo'shiladi; markirovkali tovar uchun DataMatrix kodlarini skanerlash oynasi ochiladi.
- Narx, aksiya va chegirmalar backenddan jonli hisoblanadi; limitdan oshgan chegirma uchun menejer/admin PIN bilan tasdiqlaydi.
- To'lov: aralash (naqd + karta + Click/Payme), qaytim, to'lanmagan qoldiq — mijoz tanlangan bo'lsa nasiya.
- 80 mm chek chop etish, chek bo'yicha qaytarish, kassaga kirim/chiqim, mijoz qarzini qabul qilish, X-hisobot, smenani yopish (Z-hisobot).
- Savat brauzerda smena bo'yicha saqlanadi — sahifa yangilansa ham yo'qolmaydi.

| Tugma | Amal |
|---|---|
| F2 | Tovar qidirish |
| F4 | Mijoz tanlash |
| F8 | Qaytarish |
| F9 | To'lash |
| Del | Tanlangan qatorni o'chirish |
