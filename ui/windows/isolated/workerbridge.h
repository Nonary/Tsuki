#pragma once

#include <QHash>
#include <QHostAddress>
#include <QJsonArray>
#include <QJsonObject>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QUrl>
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
  Q_PROPERTY(bool loaded READ loaded CONSTANT)
  Q_PROPERTY(bool busy READ busy CONSTANT)
  Q_PROPERTY(bool ok READ ok NOTIFY changed)
  Q_PROPERTY(QString action READ action NOTIFY changed)
  Q_PROPERTY(QString message READ message NOTIFY changed)
  Q_PROPERTY(QString code READ code NOTIFY changed)

  QVariantList rows, pages;
  QString last = "state";

public:
  void update(const QJsonObject &reply) {
    rows = reply["providers"].toArray().toVariantList();
    pages = reply["settingsPages"].toArray().toVariantList();
    emit changed();
  }
  QVariantList providers() const { return rows; }
  QVariantList settingsPages() const { return pages; }
  QVariantList unavailable() const { return {}; }
  bool loaded() const { return true; }
  bool busy() const { return false; }
  bool ok() const { return last == "state"; }
  QString action() const { return last; }
  QString message() const {
    return ok() ? QString{} : tr("Open Tsuki's plugin settings with Ctrl+Shift+P to make changes.");
  }
  QString code() const { return ok() ? QString{} : QStringLiteral("read_only"); }
  Q_INVOKABLE void run(QString action, const QVariantList & = {}) {
    last = std::move(action);
    emit changed();
  }

signals:
  void changed();
};

// The host queues thumbnails for the library it authenticated. Neither file
// URLs nor cover fetch requests originating in the scene cross the boundary.
class WorkerArtwork final : public QObject {
  Q_OBJECT
  QString identity;

public:
  Q_INVOKABLE void reset(const QString &, const QString &id) { identity = id; }
  Q_INVOKABLE void setRevisions(const QVariantList &) {}
  Q_INVOKABLE QString cached(const QString &) const { return {}; }
  Q_INVOKABLE void queue(const QString &) {}
  void receive(const QJsonObject &reply) {
    if (!identity.isEmpty() && reply["identity"].toString() == identity)
      emit ready(reply["id"].toString(), reply["url"].toString());
  }

signals:
  void ready(QString id, QString url);
};

// Some scenes bind the calibration message even while the wizard is hidden.
// Keep the status readable without granting a network or decoder probe.
class WorkerCalibration final : public QObject {
  Q_OBJECT
  Q_PROPERTY(bool busy READ unavailable CONSTANT)
  Q_PROPERTY(bool stopping READ unavailable CONSTANT)
  Q_PROPERTY(bool canProbe READ unavailable CONSTANT)
  Q_PROPERTY(bool bandwidthReady READ unavailable CONSTANT)
  Q_PROPERTY(bool resultsReady READ unavailable CONSTANT)
  Q_PROPERTY(QVariantMap budget READ budget CONSTANT)
  Q_PROPERTY(QVariantList cells READ cells CONSTANT)
  Q_PROPERTY(QString message READ message CONSTANT)

public:
  bool unavailable() const { return false; }
  QVariantMap budget() const { return {}; }
  QVariantList cells() const { return {}; }
  QString message() const { return tr("Calibration is available in Tsuki's built-in launcher."); }
  Q_INVOKABLE void configure(const QString &, const QString &, int, int) {}
  Q_INVOKABLE void closeWizard() {}

signals:
  void profileApplied(QString ep);
};

// Mirror the launcher-ui/1 surface without exposing the real Client, a
// companion executable, the pairing profile, or persistent host preferences.
// The worker is untrusted. HostBridge validates every operation independently.
class WorkerBridge final : public QObject {
  Q_OBJECT
  Q_PROPERTY(QObject *plugins READ plugins CONSTANT)
  Q_PROPERTY(QObject *calibration READ calibration CONSTANT)
  std::function<void(const QJsonObject &)> send;
  WorkerPlugins manager;
  WorkerArtwork artwork;
  WorkerCalibration wizard;
  QVariantMap pcs, info;
  QHash<QString, QVariantMap> profiles;
  QString lastHost, lastLibrary, identity, checking;
  struct LibraryView {
    QString selected, direct;
    QStringList hidden;
  };
  QHash<QString, LibraryView> view;
  bool discover = false, reduce = false, idle = true, busy = false, exiting = false;

  QVariant setting(const QString &ep, const QString &key, const QVariant &fallback = {}) const {
    return profiles.value(ep).value(key, profiles.value(QString{}).value(key, fallback));
  }

public:
  explicit WorkerBridge(std::function<void(const QJsonObject &)> send)
      : send(std::move(send)) {}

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
      lastHost = reply["savedHost"].toString();
      lastLibrary = reply["rememberedLibrary"].toString();
      discover = reply["autoDiscovery"].toBool();
      reduce = reply["reducedMotion"].toBool();
      const auto settings = reply["profiles"].toObject();
      for (auto i = settings.begin(); i != settings.end(); ++i)
        profiles.insert(i.key(), i.value().toObject().toVariantMap());
    } else if (op == "candidate") {
      emit candidate(ep, reply["name"].toString());
    } else if (op == "finished") {
      emit finished();
    } else if (op == "availability") {
      checking.clear();
      emit availability(ep, reply["state"].toString(), reply["identity"].toString());
    } else if (op == "snapshot") {
      identity = reply["identity"].toString();
      idle = reply["idle"].toBool();
      info.insert(ep, reply["info"].toObject().toVariantMap());
      if (!view.contains(identity))
        view.insert(identity, LibraryView{reply["selected"].toString(), reply["directApp"].toString(),
                                          reply["hiddenApps"].toVariant().toStringList()});
      emit snapshot(reply["name"].toString(), reply["games"].toArray().toVariantList(),
                    view.value(identity).selected);
    } else if (op == "plugins") {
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
      emit streamConnected();
    } else if (op == "done") {
      busy = false;
      exiting = reply["exitingViewer"].toBool();
      emit done(reply["ok"].toBool());
    }
  }

  QObject *plugins() { return &manager; }
  QObject *calibration() { return &wizard; }
  Q_INVOKABLE void scan() { send({{"op", "scan"}}); }
  Q_INVOKABLE bool checkAddress(const QString &ep) {
    if (busy || !checking.isEmpty() || ep.isEmpty()) return false;
    checking = ep;
    send({{"op", "check"}, {"ep", ep}});
    return true;
  }
  Q_INVOKABLE bool run(const QString &cmd, const QString &ep, const QStringList &args) {
    if (busy) return false;
    busy = true;
    send({{"op", "run"}, {"cmd", cmd}, {"ep", ep}, {"args", QJsonArray::fromStringList(args)}});
    return true;
  }
  Q_INVOKABLE void cancelPair() { send({{"op", "cancelPair"}}); }
  Q_INVOKABLE void disconnectLocal() { send({{"op", "disconnectLocal"}}); }
  Q_INVOKABLE bool validEndpoint(const QString &ep) const {
    const auto parts = ep.trimmed().split(':');
    return (parts.size() == 1 || (parts.size() == 2 && parts.last().toUShort())) &&
           QHostAddress(parts.first()).protocol() == QAbstractSocket::IPv4Protocol;
  }

  // Changes to the scene's view of the current library and stream options
  // affect only this session. Only validated launch options reach the viewer.
  Q_INVOKABLE QVariantMap savedPcs() const { return pcs; }
  Q_INVOKABLE QString savedHost() const { return lastHost; }
  Q_INVOKABLE QString rememberedLibrary() const { return lastLibrary; }
  Q_INVOKABLE void rememberPc(const QString &ep, const QString &name) { pcs.insert(ep, name); }
  Q_INVOKABLE void forgetPc(const QString &ep) {
    pcs.remove(ep);
    info.remove(ep);
    if (lastHost == ep) lastHost.clear();
    if (lastLibrary == ep) lastLibrary.clear();
  }
  Q_INVOKABLE QVariantMap lastInfo(const QString &ep) const { return info.value(ep).toMap(); }
  Q_INVOKABLE bool wakePc(const QString &) const { return false; }
  Q_INVOKABLE QString libraryIdentity() const { return identity; }
  Q_INVOKABLE bool idleLibrary() const { return idle; }
  Q_INVOKABLE bool exitingViewer() const { return exiting; }
  Q_INVOKABLE QString directApp() const { return view.value(identity).direct; }
  Q_INVOKABLE void setDirect(const QString &id) {
    if (!identity.isEmpty() && !hiddenApps().contains(id)) view[identity].direct = id;
  }
  Q_INVOKABLE QStringList hiddenApps() const { return view.value(identity).hidden; }
  Q_INVOKABLE void setHidden(const QString &id, bool hide) {
    if (identity.isEmpty() || (hide && directApp() == id)) return;
    auto &hidden = view[identity].hidden;
    hidden.removeAll(id);
    if (hide) hidden.append(id);
  }
  Q_INVOKABLE void selectApp(const QString &id) {
    if (!identity.isEmpty()) view[identity].selected = id;
  }
  Q_INVOKABLE bool autoDiscovery() const { return discover; }
  Q_INVOKABLE void setAutoDiscovery(bool on) { discover = on; }
  Q_INVOKABLE bool reducedMotion() const { return reduce; }
  Q_INVOKABLE void setReducedMotion(bool on) { reduce = on; }
  Q_INVOKABLE QVariantMap videoProfile(const QString &ep) const { return setting(ep, "video").toMap(); }
  Q_INVOKABLE void saveVideo(const QString &ep, const QVariantMap &v) { profiles[ep]["video"] = v; }
  Q_INVOKABLE QString vrr(const QString &ep) const {
    return setting(ep, "vrr", "0,8ms,9950,120,500,1").toString();
  }
  Q_INVOKABLE void saveVrr(const QString &ep, const QString &v) { profiles[ep]["vrr"] = v; }
  Q_INVOKABLE bool preference(const QString &ep, const QString &key) const {
    return setting(ep, key).toBool();
  }
  Q_INVOKABLE void savePreference(const QString &ep, const QString &key, bool value) {
    if (key == "grayscale" || key == "overlay") profiles[ep][key] = value;
  }
  Q_INVOKABLE QString diagnosticsDir() const { return {}; }
  Q_INVOKABLE QUrl diagnosticsFolder() const { return {}; }
  Q_INVOKABLE bool exportLatest() const { return false; }

signals:
  void candidate(QString ep, QString name);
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
