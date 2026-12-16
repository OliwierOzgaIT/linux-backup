#!/bin/bash
# Runs the main scenarios I tested by hand: a backup, restores after a mistake, a damaged backup,
# cleaning up old backups, and backup01 being down for a night.
export MSYS_NO_PATHCONV=1   # Git Bash on Windows would otherwise rewrite paths inside the commands

passed=0
failed=0

app() { docker compose exec -T app01 bash -c "$1"; }
store() { docker compose exec -T backup01 bash -c "$1"; }

check() {
    if [ "$2" = "$3" ]; then
        echo "OK    $1"
        passed=$((passed + 1))
    else
        echo "FAIL  $1 (expected '$3', got '$2')"
        failed=$((failed + 1))
    fi
}

orders() { app "mysql -N shop -e 'select count(*) from orders'"; }
good_copy() { store "cd /srv/backups/app01/$1 && sha256sum --quiet -c SHA256SUMS && echo good"; }

# start the servers if they are not running, and wait until the shop works
docker compose up -d --wait >/dev/null 2>&1 || { echo "The servers did not start"; exit 1; }

app "backup.sh" >/dev/null 2>&1
check "backup finishes without errors" "$?" "0"
latest=$(app "ls -d /backup/20*/ | tail -1")
name=$(basename "$latest")
check "the copy on backup01 has the right checksums" "$(good_copy "$name")" "good"

# someone deletes the December orders, and one more order comes in before anyone notices
before=$(orders)
app "mysql shop -e \"delete from orders where created >= '2026-12-01';
     insert into orders (customer_id, total, created) values (1, 77.77, '2026-12-05')\""
saved=$(app "restore.sh db $latest" | sed -n 's/^Saved the current shop to //p')
check "deleted orders are back after a restore" "$(orders)" "$before"
check "the newer order is in the copy saved before the restore" "$(app "zcat $saved | grep -c 77.77")" "1"

app "rm /var/www/shop/index.html; restore.sh files $latest >/dev/null
     cp /restore/$name/var/www/shop/index.html /var/www/shop/"
check "a deleted page is back after a restore" "$(app "curl -s http://localhost/ | grep -c '<h1>Garden Shop</h1>'")" "1"

# damage the backup on app01, then run the next backup
app "printf DAMAGED | dd of=${latest}shop.sql.gz bs=1 seek=100 conv=notrunc 2>/dev/null"
check "a damaged backup is refused" "$(app "restore.sh db $latest 2>/dev/null | grep -c 'This backup is damaged'")" "1"
app "sleep 1; backup.sh" >/dev/null 2>&1
check "the copy on backup01 is still good after the next backup" "$(good_copy "$name")" "good"
app "rsync -a --checksum backup01:/srv/backups/app01/$name /backup/"
check "the good copy can be brought back from backup01" "$(app "restore.sh db $latest | tail -1")" "Done"

# "touch -d" makes a folder look old, so I do not have to wait a week
result=$(app '
    old=$(date -d "10 days ago" +%F_023000)
    newer=$(date -d "5 days ago" +%F_023000)
    cd /backup && mkdir -p $old $newer photos
    touch -d "10 days ago" $old photos
    touch -d "5 days ago" $newer
    sleep 1; backup.sh >/dev/null 2>&1
    for dir in $old $newer photos; do [ -d $dir ] && echo -n "stays " || echo -n "deleted "; done
    rm -rf $newer photos; ssh backup01 "cd /srv/backups/app01 && rm -rf $old $newer"')
check "only backups older than 7 days are deleted" "$result" "deleted stays stays "

docker compose stop backup01 >/dev/null 2>&1
app "sleep 1; backup.sh" >/dev/null 2>&1
check "backup reports an error when backup01 is down" \
    "$(app "tail -1 /var/log/backup.log | grep -c 'ERROR: copy to backup01 failed'")" "1"
missed=$(basename "$(app "ls -d /backup/20*/ | tail -1")")
docker compose start backup01 >/dev/null 2>&1
app 'for i in $(seq 1 30); do ssh -o BatchMode=yes backup01 true 2>/dev/null && break; sleep 1; done'
app "backup.sh" >/dev/null 2>&1
check "the missed backup reaches backup01 on the next run" "$(good_copy "$missed")" "good"

echo
echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
