#!/usr/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export WINEPREFIX=$tmp/prefix
# shellcheck source=container/bin/fusion-lib.sh
source container/bin/fusion-lib.sh
root="$WINEPREFIX/drive_c/Program Files/Autodesk/webdeploy/production"
mkdir -p "$root"/{launcher,build,old}/'Autodesk Identity Manager'
printf 'fixture' > "$root/launcher/FusionLauncher.exe"
printf 'fixture' > "$root/build/FusionLauncher.exe"
if find_launcher_dir || find_idmgr; then echo 'accepted incomplete install' >&2; exit 1; fi
touch "$root/launcher/FusionLauncher.exe.ini"
if find_launcher_dir; then echo 'accepted empty launcher configuration' >&2; exit 1; fi
printf 'fixture' > "$root/launcher/FusionLauncher.exe.ini"
[[ $(find_launcher_dir) == "$root/launcher" ]]
manager='Autodesk Identity Manager/AdskIdentityManager.exe'
printf 'old' > "$root/old/$manager"
touch -d yesterday "$root/old/$manager"
printf 'new' > "$root/build/$manager"
[[ $(find_idmgr) == "$root/build/$manager" ]]
for url in 'file:///etc/passwd' 'http://example.org/' 'https://example.org/ a' "https://example.org/$(printf '%08192d' 0)"; do
    rc=0
    container/xdg-open "$url" || rc=$?
    [[ $rc == 1 ]]
done
iconv -f UTF-8 -t UTF-16 container/NMachineSpecificOptions.xml > "$tmp/options.xml"
python3 - "$tmp/options.xml" <<'PY'
from xml.etree import ElementTree as ET
import sys
root = ET.parse(sys.argv[1]).getroot()
assert root.tag == 'OptionGroups'
assert root.find('BootstrapOptionsGroup/driverOptionId').get('Value') == 'VirtualDeviceGLCore'
ui = root.find('CompatibilityGroup')
assert ui is not None, 'the sign-in UI needs its own renderer before the first launch'
assert ui.find('graphicsApiOptionId').get('Value') == 'OpenGL'
assert ui.find('ChromiumGraphicsBackend').get('Value') == 'gles'
assert root.find('.//SSLVerifyPeerOptionId') is None
PY
echo 'container: ok'
