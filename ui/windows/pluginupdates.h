#pragma once

#include <QDateTime>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QSettings>
#include <QTimer>
#include <functional>

// The launcher owns scheduling only. The companion selects trusted sources
// from the current profile and commits verified packages for the next use.
class PluginUpdates final : public QObject {
public:
  static constexpr auto enabledKey = "plugins/v1/automaticUpdates";
  static constexpr auto checkedKey = "plugins/v1/lastUpdateCheck";

  explicit PluginUpdates(const QString &backend, std::function<void()> changed)
      : program(backend) {
    worker.setStandardInputFile(QProcess::nullDevice());
    worker.setStandardErrorFile(QProcess::nullDevice());
    connect(&clock, &QTimer::timeout, this, [this] { check(); });
    connect(&worker, &QProcess::finished, this, [this, changed](int code, auto status) {
      const auto reply = QJsonDocument::fromJson(worker.readAllStandardOutput()).object();
      const int count = reply.value("updated").toInt(-1);
      if (code || status != QProcess::NormalExit || count < 0) return;
      QSettings settings;
      settings.setValue(checkedKey, QDateTime::currentSecsSinceEpoch());
      if (count > 0) changed();
    });
  }

  ~PluginUpdates() override {
    worker.disconnect(this);
    if (worker.state() != QProcess::NotRunning) {
      worker.kill();
      worker.waitForFinished(1000);
    }
  }

  void start() {
    if (clock.isActive()) return;
    clock.start(60000);
    check();
  }

  void check() {
    QSettings settings;
    settings.sync();
    if (settings.status() != QSettings::NoError || !settings.value(enabledKey, true).toBool()) {
      if (worker.state() != QProcess::NotRunning) worker.kill();
      return;
    }
    const auto now = QDateTime::currentSecsSinceEpoch();
    const auto last = settings.value(checkedKey).toLongLong();
    if ((last <= now && last > now - 6 * 60 * 60) || worker.state() != QProcess::NotRunning)
      return;
    worker.start(program, {"plugins", "auto-update"});
  }

private:
  const QString program;
  QProcess worker;
  QTimer clock;
};
