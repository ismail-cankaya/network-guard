# Yayımlama

Uygulamadaki **Kur** düğmesi dosyaları GitHub sürüm sayfasından indirir. Yayımlanmamış sürüm kurulamaz.

1. Yayımlanacak commit'te `VERSION` ve `packages/netguard_ui/pubspec.yaml` aynı sürümü yazmalı.
2. `android/key.properties` hazır olmalı ([android-setup.md](android-setup.md)). Uzaktan kontrolle **aynı anahtar**.
3. Dosyaları derleyin (Go, Gradle, JDK, Android SDK; Windows'ta Git Bash):

   ```sh
   sh scripts/release.sh
   ```

4. `dist/SHA256SUMS` içindeki `netguard.exe` özeti, uzaktan kontroldeki `windows-agent/internal/driversetup/guard.go` içindekiyle aynı olmalı. Değilse yayımlamayın: ya commit ya Go sürümü farklıdır.
5. GitHub'da **Releases → Draft a new release**: etiket `v<VERSION>`, hedef bu commit. `dist/` içindeki üç dosyayı ekleyin; adlarını değiştirmeyin.
6. Yayımladıktan sonra bir bilgisayarda ve bir telefonda **Kur**'u deneyin.

Yayımlanan bir sürümün dosyası değiştirilmez; düzeltme yeni sürümle çıkar.
