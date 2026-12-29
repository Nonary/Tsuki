#pragma once
#include "backendpath.h"
#include "launcherdefaults.h"
#include "streamlog.h"
#include <qt/client.h>
#include <QSettings>
#include <QStandardPaths>

// The SDK owns the companion protocol. Tsuki chooses the executable, the
// locations for diagnostics and logs, and the preferences for each library.
class Client : public StreamingQt::ClientBridge {
  Q_OBJECT
  StreamLog streamLog;
  LauncherDefaults defaults;
  bool logWarning = false;
  void checkLog(bool ok) {
    if (!ok && !logWarning) {
      logWarning = true;
      emit message(tr("Could not save the stream log."));
    }
  }
  static QString diagnosticsPath() {
#ifdef Q_OS_LINUX
    // Flatpak does not have access to the host Desktop.
    auto desktop = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
#else
    auto desktop = QStandardPaths::writableLocation(QStandardPaths::DesktopLocation);
#endif
    return desktop.isEmpty() ? QString()
                             : QDir(desktop).filePath("vrr-diagnostics");
  }

  QString restoreIdentity() const override {
    return QSettings().value("lastLibraryId").toString();
  }
  QString libraryLoaded(const QString &endpoint) override {
    const auto &library = librarySnapshot();
    if (!savedPcs().contains(endpoint))
      rememberPc(endpoint, library.name);
    QSettings prefs;
    prefs.setValue("lastLibraryEndpoint", endpoint);
    prefs.setValue("lastLibraryId", library.identity);
    prefs.setValue("pcInfo/" + endpoint, library.info);
    return prefs.value(libraryKey("selected")).toString();
  }
  QString libraryKey(const QString &field) const {
    return "library/v1/" + libraryIdentity() + "/" + field;
  }
  void record(const QString &id) {
    auto list = recentIds();
    list.removeAll(id);
    list.prepend(id);
    QSettings().setValue(libraryKey("recent"), list.mid(0, defaults.recentLimit));
  }

public:
  explicit Client(QString program = launcherBackendPath())
      : ClientBridge(std::move(program), diagnosticsPath(), "tsuki") {
    connect(this, &Client::endpointUsed, this, [](const QString &endpoint) {
      QSettings().setValue("endpoint", endpoint);
    });
    connect(this, &Client::appConnected, this, &Client::record);
    connect(this, &Client::videoStarting, this, [this] {
      logWarning = false;
      checkLog(streamLog.start());
    });
    connect(this, &Client::videoOutput, this, [this](const QByteArray &channel, const QByteArray &bytes) {
      checkLog(streamLog.data(channel, bytes));
    });
    connect(this, &Client::videoFinished, this, [this](const QByteArray &reason) {
      checkLog(streamLog.finish(reason));
    });
  }
  void setLauncherDefaults(const LauncherDefaults &value) { defaults = value; }
  Q_INVOKABLE bool reducedMotion() const {
    return QSettings().value("launcher/v1/reducedMotion", defaults.reducedMotion).toBool();
  }
  Q_INVOKABLE void setReducedMotion(bool value) {
    QSettings().setValue("launcher/v1/reducedMotion", value);
  }
  Q_INVOKABLE bool autoDiscovery() const {
    return QSettings().value("launcher/v1/discover", true).toBool();
  }
  Q_INVOKABLE void setAutoDiscovery(bool value) {
    QSettings().setValue("launcher/v1/discover", value);
  }
  Q_INVOKABLE QVariantMap savedPcs() const {
    return QSettings().value("launcher/v1/pcs").toMap();
  }
  Q_INVOKABLE void rememberPc(QString ep, QString label) {
    if (!validEndpoint(ep))
      return;
    auto entries = savedPcs();
    entries.insert(ep, label.left(128));
    QSettings().setValue("launcher/v1/pcs", entries);
  }
  Q_INVOKABLE void forgetPc(QString ep) {
    calibration()->availability(ep, "unavailable", {});
    QSettings prefs;
    prefs.remove("pcInfo/" + ep);
    auto entries = savedPcs();
    entries.remove(ep);
    prefs.setValue("launcher/v1/pcs", entries);
    if (rememberedLibrary() == ep) {
      prefs.remove("lastLibraryEndpoint");
      prefs.remove("lastLibraryId");
    }
    if (savedHost() == ep)
      prefs.remove("endpoint");
  }
  Q_INVOKABLE QString rememberedLibrary() const {
    return QSettings().value("lastLibraryEndpoint").toString();
  }
  Q_INVOKABLE QVariantMap lastInfo(QString ep) const {
    if (launchContext().hosted) return ep == serviceAddress() ? librarySnapshot().info : QVariantMap{};
    return validEndpoint(ep) ? QSettings().value("pcInfo/" + ep).toMap()
                             : QVariantMap{};
  }
  Q_INVOKABLE bool wakePc(QString ep) {
    auto mac = lastInfo(ep).value("mac").toString();
    return wakeMac(mac);
  }
  Q_INVOKABLE QString directApp() const {
    return QSettings().value(libraryKey("direct")).toString();
  }
  Q_INVOKABLE QStringList hiddenApps() const {
    return QSettings().value(libraryKey("hidden")).toStringList();
  }
  Q_INVOKABLE void setDirect(QString id) {
    if (!launchContext().hosted && !libraryIdentity().isEmpty() && !hiddenApps().contains(id))
      QSettings().setValue(libraryKey("direct"), id);
  }
  Q_INVOKABLE void setHidden(QString id, bool hide) {
    if (libraryIdentity().isEmpty() || (hide && directApp() == id))
      return;
    for (const auto &entry : librarySnapshot().games) {
      auto game = entry.toMap();
      if (game["appid"] != id || (hide && game["running"].toBool()))
        continue;
      auto ids = hiddenApps();
      ids.removeAll(id);
      if (hide)
        ids.append(id);
      QSettings().setValue(libraryKey("hidden"), ids);
      return;
    }
  }
  Q_INVOKABLE QStringList recentIds() const { return QSettings().value(libraryKey("recent")).toStringList(); }
  Q_INVOKABLE void selectApp(QString id) {
    if (libraryIdentity().isEmpty()) return;
    for (const auto &game : librarySnapshot().games)
      if (game.toMap()["appid"] == id) {
        QSettings().setValue(libraryKey("selected"), id);
        return;
      }
  }
  Q_INVOKABLE QString savedHost() {
    return QSettings().value("endpoint").toString();
  }
  QString settingsKey(QString endpoint, QString name) const {
    if (name != "grayscale" && name != "overlay" && name != "vrr" &&
        name != "video-v1")
      return {};
    if (endpoint.isEmpty())
      return "launcher/v1/streamDefaults/" + name;
    const auto key = endpointKey(endpoint);
    return key.isEmpty() ? QString() : "hosts/" + key + "/" + name;
  }
private:
  QVariant readSetting(const QSettings &prefs, const QString &ep,
                              const QString &name, QVariant fallback = {}) const {
    const auto key = settingsKey(ep, name);
    if (key.isEmpty()) return fallback; // Invalid addresses never use defaults.
    if (!ep.isEmpty() && !prefs.contains(key))
      return prefs.value(settingsKey({}, name), fallback);
    return prefs.value(key, fallback);
  }
  bool saveCalibration(const QString &ep, QVariantMap fields) override {
    const auto key = settingsKey(ep, "video-v1");
    if (ep.isEmpty() || key.isEmpty() || !idle())
      return false;
    QSettings prefs;
    prefs.setAtomicSyncRequired(true);
    prefs.sync();
    if (prefs.status() != QSettings::NoError)
      return false;
    const auto previous = prefs.value(key);
    auto profile = readSetting(prefs, ep, "video-v1").toMap();
    if (profile.value("decoder") == "software")
      return false; // Do not silently replace an unrelated preference.
    for (auto entry = fields.cbegin(); entry != fields.cend(); ++entry)
      profile.insert(entry.key(), entry.value());
    // A single QVariantMap is one registry value or one atomic INI update.
    prefs.setValue(key, profile);
    prefs.sync();
    if (prefs.status() == QSettings::NoError)
      return true;
    if (previous.isValid()) prefs.setValue(key, previous);
    else prefs.remove(key);
    prefs.sync();
    return false;
  }

public:
  Q_INVOKABLE QVariantMap videoProfile(QString ep) const {
    return readSetting(QSettings(), ep, "video-v1").toMap();
  }
  Q_INVOKABLE void saveVideo(QString ep, QVariantMap values) {
    auto key = settingsKey(ep, "video-v1");
    if (!key.isEmpty())
      QSettings().setValue(key, values);
  }
  Q_INVOKABLE bool preference(QString endpoint, QString name) {
    return readSetting(QSettings(), endpoint, name, false).toBool();
  }
  Q_INVOKABLE void savePreference(QString endpoint, QString name, bool value) {
    auto key = settingsKey(endpoint, name);
    if (!key.isEmpty())
      QSettings().setValue(key, value);
  }
  Q_INVOKABLE QString vrr(const QString &endpoint) {
    return readSetting(QSettings(), endpoint, "vrr", "0,8ms,9950,120,500,1").toString();
  }
  Q_INVOKABLE void saveVrr(const QString &endpoint, const QString &value) {
    const auto key = settingsKey(endpoint, "vrr");
    if (!key.isEmpty())
      QSettings().setValue(key, value);
  }
};
