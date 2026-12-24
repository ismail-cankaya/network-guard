# ADR-0022: Motor uygulamadan kurulur, dosya kurulmadan önce doğrulanır

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı (uygulamadan kurma, dosya doğrulama); ayrıntılar öneri

## Karar
1. Dosyalar bu deponun GitHub sürüm sayfasından hesapsız indirilir: `v<sürüm>/netguard.exe` ve `v<sürüm>/network-guard.apk`.
2. **Windows:** beklenen SHA-256 uygulamanın içinde sabittir. `scripts/release.sh` aynı kaynaktan her bilgisayarda aynı dosyayı verir; özet yayımlanmadan önce bilinir ve kaynaktan yeniden üretilebilir.
3. **Android:** APK'nın adı, sürümü ve imzası denetlenir. İmza uygulamanınkiyle aynı değilse kurulmaz; bu anahtar yalnız depo sahibindedir.
4. Kurma yalnız cihazın başında başlar. Uzaktan kurduran bir istek yoktur.
5. Güncelleme aynı yoldur; kurallar kalır, daha yeni bir sürümün üstüne eskisi kurulmaz.
6. Kart `netguard_ui`'dedir; indirme, doğrulama ve kurma uygulamanındır (`GuardInstaller`).
7. Sürüm numarası kökteki `VERSION` dosyasındadır.

## Değerlendirilen seçenekler
- **İmzalı sürüm listesi:** uygulamayı güncellemeden yeni motor dağıtırdı; ek bir imza anahtarını saklamak gerekirdi.
- **`SHA256SUMS`'ı aynı yerden okumak:** dosyayı değiştirebilen özeti de değiştirir.

## Sonuçlar
- Yeni motor, onu isteyen uygulama sürümüyle gelir.
- Yayımlanmamış bir sürüm için uygulama "bulunamadı" der.
- `netguard.exe` Authenticode imzalı değildir; elle indirilince SmartScreen uyarabilir.
