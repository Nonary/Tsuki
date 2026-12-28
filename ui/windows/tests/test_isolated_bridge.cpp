// Run with QT_QPA_PLATFORM=offscreen. All companion activity stays in a
// disposable profile and talks to this fixture, never to a real host.
#include "../isolated/hostbridge.h"
#include "../isolated/display.h"
#include "test_isolated_workerbridge.h"
#include <QTemporaryDir>
#include <QtTest>

class IsolatedBridgeTest : public QObject {
  Q_OBJECT
  QTemporaryDir root;
  QString path;
  const QString ep = "192.0.2.4";
  QList<QJsonObject> replies;
  QWindow *confirmation() {
    auto *win = QGuiApplication::focusWindow();
    return win && win->isVisible() && win->objectName() == "isolatedLauncherConfirmation" ? win : nullptr;
  }
  void allow() {
    QTRY_VERIFY(confirmation());
    QTest::keyClick(confirmation(), Qt::Key_Right);
    QTest::keyClick(confirmation(), Qt::Key_Return);
  }
  QJsonObject run(QString cmd, QStringList args = {}) const {
    return {{"op", "run"}, {"ep", ep}, {"cmd", cmd}, {"args", QJsonArray::fromStringList(args)}};
  }
  QJsonObject last(const QString &op) const {
    for (auto it = replies.crbegin(); it != replies.crend(); ++it)
      if (it->value("op") == op) return *it;
    return {};
  }

private slots:
  void initTestCase() {
    QVERIFY(root.isValid());
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, root.path());
    qputenv("XDG_DATA_HOME", root.path().toUtf8());
    qputenv("XDG_CACHE_HOME", root.path().toUtf8());
    path = root.filePath("mock-companion");
    QFile helper(path);
    QVERIFY(helper.open(QIODevice::WriteOnly));
    helper.write(R"SH(#!/bin/sh
case "$1" in
  plugins) exit 1;;
  ui-status-v1) echo 'paired 61';;
  ui-library-v3)
    printf 'host 61 5043 1\nmeta 0 48084 1 0     1\n42 0 41\n';;
  ui-pair-v1)
    echo 'Enter PIN 1234 on the verified host now' >&2
    read -r _;;
  stream)
    printf '%s\n' "$@" > "$0.args"
    echo "live media connection started";;
  *) exit 1;;
esac
)SH");
    helper.close();
    QVERIFY(
        helper.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner));
  }
  void init() { replies.clear(); }
  void workerBridge() { QVERIFY(testIsolatedWorkerBridge()); }
  void displayPreferencesArePrivate() {
    const auto hostKeys = QSettings().allKeys();
    Isolated::DisplaySettings first;
    first.load("core.launcher-ui.first");
    first.update({{"size", 120}, {"reducedMotion", true}, {"language", "en"},
                  {"sandboxCorePlugins", false}, {"pluginGuestAdmin", true},
                  {"settingsPath", "../launcher/v1"}, {"pairingPin", "secret"}});
    first.flush();
    Isolated::DisplaySettings same, second, invalid;
    same.load("core.launcher-ui.first");
    second.load("core.launcher-ui.second");
    invalid.load("core.launcher-ui.first/../launcher");
    invalid.update({{"size", 80}});
    invalid.flush();
    const QJsonObject expected{{"size",120}, {"reducedMotion",true}, {"language","en"}};
    QCOMPARE(same.values(), expected);
    QVERIFY(second.values().isEmpty());
    QVERIFY(invalid.values().isEmpty());
    second.update({{"size", 10000}, {"language","../path"}, {"reducedMotion", "yes"}});
    second.flush();
    QVERIFY(second.values().isEmpty());
    QCOMPARE(QSettings().allKeys().size(), hostKeys.size() + 1);
    QVERIFY(!QSettings().contains("launcher/v1/sandboxCorePlugins"));
  }
  void options() {
    QVERIFY(Isolated::playbackOptions({"--mode=1920x1080x60", "--desktop=0,1,0,2,1", "--pad=0,1,0,1",
                                       "--profile=hevc10-444-hdr", "--vrr=1,8ms,9950,120,500,1",
                                       "--decoder=hardware", "--presentation=borderless,1,0",
                                       "--bitrate=20000", "--channels=2", "--stats"},
                                      false));
    for (auto s : {"--trace-dir=/tmp", "--launcher-pipe", "--desktop=1,0,0,7,1", "--profile=av1\n",
                   "--vrr=,", "--invocation=ff", "--launch", "--library-host=x", "--managed-plugins"})
      QVERIFY(!Isolated::playbackOptions({s}, false));
    QVERIFY(!Isolated::playbackOptions({"--desktop=0,0,0,0,1"}, true));
    QVERIFY(!Isolated::playbackOptions({"--stats", "--stats"}, false));
  }
  void noDataInSmokeMode() {
    QWindow window;
    Client c(path);
    c.rememberPc(ep, "Test");
    StreamingQt::Discovery d(path);
    Isolated::HostBridge host(
        c, d, &window, [this](const QJsonObject &msg) { replies << msg; }, true, path);
    auto init = host.initial();
    QVERIFY(init["savedPcs"].toObject().isEmpty());
    QVERIFY(init["profiles"].toObject().isEmpty());
    host.handle({{"op", "scan"}});
    host.handle({{"op", "check"}, {"ep", ep}});
    host.handle(run("ui-library-v3"));
    QCOMPARE(last("finished").value("op"), "finished");
    QCOMPARE(last("availability").value("state"), "unavailable");
    QCOMPARE(last("done").value("ok"), false);
  }
  void pairingPinStaysOnHost() {
    QWindow window;
    Client c(path);
    c.rememberPc(ep, "Test");
    StreamingQt::Discovery d(path);
    Isolated::HostBridge host(
        c, d, &window, [this](const QJsonObject &msg) { replies << msg; }, false, path);
    window.show();
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    host.handle(run("pair"));
    allow();
    QTRY_VERIFY(confirmation());
    for (const auto &reply : replies) QVERIFY(!QJsonDocument(reply).toJson().contains("1234"));
    QTest::keyClick(confirmation(), Qt::Key_Escape);
    QTRY_COMPARE(last("done").value("ok"), false);
  }
  void launchOnlyAfterApproval() {
    QWindow window;
    Client c(path);
    c.rememberPc(ep, "Test");
    StreamingQt::Discovery d(path);
    Isolated::HostBridge host(
        c, d, &window, [this](const QJsonObject &msg) { replies << msg; }, false, path);
    window.show();
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    host.handle({{"op", "check"}, {"ep", ep}});
    QTRY_COMPARE(last("availability").value("state"), "paired");
    host.handle(run("ui-library-v3"));
    QTRY_VERIFY(confirmation());
    QVERIFY(last("snapshot").isEmpty());
    QTest::keyClick(confirmation(), Qt::Key_Return);
    QCOMPARE(last("done").value("ok"), false);
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    host.handle(run("ui-library-v3"));
    allow();
    QTRY_COMPARE(last("done").value("ok"), true);
    QCOMPARE(last("snapshot").value("identity"), "61");
    QCOMPARE(last("snapshot").value("games").toArray().size(), 1);
    for (auto request : {run("stream", {"42", "--launch", "--trace-dir=/tmp"}),
                         run("stream", {"42", "--resume"}), run("stream", {"43", "--launch"}),
                         run("stream", {"42", "--launch", "--invocation=1"}), run("pair", {"--unsafe"})}) {
      replies.clear();
      host.handle(request);
      QCOMPARE(last("done").value("ok"), false);
      QVERIFY(!confirmation());
    }
    QVERIFY(!QFileInfo::exists(path + ".args"));
    window.requestActivate();
    QTRY_VERIFY(window.isActive());
    host.handle(run("stream", {"42", "--launch", "--stats"}));
    allow();
    QTRY_COMPARE(last("done").value("ok"), true);
    QCOMPARE(last("streamConnected").value("op"), "streamConnected");
    QFile args(path + ".args");
    QVERIFY(args.open(QIODevice::ReadOnly));
    QCOMPARE(args.readAll(), QByteArray("stream\n192.0.2.4\n42\n--launch\n--stats\n--library-host=61\n--"
                                        "launcher-pipe\n--managed-plugins\n"));
  }
};

QTEST_MAIN(IsolatedBridgeTest)
#include "test_isolated_bridge.moc"
