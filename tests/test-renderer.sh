#!/usr/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME=$tmp/home
export PATH="$tmp/bin:$PATH"
export STATUS=stopped
data=$HOME/.local/share/fusion-omarchy
export WINEPREFIX=$data/prefix
stamps=$WINEPREFIX/.fusion-docker
appdata=$WINEPREFIX/drive_c/users/fusion/AppData
options='Autodesk/Neutron Platform/Options/NMachineSpecificOptions.xml'
local_xml=$appdata/Local/$options
roaming_xml=$appdata/Roaming/$options
cli=$tmp/fusion
python3 -IB -c 'import runpy; runpy.run_path("tools/setup.py")["reserve"]()'
cp host/fusion "$cli"
sed "s|/usr/bin/sudo|$tmp/bin/sudo|" host/fusion-settings.py > "$tmp/fusion-settings.py"
mkdir -p "$tmp/bin" "$data/run" "$stamps" "$appdata"
cat > "$tmp/bin/sudo" <<'SH'
#!/usr/bin/bash
[[ $# == 3 && $1 == -- && $2 == /usr/lib/fusion-omarchy/fusion-dockerctl &&
   $3 == check-stopped ]] || exit 42
printf '%s\n' "$STATUS" >> "$HOME/status-checks"
case $STATUS in
    stopped) exit 0 ;;
    running) echo 'fusion-dockerctl: container is active' >&2; exit 1 ;;
    *) echo 'fusion-dockerctl: cannot verify container state' >&2; exit 1 ;;
esac
SH
chmod +x "$tmp/bin/sudo"
ln -s /usr/bin/true "$tmp/bin/notify-send"

reject() {
    local expected=$1
    shift
    if "$cli" renderer "$@" >"$tmp/output" 2>&1; then
        echo "unexpected renderer success: $*" >&2
        exit 1
    fi
    if ! grep -Fq "$expected" "$tmp/output"; then cat "$tmp/output" >&2; exit 1; fi
}

reject 'install.sh --check' dx11
touch "$stamps/installed"
reject 'install.sh --check' dx11
[[ ! -e $HOME/status-checks ]]
rm "$stamps/installed"
# Exercise the original fresh-prefix seeding without any Wine/online steps.
touch "$stamps"/{prefix,webview2,msxml6,atmlib,d3dx11_43,d3dcompiler_42,fonts,win11,dxvk,overrides,documents,fusion}
prod="$WINEPREFIX/drive_c/Program Files/Autodesk/webdeploy/production/build"
mkdir -p "$prod/Autodesk Identity Manager"
for f in "$prod"/FusionLauncher.exe{,.ini} "$prod/Fusion360.exe" "$prod/Autodesk Identity Manager/AdskIdentityManager.exe"; do
    printf 'fixture' > "$f"
done
sed "s|/data/|$data/|g" container/bin/fusion-lib.sh > "$tmp/lib.sh"
sed -e "s|/data/|$data/|g" -e "s|/opt/fusion/bin/fusion-lib.sh|$tmp/lib.sh|" \
    -e "s|/opt/fusion/share/NMachineSpecificOptions.xml|$PWD/container/NMachineSpecificOptions.xml|" \
    container/bin/container-install > "$tmp/container-install"
bash "$tmp/container-install"
cmp "$local_xml" "$roaming_xml"
iconv -f UTF-16 -t UTF-8 "$local_xml" | grep -Fq VirtualDeviceGLCore
cp "$local_xml" "$tmp/fresh"
"$cli" renderer dx11
iconv -f UTF-16 -t UTF-8 "$local_xml" | grep -Fq VirtualDeviceDx11
cmp "$local_xml" "$roaming_xml"
"$cli" renderer opengl
cmp "$local_xml" "$tmp/fresh"
cmp "$roaming_xml" "$tmp/fresh"

# Existing copies may differ in whitespace, encoding and unrelated content.
xml_fixture() {
    local encoding=$1 token=$2
    case $encoding in
        UTF-16BE) printf '\376\377' ;;
        UTF-16LE) printf '\377\376' ;;
    esac
    printf '%s\r\n' '<?xml version="1.0" encoding="UTF-16"?>' '<OptionGroups>' \
        '<!-- <driverOptionId Value="VirtualDeviceGLCore"/> -->' \
        '<BootstrapOptionsGroup SchemaVersion="2">' \
        "<driverOptionId UserName=\"Graphics > driver\" Value = '$token' />" \
        '</BootstrapOptionsGroup><CompatibilityGroup>' \
        '<graphicsApiOptionId Value="OpenGL"/>' \
        '</CompatibilityGroup><Other Value="VirtualDeviceGLCore"/>' '</OptionGroups>' |
        iconv -f UTF-8 -t "$encoding"
}
xml_fixture UTF-16BE VirtualDeviceGLCore > "$local_xml"
xml_fixture UTF-16LE VirtualDeviceGLCore > "$roaming_xml"
chmod 640 "$local_xml"
cp "$local_xml" "$tmp/local-original"
cp "$roaming_xml" "$tmp/roaming-original"
touch "$data/run/container.alive"
STATUS=running reject 'container is active' dx11
STATUS=unknown reject 'cannot verify container state' dx11
exec 7>>"$data/run/session.lock"
flock -n 7
reject 'session lock' dx11
exec 7>&-
cmp "$local_xml" "$tmp/local-original"
cmp "$roaming_xml" "$tmp/roaming-original"
reject 'usage:' 'dx11 --privileged'

# Rejected inputs leave both files byte-for-byte intact and create no backups.
check_rejected_copy() {
    local backups_before backups_after
    backups_before=$(find "$appdata" -name '*.bak.*' | sort)
    reject "$1" dx11
    cmp "$local_xml" "$tmp/local-original"
    backups_after=$(find "$appdata" -name '*.bak.*' | sort)
    [[ $backups_before == "$backups_after" ]]
}
printf 'broken UTF-16' > "$roaming_xml"
check_rejected_copy 'NMachineSpecificOptions.xml'
[[ $(<"$roaming_xml") == 'broken UTF-16' ]]
printf '\377\376' > "$roaming_xml"
printf '%s' '<OptionGroups><BootstrapOptionsGroup><driverOptionId Value="VirtualDeviceGLCore"/><driverOptionId Value="VirtualDeviceGLCore"/></BootstrapOptionsGroup></OptionGroups>' |
    iconv -f UTF-8 -t UTF-16LE >> "$roaming_xml"
check_rejected_copy 'ambiguous'
xml_fixture UTF-16LE OtherDriver > "$roaming_xml"
check_rejected_copy 'driverOptionId'
mv "$roaming_xml" "$tmp/bad-copy"
ln -s "$tmp/roaming-original" "$roaming_xml"
check_rejected_copy 'NMachineSpecificOptions.xml'
[[ -L $roaming_xml ]]
unlink "$roaming_xml"
ln "$local_xml" "$roaming_xml"
check_rejected_copy 'one link'
unlink "$roaming_xml"
cp "$tmp/roaming-original" "$roaming_xml"
mv "$appdata/Roaming" "$tmp/roaming-tree"
ln -s "$tmp/roaming-tree" "$appdata/Roaming"
check_rejected_copy 'Roaming'
cmp "$tmp/roaming-tree/$options" "$tmp/roaming-original"
unlink "$appdata/Roaming"
mv "$tmp/roaming-tree" "$appdata/Roaming"

# Fail the second replacement at the filesystem boundary. The first must roll back.
cp "$cli" "$tmp/test-fusion"
mv "$tmp/fusion-settings.py" "$tmp/original-settings.py"
export SETTINGS_SCRIPT=$tmp/original-settings.py
cat > "$tmp/fusion-settings.py" <<'PY_FIXTURE'
import os
import runpy

replace = os.replace
replacements = 0


def fail_second(source, target, **kwargs):
    global replacements
    if target == "NMachineSpecificOptions.xml":
        replacements += 1
        if replacements == 2:
            raise OSError("synthetic second replacement failure")
    return replace(source, target, **kwargs)


os.replace = fail_second
runpy.run_path(os.environ["SETTINGS_SCRIPT"], run_name="__main__")
PY_FIXTURE
if "$tmp/test-fusion" renderer dx11 > "$tmp/output" 2>&1; then exit 1; fi
grep -Fq 'synthetic second replacement failure' "$tmp/output"
cmp "$local_xml" "$tmp/local-original"
cmp "$roaming_xml" "$tmp/roaming-original"
[[ -z $(find "$appdata" -name '.*.new.*' -print) ]]

mv "$tmp/original-settings.py" "$tmp/fusion-settings.py"
"$cli" renderer dx11 > "$tmp/backups"
xml_fixture UTF-16BE VirtualDeviceDx11 | cmp - "$local_xml"
xml_fixture UTF-16LE VirtualDeviceDx11 | cmp - "$roaming_xml"
[[ $(stat -c %a "$local_xml") == 640 ]]
"$cli" renderer dx11 > "$tmp/unchanged"
if grep -q '^Backup:' "$tmp/unchanged"; then exit 1; fi
for copy in Local Roaming; do
    backup=$(sed -n "s|^Backup: \(.*$copy/.*\)|\1|p" "$tmp/backups")
    cmp "$backup" "$tmp/${copy,,}-original"
    [[ $(stat -c %a "$backup") == 600 ]]
done
"$cli" renderer opengl
cmp "$local_xml" "$tmp/local-original"
cmp "$roaming_xml" "$tmp/roaming-original"
echo 'renderer: ok'
