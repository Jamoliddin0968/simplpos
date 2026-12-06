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
3. Brauzerda `http://localhost:5173` ni oching va do'kon login/paroli bilan kiring (pastga qarang).

Birinchi marta o'rnatish bo'yicha batafsil ma'lumot `backend/README.md` va `admin/README.md` fayllarida.

## Ko'p do'kon (bitta server, bitta domen)

Har bir mijoz (do'kon) — alohida PostgreSQL **sxemasi** (`shop_<kod>`): tovarlar, qoldiq, sotuvlar, mijozlar va xodimlar
boshqa do'konlarga ko'rinmaydi. Mijoz faqat **login va parol** bilan kiradi — tizim login qaysi do'konniki ekanini
o'zi aniqlaydi (loginlar butun platformada unikal). Kod: [`backend/apps/shops/`](backend/apps/shops/).

| Qism | Qayerda |
|---|---|
| Do'konlar ro'yxati, loginlar katalogi, platforma adminlari | `public` sxema, panel: `/admin/` |
| Bitta do'konning barcha ma'lumotlari | `shop_<kod>` sxema, panel: asosiy sayt |

**Yangi do'kon ochish** (sxema, jadvallar, rollar, to'lov usullari va egasi — Admin):
```powershell
.venv\Scripts\python manage.py create_shop --code baraka --name "Baraka market" --owner-username baraka --owner-password "..." --owner-name "Ali Valiyev" --phone "+998..."
```
yoki platforma panelida: `/admin/` → Do'konlar → Qo'shish. Egasi o'z do'koniga kirib xodimlarini (kassir, menejer) o'zi qo'shadi.
`--demo` — demo tovarlar bilan.

- **Bloklash:** `/admin/` → Do'konlar → belgilang → "Bloklash" (xodimlar kira olmaydi, ma'lumot saqlanadi). O'chirish yo'q.
- **Egasining parolini tiklash:** do'konni oching → "Egasining paroli" maydoniga yangisini yozing → Saqlash.
- **Platforma admini** (faqat `/admin/` uchun): `manage.py createsuperuser` yoki `manage.py seed --admin-password ...`.
- **Yangilashdan keyin** `migrate` o'rniga: `manage.py migrate_shops` (public + barcha do'konlar).
- **Eski bazani o'tkazish** (ko'p do'kon rejimidan oldingi ma'lumotlar `public` da qolgan bo'lsa, masalan lokal baza):
  zaxira oling, keyin `manage.py adopt_public --code demo --owner-username admin` — mavjud ma'lumot `demo` do'koniga aylanadi.
- Rejim `MULTI_SHOP` bilan yoqiladi (sukut: `False` — bitta do'kon, masalan Windows lokal o'rnatma; `docker-compose.yml` da `True`). SQLite'da doim bitta do'kon.

Lokal sinov: `demo` do'koni — `backend/.env` dagi `SEED_ADMIN_USERNAME` / `SEED_ADMIN_PASSWORD`;
`nur` do'koni — `nur_admin` / `DEMO_SHOP2_PASSWORD`. Platforma paneli `http://localhost:8000/admin/` (xuddi shu admin).

## Serverga joylash (VPS)

Kerak: Linux VPS (Docker + Docker Compose), domen (A yozuvi server IP siga qaratilgan), 80/443 portlar ochiq.

1. Kodni serverga oling va sozlamalarni yozing:
   ```bash
   git clone https://github.com/Jamoliddin0968/simplpos.git && cd simplpos
   cp deploy/.env.example .env      # DOMAIN, SECRET_KEY (uzun tasodifiy), POSTGRES_PASSWORD
   docker compose up -d --build
   ```
   Caddy HTTPS sertifikatini avtomatik oladi. Backend ishga tushganda `migrate_shops` o'zi bajariladi.
2. Platforma admini va birinchi do'kon:
   ```bash
   docker compose exec backend python manage.py createsuperuser
   docker compose exec backend python manage.py create_shop --code baraka --name "Baraka market" --owner-username baraka --owner-password "..."
   ```
3. Yangilash: `git pull && docker compose up -d --build`.

**Zaxira nusxa:** `backup` xizmati har 24 soatda butun bazani `./backups/pos-YYYYMMDD-HHMM.sql.gz` ga yozadi (14 kun saqlanadi).
Nusxalarni serverdan tashqariga ham ko'chirib turing.
- Bitta do'konni alohida eksport: `docker compose exec db pg_dump -U pos -n shop_baraka pos > baraka.sql`
- To'liq tiklash (bo'sh bazaga): `gunzip -c backups/pos-....sql.gz | docker compose exec -T db psql -U pos pos`

## Kassa ekrani (POS)

`http://localhost:5173/pos` — kassir uchun to'liq ekranli sotuv oynasi (admin panel sarlavhasidagi **Kassaga o'tish** tugmasi orqali ham ochiladi). `sale.create` ruxsati kerak.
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
