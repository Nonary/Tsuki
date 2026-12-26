#!/usr/bin/env python3
"""Run disposable Linux package, admission, worker and GPU boundary checks."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
EXAMPLES = ROOT / "examples/providers"
BINDING = EXAMPLES / "video-filter.json"
CLIP = ROOT / "client/assets/sweep-720p.h264au"
ID = "local.video-filter.levels"


def test(args, root):
    exe = root / "moonlight-7"
    shutil.copy2(args.backend, exe)
    (root / "portable.dat").touch()
    core = root / "core-plugins"
    core.mkdir()
    private = root / "private"
    private.write_text("unrelated file")
    marker = root / "loaded"
    image = root / "levels.so"
    env = dict(os.environ, HOME=str(root), XDG_CONFIG_HOME=str(root / "config"),
               XDG_DATA_HOME=str(root / "data"), SDL_VIDEODRIVER="dummy")
    for key in list(env):
        if key.startswith("M7_PLUGIN_"):
            del env[key]

    def run(*command, success=True, **variables):
        result = subprocess.run([exe, *command], env=dict(env, **variables), cwd=root,
                                text=True, capture_output=True, timeout=12)
        assert result.returncode == 0 if success else result.returncode > 0, result
        return result

    def manage(*command):
        reply = json.loads(run("plugins", "manage", *command).stdout.splitlines()[-1])
        assert reply["ok"], reply
        return reply["state"]

    def play(worker_failed=False, **variables):
        result = run("video-fixture", CLIP, "--managed-plugins", **variables)
        if result.returncode:
            return result.stderr
        assert result.stderr.count("video.filter.worker") == int(worker_failed), result
        assert "submitted 60" in result.stdout, result
        hashes = re.findall(r"SHA-256: ([0-9a-f]{64})", result.stdout)
        assert len(hashes) == 2
        return hashes

    def build(checks="", body=""):
        source = (EXAMPLES / "levels.c").read_text()
        if body:
            source = source.replace("(void)meta;", "(void)meta; " + body)
        code = f"""
#include <unistd.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <errno.h>
#include <sys/ioctl.h>
#define check(x) do {{ if (!(x)) _exit(87); }} while (0)
#define PRIVATE {json.dumps(str(private))}
#define MARKER {json.dumps(str(marker))}
{checks}
{source}
"""
        subprocess.run(["cc", "-x", "c", "-std=c11", "-shared", "-fPIC", "-Wall",
                        "-Werror", "-I", ROOT / "client/native", "-o", image, "-"],
                       text=True, input=code, check=True)

    def install():
        row = manage("install-native", BINDING, image)["installed"][0]
        assert row["id"] == ID and not row["enabled"] and row["packageStatus"] == "local"
        assert row["compatible"] and row["configurable"] and row["revision"]
        manage("enable", ID)
        image.unlink()  # Playback must use the admitted bytes.
        assert not marker.exists()

    baseline = play()
    build()
    bad = root / "rejected.json"
    binding = json.loads(BINDING.read_text())
    for extra in ({"contract": "video-render/1"}, {"admin": True}, {"gpu": "auto"}):
        bad.write_text(json.dumps(dict(binding, **extra)))
        reply = run("plugins", "manage", "install-native", bad, image)
        assert json.loads(reply.stdout.splitlines()[-1])["code"] == "invalid_package"
        assert not manage("state")["installed"]
    install()
    adjusted = play()
    assert adjusted[0] == baseline[0] and adjusted[1] != baseline[1]
    manage("configure", ID, '{"enabled":false}')
    assert play() == baseline
    store = root / "data/plugins/state.json"
    state = json.loads(store.read_text())
    item = state["installed"][ID]
    item["bytes"] = item["bytes"][:-2] + ("00" if item["bytes"][-2:] != "00" else "ff")
    store.write_text(json.dumps(state))
    assert manage("state")["installed"][0]["packageStatus"] == "damaged"
    play(success=False)
    manage("uninstall", ID)

    # A constructor runs before the first exported ABI method. Verify the
    # policy is already in force and that opt-out is explicit.
    build("""
__attribute__((constructor)) static void start_check(void) {
    int file = open(PRIVATE, O_RDONLY);
    int out = open(MARKER, O_CREAT|O_WRONLY, 0600);
    if (file < 0) check(out < 0 && errno == EACCES);
    else check(out >= 0);
}
""")
    install()
    assert play() == adjusted and not marker.exists()
    assert play(M7_PLUGIN_SANDBOX="off") == adjusted and marker.exists()
    marker.unlink()
    assert "invalid GPU identity" in play(success=False, M7_PLUGIN_GPU="/dev/dri")
    manage("uninstall", ID)
    for action in ["_exit(8);", "for (;;) {}"]:
        build(body=action)
        install()
        assert play(worker_failed=True) == baseline
        manage("disable", ID)
        assert play() == baseline
        manage("uninstall", ID)
    print("Native admission, settings, A/B file access, crash and timeout checks passed")

    if args.qt:
        # Start the same QProcess bridge under the launcher's policy. Exercise
        # both generations of exec, including namespace FD inheritance.
        config = root / "config/Moonlight7"
        config.mkdir(parents=True, exist_ok=True)
        (config / "Moonlight7.conf").write_text(
            "[launcher]\n" + "v1\\pluginGuestAdmin=" + ("true" if args.guest else "false") +
            "\nv1\\pluginGpu=" + (args.gpu or "") + "\n")
        inbox = root / "data/plugins/inbox"
        inbox.mkdir()
        build(f"""
__attribute__((constructor)) static void qt_check(void) {{
    check((geteuid() == 0) == {int(args.guest)});
    check(open(PRIVATE, O_RDONLY) < 0 && errno == EACCES);
}}
""")
        image.rename(inbox / "levels.so")
        shutil.copyfile(BINDING, inbox / "levels.json")
        shutil.copyfile(CLIP, core / "test.h264au")
        shutil.copy2(args.qt, root / "test-sandbox")
        result = subprocess.run([root / "test-sandbox"], env=env, cwd=root,
                                text=True, capture_output=True, timeout=25)
        assert result.returncode == 0 and adjusted[1] in result.stdout, result
        print("Qt inbox, settings, backend launch and worker handoff passed")

    if args.guest:
        build("""
__attribute__((constructor)) static void start_check(void) {
    check(getuid() == 0 && geteuid() == 0 && getgid() == 0);
    check(open(PRIVATE, O_RDONLY) < 0 && errno == EACCES);
    check(open(MARKER, O_CREAT|O_WRONLY, 0600) < 0 && errno == EACCES);
}
""")
        install()
        assert play(M7_PLUGIN_GUEST_ADMIN="on") == adjusted
        assert not marker.exists()
        manage("uninstall", ID)
        print("Guest UID 0 has no access to the private file or output path")

    if args.gpu:
        nodes = sorted(Path("/dev/dri").glob("renderD*"))
        selected = Path(f"/dev/dri/by-path/pci-{args.gpu}-render").resolve(strict=True)
        assert selected in nodes
        for allowed in (None, selected):
            checks = ""
            for node in nodes:
                name = json.dumps(str(node))
                if node == allowed:
                    checks += f"""
    int fd = open({name}, O_RDWR);
    struct drm_version version = {{0}};
    check(fd >= 0 && !ioctl(fd, DRM_IOCTL_VERSION, &version));
    close(fd);
"""
                else:
                    checks += f"    check(open({name}, O_RDWR) < 0 && errno == EACCES);\n"
            build('#include <libdrm/drm.h>\n__attribute__((constructor)) static void gpu_check(void) {\n'
                  + checks + '}')
            install()
            assert play(M7_PLUGIN_GPU=args.gpu if allowed else "",
                        M7_PLUGIN_GUEST_ADMIN="on" if args.guest else "off") == adjusted
            manage("uninstall", ID)
        print(f"Default denied {len(nodes)} GPU nodes. Only {selected} accepted a DRM query")

    # A package filter still receives the client's device and display access.
    # Test the shared package policy separately from the local worker.
    build("""
__attribute__((constructor)) static void start_check(void) {
    int file = open(PRIVATE, O_RDONLY);
    int out = open(MARKER, O_CREAT|O_WRONLY, 0600);
    if (file < 0) check(out < 0 && errno == EACCES);
    else check(out >= 0);
}
""")
    image.rename(core / "core.video-filter.levels.so")
    shutil.copyfile(BINDING, core / "video-filter.json")
    assert play() == adjusted and not marker.exists()
    assert play(M7_PLUGIN_SANDBOX="off") == adjusted and marker.exists()
    print("Bundled native constructor follows the same Diagnostics switch")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("backend", type=Path)
    parser.add_argument("--qt", type=Path, help="test-sandbox built from ui/windows/tests/sandbox.pro")
    parser.add_argument("--guest", action="store_true", help="requires unprivileged user namespaces")
    parser.add_argument("--gpu", help="PCI address, requires libdrm headers and access to its render node")
    with tempfile.TemporaryDirectory() as directory:
        test(parser.parse_args(), Path(directory))
