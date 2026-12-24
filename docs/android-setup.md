# Android'de kurma ve kaldırma

> Bu sürüm gerçek bir telefonda henüz denenmedi.

## APK'yı derleme
Uzaktan kontrol ile **aynı anahtar** gerekir; yoksa iki uygulama birbirine bağlanmaz.

1. `android/key.properties.example` dosyasını `android/key.properties` olarak kopyalayın, uzaktan kontroldeki değerleri yazın. Bu dosya depoya girmez.
2. `cd android && gradle :app:assembleRelease` (Gradle 9.5, JDK 17 ya da üstü, Android SDK 36, Flutter). Önce `FLUTTER_ROOT` ortam değişkenini ya da `android/local.properties` içinde `flutter.sdk` yolunu verin ve `app` klasöründe `flutter pub get` çalıştırın.
3. APK: `android/app/build/outputs/apk/release/app-release.apk`

## Kurma
Tek başına kullanmak için APK'yı kurun ve **Güvenlik ağı** simgesini açın: [kılavuz](user-guide.md#tek-başına-kullanma). Uzaktan Kontrol ile:

1. Denetlenecek telefonda Uzaktan Kontrol'ün ayarlarında, erişim sayfasında **Güvenlik ağı → Kur** (5.7.4) ya da APK'yı elle kurun.
2. Uzaktan Kontrol'de **Güvenlik ağı** sayfasını açın, istenen VPN iznini verin.
3. Ebeveyn parolasını belirleyin ve yöneticiyi seçin.

Kurmak hiçbir siteyi kapatmaz: kuralı yönetici gönderir.

## Kaldırma
Ayarlar → Uygulamalar → **Güvenlik ağı** → Kaldır. Kurallar da silinir, internet olağan hâline döner.

## İnternet açılmazsa
1. Ayarlar → Ağ ve internet → VPN → **Güvenlik ağı**: bağlantıyı kesin.
2. Uygulamayı kaldırın.
3. Telefonu yeniden başlatın.
