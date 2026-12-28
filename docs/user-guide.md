# Kullanım kılavuzu

Güvenlik ağı, seçilen siteleri bir Windows bilgisayarda ya da Android telefonda kapatır. İki yoldan yönetilir: [Uzaktan Kontrol](https://github.com/ismail-cankaya/remote-control) uygulamasının içinden, başka bir cihazdan da; ya da [kendi uygulamasından](#tek-başına-kullanma), yalnız o cihazın başında.

- **Denetlenen cihaz:** siteleri kapanan cihaz. Motor yalnız ona kurulur.
- **Yönetici:** kuralları gönderen eşli cihaz, genellikle telefonunuz. Öteki eşli cihazlar kuralları göremez.
- Kurallar denetlenen cihazda durur; yönetici kapalıyken de çalışır.

## Başlarken
1. İki cihazı Uzaktan Kontrol'de eşleyin.
2. Denetlenecek cihazda uygulamanın **Ayarlar**'ında erişim sayfasından **Güvenlik ağı → Kur**. Bilgisayarda önce [geri yükleme noktası](windows-setup.md) oluşturun.
3. Aynı sayfada:
   - **Telefon:** ebeveyn parolası belirleyin, VPN iznini verin.
   - **Bilgisayar:** dijital dengede ebeveyn parolası varsa o, yoksa bir Windows yöneticisinin parolası sorulur.
4. **Yönetici** olacak cihazı seçin.
5. Yönetici cihazda denetlenen cihazın **Güvenlik ağı** bölümünü açın. Parola ya da parmak izi sorulur.

Kurmak hiçbir siteyi kapatmaz.

## Tek başına kullanma
Uzaktan Kontrol gerekmez. Uygulama yalnız kurulu olduğu cihazı yönetir.

1. [Windows'ta](windows-setup.md#3-kur) `network-guard.exe`'yi açın ve **Kur**'a basın; [Android'de](android-setup.md#kurma) uygulamayı kurup simgesinden açın ve VPN iznini verin.
2. Ebeveyn parolası belirleyin. Uygulama böylece yönetici olur. Cihazı çocuğa vermeden önce yapın.
3. Kuralları seçin. Pencere kapanınca, telefonda ekran arkaya geçince ya da 10 dakika kullanılmayınca kilitlenir.

- **Uzaktan Kontrol'e geçme:** Uzaktan Kontrol'ü kurup telefonu eşleyin, sonra Güvenlik ağı uygulamasında **Yönetici** sayfasından o telefonu yönetici ya da yedek yapın. **Bırak** görevi boşaltır, kurallar kalır.
- **Kuralları başka bir cihaz yönetiyorsa** uygulama yalnız durumu gösterir; parolası bir şey açmaz.
- **Dil:** sağ üstteki dünya simgesi. Android'in izin penceresi ve bildirimleri Türkçedir.
- Parmak izi yoktur, her açılışta parola sorulur.

## Kurallar
Kurallar beş başlıktadır: **Özet, Siteler, Zaman, Kişiler, Koruma ve yönetim**. Bilgisayarda sekmedir, telefonda ilk sayfadaki kutulardan açılır.

| Kip | Ne yapar |
|---|---|
| Serbest | Hiçbir kural uygulanmaz |
| Yasaklılar kapalı | Yalnız listedeki siteler kapalı |
| Yalnız izinliler | Yalnız izin verilen siteler açık |
| Bütün siteler kapalı | Hepsi kapalı |

- **Site yasaklama:** Özet'te **Site yasakla** ya da Siteler başlığı. Adresi yazın ya da hazır sitelerden seçin. Alt adresler de kapanır.
- **Süreli izin ver** (Özet ya da Zaman): bir siteyi ya da hepsini bir süre açar ya da kapatır, sonra eski kurallara döner. Süreye dokununca hemen başlar; 15 dakika, 30 dakika, 1 ya da 2 saat dışında bir süre için **Özel süre** (en çok 1 gün). Süreli yasak, süreli izinden önce gelir.
- **Haftalık saatler** (Zaman): belirli günlerde ve saatlerde kendiliğinden kapatır, ör. uyku saati. Süreli izin saatten önce gelir. Cihazın saat dilimi değişirse saatler eskisine göre sürer ve uyarı görünür; yeni dilime geçmek için bir saat kuralını değiştirin.
- **Kişiler** (yalnız Windows): bir kişiye ayrı kip ve siteler; ötekilere **Geri kalan herkes** kuralı uygulanır. Uzaktan Kontrol'deki çocuk profiline de bağlanır.
- **Kuralı aşmayı önle** (Koruma ve yönetim): tarayıcının kendi DNS'ini ve bilinen VPN sitelerini kapatır. Tarayıcıda "kuruluşunuz tarafından yönetiliyor" yazması bundandır.
- **Neden kapalı?** (Özet) bir adresin şu anki durumunu ve nedenini söyler.
- **Engellenen denemeler** (Özet): son 24 saat, **Listeyi aç** ile hepsi. Açılan siteler kaydedilmez.

**Bekliyor**: değişiklik cihaza gitmedi. **Gönderildi**: kaydedildi. **Uygulandı**: çalışıyor. Cihaz kapalıyken bekleyen değişiklikler tek tek yazar; **Vazgeç** gönderilmeden siler.

## Birden çok cihaz
- **Ortak kurallar:** değişikliği seçtiğiniz öteki cihazlara da yollar. Kapalı cihazınki bekler; ulaşılınca onayınızla gider.
- **Yedek yönetici:** kuralları görür ve değiştirir, yönetici telefon kaybolursa görevi devralır.

## Neyi yapamaz
- Yeni kapatılan site, açık bir sekmede ya da kısa süre önce açılmışsa bir süre daha çalışabilir.
- Site adresle değil doğrudan IP numarasıyla açılırsa kapanmaz.
- Bilgisayarda kurulu bir VPN programı kuralları aşar. VPN programlarını dijital dengeden kapatın.
- Telefonda aynı anda tek VPN çalışır: Tailscale gibi bir VPN açılınca Güvenlik ağı durur, yöneticiye bildirim gider.
- Telefonu kullanan kişi motoru kaldırabilir; bilgisayarda Windows yöneticisi olan kaldırabilir. Yönetici telefona bildirim gider (bildirim açıksa).
- Bir sitenin yalnız bir bölümünü kapatamaz.

## Sorun olursa

| Belirti | Ne yapmalı |
|---|---|
| "Güvenlik ağı çalışmıyor" | İnternet açıktır, kurallar uygulanmaz. Cihazı yeniden başlatın |
| "Özel DNS" uyarısı (telefon) | Ayarlar → Ağ → Özel DNS'i **Otomatik** yapın |
| "VPN izni" uyarısı (telefon) | Güvenlik ağı sayfasında **İzin ver** |
| Kur ya da Güncelle "İndirilemedi" diyor | Kip **Bütün siteler kapalı** ya da **Yalnız izinliler** ise kısa bir süreli izin verin, yeniden deneyin |
| "Güncelle" yazıyor | Eski kurallar çalışır. Yazan tarafı güncelleyin |
| Site yanlışlıkla kapalı | **Neden kapalı?** ile kuralı bulun |
| İnternet hiç açılmıyor | [Windows](windows-setup.md#internet-açılmazsa), [Android](android-setup.md#internet-açılmazsa) |
| Bilgisayarda parola unutuldu | Dijital dengenin ebeveyn parolası; [Uzaktan Kontrol kılavuzu](https://github.com/ismail-cankaya/remote-control/blob/release/5/docs/user-guide.md) |
| Kendi uygulamasının parolası unutuldu | Motoru kaldırıp yeniden kurun; kurallar silinir |
| Telefonda parola unutuldu | Motoru kaldırıp yeniden kurun; kurallar silinir, yöneticiye bildirim gider |

## Kaldırma
Windows'ta **Ayarlar → Uygulamalar → Güvenlik ağı**, Android'de **Ayarlar → Uygulamalar → Güvenlik ağı**. Kurallar silinir, internet olağan hâline döner. Uzaktan Kontrol'ü kaldırmak motoru kaldırmaz.
