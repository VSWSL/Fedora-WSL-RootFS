#!/usr/bin/env bash
# Tests a built rootfs as far as Linux allows: contents, user setup,
# dnf, the boot script, and a start with systemd turned on.
# Usage: test/smoke.sh rootfs.tar.gz
# Needs Docker and root in the container (--privileged). Windows, WSLg and the
# launcher app are not covered.
set -euo pipefail

archive=$1
image=wsl-rootfs-test
box=wsl-rootfs-test
failures=0

check() { # check "description" command...
    local description=$1 output
    shift
    if output=$("$@" 2>&1); then
        echo "ok    $description"
    else
        echo "FAIL  $description"
        sed 's/^/      /' <<< "$output" | tail -n 25
        failures=$((failures + 1))
    fi
}
in_box() { docker exec "$box" bash -c "$1"; }
cleanup() { docker rm -f "$box" > /dev/null 2>&1 || true; }
trap cleanup EXIT

listing=$(tar -tzf "$archive" | sed 's#^\./##')
in_archive() { grep -qxF -- "$1" <<< "$listing"; }
not_in_archive() { ! grep -E -- "$1" <<< "$listing"; }

# What the archive holds.
check "the root of the filesystem is at the top of the archive" in_archive etc/passwd
check "WSL settings are included" in_archive etc/wsl.conf
check "no leftover Docker marker" not_in_archive '^\.dockerenv$'
check "no build files" not_in_archive '^(Dockerfile|test/|README|LICENSE)'
check "no package cache" not_in_archive '^var/cache/libdnf5/.+/packages/.'

cleanup
docker import "$archive" "$image" > /dev/null

# The commands that the launcher runs on first start, see DistributionInfo.cpp.
create_user='
    set -e
    /usr/sbin/adduser -m tester
    /usr/sbin/usermod -aG adm,cdrom,wheel tester
    printf "%s\n%s\n" Tr0ub4dor-and-3 Tr0ub4dor-and-3 | /usr/bin/passwd tester
    test "$(/usr/bin/id -u tester)" = 1000'

boot_systemd() {
    cleanup
    docker run -d --name "$box" --privileged --cgroupns=private --tmpfs /run "$image" bash -c '
        mkdir -p /mnt/wslg/.X11-unix /mnt/wslg/runtime-dir/pulse
        touch /mnt/wslg/runtime-dir/wayland-0 /mnt/wslg/runtime-dir/wayland-0.lock
        exec /sbin/init' > /dev/null
    # Wait for the boot to settle. "degraded" is judged by the checks below.
    timeout 120 docker exec "$box" bash -c \
        'until systemctl is-system-running 2> /dev/null | grep -qE "running|degraded"; do sleep 1; done' || true
}
systemd_checks() {
    check "systemd finishes booting" in_box 'systemctl is-system-running | grep -E "running|degraded"'
    echo "      failed units: $(in_box 'systemctl list-units --failed --plain --no-legend' | awk '{print $1}' | xargs)"
    for unit in systemd-networkd NetworkManager systemd-resolved; do
        check "$unit stays off" in_box "! systemctl is-active $unit.service"
    done
    check "/tmp is not replaced at boot" in_box '! mountpoint -q /tmp'
    check "WSLg's X11 socket is linked into /tmp" \
        in_box 'test "$(readlink /tmp/.X11-unix)" = /mnt/wslg/.X11-unix'
}
session_checks() {
    check "a login session starts for the new user" in_box '
        loginctl enable-linger tester
        for _ in $(seq 30); do test -L /run/user/1000/wayland-0 && break; sleep 1; done
        systemctl is-active user@1000.service'
    check "WSLg's Wayland and sound sockets are linked for the user" in_box '
        test "$(readlink /run/user/1000/wayland-0)" = /mnt/wslg/runtime-dir/wayland-0 &&
        test "$(readlink /run/user/1000/pulse)" = /mnt/wslg/runtime-dir/pulse'
}
finish() {
    echo
    if ((failures)); then
        echo "$failures check(s) failed"
        exit 1
    fi
    echo "All checks passed"
}

# As shipped: no systemd, and the boot script from /etc/wsl.conf.
docker run -d --name "$box" --privileged "$image" sleep infinity > /dev/null
check "no machine ID is shipped" in_box 'test -e /etc/machine-id && ! test -s /etc/machine-id'
check "wsl.conf points at the boot script" in_box 'test -x "$(sed -n "s/^command = //p" /etc/wsl.conf)"'
check "the boot script runs" in_box /usr/libexec/wsl/boot
check "the installation got its own machine ID" in_box 'grep -qE "^[0-9a-f]{32}$" /etc/machine-id'

check "the launcher can create the user" in_box "$create_user"
check "a weak password is checked against the dictionary" in_box '
    useradd weak
    output=$(printf "password1\npassword1\n" | passwd weak 2>&1); userdel -r weak
    echo "$output"; grep -i "dictionary" <<< "$output" && ! grep -iE "error loading|No such file" <<< "$output"'
check "the user can use sudo" in_box \
    'echo Tr0ub4dor-and-3 | su tester -c "sudo -S -k id -u" 2> /dev/null | grep -x 0'

check "dnf can update" in_box 'dnf -y update'
check "dnf can install a signed package" in_box 'dnf -y install tree && tree --version'

# A made up format, so that the test does not depend on QEMU or on the CPU.
check "the boot script registers installed binary formats" in_box '
    printf "# comment\n\n:wsltest:M::WSLTEST::/usr/bin/cat:\n" > /usr/lib/binfmt.d/wsltest.conf
    /usr/libexec/wsl/boot && grep "interpreter /usr/bin/cat" /proc/sys/fs/binfmt_misc/wsltest'
check "running the boot script again changes nothing" in_box '
    before=$(cat /etc/machine-id); /usr/libexec/wsl/boot && test "$before" = "$(cat /etc/machine-id)"'
in_box 'echo -1 > /proc/sys/fs/binfmt_misc/wsltest' || true

# With systemd=true in /etc/wsl.conf.
boot_systemd
systemd_checks
check "the launcher can create the user under systemd" in_box "$create_user"
session_checks
finish
