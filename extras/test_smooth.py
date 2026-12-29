"""Run with python3 -IB test_smooth.py. No Autodesk or desktop access."""
import ast
import json
from pathlib import Path
import runpy
import sys
from types import SimpleNamespace as NS
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
SOURCE = HERE / 'FusionSmooth' / 'FusionSmooth.py'
API = runpy.run_path(str(SOURCE)) if SOURCE.is_file() else {}
change = API.get('change', lambda *_: None)
choose = API.get('choose', lambda *_: None)
folder = r'C:\Program Files\Autodesk\webdeploy\production\dad436f0fa7ae4c40cb28318de703cf712be1dc7\API\InternalAddins\SystemModeler'


class Target:
    id = '7e8f9a0b-1c2d-4e4f-a6b7-c8d9e0f1a2b3'
    folder = folder
    author = 'Autodesk'
    name = 'SystemModeler'
    version = '1.2.0.29'
    location = 3
    isValid = isInternal = isAddIn = True
    isRunOnStartup = True

    def __init__(self, running=True, behavior='ok'):
        self.isRunning = running
        self.calls = []
        self.behavior = behavior

    def switch(self, value):
        self.calls.append(value)
        if self.behavior == 'reject':
            return False
        if self.behavior != 'ignore':
            self.isRunning = value
        if self.behavior == 'raise':
            raise ValueError('do not display API internals')
        if self.behavior == 'drift':
            self.isRunOnStartup = False
        if self.behavior == 'detach':
            self.isValid = False
        return True

    def stop(self):
        return self.switch(False)

    def run(self, waitForFinish):
        if waitForFinish is not False:
            raise AssertionError('cannot wait for an add-in to finish')
        return self.switch(True)


class Scripts:
    def __init__(self, *items):
        self.items = list(items)

    @property
    def count(self):
        return len(self.items)

    def item(self, index):
        return self.items[index]


class UI:
    def __init__(self, reply, callback=lambda: None):
        self.reply, self.callback = reply, callback
        self.messages, self.prompts = [], []

    def inputBox(self, text, title, default):
        self.prompts.append((text, title, default))
        self.callback()
        return self.reply

    def messageBox(self, text, title):
        self.messages.append(text)


def app(*items):
    return NS(scripts=Scripts(*items), documents=NS(count=0), version='2707.1.23')


class SmoothTests(unittest.TestCase):
    def test_stop_and_restart(self):
        modeler, other = Target(), Target()
        other.name, other.id, other.folder = 'Other', 'other-id', r'C:\Other'
        fusion = app(other, modeler)
        self.assertIs(change(fusion, True, False), False)
        self.assertIs(change(fusion, False, True), True)
        self.assertEqual(modeler.calls, [False, True])
        self.assertEqual(other.calls, [])
        self.assertTrue(modeler.isRunOnStartup)

    def test_reject_missing_ambiguous_and_conflicts(self):
        for reason in ('absent', 'duplicate', 'wrong-id', 'match-id-only', 'wrong-version', 'startup', 'unknown-running', 'wrong-name', 'not-internal', 'wrong-kind', 'wrong-author', 'user', 'not-valid', 'old-fusion', 'documents', 'similar-path', 'unknown-location'):
            with self.subTest(reason=reason):
                item, duplicate = Target(), Target()
                f = app(item)
                if reason == 'absent': f.scripts = Scripts()
                if reason == 'duplicate': f.scripts = Scripts(item, duplicate)
                if reason == 'wrong-id': item.id = item.id + '0'
                if reason == 'match-id-only':
                    duplicate.folder = r'C:\Other'
                    f.scripts = Scripts(item, duplicate)
                if reason == 'wrong-version': item.version = '1.2.0.30'
                if reason == 'startup': item.isRunOnStartup = False
                if reason == 'unknown-running': item.isRunning = 1
                if reason == 'wrong-name': item.name += ' Extra'
                if reason == 'not-internal': item.isInternal = False
                if reason == 'wrong-kind': item.isAddIn = False
                if reason == 'wrong-author': item.author = 'Unknown'
                if reason == 'user': item.folder = r'C:\Users\user\API\InternalAddins\SystemModeler'
                if reason == 'not-valid': item.isValid = False
                if reason == 'old-fusion': f.version = '2707.1.22'
                if reason == 'documents': f.documents.count = 1
                if reason == 'similar-path': item.folder += '2'
                if reason == 'unknown-location': item.location = 2
                with self.assertRaises(RuntimeError): change(f, True, False)
                self.assertEqual(item.calls + duplicate.calls, [])

    def test_ignore_case_and_normalize_guid(self):
        candidate = Target()
        candidate.folder = folder.upper().replace('\\', '/') + '/'
        candidate.id = '{' + candidate.id.upper() + '}'
        self.assertIs(change(app(candidate), True, False), False)

    def test_missing_ids_are_not_targets(self):
        modeler = Target()
        for other in (None, NS(id=None), NS(id=42), NS(id='')):
            self.assertIs(change(app(other, modeler), True, False), False)
            self.assertIs(change(app(modeler, other), False, True), True)
            with self.assertRaises(RuntimeError): change(app(other), True, False)

    def test_before_and_during_request(self):
        modeler = Target()
        f, ui = app(modeler), UI(('STOP', False))
        def fail(_):
            raise ValueError('sensitive internal detail')
        f.scripts.item = fail
        choose(f, ui)
        self.assertEqual((modeler.calls, ui.prompts), ([], []))
        self.assertNotIn('sensitive', ui.messages[-1])
        f, ui = app(modeler), UI(('STOP', False))
        def opens_document():
            f.documents.count = 1
            return modeler.switch(False)
        modeler.stop = opens_document
        choose(f, ui)
        self.assertEqual(modeler.calls, [False])
        self.assertIn('not confirmed', ui.messages[-1])

    def test_late_update_is_not_resubmitted(self):
        modeler = Target(False, 'ignore')
        ui = UI(('START', False))
        choose(app(modeler), ui)
        modeler.isRunning = True  # Fusion completed after the immediate read.
        self.assertIn('not confirmed', ui.messages[-1])
        self.assertIn('wait', ui.messages[-1].lower())
        self.assertEqual(modeler.calls, [True])

    def test_startup_recovery_and_home_guidance(self):
        modeler, ui = Target(behavior='drift'), UI(('STOP', False))
        choose(app(modeler), ui)
        self.assertIn('Run on Startup', ui.messages[-1])
        self.assertIn('re-enable', ui.messages[-1].lower())
        self.assertIn('Scripts and Add-Ins', ui.messages[-1])
        self.assertEqual(modeler.calls, [False])
        busy = app(Target())
        busy.documents.count = 1
        ui = UI(('', False))
        choose(busy, ui)
        self.assertIn('save and close', ui.messages[-1].lower())
        self.assertIn('Home', ui.messages[-1])
        self.assertFalse(ui.prompts)

    def test_invalid_or_stale_request(self):
        for old, new in ((True, True), (None, False), (True, 0), (False, True)):
            modeler = Target()
            with self.assertRaises(RuntimeError): change(app(modeler), old, new)
            self.assertEqual(modeler.calls, [])

    def test_never_resubmit_on_unconfirmed_result(self):
        for outcome in ('reject', 'ignore', 'raise', 'drift', 'detach'):
            for old in (True, False):
                with self.subTest(outcome=outcome, old=old):
                    modeler = Target(old, outcome)
                    with self.assertRaisesRegex(RuntimeError, 'Check System Modeler'):
                        change(app(modeler), old, not old)
                    self.assertEqual(modeler.calls, [not old])

    def test_cancel_wrong_or_empty_text(self):
        for reply in [('STOP', True), ('', False), ('START', False), ('stop now', False), ('yes', False)]:
            modeler, ui = Target(), UI(reply)
            choose(app(modeler), ui)
            self.assertEqual(modeler.calls, [])
            self.assertEqual(len(ui.prompts), 1)
            self.assertEqual(ui.prompts[0][-1], '')

    def test_entrypoint_and_warning(self):
        for old, answer in ((True, ' stop '), (False, 'START')):
            modeler, ui = Target(old), UI((answer, False))
            f = app(modeler)
            f.userInterface = ui
            fake = NS(core=NS(Application=NS(get=lambda: f)))
            with patch.dict(sys.modules, {'adsk': fake, 'adsk.core': fake.core}):
                API.get('run', lambda _: None)(None)
            self.assertEqual(modeler.calls, [not old])
            self.assertIn('visual scripting', ui.prompts[0][0].lower())
            self.assertIn('startup', ui.messages[-1].lower())
            self.assertIn('experimental', ui.prompts[0][0].lower())
            self.assertIn('Home', ui.prompts[0][0])
            self.assertIn('hitch', ui.prompts[0][0].lower())
            self.assertIn('now', ui.messages[-1].lower())
            if old:
                self.assertIn('START', ui.messages[-1])
                self.assertNotIn('stopped for this session', ui.messages[-1].lower())
            else:
                self.assertNotIn('stop it only', ui.prompts[0][0].lower())

    def test_recheck_after_prompt_and_mask_failure(self):
        for which in ('document', 'running', 'error'):
            modeler = Target(behavior='raise' if which == 'error' else 'ok')
            f = app(modeler)
            def mutate():
                if which == 'document': f.documents.count = 1
                if which == 'running': modeler.isRunning = False
            ui = UI(('STOP', False), mutate)
            choose(f, ui)
            self.assertEqual(modeler.calls, [False] if which == 'error' else [])
            self.assertTrue(ui.messages)
            self.assertNotIn('API internals', ui.messages[-1])

    def test_manual_only_no_writes(self):
        manifest = SOURCE.with_suffix('.manifest')
        self.assertTrue(manifest.is_file() and SOURCE.is_file())
        data = json.loads(manifest.read_bytes())
        self.assertEqual(data['type'], 'script')
        self.assertEqual(data['supportedOS'], 'windows')
        self.assertEqual(SOURCE.stem, SOURCE.parent.name)
        self.assertNotIn('runOnStartup', data)
        tree = ast.parse(SOURCE.read_bytes())
        for node in ast.walk(tree):
            if isinstance(node, ast.Attribute):
                self.assertNotIsInstance(node.ctx, ast.Store)
                self.assertNotIn(node.attr, {'unlink', 'edit', 'addExisting', 'executeTextCommand', 'close'})
            if isinstance(node, ast.Import): self.assertEqual([x.name for x in node.names], ['adsk.core'])
            self.assertNotIsInstance(node, ast.ImportFrom)


if __name__ == '__main__':
    unittest.main()
