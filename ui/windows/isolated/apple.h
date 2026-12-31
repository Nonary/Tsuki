#pragma once
#include <QDir>
#include <QFile>
#include <QTemporaryFile>
#include <QUrl>
#include <QCoreApplication>
#include <QFileInfo>
#include <QProcess>
#include <QtEndian>
#include <Security/Security.h>
#include <Security/SecTask.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/stat.h>

namespace Isolated {
constexpr quint32 maxSceneBytes = 64u << 20;
inline bool signedSceneWorker(const QString &path) {
  const QFileInfo file(path);
  if (!file.isFile() || file.isSymLink() || !file.isExecutable()) return false;
  const auto url = QUrl::fromLocalFile(path).toCFURL();
  SecStaticCodeRef code = nullptr;
  const auto created = SecStaticCodeCreateWithPath(url, kSecCSDefaultFlags, &code);
  CFRelease(url);
  if (created != errSecSuccess) return false;
  CFDictionaryRef info = nullptr;
  const bool valid = SecStaticCodeCheckValidity(code, kSecCSStrictValidate | kSecCSCheckAllArchitectures,
                                                nullptr) == errSecSuccess &&
      SecCodeCopySigningInformation(code, kSecCSSigningInformation, &info) == errSecSuccess;
  CFRelease(code);
  if (!valid || !info) return false;
  const auto name = CFDictionaryGetValue(info, kSecCodeInfoIdentifier);
  const auto grants = static_cast<CFDictionaryRef>(CFDictionaryGetValue(info, kSecCodeInfoEntitlementsDict));
  const bool allowed = name && CFEqual(name, CFSTR("local.streaming.tsuki.scene")) &&
      grants && CFGetTypeID(grants) == CFDictionaryGetTypeID() &&
      CFDictionaryGetCount(grants) == 1 &&
      CFDictionaryGetValue(grants, CFSTR("com.apple.security.app-sandbox")) == kCFBooleanTrue;
  CFRelease(info);
  return allowed;
}

inline bool sceneConfined() {
  SecTaskRef task = SecTaskCreateFromSelf(nullptr);
  if (!task) return false;
  auto enabled = SecTaskCopyValueForEntitlement(task, CFSTR("com.apple.security.app-sandbox"), nullptr);
  CFRelease(task);
  const bool ok = enabled == kCFBooleanTrue;
  if (enabled) CFRelease(enabled);
  return ok && qgetenv("STREAMING_CORE_SANDBOX") == "on" && qgetenv("QT_QPA_PLATFORM") == "offscreen";
}

inline bool startApple(QProcess &process, const QDir &core, const QString &id, bool smoke) {
  const auto helper = QDir::cleanPath(QCoreApplication::applicationDirPath() + "/../Helpers/Scene.app/Contents/MacOS/tsuki-scene");
  if (!signedSceneWorker(helper)) return false;
  const auto dir = ::open(QFile::encodeName(core.absolutePath()), O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
  if (dir < 0) return false;
  const int fd = openat(dir, QFile::encodeName(id + ".rcc"), O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC);
  close(dir);
  if (fd < 0) return false;
  struct stat st{};
  QFile file;
  if (fstat(fd, &st) || !S_ISREG(st.st_mode) || st.st_size <= 0 || st.st_size > maxSceneBytes ||
      !file.open(fd, QIODevice::ReadOnly, QFileDevice::AutoCloseHandle)) {
    close(fd);
    return false;
  }
  const auto data = file.read(st.st_size + 1);
  if (data.size() != st.st_size || file.error() != QFile::NoError) return false;
  QProcessEnvironment env;
  env.insert("STREAMING_CORE_SANDBOX", "on");
  env.insert("QT_QPA_PLATFORM", "offscreen");
  env.insert("QT_QUICK_BACKEND", "software");
  env.insert("QML_DISABLE_DISK_CACHE", "1");
  process.setProcessEnvironment(env);
  process.setWorkingDirectory("/");
  process.setUnixProcessParameters(QProcess::UnixProcessFlag::CloseFileDescriptors);
  QStringList args{"--isolated-scene"};
  if (smoke) args.append("--smoke");
  process.start(helper, args);
  const auto size = qToLittleEndian(quint32(data.size()));
  return process.waitForStarted(3000) &&
         process.write(reinterpret_cast<const char *>(&size), sizeof size) == sizeof size &&
         process.write(data) == data.size();
}

// RCC data remains opaque to the host. Read only the initial frame, leaving
// subsequent broker messages in the pipe for WorkerInput.
inline QByteArray sceneBytes() {
  auto receive = [](char *p, qsizetype n) {
    while (n > 0) {
      const auto got = ::read(STDIN_FILENO, p, n);
      if (got < 0 && errno == EINTR) continue;
      if (got <= 0) return false;
      p += got;
      n -= got;
    }
    return true;
  };
  quint32 size = 0;
  if (!receive(reinterpret_cast<char *>(&size), sizeof size)) return {};
  size = qFromLittleEndian(size);
  if (!size || size > maxSceneBytes) return {};
  QByteArray bytes(size, Qt::Uninitialized);
  return receive(bytes.data(), size) ? bytes : QByteArray{};
}
} // namespace Isolated
