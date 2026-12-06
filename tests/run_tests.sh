#!/usr/bin/env bash
#
# run_tests.sh - small test suite for sysguard (no external framework needed)
#
# shellcheck disable=SC2016  # single quotes are intended in "bash -c" snippets
set -uo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
SG="$ROOT/bin/sysguard"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

PASS=0; FAIL=0
export NO_COLOR=1

check() {   # check "description" command...
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then
        printf '  \e[32mPASS\e[0m %s\n' "$desc"; PASS=$((PASS + 1))
    else
        printf '  \e[31mFAIL\e[0m %s\n' "$desc"; FAIL=$((FAIL + 1))
    fi
}

# Run sysguard and store stdout in $OUT and the exit code in $RC
run() { OUT=$("$SG" --no-syslog "$@" 2>&1); RC=$?; }
contains() { grep -qF -- "$1" <<<"$OUT"; }

echo "CLI"
run version;          check "version prints a version number" contains "sysguard 1."
run help;             check "help lists commands" contains "backup [ACTION]"
run nosuchcommand;    check "unknown command exits with 2" test "$RC" -eq 2
run -c /nonexistent health; check "missing config file is an error" test "$RC" -eq 2

echo "health"
run health
check "health runs" contains "== Memory =="
check "health exit code is 0, 1 or 2" test "$RC" -le 2
cat > "$TMP/strict.conf" <<'EOF'
DISK_WARN_PERCENT=0
DISK_CRIT_PERCENT=101
EOF
run -c "$TMP/strict.conf" health
check "disk threshold from config triggers a warning" contains "[WARN]"

echo "users (fake passwd/shadow)"
cat > "$TMP/passwd" <<'EOF'
root:x:0:0:root:/root:/bin/bash
toor:x:0:0:backdoor:/root:/bin/bash
alice:x:1000:1000::/home/alice:/bin/bash
svc:x:999:999::/nonexistent:/usr/sbin/nologin
EOF
cat > "$TMP/shadow" <<'EOF'
root:$6$abc:19000:0:99999:7:::
toor::19000:0:99999:7:::
alice:$6$xyz:20000:0:99999:7:::
svc:!:19000:0:99999:7:::
EOF
printf 'sudo:x:27:alice\n' > "$TMP/group"
OUT=$(PASSWD_FILE="$TMP/passwd" SHADOW_FILE="$TMP/shadow" GROUP_FILE="$TMP/group" "$SG" --no-syslog users 2>&1); RC=$?
check "detects extra UID 0 account" contains "UID 0 besides root: toor"
check "detects empty password" contains "EMPTY password: toor"
check "lists sudo members" contains "sudo/wheel/admin: alice"
check "critical findings give exit code 2" test "$RC" -eq 2

echo "logs (fixture)"
OUT=$(AUTH_LOG="$ROOT/tests/fixtures/auth.log" "$SG" --no-syslog logs 2>&1); RC=$?
check "counts failed attempts" contains "Failed attempts: 11"
check "flags brute-force IP" contains "203.0.113.45 (8 attempts)"
check "does not flag IP under threshold" bash -c '! grep -q "198.51.100.7 (" <<<"$1"' _ "$OUT"
check "counts sudo commands" contains "sudo commands executed: 1"
check "warnings give exit code 1" test "$RC" -eq 1

echo "backup"
mkdir -p "$TMP/data/sub"
echo "important" > "$TMP/data/sub/file.txt"
echo "skip me" > "$TMP/data/sub/cache.tmp"
cat > "$TMP/backup.conf" <<EOF
BACKUP_SOURCES="$TMP/data"
BACKUP_DEST="$TMP/backups"
BACKUP_EXCLUDES="*.tmp"
BACKUP_KEEP_DAYS=3
EOF
if [[ $EUID -eq 0 ]]; then
    mkdir -p "$TMP/backups"
    touch -d '10 days ago' "$TMP/backups/old-host.tar.gz"
    run -c "$TMP/backup.conf" backup create
    check "backup create succeeds" test "$RC" -eq 0
    archive=$(find "$TMP/backups" -name '*.tar.gz' -newer "$TMP/backup.conf" | head -n 1)
    check "archive exists" test -s "$archive"
    check "checksum file exists" test -s "$archive.sha256"
    check "old archive was rotated" test ! -e "$TMP/backups/old-host.tar.gz"
    check "excluded files are not in the archive" bash -c '! tar -tzf "$1" | grep -q cache.tmp' _ "$archive"
    run -c "$TMP/backup.conf" backup verify
    check "verify passes on a good archive" test "$RC" -eq 0
    run -c "$TMP/backup.conf" backup restore "$archive" "$TMP/restore"
    check "restore extracts the files" test -f "$TMP/restore/${TMP#/}/data/sub/file.txt"
    echo "garbage" >> "$archive"
    run -c "$TMP/backup.conf" backup verify
    check "verify detects a corrupted archive" test "$RC" -eq 2
else
    echo "  SKIP backup tests (need root)"
fi

echo
echo "Result: $PASS passed, $FAIL failed"
(( FAIL == 0 ))
