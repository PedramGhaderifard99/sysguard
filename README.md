# sysguard

[![CI](https://github.com/PedramGhaderifard99/sysguard/actions/workflows/ci.yml/badge.svg)](https://github.com/PedramGhaderifard99/sysguard/actions/workflows/ci.yml)
![Bash](https://img.shields.io/badge/bash-5.x-4EAA25?logo=gnubash&logoColor=white)
![License](https://img.shields.io/badge/license-MIT-blue)

**sysguard** is a Linux system administration and health-check toolkit written in pure Bash.
With one command it checks resource usage, audits user accounts, analyses authentication
logs for SSH brute-force attacks, watches systemd services and makes rotated, verified backups.
It can run by hand, from **cron**, or from **systemd timers**, and it reports problems to
**syslog/journald**.

I built it as a practical project while preparing for **LPIC-1**, to use the exam topics
(shell scripting, users and permissions, processes, filesystems, logging, scheduling,
systemd and package management) together in a real tool.

---

## Features

| Command | What it does |
|---|---|
| `sysguard health` | Load average vs. CPU cores, RAM and swap usage, disk space and inode usage per filesystem, top CPU processes when load is high |
| `sysguard users` | Accounts with UID 0, empty or old passwords, human accounts with a login shell, sudo/wheel members, last logins, permissions of `/etc/passwd`, `/etc/shadow`, `/etc/sudoers`, world-writable files in `/etc`, unusual SUID binaries |
| `sysguard logs` | Failed and accepted SSH logins, IPs with too many failures (brute force), most targeted usernames, root SSH logins, sudo usage and failures, journal errors |
| `sysguard services` | Failed systemd units, required services (`WATCH_SERVICES`), listening TCP ports, pending updates for apt, dnf, yum or zypper, reboot-required flag |
| `sysguard backup` | `create`, `list`, `verify`, `rotate`, `restore`: `tar.gz` archives with SHA-256 checksums and automatic deletion of old archives |
| `sysguard report` | Runs every check and saves a timestamped report in `/var/log/sysguard/` |

Other details:

- **Nagios-style exit codes**: `0` OK, `1` warnings, `2` critical. Easy to use in other scripts.
- Every warning is sent to syslog with the tag `sysguard` (`journalctl -t sysguard`).
- Works on **Debian/Ubuntu** and **RHEL/Fedora/Rocky** (detects `auth.log` vs `secure`, `apt` vs `dnf`/`yum`).
- One config file, `/etc/sysguard/sysguard.conf`, for all thresholds.
- Installer, man page, logrotate config, test suite and ShellCheck-clean code with GitHub Actions CI.

## Example output

```text
$ sudo sysguard health

== System ==
  [INFO] Hostname : web01
  [INFO] Kernel   : 6.8.0-49-generic
  [INFO] OS       : Ubuntu 24.04.1 LTS
  [INFO] Uptime   : up 3 days, 4 hours

== CPU load ==
  [INFO] Cores: 4 | load average: 0.32 0.41 0.38 (warn above 4.00)
  [ OK ] Load is normal

== Memory ==
  [INFO] RAM used: 2.1G / 7.7G (27%)
  [ OK ] Memory usage is normal

== Disk space ==
  [ OK ] /  41% used (19G of 49G)
  [WARN] /var (/dev/sdb1) is 86% full

== Summary ==
  1 warning(s)
```

```text
$ sudo sysguard logs

== SSH authentication ==
  [INFO] Log source: /var/log/auth.log
  [INFO] Failed attempts: 11 | successful logins: 1
  [WARN] IPs with >= 5 failed SSH attempts (possible brute force):
         - 203.0.113.45 (8 attempts)
  [INFO] Most targeted usernames:
         7 admin
         3 root
  [INFO] sudo commands executed: 1
  [WARN] Failed sudo authentication found
```

## Installation

```bash
git clone https://github.com/PedramGhaderifard99/sysguard.git
cd sysguard
sudo ./install.sh            # installs and enables the systemd timers
# or
sudo ./install.sh --cron     # uses /etc/cron.d/sysguard instead of systemd
```

The installer puts files here:

| Path | Content |
|---|---|
| `/usr/local/bin/sysguard` | main program |
| `/usr/local/lib/sysguard/*.sh` | modules |
| `/etc/sysguard/sysguard.conf` | configuration (kept on upgrade) |
| `/etc/systemd/system/sysguard-*.{service,timer}` | daily report and nightly backup |
| `/etc/logrotate.d/sysguard` | rotation of `/var/log/sysguard/*.log` |
| `/usr/local/share/man/man8/sysguard.8` | man page (`man sysguard`) |

Remove it with `sudo ./install.sh --uninstall` (config, reports and backups are kept).

You can also run it without installing: `sudo ./bin/sysguard health`.

## Usage

```bash
sysguard help
sudo sysguard health
sudo sysguard users
sudo sysguard logs
sudo sysguard services
sudo sysguard backup                 # same as "backup create"
sysguard backup list
sysguard backup verify
sudo sysguard backup restore /var/backups/sysguard/web01-20261206-023000.tar.gz /tmp/restore
sudo sysguard report

sysguard -c ./my.conf health         # use another config file
sudo AUTH_LOG=/var/log/auth.log.1 sysguard logs   # analyse an older log file
```

Use the exit code in your own scripts:

```bash
if ! sysguard --no-color health > /tmp/health.txt; then
    mail -s "Problems on $(hostname)" admin@example.com < /tmp/health.txt
fi
```

## Scheduling

**systemd timers** (default):

```bash
systemctl list-timers 'sysguard-*'
systemctl status sysguard-report.service
journalctl -u sysguard-backup.service
journalctl -t sysguard -p warning     # all findings
```

**cron** (`/etc/cron.d/sysguard`):

```cron
30 2 * * *  root  sysguard --no-color backup create >> /var/log/sysguard/backup.log 2>&1
0  7 * * *  root  sysguard --no-color report > /dev/null 2>&1
5  * * * *  root  sysguard --no-color logs > /dev/null 2>&1
```

## Configuration

`/etc/sysguard/sysguard.conf` is a plain Bash file:

```bash
DISK_WARN_PERCENT=80
DISK_CRIT_PERCENT=90
MEM_WARN_PERCENT=80
SSH_FAIL_THRESHOLD=5
LOG_SINCE="24 hours ago"
WATCH_SERVICES="cron sshd"
BACKUP_SOURCES="/etc /home /root"
BACKUP_DEST="/var/backups/sysguard"
BACKUP_EXCLUDES="*.cache* *.tmp node_modules"
BACKUP_KEEP_DAYS=7
```

See [`etc/sysguard.conf`](etc/sysguard.conf) for every option.

## Project structure

```text
sysguard/
├── bin/sysguard              # entry point: option parsing and command dispatch
├── lib/
│   ├── common.sh             # colors, output helpers, syslog, config loading
│   ├── health.sh             # CPU, memory, disk, inodes
│   ├── users.sh              # account and permission audit
│   ├── logs.sh               # SSH / sudo / journal analysis
│   ├── services.sh           # systemd, ports, package updates
│   └── backup.sh             # tar backups, checksums, rotation, restore
├── etc/sysguard.conf         # default configuration
├── systemd/                  # service and timer units
├── cron/sysguard             # cron alternative
├── logrotate/sysguard        # logrotate rules
├── man/sysguard.8            # man page
├── tests/                    # test suite and sample auth.log
├── install.sh                # installer / uninstaller
└── Makefile                  # make lint | test | install | uninstall
```

## Development

```bash
make lint        # shellcheck
sudo make test   # 24 tests (backup tests need root)
```

The tests use fake `passwd`/`shadow`/`group` files and a sample `auth.log`, so they never
touch the real system accounts. GitHub Actions runs ShellCheck, the tests and an
install/uninstall cycle on every push.

## LPIC-1 topics used

| LPIC-1 objective | Where it is used |
|---|---|
| 103.1 Work on the command line | the whole project: Bash, variables, functions, exit codes |
| 103.2 Process text streams with filters | `awk`, `sed`, `grep`, `sort`, `uniq -c`, `cut`, `tr`, `wc` in `logs.sh` and `users.sh` |
| 103.3 File management | `find` with `-perm`, `-mtime`, `-delete`; `tar` archives in `backup.sh` |
| 103.4 Streams, pipes and redirects | pipelines, `tee`, process substitution, here-docs |
| 103.5 Create, monitor and kill processes | `ps --sort`, `/proc/loadavg`, `nproc`, `uptime` |
| 103.6 Process priorities | `Nice=` and `IOSchedulingClass=` in the systemd units |
| 104.2 Maintain filesystem integrity | `df -h`, `df -i`, `du` |
| 104.5 Permissions and ownership | octal mode checks with `stat`, SUID and world-writable search, `install -m` |
| 102.4 / 102.5 Package management | update checks with `apt-get`, `dnf`, `yum`, `zypper` |
| 105.2 Simple scripts | modules, config sourcing, argument parsing, tests |
| 107.1 Users and groups | `/etc/passwd`, `/etc/shadow`, `/etc/group`, `/etc/login.defs`, password ageing |
| 107.2 Scheduling jobs | `/etc/cron.d` and systemd timers |
| 108.2 System logging | `logger`, `journalctl`, `/var/log/auth.log`, `/var/log/secure`, logrotate |
| 101.3 / systemd | units, `systemctl is-active`, failed units, `daemon-reload`, `enable --now` |
| 109.3 Basic network troubleshooting | listening ports with `ss -tlnp` |
| 110.1 Security administration | SUID audit, sudoers, open ports, brute-force detection |
| 110.2 Host security | `/etc/shadow` permissions, disabling root SSH login |

## License

[MIT](LICENSE)
