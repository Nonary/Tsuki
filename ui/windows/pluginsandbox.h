#pragma once
#include "backendpath.h"
#include <QSettings>
#include <QProcess>
#include <QStandardPaths>
#ifdef Q_OS_LINUX
#include "../../client/native/plugin_sandbox.h"
#include "../../client/native/plugin_guest.h"

// Never pass the namespace to unrelated children (including URL handlers).
// The viewer passes it on only to a worker for a locally installed filter.
inline int pluginGuestFd = -1;
inline bool pluginGuestRequested = false;
inline void configurePluginWorker(QProcess &process, bool stream) {
  auto env = QProcessEnvironment::systemEnvironment();
  env.remove("M7_PLUGIN_USERNS_FD");
  env.remove("M7_PLUGIN_GUEST_ADMIN");
  env.remove("M7_PLUGIN_GPU");
  int fd = -1;
  if (stream && env.value("M7_PLUGIN_SANDBOX") == "on") {
    QSettings settings;
    env.insert("M7_PLUGIN_GPU", settings.value("launcher/v1/pluginGpu").toString());
    if (pluginGuestRequested) {
      fd = pluginGuestFd;
      env.insert("M7_PLUGIN_GUEST_ADMIN", "on");
      env.insert("M7_PLUGIN_USERNS_FD", QString::number(fd));
    }
  }
  process.setProcessEnvironment(env);
  process.setChildProcessModifier([fd] {
    if (fd >= 3 && fcntl(fd, F_SETFD, 0) < 0) _exit(1);
  });
}
#endif

// Freeze the mode for the lifetime of the launcher. All backend command paths
// (including discovery, demo, calibration and audio children) inherit it.
inline bool enterLauncherSandbox(bool smoke) {
#ifdef Q_OS_LINUX
  const bool enabled = smoke || QSettings().value("launcher/v1/sandboxedPlugins", true).toString() != "false";
  if (!qputenv("M7_PLUGIN_SANDBOX", enabled ? "on" : "off")) return false;
  if (!enabled) {
    qWarning("Plugin filesystem sandbox disabled in Diagnostics");
    return true;
  }
  if (!smoke && QSettings().value("launcher/v1/pluginGuestAdmin", false).toBool()) {
    pluginGuestRequested = true;
    pluginGuestFd = m7_guest_namespace();
    if (pluginGuestFd < 0) qWarning("Cannot create a guest administrator namespace for native plugins");
  }
  M7Rules rules;
  if (m7_rules_begin(&rules)) {
    qCritical("Plugin sandbox requires Linux Landlock ABI 3 or later: %s", strerror(errno));
    return false;
  }
  auto add = [&](const QString &path, unsigned access, bool optional = false) {
    return !path.isEmpty() && !m7_rules_add(&rules, QFile::encodeName(path).constData(), access, optional);
  };
  auto state = [&](const QString &path) {
    if (path.isEmpty() || !QDir::isAbsolutePath(path) || QDir(path).isRoot()) return false;
    const auto owner = QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner;
#if QT_VERSION >= QT_VERSION_CHECK(6, 10, 0)
    if (!QDir().mkpath(path, owner)) return false;
#else
    const auto parent = QFileInfo(path).absolutePath();
    if (!QDir().mkpath(parent) || (!QDir(path).exists() && !QDir().mkdir(path, owner))) return false;
#endif
    return add(path, M7_DATA);
  };
  const auto exe = QFileInfo("/proc/self/exe").canonicalFilePath();
  const auto dir = QFileInfo(exe).absolutePath();
  const auto backend = dir + "/moonlight-7";
  const auto portable = dir + "/portable.dat";
  bool ok = !exe.isEmpty() && !m7_rules_client(&rules)
      && add(exe, M7_READ)
      && add(dir + "/core-plugins", M7_RO, true)
      && add(backend, M7_EXEC | M7_READ, true)
      && add(portable, M7_READ, true);
  // Flatpak gives the app a private XDG cache. Fontconfig stores its
  // indexes beside the Qt cache there. Keep the host font mounts read-only.
  if (ok && QFile::exists("/.flatpak-info")) {
    const auto cache = qEnvironmentVariable("XDG_CACHE_HOME");
    if (QDir::isAbsolutePath(cache) && !QDir(cache).isRoot())
      ok = state(cache + "/fontconfig");
  }
  if (ok && smoke) {
    ok = state(QFileInfo(QSettings().fileName()).absolutePath());
  } else if (ok) {
    // A child cannot acquire extra paths. Include the backend's application
    // directories here, then let individual commands narrow access further.
    const auto data = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
    const auto config = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    const auto pluginBase = QFile::exists(portable) ? dir + "/data" : data + "/moonlight-7";
    ok = !data.isEmpty() && !config.isEmpty() && !QFileInfo(pluginBase).isSymLink()
        && state(QFileInfo(QSettings().fileName()).absolutePath())
        && state(QStandardPaths::writableLocation(QStandardPaths::CacheLocation))
        && state(QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation))
        && state(config + "/moonlight-7")
        && state(pluginBase + "/plugins");
  }
  if (ok && !qEnvironmentVariableIsEmpty("XAUTHORITY"))
    ok = add(qEnvironmentVariable("XAUTHORITY"), M7_READ, true);
  else if (ok && !qEnvironmentVariableIsEmpty("DISPLAY"))
    ok = add(QDir::homePath() + "/.Xauthority", M7_READ, true);
  if (ok) ok = !m7_rules_apply(&rules);
  int error = errno;
  close(rules.fd);
  if (ok) qInfo("Launcher plugin filesystem sandbox active");
  else qCritical("Cannot start the launcher sandbox: %s", strerror(error));
  return ok;
#else
  Q_UNUSED(smoke);
  return true;
#endif
}
