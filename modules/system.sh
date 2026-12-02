
#!/usr/bin/env bash

# ==========================================================
# OpsKit - System Monitoring Module
# Author: Riad
# File: modules/system.sh
# ==========================================================

# ----------------------------------------------------------
# 1. Internal CPU calculation
# ----------------------------------------------------------
_system_cpu_usage() {
    local user nice system idle iowait irq softirq steal
    local idle1 total1 idle2 total2 total_diff idle_diff

    read -r _ user nice system idle iowait irq softirq steal _ < /proc/stat || return 1

    idle1=$((idle + iowait))
    total1=$((user + nice + system + idle + iowait + irq + softirq + steal))

    sleep 1

    read -r _ user nice system idle iowait irq softirq steal _ < /proc/stat || return 1

    idle2=$((idle + iowait))
    total2=$((user + nice + system + idle + iowait + irq + softirq + steal))

    total_diff=$((total2 - total1))
    idle_diff=$((idle2 - idle1))

    (( total_diff > 0 )) || return 1

    awk -v t="$total_diff" -v i="$idle_diff" \
        'BEGIN { printf "%.1f", (t-i)*100/t }'
}

# ----------------------------------------------------------
# 2. System status
# ----------------------------------------------------------
system_status() {
    ops_header "System Status"

    ops_kv "Hostname" "$(hostname)"
    ops_kv "Operating System" "$(uname -s)"
    ops_kv "Kernel" "$(uname -r)"
    ops_kv "Architecture" "$(uname -m)"
    ops_kv "Uptime" "$(uptime -p 2>/dev/null)"

    ops_ok "System status retrieved"
}

# ----------------------------------------------------------
# 3. System resources
# ----------------------------------------------------------
system_resources() {
    ops_header "System Resources"

    local cpu_usage
    cpu_usage=$(_system_cpu_usage 2>/dev/null)

    if [[ "$cpu_usage" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
        ops_kv "CPU Usage" "${cpu_usage}%"
    else
        ops_warn "Unable to calculate CPU usage"
    fi

    echo
    free -h

    ops_ok "Resource information retrieved"
}

# ----------------------------------------------------------
# 4. Disk monitoring
# ----------------------------------------------------------
system_disk() {
    ops_header "Disk Monitoring"

    if ! command -v df >/dev/null 2>&1; then
        ops_err "df command not found"
        return 1
    fi

    df -hP

    local usage
    usage=$(df -P / | awk 'NR==2 {print $5}')

    if [[ "$usage" =~ ^[0-9]+%$ ]]; then
        local percentage=${usage%\%}

        if (( percentage >= 80 )); then
            ops_warn "Root disk usage: $usage"
        else
            ops_ok "Root disk usage: $usage"
        fi
    fi
}

# ----------------------------------------------------------
# 5. Top processes
# ----------------------------------------------------------
system_processes() {
    ops_header "Top Processes"

    echo "--- Highest CPU Usage ---"
    ps -eo pid,comm,%cpu,%mem --sort=-%cpu | head -n 6

    echo
    echo "--- Highest Memory Usage ---"
    ps -eo pid,comm,%cpu,%mem --sort=-%mem | head -n 6

    ops_ok "Process information retrieved"
}

# ----------------------------------------------------------
# 6. Machine-readable system summary
# IMPORTANT: Only key=value output
# ----------------------------------------------------------
system_summary() {
    local hostname kernel uptime_seconds cpu_usage
    local ram_total_mb ram_used_mb ram_usage
    local swap_total_mb swap_used_mb swap_usage
    local disk_usage disk_total_mb disk_used_mb

    hostname=$(hostname 2>/dev/null || echo unknown)
    kernel=$(uname -r 2>/dev/null || echo unknown)

    uptime_seconds=$(awk '{printf "%d", $1}' /proc/uptime 2>/dev/null)
    [[ "$uptime_seconds" =~ ^[0-9]+$ ]] || uptime_seconds=0

    cpu_usage=$(_system_cpu_usage 2>/dev/null)
    [[ "$cpu_usage" =~ ^[0-9]+([.][0-9]+)?$ ]] || cpu_usage=0

    local memory_data
    memory_data=$(awk '
        /^MemTotal:/ { total=$2 }
        /^MemAvailable:/ { available=$2 }
        /^SwapTotal:/ { stotal=$2 }
        /^SwapFree:/ { sfree=$2 }
        END {
            used=total-available
            printf "ram_total_mb=%d\n", total/1024
            printf "ram_used_mb=%d\n", used/1024
            printf "ram_usage=%.1f\n", used*100/total

            if (stotal > 0) {
                suse=stotal-sfree
                printf "swap_total_mb=%d\n", stotal/1024
                printf "swap_used_mb=%d\n", suse/1024
                printf "swap_usage=%.1f\n", suse*100/stotal
            } else {
                print "swap_total_mb=0"
                print "swap_used_mb=0"
                print "swap_usage=0.0"
            }
        }
    ' /proc/meminfo 2>/dev/null)

    while IFS='=' read -r key value; do
        case "$key" in
            ram_total_mb) ram_total_mb=$value ;;
            ram_used_mb) ram_used_mb=$value ;;
            ram_usage) ram_usage=$value ;;
            swap_total_mb) swap_total_mb=$value ;;
            swap_used_mb) swap_used_mb=$value ;;
            swap_usage) swap_usage=$value ;;
        esac
    done <<< "$memory_data"

    disk_usage=$(df -P / 2>/dev/null | awk 'NR==2 {gsub("%","",$5); print $5}')
    disk_total_mb=$(df -BM -P / 2>/dev/null | awk 'NR==2 {gsub("M","",$2); print $2}')
    disk_used_mb=$(df -BM -P / 2>/dev/null | awk 'NR==2 {gsub("M","",$3); print $3}')

    [[ "$disk_usage" =~ ^[0-9]+$ ]] || disk_usage=0
    [[ "$disk_total_mb" =~ ^[0-9]+$ ]] || disk_total_mb=0
    [[ "$disk_used_mb" =~ ^[0-9]+$ ]] || disk_used_mb=0

    printf 'hostname=%s\n' "$hostname"
    printf 'kernel=%s\n' "$kernel"
    printf 'uptime_seconds=%s\n' "$uptime_seconds"
    printf 'cpu_usage=%s\n' "$cpu_usage"

    printf 'ram_total_mb=%s\n' "${ram_total_mb:-0}"
    printf 'ram_used_mb=%s\n' "${ram_used_mb:-0}"
    printf 'ram_usage=%s\n' "${ram_usage:-0}"

    printf 'swap_total_mb=%s\n' "${swap_total_mb:-0}"
    printf 'swap_used_mb=%s\n' "${swap_used_mb:-0}"
    printf 'swap_usage=%s\n' "${swap_usage:-0}"

    printf 'disk_root_usage=%s\n' "$disk_usage"
    printf 'disk_root_total_mb=%s\n' "$disk_total_mb"
    printf 'disk_root_used_mb=%s\n' "$disk_used_mb"

    return 0
}

