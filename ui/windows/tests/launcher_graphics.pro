QT += quick testlib
CONFIG += console testcase c++17
SOURCES += test_launcher_graphics.cpp
HEADERS += ../LauncherApplication.h
include(../../../sdk/client/qt/gamepad.pri)
