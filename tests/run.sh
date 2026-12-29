#!/usr/bin/bash
# Test only in disposable namespaces. No fallback to a live session.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
(( EUID != 0 )) || { echo 'Run the offline checks as an ordinary user.' >&2; exit 1; }
for cmd in bwrap python3 Xvfb xauth xdpyinfo openssl pidwait gio update-desktop-database; do
    type -P "$cmd" >/dev/null || { echo "Missing test prerequisite: $cmd" >&2; exit 1; }
done
root=$(pwd -P)
opts=(--unshare-all --die-with-parent --new-session --clearenv
      --ro-bind /usr /usr --tmpfs /usr/local --remount-ro /usr/local
      --symlink usr/bin /bin --symlink usr/lib /lib --symlink usr/lib /lib64
      --dev /dev --proc /proc --tmpfs /tmp --dir /run --dir /home/trial
      --ro-bind-data 3 /etc/passwd --ro-bind-data 4 /etc/group
      --ro-bind "$(type -P Xvfb)" /opt/test/Xvfb
      --setenv PATH /opt/test:/usr/bin --setenv HOME /home/trial --setenv TMPDIR /tmp
      --setenv LC_ALL C --tmpfs /case --chdir /case)
for tool in sudo pkexec docker; do
    if [[ -e /usr/bin/$tool ]]; then opts+=(--ro-bind /usr/bin/false "/usr/bin/$tool"); fi
done
for item in host container tests extras tools docs PKGBUILD payload.sha256 install.sh AGENTS.md LICENSE README.md NOTICE.md; do
    [[ ! -L $item ]] || { echo "Refusing linked input: $item" >&2; exit 1; }
    opts+=(--ro-bind "$root/$item" "/case/$item")
done
# The inner shell must expand only its own isolated environment.
# shellcheck disable=SC2016
exec bwrap "${opts[@]}" --remount-ro /case /usr/bin/bash -c '
    set -euo pipefail
    [[ $HOME == /home/trial && ! -e /run/user && ! -e /var/run/docker.sock && ! -e /run/docker.sock ]]
    [[ ! -e /tmp/.X11-unix && ! -e /dev/dri && ! -e /case/.git && ! -w /case/host/fusion ]]
    [[ $(id -un) == trial && -z ${DISPLAY:-} && -z ${WAYLAND_DISPLAY:-} ]]
    sha256sum --strict --quiet -c payload.sha256
    for t in tests/test-*.sh; do
        [[ $t != tests/test-package-build.sh ]] || continue
        if ! timeout 75 bash "$t" > /tmp/result 2>&1; then
            printf "FAIL %s\n" "$t" >&2
            tail -n 12 /tmp/result >&2
            exit 1
        fi
        printf "PASS %s\n" "$t"
    done
    python3 -IB -m unittest discover -s tests -p "test_*.py" -v
    python3 -IB -m unittest discover -s extras -p "test_*.py" -v
' 3<<<"trial:x:$UID:$(id -g):Test:/home/trial:/usr/bin/bash" 4<<<"trial:x:$(id -g):"
