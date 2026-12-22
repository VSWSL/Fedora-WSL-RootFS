#!/usr/bin/env bash
# The part of test/windows.ps1 that runs inside WSL. "session" runs as the new
# user, everything else as root.
# Usage: test/in-wsl.sh first|restarted|formats|enable-systemd|systemd|session
set -uo pipefail
failures=0

check() { # check "description" "bash code"
    local output
    if output=$(bash -c "$2" 2>&1); then
        echo "ok    $1"
    else
        echo "FAIL  $1"
        tail -n 25 <<< "$output" | sed 's/^/      /'
        failures=$((failures + 1))
    fi
}
wait_for() { printf 'for _ in $(seq 60); do %s && exit 0; sleep 1; done; %s' "$1" "$1"; }

network_checks() {
    check "WSL sets up name resolution" 'getent hosts github.com'
    check "Windows programs can be started" 'cmd.exe /c ver | grep Windows'
}
display_checks() {
    check "graphical apps can open the X11 display" 'DISPLAY=:0 xdpyinfo | grep "name of display"'
    check "graphical apps can reach the sound server" 'PULSE_SERVER=unix:/mnt/wslg/PulseServer pactl info | grep "Server Name"'
}
systemd_checks() {
    check "systemd finishes booting" '
        for _ in $(seq 60); do systemctl is-system-running | grep -q starting || break; sleep 1; done
        systemctl is-system-running | grep -x running || { systemctl list-units --failed --plain --no-legend; exit 1; }'
}

case $1 in
first)
    check "the boot script gave the installation its own machine ID" "$(wait_for 'grep -qE "^[0-9a-f]{32}$" /etc/machine-id')"
    network_checks
    check "the launcher can create the user" 'adduser -m tester && usermod -aG adm,cdrom,wheel tester &&
        printf "Tr0ub4dor-and-3\nTr0ub4dor-and-3\n" | passwd tester'
    ;;
restarted)
    network_checks
    # Loading the package lists sometimes stalls on a slow mirror.
    check "dnf can load the package lists" \
        'for _ in 1 2 3; do timeout 90 dnf -y makecache && exit 0; done; exit 1'
    check "dnf can update and install" 'dnf -y update && dnf -y install xdpyinfo pulseaudio-utils qemu-user-static-aarch64'
    display_checks
    ;;
formats)
    check "the boot script registered the formats of an installed package" "$(wait_for 'ls /proc/sys/fs/binfmt_misc/qemu-aarch64*')"
    network_checks
    ;;
enable-systemd)
    check "systemd can be turned on in wsl.conf" 'printf "[boot]\nsystemd=true\n" > /etc/wsl.conf'
    ;;
systemd)
    systemd_checks
    check "the formats are still registered" 'ls /proc/sys/fs/binfmt_misc/qemu-aarch64*'
    network_checks
    display_checks
    ;;
session)
    # Opening a shell as the user is what starts the systemd user session.
    check "the user session starts without failed units" '
        for _ in $(seq 30); do systemctl --user is-system-running | grep -q starting || break; sleep 1; done
        systemctl --user is-system-running | grep -x running || {
            systemctl --user list-units --failed --plain --no-legend
            journalctl --user -b -p warning --no-pager; exit 1; }'
    check "the user can use sudo" 'echo Tr0ub4dor-and-3 | sudo -S -k id -u | grep -x 0'
    check "the sound server is linked into the user session" 'pactl info | grep "Server Name"'
    check "the Wayland display is linked into the user session" 'test -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY"'
    ;;
esac
((failures == 0))
