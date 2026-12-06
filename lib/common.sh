# shellcheck shell=bash
# common.sh - shared helpers for sysguard modules (logging, colors, config)

# ---------- Colors (disabled when output is not a terminal) ----------
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    C_RED=$'\e[31m'; C_GREEN=$'\e[32m'; C_YELLOW=$'\e[33m'
    C_BLUE=$'\e[34m'; C_BOLD=$'\e[1m'; C_RESET=$'\e[0m'
else
    C_RED=""; C_GREEN=""; C_YELLOW=""; C_BLUE=""; C_BOLD=""; C_RESET=""
fi

disable_colors() { C_RED=""; C_GREEN=""; C_YELLOW=""; C_BLUE=""; C_BOLD=""; C_RESET=""; }

# Global counters used to compute the exit status
SG_WARNINGS=0
SG_CRITICALS=0
SG_SYSLOG="${SG_SYSLOG:-1}"   # 0 = do not send warnings to syslog
# shellcheck disable=SC2034  # used by bin/sysguard
SG_CONFIG_FILE=""

# ---------- Defaults (overridden by the config file) ----------
CPU_LOAD_WARN_FACTOR="${CPU_LOAD_WARN_FACTOR:-1.0}"   # load1 / cores
MEM_WARN_PERCENT="${MEM_WARN_PERCENT:-80}"
MEM_CRIT_PERCENT="${MEM_CRIT_PERCENT:-90}"
DISK_WARN_PERCENT="${DISK_WARN_PERCENT:-80}"
DISK_CRIT_PERCENT="${DISK_CRIT_PERCENT:-90}"
INODE_WARN_PERCENT="${INODE_WARN_PERCENT:-80}"
SSH_FAIL_THRESHOLD="${SSH_FAIL_THRESHOLD:-5}"
LOG_SINCE="${LOG_SINCE:-24 hours ago}"
BACKUP_SOURCES="${BACKUP_SOURCES:-/etc}"
BACKUP_DEST="${BACKUP_DEST:-/var/backups/sysguard}"
BACKUP_KEEP_DAYS="${BACKUP_KEEP_DAYS:-7}"
BACKUP_EXCLUDES="${BACKUP_EXCLUDES:-}"
REPORT_DIR="${REPORT_DIR:-/var/log/sysguard}"
SYSLOG_TAG="${SYSLOG_TAG:-sysguard}"

# ---------- Output helpers ----------
header() { printf '\n%s== %s ==%s\n' "$C_BOLD$C_BLUE" "$*" "$C_RESET"; }
ok()     { printf '  %s[ OK ]%s %s\n'   "$C_GREEN"  "$C_RESET" "$*"; }
info()   { printf '  %s[INFO]%s %s\n'   "$C_BLUE"   "$C_RESET" "$*"; }
warn()   { printf '  %s[WARN]%s %s\n'   "$C_YELLOW" "$C_RESET" "$*"; SG_WARNINGS=$((SG_WARNINGS + 1)); log_syslog warning "$*"; }
crit()   { printf '  %s[CRIT]%s %s\n'   "$C_RED"    "$C_RESET" "$*"; SG_CRITICALS=$((SG_CRITICALS + 1)); log_syslog crit "$*"; }
die()    { printf '%serror:%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; exit 2; }

# Send a message to syslog/journald if logger(1) is available.
log_syslog() {
    local prio="$1"; shift
    if [[ "$SG_SYSLOG" == 1 ]] && command -v logger >/dev/null 2>&1; then
        logger -t "$SYSLOG_TAG" -p "user.${prio}" -- "$*" 2>/dev/null || true
    fi
}

# ---------- Generic helpers ----------
is_root() { [[ "${EUID:-$(id -u)}" -eq 0 ]]; }

require_root() {
    is_root || die "this command must be run as root (try: sudo $0 $*)"
}

have() { command -v "$1" >/dev/null 2>&1; }

# Compare two decimal numbers: float_gt 1.5 1.2 -> true
float_gt() { awk -v a="$1" -v b="$2" 'BEGIN { exit !(a > b) }'; }

# Convert kibibytes to a human readable string
human_kb() {
    awk -v k="$1" 'BEGIN {
        split("K M G T P", u, " "); i = 1
        while (k >= 1024 && i < 5) { k /= 1024; i++ }
        printf "%.1f%s", k, u[i]
    }'
}

# Load configuration: --config flag > $SYSGUARD_CONF > /etc/sysguard/sysguard.conf
load_config() {
    local file="${1:-${SYSGUARD_CONF:-/etc/sysguard/sysguard.conf}}"
    if [[ -r "$file" ]]; then
        # shellcheck source=../etc/sysguard.conf
        source "$file"
        SG_CONFIG_FILE="$file"
    else
        # shellcheck disable=SC2034
        SG_CONFIG_FILE="(built-in defaults)"
    fi
}
