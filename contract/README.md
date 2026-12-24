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

`app` kimliği Güvenlik ağının kendi uygulamasınındır; köprüden gelirse `forbidden` döner. Uygulama yönetirken `local` istek görevi alamaz ve silemez ([ADR-0023](../docs/adr/0023-own-app.md)).

Android'de aynı zarf Binder ile taşınır: `io.networkguard.engine.BRIDGE` hizmeti, tanıtıcı `io.networkguard.engine.Bridge`. İşlem 1: istek zarfı (UTF-8 baytlar) → yanıt zarfı. İşlem 2: olayların yollanacağı Binder; olaylar ona işlem 1 olarak tek yönlü gelir. Yalnız aynı anahtarla imzalı uygulama kullanabilir ([ADR-0021](../docs/adr/0021-android-bridge.md)).

## Sürüm

Köprü bağlanınca `netguard.hello` yollar; yanıtta `contract`, `minContract`, `engine`, `platform`, `features` vardır. Köprünün sürümü `minContract`–`contract` aralığında değilse kurallar olduğu gibi çalışır, ekranda "güncelle" yazar. `v` aralık dışındaysa her istek `update_required` alır.

`features` motorun bildiği bölümlerdir; ekran yalnız onları gösterir. Listede bilinmeyen bir alan varsa motor listeyi sessizce kırpmaz, `update_required` ile reddeder.

## Metotlar

| Metot | Kim | İstek → yanıt |
|---|---|---|
| `netguard.hello` | köprü | → sürümler ve `features` |
| `netguard.devices` | köprü | `paired:[{id,name}]` → `managers:[id]`. Eşleşmesi kalkan yönetici listeden çıkar |
| `netguard.person` | köprü | `people:[{id,name,kid}]`, `current:[id]` → `{}`. Cihazı kullanabilenler ve o an kullananlar; `features` içinde `person` varsa yollanır |
| `netguard.status` | herkes | → `engine`, `platform`, `features`, `hasManager`, `health{active,problem}`; yalnız yöneticiye `role`, `seq`, `applied`, varsa `rulesLost` ve `zoneChanged` (cihazın saat dilimi değişti, saat kuralları eskisiyle sürüyor) |
| `netguard.rules.get` | yönetici, kanıtla | → `list`, `applied`, `health`, `people`, varsa o an geçerli `profile` |
| `netguard.rules.put` | yönetici, kanıtla | `list` → aynı yanıt |
| `netguard.check` | yönetici, kanıtla | `site` → `site`, `block`, `reason`, `rule` |
| `netguard.log.get` | yönetici, kanıtla | → `entries:[{site,reason,count,at}]`, `keepHours` |
| `netguard.log.clear` | yönetici, kanıtla | → `{}` |
| `netguard.managers.get` | yönetici ya da cihazın başı, kanıtla | → `managers:[{id,name,role,since}]`, `paired:[{id,name}]` (köprünün son bildirdiği eşli cihazlar) |
| `netguard.managers.set` | aynı | `id`, `name`, isteğe bağlı `role`: `manager` (yoksa bu) ya da `backup`. Görevi bu cihaza verir, öncekinden alır. Yedek yalnız kendini yönetici yapabilir ve kendini çıkarabilir |
| `netguard.managers.remove` | aynı | `id` |

Olay: `netguard.changed` (durum, liste ya da yönetici değişti; içerik taşımaz).

`health.active` kuralların o an gerçekten uygulandığıdır. `applied` buna bağlıdır: liste kaydedilmiş ama uygulanamıyorsa `false`.

## Kural listesi

```json
{"seq":3,"mode":"list","sites":[{"site":"youtube.com","action":"block","name":"YouTube","with":["youtu.be"]}]}
```

- `seq` cihazdakinden büyük olmalıdır, yoksa `stale` ve cihazdaki `seq` döner. Yönetici listeyi yeniden okur, değişikliğini onun üstüne yapar.
- `mode`: `free` serbest · `list` yasaklılar kapalı · `allowlist` yalnız izinliler açık · `closed` siteler kapalı.
- `action`: `block` ya da `allow`.
- Site kuralı alt adları da kapsar. En çok 2000 site, sitede en çok 50 `with`.

İsteğe bağlı bölümler; sıra ve anlam: [ADR-0004](../docs/adr/0004-rule-priority.md), [0014](../docs/adr/0014-schedules-and-passes.md), [0015](../docs/adr/0015-profiles.md).

```json
"schedules":[{"id":"…","name":"Uyku","days":[1,2,3,4,5],"from":"22:00","to":"07:00","action":"closed","sites":[],"profile":""}],
"passes":[{"id":"…","action":"allow","sites":["youtube.com"],"minutes":30}],
"profiles":[{"id":"…","name":"Çocuk","link":"kid:…","mode":"allowlist","sites":[{"site":"okul.com","action":"allow"}]}]
```

- `schedules` en çok 100: günler 1 pazartesi – 7 pazar; `action` `closed` ise `sites` boştur, `block` ya da `allow` ise gerekir.
- `passes` en çok 100: `sites` boşsa bütün siteler; `minutes` 1–1440. Motor yerine `from` ve `until` (UTC) yazar, süresi dolanı atar; aynı kayıt dakikayla yeniden gelirse bitişi değişmez; yeni listede damgalı kayıt olduğu gibi geri yollanır.
- `profiles` en çok 20: `link` bir kişide bir kez; `mode` yoksa cihazınki.

`protect`: `{"browsers":true,"vpn":false}` seçilmemişse geçerli olandır; verilirse iki alan da yazılır. `browsers` yalnız Windows'ta tarayıcı ilkelerini kapatır, `vpn` bilinen VPN ve vekil sitelerini. Şifreli DNS sunucuları Serbest dışında hep kapalıdır. Listeler: `data/protect.json`, karar: [ADR-0017](../docs/adr/0017-bypass-protection.md).

`reason`: boş (kural yok) · `system` · `site` · `closed` · `allowlist` · `schedule` · `pass` · `dns` (şifreli DNS sunucusu) · `vpn`. `rule` sitenin adı ya da kuralın kimliğidir.

## Hata kodları

`invalid` · `unknown_method` · `forbidden` · `proof_required` · `stale` · `update_required` · `internal`

## Örnekler

`vectors/` altındaki dosyaları her motor ve her köprü kendi testinde koşar:

| Dosya | Ne sınar |
|---|---|
| `messages.json` | Boş bir motora sırayla istekler ve yanıtları |
| `app.json` | Kendi uygulamasının kapısı: `via` isteğin yolu, `wait` önceki adımdan geçen saniye |
| `rules.json` | Liste, an, sorulan ad → karar |
| `lists.json` | Listenin denetimi |
| `domains.json` | Yazılan adres → alan adı |
| `dns.json` | DNS iletileri |

`data/` motorların ortak listeleridir.

## Olaylar

| Olay | `data` |
|---|---|
| `netguard.changed` | `{}`; durum ya da liste değişti |
| `netguard.alert` | `what`; yöneticilere bildirilir. `inactive`: motor çalışıyor ama kurallar uygulanamıyor. `vpn`: Android'de başka bir VPN açıldı. `timezone`: cihazın saat dilimi değişti, saat kuralları eskisiyle sürüyor. Bilinmeyen değer genel metinle gösterilir |

## `health.problem`

| Değer | Anlamı |
|---|---|
| (yok) | Sorun yok |
| `port` | DNS yanıtlayıcı açılamadı; kurallar uygulanmıyor |
| `redirect` | Sistem sorguları motora yollamıyor; kurallar uygulanmıyor, internet açık |
| `direct_dns` | Kurallar uygulanıyor, ama programların doğrudan DNS'i kapatılamadı |
| `browsers` | Kurallar uygulanıyor, ama tarayıcı ilkeleri yazılamadı |
| `vpn` | Android: başka bir VPN açık; kurallar uygulanmıyor |
| `vpn_permission` | Android: VPN izni verilmemiş; kurallar uygulanmıyor |
| `private_dns` | Android: elle yazılmış Özel DNS kuralları aşıyor |

Bilinmeyen değer "uygulanamıyor" diye gösterilir. "Serbest" kipinde `active` doğrudur: istenen bir şey yoktur.
