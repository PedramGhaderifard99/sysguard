# shellcheck shell=bash
# users.sh - security audit of local accounts, groups and important file permissions

PASSWD_FILE="${PASSWD_FILE:-/etc/passwd}"
SHADOW_FILE="${SHADOW_FILE:-/etc/shadow}"
GROUP_FILE="${GROUP_FILE:-/etc/group}"

users_uid0() {
    local extra
    extra=$(awk -F: '$3 == 0 && $1 != "root" {print $1}' "$PASSWD_FILE")
    if [[ -n "$extra" ]]; then
        crit "Accounts with UID 0 besides root: $(echo "$extra" | tr '\n' ' ')"
    else
        ok "Only root has UID 0"
    fi
}

users_login_shells() {
    local list count
    # Human accounts: UID >= UID_MIN from /etc/login.defs (usually 1000)
    local uid_min
    uid_min=$(awk '/^UID_MIN/ {print $2}' /etc/login.defs 2>/dev/null)
    uid_min=${uid_min:-1000}
    list=$(awk -F: -v min="$uid_min" '$3 >= min && $3 != 65534 && $7 !~ /(nologin|false)$/ {print $1 " (uid " $3 ", " $7 ")"}' "$PASSWD_FILE")
    count=$(grep -c . <<<"$list" || true)
    info "Human accounts with a login shell: $count"
    [[ -n "$list" ]] && sed 's/^/         - /' <<<"$list"
}

users_passwords() {
    if [[ ! -r "$SHADOW_FILE" ]]; then
        info "Cannot read $SHADOW_FILE (run as root for password checks)"
        return
    fi
    local empty
    empty=$(awk -F: '$2 == "" {print $1}' "$SHADOW_FILE")
    if [[ -n "$empty" ]]; then
        crit "Accounts with an EMPTY password: $(echo "$empty" | tr '\n' ' ')"
    else
        ok "No accounts with empty passwords"
    fi

    # Passwords older than PASS_MAX_DAYS-like limit (field 3 = last change, in days since epoch)
    local today
    today=$(( $(date +%s) / 86400 ))
    local old
    old=$(awk -F: -v t="$today" '$2 !~ /^[!*]/ && $2 != "" && $3 != "" && (t - $3) > 365 {print $1}' "$SHADOW_FILE")
    [[ -n "$old" ]] && warn "Passwords not changed for over 1 year: $(echo "$old" | tr '\n' ' ')"
}

users_sudoers() {
    local members
    members=$(awk -F: '$1 == "sudo" || $1 == "wheel" || $1 == "admin" {print $4}' "$GROUP_FILE" | tr ',' '\n' | sed '/^$/d' | sort -u)
    if [[ -n "$members" ]]; then
        info "Members of sudo/wheel/admin: $(echo "$members" | tr '\n' ' ')"
    else
        info "No members in sudo/wheel/admin groups"
    fi
}

users_last_logins() {
    local recent
    if have lastlog; then
        recent=$(lastlog 2>/dev/null | awk 'NR > 1 && $0 !~ /Never logged in/' | head -n 5)
    elif have last; then
        recent=$(last -n 5 2>/dev/null | sed '/^$/d;/^wtmp/d')
    fi
    if [[ -n "${recent:-}" ]]; then
        info "Recent logins:"; sed 's/^/         /' <<<"$recent"
    fi
}

# Check permissions of critical files (expected octal mode, max allowed)
users_file_perms() {
    header "Critical file permissions"
    local entry file want mode
    for entry in "/etc/passwd:644" "/etc/group:644" "/etc/shadow:640" "/etc/gshadow:640" "/etc/sudoers:440"; do
        file=${entry%%:*}; want=${entry##*:}
        [[ -e "$file" ]] || continue
        mode=$(stat -c '%a' "$file")
        # Fail if the file grants any permission bit that the expected mode doesn't
        if (( (8#$mode & ~8#$want) != 0 )); then
            crit "$file has mode $mode (expected $want or stricter)"
        else
            ok "$file mode $mode"
        fi
    done

    # World-writable files in /etc are almost always a mistake
    local ww
    ww=$(find /etc -xdev -type f -perm -0002 2>/dev/null | head -n 10)
    if [[ -n "$ww" ]]; then
        warn "World-writable files in /etc:"; sed 's/^/         /' <<<"$ww"
    else
        ok "No world-writable files in /etc"
    fi

    # SUID binaries outside the usual locations
    local suid
    suid=$(find / -xdev -type f -perm -4000 \
        ! -path '/usr/bin/*' ! -path '/usr/sbin/*' ! -path '/bin/*' ! -path '/sbin/*' \
        ! -path '/usr/lib/*' ! -path '/usr/libexec/*' ! -path '/snap/*' 2>/dev/null | head -n 10)
    if [[ -n "$suid" ]]; then
        warn "SUID files outside standard paths:"; sed 's/^/         /' <<<"$suid"
    else
        ok "No unusual SUID files"
    fi
}

cmd_users() {
    header "User accounts"
    users_uid0
    users_passwords
    users_login_shells
    users_sudoers
    users_last_logins
    users_file_perms
}
