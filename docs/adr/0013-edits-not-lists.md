# ADR-0013: Ekran listeyi değil, değişikliği saklar

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Öneri

## Bağlam
Cihaz eski sırayla gelen listeyi reddeder (ADR-0006). Bağlantı koptuğunda ya da liste başka yerden değiştiğinde yöneticinin yaptığı kaybolmamalı, başkasının yaptığı da silinmemeli.

## Karar
Her dokunuş küçük bir değişikliktir (`GuardEdit`: bölüm, kimlik, yeni değer). Gönderirken cihazdaki listenin üstüne konur ve sıra bir artırılır; `stale` gelirse liste yeniden okunup değişiklik onun üstüne tekrar yapılır. Cihaza ulaşılamazsa bekler, cihaz reddederse geri alınır. Aynı kayda yapılan son değişiklik geçerlidir.

Durum üç sözcükle görünür: **Bekliyor** (cihaza gitmedi), **Gönderildi** (cihaz kaydetti, uygulamıyor), **Uygulandı**.

## Sonuçlar
- Aynı değişiklik birden çok cihaza yollanabilir (0.6).
- Ekranın bilmediği alanlar listede olduğu gibi kalır.
