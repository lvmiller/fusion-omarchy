#!/usr/bin/bash
# Model the Docker CLI in a private unprivileged process. No daemon, socket or GPU.
set -euo pipefail
cd "$(dirname "$0")/.."
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
export SUDO_UID=$UID SUDO_GID SUDO_USER
SUDO_GID=$(id -g); SUDO_USER=$(id -un)
mkdir -p "$fixture"/{data,exchange,x,dri}
touch "$fixture/x/X92"
# Only a synthetic copy is executable in this fixture. Never call the real Docker CLI.
sed -e 's/(( dry || EUID == 0 ))/(( EUID != 0 ))/' \
    -e "s|^DATA=.*|DATA=$fixture/data|;s|^EXCHANGE=.*|EXCHANGE=$fixture/exchange|" \
    -e "s|/usr/bin/docker |$fixture/record |g;s|/tmp/\.X11-unix|$fixture/x|g" \
    -e 's/\[\[ -S /[[ -f /' -e "s|/dev/dri|$fixture/dri|g" host/fusion-dockerctl > "$fixture/check"
if grep -Fq '/usr/bin/docker ' "$fixture/check"; then exit 1; fi
chmod +x "$fixture/check"
cat > "$fixture/record" <<'SH'
#!/usr/bin/bash
set -eu
f=${0%/*}
[[ $1 == --host && $2 == unix:///var/run/docker.sock ]]
[[ -z ${DOCKER_HOST:-}${DOCKER_CONTEXT:-}${FUSION_GPU:-}${DOCKER_CONFIG:-} ]]
shift 2
printf '%s\n' "$*" >> "$f/requests"
case "$1 $2" in
    'image ls') cat "$f/image" ;;
    'image inspect') cat "$f/label" ;;
    'container ls') cat "$f/container" ;;
    'stop -t'|'build --pull'|'run --rm'|'run -d') ;;
    *) exit 43 ;;
esac
SH
chmod +x "$fixture/record"
image=sha256:$(printf 'a%.0s' {1..64})
cid=$(printf 'b%.0s' {1..64})
ctl=$fixture/check
export DOCKER_HOST=invalid DOCKER_CONTEXT=invalid DOCKER_CONFIG=invalid FUSION_GPU=invalid
run() {
    local status=$1 actual=0; shift
    : > "$fixture/requests"
    "$ctl" "$@" > "$fixture/out" 2>&1 || actual=$?
    if [[ $status != "$actual" ]]; then
        echo "Unexpected status for $1: $actual, wanted $status" >&2
        exit 1
    fi
    if (( status != 0 )) && grep -Eq '^(stop|run|build) ' "$fixture/requests"; then exit 1; fi
}
: > "$fixture/container"
run 1 status  # Unavailable, not 'missing'.
: > "$fixture/image"
run 0 status
grep -Fxq 'image: missing' "$fixture/out"
run 1 start --display :92
run 0 build
grep -Fq -- '--label io.github.lvmiller.fusion-omarchy=fusion-omarchy:0.1.0-1' "$fixture/requests"
printf '%s\n' "$image" > "$fixture/image"
printf 'unrelated\n' > "$fixture/label"
run 1 build
run 1 start --display :92
printf 'fusion-omarchy:0.1.0-1\n' > "$fixture/label"
run 0 install --display :92
mapfile -t programs < <(awk '$1=="run" {print $(NF-1), $NF}' "$fixture/requests")
[[ ${#programs[@]} == 2 && ${programs[0]} == "$image /opt/fusion/bin/container-diag" &&
   ${programs[1]} == "$image /opt/fusion/bin/container-install" ]]
run 0 start --display :92
[[ $(grep -Fc "$image /opt/fusion/bin/" "$fixture/requests") == 2 ]]
for record in "$cid 0 running" "$cid $UID paused" 'partial' "$cid $UID created"; do
    printf '%s\n' "$record" > "$fixture/container"
    if [[ $record == "$cid $UID "* ]]; then want=3; else want=1; fi
    run "$want" stop
    run "$want" build
    run "$want" start --display :92
done
printf '%s %s running\n' "$cid" "$UID" > "$fixture/container"
run 0 start --display :92
grep -Fq 'already running' "$fixture/out"
if grep -q '^run ' "$fixture/requests"; then exit 1; fi
run 3 install --display :92
run 0 stop
grep -Fxq "stop -t 15 $cid" "$fixture/requests"
rm "$fixture/container"
run 1 stop
echo 'isolated daemon decisions: ok'
