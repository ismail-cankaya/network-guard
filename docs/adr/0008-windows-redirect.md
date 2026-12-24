# ADR-0008: Windows yönlendirmesi: önce NRPT, sonra kart ayarı

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı (plan), Claude (ayrıntı)

## Bağlam
Bütün programların sorgusu yanıtlayıcıya gelmeli, ama yarım kalmış bir ayar interneti kesmemeli.

## Karar
- Ad çözme ilkesi tablosuna (NRPT) "." kuralı yazılır; sunucusu `127.53.53.53`. Anahtar **geçicidir**: bilgisayar yeniden başlayınca kendiliğinden yoktur.
- Her yönlendirmeden sonra rastgele bir ad Windows'un kendi çözücüsüyle sorulur. Sorgu yanıtlayıcıya gelmezse yol geri alınır ve açık ağ kartlarının DNS ayarı denenir; eski ayar değiştirilmeden önce dosyaya yazılır.
- Denetim dakikada bir ve ağ değişince yinelenir. Hiçbir yol çalışmazsa her şey geri alınır, durum "redirect" olur, on dakika sonra yeniden denenir.
- Hiç liste gelmediyse ve "Serbest" kipinde sisteme dokunulmaz.

## Değerlendirilen seçenekler
- **Yalnız kart ayarı:** ağ değiştikçe bozulur, yeniden başlatmadan sonra da kalır.
- **Hosts dosyası:** alt adları kapsamaz, "yalnız izinliler" yapılamaz.

## Sonuçlar
- Grup ilkesinde ad çözme kuralı olan (iş yeri) bilgisayarda Windows yerel kuralı okumaz; kart ayarına geçilir.
- Tailscale gibi programların kendi adları için yazdığı kurallar daha özel olduğundan çalışmayı sürdürür.
