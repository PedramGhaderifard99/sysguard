# shellcheck shell=bash
# logs.sh - analyse authentication logs (failed SSH logins, sudo use) and journal errors

# Decide where authentication logs come from.
# Order of preference: $AUTH_LOG (explicit file) > journald > /var/log/auth.log > /var/log/secure
logs_detect_source() {
    if [[ -n "${AUTH_LOG:-}" ]]; then
        echo "$AUTH_LOG"
    elif have journalctl && [[ -n "$(journalctl -q --since "$LOG_SINCE" -n 1 _COMM=sshd 2>/dev/null)" ]]; then
        echo "journald"
    elif [[ -r /var/log/auth.log ]]; then      # Debian / Ubuntu
        echo /var/log/auth.log
    elif [[ -r /var/log/secure ]]; then        # RHEL / Fedora / Rocky
        echo /var/log/secure
    else
        echo none
    fi
}

# Print the log lines of the given source to stdout
logs_read() {
    case "$1" in
        journald) journalctl -q --no-pager --since "$LOG_SINCE" _COMM=sshd + _COMM=sudo -o short 2>/dev/null ;;
        none)     ;;
        *)        cat -- "$1" ;;
    esac
}

logs_ssh() {
    header "SSH authentication"
    local src data
    src=$(logs_detect_source)
    info "Log source: $src"
    if [[ "$src" == none ]]; then
        info "No readable authentication log found (try running as root)"
        return
    fi
    data=$(logs_read "$src")

    local failed accepted
    failed=$(grep -cE 'sshd.*(Failed password|Invalid user)' <<<"$data" || true)
    accepted=$(grep -cE 'sshd.*Accepted (password|publickey)' <<<"$data" || true)
    info "Failed attempts: $failed | successful logins: $accepted"

    # Count failed attempts per source IP; flag IPs over the threshold
    local offenders
    offenders=$(grep -E 'sshd.*(Failed password|Invalid user)' <<<"$data" \
        | grep -oE 'from ([0-9]{1,3}\.){3}[0-9]{1,3}' \
        | awk '{print $2}' | sort | uniq -c | sort -rn \
        | awk -v t="$SSH_FAIL_THRESHOLD" '$1 >= t {printf "%s (%d attempts)\n", $2, $1}')
    if [[ -n "$offenders" ]]; then
        warn "IPs with >= $SSH_FAIL_THRESHOLD failed SSH attempts (possible brute force):"
        sed 's/^/         - /' <<<"$offenders"
    else
        ok "No brute-force pattern detected"
    fi

    # Most targeted usernames
    local targets
    targets=$(grep -E 'sshd.*Failed password' <<<"$data" \
        | sed -E 's/.*Failed password for (invalid user )?([^ ]+) from.*/\2/' \
        | sort | uniq -c | sort -rn | head -n 5)
    if [[ -n "$targets" ]]; then
        info "Most targeted usernames:"
        sed 's/^ */         /' <<<"$targets"
    fi

    # Root logins over SSH should normally be disabled
    if grep -qE 'sshd.*Accepted [a-z]+ for root ' <<<"$data"; then
        warn "Direct root login over SSH was accepted (consider PermitRootLogin no)"
    fi

    # sudo usage
    local sudo_count
    sudo_count=$(grep -cE 'sudo: .*COMMAND=' <<<"$data" || true)
    info "sudo commands executed: $sudo_count"
    if grep -qE 'sudo: .*(authentication failure|incorrect password)' <<<"$data"; then
        warn "Failed sudo authentication found"
    fi
}

logs_journal() {
    have journalctl || return 0
    header "System journal"
    local errors
    errors=$(journalctl -q --no-pager --since "$LOG_SINCE" -p err 2>/dev/null | wc -l)
    info "Messages with priority err or worse since '$LOG_SINCE': $errors"
    if (( errors > 0 )); then
        info "Last 5:"
        journalctl -q --no-pager --since "$LOG_SINCE" -p err -n 5 -o short 2>/dev/null | cut -c1-150 | sed 's/^/         /'
    fi
}

cmd_logs() {
    logs_ssh
    logs_journal
}
