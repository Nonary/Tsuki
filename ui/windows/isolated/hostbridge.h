#pragma once

#include "../clientbridge.h"
#include <qt/artwork.h>
#include <qt/discovery.h>
#include <QElapsedTimer>
#include <QKeyEvent>
#include <QMouseEvent>
#include <QPainter>
#include <QRasterWindow>
#include <functional>
#include <utility>

namespace Isolated {

// A host-drawn prompt. Nothing in this window, including pairing PINs, is
// captured by the scene, and the scene cannot post key events to it.
class Confirmation final : public QRasterWindow {
  Q_OBJECT
  QString question;
  QImage code;
  QTimer expiry;
  bool allow = false, pin = false;
  std::function<void(bool)> answer;
  QRect button(bool affirmative) const {
    return {width() / 2 + (affirmative ? 12 : -168), height() - 68, 156, 44};
  }
  void finish(bool accepted) {
    auto done = std::exchange(answer, {});
    hide();
    if (done) done(accepted);
  }
  void paintEvent(QPaintEvent *) override {
    QPainter p(this);
    p.fillRect(QRect(QPoint(), size()), QColor("#192331"));
    p.setPen(Qt::white);
    auto f = p.font();
    f.setPixelSize(18);
    p.setFont(f);
    const int offset = code.isNull() ? 0 : code.height() + 12;
    if (offset) p.drawImage((width() - code.width()) / 2, 24, code);
    p.drawText(QRect(28, 24 + offset, width() - 56, height() - 110 - offset),
               Qt::AlignCenter | Qt::TextWordWrap, question);
    for (bool yes : {false, true}) {
      if (yes && pin) continue;
      p.fillRect(button(yes), QColor(yes == allow ? "#236fb6" : "#323e50"));
      p.drawText(button(yes), Qt::AlignCenter, yes ? tr("Allow") : tr("Cancel"));
    }
  }
  void keyPressEvent(QKeyEvent *e) override {
    if (e->isAutoRepeat()) return;
    switch (e->key()) {
    case Qt::Key_Escape:
      finish(false);
      break;
    case Qt::Key_Tab:
    case Qt::Key_Left:
    case Qt::Key_Right:
      allow = !pin && !allow;
      update();
      break;
    case Qt::Key_Return:
    case Qt::Key_Enter:
      finish(allow);
      break;
    }
  }
  void mousePressEvent(QMouseEvent *e) override {
    if (e->button() != Qt::LeftButton) return;
    if (button(false).contains(e->position().toPoint()))
      finish(false);
    else if (!pin && button(true).contains(e->position().toPoint()))
      finish(true);
  }
  void closeEvent(QCloseEvent *) override { finish(false); }

public:
  explicit Confirmation(QWindow *parent) {
    setObjectName("isolatedLauncherConfirmation");
    setTransientParent(parent);
    setModality(Qt::ApplicationModal);
    setFlags(Qt::Dialog | Qt::WindowTitleHint | Qt::WindowCloseButtonHint);
    setTitle(tr("Tsuki — Launcher request"));
    setMinimumSize({530, 248});
    resize(580, 260);
    expiry.setSingleShot(true);
    connect(&expiry, &QTimer::timeout, this, [this] {
      code = {};
      update();
    });
  }
  // Both pairing methods stay in the host prompt, outside the scene's pixels.
  void showCode(const QString &modules, int side) {
    if (!busy() || !pin || side < 21 || side > 65 || modules.size() != side * side) return;
    const int cell = 280 / (side + 8);
    code = QImage((side + 8) * cell, (side + 8) * cell, QImage::Format_RGB32);
    code.fill(Qt::white);
    QPainter p(&code);
    for (int i = 0; i < modules.size(); ++i)
      if (modules[i] == '1')
        p.fillRect((4 + i % side) * cell, (4 + i / side) * cell, cell, cell, Qt::black);
    resize(580, 520);
    expiry.start(120000);
    update();
  }
  Q_INVOKABLE QVariant routePadButton(QVariant, QVariant button) {
    const auto key = button.toString();
    if (key == "south") return int(Qt::Key_Return);
    if (key == "east") return int(Qt::Key_Escape);
    if (key == "left" || key == "right") return int(Qt::Key_Tab);
    return 0;
  }
  bool busy() const { return bool(answer); }
  void dismiss() {
    answer = {};
    hide();
  }
  void ask(QString text, std::function<void(bool)> reply, bool showPin = false) {
    if (busy() || !transientParent() || (!showPin && !transientParent()->isActive())) {
      reply(false);
      return;
    }
    answer = std::move(reply);
    question = std::move(text);
    code = {};
    expiry.stop();
    resize(580, 260);
    pin = showPin;
    allow = false;
    show();
    update();
    requestActivate();
  }
};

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
  const bool disabled;
  QSet<QString> known, declined;
  QString task, libraryEp, pairingEp;
  quint64 coverGeneration = 0;
  QElapsedTimer scanTime, checkTime, refreshTime;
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
  QJsonObject profile(const QString &ep) const {
    const auto video = client.videoProfile(ep);
    auto settings = fields(video, {"width", "height", "fps", "fpsPreset", "codec", "hdr", "kbps",
                                   "unlocked", "pace", "decoder", "channels", "muteHost", "muteInactive",
                                   "optimize", "stats", "display", "vsync", "ultraLowLatency", "pacing"});
    settings["input"] =
        fields(video.value("input").toMap(), {"absolute", "grab", "trackpad", "swapMouse", "reverse",
                                              "swapPad", "forcePad", "background", "padMouse"});
    return {{"video", settings},
            {"vrr", client.vrr(ep)},
            {"grayscale", client.preference(ep, "grayscale")},
            {"overlay", client.preference(ep, "overlay")}};
  }
  void plugins() {
    auto *p = client.plugins();
    if (!p->ok() || p->busy()) return;
    QJsonArray providers, pages;
    for (const auto &entry : p->providers())
      providers.append(fields(entry.toMap(), {"id", "name", "version", "contract", "packaged"}));
    for (const auto &entry : p->settingsPages()) {
      auto page = entry.toMap();
      if (page.value("id").toString().startsWith("core."))
        pages.append(
            fields(page, {"id", "name", "contract", "settings", "config", "overridden", "invalid"}));
    }
    QJsonObject out{{"op", "plugins"}, {"providers", providers}, {"settingsPages", pages}};
    if (QJsonDocument(out).toJson(QJsonDocument::Compact).size() <= 512 * 1024) send(out);
  }
  void cover(const QString &id, const QString &url) {
    if (url.isEmpty() || artwork.cached(id) != url) return;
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
    send({{"op", "artwork"},
          {"identity", client.libraryIdentity()},
          {"id", id},
          {"url", "data:image/png;base64," + QString::fromLatin1(bytes.toBase64())}});
  }
  void snapshot(const QString &name, const QVariantList &list, const QString &selected) {
    if (task != "ui-library-v3" && task != "refresh-library") return;
    QJsonArray games;
    for (const auto &game : list)
      games.append(fields(game.toMap(), {"appid", "name", "running", "hidden", "artworkRevision"}));
    QJsonObject out{{"op", "snapshot"},
                    {"ep", libraryEp},
                    {"name", name},
                    {"games", games},
                    {"selected", selected},
                    {"identity", client.libraryIdentity()},
                    {"idle", client.idleLibrary()},
                    {"info", fields(client.librarySnapshot().info, {"game", "sleep"})},
                    {"directApp", client.directApp()},
                    {"hiddenApps", QJsonArray::fromStringList(client.hiddenApps())}};
    if (QJsonDocument(out).toJson(QJsonDocument::Compact).size() > 1500 * 1024) {
      libraryEp.clear();
      return;
    }
    send(out);
    if (task != "refresh-library") artwork.reset(libraryEp, client.libraryIdentity());
    artwork.setRevisions(list);
    // Stagger cached covers so one large library cannot fill the pipe
    // before the UI has returned from its snapshot handler.
    const auto generation = ++coverGeneration;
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
  void run(const QJsonObject &request) {
    const auto cmd = request.value("cmd").toString(), ep = request.value("ep").toString();
    if (disabled || !task.isEmpty() || prompt.busy() || !request.value("args").isArray()) return denied();
    const auto array = request.value("args").toArray();
    if (array.size() > 32) return denied();
    QStringList args;
    for (const auto &arg : array) {
      if (!arg.isString() || arg.toString().size() > 128) return denied();
      args.append(arg.toString());
    }
    const bool current = !libraryEp.isEmpty() && ep == libraryEp && !client.libraryIdentity().isEmpty();
    QString question;
    if (cmd == "demo-video") {
      if (!ep.isEmpty() || !playbackOptions(args, true)) return denied();
      question = tr("Play the local Tsuki demo?");
    } else if (!known.contains(ep) || ep.size() > 64) {
      return denied();
    } else if (cmd == "ui-library-v3" && args.isEmpty()) {
      if (!current) question = tr("Share the game list and artwork from %1 with this launcher?").arg(ep);
    } else if (cmd == "refresh-library" && current && args.isEmpty()) {
      // The previously confirmed library remains bound to its identity.
    } else if (cmd == "pair" && args.isEmpty()) {
      question = tr("Pair Tsuki with %1? Only enter the PIN on the intended PC.").arg(ep);
    } else if (cmd == "sleep" && current && args.isEmpty()) {
      question = tr("Put %1 to sleep?").arg(ep);
    } else if (cmd == "ui-quit-session-v1" && current && args.size() == 1 && args.first() != "0" &&
               args.first() == client.librarySnapshot().info.value("game").toString()) {
      question = tr("Quit game %1 on %2? Unsaved progress may be lost.").arg(args.first(), ep);
    } else if (cmd == "stream" && current && args.size() >= 2 &&
               (args[1] == "--launch" || args[1] == "--resume") && playbackOptions(args.mid(2), false)) {
      const auto &games = client.librarySnapshot().games;
      const auto game = std::find_if(games.cbegin(), games.cend(), [&](const QVariant &value) {
        const auto item = value.toMap();
        return item.value("appid") == args.first() &&
               item.value("running").toBool() == (args[1] == "--resume");
      });
      if (game == games.cend() || !args.first().toUInt() ||
          QString::number(args.first().toUInt()) != args.first())
        return denied();
      auto title = game->toMap().value("name").toString().left(60);
      title.remove(QRegularExpression(R"([\p{Cc}\p{Cf}\p{Zl}\p{Zp}])"));
      question = tr("Stream game %1 from %2 and send input to this PC?\n%3").arg(args.first(), ep, title);
      for (const auto &arg : args)
        if (arg.startsWith("--pad=") && arg.section(',', 2, 2) == "1")
          question += tr("\nGamepad input will also be sent in the background.");
    } else {
      return denied();
    }
    auto start = [this, ep, cmd, args, current](bool yes) {
      if (!yes) return denied();
      // Even when the UI asks to reopen the same host, verify that the
      // response is for the previously confirmed identity.
      task = cmd == "ui-library-v3" && current ? "refresh-library" : cmd;
      if (task == "ui-library-v3") {
        libraryEp = ep;
        artwork.reset({}, {});
      }
      if (cmd == "pair") pairingEp = ep;
      if (!client.run(task, ep, args)) {
        if (cmd == "ui-library-v3") libraryEp.clear();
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
  HostBridge(Client &c, StreamingQt::Discovery &d, QWindow *window, std::function<void(QJsonObject)> reply,
             bool smoke, QString artworkBackend = launcherBackendPath())
      : client(c), discovery(d), prompt(window), artwork(std::move(artworkBackend)), send(std::move(reply)),
        disabled(smoke || c.launchContext().hosted) {
    if (disabled) return;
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
    connect(&d, &StreamingQt::Discovery::finished, this, [this] { send({{"op", "finished"}}); });
    connect(&c, &Client::availability, this, [this](QString ep, QString state, QString id) {
      if (known.contains(ep))
        send({{"op", "availability"}, {"ep", ep}, {"state", state}, {"identity", id}});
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
    connect(&c, &Client::streamConnected, this, [this] { send({{"op", "streamConnected"}}); });
    connect(&c, &Client::stageChanged, this,
            [this](QString stage) { send({{"op", "stageChanged"}, {"stage", stage}}); });
    connect(&c, &Client::launchWarning, this,
            [this](QString code) { send({{"op", "launchWarning"}, {"code", code}}); });
    connect(&c, &Client::done, this, [this](bool ok) {
      if (task.isEmpty()) return;
      if (task == "pair") prompt.dismiss();
      if ((task == "ui-library-v3" || task == "refresh-library") && libraryEp.isEmpty()) ok = false;
      if (task == "ui-library-v3" && !ok) libraryEp.clear();
      const bool exit = task == "stream" && client.exitingViewer();
      task.clear();
      send({{"op", "done"}, {"ok", ok}, {"exitingViewer", exit}});
    });
    connect(c.plugins(), &StreamingQt::LauncherPlugins::changed, this, &HostBridge::plugins);
    QTimer::singleShot(0, this, [this] { client.plugins()->run("state"); });
  }
  QJsonObject initial() const {
    QJsonObject hosts, profiles;
    if (!disabled) {
      profiles[""] = profile({});
      const auto names = client.savedPcs();
      for (const auto &ep : known) {
        hosts[ep] = names.value(ep, ep).toString().left(128);
        profiles[ep] = profile(ep);
      }
    }
    return {{"op", "init"},
            {"savedPcs", hosts},
            {"profiles", profiles},
            {"savedHost", disabled || !known.contains(client.savedHost()) ? QString{} : client.savedHost()},
            {"rememberedLibrary", disabled || !known.contains(client.rememberedLibrary())
                                      ? QString{}
                                      : client.rememberedLibrary()},
            {"autoDiscovery", !disabled && client.autoDiscovery()},
            {"reducedMotion", !disabled && client.reducedMotion()}};
  }
  void handle(const QJsonObject &request) {
    const auto op = request.value("op").toString();
    if (op == "scan") {
      if (disabled || !task.isEmpty() || !due(scanTime, 10000)) {
        send({{"op", "finished"}});
      } else if (client.autoDiscovery()) {
        discovery.scan();
      } else {
        prompt.ask(tr("Look for streaming PCs on this network?"), [this](bool yes) {
          if (yes)
            discovery.scan();
          else
            send({{"op", "finished"}});
        });
      }
    } else if (op == "check") {
      const auto ep = request.value("ep").toString();
      auto check = [this, ep](bool approved) {
        if (approved) {
          known.insert(ep);
          if (client.checkAddress(ep)) return;
        }
        send({{"op", "availability"}, {"ep", ep.left(512)}, {"state", "unavailable"}, {"identity", ""}});
      };
      if (disabled || !task.isEmpty() || !due(checkTime, 250) || !StreamingQt::providerAddress(ep) ||
          !client.validEndpoint(ep))
        return check(false);
      if (known.contains(ep))
        check(true);
      else if (known.size() < 256 && declined.size() < 64 && ep.size() <= 64 && !declined.contains(ep) &&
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
