QT += core gui network testlib
CONFIG += console testcase c++17
SOURCES += test_viewer_worker.cpp
HEADERS += ../clientbridge.h ../confirmation.h ../streamcontrols.h ../viewerhost.h
win32-msvc:QMAKE_CXXFLAGS += /utf-8
include(../../../sdk/client/qt/client.pri)
