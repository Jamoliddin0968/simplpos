# POS — Admin panel

React 18 + TypeScript + Vite + Ant Design asosidagi boshqaruv paneli.

## O'rnatish

```bash
cd admin
npm install
cp .env.example .env   # kerak bo'lsa VITE_API_URL ni o'zgartiring
```

`.env`:

```
VITE_API_URL=http://localhost:8000/api/v1
```

## Ishga tushirish (dev)

Avval backendni ishga tushiring (`backend/` papkasida):

```bash
.venv/Scripts/python manage.py runserver 8000
```

So'ng admin panelni:

```bash
npm run dev
```

Panel http://localhost:5173 manzilida ochiladi (backend CORS shu manzilga ruxsat beradi).
Kirish uchun backend `.env` dagi `SEED_ADMIN_USERNAME` / `SEED_ADMIN_PASSWORD` dan foydalaning.

## Build

```bash
npm run build      # tsc tekshiruvi + vite build -> dist/
npm run preview    # tayyor buildni ko'rish
```
