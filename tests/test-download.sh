#!/usr/bin/bash
# No network, vendor binaries, display, privilege or existing Wine prefix.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME=$tmp/home PATH=$tmp/bin:/usr/bin:/bin WINEPREFIX=$tmp/data/prefix
mkdir -p "$tmp"/{home,bin,data/cache} "$WINEPREFIX/.fusion-docker"
stamps=$WINEPREFIX/.fusion-docker
touch "$stamps"/{prefix,webview2,msxml6,atmlib,d3dx11_43,d3dcompiler_42,fonts,win11,dxvk,overrides,documents,graphics}
printf 'synthetic installer' > "$HOME/good"
digest=$(sha256sum "$HOME/good")
sed "s|/data/|$tmp/data/|g" container/bin/fusion-lib.sh > "$tmp/lib.sh"
sed -e "s|/data/|$tmp/data/|g" -e "s|/opt/fusion/bin/fusion-lib.sh|$tmp/lib.sh|" \
    -e "s/4500c5430cf2a29781c865dcff1f044fbc6a33bdab94d5ba808488d147c170e6/${digest%% *}/g" \
    container/bin/container-install > "$tmp/install"
cat > "$tmp/bin/curl" <<'SH'
#!/usr/bin/bash
set -eu
echo fetch >> "$HOME/events"
[[ $* == *'--proto =https'* && $* == *'--proto-redir =https'* && $* == *'https://dl.appstreaming.autodesk.com/'* ]] || exit 55
while (( $# )); do
    if [[ $1 == -o ]]; then cp "$HOME/$REPLY_FILE" "$2"; exit 0; fi
    shift
done
exit 56
SH
cat > "$tmp/bin/wine" <<'SH'
#!/usr/bin/bash
set -eu
cmp -- "$1" "$HOME/good"
echo verified >> "$HOME/events"
prod=$WINEPREFIX/drive_c/Program\ Files/Autodesk/webdeploy/production/build
mkdir -p "$prod/Autodesk Identity Manager"
for f in "$prod"/FusionLauncher.exe{,.ini} "$prod/Fusion360.exe" "$prod/Autodesk Identity Manager/AdskIdentityManager.exe"; do
    printf 'fixture' > "$f"
done
SH
chmod +x "$tmp/bin/"{wine,curl}
ln -s /usr/bin/true "$tmp/bin/wineserver"
cache="$tmp/data/cache/Fusion Admin Install.exe"
printf 'synthetic installeX' > "$HOME/bad"
if REPLY_FILE=bad bash "$tmp/install" > "$tmp/log" 2>&1; then exit 1; fi
grep -Fiq 'checksum' "$tmp/log"
[[ $(<"$HOME/events") == fetch && ! -e $stamps/fusion && ! -e $cache && ! -e $stamps/installed ]]
REPLY_FILE=good bash "$tmp/install" > "$tmp/success" 2>&1
[[ $(<"$HOME/events") == $'fetch\nfetch\nverified' && -s $stamps/installed ]]
# Same-length stale cache must never be run. Do not silently replace it.
rm "$stamps/installed" "$stamps/fusion"
cp "$HOME/bad" "$cache"
if REPLY_FILE=good bash "$tmp/install" > "$tmp/stale" 2>&1; then exit 1; fi
grep -Fiq 'checksum' "$tmp/stale"
[[ $(<"$HOME/events") == $'fetch\nfetch\nverified' && ! -e $stamps/installed ]]
cmp "$HOME/bad" "$cache"
rm "$cache"; ln -s "$HOME/good" "$cache"
if REPLY_FILE=good bash "$tmp/install" > "$tmp/symlink" 2>&1; then exit 1; fi
[[ ! -e $stamps/fusion && ! -e $stamps/installed ]]
echo 'installer download + cache: ok'
