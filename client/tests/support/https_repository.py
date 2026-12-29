"""Real loopback plugin repository; private keys are generated in a new scratch dir.

    python3 https_repository.py NEW_OR_EMPTY_DIR

Read `url` once ready; `ca.pem` is the trust root for this server only. On Linux,
pass it in SSL_CERT_FILE to the CLI children. Writing `2` to `current` publishes
1.1.0; creating `bad-signature` breaks artifact signatures; creating `delay`
slows artifact delivery. Only the signed index and fixed artifacts are served.
Used by both CLI integration tests and live launcher captures. Requires OpenSSL 3+.
"""

import hashlib
import json
import os
from pathlib import Path
import ssl
import struct
import subprocess
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def prepare(root):
    def openssl(*args):
        return subprocess.run(["openssl", *args], cwd=root, check=True, stdout=subprocess.PIPE).stdout

    def sign(data):
        (root / "tosign").write_bytes(data)
        return openssl("pkeyutl", "-sign", "-rawin", "-inkey", "publisher.key", "-in", "tosign")

    # The leaf must authenticate 127.0.0.1; neither HTTP nor a self-signed leaf
    # with certificate verification disabled exercises the release TLS stack.
    key = ["-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256", "-noenc"]
    openssl("req", "-x509", *key, "-keyout", "ca.key", "-out", "ca.pem", "-days", "1",
            "-subj", "/CN=the client ephemeral test CA", "-addext", "basicConstraints=critical,CA:TRUE",
            "-addext", "keyUsage=critical,keyCertSign,cRLSign")
    openssl("req", "-new", *key, "-keyout", "server.key", "-out", "server.csr", "-subj", "/CN=localhost")
    (root / "server.ext").write_text("basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\n"
                                     "extendedKeyUsage=serverAuth\nsubjectAltName=IP:127.0.0.1\n")
    openssl("x509", "-req", "-in", "server.csr", "-CA", "ca.pem", "-CAkey", "ca.key", "-set_serial", "2",
            "-days", "1", "-extfile", "server.ext", "-out", "server.pem")
    openssl("genpkey", "-algorithm", "ED25519", "-out", "publisher.key")
    pub = openssl("pkey", "-in", "publisher.key", "-pubout", "-outform", "DER")
    assert pub[:-32] == bytes.fromhex("302a300506032b6570032100")  # Ed25519 SubjectPublicKeyInfo

    indexes, artifacts = {}, {}
    plugin_id = "studio.dusk-contrast"
    contract = "post-process/luma-lut/1"
    for serial, version in [(1, "1.0.0"), (2, "1.1.0")]:
        # Distinct valid LUT packages (slightly stronger contrast in v1.1.0).
        def contrast(v, limit):
            return max(0, min(limit, v + (2 * v - limit) * serial // 16))

        data = f"streaming-module/1\n{contract}\n{plugin_id}\n".encode()
        data += bytes(contrast(v, 255) for v in range(256))
        data += b"".join(struct.pack("<H", contrast(v, 1023)) for v in range(1024))
        digest = hashlib.sha256(data).hexdigest()
        artifact = f"/artifacts/{digest}.stream"
        artifacts[artifact] = data
        artifacts[f"/artifacts/{digest}.sig"] = sign(data)
        manifest = {
            "id": plugin_id, "name": "Dusk Contrast", "version": version,
            "description": "Add a little depth to evening play.",
            "details": "Deepens shadows and lifts highlights. Set the strength to match your screen.",
            "publisher": "Lantern Studio", "icon": "brightness_5", "category": "Video",
            "contract": contract, "sha256": digest, "platforms": [], "dependencies": [], "conflicts": [],
            "settings": [{"key": "strength", "kind": "integer", "label": "Strength",
                          "help": "Blend the contrast curve with the original image.",
                          "default": 70, "min": 0, "max": 100}],
        }
        catalog = json.dumps({"schema": 1, "serial": serial, "name": "Lantern Studio",
                              "description": "Independent display tools for Tsuki.", "plugins": [manifest]},
                             separators=(",", ":"))
        indexes[str(serial)] = json.dumps({"key": pub[-32:].hex(), "catalog": catalog,
                                           "signature": sign(catalog.encode()).hex()}).encode()
    (root / "current").write_text("1")
    return indexes, artifacts


def serve(root):
    os.umask(0o077)
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    if any(root.iterdir()):
        raise SystemExit("test repository requires an empty scratch directory")
    indexes, artifacts = prepare(root)

    class Repository(BaseHTTPRequestHandler):
        def do_GET(self):
            with (root / "requests").open("a") as log:
                print(self.path, file=log)
            if self.path == "/index.json":
                body = indexes.get((root / "current").read_text().strip())
            else:
                body = artifacts.get(self.path)
                if body and (root / "delay").exists():
                    time.sleep(1.5)
                if body and self.path.endswith(".sig") and (root / "bad-signature").exists():
                    body = bytes([body[0] ^ 1]) + body[1:]
            if body is None:
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Type", "application/json" if self.path.endswith(".json") else "application/octet-stream")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    with ThreadingHTTPServer(("127.0.0.1", 0), Repository) as server:
        tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        tls.load_cert_chain(root / "server.pem", root / "server.key")
        server.socket = tls.wrap_socket(server.socket, server_side=True)
        (root / ".url").write_text(f"https://127.0.0.1:{server.server_port}")
        (root / ".url").rename(root / "url")
        server.serve_forever()


if __name__ == "__main__":
    serve(Path(sys.argv[1]).resolve())
