#!/usr/bin/env bash
# OpsKit — salt okunur servis sorguları (Bash 4+).
# Bu dosya source edildiğinde yalnızca fonksiyonları tanımlar.
# Dönüşler: 0 sorgu başarılı; 1 çalışma hatası; 2 geçersiz girdi;
#           3 erişilemeyen yönetici / bulunamayan servis; 4 eksik komut.

_ops_services_error() {
    if declare -F ops_err >/dev/null; then
        ops_err "$@"
    else
        printf 'ops: HATA: %s\n' "$*" >&2
    fi
}

_ops_services_require() {
    local dependency
    for dependency in "$@"; do
        if ! command -v "$dependency" >/dev/null 2>&1; then
            _ops_services_error "Gerekli komut bulunamadı: $dependency"
            return 4
        fi
    done
}

_ops_services_unit() {
    local unit=$1
    # MVP: basit servis adları ve worker@one gibi örnekler desteklenir.
    # Joker karakterler, seçenekler ve systemd'nin ters bölülü kaçışları yoktur.
    if [[ ! $unit =~ ^[A-Za-z0-9_][A-Za-z0-9_.:@-]*$ ]]; then
        _ops_services_error 'Geçersiz servis adı; nginx veya worker@one kullanın.'
        return 2
    fi
    [[ $unit == *.service ]] || unit+=.service
    if (( ${#unit} > 255 )); then
        _ops_services_error 'Servis adı .service ekiyle birlikte en fazla 255 karakter olabilir.'
        return 2
    fi
    printf '%s\n' "$unit"
}

_ops_services_manager() {
    local version
    # degraded durumundaki çalışan bir yönetici de sorgulanabilir.
    # is-system-running sonucunu erişilebilirlik testi olarak kullanmıyoruz.
    if version=$(command systemctl show --property=Version --value --no-pager); then
        if [[ -n $version ]]; then
            return 0
        fi
    fi
    _ops_services_error 'Sistem systemd yöneticisine erişilemiyor; systemd ile açılmış bir Linux ortamında deneyin.'
    return 3
}

# ops_services_list [all|failed|inactive|active]
# stdout: UNIT<TAB>LOAD<TAB>ACTIVE<TAB>SUB<TAB>DESCRIPTION (başlıksız).
# --all, yalnızca yöneticinin belleğindeki yüklenmiş birimleri kapsar;
# diskte kurulu bütün servis dosyalarının envanteri değildir.
ops_services_list() (
    set -o pipefail
    export LC_ALL=C SYSTEMD_COLORS=0
    if (( $# > 1 )); then
        _ops_services_error 'Kullanım: ops_services_list [all|failed|inactive|active]'
        return 2
    fi
    local state=${1-all} rows formatted
    case $state in
        all|failed|inactive|active) ;;
        *)
            _ops_services_error 'Servis filtresi all, failed, inactive veya active olmalıdır.'
            return 2
            ;;
    esac
    _ops_services_require systemctl awk || return $?
    _ops_services_manager || return $?

    local -a arguments=(list-units --type=service --all --no-legend --no-pager --plain --full)
    [[ $state == all ]] || arguments+=("--state=$state")
    if rows=$(command systemctl "${arguments[@]}"); then
        [[ -n $rows ]] || return 0
    else
        _ops_services_error 'Servis listesi okunamadı.'
        return 1
    fi

    # --plain işaretleri kaldırır; --full açıklamaların kesilmesini engeller.
    # İlk dört alan durumdur, kalan kelimeler tek açıklama alanında tutulur.
    if formatted=$(printf '%s\n' "$rows" | command awk '
        NF == 0 { next }
        NF < 4 { malformed = 1; next }
        {
            description = ""
            for (i = 5; i <= NF; i++)
                description = description (i == 5 ? "" : " ") $i
            printf "%s\t%s\t%s\t%s\t%s\n", $1, $2, $3, $4, description
        }
        END { if (malformed) exit 1 }
    '); then
        [[ -z $formatted ]] || printf '%s\n' "$formatted"
    else
        _ops_services_error 'Servis listesi beklenen biçimde okunamadı.'
        return 1
    fi
)

# ops_services_table [all|failed|inactive|active]
# Başlıklı, boşluklarla hizalı terminal görünümü. Ham TSV sözleşmesi değişmez.
ops_services_table() (
    set -o pipefail
    export LC_ALL=C
    if (( $# > 1 )); then
        _ops_services_error 'Kullanım: ops_services_table [all|failed|inactive|active]'
        return 2
    fi

    local rows
    # Önce sorguyu tamamla: erişim/komut hatasında başarı başlığı yazdırma.
    if rows=$(ops_services_list "$@"); then
        :
    else
        return $?
    fi

    if printf '%s\n' "$rows" | command awk -F '\t' '
        BEGIN {
            header[1] = "UNIT"; header[2] = "LOAD"
            header[3] = "ACTIVE"; header[4] = "SUB"
            header[5] = "DESCRIPTION"
            for (i = 1; i <= 4; i++) width[i] = length(header[i])
        }
        NF == 0 { next }
        NF != 5 || $1 == "" || $2 == "" || $3 == "" || $4 == "" {
            malformed = 1
            next
        }
        {
            count++
            for (i = 1; i <= 5; i++) cell[count, i] = $i
            for (i = 1; i <= 4; i++)
                if (length($i) > width[i]) width[i] = length($i)
        }
        END {
            if (malformed) exit 1
            for (i = 1; i <= 4; i++) printf "%-*s  ", width[i], header[i]
            printf "%s\n", header[5]
            for (row = 1; row <= count; row++) {
                for (i = 1; i <= 4; i++)
                    printf "%-*s  ", width[i], cell[row, i]
                printf "%s\n", cell[row, 5]
            }
        }
    '; then
        return 0
    fi
    _ops_services_error 'Servis tablosu biçimlendirilemedi.'
    return 1
)

# ops_services_status UNIT
# stdout: sabit sırada Id, LoadState, ActiveState, SubState, UnitFileState,
# Result ve Description alanları; her satır KEY=VALUE biçimindedir.
# Servisin failed/inactive olması sorguyu başarısız yapmaz; durum veridir.
ops_services_status() (
    set -o pipefail
    export LC_ALL=C SYSTEMD_COLORS=0
    if (( $# != 1 )); then
        _ops_services_error 'Kullanım: ops_services_status SERVIS'
        return 2
    fi
    local unit properties key value query_status=0
    local id= load_state= active_state= sub_state= unit_file_state= result= description=
    unit=$(_ops_services_unit "$1") || return $?
    _ops_services_require systemctl || return $?
    _ops_services_manager || return $?

    if properties=$(command systemctl show --no-pager \
        --property=Id,LoadState,ActiveState,SubState,UnitFileState,Result,Description \
        -- "$unit"); then
        :
    else
        # Bazı sürümlerde not-found özellikleriyle birlikte hata kodu döner.
        # Çıktıyı önce ayrıştırıp kaynağın yokluğunu işlem hatasından ayırırız.
        query_status=$?
    fi

    while IFS='=' read -r key value; do
        case $key in
            Id) id=$value ;;
            LoadState) load_state=$value ;;
            ActiveState) active_state=$value ;;
            SubState) sub_state=$value ;;
            UnitFileState) unit_file_state=$value ;;
            Result) result=$value ;;
            Description) description=$value ;;
        esac
    done <<< "$properties"

    if [[ $load_state == not-found ]]; then
        _ops_services_error "Servis bulunamadı: $unit"
        return 3
    fi
    if (( query_status != 0 )); then
        _ops_services_error "Servis bilgileri okunamadı: $unit"
        return 1
    fi
    if [[ -z $id || -z $load_state || -z $active_state || -z $sub_state ]]; then
        _ops_services_error "Servis özellikleri beklenen biçimde okunamadı: $unit"
        return 1
    fi
    printf 'Id=%s\nLoadState=%s\nActiveState=%s\nSubState=%s\nUnitFileState=%s\nResult=%s\nDescription=%s\n' \
        "$id" "$load_state" "$active_state" "$sub_state" "$unit_file_state" "$result" "$description"
)

# Ekip arayüzü: aşağıdaki üç fonksiyonu gerçek ops dosyası çağırır.
# Eski ops_services_* fonksiyonlarının TSV / tek servis sözleşmesi korunur.
# Ortak yardımcı yoksa yalnız bu modüle ait bir yedek görünüm kullanılır;
# source sırasında global ops_* yardımcıları tanımlanmaz veya değiştirilmez.
_ops_services_display() {
    local kind=$1
    shift
    local helper="ops_$kind"
    if declare -F "$helper" >/dev/null; then
        "$helper" "$@"
        return $?
    fi
    case $kind in
        header) printf '\n=== %s ===\n' "$1" ;;
        kv) printf '  %-20s %s\n' "$1:" "$2" ;;
        ok) printf '[ OK ] %s\n' "$*" ;;
        warn) printf '[UYARI] %s\n' "$*" >&2 ;;
        *) return 2 ;;
    esac
}

# services_status
# Argümansız genel liste. inactive tek başına arıza anlamına gelmez.
services_status() {
    if (( $# != 0 )); then
        _ops_services_error 'Kullanım: services_status (argüman almaz)'
        return 2
    fi
    local table
    if table=$(ops_services_table all); then
        :
    else
        return $?
    fi
    _ops_services_display header 'Servis durumları'
    _ops_services_display kv 'Kapsam' 'systemd yöneticisinin belleğindeki servis birimleri'
    _ops_services_display kv 'inactive' 'Tek başına arıza anlamına gelmez.'
    printf '%s\n' "$table"
    _ops_services_display ok 'Servis durumları okundu.'
    return 0
}

# services_failed
# Yalnız ActiveState=failed; inactive servisleri başarısız diye etiketlemez.
services_failed() {
    if (( $# != 0 )); then
        _ops_services_error 'Kullanım: services_failed (argüman almaz)'
        return 2
    fi
    local table
    if table=$(ops_services_table failed); then
        :
    else
        return $?
    fi
    _ops_services_display header 'Başarısız servisler'
    # Tablo her zaman bir başlık satırı üretir. Komut ikamesi sondaki LF'yi
    # kaldırır; kalan LF varsa en az bir veri satırı vardır.
    if [[ $table == *$'\n'* ]]; then
        printf '%s\n' "$table"
        _ops_services_display warn 'Sorguda başarısız durumdaki servisler bulundu.'
    else
        _ops_services_display ok 'Sorgulanan servis birimlerinde failed durumu bulunmadı.'
    fi
    return 0
}

# services_summary
# stdout: yalnız sabit ASCII key=value satırları; her durumda return 0.
# status, sorgunun durumudur; failed_count sistemdeki başarısız birimleri sayar.
# Tek anlık listeden bütün durumlar sayılır; activating/deactivating gibi
# geçiş durumları other_count içindedir. Böylece kategorilerin toplamı korunur.
services_summary() {
    local status=ok rows counts query_status=0
    local total_count=unknown active_count=unknown inactive_count=unknown
    local failed_count=unknown other_count=unknown

    if (( $# != 0 )); then
        # Özet sözleşmesi gereği kullanım hatası da veri olarak bildirilir.
        status=error
    elif rows=$(ops_services_list all 2>/dev/null); then
        if counts=$(LC_ALL=C command awk -F '\t' '
            NF == 0 { next }
            NF != 5 || $1 == "" || $2 == "" || $3 == "" || $4 == "" {
                malformed = 1
                next
            }
            {
                total++
                if ($3 == "active") active++
                else if ($3 == "inactive") inactive++
                else if ($3 == "failed") failed++
                else other++
            }
            END {
                if (malformed) exit 1
                printf "%d %d %d %d %d\n", total, active, inactive, failed, other
            }
        ' <<< "$rows" 2>/dev/null); then
            read -r total_count active_count inactive_count failed_count other_count <<< "$counts"
        else
            status=error
        fi
    else
        query_status=$?
        case $query_status in
            3|4) status=unavailable ;;
            *) status=error ;;
        esac
    fi

    printf 'status=%s\nscope=loaded_units\n' "$status"
    printf 'total_count=%s\nactive_count=%s\ninactive_count=%s\nfailed_count=%s\nother_count=%s\n' \
        "$total_count" "$active_count" "$inactive_count" "$failed_count" "$other_count"
    return 0
}
