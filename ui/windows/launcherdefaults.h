#pragma once

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSet>
#include <QVariant>

// Presentation defaults belong to the selected launcher-ui/1 scene. The shell
// still owns persistent preferences, recovery, permissions and network policy.
struct LauncherDefaults {
  QVariantList languages;
  QString displayMode = "windowed";
  bool controllerFullscreen = true;
  bool reducedMotion = false;
  int recentLimit = 20;

  bool knownLanguage(const QString &id) const {
    if (id == "auto") return true;
    for (const auto &entry : languages)
      if (entry.toMap().value("key").toString() == id) return true;
    return false;
  }
  static bool validMode(const QString &mode) {
    return mode == "windowed" || mode == "maximized" || mode == "fullscreen";
  }
  static LauncherDefaults parse(const QByteArray &data) {
    const auto obj = QJsonDocument::fromJson(data).object();
    if (obj.value("version").toInt() != 1) return {};
    const auto entries = obj.value("languages").toArray();
    if (entries.size() > 128) return {};
    static const QRegularExpression code(R"(\A[a-z]{2,3}(?:_[A-Z]{2})?\z)");
    LauncherDefaults result;
    QSet<QString> seen;
    for (const auto &entry : entries) {
      const auto row = entry.toObject();
      const auto id = row.value("key").toString();
      const auto label = row.value("label").toString();
      if (!code.match(id).hasMatch() || seen.contains(id) || label.isEmpty() || label.size() > 80)
        return {};
      seen.insert(id);
      result.languages.append(QVariantMap{{"key", id}, {"label", label}});
    }
    if (!seen.contains("en")) return {};
    const auto mode = obj.value("displayMode").toString();
    if (validMode(mode)) result.displayMode = mode;
    result.controllerFullscreen = obj.value("controllerFullscreen").toBool(true);
    result.reducedMotion = obj.value("reducedMotion").toBool(false);
    const int limit = obj.value("recentLimit").toInt();
    if (limit >= 1 && limit <= 20) result.recentLimit = limit;
    return result;
  }
  static LauncherDefaults load() {
    for (const auto *path : {":/launcher-defaults.json", ":/streaming-settings/launcher-defaults.json"}) {
      QFile file(path);
      if (file.open(QIODevice::ReadOnly) && file.size() <= 32768) {
        auto defaults = parse(file.readAll());
        if (!defaults.languages.isEmpty()) return defaults;
      }
    }
    return {};
  }
};
