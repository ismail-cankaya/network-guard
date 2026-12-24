# ADR-0014: Saat kuralları ve süreli izin

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Öneri (sıra ADR-0004'e uyar)

## Karar
**Saat kuralı** gün, başlangıç ve bitiş taşır; üç türü vardır:
- *Bütün siteler kapalı:* o saatlerde site izinleri de geçmez (en katı olan geçerli). Yalnız süreli izin açar.
- *Seçilen siteler kapalı* ve *seçilen siteler açık:* o saatlerde aynı satırdaki sürekli site kuralının yerine geçer. İki saat kuralı çakışırsa yasak kazanır.

Bitiş başlangıçtan küçükse ertesi gün biter; gün, başlangıcın günüdür. Eşitse tam gündür. Saat cihazın yerel saatidir.

**Süreli izin/yasak** dakikayla gönderilir, en çok 24 saat. Başlangıcı ve bitişi motor kendi saatiyle yazar: iki cihazın saati farklı olabilir. Saat başlangıçtan öncesine alınırsa izin biter, yasak sürer.

Serbest kipte ikisi de uygulanmaz.

## Sonuçlar
- Bekleyen bir süreli izin, cihaza ulaştığı anda başlar.
- **Sınır:** saati ileri almak saat kurallarını kaydırır. Windows'ta bunun için yönetici yetkisi gerekir; dijital denge saat değişikliğini bildirir.
- **Sınır:** Windows'ta saat dilimi değişirse hizmet yeniden başlayana kadar eski dilim kullanılır.
