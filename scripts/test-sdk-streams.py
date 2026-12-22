#!/usr/bin/env python3
"""Feed independent providers directly through the public backend, with no paired PC."""
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile


def main():
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        exe = root / "moonlight-7"
        shutil.copy2("target/debug/moonlight-7", exe)
        (root / "portable.dat").touch()
        target = root / "payload"
        env = dict(os.environ, HOME=temp, XDG_CONFIG_HOME=temp, M7_TEST_OUTPUT=str(target))
        lib = root / "core-plugins"
        lib.mkdir()
        # Isolate the same public header set a distributor would ship.
        for path in ("provider_extensions.h", "session_hooks.h", "media_provider.h",
                     "provider_settings.h", "frame_timing.h", "desktop_provider.h", "pyro/packets.h"):
            dest = root / "include" / path
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(Path("client/native") / path, dest)
        for slot in ("audio-output", "data-output"):
            name = f"core.{slot}.sample"
            (lib / f"{slot}.json").write_text(json.dumps(
                dict(id=name, contract=f"{slot}/1", name="Test output")))
            subprocess.run(["cc", "-std=c11", "-shared", "-Wall", "-Wextra", "-Werror", "-fPIC",
                            "-Wl,-z,defs", "-I" + str(root / "include"), f'-DSLOT="{slot}"',
                            "client/native/tests/data_output.c", "-o", lib / f"{name}.so"], check=True)

        def run(*args, wire=b"", fail=None, **extra):
            r = subprocess.run([exe, *args], cwd=root, env=dict(env, **extra), input=wire,
                               timeout=10, capture_output=True)
            if fail:
                assert r.returncode > 0 and fail in r.stderr, r
                assert b'"complete":true' not in r.stdout
            else:
                assert r.returncode == 0, r.stderr
            return r.stdout

        assert b"checked 2 package media providers" in run("plugins", "check-media")
        run("plugins", "check-media", fail=b"short extended", M7_SHORT_VIEW="1")
        run("plugins", "check-media", fail=b"missing data callback", M7_NO_SUBMIT="1")
        run("data-stream-v1", "unknown", fail=b"expected audio-output")
        data = bytes(range(256)) * 1201
        for slot, descriptor, records in [
            ("audio-output", dict(encoding="pcm_f32le", channels=12, rate=192000,
                                  frame_bytes=48, speaker_mask=4095), [struct.pack("<12f", *range(12))*4096]),
            ("audio-output", dict(encoding="pcm_f32le", channels=300, rate=768000,
                                  frame_bytes=1200, layout="object-order"), [data[:120000]]),
            ("data-output", dict(encoding="test/custom", attributes={"scale": [1, 7]}), [data, b"\0end"]),
            ("data-output", dict(encoding="test/large-frame", frame_bytes=len(data)), [data]),
        ]:
            target.write_bytes(b"")
            header = json.dumps(descriptor).encode()
            # Check the ready reply before writing anything else.
            with subprocess.Popen([exe, "data-stream-v1", slot], cwd=root, env=env,
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE) as p:
                p.stdin.write(header+b"\n")
                p.stdin.flush()
                assert json.loads(p.stdout.readline()) == {"ready": True}
                for record in records:
                    p.stdin.write(struct.pack(">Q", len(record))+record)
                p.stdin.write(bytes(8))
                p.stdin.close()
                assert json.loads(p.stdout.readline()) == {"complete": True}
                assert p.wait(timeout=10) == 0
            assert target.read_bytes() == header + b"".join(records) + b"END"

        header = b'{"encoding":"test/custom"}\n'
        for wire, error in [
            (header + struct.pack(">Q", 2**64-1) + data, b"failed to fill"),
            (header + struct.pack(">Q", 1) + b"z", b"failed to fill"),
            (b'{"encoding":"test/decline"}\n', b"declined"),
            (b'{"encoding":"test/a","frame_bytes":3}\n'+struct.pack(">Q",4), b"incomplete frame"),
            (b'{"encoding":"a","channels":2,"speaker_mask":1}\n', b"invalid stream"),
            (b"x"*65537 + b"\n", b"oversized"),
        ]:
            target.write_bytes(b"")
            run("data-stream-v1", "data-output", wire=wire, fail=error)
            assert not target.read_bytes().endswith(b"END")
        run("data-stream-v1", "audio-output", wire=header, fail=b"invalid stream")
        print("Public data stream passed, including 12/300 channels, custom metadata, fragmentation and refusal.")


if __name__ == "__main__":
    main()
