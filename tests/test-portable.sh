#!/usr/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export HOME
HOME=$(mktemp -d)
trap 'rm -rf -- "$HOME"' EXIT
mkdir "$HOME/bin"
ln -s /usr/bin/true "$HOME/bin/notify-send"
export PATH="$HOME/bin:$PATH"
unset XAUTHORITY HYPRLAND_INSTANCE_SIGNATURE QT_SCALE_FACTOR GDK_SCALE FUSION_GPU
export DISPLAY=:132.0
python3 -IB -c 'import runpy; runpy.run_path("tools/setup.py")["reserve"]()'
# shellcheck source=host/fusion
source host/fusion __prepare
trap - ERR

[[ $(display_socket) == /tmp/.X11-unix/X132 ]]
for invalid in 'localhost:0' ':1/foo' ':-2' ':1.2.3' ':12;id'; do
    if DISPLAY=$invalid display_socket >/dev/null; then exit 1; fi
done
[[ $(GDK_SCALE=2 default_dpi) == 192 ]]
[[ $(QT_SCALE_FACTOR=1.5 default_dpi) == 144 ]]
# Valid overrides depend on hardware and are covered by the GPU fixtures.
if FUSION_GPU='--privileged' select_gpu >/dev/null; then exit 1; fi

# Generate two synthetic records. Only the target cookie should work, even
# with a different local hostname, and nothing should be printed or retained.
export XAUTHORITY=$HOME/session
umask 077
touch "$XAUTHORITY"
xauth -f "$XAUTHORITY" add :132 . 00112233445566778899aabbccddeeff
xauth -f "$XAUTHORITY" add :133 . ffeeddccbbaa99887766554433221100
prepare_auth > "$HOME/out"
[[ ! -s $HOME/out && -s $auth_file && $(stat -c %a "$auth_file") == 600 ]]
[[ $(xauth -f "$auth_file" nlist | wc -l) == 1 ]]
xauth -f "$auth_file" nlist | grep -q '^ffff .*00112233445566778899aabbccddeeff$'
[[ $(xauth -f "$XAUTHORITY" nlist | wc -l) == 2 ]]
cleanup_auth
[[ ! -e $auth_file ]]
for bad in "$HOME/missing" "$HOME/empty"; do
    touch "$HOME/empty"
    if (XAUTHORITY=$bad; prepare_auth) >/dev/null 2>&1; then exit 1; fi
done
unset XAUTHORITY
prepare_auth
[[ -z $auth_file ]]

# A pre-install diagnostic must aggregate failures and not create user state.
if HOME=$HOME/empty-home DISPLAY='' FUSION_GPU=invalid host/fusion doctor > "$HOME/out" 2>&1; then exit 1; fi
grep -q DISPLAY "$HOME/out"
grep -q FUSION_GPU "$HOME/out"
[[ ! -e $HOME/empty-home ]]
echo 'portable: ok'
