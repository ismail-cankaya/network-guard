# ADR-0002: Her cihaz kendi DNS'ini denetler

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı

## Bağlam
İlk plan ev ağına sürekli açık bir sunucu koyuyordu. Kullanıcı bunu istemedi.

## Karar
Denetim denetlenen cihazda, site adı sorgularında (DNS) yapılır. Yönetici yalnız kural gönderir; kapalıyken ya da cihaz başka ağdayken son kurallar çalışır.

## Değerlendirilen seçenekler
- **Ev ağında sunucu (AdGuard Home):** televizyonu da kapsar; sürekli açık cihaz ve modem ayarı ister, ev dışında çalışmaz.
- **Bütün trafiği süzmek:** sayfa içeriğini görmek için sertifika gerekir. İstenmiyor.

## Sonuçlar
- **Sınır:** bir sitenin tamamı kapanır; tek sayfa ya da video ayrılamaz.
- **Sınır:** uygulamanın kurulu olmadığı cihazlar kapsam dışıdır.
- **Sınır:** açık sekme, adresi bildiği için bir süre daha çalışabilir.
