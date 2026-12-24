# ADR-0001: Ayrı depo, ayrı motor

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı

## Bağlam
Güvenlik ağı uzaktan kontrolün içinde açılacak, ama yalnız denetlenecek cihaza kurulacak ve ileride tek başına bir uygulama olabilecek.

## Karar
`network-guard`: motorlar, kurallar, yönetim ekranları ve sözleşme. `remote-control`: eşleşme, şifreli bağlantı, parola denetimi ve isteği motora ileten köprü. Depolar birbirinin iç kodunu kullanmaz; arada yalnız [sözleşme](0005-contract.md) vardır. Kurallar ve yönetici listesi motorun kendi klasöründe durur.

## Değerlendirilen seçenekler
- **Uzaktan kontrol servisine eklemek:** tek program olurdu, ama DNS hatası uzaktan kontrolü de düşürür ve herkese inerdi.

## Sonuçlar
- Olumlu: motor kendi başına güncellenir.
- **Maliyet:** yeni ekran, uygulamanın da yeni sürümünü ister.
