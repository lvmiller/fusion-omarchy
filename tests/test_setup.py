"""The preflight never requires root or creates a file in the target account."""
import contextlib
import io
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / 'tools' / 'setup.py'
mod = runpy.run_path(str(SCRIPT)) if SCRIPT.is_file() else {}


class SetupTests(unittest.TestCase):
    def test_headless_cli_has_machine_readable_failure(self):
        with tempfile.TemporaryDirectory() as temp:
            home = Path(temp) / 'empty'
            home.mkdir()
            result = subprocess.run(['bash', 'install.sh', '--check', '--json'], cwd=ROOT,
                                    env={'HOME': str(home), 'PATH': '/usr/bin'}, capture_output=True,
                                    text=True, timeout=15)
            self.assertEqual(result.returncode, 1, result.stderr)
            report = json.loads(result.stdout)
            self.assertEqual(report['schema'], 1)
            self.assertFalse(report['ok'])
            self.assertIn('display', report['blockers'])
            self.assertNotIn(str(home), result.stdout)
            self.assertEqual(set(report.get('blocker_hints', {})), set(report['blockers']))
            self.assertEqual(report['blocker_hints']['display'], mod['HINTS']['display'])
            self.assertEqual(list(home.iterdir()), [])

    def test_bad_arguments_never_trigger_install(self):
        for args in [['--install', '--json'], ['--yes'], ['--check', '--install'], ['--resume', '--force']]:
            result = subprocess.run(['bash', 'install.sh', *args], cwd=ROOT,
                                    env={'PATH': '/usr/bin', 'HOME': '/home/trial'}, capture_output=True)
            self.assertEqual(result.returncode, 2)
            self.assertIn(b'usage:', result.stderr.lower())

    def test_refuse_untrusted_payload(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            (root/'host').mkdir()
            (root/'host'/'fusion').write_text('test')
            for row in ['x  host/fusion', 'a'*64+'  ../bad', 'a'*64+'  host/fusion', 'a'*64+'  /data']:
                (root/'payload.sha256').write_text(row+'\n')
                with self.assertRaises(ValueError):
                    mod['sources'](root)

    def test_install_uses_only_approved_order_and_stops_on_failure(self):
        api = mod['apply']
        good = dict(ok=True, state='fresh')
        package = Path('/fixture/fusion-omarchy-0.1.0-1-x86_64.pkg.tar.zst')
        privileged = ['/usr/bin/sudo', '--', '/usr/bin/pacman', '-U', str(package)]
        cli = '/usr/bin/fusion-omarchy'
        # The privileged install path already checks the graphics stack on
        # the exact resolved image. Do not start an extra diagnostic container.
        ops = [privileged, [cli, '__prepare'], [cli, 'check-stopped'], [cli, 'build'], [cli, 'install']]
        for fail in range(len(ops)+1):
            seen = []
            def run(args):
                seen.append(args)
                if len(seen)-1 == fail:
                    raise subprocess.CalledProcessError(10, args)
            with patch.dict(api.__globals__, build=lambda: package, perform=run, reserve=lambda: None,
                            probe=lambda: good,
                            installed_ok=lambda: True, vendor_ready=lambda: True,
                            handler=lambda: 'fusion-omarchy-login.desktop', confirm=lambda: None):
                with contextlib.redirect_stdout(io.StringIO()):
                    if fail < len(ops):
                        with self.assertRaises(subprocess.CalledProcessError):
                            api(good, False)
                    else:
                        api(good, False)
                self.assertEqual(seen, ops[:fail+1])

    def test_fresh_vs_resume_no_overwrite(self):
        api = mod['apply']
        calls = []
        with patch.dict(api.__globals__, perform=calls.append, build=lambda: self.fail('unexpected rebuild'),
                        reserve=lambda: None, probe=lambda: dict(ok=True, state='managed'),
                        confirm=lambda: None, installed_ok=lambda: True, vendor_ready=lambda: True,
                        handler=lambda: 'fusion-omarchy-login.desktop'):
            for state, resume in [('managed', False), ('fresh', True), ('other', True), ('other', False)]:
                with self.assertRaises(ValueError):
                    api(dict(ok=True, state=state), resume)
            with self.assertRaises(ValueError):
                api(dict(ok=False, state='fresh'), False)
            self.assertEqual(calls, [])
            with contextlib.redirect_stdout(io.StringIO()):
                api(dict(ok=True, state='managed'), True)
            self.assertEqual([a[-1] for a in calls], ['__prepare', 'check-stopped', 'build', 'install'])

    def test_handler_mismatch_or_incomplete_vendor_is_not_success(self):
        api = mod['apply']
        for installed, login, vendor, expected in [(False, True, True, 0), (True, False, True, 0), (True, True, False, 4)]:
            calls = []
            with patch.dict(api.__globals__, perform=calls.append, installed_ok=lambda: installed,
                            reserve=lambda: None, probe=lambda: dict(ok=True, state='managed'),
                            handler=lambda: 'fusion-omarchy-login.desktop' if login else '',
                            vendor_ready=lambda: vendor, confirm=lambda: None):
                with self.assertRaises(ValueError):
                    api(dict(ok=True, state='managed'), True)
                self.assertEqual(len(calls), expected)

    def test_noninteractive_approval_is_refused(self):
        with patch.object(sys, 'stdin', io.StringIO('INSTALL\n')):
            with self.assertRaises(ValueError):
                mod['confirm']()

    def test_same_name_desktop_added_during_package_install_stops_before_setup(self):
        api = mod['apply']
        good = dict(ok=True, state='fresh')
        seen = []
        with tempfile.TemporaryDirectory() as tmp:
            def perform(args):
                seen.append(args)
                if len(seen) == 1:
                    entry = Path(tmp)/'applications/fusion-omarchy-login.desktop'
                    entry.parent.mkdir()
                    entry.write_text('Other desktop')
            with patch.dict(os.environ, XDG_DATA_DIRS=f'{tmp}:/usr/share'), patch.dict(
                    api.__globals__, perform=perform, confirm=lambda: None, probe=lambda: good,
                    build=lambda: Path('/fixture/package'), installed_ok=lambda: True,
                    handler=lambda: 'fusion-omarchy-login.desktop',
                    reserve=lambda: self.fail('reserved data despite a new desktop conflict')):
                with self.assertRaisesRegex(ValueError, 'handler'):
                    api(good, False)
            self.assertEqual(seen, [['/usr/bin/sudo', '--', '/usr/bin/pacman', '-U', '/fixture/package']])

    def test_changes_during_build_stop_before_pacman(self):
        fn = mod['apply']
        good = dict(ok=True, state='fresh', gpu_request='nvidia')
        for change in [dict(ok=False), dict(state='managed'), dict(gpu_request='mesa 0000:00:02.0')]:
            with patch.dict(fn.__globals__, perform=lambda _: self.fail('unexpected command'),
                            confirm=lambda: None, probe=lambda: {**good, **change},
                            build=lambda: Path('/test/package')):
                with self.assertRaises(ValueError):
                    fn(good, False)


if __name__ == '__main__':
    unittest.main()
