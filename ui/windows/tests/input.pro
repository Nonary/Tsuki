QT += quick qml qmltest testlib
CONFIG += console testcase c++17
SOURCES += test_launcher_input.cpp
HEADERS += ../LauncherApplication.h ../LauncherPadRouter.h ../LauncherPadDevices.h
packagesExist(sdl3) {
    CONFIG += link_pkgconfig
    PKGCONFIG += sdl3
    DEFINES += LAUNCHER_SDL_GAMEPAD
}
win32: LIBS += -lxinput9_1_0
RESOURCES += ../../../sdk/client/qml/elements.qrc
