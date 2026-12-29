#!/usr/bin/bash
# No Docker daemon: replace only its process boundary in a private helper copy.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp"/{data,exchange}
export SUDO_UID=$UID SUDO_GID SUDO_USER
SUDO_GID=$(id -g); SUDO_USER=$(id -un)
ctl=(host/fusion-dockerctl --dry-run --data-dir "$tmp")
mapfile -t build < <("${ctl[@]}" build)
[[ ${build[0]} == docker && ${build[1]} == build && ${build[-1]} == /usr/share/fusion-omarchy/build ]]
[[ " ${build[*]} " == *' -t fusion-omarchy:0.1.0-1 '* ]]
[[ $("${ctl[@]}" check-stopped) == *"name=^/fusion-omarchy-$UID"* ]]
[[ $("${ctl[@]}" stop) != *'wineserver'* ]]
rc=0; "${ctl[@]}" status --gpu mesa >/dev/null 2>&1 || rc=$?
[[ $rc == 2 ]]
# Simulate the privileged caller identity without granting privileges.
rc=0; PKEXEC_UID=0 "${ctl[@]}" build >/dev/null 2>&1 || rc=$?
[[ $rc != 0 ]]
args=$(env -u SUDO_USER -u SUDO_UID -u SUDO_GID PKEXEC_UID="$UID" "${ctl[@]}" build)
[[ $args == docker$'\nbuild\n'* ]]
rc=0; env -u SUDO_USER -u SUDO_UID -u SUDO_GID PKEXEC_UID='1000:0' "${ctl[@]}" build >/dev/null 2>&1 || rc=$?
[[ $rc == 1 ]]
echo 'package namespace and caller: ok'
