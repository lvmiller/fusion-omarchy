"""Offline checks for the complete installer decision, not only its individual probes."""
import os
from pathlib import Path
import runpy
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
probe = runpy.run_path(str(ROOT/'tools/setup.py'))['probe']


class Eligibility(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.data = self.home/'.local/share/fusion-omarchy'
        self.managed = False
        self.package_query = None
        self.handler = ''
        self.deps = (0, '')
        self.doctor = (0, 'GPU request: nvidia (test hint)')
        self.hardware = 'x86_64'
        self.arch = True
        self.calls = []
        self.env = {'HOME': str(self.home), 'DISPLAY': ':900', 'PATH': '/usr/bin'}

    def query(self, argv, *unused):
        self.calls.append(argv)
        if argv[:2] == ['/usr/bin/pacman', '-T']:
            return self.deps
        if argv == ['/usr/bin/pacman', '-Q', 'fusion-omarchy']:
            if self.package_query is not None:
                return self.package_query
            return (0, 'fusion-omarchy 0.1.0-1') if self.managed else (1, '')
        if argv == ['/usr/bin/xdg-mime', 'query', 'default', 'x-scheme-handler/adskidmgr']:
            return (0, self.handler) if self.handler is not None else (1, '')
        if argv == ['/usr/bin/bash', str(ROOT/'host/fusion'), 'doctor']:
            return self.doctor
        self.fail(f'Unexpected (possibly mutating) operation: {argv!r}')

    def check(self):
        # No call below may escape to an actual package, display or command.
        original = Path.exists
        def exists(path):
            if path == Path('/etc/arch-release'):
                return self.arch
            return original(path)
        with (patch.dict(probe.__globals__, HOME=self.home, DATA=self.data,
                         query=self.query, installed_ok=lambda *args: self.managed),
              patch.dict(os.environ, self.env, clear=True),
              patch('platform.machine', return_value=self.hardware),
              patch('pwd.getpwuid', return_value=type('Account', (), {'pw_dir': str(self.home)})),
              patch.object(Path, 'exists', exists)):
            return probe()

    def test_fresh_discrete_and_mesa(self):
        for stack in ['nvidia', 'mesa 0000:01:00.0']:
            self.doctor = (0, f'GPU request: {stack} (test hint)')
            result = self.check()
            self.assertTrue(result['ok'], result)
            self.assertEqual(result['next_action'], 'review_install')
            self.assertEqual((result['state'], result['gpu_request'], result['handler']), ('fresh', stack, 'none'))
            self.assertFalse(result['vendor_ready'])
            self.assertEqual(list(self.home.iterdir()), [])

    def test_machine_blockers_are_aggregated_without_disclosure(self):
        self.deps = (127, 'docker\nbase-devel\n')
        self.hardware = 'aarch64'
        self.handler = 'personal-app.desktop'
        self.doctor = (1, 'FAIL: no systemd user manager\nFAIL: no GPU selected\nFAIL: install Docker Engine')
        self.env['DISPLAY'] = ''
        result = self.check()
        self.assertFalse(result['ok'])
        self.assertEqual(result['missing_packages'], ['base-devel', 'docker'])
        self.assertEqual(result['blockers'], ['arch', 'display', 'docker', 'gpu', 'handler', 'packages', 'systemd'])
        self.assertEqual(result['next_action'], 'stop')
        self.assertNotIn('personal-app', repr(result))
        self.assertNotIn(str(self.home), repr(result))

    def test_build_tools_are_needed_only_for_a_fresh_package(self):
        def queried():
            self.calls.clear()
            result = self.check()
            deps, = (cmd[2:] for cmd in self.calls if cmd[:2] == ['/usr/bin/pacman', '-T'])
            return result, set(deps)

        self.deps = (127, 'base-devel\ngcc\npkgconf')
        report, fresh = queried()
        self.assertEqual(report['blockers'], ['packages'])
        self.assertEqual(report['missing_packages'], ['base-devel', 'gcc', 'pkgconf'])
        self.managed = True
        self.handler = 'fusion-omarchy-login.desktop'
        self.deps = (0, '')
        report, managed = queried()
        self.assertEqual(report['next_action'], 'review_resume')
        self.assertEqual(fresh - managed, {'base-devel', 'gcc', 'pkgconf'})
        self.assertTrue({'docker', 'docker-buildx', 'python', 'xorg-xauth'}.issubset(managed))
        self.deps = (127, 'docker')
        self.assertEqual(self.check()['blockers'], ['packages'])
        self.deps = (127, 'gcc')  # unrequested response must not be trusted
        self.assertEqual(self.check()['blockers'], ['pacman'])

    def test_no_install_for_old_setup_unknown_handler_or_root(self):
        self.handler = None
        self.assertIn('handler', self.check()['blockers'])
        self.handler = ''
        (self.home/'.local/share/fusion-docker').mkdir(parents=True)
        self.assertIn('existing', self.check()['blockers'])
        self.calls.clear()
        with patch('os.geteuid', return_value=0):
            self.assertIn('account', self.check()['blockers'])
        self.assertFalse(any('doctor' in args for args in self.calls))

    def test_interrupted_launch_or_stale_marker_cannot_resume(self):
        self.managed = True
        self.handler = 'fusion-omarchy-login.desktop'
        self.assertTrue(self.check()['ok'])
        self.assertEqual(self.check()['next_action'], 'review_resume')
        self.data.mkdir(mode=0o700, parents=True)
        (self.data/'.setup-owner').write_bytes(b'fusion-omarchy:1\n')
        (self.data/'run').mkdir(mode=0o700)
        active = self.data/'run/container.alive'
        active.touch()
        self.assertIn('active', self.check()['blockers'])
        active.unlink()
        self.assertTrue(self.check()['ok'])
        (self.data/'prefix/.fusion-docker').mkdir(parents=True)
        (self.data/'prefix/.fusion-docker/installed').touch()
        self.assertIn('incomplete', self.check()['blockers'])

    def test_complete_install_points_to_manual_verification(self):
        self.managed = True
        self.handler = 'fusion-omarchy-login.desktop'
        with patch.dict(probe.__globals__, vendor_ready=lambda: True):
            self.assertEqual(self.check()['next_action'], 'verify_model')

    def test_no_unknown_qt_mode_after_preflight(self):
        self.env['FUSION_QT'] = 'invalid'
        self.assertIn('qt', self.check()['blockers'])

    def test_desktop_ids_cannot_shadow_managed_entries(self):
        self.managed = True
        self.handler = 'fusion-omarchy-login.desktop'
        user = self.home/'user data'
        extra = self.home/'another system root'
        self.env.update(XDG_DATA_HOME=str(user), XDG_DATA_DIRS=f'{extra}:/usr/share')
        self.assertEqual(self.check()['next_action'], 'review_resume')
        for root in (user, extra):
            apps = root/'applications'
            apps.mkdir(parents=True)
            for name in ('fusion-omarchy.desktop', self.handler):
                with self.subTest(root=root.name, name=name):
                    entry = apps/name
                    entry.symlink_to('unavailable')
                    try:
                        report = self.check()
                        self.assertEqual(report['blockers'], ['existing'])
                        self.assertEqual(report['next_action'], 'stop')
                        self.assertNotEqual(report['handler'], 'ours')
                        self.assertTrue(entry.is_symlink())
                    finally:
                        entry.unlink()
        self.env['XDG_DATA_DIRS'] = str(extra)
        self.assertEqual(self.check()['blockers'], ['handler'])
        self.env['XDG_DATA_DIRS'] = ''
        self.assertEqual(self.check()['next_action'], 'review_resume')

    def test_remote_context_no_local_session_checks(self):
        self.env['DOCKER_HOST'] = 'tcp://example.invalid:2375'
        result = self.check()
        self.assertEqual(result['blockers'], ['remote'])
        self.assertEqual(result['state'], 'unknown')
        self.assertFalse(any('doctor' in args for args in self.calls))

    def test_complete_but_inconsistent_package_query_fails_closed(self):
        self.managed = True
        self.handler = 'fusion-omarchy-login.desktop'
        self.assertTrue(self.check()['ok'])
        self.deps = (-1, '')
        self.assertIn('pacman', self.check()['blockers'])

    def test_query_failure_is_not_an_absent_package(self):
        self.assertEqual(self.check()['next_action'], 'review_install')
        for response in [(-1, ''), (2, ''), (1, 'ambiguous result')]:
            with self.subTest(response=response):
                self.package_query = response
                result = self.check()
                self.assertIn('pacman', result['blockers'])
                self.assertEqual((result['state'], result['next_action']), ('unknown', 'stop'))
                self.assertNotIn('ambiguous result', repr(result))

    def test_unknown_dependency_results_stop_installation(self):
        for response in [(0, 'unexpected'), (127, 'docker\nunexpected'), (127, '')]:
            with self.subTest(response=response):
                self.deps = response
                result = self.check()
                self.assertIn('pacman', result['blockers'])
                self.assertEqual(result['next_action'], 'stop')
                self.assertNotIn('unexpected', repr(result))

    def test_interrupted_setup_requires_readable_settings(self):
        self.managed = True
        self.handler = 'fusion-omarchy-login.desktop'
        self.doctor = (1, 'FAIL: invalid Qt preference\nGPU request: nvidia (test hint)')
        result = self.check()
        self.assertEqual(result['blockers'], ['qt'])
        self.assertEqual(result['next_action'], 'stop')


if __name__ == '__main__':
    unittest.main()
