# OpsKit – Linux Operations Toolkit

OpsKit, Linux sistemlerinde sık yapılan yönetim ve kontrol işlemlerini tek ve anlaşılır komutlar altında toplayan, **Bash** ile yazılmış modüler bir komut satırı aracıdır (CLI).

Sistem durumunu görmek, servisleri ve logları incelemek ya da ağ bağlantısını kontrol etmek için her seferinde farklı komutlar (`free`, `df`, `ps`, `systemctl`, `journalctl`, `ip`, `ss`, `ping`...) çalıştırmak ve çıktılarını yorumlamak zaman alır. OpsKit bu kontrolleri **tek bir `ops` komutu** ve standart bir çıktı biçimi altında birleştirir.

> Tüm modüller varsayılan olarak yalnızca **okuma** işlemleri yapar. Servis başlatma/durdurma veya sistem ayarı değiştirme yoktur.

## İçindekiler

1. [Kurulum](#1-kurulum)
2. [Komutlar](#2-komutlar)
3. [Proje yapısı ve mimari](#3-proje-yapısı-ve-mimari)
4. [Ana komut: `ops`](#4-ana-komut-ops)
5. [Ağ modülü (Network Diagnostics)](#5-ağ-modülü-network-diagnostics)
6. [Sistem modülü (System Monitoring)](#6-sistem-modülü-system-monitoring)
7. [Log ve servis modülü (Logs & Services)](#7-log-ve-servis-modülü-logs--services)
8. [Teşhis raporu: `diagnose`](#8-teşhis-raporu-diagnose)
9. [Testler](#9-testler)
10. [Bilinen sınırlamalar](#10-bilinen-sınırlamalar)
11. [Ekip](#11-ekip)

---

## 1. Kurulum

Gereksinimler: Linux (Ubuntu üzerinde WSL2 dahil), Bash 4+, ve modüllere göre `ip`, `ss`, `ping`, `curl`, `systemd`/`journalctl`.

```bash
git clone https://github.com/saib-alsaid/OpsKit.git
cd OpsKit
chmod +x ops install.sh

# Klasör içinden doğrudan çalıştırmak için:
./ops help

# `ops` komutunu her yerden çalıştırmak için (symlink oluşturur):
sudo ./install.sh                  # /usr/local/bin/ops
PREFIX=$HOME/.local ./install.sh   # sudo olmadan, kullanıcıya özel
sudo ./install.sh --uninstall      # kaldırma
```

Eksik araçlar için örnek kurulum:

```bash
sudo apt install iproute2 iputils-ping curl
```

## 2. Komutlar

| Komut | Açıklama | Modül |
|---|---|---|
| `ops status` | Hostname, işletim sistemi, kernel, mimari, çalışma süresi | system |
| `ops resources` | CPU, RAM ve Swap kullanımı | system |
| `ops disk` | Disk kullanımı (`/` için %80 üzeri uyarı) | system |
| `ops processes` | En çok CPU ve RAM kullanan işlemler | system |
| `ops services` | Servis durumları ve başarısız servisler | services |
| `ops logs <servis\|dosya> [kelime]` | Servis günlüklerini veya log dosyasını analiz eder | logs |
| `ops ip` | IP adresleri, arayüzler, varsayılan ağ geçidi, DNS | network |
| `ops check [sunucu]` | Ping + DNS + HTTPS bağlantı kontrolü (varsayılan: `1.1.1.1`) | network |
| `ops ports [--processes]` | Dinlenen portlar (`--processes`: portu kullanan işlemler, `sudo` önerilir) | network |
| `ops diagnose` | Tüm modüllerden toplanan genel teşhis raporu | ops |
| `ops diagnose --json` | Aynı raporu JSON olarak üretir | ops |
| `ops diagnose --save` | Raporu `reports/` klasörüne de kaydeder | ops |
| `ops help` / `ops version` | Yardım / sürüm | ops |

Örnekler:

```bash
ops status
ops logs nginx "error"
ops check 8.8.8.8
sudo ops ports --processes
ops diagnose --json --save
```

## 3. Proje yapısı ve mimari

```text
OpsKit/
├── ops                 # Ana komut: ayrıştırma, yönlendirme, ortak çıktı, diagnose/JSON
├── install.sh          # `ops` komutunu PATH'e ekler
├── modules/
│   ├── system.sh       # System Monitoring
│   ├── services.sh     # Servis kontrolü
│   ├── logs.sh         # Log analizi
│   └── network.sh      # Network Diagnostics
├── tests/
│   └── test.sh         # Otomatik test betiği
├── reports/            # `diagnose --save` çıktıları
└── README.md
```

**Çalışma mantığı:** `ops` komutu bir alt komut alır, ilgili modül dosyasını `source` ile yükler ve modüldeki fonksiyonu çağırır. Modüller doğrudan çalıştırılmaz.

**Modül sözleşmesi:** Her modül ana programın sağladığı ortak çıktı fonksiyonlarını kullanır, böylece çıktılar tutarlı olur:

| Fonksiyon | Görevi |
|---|---|
| `ops_header` | Bölüm başlığı |
| `ops_kv` | `Etiket: değer` satırı |
| `ops_ok` / `ops_info` / `ops_warn` / `ops_err` | `[ OK ]`, `[BİLGİ]`, `[UYARI]`, `[HATA]` mesajları |
| `ops_has` / `ops_require` | Gerekli komutun varlığını kontrol etme |

Her modül ayrıca `diagnose` için bir `<modül>_summary` fonksiyonu sunar. Bu fonksiyon yalnızca `anahtar=değer` satırları üretir (renk veya açıklama içermez). Metin ve JSON dönüşümü `ops` tarafından yapılır.

| Modül | Fonksiyonlar |
|---|---|
| system | `system_status`, `system_resources`, `system_disk`, `system_processes`, `system_summary` |
| services | `services_status`, `services_failed`, `services_summary` |
| logs | `logs_analyze`, `logs_summary` |
| network | `network_info`, `network_check`, `network_ports`, `network_port_processes`, `network_summary` |

## 4. Ana komut: `ops`

`ops` dosyası projenin giriş noktasıdır ve şunlardan sorumludur:

- Komutları ayrıştırmak ve ilgili modül fonksiyonuna yönlendirmek.
- Symlink ile (`/usr/local/bin/ops`) çağrılsa bile gerçek proje dizinini bulmak.
- Ortak çıktı fonksiyonlarını ve renkleri sağlamak (çıktı bir dosyaya/pipe'a yönlendirildiğinde veya `NO_COLOR` tanımlıyken renk kapanır).
- `diagnose` komutuyla modül özetlerini toplayıp metin veya JSON üretmek.
- Hatalı kullanımda anlamlı mesaj ve çıkış kodu vermek.

**Çıkış kodları:** `0` başarılı; `2` hatalı komut/seçenek/eksik parametre; diğer sıfır olmayan kodlar çalışma hatasını belirtir (örneğin gerekli araç yok, systemd'ye erişilemiyor).

`install.sh`, `ops` dosyasını `$PREFIX/bin/ops` olarak sembolik bağlantıyla kurar ve modüllere çalıştırma izni verir.

## 5. Ağ modülü (Network Diagnostics)

**Dosya:** `modules/network.sh` — Sorumlu: Saeb

Ağ yapılandırmasını ve bağlantı sağlığını tek komutlarla gösterir. Yalnızca okuma yapar; gerekli araç yoksa çökmek yerine açıklayıcı hata verir.

| Komut / Fonksiyon | Ne yapar | Kullandığı araçlar |
|---|---|---|
| `ops ip` → `network_info` | Arayüzleri ve IP'leri, varsayılan ağ geçidini ve DNS sunucularını listeler | `ip`, `resolvectl` (yoksa `/etc/resolv.conf`) |
| `ops check [sunucu]` → `network_check` | Üç adımlı bağlantı testi: **ping** (kayıp ve gecikme), **DNS çözümleme** (`example.com`), **HTTPS erişimi** (HTTP kodu). Herhangi biri başarısızsa sıfır olmayan kodla çıkar | `ping`, `getent`, `curl` |
| `ops ports` → `network_ports` | Dinlenen TCP/UDP portlarını port numarasına göre sıralı ve tekrarsız gösterir | `ss`, `awk` |
| `ops ports --processes` → `network_port_processes` | Her portu kullanan işlemi ve PID'sini gösterir. Tüm işlemleri görmek için `sudo` gerekir, yoksa uyarı verir | `ss -p`, `awk` |
| `network_summary` | `diagnose` için özet: `interface`, `ip_address`, `gateway`, `dns_servers`, `internet`, `dns_resolution`, `listening_ports` | — |

Örnek çıktı:

```text
$ ops check
=== Bağlantı Kontrolü (1.1.1.1) ===
[ OK ] Ping başarılı  (kayıp: 0% packet loss, ortalama gecikme: 51.548 ms)
[ OK ] DNS çözümleme başarılı  (example.com -> 172.66.147.243)
[ OK ] HTTPS erişimi başarılı  (https://example.com -> HTTP 200)
```

Hata yönetimi: `ip` veya `ss` yoksa kurulum ipucuyla `[HATA]` verilir; `ping` veya `curl` yoksa ilgili test `[UYARI]` ile atlanır; `ops ports --x` gibi geçersiz seçenekte `2` koduyla çıkılır.

## 6. Sistem modülü (System Monitoring)

**Dosya:** `modules/system.sh` — Sorumlu: Riad

Bilgisayarın temel kaynaklarını ve çalışma durumunu gösterir.

| Fonksiyon | Gösterdiği bilgi | Yöntem |
|---|---|---|
| `system_status` | Hostname, işletim sistemi, kernel, mimari, çalışma süresi | `hostname`, `uname`, `uptime -p` |
| `system_resources` | CPU kullanım yüzdesi, RAM ve Swap | CPU: `/proc/stat` üzerinde iki okuma arasındaki fark (yaklaşık 1 sn bekler); bellek: `free -h` |
| `system_disk` | Dosya sistemlerinin kullanımı; `/` doluluğu **%80** ve üzerindeyse uyarı | `df -hP` |
| `system_processes` | CPU'ya ve RAM'e göre en yoğun ilk 5 işlem | `ps -eo pid,comm,%cpu,%mem --sort=...` |
| `system_summary` | `hostname`, `kernel`, `uptime_seconds`, `cpu_usage`, RAM/Swap/disk toplam ve kullanım değerleri (`anahtar=değer`) | `/proc/meminfo`, `df`, `awk` |

Notlar: %80 eşiği projeye özgü bir uyarı tercihidir. Modül `/proc` dosyalarını kullandığı için yalnızca Linux içindir.

## 7. Log ve servis modülü (Logs & Services)

**Dosyalar:** `modules/logs.sh`, `modules/services.sh` — Sorumlu: Osman

### Logs

`ops logs <servis|dosya> [kelime]` komutu bir systemd servisinin günlüklerini (`journalctl`) veya bir log dosyasını analiz eder.

- Servis adı verilirse erişilebilir en yeni journal kayıtları incelenir.
- Dosya yolu verilirse dosya okunur; hata seviyesine göre filtreleme yapılır.
- İsteğe bağlı arama kelimesiyle yalnızca eşleşen kayıtlar gösterilir.
- En sık tekrarlanan hata mesajları sayılıp sıralanır.
- Dosya yok/okunamıyor, parametre eksik veya eşleşen kayıt yok gibi durumlar açıkça bildirilir.
- `logs_summary`, `diagnose` için log özetini üretir.

```bash
ops logs nginx
ops logs nginx "error"
ops logs /var/log/syslog
```

### Services

`ops services` komutu systemd servislerinin durumunu ve başarısız servisleri gösterir.

- `services_status`: Servis birimlerini LOAD/ACTIVE/SUB durumlarıyla listeler.
- `services_failed`: Başarısız (`failed`) servisleri listeler.
- `services_summary`: `diagnose` için servis özeti.
- `inactive` servis tek başına arıza sayılmaz; yalnızca `failed` servisler başarısız kabul edilir.
- systemd'ye erişilemiyorsa (örneğin systemd'siz ortam) açıklayıcı hata verilir.

## 8. Teşhis raporu: `diagnose`

`ops diagnose`, dört modülün `*_summary` çıktısını (SYSTEM, SERVICES, LOGS, NETWORK) tek raporda toplar. Bir modül yoksa veya hazır değilse rapor bozulmaz; o bölümde bunu belirten bir satır görünür.

```bash
ops diagnose                # okunabilir metin raporu
ops diagnose --json         # makine tarafından okunabilir JSON
ops diagnose --save         # metni reports/diagnose-YYYYMMDD-HHMMSS.txt olarak da kaydeder
ops diagnose --json --save  # JSON olarak kaydeder (.json)
```

JSON yapısı:

```json
{
  "generated_at": "2026-12-02T22:03:53+03:00",
  "hostname": "SaebPC",
  "version": "1.0.0",
  "modules": {
    "system":   { "hostname": "...", "cpu_usage": 0.0, "ram_usage": 4.9 },
    "services": { "...": "..." },
    "logs":     { "...": "..." },
    "network":  { "interface": "eth0", "internet": "ok" }
  }
}
```

> `diagnose --save`, projedeki **Report Generator** gereksinimini karşılar: raporu hem ekrana yazar hem de `reports/` altında zaman damgalı dosya olarak saklar.

## 9. Testler

Otomatik test betiği tüm projeyi tek seferde kontrol eder:

```bash
bash tests/test.sh            # tüm testler
bash tests/test.sh --offline  # ağ gerektiren testleri atla
```

Kapsam: dosya varlığı ve Bash sözdizimi, modüller arası fonksiyon isimleri uyumu, `help`/`version`, hatalı kullanımda çıkış kodu `2`, tüm komutların çalışması, `diagnose` bölümleri, JSON geçerliliği ve `--save`. Ortamda olmayan araçlar (`ip`, `ss`, systemd, `curl`) için ilgili testler **atlanır**; betik başarısız test varsa `1` ile çıkar.

Ubuntu (WSL2) üzerinde sonuç: **64 test geçti, 0 başarısız, 0 atlandı.**

## 10. Bilinen sınırlamalar

- Proje Linux içindir (`/proc`, `ss`, `ip`, systemd); macOS/Windows'ta doğrudan çalışmaz.
- WSL2'de `ops disk` çok sayıda sanal dosya sistemi listeleyebilir.
- `ops ports --processes` tüm işlemleri göstermek için `sudo` ister.
- Log seviyesi analizi desteklenen log biçimleriyle sınırlıdır; özel formatlar için ek kural gerekebilir.
- Journal kayıtları kullanıcının erişim izinlerine bağlıdır.
- Çıktı dili Türkçedir; `system.sh` çıktısındaki bazı etiketler İngilizcedir.

## 11. Ekip

| Üye | Sorumluluk |
|---|---|
| Saeb | Network Diagnostics modülü (`modules/network.sh`), ana `ops` komutu, `install.sh`, modül entegrasyonu, `tests/test.sh`, `diagnose` raporu |
| Riad | System Monitoring modülü (`modules/system.sh`) |
| Osman | Logs & Services modülleri (`modules/logs.sh`, `modules/services.sh`) |
