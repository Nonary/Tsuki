QT += quick qml testlib network
CONFIG += console testcase c++17
SOURCES += test_cli_entry.cpp
include(../../../sdk/client/qt/client.pri)
HEADERS += ../clientbridge.h ../clirequest.h ../launcherpreferences.h ../launcherupdates.h
RESOURCES += ../ui.qrc ../../../sdk/client/qml/elements.qrc
