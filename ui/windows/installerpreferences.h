#pragma once

#include "../../sdk/client/qt/coreupdates.h"
#include "../../sdk/client/qt/generationpath.h"
#include <QDir>
#include <QFileInfo>
#ifdef Q_OS_WIN
#include <qt_windows.h>
#endif

namespace TsukiSetup {

// Resolve before initializePluginRuntime reads QSettings, even when
// launched from another working directory. Never fall back to installed
// preferences if the portable data directory has become inaccessible.
inline bool configurePortable(const QString &root, QString &data) {
  const QFileInfo marker(root + "/portable.dat");
  if (!marker.exists() && !marker.isSymLink()) return true;
  if (!marker.isFile() || marker.isSymLink() || marker.isJunction()) return false;
  data = QDir(root).filePath("data");
  const QFileInfo profile(data);
  if (profile.isSymLink() || profile.isJunction() || !QDir().mkpath(data)) return false;
  QSettings::setDefaultFormat(QSettings::IniFormat);
  for (auto scope : {QSettings::UserScope, QSettings::SystemScope})
    QSettings::setPath(QSettings::IniFormat, scope, data);
  return QSettings().isWritable();
}

#ifdef Q_OS_WIN
inline bool configureLauncher(QString &data) {
  wchar_t path[32768];
  const DWORD size = GetModuleFileNameW(nullptr, path, 32768);
  if (!size || size >= 32768) return false;
  const auto ui = QFileInfo(QString::fromWCharArray(path, int(size))).absoluteDir();
  return configurePortable(StreamingQt::portablePackage(ui.absoluteFilePath("..")), data);
}
#endif

// Only an MSI-registered installation participates. Portable copies can use
// the same pairing profile without consuming setup's pending selection.
inline QString installedRoot(const QSettings &machine, const QString &appDir) {
  if (!machine.contains("SourceSHA256")) return {};
  QString path = machine.value("InstallFolder").toString();
  if (path.isEmpty()) { // Installers before 1.0.6 used a fixed destination.
    const auto base = qEnvironmentVariable("ProgramFiles");
    if (base.isEmpty()) return {};
    path = QDir(base).filePath("Tsuki");
  }
  const auto root = QDir::cleanPath(QDir::fromNativeSeparators(path));
  if (!QDir::isAbsolutePath(root) || QDir(appDir) != QDir(root + "/UI")) return {};
  return root;
}

// Only a per-user generation of a registered installation may consume
// the installer's pending channel. This grants no helper execution rights.
inline bool installedGeneration(const QSettings &machine, const QString &ui, const QString &local) {
  if (!machine.contains("SourceSHA256") || local.isEmpty() || !QDir::isAbsolutePath(local)) return false;
  const auto root = QDir(local).filePath("Tsuki/v1/pre-release");
  const auto relative = QDir(root).relativeFilePath(ui);
  static const QRegularExpression selected(R"(\A[a-f0-9]{16}/image/UI\z)");
  return selected.match(relative).hasMatch();
}

inline QString choice(const QString &channel) {
  if (channel == "stable") return "Stable";
  if (channel == "pre-release") return "Pre-Release";
  return {};
}

// The companion owns the schedule. Do not start a tick on the old channel
// while setup's choice is waiting, or override operator-managed feeds.
inline void start(StreamingQt::CoreUpdates &updates, QSettings &preferences) {
  using StreamingQt::CoreUpdates;
  const auto pending = preferences.value("PendingChannel").toString();
  QObject::connect(&updates, &CoreUpdates::reportChanged, &preferences, [&] {
    if (updates.operation() != "channel") return;
    const auto selected = choice(updates.report().value("channel").toString());
    if (selected.isEmpty()) return;
    preferences.remove("PendingChannel");
    preferences.setValue("LastChannel", selected);
    const auto automatic = preferences.value("Channel").toString();
    if ((automatic == "Stable" || automatic == "Pre-Release") && automatic != selected) {
      preferences.setValue("LastCheck", qlonglong(0));
      preferences.setValue("Channel", selected);
    }
    preferences.sync();
  });
  if (pending == "Stable" || pending == "Pre-Release") {
    QObject::connect(&updates, &CoreUpdates::changed, &preferences,
                     [&, pending, waiting = true]() mutable {
      if (!waiting || !updates.operation().isEmpty()) return;
      waiting = false;
      if (!updates.error().isEmpty()) return; // Retry on the next launch.
      const auto current = choice(updates.report().value("channel").toString());
      if (!current.isEmpty() && current != pending) {
        updates.run("channel", pending.toLower());
        return;
      }
      if (current == pending) {
        preferences.remove("PendingChannel");
        preferences.setValue("LastChannel", current);
        preferences.sync();
      }
      updates.run("tick");
    });
    updates.run("status");
  }
  updates.start();
}

} // namespace TsukiSetup
