#pragma once
#include <QDir>
#include <QFile>
#include <QProcess>
#include <QRegularExpression>

#if defined(Q_OS_WIN) && defined(TSUKI_ISOLATED_WINDOWS_LAUNCHER)
#include "../backendpath.h"
#include <QFileInfo>
#endif

#if defined(Q_OS_LINUX) || defined(TSUKI_ISOLATED_WINDOWS_LAUNCHER)
namespace Isolated {

// Only the host's compiled resources are registered at this point. Never pass
// packaged code to an interpreter outside the sandbox.
inline bool start(QProcess &process, const QDir &core, const QString &id, bool smoke) {
  static const QRegularExpression allowed(
      QStringLiteral(R"(\Acore\.launcher-ui(?:\.[a-z][a-z0-9-]*)+\z)"));
  if (!core.isAbsolute() || id.size() > 64 || !allowed.match(id).hasMatch()) return false;
#ifdef Q_OS_LINUX
  QByteArray bootstrap;
  for (const auto *name : {"encoder.py", "process_filter.py", "isolated/launch.py"}) {
    QFile file(QStringLiteral(":/m7-settings/") + QString::fromLatin1(name));
    if (!file.open(QFile::ReadOnly)) return false;
    bootstrap += file.readAll() + '\n';
    if (file.error() != QFileDevice::NoError) return false;
  }
  QProcessEnvironment env;
  env.insert("LC_ALL", "C");
  process.setProcessEnvironment(env);
  process.setWorkingDirectory("/");
  process.start("/usr/bin/python3", {"-I", "-S", "-c", QString::fromUtf8(bootstrap),
                                    core.absolutePath(), id, smoke ? "1" : "0"});
#elif defined(Q_OS_WIN)
  // The trusted backend selects and seals the active package itself, then
  // relays these pipes to the SDK AppContainer. Never pass it a plugin path.
  if (core != QDir(QCoreApplication::applicationDirPath() + "/core-plugins")) return false;
  const auto program = QDir::cleanPath(launcherBackendPath());
  const auto directory = QFileInfo(program).absolutePath();
  QProcessEnvironment env;
  env.insert("PATH", QDir::toNativeSeparators(directory));
  env.insert("M7_CORE_SANDBOX", "on");
  process.setProcessEnvironment(env);
  process.setWorkingDirectory(directory);
  process.start(program, {smoke ? "--isolated-launcher-smoke" : "--isolated-launcher", id});
#endif
  return process.waitForStarted(3000);
}

} // namespace Isolated
#endif
