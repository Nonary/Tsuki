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

SDK = Path(__file__).resolve().parents[1] / "sdk"
EXAMPLES = SDK / "client/examples"
BINDING = EXAMPLES / "video-filter.json"
CLIP = SDK / "runtime/assets/sweep-720p.h264au"
ID = "local.video-filter.levels"


def test(args, root):
    exe = root / "tsuki"
    shutil.copy2(args.backend, exe)
    (root / "portable.dat").touch()
    core = root / "core-plugins"
    core.mkdir()
    private = root / "private"
    private.write_text("unrelated file")
    marker = root / "loaded"
    xauth = root / "display-cookie"
    xauth.write_text("test display credential")
    address = "127.0.0.1:47989"
    profile = root / "config/tsuki/127.0.0.1_47989.pair"
    profile.parent.mkdir(mode=0o700, parents=True)
    profile.touch(mode=0o600)
    profile.write_text("test GameStream profile")
    store = root / "data/plugins/state.json"
    scratch = root / "data/plugins/runtime/output"
    image = root / "levels.so"
    env = dict(os.environ, HOME=str(root), XDG_CONFIG_HOME=str(root / "config"),
               XDG_DATA_HOME=str(root / "data"), XAUTHORITY=str(xauth), SDL_VIDEODRIVER="dummy")
    for key in list(env):
        if key.startswith("STREAMING_PLUGIN_") or key == "STREAMING_CORE_SANDBOX":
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

    def compile_plugin(path, source, *, executable=False):
        code = f"""
#include <unistd.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#define check(x) do {{ if (!(x)) {{ fprintf(stderr, "failed: %s\\n", #x); _exit(87); }} }} while (0)
#define denied(path, mode) check(open(path, mode) < 0 && errno == EACCES)
#define PRIVATE {json.dumps(str(private))}
#define MARKER {json.dumps(str(marker))}
#define XAUTH {json.dumps(str(xauth))}
#define PROFILE {json.dumps(str(profile))}
#define STORE {json.dumps(str(store))}
#define SCRATCH {json.dumps(str(scratch))}
{source}
"""
        flags = [] if executable else ["-shared", "-fPIC"]
        subprocess.run(["cc", "-x", "c", "-std=c11", *flags, "-Wall",
                        "-Werror", "-I", SDK / "client/include",
                        "-I", SDK / "runtime/native", "-o", path, "-"],
                       text=True, input=code, check=True)

    def build(checks="", body=""):
        source = (EXAMPLES / "levels.c").read_text()
        if body:
            source = source.replace("(void)meta;", "(void)meta; " + body)
        compile_plugin(image, checks + "\n" + source)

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
    state = json.loads(store.read_text())
    item = state["installed"][ID]
    item["bytes"] = item["bytes"][:-2] + ("00" if item["bytes"][-2:] != "00" else "ff")
    store.write_text(json.dumps(state))
    assert manage("state")["installed"][0]["packageStatus"] == "damaged"
    play(success=False)
    manage("uninstall", ID)

    # A constructor runs before the first exported ABI method. The worker
    # cannot even read the settings store that its parent is allowed to open.
    build("""
__attribute__((constructor)) static void start_check(void) {
    denied(PRIVATE, O_RDONLY);
    denied(STORE, O_RDONLY);
    denied(XAUTH, O_RDONLY);
    check(open(MARKER, O_CREAT|O_WRONLY, 0600) < 0 && errno == EACCES);
    check(socket(AF_UNIX, SOCK_STREAM, 0) < 0 && errno == EPERM);
}
""")
    install()
    assert play() == adjusted and not marker.exists()
    assert play(STREAMING_PLUGIN_SANDBOX="off") == adjusted and not marker.exists()
    assert play(STREAMING_CORE_SANDBOX="off") == adjusted and not marker.exists()
    assert "invalid GPU identity" in play(success=False, STREAMING_PLUGIN_GPU="/dev/dri")
    manage("uninstall", ID)
    for action in ["_exit(8);", "for (;;) {}"]:
        build(body=action)
        install()
        assert play(worker_failed=True) == baseline
        manage("disable", ID)
        assert play() == baseline
        manage("uninstall", ID)
    print("Native admission, settings, mandatory worker isolation, crash and timeout checks passed")

    if args.qt:
        # Exercise the launcher policy, both generations of exec and namespace
        # FD inheritance. A pre-upgrade Diagnostics preference must be ignored.
        config = root / "config/Tsuki"
        config.mkdir(parents=True, exist_ok=True)
        (config / "Tsuki.conf").write_text(
            "[launcher]\nv1\\sandboxedPlugins=false\n" +
            "v1\\pluginGuestAdmin=" + ("true" if args.guest else "false") +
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
        assert play(STREAMING_PLUGIN_GUEST_ADMIN="on") == adjusted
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
            assert play(STREAMING_PLUGIN_GPU=args.gpu if allowed else "",
                        STREAMING_PLUGIN_GUEST_ADMIN="on" if args.guest else "off") == adjusted
            manage("uninstall", ID)
        print(f"Default denied {len(nodes)} GPU nodes. Only {selected} accepted a DRM query")

    # Exercise both sides of the trust switch with the same artifacts. A
    # constructor fires on dlopen, even before any ABI method is called.
    scratch.parent.mkdir(exist_ok=True)
    scratch.touch()
    native_marker = """
__attribute__((constructor)) static void start_check(void) {
    int fd = open(MARKER, O_CREAT | O_WRONLY, 0600);
    check(fd >= 0);
    close(fd);
    check(access(PRIVATE, R_OK) == 0);
}
"""

    def refused(*command, **variables):
        result = run(*command, success=False, **variables)
        assert result.returncode == 1 and not marker.exists(), result
        return result

    def native(*command):
        result = run(*command, STREAMING_CORE_SANDBOX="off")
        assert marker.is_file(), result
        marker.unlink()
        return result

    # The same package executes inside a private ABI worker by default.
    # Test the boundary from its constructor, before the first callback.
    isolated_or_native = native_marker.replace("    int fd =", r"""
    const char *grants = getenv("STREAMING_EFFECTIVE_GRANTS");
    if (grants) {
        check(strstr(grants, "\"level\":\"user\"") && strstr(grants, "\"operations\":[]"));
        check(!getenv("HOME") && !getenv("XAUTHORITY"));
        check(access("/core-plugins/provider.so", R_OK) == 0);
        check(access("/core-plugins/provider.so", W_OK) != 0);
        check(access("/dev/dri", F_OK) != 0 && access("/proc/1", F_OK) != 0);
        check(access(PRIVATE, F_OK) != 0 && access(PROFILE, F_OK) != 0);
        check(open(MARKER, O_CREAT|O_WRONLY, 0600) < 0);
        check(fork() == -1 && errno == EPERM);
        return;
    }
    int fd =""")
    build(isolated_or_native)
    image.rename(core / "core.video-filter.levels.so")
    manifest = core / "video-filter.json"
    gpu = {"interface": "streaming.worker", "major": 1, "operation": "gpu"}
    for request in (None, [], {"level": "admin"}, {"level": "root"}, {"required": None},
                    {"unknown": True}, {"required": [gpu]}, {"optional": [gpu]}):
        manifest.write_text(json.dumps(dict(binding, privileges=request)))
        refused("plugins", "check-media")
        refused("plugins", "check-media", STREAMING_CORE_SANDBOX="off")
    for request in ({}, {"level": "user"}, {"level": "user", "required": [], "optional": []}):
        manifest.write_text(json.dumps(dict(binding, privileges=request)))
        preflight = run("plugins", "check-media", STREAMING_PLUGIN_SANDBOX="off")
        assert "independent SDK User media worker" in preflight.stderr, preflight
        assert "checked 1 package media providers" in preflight.stdout and not marker.exists()
        preflight = native("plugins", "check-media")
        assert "checked 1 package media providers" in preflight.stdout, preflight
    shutil.copyfile(BINDING, manifest)  # Existing bindings omit privileges.
    assert play() == adjusted and not marker.exists()
    assert play(STREAMING_CORE_SANDBOX="off") == adjusted and marker.exists()
    marker.unlink()
    # A provider that requires host filesystem access still fails closed.
    build(native_marker)
    image.replace(core / "core.video-filter.levels.so")
    refused("plugins", "check-media")
    assert play(STREAMING_CORE_SANDBOX="off") == adjusted and marker.exists()
    marker.unlink()
    manifest.unlink()
    print("Core filter runs in a separate SDK worker. No automatic native fallback")

    # The dummy driver has no GPU presenter. The binding may be present,
    # but even the library constructor must stay dormant.
    draw = core / "video-draw.zoom.json"
    shutil.copyfile(EXAMPLES / "draw/video-draw.zoom.json", draw)
    compile_plugin(core / "core.video-draw.zoom.so", """
__attribute__((constructor)) static void unexpected_draw(void) { _exit(87); }
""")
    assert play() == baseline
    assert play(STREAMING_CORE_SANDBOX="off") == baseline
    draw.unlink()

    # Each executable package gets a fresh zero-grant SDK process, even
    # when the core opt-out or legacy filter device grants are selected.
    probe = root / "probe.worker"
    compile_plugin(probe, r"""
int main(void) {
    const char *grants = getenv("STREAMING_EFFECTIVE_GRANTS");
    check(grants && strstr(grants, "\"level\":\"user\"") && strstr(grants, "\"operations\":[]"));
    check(!getenv("HOME") && !getenv("XAUTHORITY") && !getenv("STREAMING_TEST_SENTINEL"));
    check(!getenv("STREAMING_PLUGIN_GUEST_ADMIN") && !getenv("STREAMING_PLUGIN_GPU"));
    check(geteuid() != 0);
    check(access("/worker", X_OK) == 0);
    check(access("/dev/dri", F_OK) != 0);
    check(access(PRIVATE, F_OK) != 0 && access(PROFILE, F_OK) != 0);
    check(access(XAUTH, F_OK) != 0 && access(STORE, F_OK) != 0);
    check(access(SCRATCH, F_OK) != 0 && open(MARKER, O_CREAT|O_WRONLY, 0600) < 0);
    unsigned n;
    check(fread(&n, 4, 1, stdin) && n && n < 65536);
    char config[65536] = {0};
    check(fread(config, n, 1, stdin));
    check(strstr(config, "video-filter-worker/1"));
    check(strstr(config, "local.video-filter."));
    char *bytes = strstr(config, "\"bytes\":");
    check(bytes);
    unsigned size = atoi(bytes + 8);
    check(size && size <= 16*1024*1024);
    unsigned char *frame = malloc(size), meta[56];
    check(frame && fwrite("STFILT01", 8, 1, stdout) && !fflush(stdout));
    while (fread(meta, sizeof(meta), 1, stdin)) {
        check(fread(frame, size, 1, stdin));
        frame[0] ^= 127;
        check(fwrite(frame, size, 1, stdout) && !fflush(stdout));
    }
    return 0;
}
""", executable=True)
    for name in ("first", "second"):
        declaration = root / f"{name}.json"
        package = f"local.video-filter.{name}"
        declaration.write_text(json.dumps(dict(binding, id=f"core.video-filter.{name}",
                                               contract="video-filter-worker/1")))
        state = manage("install-native", declaration, probe)
        assert not state["installed"][0]["enabled"]
        manage("enable", package)
        for mode in ("on", "off"):
            result = run("video-fixture", CLIP, "--managed-plugins", STREAMING_CORE_SANDBOX=mode,
                         STREAMING_PLUGIN_GPU=args.gpu or "0000:00:02.0", STREAMING_TEST_SENTINEL="1")
            assert result.stderr.count(f"{package}: independent SDK User worker") == 1, result
            assert result.stderr.count("core.client: shared SDK User worker") == int(mode == "on"), result
            assert "video.filter.worker" not in result.stderr and "submitted 60" in result.stdout, result
            hashes = re.findall(r"SHA-256: ([0-9a-f]{64})", result.stdout)
            assert hashes[0] == baseline[0] and hashes[1] != baseline[1], result
        manage("uninstall", package)
    if args.qt:
        # The Qt inbox must select the checked executable for this binding.
        # Exercise both core modes while retaining the legacy GPU preferences.
        (inbox / "levels.so").unlink()
        shutil.copyfile(probe, inbox / "levels.worker")
        (inbox / "levels.json").write_text(json.dumps(dict(binding, contract="video-filter-worker/1")))
        result = subprocess.run([root / "test-sandbox"], env=env, cwd=root,
                                text=True, capture_output=True, timeout=25)
        assert result.returncode == 0 and result.stderr.count(
            f"{ID}: independent SDK User worker") == 2, result

    # A failed frame must retire only the third-party process, without
    # dropping pictures or switching to a less restricted loader.
    crash = root / "crash.worker"
    compile_plugin(crash, r"""
int main(void) {
    unsigned length;
    check(fread(&length, 4, 1, stdin) && length < 65536);
    char config[65536];
    check(fread(config, length, 1, stdin));
    check(fwrite("STFILT01", 8, 1, stdout) && !fflush(stdout));
    check(fread(config, 56, 1, stdin));
    _exit(8);
}
""", executable=True)
    crash_binding = root / "crash.json"
    crash_binding.write_text(json.dumps(dict(binding, contract="video-filter-worker/1")))
    manage("install-native", crash_binding, crash)
    manage("enable", ID)
    assert play(worker_failed=True) == baseline
    manage("uninstall", ID)
    print("Independent SDK filter identities, empty User grants and core opt-out passed")

    # A standalone /1 provider can omit the optional proposal tail and still
    # run its constructor and configuration inside its own timing sandbox.
    pacing = core / "core.vrr.independent.so"
    declaration = SDK / "modules/client/core-vrr/video-pacing.json"
    manifest = core / "video-pacing.independent.json"
    manifest.write_text(json.dumps(dict(json.loads(declaration.read_text()), id=pacing.stem)))
    compile_plugin(pacing, isolated_or_native + '#include "tests/pacing_behind.c"')
    result = run("plugins", "check-pacing")
    assert f"{pacing.stem}: independent SDK User pacing worker" in result.stderr, result
    assert "timing proposals false" in result.stderr and not marker.exists(), result
    result = refused("plugins", "check-pacing", "--require-timing-proposals")
    assert "requires a pacing provider with timing proposals" in result.stderr, result
    manifest.unlink()
    pacing.unlink()
    print("Independent SDK User timing policy and optional callback checks passed")

    # A package cannot substitute code into either embedded GPU policy.
    compile_plugin(core / "core.vrr.so", native_marker + '#include "tests/pacing_behind.c"')
    compile_plugin(core / "core.video-repair.fsr3.so", native_marker + """
#include "repair_provider.h"
static void *start(const StreamingOpenV1 *info) { return malloc(1); }
static void reset(void *ctx) {}
static int32_t repair(void *ctx, const StreamingRepairFrameV1 *frame, uint32_t *rtp) { return 0; }
STREAMING_MEDIA_EXPORT const StreamingMediaV1 *streaming_get_media_v1(void) {
    static const StreamingRepairMediaV1 table = {
        .base = {.version = STREAMING_MEDIA_ABI, .size = sizeof(table),
                 .id = "core.video-repair.fsr3", .contract = "video-repair/1",
                 .open = start, .close = free, .reset = reset},
        .repair = repair
    };
    return &table.base;
}
""")
    for owner, source, command in [
        ("core.vrr", "core-vrr/video-pacing.json", "check-pacing"),
        ("core.video-repair.fsr3", "core-repair/video-repair.json", "check-media"),
    ]:
        declaration = SDK / "modules/client" / source
        manifest = core / declaration.name
        shutil.copyfile(declaration, manifest)
        worker = core / f"{owner}.worker"
        extra = ["--require-timing-proposals"] if command == "check-pacing" else []
        for planted in (False, True):
            if planted:
                shutil.copy2(probe, worker)
            result = run("plugins", command, *extra)
            assert result.stderr.count("core.client: shared SDK User worker") == 1, result
            assert f"{owner}: core channel" in result.stderr and not marker.exists(), result
        result = native("plugins", command)
        assert "core.client:" not in result.stderr, result
        if args.core_plugins:
            shutil.copy2(args.core_plugins / f"{owner}.so", core)
            run("plugins", command, *extra)
            run("plugins", command, *extra, STREAMING_CORE_SANDBOX="off")
        manifest.write_text(json.dumps(dict(json.loads(declaration.read_text()), privileges={"level": "admin"})))
        refused("plugins", command)
        refused("plugins", command, STREAMING_CORE_SANDBOX="off")
        manifest.unlink()
        print(f"{owner} embedded User isolation and native opt-out passed")

    # The linked GameStream provider can read the selected profile and
    # create the pairing lock. Both checks stop before any network operation.
    result = run("list-apps", address, success=False)
    assert "invalid pairing profile" in result.stderr, result
    result = run("pair", address, success=False)
    assert "pairing profile already exists" in result.stderr and profile.with_suffix(".lock").exists(), result

    # A legacy host must stay unloaded until explicit native opt-out. Even
    # then, defer the session library until the host authorizes a stream.
    for role in ("host-provider", "session-provider"):
        (core / f"{role}.json").write_text(json.dumps(
            dict(id=f"core.{role}.test", name=role, contract=f"{role}/1")))
    compile_plugin(core / "core.session-provider.test.so", """
__attribute__((constructor)) static void unexpected_load(void) { _exit(87); }
""")
    compile_plugin(core / "core.host-provider.test.so", native_marker + """
#include "stream_provider.h"
static void *start(const StreamingOpenV1 *info) { return malloc(1); }
static int32_t request(void *ctx, const char *op, const uint8_t *args, size_t n,
                       StreamingWriteV1 reply, void *dst) {
    if (!strcmp(op, "authorize")) return -42;
    return reply(dst, (const uint8_t *)op, strlen(op));
}
STREAMING_MEDIA_EXPORT const StreamingMediaV1 *streaming_get_media_v1(void) {
    static const StreamingHostProviderV1 host = {
        .base = {.version = STREAMING_MEDIA_ABI, .size = sizeof(host),
                 .id = "core.host-provider.test", .contract = "host-provider/1",
                 .open = start, .close = free},
        .call = request
    };
    return &host.base;
}
""")
    session_binding = core / "session-provider.json"
    original = session_binding.read_bytes()
    session_binding.unlink()
    partial = refused("probe", address, STREAMING_CORE_SANDBOX="off")
    assert "must be selected together" in partial.stderr, partial
    session_binding.write_bytes(original)
    for command in ("discover", "probe", "pair", "ui-pair-v1", "ui-status-v1", "ui-library-v3"):
        params = [] if command == "discover" else [address]
        refused(command, *params, STREAMING_PLUGIN_SANDBOX="off")
        result = native(command, *params)
        assert result.stdout == command, result
    refused("stream", address, "1")
    result = run("stream", address, "1", success=False, STREAMING_CORE_SANDBOX="off")
    assert "failed authorize (-42)" in result.stderr and marker.exists(), result
    print("GameStream pairing and alternate provider admission passed")


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run this test with Python assertions enabled")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("backend", type=Path)
    parser.add_argument("--core-plugins", type=Path, help="also test native VRR and FSR libraries")
    parser.add_argument("--qt", type=Path, help="test-sandbox built from ui/windows/tests/sandbox.pro")
    parser.add_argument("--guest", action="store_true", help="requires unprivileged user namespaces")
    parser.add_argument("--gpu", help="PCI address, requires libdrm headers and access to its render node")
    with tempfile.TemporaryDirectory() as directory:
        test(parser.parse_args(), Path(directory))
