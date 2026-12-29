QT += gui qml network testlib
CONFIG += console testcase c++17
INCLUDEPATH += $$quote($$PWD)
msvc:QMAKE_CXXFLAGS += /FI$$shell_quote($$PWD/bridge_fixture_paths.h)
else:QMAKE_CXXFLAGS += -include $$shell_quote($$PWD/bridge_fixture_paths.h)
SOURCES += test_isolated_bridge.cpp
HEADERS += bridge_fixture_paths.h bridge_companion.h
HEADERS += ../clientbridge.h ../confirmation.h ../isolated/hostbridge.h ../isolated/workerbridge.h test_isolated_workerbridge.h
include(../../../sdk/client/qt/client.pri)
include(../../../sdk/client/qt/discovery.pri)
