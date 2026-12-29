#!/usr/bin/bash
# Check that an incomplete WebView installer stops the sequence, without Wine.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME=$tmp/home PATH=$tmp/bin:/usr/bin:/bin WINEPREFIX=$tmp/data/prefix
stamps=$WINEPREFIX/.fusion-docker
mkdir -p "$HOME" "$tmp/bin" "$stamps"
touch "$stamps/prefix"
printf 'mock bootstrap' > "$tmp/bootstrap"
printf 'mock service pack' > "$tmp/service"
ms_digest=$(sha256sum "$tmp/bootstrap")
sp_digest=$(sha256sum "$tmp/service")
sed "s|/data/|$tmp/data/|g" container/bin/fusion-lib.sh > "$tmp/lib.sh"
sed -e "s|/data/|$tmp/data/|g" -e "s|/opt/fusion/bin/fusion-lib.sh|$tmp/lib.sh|" \
    -e "s/63e5bf691a7ef836950a28ab98dca63a0572bdadabe15a69588e61cf7f1812a1/${ms_digest%% *}/g" \
    -e "s/167bb78d4adc957cc39fb4902517e1f32b1e62092353be5f8fb9ee647642de7e/${sp_digest%% *}/g" \
    container/bin/container-install > "$tmp/install"
cat > "$tmp/bin/curl" <<'SH'
#!/usr/bin/bash
set -eu
[[ $* == *'--proto =https'* && $* == *'--proto-redir =https'* ]] || exit 53
while [[ $1 != -o ]]; do shift; done
case $3 in
    https://msedge.sf.dl.delivery.mp.microsoft.com/filestreamingservice/files/*/MicrosoftEdgeWebview2Setup.exe) payload=bootstrap ;;
    https://x3270.bgp.nu/download/specials/W2KSP4_EN.EXE) payload=service ;;
    *) exit 54 ;;
esac
printf '%s\n' "$payload" >> "$HOME/downloads"
if [[ -n ${BAD_DOWNLOAD:-} ]]; then printf 'not the expected payload' > "$2"; else cp "$HOME/../$payload" "$2"; fi
SH
cat > "$tmp/bin/winetricks" <<'SH'
#!/usr/bin/bash
set -eu
printf '%s\n' "$*" >> "$HOME/calls"
case $1 in
    webview2) cmp "$HOME/../bootstrap" "$W_CACHE/webview2/MicrosoftEdgeWebview2Setup.exe" ;;
    atmlib) cmp "$HOME/../service" "$W_CACHE/win2ksp4/W2KSP4_EN.EXE" ;;
esac
exit 17
SH
chmod +x "$tmp/bin/"{curl,winetricks}
for verb in webview2 msxml6 atmlib d3dx11_43 d3dcompiler_42 fonts; do
    : > "$HOME/calls"
    if [[ $verb == webview2 || $verb == atmlib ]]; then
        : > "$HOME/downloads"
        rc=0; BAD_DOWNLOAD=1 bash "$tmp/install" > "$tmp/log" 2>&1 || rc=$?
        if [[ $rc != 1 || -s $HOME/calls || -e $stamps/$verb ]]; then
            echo "unverified $verb reached Winetricks or completed" >&2; exit 1
        fi
        grep -Fiq 'checksum' "$tmp/log"
        [[ $(wc -l < "$HOME/downloads") == 1 ]]
    fi
    rc=0; bash "$tmp/install" > "$tmp/log" 2>&1 || rc=$?
    [[ $rc == 17 && ! -e $stamps/installed && ! -e $stamps/$verb ]]
    expected=$verb
    if [[ $verb == fonts ]]; then expected='corefonts tahoma'; fi
    if [[ $(<"$HOME/calls") != "$expected" ]]; then
        echo "unexpected unattended or repeated setup: $verb" >&2; exit 1
    fi
    if [[ $verb == webview2 || $verb == atmlib ]]; then
        [[ $(wc -l < "$HOME/downloads") == 2 ]]
        : > "$HOME/calls"
        if [[ $verb == webview2 ]]; then
            cache=$tmp/data/cache/winetricks/webview2/MicrosoftEdgeWebview2Setup.exe
        else
            cache=$tmp/data/cache/winetricks/win2ksp4/W2KSP4_EN.EXE
        fi
        printf 'corrupt' > "$cache"
        if bash "$tmp/install" > "$tmp/log" 2>&1; then exit 1; fi
        grep -Fiq 'checksum' "$tmp/log"
        [[ ! -s $HOME/calls && $(<"$cache") == corrupt && $(wc -l < "$HOME/downloads") == 2 ]]
    fi
    touch "$stamps/$verb"
done
echo 'interactive Windows prerequisites: ok'
