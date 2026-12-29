#!/usr/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME=$tmp/home
unset DISPLAY WAYLAND_DISPLAY XAUTHORITY FUSION_GPU FUSION_QT
mkdir -p "$HOME" "$tmp"/{bin,dev/dri,sys/class/drm,sys/bus/pci/devices}
# Redirect only kernel paths in a disposable launcher, including the old
# selection logic. Production discovery always uses the real kernel paths.
sed -e "s|/sys/class/drm|$tmp/sys/class/drm|g" -e "s|/sys/bus/pci/devices|$tmp/sys/bus/pci/devices|g" \
    -e "s|/usr/bin/sudo|$tmp/bin/sudo|g" \
    -e "s|/dev/dri|$tmp/dev/dri|g" -e "s|/dev/nvidiactl|$tmp/dev/nvidiactl|g" host/fusion > "$tmp/fusion"
cp host/fusion-settings.py "$tmp/"
python3 -IB -c 'import runpy; runpy.run_path("tools/setup.py")["reserve"]()'
for cmd in awk bash cat chmod cmp cp env flock grep ln mkdir mkfifo readlink realpath rm stat timeout touch; do
    ln -s "$(type -P "$cmd")" "$tmp/bin/$cmd"
done
export PATH="$tmp/bin" GDK_SCALE=1
# The fixture is a path-rewritten copy of the launcher.
# shellcheck source=host/fusion
source "$tmp/fusion" __prepare
trap - ERR
gpu_node() {
    local device=$tmp/sys/bus/pci/devices/$2
    mkdir -p "$device" "$tmp/sys/class/drm/$1"
    ln -s "$device" "$tmp/sys/class/drm/$1/device"
    ln -s /dev/null "$tmp/dev/dri/$1"
    echo "$3" > "$device/vendor"
    echo "$4" > "$device/device"
}
gpu_node renderD128 0000:00:02.0 0x8086 0x1234
nv=$tmp/sys/bus/pci/devices/0000:01:00.0
mkdir -p "$nv" "$tmp/drivers/nvidia"
ln -s "$tmp/drivers/nvidia" "$nv/driver"
echo 0x10de > "$nv/vendor"
echo 0x030200 > "$nv/class"
ln -s /dev/null "$tmp/dev/nvidiactl"
ln -s /usr/bin/true "$tmp/bin/nvidia-container-cli"
cat > "$tmp/bin/nvidia-smi" <<'SH'
#!/bin/sh
echo "${NV_BUS:-00000000:01:00.0}"
exit "${NV_RC:-0}"
SH
cat > "$tmp/bin/vulkaninfo" <<'SH'
#!/bin/sh
[ "$1" = --summary ] || exit 2
cat "$HOME/summary"
exit "${VK_RC:-0}"
SH
chmod +x "$tmp/bin/"{nvidia-smi,vulkaninfo}
expect() {
    local actual
    actual=$(select_gpu) || { echo "selection failed; expected $1" >&2; exit 1; }
    [[ $actual == "$1" ]] || { echo "expected '$1', got '$actual'" >&2; exit 1; }
}
expect nvidia
FUSION_GPU=auto expect nvidia
FUSION_GPU=mesa expect 'mesa 0000:00:02.0'
NV_RC=1 expect 'mesa 0000:00:02.0'
NV_BUS=malformed expect 'mesa 0000:00:02.0'
NV_BUS=00000000:02:00.0 expect 'mesa 0000:00:02.0'
FUSION_GPU=nvidia expect nvidia
if NV_RC=1 FUSION_GPU=nvidia select_gpu >/dev/null 2>&1; then exit 1; fi
if FUSION_GPU=invalid select_gpu >/dev/null 2>&1; then exit 1; fi
rm "$tmp/bin/nvidia-container-cli"
expect 'mesa 0000:00:02.0'
ln -s /usr/bin/true "$tmp/bin/nvidia-container-cli"
rm "$tmp/dev/nvidiactl"
expect 'mesa 0000:00:02.0'
gpu_node renderD129 0000:03:00.0 0x1002 0x5678
summary() {
    cat > "$HOME/summary" <<EOF
GPU0:
    vendorID = 0x8086
    deviceID = 0x1234
    deviceType = PHYSICAL_DEVICE_TYPE_$1
GPU1:
    vendorID = 0x1002
    deviceID = 0x5678
    deviceType = PHYSICAL_DEVICE_TYPE_$2
EOF
}
summary INTEGRATED_GPU DISCRETE_GPU
expect 'mesa 0000:03:00.0'
FUSION_GPU=mesa expect 'mesa 0000:03:00.0'
if VK_RC=1 select_gpu 2>"$tmp/error"; then exit 1; fi
grep -Fq 'host vulkaninfo' "$tmp/error"
chmod -x "$tmp/bin/vulkaninfo"
if select_gpu 2>"$tmp/error"; then exit 1; fi
grep -Fq 'host vulkaninfo' "$tmp/error"
chmod +x "$tmp/bin/vulkaninfo"
summary INTEGRATED_GPU OTHER
if select_gpu 2>"$tmp/error"; then exit 1; fi
grep -Fq 'host vulkaninfo' "$tmp/error"
summary DISCRETE_GPU INTEGRATED_GPU
expect 'mesa 0000:00:02.0'
summary INTEGRATED_GPU DISCRETE_GPU
# Refuse a model the helper cannot distinguish before asking for privilege.
gpu_node renderD130 0000:06:00.0 0x1002 0x5678
if select_gpu 2>"$tmp/error"; then echo 'offered indistinguishable Mesa cards' >&2; exit 1; fi
grep -Fq 'identical' "$tmp/error"
summary DISCRETE_GPU INTEGRATED_GPU
expect 'mesa 0000:00:02.0'  # Duplicate IDs do not affect a different, unique choice.
rm "$tmp/dev/dri/renderD130"
summary INTEGRATED_GPU DISCRETE_GPU
expect 'mesa 0000:03:00.0'
# Exercise GPU argument forwarding through the normal CLI entry points.
cat > "$tmp/bin/sudo" <<'SH'
#!/bin/sh
[ "$2" = -l ] && exit 0
case $3 in
    start|install)
        if flock -n "$HOME/.local/share/fusion-omarchy/run/session.lock" true; then exit 42; fi ;;
esac
printf '%s\n' "$@" > "$HOME/arguments"
SH
chmod +x "$tmp/bin/sudo"
ln -s /usr/bin/true "$tmp/bin/systemctl"
touch "$RUN/container.alive"
mkdir -p "$DATA/prefix/.fusion-docker"
graphics_cli() {
    local stamp=$DATA/prefix/.fusion-docker/installed
    case $1 in
        launch) printf 'fixture' > "$stamp" ;;
        install) rm -f -- "$stamp" ;;
    esac
    DISPLAY=:993 bash "$tmp/fusion" "$1"
}
for action in launch diag install; do
    graphics_cli "$action"
    grep -A1 -Fx -- '--mesa-pci' "$HOME/arguments" | grep -Fxq '0000:03:00.0'
done
ln -s /dev/null "$tmp/dev/nvidiactl"
for action in launch diag install; do
    graphics_cli "$action"
    grep -A1 -Fx -- '--gpu' "$HOME/arguments" | grep -Fxq nvidia
    if grep -Fq -- '--mesa-pci' "$HOME/arguments"; then exit 1; fi
done
echo 'GPU selection: ok'

bash "$tmp/fusion" gpu mesa
bash "$tmp/fusion" qt opengl
expect 'mesa 0000:03:00.0'
for action in launch diag install; do
    graphics_cli "$action"
    grep -A1 -Fx -- '--qt' "$HOME/arguments" | grep -Fxq opengl
    grep -A1 -Fx -- '--gpu' "$HOME/arguments" | grep -Fxq mesa
done
display_args=()
select_display_gpu
[[ ${display_args[*]} == '--gpu mesa --mesa-pci 0000:03:00.0 --qt opengl' ]]
FUSION_GPU=nvidia FUSION_QT=software select_display_gpu
[[ ${display_args[*]} == *'--gpu nvidia --qt software' ]]
echo 'saved GPU and Qt selection: ok'

# Count actual helper starts in a private copy, not wall time or shell text.
cp host/fusion-settings.py "$tmp/real-settings.py"
cat > "$tmp/fusion-settings.py" <<'PY'
import os
import runpy

with open(os.path.join(os.environ['HOME'], 'starts'), 'a') as out:
    out.write('x')
runpy.run_path(os.path.join(os.path.dirname(__file__), 'real-settings.py'), run_name='__main__')
PY
once() {
    : > "$HOME/starts"
    graphics_cli "$1"
    [[ $(<"$HOME/starts") == x ]] || {
        echo "$1: expected one settings process, got $(<"$HOME/starts")" >&2
        exit 1
    }
    grep -A1 -Fx -- '--qt' "$HOME/arguments" | grep -Fxq "$2"
    grep -A1 -Fx -- '--gpu' "$HOME/arguments" | grep -Fxq "$3"
}
for action in launch diag install; do
    once "$action" opengl mesa
    FUSION_QT=software FUSION_GPU=nvidia once "$action" software nvidia
done
rm "$DATA/qt.pref" "$DATA/gpu.pref"
once diag software nvidia
[[ ! -e $DATA/qt.pref && ! -e $DATA/gpu.pref ]]
invalid() {
    local rc=0
    rm -f "$HOME/arguments"
    DISPLAY=:993 bash "$tmp/fusion" diag > "$tmp/output" 2> "$tmp/error" || rc=$?
    [[ $rc == 2 && ! -s $tmp/output && ! -e $HOME/arguments ]]
    grep -Fq "$1" "$tmp/error"
}
FUSION_QT=invalid invalid FUSION_QT
FUSION_GPU=invalid invalid FUSION_GPU
printf 'mesa\n\n' > "$DATA/gpu.pref"
invalid gpu.pref
FUSION_GPU=auto once diag software nvidia
ln -s gpu.pref "$DATA/qt.pref"
invalid qt.pref
echo 'single-pass display preferences: ok'
