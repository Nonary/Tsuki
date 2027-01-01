// Build runtime/Cargo.toml --lib --no-run and set STREAMING_VIEWER_TEST_RUNTIME
// to the emitted libtest executable. The Qt host owns every answer. The library
// is synthetic, and neither the playback process nor this test opens a socket.
#include "../clientbridge.h"
#include "../viewerhost.h"
#include <QScopeGuard>
#include <QtTest>
#include <cstdio>

using namespace StreamingQt;

class ViewerWorkerTest : public QObject {
  Q_OBJECT
  const QString endpoint = "192.0.2.4";
  const QString game = "3";

  void library(Client &client) {
    QSignalSpy done(&client, &ClientBridge::done);
    QVERIFY(client.run("ui-library-v3", endpoint, {}));
    QVERIFY(done.wait(10000));
    QVERIFY(done.takeFirst().at(0).toBool());
    QVERIFY(client.currentGame(endpoint, game));
  }

private slots:
  void isolatedPlayback() {
    const auto runtime = qEnvironmentVariable("STREAMING_VIEWER_TEST_RUNTIME");
    QVERIFY2(QFileInfo(runtime).isFile(), "Provide the SDK runtime libtest binary");
    const QString playback = "plugins::native::external::viewertest::bridge::qt_confirmed_worker_playback";
    QTemporaryDir profile;
    QVERIFY(profile.isValid());
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, profile.path());
    QSettings::setPath(QSettings::IniFormat, QSettings::SystemScope, profile.path());
    QVERIFY(QDir::fromNativeSeparators(QSettings().fileName()).startsWith(profile.path() + '/'));
    Client client(qApp->applicationFilePath());
    library(client);
    QVERIFY(client.gamePatch(endpoint, game).isEmpty());
    const QJsonObject stats{{"video", QJsonObject{{"stats", true}}}};

    // Compare each prompt with the digest of the compiled test image, its
    // requested read scopes, and the one effect under consideration.
    struct Review {
      QString provider;
      QStringList required;
      bool allow;
    };
    const QList<Review> decisions{
      {"beacon", {"share a text row", "receive confirmed selections"}, true},
      {"palette", {"read menu labels", "request confirmation for menu selections"}, true},
      {"palette", {"Send one selection from the menu", "Toggle dot"}, false},
      {"palette", {"Send one selection from the menu", "Toggle dot"}, true},
      {"controls", {"read graph visibility", "change graph visibility", "video-filter/1 / brightness"}, true},
      {"meter", {"read graph visibility", "audio buffer measurements", "frame pacing measurements"}, true},
      {"controls", {"Game 3 on 192.0.2.4", "stats = on", "Save these game settings?"}, false},
      {"controls", {"Game 3 on 192.0.2.4", "stats = on", "Save these game settings?"}, true},
      {"controls", {"Save and apply brightness = 112 in core.video-filter.meter?"}, false},
      {"controls", {"Save and apply brightness = 112 in core.video-filter.meter?"}, true},
    };
    QHash<QString, QString> images;
    auto source = [&](const QString &provider) {
      return QString("core.session-hooks.%1 (image %2)").arg(provider, images.value(provider).left(16));
    };
    Isolated::Confirmation dialog(nullptr);
    int reviewed = 0, saved = 0;
    ViewerHost host;
    host.ask = [&](const QString &text, ViewerHost::Decision reply) {
      QVERIFY(reviewed < decisions.size());
      const auto decision = decisions.at(reviewed++);
      QCOMPARE(images.size(), 4);
      QVERIFY2(text.startsWith("Request from " + source(decision.provider) + "\n"), qPrintable(text));
      for (const auto &fragment : decision.required)
        QVERIFY2(text.contains(fragment), qPrintable(text));
      if (text.contains("Send one selection from the menu"))
        QVERIFY(text.contains("Send one selection from the menu to " + source("beacon") + "?"));
      if (text.contains("Save these game settings?"))
        QVERIFY(client.gamePatch(endpoint, game).isEmpty());
      QVERIFY(!dialog.busy());
      dialog.askViewer(text, std::move(reply));
      QVERIFY(dialog.busy() && dialog.isVisible());
      qInfo().noquote() << (decision.allow ? "allow" : "deny") << text;
      if (decision.allow) QTest::keyClick(&dialog, Qt::Key_Right);
      QTest::keyClick(&dialog, Qt::Key_Return);
      QVERIFY(!dialog.busy() && !dialog.isVisible());
    };
    host.dismiss = [&]{ dialog.dismiss(); };
    host.save = [&](const QString &ep, const QString &app, const QJsonObject &patch) {
      if (ep != endpoint || app != game || patch != stats || reviewed != 8 || saved++) return false;
      const auto next = StreamSettings::merged(client.gamePatch(ep, app), patch);
      return client.saveStreamPatch(ep, next, app) && client.gamePatch(ep, app) == stats;
    };

    ViewerFollowup target, next;
    target.endpoint = endpoint;
    target.app = game;
    target.resume = {game, "--resume", "--bitrate=20000"};
    ViewerSession session;
    session.start(target);
    QList<QByteArray> effects;
    QProcess child;
    auto lines = [&] {
      while (child.canReadLine()) {
        const auto line = child.readLine().trimmed();
        if (line.startsWith("ui-viewer-")) {
          session.receive(line, host, child, next);
        } else if (line.startsWith("test-image ")) {
          const auto parts = line.split(' ');
          QCOMPARE(parts.size(), 3);
          QCOMPARE(parts[2].size(), 64);
          QVERIFY(!images.contains(parts[1]));
          images.insert(parts[1], parts[2]);
        } else if (line.startsWith("test-effects ")) {
          effects.append(line);
          qInfo().noquote() << line;
        }
      }
    };
    connect(&child, &QProcess::readyReadStandardOutput, &child, lines);
    connect(&child, &QProcess::started, &child, [&]{ session.connected(child); });
    child.start(runtime, {"--ignored", "--exact", playback, "--test-threads=1", "--nocapture"});
    QVERIFY(child.waitForStarted(10000));
    QTRY_VERIFY_WITH_TIMEOUT(child.state() == QProcess::NotRunning, 60000);
    lines();
    session.stop(host, child);
    if (child.exitCode() != 0) qWarning().noquote() << child.readAllStandardError().right(4096);
    QCOMPARE(child.exitStatus(), QProcess::NormalExit);
    QCOMPARE(child.exitCode(), 0);
    QCOMPARE(reviewed, decisions.size());
    QCOMPARE(saved, 1);
    QVERIFY(!next.live());
    QCOMPARE(effects.size(), 2);
    QCOMPARE(effects[0], "test-effects menu denied=75+21 approved=0+0 graph=false");
    QCOMPARE(effects[1], "test-effects graph denied=blank approved=7+5+11 menu=off keyboard=on brightness=205,112");

    Client fresh(qApp->applicationFilePath());
    library(fresh);
    QCOMPARE(fresh.gamePatch(endpoint, game), stats);
    QStringList args{game, "--launch", "--bitrate=20000"};
    QVERIFY(fresh.prepareStream(endpoint, args));
    QVERIFY(args.contains("--stats") && args.contains("--bitrate=20000"));
    qInfo("Fresh Tsuki client restored --stats from the temporary per-game profile");
  }

  void timing_data() {
    QTest::addColumn<QByteArray>("scenario");
    for (const auto *name : {"timing-on", "timing-off", "timing-deny",
                             "timing-cancel", "timing-stale", "timing-replaced"})
      QTest::newRow(name) << QByteArray(name);
  }

  void timing() {
    QFETCH(QByteArray, scenario);
    const bool active = scenario == "timing-off";
    const bool cancelled = scenario == "timing-cancel", stale = scenario == "timing-stale";
    const bool replaced = scenario == "timing-replaced", denied = scenario == "timing-deny";
    const bool saved = !cancelled && !denied && !stale, resumed = saved && !replaced;
    QTemporaryDir profile;
    QVERIFY(profile.isValid());
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, profile.path());
    QSettings::setPath(QSettings::IniFormat, QSettings::SystemScope, profile.path());
    QVERIFY(QDir::fromNativeSeparators(QSettings().fileName()).startsWith(profile.path() + '/'));

    // Use the same three objects and wiring as the launcher. Stream opens
    // the SDK fixture on its original private pipe, then records any resume.
    Isolated::Confirmation prompt(nullptr);
    Isolated::StreamControls controls;
    Client client(qApp->applicationFilePath());
    Isolated::installViewer(client, prompt, controls);
    library(client);
    const QString on = "1,7ms,9975,120,750,1", off = "0,7ms,9975,120,750,1";
    const QString changed = "0,12ms,9975,120,750,1";
    QJsonObject expected{{"vrr", active ? on : off}, {"video", QJsonObject{{"stats", true}}}};
    QVERIFY(client.saveStreamPatch(endpoint, expected, game));
    QSignalSpy completed(&client, &ClientBridge::done);
    QSignalSpy streams(&client, &ClientBridge::streamConnected);
    QByteArray effects;
    connect(&client, &ClientBridge::videoOutput, &client,
            [&](const QByteArray &, const QByteArray &bytes) {
      QVERIFY(!bytes.contains("ui-viewer-"));
      if (bytes.startsWith("test-effects ")) effects += bytes;
    });
    QFile trace(profile.filePath("calls"));
    qputenv("STREAMING_VIEWER_TEST_TRACE", trace.fileName().toUtf8());
    qputenv("STREAMING_VIEWER_TEST_CASE", scenario);
    auto restore = qScopeGuard([] {
      qunsetenv("STREAMING_VIEWER_TEST_TRACE");
      qunsetenv("STREAMING_VIEWER_TEST_CASE");
    });
    QVERIFY(client.run("stream", endpoint,
                       {game, "--resume", "--bitrate=20000", "--vrr=0", "--repair-tolerance-us=500",
                        "--presentation=borderless,1,1"}));
    QTRY_VERIFY_WITH_TIMEOUT(controls.isVisible() && controls.isActive(), 10000);
    if (!cancelled) QTest::keyClick(&controls, active ? Qt::Key_Left : Qt::Key_Right);
    QTest::keyClick(&controls, cancelled ? Qt::Key_Escape : Qt::Key_Return);
    QVERIFY(!controls.isVisible());
    if (!cancelled) {
      QTRY_VERIFY(prompt.busy() && prompt.isActive());
      if (stale) {
        expected["vrr"] = changed;
        QVERIFY(client.saveStreamPatch(endpoint, expected, game));
      }
      if (!denied) QTest::keyClick(&prompt, Qt::Key_Right);
      QTest::keyClick(&prompt, Qt::Key_Return);
    }
    QVERIFY(!prompt.busy());
    QTRY_COMPARE_WITH_TIMEOUT(completed.count(), 1, 20000);
    QCOMPARE(completed.first().first().toBool(), !replaced);
    QCOMPARE(streams.count(), 1 + int(resumed));
    QVERIFY(effects.contains(saved ? "controls closed=true" : "controls closed=false"));
    if (saved) expected["vrr"] = active ? off : on;
    QCOMPARE(client.gamePatch(endpoint, game), expected);
    QVERIFY(trace.open(QFile::ReadOnly));
    const auto calls = trace.readAll();
    QCOMPARE(calls.count("ui-library-v3 "), int(saved));
    QCOMPARE(calls.count("ui-quit-session-v1 "), 0);
    QCOMPARE(calls.count("stream "), 1 + int(resumed));
    QCOMPARE(calls.count("--stats"), 1 + int(resumed));
    if (resumed) {
      QCOMPARE(calls.count("--vrr=0 "), 1);
      QCOMPARE(calls.count("--vrr=" + on.toUtf8() + " "), 1);
      QCOMPARE(calls.count("--repair-tolerance-us=750 "), 1);
      QCOMPARE(calls.count("--repair-tolerance-us=500 "), 1);
    }
  }

  void sessionCommands_data() {
    QTest::addColumn<QByteArray>("scenario");
    for (const auto *name : {"access-deny", "disconnect-deny", "disconnect-allow",
                             "end-deny", "end-allow", "end-replaced",
                             "reconnect-deny", "reconnect-allow"})
      QTest::newRow(name) << QByteArray(name);
  }

  void sessionCommands() {
    QFETCH(QByteArray, scenario);
    const auto op = scenario.split('-').first();
    const bool access = op != "access", allow = !scenario.endsWith("-deny");
    const bool resume = allow && op == "reconnect";
    const bool replaced = scenario == "end-replaced";
    const bool quit = allow && op == "end" && !replaced;
    const auto program = qApp->applicationFilePath();
    const QJsonObject expected{{"video", QJsonObject{{"kbps", 23500}}}};
    QTemporaryDir profile;
    QVERIFY(profile.isValid());
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, profile.path());
    QSettings::setPath(QSettings::IniFormat, QSettings::SystemScope, profile.path());
    QVERIFY(QDir::fromNativeSeparators(QSettings().fileName()).startsWith(profile.path() + '/'));
    Client prefs(program);
    library(prefs);
    QVERIFY(prefs.gamePatch(endpoint, game).isEmpty());
    QFile trace(profile.filePath("calls"));
    qputenv("STREAMING_VIEWER_TEST_TRACE", trace.fileName().toUtf8());
    qputenv("STREAMING_VIEWER_TEST_CASE", scenario);
    // Use the actual SDK continuation and library revalidation. Tsuki owns
    // the reviewed game preference. No stream logger or live host is used.
    Isolated::Confirmation prompt(nullptr);
    QString digest;
    QByteArray effects, errors;
    int reviews = 0, saves = 0;
    ClientBridge bridge(program, profile.path());
    bridge.installViewerHost({
      [&](const QString &text, ViewerHost::Decision reply) {
        QCOMPARE(digest.size(), 64);
        QVERIFY(text.startsWith("Request from core.session-hooks.pilot (image " + digest.left(16) + ")\n"));
        const bool grant = ++reviews == 1;
        if (grant) {
          QVERIFY(text.contains("read requested bitrate, V-Sync and VRR mode"));
          QVERIFY(text.contains("any controller's Start+Y"));
          QVERIFY(text.contains("D-pad, stick, A and B actions while focused"));
          QVERIFY(text.contains("Menu focus pauses game input from all controllers."));
          QVERIFY(text.contains("Start+Y goes back."));
        } else {
          QCOMPARE(reviews, 2);
          QVERIFY(access);
          if (op == "disconnect") {
            QVERIFY(text.contains("keep running"));
          } else {
            QVERIFY(text.contains("Game 3 on 192.0.2.4"));
            if (op == "end") QVERIFY(text.contains("end the game on the remote PC"));
            if (op == "reconnect")
              QVERIFY(text.contains("kbps = 23500") && text.contains("reconnect to the same game"));
          }
        }
        QVERIFY(!prompt.busy());
        prompt.askViewer(text, std::move(reply));
        QVERIFY(prompt.busy() && prompt.isVisible());
        const bool yes = grant ? access : allow;
        qInfo().noquote() << (yes ? "allow" : "deny") << text;
        if (yes) QTest::keyClick(&prompt, Qt::Key_Right);
        QTest::keyClick(&prompt, Qt::Key_Return);
        QVERIFY(!prompt.busy() && !prompt.isVisible());
      },
      [&]{ prompt.dismiss(); },
      [&](const QString &ep, const QString &id, const QJsonObject &patch) {
        if (!resume || ep != endpoint || id != game || patch != expected || saves++) return false;
        return prefs.saveStreamPatch(ep, patch, id);
      }});
    connect(&bridge, &ClientBridge::videoOutput, &bridge, [&](const QByteArray &channel, const QByteArray &bytes) {
      QVERIFY(!bytes.contains("ui-viewer-"));
      if (channel != "stdout") errors += bytes;
      else if (bytes.startsWith("test-image pilot ")) digest = QString::fromLatin1(bytes.trimmed().mid(17));
      else if (bytes.startsWith("test-effects ")) {
        effects += bytes;
        qInfo().noquote() << bytes.trimmed();
      }
    });
    QSignalSpy completed(&bridge, &ClientBridge::done);
    QSignalSpy streams(&bridge, &ClientBridge::streamConnected);
    QVERIFY(bridge.run("ui-library-v3", endpoint, {}));
    QVERIFY(completed.wait(10000));
    QVERIFY(completed.takeFirst().first().toBool());
    QVERIFY(bridge.run("stream", endpoint, {game, "--resume", "--bitrate=20000"}));
    const bool finished = completed.wait(30000);
    qunsetenv("STREAMING_VIEWER_TEST_TRACE");
    qunsetenv("STREAMING_VIEWER_TEST_CASE");
    if (!finished || effects.isEmpty()) qWarning().noquote() << errors.right(4096);
    QVERIFY(finished);
    QCOMPARE(completed.takeFirst().first().toBool(), !replaced);
    QCOMPARE(streams.count(), resume ? 2 : 1);
    QCOMPARE(reviews, access ? 2 : 1);
    QCOMPARE(saves, resume ? 1 : 0);
    QVERIFY(trace.open(QFile::ReadOnly));
    const auto calls = trace.readAll();
    QCOMPARE(calls.count("ui-library-v3 "), 1 + int(resume || quit || replaced));
    QCOMPARE(calls.count("stream "), 1 + int(resume));
    QCOMPARE(calls.count("ui-quit-session-v1 "), int(quit));
    if (access) {
      QVERIFY(effects.contains("stream.read=allow kbps=20000 vsync=true vrr=true navigation.menu=allow wrong-image=ignored"));
      QVERIFY(effects.contains("stream." + op + (allow ? "=allow pipe=closed capture=0" : "=deny pipe=live pixels=unchanged")));
    } else {
      QVERIFY(effects.contains("stream.read=deny navigation.menu=deny capture=0 pixels=blank"));
    }
    Client fresh(program);
    library(fresh);
    QCOMPARE(fresh.gamePatch(endpoint, game), resume ? expected : QJsonObject{});
    QStringList args{game, "--resume", "--bitrate=20000"};
    QVERIFY(fresh.prepareStream(endpoint, args));
    QCOMPARE(args.contains("--bitrate=23500"), resume);
    QCOMPARE(args.contains("--bitrate=20000"), !resume);
    qInfo().noquote() << scenario << "starts" << streams.count() << "confirmed quit calls"
                      << calls.count("ui-quit-session-v1 ") << "profile" << args.last();
  }
};

// A local synthetic endpoint for ClientBridge. Only its first stream delegates
// to the Rust playback fixture, with both private pipes inherited unchanged.
static int sessionEndpoint(const QStringList &args) {
  const auto scenario = qgetenv("STREAMING_VIEWER_TEST_CASE");
  QFile trace(qEnvironmentVariable("STREAMING_VIEWER_TEST_TRACE"));
  if (args.value(1) != "192.0.2.4" || !trace.open(QFile::ReadWrite | QFile::Append) ||
      !trace.seek(0)) return 20;
  const bool refresh = trace.readAll().contains("stream ");
  trace.write(args.join(' ').toUtf8() + '\n');
  trace.close();
  if (args.first() == "ui-library-v3") {
    const QByteArray stamp(64, refresh && (scenario == "end-replaced" || scenario == "timing-replaced") ? 'b' : 'a');
    std::puts(("host 61 5043 0\nmeta 3 47984 1 0    \nrun " + stamp + "\n3 1 41").constData());
    return 0;
  }
  if (args.first() == "ui-quit-session-v1")
    return refresh && args.mid(1) == QStringList{"192.0.2.4", "3", "61"} ? 0 : 21;
  if (args.first() != "stream" || args.value(2) != "3" || args.value(3) != "--resume" ||
      !args.contains("--launcher-pipe") || !args.contains("--library-host=61")) return 22;
  const bool timing = scenario.startsWith("timing-");
  if (refresh) {
    std::puts("live media connection started");
    if (timing) return args.contains("--bitrate=20000") && args.contains("--stats") ? 0 : 26;
    return args.contains("--bitrate=23500") && !args.contains("--bitrate=20000") ? 0 : 23;
  }
  if (!args.contains("--bitrate=20000")) return 24;
  QProcess playback;
  playback.setProcessChannelMode(QProcess::ForwardedChannels);
  playback.setInputChannelMode(QProcess::ForwardedInputChannel);
  const auto test = timing ? "viewer::controls::tests::qt_launcher_timing"
                           : "plugins::native::external::viewertest::bridge::lifecycle::qt_worker_session_commands";
  playback.start(qEnvironmentVariable("STREAMING_VIEWER_TEST_RUNTIME"),
    {"--ignored", "--exact", test,
     "--test-threads=1", "--nocapture"});
  if (!playback.waitForStarted(5000) || !playback.waitForFinished(23000) ||
      playback.exitStatus() != QProcess::NormalExit) return 25;
  return playback.exitCode();
}

int main(int argc, char **argv) {
  if (argc > 1 && !qgetenv("STREAMING_VIEWER_TEST_TRACE").isEmpty() &&
      (QByteArray(argv[1]) == "ui-library-v3" || QByteArray(argv[1]) == "stream" ||
       QByteArray(argv[1]) == "ui-quit-session-v1")) {
    QCoreApplication app(argc, argv);
    return sessionEndpoint(app.arguments().mid(1));
  }
  if (argc > 1 && QByteArray(argv[1]) == "ui-library-v3") {
    // Provide one synthetic paired library via ClientBridge's normal parser.
    std::puts("host 61 5043 0\nmeta 3 47984 1 0    \nrun aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n3 1 41");
    return 0;
  }
  qputenv("QT_QPA_PLATFORM", "offscreen");
  QGuiApplication app(argc, argv);
  app.setQuitOnLastWindowClosed(false);
  app.setOrganizationName("viewer-worker-test");
  app.setApplicationName("viewer-worker-test");
  QStandardPaths::setTestModeEnabled(true);
  ViewerWorkerTest test;
  return QTest::qExec(&test, argc, argv);
}

#include "test_viewer_worker.moc"
