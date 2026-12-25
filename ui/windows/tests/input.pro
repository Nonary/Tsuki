QT += quick qml qmltest testlib
CONFIG += console testcase c++17
SOURCES += test_launcher_input.cpp
HEADERS += ../LauncherApplication.h
include(../../../sdk/client/qt/gamepad.pri)
RESOURCES += ../../../sdk/client/qml/elements.qrc
