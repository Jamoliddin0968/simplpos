# SimplPOS mobil kassasi va boshqaruvi

[Interaktiv ekran eskizlari](simplpos-mobile-prototip.html)

## Maqsad

Android uchun Flutter ilovasida amaldagi SimplPOS veb-kassasi va do‘kon boshqaruvi funksiyalarini saqlash. Har bir amal telefonga mos ekranda ishlaydi. Birinchi qabul qurilmasi — Galaxy A17. Funksiyalar ro‘yxati uchun `admin/src/routes.tsx`, `admin/src/pages/pos/` va Android kassaning mavjud oflayn jarayoni asos bo‘ladi.

## Ekranlar

- **Kassa.** Sotuv, Cheklar va Smena bo‘limlari. Sotuvda skanerlash va qidirish tugmalari matn bilan ko‘rsatiladi. Savat, jami va to‘lash tugmasi doim ko‘rinadi. Asosiy to‘lovlar — naqd va bank terminali. Aralash to‘lov, chegirma, mijoz va nasiya tegishli amalda ochiladi.
- **Terminal.** Kassa to‘lov urinishini qurilmada saqlaydi, keyin kassir tashqi terminalga o‘tadi. Qayta ochilganda summa va tasdiq tiklanadi. Natija noma’lum bo‘lsa, terminal holatini tekshirish ko‘rsatiladi. Fiskal integratsiya amaldagi loyiha doirasidan tashqarida.
- **Oflayn sotuv.** Onlayn va oflayn savat bir xil asosiy joylashuvda. Oflayn holatda yuborilmagan sotuvlar soni va summasi, amal qilish muddati hamda sinxronlash ko‘rinadi. Mavjud smena, 24 soat, zaxira va sinxronlash qoidalari saqlanadi.
- **Boshqaruv.** Bugun, Ombor, Sotuvlar, Mijozlar va Bo‘limlar. Bugun ekranida tushum, ochiq smena, kam qoldiq va muddati o‘tgan qarzlar chiqadi. Har bir ko‘rsatkich tegishli filtrlangan ro‘yxatga olib boradi. Bo‘limlar menyusida foydalanuvchi huquqlariga mos qolgan funksiyalar joylashadi.
- **Kartalar va hujjatlar.** Tovar kartasida asosiy ma’lumot, qadoq va shtrix-kod, narxlar, hisob va tarix. Kirim va inventarizatsiyada hujjat ma’lumotlari, qatorlar va yakuniy tekshiruv alohida ko‘rsatiladi. Asosiy tugma ekran pastida turadi.

## Funksional qamrov

| Yo‘nalish | Flutter’da qabul qilinadigan amallar |
|---|---|
| Sotuv | Smena ochish, kassir almashish, skanerlash, qidirish, vazn va markirovka, savat, mijoz, chegirma va tasdiq, naqd/terminal/aralash to‘lov, nasiya, chek/print, qaytarish, qarz to‘lovi |
| Smena va pul | Faol smena, X/Z, kutilgan va haqiqiy summa, farq, kirim/chiqim, xarajat va toifalar, kassalar va to‘lov usullari |
| Katalog va ombor | Tovar, variantlar va qadoq, shtrix-kod, narx turlari va tarixi, toifa/birlik/tarozi formati, qoldiq, partiya, harakatlar, inventarizatsiya va hisobdan chiqarish |
| Ta’minot | Yetkazib beruvchi, kirimni yaratish/tahrirlash/qabul qilish/bekor qilish, to‘lovlar va qaytarishlar |
| Mijozlar va savdo | Mijoz kartasi, ochiq qarzlar va to‘lovlar, limit/muddat/narx turi, boshlang‘ich qarz yoki tuzatish, sotuv va qaytarish tafsilotlari, aksiyalar |
| Hisobot va tizim | Foyda, kassirlar, ABC va ombor hisobotlari, sana filtrlari va tafsilotlar, foydalanuvchilar, rollar, do‘kon sozlamalari va audit |

Har bir amal uchun ro‘yxat shakli — **veb-amal → Flutter ekrani → API → huquq → tekshiruv**. Faqat menyuda ko‘rinishi tayyor deb baholanmaydi. Yangi Excel importi va nasiya aloqalari navbati alohida rivojlanish rejasida qoladi.

## Ish tartibi

1. **UI dizayner va QA.** Eskizlarda tezkor sotuv, terminal bilan to‘lov, smena yopish, kam qoldiqdan tovar kartasiga o‘tish va qisman qarz to‘lovini ko‘rib chiqish. Vebdagi amallar matritsasini yakunlash.
2. **Flutter mutaxassisi.** Android kassa navigatsiyasi, savat va to‘lov oqimini joriy qilish. Cheklar va smena ekranlari, oflayn navbat va terminal tiklanishini yangi interfeysga ulash.
3. **Flutter mutaxassisi va backend dasturchi.** Boshqaruv navigatsiyasi hamda katalog, ombor, ta’minot va mijoz ekranlarini mavjud API’ga ulash. Hisobotlar, rollar va sozlamalarni matritsa bo‘yicha yopish. Backend o‘zgarishlari faqat zarur API yetishmaganda.
4. **QA va yetakchi agent.** Do‘kon egasi va kassir huquqlari, odatiy va uzilgan aloqa, qisman to‘lov, qayta ishga tushirish, terminal holati va dubllarsiz sinxronlashni tekshirish. Windows kassasida mavjud ssenariylar uchun regressiya tekshiruvi.

## Qabul mezonlari

- Smena ochiq paytda odatiy naqd savdo skanerlash, to‘lash va tasdiqlash orqali bajariladi. Aralash/nasiya amallari doim tanlanishi mumkin bo‘lgan huquqlarga bog‘langan.
- Egasiga kam qoldiq yoki kechikkan qarzni Bugun ekranidan ikki o‘tish ichida ochish mumkin. Ko‘rsatkichlar amaldagi hisobot bilan mos.
- Kichik ekran, ochiq klaviatura va kattalashtirilgan matnda asosiy tugma ko‘rinadi. Interaktiv elementlarda kamida 48 dp nishon va tushunarli TalkBack nomi bor.
- Qamrov matritsasi, Flutter testlari, Android emulyatori va pilot A17 bo‘yicha natijalar qayd qilinadi. Fizik terminaldagi sinov alohida tasdiqlanadi.

## Mobil qamrov va qabul natijalari

| Veb amali | Flutter ekran | API va huquq | Tekshiruv |
|---|---|---|---|
| Sotuv, terminal to‘lovi, X/Z hisobot | Sotuv → To‘lov → Smena | `sales/`, `shifts/`, `shift.open`, `shift.close` | Emulyatorda terminal tasdig‘i qayta ochilganda saqlandi, ikkita chek bilan smena 0 so‘m farq bilan yopildi. |
| Oflayn sotuv va sinxronlash | Oflayn kassa | `offline/start/`, `offline/sale/`, `offline/release/` | Emulyatorda aloqa uzildi, bitta naqd sotuv navbatga yozildi va aloqa tiklangach serverga yuborildi. |
| Chek va qaytarish | Sotuvlar → Chek/qaytarish tafsilotlari | `sales/{id}/`, `sales/{id}/return/`, `sale-returns/` | 320 dp testida qisman qaytarilgan chek ochiq smenaga qaytarildi. |
| Mijoz va nasiya | Mijoz kartasi → To‘lov, xaridlar, balans, tarix | `customers/`, `customer-payments/`, `sales/?customer=…` | Yangi mijoz shartlari, oldingi qarzlar, qisman to‘lov, bekor qilish va tegishli huquqlar test qilindi. |
| Kassa jurnallari va xarajat | Bo‘limlar → Kassa amaliyotlari, Xarajatlar | `cash-operations/`, `expenses/`, `cash.operation`, `expense.create`, `expense.manage` | 320 dp testlari yaratish, filtrlash, bekor qilish va noaniq javobda takror yubormaslikni qamradi. |
| Ombor hujjatlari | Bo‘limlar → Inventarizatsiya va hisobdan chiqarish | `inventories/`, `write-offs/`, `inventory.manage`, `write_off.create`, `write_off.approve` | Inventarizatsiyani boshlash/bekor qilish, sanovni tozalash va qoldiqni to‘g‘ri hisoblash bo‘yicha testlar mavjud. |
| Ta’minot, katalog va hisobot | Ombor, Bo‘limlar va tovar kartasi | `purchases/`, `supplier-returns/`, `suppliers/`, `products/`, `reports/` | Emulyator va avtomatik testlarda qamrov avvalgi bosqichlarda tekshirildi. |
| Sozlamalar, rollar, audit va aksiyalar | Bo‘limlar → Sozlamalar, Rollar, Audit, Aksiyalar | `settings/`, `roles/`, `audit-logs/`, `promotions/` | Ruxsatlar, forma, qayta urinish va saqlash amallari test qilindi. |

Jismoniy Galaxy A17 va bank terminali ushbu sinov muhitiga ulanmagan. Emulyatordagi terminal tasdig‘i sinov uchun qo‘lda belgilandi. Fizik qurilmada haqiqiy to‘lov, smena, kamera va chek chiqarish bo‘yicha qabul shu qurilmalar mavjud bo‘lganda bajariladi.
