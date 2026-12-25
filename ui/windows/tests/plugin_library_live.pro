QT += quick qml qmltest testlib network
CONFIG += console testcase c++17
include(../../../sdk/client/qt/gamepad.pri)
!contains(DEFINES, LAUNCHER_SDL_GAMEPAD):error(The virtual gamepad test needs SDL3)
win32-msvc:QMAKE_CXXFLAGS += /utf-8
TARGET = plugin-library-live
RESOURCES += ../../../sdk/client/qml/elements.qrc
SOURCES += plugin_library_live.cpp
include(../../../sdk/client/qt/client.pri)
HEADERS += ../clientbridge.h \
           ../LauncherApplication.h \
           ../launcherpreferences.h ../launcherupdates.h
