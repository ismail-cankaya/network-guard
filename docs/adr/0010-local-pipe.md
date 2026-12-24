# ADR-0010: Köprü, yalnız SYSTEM'in açabildiği yerel kanaldır

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı

## Bağlam
Uzaktan kontrol ile motor iki ayrı hizmettir. Bilgisayarı kullanan kişi motora doğrudan istek yollayamamalı.

## Karar
Adlandırılmış kanal `netguard-engine`: izin yalnız SYSTEM'de, ağdan bağlantı kapalı. Aynı adla ikinci kanal açılamaz; ad başkasındaysa kurallar yine çalışır, kanal beş saniyede bir yeniden denenir. Motor parolayı kendisi denetlemez; köprünün `proof` bilgisine güvenir, çünkü yalnız sistem hizmeti bağlanabilir.

## Değerlendirilen seçenekler
- **Yerel ağ kapısı:** her program bağlanabilirdi.
- **Yöneticilere de izin:** yükseltilmiş her program kuralları parola sormadan değiştirebilirdi.

## Sonuçlar
Kurma komutu motorla konuşamaz; durum komutu yalnız Windows'tan okunanı yazar.
