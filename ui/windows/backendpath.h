#pragma once
#include <QCoreApplication>

inline QString launcherBackendPath() {
#ifndef Q_OS_WIN
  return QCoreApplication::applicationDirPath() + "/moonlight-7";
#else
  return QCoreApplication::applicationDirPath() + "/../moonlight-7-ui-backend.exe";
#endif
}
