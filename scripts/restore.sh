#!/bin/bash
# Restore from one backup folder.
#   restore.sh db    /backup/2026-12-06_023000   puts the databases back as they were in the backup
#   restore.sh files /backup/2026-12-06_023000   unpacks the files to /restore/2026-12-06_023000,
#                                              then copy back only what you need
set -euo pipefail

what=${1:-}
dir=${2:-}
if [[ ! "$what" =~ ^(db|files)$ ]] || [ ! -d "$dir" ]; then
    echo "usage: $0 db|files BACKUP_FOLDER"
    exit 1
fi

cd "$dir"
echo "Checking checksums in $dir"
if ! sha256sum --quiet -c SHA256SUMS; then
    echo "This backup is damaged or was never finished. Use an older one or the copy on backup01."
    exit 1
fi

# only root can open it, there is customer data inside
mkdir -p -m 700 /restore

if [ "$what" = db ]; then
    for dump in *.sql.gz; do
        db=${dump%.sql.gz}
        # A restore also throws away everything added after the backup, for example today's orders.
        # So save the database as it is now first. If that fails, stop before changing anything.
        if mysql -e "USE \`$db\`" 2>/dev/null; then
            saved="/restore/$db-before-restore-$(date +%F_%H%M%S).sql.gz"
            mysqldump --single-transaction "$db" | gzip > "$saved"
            echo "Saved the current $db to $saved"
        fi
        echo "Restoring database $db"
        # drop it, because tables made after the backup would stay otherwise
        mysql -e "DROP DATABASE IF EXISTS \`$db\`; CREATE DATABASE \`$db\`"
        gunzip -c "$dump" | mysql "$db"
    done
else
    out=/restore/$(basename "$dir")
    mkdir -p "$out"
    tar -xzf files.tar.gz -C "$out"
    echo "Files unpacked to $out"
fi
echo "Done"
