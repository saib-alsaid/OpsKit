# OpsKit – System Monitoring Modülü

## 1. OpsKit nedir?

OpsKit, Linux sistemlerinde sık yapılan yönetim ve kontrol işlemlerini daha kolay hale getirmek için geliştirilen bir komut satırı aracıdır (CLI – Command Line Interface).

Linux kullanan yazılım geliştiricileri, DevOps mühendisleri ve sistem yöneticileri; bilgisayarın kaynaklarını kontrol etmek, disk doluluk oranını görmek, çalışan işlemleri incelemek ve sistemin genel durumunu anlamak için çoğu zaman birden fazla komut çalıştırır.

Bu işlemleri her seferinde ayrı ayrı yapmak zaman alabilir. Ayrıca komutları hatırlamak, çıktıları yorumlamak ve aynı kontrolleri tekrar etmek zorunda kalınır.

OpsKit bu işlemleri tek ve anlaşılır komutlar altında toplar. Böylece kullanıcı, ihtiyaç duyduğu kontrolü daha hızlı ve standart bir şekilde gerçekleştirebilir.

**Temel problem:** Linux sistem yönetiminde sık tekrarlanan kontrollerin farklı komutlarla ve manuel olarak yapılması.

**OpsKit'in çözümü:** Bu kontrolleri Bash fonksiyonları içinde birleştirerek yeniden kullanılabilir komutlara dönüştürmek.

## 2. System Monitoring modülünün amacı

Bu modül, Linux bilgisayarının temel sistem kaynaklarını ve çalışma durumunu kontrol eder.

Modülün cevaplamaya çalıştığı sorular şunlardır:

- Bilgisayarın işlemci kullanımı ne durumda?
- RAM ve Swap belleğinin ne kadarı kullanılıyor?
- Disk alanının ne kadarı dolu?
- En fazla CPU veya RAM kullanan işlemler hangileri?
- Sistem ne kadar zamandır çalışıyor?
- Sistem hakkında başka bir programın okuyabileceği kısa ve standart bir özet nasıl üretilebilir?

Dosya yolu:

```text
modules/system.sh
```

Bu dosya, ana `ops` programında kullanılmak üzere Bash fonksiyonları içerir. Ana program dosyayı `source` komutuyla yüklediğinde bu fonksiyonları çağırabilir.

## 3. Modülün fonksiyonları

### 3.1 `system_status`

Sistemin temel kimlik ve çalışma bilgilerini gösterir.

Gösterdiği bilgiler:

- Hostname: Bilgisayarın ağ üzerindeki sistem adı.
- Operating System: Çalışan işletim sisteminin çekirdek ailesi.
- Kernel: Linux kernel sürümü.
- Architecture: İşlemci mimarisi.
- Uptime: Sistemin son açılışından beri geçen süre.

Kullanılan komutlar:

| Komut | Görevi |
|---|---|
| `hostname` | Makinenin adını verir. |
| `uname -s` | İşletim sistemi çekirdek adını verir. |
| `uname -r` | Kernel sürümünü verir. |
| `uname -m` | İşlemci mimarisini verir. |
| `uptime -p` | Çalışma süresini okunabilir biçimde gösterir. |

Fonksiyon, bilgileri OpsKit'in ortak çıktı fonksiyonlarıyla sunar:

- `ops_header`: Bölüm başlığını gösterir.
- `ops_kv`: Etiket ve değer biçiminde bilgi gösterir.
- `ops_ok`: İşlemin başarılı olduğunu bildirir.

### 3.2 `system_resources`

CPU, RAM ve Swap kullanımını incelemek için kullanılır.

**CPU ölçümü**

Linux, CPU zaman sayaçlarını `/proc/stat` dosyasında tutar. Fonksiyon bu dosyadaki toplam CPU süresini ve boşta geçen süreyi iki farklı anda okur. İki okuma arasındaki farkı hesaplayarak örnekleme aralığındaki CPU kullanım yüzdesini bulur.

Genel hesaplama:

```text
CPU Usage (%) = (Toplam süre farkı - Boşta süre farkı)
                / Toplam süre farkı * 100
```

Ölçümler arasında bir saniye beklenmesinin nedeni, CPU kullanımının tek bir sayaç değerinden değil, iki ölçüm arasındaki değişimden hesaplanmasıdır.

**RAM ve Swap ölçümü**

Fonksiyon `free -h` komutunu kullanır.

- RAM, çalışan programların ve sistemin kullandığı ana bellektir.
- Swap, RAM dışında disk üzerinde ayrılan ve gerektiğinde bellek yönetiminde kullanılan alandır.
- `-h` seçeneği değerleri KB yerine uygun birimlerle (MiB, GiB gibi) okunabilir biçimde gösterir.

### 3.3 `system_disk`

Disklerin kullanım durumunu gösterir.

Kullanılan komut:

```bash
df -hP
```

- `df`: Dosya sistemlerinin disk alanı kullanımını gösterir.
- `-h`: Boyutları okunabilir birimlerle gösterir.
- `-P`: Çıktıyı standart ve tek satırlı biçimde üretir; otomatik ayrıştırmayı kolaylaştırır.

Fonksiyon ayrıca `/` (root) dosya sisteminin doluluk oranını kontrol eder. Kullanım oranı yüzde 80 veya üzerindeyse uyarı verir.

Bu eşik, projede kullanılan bir uyarı tercihidir; her sistem için evrensel bir sınır değildir.

### 3.4 `system_processes`

Çalışan işlemleri CPU ve RAM kullanımına göre listeler.

Kullanılan komut:

```bash
ps -eo pid,comm,%cpu,%mem --sort=-%cpu
```

Parametrelerin anlamı:

- `ps`: Çalışan süreçler hakkında bilgi verir.
- `-e`: Sistemdeki tüm süreçleri listeler.
- `-o`: Gösterilecek sütunları belirler.
- `pid`: Sürecin kimlik numarası.
- `comm`: Komut veya süreç adı.
- `%cpu`: CPU kullanım yüzdesi.
- `%mem`: RAM kullanım yüzdesi.
- `--sort=-%cpu`: CPU kullanımına göre büyükten küçüğe sıralar.

Fonksiyon aynı listeyi bu kez RAM kullanımına göre de sıralar. `head -n 6` ile başlık dahil ilk altı satır gösterilir; böylece en yüksek kaynak tüketen ilk beş süreç incelenebilir.

### 3.5 `system_summary`

Bu fonksiyon, sistem bilgilerini başka programların okuyabileceği sade bir formatta üretir.

Örnek çıktı:

```text
hostname=linux-server
kernel=6.x.x
uptime_seconds=86400
cpu_usage=12.5
ram_total_mb=15900
ram_used_mb=6200
ram_usage=39.0
swap_total_mb=2048
swap_used_mb=0
swap_usage=0.0
disk_root_usage=45
disk_root_total_mb=100000
disk_root_used_mb=45000
```

Değerler örnektir; gerçek sonuçlar çalıştırılan bilgisayara göre değişir.

**Neden `key=value` formatı kullanılıyor?**

Bu fonksiyonun çıktısını yalnızca bir insan okumaz. Ana OpsKit programı da bu bilgileri alıp değerlendirebilir. Örneğin:

- `ops diagnose`, sistemin genel durumunu değerlendirmek için bu değerleri kullanabilir.
- `ops --json`, bu alanları JSON çıktısına dönüştürebilir.
- Başka modüller, belirli değerleri okuyarak kendi kontrollerini gerçekleştirebilir.

Bu nedenle `system_summary` fonksiyonu başlık, renk, tablo veya açıklama yazdırmaz. Yalnızca `key=value` satırları üretir ve başarılı tamamlandığında `return 0` ile çıkar.

**Önemli:** `key=value` çıktısı tek başına JSON değildir. JSON oluşturma işlemi ana `ops` programının sorumluluğundadır.

## 4. Neden ortak OpsKit çıktı fonksiyonları kullanılıyor?

İnsanların okuyacağı normal komutlarda modül şu ortak fonksiyonları kullanır:

| Fonksiyon | Amaç |
|---|---|
| `ops_header` | Bölüm başlığı göstermek |
| `ops_kv` | Bilgiyi etiket ve değer biçiminde göstermek |
| `ops_ok` | Başarılı işlemi bildirmek |
| `ops_warn` | Uyarı göstermek |
| `ops_err` | Hata göstermek |

Bunlar ana `ops` programında tanımlanır. `system.sh` dosyası bu fonksiyonları yeniden tanımlamaz; böylece tüm modüller aynı çıktı standardını kullanır.

`system_summary` ise makine tarafından okunacağı için bu görsel çıktı fonksiyonlarını kullanmaz.

## 5. Kullanılan temel Linux araçları

| Araç | Bu modüldeki kullanım amacı |
|---|---|
| `hostname` | Makine adını öğrenmek |
| `uname` | Kernel ve mimari bilgilerini almak |
| `uptime` | Sistemin çalışma süresini öğrenmek |
| `/proc/stat` | CPU zaman sayaçlarını okumak |
| `/proc/meminfo` | RAM ve Swap bilgilerini okumak |
| `free` | Bellek kullanımını görüntülemek |
| `df` | Dosya sistemlerinin disk kullanımını görüntülemek |
| `ps` | Çalışan süreçleri listelemek |
| `awk` | Komut çıktılarından belirli alanları seçmek ve hesaplama yapmak |
| `head` | Çıktının ilk satırlarını göstermek |
| `sleep` | CPU ölçümleri arasında beklemek |

## 6. Dosyanın projeye eklenmesi ve test edilmesi

Proje dizininde aşağıdaki komutlar kullanılır:

```bash
mkdir -p modules
nano modules/system.sh
```

Kod dosyaya yapıştırıldıktan sonra Nano'da:

1. `Ctrl + O` ile kaydet.
2. `Enter` ile dosya adını onayla.
3. `Ctrl + X` ile çık.

Çalıştırma izni ver:

```bash
chmod +x modules/system.sh
```

Bash sözdizimini kontrol et:

```bash
bash -n modules/system.sh
```

Modülü mevcut terminal oturumuna yükle:

```bash
source modules/system.sh
```

Summary fonksiyonunu bağımsız olarak test et:

```bash
system_summary
```

Bu fonksiyonun çıktısında yalnızca `key=value` satırları bulunmalıdır.

Diğer fonksiyonlar `ops_header`, `ops_kv` gibi ortak fonksiyonlara ihtiyaç duyduğu için normalde ana `ops` programı üzerinden çalıştırılır. Ana programın ilgili komut yönlendirmelerini tamamlamış olması gerekir.

Örnek test komutları:

```bash
./ops status
./ops resources
./ops disk
./ops processes
./ops diagnose
```

Komut adları ana `ops` dosyasında yapılan yönlendirmeyle aynı olmalıdır.

## 7. Hata kontrolü ve dikkat edilmesi gerekenler

- CPU ölçümü iki örnek arasındaki farkla hesaplandığından yaklaşık bir saniye sürer.
- `/proc/stat` ve `/proc/meminfo` Linux'a özgü sanal sistem dosyalarıdır. Bu modül Linux ortamı için tasarlanmıştır.
- `df` çıktısı disk bölümlerini gösterir; bir klasörün ne kadar yer kapladığını ölçmek için `du` kullanılır.
- `system_summary` çıktısında renk kodları veya insan odaklı açıklamalar olmamalıdır.
- Ortak `ops_*` fonksiyonları ana program tarafından yüklenmelidir.
- Bir komutun bulunmaması veya sistem dosyasının okunamaması durumunda hata kontrolü yapılmalıdır.

## 8. Sonuç

OpsKit'in System Monitoring modülü, Linux sisteminin temel kaynaklarını tek bir araç altında kontrol etmeyi sağlar.

Kullanıcı CPU, RAM, Swap, disk ve süreç bilgilerini ayrı ayrı komutlar aramak yerine OpsKit üzerinden görüntüleyebilir. Ayrıca `system_summary` fonksiyonu sayesinde bu bilgiler başka modüller ve otomatik teşhis mekanizmaları tarafından da kullanılabilir.

Bu modülün temel katkısı yalnızca komut sayısını azaltmak değildir. Aynı zamanda sistem kontrollerini standartlaştırmak, tekrar kullanılabilir hale getirmek ve otomasyon için uygun veri üretmektir.
