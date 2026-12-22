#pragma once
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QResource>
#include <QUrl>

// launcher-ui/1 is a trusted *application package* slot. A repository, a
// preference or a CLI URL must never be able to select executable QML.
struct LauncherUi {
  QUrl scene;
  QString id;
};

inline LauncherUi loadLauncherUi(const QDir &directory) {
  QFile binding(directory.filePath("launcher-ui.json"));
  if (!binding.open(QIODevice::ReadOnly)) return {};
  const auto bytes = binding.read(4097);
  if (bytes.size() > 4096) return {};
  const auto descriptor = QJsonDocument::fromJson(bytes).object();
  const auto id = descriptor.value("id").toString();
  const auto name = descriptor.value("name").toString();
  static const QRegularExpression allowed(QStringLiteral(R"(\Acore\.launcher-ui(?:\.[a-z][a-z0-9-]*)*\z)"));
  if (descriptor.value("contract").toString() != "launcher-ui/1" ||
      id.size() > 64 || !allowed.match(id).hasMatch() ||
      name.trimmed().isEmpty() || name.toUtf8().size() > 128) return {};
  for (auto ch : name) if (ch.category() == QChar::Other_Control) return {};
  const auto artifact = directory.filePath(id + ".rcc");
  if (!QResource::registerResource(artifact)) return {};
  if (!QFile::exists(":/Main.qml")) {
    QResource::unregisterResource(artifact);
    return {};
  }
  qInfo().noquote() << "[launcher] loaded" << id << "(launcher-ui/1)";
  return {QUrl(QStringLiteral("qrc:/Main.qml")), id};
}
