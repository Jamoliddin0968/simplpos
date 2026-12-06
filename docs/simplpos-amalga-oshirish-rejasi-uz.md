# SimplPOS rivojlanish rejasi

Maqsad — O‘zbekistondagi chakana savdo nuqtalarida smenani tez solishtirish, tovarlarni tizimga ko‘chirishni osonlashtirish va nasiya bo‘yicha kundalik ishlarni tartibga solish.

## 1. Smenani solishtirish

- **Backend agenti.** Smena hisobotiga oflayn rejim holati, serverga yozilgan oflayn sotuvlar soni va to‘lov usuli turini qo‘shadi. Oflayn sotuv takroran yuborilganda hisobotdagi son va tushum o‘zgarmasligini tekshiradi.
- **Flutter agenti.** Kutilgan summa, kassir kiritgan haqiqiy summa va farqni har bir to‘lov usuli bo‘yicha ko‘rsatadi. Terminal summasini kassir terminal hisobotidan oladi.
- **Integratsiya.** Qurilmada yuborilmagan sotuvlar soni va summalarini ko‘rsatish, internet tiklangach server bilan solishtirish, so‘ng smenani yopish. Onlayn fiskal kassa integratsiyasi ushbu bosqich doirasidan tashqarida.

**Qabul mezoni.** Bitta smenada naqd va terminal savdolarini tarmoq uzilgan holatda yozish, ilovani qayta ochish, navbatni yuborish va qayta yuborish, terminal summasidagi farqni ko‘rish hamda smenani yopish. Oflayn rejim faol paytda server orqali smenani yopish bloklanadi. Android emulyatori va pilotdagi A17 alohida tekshiriladi.

## 2. Excel orqali ish boshlash

- **Backend vazifasi.** O‘zbekcha XLSX shabloni, yozuvsiz oldindan ko‘rish va tasdiqdan keyin yagona tranzaksiyada qo‘llash. Shtrix-koddagi boshlang‘ich nollarni saqlash, fayl va katalogdagi dublikatlarni tekshirish. Birinchi versiyada yangi tovarlar uchun boshlang‘ich qoldiqni mavjud ombor xizmati orqali kiritish.
- **Veb-admin vazifasi.** Yuklash, qatorlar bo‘yicha xatolar, tasdiqlash va natija oynasi.
- **Qabul mezoni.** Oldindan ko‘rish bazani o‘zgartirmaydi. Bitta xato qator bo‘lsa, hech qanday tovar yozilmaydi. Takroriy tasdiq qoldiqni ko‘paytirmaydi. Narx va qoldiq tanlangan do‘kon kassasida ko‘rinadi. Sinov nuqtasida birinchi sotuvgacha o‘tgan vaqt o‘lchanadi.

## 3. Nasiya bo‘yicha kundalik ish

- **Backend vazifasi.** Mavjud qarz va qisman to‘lov hisobiga tayangan holda bugun to‘lanadigan, kechikkan va kelishilgan qayta aloqa sanasi kelgan mijozlar navbatini tuzish. Qo‘ng‘iroq natijasi va va’dalar tarixini saqlash. Mijozning to‘lash va’dasi shartnomadagi muddatni o‘zgartirmaydi.
- **Veb-admin vazifasi.** Navbat, mijoz kartasi, qo‘ng‘iroq natijasini kiritish va mavjud to‘lov ekraniga o‘tish. Ushbu bosqichdagi nasiya amallari internet orqali bajariladi.
- **Qabul mezoni.** Qisman to‘lov qoldiqni yangilaydi. To‘liq yopilgan qarz navbatdan chiqadi. Bekor qilingan to‘lovdan keyin qarz shartlarga mos kelsa qaytadi. Sana hisobi do‘kon vaqti bo‘yicha ishlaydi. Har bir do‘kon faqat o‘z mijozlarini ko‘radi.

Bosqichlar ketma-ket chiqariladi. Ishga tushirishdan oldin pilot do‘konda smena yopish vaqti, Excel faylidan birinchi sotuvgacha o‘tgan vaqt va nasiya bo‘yicha bajarilgan aloqalar ulushi o‘lchanadi.
