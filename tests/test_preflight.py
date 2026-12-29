"""Exercise eligibility without a live desktop, Docker or account."""
import os
from pathlib import Path
import runpy
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / 'tools' / 'setup.py'
mod = runpy.run_path(str(SCRIPT)) if SCRIPT.is_file() else {}


class PreflightTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.data = self.home / '.local/share/fusion-omarchy'
        self.stamp = self.data / 'prefix/.fusion-docker/installed'
        self.prod = self.data / 'prefix/drive_c/Program Files/Autodesk/webdeploy/production'
        self.exchange = self.home / 'Fusion-Omarchy'

    def test_independent_preconditions(self):
        for path in (self.data, self.exchange, self.home/'.local/share/fusion-docker',
                     self.home/'.local/bin/fusion', self.home/'.local/share/applications/fusion-adskidmgr.desktop'):
            with self.subTest(path=path):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.symlink_to(self.home/'absent')
                self.assertTrue(mod['conflict'](self.home, False))
                self.assertTrue(path.is_symlink())
                path.unlink()
        self.assertFalse(mod['conflict'](self.home, False))
        self.exchange.mkdir()
        (self.exchange/'keep').write_bytes(b'data')
        self.assertTrue(mod['conflict'](self.home, True))
        self.assertEqual((self.exchange/'keep').read_bytes(), b'data')

    def test_completion_needs_actual_files_not_just_stamp(self):
        fn = mod['vendor_ready']
        with patch.dict(fn.__globals__, DATA=self.data):
            self.assertFalse(fn())
            self.stamp.parent.mkdir(parents=True)
            self.stamp.write_text('installed')
            self.assertFalse(fn())
            files = ['launch/FusionLauncher.exe', 'launch/FusionLauncher.exe.ini',
                     'app/Fusion360.exe', 'sso/Autodesk Identity Manager/AdskIdentityManager.exe']
            for name in files:
                self.assertFalse(fn())
                f = self.prod/name
                f.parent.mkdir(parents=True, exist_ok=True)
                f.write_text('synthetic')
            self.assertTrue(fn())
            f.unlink()
            f.symlink_to(self.stamp)
            self.assertFalse(fn())
            f.unlink()
            f.touch()
            self.assertFalse(fn())
            f.write_text('synthetic')
            (self.prod/files[1]).rename(self.prod/'app/FusionLauncher.exe.ini')
            self.assertFalse(fn())

    def test_only_this_install_can_resume(self):
        reserve = mod['reserve']
        with patch.dict(reserve.__globals__, HOME=self.home, DATA=self.data):
            self.data.mkdir(parents=True)
            with self.assertRaises(ValueError):
                reserve()
            self.data.rmdir()
            reserve()
            self.exchange.mkdir()
            self.assertFalse(mod['conflict'](self.home, True))
            self.assertTrue(mod['conflict'](self.home, False))
            alias = self.home/'marker-copy'
            alias.hardlink_to(self.data/'.setup-owner')
            self.assertTrue(mod['conflict'](self.home, True))
            alias.unlink()
            reserve()
            self.data.chmod(0o755)
            self.assertTrue(mod['conflict'](self.home, True))
            self.data.chmod(0o700)
            (self.data/'prefix').symlink_to(self.home/'another-prefix')
            self.assertTrue(mod['conflict'](self.home, True))

    def test_doctor_translation_does_not_disclose_output(self):
        success = 'System: test\nGPU request: mesa 0000:04:00.0 (run fusion-omarchy diag)\n'
        fn = mod['parse_doctor']
        self.assertEqual(fn(0, success), ('mesa 0000:04:00.0', []))
        self.assertEqual(fn(0, 'GPU request: nvidia (test)\n'), ('nvidia', []))
        for text in ['FAIL: DISPLAY must be local', 'FAIL: no local X socket',
                     'FAIL: cannot connect to X', 'FAIL: authenticated X session']:
            self.assertEqual(fn(1, success+text), ('mesa 0000:04:00.0', ['display']))
        self.assertIn('doctor', fn(1, success+'unexplained private output')[1])
        self.assertIn('gpu', fn(0, 'GPU request: secret (unknown)')[1])
        self.assertIn('gpu', fn(1, 'FAIL: no GPU selected')[1])
        self.assertIn('docker', fn(1, 'FAIL: install Docker Engine')[1])
        self.assertIn('systemd', fn(1, 'FAIL: no systemd user manager')[1])
        self.assertNotIn('private', repr(fn(1, 'FAIL: unknown private data')))
        self.assertNotIn('private', repr(fn(0, 'GPU request: nvidia private (test)')))

    def test_no_remote_docker_or_forwarding(self):
        fn = mod['environment_blockers']
        for clean in ({}, {'DOCKER_CONTEXT':'default'}, {'DOCKER_HOST':'unix:///var/run/docker.sock'}):
            self.assertEqual(fn(clean), [])
        for key in ('DOCKER_HOST', 'DOCKER_CONTEXT', 'SSH_TTY', 'SSH_CONNECTION', 'DOCKER_TLS_VERIFY'):
            self.assertTrue(fn({key: 'secret'}))
            self.assertNotIn('secret', repr(fn({key:'secret'})))

    def test_path_inventory_closed_and_content_pinned(self):
        paths = mod['sources'](ROOT)
        self.assertIn('LICENSE', paths)
        self.assertIn('host/fusion-dockerctl', paths)
        self.assertIn('extras/FusionTune/FusionTune.py', paths)
        self.assertNotIn('tests/test_setup.py', paths)
        self.assertNotIn('install.sh', paths)
        for name in [*paths, 'payload.sha256', 'PKGBUILD']:
            dest = self.home / name
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes((ROOT/name).read_bytes())
        self.assertEqual(mod['sources'](self.home), paths)
        ctl = self.home/'host/fusion-dockerctl'
        ctl.write_bytes(ctl.read_bytes()+b'\n')
        with self.assertRaises(ValueError):
            mod['sources'](self.home)
        ctl.unlink()
        ctl.symlink_to(ROOT/'host/fusion-dockerctl')
        with self.assertRaises(ValueError):
            mod['sources'](self.home)

    def test_installed_desktop_files_match_the_reviewed_templates(self):
        fn = mod['installed_ok']
        cli = '/usr/bin/fusion-omarchy'
        files = {cli: 'host/fusion', '/usr/lib/fusion-omarchy/fusion-dockerctl': 'host/fusion-dockerctl',
                 '/usr/lib/fusion-omarchy/fusion-settings.py': 'host/fusion-settings.py',
                 '/usr/share/applications/fusion-omarchy.desktop': 'host/fusion-docker.desktop.in',
                 '/usr/share/applications/fusion-omarchy-login.desktop': 'host/fusion-adskidmgr.desktop.in'}
        for name in mod['PAYLOAD']:
            if name.startswith('container/'):
                files['/usr/share/fusion-omarchy/build/'+name.removeprefix('container/')] = name

        def installed(path):
            return self.home/str(path).lstrip('/')

        for path, source in files.items():
            dest = installed(path)
            dest.parent.mkdir(parents=True, exist_ok=True)
            original = (ROOT/source).read_bytes()
            dest.write_bytes(original.replace(b'@BIN@', cli.encode()) if path.endswith('.desktop') else original)
            dest.chmod(0o644)
        original_stat = Path.stat

        def root_owned(path, **kwargs):
            info = original_stat(path, **kwargs)
            return os.stat_result((*info[:4], 0, *info[5:]))

        with patch.dict(fn.__globals__, Path=installed, query=lambda args: (0, '')), patch.object(Path, 'stat', root_owned):
            package = (0, 'fusion-omarchy 0.1.0-1')
            self.assertTrue(fn(package))
            for path in files:
                if path.endswith('.desktop'):
                    entry = installed(path)
                    expected = entry.read_bytes()
                    entry.write_bytes(expected.replace(cli.encode(), b'/usr/bin/false'))
                    self.assertFalse(fn(package), 'accepted mismatched desktop command')
                    entry.write_bytes(expected)
            self.assertTrue(fn(package))


if __name__ == '__main__':
    unittest.main()
