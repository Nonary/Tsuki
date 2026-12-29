# Exercise real isolated Qt scenes while simulating only PC/device services.
!linux:!win32:error(This test requires Bubblewrap or AppContainer)
win32 {
    !msvc:error(Use Qt with MSVC)
    DEFINES += TSUKI_ISOLATED_WINDOWS_LAUNCHER
    LIBS += -ladvapi32
    QMAKE_CXXFLAGS += /FI$$shell_quote($$PWD/wire_fixture_paths.h)
}
QT += quick qml network svg
CONFIG += c++17 console testcase
# Optional test seam for an in-process offscreen display event.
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
