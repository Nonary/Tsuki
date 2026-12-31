// Exercise the embedded editor without any launcher scene or user profile.
#include "../pluginsettingshost.h"
#include <QQuickItem>
#include <QQuickWindow>
#include <QScopedValueRollback>
#include <QTemporaryDir>
#include <QtTest>

using StreamingQt::LauncherPlugins;

class PluginSettingsTest : public QObject {
  Q_OBJECT

  static QVariantMap page(LauncherPlugins &manager, const QString &id) {
    for (const auto &v : manager.settingsPages())
      if (v.toMap()["id"].toString() == id)
        return v.toMap();
    return {};
  }
  static void screenshot(QQuickWindow *window, QString name) {
    const auto out = qEnvironmentVariable("STREAMING_TEST_SETTINGS_FRAMES");
    if (out.isEmpty()) return;
    QTest::qWait(80);
    QVERIFY(window->grabWindow().save(QDir(out).filePath(name + ".png")));
  }

private slots:
#if defined(Q_OS_WIN) || defined(Q_OS_LINUX) || defined(Q_OS_MACOS)
  void localInboxAcceptsOnlyUnambiguousPairs() {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    QVERIFY(QFile(dir.filePath("portable.dat")).open(QFile::WriteOnly));
    QScopedValueRollback<bool> ready(localFilterWorkersReady, false);
    LauncherPlugins manager(dir.filePath("fixture.exe"));
    QVERIFY(manager.localFilters().isEmpty());
    localFilterWorkersReady = true;
    const auto inbox = manager.localFilters().value("path").toString();
    QCOMPARE(QDir(inbox).canonicalPath(), QDir(dir.filePath("data/plugins/inbox")).canonicalPath());
    for (const QString &name : QStringList{"highlight.worker", "highlight.json",
                                          "legacy.so", "legacy.json",
                                          "ambiguous.worker", "ambiguous.so", "ambiguous.json",
                                          "missing.worker", "other.dll", "other.json",
                                          "bad name.worker", "bad name.json"}) {
      QVERIFY(QFile(QDir(inbox).filePath(name)).open(QFile::WriteOnly));
    }
    const auto offered = manager.localFilters();
    QCOMPARE(offered.value("workers").toStringList(), QStringList{"highlight"});
#if defined(Q_OS_WIN) || defined(Q_OS_MACOS)
    QCOMPARE(offered.value("names").toStringList(), QStringList{"highlight"});
#else
    QCOMPARE(offered.value("names").toStringList(), (QStringList{"highlight", "legacy"}));
#endif
    for (const QString &name : QStringList{"../highlight", "ambiguous", "missing", "other"}) {
      manager.run("install-native", {name});
      QVERIFY(!manager.busy());
      QCOMPARE(manager.code(), QStringLiteral("invalid_arguments"));
    }
    // An inbox result is a snapshot. Recheck the binding before dispatch.
    QVERIFY(QFile::remove(QDir(inbox).filePath("highlight.json")));
    manager.run("install-native", {"highlight"});
    QVERIFY(!manager.busy());
    QCOMPARE(manager.code(), QStringLiteral("invalid_arguments"));
  }
#endif

  void editFromHost() {
    const auto backend = qEnvironmentVariable("STREAMING_TEST_PLUGIN_BACKEND");
    QVERIFY2(!backend.isEmpty(), "Set STREAMING_TEST_PLUGIN_BACKEND to the built tsuki executable");
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
#ifdef Q_OS_WIN
    const auto program = dir.filePath("tsuki.exe");
    const auto suffix = QStringLiteral(".dll");
#elif defined(Q_OS_MACOS)
    const auto program = dir.filePath("tsuki");
    const auto suffix = QStringLiteral(".dylib");
#else
    const auto program = dir.filePath("tsuki");
    const auto suffix = QStringLiteral(".so");
#endif
    QVERIFY(QFile::copy(backend, program));
    QVERIFY(QFile(dir.filePath("portable.dat")).open(QFile::WriteOnly));
    const auto id = QStringLiteral("core.video-filter.levels");
    QVERIFY(QDir(dir.path()).mkdir("core-plugins"));
    QVERIFY(QFile::copy(QFINDTESTDATA("../../../sdk/client/examples/video-filter.json"),
                        dir.filePath("core-plugins/video-filter.json")));
    // No executable code is needed to edit an admitted package's metadata.
    QVERIFY(QFile(dir.filePath("core-plugins/" + id + suffix)).open(QFile::WriteOnly));
    LauncherPlugins manager(program);
    QQmlEngine engine;
    PluginSettingsHost host(engine, manager);
    const QString managed = "tsuki.shadow-lift";
    manager.run("install", {"streaming:collection", managed});
    QTRY_VERIFY(!manager.busy());
    QVERIFY2(manager.ok(), qPrintable(manager.message()));
    auto *w = qobject_cast<QQuickWindow *>(host.open(nullptr, id));
    QVERIFY(w);
    // Escape must still dismiss the editor while the initial state is
    // loading. Reopening before it finishes should start a fresh read.
    QVERIFY(manager.busy());
    QVERIFY(QMetaObject::invokeMethod(w, "cancel", Q_ARG(QVariant, QVariant(false))));
    QVERIFY(!w->isVisible());
    QVERIFY(!w->property("pending").toBool());
    QCOMPARE(host.open(nullptr, id), w);
    QTRY_VERIFY(w->isActive() && !manager.busy());
    QVERIFY2(manager.ok(), qPrintable(manager.message()));
    auto focus = [&]() { return w->activeFocusItem() ? w->activeFocusItem()->objectName() : QString{}; };
    QTRY_COMPARE(focus(), "pluginEnabled");
    const auto initial = page(manager, id);
    QCOMPARE(initial["config"].toMap()["enabled"], true);
    screenshot(w, "default");
    QTest::keyClick(w, Qt::Key_Return);
    QTest::keyClick(w, Qt::Key_Down);
    QTRY_COMPARE(focus(), "pluginDirection");
    QTest::keyClick(w, Qt::Key_Right);
    QTest::keyClick(w, Qt::Key_Down);
    QTRY_COMPARE(focus(), "pluginStrength");
    QTest::keyClick(w, Qt::Key_Right);
    w->resize(480, 360);
    QTRY_COMPARE(w->width(), 480);
    screenshot(w, "compact");
    QTest::keyClick(w, Qt::Key_Return);
    QTRY_COMPARE(focus(), "settingsSave");
    QTest::keyClick(w, Qt::Key_Return);
    QTRY_VERIFY(!manager.busy() && manager.action() == "save-settings");
    QVERIFY2(manager.ok(), qPrintable(manager.message()));
    const QVariantMap expected{{"enabled", false}, {"direction", "Darker"}, {"strength", 6}};
    QCOMPARE(page(manager, id)["config"].toMap(), expected);
    QCOMPARE(page(manager, managed)["config"].toMap()["strength"].toInt(), 70);
    QVERIFY(page(manager, id)["revision"] != initial["revision"]);
    screenshot(w, "saved");
    QTest::keyClick(w, Qt::Key_Escape);
    QTRY_VERIFY(!w->isVisible());
    // Another frontend can edit the same installation. A stale form must
    // retain the draft and offer a reload instead of clobbering that edit.
    QCOMPARE(host.open(nullptr, managed), w);
    QTRY_VERIFY(w->isActive() && !manager.busy());
    QTRY_COMPARE(focus(), "pluginStrength");
    QTest::keyClick(w, Qt::Key_Left);
    LauncherPlugins other(program);
    other.run("configure", {managed, QVariantMap{{"strength", 42}}});
    QTRY_VERIFY(!other.busy());
    QVERIFY(other.ok());
    QTest::keyClick(w, Qt::Key_S, Qt::ControlModifier);
    QTRY_VERIFY(!manager.busy() && manager.code() == "stale_settings");
    QVERIFY(w->property("needsReload").toBool());
    QVERIFY(QMetaObject::invokeMethod(w, "reload"));
    QTRY_VERIFY(!manager.busy() && manager.ok());
    QCOMPARE(page(manager, managed)["config"].toMap()["strength"].toInt(), 42);
    QCOMPARE(page(manager, id)["config"].toMap(), expected);
    QTRY_COMPARE(focus(), "pluginStrength");
    QTest::keyClick(w, Qt::Key_Down);
    QTRY_COMPARE(focus(), "settingsDefaults");
    QTest::keyClick(w, Qt::Key_Return);
    QTRY_COMPARE(focus(), "settingsSave");
    QTest::keyClick(w, Qt::Key_Return);
    QTRY_VERIFY(!manager.busy() && manager.ok());
    QCOMPARE(page(manager, managed)["config"].toMap()["strength"].toInt(), 70);
    QVERIFY(page(manager, managed)["overridden"].toList().isEmpty());
    w->close();

    // An update narrows the allowed range, invalidating our earlier value 6.
    // Viewing the proposed defaults must allow leaving without writing them.
    QFile binding(dir.filePath("core-plugins/video-filter.json"));
    QVERIFY(binding.open(QFile::ReadOnly));
    auto descriptor = QJsonDocument::fromJson(binding.readAll()).object();
    binding.close();
    auto fields = descriptor["settings"].toArray();
    auto strength = fields.last().toObject();
    QCOMPARE(strength["key"].toString(), "strength");
    strength["max"] = 5;
    fields.replace(fields.size() - 1, strength);
    descriptor["settings"] = fields;
    QVERIFY(binding.open(QFile::WriteOnly | QFile::Truncate));
    QVERIFY(binding.write(QJsonDocument(descriptor).toJson()) > 0);
    binding.close();
    for (int attempt = 0; attempt < 2; ++attempt) {
      QCOMPARE(host.open(nullptr, id), w);
      QTRY_VERIFY(w->isActive() && !manager.busy());
      QVERIFY2(manager.ok(), qPrintable(manager.message()));
      QVERIFY(page(manager, id)["invalid"].toBool());
      QCOMPARE(page(manager, id)["config"].toMap()["strength"].toInt(), 5);
      if (!attempt) {
        QTest::keyClick(w, Qt::Key_Escape);
        QTRY_VERIFY(!w->isVisible());
      }
    }
    QTest::keyClick(w, Qt::Key_S, Qt::ControlModifier);
    QTRY_VERIFY(!manager.busy() && manager.action() == "save-settings");
    QVERIFY2(manager.ok(), qPrintable(manager.message()));
    QVERIFY(!page(manager, id)["invalid"].toBool());
    QVERIFY(page(manager, id)["overridden"].toList().isEmpty());
    w->close();

    QCOMPARE(w->color(), QColor("#0b0d10"));

    // Closing the repair editor must not silently lose a switch change.
    const QString repair = "core.video-repair.fsr3";
    QVERIFY(QFile::copy(QFINDTESTDATA("../../../sdk/modules/client/core-repair/video-repair.json"),
                        dir.filePath("core-plugins/video-repair.json")));
    QVERIFY(QFile(dir.filePath("core-plugins/" + repair + suffix)).open(QFile::WriteOnly));
    QCOMPARE(host.open(nullptr, repair), w);
    QTRY_VERIFY(w->isActive() && !manager.busy());
    QTRY_COMPARE(focus(), "pluginEnabled");
    QCOMPARE(page(manager, repair)["settings"].toList().size(), 1);
    QTest::keyClick(w, Qt::Key_Return);
    QTest::keyClick(w, Qt::Key_S, Qt::ControlModifier);
    QTRY_VERIFY(!manager.busy() && manager.ok());
    QVERIFY(page(manager, repair)["config"].toMap()["enabled"].toBool());
    QTRY_COMPARE(focus(), "pluginEnabled");
    QTest::keyClick(w, Qt::Key_Return);
    QTest::keyClick(w, Qt::Key_Escape);
    QTRY_COMPARE(focus(), "settingsSave");
    QVERIFY(!w->close());
    QVERIFY(w->isVisible());
    QTest::keyClick(w, Qt::Key_Return);
    QTRY_VERIFY(!manager.busy() && manager.ok());
    QCOMPARE(page(manager, repair)["config"].toMap().value("enabled"), QVariant(false));
    QVERIFY(w->close());
  }
};
QTEST_MAIN(PluginSettingsTest)
#include "test_plugin_settings.moc"
