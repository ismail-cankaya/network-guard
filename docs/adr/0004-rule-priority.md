# ADR-0004: Kural sırası ve kipler

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı (ilk planın sırası aynen geçerli)

## Bağlam
Bir site için birden çok kural olabilir. Sonuç her motorda aynı ve önceden söylenebilir olmalı.

## Karar
Üstteki alttakini yener:

1. Sistemin zorunlu adresleri ve yerel ağ (`contract/data/essential.json`)
2. Süreli izin ve süreli yasak
3. Kişinin profilindeki kural
4. Herkes için kural
5. Kip

Aynı satırda hem izin hem yasak varsa **yasak** kazanır. Kipler: **Serbest**, **Yasaklılar kapalı**, **Yalnız izinliler**, **Siteler kapalı**. Serbest'te hiçbir kural uygulanmaz.

2, 3 ve Yalnız izinliler 0.4'te geldi; saat kurallarının yeri: [ADR-0014](0014-schedules-and-passes.md).

## Değerlendirilen seçenekler
- **En dar kural kazansın** (`google.com` kapalı, `classroom.google.com` açık): esnek, ama ilk planın "yasak kazanır" kararına aykırı. Gerekirse süreli izin ya da profil kullanılır.

## Sonuçlar
- Kapalı bir sitenin alt adı aynı satırda açılamaz.
- Zorunlu adresler kapatılamaz; yoksa Windows "internet yok" der, saat kayar ve saat kuralları bozulur.
