# Test-only trusted offscreen host. The isolated side never links Qt on
# Windows. On Linux the sandbox re-executes this same image as its worker.
QT += gui qml network
CONFIG += console c++17
CONFIG -= app_bundle
TARGET = host-wire
INCLUDEPATH += ..
msvc:QMAKE_CXXFLAGS += /FI$$shell_quote($$PWD/wire_fixture_paths.h)
else:QMAKE_CXXFLAGS += -include $$shell_quote($$PWD/wire_fixture_paths.h)
win32:DEFINES += TSUKI_ISOLATED_WINDOWS_LAUNCHER
linux:SOURCES += wire_peer.c
SOURCES += wire_host.cpp ../isolated/scene.cpp
HEADERS += ../isolated/scene.h ../confirmation.h ../clientbridge.h
RESOURCES += ../plugin-settings.qrc
include(../../../sdk/client/qt/client.pri)
include(../../../sdk/client/qt/discovery.pri)
