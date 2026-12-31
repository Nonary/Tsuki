#pragma once

#include "../clientbridge.h"
#include "../launcherbroker.h"
#include "calibrationhost.h"
#include <qt/artwork.h>
#include <qt/discovery.h>
#include <qt/sceneprotocol.h>
#include <QElapsedTimer>
#include "../confirmation.h"
#include <functional>
#include <utility>

namespace Isolated {

// Only presentation and stream choices, never filenames, plugin selection,
// pairing data, library identifiers or arbitrary process arguments. The
// companion still validates the ranges and consistency of these choices.
inline bool playbackOptions(const QStringList &args, bool demo) {
  static const QRegularExpression display(
      R"(\A--(?:presentation=(?:fullscreen|windowed|borderless),[01],[01]|vrr=(?:0|1,[0-9]{1,6}(?:ms)?,[0-9]{1,5},[0-9]{1,5},[0-9]{1,6},[01])|decoder=(?:software|hardware|auto)|ultra-low-latency|stats)\z)");
  static const QRegularExpression stream(
      R"(\A--(?:mode=[0-9]{1,5}x[0-9]{1,5}x[0-9]{1,4}|bitrate=[0-9]{1,8}|profile=(?:h264|hevc|av1|pyrowave)(?:10)?(?:-444)?(?:-hdr)?|desktop=[01],[01],[01],[0-2],[01]|pad=[01],[01],[01],[01]|channels=[268]|packet-pace=[0-9]{1,4}|repair-tolerance-us=[0-9]{1,6}|host-speakers|mute-inactive|optimize|grayscale|overlay)\z)");
  QSet<QString> seen;
  for (const auto &arg : args) {
    if (!display.match(arg).hasMatch() && (demo || !stream.match(arg).hasMatch())) return false;
    const auto name = arg.section('=', 0, 0);
    if (seen.contains(name)) return false;
    seen.insert(name);
  }
  return true;
}

class HostBridge final : public QObject {
  Client &client;
  StreamingQt::Discovery &discovery;
  Confirmation prompt;
  StreamingQt::Artwork artwork;
  std::function<void(QJsonObject)> send;
  bool disabled;
  LauncherBroker broker;
  CalibrationHost calibration;
  QSet<QString> known, declined;
  QString task, libraryEp, pairingEp, delayedCheck;
  int coverGeneration = 0, coverRequests = 0;
  bool peerAsking = false, peerAnswered = false, scanning = false;
  QTimer peerDeadline;
  QElapsedTimer peerTime, selectionTime, settingsTime, editTime;
  QString sceneOwner;
  int lastEdit = 0, writing = 0;
  QString seatAlias;
  QElapsedTimer scanTime, checkTime, refreshTime, networkTime, probeTime;
  static bool due(QElapsedTimer &clock, int ms) {
    if (clock.isValid() && clock.elapsed() < ms) return false;
    clock.start();
    return true;
  }
  static QJsonObject fields(const QVariantMap &map, std::initializer_list<const char *> names) {
    QJsonObject result;
    for (auto name : names)
      if (map.contains(name)) result.insert(name, QJsonValue::fromVariant(map.value(name)));
    return result;
  }
  QJsonObject pcInfo(const QString &ep) const {
    auto result = fields(client.lastInfo(ep), {"game", "sleep"});
    result["canWake"] = client.canWake(ep);
    return result;
  }
  // The optional page is a navigation hint for the trusted editor. This
  // message cannot supply values, install a plugin or change a grant.
  bool canOpenSettings(const QString &page) {
    if (disabled || writing || !task.isEmpty() || broker.busy() || prompt.busy() ||
        !client.actionsAvailable()) return false;
    if (page.isEmpty()) return true;
    auto *manager = client.plugins();
    if (!page.startsWith("core.") || manager->busy() || !manager->ok()) return false;
    for (const auto &row : manager->settingsPages())
      if (row.toMap().value("id").toString() == page) return true;
    return false;
  }
  QJsonObject scenePage() const {
    const auto *manager = client.plugins();
    if (disabled || sceneOwner.isEmpty() || manager->busy() || !manager->ok()) return {};
    for (const auto &p : manager->providers()) {
      const auto provider = p.toMap();
      if (provider.value("id") != sceneOwner || provider.value("contract") != "launcher-ui/1" ||
          !provider.value("packaged").toBool()) continue;
      for (const auto &entry : manager->settingsPages()) {
        const auto page = QJsonObject::fromVariantMap(entry.toMap());
        if (page["id"] == sceneOwner && page["contract"] == "launcher-ui/1" &&
            StreamingQt::PluginWire::settingsPage(page)) return page;
      }
    }
    return {};
  }
  void editReply(int serial, bool accepted) {
    if (!disabled)
      send({{"op", "sceneSettings.reply/1"}, {"seq", serial}, {"ok", accepted}});
  }
  void editScene(const QJsonObject &request) {
    const int serial = request["seq"].toInt();
    if (serial <= lastEdit || request.size() != 4 || !request["overrides"].isObject() ||
        !canOpenSettings(sceneOwner)) return editReply(serial, false);
    lastEdit = serial;
    const auto page = scenePage();
    const auto edits = request["overrides"].toObject();
    if (page.isEmpty() || page["revision"] != request["revision"] ||
        QJsonDocument(edits).toJson(QJsonDocument::Compact).size() > 8192)
      return editReply(serial, false);
    const auto proposed = StreamingQt::PluginWire::proposedConfig(page, edits);
    if (proposed.isEmpty() || !due(editTime, 500)) return editReply(serial, false);
    // Review includes explicit default pins and every key that would reset.
    // Labels and free text from the package never enter the trusted prompt.
    static const QRegularExpression controls(R"([\p{C}\p{Zl}\p{Zp}])");
    QStringList changes;
    for (auto it = proposed.begin(); it != proposed.end(); ++it) {
      const auto key = it.key();
      if (!edits.contains(key) && !page["overridden"].toArray().contains(key)) continue;
      if (controls.match(it.value().toString()).hasMatch()) return editReply(serial, false);
      auto value = QJsonDocument(QJsonArray{it.value()}).toJson(QJsonDocument::Compact);
      const auto text = QString::fromUtf8(value.mid(1, value.size() - 2));
      changes << (edits.contains(key) ? tr("%1 = %2").arg(key, text)
                                       : tr("%1 = %2 (reset)").arg(key, text));
    }
    if (changes.isEmpty()) return editReply(serial, false);
    const auto question = tr("Replace saved settings for %1?\n%2").arg(sceneOwner, changes.join('\n'));
    prompt.ask(question, [this, serial, page, edits](bool yes) {
      if (!yes || !canOpenSettings(sceneOwner) || scenePage() != page) return editReply(serial, false);
      // The existing manager re-checks this exact revision and owner under
      // the writer lock. The scene cannot select an operation on another ID.
      writing = serial;
      client.plugins()->run("save-settings", {sceneOwner, page["revision"].toString(), edits.toVariantMap()});
    });
  }
  void plugins() {
    auto *p = client.plugins();
    if (disabled || p->busy()) return;
    const int edit = std::exchange(writing, 0);
    if (!p->ok()) {
      if (edit) {
        editReply(edit, false);
        // Reload after a stale edit or ambiguous write. Never retry it.
        QTimer::singleShot(0, this, [this] { if (!disabled) client.plugins()->run("state"); });
      } else if (p->action() == "state") send({{"op", "plugins"}, {"ok", false}});
      return;
    }
    const auto own = scenePage();
    QJsonArray providers, pages;
    for (const auto &entry : p->providers())
      providers.append(fields(entry.toMap(), {"id", "name", "version", "contract", "packaged"}));
    for (const auto &entry : p->settingsPages()) {
      auto page = entry.toMap();
      if (page.value("id").toString().startsWith("core.")) {
        auto view = fields(page, {"id", "name", "contract", "settings", "config", "overridden", "invalid"});
        if (!own.isEmpty() && view["id"] == sceneOwner) view["revision"] = own["revision"];
        pages.append(view);
      }
    }
    QJsonObject out{{"op", "plugins"}, {"providers", providers}, {"settingsPages", pages}};
    const bool fits = QJsonDocument(out).toJson(QJsonDocument::Compact).size() <= 512 * 1024;
    if (fits) send(out);
    else send({{"op", "plugins"}, {"ok", false}});
    if (edit) editReply(edit, fits && !own.isEmpty() && p->target() == sceneOwner && p->action() == "save-settings");
  }
  void cover(const QString &id, const QString &url) {
    if (disabled || url.isEmpty() || !client.currentGame(libraryEp, id) ||
        artwork.cached(id) != url) return;
    // The image URL comes exclusively from the trusted thumbnail cache. Send
    // only re-encoded pixels, not a path or metadata from the cached file.
    QImage image(QUrl(url).toLocalFile(), "PNG");
    if (image.isNull()) return;
    QByteArray bytes;
    QBuffer buffer(&bytes);
    buffer.open(QIODevice::WriteOnly);
    if (!image.scaled(130, 181, Qt::KeepAspectRatio, Qt::SmoothTransformation).save(&buffer, "PNG") ||
        bytes.size() > 96 * 1024)
      return;
    send({{"op", "artwork"}, {"generation", coverGeneration},
          {"identity", client.libraryIdentity()},
          {"id", id},
          {"url", "data:image/png;base64," + QString::fromLatin1(bytes.toBase64())}});
  }
  void snapshot(const QString &name, const QVariantList &list, const QString &selected) {
    if (task != "ui-library-v3" && task != "refresh-library" && task != "restore-library") return;
    const auto generation = ++coverGeneration;
    coverRequests = 0;
    auto launch = client.launchOptions();
    if (!launch.value("generation").toString().isEmpty()) {
      seatAlias = QUuid::createUuid().toString(QUuid::Id128);
      launch.insert("generation", seatAlias);
    } else seatAlias.clear();
    QJsonArray games;
    for (const auto &game : list)
      games.append(fields(game.toMap(), {"appid", "name", "running", "hidden", "artworkRevision", "fields", "libraryView"}));
    QJsonObject out{{"op", "snapshot"},
                    {"ep", libraryEp},
                    {"name", name},
                    {"games", games},
                    {"generation", generation},
                    {"launch", QJsonObject::fromVariantMap(launch)},
                    {"fields", QJsonObject::fromVariantMap(client.serverFields())},
                    {"overflow", QJsonArray::fromStringList(client.serverFieldOverflow())},
                    {"selected", selected},
                    {"identity", client.libraryIdentity()},
                    {"idle", client.idleLibrary()},
                    {"info", pcInfo(libraryEp)},
                    {"recent", QJsonArray::fromStringList(client.recentIds().mid(0, 20))},
                    {"directApp", client.directApp()},
                    {"hiddenApps", QJsonArray::fromStringList(client.hiddenApps())}};
    if (QJsonDocument(out).toJson(QJsonDocument::Compact).size() > 1500 * 1024) {
      // An optional view must never displace a valid base snapshot.
      QJsonArray original;
      for (const auto &value : std::as_const(games)) {
        auto row = value.toObject();
        row.remove("libraryView");
        original.append(row);
      }
      out["games"] = original;
      if (QJsonDocument(out).toJson(QJsonDocument::Compact).size() > 1500 * 1024) {
        libraryEp.clear();
        return;
      }
    }
    send(out);
    if (task != "refresh-library") artwork.reset(libraryEp, client.libraryIdentity());
    artwork.setRevisions(list);
    // Stagger cached covers so one large library cannot fill the pipe
    // before the UI has returned from its snapshot handler.
    for (int i = 0; i < list.size() && i < 64; ++i) {
      const auto id = list.at(i).toMap().value("appid").toString();
      QTimer::singleShot(i * 20, this, [this, id, generation] {
        if (generation != coverGeneration || libraryEp.isEmpty()) return;
        const auto url = artwork.cached(id);
        if (url.isEmpty())
          artwork.queue(id);
        else
          cover(id, url);
      });
    }
  }
  void denied() {
    send({{"op", "message"}, {"text", tr("Tsuki declined this launcher request.")}});
    send({{"op", "done"}, {"ok", false}});
  }
  bool launchArguments(const QStringList &args, QString *explanation = nullptr) const {
    if (args.size() < 2 || !client.currentGame(libraryEp, args.first()) ||
        args.first().startsWith('-')) return false;
    const auto seats = client.launchOptions();
    const auto state = seats.value("state").toString();
    const auto port = seats.value("port").toUInt();
    auto flags = args.mid(2);
    const auto action = args[1];
    if (action == "--launch" || action == "--resume") {
      const auto &games = client.librarySnapshot().games;
      if (std::none_of(games.cbegin(), games.cend(), [&](const QVariant &value) {
            return value.toMap().value("appid") == args.first() &&
                   value.toMap().value("running").toBool() == (action == "--resume");
          })) return false;
      if (flags.removeOne("--seat=console")) {
        if (!port && state != "local" && state != "console-only") return false;
        if (explanation) *explanation = tr("\nUse the PC’s console session.");
      }
    } else if ((state == "local" && action == "--seat=isolated") ||
               (state == "ready" && port && action == "--seat=isolated:" + QString::number(port))) {
      if (explanation) *explanation = tr("\nUse an isolated session on this PC.");
    } else return false;
    return playbackOptions(flags, false);
  }
  void peerOperation(const QJsonObject &request) {
    using namespace StreamingQt::SceneProtocol;
    QStringList parameters;
    const auto call = request["call"].toObject();
    const auto ep = libraryEp, identity = client.libraryIdentity();
    if (disabled || writing || !task.isEmpty() || prompt.busy() || broker.busy() || !client.actionsAvailable() ||
        !client.currentLibrary(ep) || request.size() != 3 ||
        request["generation"].toInt() != coverGeneration || !pairedRead(call, parameters) ||
        !due(peerTime, 1000)) return denied();
    auto question = tr("Run the declared read operation %1 on the paired PC at %2 and share its "
                       "response with this launcher?").arg(call["operation"].toString(), ep);
    if (!parameters.isEmpty()) question += '\n' + parameters.join(", ");
    peerAsking = true;
    prompt.ask(question, [this, call, ep, identity](bool yes) {
      peerAsking = false;
      if (!yes || disabled || !task.isEmpty() || ep != libraryEp || identity != client.libraryIdentity() ||
          !client.currentLibrary(ep) || !client.peerOperation(ep, call.toVariantMap())) return denied();
      peerAnswered = false;
      task = "peerOperation";
      peerDeadline.start(30000);
    });
  }
  void cancelPeerOperation() {
    if (peerAsking) {
      peerAsking = false;
      prompt.dismiss();
      if (!disabled) denied();
    } else if (task == "peerOperation") {
      peerDeadline.stop();
      client.cancelPeerOperation();
    }
  }
  void launcherReply(const QJsonObject &reply) {
    if (disabled) return;
    if (reply["ok"].toBool() && reply["action"] == "saveStream" &&
        reply["value"].toObject()["ep"] == "") {
      // Re-read only the scenes' existing public profiles. Some PCs inherit
      // defaults for just one category and have private values for others.
      QJsonObject profiles;
      const auto saved = client.savedPcs();
      for (const auto &ep : std::as_const(known))
        if (saved.contains(ep)) profiles.insert(ep, client.streamProfile(ep));
      send({{"op", "profiles/1"}, {"profiles", profiles}});
    }
    if (reply["ok"].toBool() && reply["action"] == "forgetPc") {
      const auto ep = reply["value"].toObject()["ep"].toString();
      known.remove(ep);
      calibration.availability(ep, "unavailable", {});
      if (libraryEp == ep) {
        libraryEp.clear();
        ++coverGeneration;
        artwork.reset({}, {});
      }
    }
    send(reply);
  }
  void run(const QJsonObject &request) {
    const auto cmd = request.value("cmd").toString(), ep = request.value("ep").toString();
    if (disabled || writing || !task.isEmpty() || prompt.busy() || broker.busy() ||
        client.calibration()->busy() || !request.value("args").isArray() ||
        !request["ep"].isString() || !request["cmd"].isString() ||
        request.size() != (request.contains("invocation") ? 5 : 4)) return denied();
    const auto invocation = request["invocation"].toObject();
    QStringList parameters;
    if (request.contains("invocation") &&
        (cmd != "stream" || !StreamingQt::SceneProtocol::invocation(invocation, parameters))) return denied();
    const auto array = request.value("args").toArray();
    if (array.size() > 32) return denied();
    QStringList args;
    for (const auto &arg : array) {
      const bool game = args.isEmpty() && (cmd == "stream" || cmd == "ui-quit-session-v1");
      if (!arg.isString() || arg.toString().toUtf8().size() > (game ? 512 : 128)) return denied();
      args.append(arg.toString());
    }
    const bool current = ep == libraryEp && client.currentLibrary(ep);
    QString question;
    QStringList approvedArgs;
    const auto identity = client.libraryIdentity();
    if (cmd == "demo-video") {
      if (!ep.isEmpty() || !playbackOptions(args, true)) return denied();
      question = tr("Play the local Tsuki demo?");
    } else if (!known.contains(ep) || !StreamingQt::providerAddress(ep)) {
      return denied();
    } else if (cmd == "ui-library-v3" && args.isEmpty()) {
      if (!current) question = tr("Share games, artwork and public protocol fields from %1 with this launcher and remember your selection?").arg(ep);
    } else if (cmd == "restore-library" && ep == client.rememberedLibrary() && args.isEmpty()) {
      question = tr("Share saved games, artwork and public protocol fields from %1 with this launcher and remember your selection?").arg(ep);
    } else if (cmd == "test-network" && args.isEmpty() && client.savedPcs().contains(ep) &&
               due(networkTime, 10000)) {
      question = tr("Run the network test using Moonlight’s public connectivity service? "
                    "This checks your network, not the PC’s firewall.");
    } else if (cmd == "probe" && args.isEmpty() && client.savedPcs().contains(ep) && due(probeTime, 5000)) {
      question = tr("Ask %1 for its unverified game and pairing status?").arg(ep);
    } else if (cmd == "refresh-library" && current && args.isEmpty()) {
      // The previously confirmed library remains bound to its identity.
    } else if (cmd == "pair" && args.isEmpty()) {
      question = tr("Pair Tsuki with %1? Only enter the PIN on the intended PC.").arg(ep);
    } else if (cmd == "sleep" && current && args.isEmpty()) {
      question = tr("Put %1 to sleep?").arg(ep);
    } else if (cmd == "ui-quit-session-v1" && current && args.size() == 1 && args.first() != "0" &&
               args.first() == client.librarySnapshot().info.value("game").toString()) {
      question = tr("Quit game %1 on %2? Unsaved progress may be lost.").arg(args.first(), ep);
    } else if (cmd == "ui-quit-session-v1" && current && args.size() == 3 &&
               !seatAlias.isEmpty() && args[2] == seatAlias) {
      args[2] = client.launchOptions().value("generation").toString();
      if (!client.librarySnapshot().launch.acceptsQuit(client.launchContext(), args)) return denied();
      question = tr("Quit isolated game %1 on %2? Unsaved progress may be lost.").arg(args.first(), ep);
    } else if (cmd == "stream" && current) {
      QString seat;
      if (!launchArguments(args, &seat)) return denied();
      const auto &games = client.librarySnapshot().games;
      const auto game = std::find_if(games.cbegin(), games.cend(), [&](const QVariant &value) {
        return value.toMap().value("appid") == args.first();
      });
      if (game == games.cend()) return denied();
      auto title = game->toMap().value("name").toString().left(60);
      title.remove(QRegularExpression(R"([\p{Cc}\p{Cf}\p{Zl}\p{Zp}])"));
      question = tr("Stream game %1 from %2 and send input to this PC?\n%3").arg(args.first(), ep, title);
      question += seat;
      if (!parameters.isEmpty()) question += tr("\nSend protocol values: %1").arg(parameters.join(", "));
      approvedArgs = args;
      if (!client.prepareStream(ep, approvedArgs) || !launchArguments(approvedArgs)) return denied();
      for (const auto &arg : std::as_const(approvedArgs))
        if (arg.startsWith("--pad=") && arg.section(',', 2, 2) == "1")
          question += tr("\nGamepad input will also be sent in the background.");
    } else {
      return denied();
    }
    auto start = [this, ep, cmd, args, current, identity, approvedArgs, invocation](bool yes) {
      if (!yes || disabled || (current && identity != client.libraryIdentity()) ||
          ((cmd == "test-network" || cmd == "probe") && !client.savedPcs().contains(ep))) return denied();
      if (cmd == "stream") {
        auto actual = args;
        if (!client.prepareStream(ep, actual) || actual != approvedArgs || !launchArguments(actual)) return denied();
      }
      // Even when the UI asks to reopen the same host, verify that the
      // response is for the previously confirmed identity.
      task = cmd == "ui-library-v3" && current ? "refresh-library" : cmd;
      if (task == "ui-library-v3" || task == "restore-library") {
        libraryEp = ep;
        artwork.reset({}, {});
      }
      if (cmd == "pair") pairingEp = ep;
      if (!client.runWithFields(task, ep, args, invocation.toVariantMap())) {
        if (cmd == "ui-library-v3" || cmd == "restore-library") libraryEp.clear();
        task.clear();
        denied();
      }
    };
    if (question.isEmpty())
      start(due(refreshTime, 1000));
    else
      prompt.ask(question, start);
  }

public:
  // Navigation only. The compiled launcher owns all review and install actions.
  std::function<void(bool plugins)> openBuiltIn;
  HostBridge(Client &c, StreamingQt::Discovery &d, QWindow *window, std::function<void(QJsonObject)> reply,
             bool smoke, QString artworkBackend = launcherBackendPath())
      : client(c), discovery(d), prompt(window), artwork(std::move(artworkBackend)), send(std::move(reply)),
        disabled(smoke || c.launchContext().hosted),
        broker(c, prompt, [this](const QJsonObject &msg) { launcherReply(msg); },
               [this] { return !disabled && !writing && task.isEmpty(); },
               [this](const QString &ep) { return !ep.isEmpty() && ep == libraryEp; }),
        calibration(c, prompt, [this](const QJsonObject &msg) { send(msg); },
                    [this] { return !disabled && !writing && task.isEmpty() && !broker.busy(); }) {
    if (disabled) return;
    peerDeadline.setSingleShot(true);
    connect(&peerDeadline, &QTimer::timeout, this, &HostBridge::cancelPeerOperation);
    connect(&c, &Client::operationReply, this, [this](const QVariantMap &payload) {
      if (disabled || task != "peerOperation" || !client.currentLibrary(libraryEp)) return;
      const auto data = StreamingQt::SceneProtocol::publicReply(payload);
      if (data.isEmpty()) return;
      peerAnswered = true;
      send({{"op", "operationReply"}, {"reply", data}});
    });
    connect(&c, &Client::startFields, this, [this](const QVariantMap &values) {
      if (disabled || task != "stream" || !client.currentLibrary(libraryEp)) return;
      send({{"op", "startFields"}, {"fields", QJsonObject::fromVariantMap(values)}});
    });
    auto hosts = c.savedPcs().keys();
    hosts << c.savedHost() << c.rememberedLibrary();
    for (const auto &ep : hosts)
      if (known.size() < 128 && c.validEndpoint(ep) && StreamingQt::providerAddress(ep)) known.insert(ep);
    connect(&d, &StreamingQt::Discovery::candidate, this, [this](QString ep, QString name) {
      if (known.size() < 256 && client.validEndpoint(ep) && StreamingQt::providerAddress(ep)) {
        known.insert(ep);
        send({{"op", "candidate"}, {"ep", ep}, {"name", name}});
      }
    });
    connect(&d, &StreamingQt::Discovery::finished, this, [this] {
      scanning = false;
      send({{"op", "finished"}});
    });
    connect(&c, &Client::availability, this, [this](QString ep, QString state, QString id) {
      if (!disabled && known.contains(ep)) {
        calibration.availability(ep, state, id);
        send({{"op", "availability"}, {"ep", ep}, {"state", state}, {"identity", id}});
      }
    });
    connect(&c, &Client::snapshot, this, &HostBridge::snapshot);
    connect(&artwork, &StreamingQt::Artwork::ready, this, &HostBridge::cover);
    connect(&c, &Client::pairingPin, this, [this](QString pin) {
      if (task == "pair")
        prompt.ask(
            tr("Enter PIN %1 on %2.").arg(pin, pairingEp), [this](bool) { client.cancelPair(); }, true);
    });
    connect(&c, &Client::pairingQr, this, [this](const QString &modules, int side) {
      if (task == "pair") prompt.showCode(modules, side);
    });
    connect(&c, &Client::connectivityResult, this, [this](const QString &text) {
      if (task != "test-network") return;
      const auto result = StreamingQt::SceneProtocol::publicConnectivity(text);
      if (!result.isEmpty()) {
        send({{"op", "connectivityResult/1"}, {"result", result}});
        send({{"op", "message"}, {"text", StreamingQt::SceneProtocol::connectivitySummary(result)}});
      } else {
        send({{"op", "message"}, {"text", tr("The connectivity test returned no recognized result.")}});
      }
    });
    connect(&c, &Client::streamConnected, this, [this] { send({{"op", "streamConnected"}}); });
    connect(&c, &Client::stageChanged, this,
            [this](QString stage) { send({{"op", "stageChanged"}, {"stage", stage}}); });
    connect(&c, &Client::launchWarning, this,
            [this](QString code) { send({{"op", "launchWarning"}, {"code", code}}); });
    connect(&c, &Client::done, this, [this](bool ok) {
      if (task.isEmpty()) return;
      if (task == "pair") prompt.dismiss();
      if (task == "peerOperation") {
        peerDeadline.stop();
        ok = ok && peerAnswered;
      }
      if (task == "ui-library-v3" || task == "restore-library" || task == "refresh-library") {
        if (libraryEp.isEmpty()) ok = false;
        if (!ok) libraryEp.clear();
      }
      if (!ok && task == "test-network")
        send({{"op", "message"}, {"text", tr("The network test could not complete.")}});
      if (task == "probe") {
        bool playing = false, paired = false;
        ok = ok && client.probeStatus(playing, paired);
        const auto text = ok ? tr("Unverified PC response. %1 %2")
                                  .arg(playing ? tr("Game running.") : tr("No game running."),
                                       paired ? tr("Reports paired.") : tr("Reports unpaired."))
                             : tr("The PC status check did not return a recognized result.");
        send({{"op", "message"}, {"text", text}});
      }
      const bool exit = task == "stream" && client.exitingViewer();
      task.clear();
      send({{"op", "done"}, {"ok", ok}, {"exitingViewer", exit}});
    });
    connect(c.plugins(), &StreamingQt::LauncherPlugins::changed, this, &HostBridge::plugins);
    QTimer::singleShot(0, this, [this] { if (!disabled) client.plugins()->run("state"); });
  }
  ~HostBridge() override { revoke(); }
  // Called once from the trusted package selection before starting the
  // scene event loop. The built-in and recovery scenes have no edit grant.
  void bindSceneSettings(const QString &verifiedId) {
    if (!disabled && sceneOwner.isEmpty() && verifiedId.startsWith("core.launcher-ui.") &&
        StreamingQt::PluginWire::id(verifiedId)) sceneOwner = verifiedId;
  }
  QJsonObject initial() const {
    QJsonObject hosts, profiles, info;
    if (!disabled) {
      profiles[""] = client.streamProfile({});
      const auto names = client.savedPcs();
      for (const auto &ep : known) {
        hosts[ep] = names.value(ep, ep).toString().left(128);
        profiles[ep] = client.streamProfile(ep);
        info[ep] = QJsonObject{{"canWake", client.canWake(ep)}};
      }
    }
    return {{"op", "init"},
            {"savedPcs", hosts},
            {"profiles", profiles},
            {"providerEndpoints", !disabled && client.providerEndpoints()},
            {"info", info},
            {"savedHost", disabled || !known.contains(client.savedHost()) ? QString{} : client.savedHost()},
            {"rememberedLibrary", disabled || !known.contains(client.rememberedLibrary())
                                      ? QString{}
                                      : client.rememberedLibrary()},
            {"autoDiscovery", !disabled && client.autoDiscovery()},
            {"reducedMotion", !disabled && client.reducedMotion()}};
  }
  void revoke() {
    if (disabled) return;
    disabled = true;
    QObject::disconnect(&client, nullptr, this, nullptr);
    QObject::disconnect(&discovery, nullptr, this, nullptr);
    QObject::disconnect(client.plugins(), nullptr, this, nullptr);
    if (scanning) discovery.stop();
    prompt.dismiss();
    cancelPeerOperation();
    broker.revoke();
    calibration.revoke();
    artwork.reset({}, {});
    if (task == "pair") client.cancelPair();
    libraryEp.clear();
    ++coverGeneration;
  }
  void handle(const QJsonObject &request) {
    const auto op = request.value("op").toString();
    if (op == "launcher.action/1") {
      broker.handle(request);
    } else if (op == "sceneSettings/1") {
      editScene(request);
    } else if (op == "builtInSettings/1" && request.size() == 2 && request["plugins"].isBool()) {
      if (!openBuiltIn || !canOpenSettings({}) || !due(settingsTime, 2000)) return;
      const bool plugins = request["plugins"].toBool();
      prompt.ask(plugins ? tr("Switch to Tsuki’s built-in launcher to manage plugins?")
                         : tr("Switch to Tsuki’s built-in launcher to manage updates?"),
                 [this, plugins](bool yes) {
                   if (yes && openBuiltIn && canOpenSettings({})) openBuiltIn(plugins);
                 });
    } else if (op == "showSettings/1" && request.size() == 2 && request["page"].isString()) {
      const auto page = request["page"].toString();
      if (!canOpenSettings(page) || !due(settingsTime, 2000)) return;
      const auto text = page.isEmpty() ? tr("Open Tsuki’s plugin settings editor?")
                                       : tr("Open Tsuki’s settings editor for %1?").arg(page);
      prompt.ask(text, [this, page](bool yes) {
        if (yes && canOpenSettings(page)) client.plugins()->showSettings(page);
      });
    } else if (op == "calibration/1" && !disabled) {
      calibration.handle(request);
    } else if (op == "peerOperation/1") {
      peerOperation(request);
    } else if (op == "cancelPeerOperation") {
      cancelPeerOperation();
    } else if (op == "selection/1" && !disabled && task.isEmpty() && request.size() == 3 &&
               request["generation"].toInt() == coverGeneration && due(selectionTime, 150)) {
      const auto app = request["app"].toString();
      if (client.currentGame(libraryEp, app)) client.selectApp(app);
    } else if (op == "artwork/1" && !disabled && request.size() == 3 &&
               request["generation"].toInt() == coverGeneration && coverRequests < 256) {
      const auto id = request["id"].toString();
      if (!client.currentGame(libraryEp, id)) return;
      ++coverRequests;
      const auto url = artwork.cached(id);
      if (url.isEmpty()) artwork.queue(id);
      else cover(id, url);
    } else if (op == "scan") {
      if (disabled || !task.isEmpty() || prompt.busy() || broker.busy() || !due(scanTime, 10000)) {
        send({{"op", "finished"}});
      } else if (client.autoDiscovery()) {
        scanning = true;
        discovery.scan();
      } else {
        prompt.ask(tr("Look for streaming PCs on this network?"), [this](bool yes) {
          if (yes && !disabled) {
            scanning = true;
            discovery.scan();
          } else
            send({{"op", "finished"}});
        });
      }
    } else if (op == "stopScan" && !disabled && scanning) {
      discovery.stop();
    } else if (op == "check") {
      const auto ep = request.value("ep").toString();
      auto check = [this, ep](bool approved) {
        if (approved) {
          known.insert(ep);
          if (client.checkAddress(ep)) return;
        }
        send({{"op", "availability"}, {"ep", ep.left(512)}, {"state", "unavailable"}, {"identity", ""}});
      };
      if (disabled || !task.isEmpty() || !StreamingQt::providerAddress(ep) || !client.validEndpoint(ep))
        return check(false);
      if (!due(checkTime, 250)) {
        // Re-activating after a modal prompt restarts some scenes' polling
        // timers. Coalesce a single known-PC check instead of reporting a
        // paired device as offline merely because the interval is short.
        if (ep == delayedCheck) return;
        if (!known.contains(ep) || !delayedCheck.isEmpty()) return check(false);
        delayedCheck = ep;
        QTimer::singleShot(260, Qt::PreciseTimer, this, [this, ep, check] {
          delayedCheck.clear();
          if (!disabled)
            check(known.contains(ep) && task.isEmpty() && due(checkTime, 250));
        });
        return;
      }
      if (known.contains(ep))
        check(true);
      else if (known.size() < 256 && declined.size() < 64 && !declined.contains(ep) &&
               !prompt.busy()) {
        // A scene may poll offline PCs repeatedly. Ask only once per
        // manually entered address for the lifetime of the scene.
        prompt.ask(tr("Check %1 for a streaming host?").arg(ep), [this, check, ep](bool yes) {
          if (!yes) declined.insert(ep);
          check(yes);
        });
      } else
        check(false);
    } else if (op == "run")
      run(request);
    else if (op == "cancelPair" && task == "pair")
      client.cancelPair();
    else if (op == "disconnectLocal" && task == "stream")
      client.disconnectLocal();
  }
};

} // namespace Isolated
