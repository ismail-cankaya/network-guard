# ADR-0016: Yalnız izinliler kipi ve "site neden kapalı"

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı (planda); ayrıntılar öneri

## Karar
"Yalnız izinliler"de izin verilmemiş her site kapalıdır. Siteler başka adreslerden de içerik alır; hangilerinin gerektiği önceden bilinemez. Bu yüzden ayrı bir öğrenme kipi yerine kayıt kullanılır: site açılır, kapatılanlar kayıtta görünür, yanlarındaki **İzin ver** ile eklenir. İzin, ekrandaki kişinin kendi "Yalnız izinliler" profili varsa ona, yoksa herkese yazılır.

`netguard.check` bir adresin o anki kararını ve nedenini söyler. Kayda girmez, yalnız yönetici sorabilir.

## Sonuçlar
- **Sınır:** bir siteyi tam açmak birkaç deneme ister.
- **Sınır:** iki site aynı içerik sunucusunu kullanıyorsa sunucuya verilen izin ikisi için de geçerlidir.
