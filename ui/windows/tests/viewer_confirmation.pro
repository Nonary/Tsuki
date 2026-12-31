QT += core gui testlib
CONFIG += console testcase c++17
win32-msvc:QMAKE_CXXFLAGS += /utf-8
SOURCES += test_viewer_confirmation.cpp
HEADERS += ../confirmation.h ../streamcontrols.h ../launchercontrollers.h
include(../../../sdk/client/qt/gamepad.pri)
INCLUDEPATH += ../../../sdk/client
