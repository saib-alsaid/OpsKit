#!/usr/bin/env bash
# modules/network.sh - Network Diagnostics Module
# Sorumlu: Saeb
# Bu dosya `ops` tarafından source edilir. Sadece okuma (read-only) işlemleri yapar.
#
# Dışa açık fonksiyonlar:
#   network_info              IP, arayüzler, gateway, DNS
#   network_check [hedef]     ping + DNS + HTTP kontrolü
#   network_ports             dinlenen portlar
#   network_port_processes    portları kullanan işlemler
#   network_summary           key=value özeti (ops diagnose için)

# ops dışında tek başına test edilirse diye yedek yardımcılar
if ! declare -F ops_header >/dev/null; then
  ops_header()  { printf '\n=== %s ===\n' "$1"; }
  ops_kv()      { printf '  %-20s %s\n' "$1:" "$2"; }
  ops_info()    { printf '[BİLGİ] %s\n' "$*"; }
  ops_ok()      { printf '[ OK ] %s\n' "$*"; }
  ops_warn()    { printf '[UYARI] %s\n' "$*" >&2; }
  ops_err()     { printf '[HATA] %s\n' "$*" >&2; }
  ops_has()     { command -v "$1" >/dev/null 2>&1; }
  ops_require() { local c; for c in "$@"; do ops_has "$c" || { ops_err "Gerekli komut bulunamadı: $c"; return 1; }; done; }
fi

# ---------- iç yardımcılar ----------
_net_iface() {
  ip route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}'
}
_net_gateway() {
  ip route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="via"){print $(i+1); exit}}'
}
_net_ip() {
  local iface="$1"
  [[ -z $iface ]] && return 0
  ip -4 -o addr show dev "$iface" scope global 2>/dev/null | awk '{print $4; exit}' | cut -d/ -f1
}
_net_dns_servers() {
  if ops_has resolvectl; then
    resolvectl dns 2>/dev/null | awk -F': ' 'NF>1 && $2!="" {print $2}' | tr ' ' '\n' | sort -u | paste -sd' ' -
  fi
}

# ---------- ops ip ----------
network_info() {
  ops_require ip || return 1

  ops_header "Ağ Arayüzleri"
  ip -brief address 2>/dev/null || ip address

  ops_header "Varsayılan Ağ Geçidi"
  local iface gw dns
  iface=$(_net_iface); gw=$(_net_gateway)
  if [[ -n $gw ]]; then
    ops_kv "Arayüz" "${iface:--}"
    ops_kv "Gateway" "$gw"
  else
    ops_warn "Varsayılan ağ geçidi bulunamadı (ağ bağlantısı yok olabilir)."
  fi

  ops_header "DNS Sunucuları"
  dns=$(_net_dns_servers)
  if [[ -n $dns ]]; then
    ops_kv "DNS" "$dns"
  elif [[ -r /etc/resolv.conf ]]; then
    grep '^nameserver' /etc/resolv.conf | sed 's/^/  /'
  else
    ops_warn "DNS bilgisi okunamadı."
  fi
}

# ---------- ops check [hedef] ----------
network_check() {
  local target="${1:-1.1.1.1}" name out loss rtt ip4 code rc=0

  if [[ ! $target =~ ^[A-Za-z0-9._:-]+$ ]]; then
    ops_err "Geçersiz hedef: '$target'. Örnek: ops check google.com"
    return 2
  fi
  # Hedef IP ise DNS/HTTP testini bilinen bir alan adıyla yap
  if [[ $target =~ ^[0-9.]+$ || $target == *:* ]]; then name="example.com"; else name="$target"; fi

  ops_header "Bağlantı Kontrolü ($target)"

  # 1) Ping
  if ops_has ping; then
    if out=$(ping -c 3 -W 2 "$target" 2>&1); then
      loss=$(grep -oE '[0-9.]+% packet loss' <<<"$out")
      rtt=$(awk -F'/' '/^rtt|^round-trip/ {print $5 " ms"}' <<<"$out")
      ops_ok "Ping başarılı  (kayıp: ${loss:-?}, ortalama gecikme: ${rtt:-?})"
    else
      ops_err "Ping başarısız: $target erişilemiyor."
      rc=1
    fi
  else
    ops_warn "ping komutu yok, ping testi atlandı (sudo apt install iputils-ping)."
  fi

  # 2) DNS
  if ops_has getent; then
    ip4=$(getent ahosts "$name" 2>/dev/null | awk 'NR==1{print $1}')
    if [[ -n $ip4 ]]; then
      ops_ok "DNS çözümleme başarılı  ($name -> $ip4)"
    else
      ops_err "DNS çözümleme başarısız: $name"
      rc=1
    fi
  fi

  # 3) HTTP(S)
  if ops_has curl; then
    code=$(curl -sS -o /dev/null -m 5 -w '%{http_code}' "https://$name" 2>/dev/null)
    if [[ $code =~ ^[23] ]]; then
      ops_ok "HTTPS erişimi başarılı  (https://$name -> HTTP $code)"
    else
      ops_err "HTTPS erişimi başarısız: https://$name (kod: ${code:-000})"
      rc=1
    fi
  else
    ops_warn "curl yok, HTTP testi atlandı (sudo apt install curl)."
  fi

  return "$rc"
}

# ---------- ops ports ----------
network_ports() {
  ops_require ss || return 1
  ops_header "Dinlenen Portlar"
  printf '  %-8s %-6s %s\n' "PORT" "PROTO" "ADRES"
  ss -H -tuln 2>/dev/null \
    | awk '{n=split($5,a,":"); printf "%s %s %s\n", a[n], $1, $5}' \
    | sort -n | uniq \
    | awk '{printf "  %-8s %-6s %s\n", $1, $2, $3}'
  ops_info "Toplam dinleyen soket (tekrarlar dahil): $(ss -H -tuln 2>/dev/null | wc -l)"
}

# ---------- ops ports --processes ----------
network_port_processes() {
  ops_require ss || return 1
  if [[ $EUID -ne 0 ]]; then
    ops_warn "Tüm işlemleri görmek için root gerekir: sudo ops ports --processes"
  fi
  ops_header "Portları Kullanan İşlemler"
  printf '  %-8s %-6s %-26s %s\n' "PORT" "PROTO" "ADRES" "İŞLEM (PID)"
  ss -H -tulnp 2>/dev/null \
    | awk '{
        n=split($5,a,":"); p=$7; name="-"; pid="";
        if (match(p, /\(\("[^"]+"/)) name=substr(p, RSTART+3, RLENGTH-4);
        if (match(p, /pid=[0-9]+/))  pid=substr(p, RSTART+4, RLENGTH-4);
        if (pid != "") name=name " (" pid ")";
        printf "%s %s %s %s\n", a[n], $1, $5, name
      }' \
    | sort -n | uniq \
    | awk '{printf "  %-8s %-6s %-26s %s %s\n", $1, $2, $3, $4, $5}'
}

# ---------- ops diagnose için özet (key=value) ----------
network_summary() {
  local iface gw ip4 dns inet="fail" dnsok="fail" ports=0
  iface=$(_net_iface); gw=$(_net_gateway); ip4=$(_net_ip "$iface"); dns=$(_net_dns_servers)

  if ops_has ping && ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1; then inet="ok"; fi
  if ops_has getent && [[ -n $(getent ahosts example.com 2>/dev/null) ]]; then dnsok="ok"; fi
  if ops_has ss; then ports=$(ss -H -tuln 2>/dev/null | wc -l); fi

  echo "interface=${iface:-none}"
  echo "ip_address=${ip4:-none}"
  echo "gateway=${gw:-none}"
  echo "dns_servers=${dns:-unknown}"
  echo "internet=$inet"
  echo "dns_resolution=$dnsok"
  echo "listening_ports=$ports"
  return 0
}
