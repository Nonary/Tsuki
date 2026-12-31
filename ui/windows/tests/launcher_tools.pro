QT += quick qml gui testlib network
CONFIG += console testcase c++17
win32-msvc:QMAKE_CXXFLAGS += /utf-8
SOURCES += test_launcher_tools.cpp
HEADERS += ../isolated/launchertools.h ../clientbridge.h ../launcherupdates.h
include(../../../sdk/client/qt/client.pri)
RESOURCES += ../plugin-settings.qrc ../../../sdk/client/qml/elements.qrc
