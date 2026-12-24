# ADR-0021: Android'de köprü, aynı imzayı isteyen bir Binder'dır

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Öneri

## Karar
Uzaktan kontrol `BridgeService`'e bağlanır; Windows'taki satırlarla aynı JSON zarfı gider. Her çağrıda çağıranın imzası denetlenir (`checkSignatures`). İki uygulama aynı anahtarla imzalanır.

## Değerlendirilen seçenekler
- **İmza düzeyinde izin (`protectionLevel=signature`):** izni tanımlayan uygulama sonradan kurulunca öteki uygulamanın izni almayabildiği durumlar var; kurulum sırasına bağlı olmamalı.
- **Yerel ağ kapısı:** telefondaki her uygulama bağlanabilirdi.

## Sonuçlar
- Hata ayıklama ile sürüm APK'sı birbirine bağlanmaz: ikisi de aynı türden olmalı.
