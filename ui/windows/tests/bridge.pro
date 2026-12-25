QT += core gui testlib network
CONFIG += console testcase c++17
SOURCES += test_library_bridge.cpp
include(../../../sdk/client/qt/client.pri)
HEADERS += ../clientbridge.h
