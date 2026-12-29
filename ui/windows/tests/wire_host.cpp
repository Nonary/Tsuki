// Hardware-free host authorization fixture. The only external input is the
// separate synthetic wire peer. All PC state lives in this test's private INI.
#include "../clientbridge.h"
#include "../confirmation.h"
#include "../isolated/scene.h"
#include "bridge_companion.h"
#include <qt/discovery.h>
#include <QElapsedTimer>
#include <QGuiApplication>
#include <QKeyEvent>
#include <QSettings>
#include <QFileInfo>
#include <QThread>
#ifdef Q_OS_LINUX
#include "../isolated/process.h"
extern "C" int wire_peer(void);
#endif

namespace {
#define CHECK(condition) do { if (!(condition)) { \
  qCritical("Synthetic wire test failed at line %d: %s", __LINE__, #condition); return 1; \
} } while (false)

QWindow *confirmation() {
  auto *focus = QGuiApplication::focusWindow();
  return focus && focus->isVisible() && focus->objectName() == "isolatedLauncherConfirmation"
           ? focus : nullptr;
}
void press(QWindow *window, int key) {
  QKeyEvent down(QEvent::KeyPress, key, Qt::NoModifier);
  QCoreApplication::sendEvent(window, &down);
  QKeyEvent up(QEvent::KeyRelease, key, Qt::NoModifier);
  QCoreApplication::sendEvent(window, &up);
}
template<class Predicate> bool waitFor(Isolated::SceneWindow &window, Predicate test) {
  QElapsedTimer deadline;
  deadline.start();
  while (!test() && !window.failed() && deadline.elapsed() < 10000) {
    QCoreApplication::processEvents(QEventLoop::AllEvents, 10);
    QThread::msleep(5);
  }
  return !window.failed() && test();
}

bool review(Isolated::SceneWindow &window, const QString &button = "right") {
  window.requestActivate();
  if (!waitFor(window, [&] { return window.isActive() && !confirmation(); })) return false;
  window.routePadButton("standard", button);
  return waitFor(window, [] { return confirmation() != nullptr; });
}

bool respond(bool allow) {
  if (!confirmation()) return false;
  if (allow) press(confirmation(), Qt::Key_Right);
  if (!confirmation()) return false;
  press(confirmation(), Qt::Key_Return);
  return !confirmation();
}

QByteArray receipt(const QString &path) {
  QFile file(path);
  return file.open(QIODevice::ReadOnly) ? file.read(8193) : QByteArray{};
}

const QString sceneId = QStringLiteral("core.launcher-ui.wire");
const QString secondId = QStringLiteral("core.video-filter.other");

bool stageRevision(const QString &program, char digit) {
  QFile file(program + ".revision");
  return file.open(QFile::WriteOnly | QFile::Truncate) &&
         file.write(&digit, 1) == 1 && file.flush();
}

// The synthetic companion only understands this fixture's two pages and
// one edit. Its one-byte revision file is inside the disposable package.
int wireManager(const QString &program, const QStringList &args) {
  if (args.mid(0, 2) != QStringList{"plugins", "manage"}) return 1;
  const auto command = args.mid(2);
  QFile audit(program + ".operations");
  const auto line = command.join(' ').toUtf8() + '\n';
  if (!audit.open(QFile::WriteOnly | QFile::Append) ||
      audit.write(line) != line.size() || !audit.flush()) return 1;
  audit.close();
#ifdef Q_OS_WIN
  _setmode(_fileno(stdout), _O_BINARY);
#endif
  auto reply = [](const QJsonObject &payload) {
    const auto bytes = QJsonDocument(payload).toJson(QJsonDocument::Compact) + '\n';
    return std::fwrite(bytes.constData(), 1, size_t(bytes.size()), stdout) == size_t(bytes.size()) &&
           !std::fflush(stdout) ? 0 : 1;
  };
  auto revision = receipt(program + ".revision");
  if (revision.size() != 1) return 1;
  if (command == QStringList{"state"}) {
    if (revision == "0")
      return reply({{"ok", false}, {"code", "fixture_unavailable"},
                    {"message", "manager-only unavailable"}});
  } else {
    if (command.size() != 4 || command[0] != "save-settings" || command[1] != sceneId ||
        command[3] != R"({"compact":true})") return 1;
    if (command[2] != QString::fromLatin1(revision.repeated(64)))
      return reply({{"ok", false}, {"code", "fixture_stale"}, {"message", "manager-only stale"}});
    if (revision != "3" || !stageRevision(program, '4')) return 1;
    revision = "4";
  }
  QJsonArray providers, pages;
  for (const auto &id : {sceneId, secondId}) {
    const bool own = id == sceneId, compact = own && revision == "4";
    QJsonObject row{{"id", id}, {"name", own ? "Wire panel" : "Other panel"},
                    {"version", "1.0.0"}, {"packaged", true}, {"privateNote", "manager-only"},
                    {"contract", own ? "launcher-ui/1" : "video-filter/1"}};
    providers.append(row);
    row["revision"] = own ? QString::fromLatin1(revision.repeated(64)) : QString(64, 'e');
    row["settings"] = QJsonArray{QJsonObject{{"key", "compact"}, {"kind", "boolean"},
        {"label", "Compact"}, {"help", ""}, {"choices", QJsonArray{}}, {"default", false}}};
    row["config"] = QJsonObject{{"compact", compact}};
    row["overridden"] = compact ? QJsonArray{"compact"} : QJsonArray{};
    row["invalid"] = false;
    pages.append(row);
  }
  const QJsonObject catalog{{"contract", "plugin-settings/1"}, {"pages", pages}};
  const QJsonObject state{{"settings", catalog}, {"providers", providers}, {"installed", QJsonArray{}},
                          {"repositories", QJsonArray{}}, {"available", QJsonArray{}}};
  if (!StreamingQt::PluginWire::state(state)) return 1;
  return reply({{"ok", true}, {"state", state}, {"code", "ok"}, {"message", "manager-only complete"}});
}

// All discovery results come from this in-process list. Never advertise a
// service, which would ask the real discovery class to start mDNS.
int wireLocal(const QString &program, const QStringList &args) {
  const QString ep = "192.0.2.4";
#ifdef Q_OS_WIN
  _setmode(_fileno(stdin), _O_BINARY);
  _setmode(_fileno(stdout), _O_BINARY);
#endif
  auto record = [&](const char *suffix, const QByteArray &data) {
    QFile file(program + suffix);
    return file.open(QFile::WriteOnly | QFile::Append) &&
           file.write(data) == data.size() && file.flush();
  };
  auto reply = [](const QByteArray &data) {
    return std::fwrite(data.constData(), 1, size_t(data.size()), stdout) == size_t(data.size()) &&
           !std::fflush(stdout);
  };
  if (args == QStringList{"discover"}) {
    if (QFileInfo::exists(program + ".hold")) {
      if (!record(".discover", "waiting\n")) return 1;
      QThread::msleep(8000); // should be killed by stopScan before the 5 s browse timeout
      return 1;
    }
    return record(".discover", "list\n") &&
           reply(R"({"hosts":[{"address":"192.0.2.8","name":"Synthetic PC 8"},)"
                 R"({"address":"192.0.2.8","name":"Duplicate"},{"address":"","name":"Invalid"}]})")
               ? 0 : 1;
  }
  if (args == QStringList{"ui-status-v1", ep}) return reply("paired 61\n") ? 0 : 1;
  // Give playback its own library identity. Later scenarios reuse game 42
  // on another synthetic PC and must not see this one's cached cover.
  if (args == QStringList{"ui-library-v3", ep})
    return reply("host 63 5043 0\nmeta 42 48084 1 1     1\n42 1 41\n") ? 0 : 1;
  if (args.value(0) == "ui-cover-v2") {
    if (!record(".covers", args.join(' ').toUtf8() + '\n') ||
        args != QStringList{"ui-cover-v2", ep, "42", "63"}) return 1;
    QImage image(8, 8, QImage::Format_RGB32);
    image.fill(Qt::red);
    QByteArray bytes;
    QBuffer buffer(&bytes);
    return buffer.open(QIODevice::WriteOnly) && image.save(&buffer, "PNG") && reply(bytes) ? 0 : 1;
  }
  QFile input;
  if (args == QStringList{"ui-calibration-v1", "bandwidth", ep, "61", "60", "1"}) {
    if (!input.open(stdin, QFile::ReadOnly) || !reply("probe 100000 125\n") ||
        !record(".bandwidth", "running\n")) return 1;
    return input.readLine(64).isEmpty() && record(".bandwidth", "stopped\n") ? 0 : 1;
  }
  if (args == QStringList{"ui-operation-v1", ep, "63"}) {
    if (!input.open(stdin, QFile::ReadOnly) || input.read(512) != R"({"operation":"sample"})" ||
        !record(".read", "reading\n")) return 1;
    QThread::msleep(8000); // the peer cancels this before a response is available
    return record(".read", "finished\n") && reply(R"({"status":200,"body":"ff"})") ? 0 : 1;
  }
  if (args.value(0) == "stream" && args.mid(1, 3) == QStringList{ep, "42", "--resume"} &&
      args.contains("--launcher-pipe") && args.contains("--library-host=63")) {
    if (!input.open(stdin, QFile::ReadOnly) || !record(".session", "resume\n") ||
        !reply("ui-stage Starting\nui-warning notice\nlive media connection started\n")) return 1;
    return input.readLine(64).isEmpty() && record(".session", "local EOF\n") ? 0 : 1;
  }
  if (args.value(0) == "ui-quit-session-v1") record(".session", "remote quit\n");
  return 1;
}

// Extend the existing mock only for this synthetic wire suite. Even the
// commands that resemble power/session changes are purely local receipts.
int wireCompanion() {
  const auto program = QCoreApplication::applicationFilePath();
  const auto root = QString::fromUtf8(qgetenv("TSUKI_BRIDGE_FIXTURE"));
  const auto file = QFileInfo(program);
  if (!QDir::isAbsolutePath(root) || file.absoluteDir() != QDir(root)) return 1;
  const auto args = QCoreApplication::arguments().mid(1);
  if (file.completeBaseName() == "mock-manager") return wireManager(program, args);
  if (file.completeBaseName() == "mock-local") return wireLocal(program, args);
  if (file.completeBaseName() != "mock-companion") return 1;
  if (!QFileInfo::exists(program + ".services")) return BridgeFixture::run();
  const auto cmd = args.value(0);
  const auto ep = QStringLiteral("192.0.2.4");
  if (cmd != "ui-library-v3" && cmd != "ui-pair-v1" && cmd != "probe" &&
      cmd != "sleep" && cmd != "ui-quit-session-v1" && cmd != "demo-video")
    return BridgeFixture::run();
  QFile audit(program + ".calls");
  const auto row = args.join(' ').toUtf8() + '\n';
  if (!audit.open(QFile::WriteOnly | QFile::Append) || audit.write(row) != row.size() ||
      !audit.flush()) return 1;
  audit.close();
#ifdef Q_OS_WIN
  _setmode(_fileno(stdin), _O_BINARY);
  _setmode(_fileno(stdout), _O_BINARY);
  _setmode(_fileno(stderr), _O_BINARY);
#endif
  auto emitBytes = [](FILE *stream, const QByteArray &bytes) {
    return std::fwrite(bytes.constData(), 1, size_t(bytes.size()), stream) == size_t(bytes.size()) &&
           !std::fflush(stream);
  };
  if (cmd == "ui-library-v3" && args.size() == 2 && args[1] == ep) {
    const auto data = QByteArray("host 61 5043 0\nmeta 42 48084 1 1    ") +
                      QByteArray("02:12:34:56:78:9a").toHex() + " 1\n" +
                      "multiseat local 0 43 0123456789abcdef0123456789abcdef\n"
                      "42 1 41\n43 0 42\n";
    return emitBytes(stdout, data) ? 0 : 1;
  }
  if (cmd == "ui-pair-v1" && args.size() == 2 && args[1] == ep) {
    QFile input;
    if (!input.open(stdin, QFile::ReadOnly) ||
        !emitBytes(stderr, "Enter PIN 8765 on the verified host now\nui-pair-qr " +
                           QByteArray("01").repeated(220) + "0\n")) return 1;
    input.readLine(64); // the only tested outcome is cancellation
    return 1;
  }
  if (cmd == "probe") return BridgeFixture::run();
  if (args == QStringList{"demo-video", "--stats"} ||
      args == QStringList{"sleep", ep, "61"} ||
      args == QStringList{"ui-quit-session-v1", ep, "42", "61"} ||
      args == QStringList{"ui-quit-session-v1", ep, "43", "core.multiseat",
                          "0123456789abcdef0123456789abcdef", "61"}) return 0;
  return 1;
}

int persistedPreferences(Client &client) {
  const QString endpoint = "192.0.2.4";
  CHECK(!client.autoDiscovery());
  CHECK(client.savedPcs().value(endpoint).toString() == "Fixture renamed");
  CHECK(client.preference(endpoint, "overlay"));
  CHECK(client.vrr(endpoint) == "1,8ms,9950,120,500,1");
  const auto video = client.videoProfile(endpoint);
  CHECK(video["kbps"].toInt() == 24000);
  CHECK(video["input"].toMap()["swapPad"].toBool());
  CHECK(video["tracing"].toBool());
  CHECK(!client.preference({}, "overlay"));
  return 0;
}

int restart(const QDir &core, const QString &mock) {
  CHECK(QFileInfo::exists(QSettings().fileName()) && QFileInfo::exists(mock));
  Client client(mock);
  CHECK(persistedPreferences(client) == 0);
  StreamingQt::Discovery discovery(mock);
  Isolated::SceneWindow window(client, discovery, false);
  window.resize(640, 360);
  CHECK(window.open(core, "core.launcher-ui.wire"));
  window.present();
  CHECK(waitFor(window, [&] { return window.isActive(); }));
  window.routePadButton("standard", "north");
  CHECK(waitFor(window, [&] { return !window.isVisible() && !confirmation(); }));
  qInfo("PASS full process restart, fresh isolated peer read approved 24000 kbps, overlay, "
        "VRR and button settings through loadStream, tracing remained private");
  return 0;
}

int settingsProjection(const QDir &core, const QString &mock, Client &client) {
  CHECK(stageRevision(mock, '0'));
  auto *manager = client.plugins();
  StreamingQt::Discovery discovery(mock);
  Isolated::SceneWindow window(client, discovery, false);
  window.resize(640, 360);
  QStringList states, editors;
  bool rejectedStaleWrite = false;
  QObject lifetime;
  QObject::connect(manager, &StreamingQt::LauncherPlugins::changed, &lifetime, [&] {
    states << manager->action() + "/" + (manager->busy() ? "busy" : manager->code());
    if (!manager->busy() && manager->action() == "save-settings" && !manager->ok())
      rejectedStaleWrite = manager->code() == "fixture_stale" &&
                           manager->message() == "manager-only stale" && manager->target() == sceneId;
  });
  QObject::connect(manager, &StreamingQt::LauncherPlugins::settingsRequested, &lifetime,
                   [&](const QString &id) { editors << id; });
  auto projected = [&](QChar digit) {
    return waitFor(window, [&] {
      return !manager->busy() && manager->loaded() && manager->ok() &&
             manager->action() == "state" && manager->code() == "ok" &&
             manager->message() == "manager-only complete" &&
             manager->settingsPages().value(0).toMap().value("revision") == QString(64, digit);
    });
  };
  auto next = [&] {
    QThread::msleep(540); // the production broker limits proposals to one per 500 ms
    return review(window);
  };
  const auto operations = mock + ".operations";
  CHECK(window.open(core, sceneId));
  window.present();
  CHECK(waitFor(window, [&] { return window.isActive() && !manager->busy() &&
                                    manager->code() == "fixture_unavailable"; }));
  CHECK(!manager->loaded() && !manager->ok() && manager->message() == "manager-only unavailable");
  CHECK(stageRevision(mock, '1'));
  manager->run("state");
  CHECK(projected('1'));
  CHECK(manager->providers().size() == 2 && manager->settingsPages().size() == 2);
  CHECK(manager->providers()[0].toMap()["privateNote"] == "manager-only");
  CHECK(manager->settingsPages()[1].toMap()["revision"] == QString(64, 'e'));
  window.setGamepadConnected(true);
  window.markPhysicalInput("mouse");
  window.markPhysicalInput("keyboard");
  window.setGamepadConnected(false);
  window.routePadButton("xbox", "leftstick");
  CHECK(waitFor(window, [] { return confirmation() != nullptr; }));
  CHECK(respond(false));
  CHECK(next());
  CHECK(stageRevision(mock, '2')); // a second trusted editor changed this page
  manager->run("state");
  CHECK(projected('2') && respond(true));
  CHECK(next() && receipt(operations) == "state\nstate\nstate\n");
  CHECK(stageRevision(mock, '3')); // the mock store changed without notifying the manager
  CHECK(respond(true));
  CHECK(projected('3') && rejectedStaleWrite);
  auto write = [&](char digit) {
    return "save-settings " + sceneId.toUtf8() + ' ' + QByteArray(64, digit) + " {\"compact\":true}\n";
  };
  const auto stale = "state\nstate\nstate\n" + write('2') + "state\n";
  CHECK(next() && receipt(operations) == stale); // conflict prompted a reload, never a retry
  CHECK(respond(true));
  CHECK(waitFor(window, [&] {
    return manager->action() == "save-settings" && manager->ok() && !manager->busy();
  }));
  CHECK(manager->loaded() && manager->code() == "ok" && manager->target() == sceneId);
  CHECK(manager->settingsPages()[0].toMap()["config"].toMap()["compact"].toBool());
  CHECK(!manager->settingsPages()[1].toMap()["config"].toMap()["compact"].toBool());
  CHECK(receipt(mock + ".revision") == "4" && receipt(operations) == stale + write('3'));
  CHECK(review(window) && editors.isEmpty() && respond(true));
  CHECK(editors == QStringList{sceneId}); // only observe the signal, no real editor
  window.routePadButton("standard", "right");
  CHECK(waitFor(window, [&] { return !window.isVisible() && !confirmation(); }));
  const QStringList expected{"state/busy", "state/fixture_unavailable", "state/busy", "state/ok",
                             "state/busy", "state/ok", "save-settings/busy", "save-settings/fixture_stale",
                             "state/busy", "state/ok", "save-settings/busy", "save-settings/ok"};
  CHECK(states == expected);
  qInfo("PASS input frames in order for gamepad connect, mouse, keyboard, disconnect and Xbox button");
  qInfo("PASS plugins projection withheld private messages, codes and sibling revision. "
        "Trusted manager changed 12 times across unavailable, reload, conflict and save");
  qInfo("PASS sceneSettings/1 refused wrong owner, invalid, declined and stale changes. "
        "Fresh approval saved only compact=true for the active mock page. "
        "showSettings/1 delivered one trusted signal without opening an editor");
  return 0;
}

int additional(const QDir &core, const QString &mock, const QString &test) {
  const QString endpoint = "192.0.2.4";
  QSettings().clear();
  Client client(mock);
  client.rememberPc(endpoint, "Synthetic PC");
  client.saveVideo(endpoint, {{"kbps", 18000}, {"tracing", true}});
  if (test == "manager") return settingsProjection(core, mock, client);
  if (test == "scanDenied" || test == "scan" || test == "stopScan") client.setAutoDiscovery(false);
  if (test == "stopScan") {
    QFile marker(mock + ".hold");
    CHECK(marker.open(QFile::WriteOnly | QFile::NewOnly));
  }
  const auto macKey = "pcInfo/" + endpoint;
  const QVariantMap known{{"mac", "02:12:34:56:78:9a"}};
  QSettings().setValue(macKey, known);
  if (test == "games") {
    QFile marker(mock + ".extended");
    CHECK(marker.open(QFile::WriteOnly | QFile::NewOnly));
  }
  if (test == "library") {
    QFile marker(mock + ".services");
    CHECK(marker.open(QFile::WriteOnly | QFile::NewOnly));
    QSettings().setValue("lastLibraryEndpoint", endpoint);
    QSettings().setValue("lastLibraryId", "62"); // deliberately different from the mock
  }
  StreamingQt::Discovery discovery(mock);
  Isolated::SceneWindow window(client, discovery, false);
  window.resize(640, 360);
  qInfo().noquote() << "Synthetic protocol test" << test;
  CHECK(window.open(core, "core.launcher-ui.wire"));
  window.present();
  auto closed = [&] {
    return waitFor(window, [&] { return !window.isVisible() && !confirmation(); });
  };
  if (test == "scanDenied" || test == "scan" || test == "stopScan") {
    const auto path = mock + ".discover";
    CHECK(review(window, test) && respond(test != "scanDenied"));
    QElapsedTimer elapsed;
    elapsed.start();
    if (test == "stopScan") {
      CHECK(waitFor(window, [&] { return receipt(path) == "list\nwaiting\n"; }));
      window.routePadButton("standard", "right");
    }
    CHECK(closed() && !client.savedPcs().contains("192.0.2.8"));
    if (test == "scanDenied") {
      CHECK(!QFileInfo::exists(path));
      qInfo("PASS declined scan finished without starting discovery");
    } else if (test == "scan") {
      CHECK(receipt(path) == "list\n");
      qInfo("PASS scan yielded one candidate and finished, duplicate and invalid entries filtered, "
            "second scan rate limited, no new saved PC or mDNS");
    } else {
      CHECK(elapsed.elapsed() < 4000);
      qInfo("PASS stopScan ended pending mock discovery before timeout with no candidate");
    }
  } else if (test == "stopTest") {
    const auto path = mock + ".bandwidth";
    CHECK(review(window, test) && respond(true));
    CHECK(waitFor(window, [&] { return client.calibration()->busy() && receipt(path) == "running\n"; }));
    window.routePadButton("standard", "right");
    CHECK(closed() && receipt(path) == "running\nstopped\n");
    CHECK(!client.calibration()->busy() && !client.calibration()->resultsReady());
    CHECK(client.videoProfile(endpoint)["kbps"].toInt() == 18000);
    qInfo("PASS calibration stop closed the mock probe input, no result and no saved measurement");
  } else if (test == "playback") {
    CHECK(!window.sessionOwnsInput() && review(window, test) && respond(true));
    CHECK(review(window)); // declared read after automatic and requested artwork
    CHECK(QSettings().value("library/v1/63/selected").toString() == "42");
    CHECK(receipt(mock + ".covers") == "ui-cover-v2 192.0.2.4 42 63\n");
    StreamingQt::Artwork cache(mock);
    cache.reset(endpoint, "63");
    const auto file = QDir::fromNativeSeparators(QUrl(cache.cached("42")).toLocalFile());
    CHECK(file.startsWith(QString::fromUtf8(qgetenv("TSUKI_BRIDGE_FIXTURE")) + '/'));
    const QImage thumbnail(file);
    CHECK(!thumbnail.isNull() && thumbnail.pixelColor(0, 0) == QColor(Qt::red));
    cache.reset(endpoint, "61");
    CHECK(cache.cached("42").isEmpty());
    CHECK(respond(true));
    CHECK(waitFor(window, [&] { return receipt(mock + ".read") == "reading\n"; }));
    window.routePadButton("standard", "right");
    CHECK(review(window) && !window.sessionOwnsInput() && respond(true));
    CHECK(waitFor(window, [&] { return window.sessionOwnsInput() && !window.isVisible() &&
                                      client.viewerConnected(); }));
    CHECK(receipt(mock + ".session") == "resume\n");
    window.routePadButton("standard", "right");
    CHECK(waitFor(window, [&] { return !window.sessionOwnsInput() && client.actionsAvailable(); }));
    CHECK(closed() && !client.exitingViewer());
    CHECK(receipt(mock + ".session") == "resume\nlocal EOF\n");
    CHECK(receipt(mock + ".read") == "reading\n");
    qInfo("PASS selection/1 saved game 42, artwork/1 repeated matching 130x130 PNG without "
          "path exposure or a second fetch, red thumbnail unavailable to another library");
    qInfo("PASS cancelPeerOperation interrupted active mock read without a reply. "
          "stageChanged, launchWarning and streamConnected preceded disconnectLocal. "
          "Session owned input only during playback. No remote quit");
  } else if (test == "controllers") {
    const auto path = mock + ".controllers";
    CHECK(review(window, "left"));
    CHECK(respond(false)); // decline the first list
    CHECK(review(window));
    CHECK(respond(true));  // share opaque aliases
    CHECK(review(window));
    CHECK(!QFileInfo::exists(path));
    CHECK(respond(false)); // decline the first reorder
    CHECK(review(window));
    CHECK(!QFileInfo::exists(path));
    auto *reviewing = confirmation();
    client.controllerTopologyChanged();
    client.controllerTopologyChanged();
    CHECK(confirmation() == reviewing && respond(true)); // stale approval
    CHECK(review(window) && !QFileInfo::exists(path) && respond(true)); // refresh
    CHECK(review(window) && !QFileInfo::exists(path) && respond(true)); // apply order
    CHECK(review(window) && respond(true)); // default overlay, PC video remains scoped
    CHECK(closed());
    const QJsonArray expected{
        QJsonObject{{"id", QString(32, 'b')}, {"visible", true}, {"telemetry", true}},
        QJsonObject{{"id", QString(32, 'a')}, {"visible", false}, {"telemetry", false}}};
    const auto saved = QJsonDocument::fromJson(receipt(path)).object();
    CHECK(saved.size() == 1 && saved["controllers"].toArray() == expected);
    CHECK(qApp->property("controllerPolicyChanged").toBool());
    CHECK(client.preference({}, "overlay") && client.preference(endpoint, "overlay"));
    CHECK(client.videoProfile(endpoint)["kbps"].toInt() == 18000);
    qInfo("PASS controllers and saveControllers, opaque aliases, B before hidden A, B sharing "
          "approved, duplicate, unavailable, declined and stale edits refused");
    qInfo("PASS launcher.controllersChanged/1 once for two topology events during review. "
          "profiles/1 retained PC bitrate and inherited approved default overlay");
  } else if (test == "network") {
    using WireFixture::Datagram;
    const auto path = mock + ".test";
    CHECK(review(window, "up"));
    CHECK(respond(false));
    CHECK(review(window));
    QSettings().setValue(macKey, QVariantMap{{"mac", "02:12:34:56:78:99"}});
    CHECK(respond(true)); // selection changed during review
    QSettings().setValue(macKey, known);
    CHECK(review(window));
    CHECK(Datagram::count == 0);
    CHECK(respond(true));
    CHECK(review(window));
    CHECK(Datagram::count == 1);
    CHECK(Datagram::packet == QByteArray(6, char(0xff)) +
                              QByteArray::fromHex("02123456789a").repeated(16));
    CHECK(Datagram::address == QHostAddress::Broadcast && Datagram::port == 9);
    CHECK(!QFileInfo::exists(path));
    CHECK(respond(true));
    CHECK(closed());
    CHECK(receipt(path) == "test-network 192.0.2.4\n");
    qInfo("PASS wake known PC only, spoofed MAC, decline and stale address refused, one exact "
          "102-byte broadcast:9 captured in memory. No socket opened for wake");
    qInfo("PASS test-network mock companion, unknown PC, extra argument and repeat refused, "
          "only public inconclusive result forwarded");
  } else if (test == "games") {
    CHECK(review(window, "down"));
    CHECK(respond(true)); // shared mock library
    CHECK(review(window));
    CHECK(client.currentGame(endpoint, "42"));
    CHECK(respond(false));
    CHECK(review(window));
    CHECK(client.gamePatch(endpoint, "42").isEmpty());
    CHECK(respond(true));
    CHECK(review(window));
    CHECK(client.gamePatch(endpoint, "42")["video"].toObject()["kbps"].toInt() == 34000);
    CHECK(client.gamePatch(endpoint, "43").isEmpty());
    CHECK(client.gamePatch("192.0.2.5", "42").isEmpty());
    CHECK(client.videoProfile(endpoint)["kbps"].toInt() == 18000);
    CHECK(!QFileInfo::exists(mock + ".args"));
    CHECK(respond(true)); // request mock stream launch
    CHECK(waitFor(window, [&] { return client.actionsAvailable() &&
                                       QFileInfo::exists(mock + ".args") && window.isVisible(); }));
    const auto launched = receipt(mock + ".args").split('\n');
    CHECK(launched.contains("--mode=1920x1080x90") && launched.contains("--bitrate=34000"));
    CHECK(launched.contains("--library-host=61") && !launched.contains("--bitrate=18000"));
    CHECK(launched.contains("--invocation=" + QByteArray(R"({"values":{"Mode":"m1"}})").toHex()));
    CHECK(review(window));
    CHECK(respond(true)); // clear game override
    CHECK(closed());
    CHECK(client.gamePatch(endpoint, "42").isEmpty());
    CHECK(client.videoProfile(endpoint)["kbps"].toInt() == 18000);
    qInfo("PASS ui-library-v3 game 42 saveStream, loadStream, local launchOptions, serverFields, "
          "serverFieldOverflow, approved Mode=m1 invocation and startFields, mock stream "
          "1920x1080x90 34000 kbps, clearGame retained 18000 kbps PC profile, "
          "out-of-scope and declined edits refused");
  } else if (test == "views") {
    CHECK(review(window, "r") && respond(true)); // share the mock library
    CHECK(review(window) && respond(true)); // read a single declared operation
    CHECK(review(window) && receipt(mock + ".read") == "operation\n");
    CHECK(respond(false)); // decline setDirect
    CHECK(review(window) && client.directApp().isEmpty());
    client.setHidden("42", true); // the previous selection went stale during review
    CHECK(respond(true));
    CHECK(client.directApp().isEmpty() && client.hiddenApps().contains("42"));
    client.setHidden("42", false);
    CHECK(review(window) && respond(true));
    CHECK(review(window) && client.directApp() == "42" && client.hiddenApps().isEmpty());
    CHECK(respond(true)); // clear before hiding
    CHECK(review(window) && client.directApp().isEmpty() && respond(true));
    CHECK(review(window) && client.hiddenApps().contains("42") && respond(false));
    CHECK(review(window) && client.hiddenApps().contains("42") && respond(true));
    CHECK(review(window) && client.hiddenApps().isEmpty());
    CHECK(!client.launchOptions()["always"].toBool() && respond(true));
    CHECK(closed() && client.launchOptions()["always"].toBool());
    qInfo("PASS setDirect, setHidden, setLaunchPreference and public operationReply 409/616263. "
          "Off-library, hidden/direct conflicts, changed selection and decline rejected");
  } else if (test == "library") {
    const auto history = mock + ".calls";
    const QByteArray load = "ui-library-v3 192.0.2.4\n";
    const auto slept = load.repeated(3) + "sleep 192.0.2.4 61\n";
    const auto seat = slept + "ui-quit-session-v1 192.0.2.4 43 core.multiseat "
                              "0123456789abcdef0123456789abcdef 61\n";
    const auto console = seat + "ui-quit-session-v1 192.0.2.4 42 61\n";
    CHECK(review(window, "back") && respond(true)); // identity 62 instead of 61
    CHECK(review(window) && receipt(history) == load && client.libraryIdentity().isEmpty());
    QSettings().setValue("lastLibraryId", "61");
    CHECK(respond(false));
    CHECK(review(window) && receipt(history) == load && respond(true));
    CHECK(review(window) && receipt(history) == load.repeated(3));
    CHECK(client.libraryIdentity() == "61" && client.lastInfo(endpoint).value("sleep").toBool());
    CHECK(client.lastInfo(endpoint).value("game").toString() == "42");
    CHECK(respond(false)); // decline isolated launch preference
    CHECK(review(window) && !client.launchOptions()["always"].toBool());
    client.setDirect("43");
    CHECK(respond(true) && !client.launchOptions()["always"].toBool()); // changed during review
    client.setDirect({});
    CHECK(review(window));
    CHECK(respond(false));
    CHECK(review(window) && receipt(history) == load.repeated(3) && respond(true));
    CHECK(review(window) && receipt(history) == slept && respond(true)); // quit seat
    CHECK(review(window) && receipt(history) == seat && respond(false)); // decline console
    CHECK(review(window) && receipt(history) == seat && respond(true));
    CHECK(review(window) && receipt(history) == console && respond(false)); // decline forget
    CHECK(review(window) && client.savedPcs().contains(endpoint));
    client.rememberPc(endpoint, "Changed during review");
    CHECK(respond(true));
    CHECK(review(window) && client.savedPcs().value(endpoint) == "Changed during review");
    CHECK(respond(true) && closed() && receipt(history) == console);
    CHECK(!client.savedPcs().contains(endpoint) && client.rememberedLibrary().isEmpty());
    CHECK(client.savedHost().isEmpty() && !QSettings().contains("lastLibraryId"));
    qInfo("PASS restore-library and refresh-library, identity mismatch and decline withheld "
          "snapshots. Stale setLaunchPreference refused. Mock sleep and ui-quit-session-v1 "
          "received exact PC, seat and console "
          "arguments. Stale seat, wrong game and extra arguments rejected");
    qInfo("PASS forgetPc declined, changed name rejected, approved removal revoked subsequent "
          "refresh, quit and visibility requests");
  } else if (test == "commands") {
    const auto history = mock + ".calls";
    const auto before = receipt(history);
    QString pin, qr;
    int side = 0;
    QObject lifetime;
    QObject::connect(&client, &Client::pairingPin, &lifetime, [&](QString value) { pin = value; });
    QObject::connect(&client, &Client::pairingQr, &lifetime, [&](QString value, int n) {
      qr = value;
      side = n;
    });
    CHECK(review(window, "start") && respond(false));
    CHECK(review(window) && receipt(history) == before && respond(true));
    CHECK(waitFor(window, [&] {
      return confirmation() && pin == "8765" && side == 21 && qr == QString("01").repeated(220) + "0";
    }));
    CHECK(receipt(history) == before + "ui-pair-v1 192.0.2.4\n");
    window.routePadButton("standard", "right"); // allow peer to send cancelPair
    CHECK(waitFor(window, [&] { return !confirmation() && client.actionsAvailable(); }));
    CHECK(review(window) && respond(true)); // authorize probe
    const auto probed = before + "ui-pair-v1 192.0.2.4\nprobe 192.0.2.4\n";
    CHECK(review(window) && receipt(history) == probed && respond(false)); // decline demo
    CHECK(review(window) && receipt(history) == probed && respond(true));
    CHECK(closed() && receipt(history) == probed + "demo-video --stats\n");
    qInfo("PASS pair declined then cancelled with synthetic PIN and QR kept on trusted host. "
          "Approved probe sent only public status and rejected repeat. Local demo-video "
          "declined then approved only --stats to mock");
  } else if (test == "measurements") {
    const auto path = mock + ".calibrated";
    auto next = [&] {
      QThread::msleep(130); // respect the normal 100 ms calibration throttle
      return review(window);
    };
    CHECK(review(window, "guide") && respond(false));
    CHECK(next() && !QFileInfo::exists(path) && respond(true));
    CHECK(next() && receipt(path) == "bandwidth\n" && respond(true));
    CHECK(next() && receipt(path) == "bandwidth\ndecoder\n");
    CHECK(client.calibration()->bandwidthReady() && !client.calibration()->resultsReady());
    CHECK(respond(true)); // run decoder again after Back
    CHECK(next() && receipt(path) == "bandwidth\ndecoder\ndecoder\n");
    client.saveVideo(endpoint, {{"kbps", 19000}});
    CHECK(respond(true)); // approval for the previous profile must not apply
    CHECK(next() && receipt(path) == "bandwidth\ndecoder\ndecoder\n");
    CHECK(client.videoProfile(endpoint)["kbps"].toInt() == 19000 && respond(true));
    CHECK(closed() && receipt(path) == "bandwidth\ndecoder\ndecoder\nverify\n");
    CHECK(client.videoProfile(endpoint)["kbps"].toInt() == 95000);
    qInfo("PASS availability and calibration/1 with synthetic bandwidth, Back, decoder retry and verify. "
          "Wrong identity, refusal and stale profile rejected. Saved 95000 kbps only after "
          "fresh approval. No hardware measured");
  } else if (test == "preferences") {
    CHECK(client.autoDiscovery());
    CHECK(review(window, "l"));
    CHECK(respond(true));
    CHECK(review(window));
    CHECK(respond(true));
    CHECK(review(window));
    CHECK(respond(true));
    CHECK(closed());
    QSettings().sync();
    Client reopened(mock);
    CHECK(persistedPreferences(reopened) == 0);
    qInfo("PASS setAutoDiscovery, saveStream and renamePc. Reopened profile retained disabled "
          "discovery, overlay, VRR, swapped buttons and PC name, private tracing unchanged");
  } else return 2;
  return 0;
}

int exercise(const QDir &core, const QString &mock) {
  const QString endpoint = "192.0.2.4";
  Client client(mock);
  client.rememberPc(endpoint, "Synthetic PC");
  client.saveVideo(endpoint, {{"kbps", 18000}, {"tracing", true}});
  StreamingQt::Discovery discovery(mock);
  Isolated::SceneWindow window(client, discovery, false);
  window.resize(640, 360);
  CHECK(window.open(core, "core.launcher-ui.wire"));
  qInfo("PASS synthetic peer isolation checks, public init and requested 640x360 RGB32 frame");
  window.present();
  CHECK(waitFor(window, [&] { return window.isActive(); }));
  window.routePadButton("standard", "south");
  CHECK(waitFor(window, [] { return confirmation() != nullptr; }));
  CHECK(client.videoProfile(endpoint)["kbps"].toInt() == 18000);
  press(confirmation(), Qt::Key_Return);
  CHECK(!confirmation());
  window.requestActivate();
  CHECK(waitFor(window, [&] { return window.isActive(); }));
  CHECK(client.videoProfile(endpoint)["kbps"].toInt() == 18000);
  window.routePadButton("standard", "east");
  CHECK(waitFor(window, [] { return confirmation() != nullptr; }));
  qInfo("PASS unknown PC, unselected game, private patch and default decline rejected");
  CHECK(client.videoProfile(endpoint)["kbps"].toInt() == 18000);
  press(confirmation(), Qt::Key_Right);
  press(confirmation(), Qt::Key_Return);
  CHECK(!confirmation());
  window.requestActivate();
  CHECK(waitFor(window, [&] { return window.isActive(); }));
  CHECK(client.videoProfile(endpoint)["kbps"].toInt() == 21000);
  CHECK(client.videoProfile(endpoint)["tracing"].toBool());
  window.routePadButton("standard", "west");
  CHECK(waitFor(window, [] { return confirmation() != nullptr; }));
  qInfo("PASS approved 21000 kbps via launcher.action/1 saveStream and loadStream, tracing private");
  // End the synthetic worker mid-review. The production finished handler
  // must revoke the bridge and dismiss this pending change to 23000 kbps.
  window.routePadButton("standard", "north");
  CHECK(waitFor(window, [&] { return !window.isVisible() && !confirmation(); }));
  CHECK(client.videoProfile(endpoint)["kbps"].toInt() == 21000);
  CHECK(!client.savedPcs().contains("192.0.2.5"));
  QSettings().sync();
  Client reopened(mock);
  CHECK(reopened.videoProfile(endpoint)["kbps"].toInt() == 21000);
  CHECK(reopened.videoProfile(endpoint)["tracing"].toBool());
  qInfo("PASS worker exit dismissed pending 23000 kbps review, reopened profile retained 21000");
  return 0;
}
} // namespace

int main(int argc, char **argv) {
#ifdef Q_OS_LINUX
  if (argc == 2 && QByteArray(argv[1]) == "--isolated-scene")
    return Isolated::confined() ? wire_peer() : 40;
#endif
  if (qEnvironmentVariableIsSet("TSUKI_BRIDGE_FIXTURE")) {
    QCoreApplication app(argc, argv);
    return wireCompanion();
  }
  qputenv("QT_QPA_PLATFORM", "offscreen");
  QGuiApplication app(argc, argv);
  app.setQuitOnLastWindowClosed(false);
  const QDir directory(app.applicationDirPath());
  const bool reopen = argc == 2 && QByteArray(argv[1]) == "--reopen";
  CHECK((argc == 1 || reopen) && directory.exists("synthetic-wire.fixture"));
  // The Python runner owns this temporary package and removes it once both
  // host processes exit. Never initialize over an existing profile.
  const QDir root(directory.filePath("private-wire"));
  CHECK(reopen ? root.exists() && !QFileInfo(root.path()).isSymLink()
               : directory.mkdir("private-wire"));
  CHECK(qputenv("TSUKI_BRIDGE_FIXTURE", root.path().toUtf8()));
  QCoreApplication::setOrganizationName("TsukiWireFixture");
  QCoreApplication::setApplicationName("wire-host");
  QSettings::setDefaultFormat(QSettings::IniFormat);
  QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, root.path());
  QSettings::setPath(QSettings::IniFormat, QSettings::SystemScope, root.path());
  CHECK(QSettings().fileName().startsWith(root.path() + '/'));
  CHECK(QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation).startsWith(root.path()));
  const QDir core(directory.filePath("core-plugins"));
  if (reopen) {
    WireFixture::companion = root.filePath("mock-companion");
#ifdef Q_OS_WIN
    WireFixture::companion += ".exe";
#endif
    return restart(core, WireFixture::companion);
  }
  const auto mock = BridgeFixture::install(root.path());
  CHECK(!mock.isEmpty());
  WireFixture::companion = mock;
  const auto manager = BridgeFixture::install(root.path(), "mock-manager");
  CHECK(!manager.isEmpty());
  CHECK(additional(core, manager, "manager") == 0);
  CHECK(exercise(core, mock) == 0);
  const auto local = BridgeFixture::install(root.path(), "mock-local");
  CHECK(!local.isEmpty());
  WireFixture::companion = local;
  for (auto test : {"scanDenied", "scan", "stopScan", "stopTest", "playback"})
    CHECK(additional(core, local, test) == 0);
  WireFixture::companion = mock;
  for (auto test : {"controllers", "network", "games", "views", "library",
                    "commands", "measurements", "preferences"})
    CHECK(additional(core, mock, test) == 0);
  return 0;
}
