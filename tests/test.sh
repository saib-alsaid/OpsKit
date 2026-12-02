#!/usr/bin/env bash
# OpsKit - Otomatik test betiği
# Kullanım: bash tests/test.sh            (tüm testler)
#           bash tests/test.sh --offline  (ağ gerektiren testleri atla)
#
# Çıkış kodu: 0 = hepsi geçti, 1 = en az bir test başarısız.
# Ortamda olmayan araçlar (ip, ss, systemd, ping...) için ilgili testler ATLANIR.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OPS="$ROOT/ops"
export NO_COLOR=1

OFFLINE=0
[[ ${1:-} == "--offline" ]] && OFFLINE=1

PASS=0; FAIL=0; SKIP=0

pass() { printf '  [GEÇTİ]   %s\n' "$1"; PASS=$((PASS + 1)); }
fail() { printf '  [BAŞARISIZ] %s\n' "$1"; FAIL=$((FAIL + 1)); }
skip() { printf '  [ATLANDI] %s (%s)\n' "$1" "$2"; SKIP=$((SKIP + 1)); }
section() { printf '\n== %s ==\n' "$1"; }

has() { command -v "$1" >/dev/null 2>&1; }

# run_ops <argümanlar...>  ->  OUT (stdout+stderr), RC (çıkış kodu)
run_ops() {
  OUT="$(timeout 30 "$OPS" "$@" 2>&1)"
  RC=$?
}

# expect_rc <ad> <beklenen_kod> <argümanlar...>
expect_rc() {
  local name="$1" want="$2"; shift 2
  run_ops "$@"
  if [[ $RC -eq $want ]]; then pass "$name"; else fail "$name (beklenen rc=$want, gelen rc=$RC)"; fi
}

# expect_out <ad> <desen> : son çalıştırılan komutun çıktısı desen içermeli
expect_out() {
  if grep -q -- "$2" <<<"$OUT"; then pass "$1"; else fail "$1 (çıktıda '$2' bulunamadı)"; fi
}

# ---------------------------------------------------------------------
section "1. Dosyalar ve sözdizimi"
for f in ops install.sh modules/system.sh modules/network.sh modules/logs.sh modules/services.sh; do
  if [[ ! -f $ROOT/$f ]]; then
    fail "$f mevcut"
  elif bash -n "$ROOT/$f" 2>/dev/null; then
    pass "$f sözdizimi doğru"
  else
    fail "$f sözdizimi hatası"
  fi
done

# ---------------------------------------------------------------------
section "2. Fonksiyon sözleşmesi (modüller arası isim uyumu)"
check_fn() {  # <modül> <fonksiyon>
  if ( source "$ROOT/modules/$1.sh" 2>/dev/null && declare -F "$2" >/dev/null ); then
    pass "$1.sh -> $2"
  else
    fail "$1.sh içinde '$2' tanımlı değil"
  fi
}
check_fn system system_status
check_fn system system_resources
check_fn system system_disk
check_fn system system_processes
check_fn system system_summary
check_fn services services_status
check_fn services services_failed
check_fn services services_summary
check_fn logs logs_analyze
check_fn logs logs_summary
check_fn network network_info
check_fn network network_check
check_fn network network_ports
check_fn network network_port_processes
check_fn network network_summary

# ---------------------------------------------------------------------
section "3. Yardım, sürüm ve hatalı kullanım"
expect_rc "ops help rc=0" 0 help
expect_out "ops help komutları listeliyor" "diagnose"
expect_rc "ops version rc=0" 0 version
expect_out "ops version sürüm yazıyor" "OpsKit"
expect_rc "bilinmeyen komut rc=2" 2 foobar
expect_out "bilinmeyen komut hata mesajı" "Bilinmeyen komut"
expect_rc "logs parametresiz rc=2" 2 logs
expect_rc "ports geçersiz seçenek rc=2" 2 ports --x
expect_rc "diagnose geçersiz seçenek rc=2" 2 diagnose --x

# ---------------------------------------------------------------------
section "4. Sistem modülü"
expect_rc "ops status" 0 status
expect_out "status: Hostname" "Hostname"
expect_rc "ops resources" 0 resources
expect_out "resources: CPU" "CPU"
expect_rc "ops disk" 0 disk
expect_out "disk: Filesystem" "Filesystem"
expect_rc "ops processes" 0 processes
expect_out "processes: PID" "PID"

# ---------------------------------------------------------------------
section "5. Servis ve log modülü"
if has systemctl && [[ -d /run/systemd/system ]]; then
  expect_rc "ops services" 0 services
  expect_out "services: başlık" "Servis"
else
  skip "ops services" "systemd çalışmıyor"
fi
# Olmayan bir kaynak hata ile bitmemeli ya da anlamlı bir mesaj vermeli (çökmemeli)
run_ops logs opskit-olmayan-servis-xyz
if [[ $RC -le 3 ]]; then pass "logs: olmayan servis çökmüyor (rc=$RC)"; else fail "logs: olmayan servis beklenmeyen rc=$RC"; fi

# ---------------------------------------------------------------------
section "6. Ağ modülü"
if has ip; then
  expect_rc "ops ip" 0 ip
  expect_out "ip: arayüz başlığı" "Ağ Arayüzleri"
else
  skip "ops ip" "ip komutu yok"
fi
if has ss; then
  expect_rc "ops ports" 0 ports
  expect_out "ports: başlık" "Dinlenen Portlar"
  run_ops ports --processes
  if [[ $RC -eq 0 ]]; then pass "ops ports --processes"; else fail "ops ports --processes (rc=$RC)"; fi
else
  skip "ops ports" "ss komutu yok"
fi
if (( OFFLINE )); then
  skip "ops check" "--offline"
elif has curl; then
  expect_rc "ops check" 0 check
  expect_out "check: başlık" "Bağlantı Kontrolü"
else
  skip "ops check" "curl yok"
fi

# ---------------------------------------------------------------------
section "7. diagnose (metin)"
expect_rc "ops diagnose" 0 diagnose
for mod in SYSTEM SERVICES LOGS NETWORK; do
  expect_out "diagnose: $mod bölümü" "=== $mod ==="
done
if grep -q "modül kullanılamıyor" <<<"$OUT"; then
  fail "diagnose: bir modül 'kullanılamıyor' dedi"
else
  pass "diagnose: tüm modüller veri üretti"
fi

# ---------------------------------------------------------------------
section "8. diagnose --json"
JSON_OUT="$(timeout 30 "$OPS" diagnose --json 2>/dev/null)"
JSON_RC=$?
if [[ $JSON_RC -eq 0 ]]; then pass "ops diagnose --json rc=0"; else fail "ops diagnose --json rc=$JSON_RC"; fi
if has python3; then
  if python3 -c 'import sys,json; json.load(sys.stdin)' <<<"$JSON_OUT" 2>/dev/null; then
    pass "JSON geçerli (python3)"
  else
    fail "JSON geçersiz"
  fi
elif has jq; then
  if jq empty <<<"$JSON_OUT" 2>/dev/null; then pass "JSON geçerli (jq)"; else fail "JSON geçersiz"; fi
else
  skip "JSON doğrulama" "python3/jq yok"
fi
for key in generated_at hostname version modules system network; do
  if grep -q "\"$key\"" <<<"$JSON_OUT"; then pass "JSON anahtarı: $key"; else fail "JSON anahtarı eksik: $key"; fi
done

# ---------------------------------------------------------------------
section "9. diagnose --save"
mkdir -p "$ROOT/reports"
BEFORE="$(ls "$ROOT/reports" 2>/dev/null | wc -l)"
run_ops diagnose --save
AFTER="$(ls "$ROOT/reports" 2>/dev/null | wc -l)"
if [[ $RC -eq 0 && $AFTER -gt $BEFORE ]]; then pass "--save reports/ içine dosya yazdı"; else fail "--save dosya oluşturmadı (rc=$RC)"; fi
LATEST="$(ls -t "$ROOT"/reports/diagnose-*.txt 2>/dev/null | head -n1)"
if [[ -n $LATEST && -s $LATEST ]]; then
  pass "kaydedilen rapor boş değil"
  rm -f "$LATEST"   # test artığını temizle
else
  fail "kaydedilen rapor bulunamadı veya boş"
fi

# ---------------------------------------------------------------------
printf '\n----------------------------------------\n'
printf 'Sonuç: %d geçti, %d başarısız, %d atlandı\n' "$PASS" "$FAIL" "$SKIP"
(( FAIL == 0 ))
