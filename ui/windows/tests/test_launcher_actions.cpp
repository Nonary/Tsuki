// Run only via test_launcher_actions.py or test_windows_launcher.py, which stages a private helper beside
// this executable, a disposable profile and the same RCC in both modes.
#include "clientbridge.h"
#include "isolated/scene.h"
#include "isolated/display.h"
#include "launcherbroker.h"
#include "launcherupdates.h"
#include "launcherpreferences.h"
#include <qt/artwork.h>
#include <qt/controllerpolicy.h>
#include <qt/discovery.h>
#include <qt/launcherscene.h>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QNetworkInterface>
#include <QTimer>
#ifdef TEST_VIRTUAL_REFRESH
#include <qpa/qwindowsysteminterface.h>
#endif
#include <cstdio>
#include <memory>

// The production worker package contains no QtTest library. Drive the
// ordinary event loop without changing its mount list to run this fixture.
static void spin(int ms) {
  QEventLoop events;
  QTimer::singleShot(ms, &events, &QEventLoop::quit);
  events.exec();
}
template<class Predicate>
static void check(Predicate predicate, int line, int timeout = 0) {
  QElapsedTimer elapsed;
  elapsed.start();
  while (!predicate()) {
    if (elapsed.elapsed() >= timeout) {
      std::fprintf(stderr, "Launcher test failed at line %d\n", line);
      std::exit(1);
    }
    spin(10);
  }
}
#define REQUIRE(test) check([&] { return bool(test); }, __LINE__)
#define REQUIRE_EQ(actual, expected) REQUIRE((actual) == (expected))
#define WAIT_FOR(test) check([&] { return bool(test); }, __LINE__, 5000)
#define WAIT_FOR_EQ(actual, expected) WAIT_FOR((actual) == (expected))

static void keyClick(QWindow *target, int key) {
  QKeyEvent press(QEvent::KeyPress, key, Qt::NoModifier);
  QCoreApplication::sendEvent(target, &press);
  QKeyEvent release(QEvent::KeyRelease, key, Qt::NoModifier);
  QCoreApplication::sendEvent(target, &release);
}

class LauncherActionTest {
  QWindow *window = nullptr;
  Isolated::SceneWindow *worker = nullptr;
  int selected = 0;
  static QWindow *confirmation() {
    auto *focus = QGuiApplication::focusWindow();
    return focus && focus->isVisible() && focus->objectName() == "isolatedLauncherConfirmation"
               ? focus : nullptr;
  }
  void approve() {
    WAIT_FOR(confirmation());
    keyClick(confirmation(), Qt::Key_Right);
    keyClick(confirmation(), Qt::Key_Return);
    window->requestActivate();
    WAIT_FOR(window->isActive());
  }
  void button(const QString &key) {
    if (worker) worker->routePadButton("xbox", key);
    else {
      QVariant code;
      REQUIRE(QMetaObject::invokeMethod(window, "routePadButton", Q_RETURN_ARG(QVariant, code),
                                        Q_ARG(QVariant, QString("xbox")), Q_ARG(QVariant, key)));
      if (code.toInt()) keyClick(window, code.toInt());
    }
  }
  void choose(int index) {
    WAIT_FOR(window->isActive());
    if ((selected ^ index) & 1) button("right");
    const int down = (index / 2 + 6 - selected / 2) % 6;
    for (int i = 0; i < down; ++i) button("down");
    selected = index;
    button("south");
  }
  static QByteArray read(const QString &path) {
    QFile f(path);
    return f.open(QFile::ReadOnly) ? f.readAll() : QByteArray{};
  }

  void sceneSettings(Client &client, const QString &id, bool reopen) {
    REQUIRE(worker);
    auto *manager = client.plugins();
    QList<QString> requests;
    QObject lifetime;
    QObject::connect(manager, &StreamingQt::LauncherPlugins::settingsRequested, &lifetime,
                     [&](const QString &page) { requests.append(page); });
    auto compact = [&]() -> QVariant {
      for (const auto &item : manager->settingsPages())
        if (item.toMap().value("id") == id) return item.toMap()["config"].toMap().value("compact");
      return {};
    };
    WAIT_FOR(manager->loaded() && !manager->busy());
    REQUIRE(manager->ok() && compact().isValid());
    WAIT_FOR(window->isActive());
    spin(200);
    if (!reopen) {
      REQUIRE(!compact().toBool());
      button("north"); // rejected edits followed by an independent editor request
      WAIT_FOR(!requests.isEmpty());
      REQUIRE_EQ(requests, QList<QString>{QString{}});
      button("south");
      WAIT_FOR(manager->ok() && !manager->busy() && compact().toBool());
      REQUIRE_EQ(manager->action(), "save-settings");
      REQUIRE_EQ(manager->target(), id);
      spin(2100); // separate user gestures to reopen the trusted editor
    }
    REQUIRE(compact().toBool());
    REQUIRE_EQ(window->visibility(), QWindow::Maximized);
    REQUIRE(client.reducedMotion());
    for (const auto *key : {"sandboxCorePlugins", "pluginGuestAdmin", "pluginGpu", "testMode",
                            "displayMode", "controllerFullscreen"})
      REQUIRE(!QSettings().contains(QStringLiteral("launcher/v1/") + key));
    button("west"); // this page after save and again in a fresh process
    WAIT_FOR(!requests.isEmpty() && requests.last() == id);
    REQUIRE(!requests.isEmpty());
    REQUIRE_EQ(requests.last(), id);
    REQUIRE(!worker->failed());
    std::puts("Verified scene presentation preferences without application settings access");
  }
  // Each button invokes one public method in a separately packaged QML
  // fixture. The next step checks the previous response on the scene side.
  // Independently observe the effects in Tsuki and in the companion.
  void routes(Client &client, const QString &ep, QList<bool> &done, QString &status) {
    const QDir dir(QCoreApplication::applicationDirPath());
    QImage cover(4, 5, QImage::Format_RGB32);
    cover.fill(Qt::red);
    REQUIRE(cover.save(dir.filePath("cover.png")));
    auto invoke = [&](const char *step, bool review = false) {
      WAIT_FOR(window->isActive());
      spin(180);
      std::fprintf(stderr, "Launcher route %s\n", step);
      button(step);
      if (review) approve();
    };
    auto command = [&](const char *step) {
      invoke(step, worker && QString(step) != "library");
      WAIT_FOR_EQ(done.size(), 1);
      REQUIRE(done.takeFirst());
    };
    auto *calibration = client.calibration();
    invoke("check");
    WAIT_FOR_EQ(status, "paired");
    invoke("configure");
    WAIT_FOR(calibration->canProbe());
    invoke("bandwidth", worker);
    WAIT_FOR(calibration->bandwidthReady());
    invoke("decoder", worker);
    WAIT_FOR(calibration->resultsReady());
    invoke("back");
    WAIT_FOR(!calibration->resultsReady() && calibration->bandwidthReady());
    invoke("decoder", worker);
    WAIT_FOR(calibration->resultsReady());
    invoke("verify", worker);
    WAIT_FOR_EQ(client.videoProfile(ep)["kbps"].toInt(), 95000);
    REQUIRE_EQ(read(dir.filePath("calibrated")), "bandwidth\ndecoder\ndecoder\nverify\n");
    std::puts("Verified status, bandwidth, Back keeping bandwidth, decoder retry and approved measured profile");
    command("library");
    WAIT_FOR(QFileInfo::exists(dir.filePath("artwork")));
    invoke("select");
    WAIT_FOR_EQ(QSettings().value("library/v1/61/selected").toString(), "42");
    invoke("direct");
    WAIT_FOR_EQ(client.directApp(), "42");
    invoke("rejectHide");
    invoke("clearDirect");
    WAIT_FOR(client.directApp().isEmpty());
    invoke("hide");
    WAIT_FOR(client.hiddenApps().contains("42"));
    invoke("unhide");
    WAIT_FOR(client.hiddenApps().isEmpty());
    invoke("prefer");
    WAIT_FOR(client.launchOptions()["always"].toBool());
    invoke("resetPreference");
    WAIT_FOR(!client.launchOptions()["always"].toBool());
    std::puts("Verified selected app, thumbnail, direct/hidden conflict and isolated session preference");
    invoke("legacy");
    WAIT_FOR_EQ(client.videoProfile(ep)["kbps"].toInt(), 22000);
    WAIT_FOR_EQ(client.vrr(ep), "1,8ms,9950,120,500,1");
    WAIT_FOR(client.preference(ep, "overlay"));
    invoke("override");
    WAIT_FOR_EQ(client.gamePatch(ep, "42")["video"].toObject()["kbps"].toInt(), 33000);
    invoke("clearGame");
    WAIT_FOR(client.gamePatch(ep, "42").isEmpty());
    std::puts("Verified saved video, VRR and overlay, saved then cleared a game override");
    command("read");
    command("stream");
    const auto launched = read(dir.filePath("launched"));
    REQUIRE(launched.contains("--invocation=" + QByteArray(R"({"values":{"Mode":"m1"}})").toHex()));
    invoke("rename");
    WAIT_FOR_EQ(client.savedPcs()[ep].toString(), "Room");
    invoke("discover");
    WAIT_FOR(client.autoDiscovery());
    invoke("forget", true);
    REQUIRE(!client.savedPcs().contains(ep));
    invoke("finish");
    WAIT_FOR(!client.autoDiscovery());
    REQUIRE(!Client().savedPcs().contains(ep));
    REQUIRE(!worker || !worker->failed());
    std::puts("Verified paired read, public launch and start fields, stream status, rename, forget and discovery");
  }
  void lifecycle(Client &client, StreamingQt::Discovery &discovery, const QString &ep,
                 QList<bool> &done, const QString &status, const QString &phase) {
#ifdef Q_OS_WIN
    const QDir home(qEnvironmentVariable("HOME"));
#else
    const QDir home(QDir::homePath());
#endif
    int scans = 0, candidates = 0, snapshots = 0;
    QObject lifetime;
    QObject::connect(&discovery, &StreamingQt::Discovery::finished, &lifetime, [&] { ++scans; });
    QObject::connect(&discovery, &StreamingQt::Discovery::candidate, &lifetime, [&] { ++candidates; });
    QObject::connect(&client, &Client::snapshot, &lifetime, [&] { ++snapshots; });
    auto invoke = [&](const char *step, bool review = false) {
      WAIT_FOR(window->isActive());
      spin(160);
      REQUIRE(!home.exists("unexpected-command"));
      std::fprintf(stderr, "Launcher lifecycle %s\n", step);
      button(step);
      if (review && worker) approve();
    };
    auto completed = [&](bool expected) {
      WAIT_FOR_EQ(done.size(), 1);
      REQUIRE_EQ(done.takeFirst(), expected);
    };
    auto command = [&](const char *step, bool review = true) {
      invoke(step, review);
      completed(true);
    };
    WAIT_FOR(window->isActive());
    for (bool attached : {true, false}) {
      REQUIRE(window->setProperty("gamepadConnected", attached));
      REQUIRE_EQ(window->property("gamepadConnected").toBool(), attached);
      const QVariant method = attached ? QStringLiteral("mouse") : QStringLiteral("keyboard");
      REQUIRE(QMetaObject::invokeMethod(window, "markPhysicalInput", Q_ARG(QVariant, method)));
    }
    button("capture"); // QML gates the first request on all five ordered events.
    if (phase == "mismatch") {
      invoke("mismatch");
      completed(false);
      REQUIRE_EQ(read(home.filePath("libraries")), "192.0.2.4\n");
      REQUIRE_EQ(snapshots, 0);
      REQUIRE(client.libraryIdentity().isEmpty());
      REQUIRE_EQ(QSettings().value("lastLibraryId").toString(), "61");
      invoke("unchanged");
      if (worker) WAIT_FOR_EQ(window->visibility(), QWindow::Maximized);
      invoke("settings");
      WAIT_FOR(client.autoDiscovery());
      REQUIRE_EQ(client.reducedMotion(), bool(worker));
      for (const auto *key : {"language", "testMode", "displayMode", "controllerFullscreen"})
        REQUIRE_EQ(QSettings().contains(QStringLiteral("launcher/v1/") + key), !worker);
      std::puts("Verified restored library rejected a different identity without publishing a snapshot");
      std::puts("Verified language validation, screen rates, test mode, controller fullscreen, reduced motion and display mode signals");
#ifdef TEST_VIRTUAL_REFRESH
      // Deliver a synthetic QPA event to this process's offscreen platform
      // only. The worker still receives changes over the real display pipe.
      REQUIRE_EQ(QGuiApplication::platformName(), "offscreen");
      REQUIRE_EQ(QGuiApplication::screens().size(), 1);
      REQUIRE(!launcherDisplayRates().contains(73));
      QWindowSystemInterface::handleScreenRefreshRateChange(QGuiApplication::primaryScreen(), 73.);
      WAIT_FOR_EQ(launcherDisplayRates(), QVariantList{73});
      invoke("rates");
      WAIT_FOR(!client.autoDiscovery());
      std::puts("Verified refreshRatesChanged after a 73 Hz offscreen display event");
#endif
      REQUIRE(!worker || !worker->failed());
      return;
    }
    invoke("scan");
    WAIT_FOR(home.exists("scanning"));
    if (phase == "cancel") {
      QElapsedTimer stopped;
      stopped.start();
      invoke("stop");
      WAIT_FOR_EQ(scans, 1);
      REQUIRE(stopped.elapsed() < 3000); // the ordinary browse timeout is five seconds
      REQUIRE_EQ(candidates, 0);
      QString pin, qr;
      int side = 0;
      QObject scope;
      QObject::connect(&client, &Client::pairingPin, &scope, [&](QString value) { pin = value; });
      QObject::connect(&client, &Client::pairingQr, &scope, [&](QString value, int n) { qr = value; side = n; });
      invoke("pair");
      WAIT_FOR(pin == "8765" && qr == QString("01").repeated(220) + "0" && side == 21);
      if (worker) WAIT_FOR(confirmation() && confirmation()->height() == 520);
      // The scene may independently cancel, even while the trusted PIN
      // dialog owns keyboard focus. Never deliver a PIN keystroke to QML.
      button("cancel");
      completed(false);
      WAIT_FOR(!confirmation());
      window->requestActivate();
      REQUIRE(home.exists("pairing") && !home.exists("paired"));
      invoke("check");
      WAIT_FOR_EQ(status, "paired");
      auto *wizard = client.calibration();
      invoke("configure");
      WAIT_FOR(wizard->canProbe());
      invoke("bandwidth", true);
      WAIT_FOR(home.exists("calibrating") && wizard->busy());
      invoke("stopTest");
      WAIT_FOR(home.exists("stopped") && !wizard->busy());
      REQUIRE(!wizard->bandwidthReady() && !wizard->resultsReady());
      invoke("closeTest");
      WAIT_FOR(wizard->endpoint().isEmpty());
      REQUIRE(!client.videoProfile(ep).contains("kbps"));
      REQUIRE(!worker || !worker->failed());
      std::puts("Verified discovery stop, cancelled PIN and QR pairing, observed calibration stop and no saved measurement");
      if (worker) std::puts("Verified pairing codes stayed in the trusted dialog without a preliminary prompt");
      return;
    }
    WAIT_FOR_EQ(scans, 1);
    REQUIRE_EQ(candidates, 1);
    std::puts("Verified controller connect and disconnect, physical mouse and keyboard methods and Xbox button family reached the scene in order");
    REQUIRE(!client.savedPcs().contains("192.0.2.8"));
    command("restore", false);
    command("refresh", false);
    REQUIRE_EQ(read(home.filePath("libraries")), "192.0.2.4\n192.0.2.4\n");
    REQUIRE_EQ(snapshots, 2);
    REQUIRE_EQ(client.libraryIdentity(), "61");
    command("probe", false);
    QList<bool> ownership;
    if (worker) {
      REQUIRE(!worker->sessionOwnsInput());
      QObject::connect(&client, &Client::videoStarting, &lifetime, [&] {
        ownership.append(window->property("sessionOwnsInput").toBool());
      });
      QObject::connect(&client, &Client::videoFinished, &lifetime, [&] {
        ownership.append(window->property("sessionOwnsInput").toBool());
      });
    }
    command("demo", false);
    REQUIRE(home.exists("demo"));
    command("sleep");
    REQUIRE(home.exists("sleep"));
    std::puts("Verified discovery, restore, refresh, running game and recent IDs, public probe, local demo and authorized sleep arguments");
    invoke("read", true);
    WAIT_FOR(home.exists("reading"));
    invoke("cancelRead");
    completed(false);
    REQUIRE(!home.exists("read"));
    command("stream", false);
    REQUIRE(home.exists("streaming") && home.exists("local") && client.viewerConnected());
    if (worker) {
      REQUIRE_EQ(ownership, (QList<bool>{true, false, true, false}));
      std::puts("Verified sessionOwnsInput transferred and returned for local demo and authenticated stream");
    }
    REQUIRE(!home.exists("seat-quit") && !home.exists("console-quit"));
    if (worker) invoke("staleSeat"); // QML requires refusal before continuing
    command("seat");
    REQUIRE(home.exists("seat-quit") && !home.exists("console-quit"));
    command("console");
    REQUIRE(home.exists("console-quit"));
    std::puts("Verified paired read cancellation, local disconnect without remote quit, separate seat and console quit arguments");
    if (worker) std::puts("Verified a refreshed snapshot invalidated the previous seat alias");
    invoke("direct");
    WAIT_FOR_EQ(client.directApp(), "43");
    invoke("clear");
    WAIT_FOR(client.directApp().isEmpty());
    invoke("hide");
    WAIT_FOR(client.hiddenApps().contains("43"));
    invoke("show");
    WAIT_FOR(client.hiddenApps().isEmpty());
    invoke("prefer");
    WAIT_FOR(client.launchOptions()["always"].toBool());
    invoke("default");
    WAIT_FOR_EQ(client.videoProfile(ep)["kbps"].toInt(), 22000);
    REQUIRE(!QSettings().contains(client.settingsKey(ep, "video-v1")));
    invoke("rename");
    WAIT_FOR_EQ(client.savedPcs()[ep].toString(), "Study");
#ifdef Q_OS_WIN
    // The test target intercepts only the last datagram write. Never send
    // a real wake packet on an interactive Windows machine.
    REQUIRE_EQ(WireFixture::Datagram::count, 0);
    invoke("wake", true);
    WAIT_FOR_EQ(WireFixture::Datagram::count, 1);
    REQUIRE_EQ(WireFixture::Datagram::port, 9);
    REQUIRE_EQ(WireFixture::Datagram::address, QHostAddress::Broadcast);
    const auto packet = WireFixture::Datagram::packet;
#else
    QUdpSocket socket;
    REQUIRE(socket.bind(QHostAddress::AnyIPv4, 9));
    invoke("wake", true);
    WAIT_FOR(socket.hasPendingDatagrams());
    QByteArray packet(socket.pendingDatagramSize(), Qt::Uninitialized);
    REQUIRE_EQ(socket.readDatagram(packet.data(), packet.size()), packet.size());
#endif
    REQUIRE_EQ(packet, QByteArray(6, char(0xff)) + QByteArray::fromHex("02123456789a").repeated(16));
    invoke("discover");
    WAIT_FOR(client.autoDiscovery());
    invoke("forget", true);
    WAIT_FOR(!client.savedPcs().contains(ep));
    invoke("finish");
    WAIT_FOR(!client.autoDiscovery());
    REQUIRE(client.savedHost().isEmpty() && client.rememberedLibrary().isEmpty() && !client.canWake(ep));
    REQUIRE(!home.exists("unexpected-command") && done.isEmpty());
    REQUIRE(!worker || !worker->failed());
    std::puts("Verified legacy direct, hidden, seat, inherited video, rename, 102-byte wake, discovery and forget wrappers");
  }
  void wake() {
    // A real broadcast is opt-in. Check the network namespace again before
    // allowing it, even if invoked directly without the Python runner.
    WAIT_FOR(confirmation());
#ifdef Q_OS_WIN
    REQUIRE_EQ(WireFixture::Datagram::count, 0);
    approve();
    WAIT_FOR_EQ(WireFixture::Datagram::count, 1);
    REQUIRE_EQ(WireFixture::Datagram::port, 9);
    REQUIRE_EQ(WireFixture::Datagram::address, QHostAddress::Broadcast);
    REQUIRE_EQ(WireFixture::Datagram::packet, QByteArray(6, char(0xff)) + QByteArray::fromHex("02123456789a").repeated(16));
    std::puts("Verified the exact 102-byte magic packet at the simulated UDP boundary");
#else
    if (qEnvironmentVariable("PRIVATE_WAKE_TEST") == "1") {
      const auto interfaces = QNetworkInterface::allInterfaces();
      REQUIRE_EQ(interfaces.size(), 1);
      REQUIRE(interfaces.first().flags().testFlag(QNetworkInterface::IsLoopBack));
      QUdpSocket socket;
      REQUIRE(socket.bind(QHostAddress::AnyIPv4, 9));
      approve();
      WAIT_FOR(socket.hasPendingDatagrams());
      QByteArray packet(socket.pendingDatagramSize(), Qt::Uninitialized);
      REQUIRE_EQ(socket.readDatagram(packet.data(), packet.size()), packet.size());
      REQUIRE_EQ(packet, QByteArray(6, char(0xff)) + QByteArray::fromHex("02123456789a").repeated(16));
      std::puts("Verified the exact 102-byte magic packet on the private test network");
    } else {
      keyClick(confirmation(), Qt::Key_Escape);
      window->requestActivate();
    }
#endif
  }
  void buttons(std::initializer_list<const char *> sequence) {
    WAIT_FOR(window->isActive());
    std::fprintf(stderr, "Gamepad buttons");
    for (const auto *key : sequence) {
      std::fprintf(stderr, " %s", key);
      button(key);
      // Allow a modal sheet to hand back focus and a new worker frame
      // to reach the host before sending the next controller gesture.
      spin(140);
    }
    std::fputc('\n', stderr);
    if (!worker && qEnvironmentVariableIsSet("TEST_SCENE_TRACE")) {
      const auto route = window->property("route").toString().left(24);
      const auto task = window->property("task").toString().left(24);
      std::fprintf(stderr, "Linked launcher route %s task %s, visible=%d, active=%d, focus=%s, note=%s\n",
                   qPrintable(route), qPrintable(task), window->isVisible(), window->isActive(),
                   window->focusObject() ? window->focusObject()->metaObject()->className() : "none",
                   qPrintable(window->property("note").toString().left(80)));
    }
  }
  void hotplug(Client &client, const QDir &dir, const QString &state, bool migrated) {
    using namespace StreamingQt::LauncherInput;
    ControllerTopology topology;
    const auto file = dir.filePath("layout"), requests = dir.filePath("requests");
    const Sample a{101, "xbox", 0}, b{102, "xbox", 0}, c{103, "xbox", 0};
    auto observe = [&](QVector<Sample> samples, QByteArray layout) {
      QFile next(file);
      REQUIRE(next.open(QIODevice::WriteOnly | QIODevice::Truncate));
      REQUIRE_EQ(next.write(layout), layout.size());
      next.close();
      REQUIRE(topology.changed(samples));
      client.controllerTopologyChanged();
    };
    REQUIRE(!topology.changed({a, b}));
    auto expectRead = [&](int count) {
      WAIT_FOR_EQ(read(requests).count('\n'), count);
      spin(250);
      REQUIRE(!confirmation());
    };
    if (migrated) {
      WAIT_FOR_EQ(state, "paired");
      spin(200);
      buttons({"up", "right", "south"});
    } else choose(8);
    expectRead(1);
    REQUIRE(!topology.changed({b, a}));
    observe({a, c}, "A+,C+"); // replace a twin without changing the count
    expectRead(2);
    REQUIRE_EQ(read(file), "A+,C+");
    observe({}, {});
    expectRead(3); // an empty list also receives one change
    observe({a, c}, "A+,C+");
    expectRead(4);
    keyClick(window, Qt::Key_F5);
    expectRead(5);
    button("north");
    selected = 8;
    expectRead(6);
    if (migrated) buttons({"south"});
    else choose(10);
    WAIT_FOR_EQ(read(file), QByteArray("A-,C+"));
    spin(250);
    if (migrated) buttons({"east"});
    else buttons({"up", "up"});
    observe({a}, "A-");
    spin(650);
    REQUIRE(!confirmation());
    REQUIRE_EQ(read(requests).count('\n'), 7);
    REQUIRE(!worker || !worker->failed());
    std::puts("Verified no background polling, automatic refresh and no refresh after leaving the controller view");
  }

  void projection(Client &client, const QDir &dir, QList<bool> &done) {
    QObject lifetime;
    QVariantList display;
    QByteArray log;
    QObject::connect(&client, &Client::snapshot, &lifetime,
                     [&](QString, QVariantList games, QString) { display = games; });
    QObject::connect(&client, &Client::videoOutput, &lifetime,
                     [&](QByteArray, QByteArray text) { log.append(text); });
    auto waitDone = [&] {
      check([&] { return !done.isEmpty(); }, __LINE__, 15000);
      if (!done.first()) std::fprintf(stderr, "%s\n", log.right(2000).constData());
      REQUIRE(done.takeFirst());
    };
    WAIT_FOR(window->isActive());
    button("library");
    waitDone();
    const auto original = client.librarySnapshot().games;
    REQUIRE_EQ(display.size(), 5);
    REQUIRE_EQ(original.size(), 5);
    REQUIRE_EQ(client.libraryIdentity(), "61");
    for (int i = 0; i < original.size(); ++i) {
      auto shown = display.at(i).toMap();
      const auto view = shown.take("libraryView").toMap();
      REQUIRE_EQ(shown, original.at(i).toMap());
      REQUIRE_EQ(view.isEmpty(), i == 0 || i == 4);
      if (i == 1) REQUIRE_EQ(view.value("alias").toString(), "Maze");
      if (i == 2) REQUIRE(!view.value("visible").toBool());
      if (i == 3) REQUIRE(view.value("visible").toBool());
    }
    WAIT_FOR_EQ(QSettings().value("library/v1/61/selected").toString(), "42");
    button("stream");
    waitDone();
    REQUIRE(client.viewerConnected());
    REQUIRE(log.contains("opened core.host-provider.launcher-test"));
    REQUIRE(log.contains("opened core.session-provider.launcher-test"));
    REQUIRE_EQ(log.contains("independent SDK User media worker"), bool(worker));
    std::puts("Verified original identity, filtered shelf, original titles, alias and game 42 in both provider roles");
    // Remove only the private fixture copy while keeping the approved
    // deployment and library unchanged. Do not load or substitute anything.
    const auto image = dir.filePath("second/view.worker"), missing = dir.filePath("second/view.off");
    REQUIRE(QFile::rename(image, missing));
    display.clear();
    spin(1100);
    button("refresh");
    waitDone();
    REQUIRE_EQ(client.librarySnapshot().games, original);
    REQUIRE_EQ(display, original);
    WAIT_FOR_EQ(QSettings().value("library/v1/61/selected").toString(), "u");
    REQUIRE(QFile::rename(missing, image));
    if (worker) REQUIRE(!worker->failed());
    std::puts("PASS missing display worker restored all original games, names and order");
  }
  void realSession(Client &client, const QString &ep, QList<bool> &done, const QString &state,
                   bool restart, bool migrated) {
    QByteArray log;
    QObject lifetime;
    QObject::connect(&client, &Client::videoOutput, &lifetime, [&](const QByteArray &, const QByteArray &text) {
      log.append(text);
    });
    if (migrated) {
      WAIT_FOR_EQ(state, "paired");
      spin(220);
      if (!restart) {
        buttons({"west", "down", "down", "south", "right"});
        WAIT_FOR_EQ(client.videoProfile(ep)["width"].toInt(), 1920);
        spin(180);
        buttons({"east"});
      }
      buttons({"south"});
    } else {
      if (!restart) {
        choose(2);
        WAIT_FOR_EQ(client.videoProfile(ep)["kbps"].toInt(), 20000);
      }
      choose(0);
    }
    WAIT_FOR_EQ(done.size(), 1);
    REQUIRE(done.takeFirst());
    REQUIRE_EQ(client.libraryIdentity(), "61");
    REQUIRE_EQ(client.videoProfile(ep)["width"].toInt(), 1920);
    spin(250);
    if (!restart) {
      if (migrated) {
        buttons({"west", "down", "down", "down", "south"});
        spin(200);
        buttons({"right"});
      } else choose(3);
      WAIT_FOR(!client.gamePatch(ep, "42").isEmpty());
      spin(220);
      if (migrated) buttons({"east"});
    }
    const auto expected = client.gamePatch(ep, "42")["video"].toObject();
    if (migrated) {
      REQUIRE_EQ(expected["width"].toInt(), 2560);
      buttons({"south"});
    } else {
      REQUIRE_EQ(expected["fps"].toInt(), 90);
      choose(5);
    }
    check([&] { return !done.isEmpty(); }, __LINE__, 15000);
    if (!done.first()) std::fprintf(stderr, "%s\n", log.right(2000).constData());
    REQUIRE(done.takeFirst());
    REQUIRE(client.viewerConnected());
    REQUIRE(log.contains("opened core.host-provider.launcher-test"));
    REQUIRE(log.contains("opened core.session-provider.launcher-test"));
    REQUIRE_EQ(log.contains("independent SDK User media worker"), bool(worker));
    REQUIRE_EQ(log.contains("native core plugins have full client access"), !worker);
    REQUIRE(!log.contains("exchange failed"));
    std::puts(migrated ? "Both real provider roles accepted 2560x1440x60 at 40000 kbps"
                       : "Both real provider roles accepted 1920x1080x90 at 20000 kbps");
    if (worker) REQUIRE(!worker->failed());
  }
  void gamepad(Client &client, const QDir &dir, const QString &ep, QList<bool> &done,
               const QString &state, bool restart) {
    // This optional migration test uses the package's public button routing
    // in each mode. The resource is never instrumented or supplied a helper.
    WAIT_FOR_EQ(state, restart ? "unavailable" : "paired");
    spin(200);
    if (restart) {
      buttons({"west", "south"}); // offline PC, Wake
      wake();
      REQUIRE(QFile::remove(dir.filePath("offline")));
      client.checkAddress(ep);
      WAIT_FOR_EQ(state, "paired");
      spin(200);
    } else {
      // Controllers page, order, then visibility on two same-family devices.
      buttons({"up", "right", "south"});
      WAIT_FOR(dir.exists("listed"));
      spin(250);
      buttons({"right", "south"});
      WAIT_FOR_EQ(read(dir.filePath("layout")), QByteArray("B+,A+"));
      spin(250);
      buttons({"up", "south"});
      WAIT_FOR_EQ(read(dir.filePath("layout")), QByteArray("B-,A+"));
      spin(250);
      buttons({"east", "west", "down", "down", "south", "right"}); // PC resolution
      WAIT_FOR_EQ(client.videoProfile(ep)["width"].toInt(), 1920);
      spin(250);
      buttons({"east", "west", "down", "down", "down", "down", "south"}); // network
      if (worker) approve();
      WAIT_FOR_EQ(done.size(), 1);
      REQUIRE(done.takeFirst());
      REQUIRE_EQ(read(dir.filePath("tested")), ep.toLatin1());
      spin(380);
      buttons({"east"});
    }
    REQUIRE_EQ(client.videoProfile(ep)["width"].toInt(), 1920);
    buttons({"south"});
    WAIT_FOR_EQ(done.size(), 1);
    REQUIRE(done.takeFirst());
    REQUIRE_EQ(client.libraryIdentity(), "61");
    spin(250);
    if (!restart) {
      buttons({"west", "down", "down", "down", "south"});
      spin(220);
      buttons({"right"}); // game resolution
      WAIT_FOR_EQ(client.gamePatch(ep, "42")["video"].toObject()["width"].toInt(), 2560);
      spin(380);
      buttons({"east"});
    }
    REQUIRE_EQ(client.gamePatch(ep, "42")["video"].toObject()["width"].toInt(), 2560);
    REQUIRE_EQ(client.videoProfile(ep)["width"].toInt(), 1920);
    buttons({"south"});
    // The migrated scene immediately asks for a library refresh after
    // playback. Both completions can arrive during the same button gesture.
    WAIT_FOR_EQ(done.size(), 2);
    REQUIRE(done.takeFirst());
    REQUIRE(done.takeFirst());
    const auto launched = read(dir.filePath("launched")).split('\n');
    REQUIRE(launched.contains("--library-host=61"));
    REQUIRE_EQ(launched.count("--mode=2560x1440x60"), 1);
    REQUIRE_EQ(launched.count("--launch"), 1);
    if (worker) REQUIRE(!worker->failed());
  }

public:
  void exercise() {
    const bool isolated = qEnvironmentVariable("TEST_SCENE") == "worker";
    const bool migrated = qEnvironmentVariable("GAMEPAD_UI") == "1";
    const bool restart = qEnvironmentVariable("TEST_PHASE") == "reopen";
    const auto phase = qEnvironmentVariable("TEST_PHASE");
    const auto lifecycleTest = phase == "cancel" || phase == "mismatch" || phase == "lifecycle";
    const QDir dir(QCoreApplication::applicationDirPath());
    const QDir core(dir.filePath("core-plugins"));
    const auto id = StreamingQt::launcherBindingId(core);
    const bool real = qEnvironmentVariable("REAL_TEST_PROVIDER") == "1";
    const QString ep = real ? "demo:7" : "192.0.2.4";
    REQUIRE(!id.isEmpty());
    if (lifecycleTest) {
      // Refuse to initialize the scene or write preferences without a
      // disposable profile and private loopback-only test network.
      const auto home = dir.filePath(qEnvironmentVariable("TEST_SCENE") + "-" + phase);
#ifdef Q_OS_WIN
      REQUIRE_EQ(home, qEnvironmentVariable("HOME"));
#else
      REQUIRE_EQ(home, QDir::homePath());
      REQUIRE_EQ(qEnvironmentVariable("XDG_CONFIG_HOME"), home + "/config");
      REQUIRE_EQ(qEnvironmentVariable("XDG_DATA_HOME"), home + "/data");
      REQUIRE_EQ(qEnvironmentVariable("XDG_CACHE_HOME"), home + "/cache");
      REQUIRE_EQ(qEnvironmentVariable("PRIVATE_WAKE_TEST"), "1");
      REQUIRE_EQ(QGuiApplication::platformName(), "offscreen");
      const auto interfaces = QNetworkInterface::allInterfaces();
      REQUIRE_EQ(interfaces.size(), 1);
      REQUIRE(interfaces.first().flags().testFlag(QNetworkInterface::IsLoopBack));
#endif
    }
#ifdef Q_OS_WIN
    REQUIRE_EQ(QGuiApplication::platformName(), "offscreen");
    const bool editor = phase == "editor" || phase == "editor-reopen";
    REQUIRE(!editor || (isolated && id == "core.launcher-ui.edit-test" && dir.exists("../portable.dat")));
    REQUIRE(!real && !migrated && (editor || lifecycleTest || phase == "routes" || phase == "hotplug" ||
                                    phase == "save" || phase == "reopen" || phase == "interrupt"));
    const auto profile = qEnvironmentVariable("TSUKI_BRIDGE_FIXTURE");
    REQUIRE(!profile.isEmpty() && QDir(profile).exists() && QDir(profile).absolutePath() == profile);
    REQUIRE_EQ(QFileInfo(profile).absolutePath(), dir.absolutePath());
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, profile);
    QSettings::setPath(QSettings::IniFormat, QSettings::SystemScope, profile);
    REQUIRE(QSettings().fileName().startsWith(profile + '/'));
    WireFixture::companion = editor ? launcherBackendPath() : dir.filePath("mock-companion.exe");
    const auto helper = WireFixture::companion;
#else
    const auto helper = launcherBackendPath();
#endif
    Client client(helper);
    if (phase == "view") {
      const auto home = dir.filePath(qEnvironmentVariable("TEST_SCENE"));
      REQUIRE(real && dir.exists("portable.dat") && dir.exists("view.worker"));
      REQUIRE_EQ(home, QDir::homePath());
      REQUIRE_EQ(qEnvironmentVariable("XDG_CONFIG_HOME"), home + "/config");
      REQUIRE_EQ(qEnvironmentVariable("XDG_DATA_HOME"), home + "/data");
      REQUIRE_EQ(QGuiApplication::platformName(), "offscreen");
      REQUIRE(client.configureLibraryView({dir.filePath("review.json"),
              QString::fromLatin1(read(dir.filePath("receipt"))), "and", dir.filePath("second/review.json"),
              QString::fromLatin1(read(dir.filePath("second/receipt"))), ep, "61", "43", "42", "44"}));
    }
    const bool presentation = phase == "controller-fullscreen" || phase == "controller-windowed";
    if (presentation) {
      REQUIRE_EQ(id, "core.launcher-ui");
      REQUIRE_EQ(QGuiApplication::platformName(), "offscreen");
      REQUIRE_EQ(QDir::homePath(), dir.filePath(qEnvironmentVariable("TEST_SCENE")));
      if (phase == "controller-windowed") {
        Isolated::DisplaySettings display;
        display.load(id);
        display.update({{"controllerFullscreen", false}});
        display.flush();
        QSettings().setValue("launcher/v1/controllerFullscreen", false);
      }
    } else {
      if (!restart) client.rememberPc(ep, "Sample PC");
      REQUIRE(client.savedPcs().contains(ep));
    }
    const auto preset = [&] { return client.videoProfile(ep).value("kbps").toInt(); };
    if (!migrated) REQUIRE_EQ(preset(), restart ? 20000 : 0);
    client.setAutoDiscovery(false);
    client.setReducedMotion(true);
    if (lifecycleTest) {
      QSettings settings;
      settings.setValue("endpoint", ep);
      settings.setValue("lastLibraryEndpoint", ep);
      settings.setValue("lastLibraryId", "61");
      settings.setValue("library/v1/61/recent", QStringList{"42"});
      settings.setValue("library/v1/61/selected", "43");
      settings.setValue("pcInfo/" + ep, QVariantMap{{"mac", "02:12:34:56:78:9a"}});
    }
    QString status;
    QString connectivity;
    StreamingQt::Artwork artwork(helper);
    QNetworkAccessManager net;
    LauncherUpdates updates(net, {}, QStringLiteral(TSUKI_VERSION), {}, [](const QUrl &) { return false; });
    StreamingQt::Discovery discovery(helper);
    QQmlApplicationEngine engine;
    QObject::connect(&client, &Client::availability, &engine,
                     [&](QString, QString state, QString) { status = state; });
    QObject::connect(&client, &Client::connectivityResult, &engine,
                     [&](QString text) { connectivity = text; });
    QList<bool> done;
    QObject::connect(&client, &Client::done, &engine, [&](bool ok) { done.append(ok); });
    if (qEnvironmentVariableIsSet("TEST_SCENE_TRACE")) {
      QObject::connect(client.actions(), &StreamingQt::LauncherActions::finished, &engine,
                       [](const QString &action, bool ok, const QVariantMap &) {
        std::fprintf(stderr, "Linked action %s ok=%d\n", qPrintable(action), ok);
      });
      QObject::connect(&client, &Client::availability, &engine, [](QString, QString state, QString) {
        std::fprintf(stderr, "Test PC status %s\n", qPrintable(state));
      });
    }
    std::unique_ptr<Isolated::SceneWindow> scene;
    std::unique_ptr<Isolated::Confirmation> prompt;
    std::unique_ptr<LauncherBroker> broker;
    if (isolated) {
      scene = std::make_unique<Isolated::SceneWindow>(client, discovery, false);
      worker = scene.get();
      REQUIRE(scene->open(core, id));
      scene->present();
      window = worker;
    } else {
      const auto ui = StreamingQt::loadLauncherUi(core);
      REQUIRE(!ui.scene.isEmpty());
      engine.rootContext()->setContextProperty("backend", &client);
      engine.rootContext()->setContextProperty("discovery", &discovery);
      engine.rootContext()->setContextProperty("artwork", &artwork);
      auto *preferences = new LauncherPreferences(engine, id);
      preferences->setParent(&engine);
      engine.setInitialProperties({{"cliRequest", QVariantMap{}},
                                   {"launcherPreferences", QVariant::fromValue(preferences)},
                                   {"launcherUpdates", QVariant::fromValue(&updates)}});
      engine.load(ui.scene);
      REQUIRE(!engine.rootObjects().isEmpty());
      window = qobject_cast<QWindow *>(engine.rootObjects().first());
      REQUIRE(window);
      prompt = std::make_unique<Isolated::Confirmation>(window);
      broker = std::make_unique<LauncherBroker>(client, *prompt, [&](const QJsonObject &m) {
        client.actions()->receive(m);
      }, [] { return true; });
      client.actions()->setTransport([&](const QJsonObject &m) { broker->handle(m); });
      window->requestActivate();
    }
    if (presentation) {
      WAIT_FOR(window->isActive());
      WAIT_FOR_EQ(window->visibility(), QWindow::Windowed);
      // No button gesture precedes connection. An explicit exit must stick
      // through a disconnect and a new attachment in the same session.
      const bool automatic = phase == "controller-fullscreen";
      REQUIRE(window->setProperty("gamepadConnected", true));
      WAIT_FOR_EQ(window->visibility(), automatic ? QWindow::FullScreen : QWindow::Windowed);
      buttons({"up", "left", "south"});
      WAIT_FOR_EQ(window->visibility(), automatic ? QWindow::Windowed : QWindow::FullScreen);
      REQUIRE(window->setProperty("gamepadConnected", false));
      REQUIRE(window->setProperty("gamepadConnected", true));
      spin(200);
      REQUIRE_EQ(window->visibility(), automatic ? QWindow::Windowed : QWindow::FullScreen);
      keyClick(window, Qt::Key_F11);
      WAIT_FOR_EQ(window->visibility(), automatic ? QWindow::FullScreen : QWindow::Windowed);
      buttons({"south"});
      WAIT_FOR_EQ(window->visibility(), automatic ? QWindow::Windowed : QWindow::FullScreen);
      REQUIRE(!worker || !worker->failed());
      return;
    }
    const auto checkNetwork = [&] {
      REQUIRE_EQ(connectivity, "Test infrastructure unreachable; the result is inconclusive.");
      if (!qEnvironmentVariableIsEmpty("PRIVATE_CONNECTIVITY_TEST"))
        std::puts("Verified Tsuki's offline test-network result from its real companion");
    };
    if (qEnvironmentVariable("TEST_PHASE").startsWith("editor")) {
      sceneSettings(client, id, qEnvironmentVariable("TEST_PHASE") == "editor-reopen");
      return;
    }
    if (qEnvironmentVariable("TEST_PHASE") == "routes") {
      routes(client, ep, done, status);
      return;
    }
    if (lifecycleTest) {
      lifecycle(client, discovery, ep, done, status, phase);
      return;
    }
    if (qEnvironmentVariable("TEST_PHASE") == "hotplug") {
      hotplug(client, dir, status, migrated);
      return;
    }
    if (phase == "view") {
      projection(client, dir, done);
      return;
    }
    if (real) {
      realSession(client, ep, done, status, restart, migrated);
      return;
    }
    if (migrated) {
      gamepad(client, dir, ep, done, status, restart);
      if (!restart) checkNetwork();
      return;
    }
    if (qEnvironmentVariable("TEST_PHASE") == "interrupt") {
      REQUIRE(worker);
      WAIT_FOR(window->isActive());
      button("south");
      WAIT_FOR(confirmation());
      WAIT_FOR(worker->failed());
      REQUIRE(!confirmation());
      REQUIRE_EQ(preset(), 0);
      REQUIRE(client.videoProfile("192.0.2.253").isEmpty());
      std::puts("PASS unknown PC denied, worker exit revoked the open approval without changing either profile");
      return;
    }
    if (!restart) {
      choose(2);
      REQUIRE(!confirmation());
      WAIT_FOR_EQ(preset(), 20000);
    }
    choose(0);
    WAIT_FOR_EQ(done.size(), 1);
    REQUIRE(done.takeFirst());
    REQUIRE_EQ(client.libraryIdentity(), "61");
    // The scene asks for its current game snapshot on receipt of done().
    spin(150);
    if (!restart) {
      choose(3);
    }
    WAIT_FOR_EQ(client.gamePatch(ep, "42")["video"].toObject()["fps"].toInt(), 90);
    REQUIRE_EQ(client.videoProfile(ep)["fps"].toInt(), 60);
    if (!restart) {
      choose(8); // two independent, identical controllers
      WAIT_FOR(dir.exists("listed"));
      spin(150);
      choose(9);
      WAIT_FOR_EQ(read(dir.filePath("layout")), QByteArray("B+,A+"));
      spin(150);
      choose(10);
      WAIT_FOR_EQ(read(dir.filePath("layout")), QByteArray("B-,A+"));
      spin(150);
      choose(7); // public test-network command, controlled companion
      if (isolated) approve();
      WAIT_FOR_EQ(done.size(), 1);
      REQUIRE(done.takeFirst());
      REQUIRE_EQ(read(dir.filePath("tested")), ep.toLatin1());
      checkNetwork();
      choose(6);
      wake();
    }
    choose(5);
    WAIT_FOR_EQ(done.size(), 1);
    REQUIRE(done.takeFirst());
    const auto launched = read(dir.filePath("launched")).split('\n');
    REQUIRE(launched.contains("--library-host=61"));
    REQUIRE_EQ(launched.count("--mode=1920x1080x90"), 1);
    REQUIRE_EQ(launched.count("--bitrate=20000"), 1);
    REQUIRE_EQ(launched.count("--launch"), 1);
    if (worker) REQUIRE(!worker->failed());
  }
};

int main(int argc, char **argv) {
  QCoreApplication::setOrganizationName("Example");
  QCoreApplication::setApplicationName("LauncherTests");
  if (argc >= 2 && QByteArray(argv[1]) == "--isolated-scene") return Isolated::runWorker(argc, argv);
  if (qEnvironmentVariableIsEmpty("TEST_PHASE")) return 2;
  QGuiApplication app(argc, argv);
  LauncherActionTest test;
  test.exercise();
  return 0;
}
