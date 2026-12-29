#pragma once

#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QTimer>
#include <algorithm>
#include <cstdlib>
#include <functional>
#include <utility>
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

namespace Isolated {
inline bool confined() {
  // The SDK verifies the specific job and package SID before resuming the
  // worker. Also reject direct invocations before initializing Qt plugins.
  BOOL inJob = FALSE;
  if (!IsProcessInJob(GetCurrentProcess(), nullptr, &inJob) || !inJob) return false;
  for (auto stream : {STD_INPUT_HANDLE, STD_OUTPUT_HANDLE, STD_ERROR_HANDLE})
    if (GetFileType(GetStdHandle(stream)) != FILE_TYPE_PIPE) return false;

  HANDLE token;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return false;
  DWORD container = 0, size = 0;
  TOKEN_ELEVATION elevation{};
  TOKEN_GROUPS capabilities{};
  struct {
    TOKEN_MANDATORY_LABEL label;
    BYTE sid[SECURITY_MAX_SID_SIZE];
  } integrity{};
  const bool isolated =
      GetTokenInformation(token, TokenIsAppContainer, &container, sizeof container, &size) &&
      container == 1 &&
      GetTokenInformation(token, TokenElevation, &elevation, sizeof elevation, &size) &&
      !elevation.TokenIsElevated &&
      GetTokenInformation(token, TokenCapabilities, &capabilities, sizeof capabilities, &size) &&
      capabilities.GroupCount == 0 &&
      GetTokenInformation(token, TokenIntegrityLevel, &integrity, sizeof integrity, &size) &&
      IsWellKnownSid(integrity.label.Label.Sid, WinLowLabelSid);
  CloseHandle(token);
  // The offscreen platform cannot rely on a desktop font directory inside
  // AppContainer. Use only the trusted Inter face compiled into the worker.
  return isolated && qputenv("STREAMING_CORE_SANDBOX", "on") &&
         qputenv("QT_QPA_FONTDIR", ":/streaming-settings") &&
         qputenv("QT_QPA_PLATFORM", "offscreen") && qputenv("QT_QUICK_BACKEND", "software") &&
         qputenv("QT_QUICK_CONTROLS_STYLE", "Basic") &&
         qputenv("QSG_RENDER_LOOP", "basic") && qputenv("QML_DISABLE_DISK_CACHE", "1") &&
         qputenv("QT_FORCE_STDERR_LOGGING", "1");
}

inline QString sceneFile() {
  const QFileInfo image(QCoreApplication::applicationFilePath());
  if (image.fileName() != "worker.exe" || QGuiApplication::platformName() != "offscreen") return {};
  return image.absoluteDir().filePath("scene.rcc");
}

inline void output(const char *data, qsizetype length) {
  const auto pipe = GetStdHandle(STD_OUTPUT_HANDLE);
  while (length > 0) {
    DWORD written = 0;
    const auto count = DWORD(std::min<qsizetype>(length, 65536));
    if (!WriteFile(pipe, data, count, &written, nullptr) || !written) std::_Exit(1);
    data += written;
    length -= written;
  }
}

class WorkerInput {
  QTimer input;
public:
  explicit WorkerInput(std::function<void(QByteArray)> receive) {
    // The SDK passes a synchronous pipe. Only this thread reads it, so a
    // peek bounds each read without blocking the Qt event loop on idle input.
    const auto pipe = GetStdHandle(STD_INPUT_HANDLE);
    QObject::connect(&input, &QTimer::timeout, &input, [this, pipe, receive = std::move(receive)] {
      DWORD available = 0;
      if (PeekNamedPipe(pipe, nullptr, 0, nullptr, &available, nullptr)) {
        if (!available) return;
        QByteArray data(std::min<DWORD>(available, 65536), Qt::Uninitialized);
        DWORD read = 0;
        if (ReadFile(pipe, data.data(), DWORD(data.size()), &read, nullptr)) {
          data.resize(read);
          if (!read) input.stop();
          return receive(std::move(data));
        }
      }
      const auto error = GetLastError();
      input.stop();
      if (error == ERROR_BROKEN_PIPE || error == ERROR_PIPE_NOT_CONNECTED) return receive({});
      QCoreApplication::exit(1);
    });
    input.setTimerType(Qt::PreciseTimer);
    input.start(4);
  }
};
} // namespace Isolated
