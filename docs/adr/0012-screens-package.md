# ADR-0012: Yönetim ekranları sabit sürümlü bir Flutter paketidir

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı

## Bağlam
Ekranlar kurallarla birlikte değişir, ama kullanıcı onları uzaktan kontrol uygulamasında görür. Uygulama çalışırken kod indiremez.

## Karar
`packages/netguard_ui`. Uygulama paketi bu deponun belirli bir commit'inden alır ve derlerken içine koyar. Paket uygulamadan üç şey ister: isteği cihaza ileten `GuardLink`, varsa parmak izi (`GuardApprover`), renkler için `Theme`. Durum yönetimi `ChangeNotifier`'dır; uygulamanın kitaplığı dayatılmaz. Metinler Türkçedir ve pakettedir.

Ekran yalnız motorun `features` içinde saydığı bölümleri gösterir.

## Değerlendirilen seçenekler
- **Ekranları uzaktan kontrol deposuna yazmak:** her kural türü iki depoda birden değişirdi.
- **Web sayfası:** ayrı bir sunucu ya da gömülü tarayıcı isterdi.

## Sonuçlar
- **Sınır:** yeni bir ekran, uygulamanın yeni bir sürümüyle gelir.
