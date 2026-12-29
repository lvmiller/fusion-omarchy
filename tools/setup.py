"""Local package builder and interactive Fusion setup. Never run this program as root."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import pwd
import re
import shutil
import stat
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
HOME = Path.home()
DATA = HOME / '.local/share/fusion-omarchy'
PACKAGE = 'fusion-omarchy'
VERSION = '0.1.0-1'
CLI = '/usr/bin/fusion-omarchy'
LOGIN = 'fusion-omarchy-login.desktop'
DESKTOP_FILES = {LOGIN: 'host/fusion-adskidmgr.desktop.in',
                 'fusion-omarchy.desktop': 'host/fusion-docker.desktop.in'}
MARKER = b'fusion-omarchy:1\n'
PAYLOAD = frozenset('''
AGENTS.md LICENSE README.md NOTICE.md docs/performance.md docs/testing.md
host/fusion host/fusion-settings.py host/fusion-dockerctl host/fusion-panels.c
host/fusion-adskidmgr.desktop.in host/fusion-docker.desktop.in
container/Containerfile container/NMachineSpecificOptions.xml container/xdg-open
container/bin/container-main container/bin/container-install container/bin/container-diag
container/bin/fusion-lib.sh extras/FusionTune/FusionTune.py extras/FusionTune/FusionTune.manifest
extras/FusionSmooth/FusionSmooth.py extras/FusionSmooth/FusionSmooth.manifest
'''.split())
DEPS = '''bash coreutils diffutils gawk grep sed glibc util-linux systemd sudo polkit python
libx11 libxext libnotify xdg-utils desktop-file-utils xorg-xauth xorg-xdpyinfo
docker docker-buildx'''.split()
BUILD_DEPS = ['base-devel', 'gcc', 'pkgconf']
HINTS = {
    'arch': 'Use x86-64 Omarchy with Arch pacman and makepkg.',
    'account': 'Use the ordinary local desktop account with its own real home directory.',
    'remote': 'Run on the local desktop, not over SSH or with a remote Docker context.',
    'payload': 'Source files are missing or changed. Review a fresh checkout.',
    'packages': 'Review the missing Arch packages listed above with the owner.',
    'pacman': 'The local package database could not be queried.',
    'display': 'Use a local graphical terminal with working X11/XWayland. Do not copy cookies.',
    'systemd': 'A systemd user session is needed for the browser relay.',
    'docker': 'A local Docker Engine and its system socket are required.',
    'gpu': 'No GPU selected. Check drivers and bash host/fusion doctor. Multiple Mesa GPUs need distinct IDs and vulkan-tools.',
    'qt': 'Check FUSION_QT and the saved Qt preference. Use software (default) or opengl.',
    'probe': 'A local check could not finish. Check the account and filesystem access locally.',
    'doctor': 'Host check failed. Inspect bash host/fusion doctor locally.',
    'handler': 'Check the adskidmgr: handler and /usr/share in XDG_DATA_DIRS. Do not replace another application.',
    'existing': 'Prior installation, unrecognized files or conflicting paths. Stop and preserve them.',
    'active': 'A session marker exists. Close Fusion normally and check its status first.',
    'incomplete': 'Package, callback or vendor files are not verified. See README recovery steps.',
}


def query(args, timeout=12):
    """Bound read-only probes. Never pass arbitrary tool output on to the report."""
    try:
        result = subprocess.run(args, stdin=subprocess.DEVNULL, capture_output=True,
                                text=True, errors='replace', timeout=timeout)
        return result.returncode, result.stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return -1, ''


def regular(path):
    return path.is_file() and path.resolve() == path and path.stat().st_size > 0


def sources(root):
    """Detect corruption and path substitutions, not provenance. Review the commit first."""
    manifest = root/'payload.sha256'
    recipe = root/'PKGBUILD'
    if not regular(manifest) or not regular(recipe):
        raise ValueError(HINTS['payload'])
    pin = hashlib.sha256(manifest.read_bytes()).hexdigest()
    if f"sha256sums=('{pin}')" not in recipe.read_text().splitlines():
        raise ValueError(HINTS['payload'])
    entries = {}
    for line in manifest.read_text().splitlines():
        digest, sep, name = line.partition('  ')
        if not sep or name not in PAYLOAD or name in entries or not regular(root/name):
            raise ValueError(HINTS['payload'])
        if hashlib.sha256((root/name).read_bytes()).hexdigest() != digest:
            raise ValueError(HINTS['payload'])
        entries[name] = digest
    if entries.keys() != PAYLOAD:
        raise ValueError(HINTS['payload'])
    return entries


def build():
    if os.geteuid() == 0 or platform.machine() != 'x86_64' or not Path('/etc/arch-release').exists():
        raise ValueError('Build unprivileged on x86-64 Arch Linux.')
    inputs = sources(ROOT)
    # Never build as root or let makepkg pick up old src/, pkg/, package files or user overrides.
    with tempfile.TemporaryDirectory(prefix='fusion-build.') as scratch:
        work = Path(scratch).resolve()
        for name in [*inputs, 'payload.sha256', 'PKGBUILD']:
            (work/name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT/name, work/name)
        if sources(work) != inputs:
            raise ValueError(HINTS['payload'])
        home = work/'home'
        home.mkdir()
        env = dict(PATH='/usr/bin', HOME=str(home), LC_ALL='C', TMPDIR=str(work),
                   PKGDEST=str(work), SRCDEST=str(work), BUILDDIR=str(work),
                   PKGEXT='.pkg.tar.zst', PACKAGER='Fusion Omarchy local build <local@localhost.invalid>',
                   SOURCE_DATE_EPOCH='1798502400')
        subprocess.run(['/usr/bin/makepkg', '--nosign'], cwd=work, env=env, check=True)
        name = f'{PACKAGE}-{VERSION}-x86_64.pkg.tar.zst'
        package = work/name
        if not regular(package) or query(['/usr/bin/pacman', '-Qp', str(package)]) != (0, f'{PACKAGE} {VERSION}'):
            raise ValueError('Unexpected makepkg output; nothing will be installed.')
        dest = ROOT/'dist'
        dest.mkdir(mode=0o700, exist_ok=True)
        if dest.resolve() != dest or dest.stat().st_uid != os.getuid() or dest.stat().st_mode & 0o022:
            raise ValueError('Use a private, locally owned dist directory.')
        output = Path(tempfile.mkdtemp(prefix='local-', dir=dest))/name
        shutil.copyfile(package, output)
        if output.read_bytes() != package.read_bytes():
            raise ValueError('Package copy did not verify.')
    print('Package:', output)
    print('SHA-256:', hashlib.sha256(output.read_bytes()).hexdigest())
    return output


def installed_ok(package_info=None):
    if package_info is None:
        package_info = query(['/usr/bin/pacman', '-Q', PACKAGE])
    if package_info != (0, f'{PACKAGE} {VERSION}'):
        return False
    if query(['/usr/bin/pacman', '-Qkk', PACKAGE])[0] != 0:
        return False
    # Verify the CLI, the privileged helper and every file of the Docker build context
    # against this checkout. An older build with the same package name is not enough.
    paths = {'host/fusion': Path(CLI), 'host/fusion-dockerctl': Path('/usr/lib/fusion-omarchy/fusion-dockerctl'),
             'host/fusion-settings.py': Path('/usr/lib/fusion-omarchy/fusion-settings.py')}
    context = Path('/usr/share/fusion-omarchy/build')
    expected = {k: context/k.removeprefix('container/') for k in PAYLOAD if k.startswith('container/')}
    if not context.is_dir() or {p for p in context.rglob('*') if p.is_symlink() or not p.is_dir()} != set(expected.values()):
        return False
    paths.update(expected)
    paths.update({template: Path('/usr/share/applications')/name for name, template in DESKTOP_FILES.items()})
    for name, path in paths.items():
        if not regular(path) or path.stat().st_uid != 0 or path.stat().st_mode & 0o022:
            return False
        contents = (ROOT/name).read_bytes()
        if name in DESKTOP_FILES.values():
            contents = contents.replace(b'@BIN@', CLI.encode())
        if path.read_bytes() != contents:
            return False
    return True


def vendor_ready():
    prefix = DATA/'prefix'
    if not regular(prefix/'.fusion-docker/installed'):
        return False
    prod = prefix/'drive_c/Program Files/Autodesk/webdeploy/production'
    return (any(regular(f) and regular(f.with_suffix('.exe.ini')) for f in prod.glob('*/FusionLauncher.exe'))
            and any(regular(f) for f in prod.glob('*/Fusion360.exe'))
            and any(regular(f) for f in prod.glob('*/Autodesk Identity Manager/AdskIdentityManager.exe')))


def handler():
    code, value = query(['/usr/bin/xdg-mime', 'query', 'default', 'x-scheme-handler/adskidmgr'])
    return value if code == 0 else None


def desktop_issue(managed):
    # xdg-mime returns a desktop ID, not the path the browser will open.
    # A different entry with the same ID can hide the packaged command.
    user = Path(os.getenv('XDG_DATA_HOME') or HOME/'.local/share')
    dirs = os.getenv('XDG_DATA_DIRS') or '/usr/local/share:/usr/share'
    roots = [Path(p) for p in dirs.split(':') if p.startswith('/')]
    system = Path('/usr/share')
    if not user.is_absolute() or system not in roots:
        return 'handler'
    for root in [user, *roots]:
        if managed and root == system:  # installed_ok verified both files
            continue
        if any(os.path.lexists(root/'applications'/name) for name in DESKTOP_FILES):
            return 'existing'
    return None


def owned_directory(path):
    return path.is_dir() and path.resolve() == path and path.stat().st_uid == os.getuid()


def conflict(home, managed):
    """Old deployments and existing exchange data are not migration inputs."""
    data = home/'.local/share/fusion-omarchy'
    exchange = home/'Fusion-Omarchy'
    previous = [home/'.local/bin/fusion', home/'.local/bin/fusion-omarchy', home/'.local/share/fusion-docker',
                home/'.local/share/applications/fusion-adskidmgr.desktop',
                home/'.local/share/applications/fusion-docker.desktop']
    if any(os.path.lexists(p) for p in previous):
        return True
    for p in [home/'.local', home/'.local/share', data, exchange, *(data/k for k in ('run', 'prefix', 'cache', 'home', 'logs'))]:
        if os.path.lexists(p) and not owned_directory(p):
            return True
    if not os.path.lexists(data):
        return os.path.lexists(exchange)
    marker = data/'.setup-owner'
    return not (managed and stat.S_IMODE(data.stat().st_mode) == 0o700 and regular(marker)
                and marker.stat().st_uid == os.getuid() and marker.stat().st_nlink == 1
                and marker.stat().st_size == len(MARKER) and marker.read_bytes() == MARKER)


def reserve():
    if conflict(HOME, True):
        raise ValueError(HINTS['existing'])
    if not DATA.exists():
        DATA.mkdir(mode=0o700, parents=True)
        with (DATA/'.setup-owner').open('xb') as file:
            file.write(MARKER)


def environment_blockers(env):
    if (env.get('SSH_CONNECTION') or env.get('SSH_TTY') or env.get('DOCKER_TLS_VERIFY')
            or env.get('DOCKER_CONTEXT', '') not in ('', 'default')
            or env.get('DOCKER_HOST', '') not in ('', 'unix:///var/run/docker.sock', 'unix:///run/docker.sock')):
        return ['remote']
    return []


def parse_doctor(code, output):
    failures = []
    gpus = []
    for line in output.splitlines():
        match = re.fullmatch(r'GPU request: (nvidia|mesa [0-9a-f]{4}:[0-9a-f]{2}:[01][0-9a-f]\.[0-7]) \(.*\)', line)
        if match:
            gpus.append(match[1])
        if line.startswith('FAIL: '):
            reason = line[6:]
            if reason.startswith(('DISPLAY', 'no local X', 'cannot connect to X', 'authenticated X')):
                failures.append('display')
            elif reason.startswith('install Docker'):
                failures.append('docker')
            elif reason.startswith('no systemd'):
                failures.append('systemd')
            elif reason.startswith('no GPU'):
                failures.append('gpu')
            elif reason.startswith('invalid Qt preference'):
                failures.append('qt')
            else:
                failures.append('doctor')
    if code != 0 and not failures:
        failures.append('doctor')
    if len(gpus) != 1:
        failures.append('gpu')
    return (gpus[0] if len(gpus) == 1 else None), sorted(set(failures))


def probe():
    arch = platform.machine()
    blockers = environment_blockers(os.environ)
    if os.getenv('FUSION_QT', 'software') not in ('software', 'opengl'):
        blockers.append('qt')
    if arch != 'x86_64' or not Path('/etc/arch-release').exists():
        blockers.append('arch')
    if not os.getenv('DISPLAY'):
        blockers.append('display')
    if (os.geteuid() == 0 or os.getgid() == 0 or not owned_directory(HOME)
            or ':' in str(HOME) or str(HOME) != pwd.getpwuid(os.getuid()).pw_dir):
        blockers.append('account')
    if not Path('/usr/bin/pacman').is_file():
        blockers.append('pacman')
    try:
        sources(ROOT)
    except (ValueError, OSError):
        blockers.append('payload')
    state, gpu, ready, callback = 'unknown', None, False, 'unknown'
    if 'account' not in blockers and 'remote' not in blockers:
        package_info = query(['/usr/bin/pacman', '-Q', PACKAGE])
        package_seen = package_info[0] == 0
        managed = package_seen and 'payload' not in blockers and installed_ok(package_info)
        legacy = [Path('/usr/local/libexec/fusion-docker'), Path('/usr/local/share/fusion-docker')]
        leftovers = [Path(CLI), Path('/usr/lib/fusion-omarchy'), Path('/usr/share/fusion-omarchy')]
        desktop = desktop_issue(managed)
        if not package_seen and package_info != (1, ''):
            # A timeout or an unrecognized response is not proof of absence.
            blockers.append('pacman')
        elif (desktop == 'existing' or conflict(HOME, managed) or any(os.path.lexists(p) for p in legacy)
              or (not managed and (package_seen or any(os.path.lexists(p) for p in leftovers)))):
            blockers.append('existing')
            state = 'other'
        else:
            state = 'managed' if managed else 'fresh'
            if managed:
                ready = vendor_ready()
                if os.path.lexists(DATA/'run/container.alive') and not ready:
                    blockers.append('active')
                if os.path.lexists(DATA/'prefix/.fusion-docker/installed') and not ready:
                    blockers.append('incomplete')
        current = handler()
        if current == LOGIN:
            callback = 'ours' if managed and not desktop else 'unknown'
        elif current is not None:
            callback = 'other' if current else 'none'
        if desktop == 'handler' or current != (LOGIN if managed else ''):
            blockers.append('handler')
        if 'payload' not in blockers and state != 'other':
            gpu, failures = parse_doctor(*query(['/usr/bin/bash', str(ROOT/'host/fusion'), 'doctor'], 35))
            blockers.extend(failures)
    # Only fresh setup builds the host package. Do not require a compiler
    # to verify or resume a package whose installed contents already match.
    required = DEPS if state == 'managed' else DEPS + BUILD_DEPS
    code, names = query(['/usr/bin/pacman', '-T', *required])
    missing = sorted(set(names.splitlines()).intersection(required))
    if missing:
        blockers.append('packages')
    if (code, names) != (0, '') and not (code == 127 and missing and sorted(names.splitlines()) == missing):
        blockers.append('pacman')
    next_action = 'review_install' if state == 'fresh' else 'review_resume'
    if ready:
        next_action = 'verify_model'
    return dict(schema=1, ok=not blockers, architecture=arch, state=state, version=VERSION,
                next_action='stop' if blockers else next_action,
                gpu_request=gpu, handler=callback, vendor_ready=ready,
                missing_packages=missing, blockers=sorted(set(blockers)))


def confirm():
    if not sys.stdin.isatty() or not sys.stdout.isatty():
        raise ValueError('Use your own interactive terminal. No unattended installation.')
    print('Review README.md and NOTICE.md before proceeding. This is an unofficial setup.\n'
          'Uses the system Docker daemon, GPU, X11, host IPC and network. Creates private\n'
          'Wine data and ~/Fusion-Omarchy; registers an adskidmgr: browser handler.\n'
          'Downloads third-party software, fonts and Autodesk Fusion. Handle all terms,\n'
          'authorization and login prompts yourself. No automatic sign-in or add-ins.')
    if input('Type INSTALL to proceed, or press Enter to cancel: ') != 'INSTALL':
        raise ValueError('Cancelled. No installation requested.')


def perform(args):
    subprocess.run(args, check=True)


def apply(report, resume):
    if not report['ok'] or report['state'] != ('managed' if resume else 'fresh') or report.get('vendor_ready'):
        raise ValueError('Not eligible for this operation. Check --check and the README; do not overwrite an installation.')
    confirm()
    package = None if resume else build()
    if probe() != report:
        raise ValueError('Preflight changed. Stop and rerun --check.')
    if package:
        perform(['/usr/bin/sudo', '--', '/usr/bin/pacman', '-U', str(package)])
    if not installed_ok() or desktop_issue(True) or handler() != LOGIN:
        raise ValueError('Package or sign-in handler did not verify. Stop before starting Docker.')
    reserve()
    # The helper probes the selected GPU immediately before running the
    # installer with the same immutable image ID and graphics arguments.
    for action in ('__prepare', 'check-stopped', 'build', 'install'):
        perform([CLI, action])
    if not vendor_ready():
        raise ValueError(HINTS['incomplete'])
    print('Installation files verified. Run fusion-omarchy launch, sign in yourself and check a model.')


def main():
    parser = argparse.ArgumentParser(prog='install.sh', description=__doc__, allow_abbrev=False)
    group = parser.add_mutually_exclusive_group()
    for cmd, help_text in [('check', 'read-only local preflight (default)'), ('build', 'build an Arch package only'),
                           ('install', 'interactive fresh installation'), ('resume', 'resume an incomplete managed setup'),
                           ('verify', 'check the host, package, handler and vendor files without launching')]:
        group.add_argument('--'+cmd, action='store_const', const=cmd, dest='mode', help=help_text)
    parser.add_argument('--json', action='store_true', help='machine-readable check or verification')
    args = parser.parse_args()
    mode = args.mode or 'check'
    if args.json and mode not in ('check', 'verify'):
        parser.error('--json is only for --check and --verify')
    if mode == 'build':
        build()
        return 0
    try:
        report = probe()
    except (OSError, KeyError, ValueError, RuntimeError):
        # Keep check results machine-readable even on inaccessible filesystems.
        report = dict(schema=1, ok=False, architecture=platform.machine(), state='unknown',
                      version=VERSION, next_action='stop', gpu_request=None, handler='unknown',
                      vendor_ready=False, missing_packages=[], blockers=['probe'])
    if mode == 'verify' and not report['vendor_ready']:
        report['blockers'] = sorted(set(report['blockers']+['incomplete']))
        report['ok'] = False
        report['next_action'] = 'stop'
    if args.json:
        report['blocker_hints'] = {key: HINTS[key] for key in report['blockers']}
        print(json.dumps(report, sort_keys=True))
    else:
        print('Architecture:', report['architecture'], '| Installation:', report['state'],
              '| GPU request:', report['gpu_request'] or 'not established')
        print('Sign-in handler:', report['handler'], '| Vendor files verified:', report['vendor_ready'])
        print('Next action:', report['next_action'])
        if report['missing_packages']:
            print('Missing packages:', ' '.join(report['missing_packages']))
        for reason in report['blockers']:
            print(f'Blocked ({reason}):', HINTS[reason])
        if report['ok'] and mode in ('check', 'verify'):
            print('Checks passed. Sign-in and actual viewport rendering require a manual test.')
    if not report['ok']:
        return 1
    if mode in ('install', 'resume'):
        apply(report, mode == 'resume')
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except subprocess.CalledProcessError as exc:
        sys.exit(f'Stopped: {Path(exc.cmd[0]).name} failed (exit {exc.returncode}). See README recovery steps.')
    except (KeyboardInterrupt, EOFError):
        sys.exit('Stopped at user request. Check the current state before resuming.')
    except (ValueError, OSError, KeyError) as exc:
        sys.exit(str(exc) if isinstance(exc, ValueError) else 'Could not verify local account, paths or tools. Stop and inspect locally.')
