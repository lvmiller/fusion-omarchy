#!/usr/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Use a private PID namespace, as Docker does. No host Wine session is visible.
if [[ ${1:-} != inside ]]; then
    exec bwrap --unshare-pid --unshare-net --die-with-parent --ro-bind /usr /usr \
        --symlink usr/lib /lib --symlink usr/lib /lib64 --symlink usr/bin /bin \
        --dev /dev --proc /proc --tmpfs /tmp --ro-bind "$PWD" /project --chdir /project \
        --setenv WINEPREFIX /tmp/prefix -- /project/tests/test-auto-stop.sh inside
fi
# shellcheck source=container/bin/fusion-lib.sh
source container/bin/fusion-lib.sh
mkfifo /tmp/waiting
exec 6<>/tmp/waiting
# Synchronize on the actual process chosen, not a guessed startup delay.
pidwait() {
    printf '%s\n' "$2" >&6
    command pidwait "$@"
}
await_app() {
    local pid
    read -r -t 6 -u 6 pid && [[ $pid == "$1" && ! -f /tmp/stopped ]]
}
wineserver() {
    [[ $1 == -k && $# == 1 ]] || exit 1
    touch /tmp/stopped
}
(exec -a 'FusionLauncher.exe' sleep 20) &
launcher=$!
(exec -a 'C:\\Tools\\NotFusion360.exe' sleep 20) &
stop_on_exit &
watcher=$!
(exec -a 'C:\Program Files\Autodesk\Fusion360.exe' sleep 20) &
first=$!
await_app "$first"
kill "$first"
# A replacement during the shutdown grace period must be allowed to finish.
(exec -a /app/fusion360.exe sleep 20) &
second=$!
await_app "$second"
kill "$second"
wait "$watcher"
[[ -e /tmp/stopped && -d /proc/$launcher ]]
echo 'auto-stop: ok'
