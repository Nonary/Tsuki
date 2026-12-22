QT += quick qml qmltest testlib network
CONFIG += console testcase c++17
win32 {
    SDL3_DIR = $$clean_path($$(SDL3_DIR))
    INCLUDEPATH += $$quote($$SDL3_DIR/include) $$quote($$SDL3_DIR/include/x64)
    LIBS += $$quote($$SDL3_DIR/lib/x64/SDL3.lib) -lxinput9_1_0
    win32-msvc:QMAKE_CXXFLAGS += /utf-8
} else {
    CONFIG += link_pkgconfig
    PKGCONFIG += sdl3
}
DEFINES += LAUNCHER_SDL_GAMEPAD
TARGET = plugin-library-live
RESOURCES += ../../../sdk/client/qml/elements.qrc
SOURCES += plugin_library_live.cpp
HEADERS += ../clientbridge.h ../launcherplugins.h ../library.h ../calibrationbridge.h \
           ../LauncherApplication.h ../LauncherPadDevices.h ../LauncherPadRouter.h \
           ../launcherpreferences.h ../launcherupdates.h ../artwork.h
