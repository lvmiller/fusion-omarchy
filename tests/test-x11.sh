#!/usr/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v Xvfb >/dev/null; then
    echo 'test-x11 requires Xvfb on PATH' >&2
    exit 1
fi
export HOME
HOME=$(mktemp -d)
server=''
cleanup() {
    if [[ $server ]]; then kill "$server" 2>/dev/null || :; wait "$server" || :; fi
    rm -rf -- "$HOME"
}
trap cleanup EXIT
umask 077
unset XAUTHLOCALHOSTNAME
# Synthetic cookie only. Xvfb reads the server ACL before advertising the
# allocated display. The client gets a record for the allocated number.
key=$(openssl rand -hex 16)
touch "$HOME/server" "$HOME/client"
printf 'add :0 . %s\n' "$key" | xauth -q -f "$HOME/server"
mkfifo "$HOME/display"
exec 4<>"$HOME/display"
# -displayfd can unlink an active XWayland socket when its abstract name is free.
# Isolate both socket namespaces; only the test's own socket goes to the probes.
# This fixture tests authentication, not GLX. Never initialize vendor EGL here.
mkdir "$HOME/sockets"
bwrap --unshare-net --unshare-pid --die-with-parent --clearenv --setenv PATH /usr/bin \
    --ro-bind /usr /usr --symlink usr/bin /bin --symlink usr/lib /lib --symlink usr/lib /lib64 \
    --dev /dev --proc /proc --tmpfs /tmp --chdir /tmp \
    --bind "$HOME/sockets" /tmp/.X11-unix --ro-bind "$HOME/server" /auth \
    --ro-bind "$(type -P Xvfb)" /Xvfb -- /Xvfb -displayfd 1 -auth /auth \
    -nolisten tcp -extension GLX -screen 0 800x600x24 >&4 &
server=$!
read -r -t 8 -u 4 number
export DISPLAY=:$number.0 XAUTHORITY=$HOME/client
printf 'add :%s . %s\n' "$number" "$key" | xauth -q -f "$XAUTHORITY"
unset key
python3 -IB -c 'import runpy; runpy.run_path("tools/setup.py")["reserve"]()'
# shellcheck source=host/fusion
source host/fusion __prepare
trap - ERR
prepare_auth
socket=$(display_socket)
probe() {
    bwrap --unshare-uts --hostname fusion --unshare-net --clearenv --ro-bind /usr /usr \
        --symlink usr/lib /lib --symlink usr/lib /lib64 --dev /dev --proc /proc \
        --ro-bind "$HOME/sockets/${socket##*/}" "$socket" \
        --ro-bind "$1" /auth --setenv XAUTHORITY /auth \
        --setenv DISPLAY "$DISPLAY" -- /usr/bin/xdpyinfo >/dev/null
}
if probe "$HOME/client" 2>/dev/null; then echo 'wrong-host cookie unexpectedly worked' >&2; exit 1; fi
probe "$auth_file"
cleanup_auth
[[ ! -e $auth_file ]]
echo 'authenticated X11: ok'
