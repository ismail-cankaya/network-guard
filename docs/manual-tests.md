# Elle denenecekler

Buradakiler bulutta denenemez; işaretlenmemiş satır **denenmemiş** demektir.

## İlk deneme sırası
1. Windows: geri yükleme noktası, sonra `netguard try` (kurmadan). Olmazsa kurmayın.
2. Windows: elle `install`, yeniden başlatma, `uninstall`.
3. Sürümü yayımlama ([release.md](release.md)), uygulamadan **Kur**.
4. Android: günlük kullanmadığınız bir telefonda.
5. Çocuğun cihazı en son.

## 0.1 — Kural motoru
Cihazda bir şey yok.

## 0.2 — Windows hizmeti

Ayrıntılı sıra: [windows-setup.md](windows-setup.md). Geri yükleme noktası oluşturmadan başlamayın.

- [ ] `netguard try example.com 2`: example.com açılmıyor, öteki siteler açılıyor; süre bitince example.com yeniden açılıyor
- [ ] Deneme sürerken Ctrl+C ve ayrıca pencereyi kapatma: internet çalışıyor, `netguard status` "Yönlendirme yazılı: hayır"
- [ ] Deneme sürerken `nslookup example.org 8.8.8.8` yanıt almıyor (filtre), bitince alıyor
- [ ] `install`, bilgisayarı yeniden başlatma, `uninstall`: her adımdan sonra internet çalışıyor
- [ ] Hizmet çalışırken Görev Yöneticisi'nden üç kez sonlandırma: internet açık kalıyor
- [ ] Wi-Fi değiştirme, uyku ve uyanma, telefonun internet paylaşımı
- [ ] Otel tipi giriş sayfası isteyen ağ
- [ ] Tailscale açıkken: `*.ts.net` adları ve uzaktan kontrol bağlantısı
- [ ] Yedek yol: NRPT'nin çalışmadığı bir bilgisayar (iş yeri ilkesi); kaldırınca kart ayarı eski hâlinde
- [ ] WSL ve sanal makine
- [ ] Defender ve SmartScreen'in imzasız dosyaya tepkisi

## 0.3 — Yönetim ekranları

Uzaktan kontrol 5.7.2 ile.

- [ ] Bilgisayarın başında yönetici seçme, telefonda sayfayı parolayla ve parmak iziyle açma
- [ ] YouTube'u kapatma: tarayıcıda ve telefonun aynı ağında (yalnız bilgisayar etkilenmeli); hazır sitelerin adresleri yeterli mi
- [ ] Bilgisayarın hizmeti durunca sayfada ve bildirimde görünmesi
- [ ] TalkBack ile sayfayı dolaşma

## 0.4 — Saatler ve profiller

- [ ] 5 dakikalık bir saat kuralı: başlayınca kapanıyor, bitince açılıyor; bilgisayar o sırada uyuyup uyanınca da
- [ ] Süreli izin 15 dakika: bitince site yeniden kapanıyor (açık sekme bir süre sürebilir)
- [ ] "Yalnız izinliler" kipinde bir okul sitesini kayıttan izin vererek açma; kaç adım sürüyor
- [ ] Çocuk profili: bilgisayarda "Şimdi çocuk kullanıyor" açılınca ve hesap değişince kurallar değişiyor

## 0.5 — Aşma önlemleri

- [ ] Chrome, Edge ve Firefox'ta "güvenli DNS" elle Cloudflare ya da Google seçiliyken: yasaklı site açılmıyor, ayar kilitli görünüyor (`chrome://policy`, `edge://policy`, `about:policies`)
- [ ] Önlem kapatılınca, Serbest'te ve `uninstall` sonrası ilkeler eski hâlinde
- [ ] Windows Ayarlar'da ağ kartına "şifreli DNS" açıkken kurallar uygulanıyor
- [ ] Önlem açıkken Google, YouTube ve Cloudflare arkasındaki siteler olağan açılıyor (443 filtresi fazla şey kapatmıyor)
- [ ] VPN siteleri kapalıyken bilinen birkaç VPN sitesi açılmıyor; Tailscale çalışıyor
- [ ] Başka bir program 53 numaralı kapıyı ya da NRPT'yi bozunca telefona "uygulanamıyor" bildirimi

## 0.6 — Birden çok cihaz

- [ ] İki bilgisayar ortak: birinde kapatılan site ötekinde de kapanıyor; öteki kapalıyken "bekliyor", açılıp onaylanınca gidiyor
- [ ] Değişiklik beklerken uygulamayı tümüyle kapatıp açma
- [ ] İkinci telefonu yedek yapma, kural değiştirme, birinci telefon kapalıyken görevi devralma
- [ ] Durdu bildirimi iki telefona da geliyor

## 0.7 — Android motoru

Kurma: [android-setup.md](android-setup.md). Uzaktan kontrol 5.7.3 ile.

- [ ] İmzalı iki APK'nın birbirine bağlanması; başka anahtarla imzalanmış olanın bağlanamaması
- [ ] VPN izni, durum çubuğunda anahtar simgesi, yasaklı sitenin Chrome'da ve bir uygulamada açılmaması
- [ ] Wi-Fi ve mobil veri arasında geçiş, uçak kipi, yalnız IPv6 ağ
- [ ] Yeniden başlatınca ve uygulama güncellenince kendiliğinden açılması
- [ ] Başka bir VPN (Tailscale) açma: motor duruyor, yöneticiye bildirim; kapatınca kendiliğinden dönüyor
- [ ] Özel DNS'e elle bir sunucu yazma: sayfada uyarı
- [ ] Chrome'da "güvenli DNS" elle Google ya da Cloudflare: yasaklı site açılmıyor
- [ ] Serbest'te VPN kapanıyor
- [ ] Bir günlük pil kullanımı; üreticinin pil tasarrufu hizmeti durduruyor mu (Samsung, Xiaomi)
- [ ] WhatsApp, banka uygulaması, Android Auto, ekran yansıtma olağan çalışıyor
- [ ] Kaldırınca internet açık, yöneticiye bildirim

## 0.8 — Uygulamadan kurma

Uzaktan kontrol 5.7.4 ile. Önce sürüm yayımlanmalı: [release.md](release.md).

- [ ] `scripts/release.sh`'in kendi bilgisayarınızda verdiği `netguard.exe` özeti uygulamadakiyle aynı
- [ ] Windows: Kur, yönetici onayı, indirme yüzdesi, bitince yönetici seçme; onayı reddetme; internet yokken
- [ ] Windows: eski sürüm kuruluyken Güncelle; kurallar kalıyor
- [ ] Android: ilk kez yükleme izni, kurma onayı, sonra VPN izni; vazgeçme
- [ ] Android: başka anahtarla imzalı APK'nın reddedilmesi; Play Protect uyarısı
- [ ] Windows Defender'ın inen dosyaya tepkisi

## 1.0

- [ ] Windows, yedek yol etkinken yeni bir ağ kartı takma (USB ağ kartı, telefondan paylaşım): yasaklı site ondan da açılmıyor
- [ ] [Kılavuzu](user-guide.md) baştan izleyerek kurma; adların ekrandakiyle aynı olması

## 1.0.1

- [ ] Windows: yoğun DNS yükü altında yasaklı site kapalı kalıyor, durum "uygulanıyor"
- [ ] Windows: güncelleme yarıda kalınca eski sürüm yeniden çalışıyor
- [ ] Windows: temiz kurulumda ve 1.0.0'ın üstüne kurulumda veri klasörü yalnız yöneticiye ve sisteme açık
- [ ] Android: Serbest'e alıp hemen "Yasaklılar kapalı"ya dönme (art arda birkaç kez): VPN yeniden açılıyor
- [ ] Android: başka bir VPN açıkken uygulama güncellenince o VPN açık kalıyor
- [ ] Windows ve Android: saat kuralı varken cihazın saat dilimi değişince kural kaymıyor, yöneticiye uyarı geliyor; Windows'ta yeniden başlatınca da
- [ ] Windows ve Android: bir saat kuralı değiştirilince yeni dilim geçerli oluyor, uyarı kalkıyor
- [ ] Windows: uzaktan kontrol hizmeti yeniden başlayınca kanal yeniden bağlanıyor, bu arada kurallar sürüyor
- [ ] Mac ya da iPhone'dan kopyalanan "örnek.com" doğru adla ekleniyor

## 1.1 — Kendi uygulaması

Bulutta sınanan: kapının iki dildeki hâli, ekranlar, Android derlemesi. **Windows uygulaması hiç derlenmedi.**

- [ ] Windows: `scripts/release.sh` ile derleme; zip'i Program Files'a açma, yönetici onayı, simge ve başlık
- [ ] Windows: motor kurulu değilken **Kur**; 1.0.1 kuruluyken **Güncelle**; kurallar kalıyor
- [ ] Windows: ilk parola, site kapatma, pencereyi kapatıp açınca kilitli; beş yanlışta bekleme; hizmet durunca "çalışmıyor"
- [ ] Windows: yönetici olmayan bir programın `netguard-app` kanalını açamaması
- [ ] Android: simge ve temalı simge, ilk parola, VPN izni, site kapatma; arkaya alınca kilitleniyor, izin penceresinden dönünce kilitlenmiyor
- [ ] Android: uygulama açıkken ve kapandıktan sonra bellek ve pil; APK boyutu
- [ ] Telefonu Uzaktan Kontrol'den yönetici yapma, uygulamanın yalnız durumu göstermesi; **Bırak** ve yeniden üstlenme
- [ ] İngilizceye geçiş; seçim yeniden açınca kalıyor

## 1.2 — Yeni ekranlar

Sınanan: ekranlar, sahte bir cihaza ve gerçek motorun çekirdeğine karşı.

- [ ] Telefonda ve bilgisayarda [tablodaki](screens-1.2.md) her satır yeni yerinde
- [ ] Özel süre (ör. 2 saat 5 dakika) cihazda o kadar sürüyor, sonra eski kural dönüyor
- [ ] Listede olmayan bir siteye süreli izin: süre bitince yeniden kapalı
- [ ] Cihaz kapalıyken iki değişiklik, birinden vazgeçme; cihaz açılınca yalnız öteki gidiyor
- [ ] Son 24 saatin grafiği cihazdaki kayıtla aynı
