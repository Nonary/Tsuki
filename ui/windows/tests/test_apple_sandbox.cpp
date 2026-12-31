// Run against a packaged scene and a launcher without scene entitlements.
#include <QTemporaryDir>
#include "../isolated/apple.h"
#include "../../../sdk/client/qt/pluginsandbox.h"

int main(int argc, char **argv) {
  QCoreApplication app(argc, argv);
  if (argc != 3 || !Isolated::signedSceneWorker(argv[1]) ||
      Isolated::signedSceneWorker(argv[2]) || Isolated::sceneConfined()) return 1;
  QTemporaryDir tmp;
  if (!tmp.isValid()) return 2;
  app.setOrganizationName("Test");
  app.setApplicationName("Scene");
  QSettings::setDefaultFormat(QSettings::IniFormat);
  QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, tmp.path());
  StreamingQt::PermissionSettings prefs;
  const QString grant = "core.video-draw.test.panel@core.controller-source.test.pads=hardware";
  const QString scene = "core.launcher-ui.test.gamepad";
  qputenv("STREAMING_DRAW_GPU", "core.video-draw.unrelated=hardware");
  qputenv("TSUKI_GAMEPAD_UI_STREAM", "private");
  qputenv("STREAMING_LAUNCHER_UI", "untrusted");
  if (!initializePluginRuntime(false) || !coreSandboxActive()) return 3;
  QProcess child;
  auto check = [&](bool stream, const QString &saved, const QString &expected) {
    prefs.setValue("launcher/v1/drawGpu", saved);
    prefs.sync();
    configurePluginWorker(child, stream, scene);
    const auto env = child.processEnvironment();
    return env.value("STREAMING_DRAW_GPU") == expected &&
           env.value("STREAMING_LAUNCHER_UI") == (stream ? scene : QString{}) &&
           !env.contains("TSUKI_GAMEPAD_UI_STREAM");
  };
  if (!check(false, grant, {}) || !check(true, {}, {}) || !check(true, grant, grant) ||
      !check(true, grant + "," + grant, {}) || !check(true, grant + ",*=hardware", {}) ||
      !check(true, "core.video-draw.test=0000:00:02.0", {})) return 4;
  qInfo("PASS sealed scene identity, stream-only GPU selection, private environment and malformed grants");
}
