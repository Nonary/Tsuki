#include "../isolated/launchertools.h"
#include <QQuickItem>
#include <QQuickWindow>
#include <QTemporaryDir>
#include <QtTest>
#include <cstdio>

// Exercise the compiled window with the same Qt client and a private profile.
// The companion reports its arguments without touching a host or a recording.
class LauncherToolsTest : public QObject {
  Q_OBJECT
  QTemporaryDir prefs;
  const QString ep = QStringLiteral("192.0.2.4");
private slots:
  void initTestCase() {
    QVERIFY(prefs.isValid());
    QSettings::setDefaultFormat(QSettings::IniFormat);
    for (const auto scope : {QSettings::UserScope, QSettings::SystemScope})
      QSettings::setPath(QSettings::IniFormat, scope, prefs.path());
    QCoreApplication::setOrganizationName("ToolsTest");
    QCoreApplication::setApplicationName("ToolsTest");
    QVERIFY(QDir::fromNativeSeparators(QSettings().fileName()).startsWith(prefs.path() + "/"));
  }
  void init() { QSettings().clear(); }
  void localPreference() {
    Client client(QCoreApplication::applicationFilePath());
    QVERIFY(client.metaObject()->indexOfMethod("updateRecording(QString,bool,bool)") < 0);
    QVERIFY(client.recordingScope().isEmpty());
    client.saveVideo({}, {{"fps", 120}, {"tracing", false}, {"private", "untouched"}});
    QVERIFY(!client.updateRecording(ep, false, true));
    QVERIFY(client.updateRecording({}, false, true));
    QVERIFY(!client.updateRecording({}, false, true)); // stale dialog
    QCOMPARE(client.videoProfile({}).value("fps").toInt(), 120);
    QCOMPARE(client.videoProfile({}).value("private").toString(), "untouched");
    QVERIFY(!client.streamProfile({})["video"].toObject().contains("tracing"));
    QSignalSpy done(&client, &Client::done);
    QVERIFY(client.run("ui-library-v3", ep, {}));
    QVERIFY(done.wait());
    QVERIFY(done.takeFirst().at(0).toBool());
    QCOMPARE(client.recordingScope(), ep);
    QVERIFY(!client.updateRecording({}, true, false));
    QVERIFY(client.updateRecording(ep, true, false));
    QVERIFY(!client.videoProfile(ep).value("tracing").toBool());
    QVERIFY(client.videoProfile({}).value("tracing").toBool());
    QVERIFY(client.saveStreamPatch(ep, {{"video", QJsonObject{{"fps", 60}}}}));
    QCOMPARE(client.videoProfile(ep).value("fps").toInt(), 60);
    QVERIFY(!client.videoProfile(ep).value("tracing").toBool());
    QVERIFY(!client.saveStreamPatch(ep, {{"video", QJsonObject{{"tracing", true}}}}));
    QVERIFY(!client.streamProfile(ep)["video"].toObject().contains("tracing"));
  }

  void activeWindow() {
    Client client(QCoreApplication::applicationFilePath());
    QNetworkAccessManager network;
    QList<QUrl> pages;
    LauncherUpdates updates(network, {}, "1.0.0", {}, [&](const QUrl &url) {
      pages.append(url);
      return true;
    });
    updates.setAutomaticChecks(false);
    QQmlEngine editor;
    QWindow launcher;
    launcher.resize(500, 350);
    Isolated::LauncherTools tools(editor, launcher, client, updates);
    QVERIFY(!tools.open());
    launcher.show();
    launcher.requestActivate();
    QTRY_COMPARE(QGuiApplication::focusWindow(), &launcher);
    launcher.setProperty("sessionOwnsInput", true);
    QVERIFY(!tools.open());
    launcher.setProperty("sessionOwnsInput", false);
    auto *panel = qobject_cast<QQuickWindow *>(tools.open());
    QVERIFY(panel);
    QVERIFY(!tools.open());
    QCOMPARE(panel->transientParent(), &launcher);
    QCOMPARE(panel->modality(), Qt::WindowModal);
    QTRY_COMPARE(QGuiApplication::focusWindow(), panel);
    QTRY_VERIFY(panel->isActive());
    QVERIFY(!tools.recording());
    auto *list = panel->findChild<QQuickItem *>("launcherActions");
    QVERIFY(list);
    QTRY_VERIFY(list->hasActiveFocus());
    const auto pad = [&](const char *name) {
      QVariant key;
      QVERIFY(QMetaObject::invokeMethod(panel, "routePadButton", Q_RETURN_ARG(QVariant, key),
                                       Q_ARG(QVariant, QVariant("xbox")), Q_ARG(QVariant, QVariant(name))));
      QVERIFY(key.toInt());
      QTest::keyClick(panel, Qt::Key(key.toInt()));
    };
    pad("down");
    QCOMPARE(panel->property("selected").toInt(), 1);
    pad("south");
    QVERIFY(tools.recording());
    QVERIFY(client.videoProfile({}).value("tracing").toBool());
    QSignalSpy saved(&client, &Client::exported);
    pad("down");
    pad("south");
    QTRY_COMPARE(saved.size(), 1);
    QVERIFY(saved.first().at(0).toBool());
    QVERIFY(tools.notice().contains("fixture.zip"));
    QVERIFY(!tools.exporting());
    launcher.setProperty("sessionOwnsInput", true);
    tools.activate("record");
    QVERIFY(tools.recording());
    launcher.setProperty("sessionOwnsInput", false);
    for (const auto &size : {QSize(640, 540), QSize(480, 320), QSize(320, 220)}) {
      panel->resize(size);
      QTRY_VERIFY(list->height() > 45 && list->height() < size.height() - 60);
      QTest::keyClick(panel, Qt::Key_End);
      QCOMPARE(panel->property("selected").toInt(), 8);
      QTRY_VERIFY(list->property("contentY").toReal() > 0);
      pad("south");
      QVERIFY(!pages.isEmpty() && pages.last().host() == "moonlight-stream.org");
      QTest::keyClick(panel, Qt::Key_Home);
      QTRY_VERIFY(qAbs(list->property("contentY").toReal()) < 1.);
    }
    tools.activate("input-url");
    QCOMPARE(pages.size(), 3);
    tools.activate("check");
    QCOMPARE(updates.state(), LauncherUpdates::Unconfigured);
    pad("east");
    QTRY_VERIFY(!tools.visible());
    tools.activate("record");
    QVERIFY(tools.recording());
    launcher.requestActivate();
    QTRY_COMPARE(QGuiApplication::focusWindow(), &launcher);
    QCOMPARE(tools.open(), panel);
    QTRY_COMPARE(QGuiApplication::focusWindow(), panel);
    QCOMPARE(panel->property("selected").toInt(), 0);
    QSignalSpy request(client.plugins(), &StreamingQt::LauncherPlugins::settingsRequested);
    pad("south");
    QTRY_COMPARE(request.size(), 1);
    QVERIFY(!tools.visible());
    QVERIFY(launcher.isVisible());
  }
};

int main(int argc, char **argv) {
  if (argc > 1 && QByteArray(argv[1]) == "ui-library-v3") {
    std::puts("host 61 5043 0\nmeta 3 47984 1 0    \nrun aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n3 1 41");
    return 0;
  }
  if (argc == 3 && QByteArray(argv[1]) == "export-vrr") {
    std::puts("fixture.zip");
    return 0;
  }
  QGuiApplication app(argc, argv);
  LauncherToolsTest test;
  return QTest::qExec(&test, argc, argv);
}
#include "test_launcher_tools.moc"
