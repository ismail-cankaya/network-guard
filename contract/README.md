# `netguard.*` sözleşmesi — sürüm 1

Uzaktan kontrol (köprü) ile motor arasındaki tek bağ budur; iki depo birbirinin iç kodunu kullanmaz. Karar: [ADR-0005](../docs/adr/0005-contract.md).

## Taşıma ve zarf

Yerel kanaldan UTF-8 JSON, satır başına bir mesaj, en çok 1 MiB. Windows'ta kanalın adı `\\.\pipe\netguard-engine`; yalnız SYSTEM açabilir. Köprü, karşısındakinin de SYSTEM olduğunu denetler. Android'de aynı metin Binder ile gider.

```json
{"v":1,"id":7,"method":"netguard.rules.get","from":{"id":"…","name":"Telefon","proof":true},"params":{}}
{"v":1,"id":7,"result":{}}
{"v":1,"id":7,"error":{"code":"stale","message":"…","data":{"seq":4}}}
{"v":1,"event":"netguard.changed","data":{}}
```

`from`'u **köprü** doldurur, kumandadan geleni kullanmaz:

| Alan | Anlamı |
|---|---|
| `id`, `name` | Eşleşme kimliği ve adı |
| `local` | İstek denetlenen cihazın başındaki uygulamadan |
| `proof` | Köprü parolayı ya da parmak izini doğruladı |
| `bridge` | Köprünün kendi isteği |

## Sürüm

Köprü bağlanınca `netguard.hello` yollar; yanıtta `contract`, `minContract`, `engine`, `platform`, `features` vardır. Köprünün sürümü `minContract`–`contract` aralığında değilse kurallar olduğu gibi çalışır, ekranda "güncelle" yazar. `v` aralık dışındaysa her istek `update_required` alır.

`features` motorun bildiği bölümlerdir; ekran yalnız onları gösterir. Listede bilinmeyen bir alan varsa motor listeyi sessizce kırpmaz, `update_required` ile reddeder.

## Metotlar

| Metot | Kim | İstek → yanıt |
|---|---|---|
| `netguard.hello` | köprü | → sürümler ve `features` |
| `netguard.devices` | köprü | `paired:[{id,name}]` → `managers:[id]`. Eşleşmesi kalkan yönetici listeden çıkar |
| `netguard.status` | herkes | → `engine`, `platform`, `features`, `hasManager`, `health{active,problem}`; yalnız yöneticiye `role`, `seq`, `applied`, `rulesLost` |
| `netguard.rules.get` | yönetici, kanıtla | → `list`, `applied`, `health` |
| `netguard.rules.put` | yönetici, kanıtla | `list` → aynı yanıt |
| `netguard.log.get` | yönetici, kanıtla | → `entries:[{site,reason,count,at}]`, `keepHours` |
| `netguard.log.clear` | yönetici, kanıtla | → `{}` |
| `netguard.managers.get` | yönetici ya da cihazın başı, kanıtla | → `managers:[{id,name,role,since}]`, `paired:[{id,name}]` (köprünün son bildirdiği eşli cihazlar) |
| `netguard.managers.set` | aynı | `id`, `name`: görevi bu cihaza verir, öncekinden alır |
| `netguard.managers.remove` | aynı | `id` |

Olay: `netguard.changed` (durum, liste ya da yönetici değişti; içerik taşımaz).

`health.active` kuralların o an gerçekten uygulandığıdır. `applied` buna bağlıdır: liste kaydedilmiş ama uygulanamıyorsa `false`.

## Kural listesi

```json
{"seq":3,"mode":"list","sites":[{"site":"youtube.com","action":"block","name":"YouTube","with":["youtu.be"]}]}
```

- `seq` cihazdakinden büyük olmalıdır, yoksa `stale` ve cihazdaki `seq` döner. Yönetici listeyi yeniden okur, değişikliğini onun üstüne yapar.
- `mode`: `free` serbest · `list` yasaklılar kapalı · `closed` siteler kapalı.
- Site kuralı alt adları da kapsar. En çok 2000 site, sitede en çok 50 `with`.

## Hata kodları

`invalid` · `unknown_method` · `forbidden` · `proof_required` · `stale` · `update_required` · `internal`

## Örnekler

`vectors/` altındaki dosyaları her motor ve her köprü kendi testinde koşar:

| Dosya | Ne sınar |
|---|---|
| `messages.json` | Boş bir motora sırayla istekler ve yanıtları |
| `rules.json` | Liste, an, sorulan ad → karar |
| `lists.json` | Listenin denetimi |
| `domains.json` | Yazılan adres → alan adı |
| `dns.json` | DNS iletileri |

`data/` motorların ortak listeleridir.

## `health.problem`

| Değer | Anlamı |
|---|---|
| (yok) | Sorun yok |
| `port` | DNS yanıtlayıcı açılamadı; kurallar uygulanmıyor |
| `redirect` | Sistem sorguları motora yollamıyor; kurallar uygulanmıyor, internet açık |
| `direct_dns` | Kurallar uygulanıyor, ama programların doğrudan DNS'i kapatılamadı |

Bilinmeyen değer "uygulanamıyor" diye gösterilir. "Serbest" kipinde `active` doğrudur: istenen bir şey yoktur.
