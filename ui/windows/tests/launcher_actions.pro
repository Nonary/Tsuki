# Linux qualification fixture. The worker uses the real launch policy, RCC,
# Qt bindings and private pipes. Only the device/PC companion is simulated.
!linux:error(This test requires Linux and Bubblewrap)
QT += quick qml network svg
CONFIG += c++17 console testcase
# Optional Linux test seam for an in-process offscreen display event.
# The application and the normal test build require only public headers.
contains(CONFIG, synthetic_display) {
    QT += gui-private
    DEFINES += TEST_VIRTUAL_REFRESH
}
TARGET = test-launcher-actions
INCLUDEPATH += ..
SOURCES += test_launcher_actions.cpp ../isolated/scene.cpp ../isolated/worker.cpp
HEADERS += ../isolated/workerbridge.h ../isolated/scene.h ../launcherpreferences.h ../launcherupdates.h \
           ../confirmation.h ../clientbridge.h
RESOURCES += ../plugin-settings.qrc ../../../sdk/client/qml/elements.qrc
DEFINES += TSUKI_VERSION=\\\"0.0.0\\\"
include(../../../sdk/client/qt/client.pri)
include(../../../sdk/client/qt/discovery.pri)
