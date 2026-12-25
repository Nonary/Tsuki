QT += network testlib
QT -= gui
CONFIG += testcase c++17 console
TARGET = test_discovery
SOURCES += test_discovery.cpp
win32:isEmpty(MDNS):MDNS = $$clean_path($$(USERPROFILE)/sources/moonlight-qt/qmdnsengine)
include(../../../sdk/client/qt/discovery.pri)
