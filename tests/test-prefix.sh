#!/usr/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
stamps=$tmp/prefix/.fusion-docker
user=$tmp/prefix/drive_c/users/fusion
options='Autodesk/Neutron Platform/Options/NMachineSpecificOptions.xml'
mkdir -p "$stamps" "$user/Documents" "$tmp/run" "$user/AppData/Local/${options%/*}"
mkfifo "$tmp/run/login" "$tmp/run/open-url"
printf 'existing preferences' > "$user/AppData/Local/$options"
# Resume a prefix with the online installation steps already complete.
touch "$stamps"/{prefix,webview2,msxml6,atmlib,d3dx11_43,d3dcompiler_42,fonts,win11,dxvk,overrides,fusion}
inside() {
    bwrap --ro-bind /usr /usr --symlink usr/lib /lib --symlink usr/lib /lib64 --symlink usr/bin /bin \
        --dev /dev --proc /proc --tmpfs /tmp --dir /exchange --unshare-net \
        --bind "$tmp" /data --ro-bind "$PWD/container/bin" /opt/fusion/bin \
        --ro-bind "$PWD/container/NMachineSpecificOptions.xml" /opt/fusion/share/NMachineSpecificOptions.xml \
        --setenv XAUTHORITY /data/run/Xauthority.ABCDEF1234 \
        --setenv WINEPREFIX /data/prefix --setenv HOME /data/home -- "/opt/fusion/bin/$1"
}
if inside container-install > "$tmp/missing" 2>&1; then
    echo 'A stale step was reported as a complete installation' >&2; exit 1
fi
grep -Fq 'Fusion files not found' "$tmp/missing"
[[ ! -e $stamps/installed ]]
prod="$tmp/prefix/drive_c/Program Files/Autodesk/webdeploy/production/build"
mkdir -p "$prod/Autodesk Identity Manager"
for f in "$prod"/FusionLauncher.exe{,.ini} "$prod/Autodesk Identity Manager/AdskIdentityManager.exe"; do
    printf 'fixture' > "$f"
done
touch "$prod/Fusion360.exe"
if inside container-install > "$tmp/empty" 2>&1; then exit 1; fi
[[ ! -e $stamps/installed ]]
printf 'fixture' > "$prod/Fusion360.exe"
inside container-install
[[ -s $stamps/installed && $(readlink "$user/Documents") == /exchange ]]
[[ $(<"$user/AppData/Local/$options") == 'existing preferences' ]]
iconv -f UTF-16 -t UTF-8 "$user/AppData/Roaming/$options" | cmp - container/NMachineSpecificOptions.xml
rm "$stamps/documents" "$user/Documents"
ln -s /old "$user/Documents"
inside container-install
[[ $(readlink "$user/Documents") == /exchange ]]
rm "$stamps/documents" "$user/Documents"
mkdir "$user/Documents"
touch "$user/Documents/keep"
inside container-install
[[ -f $user/Documents/keep && ! -L $user/Documents ]]
rm "$stamps/installed"
touch "$tmp/run/Xauthority.ABCDEF1234"
rc=0
inside container-main || rc=$?
[[ $rc == 3 && ! -e $tmp/run/container.alive && ! -e $tmp/run/Xauthority.ABCDEF1234 ]]
echo 'prefix: ok'
