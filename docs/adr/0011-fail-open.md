# ADR-0011: Motor durursa internet açık kalır

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı

## Bağlam
Bozulan bir denetim, bilgisayarı internetsiz bırakmamalı; kural ihlali internet kesintisinden daha hafiftir.

## Karar
- Olağan durmada sıra: filtre, yönlendirme, en son yanıtlayıcı. Arada yanıtsız an kalmaz.
- Çökerse Windows hizmeti iki kez yeniden başlatır (1 ve 5 sn). Üçüncüde `netguard restore` çalışır, internet açılır, hizmet kapalı kalır.
- Hizmet her başladığında önce eski ayarı temizler.
- `install` başlatamazsa kendini geri alır; güncellemede eski sürüme döner.
- `netguard try` kurmadan, süreyle dener ve aynı kodu kullanır.

## Değerlendirilen seçenekler
- **Durunca her şeyi kapatmak:** uzaktan düzeltmek de olanaksızlaşırdı.

## Sonuçlar
- Yönetici hesabı olan biri motoru durdurabilir; yöneticiye bildirim gider (uzaktan kontrol tarafı).
- Çökme ile yeniden başlama arasında adlar en çok birkaç saniye çözülmez.
