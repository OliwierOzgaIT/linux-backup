# Linux Backup

A Bash backup script for a small web shop server on Rocky Linux 9 (a free rebuild of Red Hat Enterprise Linux). Every night it saves the website, the configs and the MariaDB database with checksums, and copies them to a second server. There is also a restore script. I tested both by breaking things on purpose: deleted orders, a deleted web page, a damaged backup, a full disk, the backup server being down and losing the whole shop server.

## The setup

| Server | What runs there |
|---|---|
| `app01` | nginx with the shop page, MariaDB with the `shop` database, cron with the backup job |
| `backup01` | SSH and rsync, keeps copies of the backups in `/srv/backups/app01` |

Both are Rocky Linux 9.9 containers. `app01` logs in to `backup01` as the user `backup` with an SSH key. The private key stays on `app01`, `backup01` only gets the public part.

## What the backup script does

[scripts/backup.sh](scripts/backup.sh), run by cron every night at 02:30:

1. Makes sure only one backup runs at a time (`flock`) and that the backup disk has at least 50 MB free.
2. Creates a folder named by date and time, for example `/backup/2026-12-06_023000`, that only root can open.
3. Packs `/etc/nginx`, `/var/www/shop`, `/etc/my.cnf.d` and `/etc/cron.d` into `files.tar.gz`.
4. Dumps the database with `mysqldump --single-transaction`, so the shop does not have to stop.
5. Writes `SHA256SUMS`, so a damaged file is noticed before anyone restores from it.
6. Copies the backups to `backup01` with rsync over SSH. Files that are already there are never overwritten.
7. Removes backups older than 7 days on `app01` and older than 30 days on `backup01`. It gets here only after the new backup was made and copied, so when backups start failing, the last good ones stay.
8. Writes the time of the last good backup to `/var/lib/backup-last-success`, which a monitoring system can watch.

If something goes wrong, the script writes `ERROR` to `/var/log/backup.log` with the reason or the line that failed, and ends with a non-zero exit code.

## Restoring

[scripts/restore.sh](scripts/restore.sh) checks the checksums first and refuses to restore from a damaged backup. Open a shell on the server with `docker compose exec app01 bash`, then:

```bash
ls /backup                                   # choose a backup
restore.sh db    /backup/2026-12-06_023000   # puts the database back as it was
restore.sh files /backup/2026-12-06_023000   # unpacks the files to /restore/2026-12-06_023000
```

Restoring the database replaces all of it, so orders that came in after the backup are gone from it too. That is why the script first saves the current database to `/restore/shop-before-restore-<time>.sql.gz`. The newer orders can be taken from there.

Files are not unpacked over the live system on purpose. Usually you need one config or one page back, not the whole server as it was last night, so you copy back only what you need.

If a backup on `app01` is damaged, or the whole disk is gone, the copies are on `backup01`:

```bash
ssh backup01 ls /srv/backups/app01
rsync -a --checksum backup01:/srv/backups/app01/2026-12-06_023000 /backup/
```

## Run it

You need Docker with Compose. I tested it on Windows (Docker Desktop) and on Linux.

```bash
git clone https://github.com/OliwierOzgaIT/linux-backup.git
cd linux-backup
docker compose up -d --build --wait    # --wait: until the shop database is loaded
docker compose exec app01 backup.sh
```

```
2026-12-16 21:17:26 Starting backup 2026-12-16_211726
Warning: Permanently added 'backup01' (ED25519) to the list of known hosts.
2026-12-16 21:17:26 Finished 2026-12-16_211726, size 24K
```

`test.sh` goes through the main scenarios:

```bash
bash test.sh
```

```
OK    backup finishes without errors
OK    the copy on backup01 has the right checksums
OK    deleted orders are back after a restore
OK    the newer order is in the copy saved before the restore
OK    a deleted page is back after a restore
OK    a damaged backup is refused
OK    the copy on backup01 is still good after the next backup
OK    the good copy can be brought back from backup01
OK    only backups older than 7 days are deleted
OK    backup reports an error when backup01 is down
OK    the missed backup reaches backup01 on the next run

11 passed, 0 failed
```

## What I tested by hand

- **Deleted orders.** `delete from orders where created >= '2026-12-01'` took the table from 20 rows to 17. After `restore.sh db` there were 20 again. I also dropped the whole database, and the restore created it again.
- **Deleted page.** After `rm /var/www/shop/index.html` the shop answered 403. `restore.sh files` unpacked the backup to `/restore/...`, I copied the one file back, and the page worked.
- **Damaged backup.** I changed one byte in `shop.sql.gz`. The restore stopped with `shop.sql.gz: FAILED` and did not touch the database.
- **The whole server lost.** I deleted `app01` together with its database and backup disk and started a new one, which only had the first 20 orders. Then I copied the last backup from `backup01` and restored the database and the page from it. An order and a change on the page that I had made just before that backup were back.
- **Backup server down.** With `backup01` stopped, the script ended with `ERROR: copy to backup01 failed, the local copy is in /backup/...`. On the next run with `backup01` back, the missed backup was copied too.
- **Orders during a backup.** I slowed down a dump of a bigger table on purpose and added an order in the meantime. With `--single-transaction` it took 17 ms. With the normal table locks (`--lock-tables`) the order had to wait 3 seconds, until the dump was done.
- **Two backups at once.** The second one stops with `ERROR: another backup is still running`.
- **Full disk.** There is a 20 MB disk at `/mnt/small-disk` only for this test. With less free space than the limit, the script stops before starting: `ERROR: only 20 MB free in /mnt/small-disk, need at least 50`. I also filled it to 100% and turned the limit off to see what happens when tar runs out of space (see the problems below).
- **Old backups.** I made folders that looked 10 and 5 days old on `app01`, and 40 and 20 days old on `backup01` (`touch -d "10 days ago"`). After the next run the 10 and 40 day old ones were gone and the others stayed.
- **Cron.** A temporary entry that ran every minute, to check that the script also works from cron and not only from my shell.

## Security choices

This is a home lab, not a certified or audited system. I used CIS Controls v8.1, NIST CSF 2.0 and ISO/IEC 27001:2022 (Annex A) as a checklist, starting with basic cyber hygiene (CIS IG1). In NIST terms this lab is about Protect and Recover.

| What I did | Why this way | Based on |
|---|---|---|
| Only root can open the backup folders on `app01`. On `backup01` they belong to the `backup` user, also with rights 700 | If someone breaks into the website as the user `nginx`, they still cannot read the customers from the database dump | CIS 11.3, NIST PR.DS-11, ISO A.8.13 |
| Backups go to `backup01` only over SSH, and SSH checks the host key of `backup01` (`accept-new`, not `StrictHostKeyChecking no`) | The data is encrypted on the way. With the check turned off, any machine that answered as `backup01` would get the customer data without a warning. Now a changed host key stops the copy | CIS 3.10, NIST PR.DS-02, ISO A.8.24 |
| The private SSH key is only on `app01`. `backup01` gets only the public key | Before, both servers mounted the same key folder, so `backup01` also had a copy of a private key it never uses. Every extra copy is one more place it can leak from | CIS 3.3, NIST PR.AA-05, ISO A.8.3 |
| MariaDB has no network port, no anonymous account and no `test` database. Its root can only log in through the local socket, as the Linux root user | Nothing in the lab needs port 3306. By default MariaDB also creates an anonymous account with no password, so any user on `app01`, `nginx` too, could log in to the database. Now `nginx` gets "Access denied" | CIS 4.7, CIS 4.8, ISO A.8.9 |
| Both images start from `rockylinux/rockylinux:9.9`, not just `9`, and all packages come from the Rocky repos | With only `9`, a rebuild could start from a newer release than the one I tested. Rocky Linux 9 gets security fixes until May 2032. MariaDB 10.5 and nginx 1.20 look old, but they are the default versions of RHEL 9 and get fixes for its whole life | CIS 2.2, NIST PR.PS-02, ISO A.8.8 |
| `sshd` on `backup01` runs with `-e`, so its messages, failed logins too, go to `docker compose logs backup01` | A container has no syslog, so without `-e` a wrong key or a guessed user name would leave no trace. Backup errors go to `/var/log/backup.log` on `app01` | CIS 8.2, NIST PR.PS-04, ISO A.8.15 |

**Not covered here:** a copy outside the building, encrypted backups, backups that `app01` cannot delete (its key can also remove old copies on `backup01`), and a host key that is known before the first connection (`accept-new` trusts `backup01` the first time it answers).

## Problems I ran into

- **On Linux nothing worked.** I wrote this on Windows, where Docker Desktop lets a container run any mounted file. Git had saved my scripts without the executable permission, so on a Linux host every backup ended with "Permission denied", from cron too. On Windows all tests passed, on Linux all of them failed. I fixed it with `git add --chmod=+x` and now I run the tests on both.
- **A damaged backup replaced the good copy.** I damaged a file in `/backup` and let the next backup run. rsync saw a changed file and sent it over the good copy on `backup01`, so both were broken. A finished backup never changes, so now rsync has `--ignore-existing` and does not touch files that are already there.
- **The cleanup deleted more than backups.** `find` removed every folder older than 7 days from the backup disk, not only backups. On a real disk that would include `lost+found`. Now it only looks at folders with a name like `2026-12-06_023000`.
- **The web server could read the backups.** As the user `nginx` I could open the database dump and see the customers. If someone broke into the website, they would get all of them. Now only root can open the backup folders.
- **A full disk left no error in the log.** With the disk at 100%, tar stopped with "No space left on device" and the script ended with exit code 2, but the log only said "Starting backup", and an empty `files.tar.gz` stayed in the backup folder. `set -e` stops the script, but nothing writes the reason. Now a `trap ... ERR` writes the error with the line number and removes the unfinished folder.
- **A missed backup never reached the backup server.** At first rsync copied only tonight's folder. The backup made while `backup01` was down stayed only on `app01`, and the next runs did not send it. Now rsync gets all backup folders, without `--delete`, so `backup01` still keeps its older copies.
- **A good backup was marked as damaged.** I ran the backup twice in the same minute, so the second run wrote into the same folder. The checksums were made with `sha256sum *`, and `*` now also matched the old `SHA256SUMS`, which the shell had already emptied for writing. The file ended up with the checksum of an empty file for itself, and the restore said the backup was damaged. Now the files are listed by name, the folder name has seconds, and the script refuses to write into a folder that already exists.
- **"Host key verification failed".** The first copy to `backup01` failed. SSH did not know the host key of `backup01` yet and wanted someone to type "yes", but the script runs without a person (`BatchMode=yes`). I added `StrictHostKeyChecking accept-new` for this host: a new key is saved on the first connection, but if the key ever changes, SSH still refuses to connect.
- **The shop page came back as the default "Test Page".** `curl http://localhost/` went over IPv6 (`::1`), and my nginx site only listened on IPv4, so the default server answered. `curl -4` showed my page and `curl -6` the test page. I added `listen [::]:80`.
- **Cron ran the backup in UTC.** The container had `TZ=Europe/Warsaw` set in docker-compose and `date` showed CET, but the cron log said 08:54 when it was 09:54. Cron starts its jobs with a clean environment, so they did not get the variable. Folder names from cron were an hour behind the ones from manual runs and sorted in the wrong order. Now the time zone is set for the whole system (`/etc/localtime`), like `timedatectl set-timezone` does on a normal server.

## What I learned

- Writing a Bash script that is safe to run unattended: `set -euo pipefail`, a lock with `flock`, clear log lines, exit codes, and a `trap` for errors
- `mysqldump --single-transaction` for a consistent dump of InnoDB tables without locking them
- Checksums with `sha256sum` and why to check them before a restore, not after
- A second copy only helps if a mistake on the first server cannot overwrite it
- rsync over SSH with a key, `BatchMode`, and what `StrictHostKeyChecking accept-new` changes
- Retention with `find -mtime`, and testing it with `touch -d` instead of waiting a week
- Cron does not get the same environment as my shell (here the time zone)
- "Works on my machine" is not enough when the machine is Windows and the script is for Linux
- A backup only counts if the restore works, so I tested restores more than backups
