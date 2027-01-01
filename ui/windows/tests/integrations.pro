QT += quick qml network testlib
CONFIG += console testcase c++17
win32-msvc:QMAKE_CXXFLAGS += /utf-8
SOURCES += test_launcher_integrations.cpp
HEADERS += ../launcherpreferences.h ../launcherupdates.h ../../../sdk/client/qt/coreupdates.h
RESOURCES += ../ui.qrc ../../../sdk/client/qml/elements.qrc
