#!/usr/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export SUDO_UID SUDO_GID SUDO_USER
SUDO_UID=$(id -u)
SUDO_GID=$(id -g)
SUDO_USER=$(id -un)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/data" "$tmp/exchange"
# Model the X socket edge with a regular file in the private fixture.
mkdir "$tmp/x11"
sed -e "s|/tmp/\.X11-unix|$tmp/x11|g" -e 's/\[\[ -S /[[ -f /' \
    host/fusion-dockerctl > "$tmp/socket-ctl"
chmod +x "$tmp/socket-ctl"
ctl=("$tmp/socket-ctl" --dry-run --data-dir "$tmp")
display=:901
socket=$tmp/x11/X901
touch "$socket"

reject() {
    local rc=0 want=$1 text=$2 out
    shift 2
    out=$("$@" 2>&1) || rc=$?
    if [[ $rc != "$want" || $out != *"$text"* ]]; then
        printf 'expected %s/%s; got %s/%s\n' "$want" "$text" "$rc" "$out" >&2
        exit 1
    fi
}

args=$("${ctl[@]}" start --display "$display" --dpi 216 --gpu mesa)
[[ $args == docker$'\nrun\n-d\n'* ]]
for arg in --pull=never --cap-drop ALL -e FUSION_DPI=216 --user "$SUDO_UID:$SUDO_GID" --security-opt no-new-privileges; do
    grep -Fxq -- "$arg" <<< "$args"
done
if [[ -d /dev/dri ]]; then
    awk '$0=="--device" {getline; print}' <<< "$args" | grep -Fxq /dev/dri
fi
if grep -Eq '^--(privileged|net(work)?)(=|$)' <<< "$args"; then exit 1; fi
mounts=$(awk '$0=="-v"{getline;print}' <<< "$args")
[[ $mounts == "$socket:$socket:ro
/etc/localtime:/etc/localtime:ro
$tmp/data:/data
$tmp/exchange:/exchange" ]]
for device in /dev/dri/*; do
    [[ -c $device ]] || continue
    gid=$(stat -c %g "$device")
    [[ $(awk '$0=="--group-add" {getline;print}' <<< "$args" | grep -Fxc "$gid") == 1 ]]
done
reject 2 'invalid --display' "${ctl[@]}" start --display ':0;id'
reject 2 'invalid --display' "${ctl[@]}" install
reject 2 'no X socket' "${ctl[@]}" diag --display :9999
reject 2 'invalid --dpi' "${ctl[@]}" start --display "$display" --dpi 999
reject 2 'invalid --dpi' "${ctl[@]}" start --display "$display" --dpi 95
reject 2 'invalid --dpi' "${ctl[@]}" start --display "$display" --dpi '99+1'
reject 2 'invalid --gpu' "${ctl[@]}" start --display "$display" --gpu 'nvidia --privileged'
for bad in '../dri' '0000:03:00.8' '0000:03:20.0' '0000:03:00.0!' ''; do
    reject 2 'invalid --mesa-pci' "${ctl[@]}" diag --display "$display" --mesa-pci "$bad"
done
# A kernel PCI device with a corresponding render node in this fixture.
bdf=0000:03:00.0
mkdir -p "$tmp/pci/$bdf/drm/renderD129" "$tmp/dri"
echo 0x1002 > "$tmp/pci/$bdf/vendor"
echo 0x73df > "$tmp/pci/$bdf/device"
ln -s /dev/null "$tmp/dri/renderD129"
sed -e "s|/sys/bus/pci/devices|$tmp/pci|g" -e "s|/dev/dri|$tmp/dri|g" "$tmp/socket-ctl" > "$tmp/ctl"
chmod +x "$tmp/ctl"
fixture_ctl=("$tmp/ctl" --dry-run --data-dir "$tmp")
for action in start diag install; do
    args_pci=$(DRI_PRIME=caller FUSION_MESA_PCI_ID=caller "${fixture_ctl[@]}" "$action" --display "$display" --gpu mesa --mesa-pci "$bdf" 2>"$tmp/preflight")
    grep -Fxq 'DRI_PRIME=pci-0000_03_00_0' <<< "$args_pci"
    grep -Fxq 'MESA_VK_DEVICE_SELECT_FORCE_DEFAULT_DEVICE=1' <<< "$args_pci"
    grep -Fxq 'FUSION_MESA_PCI_ID=1002:73df' <<< "$args_pci"
    [[ $args_pci != *caller* ]]
    if [[ $action != diag ]]; then
        grep -Fxq '/opt/fusion/bin/container-diag' "$tmp/preflight"
        grep -Fxq 'DRI_PRIME=pci-0000_03_00_0' "$tmp/preflight"
        grep -Fxq 'FUSION_MESA_PCI_ID=1002:73df' "$tmp/preflight"
    fi
done
reject 2 'render node' "${fixture_ctl[@]}" diag --display "$display" --mesa-pci 0000:08:00.0
reject 2 'requires Mesa' "${fixture_ctl[@]}" diag --display "$display" --gpu nvidia --mesa-pci "$bdf"
# The GL probe cannot distinguish two identical PCI models by address.
cp -r "$tmp/pci/$bdf" "$tmp/pci/0000:05:00.0"
mv "$tmp/pci/0000:05:00.0/drm/renderD129" "$tmp/pci/0000:05:00.0/drm/renderD130"
ln -s /dev/null "$tmp/dri/renderD130"
reject 2 'identical vendor/device IDs' "${fixture_ctl[@]}" diag --display "$display" --mesa-pci "$bdf"
echo 0x5678 > "$tmp/pci/0000:05:00.0/device"
echo invalid > "$tmp/pci/$bdf/device"
reject 2 'invalid Mesa PCI device ID' "${fixture_ctl[@]}" diag --display "$display" --mesa-pci "$bdf"
echo 0x73df > "$tmp/pci/$bdf/device"
# Make only the dry-run diagnostic command fail. The launcher must receive
# its status and no subsequent install or start command.
sed '/^        printf .* docker "\$@"/i\        if [[ ${!#} == /opt/fusion/bin/container-diag ]]; then return 19; fi' "$tmp/ctl" > "$tmp/failing-ctl"
chmod +x "$tmp/failing-ctl"
for action in install start; do
    rc=0
    "$tmp/failing-ctl" --dry-run --data-dir "$tmp" "$action" --display "$display" --mesa-pci "$bdf" >"$tmp/args" 2>"$tmp/error" || rc=$?
    [[ $rc == 19 && ! -s $tmp/args ]]
    grep -Fq 'GPU preflight failed' "$tmp/error"
done
reject 19 'FUSION_GPU=mesa' "$tmp/failing-ctl" --dry-run --data-dir "$tmp" diag --display "$display" --gpu nvidia
reject 2 'invalid --xauth' "${ctl[@]}" diag --display "$display" --xauth ../../etc/passwd
reject 2 'invalid --xauth' "${ctl[@]}" start --display "$display" --xauth Xauthority.bad
[[ $args != *--gpus* && $args != *XAUTHORITY=* ]]
for verb in start install diag; do
    args=$("${ctl[@]}" "$verb" --display "$display.0" --gpu nvidia --xauth Xauthority.aZ01234567)
    [[ $(awk '$0=="--gpus" {getline; print}' <<< "$args") == 'all,"capabilities=graphics,display,utility"' ]]
    grep -Fxq "DISPLAY=$display.0" <<< "$args"
    grep -Fxq 'XAUTHORITY=/data/run/Xauthority.aZ01234567' <<< "$args"
    grep -Fxq 'NVIDIA_DRIVER_CAPABILITIES=graphics,display,utility' <<< "$args"
    grep -Fxq '__NV_PRIME_RENDER_OFFLOAD=1' <<< "$args"
    grep -Fxq '__GLX_VENDOR_LIBRARY_NAME=nvidia' <<< "$args"
    grep -Fxq '__VK_LAYER_NV_optimus=NVIDIA_only' <<< "$args"
    [[ $(grep -c '^-v$' <<< "$args") == 4 ]]
done
args=$("${ctl[@]}" start --display "$display" --desktop 1920x1080 --dpi 384)
grep -Fxq FUSION_DESKTOP=1920x1080 <<< "$args"
reject 2 'invalid --desktop' "${ctl[@]}" start --display "$display" --desktop '1920x1080;x'
reject 2 'usage:' "${ctl[@]}" frobnicate
reject 2 'usage:' "${ctl[@]}" start --privileged
reject 2 'requires --dry-run' host/fusion-dockerctl --data-dir "$tmp" start
reject 1 'must be run via sudo' env -u SUDO_UID "${ctl[@]}" start
reject 1 'must be run via sudo' env SUDO_UID=0 "${ctl[@]}" start
reject 1 'must be run via sudo' env SUDO_USER=root "${ctl[@]}" start
reject 1 'must be run via sudo' env SUDO_GID='1:0' "${ctl[@]}" start
reject 1 'must be run via sudo' host/fusion-dockerctl status
for action in build stop status; do
    args=$("${ctl[@]}" "$action")
    [[ $args == docker$'\n'* ]]
    [[ $args != *FUSION_UID=* && $args != *FUSION_GID=* && $args != *--build-arg* ]]
done
for action in install diag; do
    args=$("${ctl[@]}" "$action" --display "$display")
    [[ $args == *"/opt/fusion/bin/container-$action" ]]
done
args=$("${ctl[@]}" start --display "$display" --qt opengl 2>"$tmp/preflight")
grep -Fxq 'FUSION_QT=opengl' <<< "$args"
grep -Fxq 'FUSION_QT=opengl' "$tmp/preflight"
[[ $(grep -c '^-v$' <<< "$args") == 4 && $args != *XDG_RUNTIME_DIR* ]]
reject 2 'invalid --qt' "${ctl[@]}" start --qt 'opengl --privileged'
reject 2 'usage:' "${ctl[@]}" status --qt software
args=$("${ctl[@]}" check-stopped)
[[ $args == $'docker\ncontainer\nls\n--all\n--filter\nname=^/fusion-omarchy-'"$UID"$'$\n--format\n{{.State}}' ]]
reject 2 'usage:' "${ctl[@]}" check-stopped --display "$display"
# Return synthetic state at only the Docker daemon boundary.
# The generated helper expands the fixture variables and positional parameters.
# shellcheck disable=SC2016
sed '/^        if (( dry )); then docker_cmd "\${query\[@\]}"; exit 0; fi$/d
     /^        printf .* docker "\$@"/i\        if [[ $1 == container && $2 == ls ]]; then printf "%s\\n" "$TEST_STATE"; return "$TEST_RC"; fi' \
    "$tmp/socket-ctl" > "$tmp/state-ctl"
chmod +x "$tmp/state-ctl"
state_ctl=("$tmp/state-ctl" --dry-run --data-dir "$tmp" check-stopped)
for state in '' exited; do
    TEST_RC=0 TEST_STATE=$state "${state_ctl[@]}"
done
for state in running paused restarting created dead unknown $'exited\nexited'; do
    TEST_RC=0 TEST_STATE=$state reject 1 'container is active' "${state_ctl[@]}"
done
TEST_RC=1 TEST_STATE='' reject 1 'cannot verify container state' "${state_ctl[@]}"
mv "$tmp/data" "$tmp/other"
ln -s "$tmp/other" "$tmp/data"
reject 2 'must be a real directory' "${ctl[@]}" start --display "$display"
echo 'dockerctl: ok'
