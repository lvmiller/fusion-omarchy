#!/usr/bin/bash
# Exercise the actual installer entry point under a synthetic device tree.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $PWD == /case && $HOME == /home/trial && ! -e /run/user && ! -e /dev/dri && ! -e /var/run/docker.sock ]] || exit 1
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
cat > "$fixture/pacman" <<'SH'
#!/usr/bin/bash
case $1 in
    -T) exit 0 ;;
    -Q) exit 1 ;;
    *) exit 51 ;;
esac
SH
chmod 755 "$fixture/pacman"
# Neither a real display nor a Docker API listens on these test sockets.
# Recreate the synthetic account: the outer anonymous mounts have no link target.
bwrap --unshare-all --new-session --die-with-parent --clearenv --setenv PATH /usr/bin \
    --setenv HOME /home/trial --setenv TMPDIR /tmp --setenv DISPLAY :92 --setenv GDK_SCALE 1 \
    --setenv XDG_CURRENT_DESKTOP Hyprland --setenv XDG_DATA_DIRS /fixture:/usr/share \
    --ro-bind /usr /usr --tmpfs /usr/local --symlink usr/bin /bin --symlink usr/lib /lib --symlink usr/lib /lib64 \
    --ro-bind /usr/bin/true /usr/bin/systemctl --ro-bind /usr/bin/true /usr/bin/xdpyinfo \
    --ro-bind /usr/bin/false /usr/bin/sudo --ro-bind /usr/bin/false /usr/bin/pkexec --ro-bind /usr/bin/false /usr/bin/docker \
    --ro-bind "$fixture/pacman" /usr/bin/pacman --ro-bind-data 3 /etc/passwd --ro-bind-data 4 /etc/group \
    --ro-bind /dev/null /etc/arch-release --dev /dev --proc /proc --tmpfs /tmp --dir /home/trial \
    --dir /var/run --dir /fixture/applications --tmpfs /usr/share/applications \
    --tmpfs /sys --dir /dev/dri --symlink /dev/null /dev/dri/renderD128 \
    --ro-bind /case /case --chdir /case /usr/bin/python3 -IB - \
    3<<<"trial:x:$UID:$(id -g):Test:/home/trial:/usr/bin/bash" 4<<<"trial:x:$(id -g):" <<'PY'
import json, os, secrets, socket, subprocess
from pathlib import Path

home = Path.home()
assert home == Path('/home/trial') and not Path('/run/user').exists()
sockets = []
for target in [Path('/tmp/.X11-unix/X92'), Path('/var/run/docker.sock')]:
    target.parent.mkdir(exist_ok=True)
    sock = socket.socket(socket.AF_UNIX)
    sock.bind(str(target))
    sockets.append(sock)
node = Path('/sys/class/drm/renderD128')
node.mkdir(parents=True)
pci = Path('/sys/bus/pci/devices/0000:03:00.0')
pci.mkdir(parents=True)
(node/'device').symlink_to(pci)
(pci/'vendor').write_text('0x1002\n')
(pci/'device').write_text('0x5678\n')

def call(*args, **env):
    return subprocess.run(['bash', 'install.sh', *args], stdin=subprocess.DEVNULL,
                          env={**os.environ, **env}, timeout=15, capture_output=True, text=True)

r = call('--check', '--json')
assert r.returncode == 0 and not r.stderr, (r.returncode, r.stdout, r.stderr)
info = json.loads(r.stdout)
assert info['ok'] and info['state'] == 'fresh' and info['gpu_request'] == 'mesa 0000:03:00.0'
assert info['next_action'] == 'review_install'
assert info['blocker_hints'] == {}
# A working host connection can rely on local access rather than an Xauthority
# record. The explicit file still has to work for the container handoff.
auth = Path('/tmp/synthetic-authority')
auth.touch(mode=0o600)
for number in (None, 93, 92):
    if number:
        command = f'add :{number} . {secrets.token_hex(16)}\n'
        created = subprocess.run(['xauth', '-q', '-f', str(auth)], input=command,
                                 text=True, capture_output=True, timeout=5)
        assert created.returncode == 0 and not created.stdout and not created.stderr
    before = auth.read_bytes(), auth.stat().st_mtime_ns
    r = call('--check', '--json', XAUTHORITY=str(auth))
    info = json.loads(r.stdout)
    assert not r.stderr and str(auth) not in r.stdout and not list(home.iterdir())
    assert before == (auth.read_bytes(), auth.stat().st_mtime_ns)
    if number == 92:
        assert r.returncode == 0 and info['next_action'] == 'review_install'
    else:
        assert r.returncode == 1 and info['blockers'] == ['display'], 'accepted missing display record'
        assert info['next_action'] == 'stop'
for env, code in [({'DOCKER_HOST':'tcp://example.invalid'},'remote'), ({'DISPLAY':'localhost:2'},'display'),
                  ({'FUSION_GPU':'nvidia'},'gpu'), ({'FUSION_QT':'unknown'},'qt')]:
    r = call('--check', '--json', **env)
    assert r.returncode == 1 and code in json.loads(r.stdout)['blockers'], r
r = call('--install')
assert r.returncode == 1 and 'interactive terminal' in r.stderr, r
assert not list(home.iterdir()) and not Path('dist').exists()
r = call('--verify', '--json')
info = json.loads(r.stdout)
assert r.returncode == 1 and info['blockers'] == ['incomplete']
assert list(info['blocker_hints']) == ['incomplete'] and 'README' in info['blocker_hints']['incomplete']
other = Path('/fixture/applications/previous-handler.desktop')
entry = ('[Desktop Entry]\nType=Application\nName=Other\nExec=/usr/bin/false %u\n'
         'MimeType=x-scheme-handler/adskidmgr;\n')
other.write_text(entry)
r = call('--check', '--json')
info = json.loads(r.stdout)
assert r.returncode == 1 and info['blockers'] == ['handler'] and info['handler'] == 'other'
assert info['next_action'] == 'stop' and other.name not in r.stdout and other.read_text() == entry
assert not list(home.iterdir()) and not Path('dist').exists()
other.unlink()
for name in ('fusion-omarchy.desktop', 'fusion-omarchy-login.desktop'):
    shadow = other.with_name(name)
    # No scheme registration: a default-handler query alone misses this.
    shadow.write_text(entry.split('MimeType=')[0])
    r = call('--check', '--json')
    info = json.loads(r.stdout)
    assert r.returncode == 1 and info['blockers'] == ['existing'], 'accepted shadow desktop ID'
    assert info['next_action'] == 'stop' and info['state'] == 'other' and name not in r.stdout
    assert shadow.read_text() == entry.split('MimeType=')[0]
    shadow.unlink()
r = call('--check', '--json', XDG_DATA_DIRS='/fixture')
assert r.returncode == 1 and json.loads(r.stdout)['blockers'] == ['handler'], 'package desktop path hidden'
assert call('--check', '--json').returncode == 0
(home/'.local/share/fusion-docker').mkdir(parents=True)
r = call('--check', '--json')
assert r.returncode == 1 and json.loads(r.stdout)['state'] == 'other'
assert not (home/'.local/share/fusion-omarchy').exists()
print('synthetic desktop preflight and refusal paths: ok')
PY
