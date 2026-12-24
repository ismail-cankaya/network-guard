# ADR-0025: Ekranlar Türkçe ve İngilizcedir

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı (İngilizce arayüz, varsayılan Türkçe); ayrıntılar öneri

## Karar
- Dil `guardLanguage` ile verilir; varsayılan Türkçe. Uzaktan kontrol kendi dilini verir, kendi uygulaması seçimi saklar.
- İki dilin metni kodda yan yana yazılır: `tx('Türkçe', 'English')`. Biri unutulunca derlenmez.
- Motorun hata metni gösterilmez; kendi uygulaması metni hata koduna göre seçer.

## Değerlendirilen seçenekler
- **Flutter'ın `gen-l10n` düzeni:** her uygulamanın paketin çevirilerini kaydetmesi ve ayrı dosya bakımı gerekirdi; iki dil için fazla.

## Sonuçlar
- Üçüncü bir dil eklenirse düzen değişmelidir.
- **Sınır:** Android'in izin penceresi ve bildirimleri, Windows komut satırı ve günlükler Türkçedir.
