#!/usr/bin/python3
"""Desktop-user settings for Fusion Docker."""
import fcntl
import os
import stat
import sys
from contextlib import ExitStack, contextmanager
from xml.parsers import expat

PREFERENCES = {
    "gpu": ("auto", "mesa", "nvidia"),
    "qt": ("software", "opengl"),
}
DATA = (".local", "share", "fusion-omarchy")
RENDERERS = {"opengl": "VirtualDeviceGLCore", "dx11": "VirtualDeviceDx11"}
OPTIONS = "NMachineSpecificOptions.xml"
APP_DATA = ("drive_c", "users", "fusion", "AppData")
OPTIONS_DIR = ("Autodesk", "Neutron Platform", "Options")
TAG = r"""<driverOptionId((?:[^'">]|"[^"]*"|'[^']*')*)>"""
ATTRIBUTE = r"""[ \t\r\n]+([^\s=]+)[ \t\r\n]*=[ \t\r\n]*(['"])(.*?)\2"""


@contextmanager
def directory(parts, start=None, *, create=False):
    """Traverse one component at a time, without following any symlinks."""
    fd = os.open("/", os.O_RDONLY | os.O_DIRECTORY) if start is None else os.dup(start)
    try:
        for part in parts:
            if part in ("", ".", ".."):
                raise ValueError("invalid directory component")
            if create:
                try:
                    os.mkdir(part, 0o700, dir_fd=fd)
                except FileExistsError:
                    pass
            child = os.open(part, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=fd)
            os.close(fd)
            fd = child
        yield fd
    finally:
        os.close(fd)


def user_data(*, create=False):
    home = os.environ["HOME"]
    if not home.startswith("/"):
        raise ValueError("HOME must be an absolute directory")
    return directory((*home.strip("/").split("/"), *DATA), create=create)


def regular_file(fd, name, flags=os.O_RDONLY):
    file = os.open(name, flags | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600, dir_fd=fd)
    info = os.fstat(file)
    if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_nlink != 1:
        os.close(file)
        raise ValueError(f"{name} must be a regular file owned by the desktop user with one link")
    return file, info


def stage(fd, name, content, mode, *, backup=False):
    import uuid

    stem = f"{name}.bak" if backup else f".{name}.new"
    temp = f"{stem}.{uuid.uuid4().hex}"
    file = os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600, dir_fd=fd)
    try:
        with os.fdopen(file, "wb") as stream:
            stream.write(content)
            stream.flush()
            os.fchmod(stream.fileno(), mode)
            os.fsync(stream.fileno())
    except BaseException:
        os.unlink(temp, dir_fd=fd)
        raise
    return temp


def preference(kind, args):
    options = PREFERENCES[kind]
    name = f"{kind}.pref"
    env = f"FUSION_{kind.upper()}"
    if len(args) > 1 or (args and args[0] not in options):
        raise ValueError(f"usage: fusion-omarchy {kind} [{'|'.join(options)}]")
    if args:
        with user_data(create=True) as fd:
            temp = stage(fd, name, (args[0] + "\n").encode("ascii"), 0o600)
            try:
                os.replace(temp, name, src_dir_fd=fd, dst_dir_fd=fd)
            except OSError:
                os.unlink(temp, dir_fd=fd)
                raise
    elif env in os.environ:
        value = os.environ[env]
        if value not in options:
            raise ValueError(f"{env} must be {'|'.join(options)}")
        return value
    else:
        try:
            with user_data() as fd:
                file, _ = regular_file(fd, name)
                with os.fdopen(file, "rb") as stream:
                    content = stream.read(32)
        except FileNotFoundError:
            return options[0]
        values = {(option + "\n").encode("ascii"): option for option in options}
        if content not in values:
            raise ValueError(f"invalid {name}; use 'fusion-omarchy {kind}' with a valid mode")
        return values[content]


def update_xml(content, target):
    """Use the parser to locate the element and splice only its Value bytes."""
    import re

    encoding = {b"\xff\xfe": "utf-16-le", b"\xfe\xff": "utf-16-be"}.get(content[:2])
    if encoding is None:
        raise ValueError("expected UTF-16 with a byte order mark")
    parser = expat.ParserCreate(namespace_separator="}")
    path = []
    groups = 0
    drivers = []

    def start(tag, attributes):
        nonlocal groups
        path.append(tag)
        local = tag.rsplit("}", 1)[-1]
        if local == "BootstrapOptionsGroup":
            groups += 1
        if local == "driverOptionId":
            drivers.append((tuple(path), parser.CurrentByteIndex, attributes.get("Value")))

    def reject_doctype(*_):
        raise ValueError("DOCTYPE is unsupported")

    parser.StartElementHandler = start
    parser.EndElementHandler = lambda _: path.pop()
    parser.StartDoctypeDeclHandler = reject_doctype
    parser.Parse(content, True)
    expected = ("OptionGroups", "BootstrapOptionsGroup", "driverOptionId")
    if groups != 1 or len(drivers) != 1 or drivers[0][0] != expected:
        raise ValueError("missing or ambiguous BootstrapOptionsGroup/driverOptionId")
    _, offset, value = drivers[0]
    if value not in RENDERERS.values():
        raise ValueError("unsupported driverOptionId Value")
    tail = content[offset:].decode(encoding)
    tag = re.match(TAG, tail)
    if tag is None:
        raise ValueError("cannot locate driverOptionId start tag")
    attr = next((item for item in re.finditer(ATTRIBUTE, tag[1], re.DOTALL) if item[1] == "Value"), None)
    if attr is None or attr[3] != value:
        raise ValueError("expected a literal driverOptionId Value")
    if value == target:
        return content
    start_byte = offset + len(tail[:tag.start(1) + attr.start(3)].encode(encoding))
    end_byte = start_byte + len(value.encode(encoding))
    return content[:start_byte] + target.encode(encoding) + content[end_byte:]


def read_options(fd, copy, target):
    try:
        file, info = regular_file(fd, OPTIONS)
        with os.fdopen(file, "rb") as stream:
            content = stream.read()
        updated = update_xml(content, target)
    except (OSError, ValueError, expat.ExpatError) as error:
        raise ValueError(f"{copy}/{OPTIONS}: {error}") from error
    return info, content, updated


def replace_options(copies):
    staged = []
    replaced = []
    try:
        for fd, path, (info, content, updated) in copies:
            if updated != content:
                temp = stage(fd, OPTIONS, updated, stat.S_IMODE(info.st_mode))
                staged.append((fd, temp))
                backup = stage(fd, OPTIONS, content, 0o600, backup=True)
                os.fsync(fd)
                print(f"Backup: {path}/{backup}", flush=True)
        for fd, path, (info, _, _) in copies:
            current = os.stat(OPTIONS, dir_fd=fd, follow_symlinks=False)
            if (current.st_dev, current.st_ino, current.st_ctime_ns) != (
                info.st_dev, info.st_ino, info.st_ctime_ns
            ):
                raise ValueError(f"{path}/{OPTIONS} changed during validation")
        for fd, temp in staged:
            os.replace(temp, OPTIONS, src_dir_fd=fd, dst_dir_fd=fd)
            replaced.append(fd)
        for fd in replaced:
            os.fsync(fd)
    except BaseException:
        for fd, path, (info, content, _) in copies:
            if fd in replaced:
                try:
                    temp = stage(fd, OPTIONS, content, stat.S_IMODE(info.st_mode))
                    staged.append((fd, temp))
                    os.replace(temp, OPTIONS, src_dir_fd=fd, dst_dir_fd=fd)
                    os.fsync(fd)
                except OSError as error:
                    print(f"fusion: restore {path}/{OPTIONS} from the backup above: {error}",
                          file=sys.stderr)
        raise
    finally:
        for fd, temp in staged:
            try:
                os.unlink(temp, dir_fd=fd)
            except FileNotFoundError:
                pass


def renderer(args):
    import subprocess

    if len(args) != 1 or args[0] not in RENDERERS:
        raise ValueError("usage: fusion-omarchy renderer [opengl|dx11]")
    target = RENDERERS[args[0]]
    with ExitStack() as stack:
        try:
            data = stack.enter_context(user_data())
            prefix = stack.enter_context(directory(("prefix",), data))
            with directory((".fusion-docker",), prefix) as stamps:
                installed, receipt = regular_file(stamps, "installed")
                os.close(installed)
                if not receipt.st_size:
                    raise ValueError("empty installation record; run bash ./install.sh --check in the reviewed checkout")
        except FileNotFoundError as error:
            raise ValueError("prefix is not installed; run bash ./install.sh --check in the reviewed checkout") from error
        run = stack.enter_context(directory(("run",), data))
        lock, _ = regular_file(run, "session.lock", os.O_WRONLY | os.O_CREAT)
        stack.callback(os.close, lock)
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise ValueError("session lock is held; wait for the current Fusion operation") from error
        status = subprocess.run([
            "/usr/bin/sudo", "--", "/usr/lib/fusion-omarchy/fusion-dockerctl", "check-stopped"
        ], check=False)
        if status.returncode:
            raise ValueError("cannot confirm Fusion is stopped")
        app_data = stack.enter_context(directory(APP_DATA, prefix))
        copies = []
        for copy in ("Local", "Roaming"):
            dirs = (copy, *OPTIONS_DIR)
            fd = stack.enter_context(directory(dirs, app_data))
            path = os.path.join(os.environ["HOME"], *DATA, "prefix", *APP_DATA, *dirs)
            copies.append((fd, path, read_options(fd, copy, target)))
        replace_options(copies)
    print(f"Fusion modeling renderer: {args[0]}")
    return 0


def main():
    kind, *args = sys.argv[1:]
    if kind == "renderer":
        return renderer(args)
    if kind == "display":
        if args:
            raise ValueError("display preferences are read-only")
        # Validate both values before emitting the single launcher record.
        print(preference("qt", []), preference("gpu", []))
        return 0
    value = preference(kind, args)
    if value is not None:
        print(value)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, OSError) as error:
        print(f"fusion: {error}", file=sys.stderr)
        sys.exit(2)
