#!/usr/bin/bash
# Exercise a rewritten copy of the launcher with synthetic helpers only.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME=$tmp/home PATH=$tmp/bin:/usr/bin:/bin DISPLAY=:94 GDK_SCALE=1
unset XAUTHORITY FUSION_QT FUSION_GPU HYPRLAND_INSTANCE_SIGNATURE
mkdir -p "$tmp/bin" "$HOME/.local/share/fusion-docker/run" "$HOME/Fusion" "$tmp/lib"
printf 'existing\n' > "$HOME/.local/share/fusion-docker/run/login"
printf 'original' > "$HOME/Fusion/keep"
ln -s /usr/bin/true "$tmp/bin/notify-send"
ln -s /usr/bin/true "$tmp/bin/systemctl"
ln -s /usr/bin/true "$tmp/bin/systemd-run"
sed -e "s|/usr/lib/fusion-omarchy|$tmp/lib|g" -e "s|/usr/bin/fusion-omarchy|$tmp/bin/fusion-omarchy|g" \
    -e "s|/usr/bin/pkexec|$tmp/bin/pkexec|g" -e "s|/usr/bin/sudo|$tmp/bin/sudo|g" \
    -e '/^select_gpu() {$/a\    echo nvidia; return' host/fusion > "$tmp/bin/fusion-omarchy"
install -Dm0644 host/fusion-settings.py "$tmp/lib/fusion-settings.py"
cat > "$tmp/bin/priv" <<'SH'
#!/usr/bin/bash
set -eu
printf '%s %s\n' "${0##*/}" "$*" >> "$HOME/requests"
exit "${DECISION:-0}"
SH
chmod +x "$tmp/bin/priv" "$tmp/bin/fusion-omarchy"
ln -s priv "$tmp/bin/sudo"; ln -s priv "$tmp/bin/pkexec"
cli=$tmp/bin/fusion-omarchy
data=$HOME/.local/share/fusion-omarchy
[[ $("$cli" gpu) == auto && $("$cli" qt) == software && ! -e $data ]]
# A menu click or settings command between pacman and first setup must not
# leave a new unclaimed prefix that blocks install.sh --resume.
unprepared() {
    local result=0
    "$cli" "$@" > "$tmp/failure" 2>&1 || result=$?
    [[ ! -e $data && ! -e $HOME/Fusion-Omarchy && ! -e $HOME/requests ]] || {
        echo "unprepared $1 left state or requested privilege" >&2; exit 1
    }
    [[ $result == 3 ]] && grep -Fq 'install.sh --check' "$tmp/failure"
}
unprepared __desktop
unprepared launch
unprepared diag
unprepared install
unprepared fix-counters
unprepared gpu auto
unprepared qt software
unprepared __prepare
mkdir -p "$data"; chmod 700 "$data"
printf 'other\n' > "$data/.setup-owner"
if "$cli" __prepare >/dev/null 2>&1; then echo 'accepted unrelated setup' >&2; exit 1; fi
[[ ! -e $data/prefix && ! -e $HOME/Fusion-Omarchy ]]
printf 'fusion-omarchy:1\n' > "$data/.setup-owner"
"$cli" __prepare
[[ -p $data/run/login && -p $data/run/open-url && -d $HOME/Fusion-Omarchy && $(stat -c %a "$data") == 700 ]]
[[ $(<"$HOME/.local/share/fusion-docker/run/login") == existing && $(<"$HOME/Fusion/keep") == original && ! -e $HOME/requests ]]
rc=0; DECISION=31 "$cli" build >/dev/null 2>&1 || rc=$?
[[ $rc == 31 && $(wc -l < "$HOME/requests") == 1 ]]
grep -Fxq "sudo -- $tmp/lib/fusion-dockerctl build" "$HOME/requests"
mkdir -p "$data/prefix/.fusion-docker"
stamp=$data/prefix/.fusion-docker/installed
touch "$stamp"
if "$cli" __desktop > "$tmp/failure" 2>&1; then echo 'accepted empty completion record' >&2; exit 1; fi
grep -Fq 'install.sh --check' "$tmp/failure"
printf 'fixture' > "$stamp"
if "$cli" install > "$tmp/failure" 2>&1; then echo 'reinstalled a completed prefix' >&2; exit 1; fi
grep -Fq 'install.sh --check' "$tmp/failure"
[[ $(wc -l < "$HOME/requests") == 1 ]]
rc=0; DECISION=126 "$cli" __desktop >/dev/null 2>&1 || rc=$?
[[ $rc == 126 && $(wc -l < "$HOME/requests") == 2 ]]
grep -Fq "pkexec $tmp/lib/fusion-dockerctl start --display :94 --gpu nvidia --qt software" "$HOME/requests"
[[ ! -e $data/run/container.alive ]]
for dir in "$data/run" "$data" "$HOME/Fusion-Omarchy"; do
    mv "$dir" "$dir.orig"; ln -s "$dir.orig" "$dir"
    if "$cli" __prepare >/dev/null 2>&1; then echo 'accepted redirected data path' >&2; exit 1; fi
    unlink "$dir"; mv "$dir.orig" "$dir"
done
[[ $(wc -l < "$HOME/requests") == 2 ]]
echo 'packaged launcher paths and approval boundaries: ok'
