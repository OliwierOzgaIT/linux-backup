FROM rockylinux/rockylinux:9.9
RUN dnf install -y openssh-server rsync findutils && dnf clean all \
    && useradd -m backup \
    && ssh-keygen -A \
    && mkdir -p /srv/backups && chown backup:backup /srv/backups
RUN ln -sf /usr/share/zoneinfo/Europe/Warsaw /etc/localtime
COPY start.sh /start.sh
RUN chmod +x /start.sh
CMD ["/start.sh"]
