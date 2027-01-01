# Embedded after the SDK's encoder.py and process_filter.py. The parent speaks
# only the display protocol on stdin/stdout. No other client handles may pass.
import errno
import os
from pathlib import Path
import re
import resource
import stat
import sys

os.closerange(3, max(map(int, os.listdir("/proc/self/fd"))) + 1)
resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
resource.setrlimit(resource.RLIMIT_FSIZE, (128 << 20, 128 << 20))
core, owner, smoke = sys.argv[1:]
args = ["bwrap", "--unshare-all", "--unshare-user", "--unshare-pid",
        "--unshare-net", "--disable-userns", "--die-with-parent", "--new-session",
        "--cap-drop", "ALL", "--clearenv", "--seccomp", str(process_filter()),
        "--size", str(64 << 20), "--tmpfs", "/tmp", "--perms", "0700",
        "--dir", "/tmp/run", "--dir", "/tmp/home"]


def snapshot(directory, name, target, limit):
    # Let Bubblewrap copy from the checked, open file. Neither replacing a
    # package between checks nor a link in the helper tree may add a mount.
    try:
        fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory)
    except OSError as error:
        if error.errno == errno.ELOOP:
            sys.exit("Refusing a linked launcher artifact")
        raise
    info = os.fstat(fd)
    if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1 or not 0 < info.st_size <= limit:
        sys.exit("Invalid isolated launcher artifact")
    os.set_inheritable(fd, True)
    args.extend(["--perms", "0400", "--ro-bind-data", str(fd), target])


def local_clock():
    # Copy one TZif file, including future DST rules. Resolve named TZ
    # overrides only under the installed database. Ignore arbitrary paths.
    system = Path("/etc/localtime")
    zone = os.environ.get("TSUKI_ZONE")
    paths = [system]
    if zone is not None:
        zone = zone.removeprefix(":") or "UTC"
        if re.fullmatch(r"[A-Za-z0-9_+./-]{1,128}", zone):
            base = Path("/usr/share/zoneinfo")
            paths.insert(0, base / zone)
    for path in paths:
        try:
            source = path.resolve(strict=True)
            if source != system and not source.is_relative_to("/usr/share/zoneinfo"):
                continue
            with source.open("rb", buffering=0) as file:
                info = os.fstat(file.fileno())
                if (not stat.S_ISREG(info.st_mode) or not 44 <= info.st_size <= 1 << 20
                        or os.pread(file.fileno(), 4, 0) != b"TZif"):
                    continue
                fd = os.dup(file.fileno())
                os.set_inheritable(fd, True)
                args.extend(["--perms", "0400", "--ro-bind-data", str(fd), "/etc/localtime"])
                return
        except (OSError, RuntimeError):
            continue


local_clock()
# Reuse the running trusted launcher, never an executable supplied by the UI.
launcher = os.open(f"/proc/{os.getppid()}/exe", os.O_RDONLY)
os.set_inheritable(launcher, True)
args += ["--perms", "0500", "--ro-bind-data", str(launcher), "/app/tsuki-launcher"]
flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
package = os.open(os.path.dirname(core), flags)
bindings = os.open(os.path.basename(core), flags, dir_fd=package)
snapshot(bindings, owner + ".rcc", "/app/scene.rcc", 64 << 20)

# Optional legacy Qt module: publisher.scene -> Publisher/Scene, case
# insensitive. Only the two matching files enter the private import tree.
parts = owner.split(".")[2:]
if len(parts) >= 2 and all(re.fullmatch("[a-z][a-z0-9]*", p) for p in parts):
    directory, target = package, "/app"
    for part in parts:
        names = [n for n in os.listdir(directory) if n.isascii() and n.lower() == part]
        if len(names) != 1:
            break
        directory = os.open(names[0], flags, dir_fd=directory)
        target += "/" + names[0]
    else:
        library = "lib" + "-".join(parts) + ".so"
        if {"qmldir", library}.issubset(os.listdir(directory)):
            snapshot(directory, "qmldir", target + "/qmldir", 16384)
            snapshot(directory, library, target + "/" + library, 32 << 20)

# Scope the display runtime to system Qt Quick modules, offscreen rendering,
# fonts and their ELF dependencies. No compositor, device or browser service.
cache = library_cache()
qt = cache["libQt6Core.so.6"].resolve(strict=True).parent / "qt6"
# libproxy uses a private RUNPATH for this QtNetwork dependency on Arch.
for path in (qt.parent / "libproxy").glob("libpxbackend-*.so*"):
    cache.setdefault(path.name, path)
plugins = qt / "plugins"
roots = ["libQt6Quick.so.6", "libQt6Svg.so.6",
         plugins / "platforms/libqoffscreen.so", plugins / "imageformats/libqsvg.so"]
if "libSDL3.so.0" in cache:
    roots.append("libSDL3.so.0")
for library in ["libqjpeg.so", "libqgif.so", "libqwebp.so"]:
    path = plugins / "imageformats" / library
    if path.is_file():
        roots.append(path)
for module in ["QtQml", "QtQuick", "QtCore", "QML"]:
    path = qt / "qml" / module
    if path.is_dir():
        args += ["--ro-bind", str(path), str(path)]
for module in ["QtCore", "QtQml", "QtQml/Models", "QtQml/WorkerScript", "QtQuick",
               "QtQuick/Controls", "QtQuick/Controls/impl", "QtQuick/Controls/Basic",
               "QtQuick/Controls/Basic/impl", "QtQuick/Templates", "QtQuick/Effects",
               "QtQuick/Dialogs", "QtQuick/Dialogs/quickimpl",
               "QtQuick/Layouts", "QtQuick/Window", "QtQuick/Shapes"]:
    roots.extend((qt / "qml" / module).glob("*.so"))
mounts = installed_libraries(roots, cache)
for path, source in mounts.items():
    if not path.is_relative_to(qt / "qml"):
        args += ["--ro-bind", str(source), str(path)]
for path in ["/lib64/ld-linux-x86-64.so.2", "/lib/ld-linux-aarch64.so.1",
             "/usr/lib/locale/C.utf8", "/usr/lib/locale/C.UTF-8",
             "/etc/fonts", "/usr/share/fonts", "/usr/share/fontconfig"]:
    if os.path.exists(path):
        args += ["--ro-bind", path, path]

env = {"HOME": "/tmp/home", "XDG_RUNTIME_DIR": "/tmp/run", "LANG": "C.UTF-8",
       "LD_LIBRARY_PATH": ":".join(sorted({str(p.parent) for p in mounts if not p.is_relative_to(qt)})),
       "STREAMING_CORE_SANDBOX": "on", "QT_QPA_PLATFORM": "offscreen",
       "QT_QUICK_BACKEND": "software", "QSG_RENDER_LOOP": "basic",
       "QML_IMPORT_PATH": f"/app:{qt}/qml", "QT_PLUGIN_PATH": str(plugins),
       "QT_QUICK_CONTROLS_STYLE": "Basic"}
if smoke == "1":
    env["QT_LOGGING_RULES"] = "default.info=true"
    env["QT_FORCE_STDERR_LOGGING"] = "1"
for key, value in env.items():
    args += ["--setenv", key, value]
args += ["--remount-ro", "/", "--chdir", "/app", "--", "/app/tsuki-launcher", "--isolated-scene"]
if smoke == "1":
    args.append("--smoke")
os.execv("/usr/bin/bwrap", args)
