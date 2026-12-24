# ADR-0003: Kendi küçük DNS yanıtlayıcımız

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı; yanıt biçimi öneri

## Bağlam
Saat, izin ve profil kuralları bizim. Hazır bir motor bunları bilmiyor, büyük ve ayrı güncelleme istiyor.

## Karar
- Go ile UDP ve TCP dinleyen küçük bir yanıtlayıcı. İletinin yalnız soru bölümü çözülür; açık sitenin yanıtı olağan DNS sunucusundan geldiği gibi geçer.
- Kapalı siteye **NXDOMAIN** (böyle bir ad yok) denir, süre bilgisi eklenmez.
- Sunucular sırayla denenir. Her denemede yeni kapı ve yeni rastgele kimlik kullanılır; kimliği ya da sorusu tutmayan yanıt atılır.
- Sorulan adlar program günlüğüne yazılmaz.

## Değerlendirilen seçenekler
- **Yanıt vermemek:** tarayıcı saniyelerce bekler, sonra başka yol dener.
- **0.0.0.0 dönmek:** adres türüne göre ayrı yanıt ister; bazı programlar bunu bu bilgisayar sanır.
- **Hazır kütüphane:** gereken yalnız soru bölümü; aynı davranış Kotlin'de de yazılacak.

## Sonuçlar
- Olumlu: iki motor aynı örneklerle sınanır.
- **Sınır:** önbellek yoktur; Windows ve Android'in kendi önbelleği kullanılır.
