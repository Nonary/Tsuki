// Run only inside the disposable package created by test-plugin-sandbox.py.
#include "../launcherplugins.h"
#include "../pluginsandbox.h"
#include <QEventLoop>

int main(int argc, char **argv) {
  QCoreApplication::setOrganizationName("Moonlight7");
  QCoreApplication::setApplicationName("Moonlight7");
  if (!enterLauncherSandbox(false)) return 1;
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
  configurePluginWorker(viewer, true);
  viewer.setProcessChannelMode(QProcess::ForwardedChannels);
  viewer.start(program, {"video-fixture", "core-plugins/test.h264au", "--managed-plugins"});
  if (!viewer.waitForFinished(12000) || viewer.exitStatus() != QProcess::NormalExit || viewer.exitCode()) return 8;
  return run("uninstall", {row["id"]}) ? 0 : 9;
}
