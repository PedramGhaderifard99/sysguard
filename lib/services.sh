# shellcheck shell=bash
# services.sh - systemd units, listening ports and pending package updates

# Space separated list of units that must be active (from config)
WATCH_SERVICES="${WATCH_SERVICES:-}"

services_systemd() {
    header "systemd services"
    if ! have systemctl || [[ ! -d /run/systemd/system ]]; then
        info "systemd is not running on this host, skipping"
        return
    fi

    local failed
    failed=$(systemctl list-units --type=service --state=failed --no-legend --plain 2>/dev/null | awk '{print $1}')
    if [[ -n "$failed" ]]; then
        crit "Failed units:"; sed 's/^/         - /' <<<"$failed"
    else
        ok "No failed services"
    fi

    local svc state
    for svc in $WATCH_SERVICES; do
        state=$(systemctl is-active "$svc" 2>/dev/null)
        if [[ "$state" == active ]]; then ok "$svc is active"
        else crit "$svc is ${state:-unknown}"; fi
    done
}

services_ports() {
    header "Listening TCP ports"
    if have ss; then
        ss -H -tlnp 2>/dev/null | awk '{print $4, $6}' | sort -u | head -n 20 \
            | while read -r addr proc; do
                proc=$(sed -E 's/.*\(\("([^"]+)".*/\1/' <<<"$proc")
                info "$addr ${proc:+($proc)}"
            done
    else
        info "ss not found (package iproute2)"
    fi
}

# Count pending updates with whatever package manager is present
services_updates() {
    header "Package updates"
    local n
    if have apt-get; then
        n=$(apt-get -s upgrade 2>/dev/null | grep -c '^Inst ' || true)
        info "Package manager: apt (dpkg)"
    elif have dnf; then
        n=$(dnf -q check-update 2>/dev/null | grep -cE '^[[:alnum:]]' || true)
        info "Package manager: dnf (rpm)"
    elif have yum; then
        n=$(yum -q check-update 2>/dev/null | grep -cE '^[[:alnum:]]' || true)
        info "Package manager: yum (rpm)"
    elif have zypper; then
        n=$(zypper -q lu 2>/dev/null | grep -c '^v ' || true)
        info "Package manager: zypper (rpm)"
    else
        info "No supported package manager found"; return
    fi
    if (( n > 0 )); then warn "$n package update(s) available"
    else ok "System is up to date (based on the local package index)"; fi

    [[ -f /var/run/reboot-required ]] && warn "A reboot is required (/var/run/reboot-required)"
    return 0
}

cmd_services() {
    services_systemd
    services_ports
    services_updates
}
