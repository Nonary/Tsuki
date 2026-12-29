#pragma once

#ifdef QT_CORE_LIB // qmake also probes the compiler without Qt headers.

// This test target alone uses a disposable root for every writable Qt
// location requested by the application headers. Windows known folders
// can ignore HOME, APPDATA and XDG_* overrides. Force-include this file
// for every translation unit, including Qt's generated metaobjects.
#include <QtCore/QDir>
#include <QtCore/QStandardPaths>

class BridgeFixturePaths : public QStandardPaths {
public:
  static QString writableLocation(StandardLocation type) {
    const auto path = QString::fromUtf8(qgetenv("TSUKI_BRIDGE_FIXTURE"));
    if (!QDir::isAbsolutePath(path)) qFatal("No isolated fixture root");
    return QDir(path).filePath("location-" + QString::number(int(type)));
  }
};
#define QStandardPaths BridgeFixturePaths
#endif
