#pragma once

#include <qt/padrouter.h>
#include <QGuiApplication>
#ifdef Q_OS_LINUX
#include <QQuickWindow>
#endif

// Report native input only for the launcher and host editor. Pad key pulses are non-spontaneous.
class LauncherApplication : public QGuiApplication {
public:
  using QGuiApplication::QGuiApplication;
  QPointer<QWindow> launcher, settings;

  void setLauncherWindow(QWindow *window) {
    launcher = window;
#ifdef Q_OS_LINUX
    // The launcher stays alive for the entire stream. Let Qt drop its
    // textures and render targets while the viewer owns the display.
    if (auto *quick = qobject_cast<QQuickWindow *>(window)) {
      quick->setPersistentGraphics(false);
      quick->setPersistentSceneGraph(false);
      QObject::connect(quick, &QWindow::visibleChanged, quick, [quick](bool visible) {
        // Run after the hide event, unless playback has already ended.
        if (!visible && !quick->isVisible())
          quick->releaseResources();
      }, Qt::QueuedConnection);
    }
#endif
  }

  bool notify(QObject *target, QEvent *event) override {
    if (target && (target == launcher || target == settings) && event->spontaneous()) {
      if (const char *method = StreamingQt::LauncherInput::physicalMethod(event))
        QMetaObject::invokeMethod(target, "markPhysicalInput",
                                  Q_ARG(QVariant, QVariant(QString::fromLatin1(method))));
    }
    return QGuiApplication::notify(target, event);
  }
};
