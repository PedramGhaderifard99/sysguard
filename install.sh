#!/usr/bin/env bash
#
# install.sh - install or remove sysguard
#
#   sudo ./install.sh              install files and enable the systemd timers
#   sudo ./install.sh --cron       install, but schedule with cron instead of systemd
#   sudo ./install.sh --uninstall  remove everything (config and backups are kept)
#
set -euo pipefail

PREFIX="${PREFIX:-/usr/local}"
BIN_DIR="$PREFIX/bin"
LIB_DIR="$PREFIX/lib/sysguard"
MAN_DIR="$PREFIX/share/man/man8"
CONF_DIR="/etc/sysguard"
UNIT_DIR="/etc/systemd/system"
SRC=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

UNITS=(sysguard-report.service sysguard-report.timer sysguard-backup.service sysguard-backup.timer)

msg() { printf '\e[1;32m==>\e[0m %s\n' "$*"; }
has_systemd() { [[ -d /run/systemd/system ]]; }

[[ $EUID -eq 0 ]] || { echo "Please run as root: sudo $0 $*" >&2; exit 1; }

do_install() {
    local mode="$1"
    msg "Installing program to $BIN_DIR and $LIB_DIR"
    install -d -m 755 "$BIN_DIR" "$LIB_DIR" "$MAN_DIR"
    install -m 755 "$SRC/bin/sysguard" "$BIN_DIR/sysguard"
    install -m 644 "$SRC"/lib/*.sh "$LIB_DIR/"

    msg "Installing man page"
    install -m 644 "$SRC/man/sysguard.8" "$MAN_DIR/sysguard.8"
    command -v mandb >/dev/null && mandb -q 2>/dev/null || true

    msg "Installing configuration to $CONF_DIR"
    install -d -m 755 "$CONF_DIR"
    if [[ -e "$CONF_DIR/sysguard.conf" ]]; then
        install -m 640 "$SRC/etc/sysguard.conf" "$CONF_DIR/sysguard.conf.new"
        echo "    existing config kept, new default saved as sysguard.conf.new"
    else
        install -m 640 "$SRC/etc/sysguard.conf" "$CONF_DIR/sysguard.conf"
    fi
    install -d -m 750 /var/log/sysguard
    install -m 644 "$SRC/logrotate/sysguard" /etc/logrotate.d/sysguard

    if [[ "$mode" == systemd ]] && has_systemd; then
        msg "Installing and enabling systemd timers"
        local u
        for u in "${UNITS[@]}"; do install -m 644 "$SRC/systemd/$u" "$UNIT_DIR/$u"; done
        systemctl daemon-reload
        systemctl enable --now sysguard-report.timer sysguard-backup.timer
        systemctl list-timers 'sysguard-*' --no-pager || true
    else
        msg "Installing cron job to /etc/cron.d/sysguard"
        install -m 644 "$SRC/cron/sysguard" /etc/cron.d/sysguard
    fi
    msg "Done. Try: sysguard help"
}

do_uninstall() {
    if has_systemd; then
        msg "Disabling systemd timers"
        systemctl disable --now sysguard-report.timer sysguard-backup.timer 2>/dev/null || true
        local u
        for u in "${UNITS[@]}"; do rm -f "$UNIT_DIR/$u"; done
        systemctl daemon-reload
    fi
    msg "Removing files"
    rm -f "$BIN_DIR/sysguard" "$MAN_DIR/sysguard.8" /etc/cron.d/sysguard /etc/logrotate.d/sysguard
    rm -rf "$LIB_DIR"
    msg "Removed. Kept: $CONF_DIR, /var/log/sysguard and your backups"
}

case "${1:-}" in
    "")          do_install systemd ;;
    --cron)      do_install cron ;;
    --uninstall) do_uninstall ;;
    -h|--help)   sed -n '3,8p' "$0" ;;
    *)           echo "unknown option: $1" >&2; exit 1 ;;
esac
