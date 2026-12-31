#pragma once

#include "../clientbridge.h"
#include "../launcherupdates.h"
#include <QGuiApplication>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QWindow>
#include <memory>

namespace Isolated {

// Lives in the trusted launcher. No action, path, URL or callback below is
// part of the scene protocol. Loading the view never starts a recording.
class LauncherTools final : public QObject {
  Q_OBJECT
  Q_PROPERTY(QString endpoint READ endpoint NOTIFY changed)
  Q_PROPERTY(bool recording READ recording NOTIFY changed)
  Q_PROPERTY(bool exporting READ exporting NOTIFY changed)
  Q_PROPERTY(QString notice READ notice NOTIFY changed)

  QQmlEngine &engine;
  QWindow &launcher;
  Client &client;
  LauncherUpdates &updates;
  std::unique_ptr<QWindow> panel;
  QString scope, identity, message;
  bool tracing = false, pending = false;

  bool available() const {
    return launcher.isVisible() && !launcher.property("sessionOwnsInput").toBool() &&
           !client.launchContext().hosted;
  }
  void browser(bool ok) {
    message = ok ? tr("Opened in your browser.") : tr("Could not open the page.");
  }

public:
  LauncherTools(QQmlEngine &editor, QWindow &parent, Client &backend, LauncherUpdates &releases)
      : engine(editor), launcher(parent), client(backend), updates(releases) {
    connect(&client, &Client::videoStarting, this, [this] {
      if (panel) panel->hide();
    });
    connect(&client, &Client::exported, this, [this](bool ok, const QString &result) {
      if (!pending) return;
      pending = false;
      message = ok ? tr("Saved %1").arg(result) : tr("Export failed. %1").arg(result);
      emit changed();
    });
  }

  bool visible() const { return panel && panel->isVisible(); }
  QString endpoint() const { return scope; }
  bool recording() const { return tracing; }
  bool exporting() const { return pending; }
  QString notice() const { return message; }

  QWindow *open() {
    if (!available() || visible() || QGuiApplication::focusWindow() != &launcher ||
        !launcher.isActive()) return nullptr;
    if (!panel) {
      QQmlComponent view(&engine, QUrl("qrc:/streaming-settings/LauncherTools.qml"));
      std::unique_ptr<QObject> root(view.createWithInitialProperties({
          {"control", QVariant::fromValue(this)}, {"releases", QVariant::fromValue(&updates)}}));
      auto *window = qobject_cast<QWindow *>(root.get());
      if (!window) {
        qWarning().noquote() << "Cannot open launcher tools" << view.errorString();
        return nullptr;
      }
      root.release();
      panel.reset(window);
      panel->setTransientParent(&launcher);
      panel->setModality(Qt::WindowModal);
    }
    scope = client.recordingScope();
    identity = client.libraryIdentity();
    tracing = QJsonValue::fromVariant(client.videoProfile(scope).value("tracing")).toBool();
    message.clear();
    emit changed();
    panel->setScreen(launcher.screen());
    panel->show();
    panel->requestActivate();
    return panel.get();
  }

  Q_INVOKABLE void activate(const QString &action) {
    if (!visible() || !available() || !panel->isActive() ||
        QGuiApplication::focusWindow() != panel.get()) return;
    message.clear();
    if (action == "plugins") {
      panel->hide();
      client.plugins()->showSettings();
    } else if (action == "record") {
      if (client.libraryIdentity() != identity || !client.updateRecording(scope, tracing, !tracing)) {
        message = tr("Could not save. Wait for the launcher to finish, then reopen this window.");
      } else {
        tracing = !tracing;
        message = tracing ? tr("Recording will start with the next stream.") : tr("Recording is off.");
      }
    } else if (action == "export" && !pending) {
      pending = client.exportLatest();
      if (!pending) message = tr("Disconnect and wait for the current task to finish before exporting.");
    } else if (action == "folder") {
      const auto folder = client.diagnosticsFolder();
      if (!folder.isLocalFile() || !QDesktopServices::openUrl(folder))
        message = tr("No diagnostics folder could be opened.");
    } else if (action == "check") updates.check();
    else if (action == "download") browser(updates.openDownload());
    else if (action == "dismiss") updates.dismiss();
    else if (action == "automatic") updates.setAutomaticChecks(!updates.automaticChecks());
    else if (action == "preview") updates.setNotifyPrereleases(!updates.notifyPrereleases());
    else if (action == "guide") browser(updates.openSetupGuide());
    else if (action == "community") browser(updates.openCommunity());
    emit changed();
  }

signals:
  void changed();
};

} // namespace Isolated
