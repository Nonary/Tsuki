#include "../LauncherApplication.h"
#include <QQuickWindow>
#include <QTest>
#include <atomic>

class LauncherGraphics : public QObject {
  Q_OBJECT
private slots:
  void releaseOnHideAndRenderAgain() {
#ifndef Q_OS_LINUX
    QSKIP("Linux launcher graphics policy");
#else
    auto *app = static_cast<LauncherApplication *>(QCoreApplication::instance());
    std::atomic<int> frames{0}, invalidations{0};
    QQuickWindow window;
    window.setColor(Qt::green);
    window.resize(640, 360);
    app->setLauncherWindow(&window);
    QVERIFY(!window.isPersistentGraphics());
    QVERIFY(!window.isPersistentSceneGraph());
    if (QQuickWindow::graphicsApi() == QSGRendererInterface::Software)
      QSKIP("Requires a Qt Quick graphics device");
    connect(&window, &QQuickWindow::frameSwapped, [&] { ++frames; });
    connect(&window, &QQuickWindow::sceneGraphInvalidated, [&] { ++invalidations; });
    for (int i = 0; i < 3; ++i) {
      const int before = frames.load();
      window.show();
      QTRY_VERIFY(frames.load() > before);
      const QImage frame = window.grabWindow();
      QVERIFY(!frame.isNull());
      QCOMPARE(frame.pixelColor(frame.rect().center()), QColor(Qt::green));
      const int released = invalidations.load();
      window.hide();
      QTRY_VERIFY(invalidations.load() > released);
    }
#endif
  }
};

int main(int argc, char **argv) {
  LauncherApplication app(argc, argv);
  app.setQuitOnLastWindowClosed(false);
  LauncherGraphics test;
  return QTest::qExec(&test, argc, argv);
}

#include "test_launcher_graphics.moc"
