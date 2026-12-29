#!/usr/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export HOME
unset XAUTHORITY FUSION_GPU
HOME=$(mktemp -d)
trap 'rm -rf -- "$HOME"' EXIT
export PATH="$HOME/bin:$PATH"
mkdir "$HOME/bin"
ln -s /usr/bin/true "$HOME/bin/notify-send"
data=$HOME/.local/share/fusion-omarchy
run=$data/run
cli=$HOME/bin/fusion
sed "s|/usr/bin/sudo|$HOME/bin/sudo|g" host/fusion > "$cli"
chmod 755 "$cli"
cp host/fusion-settings.py "$HOME/bin/"
ln -s /usr/bin/true "$HOME/bin/sudo"

reject() {
    local rc=0 want=$1 text=$2 out
    shift 2
    out=$(timeout 6 "$cli" "$@" 2>&1) || rc=$?
    if [[ $rc != "$want" || $out != *"$text"* ]]; then
        echo "expected $want/$text; got $rc/$out" >&2
        exit 1
    fi
}

reject 2 'not an adskidmgr:' login 'https://evil.example/x'
reject 2 'not an adskidmgr:' login $'adskidmgr:/a\nb'
reject 2 'not an adskidmgr:' login "adskidmgr:$(printf '%08192d' 0)"
url='adskidmgr:/login?code=a&state=b'
reject 1 "isn't running" login "$url"
DISPLAY='' reject 1 'DISPLAY not set' install
python3 -IB -c 'import runpy; runpy.run_path("tools/setup.py")["reserve"]()'
mkdir -p "$run"
chmod 700 "$data" "$run"
touch "$run/login"
ln -s "$HOME/not-a-pipe" "$run/open-url"
reject 1 'unexpected file' __prepare
[[ -f $run/login && -L $run/open-url ]]
rm "$run/login" "$run/open-url"
"$cli" __prepare
[[ -p $run/login && -p $run/open-url && ! -L $run/open-url ]]
DISPLAY=:0 reject 3 'not installed' launch --dpi 96
touch -d '45 seconds ago' "$run/container.alive"
reject 1 "isn't running" login "$url"
touch "$run/container.alive"
reject 1 'running' fix-counters
timeout 6 cat "$run/login" > "$HOME/received" &
reader=$!
"$cli" login "$url"
wait "$reader"
printf '%s\n' "$url" | cmp - "$HOME/received"
reject 1 "isn't running" login "$url"
rm "$run/container.alive"
folder="$data/prefix/drive_c/users/fusion/AppData/Roaming/Autodesk/Autodesk Fusion 360/test"
mkdir -p "$folder"
xml=$folder/CEROption.xml
printf '%s' '<test><SessionStartCount>7</SessionStartCount><SessionCleanCloseCount>18</SessionCleanCloseCount><Other>9</Other></test>' | iconv -f UTF-8 -t UTF-16 > "$xml"
cp "$xml" "$folder/../CEROption.xml"
cp "$xml" "$HOME/original"
printf 'keep' > "$xml.new"
[[ $("$cli" fix-counters) == 'fix-counters: reset 2 file(s)' ]]
[[ -f $xml.new && $(<"$xml.new") == keep ]] || { echo 'clobbered another file during repair' >&2; exit 1; }
backups=("$xml".bak.*)
[[ ${#backups[@]} == 1 && $(stat -c %a "${backups[0]}") == 600 ]]
cmp "$HOME/original" "${backups[0]}"
cmp "$xml" "$folder/../CEROption.xml"
[[ $(iconv -f UTF-16 -t UTF-8 "$xml") == '<test><SessionStartCount>1</SessionStartCount><SessionCleanCloseCount>1</SessionCleanCloseCount><Other>9</Other></test>' ]]
printf 'old' > "$data/logs/fusion-20261201-103000.log"
printf 'new' > "$data/logs/fusion-20261201-111000.log"
[[ $("$cli" logs) == new ]]
echo 'fusion-cli: ok'

unset FUSION_QT
prefs_home=$HOME/preferences-home
[[ $(HOME=$prefs_home "$cli" gpu) == auto ]]
[[ $(HOME=$prefs_home "$cli" qt) == software ]]
[[ ! -e $prefs_home ]]
"$cli" gpu mesa
"$cli" qt opengl
[[ $("$cli" gpu) == mesa && $("$cli" qt) == opengl ]]
[[ $(FUSION_GPU=nvidia "$cli" gpu) == nvidia ]]
[[ $(FUSION_QT=software "$cli" qt) == software ]]
[[ $(stat -c %a "$data/gpu.pref") == 600 && $(stat -c %a "$data/qt.pref") == 600 ]]
FUSION_GPU='' reject 2 FUSION_GPU gpu
reject 2 'usage:' gpu 'mesa --privileged'
reject 2 'usage:' qt opengl extra
printf 'broken\n' > "$data/qt.pref"
reject 1 'FAIL: invalid Qt preference' doctor
"$cli" qt opengl
printf 'mesa\n\n' > "$data/gpu.pref"
reject 2 'gpu.pref' gpu
[[ $(FUSION_GPU=auto "$cli" gpu) == auto ]]
echo 'preferences: ok'

[[ $("$cli" qt) == opengl ]]
