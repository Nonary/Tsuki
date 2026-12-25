#pragma once

#include <qt/padrouter.h>
#include <QGuiApplication>

// Report native input only for the launcher and host editor. Pad key pulses are non-spontaneous.
class LauncherApplication : public QGuiApplication {
public:
  using QGuiApplication::QGuiApplication;
  QPointer<QWindow> launcher, settings;
  bool notify(QObject *target, QEvent *event) override {
    if (target && (target == launcher || target == settings) && event->spontaneous()) {
      if (const char *method = StreamingQt::LauncherInput::physicalMethod(event))
        QMetaObject::invokeMethod(target, "markPhysicalInput",
                                  Q_ARG(QVariant, QVariant(QString::fromLatin1(method))));
    }
    return QGuiApplication::notify(target, event);
  }
};
