#!/usr/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $PWD == /case && $HOME == /home/trial && ! -e /run/user && ! -e /tmp/.X11-unix &&
   -z ${DISPLAY:-}${WAYLAND_DISPLAY:-}${DBUS_SESSION_BUS_ADDRESS:-} ]] || exit 1
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp/data/"{run,logs}
mkfifo "$tmp/data/run/open-url"
sed "s|/data/|$tmp/data/|g" container/xdg-open > "$tmp/browser"
url='https://example.invalid/sign-in?code=synthetic-test&state=unit'
timeout 6 cat "$tmp/data/run/open-url" > "$tmp/received" &
reader=$!
bash "$tmp/browser" "$url" > "$tmp/stdout" 2> "$tmp/stderr"
wait "$reader"
printf '%s\n' "$url" | cmp - "$tmp/received"
[[ ! -s $tmp/stdout && ! -s $tmp/stderr && ! -e $tmp/data/logs/open-url.log ]]
rm "$tmp/data/run/open-url"; mkfifo "$tmp/fifo"; ln -s "$tmp/fifo" "$tmp/data/run/open-url"
rc=0
timeout 3 bash "$tmp/browser" "$url" || rc=$?
[[ $rc == 1 ]]
# Exercise the actual desktop-file parser against a private launcher. No
# browser, external service, account, display or live session is involved.
export HOME=$tmp/home XDG_CURRENT_DESKTOP=Hyprland XDG_DATA_HOME=$tmp/home/.local/share
export XDG_CONFIG_HOME=$tmp/home/.config XDG_DATA_DIRS=$tmp/empty GIO_USE_VFS=local
run=$XDG_DATA_HOME/fusion-omarchy/run
apps=$XDG_DATA_HOME/applications
desktop=$apps/fusion-omarchy-login.desktop
mkdir -p "$run" "$apps" "$XDG_CONFIG_HOME" "$XDG_DATA_DIRS"
install -m755 host/fusion "$tmp/fusion-omarchy"
sed "s|@BIN@|$tmp/fusion-omarchy|g" host/fusion-adskidmgr.desktop.in > "$desktop"
update-desktop-database "$apps"
[[ $(xdg-mime query default x-scheme-handler/adskidmgr) == fusion-omarchy-login.desktop ]]
gio mime x-scheme-handler/adskidmgr > "$tmp/mime"
grep -Fq 'fusion-omarchy-login.desktop' "$tmp/mime"
mkfifo -m600 "$run/login"
touch "$run/container.alive"
callback='adskidmgr:/synthetic?value=one%2Btwo&test=three'
timeout 8 cat "$run/login" > "$tmp/callback" &
reader=$!
gio launch "$desktop" "$callback" > "$tmp/gio" 2>&1
wait "$reader"
printf '%s\n' "$callback" | cmp - "$tmp/callback"
[[ ! -e $XDG_CONFIG_HOME/mimeapps.list && ! -s $tmp/gio ]]

# Model service cleanup with a private process group. Only a user scope
# moves the long-lived opener into a separate group. No live systemd bus.
python3 -IB - "$tmp/fusion-omarchy" <<'PY'
import os, select, signal, socket, subprocess, sys
from pathlib import Path

home = Path.home()
run = home / '.local/share/fusion-omarchy/run'
os.mkfifo(run / 'open-url', 0o600)
address = str(home / 'browser.sock')
listener = socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET)
listener.bind(address)
listener.listen()
listener.settimeout(6)
url = b'https://example.invalid/login?test=$HOME%2Bvalue&mode=synthetic'
env = dict(HOME=str(home), PATH=f'{home}:/usr/bin')

def stub(name, code):
    path = home / name
    path.write_text('#!/usr/bin/python3 -IB\nimport os, socket, sys\nfrom pathlib import Path\n' + code)
    path.chmod(0o700)

stub('systemd-run', '''
args = sys.argv[1:]
Path.home().joinpath('scope-args').write_text(repr(args))
assert '--scope' in args and '--user' in args
command = args[args.index('--') + 1:]
os.setsid()
os.execvp(command[0], command)
''')
stub('xdg-open', '''
assert len(sys.argv) == 2 and not any(Path(f'/proc/self/fd/{fd}').exists() for fd in (3, 9))
s = socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET)
s.settimeout(15)
s.connect(str(Path.home() / 'browser.sock'))
s.sendall(sys.argv[1].encode())
s.sendall(s.recv(8))
''')

lost = []
for event in ('heartbeat removed', 'relay replaced'):
    (run / 'container.alive').touch()
    (home / 'scope-args').unlink(missing_ok=True)
    relay = subprocess.Popen([sys.argv[1], '__relay'], env=env, start_new_session=True,
                             stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    try:
        subprocess.run(['bash', '-c', 'cat > "$1"', '_', run / 'open-url'],
                       input=url + b'\n', timeout=5, check=True)
        with listener.accept()[0] as browser:
            browser.settimeout(3)
            assert browser.recv(8192) == url
            if event == 'heartbeat removed':
                (run / 'container.alive').unlink()
                # Observe exit without reaping the group leader before cleanup.
                with os.fdopen(os.pidfd_open(relay.pid), 'rb', buffering=0) as pidfd:
                    assert select.select([pidfd], [], [], 9)[0]
            # Only this fixture's still-reserved group, never the runner's group.
            try:
                os.killpg(relay.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass  # The scope was moved and the relay already exited.
            assert relay.communicate(timeout=4) == (b'', b'')
            assert relay.returncode == (0 if event == 'heartbeat removed' else -signal.SIGTERM)
            try:
                browser.sendall(b'ping')
                if browser.recv(8) != b'ping':
                    lost.append(event)
            except (BrokenPipeError, ConnectionResetError):
                lost.append(event)
            if event not in lost:
                assert b'example.invalid' not in (home / 'scope-args').read_bytes()
    finally:
        if relay.poll() is None:
            relay.terminate()
            relay.wait(timeout=4)
listener.close()
assert not lost, f'browser closed with Fusion: {lost}'
PY
echo 'browser relay: ok'
