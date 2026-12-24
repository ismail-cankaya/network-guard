# Güvenlik ağı

[Uzaktan kontrol](https://github.com/ismail-cankaya/remote-control) uygulamasının ayrı indirilen eklentisi: bir cihazda seçilen siteleri kapatır. Her cihaz kendi internetini kendisi denetler, sürekli açık bir sunucu gerekmez. Kuralları eşli cihazlardan biri, **yönetici**, gönderir.

> Geliştirme sürüyor. Gerçek cihazda denenmeyenler: [docs/manual-tests.md](docs/manual-tests.md).

## Depoda ne var

| Yer | İçerik |
|---|---|
| [`contract/`](contract/README.md) | Uzaktan kontrol ile motor arasındaki `netguard.*` sözleşmesi, iki tarafın da sınandığı örnekler, ortak listeler |
| `internal/rules` | Kural motoru: bir site açık mı, kapalı mı |
| `internal/dns` | Bilgisayarın içindeki DNS yanıtlayıcı |
| `internal/core` | Kuralların ve yönetici listesinin saklanması, isteklerin yanıtlanması |
| [`docs/`](docs/code-overview.md) | Kod açıklaması, [kararlar](docs/adr/README.md), elle denenecekler |

## Sınama

```sh
go vet ./... && go test ./...
```

## Kurallar

- Her sürüm kendi `feature/<sürüm>-<ad>` dalında. `test` ve `main` depo sahibinin onayını ister.
- Her karar için bir [ADR](docs/adr/README.md). Bir özellik ancak yapılınca arayüzde görünür.
- İmza anahtarı, parola, kişisel bilgi ve bir cihazın kuralları depoya girmez.
