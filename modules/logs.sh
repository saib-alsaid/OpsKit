#!/usr/bin/env bash
# OpsKit: salt okunur log sorguları. Bash 4 veya üzeri gerekir.
# Bu dosya source edildiğinde yalnızca fonksiyonlar tanımlanır.
# Çıkış kodları: 0=başarılı (boş sonuç dahil), 1=işlem hatası,
# 2=geçersiz girdi, 3=dosyaya erişilemiyor, 4=eksik komut.

_ops_logs_error() {
    _ops_logs_ui err "$*"
}

# Ana ops içindeki yardımcıları kullanır. Modül tek başına source edildiğinde
# ad alanına yeni ops_* yardımcıları eklemeden sade bir yedek görünüm sağlar.
_ops_logs_ui() {
    local kind=$1
    shift
    if declare -F "ops_$kind" >/dev/null; then
        "ops_$kind" "$@"
        return $?
    fi
    case $kind in
        header) printf '\n=== %s ===\n' "$1" ;;
        kv) printf '  %-20s %s\n' "$1:" "$2" ;;
        ok) printf '[ OK ] %s\n' "$*" ;;
        warn) printf 'ops: UYARI: %s\n' "$*" >&2 ;;
        err) printf 'ops: HATA: %s\n' "$*" >&2 ;;
    esac
}

_ops_logs_require() {
    local executable
    for executable in "$@"; do
        if ! command -v "$executable" >/dev/null 2>&1; then
            _ops_logs_error "Gerekli komut bulunamadı: $executable"
            return 4
        fi
    done
}

# Baştaki sıfırları kabul eder; yalnızca sınırlı, pozitif ondalık sayı döndürür.
# Uzun girdiler Bash aritmetiğine girmeden reddedilir.
_ops_logs_number() {
    local value=$1 maximum=$2 label=$3
    if [[ $value =~ ^0*([1-9][0-9]{0,6})$ ]]; then
        value=${BASH_REMATCH[1]}
        if (( value <= maximum )); then
            printf '%s\n' "$value"
            return 0
        fi
    fi
    _ops_logs_error "$label 1 ile $maximum arasında bir tam sayı olmalıdır."
    return 2
}

_ops_logs_file() {
    if [[ -z $1 ]]; then
        _ops_logs_error 'Log dosyasının yolu boş olamaz.'
        return 2
    fi
    # FIFO/aygıt/dizin kabul edilmez; bunlar okunurken bekleme yaratabilir.
    if [[ ! -f $1 || ! -r $1 ]]; then
        _ops_logs_error "Okunabilir, normal bir log dosyası gerekli: $1"
        return 3
    fi
}

# grep için 1, eşleşme bulunmadığı anlamına gelir; gerçek hataları koruruz.
_ops_logs_grep() {
    local status
    if grep "$@"; then
        return 0
    else
        status=$?
    fi
    if (( status == 1 )); then
        return 0
    fi
    return "$status"
}

# Yalnız belgelenmiş konumdaki seviye alanını okur; mesajda kelime aramaz.
# Biçimler: LEVEL mesaj, [LEVEL] mesaj, ISO tarih/saat + bu biçimler,
# nginx tarih/saat + [LEVEL] mesaj. Tanınmayan satırlar uyarıyla atlanır.
_ops_logs_error_lines() {
    local parsed record
    if parsed=$(awk '
        {
            line = $0
            sub(/^[[:space:]]+/, "", line)
            if (line == "") next

            # Tarih/saat varsa seviye alanından önceki bu tek ön eki kaldır.
            if (!sub(/^[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?(Z|[+-][0-9]{2}:?[0-9]{2})?[[:space:]]+/, "", line))
                sub(/^[0-9]{4}\/[0-9]{2}\/[0-9]{2}[[:space:]]+[0-9]{2}:[0-9]{2}:[0-9]{2}[[:space:]]+/, "", line)

            split(line, fields, /[[:space:]]+/)
            level = fields[1]
            if (level ~ /^\[[A-Za-z]+\]$/)
                level = substr(level, 2, length(level) - 2)
            level = toupper(level)

            if (level ~ /^(ERROR|ERR|FATAL|CRITICAL|CRIT|ALERT|EMERG|EMERGENCY|PANIC)$/)
                print "MATCH\t" $0
            else if (level !~ /^(TRACE|DEBUG|INFO|NOTICE|WARN|WARNING)$/)
                unknown++
        }
        END {
            printf "UNKNOWN\t%d\n", unknown + 0
        }
    '); then
        :
    else
        return $?
    fi
    while IFS= read -r record; do
        case $record in
            MATCH$'\t'*) printf '%s\n' "${record#*$'\t'}" ;;
            UNKNOWN$'\t'0) ;;
            UNKNOWN$'\t'*)
                _ops_logs_ui warn "${record#*$'\t'} satırın log biçimi veya seviyesi tanınmadı; bu satırlar hata analizine alınmadı. Gerekirse düz metin filtresi kullanın."
                ;;
        esac
    done <<< "$parsed"
    return 0
}

# Son LINES satırındaki tanınan hata seviyeli kayıtları özgün haliyle döndürür.
ops_logs_errors() (
    set -o pipefail
    export LC_ALL=C
    if (( $# < 1 || $# > 2 )); then
        _ops_logs_error 'Kullanım: ops_logs_errors DOSYA [SATIR=1000]'
        return 2
    fi
    local file=$1 lines
    lines=$(_ops_logs_number "${2-1000}" 1000000 'Satır sayısı') || return $?
    _ops_logs_file "$file" || return $?
    _ops_logs_require tail awk || return $?
    # GNU tail için tek başına '-' stdin demektir; './-' gerçek dosyadır.
    [[ $file == /* ]] || file=./$file
    if tail -n "$lines" -- "$file" | _ops_logs_error_lines; then
        return 0
    fi
    _ops_logs_error 'Log dosyası okunurken veya aranırken işlem başarısız oldu.'
    return 1
)

# TEXT, büyük/küçük harf duyarsız sabit metindir; regex olarak yorumlanmaz.
ops_logs_filter() (
    set -o pipefail
    export LC_ALL=C
    if (( $# < 2 || $# > 3 )); then
        _ops_logs_error 'Kullanım: ops_logs_filter DOSYA METİN [SATIR=1000]'
        return 2
    fi
    local file=$1 pattern=$2 lines
    if [[ -z $pattern || $pattern == *$'\n'* || $pattern == *$'\r'* ]]; then
        _ops_logs_error 'Filtre metni boş olamaz ve satır sonu içeremez.'
        return 2
    fi
    lines=$(_ops_logs_number "${3-1000}" 1000000 'Satır sayısı') || return $?
    _ops_logs_file "$file" || return $?
    _ops_logs_require tail grep || return $?
    [[ $file == /* ]] || file=./$file
    if tail -n "$lines" -- "$file" | _ops_logs_grep -iF -- "$pattern"; then
        return 0
    fi
    _ops_logs_error 'Log dosyası okunurken veya filtrelenirken işlem başarısız oldu.'
    return 1
)

# Yalnızca bilinen ön ekleri sadeleştirir:
# - ISO tarih/saat; klasik syslog tarih/saat+host; nginx tarih/saat.
# - Satır başındaki app[123]: PID ve nginx seviye/PID/TID/bağlantı ön eki.
# Mesaj içindeki IP, hata kodu ve diğer sayılar korunur. Bilinmeyen biçimler
# aynen gruplanır. Birleştirme, uygulamaya özel genel bir log ayrıştırıcısı değildir.
_ops_logs_normalize() {
    awk '
        {
            line = $0
            sub(/^[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?(Z|[+-][0-9]{2}:?[0-9]{2})?[[:space:]]+/, "", line)
            sub(/^(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[[:space:]]+[0-9]{1,2}[[:space:]]+[0-9]{2}:[0-9]{2}:[0-9]{2}[[:space:]]+[^[:space:]]+[[:space:]]+/, "", line)
            sub(/^[0-9]{4}\/[0-9]{2}\/[0-9]{2}[[:space:]]+[0-9]{2}:[0-9]{2}:[0-9]{2}[[:space:]]+/, "", line)

            if (match(line, /^[-A-Za-z0-9_.@\/]+\[[0-9]+\]:/)) {
                length_prefix = RLENGTH
                prefix = substr(line, 1, length_prefix)
                sub(/\[[0-9]+\]/, "[PID]", prefix)
                line = prefix substr(line, length_prefix + 1)
            }
            if (match(line, /^\[[^]]+\][[:space:]]+[0-9]+#[0-9]+:[[:space:]]*/)) {
                length_prefix = RLENGTH
                prefix = substr(line, 1, length_prefix)
                sub(/[0-9]+#[0-9]+/, "<PID>#<TID>", prefix)
                rest = substr(line, length_prefix + 1)
                sub(/^\*[0-9]+[[:space:]]+/, "*<CONN> ", rest)
                line = prefix rest
            }
            print line
        }
    '
}

# Çıktı: ADET<TAB>NORMALİZE_MESAJ. Eşit sayıda LC_ALL=C metin sırası kullanılır.
ops_logs_top() (
    set -o pipefail
    export LC_ALL=C
    if (( $# < 1 || $# > 3 )); then
        _ops_logs_error 'Kullanım: ops_logs_top DOSYA [ADET=10] [SATIR=1000]'
        return 2
    fi
    local file=$1 top lines
    top=$(_ops_logs_number "${2-10}" 100 'Sonuç sayısı') || return $?
    lines=$(_ops_logs_number "${3-1000}" 1000000 'Satır sayısı') || return $?
    _ops_logs_file "$file" || return $?
    _ops_logs_require tail awk sort uniq || return $?
    [[ $file == /* ]] || file=./$file
    if tail -n "$lines" -- "$file" |
        _ops_logs_error_lines |
        _ops_logs_normalize |
        sort |
        uniq -c |
        awk '{ count = $1; sub(/^[[:space:]]*[0-9]+[[:space:]]/, ""); print count "\t" $0 }' |
        sort -t $'\t' -k1,1nr -k2 |
        awk -v limit="$top" 'NR <= limit'; then
        return 0
    fi
    # Son awk tüm girdiyi tüketir; head kaynaklı SIGPIPE hatası oluşmaz.
    _ops_logs_error 'Hata sıklıkları hesaplanırken işlem başarısız oldu.'
    return 1
)

# Sistem journal kayıtlarını okur. Boş çıktı, servisin varlığı/yokluğu hakkında
# kanıt değildir. journalctl erişim uyarıları özellikle stderr üzerinde bırakılır.
ops_logs_journal() (
    export LC_ALL=C
    if (( $# < 1 || $# > 3 )); then
        _ops_logs_error 'Kullanım: ops_logs_journal SERVİS [SATIR=100] [BAŞLANGIÇ]'
        return 2
    fi
    local unit=$1 lines since=${3-}
    if [[ ! $unit =~ ^[A-Za-z0-9_][A-Za-z0-9_.:@-]*$ ]]; then
        _ops_logs_error 'Geçersiz servis adı; basit bir servis adı veya .service adı kullanın.'
        return 2
    fi
    [[ $unit == *.service ]] || unit+=.service
    if (( ${#unit} > 255 )); then
        _ops_logs_error 'Servis adı .service dahil en fazla 255 karakter olabilir.'
        return 2
    fi
    if [[ $since == *$'\n'* || $since == *$'\r'* ]]; then
        _ops_logs_error 'Başlangıç zamanı satır sonu içeremez.'
        return 2
    fi
    lines=$(_ops_logs_number "${2-100}" 1000000 'Satır sayısı') || return $?
    _ops_logs_require journalctl || return $?
    local -a arguments=(--system "--unit=$unit" "--lines=$lines" --no-pager --output=short-iso)
    [[ -z $since ]] || arguments+=("--since=$since")
    if SYSTEMD_COLORS=0 journalctl "${arguments[@]}"; then
        return 0
    fi
    _ops_logs_error 'Servis günlükleri okunamadı; journalctl hata ayrıntılarını inceleyin.'
    return 1
)

# ==================== Ekipteki ops için giriş fonksiyonları ====================

# Hazır hata satırlarını yeniden okumadan aynı mesajları sayar.
# stdout: ADET<TAB>NORMALİZE_MESAJ, en fazla 10 satır.
_ops_logs_rank() (
    set -o pipefail
    export LC_ALL=C
    _ops_logs_require awk sort uniq || return $?
    _ops_logs_normalize |
        sort |
        uniq -c |
        awk '{ count = $1; sub(/^[[:space:]]*[0-9]+[[:space:]]/, ""); print count "\t" $0 }' |
        sort -t $'\t' -k1,1nr -k2 |
        awk 'NR <= 10'
)

# logs_analyze <servis|dosya> [kelime]
# Dosya: son 1000 fiziksel satırda seviye analizi ve hata sıklığı.
# Kelime verilirse aynı pencere içinde düz metin araması yapılır.
# Servis: tüm seviyelerden en yeni 100 journal kaydı; kelime varsa bu çıktı
# içinde sabit metin filtresi. Eşleşmesiz başarılı arama da return 0 döner.
logs_analyze() (
    set -o pipefail
    export LC_ALL=C SYSTEMD_COLORS=0
    if (( $# < 1 || $# > 2 )); then
        _ops_logs_error 'Kullanım: ops logs <servis|dosya> [kelime]'
        return 2
    fi
    local target=$1 pattern=${2-} result ranked count message
    local is_file=0
    if [[ -z $target || $target == *$'\n'* || $target == *$'\r'* ]]; then
        _ops_logs_error 'Servis adı veya dosya yolu boş olamaz; satır sonu içeremez.'
        return 2
    fi
    if (( $# == 2 )) && [[ -z $pattern || $pattern == *$'\n'* || $pattern == *$'\r'* ]]; then
        _ops_logs_error 'Filtre metni boş olamaz ve satır sonu içeremez.'
        return 2
    fi

    # ./dosya biçimi, dosya bulunmasa bile servis sorgusuna dönüşmez.
    # Var olan dosya adı servis adıyla aynıysa dosya tercih edilir.
    if [[ -e $target || -L $target || $target == */* || $target == *.log ]]; then
        is_file=1
    fi

    if (( is_file )); then
        if (( $# == 2 )); then
            if result=$(ops_logs_filter "$target" "$pattern" 1000); then :; else return $?; fi
            _ops_logs_ui header 'Log dosyasında metin arama'
            _ops_logs_ui kv 'Dosya' "$target"
            _ops_logs_ui kv 'Kapsam' 'Dosyanın son 1000 satırı'
            _ops_logs_ui kv 'Aranan ifade' "$pattern"
            if [[ -n $result ]]; then
                printf '%s\n' "$result"
            else
                _ops_logs_ui warn 'Seçilen satırlarda ifadeyle eşleşen kayıt bulunamadı.'
            fi
            return 0
        fi

        if result=$(ops_logs_errors "$target" 1000); then :; else return $?; fi
        ranked=
        if [[ -n $result ]]; then
            if ranked=$(printf '%s\n' "$result" | _ops_logs_rank); then
                :
            else
                _ops_logs_error 'Hata sıklıkları hesaplanamadı.'
                return 1
            fi
        fi
        _ops_logs_ui header 'Log dosyası hata analizi'
        _ops_logs_ui kv 'Dosya' "$target"
        _ops_logs_ui kv 'Kapsam' 'Dosyanın son 1000 satırı'
        if [[ -z $result ]]; then
            _ops_logs_ui warn 'Tanınan biçimlerde hata seviyeli kayıt bulunamadı; bu sonuç dosyanın hatasız olduğunu kanıtlamaz.'
            return 0
        fi
        printf '%s\n' "$result"
        _ops_logs_ui header 'En sık hata mesajları — ilk 10'
        printf '%-6s %s\n' 'ADET' 'MESAJ'
        while IFS=$'\t' read -r count message; do
            printf '%-6s %s\n' "$count" "$message"
        done <<< "$ranked"
        return 0
    fi

    if result=$(ops_logs_journal "$target" 100); then :; else return $?; fi
    # short-iso, boş sonuçta bu bilgilendirme satırını üretebilir.
    [[ $result != '-- No entries --' ]] || result=
    if (( $# == 2 )); then
        _ops_logs_require grep || return $?
        if result=$(printf '%s\n' "$result" | _ops_logs_grep -iF -- "$pattern"); then
            :
        else
            _ops_logs_error 'Servis günlükleri filtrelenemedi.'
            return 1
        fi
    fi
    _ops_logs_ui header 'Servis günlükleri'
    _ops_logs_ui kv 'Servis' "$target"
    _ops_logs_ui kv 'Kapsam' 'Erişilebilen en yeni 100 journal kaydı; tüm seviyeler'
    if (( $# == 2 )); then _ops_logs_ui kv 'Aranan ifade' "$pattern"; fi
    if [[ -n $result ]]; then
        printf '%s\n' "$result"
    else
        _ops_logs_ui warn 'Bu kapsam ve filtreyle görüntülenecek kayıt yok; servis yokluğu veya hatasızlık sonucu çıkarılamaz.'
    fi
    return 0
)

# Parametresiz rapor: son 24 saatte erişilebilen sistem journal kayıtlarında
# PRIORITY 0..3 (err ve daha ciddi) olan en yeni 1000 kaydı sayar.
# JSON çıktı her kaydı tek fiziksel satırda tuttuğu için çok satırlı mesajlar
# birden fazla kayıt sayılmaz. Log mesajları özete eklenmez.
# Kayıtların öncelikleri uygulamaların journal'a bildirdiği önceliklerdir.
logs_summary() (
    export LC_ALL=C SYSTEMD_COLORS=0
    local status=unavailable records line count=0 malformed=0
    local error_entries=unknown limit_reached=unknown
    if (( $# != 0 )); then
        status=error
    elif command -v journalctl >/dev/null 2>&1; then
        if records=$(command journalctl --system --since=-24h --priority=err \
            --lines=1000 --no-pager --output=json --output-fields=PRIORITY); then
            while IFS= read -r line; do
                [[ -n $line ]] || continue
                if [[ $line != \{*\} ]]; then
                    malformed=1
                    break
                fi
                count=$((count + 1))
            done <<< "$records"
            if (( malformed || count > 1000 )); then
                status=error
            else
                status=ok
                error_entries=$count
                limit_reached=no
                if (( count == 1000 )); then limit_reached=yes; fi
            fi
        fi
    fi
    printf 'status=%s\n' "$status"
    printf 'source=system_journal\nwindow=last_24h\ncoverage=accessible_records\n'
    printf 'priority_max=3\nentry_limit=1000\n'
    printf 'error_entries=%s\nlimit_reached=%s\n' "$error_entries" "$limit_reached"
    return 0
)
