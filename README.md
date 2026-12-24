# Güvenlik ağı

Bir cihazda seçilen siteleri kapatır. [Uzaktan kontrol](https://github.com/ismail-cankaya/remote-control) uygulamasının ayrı indirilen eklentisidir; [kendi uygulamasıyla](docs/user-guide.md#tek-başına-kullanma) tek başına da kullanılır. Her cihaz kendi internetini kendisi denetler, sürekli açık bir sunucu gerekmez. Kuralları eşli cihazlardan biri, **yönetici**, gönderir.

**[Kullanım kılavuzu](docs/user-guide.md)**

> 1.1.0 gerçek cihazda henüz denenmedi: [elle denenecekler](docs/manual-tests.md).

## Depoda ne var

| Yer | İçerik |
|---|---|
| [`contract/`](contract/README.md) | Uzaktan kontrol ile motor arasındaki `netguard.*` sözleşmesi, iki tarafın da sınandığı örnekler, ortak listeler |
| `internal/rules` | Kural motoru: bir site açık mı, kapalı mı |
| `internal/dns` | Bilgisayarın içindeki DNS yanıtlayıcı |
| `internal/core` | Kuralların ve yönetici listesinin saklanması, isteklerin yanıtlanması |
| `internal/gate` | Kendi uygulamasının parola denetimi |
| `app` | Kendi uygulaması (Flutter): Windows ve Android |
| `internal/enforce`, `internal/win`, `cmd/netguard` | Windows hizmeti: yönlendirme, filtre, [kurma ve kaldırma](docs/windows-setup.md) |
| `android` | Android motoru: Go motorunun kurallarıyla aynı Kotlin çekirdek ve [ayrı APK](docs/android-setup.md) |
| `packages/netguard_ui` | Yönetim ekranları (Flutter); uygulamaya sabit sürümle girer |
| `VERSION`, `scripts/release.sh` | Sürüm numarası ve yayın dosyaları |
| [`docs/`](docs/code-overview.md) | Kod açıklaması, [kararlar](docs/adr/README.md), elle denenecekler |

## Sınama

```sh
go vet ./... && go test ./...
GOOS=windows go vet ./...
(cd packages/netguard_ui && flutter analyze && flutter test)
(cd app && flutter analyze && flutter test)
(cd android && gradle :core:test :app:assembleDebug)
```

Yayın dosyaları: `sh scripts/release.sh` → `dist/` ([yayımlama](docs/release.md))

Kullanılan kitaplıklar: [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)

## Kurallar

- Her sürüm kendi `feature/<sürüm>-<ad>` dalında. `test` ve `main` depo sahibinin onayını ister.
- Her karar için bir [ADR](docs/adr/README.md). Bir özellik ancak yapılınca arayüzde görünür.
- İmza anahtarı, parola, kişisel bilgi ve bir cihazın kuralları depoya girmez.
