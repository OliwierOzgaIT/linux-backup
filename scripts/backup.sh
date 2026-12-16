#!/bin/bash
# Backup of the shop server: web files, configs and the database.
# Keeps 7 days on the local backup disk and 30 days on backup01.
# Cron runs it every night, see /etc/cron.d/backup.

set -euo pipefail

BACKUP_DIR=${BACKUP_DIR:-/backup}
KEEP_LOCAL_DAYS=7
KEEP_REMOTE_DAYS=30
REMOTE=backup01
REMOTE_DIR=/srv/backups/app01
# paths relative to /, so tar does not complain about the leading slash
SOURCES=(etc/nginx var/www/shop etc/my.cnf.d etc/cron.d)
DATABASES=(shop)
MIN_FREE_MB=${MIN_FREE_MB:-50}
LOG=/var/log/backup.log
# Only folders with a name like 2026-12-06_023000 are copied and cleaned up. The backup disk
# can have other folders too (lost+found for example) and the cleanup used to delete them.
BACKUP_NAME='20??-??-??_??????'

log() {
    echo "$(date '+%F %T') $*" | tee -a "$LOG"
}

fail() {
    log "ERROR: $*"
    exit 1
}

# set -e stops the script when a command fails, but writes nothing to the log
trap 'log "ERROR: failed on line $LINENO"' ERR

# Only one backup at a time. If last night's run hangs, tonight's does not start a second one.
exec 9>/run/backup.lock
flock -n 9 || fail "another backup is still running"

free_mb=$(df -Pm "$BACKUP_DIR" | awk 'NR==2 {print $4}')
[ "$free_mb" -ge "$MIN_FREE_MB" ] || fail "only $free_mb MB free in $BACKUP_DIR, need at least $MIN_FREE_MB"

# with seconds, so a second run in the same minute does not write into the same folder
stamp=$(date +%F_%H%M%S)
target="$BACKUP_DIR/$stamp"
# 700, because the database dump has customer data and nginx could read it before
mkdir -m 700 "$target" || fail "cannot create $target"
log "Starting backup $stamp"

# If tar or mysqldump fails (for example the disk is full), also remove the half-made folder.
# Without this an empty files.tar.gz stayed behind.
trap 'log "ERROR: backup failed on line $LINENO, removing the unfinished $target"; rm -rf "$target"' ERR

tar -czf "$target/files.tar.gz" -C / "${SOURCES[@]}"

for db in "${DATABASES[@]}"; do
    # --single-transaction gives a consistent dump without locking the shop
    mysqldump --single-transaction "$db" | gzip > "$target/$db.sql.gz"
done

# list the files by name. With "*" the checksum file ended up checking itself.
(cd "$target" && sha256sum files.tar.gz *.sql.gz > SHA256SUMS)

# The backup itself is complete now, so a later error must not delete it
trap 'log "ERROR: failed on line $LINENO"' ERR

# Send all backups, not only tonight's. If backup01 was down one night, that backup gets copied
# on the next run. --ignore-existing, because a finished backup never changes: without it
# a file damaged here replaced the good copy on backup01.
rsync -a --ignore-existing -e "ssh -o BatchMode=yes" "$BACKUP_DIR"/$BACKUP_NAME "$REMOTE:$REMOTE_DIR/" \
    || fail "copy to $REMOTE failed, the local copy is in $target"

# Old backups: older than 7 days here, older than 30 days on backup01.
# If anything above failed, the script never gets here, so the last good backups stay.
find "$BACKUP_DIR" -mindepth 1 -maxdepth 1 -type d -name "$BACKUP_NAME" \
    -mtime +$KEEP_LOCAL_DAYS -exec rm -rf {} +
ssh -o BatchMode=yes "$REMOTE" "find $REMOTE_DIR -mindepth 1 -maxdepth 1 -type d -name '$BACKUP_NAME' \
    -mtime +$KEEP_REMOTE_DAYS -exec rm -rf {} +"

# Time of the last good backup, so monitoring can alert when it gets too old
date +%s > /var/lib/backup-last-success

log "Finished $stamp, size $(du -sh "$target" | cut -f1)"
