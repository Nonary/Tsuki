"""Sign a complete Tsuki process generation, optionally seeding the public bootstrap."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import time
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

ROOT = Path(__file__).resolve().parents[1]
SHADOW = {"linux": ("launch", "tsuki", "tsuki-launcher"),
          "windows": ("UI/Tsuki.exe", "tsuki.exe", "tsuki-ui-backend.exe")}


def arguments(parser):
    parser.add_argument("--bootstrap", type=Path, required=True,
                        help="qualified frozen binaries and replaceable updater")
    parser.add_argument("--sequence", type=int, required=True)
    parser.add_argument("--signing-key", type=Path, required=True, help="protected credential file")
    parser.add_argument("--qualification-key", type=Path, help="public test key for isolated fixtures")
    parser.add_argument("--feed", type=Path, help="also produce the standalone update")


def seal(args, platform, version, files, executables, scratch):
    if args.sequence < 1 or not version:
        raise ValueError("Expected a positive release sequence and version")
    if args.qualification_key and getattr(args, "release", False):
        raise ValueError("Test authority is not a release signer")
    key = Ed25519PrivateKey.from_private_bytes(args.signing_key.read_bytes())
    pin = args.qualification_key or ROOT / "bootstrap/pre-release.pub"
    if key.public_key().public_bytes_raw().hex() != pin.read_text().strip():
        raise ValueError("Unexpected generation signing authority")
    if not args.qualification_key and "-beta." not in version:
        raise ValueError("This trust domain is only for prereleases")
    if not args.qualification_key and scratch is not None:
        approved = json.loads((ROOT / "bootstrap/frozen.json").read_text())[platform + "-x64"]
        for name, expected in approved.items():
            binary = args.bootstrap / name
            if binary.is_symlink() or hashlib.sha256(binary.read_bytes()).hexdigest() != expected:
                raise ValueError(f"Use the frozen v1 binary for {name}")
    shadow = SHADOW[platform]
    suffix = ".exe" if platform == "windows" else ""
    updater = "tsuki-update" + suffix
    files[updater] = args.bootstrap / updater
    executables.add(updater)
    if not set(shadow) <= files.keys() or any(n in files for n in ("generation.v1", "portable.dat", "InstallerUpdates.exe")):
        raise ValueError("Expected unsealed application files without install state")
    if platform == "windows" and files["tsuki.exe"].read_bytes() != files["tsuki-ui-backend.exe"].read_bytes():
        raise ValueError("Companion and backend differ")
    rows = []
    for name, source in sorted(files.items()):
        if source.is_symlink() or not source.is_file():
            raise ValueError(f"Expected a regular file for {name}")
        with source.open("rb") as src:
            digest = hashlib.file_digest(src, "sha256").hexdigest()
        rows.append(dict(path=name, size=source.stat().st_size, sha256=digest, executable=name in executables))
    body = json.dumps(dict(scope=f"Tsuki/process-v1/{platform}-x64/pre-release", sequence=args.sequence,
                           version=version, expires=int(time.time()) + 90*86400, files=rows),
                      sort_keys=True, separators=(",", ":")).encode()
    raw = key.sign(body).hex().encode() + b"\n" + body
    if args.feed:
        args.feed.mkdir(parents=True, exist_ok=False)
        with (args.feed / "image.bin").open("xb") as out:
            for row in rows:
                with files[row["path"]].open("rb") as src:
                    shutil.copyfileobj(src, out)
        (args.feed / "generation.v1").write_bytes(raw)
    if scratch is None:
        return
    manifest = scratch / "generation.v1"
    manifest.write_bytes(raw)
    files["generation.v1"] = manifest
    for name in shadow:
        files[name + ".image"] = files[name]
        gui = name == "UI/Tsuki.exe"
        files[name] = args.bootstrap / (("tsuki-ui-boot" if gui else "tsuki-boot") + suffix)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    arguments(parser)
    parser.add_argument("platform", choices=SHADOW)
    parser.add_argument("image", type=Path, help="complete app directory including runtime libraries")
    parser.add_argument("output", type=Path, nargs="?", help="omit for feed-only updates")
    parser.add_argument("--version", required=True)
    args = parser.parse_args()
    files = {}
    for p in args.image.rglob("*"):
        if p.is_symlink():
            raise ValueError(f"Link in image: {p}")
        if p.is_file():
            files[p.relative_to(args.image).as_posix()] = p
    executables = {n for n, p in files.items() if
                   (n.endswith(".exe") if args.platform == "windows" else p.stat().st_mode & 0o111)}
    if not args.output:
        if not args.feed:
            parser.error("Provide --feed or a seed output directory")
        seal(args, args.platform, args.version, files, executables, None)
        return
    args.output.mkdir(parents=True)
    seal(args, args.platform, args.version, files, executables, args.output)
    for name, source in files.items():
        dest = args.output / name
        if source != dest:
            dest.parent.mkdir(exist_ok=True, parents=True)
            shutil.copyfile(source, dest)
            dest.chmod(0o755 if name in executables else 0o644)


if __name__ == "__main__":
    main()
