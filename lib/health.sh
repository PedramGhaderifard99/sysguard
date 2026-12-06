# shellcheck shell=bash
# health.sh - CPU load, memory, swap, disk space and inode usage

health_uptime() {
    header "System"
    info "Hostname : $(hostname)"
    info "Kernel   : $(uname -r)"
    if [[ -r /etc/os-release ]]; then
        # shellcheck disable=SC1091
        info "OS       : $(. /etc/os-release && echo "${PRETTY_NAME:-$NAME}")"
    fi
    info "Uptime   : $(uptime -p 2>/dev/null || cut -d' ' -f1 /proc/uptime | awk '{printf "%d min", $1/60}')"
}

health_cpu() {
    header "CPU load"
    local cores load1 load5 load15 limit
    cores=$(nproc)
    read -r load1 load5 load15 _ < /proc/loadavg
    limit=$(awk -v c="$cores" -v f="$CPU_LOAD_WARN_FACTOR" 'BEGIN { printf "%.2f", c * f }')
    info "Cores: $cores | load average: $load1 $load5 $load15 (warn above $limit)"
    if float_gt "$load5" "$limit"; then
        warn "5-minute load $load5 is above $limit"
        info "Top CPU consumers:"
        ps -eo pid,user,pcpu,pmem,comm --sort=-pcpu | head -n 6 | sed 's/^/         /'
    else
        ok "Load is normal"
    fi
}

health_memory() {
    header "Memory"
    local total avail used pct swap_total swap_free swap_pct
    total=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
    avail=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
    used=$((total - avail))
    pct=$((used * 100 / total))
    info "RAM used: $(human_kb "$used") / $(human_kb "$total") (${pct}%)"
    if   (( pct >= MEM_CRIT_PERCENT )); then crit "Memory usage ${pct}% >= ${MEM_CRIT_PERCENT}%"
    elif (( pct >= MEM_WARN_PERCENT )); then warn "Memory usage ${pct}% >= ${MEM_WARN_PERCENT}%"
    else ok "Memory usage is normal"; fi

    swap_total=$(awk '/^SwapTotal:/ {print $2}' /proc/meminfo)
    swap_free=$(awk '/^SwapFree:/ {print $2}' /proc/meminfo)
    if (( swap_total > 0 )); then
        swap_pct=$(( (swap_total - swap_free) * 100 / swap_total ))
        info "Swap used: ${swap_pct}% of $(human_kb "$swap_total")"
        (( swap_pct >= MEM_WARN_PERCENT )) && warn "Swap usage ${swap_pct}% is high"
    else
        info "No swap configured"
    fi
}

# Real filesystems only: skip tmpfs, overlay, squashfs (snaps) and friends
_df_filter=(-x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs)

health_disk() {
    header "Disk space"
    local fs size used pct mnt
    while read -r fs size used pct mnt; do
        pct=${pct%\%}
        if   (( pct >= DISK_CRIT_PERCENT )); then crit "$mnt ($fs) is ${pct}% full"
        elif (( pct >= DISK_WARN_PERCENT )); then warn "$mnt ($fs) is ${pct}% full"
        else ok "$mnt  ${pct}% used ($used of $size)"; fi
    done < <(df -hP "${_df_filter[@]}" 2>/dev/null | awk 'NR > 1 {print $1, $2, $3, $5, $6}')

    header "Inodes"
    local itotal
    while read -r fs itotal pct mnt; do
        [[ "$pct" == "-" || "$itotal" == 0 ]] && continue
        pct=${pct%\%}
        if (( pct >= INODE_WARN_PERCENT )); then warn "$mnt inode usage is ${pct}%"
        else ok "$mnt  ${pct}% inodes used"; fi
    done < <(df -iP "${_df_filter[@]}" 2>/dev/null | awk 'NR > 1 {print $1, $2, $5, $6}')
}

cmd_health() {
    health_uptime
    health_cpu
    health_memory
    health_disk
}
