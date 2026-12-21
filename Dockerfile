FROM fedora:45

COPY etc /etc
COPY usr /usr

RUN dnf update -y

RUN dnf install ncurses util-linux util-linux-user passwd nano vim git wget @core sqlite pinentry cracklib-dicts -y

# systemd is off by default. These are the units that get in the way of WSL,
# which manages the network, name resolution and /tmp itself and runs every
# distribution on one kernel with one audit log. With them out of the way,
# turning systemd on in /etc/wsl.conf works.
RUN systemctl mask \
        audit-rules.service \
        auditd.service \
        NetworkManager.service \
        NetworkManager-wait-online.service \
        systemd-firstboot.service \
        systemd-networkd.service \
        systemd-networkd.socket \
        systemd-networkd-wait-online.service \
        systemd-resolved.service \
        tmp.mount \
    && systemctl disable firewalld.service sshd.service

# Leave out what every installation has to create for itself, and the cache.
# This has to stay the last step.
RUN dnf clean all \
    && rm -rf /var/log/dnf* /var/lib/dbus/machine-id \
    && : > /etc/machine-id
