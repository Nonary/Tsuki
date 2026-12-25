QT += quick qml gui testlib
CONFIG += console testcase c++17
TARGET = plugin-settings-test
SOURCES += test_plugin_settings.cpp
INCLUDEPATH += ../../../sdk/client
HEADERS += ../../../sdk/client/qt/launcherplugins.h ../pluginsettingshost.h
RESOURCES += ../plugin-settings.qrc ../../../sdk/client/qml/elements.qrc
