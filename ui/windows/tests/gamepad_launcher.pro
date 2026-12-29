# Run test-gamepad-launcher with the Gamepad UI package's core-plugins path.
QT += quick qml network svg
CONFIG += c++17 console
TARGET = test-gamepad-launcher
INCLUDEPATH += .. ../../../sdk/client
SOURCES += test_gamepad_launcher.cpp
linux {
    # The Linux sandbox reuses the calling application as its Qt worker.
    SOURCES += ../isolated/worker.cpp
    HEADERS += ../../../sdk/client/qt/launcheractions.h ../isolated/workerbridge.h ../launcherpreferences.h ../launcherupdates.h
    RESOURCES += ../plugin-settings.qrc ../../../sdk/client/qml/elements.qrc
    DEFINES += TSUKI_VERSION=\\\"0.0.0\\\"
} else:win32 {
    # Run beside Tsuki.exe. The installed companion dispatches the worker.
    DEFINES += TSUKI_ISOLATED_WINDOWS_LAUNCHER
} else {
    error(This test requires Linux or Windows)
}
