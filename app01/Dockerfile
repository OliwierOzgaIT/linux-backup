FROM rockylinux/rockylinux:9.9
RUN dnf install -y nginx mariadb-server rsync openssh-clients cronie tar gzip findutils util-linux procps-ng \
    && dnf clean all
# System time zone, the same as "timedatectl set-timezone" on a normal server.
# A TZ variable in docker-compose was not enough: cron jobs do not get it and ran in UTC.
RUN ln -sf /usr/share/zoneinfo/Europe/Warsaw /etc/localtime
# so the scripts can be started by name: backup.sh, restore.sh
ENV PATH=/opt/backup:$PATH
COPY nginx-shop.conf /etc/nginx/conf.d/shop.conf
COPY index.html /var/www/shop/index.html
COPY seed.sql /root/seed.sql
COPY backup.cron /etc/cron.d/backup
COPY start.sh /start.sh
RUN chmod +x /start.sh && chmod 644 /etc/cron.d/backup
CMD ["/start.sh"]
