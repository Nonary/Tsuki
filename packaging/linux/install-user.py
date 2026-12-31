#!/usr/bin/env python3
"""Install or remove a native Tsuki build for the current desktop user."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import shlex
import shutil
import sys
import tempfile


OWNER = "tsuki-user-install-v1"


def digest(path: Path) -> str:
    value = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            value.update(block)
    return value.hexdigest()


def inventory(root: Path) -> dict[str, str]:
    files: dict[str, str] = {}
    for path in sorted(root.rglob("*")):
        if path.is_symlink():
            target = os.readlink(path)
            if Path(target).is_absolute() or os.path.commonpath((str(root.resolve()), str(path.resolve()))) != str(root.resolve()):
                raise ValueError(f"unsafe symbolic link in install tree: {path.relative_to(root)}")
            files[path.relative_to(root).as_posix()] = f"link:{target}"
        elif path.is_file() and path.relative_to(root).as_posix() != "INSTALL.json":
            files[path.relative_to(root).as_posix()] = digest(path)
    return files


def desktop_quote(value: str) -> str:
    value = value.replace("%", "%%")
    for character in ("\\", '"', "`", "$"):
        value = value.replace(character, "\\" + character)
    return f'"{value}"'


def desktop_entry(launcher: Path) -> str:
    return "\n".join(
        (
            "[Desktop Entry]",
            "Type=Application",
            "Name=Tsuki",
            "GenericName=Game Streaming Client",
            "Comment=Stream from a paired host",
            f"Exec={desktop_quote(str(launcher))}",
            "Icon=applications-games",
            "Terminal=false",
            "StartupNotify=true",
            "StartupWMClass=tsuki-launcher",
            "Categories=Game;Network;",
            "Keywords=Tsuki;streaming;",
            "",
        )
    )


def paths() -> tuple[Path, Path, Path, Path]:
    home = Path.home().resolve()
    data_home = Path(os.environ.get("XDG_DATA_HOME", home / ".local/share")).expanduser()
    if not data_home.is_absolute():
        data_home = home / data_home
    install_dir = home / ".local/opt/tsuki"
    bin_dir = home / ".local/bin"
    desktop = data_home / "applications/tsuki.desktop"
    return home, install_dir, bin_dir, desktop


def copy_build(source: Path, destination: Path) -> None:
    for name in ("tsuki", "tsuki-launcher"):
        built = source / name
        if built.is_symlink() or not built.is_file() or not os.access(built, os.X_OK):
            raise ValueError(f"build directory must contain an executable {name}")
        shutil.copy2(built, destination / name)

    for name in ("qt", "core-plugins"):
        runtime = source / name
        if not runtime.exists() and not runtime.is_symlink():
            continue
        if runtime.is_symlink() or not runtime.is_dir():
            raise ValueError(f"invalid runtime directory: {name}")
        for path in runtime.rglob("*"):
            if path.is_symlink():
                target = os.readlink(path)
                if Path(target).is_absolute() or os.path.commonpath((str(runtime.resolve()), str(path.resolve()))) != str(runtime.resolve()):
                    raise ValueError(f"unsafe symbolic link in runtime directory: {path.relative_to(source)}")
        shutil.copytree(runtime, destination / name, copy_function=shutil.copy2, symlinks=True)

    qt_conf = source / "qt.conf"
    if qt_conf.exists() or qt_conf.is_symlink():
        if qt_conf.is_symlink() or not qt_conf.is_file():
            raise ValueError("invalid qt.conf")
        shutil.copy2(qt_conf, destination / "qt.conf")


def write_executable(path: Path, content: str) -> None:
    descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o755)
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
            stream.write(content)
        path.chmod(0o755)
    except Exception:
        path.unlink(missing_ok=True)
        raise


def launcher_script() -> str:
    return """#!/usr/bin/env bash
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
export __NV_DISABLE_EXPLICIT_SYNC="${__NV_DISABLE_EXPLICIT_SYNC:-1}"
unset QML2_IMPORT_PATH QT_QPA_PLATFORM_PLUGIN_PATH
if [[ -d "$here/qt/lib" ]]; then
  export LD_LIBRARY_PATH="$here/qt/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  export QT_PLUGIN_PATH="$here/qt/plugins" QML_IMPORT_PATH="$here/qt/qml"
fi
exec "$here/tsuki-launcher" "$@"
"""


def command_scripts(install_dir: Path) -> dict[str, str]:
    backend = install_dir / "tsuki"
    launcher = install_dir / "run-tsuki"
    return {
        "tsuki": "#!/usr/bin/env bash\nset -euo pipefail\n"
        f"export __NV_DISABLE_EXPLICIT_SYNC=\"${{__NV_DISABLE_EXPLICIT_SYNC:-1}}\"\nexec {shlex.quote(str(backend))} \"$@\"\n",
        "tsuki-launcher": "#!/usr/bin/env bash\nset -euo pipefail\n"
        f"exec {shlex.quote(str(launcher))} \"$@\"\n",
    }


def install(source_arg: Path) -> None:
    if os.geteuid() == 0:
        raise ValueError("run this installer as the desktop user, not as root")
    if source_arg.is_symlink() or not source_arg.is_dir():
        raise ValueError("build directory must be an ordinary directory")
    source = source_arg.resolve(strict=True)
    home, install_dir, bin_dir, desktop = paths()
    if os.path.commonpath((str(home), str(desktop.parent.resolve()))) != str(home):
        raise ValueError("XDG_DATA_HOME must be inside the current user's home")
    targets = (install_dir, bin_dir / "tsuki", bin_dir / "tsuki-launcher", desktop)
    if any(path.exists() or path.is_symlink() for path in targets):
        raise ValueError("an install path already exists; remove it or choose another user account")

    install_dir.parent.mkdir(parents=True, exist_ok=True)
    bin_dir.mkdir(parents=True, exist_ok=True)
    desktop.parent.mkdir(parents=True, exist_ok=True)
    stage = Path(tempfile.mkdtemp(prefix=".tsuki-install-", dir=install_dir.parent))
    created: list[Path] = []
    desktop_tmp: Path | None = None
    moved_install = False
    created_desktop = False
    try:
        copy_build(source, stage)
        write_executable(stage / "run-tsuki", launcher_script())
        shutil.copy2(Path(__file__).resolve(), stage / "install-user.py")
        commands = command_scripts(install_dir)
        command_hashes = {name: hashlib.sha256(content.encode()).hexdigest() for name, content in commands.items()}

        entry = desktop_entry(bin_dir / "tsuki-launcher")
        with tempfile.NamedTemporaryFile("w", encoding="utf-8", dir=desktop.parent, delete=False) as stream:
            desktop_tmp = Path(stream.name)
            stream.write(entry)
        desktop_tmp.chmod(0o644)

        manifest = {
            "owner": OWNER,
            "desktop": str(desktop),
            "files": inventory(stage),
            "command_hashes": command_hashes,
            "desktop_sha256": digest(desktop_tmp),
        }
        (stage / "INSTALL.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

        os.rename(stage, install_dir)
        moved_install = True
        for name, content in commands.items():
            command = bin_dir / name
            write_executable(command, content)
            created.append(command)
        os.link(desktop_tmp, desktop)
        created_desktop = True
        desktop_tmp.unlink()
        desktop_tmp = None
    except Exception:
        for command in created:
            command.unlink(missing_ok=True)
        if created_desktop:
            desktop.unlink(missing_ok=True)
        if desktop_tmp is not None:
            desktop_tmp.unlink(missing_ok=True)
        if moved_install:
            shutil.rmtree(install_dir)
        raise
    finally:
        if stage.exists():
            shutil.rmtree(stage)

    print(f"Installed Tsuki for this user at {install_dir}")
    print(f"Desktop entry: {desktop}")
    print("Existing Tsuki settings and pairing data were left in place.")


def uninstall() -> None:
    home, install_dir, bin_dir, _ = paths()
    if install_dir.is_symlink() or not install_dir.is_dir():
        raise ValueError(f"no managed Tsuki install at {install_dir}")
    marker = install_dir / "INSTALL.json"
    if marker.is_symlink() or not marker.is_file():
        raise ValueError("install marker is missing or unsafe")
    try:
        record = json.loads(marker.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        raise ValueError(f"install marker is invalid: {error}") from error
    if not isinstance(record, dict) or record.get("owner") != OWNER:
        raise ValueError("install marker does not belong to this installer")
    desktop = Path(record.get("desktop", ""))
    if desktop.name != "tsuki.desktop" or os.path.commonpath((str(home), str(desktop))) != str(home):
        raise ValueError("install marker has an unsafe desktop path")
    if inventory(install_dir) != record.get("files"):
        raise ValueError("installed files changed; refusing to remove the package")
    commands = command_scripts(install_dir)
    hashes = record.get("command_hashes")
    if not isinstance(hashes, dict):
        raise ValueError("install marker has invalid launcher records")
    for name, content in commands.items():
        command = bin_dir / name
        if command.is_symlink() or not command.is_file() or digest(command) != hashes.get(name):
            raise ValueError(f"launcher changed; refusing to remove: {command}")
        if hashlib.sha256(content.encode()).hexdigest() != hashes.get(name):
            raise ValueError(f"installer changed since install; refusing to remove: {command}")
    if desktop.is_symlink() or not desktop.is_file() or digest(desktop) != record.get("desktop_sha256"):
        raise ValueError(f"desktop entry changed; refusing to remove: {desktop}")

    for name in commands:
        (bin_dir / name).unlink()
    desktop.unlink()
    shutil.rmtree(install_dir)
    print("Removed the managed Tsuki binaries and desktop entry.")
    print("Tsuki settings and pairing data were left in place.")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    subparsers = parser.add_subparsers(dest="action", required=True)
    install_parser = subparsers.add_parser("install", help="install a built or staged client")
    install_parser.add_argument("build_dir", type=Path)
    subparsers.add_parser("uninstall", help="remove this user's managed Tsuki install")
    args = parser.parse_args(argv)
    try:
        if args.action == "install":
            install(args.build_dir)
        else:
            uninstall()
    except (OSError, ValueError) as error:
        print(f"Tsuki user installer: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
