# ADR-0019: Ortak kurallar ve bekleyen değişiklikler telefonda tutulur

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Öneri

## Bağlam
Sürekli açık bir sunucu yok; kapalı bir cihaza kural hemen gidemez. Aynı kural birden çok cihazda istenebilir.

## Karar
- Yönetici bir **ortak cihaz** kümesi seçer. Birinin sayfasında yapılan değişiklik (kip, siteler, saatler, önlemler, süreli izin) ötekilere de aynı değişiklik olarak gider; cihazın kendi kuralları kalır. Profiller ve profile bağlı kurallar ortak olmaz: kişiler her cihazda ayrıdır.
- Gidemeyen değişiklikler telefonda saklanır ve sayısı görünür. Cihaz onay istediği için arka planda kendiliğinden gitmez: sayfa açılıp onaylanınca gider. Aynı bağlantıda onay sürüyorsa hemen gider.
- Telefonda kural listesinin kopyası tutulmaz, yalnız bekleyen değişiklikler ve ortak cihazların kimlikleri.
- Süreli izin bir saatten uzun beklerse gönderilmez.
- Yönetici değişirse bekleyenler silinir. Cihaz bir değişikliği reddederse neden görünür.

## Değerlendirilen seçenekler
- **Cihazların kuralları kendi arasında eşitlemesi:** cihazların birbirine güvenmesi ve çakışma çözmesi gerekir.
- **Onaysız arka plan gönderimi:** parola kuralını deler.

## Sonuçlar
- **Sınır:** ortak küme telefona özeldir; yedek yönetici kendisininkini seçer.
