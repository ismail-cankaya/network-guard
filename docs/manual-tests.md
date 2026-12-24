# Elle denenecekler

Buradakiler bulutta denenemez; işaretlenmemiş satır **denenmemiş** demektir.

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
