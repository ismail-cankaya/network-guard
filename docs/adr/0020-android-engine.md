# ADR-0020: Android motoru yalnız DNS'i alan yerel bir VPN'dir

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı (ayrı APK, Kotlin, VpnService); ayrıntılar öneri

## Karar
- Ayrı APK (`io.networkguard.engine`), uygulama listesinde simgesi yok; uzaktan kontrolden ya da bildirimden açılır.
- `VpnService` yalnız kendi DNS adresini ve bilinen şifreli DNS sunucularının adreslerini alır. Öteki trafik olağan ağdan gider, motora uğramaz. O sunuculara bağlantı reddedilir; 53'e sorulan soru yanıtlanır.
- Kural motoru Kotlin'de yeniden yazıldı (`android/core`), Go motoruyla aynı `contract/vectors` ile sınanır.
- "Serbest"te ve hiç liste yokken VPN kapalıdır.
- "Sürekli açık VPN" kapatıldı: onunla gelen "VPN yoksa bağlantıyı engelle", motor durunca interneti keserdi (ADR-0011).
- Başka bir VPN açılırsa durur, yöneticiye `vpn` uyarısı gider. O VPN kapanınca kendiliğinden yeniden başlar. Açık bir VPN'i motor hiçbir zaman kendiliğinden kapatmaz.
- Elle yazılmış Özel DNS kuralları aşar; motor `private_dns` der. "Otomatik" sorun değildir.
- Kişi ve profil bölümleri yoktur.

## Değerlendirilen seçenekler
- **Uzaktan kontrolün içine koymak:** kurallar herkese inerdi; kullanıcı ayrı istedi.
- **Go motorunu telefonda çalıştırmak:** NDK ve ikinci bir derleme zinciri gerekir; kural kodu küçük.

## Sonuçlar
- Android'de aynı anda tek VPN açılır: Tailscale ile birlikte çalışmaz.
- **Sınır:** telefonu elinde tutan kişi uygulamayı kaldırabilir ya da VPN'i Ayarlar'dan kapatabilir; bildirim gider.
- **Sınır:** listede olmayan bir şifreli DNS sunucusunu elle yazan tarayıcı kuralları aşar.
- **2027 geliştirici doğrulaması:** Google, doğrulanmamış geliştiricinin APK'larını kısıtlamaya başlıyor. Uzaktan kontrolün kendisi için de geçerlidir; Türkiye'de başlayınca kimlik doğrulaması ya da ADB ile kurma gerekebilir.
