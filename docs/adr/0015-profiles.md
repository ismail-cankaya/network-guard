# ADR-0015: Profiller cihazdaki kişiye bağlanır

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı (çocuk ve yetişkin profili planda); ayrıntılar öneri

## Karar
Profil bir ad, bir kişi, isteğe bağlı bir kip ve sitelerdir. Kişi dijital dengedeki Windows hesabı ya da çocuk profilidir; köprü `netguard.person` ile listeyi ve ekrandaki kişiyi bildirir. Bir kişi en çok bir profildedir.

- Profilin siteleri herkesinkinden önce gelir; kipi yoksa cihazınki geçer. Kipi "Serbest" olan profile (yetişkin) hiçbir kural uygulanmaz.
- Cihaz "Serbest" ise profiller de uygulanmaz: tek dokunuşla her şey açılır.
- Kişi bilinmiyorsa ya da profili yoksa herkesin kuralları geçerlidir. Son bilinen kişi dosyada durur, çünkü motor köprüden önce açılır.

## Sonuçlar
- **Sınır:** DNS sorgusu hangi hesaptan geldiğini taşımaz; oturumu açık öteki hesaplar da ekrandaki kişinin kurallarıyla yaşar.
- **Sınır:** Android'de tek kişi vardır.
