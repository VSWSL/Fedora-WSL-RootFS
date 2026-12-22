#!/usr/bin/env bash
ip -br a; ip r; cat /etc/resolv.conf; grep -v '^#' /etc/pacman.d/mirrorlist 2>/dev/null | head
( timeout 100 dnf -y --setopt=logdir=/tmp/l update; timeout 60 dnf -y --setopt=logdir=/tmp/l install xdpyinfo pulseaudio-utils qemu-user-static-aarch64 ) 2>&1 | while IFS= read -r l; do printf '%(%T)T %s\n' -1 "$l"; done | tail -n 400
ss -tnpi
find /tmp/l /var/log -name "dnf5.log*" -exec tail -n 200 {} +
