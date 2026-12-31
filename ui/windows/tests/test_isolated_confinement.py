#!/usr/bin/env python3
"""Run the Linux launcher sandbox with a disposable Qt Quick package."""

from pathlib import Path
from datetime import datetime, timezone
import os
import shlex
import subprocess
import tempfile
from zoneinfo import ZoneInfo


CHECK = r"""
#include "isolated/sandbox.h"
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQuickWindow>
#include <QResource>
#include <sys/prctl.h>
#include <unistd.h>

int main(int argc, char **argv) {
  if (argc > 1 && QByteArray(argv[1]) == "--isolated-scene") {
    QGuiApplication app(argc, argv);
    if (app.applicationFilePath() != "/app/tsuki-launcher" ||
        app.platformName() != "offscreen" || qgetenv("STREAMING_CORE_SANDBOX") != "on" ||
        qEnvironmentVariableIsSet("LAUNCHER_TEST_PRIVATE") ||
        prctl(PR_GET_NO_NEW_PRIVS, 0, 0, 0, 0) != 1 ||
        prctl(PR_GET_SECCOMP, 0, 0, 0, 0) != 2) return 11;
    auto child = fork();
    if (!child) _exit(1);
    if (child != -1 || errno != EPERM) return 12;
    for (auto path : {"/home", "/run", "/dev/input", "/dev/dri", "/etc/passwd", "/usr/share/zoneinfo",
                      "/proc/self", "/app/Publisher/Console/private"})
      if (QFile::exists(path)) return 13;
    QFile home(QDir::home().filePath("state")), scene("/app/scene.rcc");
    if (!home.open(QFile::WriteOnly) || scene.open(QFile::Append) ||
        !QFile::exists("/app/Publisher/Console/qmldir") ||
        !QFile::exists("/app/Publisher/Console/libpublisher-console.so")) return 14;
    if (!QResource::registerResource(scene.fileName())) return 15;
    QQmlApplicationEngine engine;
    engine.load(QUrl("qrc:/Main.qml"));
    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().value(0));
    if (!window) return 16;
    if (qEnvironmentVariableIsSet("TSUKI_ZONE") || qEnvironmentVariableIsSet("TZ") ||
        QFile("/etc/localtime").open(QFile::WriteOnly)) return 18;
    printf("%d %d\n", window->property("winter").toInt(), window->property("summer").toInt());
    app.processEvents();
    return window->grabWindow().pixelColor(10, 10) == QColor("#315aff") ? 0 : 17;
  }

  QCoreApplication app(argc, argv);
  qputenv("LAUNCHER_TEST_PRIVATE", "private");
  QProcess process;
  const QDir core(QDir::current().filePath("core-plugins"));
  if (Isolated::start(process, core, "core.launcher-ui../console", false)) return 1;
  if (!Isolated::start(process, core, "core.launcher-ui.publisher.console", true)) return 2;
  if (!process.waitForFinished(15000) || process.exitStatus() != QProcess::NormalExit) return 3;
  if (process.exitCode()) fprintf(stderr, "%s", process.readAllStandardError().constData());
  printf("%s", process.readAllStandardOutput().constData());
  return process.exitCode();
}
"""


def main():
    ui = Path(__file__).resolve().parents[1]
    rcc = Path(subprocess.check_output(
        ["qmake6", "-query", "QT_HOST_LIBEXECS"], text=True).strip()) / "rcc"
    qt = shlex.split(subprocess.check_output(
        ["pkg-config", "--cflags", "--libs", "Qt6Quick"], text=True))
    with tempfile.TemporaryDirectory() as folder:
        root = Path(folder)
        helper = root / "Publisher/Console"
        helper.mkdir(parents=True)
        for name in ("qmldir", "libpublisher-console.so", "private"):
            (helper / name).write_text("fixture")
        scene = root / "core-plugins/core.launcher-ui.publisher.console.rcc"
        scene.parent.mkdir()
        (root / "main.cpp").write_text(CHECK)
        (root / "Main.qml").write_text(
            'import QtQuick\nWindow { visible: true; width: 200; height: 120; color: "#315aff"; '
            'property int winter: new Date(1767225600000).getTimezoneOffset(); '
            'property int summer: new Date(1782864000000).getTimezoneOffset() }')
        (root / "scene.qrc").write_text('<RCC><qresource><file>Main.qml</file></qresource></RCC>')
        subprocess.run([rcc, "--binary", "scene.qrc", "-o", scene], cwd=root, check=True)
        subprocess.run([rcc, ui / "plugin-settings.qrc", "-o", "policy.cpp"], cwd=root, check=True)
        subprocess.run(["c++", "-std=c++17", "-fPIC", "-I", ui, "main.cpp", "policy.cpp",
                        "-o", "launcher", *qt], cwd=root, check=True)
        with open("/etc/localtime", "rb") as system:
            local = ZoneInfo.from_file(system)
        for name, zone in [(None, local), ("America/New_York", ZoneInfo("America/New_York")),
                           ("Etc/UTC", timezone.utc)]:
            env = os.environ.copy()
            env.pop("TZ", None)
            if name:
                env["TZ"] = name
            offsets = subprocess.check_output(["./launcher"], cwd=root, timeout=20, env=env, text=True)
            expected = [-int(datetime(2026, month, 1, tzinfo=timezone.utc).astimezone(zone)
                             .utcoffset().total_seconds() / 60) for month in (1, 7)]
            assert list(map(int, offsets.split())) == expected, (name, offsets, expected)

        # Valid file contents must not make a symlink eligible as an artifact.
        for artifact in (scene, helper / "libpublisher-console.so"):
            copy = artifact.rename(root / artifact.name)
            artifact.symlink_to(copy)
            denied = subprocess.run(["./launcher"], cwd=root, capture_output=True, timeout=20)
            if denied.returncode != 1 or b"Refusing a linked launcher artifact" not in denied.stderr:
                raise RuntimeError(f"Unexpected symlink result: {denied}")
            copy.replace(artifact)
    print("Isolated scene rendered. Host data, subprocesses and linked artifacts refused.")


if __name__ == "__main__":
    main()
