#pragma once

#include <QByteArray>
#include <QString>
#include <functional>

#if defined(Q_OS_LINUX) || defined(Q_OS_MACOS)
#include <QCoreApplication>
#include <QGuiApplication>
#include <QSocketNotifier>
#ifdef Q_OS_MACOS
#include "apple.h"
#else
#include <sys/prctl.h>
#endif
#include <unistd.h>

namespace Isolated {
#ifdef Q_OS_MACOS
inline bool confined() { return sceneConfined(); }
#else
inline bool confined() {
  return ::prctl(PR_GET_NO_NEW_PRIVS, 0, 0, 0, 0) == 1 &&
         ::prctl(PR_GET_SECCOMP, 0, 0, 0, 0) == 2 &&
         qgetenv("STREAMING_CORE_SANDBOX") == "on" && qgetenv("QT_QPA_PLATFORM") == "offscreen";
}

inline QString sceneFile() {
  if (QCoreApplication::applicationFilePath() != "/app/tsuki-launcher" ||
      QGuiApplication::platformName() != "offscreen") return {};
  return "/app/scene.rcc";
}

#endif
inline void output(const char *data, qsizetype length) {
  while (length) {
    const auto n = ::write(STDOUT_FILENO, data, length);
    if (n < 0 && errno == EINTR) continue;
    if (n <= 0) _exit(1);
    length -= n;
    data += n;
  }
}

class WorkerInput {
  QSocketNotifier input{STDIN_FILENO, QSocketNotifier::Read};
public:
  explicit WorkerInput(std::function<void(QByteArray)> receive) {
    QObject::connect(&input, &QSocketNotifier::activated, &input, [receive] {
      QByteArray bytes(65536, Qt::Uninitialized);
      const auto n = ::read(STDIN_FILENO, bytes.data(), bytes.size());
      if (n < 0 && errno == EINTR) return;
      if (n < 0) return QCoreApplication::exit(1);
      bytes.resize(n);
      receive(std::move(bytes));
    });
  }
};
} // namespace Isolated
#elif defined(Q_OS_WIN)
#include "windows_process.h"
#endif
