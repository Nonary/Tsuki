#pragma once
#include <QDir>
#include <QFile>
#include <QProcess>
#include <QRegularExpression>
#ifdef Q_OS_MACOS
#include "apple.h"
#endif

#if defined(Q_OS_WIN) && defined(TSUKI_ISOLATED_WINDOWS_LAUNCHER)
#include "../backendpath.h"
#include <QFileInfo>
#include <qt_windows.h>
#endif

#if defined(Q_OS_LINUX) || defined(Q_OS_MACOS) || defined(TSUKI_ISOLATED_WINDOWS_LAUNCHER)
namespace Isolated {

// Only the host's compiled resources are registered at this point. Never pass
// packaged code to an interpreter outside the sandbox.
inline bool start(QProcess &process, const QDir &core, const QString &id, bool smoke) {
  static const QRegularExpression allowed(
      QStringLiteral(R"(\Acore\.launcher-ui(?:\.[a-z][a-z0-9-]*)+\z)"));
  if (!core.isAbsolute() || id.size() > 64 || (id != "core.launcher-ui" && !allowed.match(id).hasMatch())) return false;
#ifdef Q_OS_MACOS
  return startApple(process, core, id, smoke);
#elif defined(Q_OS_LINUX)
  QByteArray bootstrap;
  for (const auto *name : {"encoder.py", "process_filter.py", "isolated/launch.py"}) {
    QFile file(QStringLiteral(":/streaming-settings/") + QString::fromLatin1(name));
    if (!file.open(QFile::ReadOnly)) return false;
    bootstrap += file.readAll() + '\n';
    if (file.error() != QFileDevice::NoError) return false;
  }
  QProcessEnvironment env;
  env.insert("LC_ALL", "C");
  // Only the trusted bootstrap reads this override. The scene gets a
  // snapshot of the applicable timezone rules, never the parent environment.
  if (qEnvironmentVariableIsSet("TZ")) env.insert("TSUKI_ZONE", qEnvironmentVariable("TZ"));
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
  // Shell cache lookup expands %SystemDrive% in the trusted companion.
  // Without it Windows writes a literal relative directory into the signed
  // image, invalidating the next launch. Derive just the drive from the OS.
  wchar_t windowsDirectory[MAX_PATH];
  const UINT length = GetSystemWindowsDirectoryW(windowsDirectory, MAX_PATH);
  if (length < 3 || length >= MAX_PATH || windowsDirectory[1] != L':' ||
      windowsDirectory[2] != L'\\') return false;
  env.insert("SystemDrive", QString::fromWCharArray(windowsDirectory, 2));
  env.insert("PATH", QDir::toNativeSeparators(directory));
  env.insert("STREAMING_CORE_SANDBOX", "on");
  if (qEnvironmentVariableIsSet("LOCALAPPDATA"))
    env.insert("LOCALAPPDATA", qEnvironmentVariable("LOCALAPPDATA"));
  // Only the trusted companion receives the operator's config location.
  if (id == "core.launcher-ui" && qEnvironmentVariableIsSet("STREAMING_MODULES"))
    env.insert("STREAMING_MODULES", qEnvironmentVariable("STREAMING_MODULES"));
  process.setProcessEnvironment(env);
  process.setWorkingDirectory(directory);
  process.start(program, {smoke ? "--isolated-launcher-smoke" : "--isolated-launcher", id});
#endif
  return process.waitForStarted(3000);
}

} // namespace Isolated
#endif
