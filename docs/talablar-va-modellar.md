# POS (do'kon / market) — talablar va ma'lumotlar modeli

> Versiya 2 — talablar savol-javob orqali aniqlandi (2026-12-02).
> Bu hujjat texnologiyaga bog'liq emas. Turlar umumiy yozilgan va keyin Django, FastAPI, Prisma yoki boshqa stekka o'tkaziladi.

---

## 0. Qabul qilingan qarorlar

| Bo'lim | Qaror |
|---|---|
| Biznes | Bitta do'kon/market, bir nechta kassa. Filiallar yo'q |
| Valyuta | Faqat so'm. Aralash to'lov: naqd + karta + Click/Payme. To'lanmagan qismi nasiyaga yoziladi |
| Qadoq | Bitta tovar bir nechta qadoqda sotiladi (dona, blok, yashik). Har bir qadoqning o'z shtrix-kodi va narxi bor. Qoldiq asosiy birlikda yuritiladi |
| Partiya | Har bir kirim alohida partiya bo'ladi va yaroqlilik muddatiga ega. Sotuvda tovar **FEFO** bo'yicha ayriladi (avval muddati eng yaqin partiya) |
| Tarozi | Tarozi shtrix-kodi o'qiladi: prefiks + PLU + og'irlik |
| Narx | Narx turlari bor (chakana, optom). Optom narx mijoz turiga bog'lanadi, bundan tashqari miqdor pog'onalari ham bor. Narx o'zgarishi tarixi saqlanadi |
| Chegirma | Kassir o'z rolining limitigacha chegirma bera oladi. Limitdan oshsa, menejer/admin tasdiqlaydi |
| Aksiyalar | % yoki summa chegirma, "N ta olsang M ta tekin", chek summasiga chegirma, komplekt narx |
| Fiskal chek | Modellar hozir tayyorlanadi (MXIK, QQS, markirovka, fiskal belgi). Soliq integratsiyasi keyin qilinadi, chunki hozircha soliqdan kalit olinmagan |
| Qaytarish | Faqat chek bo'yicha |
| Nasiya | To'lov muddati, qarz limiti, SMS/Telegram eslatma, akt-sverka. Mijozning to'lovi avval eng eski qarzni yopadi (FIFO) |
| Ta'minot | Ta'minotchilar, kirim, ta'minotchiga to'lov va ta'minotchiga qaytarish |
| Ombor | Inventarizatsiya hujjati va hisobdan chiqarish hujjati |
| Smena | Smena kassaga bog'lanadi. Kassada bir vaqtda bitta kassir ishlaydi, lekin smena ichida kassirlar almashishi mumkin. Smena yopilganda barcha to'lov turlari solishtiriladi. X/Z hisobot bor |
| Xarajatlar | Xarajat kategoriyalari bilan yuritiladi, shu sababli sof foyda hisoblanadi |
| Ruxsatlar | Moslashuvchan: admin har bir rolga ruxsatlarni o'zi belgilaydi. Audit jurnali yuritiladi |
| Hisobotlar | Foyda, kassir bo'yicha sotuv, ABC / eng ko'p sotilgan tovarlar, qoldiq / kam qolgan / muddati yaqin tovarlar |

---

## 1. Funksional talablar

### 1.1. Foydalanuvchilar va xavfsizlik
- Foydalanuvchi login/parol bilan kiradi. Kassa uchun tezkor kirish va menejer tasdig'i **PIN-kod** bilan bo'ladi.
- Rollarni admin yaratadi va har bir rolga ruxsatlar to'plami beriladi (5-bo'limdagi ro'yxatdan).
- Har bir rolda chegirma limiti bor (`max_discount_percent`).
- Muhim amallar audit jurnaliga yoziladi: narx o'zgarishi, chekni bekor qilish, qaytarish, chegirmani tasdiqlash, qoldiqni o'zgartirish, kirish/chiqish.

### 1.2. Katalog
- Kategoriyalar ichma-ich bo'ladi.
- Tovarning asosiy birligi bo'ladi (dona, kg, l) va unga bir nechta qadoq qo'shiladi (masalan, blok = 10 dona).
- Har bir qadoqqa bir nechta shtrix-kod biriktirish mumkin.
- Narx qadoq × narx turi × minimal miqdor kesimida beriladi.
- Tarozida tortiladigan tovarda PLU kodi bo'ladi. Tarozi shtrix-kodi formati sozlanadi.
- Fiskal ma'lumotlar: MXIK (IKPU) kodi, qadoq kodi, QQS foizi, markirovka talab qilinishi.

### 1.3. Sotuv
- Tovar chekka shtrix-kod, tarozi shtrix-kodi, PLU yoki qidiruv orqali qo'shiladi.
- Narx avtomatik tanlanadi: mijozning narx turi va miqdor pog'onasi hisobga olinadi.
- Aksiyalar avtomatik qo'llanadi. Qo'lda chegirma berilganda rol limiti tekshiriladi, limitdan oshsa menejer PIN bilan tasdiqlaydi.
- Markirovkalangan tovarda (sigaret, alkogol, suv va h.k.) DataMatrix kodi skanerlanadi.
- Aralash to'lov qilinadi. Naqd to'lovda qaytim hisoblanadi. Karta/Click to'lovida tranzaksiya raqami saqlanadi.
- To'lanmagan qism nasiyaga yoziladi. Buning uchun mijoz tanlangan bo'lishi, limit tekshirilishi va to'lov muddati ko'rsatilishi kerak.
- Chekni bekor qilish faqat o'sha ochiq smenada va ruxsat bilan mumkin.

### 1.4. Qaytarish
- Faqat chek raqami bo'yicha qilinadi, to'liq yoki qisman.
- Qaytgan tovar o'zi sotilgan partiyaga qaytadi.
- Agar chek nasiya bo'lgan bo'lsa, summa avval o'sha chekning qarzidan ayriladi. Qolgan qismi pul bilan qaytariladi.

### 1.5. Mijoz va nasiya
- Mijoz kartochkasida narx turi (chakana/optom), qarz limiti, standart nasiya muddati va Telegram/SMS sozlamasi bo'ladi.
- Mijoz qarzni bo'lib to'laydi. To'lov FIFO bo'yicha eng eski nasiya cheklariga taqsimlanadi.
- Muddati o'tgan qarzlar ro'yxati chiqariladi. Muddatdan N kun oldin va muddat o'tgandan keyin avtomatik eslatma yuboriladi.
- Akt-sverka: tanlangan davr uchun boshlang'ich qoldiq, harakatlar va yakuniy qoldiq.

### 1.6. Ta'minot
- Kirim (faktura) qoralama sifatida tuziladi va keyin qabul qilinadi. Qabul qilinganda har bir qatordan partiya yaratiladi (partiya raqami va muddati bilan).
- Kirimda yangi chakana narx o'rnatish mumkin. Bu o'zgarish narx tarixiga yoziladi.
- Ta'minotchiga to'lov aniq fakturaga bog'lanadi yoki umumiy bo'ladi. To'lov kassa naqdidan bo'lsa, u smenaga bog'lanadi.
- Ta'minotchiga qaytarishda tovar aniq partiyadan chiqadi va ta'minotchiga bo'lgan qarz kamayadi.
- Ta'minotchi bo'yicha akt-sverka.

### 1.7. Ombor
- Qoldiq partiyalar bo'yicha yuritiladi. Har bir harakat jurnalga yoziladi.
- Inventarizatsiya hujjati to'liq yoki kategoriya bo'yicha tuziladi. Unda kutilgan va haqiqiy qoldiq, kamomad/ortiqcha summasi hamda javobgar xodim ko'rsatiladi.
- Hisobdan chiqarish hujjati sabab bilan tuziladi (muddati o'tgan, buzilgan, yo'qolgan, ichki ehtiyoj) va tasdiqlanadi.
- Kam qolgan (`min_stock`) va muddati yaqin (`expiry_warning_days`) tovarlar haqida ogohlantiriladi.

### 1.8. Kassa, smena, xarajatlar
- Smena kassada ochiladi va boshlang'ich naqd kiritiladi. Kassir almashganda almashish vaqti yoziladi, xohlasa naqd ham sanaladi.
- X-hisobot smena davomida istalgan payt chiqariladi (saqlanmaydi). Z-hisobot smena yopilganda chiqadi va tartib raqami bilan saqlanadi.
- Smena yopilganda **har bir to'lov usuli** bo'yicha kutilgan va haqiqiy summa (naqd sanalgan, karta/Click esa terminal hisobotidan) hamda farq kiritiladi.
- Kassaga pul qo'yish va kassadan olish (inkassatsiya, maydalash) yoziladi.
- Xarajatlar kategoriya bilan yoziladi. Kassadan to'langan xarajat smenaning naqdini kamaytiradi.

---

## 2. Biznes qoidalari

1. **Sotuv faqat ochiq smenada** amalga oshadi. Bitta kassada bir vaqtda faqat bitta ochiq smena va unda bitta faol kassir bo'ladi.
2. **Kirimsiz sotish mumkin.** Sotuvda qoldiq yetmasa, yetishmagan qism partiyaga manfiy bo'lib yoziladi (avval ochiq manfiy partiya, bo'lmasa oxirgi partiya, tovar umuman kirim qilinmagan bo'lsa `last_cost_price` bilan yangi `Batch(source=no_receipt)`). Qoldiqni oshiradigan hujjat (kirim, chekni bekor qilish, qaytarish) oxirida manfiy partiyalar musbat partiyalar hisobidan FEFO tartibida yopiladi (`StockMovement(negative_settle)`, umumiy qoldiq o'zgarmaydi). Shuning uchun bir tovarda manfiy va musbat partiya yonma-yon qolmaydi. Hisobdan chiqarish va ta'minotchiga qaytarish esa faqat tanlangan partiyada bor miqdor doirasida bajariladi. Kirimsiz sotuv tannarxi taxminiy bo'lib, keyingi kirim bilan tuzatilmaydi.
3. **FEFO:** sotuvda partiyalar `expiry_date ASC (null oxirida), received_at ASC` tartibida ayriladi. Bitta chek qatori bir nechta partiyadan olinishi mumkin (`SaleItemBatch`).
4. **Tannarx partiyadan olinadi.** `SaleItem.cost_amount = Σ (partiyadan olingan miqdor × partiya tannarxi)`. Foyda shu qiymat bo'yicha hisoblanadi.
5. **Miqdor:** chekda qadoq birligida (`quantity`) saqlanadi, ombor esa asosiy birlikda (`base_quantity = quantity × ratio`) yuritiladi.
6. **Narxni aniqlash:** qadoq + mijozning narx turi (mijoz bo'lmasa standart narx turi) bo'yicha `min_quantity ≤ miqdor` shartiga mos eng katta pog'ona tanlanadi. Optom narx topilmasa, chakana narx olinadi.
7. **Snapshot:** chek qatori sotuv paytidagi narx, tannarx, MXIK, QQS va qadoq nisbatini o'zida saqlaydi. Keyingi o'zgarishlar eski cheklarga ta'sir qilmaydi.
8. **Chegirma:** qatorning yoki chekning chegirma foizi kassir rolining `max_discount_percent` qiymatidan oshsa, `discount_approved_by` majburiy bo'ladi va tasdiqlovchida `sale.discount_unlimited` ruxsati bo'lishi kerak.
9. **Aksiyalar** bir qatorga bittadan qo'llanadi. Bir nechta aksiya mos kelsa, mijozga eng foydalisi tanlanadi. Chek summasiga chegirma qatorlardagi aksiyalardan keyin hisoblanadi.
10. **Yakunlangan chek tahrirlanmaydi.** Uni faqat qaytarish yoki bekor qilish mumkin. Bekor qilish faqat chek sotilgan smena ochiq bo'lsa, chekka qaytarish bo'lmagan bo'lsa va nasiyasiga to'lov taqsimlanmagan bo'lsa ruxsat etiladi.
11. **Qaytarish:** jami qaytarilgan miqdor sotilgan miqdordan oshmaydi. Summa sotuv narxi va chegirma ulushi bilan proporsional hisoblanadi.
12. **Nasiya:** `debt_amount > 0` bo'lsa `customer_id` majburiy. Bundan tashqari `customer.debt_balance + debt_amount ≤ debt_limit` bo'lishi kerak (limit `null` bo'lsa cheklov yo'q). Limitdan oshirish uchun `debt.limit_override` ruxsati kerak.
13. **Keshlangan qiymatlar** (`Stock.quantity`, `BatchStock.quantity`, `Customer.debt_balance`, `Supplier.debt_balance`, `Sale.debt_paid_amount`) har doim jurnal yozuvi bilan bitta tranzaksiyada yangilanadi. Bir vaqtda ishlash uchun qatorlar bloklanadi (`SELECT ... FOR UPDATE`).
14. **Hujjatlar o'chirilmaydi.** Ular `cancelled` holatiga o'tkaziladi. Ma'lumotnomalar (tovar, mijoz, foydalanuvchi) esa `is_active = false` qilinadi.
15. **Pul:** `decimal(14,2)`. **Miqdor:** `decimal(12,3)`. **Foiz:** `decimal(5,2)`. `float` ishlatilmaydi.
16. **Hujjat raqamlari** `DocumentSequence` orqali ketma-ket beriladi (masalan, `S-000123`, `K-000045`).

---

## 3. ER diagrammalar

### 3.1. Katalog va ombor

```mermaid
erDiagram
    Category ||--o{ Category : parent
    Category ||--o{ Product : ""
    Unit ||--o{ Product : "asosiy birlik"
    Product ||--|{ ProductPackage : "qadoqlar"
    ProductPackage ||--o{ ProductBarcode : ""
    ProductPackage ||--o{ ProductPrice : ""
    PriceType ||--o{ ProductPrice : ""
    ProductPrice ||--o{ PriceHistory : ""
    Product ||--o{ Batch : "partiyalar"
    Batch ||--o{ StockMovement : ""
    Inventory ||--|{ InventoryItem : ""
    WriteOff ||--|{ WriteOffItem : ""
    Batch ||--o{ WriteOffItem : ""
    Batch ||--o{ InventoryItem : ""
```

### 3.2. Sotuv va kassa

```mermaid
erDiagram
    CashRegister ||--o{ Shift : ""
    Shift ||--|{ ShiftCashier : "kassir almashishi"
    Shift ||--o{ ShiftClosing : "to'lov turi bo'yicha"
    Shift ||--o{ CashOperation : ""
    Shift ||--o{ Expense : ""
    Shift ||--o{ Sale : ""
    Sale ||--|{ SaleItem : ""
    SaleItem ||--|{ SaleItemBatch : "FEFO"
    Batch ||--o{ SaleItemBatch : ""
    SaleItem ||--o{ SaleItemMarking : ""
    Sale ||--o{ SalePayment : ""
    PaymentMethod ||--o{ SalePayment : ""
    Sale ||--o{ SaleReturn : ""
    SaleReturn ||--|{ SaleReturnItem : ""
    SaleItem ||--o{ SaleReturnItem : ""
    Sale ||--o{ FiscalReceipt : ""
    SaleReturn ||--o{ FiscalReceipt : ""
    Promotion ||--o{ PromotionItem : ""
    Promotion ||--o{ SaleItem : ""
```

### 3.3. Nasiya va ta'minot

```mermaid
erDiagram
    Customer ||--o{ Sale : "nasiya"
    Customer ||--o{ CustomerPayment : ""
    CustomerPayment ||--|{ DebtAllocation : "FIFO"
    Sale ||--o{ DebtAllocation : ""
    Customer ||--o{ CustomerTransaction : "akt-sverka"
    Customer ||--o{ NotificationLog : ""
    Supplier ||--o{ Purchase : ""
    Purchase ||--|{ PurchaseItem : ""
    PurchaseItem ||--o| Batch : "yaratadi"
    Supplier ||--o{ SupplierPayment : ""
    Supplier ||--o{ SupplierReturn : ""
    SupplierReturn ||--|{ SupplierReturnItem : ""
    Supplier ||--o{ SupplierTransaction : "akt-sverka"
```

---

## 4. Modellar

Har bir jadvalda `id` (PK) va `created_at` bor, o'zgaradigan jadvallarda `updated_at` ham bor. Ular quyida alohida yozilmagan.
Yozuv shakli: `FK → X` tashqi kalitni bildiradi, `null` maydon ixtiyoriyligini bildiradi, `enum` belgilangan qiymatlar ro'yxatini bildiradi.

### 4.1. Tizim, foydalanuvchilar, ruxsatlar

**Store** — do'kon sozlamalari (bitta yozuv)

| Maydon | Turi | Izoh |
|---|---|---|
| name | string(150) | Chekdagi nom |
| legal_name | string(255), null | Yuridik nomi |
| inn | string(20), null | STIR |
| is_vat_payer | bool | QQS to'lovchimi |
| address, phone | string, null | |
| receipt_header, receipt_footer | text, null | |
| expiry_warning_days | int, default 30 | Muddatiga shuncha kun qolganda ogohlantirish |
| debt_reminder_days_before | int, default 1 | Nasiya muddatidan shuncha kun oldin eslatma |
| overdue_reminder_interval_days | int, default 3 | Muddat o'tgandan keyin necha kunda bir takroriy eslatma |

**Role**

| Maydon | Turi | Izoh |
|---|---|---|
| name | string(50), unique | "Admin", "Menejer", "Kassir" |
| max_discount_percent | decimal(5,2), default 0 | Tasdiqsiz beriladigan maksimal chegirma |
| is_system | bool | Tizim rolini o'chirib bo'lmaydi |

**Permission** — ruxsatlar ro'yxati (kodda seed qilinadi, 5-bo'limga qarang)

| Maydon | Turi | Izoh |
|---|---|---|
| code | string(64), unique | `sale.cancel` |
| name | string(150) | "Chekni bekor qilish" |
| group | string(50) | "Sotuv" |

**RolePermission** — `role_id` FK → Role, `permission_id` FK → Permission; unique(role_id, permission_id)

**User**

| Maydon | Turi | Izoh |
|---|---|---|
| full_name | string(150) | |
| username | string(50), unique | |
| phone | string(20), null | |
| password_hash | string | |
| pin_hash | string, null | Kassaga tezkor kirish va tasdiq uchun PIN |
| role_id | FK → Role | |
| is_active | bool | |
| last_login_at | datetime, null | |

**AuditLog** — faqat yoziladi

| Maydon | Turi | Izoh |
|---|---|---|
| user_id | FK → User, null | |
| action | string(50) | `create`, `update`, `cancel`, `approve_discount`, `login`... |
| entity_type | string(50) | `Product`, `Sale`... |
| entity_id | bigint, null | |
| old_values | json, null | |
| new_values | json, null | |
| cash_register_id | FK → CashRegister, null | |
| ip_address | string(45), null | |

**DocumentSequence**

| Maydon | Turi | Izoh |
|---|---|---|
| doc_type | string(30), unique | `sale`, `sale_return`, `purchase`, `inventory`... |
| prefix | string(10) | `S-`, `R-`, `K-` |
| next_number | bigint | |
| padding | int, default 6 | |

### 4.2. Katalog

**Category** — `name` string(100), `parent_id` FK → Category null, `is_active` bool

**Unit** — o'lchov birligi

| Maydon | Turi | Izoh |
|---|---|---|
| name | string(30) | "dona", "kilogramm", "litr" |
| short_name | string(10) | "dona", "kg", "l" |
| allow_fraction | bool | kg/l uchun `true` |

**Product**

| Maydon | Turi | Izoh |
|---|---|---|
| name | string(200) | |
| sku | string(50), unique, null | Ichki artikul |
| category_id | FK → Category, null | |
| unit_id | FK → Unit | Asosiy birlik, qoldiq shu birlikda yuritiladi |
| is_weighted | bool | Tarozida tortiladimi |
| plu_code | string(10), unique, null | Tarozi uchun PLU |
| track_expiry | bool | Yaroqlilik muddati kuzatiladimi (kirimda muddat majburiy bo'ladi) |
| requires_marking | bool | Sotuvda markirovka kodi skanerlanishi shartmi |
| ikpu_code | string(20), null | MXIK (IKPU) kodi — fiskal uchun |
| vat_percent | decimal(5,2), default 0 | QQS foizi |
| min_stock | decimal(12,3), default 0 | Asosiy birlikda |
| last_cost_price | decimal(14,2), default 0 | Asosiy birlik uchun oxirgi kirim narxi (ma'lumot uchun) |
| description | text, null | |
| is_active | bool | |

**ProductPackage** — qadoq

| Maydon | Turi | Izoh |
|---|---|---|
| product_id | FK → Product | |
| name | string(50) | "dona", "blok", "yashik" |
| ratio | decimal(12,3), > 0 | Asosiy birlikdagi miqdor (blok = 10) |
| is_base | bool | Har bir tovarda aynan bitta, `ratio = 1` |
| ikpu_package_code | string(20), null | Soliq qadoq kodi |
| is_active | bool | |

**ProductBarcode**

| Maydon | Turi | Izoh |
|---|---|---|
| package_id | FK → ProductPackage | |
| barcode | string(64), unique | |

**ScaleBarcodeFormat** — tarozi shtrix-kodi formati

| Maydon | Turi | Izoh |
|---|---|---|
| prefix | string(3), unique | Masalan "21" |
| plu_length | int | PLU uzunligi, masalan 5 |
| value_type | enum: `weight`, `price` | Kodda og'irlik yoki summa bo'lishi |
| value_length | int | Masalan 5 |
| divisor | int | 1000 bo'lsa gramm → kg |
| is_active | bool | |

**PriceType** — narx turi

| Maydon | Turi | Izoh |
|---|---|---|
| name | string(50), unique | "Chakana", "Optom" |
| is_default | bool | Aynan bittasi `true` (chakana) |

**ProductPrice**

| Maydon | Turi | Izoh |
|---|---|---|
| package_id | FK → ProductPackage | |
| price_type_id | FK → PriceType | |
| min_quantity | decimal(12,3), default 1 | Pog'ona boshlanishi (qadoq birligida) |
| price | decimal(14,2) | Bitta qadoq narxi |

Unique: (package_id, price_type_id, min_quantity).

**PriceHistory** — faqat yoziladi

| Maydon | Turi | Izoh |
|---|---|---|
| product_price_id | FK → ProductPrice | |
| old_price | decimal(14,2), null | Yangi narx bo'lsa `null` |
| new_price | decimal(14,2), null | Narx o'chirilsa `null` |
| source | enum: `manual`, `purchase` | |
| purchase_id | FK → Purchase, null | |
| changed_by | FK → User | |
| reason | string(255), null | |

### 4.3. Ombor

**Batch** — partiya

| Maydon | Turi | Izoh |
|---|---|---|
| product_id | FK → Product | |
| source | enum: `purchase`, `inventory_surplus`, `no_receipt` | `no_receipt` — kirim qilinmagan tovar sotilganda ochiladi |
| purchase_item_id | FK → PurchaseItem, null | |
| batch_number | string(50) | Berilmasa avtomatik: `P-000001`... |
| expiry_date | date, null | `track_expiry` bo'lsa majburiy |
| cost_price | decimal(14,2) | Asosiy birlik tannarxi |
| initial_quantity | decimal(12,3) | |
| received_at | datetime | |

Indeks: (product_id, expiry_date, received_at) — FEFO uchun.

**Stock** — tovarning umumiy qoldig'i (har tovar uchun bitta qator, tovar yaratilganda 0 bilan ochiladi)

| Maydon | Turi | Izoh |
|---|---|---|
| product_id | OneToOne → Product | |
| quantity | decimal(12,3) | Σ `BatchStock.quantity`; manfiy bo'lishi mumkin (kirimsiz sotuv) |

**BatchStock** — partiya qoldig'i (har partiya uchun bitta qator)

| Maydon | Turi | Izoh |
|---|---|---|
| batch_id | OneToOne → Batch | |
| product_id | FK → Product | Tovar bo'yicha tez qidirish uchun |
| quantity | decimal(12,3) | Faqat kirimsiz sotuvda manfiy bo'ladi |

`Stock` va `BatchStock` faqat `inventory.services._move()` orqali, `StockMovement` bilan bitta tranzaksiyada o'zgaradi.

**StockMovement** — qoldiq jurnali (faqat yoziladi)

| Maydon | Turi | Izoh |
|---|---|---|
| product_id | FK → Product | |
| batch_id | FK → Batch | |
| type | enum: `purchase`, `sale`, `sale_cancel`, `sale_return`, `supplier_return`, `inventory`, `write_off`, `negative_settle` | |
| status | enum: `done`, `cancelled` | Chek bekor qilinganda asl `sale` harakatlari `cancelled` bo'ladi |
| quantity | decimal(12,3) | Asosiy birlikda: musbat bo'lsa kirim, manfiy bo'lsa chiqim |
| balance_after | decimal(12,3) | Harakatdan keyin tovarning umumiy qoldig'i |
| cost_price | decimal(14,2) | Partiya tannarxi |
| document_type | string(30) | `sale`, `purchase`, `inventory`... |
| document_id | bigint | Hujjat ID |
| document_item_id | bigint, null | Hujjat qatori ID |
| user_id | FK → User | |

**Inventory** — inventarizatsiya

| Maydon | Turi | Izoh |
|---|---|---|
| number | string(30), unique | |
| status | enum: `draft`, `counting`, `completed`, `cancelled` | |
| category_id | FK → Category, null | `null` bo'lsa to'liq inventarizatsiya |
| responsible_user_id | FK → User | Kamomad uchun javobgar xodim |
| started_at | datetime, null | Kutilgan qoldiq shu paytda olinadi (snapshot) |
| completed_at | datetime, null | |
| shortage_amount | decimal(14,2), default 0 | Kamomad summasi (tannarxda) |
| surplus_amount | decimal(14,2), default 0 | Ortiqcha summasi |
| created_by | FK → User | |
| note | text, null | |

**InventoryItem**

| Maydon | Turi | Izoh |
|---|---|---|
| inventory_id | FK → Inventory | |
| product_id | FK → Product | |
| batch_id | FK → Batch, null | Muddatli tovar partiya bo'yicha sanaladi |
| expected_quantity | decimal(12,3) | Snapshot |
| actual_quantity | decimal(12,3), null | Sanalgan |
| counted_expected_quantity | decimal(12,3), null | Sanalgan paytdagi hisob qoldig'i (tovar bloklangan holda olinadi) |
| counted_movement_id | bigint, null | Sanalgan paytdagi oxirgi `StockMovement.id` — keyingi harakatlar chegarasi |
| difference | decimal(12,3), null | `actual − counted_expected_quantity`; yakunlashda boshqa inventarizatsiya tuzatishlari ayiriladi |

Unikal: (inventory_id, product_id, batch_id) — partiyasiz qatorlar uchun (inventory_id, product_id).
| cost_price | decimal(14,2) | |
| difference_amount | decimal(14,2), null | |

**WriteOff** — hisobdan chiqarish

| Maydon | Turi | Izoh |
|---|---|---|
| number | string(30), unique | |
| reason | enum: `expired`, `damaged`, `lost`, `internal_use`, `other` | |
| status | enum: `draft`, `approved`, `cancelled` | Qoldiq faqat `approved` holatida kamayadi |
| total_amount | decimal(14,2) | Tannarxda |
| created_by | FK → User | |
| approved_by | FK → User, null | |
| approved_at | datetime, null | |
| note | text, null | |

**WriteOffItem** — `write_off_id` FK, `product_id` FK, `batch_id` FK → Batch, `quantity` decimal(12,3) (asosiy birlikda), `cost_price` decimal(14,2), `total` decimal(14,2)

### 4.4. Kassa, smena, xarajatlar

**CashRegister** — kassa

| Maydon | Turi | Izoh |
|---|---|---|
| name | string(50) | "1-kassa" |
| fiscal_module_serial | string(50), null | Fiskal modul raqami (keyin to'ldiriladi) |
| fiscal_terminal_id | string(50), null | |
| last_z_number | int, default 0 | Oxirgi Z-hisobot raqami |
| is_active | bool | |

**PaymentMethod**

| Maydon | Turi | Izoh |
|---|---|---|
| name | string(50) | "Naqd", "Uzcard", "Humo", "Click", "Payme" |
| type | enum: `cash`, `card`, `online` | Fiskal chekda naqd/kartaga ajratish uchun |
| requires_reference | bool | Tranzaksiya raqami majburiymi |
| is_active | bool | |

**Shift** — smena

| Maydon | Turi | Izoh |
|---|---|---|
| cash_register_id | FK → CashRegister | |
| z_number | int, null | Yopilganda beriladi: `last_z_number + 1` |
| status | enum: `open`, `closed` | |
| opened_by | FK → User | |
| opened_at | datetime | |
| opening_cash | decimal(14,2) | |
| closed_by | FK → User, null | |
| closed_at | datetime, null | |
| note | text, null | |

Cheklov: har bir `cash_register_id` uchun `status = open` bo'lgan faqat bitta yozuv bo'ladi.

**ShiftCashier** — smenadagi kassir almashishi

| Maydon | Turi | Izoh |
|---|---|---|
| shift_id | FK → Shift | |
| cashier_id | FK → User | |
| started_at | datetime | |
| ended_at | datetime, null | `null` bo'lsa kassir hozir ishlayapti |
| handover_cash | decimal(14,2), null | Almashishda sanalgan naqd (ixtiyoriy) |

Cheklov: har bir smenada `ended_at IS NULL` bo'lgan faqat bitta yozuv bo'ladi.

**ShiftClosing** — smena yopilishidagi solishtirish (har bir to'lov usuli uchun bitta qator)

| Maydon | Turi | Izoh |
|---|---|---|
| shift_id | FK → Shift | |
| payment_method_id | FK → PaymentMethod | |
| expected_amount | decimal(14,2) | Tizim hisoblaydi (formula pastda) |
| actual_amount | decimal(14,2) | Naqd sanalgan summa yoki terminal hisoboti |
| difference | decimal(14,2) | `actual − expected` |

```
expected(usul) =
    [usul naqd bo'lsa: opening_cash]
  + Σ SalePayment.amount        (shu usul, shu smenadagi yakunlangan cheklar)
  + Σ CustomerPayment.amount    (shu usul, shu smena)
  − Σ SaleReturn.refund_amount  (shu usul, shu smena)
  − Σ SupplierPayment.amount    (shu usul, shu smena)
  − Σ Expense.amount            (shu usul, shu smena)
  + Σ CashOperation(in) − Σ CashOperation(out)   (faqat naqd)
```

**CashOperation** — kassaga pul qo'yish yoki kassadan olish (xarajat emas)

| Maydon | Turi | Izoh |
|---|---|---|
| shift_id | FK → Shift | |
| type | enum: `in`, `out` | |
| amount | decimal(14,2), > 0 | |
| reason | string(255) | "Inkassatsiya", "Maydalash" |
| user_id | FK → User | |

**ExpenseCategory** — `name` string(100), `parent_id` FK null, `is_active` bool. Misollar: ijara, oylik, kommunal, transport.

**Expense** — xarajat

| Maydon | Turi | Izoh |
|---|---|---|
| category_id | FK → ExpenseCategory | |
| amount | decimal(14,2), > 0 | |
| payment_method_id | FK → PaymentMethod | |
| shift_id | FK → Shift, null | Kassadan to'langan bo'lsa |
| expense_date | date | |
| description | string(255), null | |
| created_by | FK → User | |
| status | enum: `active`, `cancelled` | |

### 4.5. Aksiyalar

**Promotion**

| Maydon | Turi | Izoh |
|---|---|---|
| name | string(150) | |
| type | enum: `percent`, `fixed_amount`, `buy_x_get_y`, `receipt_threshold`, `bundle` | |
| value | decimal(14,2) | `percent`: foiz; `fixed_amount`: bitta qadoqdan ayriladigan summa; `receipt_threshold`: foiz; `bundle`: komplekt narxi |
| buy_quantity | decimal(12,3), null | `buy_x_get_y`: N |
| free_quantity | decimal(12,3), null | `buy_x_get_y`: M |
| min_receipt_amount | decimal(14,2), null | `receipt_threshold` uchun chegara |
| starts_at | datetime | |
| ends_at | datetime, null | |
| priority | int, default 0 | |
| is_active | bool | |

**PromotionItem** — aksiya qaysi tovarlarga qo'llanishi

| Maydon | Turi | Izoh |
|---|---|---|
| promotion_id | FK → Promotion | |
| product_id | FK → Product, null | Tovar yoki kategoriyadan bittasi to'ldiriladi |
| category_id | FK → Category, null | |
| quantity | decimal(12,3), null | `bundle`: komplektdagi miqdor |

### 4.6. Sotuv

**Sale** — chek

| Maydon | Turi | Izoh |
|---|---|---|
| number | string(30), unique | |
| shift_id | FK → Shift | |
| cashier_id | FK → User | |
| customer_id | FK → Customer, null | Nasiyada majburiy |
| price_type_id | FK → PriceType | Qo'llangan narx turi |
| status | enum: `completed`, `cancelled` | |
| subtotal | decimal(14,2) | Σ (quantity × unit_price) |
| items_discount | decimal(14,2), default 0 | Σ SaleItem.discount_amount |
| receipt_discount | decimal(14,2), default 0 | Chek darajasidagi chegirma |
| receipt_promotion_id | FK → Promotion, null | `receipt_threshold` aksiyasi |
| discount_approved_by | FK → User, null | Chek chegirmasi limitdan oshgan bo'lsa |
| total_amount | decimal(14,2) | `subtotal − items_discount − receipt_discount` |
| vat_amount | decimal(14,2), default 0 | |
| paid_amount | decimal(14,2) | Σ SalePayment.amount |
| debt_amount | decimal(14,2), default 0 | `total_amount − paid_amount` |
| debt_paid_amount | decimal(14,2), default 0 | Keshlangan: Σ DebtAllocation + qaytarishda qarzdan ayrilgan summa |
| debt_due_date | date, null | Nasiya qaytarish muddati |
| cancelled_by | FK → User, null | |
| cancelled_at | datetime, null | |
| cancel_reason | string(255), null | |
| note | text, null | |

Qolgan qarz: `debt_amount − debt_paid_amount`.

**SaleItem** — chek qatori

| Maydon | Turi | Izoh |
|---|---|---|
| sale_id | FK → Sale | |
| product_id | FK → Product | |
| package_id | FK → ProductPackage | |
| quantity | decimal(12,3), > 0 | Qadoq birligida |
| ratio | decimal(12,3) | Snapshot |
| base_quantity | decimal(12,3) | `quantity × ratio` |
| unit_price | decimal(14,2) | Bitta qadoq narxi (snapshot) |
| discount_amount | decimal(14,2), default 0 | Aksiya + qo'lda chegirma |
| promotion_id | FK → Promotion, null | |
| discount_approved_by | FK → User, null | |
| total | decimal(14,2) | `quantity × unit_price − discount_amount` |
| net_total | decimal(14,2) | `total` dan chek chegirmasining ulushi ayrilgan qiymat (foyda va qaytarish shu qiymatdan hisoblanadi) |
| cost_amount | decimal(14,2) | Σ SaleItemBatch (qator tannarxi) |
| returned_quantity | decimal(12,3), default 0 | Keshlangan |
| ikpu_code | string(20), null | Snapshot |
| ikpu_package_code | string(20), null | Snapshot |
| vat_percent | decimal(5,2) | Snapshot |
| vat_amount | decimal(14,2) | `total × vat% / (100 + vat%)` (QQS narx ichida) |

**SaleItemBatch** — qator qaysi partiyalardan olingani

| Maydon | Turi | Izoh |
|---|---|---|
| sale_item_id | FK → SaleItem | |
| batch_id | FK → Batch | |
| base_quantity | decimal(12,3) | |
| cost_price | decimal(14,2) | Partiya tannarxi |
| returned_quantity | decimal(12,3), default 0 | Qaytarishda shu partiyaga qaytgan miqdor |

**SaleItemMarking** — markirovka kodlari

| Maydon | Turi | Izoh |
|---|---|---|
| sale_item_id | FK → SaleItem | |
| marking_code | string(255) | DataMatrix kodi |
| sale_return_item_id | FK → SaleReturnItem, null | Qaytarilgan bo'lsa |

Cheklov: bitta `marking_code` faqat bitta faol (qaytarilmagan) sotuvda bo'ladi.

**SalePayment**

| Maydon | Turi | Izoh |
|---|---|---|
| sale_id | FK → Sale | |
| payment_method_id | FK → PaymentMethod | |
| amount | decimal(14,2), > 0 | Chekka hisoblangan summa |
| received_amount | decimal(14,2), null | Naqd: mijoz bergan summa |
| change_amount | decimal(14,2), default 0 | Qaytim |
| transaction_ref | string(100), null | Terminal RRN yoki Click/Payme ID |

**SaleReturn** — qaytarish

| Maydon | Turi | Izoh |
|---|---|---|
| number | string(30), unique | |
| sale_id | FK → Sale | |
| shift_id | FK → Shift | Qaytarish qaysi smenada bo'lgani |
| user_id | FK → User | |
| total_amount | decimal(14,2) | `refund_amount + debt_reduction_amount` |
| debt_reduction_amount | decimal(14,2), default 0 | Chekning qarzidan ayrilgan qism |
| refund_amount | decimal(14,2), default 0 | Pul bilan qaytarilgan qism |
| refund_method_id | FK → PaymentMethod, null | |
| vat_amount | decimal(14,2), default 0 | |
| reason | string(255) | |

**SaleReturnItem**

| Maydon | Turi | Izoh |
|---|---|---|
| sale_return_id | FK → SaleReturn | |
| sale_item_id | FK → SaleItem | |
| quantity | decimal(12,3), > 0 | Qadoq birligida |
| base_quantity | decimal(12,3) | |
| amount | decimal(14,2) | Chegirma ulushi hisobga olingan |
| cost_amount | decimal(14,2) | Foyda hisobotidan ayirish uchun |
| vat_amount | decimal(14,2) | |

**FiscalReceipt** — fiskal chek (integratsiya keyin qilinadi, jadval hozir tayyor)

| Maydon | Turi | Izoh |
|---|---|---|
| type | enum: `sale`, `refund` | |
| sale_id | FK → Sale, null | |
| sale_return_id | FK → SaleReturn, null | |
| cash_register_id | FK → CashRegister | |
| status | enum: `pending`, `sent`, `failed` | |
| fiscal_sign | string(50), null | Fiskal belgi |
| receipt_seq | string(30), null | Fiskal modul bergan chek raqami |
| terminal_id | string(50), null | |
| qr_url | string(500), null | Chekdagi QR havola |
| fiscal_at | datetime, null | |
| request_payload | json, null | |
| response_payload | json, null | |
| error_message | text, null | |
| attempts | int, default 0 | |

### 4.7. Mijoz va nasiya

**Customer**

| Maydon | Turi | Izoh |
|---|---|---|
| full_name | string(150) | |
| phone | string(20), unique | |
| extra_phone | string(20), null | |
| address | string(255), null | |
| price_type_id | FK → PriceType, null | `null` bo'lsa standart narx (chakana) |
| debt_balance | decimal(14,2), default 0 | Keshlangan. Musbat bo'lsa mijoz qarzdor |
| debt_limit | decimal(14,2), null | `null` bo'lsa limit yo'q |
| default_debt_days | int, null | Standart nasiya muddati (kun) |
| telegram_chat_id | string(50), null | |
| sms_enabled | bool, default true | |
| is_active | bool | |
| note | text, null | |

**CustomerPayment** — mijozning qarz to'lovi

| Maydon | Turi | Izoh |
|---|---|---|
| number | string(30), unique | |
| customer_id | FK → Customer | |
| payment_method_id | FK → PaymentMethod | |
| shift_id | FK → Shift, null | Kassada qabul qilinsa |
| amount | decimal(14,2), > 0 | |
| received_by | FK → User | |
| status | enum: `active`, `cancelled` | |
| note | string(255), null | |

**DebtAllocation** — kreditning qarzlarga FIFO taqsimoti

| Maydon | Turi | Izoh |
|---|---|---|
| customer_payment_id | FK → CustomerPayment, null | Manba: to'lov |
| credit_transaction_id | FK → CustomerTransaction, null | Manba: qarzni kamaytiruvchi tuzatish (manfiy `adjustment`/`opening_balance`) |
| sale_id | FK → Sale, null | Maqsad: nasiya chek |
| debt_transaction_id | FK → CustomerTransaction, null | Maqsad: qarzni oshiruvchi tuzatish yoki boshlang'ich qoldiq |
| amount | decimal(14,2), > 0 | |

Manba ham, maqsad ham aynan bittadan bo'ladi (CHECK). Tuzatish darhol to'lanadigan qarz hisoblanadi (muddati = yozilgan sana), muddatsiz nasiya cheklar oxirida yopiladi. Shunday qilib boshlang'ich qarzga to'langan pul keyingi nasiya chekni "to'langan" qilib qo'ymaydi, manfiy tuzatish esa ochiq cheklarni yopadi.

> Agar to'lov barcha qarzdan ko'p bo'lsa, ortiqchasi avans bo'lib qoladi (`debt_balance` manfiy bo'ladi). Keyingi nasiya avval shu avansdan yopiladi.

**CustomerTransaction** — mijoz hisob jurnali (akt-sverka uchun, faqat yoziladi)

| Maydon | Turi | Izoh |
|---|---|---|
| customer_id | FK → Customer | |
| type | enum: `sale_debt`, `payment`, `sale_return`, `sale_cancel`, `payment_cancel`, `adjustment`, `opening_balance` | |
| amount | decimal(14,2) | Musbat bo'lsa qarz oshadi, manfiy bo'lsa kamayadi |
| balance_after | decimal(14,2) | |
| document_type | string(30) | |
| document_id | bigint | |
| user_id | FK → User | |
| note | string(255), null | |

**NotificationLog** — yuborilgan eslatmalar

| Maydon | Turi | Izoh |
|---|---|---|
| customer_id | FK → Customer | |
| sale_id | FK → Sale, null | |
| channel | enum: `sms`, `telegram` | |
| type | enum: `debt_reminder`, `debt_overdue`, `payment_received` | |
| message | text | |
| status | enum: `pending`, `sent`, `failed` | |
| sent_at | datetime, null | |
| error_message | text, null | |

### 4.8. Ta'minot

**Supplier**

| Maydon | Turi | Izoh |
|---|---|---|
| name | string(150) | |
| contact_person | string(150), null | |
| phone | string(20), null | |
| inn | string(20), null | |
| address | string(255), null | |
| debt_balance | decimal(14,2), default 0 | Keshlangan. Musbat bo'lsa biz qarzdormiz |
| is_active | bool | |
| note | text, null | |

**Purchase** — kirim (faktura)

| Maydon | Turi | Izoh |
|---|---|---|
| number | string(30), unique | |
| supplier_id | FK → Supplier | |
| invoice_number | string(50), null | Ta'minotchi faktura raqami |
| invoice_date | date, null | |
| status | enum: `draft`, `received`, `cancelled` | |
| total_amount | decimal(14,2) | Σ PurchaseItem.total |
| received_by | FK → User, null | |
| received_at | datetime, null | |
| created_by | FK → User | |
| note | text, null | |

**PurchaseItem**

| Maydon | Turi | Izoh |
|---|---|---|
| purchase_id | FK → Purchase | |
| product_id | FK → Product | |
| package_id | FK → ProductPackage | Qaysi qadoqda kelgani (masalan, yashik) |
| quantity | decimal(12,3), > 0 | Qadoq birligida |
| base_quantity | decimal(12,3) | `quantity × ratio` |
| cost_price | decimal(14,2) | Bitta qadoq narxi |
| total | decimal(14,2) | `quantity × cost_price` |
| batch_number | string(50), null | |
| expiry_date | date, null | |
| new_retail_price | decimal(14,2), null | Asosiy qadoq uchun yangi chakana narx |

**SupplierPayment**

| Maydon | Turi | Izoh |
|---|---|---|
| number | string(30), unique | |
| supplier_id | FK → Supplier | |
| purchase_id | FK → Purchase, null | |
| payment_method_id | FK → PaymentMethod | |
| shift_id | FK → Shift, null | Kassa naqdidan to'lansa |
| amount | decimal(14,2), > 0 | |
| paid_by | FK → User | |
| status | enum: `active`, `cancelled` | |
| note | string(255), null | |

**SupplierReturn** — ta'minotchiga qaytarish

| Maydon | Turi | Izoh |
|---|---|---|
| number | string(30), unique | |
| supplier_id | FK → Supplier | |
| purchase_id | FK → Purchase, null | |
| status | enum: `draft`, `completed`, `cancelled` | |
| total_amount | decimal(14,2) | |
| reason | string(255) | |
| created_by | FK → User | |
| completed_at | datetime, null | |

**SupplierReturnItem** — `supplier_return_id` FK, `product_id` FK, `batch_id` FK → Batch, `base_quantity` decimal(12,3), `cost_price` decimal(14,2), `total` decimal(14,2)

**SupplierTransaction** — ta'minotchi hisob jurnali (akt-sverka uchun)

| Maydon | Turi | Izoh |
|---|---|---|
| supplier_id | FK → Supplier | |
| type | enum: `purchase`, `payment`, `return`, `purchase_cancel`, `payment_cancel`, `adjustment`, `opening_balance` | |
| amount | decimal(14,2) | Musbat bo'lsa bizning qarzimiz oshadi |
| balance_after | decimal(14,2) | |
| document_type | string(30) | |
| document_id | bigint | |
| user_id | FK → User | |

---

## 5. Ruxsatlar ro'yxati (Permission seed)

| Guruh | Kodlar |
|---|---|
| Katalog | `product.view`, `product.manage`, `price.change`, `category.manage` |
| Sotuv | `sale.create`, `sale.discount`, `sale.discount_unlimited` (limitdan oshgan chegirmani tasdiqlash), `sale.cancel`, `sale.return`, `sale.debt` (nasiya berish), `sale.view_all` (boshqa kassirlarning cheklarini ko'rish) |
| Kassa | `shift.open`, `shift.close`, `cash.operation`, `expense.create`, `expense.manage` |
| Mijoz | `customer.manage`, `customer.payment`, `debt.limit_override` |
| Ta'minot | `supplier.manage`, `purchase.create`, `purchase.receive`, `supplier.payment`, `supplier.return` |
| Ombor | `inventory.manage`, `write_off.create`, `write_off.approve`, `stock.view_cost` (tannarxni ko'rish) |
| Hisobot | `report.sales`, `report.profit`, `report.stock`, `report.cashier` |
| Tizim | `user.manage`, `role.manage`, `settings.manage`, `audit.view` |

---

## 6. Asosiy jarayonlar (har biri bitta tranzaksiyada)

**6.1. Sotuv**
1. Skanerlangan kod avval `ProductBarcode` dan qidiriladi. Topilmasa `ScaleBarcodeFormat` prefiksi tekshiriladi: koddan PLU va og'irlik o'qiladi, so'ng `Product.plu_code` bo'yicha tovar topiladi.
2. Narx 6-qoida bo'yicha aniqlanadi, keyin aksiyalar qo'llanadi (9-qoida), qo'lda berilgan chegirma limiti tekshiriladi (8-qoida).
3. Har bir qator uchun FEFO bo'yicha partiyalar bloklanib ayriladi va `SaleItemBatch` yoziladi. Shuningdek `StockMovement(sale, −)` yoziladi, `BatchStock` va `Stock` kamayadi. Qoldiq yetmasa sotuv to'xtamaydi (2-qoida).
4. `SalePayment` qatorlari yoziladi. `debt_amount > 0` bo'lsa, limit tekshiriladi, `CustomerTransaction(sale_debt, +)` yoziladi va `Customer.debt_balance` oshadi.
5. `FiscalReceipt(sale, pending)` yaratiladi. Integratsiya ulangach, u alohida jarayon orqali yuboriladi.

**6.2. Chekni bekor qilish** — 10-qoida shartlari tekshiriladi. Partiyalarga qoldiq qaytariladi (`StockMovement(sale_cancel, +)`), keyin qolgan manfiy partiyalar yopiladi (2-qoida), nasiya bo'lsa `CustomerTransaction(sale_cancel, −)` yoziladi, `AuditLog` ga yoziladi.

**6.3. Qaytarish** — chek raqami bo'yicha bajariladi. Qaytgan tovar `SaleItemBatch` dagi partiyalarga teskari tartibda qaytariladi, keyin qolgan manfiy partiyalar yopiladi (2-qoida). Summa avval chekning qolgan qarzidan ayriladi (`debt_reduction_amount`, `Sale.debt_paid_amount` oshadi), qolgani pul bilan qaytariladi. `FiscalReceipt(refund)` yaratiladi.

**6.4. Qarz to'lovi** — `CustomerPayment` yoziladi. Summa `debt_due_date`/`created_at` bo'yicha eng eski ochiq nasiya cheklariga `DebtAllocation` qatorlari bilan taqsimlanadi. Keyin `CustomerTransaction(payment, −)` yoziladi.

**6.5. Kirimni qabul qilish** (`draft → received`) — har bir qatordan `Batch` yaratiladi va `StockMovement(purchase, +)` yoziladi. Keyin `Product.last_cost_price` yangilanadi. `new_retail_price` berilgan bo'lsa `ProductPrice` va `PriceHistory(source=purchase)` yangilanadi. Oxirida `SupplierTransaction(purchase, +)` yoziladi.

**6.6. Ta'minotchiga qaytarish** — tovar tanlangan partiyadan ayriladi (`StockMovement(supplier_return, −)`) va `SupplierTransaction(return, −)` yoziladi.

**6.7. Inventarizatsiya** — `counting` holatiga o'tishda `expected_quantity` snapshot olinadi. Yakunlashda har bir farq uchun quyidagilar bajariladi: kamomad FEFO bo'yicha partiyalardan ayriladi, ortiqcha esa `Batch(source=inventory_surplus, cost=last_cost_price)` sifatida qo'shiladi. Ikkala holatda ham `StockMovement(inventory)` yoziladi.
> Farq sanalgan paytdagi qoldiqdan olinadi: `actual − counted_expected_quantity − (counted_movement_id dan keyingi boshqa inventarizatsiya tuzatishlari)`. Sanagandan keyingi savdo/kirim javonda ham, hisobda ham bor, shuning uchun farqqa kirmaydi. Bir vaqtda ochilgan boshqa inventarizatsiyaning tuzatishi ayiriladi, qoldiq ikki marta tuzatilmaydi. Sanash chegarasi yozilmagan eski qatorlar faqat boshlanganidan beri harakat bo'lmasa yakunlanadi, aks holda qayta saqlash so'raladi.

**6.8. Hisobdan chiqarish** — `approved` holatiga o'tganda partiyadan ayriladi (`StockMovement(write_off, −)`).

**6.9. Smena**
- Ochish: `Shift(open)` va `ShiftCashier` yoziladi.
- Kassir almashishi: joriy `ShiftCashier.ended_at` yopiladi va yangisi ochiladi.
- X-hisobot: istalgan payt hisoblanadi, saqlanmaydi.
- Yopish: har bir to'lov usuli bo'yicha `ShiftClosing` yoziladi, `z_number` beriladi va Z-hisobot chiqariladi.

---

## 7. Hisobotlar va ularning manbalari

| Hisobot | Manba |
|---|---|
| Yalpi foyda (tovar / kategoriya / davr) | `SaleItem.total − SaleItem.cost_amount` − qaytarishlar (`SaleReturnItem.amount − cost_amount`), faqat `completed` cheklar |
| Sof foyda | Yalpi foyda − `Expense` (kategoriyalar bo'yicha) − hisobdan chiqarishlar − inventarizatsiya kamomadi |
| Kassir bo'yicha | `Sale.cashier_id`: cheklar soni, summa, chegirmalar, bekor qilingan va qaytarilgan cheklar |
| ABC / eng ko'p sotilgan | `SaleItem` ni tovar bo'yicha guruhlash (summa/foyda ulushi). Qotib qolgan tovar = N kun ichida sotuvi yo'q, lekin qoldig'i bor |
| Qoldiq qiymati | Σ `BatchStock.quantity × Batch.cost_price` (`quantity > 0`) |
| Kam qolgan | `Stock.quantity < min_stock` |
| Muddati yaqin / o'tgan | `Batch.expiry_date ≤ today + expiry_warning_days`, `BatchStock.quantity > 0` |
| Qarzdorlar / muddati o'tgan | `Sale.debt_amount − debt_paid_amount > 0`, `debt_due_date < today` |
| Akt-sverka | `CustomerTransaction` / `SupplierTransaction` davr bo'yicha |
| X/Z hisobot | `Shift` + `ShiftClosing` + smena hujjatlari |

---

## 8. Keyinga qoldirilganlar

- Soliq (OFD) integratsiyasi — jadvallar tayyor, faqat yuborish jarayoni yoziladi
- Bir nechta filial va ombor
- Chekni kechiktirish (saqlab qo'yish)
- Bonus / sodiqlik tizimi, mijozga doimiy chegirma
- Ta'minotchiga buyurtma (zakaz), kirimdagi qo'shimcha xarajatlarni tannarxga qo'shish, ta'minotchiga to'lov muddati
- Brend / ishlab chiqaruvchi
