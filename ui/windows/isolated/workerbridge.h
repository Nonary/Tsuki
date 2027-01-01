#pragma once

#include <qt/launcheractions.h>
#include <qt/sceneprotocol.h>
#include <qt/endpoint.h>
#include <QHash>
#include <QHostAddress>
#include <QJsonArray>
#include <QJsonObject>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QUrl>
#include <algorithm>
#include <functional>
#include <utility>

namespace Isolated {

// This object runs in the scene process. It only mirrors public rows from the
// host. Repository operations and changes to other plugins stay in Tsuki.
class WorkerPlugins final : public QObject {
  Q_OBJECT
  Q_PROPERTY(QVariantList providers READ providers NOTIFY changed)
  Q_PROPERTY(QVariantList settingsPages READ settingsPages NOTIFY changed)
  Q_PROPERTY(QVariantList installed READ unavailable CONSTANT)
  Q_PROPERTY(QVariantList available READ unavailable CONSTANT)
  Q_PROPERTY(QVariantList choices READ unavailable CONSTANT)
  Q_PROPERTY(QVariantList repositories READ unavailable CONSTANT)
  Q_PROPERTY(bool loaded READ loaded NOTIFY changed)
  Q_PROPERTY(bool busy READ busy NOTIFY changed)
  Q_PROPERTY(bool ok READ ok NOTIFY changed)
  Q_PROPERTY(QString action READ action NOTIFY changed)
  Q_PROPERTY(QString message READ message NOTIFY changed)
  Q_PROPERTY(QString code READ code NOTIFY changed)

  QVariantList rows, pages;
  QString last = "state";
  std::function<void(const QJsonObject &)> send;
  QTimer expiry;
  QString failure;
  int next = 0, pending = 0;
  bool reading = false, received = false, valid = false;

  void finish(bool accepted) {
    pending = 0;
    expiry.stop();
    failure = accepted ? QString{} : QStringLiteral("declined");
    emit changed();
  }
  bool save(const QVariantList &args) {
    if (args.size() != 3 || args[0].typeId() != QMetaType::QString ||
        args[1].typeId() != QMetaType::QString || args[1].toString().size() != 64) return false;
    // Only our own page receives a revision. The host selects the owner by
    // activation and receives no caller ID or proposed command line.
    const auto page = std::find_if(pages.cbegin(), pages.cend(), [&](const QVariant &entry) {
      const auto row = entry.toMap();
      return row["id"] == args[0] && row["revision"] == args[1];
    });
    if (page == pages.cend()) return false;
    const auto data = args[2].typeId() == QMetaType::QVariantMap
        ? QJsonDocument::fromVariant(args[2]).toJson(QJsonDocument::Compact)
        : args[2].typeId() == QMetaType::QString ? args[2].toString().toUtf8() : QByteArray{};
    if (data.size() > 8192) return false;
    const auto doc = QJsonDocument::fromJson(data);
    if (!doc.isObject() || next == 0x3fffffff) return false;
    pending = ++next;
    expiry.start(110000); // trusted review (45s) and helper deadline (60s)
    emit changed();
    send({{"op", "sceneSettings/1"}, {"seq", pending}, {"revision", args[1].toString()},
          {"overrides", doc.object()}});
    return true;
  }

public:
  explicit WorkerPlugins(std::function<void(const QJsonObject &)> transport) : send(std::move(transport)) {
    expiry.setSingleShot(true);
    connect(&expiry, &QTimer::timeout, this, [this] {
      if (reading) {
        reading = false;
        failure = "unavailable";
        emit changed();
      } else finish(false);
    });
  }
  Q_INVOKABLE void openBuiltIn(bool plugins) {
    send({{"op", "builtInSettings/1"}, {"plugins", plugins}});
  }
  Q_INVOKABLE void showSettings(const QString &page = {}) {
    send({{"op", "showSettings/1"}, {"page", page}});
  }
  void update(const QJsonObject &reply) {
    if (reply["op"] == "sceneSettings.reply/1") {
      if (pending && reply["seq"].toInt() == pending) finish(reply["ok"].toBool());
      return;
    }
    received = true;
    valid = reply["ok"].toBool(true) && reply["providers"].isArray();
    rows = valid ? reply["providers"].toArray().toVariantList() : QVariantList{};
    pages = valid ? reply["settingsPages"].toArray().toVariantList() : QVariantList{};
    if (reading) expiry.stop();
    reading = false;
    if (last == "state") failure = valid ? QString{} : QStringLiteral("unavailable");
    emit changed();
  }
  QVariantList providers() const { return rows; }
  QVariantList settingsPages() const { return pages; }
  QVariantList unavailable() const { return {}; }
  bool loaded() const { return valid; }
  bool busy() const { return reading || pending != 0; }
  bool ok() const { return valid && !busy() && failure.isEmpty(); }
  QString action() const { return last; }
  QString message() const {
    if (busy() || ok() || failure.isEmpty()) return {};
    if (failure == "unavailable") return tr("Plugin settings are unavailable.");
    return failure == "declined" ? tr("The edit was not confirmed. Check the settings before retrying.")
                                  : tr("Open Tsuki's plugin settings with Ctrl+Shift+P to make changes.");
  }
  QString code() const { return failure; }
  Q_INVOKABLE void run(QString action, const QVariantList &args = {}) {
    if (busy()) return;
    last = std::move(action);
    failure.clear();
    if (last == "save-settings" && save(args)) return;
    if (last != "state" || !args.isEmpty()) failure = "read_only";
    else if (!received) {
      // Host refreshes once at activation and after any editor change.
      // A scene cannot start extra package-management processes.
      reading = true;
      expiry.start(65000);
    } else if (!valid) failure = "unavailable";
    emit changed();
  }

signals:
  void changed();
};

// The host queues the first covers automatically. An additional request
// may address only a game in the current library. Keep at most 64 decoded
// references per scene, and forget them when the catalogue changes.
class WorkerArtwork final : public QObject {
  Q_OBJECT
  std::function<void(const QJsonObject &)> send;
  QString identity, active;
  int generation = 0;
  QHash<QString, QString> covers, revisions;
  QSet<QString> queued;
  QStringList waiting;
  QTimer drain;

public:
  explicit WorkerArtwork(std::function<void(const QJsonObject &)> transport)
      : send(std::move(transport)) {
    drain.setInterval(35);
    connect(&drain, &QTimer::timeout, this, [this] {
      if (waiting.isEmpty()) return drain.stop();
      const auto id = waiting.takeFirst();
      if (active == identity && revisions.contains(id) && !covers.contains(id))
        send({{"op", "artwork/1"}, {"generation", generation}, {"id", id}});
    });
  }
  void authorize(QString id, int sequence, const QVariantList &games) {
    if (identity != id) { covers.clear(); revisions.clear(); }
    active = identity = std::move(id);
    generation = sequence;
    queued.clear();
    waiting.clear();
    setRevisions(games);
    for (const auto &entry : games.mid(0, 64)) queued.insert(entry.toMap()["appid"].toString());
  }
  Q_INVOKABLE void reset(const QString &, const QString &id) {
    active = id == identity ? id : QString{};
    if (active.isEmpty()) waiting.clear();
  }
  Q_INVOKABLE void setRevisions(const QVariantList &games) {
    QHash<QString, QString> next;
    for (const auto &entry : games) {
      const auto game = entry.toMap();
      next.insert(game["appid"].toString(), game["artworkRevision"].toString());
    }
    covers.removeIf([&](QHash<QString, QString>::iterator item) {
      return !next.contains(item.key()) || next.value(item.key()) != revisions.value(item.key());
    });
    revisions = next;
  }
  Q_INVOKABLE QString cached(const QString &id) const {
    return active.isEmpty() || active != identity ? QString{} : covers.value(id);
  }
  Q_INVOKABLE void queue(const QString &id) {
    if (active.isEmpty() || active != identity || !generation || !revisions.contains(id) ||
        queued.size() >= 320 || queued.contains(id) || covers.contains(id)) return;
    queued.insert(id);
    waiting.append(id);
    if (!drain.isActive()) drain.start();
  }
  void receive(const QJsonObject &reply) {
    const auto id = reply["id"].toString(), url = reply["url"].toString();
    if (identity.isEmpty() || reply["identity"].toString() != identity ||
        reply["generation"].toInt() != generation || !revisions.contains(id) || url.size() > 132000) return;
    if (!covers.contains(id) && covers.size() >= 64) covers.erase(covers.begin());
    covers.insert(id, url);
    if (active == identity) emit ready(id, url);
  }
signals:
  void ready(QString id, QString url);
};

// Mirrors only the public, measured values. The host owns the test, proof,
// authorization and persistence. Closing the page invalidates late replies.
class WorkerCalibration final : public QObject {
  Q_OBJECT
  Q_PROPERTY(bool busy READ busy NOTIFY changed)
  Q_PROPERTY(bool stopping READ stopping NOTIFY changed)
  Q_PROPERTY(bool canProbe READ canProbe NOTIFY changed)
  Q_PROPERTY(bool bandwidthReady READ bandwidthReady NOTIFY changed)
  Q_PROPERTY(bool resultsReady READ resultsReady NOTIFY changed)
  Q_PROPERTY(QVariantMap budget READ budget NOTIFY changed)
  Q_PROPERTY(QVariantList cells READ cells NOTIFY changed)
  Q_PROPERTY(QString message READ message NOTIFY changed)
  Q_PROPERTY(QString endpoint READ endpoint NOTIFY changed)
  std::function<void(const QJsonObject &)> send;
  QJsonObject state, selection;
  int generation = 0;
  bool pending = false;
  bool request(const QString &command, int index = -1) {
    if (!generation) return false;
    pending = true;
    QJsonObject msg{{"op", "calibration/1"}, {"generation", generation}, {"command", command}};
    if (index >= 0) msg["index"] = index;
    emit changed();
    send(msg);
    return true;
  }

public:
  explicit WorkerCalibration(std::function<void(const QJsonObject &)> transport)
      : send(std::move(transport)) {}
  bool busy() const { return pending || state["busy"].toBool(); }
  bool stopping() const { return state["stopping"].toBool(); }
  bool canProbe() const { return !busy() && state["canProbe"].toBool(); }
  bool bandwidthReady() const { return !busy() && state["bandwidthReady"].toBool(); }
  bool resultsReady() const { return !busy() && state["resultsReady"].toBool(); }
  QVariantMap budget() const { return state["budget"].toObject().toVariantMap(); }
  QVariantList cells() const { return state["cells"].toArray().toVariantList(); }
  QString message() const { return pending ? tr("Waiting for approval…") : state["message"].toString(); }
  QString endpoint() const { return selection["ep"].toString(); }
  Q_INVOKABLE void configure(QString ep, QString id, int fps, int quality) {
    QJsonObject next{{"ep", ep}, {"identity", id}, {"fps", fps}, {"quality", quality}};
    if (next == selection || ep.size() > 512 || id.size() > 512) return;
    selection = next;
    state = {};
    pending = false;
    next["op"] = "calibration/1";
    next["command"] = "configure";
    next["generation"] = ++generation;
    emit changed();
    send(next);
  }
  Q_INVOKABLE bool testBandwidth() { return canProbe() && request("bandwidth"); }
  Q_INVOKABLE bool testDecoder() { return bandwidthReady() && request("decoder"); }
  Q_INVOKABLE bool apply(int index) {
    return resultsReady() && index >= 0 && index < 16 && request("apply", index);
  }
  Q_INVOKABLE void stop() { if (busy()) request("stop"); }
  Q_INVOKABLE void back() { if (!busy()) request("back"); }
  Q_INVOKABLE void closeWizard() { configure({}, {}, 0, 0); }
  void receive(const QJsonObject &m) {
    if (m["generation"].toInt() != generation || !generation) return;
    if (m["op"] == "calibration.saved/1") {
      if (!endpoint().isEmpty() && m["ep"] == endpoint()) emit profileApplied(endpoint());
      return;
    }
    pending = false;
    state = m;
    emit changed();
  }
signals:
  void changed();
  void profileApplied(QString ep);
};

// Mirror the launcher-ui/1 surface without exposing the real Client, a
// companion executable, the pairing profile, or persistent host preferences.
// The worker is untrusted. HostBridge validates every operation independently.
class WorkerBridge final : public QObject {
  Q_OBJECT
  Q_PROPERTY(QObject *plugins READ plugins CONSTANT)
  Q_PROPERTY(StreamingQt::LauncherActions *actions READ actions CONSTANT)
  Q_PROPERTY(QObject *calibration READ calibration CONSTANT)
  std::function<void(const QJsonObject &)> send;
  StreamingQt::LauncherActions launcherActions;
  WorkerPlugins manager;
  WorkerArtwork artwork;
  WorkerCalibration wizard;
  QVariantMap pcs, info;
  QHash<QString, QVariantMap> profiles;
  QMap<QString, QJsonObject> staged;
  QJsonObject sending;
  QString saving;
  QTimer flush, selectLater;
  int generation = 0;
  QString libraryEp;
  QVariantMap launch, fields;
  QStringList overflow;
  QStringList recent;
  bool connected = false;
  bool providerEndpoints = false;
  QString lastHost, lastLibrary, identity, checking;
  struct LibraryView {
    QString selected, direct;
    QStringList hidden;
  };
  QHash<QString, LibraryView> view;
  bool discover = false, reduce = false, idle = true, busy = false, exiting = false;

  QVariant setting(const QString &ep, const QString &key, const QVariant &fallback = {}) const {
    auto profile = QJsonObject::fromVariantMap(profiles.value(ep, profiles.value(QString{})));
    if (saving == ep) profile = StreamingQt::StreamSettings::merged(profile, sending);
    profile = StreamingQt::StreamSettings::merged(profile, staged.value(ep));
    return profile.contains(key) ? profile[key].toVariant() : fallback;
  }
  // Older launcher-ui/1 scenes save individual fields synchronously.
  // Preview locally, then submit one coalesced request per profile. Only
  // replace the authoritative copy with the host's response after approval.
  void stage(const QString &ep, const QJsonObject &patch) {
    if (!StreamingQt::StreamSettings::validPatch(patch) || ep.size() > 512 ||
        (!staged.contains(ep) && staged.size() >= 16)) {
      emit message(tr("The stream settings were not accepted."));
      return;
    }
    staged[ep] = StreamingQt::StreamSettings::merged(staged.value(ep), patch);
    flush.start(160);
  }
  void nextSave() {
    if (staged.isEmpty() || launcherActions.busy() || !sending.isEmpty()) return;
    saving = staged.firstKey();
    sending = staged.take(saving);
    if (!launcherActions.saveStream(saving, {}, sending.toVariantMap())) {
      sending = {};
      emit message(tr("The stream settings were not accepted."));
      flush.start(160);
    }
  }

public:
  explicit WorkerBridge(std::function<void(const QJsonObject &)> transport)
      : send(std::move(transport)), launcherActions(send), manager(send), artwork(send), wizard(send) {
    selectLater.setSingleShot(true);
    connect(&selectLater, &QTimer::timeout, this, [this] {
      if (!busy && generation && !identity.isEmpty() && !launcherActions.busy())
        send({{"op", "selection/1"}, {"generation", generation}, {"app", view.value(identity).selected}});
    });
    flush.setSingleShot(true);
    connect(&flush, &QTimer::timeout, this, &WorkerBridge::nextSave);
    connect(&launcherActions, &StreamingQt::LauncherActions::finished, this,
            [this](const QString &action, bool ok, const QVariantMap &value) {
      if (value.contains("profile")) profiles.insert(value["ep"].toString(), value["profile"].toMap());
      const auto ep = value["ep"].toString();
      if (action == "renamePc" || action == "forgetPc") {
        if (value["present"].toBool()) pcs.insert(ep, value["label"]);
        else if (!ep.isEmpty() && ok) {
          pcs.remove(ep);
          info.remove(ep);
          profiles.remove(ep);
          if (lastHost == ep) lastHost.clear();
          if (lastLibrary == ep) lastLibrary.clear();
          if (libraryEp == ep) clearLibrary();
        }
      } else if (action == "setAutoDiscovery" && value.contains("enabled")) {
        discover = value["enabled"].toBool();
      } else if (value.contains("directApp") && value["identity"] == identity && ep == libraryEp) {
        auto &local = view[identity];
        local.direct = value["directApp"].toString();
        local.hidden = value["hiddenApps"].toStringList();
        if (!launch.isEmpty()) launch.insert("always", value["always"]);
        emit libraryViewChanged();
      }
      if (action == "saveStream" && !sending.isEmpty()) {
        sending = {};
        emit streamProfileChanged(saving, ok);
        if (!ok) emit message(tr("The stream settings were not saved."));
      } else if (action == "wake") {
        emit message(ok ? tr("Wake packet sent.") : tr("The wake packet was not sent."));
      }
      if (!staged.isEmpty()) flush.start(160);
    });
  }

  void clearLibrary() {
    identity.clear();
    libraryEp.clear();
    generation = 0;
    launch.clear();
    fields.clear();
    overflow.clear();
    artwork.reset({}, {});
    selectLater.stop();
  }
  void install(QQmlApplicationEngine &engine) {
    auto *context = engine.rootContext();
    context->setContextProperty("backend", this);
    context->setContextProperty("discovery", this);
    context->setContextProperty("artwork", &artwork);
  }

  void receive(const QJsonObject &reply) {
    const auto op = reply["op"].toString();
    const auto ep = reply["ep"].toString();
    if (op == "init") {
      pcs = reply["savedPcs"].toObject().toVariantMap();
      info.clear();
      const auto hosts = reply["info"].toObject();
      for (auto i = hosts.begin(); i != hosts.end(); ++i)
        if (pcs.contains(i.key()))
          info.insert(i.key(), StreamingQt::SceneProtocol::scenePcInfo(i.value().toObject()));
      lastHost = reply["savedHost"].toString();
      lastLibrary = reply["rememberedLibrary"].toString();
      discover = reply["autoDiscovery"].toBool();
      providerEndpoints = reply["providerEndpoints"].toBool();
      reduce = reply["reducedMotion"].toBool();
      const auto settings = reply["profiles"].toObject();
      for (auto i = settings.begin(); i != settings.end(); ++i)
        profiles.insert(i.key(), i.value().toObject().toVariantMap());
    } else if (op == "profiles/1") {
      const auto settings = reply["profiles"].toObject();
      for (auto i = settings.begin(); i != settings.end(); ++i)
        profiles.insert(i.key(), i.value().toObject().toVariantMap());
    } else if (op == "calibration.state/1" || op == "calibration.saved/1") {
      if (op == "calibration.saved/1" && !ep.isEmpty() && reply["profile"].isObject()) {
        profiles.insert(ep, reply["profile"].toObject().toVariantMap());
        emit streamProfileChanged(ep, true);
      }
      wizard.receive(reply);
    } else if (op == "launcher.reply/1" || op == "launcher.controllersChanged/1") {
      launcherActions.receive(reply);
    } else if (op == "candidate") {
      emit candidate(ep, reply["name"].toString());
    } else if (op == "finished") {
      emit finished();
    } else if (op == "availability") {
      checking.clear();
      emit availability(ep, reply["state"].toString(), reply["identity"].toString());
    } else if (op == "snapshot") {
      libraryEp = ep;
      selectLater.stop();
      generation = reply["generation"].toInt();
      identity = reply["identity"].toString();
      launch = reply["launch"].toObject().toVariantMap();
      fields = reply["fields"].toObject().toVariantMap();
      overflow = reply["overflow"].toVariant().toStringList();
      const auto games = reply["games"].toArray().toVariantList();
      artwork.authorize(identity, generation, games);
      idle = reply["idle"].toBool();
      recent = reply["recent"].toVariant().toStringList();
      info.insert(ep, StreamingQt::SceneProtocol::scenePcInfo(reply["info"].toObject()));
      view.insert(identity, LibraryView{reply["selected"].toString(), reply["directApp"].toString(),
                                        reply["hiddenApps"].toVariant().toStringList()});
      if (!pcs.contains(ep)) pcs.insert(ep, reply["name"].toString());
      lastLibrary = ep;
      emit snapshot(reply["name"].toString(), games, view.value(identity).selected);
    } else if (op == "startFields") {
      emit startFields(reply["fields"].toObject().toVariantMap());
    } else if (op == "operationReply") {
      emit operationReply(reply["reply"].toObject().toVariantMap());
    } else if (op == "connectivityResult/1") {
      const auto result = reply["result"].toObject();
      if (reply.size() == 2 && StreamingQt::SceneProtocol::validConnectivity(result))
        emit connectivityResult(result.toVariantMap());
    } else if (op == "plugins" || op == "sceneSettings.reply/1") {
      manager.update(reply);
    } else if (op == "artwork") {
      artwork.receive(reply);
    } else if (op == "message") {
      emit message(reply["text"].toString());
    } else if (op == "stageChanged") {
      emit stageChanged(reply["stage"].toString());
    } else if (op == "launchWarning") {
      emit launchWarning(reply["code"].toString());
    } else if (op == "streamConnected") {
      connected = true;
      emit streamConnected();
    } else if (op == "done") {
      busy = false;
      exiting = reply["exitingViewer"].toBool();
      emit done(reply["ok"].toBool());
    }
  }

  StreamingQt::LauncherActions *actions() { return &launcherActions; }
  QObject *plugins() { return &manager; }
  WorkerCalibration *calibration() { return &wizard; }
  Q_INVOKABLE void scan() { send({{"op", "scan"}}); }
  Q_INVOKABLE void stop() { send({{"op", "stopScan"}}); }
  Q_INVOKABLE bool checkAddress(const QString &ep) {
    if (busy || !checking.isEmpty() || ep.isEmpty()) return false;
    checking = ep;
    send({{"op", "check"}, {"ep", ep}});
    return true;
  }
  Q_INVOKABLE bool run(const QString &cmd, const QString &ep, const QStringList &args) {
    return runWithFields(cmd, ep, args, {});
  }
  Q_INVOKABLE bool runWithFields(const QString &cmd, const QString &ep, const QStringList &args,
                                 const QVariantMap &invocation) {
    if (busy || (!invocation.isEmpty() && cmd != "stream")) return false;
    if (cmd == "stream") connected = false;
    if (cmd == "restore-library" || cmd == "ui-library-v3") clearLibrary();
    QJsonObject msg{{"op", "run"}, {"cmd", cmd}, {"ep", ep}, {"args", QJsonArray::fromStringList(args)}};
    if (!invocation.isEmpty()) msg.insert("invocation", QJsonObject::fromVariantMap(invocation));
    busy = true;
    send(msg);
    return true;
  }
  Q_INVOKABLE QVariantMap serverFields() const { return fields; }
  Q_INVOKABLE QStringList serverFieldOverflow() const { return overflow; }
  Q_INVOKABLE QVariantMap launchOptions() const { return launch; }
  Q_INVOKABLE bool setLaunchPreference(bool enabled) {
    return !libraryEp.isEmpty() && launcherActions.setLaunchPreference(libraryEp, enabled);
  }
  Q_INVOKABLE bool peerOperation(const QString &ep, const QVariantMap &call) {
    if (busy || ep.isEmpty() || ep != libraryEp || !generation) return false;
    busy = true;
    send({{"op", "peerOperation/1"}, {"generation", generation}, {"call", QJsonObject::fromVariantMap(call)}});
    return true;
  }
  Q_INVOKABLE void cancelPeerOperation() { send({{"op", "cancelPeerOperation"}}); }
  Q_INVOKABLE void cancelPair() { send({{"op", "cancelPair"}}); }
  Q_INVOKABLE void disconnectLocal() { send({{"op", "disconnectLocal"}}); }
  Q_INVOKABLE bool validEndpoint(const QString &ep) const {
    if (providerEndpoints) return StreamingQt::providerAddress(ep);
    const auto parts = ep.trimmed().split(':');
    return (parts.size() == 1 || (parts.size() == 2 && parts.last().toUShort())) &&
           QHostAddress(parts.first()).protocol() == QAbstractSocket::IPv4Protocol;
  }

  // Stored preferences and sensitive actions are brokered by the trusted host.
  Q_INVOKABLE QVariantMap savedPcs() const { return pcs; }
  Q_INVOKABLE QString savedHost() const { return lastHost; }
  Q_INVOKABLE QString rememberedLibrary() const { return lastLibrary; }
  Q_INVOKABLE void rememberPc(const QString &ep, const QString &name) {
    if (pcs.contains(ep)) launcherActions.renamePc(ep, name);
    else pcs.insert(ep, name); // Pending manual entry. Host saves after authentication.
  }
  Q_INVOKABLE void forgetPc(const QString &ep) { launcherActions.forgetPc(ep); }
  Q_INVOKABLE QVariantMap lastInfo(const QString &ep) const { return info.value(ep).toMap(); }
  Q_INVOKABLE bool wakePc(const QString &ep) {
    return info.value(ep).toMap().value("canWake").toBool() && launcherActions.wakePc(ep);
  }
  Q_INVOKABLE QStringList recentIds() const { return recent; }
  Q_INVOKABLE bool viewerConnected() const { return connected; }
  Q_INVOKABLE QString libraryIdentity() const { return identity; }
  Q_INVOKABLE bool idleLibrary() const { return idle; }
  Q_INVOKABLE bool exitingViewer() const { return exiting; }
  Q_INVOKABLE QString directApp() const { return view.value(identity).direct; }
  Q_INVOKABLE void setDirect(const QString &id) {
    if (!identity.isEmpty()) launcherActions.setDirect(libraryEp, id);
  }
  Q_INVOKABLE QStringList hiddenApps() const { return view.value(identity).hidden; }
  Q_INVOKABLE void setHidden(const QString &id, bool hide) {
    if (!identity.isEmpty()) launcherActions.setHidden(libraryEp, id, hide);
  }
  Q_INVOKABLE void selectApp(const QString &id) {
    if (identity.isEmpty()) return;
    view[identity].selected = id;
    selectLater.start(250);
  }
  Q_INVOKABLE bool autoDiscovery() const { return discover; }
  Q_INVOKABLE void setAutoDiscovery(bool on) { launcherActions.setAutoDiscovery(on); }
  Q_INVOKABLE bool reducedMotion() const { return reduce; }
  Q_INVOKABLE void setReducedMotion(bool on) { reduce = on; }
  Q_INVOKABLE QVariantMap videoProfile(const QString &ep) const { return setting(ep, "video").toMap(); }
  Q_INVOKABLE void saveVideo(const QString &ep, const QVariantMap &v) {
    auto video = QJsonObject::fromVariantMap(v);
    video.remove("tracing"); // never an isolated scene preference
    stage(ep, {{"video", video}});
  }
  Q_INVOKABLE QString vrr(const QString &ep) const {
    return setting(ep, "vrr", "0,8ms,9950,120,500,1").toString();
  }
  Q_INVOKABLE void saveVrr(const QString &ep, const QString &v) { stage(ep, {{"vrr", v}}); }
  Q_INVOKABLE bool preference(const QString &ep, const QString &key) const {
    return setting(ep, key).toBool();
  }
  Q_INVOKABLE void savePreference(const QString &ep, const QString &key, bool value) {
    if (key == "grayscale" || key == "overlay") stage(ep, {{key, value}});
  }
  Q_INVOKABLE QString diagnosticsDir() const { return {}; }
  Q_INVOKABLE QUrl diagnosticsFolder() const { return {}; }
  Q_INVOKABLE bool exportLatest() const { return false; }

signals:
  void windowModeRequested(QString mode);
  void candidate(QString ep, QString name);
  void streamProfileChanged(QString ep, bool saved);
  void libraryViewChanged();
  void startFields(QVariantMap fields);
  void operationReply(QVariantMap reply);
  void connectivityResult(QVariantMap result);
  void finished();
  void availability(QString ep, QString state, QString identity);
  void snapshot(QString name, QVariantList games, QString selected);
  void message(QString text);
  void launchWarning(QString code);
  void stageChanged(QString stage);
  void streamConnected();
  void done(bool ok);
  // The trusted launcher handles pairing and diagnostics itself.
  void pairingPin(QString pin);
  void pairingQr(QString modules, int side);
  void exported(bool ok, QString result);
};

} // namespace Isolated
