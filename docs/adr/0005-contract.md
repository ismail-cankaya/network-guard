# ADR-0005: Sözleşme: satır satır JSON, sürüm ve örnekler

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı; biçim öneri

## Bağlam
İki depo ayrı güncellenir. Biri yeni, öteki eski olabilir.

## Karar
- Satır başına bir JSON zarfı; aynı metin Windows'ta yerel kanaldan, Android'de Binder'dan geçer.
- Tam sayı sürüm yalnız uyumsuz değişiklikte artar. Eklenen bölümler `features`'ta duyurulur.
- Motor, listedeki bilmediği alanı atmaz, listeyi reddeder.
- `contract/vectors` iki tarafın testinde de koşar. Uygulama belirli bir commit'i kullanır.

## Değerlendirilen seçenekler
- **gRPC/protobuf:** kod üretimi ister, mesaj sayısı az.
- **Bilinmeyeni yok saymak:** yönetici koyduğu saatin çalıştığını sanırdı.

## Sonuçlar
- Uyumsuzlukta eski kurallar çalışır, ekranda "güncelle" yazar.
