# OpsKit – Logs & Services Modülü

## 1. Modülün Amacı

OpsKit, Linux sistemlerinde sık gerçekleştirilen sistem yönetimi işlemlerini otomatikleştirmek amacıyla Bash Scripting kullanılarak geliştirilen modüler bir komut satırı aracıdır (CLI).

**Logs & Services modülü**, Linux sistemlerinde log dosyalarının analiz edilmesini ve sistem servislerinin durumlarının kontrol edilmesini kolaylaştırmak amacıyla geliştirilmiştir.

Bu modül sayesinde kullanıcılar birden fazla Linux komutunu ayrı ayrı çalıştırmak yerine, tek bir OpsKit komutuyla log kayıtlarını analiz edebilir, servis durumlarını görüntüleyebilir ve sistem teşhis raporları oluşturabilir.

Modülün temel hedefleri:

- Log dosyalarında hata kayıtlarını tespit etmek.
- Belirli kelime veya ifadeleri içeren kayıtları filtrelemek.
- En sık tekrarlanan hata mesajlarını belirlemek.
- Servis günlüklerini `journalctl` üzerinden incelemek.
- Sistem servislerinin durumlarını kontrol etmek.
- Başarısız servisleri listelemek.
- Otomatik sistem teşhis raporları için özet veriler üretmek.

## 2. Modülün Dosya Yapısı

Logs & Services modülü iki Bash dosyasından oluşmaktadır.

```text
OpsKit/
├── ops
├── modules/
│   ├── logs.sh
│   └── services.sh
└── README_LOGS_SERVICES.md
```

`modules/logs.sh` dosyası log analizi işlemlerinden, `modules/services.sh` dosyası ise servis durumlarının kontrol edilmesinden sorumludur.

Bu dosyalar, ana `ops` komut dosyası tarafından `source` yöntemiyle yüklenerek kullanılır.

## 3. Logs Modülü

**Dosya:** `modules/logs.sh`

Bu modül, log dosyalarının ve systemd servis günlüklerinin analiz edilmesini sağlar.

### 3.1. logs_analyze

`logs_analyze` fonksiyonu, bir servis adını veya log dosyası yolunu parametre olarak alır.

İsteğe bağlı olarak bir arama kelimesi de verilebilir.

**Kullanım:**

```bash
./ops logs nginx
```

Bu komut, Nginx servisine ait erişilebilir journal kayıtlarını görüntüler.

```bash
./ops logs nginx "error"
```

Bu komut, Nginx günlüklerinde `error` ifadesini içeren kayıtları arar.

Bir log dosyası üzerinde analiz yapmak için:

```bash
./ops logs ./tests/fixtures/osman-check.log
```

Bu komut, belirtilen dosyanın son 1000 satırındaki hata seviyeli kayıtları analiz eder.

Belirli bir ifadeyi aramak için:

```bash
./ops logs ./tests/fixtures/osman-check.log "connection timeout"
```

**Kullanılan Linux komutları:**

| Komut | Görevi |
|---|---|
| `grep` | Log kayıtlarında metin arama |
| `awk` | Kayıtları alanlarına ayırma ve işleme |
| `tail` | Log dosyasının son satırlarını alma |
| `sort` | Hata mesajlarını sıralama |
| `uniq` | Tekrarlanan mesajları sayma |
| `journalctl` | Servis günlüklerini görüntüleme |

### 3.2. Hata Seviyesine Göre Filtreleme

Log dosyalarında yalnızca `error` kelimesini aramak bazı yanlış eşleşmelere neden olabilir.

Örneğin:

```text
INFO no errors detected
```

Bu kayıt hata olmadığını bildirmesine rağmen `errors` kelimesini içerir.

Bu sorunu azaltmak amacıyla modülde desteklenen log biçimlerinde mesajın içeriği yerine log seviyesi dikkate alınır.

Örneğin:

```text
2026-12-02T10:00:00Z INFO no errors detected
2026-12-02T10:00:01Z ERROR connection timeout
2026-12-02T10:00:02Z FATAL initialization failed
```

Bu örnekte `INFO` kaydı hata olarak değerlendirilmezken `ERROR` ve `FATAL` kayıtları hata analizine dahil edilir.

Böylece desteklenen log biçimlerinde daha doğru hata sınıflandırması yapılır.

### 3.3. En Sık Tekrarlanan Hataların Belirlenmesi

Modül, tekrar eden hata mesajlarını sayarak kullanıcıya sıklık tablosu sunar.

Örneğin:

```text
2026-12-02T10:00:01Z ERROR connection timeout
2026-12-02T10:00:02Z ERROR permission denied
2026-12-02T10:00:03Z ERROR connection timeout
```

Bu kayıtlar analiz edildiğinde:

```text
ADET   MESAJ
2      ERROR connection timeout
1      ERROR permission denied
```

sonucu elde edilir.

Bu işlemde kayıtların desteklenen zaman damgası ön ekleri sadeleştirilir. Ardından `sort` ve `uniq -c` gibi Linux komutlarından yararlanılarak hata mesajları gruplanır ve sayılır.

Bu özellik, sistemde en sık karşılaşılan sorunların belirlenmesine yardımcı olur.

### 3.4. logs_summary

`logs_summary` fonksiyonu, genel sistem teşhis raporunda kullanılmak üzere log verilerini özetler.

Örnek çıktı:

```text
status=ok
source=system_journal
window=last_24h
coverage=accessible_records
priority_max=3
entry_limit=1000
error_entries=30
limit_reached=no
```

Bu fonksiyon son 24 saatte erişilebilen sistem journal kayıtları üzerinden, hata veya daha yüksek önceliğe sahip kayıtları sayar.

`error_entries` değeri kullanılan erişim, zaman ve kayıt sınırları içindeki sonucu ifade eder; sistemdeki bütün hataların kesin toplamı değildir.

Fonksiyon yalnızca `key=value` biçiminde çıktı üretir. Bu çıktı ana `ops` programı tarafından `diagnose` raporunda kullanılır.

## 4. Services Modülü

**Dosya:** `modules/services.sh`

Bu modül, Linux sistemindeki systemd servislerinin durumlarının incelenmesini sağlar.

### 4.1. services_status

`services_status` fonksiyonu, sistemdeki yüklenmiş servis birimlerini listeler.

**Kullanım:**

```bash
./ops services
```

Servisler aşağıdaki alanlarla gösterilir:

| Alan | Açıklama |
|---|---|
| `UNIT` | Servis adı |
| `LOAD` | Birim tanımının yüklenme durumu |
| `ACTIVE` | Genel etkinlik durumu |
| `SUB` | Servisin alt durumu |
| `DESCRIPTION` | Servisin açıklaması |

Kullanılan temel Linux komutu:

```bash
systemctl list-units --type=service --all --no-pager
```

Servis adlarının uzunlukları farklı olabileceğinden, terminal çıktısındaki sütunların düzenli görünmesi için dinamik sütun genişlikleriyle hizalama yapılır.

Bu sayede uzun servis isimlerinde de okunabilir bir tablo oluşturulur.

### 4.2. services_failed

`services_failed` fonksiyonu, başarısız durumda bulunan servisleri listeler.

`failed` durumundaki servisler ile `inactive` durumundaki servisler birbirinden ayrı değerlendirilir.

**Önemli:** Her `inactive` servis arızalı değildir. Bazı servisler görevlerini tamamladıktan sonra veya kullanılmadıkları zaman pasif durumda bulunabilir.

Bu nedenle başarısız servislerin belirlenmesinde `failed` durumu esas alınır.

### 4.3. services_summary

`services_summary` fonksiyonu, sistem servislerinin sayısal özetini oluşturur.

Örnek çıktı:

```text
status=ok
scope=loaded_units
total_count=126
active_count=33
inactive_count=93
failed_count=0
other_count=0
```

Alanların anlamları:

| Alan | Açıklama |
|---|---|
| `status` | Sorgunun gerçekleştirilme durumu |
| `scope` | Sorgunun kapsamı |
| `total_count` | Toplam yüklenmiş servis birimi sayısı |
| `active_count` | Aktif servis sayısı |
| `inactive_count` | Pasif servis sayısı |
| `failed_count` | Başarısız servis sayısı |
| `other_count` | Diğer durumlardaki servis sayısı |

Fonksiyon, başka programlar tarafından işlenebilmesi için yalnızca `key=value` satırları üretir.

Servis bilgilerine erişilemediğinde bilinmeyen sayılar sıfır olarak gösterilmez; uygun durum bilgisiyle birlikte `unknown` kullanılır.

## 5. OpsKit Ana Komut Sistemi ile Entegrasyon

Logs & Services modülleri, ekip tarafından belirlenen ortak fonksiyon adlarına uygun olarak geliştirilmiştir.

**Logs modülü:**

```text
logs_analyze
logs_summary
```

**Services modülü:**

```text
services_status
services_failed
services_summary
```

Ana `ops` dosyası bu fonksiyonları çağırarak gerekli işlemleri gerçekleştirir.

Kullanıcıya gösterilen normal çıktılarda OpsKit'in ortak çıktı yardımcıları kullanılır:

- `ops_header`: Başlık gösterme
- `ops_kv`: Etiket ve değer gösterme
- `ops_ok`: Başarılı işlem mesajı
- `ops_warn`: Uyarı mesajı
- `ops_err`: Hata mesajı

Özet fonksiyonlarında ise renkli veya hizalı terminal çıktısı yerine sade `key=value` formatı kullanılır.

Bu ayrım, otomatik raporlama sisteminin verileri doğru şekilde işlemesini sağlar.

## 6. Sistem Teşhis Raporu

OpsKit, bütün modüllerden aldığı bilgileri birleştirerek sistem teşhis raporu oluşturabilir.

**Normal rapor:**

```bash
./ops diagnose
```

**JSON raporu:**

```bash
./ops diagnose --json
```

Bu işlemlerde `logs_summary` ve `services_summary` fonksiyonlarından alınan bilgiler ana program tarafından rapora eklenir.

JSON oluşturma işlemi modüllerin değil, ana `ops` komut dosyasının sorumluluğundadır.

## 7. Ubuntu WSL2 Ortamında Gerçekleştirilen Testler

Logs & Services modülleri, 2 Aralık 2026 tarihinde Ubuntu WSL2 ortamında test edilmiştir.

**Test ortamı:**

```text
Hostname: DESKTOP-L7MKA05
Platform: Ubuntu / WSL2
Kernel: 6.18.58.1-microsoft-standard-WSL2
```

### 7.1. Servis Kontrolü

Çalıştırılan komut:

```bash
./ops services
```

Servisler başarıyla listelenmiş ve başarısız servis sorgusu gerçekleştirilmiştir.

Elde edilen servis özeti:

```text
total_count=126
active_count=33
inactive_count=93
failed_count=0
other_count=0
```

### 7.2. Nginx Log Kontrolü

Çalıştırılan komut:

```bash
./ops logs nginx
```

Nginx servisinin başlatılma, durdurulma ve yeniden başlatılma kayıtları başarıyla görüntülenmiştir.

Bu test, `journalctl` aracılığıyla servis günlüklerine erişilebildiğini göstermiştir.

### 7.3. Log Dosyası Hata Analizi

Örnek log dosyasında aşağıdaki hata mesajları tespit edilmiştir:

```text
2 ERROR connection timeout
1 ERROR permission denied
```

`INFO no errors detected` kaydı hata listesine dahil edilmemiştir.

Bu sonuçlar, desteklenen log biçimlerinde hata seviyesi filtrelemesinin ve tekrar sayımının beklendiği gibi çalıştığını göstermiştir.

### 7.4. Log Özeti Testi

`logs_summary` fonksiyonunun çıktısı:

```text
status=ok
source=system_journal
window=last_24h
coverage=accessible_records
priority_max=3
entry_limit=1000
error_entries=30
limit_reached=no
```

Bu testte, belirtilen zaman ve erişim kapsamındaki 30 hata öncelikli journal kaydı raporlanmıştır.

### 7.5. Genel Teşhis ve JSON Testi

Aşağıdaki komutlar başarıyla çalıştırılmıştır:

```bash
./ops diagnose
./ops diagnose --json
```

Üretilen raporlarda `services` ve `logs` modüllerine ait alanlar doğru şekilde görüntülenmiştir.

JSON çıktısı ayrıca şu komutla sözdizimi açısından doğrulanmıştır:

```bash
./ops diagnose --json | python3 -m json.tool
```

## 8. Hata Kontrolü ve Güvenlik

Modüllerde aşağıdaki durumlar için kontrol mekanizmaları bulunmaktadır:

- Log dosyasının bulunamaması
- Dosyanın okunamaması
- Hatalı veya eksik parametre verilmesi
- Gereken Linux komutlarının bulunmaması
- systemd yöneticisine erişilememesi
- Arama sonucunda eşleşen kayıt bulunmaması

Modüller varsayılan olarak yalnızca okuma işlemleri gerçekleştirir.

Servislerin başlatılması, durdurulması veya sistem yapılandırmasının değiştirilmesi hedeflenmemiştir.

## 9. Bilinen Sınırlamalar

- Log seviyesi analizi, desteklenen log biçimleriyle sınırlıdır.
- Farklı uygulamaların özel log formatları için ek ayrıştırma kuralları gerekebilir.
- Journal kayıtları kullanıcının erişim izinlerine bağlı olarak sınırlı olabilir.
- Log özeti belirli bir zaman aralığı ve kayıt sınırı kullanır.
- `inactive` servisler otomatik olarak başarısız kabul edilmez.
- Modüller Linux ve systemd tabanlı sistemleri hedefler.

## 10. Sonuç

OpsKit Logs & Services modülü, Linux sistemlerinde log analizi ve servis kontrollerini daha kolay, düzenli ve yeniden kullanılabilir hâle getirir.

Log kayıtlarının hata seviyelerine göre filtrelenmesi, sık tekrarlanan hata mesajlarının sayılması, servis durumlarının izlenmesi ve standart rapor verilerinin oluşturulması sayesinde sistem yönetimi işlemleri tek bir komut satırı aracı altında birleştirilmiştir.

Modüller, OpsKit'in genel teşhis ve JSON raporlama sistemine entegre edilmiş ve Ubuntu WSL2 ortamında test edilmiştir.

**Geliştiren:** Osman  
**Modül:** Logs & Services  
**Proje:** OpsKit – Linux Operations Toolkit
