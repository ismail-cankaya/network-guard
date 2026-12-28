# 1.2 ekranları: eski yer, yeni yer

1.1'de bütün kurallar tek uzun sayfadaydı. 1.2'de başlıklara ayrılır: **Özet, Siteler, Zaman, Kişiler, Koruma ve yönetim**. Genişliği en az 720 olan yerde başlıklar sekmedir ve içerik iki sütundur; telefonda Özet ilk sayfadır, ötekiler kutularından açılır. Bir satırın görünme koşulu 1.1'dekiyle aynıdır.

| 1.1'deki yeri | 1.2'deki yeri | Kod (`packages/netguard_ui/lib/src`) |
|---|---|---|
| Durum satırı (Bekliyor, Gönderildi, Uygulandı), Gönder | Özet; uygulanmamışsa her başlığın üstünde | `view.dart` `_delivery` |
| Uyarılar: kurallar okunamadı, saat dilimi değişti, bekleyen yapılamadı | Özet ve her başlığın üstü | `view.dart` `_warnings` |
| İnternet: dört kip | Siteler | `view.dart` `_modes` |
| Yasaklı ve izinli siteler, site ekle, çıkar | Siteler; yasaklama Özet'te de | `sites.dart`, `view.dart` `_quick` |
| Süreli izin: sürenler, Bitir, yeni izin ya da yasak | Zaman; yenisi Özet'te de | `passes.dart` |
| Saatler | Zaman → Haftalık saatler | `schedules.dart` |
| Profiller | Kişiler → Kuralı farklı olanlar | `profiles.dart` |
| Aşma önlemleri | Koruma ve yönetim → Kuralı aşmayı önle | `protect.dart` |
| Ortak kurallar | Koruma ve yönetim | `shared.dart` |
| Site neden kapalı? | Özet → Neden kapalı? | `log.dart` `LogSummary`, `check.dart` |
| Kapatılan siteler | Özet → Listeyi aç | `log.dart` |
| Yönetici | Koruma ve yönetim → Yönetici ve yedek | `managers.dart` |
| Denetim günlüğü | Koruma ve yönetim | `view.dart` `_auditRow` |
| Ebeveyn parolasını değiştir (kendi uygulaması) | Koruma ve yönetim | `view.dart` `_management` |
| Parmak iziyle aç | Koruma ve yönetim | `view.dart` `_management` |
| Yeni kapatılan site bir süre çalışabilir notu | Siteler | `view.dart` `_content` |
| Kur, güncelle, VPN izni, ilk parola, kilit, yönetici seçilmemiş, başka cihaz yönetiyor | Aynı yer: sayfanın kendisi | `view.dart` `_body` |

**Yeni:** son 24 saatte engellenen denemelerin grafiği; 2 saat ve özel süre; süreli izinde listede olmayan site; "Geri kalan herkes"; bekleyen değişikliklerin tek tek görünmesi ve vazgeçilmesi; her değişiklikten sonra "Cihaz: ne yapıldı" iletisi.

**Sınırlar**

- Süreli izin en çok 1 gündür; bunu motor koyar. 4 saat artık özel süreyle seçilir.
- Onay, değişiklik anında değil sayfa açılırken istenir: motor kuralları onaysız göstermez.
