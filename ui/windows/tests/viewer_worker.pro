QT += core gui network testlib
CONFIG += console testcase c++17
SOURCES += test_viewer_worker.cpp
HEADERS += ../clientbridge.h ../confirmation.h
include(../../../sdk/client/qt/client.pri)
