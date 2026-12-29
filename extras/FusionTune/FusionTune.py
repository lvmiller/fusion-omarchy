"""Manual Fusion script. Changes three graphics preferences, never a document."""

TITLE = 'Fusion Tune'
# (animated view transitions, ambient occlusion, ground shadow)
PROFILES = {'Q': (False, True, True), 'L': (False, False, False), 'R': (True, True, True)}
PROMPT = ('Choose a graphics profile for all designs. These settings may persist.\n\n'
          'Q   Quick views: instant views, both shading effects on.\n'
          'L   Lean: instant views, ambient occlusion and ground shadow off.\n'
          'R   Restore: transitions and both shading effects on.\n\n'
          'Enter Q, L or R. Cancel leaves settings alone.')


def apply_profile(gp, key):
    """Use only the tested Custom combinations. Roll back partial writes."""
    if key not in PROFILES:
        raise RuntimeError('Unknown choice. No change made.')
    if int(gp.graphicsPreset) != 2:  # GraphicsPresets.CustomGraphicsPreset
        raise RuntimeError('A Custom graphics preset is required. No change made.')
    effects = gp.canvasEffects
    fields = ((gp, 'isAnimateViewTransitions'), (effects, 'isAmbientOcclusionEnabled'),
              (effects, 'isGroundShadowEnabled'))

    def read():
        values = tuple(getattr(obj, name) for obj, name in fields)
        if not all(type(item) is bool for item in values):
            raise RuntimeError('Cannot read graphics preferences reliably.')
        return values

    before = read()
    if before not in PROFILES.values():
        raise RuntimeError('Your settings differ from all three profiles. No change made.')
    after = PROFILES[key]
    try:
        for (obj, name), old, new in zip(fields, before, after):
            if old != new:
                setattr(obj, name, new)
        if read() != after:
            raise RuntimeError('Profile did not apply.')
    except Exception as error:
        for (obj, name), old in reversed(list(zip(fields, before))):
            try:
                if getattr(obj, name) != old:
                    setattr(obj, name, old)
            except Exception:
                continue  # Still try the other fields and verify all three below.
        try:
            recovered = read() == before
        except Exception:
            recovered = False
        if recovered:
            raise RuntimeError('Change failed. Previous settings restored.') from error
        flags = ', '.join('on' if v else 'off' for v in before)
        raise RuntimeError('Rollback not confirmed. Check transitions, ambient occlusion '
                           'and ground shadow. Previous settings, in order: ' + flags) from error


def choose(gp, ui):
    text, cancelled = ui.inputBox(PROMPT, TITLE, '')
    if cancelled or not text.strip():
        return
    try:
        apply_profile(gp, text.strip().upper())
    except RuntimeError as error:
        ui.messageBox(str(error), TITLE)


def run(context):
    import adsk.core
    app = adsk.core.Application.get()
    choose(app.preferences.graphicsPreferences, app.userInterface)
