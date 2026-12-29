#pragma once

#include "../launcherdefaults.h"
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSettings>

namespace Isolated {
// Only the host chooses the key. A scene can remember presentation
// values for its own UI, never alter host preferences or name a host file.
class DisplaySettings {
  QString key;
  QJsonObject data;
  bool dirty = false;

  static QJsonObject checked(const QJsonObject &message) {
    QJsonObject out;
    if (message["reducedMotion"].isBool()) out["reducedMotion"] = message["reducedMotion"];
    if (message["controllerFullscreen"].isBool())
      out["controllerFullscreen"] = message["controllerFullscreen"];
    const auto mode = message["displayMode"].toString();
    if (LauncherDefaults::validMode(mode)) out["displayMode"] = mode;
    static const QRegularExpression tag(R"(\A(?:auto|[a-z]{2,3}(?:_[A-Z]{2})?)\z)");
    const auto language = message["language"].toString();
    if (tag.match(language).hasMatch()) out["language"] = language;
    const int size = message["size"].toInt();
    if (size >= 80 && size <= 150) out["size"] = size;
    return out;
  }
public:
  void load(const QString &owner) {
    flush();
    key.clear();
    data = {};
    static const QRegularExpression id(R"(\Acore\.launcher-ui(?:\.[a-z][a-z0-9-]*)*\z)");
    if (owner.size() > 64 || !id.match(owner).hasMatch()) return;
    key = "isolatedLaunchers/v1/" + owner + "/display";
    const auto bytes = QSettings().value(key).toByteArray();
    if (bytes.size() <= 256) data = checked(QJsonDocument::fromJson(bytes).object());
  }
  QJsonObject values() const { return data; }
  void update(const QJsonObject &message) {
    if (key.isEmpty()) return;
    auto next = checked(message);
    if (!next.isEmpty() && next != data) {
      data = next;
      dirty = true;
    }
  }
  void flush() {
    if (dirty) {
      QSettings().setValue(key, QJsonDocument(data).toJson(QJsonDocument::Compact));
      dirty = false;
    }
  }
};
} // namespace Isolated
