# Kod açıklaması

## Özet
Motorun ortak bölümü üç katmandır: **kural** (`internal/rules`, saf kod), **DNS** (`internal/dns`) ve ikisini saklama ve sözleşmeyle birleştiren **çekirdek** (`internal/core`). `internal/enforce` sorguların buraya gelmesini sağlar ve sınar; Windows'a dokunan kod `internal/win`'dedir.

Bir sorgunun yolu: program site adını sorar → yanıtlayıcı soruyu çözer → `Engine.Blocked` listeye bakar → kapalıysa "böyle bir ad yok", değilse olağan DNS sunucusunun yanıtı.

Bir kuralın yolu: yönetici → uzaktan kontrol (parola, denetim günlüğü) → köprü → `Engine.Handle` → önce dosya, sonra bellek → bir sonraki sorgu yeni kuralla.

## Ayrıntı

### `contract`
Zarf, metot adları, hata kodları; `vectors` ve `data` programın içine gömülür.

### `internal/rules`
- `Normalize`: yazılan adresi sade alan adına çevirir. Türkçe harfli adlar punycode olur; "İ" önce "i" yapılır.
- `Parse`: listeyi çözer ve denetler. Bilinmeyen alan `ErrNewer`.
- `List.Decide`: karar. Saat ve ekrandaki kişi dışarıdan verilir.
- `timed.go`: saat kuralları, süreli izin (`Stamp` motorun saatini yazar), profiller.
- `protect.go`: aşma önlemleri ve `data/protect.json`.

### `internal/dns`
- `ParseQuestion`, `Reply`: yalnız soru bölümü okunur. Etiketin içinde nokta olan ad reddedilir, yoksa başka bir ada benzetilebilirdi.
- `Server`: UDP ve TCP. Aynı anda en çok 512 sorgu; fazlası düşer, istemci yeniden sorar.

### `internal/core`
- Dosyalar: `rules.json`, `managers.json`, `people.json`, `blocked.json`, `zone.json`. Yazma geçici dosya ve yeniden adlandırmayla yapılır. Bozuk dosya `.bad` olur, motor boş listeyle açılır ve yönetici bunu görür.
- `zone.go`: saat kurallarının dilimi.
- `Engine.Serve`: köprü bağlantısı. Köprü okumazsa olaylar düşer, motor beklemez.

### `internal/gate`
Kendi uygulamasının kapısı: parola, deneme sınırı, kilit, `app-audit.jsonl`. İstekteki `from` atılır, yerine `app` kimliği yazılır. Her bağlantı ayrı oturumdur; bağlantı kapanınca kilitlenir.

### `internal/enforce`
- Ağ değişince filtre yeniden kurulur, yedek yol yeni takılan kartı da çevirir (`Renew`).
Yönlendirmenin sahibi. İşletim sistemine dokunan her şey `Options` ile verilir; sıralama ve geri alma sahte bir bilgisayarda denenir.
- `step`: yanıtlayıcı → yönlendirme → denetim sorgusu → filtre. `release`: tersi.
- `probe`: rastgele bir ad sistemin çözücüsüne sorulur; `Seen` onu yanıtlayıcıda görürse yol çalışıyor.
- `checkEvery` 1 dk, `retryAfter` 10 dk (her deneme interneti kısa süre etkiler).

### `internal/win`
- `nrpt_windows.go`: "bütün adlar bize" kuralı. `adapter_windows.go`: yedek yol ve `adapters.json` yedeği.
- `filter_windows.go`: doğrudan DNS filtresi. `policies_windows.go`: tarayıcı ilkeleri ve `policies.json` yedeği. `net_windows.go`: olağan sunucular, ağ değişimi (2 sn birleştirilir). `zone_windows.go`: saat dilimleri.
- `install_windows.go`: kurma, güncelleme, kaldırma; veri klasörünün izinleri. `run_windows.go`: hepsini birleştirir.
- `pipe_windows.go`: köprünün ve uygulamanın kanalları. `app_windows.go`: uygulamanın satırlarını taşıyan `RelayApp`.
- Kayıt defterine yazan testler yalnız `NETGUARD_SANDBOX` verilince çalışır.

### `cmd/netguard`
Hizmetin kendisi ve komut satırı.

### `cmd/netguard-testengine`
Motorun çekirdeği, sisteme dokunmadan, bir TCP adresinde. Köprünün ve ekranların testleri bunu kullanır; `--app` ile uygulamanın kapısı.

### `android/core`
Go motorunun Kotlin karşılığı, Android'siz: `Rules.kt`, `Domain.kt` (`internal/rules`), `Engine.kt` (`internal/core`), `Gate.kt` (`internal/gate`), `Dns.kt`, `Resolver.kt` (`internal/dns`). `Packets.kt` sanal ağ kartının paketlerini çözer ve yanıt paketini kurar.

### `android/app`
- `GuardApp.kt`: motorun tek örneği; `sync` VPN'i istenen duruma getirir, başka VPN'leri ve Özel DNS'i izler.
- `GuardVpnService.kt`: kart, okuma ve 32 iş parçacıklı yanıtlama. Kural değişince kart yenilenir (DNS önbelleği boşalır).
- `BridgeService.kt` köprü, `SetupActivity.kt` VPN izni, `MainActivity.kt` kendi uygulamasının ekranı.

### `app`
Kendi uygulaması. `line_link.dart` istekleri satıra çevirir ve hata metnini seçer; `windows_host.dart` `netguard.exe`'yi çalıştırır, `android_host.dart` `MainActivity`'ye yollar. `app.dart` ekran ve dil.

### `packages/netguard_ui`
- `language.dart`: dil ve `tx`. `GuardController.own`: ekran kendi uygulamasında.
- `link.dart`: uygulamanın sağladıkları. `model.dart`: durum, liste, `GuardEdit`. `domain.dart`: adresi sadeleştirme (motorla aynı örnekler); `compose.dart` ayrık yazılmış harfleri birleştirir.
- `controller.dart`: tek cihazın durumu; açma, okuma, değişiklikleri gönderme.
- `view.dart` sayfa ve başlıklar, `frame.dart` düzen (sekme, sütun, kutu, bekleyenler) ve grupların kullandığı `GuardUi`, `duration.dart` süre seçme, `sites.dart` site ekleme, `presets.dart` hazır siteler, `schedules.dart`, `passes.dart`, `profiles.dart` düzenleyiciler, `protect.dart` önlemler, `check.dart` "site neden kapalı", `log.dart` kayıt, `managers.dart` yönetici, `shared.dart` ortak kurallar, `setup.dart` kurma ve güncelleme kartı.
- Bekleyenler `GuardStore`'da `pending.<cihaz>`, ortak cihazlar `shared` anahtarındadır.
- Testler: `controller_test` gerçek motor çekirdeğine, `view_test` sahte bir cihaza karşı. `layout_test` başlıklara ve sürelere. `shots_test` ekran görüntüsü üretir.
- Hangi ayar nerede: [1.2 ekranları](screens-1.2.md).
