#pragma once

#include <qt/launcherplugins.h>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QWindow>
#include <memory>

// Lives in the host binary. A scene may supply its own form, delegate to
// this one, or omit the plugin manager altogether.
class PluginSettingsHost {
  QQmlEngine &engine;
  StreamingQt::LauncherPlugins &manager;
  std::unique_ptr<QWindow> window;

public:
  PluginSettingsHost(QQmlEngine &engine, StreamingQt::LauncherPlugins &manager)
      : engine(engine), manager(manager) {}

  QWindow *open(QWindow *parent, const QString &owner) {
    if (!window) {
      QQmlComponent component(&engine, QUrl("qrc:/streaming-settings/PluginSettingsWindow.qml"));
      std::unique_ptr<QObject> root(component.createWithInitialProperties(
          {{"manager", QVariant::fromValue(&manager)}}));
      auto *w = qobject_cast<QWindow *>(root.get());
      if (!w) {
        qCritical().noquote() << "Cannot open plugin settings" << component.errorString();
        return nullptr;
      }
      root.release();
      window.reset(w);
    }
    if (parent != window.get())
      window->setTransientParent(parent);
    QMetaObject::invokeMethod(window.get(), "openFor", Q_ARG(QVariant, QVariant(owner)));
    return window.get();
  }
};
