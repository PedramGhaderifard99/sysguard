# shellcheck shell=bash
# backup.sh - compressed tar backups with checksum and retention (rotation)

backup_create() {
    local dest="$BACKUP_DEST" stamp archive
    local -a sources excludes=()
    read -r -a sources <<<"$BACKUP_SOURCES"

    mkdir -p -- "$dest" || die "cannot create $dest"
    chmod 700 -- "$dest"

    stamp=$(date +%Y%m%d-%H%M%S)
    archive="$dest/$(hostname -s)-$stamp.tar.gz"

    local pat
    for pat in $BACKUP_EXCLUDES; do excludes+=("--exclude=$pat"); done

    header "Backup"
    info "Sources : ${sources[*]}"
    info "Archive : $archive"

    # -C / with relative paths keeps the archive clean (no leading '/')
    local -a rel=()
    local s
    for s in "${sources[@]}"; do
        [[ -e "$s" ]] || { warn "Source $s does not exist, skipping"; continue; }
        rel+=("${s#/}")
    done
    (( ${#rel[@]} )) || { crit "Nothing to back up"; return 1; }

    if tar -czpf "$archive" "${excludes[@]}" -C / "${rel[@]}" 2>"$dest/.tar-errors"; then
        ok "Archive created ($(du -h "$archive" | cut -f1))"
    else
        # tar exits 1 when files changed while reading; that is usually fine
        if [[ -s "$archive" ]] && tar -tzf "$archive" >/dev/null 2>&1; then
            warn "tar reported problems: $(head -n 3 "$dest/.tar-errors" | tr '\n' ' ')"
        else
            crit "Backup failed: $(head -n 3 "$dest/.tar-errors" | tr '\n' ' ')"
            rm -f -- "$archive" "$dest/.tar-errors"
            return 1
        fi
    fi
    rm -f -- "$dest/.tar-errors"

    (cd "$dest" && sha256sum "$(basename "$archive")" > "$(basename "$archive").sha256")
    ok "Checksum written ($(basename "$archive").sha256)"
    log_syslog info "backup created: $archive"

    backup_rotate
}

# Delete archives older than BACKUP_KEEP_DAYS
backup_rotate() {
    local removed
    removed=$(find "$BACKUP_DEST" -maxdepth 1 -type f \( -name '*.tar.gz' -o -name '*.tar.gz.sha256' \) \
        -mtime +"$BACKUP_KEEP_DAYS" -print -delete 2>/dev/null | wc -l)
    info "Rotation: removed $removed file(s) older than $BACKUP_KEEP_DAYS days"
}

backup_list() {
    header "Backups in $BACKUP_DEST"
    if ! compgen -G "$BACKUP_DEST/*.tar.gz" >/dev/null; then
        info "No backups yet"
        return
    fi
    local f
    for f in "$BACKUP_DEST"/*.tar.gz; do
        printf '         %s  %6s  %s\n' "$(date -r "$f" '+%F %R')" "$(du -h "$f" | cut -f1)" "$(basename "$f")"
    done
}

backup_verify() {
    header "Verify backups"
    local sum bad=0
    compgen -G "$BACKUP_DEST/*.sha256" >/dev/null || { info "Nothing to verify"; return; }
    for sum in "$BACKUP_DEST"/*.sha256; do
        if (cd "$BACKUP_DEST" && sha256sum --quiet -c "$(basename "$sum")" &>/dev/null); then
            ok "$(basename "${sum%.sha256}")"
        else
            crit "Checksum mismatch: $(basename "${sum%.sha256}")"; bad=1
        fi
    done
    return "$bad"
}

backup_restore() {
    local archive="$1" target="${2:-}"
    [[ -f "$archive" ]] || die "archive not found: $archive"
    [[ -n "$target" ]] || die "usage: sysguard backup restore ARCHIVE TARGET_DIR"
    mkdir -p -- "$target"
    tar -xzpf "$archive" -C "$target" && ok "Restored $archive into $target"
}

cmd_backup() {
    local sub="${1:-create}"; shift || true
    case "$sub" in
        create)  require_root; backup_create ;;
        list)    backup_list ;;
        verify)  backup_verify ;;
        rotate)  require_root; backup_rotate ;;
        restore) require_root; backup_restore "$@" ;;
        *) die "unknown backup action '$sub' (create|list|verify|rotate|restore)" ;;
    esac
}
