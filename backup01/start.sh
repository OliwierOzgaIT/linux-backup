#!/bin/bash
# Wait for app01 to make its key, then let it log in as "backup"
until [ -s /keys/backup_key.pub ]; do sleep 1; done

mkdir -p /home/backup/.ssh
cp /keys/backup_key.pub /home/backup/.ssh/authorized_keys
chown -R backup:backup /home/backup/.ssh /srv/backups
chmod 700 /home/backup/.ssh
chmod 600 /home/backup/.ssh/authorized_keys

exec /usr/sbin/sshd -D -e
