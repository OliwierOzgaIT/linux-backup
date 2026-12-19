#!/bin/bash
# There is no systemd in a container, so this starts the services by hand.

# SSH key used to copy backups to backup01. Made on the first start.
# The private key stays in /keys, which only app01 mounts. backup01 gets only the public part.
if [ ! -f /keys/backup_key ]; then
    ssh-keygen -q -t ed25519 -N "" -C "backup@app01" -f /keys/backup_key
fi
cp /keys/backup_key.pub /pubkey/backup_key.pub
mkdir -p /root/.ssh
chmod 700 /root/.ssh
# accept-new: remember backup01's host key on the first connection (nobody is there to type "yes"
# when cron runs the backup), but still refuse to connect if that key changes later
cat > /root/.ssh/config <<EOF
Host backup01
    User backup
    IdentityFile /keys/backup_key
    StrictHostKeyChecking accept-new
EOF

# MariaDB: create the system tables on the first start, then load the shop database.
# --skip-test-db: without it MariaDB also makes a "test" database and an anonymous account
# with no password, so any Linux user on app01 (nginx too) could log in to the database.
fresh=0
if [ ! -d /var/lib/mysql/mysql ]; then
    mariadb-install-db --user=mysql --skip-test-db >/dev/null
    fresh=1
fi
# --skip-networking: no port 3306. The backup, the restore and the healthcheck use the local socket.
mysqld_safe --user=mysql --skip-networking >/dev/null 2>&1 &
until mysqladmin ping --silent >/dev/null 2>&1; do sleep 1; done
if [ "$fresh" = 1 ]; then
    mysql < /root/seed.sql
    echo "Loaded the shop database"
fi

nginx
echo "app01 ready"

# cron in the foreground keeps the container running
exec crond -n
