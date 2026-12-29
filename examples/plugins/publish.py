#!/usr/bin/env python3
"""Build a NEW static plugin repository. No network access or key generation."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile
import zipfile

# RFC 8410 SubjectPublicKeyInfo for Ed25519, up to and including the unused-bit count.
ED25519_SPKI = bytes.fromhex("302a300506032b6570032100")
ROTATION_DOMAIN = b"tsuki-repository-key-rotation/v1\0"
LUT = "post-process/luma-lut/1"
PAD = "controller/face-map/1"


def public_key(key_file):
    der = subprocess.check_output(["openssl", "pkey", "-in", key_file, "-pubout", "-outform", "DER"])
    if not der.startswith(ED25519_SPKI) or len(der) != len(ED25519_SPKI) + 32:
        raise ValueError("expected an Ed25519 private key")
    return der[len(ED25519_SPKI):]


def sign(key_file, message_file):
    # OpenSSL 3 needs a seekable message for one-shot Ed25519 signing.
    sig = subprocess.check_output([
        "openssl", "pkeyutl", "-sign", "-rawin", "-inkey", key_file, "-in", message_file,
    ])
    if len(sig) != 64:
        raise ValueError("unexpected Ed25519 signature size")
    return sig


def module_bytes(modules, descriptor):
    plugin_id = descriptor["id"]
    parts = plugin_id.split(".")
    if (not re.fullmatch(r"[a-z][a-z0-9.-]{0,63}", plugin_id) or "" in parts
            or re.fullmatch(r"(?:core|con|aux|nul|prn|com[0-9]|lpt[0-9])", parts[0])):
        raise ValueError(f"invalid or reserved module ID: {plugin_id!r}")
    contract = descriptor["contract"]
    filename = "pre-release.stream" if "-" in descriptor["version"].split("+")[0] else "module.stream"
    with (modules / plugin_id / filename).open("rb") as f:
        data = f.read(2561)
    header = f"streaming-module/1\n{contract}\n{plugin_id}\n".encode("ascii")
    if len(data) > 2560 or not data.startswith(header):
        raise ValueError(f"{plugin_id}: module too large or header disagrees with descriptor")
    payload = data[len(header):]
    if contract == LUT:
        if len(payload) == 256 + 2048 and max(struct.unpack("<1024H", payload[256:])) <= 1023:
            return data
    if contract == PAD and sorted(payload) == [0, 1, 2, 3]:
        return data
    raise ValueError(f"{plugin_id}: not a supported v1 operation table")


def publish(args):
    if not 1 <= args.serial < 2**64:
        raise ValueError("serial must be a positive uint64")
    if args.output.exists():
        raise ValueError("choose a NEW output directory")
    if getattr(args, "release_zip", None) and args.release_zip.resolve() == args.output.resolve():
        raise ValueError("the ZIP must be separate from the site directory")
    key = public_key(args.key)
    catalog = json.loads(args.catalog.read_text(encoding="utf-8"))
    catalog.update(schema=1, serial=args.serial)
    ids = set()
    # Stage only public files. Sign and hash the *same copy* that will be served.
    with tempfile.TemporaryDirectory(dir=args.output.parent) as scratch:
        scratch = Path(scratch)
        site = scratch / "site"
        artifacts = site / "artifacts"
        artifacts.mkdir(parents=True)
        for plugin in catalog["plugins"]:
            data = module_bytes(args.modules, plugin)
            coordinate = (plugin["id"], "-" in plugin["version"].split("+")[0])
            if coordinate in ids:
                raise ValueError("duplicate module ID in channel: " + plugin["id"])
            ids.add(coordinate)
            digest = hashlib.sha256(data).hexdigest()
            plugin["sha256"] = digest
            module = artifacts / (digest + ".stream")
            module.write_bytes(data)
            (artifacts / (digest + ".sig")).write_bytes(sign(args.key, module))

        catalog_text = json.dumps(catalog, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
        signed = scratch / "catalog.utf8"
        signed.write_bytes(catalog_text.encode("utf-8"))
        if signed.stat().st_size > 256 * 1024:
            raise ValueError("catalog exceeds size limit")
        envelope = {"key": key.hex(), "signature": sign(args.key, signed).hex(), "catalog": catalog_text}
        if args.previous_key:
            if public_key(args.previous_key) == key:
                raise ValueError("rotation requires distinct keys")
            message = scratch / "rotation.bin"
            message.write_bytes(ROTATION_DOMAIN + key)
            envelope["rotation"] = sign(args.previous_key, message).hex()
        index = json.dumps(envelope, ensure_ascii=False, separators=(",", ":")).encode("utf-8") + b"\n"
        if len(index) > 512 * 1024:
            raise ValueError("index exceeds size limit")
        (site / "index.json").write_bytes(index)
        if getattr(args, "release_zip", None):
            with zipfile.ZipFile(args.release_zip, "x") as archive:
                for path in sorted(site.rglob("*")):
                    if path.is_file():
                        # Keep the release independent of staging timestamps and permissions.
                        entry = zipfile.ZipInfo(path.relative_to(site).as_posix())
                        archive.writestr(entry, path.read_bytes(), compress_type=zipfile.ZIP_DEFLATED)
        site.rename(args.output)
    print(f"Built serial {args.serial}: {len(ids)} module(s)")
    print("SHA-256 fingerprint (raw Ed25519 public key):", hashlib.sha256(key).hexdigest())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--release-zip", type=Path, help="Also write a signed collection ZIP for GitHub Releases")
    parser.add_argument("--catalog", required=True, type=Path, help="source catalog JSON (sha256 is computed)")
    parser.add_argument("--modules", required=True, type=Path, help="directory containing <plugin-id>/module.stream or <plugin-id>/pre-release.stream")
    parser.add_argument("--key", required=True, type=Path, help="path to your off-tree Ed25519 private key")
    parser.add_argument("--previous-key", type=Path, help="previous private key, ONLY for a planned rotation")
    parser.add_argument("--serial", required=True, type=int, help="increase with each publication")
    parser.add_argument("output", type=Path, help="new output directory (parent must exist)")
    try:
        publish(parser.parse_args())
    except (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError) as exc:
        sys.exit(f"Publish failed: {exc}")
