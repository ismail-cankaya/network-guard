# Kod açıklaması

## Özet
Motor üç katmandır: **kural** (`internal/rules`, saf kod), **DNS** (`internal/dns`) ve ikisini saklama ve sözleşmeyle birleştiren **çekirdek** (`internal/core`). İşletim sistemine dokunan bölüm ayrıdır.

Bir sorgunun yolu: program site adını sorar → yanıtlayıcı soruyu çözer → `Engine.Blocked` listeye bakar → kapalıysa "böyle bir ad yok", değilse olağan DNS sunucusunun yanıtı.

Bir kuralın yolu: yönetici → uzaktan kontrol (parola, denetim günlüğü) → köprü → `Engine.Handle` → önce dosya, sonra bellek → bir sonraki sorgu yeni kuralla.

## Ayrıntı

### `contract`
Zarf, metot adları, hata kodları; `vectors` ve `data` programın içine gömülür.

### `internal/rules`
- `Normalize`: yazılan adresi sade alan adına çevirir. Türkçe harfli adlar punycode olur; "İ" önce "i" yapılır.
- `Parse`: listeyi çözer ve denetler. Bilinmeyen alan `ErrNewer`.
- `List.Decide`: karar. Saat dışarıdan verilir.

### `internal/dns`
- `ParseQuestion`, `Reply`: yalnız soru bölümü okunur. Etiketin içinde nokta olan ad reddedilir, yoksa başka bir ada benzetilebilirdi.
- `Server`: UDP ve TCP. Aynı anda en çok 512 sorgu; fazlası düşer, istemci yeniden sorar.

### `internal/core`
- Dosyalar: `rules.json`, `managers.json`, `blocked.json`. Yazma geçici dosya ve yeniden adlandırmayla yapılır. Bozuk dosya `.bad` olur, motor boş listeyle açılır ve yönetici bunu görür.
- `Engine.Serve`: köprü bağlantısı. Köprü okumazsa olaylar düşer, motor beklemez.
