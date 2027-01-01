"""Assemble the Linux x64 client from an offline-tested native build."""
import argparse
from pathlib import Path
import sys
import tomllib

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("stage", type=Path, help="launcher, backend, core-plugins and FidelityFX license")
parser.add_argument("output", type=Path)
parser.add_argument("--mdns-license", type=Path, required=True)
parser.add_argument("--release", action="store_true", help="package a qualified release build")
parser.add_argument("--sdk", type=Path, default=ROOT / "sdk", help="setup tooling checkout")
parser.add_argument("--runtime-usr", type=Path, required=True,
                    help="clean x86-64 runtime /usr tree (see Streaming-SDK setup README)")
parser.add_argument("--compact-libs", type=Path, help="product libraries from SDK portable/compact.py")
sys.path.insert(0, str(ROOT / "packaging"))
import frozen
frozen.arguments(parser)
args = parser.parse_args()
sys.path.insert(0, str(args.sdk / "modules/updates/linux"))
from bundle import build

files = {"launch": HERE / "launch", "icon.png": ROOT / "packaging/windows/setup/mark.png",
         "COPYING": ROOT / "COPYING", "LICENSE.md": ROOT / "LICENSE.md",
         "licenses/qmdnsengine.txt": args.mdns_license,
         "licenses/Inter.txt": ROOT / "ui/windows/assets/Inter-OFL.txt"}
for name in ("tsuki", "tsuki-launcher", "LICENSE-FidelityFX.txt"):
    files[name] = args.stage / name
for name in ("core.vrr.so", "video-pacing.json", "core.video-repair.fsr3.so",
             "video-repair.json", "core.launcher-ui.rcc", "launcher-ui.json"):
    files["core-plugins/" + name] = args.stage / "core-plugins" / name
vendor = ROOT / "sdk/runtime/vendor"
for path in vendor.rglob("*"):
    if path.name.startswith("LICENSE") or path.name == "VENDOR.txt":
        files["licenses/" + path.relative_to(vendor).as_posix()] = path
version = tomllib.loads((ROOT / "client/Cargo.toml").read_text())["package"]["version"]
build(args.output, "Tsuki", version.split("-")[0], "Stream games from a paired PC to this device.", files,
      {"launch", "tsuki", "tsuki-launcher"}, ["launch", "--setup-check"], preview=not args.release, prerelease="-" in version,
      previous_preview=["6add19a811e34b2d342d8936df1b9ad20b6d9192b2da4205bc6a6746d2f59626",
                        "1a09b50733686f31cbe7c432e52e9cf6db34384d2c986698c1f513ca8503e593",
                        "d8afdba3dc870fc11605200d08abd3174e03680d1216dfb51639290c1a7d1be3"],
      seal=lambda files, modes, scratch: frozen.seal(args, "linux", version, files, modes, scratch),
      runtime_usr=args.runtime_usr, compact_libs=args.compact_libs,
      scene=(HERE / "scene.py", ROOT / "packaging/windows/setup/Window.xaml"))
