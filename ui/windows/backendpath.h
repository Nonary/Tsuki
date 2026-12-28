#pragma once
#include <QCoreApplication>

inline QString launcherBackendPath() {
#ifndef Q_OS_WIN
  return QCoreApplication::applicationDirPath() + "/tsuki";
#else
  return QCoreApplication::applicationDirPath() + "/../tsuki-ui-backend.exe";
#endif
}
