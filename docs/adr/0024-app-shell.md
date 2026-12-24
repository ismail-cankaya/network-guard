# ADR-0024: Uygulama Flutter'dır; Windows'ta ayrı bir yerel kanaldan bağlanır

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Öneri

## Karar
1. Uygulama tek bir Flutter projesidir: `app/`.
2. **Android:** ayrı bir APK yoktur; motorun APK'sına simge ve ekran eklenir. İstekler aynı süreçteki kapıya gider. Ekran arkaya geçince kapı kilitlenir.
3. **Windows:** motor ikinci bir yerel kanal açar (`netguard-app`). Yalnız SYSTEM ve yönetici olarak açılmış süreçler bağlanabilir, ağ bağlantısı reddedilir; arkasında yine parola vardır. Kanal açılamazsa kurallar işlemeye devam eder.
4. Uygulama yönetici onayıyla açılır ve yanındaki `netguard.exe app` üzerinden konuşur. Bu komut, kanalı açanın SYSTEM olduğunu denetler: aynı adla kanal açan bir program parolayı alamaz.
5. Motoru uygulamanın yanındaki `netguard.exe` kurar; indirme yoktur.

## Değerlendirilen seçenekler
- **Kanala Dart'tan doğrudan bağlanmak:** aynı Windows denetimlerini ikinci bir dilde yazmak gerekirdi.
- **Kanalı bütün kullanıcılara açmak:** yönetici onayı sorulmazdı, ama çocuğun programları parolayı deneyebilir ve denemeleri doldurup ebeveyni bekletebilirdi.
- **Android'de ayrı APK:** iki uygulama ve imza denetimi; motor zaten ayrı.

## Sonuçlar
- Android APK'sı Flutter ile büyür; motor yalnız ekran açıkken Flutter yükler.
- Android'i derlemek Flutter ister. Windows uygulaması yalnız Windows'ta derlenir.
- **Sınır:** Windows uygulaması kurulum programı değil, açılan bir klasördür; Program Files'a konmalıdır.
