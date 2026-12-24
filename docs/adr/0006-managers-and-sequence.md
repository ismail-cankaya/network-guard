# ADR-0006: Yönetici, kanıt ve sıra numarası

- **Durum:** Kabul
- **Tarih:** 2026-12-24
- **Karar veren:** Kullanıcı

## Bağlam
Kuralları tek bir eşli cihaz göndermeli. Telefonu çocuklar da kullanıyor. Kapalı bir telefon günler sonra eski listeyi yollayabilir.

## Karar
- İlk yönetici denetlenen cihazın başında, parolayla seçilir. Yönetici görevi devredebilir. Kaybolursa cihazın başında parolayla yenisi seçilir; kurallar kalır.
- Öteki eşli cihazlar yalnız motorun çalıştığını ve bir yönetici olduğunu görür.
- Parolayı köprü doğrular, motor `proof` olmadan kural okutmaz ve yazdırmaz.
- Eşleşmesi kalkan yönetici görevden düşer: kimliği kumanda kendisi seçtiği için aynı kimlikle eşleşen başkası devralmasın.
- Her liste bir sıra numarası taşır; cihazdakinden büyük değilse reddedilir.

## Değerlendirilen seçenekler
- **Motorun kendi parolası:** ikinci bir parola demek; kullanıcı istemedi.
- **Zaman damgası:** iki cihazın saati farklı olabilir.

## Sonuçlar
- Motor, köprünün `from` alanına güvenir. Bu yüzden kanalı yalnız sistem hizmetleri açabilir.
