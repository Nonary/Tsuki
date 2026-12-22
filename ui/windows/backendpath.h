#pragma once
#include <QCoreApplication>
#include <QRegularExpression>
#include <QFileInfo>
#include <QDir>

inline QString launcherBackendPath() {
#ifndef Q_OS_WIN
  return QCoreApplication::applicationDirPath() + "/moonlight-7";
#else
  return QCoreApplication::applicationDirPath() + "/../moonlight-7-ui-backend.exe";
#endif
}

// The stock launcher stores these handles in per-host settings. Protocols
// with arbitrary addresses can issue a short local handle for this UI.
inline bool providerAddress(const QString &address) {
  static const QRegularExpression token(R"(\A[a-zA-Z0-9\[][a-zA-Z0-9_.:%@\[\]~-]{0,511}\z)");
  return address != "local:demo" && token.match(address).hasMatch();
}

inline bool hasHostProvider(const QString &backend) {
  const auto root = QFileInfo(backend).absoluteDir();
  return root.exists("core-plugins/host-provider.json") && root.exists("core-plugins/session-provider.json");
}
