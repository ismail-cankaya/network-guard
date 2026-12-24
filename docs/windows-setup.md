# Windows'ta kurma ve kaldırma

> Bu sürüm gerçek bir bilgisayarda henüz denenmedi. Önce geri yükleme noktası, sonra kurmadan deneme.

## 1. Geri yükleme noktası
1. Başlat'a **Geri yükleme noktası oluştur** yazın ve açın.
2. Sistem sürücüsü "Kapalı" görünüyorsa **Yapılandır → Sistem korumasını aç**.
3. **Oluştur**'a basın, "netguard öncesi" yazın ve bitmesini bekleyin.

## 2. Kurmadan dene
Başlat'a sağ tıklayıp **Terminal (Yönetici)** açın, dosyanın olduğu klasörde:

```powershell
.\netguard.exe try example.com 2
```

İki dakika boyunca example.com açılmamalı, öteki siteler açılmalı. Süre bitince ya da Ctrl+C ile her şey geri alınır. Tarayıcıda önceden açık sekme bir süre daha çalışabilir.

## 3. Kur

Uzaktan Kontrol 5.7.4 ile: **Ayarlar → Bu PC'ye erişim → Güvenlik ağı → Kur**. Dosya indirilir, doğrulanır, Windows yönetici onayı sorar. Aynı yerden güncellenir.

Kendi uygulamasıyla: `network-guard-app.zip` dosyasını `C:\Program Files\Network Guard App` klasörüne açın ve `network-guard.exe`'yi çalıştırın; motoru **Kur** düğmesi kurar. Program yönetici olarak çalıştığından, herkesin yazabildiği bir klasörde (İndirilenler gibi) bırakmayın.

Elle:

```powershell
.\netguard.exe install
.\netguard.exe status
```

Program `C:\Program Files\Network Guard`, kurallar `C:\ProgramData\NetworkGuard` klasöründedir. Kurmak hiçbir siteyi kapatmaz: kuralı seçilen yönetici gönderir. Aynı komut yeni sürümle çalıştırılınca günceller, kurallar kalır.

## 4. Kaldır

```powershell
& "C:\Program Files\Network Guard\netguard.exe" uninstall
```

Ayarlar → Uygulamalar'dan da kaldırılabilir. Kurallar ve yönetici listesi de silinir.

## İnternet açılmazsa
Sırayla; biri düzeltince durun:

1. `& "C:\Program Files\Network Guard\netguard.exe" restore`
2. Bilgisayarı yeniden başlatın. Yönlendirme kuralı kalıcı değildir.
3. Hizmeti elle kapatın: `sc.exe stop NetworkGuard`, `sc.exe config NetworkGuard start= disabled`, sonra yeniden başlatın.
4. Ağ kartının DNS ayarını otomatiğe alın: `Get-NetAdapter | Set-DnsClientServerAddress -ResetServerAddresses`
5. Geri yükleme noktasına dönün: Başlat → **Geri yükleme noktası oluştur → Sistem Geri Yükleme**.
