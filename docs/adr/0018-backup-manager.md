# ADR-0018: Yedek yönetici

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı (yedek yönetici planda); ayrıntılar öneri

## Karar
Yönetici ya da cihazın başındaki kişi bir **yedek** seçebilir. Yedek kuralları görür, değiştirir ve bildirim alır; kendi onayı (parmak izi ya da parola) gerekir. Yöneticinin görevini devralabilir; o zaman eski yönetici yetkisini yitirir. Başkasını seçemez, yöneticiyi yalnız devralarak değiştirir.

Bir yönetici, bir yedek vardır. Görev devredilince yedek kalır; yedek yeni yönetici olduysa yedeklik boşalır.

## Sonuçlar
- Telefon kaybolursa cihazın başına gitmeden yedekten devralınır.
- İki cihazın aynı anda yaptığı değişiklikler birbirini silmez (ADR-0013).
- **Sınır:** yedeğin telefonunu açabilen ve parolayı bilen kişi görevi alabilir.
