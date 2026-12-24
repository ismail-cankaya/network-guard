# ADR-0023: Güvenlik ağı kendi uygulamasıyla da yönetilir

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı (eklenti ayrı uygulama olarak da kullanılsın); ayrıntılar öneri

## Karar
1. Aynı motor iki yoldan yönetilir: uzaktan kontrolün köprüsü ve kendi uygulaması. Ekranlar ortaktır (`netguard_ui`).
2. Kendi uygulaması yalnız kurulu olduğu cihazı yönetir. Ağa kapı açılmaz, ikinci bir eşleşme düzeni kurulmaz.
3. Köprünün yaptığı denetimi motorun içindeki **kapı** yapar (`internal/gate`, `Gate.kt`): parola (PBKDF2-SHA256, 210 000 tur), beş yanlışta beş dakika bekleme, 10 dakika boşta kilit, denetim günlüğü. İki kapı `contract/vectors/app.json` ile sınanır.
4. Uygulama yönetici listesinde ayrılmış `app` kimliğiyle durur; köprü bu kimlikle istek yollayamaz.
5. Yönetici yoksa ilk parola görevi uygulamaya verir. **Başka bir cihaz yönetiyorsa** uygulamanın parolası bir şey açmaz ve yenisi konamaz: yoksa cihazı kullanan çocuk kuralları devralabilirdi.
6. Uygulama yönetirken görevi yalnız o bırakır ya da eşli bir cihaza verir; köprünün parolası yetmez.

## Değerlendirilen seçenekler
- **Yalnız uzaktan kontrol:** ikinci bir uygulama ve eşleşme isterdi; tek cihazlı ev için fazla.
- **Uygulamanın öteki cihazları da yönetmesi:** uzaktan kontrolün şifreli bağlantısını burada yeniden yazmak demekti.
- **Uzaktan kontrolün parolasını kullanmak:** depolar birbirinin verisini okumaz.

## Sonuçlar
- **Sınır:** parmak izi yok, her açılışta parola sorulur.
- **Sınır:** parola unutulursa motor kaldırılıp yeniden kurulur, kurallar silinir. Parola kaydı bozulursa da böyledir: kapı açılmaz, sorulmadan yeni parola konamaz.
- **Sınır:** motor yeni kurulmuş ve yöneticisi yokken uygulamayı ilk açan yönetici olur.
