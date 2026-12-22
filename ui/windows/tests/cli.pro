QT += quick qml testlib network
CONFIG += console testcase c++17
SOURCES += test_cli_entry.cpp
HEADERS += ../clientbridge.h ../launcherplugins.h ../clirequest.h ../library.h ../calibrationbridge.h ../launcherpreferences.h ../launcherupdates.h
RESOURCES += ../ui.qrc ../../../sdk/client/qml/elements.qrc
