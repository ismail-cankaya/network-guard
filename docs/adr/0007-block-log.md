# ADR-0007: Kayıt: yalnız kapatılan siteler, 24 saat

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı

## Bağlam
Yönetici bir sitenin neden açılmadığını görmek ister, ama kimsenin gezdiği yerler toplanmamalı.

## Karar
Yalnız kapatılan adlar, son deneme ve sayıyla tutulur; 24 saat sonra dosyadan da silinir. En çok 500 ad; yer kalmayınca en çok adı olan sitenin en eski kaydı atılır. Yalnız yönetici görür ve silebilir. Açılan siteler hiçbir yere yazılmaz.

## Değerlendirilen seçenekler
- **Bütün sorgular:** gezinme geçmişi olurdu.

## Sonuçlar
- **Sınır:** kapalı bir siteyi arka planda bir program sormuş olabilir; kayıt "kişi açmak istedi" demek değildir.
