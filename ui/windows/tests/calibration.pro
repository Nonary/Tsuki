QT += core testlib network
QT -= gui
CONFIG += console testcase c++17
SOURCES += test_calibration_bridge.cpp
include(../../../sdk/client/qt/client.pri)
HEADERS += ../clientbridge.h
