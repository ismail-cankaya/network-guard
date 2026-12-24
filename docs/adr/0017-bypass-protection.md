# ADR-0017: Şifreli DNS ve VPN önlemleri

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı (önlemler planda); ayrıntılar öneri

## Bağlam
Kurallar DNS'te uygulanır. Kendi şifreli DNS'ini kullanan tarayıcı ya da VPN onları görmez.

## Karar
Serbest dışında her zaman, bütün kişiler için:
- Bilinen şifreli DNS sunucularının adları kapalıdır; izin ve süreli izin açmaz. `use-application-dns.net` da kapalıdır: Firefox bunu görünce kendi DNS'inden vazgeçer. Bu denemeler kayda girmez.
- Windows filtresi aynı sunucuların adreslerine 443'ten bağlantıyı kapatır (hizmetle birlikte kalkar).

Yöneticinin seçtiği:
- **Tarayıcıların kendi DNS'i** (seçili gelir): Chrome, Edge, Brave ve Firefox ilkeleri. Eski değerler önce dosyaya yazılır; Serbest'te, hizmet durunca, `restore` ve `uninstall` ile geri konur. Zaten istenen değerde olan ya da sonradan başkasının değiştirdiği ilkeye dokunulmaz.
- **VPN ve vekil siteleri** (seçili gelmez): iş için VPN kullanan olabilir. Site kuralı ve süreli izin bunu yener.

Hizmet çalışırken kurallar uygulanamaz olursa yöneticiye bir kez `netguard.alert {what:"inactive"}` gider; düzelene kadar yinelenmez. Hizmetin durmasını ve kaldırılmasını köprü bildirir.

## Değerlendirilen seçenekler
- **VPN programlarını motorun kapatması:** dijital denge program kısıtlamasını zaten yapıyor.
- **443'te her bilinmeyen sunucuyu incelemek:** şifreli trafiğe girmek gerekir; istemiyoruz.

## Sonuçlar
- Tarayıcılarda "kuruluşunuz tarafından yönetiliyor" yazar.
- **Sınır:** listede olmayan bir şifreli DNS sunucusu, kurulu bir VPN programı, taşınabilir başka bir tarayıcı ve sitenin IP adresini elle yazmak kuralları aşar. Yönetici yetkisi olan kişi hizmeti durdurabilir; bildirim gider.
- Listeler elle bakılır ve sürümle gelir.
