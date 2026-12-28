QT += core
QT -= gui
CONFIG += console c++17
TARGET = test-sandbox
SOURCES += test_plugin_sandbox.cpp
HEADERS += ../../../sdk/client/qt/launcherplugins.h ../../../sdk/client/qt/pluginsandbox.h

INCLUDEPATH += ../../../sdk/client
