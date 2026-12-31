#pragma once
#include "backendpath.h"
#include "displayrates.h"
#include "launcherdefaults.h"
#include "streamlog.h"
#include <qt/client.h>
#include <qt/launcheractions.h>
#include <QProperty>
#include <QSettings>
#include <QStandardPaths>

// The SDK owns the companion protocol. Tsuki chooses the executable, the
// locations for diagnostics and logs, and the preferences for each library.
class Client : public StreamingQt::ClientBridge {
  Q_OBJECT
  Q_PROPERTY(StreamingQt::LauncherActions *actions READ actions CONSTANT)
  StreamingQt::LauncherActions launcherActions;
  QProperty<quint64> controllerGeneration{0};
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
  bool canWake(const QString &ep) const {
    return !launchContext().hosted && savedPcs().contains(ep) &&
           !wakePacket(lastInfo(ep).value("mac").toString()).isEmpty();
  }
  Q_INVOKABLE bool wakePc(QString ep) {
    if (!canWake(ep)) return false;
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
  bool recordPresentation(const QString &endpoint) const override {
    return QJsonValue::fromVariant(videoProfile(endpoint).value("tracing")).toBool();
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
    if (profile.value("fpsPreset") == "maximum" && fields.contains("fps"))
      profile.insert("fpsPreset", "fixed"); // Use the measured FPS when this profile reopens.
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
  StreamingQt::LauncherActions *actions() { return &launcherActions; }
  // C++ only. Even a linked scene sees just the approved one-shot invalidation
  // through LauncherBroker, never the navigation source's stream of changes.
  void controllerTopologyChanged() { controllerGeneration = controllerGeneration.value() + 1; }
  QPropertyNotifier observeControllers(std::function<void()> listener) {
    return controllerGeneration.addNotifier(std::move(listener));
  }
  QString trustedProgram() const { return companionPath(); }
  bool actionsAvailable() { return !launchContext().hosted && idle() && !calibration()->busy(); }

  bool currentLibrary(const QString &ep) const {
    return !launchContext().hosted && !ep.isEmpty() && libraryEndpoint() == ep && !libraryIdentity().isEmpty();
  }
  // The trusted window chooses the current library or the launcher defaults.
  // A scene may neither read nor update recording through the profile API.
  QString recordingScope() const {
    return currentLibrary(libraryEndpoint()) ? libraryEndpoint() : QString{};
  }
  bool updateRecording(const QString &scope, bool expected, bool enabled) {
    if (!actionsAvailable() || scope != recordingScope() || diagnosticsDir().isEmpty()) return false;
    const auto key = settingsKey(scope, "video-v1");
    if (key.isEmpty()) return false;
    QSettings prefs;
    prefs.setAtomicSyncRequired(true);
    prefs.sync();
    if (prefs.status() != QSettings::NoError) return false;
    auto profile = readSetting(prefs, scope, "video-v1").toMap();
    if (QJsonValue::fromVariant(profile.value("tracing")).toBool() != expected) return false;
    const auto previous = prefs.value(key);
    profile["tracing"] = enabled;
    prefs.setValue(key, profile);
    prefs.sync();
    if (prefs.status() == QSettings::NoError) return true;
    if (previous.isValid()) prefs.setValue(key, previous);
    else prefs.remove(key);
    prefs.sync();
    return false;
  }
  bool currentGame(const QString &ep, const QString &app) const {
    static const QRegularExpression controls(R"([\p{C}\p{Zl}\p{Zp}])");
    if (!currentLibrary(ep) || app.isEmpty() || app.toUtf8().size() > 512 ||
        controls.match(app).hasMatch()) return false;
    const auto &games = librarySnapshot().games;
    return std::any_of(games.cbegin(), games.cend(), [&](const QVariant &row) {
      return row.toMap().value("appid").toString() == app;
    });
  }

  // Only the active, authenticated library and app select this storage.
  // Encode provider-defined app IDs before they enter QSettings paths.
  QString gameKey(const QString &app) const {
    return libraryKey("streamOverrides/v1/" + QString::fromLatin1(app.toUtf8().toHex()));
  }
  QJsonObject gamePatch(const QString &ep, const QString &app) const {
    if (!currentGame(ep, app)) return {};
    const auto bytes = QSettings().value(gameKey(app)).toByteArray();
    if (bytes.size() > 4096) return {};
    const auto patch = QJsonDocument::fromJson(bytes).object();
    return StreamingQt::StreamSettings::validPatch(patch) ? patch : QJsonObject{};
  }
  bool prepareStream(const QString &ep, QStringList &args) const override {
    if (args.isEmpty()) return false;
    auto patch = gamePatch(ep, args.first());
    if (patch.isEmpty()) return true;
    auto video = patch["video"].toObject();
    if (video["fpsPreset"] == "maximum") {
      const auto rates = launcherDisplayRates();
      const int hz = rates.isEmpty() ? 0 : rates.last().toInt();
      const bool vrr = patch.contains("vrr") ? patch["vrr"].toString().startsWith('1') :
                       std::any_of(args.cbegin(), args.cend(), [](const QString &arg) {
                         return arg.startsWith("--vrr=1,");
                       });
      // Match ModeSettings.protectedRate for VRR on the current display.
      const int protectedRate = hz * (3600 - hz) / 3600;
      if (hz) video.insert("fps", vrr && protectedRate >= 10 ? protectedRate : hz);
      patch.insert("video", video);
    }
    auto flags = args.mid(1);
    if (!StreamingQt::StreamSettings::applyArgs(flags, patch)) return false;
    args = QStringList{args.first()} + flags;
    return true;
  }
  QJsonObject streamProfile(const QString &ep) {
    const auto source = videoProfile(ep);
    // Do not disclose app-only fields added to the stored profile later.
    QJsonObject video;
    for (const auto *name : {"width", "height", "fps", "fpsPreset", "codec", "hdr", "kbps",
                            "unlocked", "pace", "decoder", "channels", "muteHost", "muteInactive",
                            "optimize", "stats", "display", "vsync", "ultraLowLatency", "pacing"})
      if (source.contains(name)) video[name] = QJsonValue::fromVariant(source.value(name));
    const auto input = QJsonObject::fromVariantMap(source.value("input").toMap());
    if (StreamingQt::StreamSettings::validInput(input)) video["input"] = input;
    if (!StreamingQt::StreamSettings::validVideo(video)) video = {};
    auto timing = vrr(ep).section(',', 0, 5);
    if (!StreamingQt::StreamSettings::validVrr(timing)) timing = "0,8ms,9950,120,500,1";
    return {{"video", video}, {"vrr", timing}, {"grayscale", preference(ep, "grayscale")},
            {"overlay", preference(ep, "overlay")}};
  }

  // Called by the trusted prompt handler. Never register the writer as a
  // Q_INVOKABLE function or let a scene choose a path, key or command name.
  bool saveStreamPatch(const QString &ep, const QJsonObject &patch, const QString &app = {}) {
    using namespace StreamingQt::StreamSettings;
    if (launchContext().hosted || (!ep.isEmpty() && !validEndpoint(ep)) ||
        (!app.isEmpty() && !currentGame(ep, app)) ||
        ((app.isEmpty() || !patch.isEmpty()) && !validPatch(patch))) return false;
    QSettings prefs;
    prefs.setAtomicSyncRequired(true);
    prefs.sync();
    if (prefs.status() != QSettings::NoError) return false;
    const auto projected = merged(streamProfile(ep), patch);
    if (patch.contains("video")) {
      auto video = projected["video"].toObject();
      if (!video.contains("codec")) video["codec"] = ""; // The app's automatic codec limit.
      if (!validVideo(video)) return false;
    }
    QVariantMap values, before;
    if (!app.isEmpty()) {
      // A game save replaces only that game's explicit overrides. An empty
      // set returns it to the PC profile without touching sibling games.
      values.insert(gameKey(app), patch.isEmpty() ? QVariant{} :
                    QVariant(QJsonDocument(patch).toJson(QJsonDocument::Compact)));
    } else {
      if (patch.contains("video")) {
        const auto existing = QJsonObject::fromVariantMap(readSetting(prefs, ep, "video-v1").toMap());
        const auto updated = merged(existing, patch["video"].toObject());
        values.insert(settingsKey(ep, "video-v1"), updated.toVariantMap());
      }
      for (const auto *key : {"grayscale", "overlay", "vrr"})
        if (patch.contains(key)) values.insert(settingsKey(ep, key), patch[key].toVariant());
    }
    if (values.contains(QString{}) || values.isEmpty()) return false;
    const auto write = [&](const QVariantMap &map) {
      for (auto i = map.begin(); i != map.end(); ++i) {
        if (i->isValid()) prefs.setValue(i.key(), i.value());
        else prefs.remove(i.key());
      }
      prefs.sync();
    };
    for (auto i = values.begin(); i != values.end(); ++i) before.insert(i.key(), prefs.value(i.key()));
    write(values);
    if (prefs.status() == QSettings::NoError) return true;
    write(before);
    return false;
  }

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
