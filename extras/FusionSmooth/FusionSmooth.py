"""Manual, session-only control of the identified Fusion visual scripting add-in."""

TITLE = 'Fusion Smooth'
PRODUCT = '2707.1.23'
IDENTIFIER = '7e8f9a0b-1c2d-4e4f-a6b7-c8d9e0f1a2b3'
FOLDER = ('c:/program files/autodesk/webdeploy/production/'
          'dad436f0fa7ae4c40cb28318de703cf712be1dc7/api/internaladdins/systemmodeler')
UNCONFIRMED = ('Change not confirmed. Wait for Fusion to settle. Do not repeat the request. '
               'Check System Modeler in Scripts and Add-Ins. If this test changed Run on '
               'Startup, re-enable it there. Use Run there to restore visual scripting if stopped.')


class Refusal(RuntimeError):
    """A short message that is safe to show without exposing API details."""


def inspect_target(app):
    if app.version != PRODUCT:
        raise Refusal('This script requires Fusion ' + PRODUCT + '. No change made.')
    if app.documents.count != 0:
        raise Refusal('Save and close all documents, then return to Home. No change made.')
    scripts = app.scripts
    matches = []
    for i in range(scripts.count):
        item = scripts.item(i)
        entry_id = None if item is None else item.id
        if isinstance(entry_id, str) and entry_id.lower() in (IDENTIFIER, '{' + IDENTIFIER + '}'):
            matches.append(item)
    if len(matches) != 1:
        raise Refusal('No unique System Modeler add-in found. No change made.')
    item = matches[0]
    if not (item.isValid is True and item.isInternal is True and item.isAddIn is True
            and int(item.location) == 3 and item.name == 'SystemModeler'
            and item.author == 'Autodesk' and item.version == '1.2.0.29'
            and item.folder.replace('\\', '/').rstrip('/').lower() == FOLDER
            and item.isRunOnStartup is True):
        raise Refusal('System Modeler identity or startup setting differs. No change made.')
    running = item.isRunning
    if type(running) is not bool:
        raise Refusal('Cannot verify System Modeler state. No change made.')
    return item, running


def change(app, expected, requested):
    """One request, followed by a fresh lookup. Never write startup preferences."""
    if type(expected) is not bool or type(requested) is not bool or expected == requested:
        raise Refusal('Invalid action. No change made.')
    item, before = inspect_target(app)
    if before != expected or app.documents.count != 0:
        raise Refusal('Fusion state changed. No change made.')
    try:
        accepted = item.run(False) if requested else item.stop()
        _, after = inspect_target(app)
        if accepted is not True or after != requested:
            raise Refusal(UNCONFIRMED)
    except Exception as error:
        raise Refusal(UNCONFIRMED) from error
    return after


def choose(app, ui):
    try:
        _, running = inspect_target(app)
        action = 'STOP' if running else 'START'
        detail = ('System Modeler provides visual scripting. Stop it only if you do not '
                  'use it and have no graph work in progress.' if running else
                  'Restart System Modeler to restore visual scripting.')
        prompt = ('Experimental test for the recurring viewport hitch. Run from Home.\n\n'
                  + detail + '\n\nType ' + action + ' to ' + action.lower() + ' the add-in. '
                  'This script does not change Run on Startup. Cancel makes no change.')
        text, cancelled = ui.inputBox(prompt, TITLE, '')
        if cancelled or not text.strip():
            return
        if text.strip().upper() != action:
            raise Refusal('Expected ' + action + '. No change made.')
        active = change(app, running, not running)
        state = 'running' if active else 'stopped'
        message = 'Fusion reports System Modeler ' + state + ' now. Run on Startup is still enabled.'
        if not active:
            message += ' To undo, run Fusion Smooth again from Home and type START.'
    except Refusal as error:
        message = str(error)
    except Exception:
        message = 'Cannot verify the Fusion API. Check System Modeler in Scripts and Add-Ins.'
    ui.messageBox(message, TITLE)


def run(context):
    import adsk.core
    app = adsk.core.Application.get()
    choose(app, app.userInterface)
