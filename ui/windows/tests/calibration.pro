QT += core testlib network
QT -= gui
CONFIG += console testcase c++17
SOURCES += test_calibration_bridge.cpp
HEADERS += ../clientbridge.h ../launcherplugins.h ../library.h ../calibrationbridge.h
