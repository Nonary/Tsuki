#!/usr/bin/env python3
"""Offline checks for the embedded release and the example publication workflow."""
import hashlib
import json
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile
import unittest
import zipfile

EXAMPLES = Path(__file__).resolve().parent
ROOT = EXAMPLES.parent.parent
BUNDLE = ROOT / "sdk/plugins/assets/plugin-collection"
SPKI = bytes.fromhex("302a300506032b6570032100")


class Publishing(unittest.TestCase):
    def setUp(self):
        # A user-supplied TMPDIR must not put even disposable signing keys in git.
        if Path(tempfile.gettempdir()).resolve().is_relative_to(ROOT):
            self.fail("Use an off-tree temporary directory")
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.work = Path(self.tmp.name)

    def script(self, name, *args):
        subprocess.run([sys.executable, EXAMPLES / name, *args], check=True, stdout=subprocess.DEVNULL)

    def verify(self, key, msg, sig):
        pub, data, signature = (self.work / name for name in ("public.der", "signed.data", "signature"))
        pub.write_bytes(SPKI + key)
        data.write_bytes(msg)
        signature.write_bytes(sig)
        subprocess.run(["openssl", "pkeyutl", "-verify", "-rawin", "-pubin", "-keyform", "DER",
                        "-inkey", pub, "-in", data, "-sigfile", signature], check=True, stdout=subprocess.DEVNULL)

    def check_site(self, site, key, modules, source, serial):
        envelope = json.loads((site / "index.json").read_bytes())
        self.assertEqual(key.hex(), envelope["key"])
        self.verify(key, envelope["catalog"].encode("utf-8"), bytes.fromhex(envelope["signature"]))
        catalog = json.loads(envelope["catalog"])
        expected = json.loads(source.read_bytes())
        expected.update(schema=1, serial=serial)
        for p in expected["plugins"]:
            filename = "pre-release.stream" if "-" in p["version"].split("+")[0] else "module.stream"
            data = (modules / p["id"] / filename).read_bytes()
            if site == BUNDLE:
                # Serial 2 was signed before the neutral module header.
                data = data.replace(b"streaming-module/1\n", b"tsuki-module/1\n", 1)
            digest = p["sha256"] = hashlib.sha256(data).hexdigest()
            self.assertEqual(data, (site / "artifacts" / (digest + ".stream")).read_bytes())
            self.verify(key, data, (site / "artifacts" / (digest + ".sig")).read_bytes())
        self.assertEqual(expected, catalog)
        return envelope

    def test_bundled_release(self):
        modules = self.work / "unsigned"
        self.script("make-collection.py", modules)
        pin = re.search(r'const OFFICIAL_KEY: &str = "([0-9a-f]{64})"', (BUNDLE / "embedded.rs").read_text())
        self.assertIsNotNone(pin, "release must have an independently compiled public key")
        self.check_site(BUNDLE, bytes.fromhex(pin[1]), modules, modules / "catalog.json", 2)
        for plugin_id in ("tsuki.shadow-lift", "tsuki.evening"):
            data = (modules / plugin_id / "module.stream").read_bytes().split(b"\n", 3)[3]
            for bits, samples in ((8, list(data[:256])), (10, list(struct.unpack("<1024H", data[256:])))):
                scale = 1 << (bits - 8)
                self.assertEqual(samples, sorted(samples), "no tone reversals")
                self.assertEqual(samples[:16 * scale], list(range(16 * scale)), "preserve the black floor")
                if plugin_id == "tsuki.shadow-lift":
                    self.assertGreater(samples[64 * scale], 80 * scale)
                    self.assertEqual(samples[235 * scale], 235 * scale)
                else:
                    self.assertEqual(samples[64 * scale], 64 * scale)
                    self.assertLess(samples[235 * scale], 210 * scale)
        pad = (modules / "tsuki.southpaw/module.stream").read_bytes().split(b"\n", 3)[3]
        self.assertEqual(bytes([0, 2, 1, 3]), pad)

    def check_archive(self, release, site):
        # Every ZIP entry must match the independently verified HTTPS publication.
        with zipfile.ZipFile(release) as archive:
            expected = {f.relative_to(site).as_posix(): f.read_bytes()
                        for f in site.rglob("*") if f.is_file()}
            self.assertCountEqual(archive.namelist(), expected.keys())
            for entry, data in expected.items():
                self.assertEqual(archive.read(entry), data)

    def test_two_signed_channels_for_one_plugin(self):
        source = self.work / "catalog.json"
        catalog = json.loads((EXAMPLES / "example-catalog.json").read_bytes())
        entry = catalog["plugins"][0]
        catalog["plugins"].append(dict(entry, version="1.1.0-rc.1"))
        source.write_text(json.dumps(catalog))
        folder = self.work / entry["id"]
        self.script("make-invert.py", folder)
        preview = bytearray((folder / "module.stream").read_bytes())
        preview[-2] = 1
        (folder / "pre-release.stream").write_bytes(preview)
        key = self.work / "operator.pem"
        subprocess.run(["openssl", "genpkey", "-algorithm", "Ed25519", "-out", key], check=True)
        public = subprocess.check_output(["openssl", "pkey", "-in", key, "-pubout", "-outform", "DER"])
        site = self.work / "site"
        release = self.work / "tsuki-plugins.zip"
        self.script("publish.py", "--catalog", source, "--modules", self.work,
                    "--key", key, "--serial", "1", "--release-zip", release, site)
        self.check_site(site, public[len(SPKI):], self.work, source, 1)
        self.check_archive(release, site)
        self.assertEqual(len(list((site / "artifacts").glob("*.stream"))), 2)

    def test_publication_and_rotation(self):
        source = EXAMPLES / "example-catalog.json"
        modules = self.work / "modules"
        modules.mkdir()
        self.script("make-invert.py", modules / "example.invert")
        keys = []
        for i in (1, 2):
            private = self.work / f"operator-{i}.pem"
            subprocess.run(["openssl", "genpkey", "-algorithm", "Ed25519", "-out", private], check=True)
            der = subprocess.check_output(["openssl", "pkey", "-in", private, "-pubout", "-outform", "DER"])
            self.assertTrue(der.startswith(SPKI))
            keys.append((private, der[len(SPKI):]))
        for serial, (private, public) in enumerate(keys, start=1):
            args = ["--catalog", source, "--modules", modules, "--serial", str(serial), "--key", private]
            if serial == 2:
                args += ["--previous-key", keys[0][0]]
            site = self.work / f"site-{serial}"
            self.script("publish.py", *args, site)
            envelope = self.check_site(site, public, modules, source, serial)
            if serial == 2:
                self.verify(keys[0][1], b"tsuki-repository-key-rotation/v1\0" + public,
                            bytes.fromhex(envelope["rotation"]))
            else:
                self.assertNotIn("rotation", envelope)
            again = self.work / f"repeat-{serial}"
            release = self.work / f"release-{serial}.zip"
            self.script("publish.py", *args, "--release-zip", release, again)
            self.check_archive(release, site)
            for f in site.rglob("*"):
                if f.is_file():
                    self.assertEqual(f.read_bytes(), (again / f.relative_to(site)).read_bytes())


if __name__ == "__main__":
    unittest.main()
