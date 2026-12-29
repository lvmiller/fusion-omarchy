"""Exercise control flow without importing Autodesk or touching any preferences."""
import ast
import itertools
import json
import sys
from pathlib import Path
import runpy
import types
import unittest
from unittest.mock import patch

DIR = Path(__file__).parent / 'FusionTune'
SRC = DIR / 'FusionTune.py'
code = runpy.run_path(str(SRC)) if SRC.exists() else {}
apply = code.get('apply_profile', lambda *_: None)
choose = code.get('choose', lambda *_: None)


class Settings:
    graphicsPreset = 2
    isDynamic = True
    minimumFramesPerSecond = 35
    isAnimateViewTransitions = True
    isAntiAliasingEnabled = True
    isAmbientOcclusionEnabled = True
    isGroundShadowEnabled = True
    isGroundPlaneEnabled = True
    fail = ignore = None

    def __init__(self, values=(True, True, True)):
        self.isAnimateViewTransitions, self.isAmbientOcclusionEnabled, self.isGroundShadowEnabled = values
        self.writes = []

    @property
    def canvasEffects(self):
        return self

    def __setattr__(self, name, value):
        if name.startswith('is') and 'writes' in vars(self):
            self.writes.append(name)
            if self.ignore == name:
                return
            if self.fail == name:
                self.fail = None
                raise RuntimeError('simulated failure')
        super().__setattr__(name, value)

    def read(self):
        return self.isAnimateViewTransitions, self.isAmbientOcclusionEnabled, self.isGroundShadowEnabled


class UI:
    def __init__(self, answer, cancel=False):
        self.input = answer, cancel
        self.errors = []

    def inputBox(self, *args):
        return self.input

    def messageBox(self, *args):
        self.errors.append(args[0])


class Profile(unittest.TestCase):
    def test_transition_matrix(self):
        expected = {'Q': (False, True, True), 'L': (False, False, False), 'R': (True, True, True)}
        for values in itertools.product((False, True), repeat=3):
            for mode, target in expected.items():
                with self.subTest(source=values, mode=mode):
                    gp = Settings(values)
                    if values not in expected.values():
                        with self.assertRaises(RuntimeError):
                            apply(gp, mode)
                        self.assertEqual(gp.read(), values)
                        self.assertEqual(gp.writes, [])
                    else:
                        apply(gp, mode)
                        self.assertEqual(gp.read(), target)
                        self.assertEqual(len(gp.writes), sum(a != b for a, b in zip(values, target)))
                        self.assertTrue(gp.isDynamic and gp.isAntiAliasingEnabled and gp.isGroundPlaneEnabled)
                        self.assertEqual(gp.minimumFramesPerSecond, 35)

    def test_unknown_or_noncustom(self):
        for key, preset in [('X', 2), ('L', 0), ('L', 1), ('Q', 8)]:
            gp = Settings()
            gp.graphicsPreset = preset
            with self.assertRaises(RuntimeError):
                apply(gp, key)
            self.assertEqual(gp.writes, [])

    def test_rollback_and_no_silent_failure(self):
        for failure in ('ignore', 'fail'):
            for field in ('isAnimateViewTransitions', 'isAmbientOcclusionEnabled', 'isGroundShadowEnabled'):
                gp = Settings()
                setattr(gp, failure, field)
                with self.assertRaisesRegex(RuntimeError, 'restored'):
                    apply(gp, 'L')
                self.assertEqual(gp.read(), (True, True, True))

    def test_input_and_cancel(self):
        for answer, cancel in [('L', True), ('', False), ('invalid', False)]:
            gp = Settings()
            choose(gp, UI(answer, cancel))
            self.assertEqual(gp.writes, [])
        gp = Settings()
        for entry, target in [(' q ', (False, True, True)), ('l', (False, False, False)), ('R', (True, True, True))]:
            u = UI(entry)
            choose(gp, u)
            self.assertEqual(gp.read(), target)
            self.assertFalse(u.errors)

    def test_manifest_and_imports(self):
        self.assertTrue((DIR / 'FusionTune.manifest').is_file())
        data = json.loads((DIR / 'FusionTune.manifest').read_bytes())
        self.assertEqual(data['type'], 'script')
        self.assertFalse(data.get('runOnStartup'))
        tree = ast.parse(SRC.read_bytes())
        self.assertEqual([i.name for a in ast.walk(tree) if isinstance(a, ast.Import) for i in a.names], ['adsk.core'])
        self.assertFalse(any(isinstance(a, ast.ImportFrom) for a in ast.walk(tree)))
        self.assertIsNotNone(code.get('run'))

    def test_run_entry_and_rollback_warning(self):
        gp, ui = Settings(), UI('Q')
        app = types.SimpleNamespace(userInterface=ui, preferences=types.SimpleNamespace(graphicsPreferences=gp))
        adsk = types.ModuleType('adsk')
        adsk.core = types.ModuleType('adsk.core')
        adsk.core.Application = types.SimpleNamespace(get=lambda: app)
        with patch.dict(sys.modules, {'adsk': adsk, 'adsk.core': adsk.core}):
            code['run'](None)
            self.assertEqual(gp.read(), (False, True, True))
            self.assertFalse(ui.errors)

        class Fault(Settings):
            def __setattr__(self, name, value):
                if 'writes' in vars(self) and name == 'isAnimateViewTransitions' and value:
                    raise RuntimeError('rollback blocked')
                super().__setattr__(name, value)

        gp = Fault()
        gp.fail = 'isGroundShadowEnabled'
        with self.assertRaisesRegex(RuntimeError, 'Rollback not confirmed.*on, on, on'):
            apply(gp, 'L')
        self.assertEqual(gp.read(), (False, True, True))


if __name__ == '__main__':
    unittest.main()
