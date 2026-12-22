"""Check signed substitutions for each linked Linux provider in a temporary installation."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"sdk/modules"))
from publish import publish


def provider(tmp, name, slot):
    filename = "stream_provider.c" if slot.endswith("-provider") else "media_provider.c"
    source = (ROOT/"client/native/tests"/filename).read_text().replace('"core." SLOT ".test"', f'"{name}"')
    if slot == "video-filter":
        source = (ROOT/"sdk/client/examples/levels.c").read_text().replace("core.video-filter.levels", name)
    file = tmp/"candidate.so"
    subprocess.run(["cc", "-x", "c", "-", "-std=c11", "-fPIC", "-pthread", "-shared",
                    f"-I{ROOT/'sdk/client/include'}", f'-DSLOT="{slot}"', "-o", file],
                   input=source, text=True, check=True)
    return file


def check(tmp, backend, qt):
    exe = tmp/"moonlight-7"
    shutil.copy2(backend, exe)
    if qt:
        shutil.copytree(qt/"core-plugins", tmp/"core-plugins")
        shutil.copy2(qt/"Moonlight7", tmp/"Moonlight7")
    key = tmp/"test.pem"
    subprocess.run(["openssl", "genpkey", "-algorithm", "Ed25519", "-out", key], check=True)
    der = subprocess.check_output(["openssl", "pkey", "-in", key, "-pubout", "-outform", "der"])
    cfg = tmp/"modules.json"
    env = dict(os.environ, STREAMING_MODULES=str(cfg), HOME=str(tmp), QT_QPA_PLATFORM="offscreen",
               XDG_CONFIG_HOME=str(tmp/"cfg"), XDG_DATA_HOME=str(tmp/"data"))

    cfg.write_text("{}")

    def run(*args):
        return subprocess.check_output([exe, *args], env=env, text=True, timeout=30)

    entries = [line.split() for line in run("modules", "list").splitlines() if line.startswith("core.")]
    expected = {line.split()[0] for line in run("plugins", "list").splitlines()} - {"core.common-c"}
    assert expected == {row[0] for row in entries}
    cfg.write_text(json.dumps({n: dict(key=der[-32:].hex(), repository=str(tmp/n)) for n, *_ in entries}))
    for name, abi, target, _ in entries:
        slot = abi.split("/")[0]
        file = tmp/"core-plugins/core.launcher-ui.rcc" if slot == "launcher-ui" else provider(tmp, name, slot)
        publish(tmp/name, key, file, name, abi, target, "7.0.1")
        print(run("modules", "update", name).strip())
        if slot == "launcher-ui":
            file.write_bytes(b"broken")
            subprocess.run([tmp/"Moonlight7", "--smoke-test"], env=env, timeout=20, check=True)
        elif slot == "host-provider":
            assert name not in run("plugins", "check-media")
            continue
        else:
            output = run("plugins", "check-media")
            assert name in output, output
            if slot == "session-provider":
                assert "core.host-provider.gamestream" in output
                run("modules", "rollback", "core.host-provider.gamestream")
        run("modules", "rollback", name)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("backend", type=Path)
    parser.add_argument("--qt", type=Path, help="Qt build directory containing only the launcher binding")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as directory:
        check(Path(directory), args.backend, args.qt)
