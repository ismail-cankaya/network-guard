# ADR-0009: Doğrudan DNS'i oturuma bağlı filtre kapatır

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı (plan), Claude (ayrıntı)

## Bağlam
Bir program Windows'a sormadan dışarıdaki bir DNS sunucusuna sorabilir.

## Karar
Windows Filtreleme Platformu'nda dışarıya 53 ve 853 kapıları (UDP, TCP) kapatılır. İzinliler: motorun kendisi, bilgisayarın içi, başka programların NRPT'ye yazdığı sunucular. Filtreler **dinamik oturumla** eklenir; süreç ölünce Windows kaldırır. Filtre, yönlendirme çalıştıktan sonra eklenir ve ondan önce kalkar. Eklenemezse kurallar yine uygulanır, durumda "direct_dns" yazar.

Kitaplık: `github.com/tailscale/wf` (BSD-3).

## Değerlendirilen seçenekler
- **Güvenlik duvarı kuralı:** kalıcıdır, yarım kalırsa internet kesilir.
- **Kendi sürücümüz:** imza ve bakım ister.

## Sonuçlar
- 443 üzerinden giden şifreli DNS bu filtreye takılmaz; ayrı önlem ister.
- WSL ve sanal makinelerin trafiği denetlenmeyebilir.
