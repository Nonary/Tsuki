// Run only inside the disposable package created by test-plugin-sandbox.py.
#include <qt/launcherplugins.h>
#include "../backendpath.h"
#include <qt/pluginsandbox.h>
#include <QEventLoop>
using StreamingQt::LauncherPlugins;

int main(int argc, char **argv) {
  QCoreApplication::setOrganizationName("Tsuki");
  QCoreApplication::setApplicationName("Tsuki");
  // Ignore old opt-outs and override any shell value with the startup profile.
  const bool native = argc == 2 && QByteArray(argv[1]) == "--native";
  if (QSettings().value("launcher/v1/sandboxedPlugins", true).toBool()) return 13;
  qputenv("STREAMING_PLUGIN_SANDBOX", "off");
  qputenv("STREAMING_CORE_SANDBOX", native ? "on" : "off");
  qputenv("STREAMING_PLUGIN_GUEST_ADMIN", "on");
  qputenv("STREAMING_PLUGIN_USERNS_FD", "9999");
  qputenv("STREAMING_PLUGIN_GPU", "inherited");
  qputenv("STREAMING_DRAW_GPU", "inherited");
  if (!initializePluginRuntime(false)) return 1;
  if (coreSandboxActive() == native ||
      qgetenv("STREAMING_CORE_SANDBOX") != (native ? "off" : "on")) return 10;
  QCoreApplication app(argc, argv);
  const auto program = launcherBackendPath();
  LauncherPlugins manager(program, 8000);
  const auto run = [&](QString action, QVariantList args = {}) {
    QEventLoop loop;
    QObject::connect(&manager, &LauncherPlugins::changed, &loop, [&] {
      if (!manager.busy()) loop.quit();
    });
    manager.run(action, args);
    if (manager.busy()) loop.exec();
    if (!manager.ok()) qCritical() << action << manager.code() << manager.message();
    return manager.ok();
  };
  if (!run("state") || !manager.installed().isEmpty()) return 2;
  if (manager.localFilters().value("names").toStringList() != QStringList{"levels"}) return 3;
  manager.run("install-native", {"../levels"});
  if (manager.busy() || manager.code() != "invalid_arguments") return 4;
  if (!run("install-native", {"levels"}) || manager.installed().size() != 1) return 5;
  auto row = manager.installed().first().toMap();
  if (row["enabled"].toBool() || row["packageStatus"] != "local" || !row["configurable"].toBool()) return 6;
  if (!run("enable", {row["id"]})) return 7;
  QProcess viewer;
  // Saving during a session must not change how its children launch.
  QSettings prefs;
  const QString draw = "core.video-draw.demo=0000:00:02.0";
  prefs.setValue("launcher/v1/drawGpu", draw);
  prefs.setValue(coreSandboxKey, native);
  prefs.sync();
  configurePluginWorker(viewer, false);
  for (const char *key : {"STREAMING_PLUGIN_SANDBOX", "STREAMING_PLUGIN_GUEST_ADMIN",
                          "STREAMING_PLUGIN_USERNS_FD", "STREAMING_PLUGIN_GPU", "STREAMING_DRAW_GPU"})
    if (qEnvironmentVariableIsSet(key) || viewer.processEnvironment().contains(key)) return 11;
  configurePluginWorker(viewer, true);
  const auto environment = viewer.processEnvironment();
  if (environment.value("STREAMING_DRAW_GPU") != (native ? QString{} : draw)) return 16;
  if (environment.value("STREAMING_CORE_SANDBOX") != (native ? "off" : "on")) return 14;
  if (environment.value("STREAMING_PLUGIN_GPU") != QSettings().value("launcher/v1/pluginGpu").toString() ||
      environment.contains("STREAMING_PLUGIN_GUEST_ADMIN") != QSettings().value("launcher/v1/pluginGuestAdmin").toBool())
    return 12;
  viewer.setProcessChannelMode(QProcess::ForwardedChannels);
  viewer.start(program, {"video-fixture", "core-plugins/test.h264au", "--managed-plugins"});
  if (!viewer.waitForFinished(12000) || viewer.exitStatus() != QProcess::NormalExit || viewer.exitCode()) return 8;
  if (!run("uninstall", {row["id"]})) return 9;
  // Repeat the entire local worker test after the opt-out takes effect.
  if (!native && QProcess::execute(QCoreApplication::applicationFilePath(), {"--native"})) return 15;
  return 0;
}
