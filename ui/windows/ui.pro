QT += quick qml gui svg
CONFIG += c++17 release
TARGET = Moonlight7
SOURCES += main.cpp
RESOURCES += plugin-settings.qrc ../../sdk/client/qml/elements.qrc
win32:LIBS += -lxinput9_1_0
include(core-ui/package.pri)
HEADERS += launcheruiprovider.h pluginsettingshost.h
QT += network
HEADERS += discovery.h
QMAKE_TARGET_PRODUCT = Tsuki
QMAKE_TARGET_DESCRIPTION = Tsuki
win32:RC_ICONS = $$PWD/assets/Tsuki.ico
macx:ICON = $$PWD/assets/Tsuki.icns
unix {
    isEmpty(MDNS_PREFIX):error(Set MDNS_PREFIX to the installed qmdnsengine prefix)
    INCLUDEPATH += $$quote($$MDNS_PREFIX/include) $$quote($$MDNS_PREFIX/include/qmdnsengine)
    LIBS += $$quote($$MDNS_PREFIX/lib/libqmdnsengine.a)
    CONFIG += link_pkgconfig
    PKGCONFIG += sdl3
    DEFINES += LAUNCHER_SDL_GAMEPAD
} else:!isEmpty(MDNS_PREFIX) {
    INCLUDEPATH += $$quote($$MDNS_PREFIX/include) $$quote($$MDNS_PREFIX/include/qmdnsengine)
    LIBS += $$quote($$MDNS_PREFIX/lib/qmdnsengine.lib)
} else {
MDNS = $$clean_path($$(USERPROFILE)/sources/moonlight-qt/qmdnsengine)
INCLUDEPATH += $$MDNS/qmdnsengine/src/include $$MDNS
LIBS += $$quote($$MDNS/release/qmdnsengine.lib)
}
HEADERS += artwork.h

HEADERS += clientbridge.h launcherplugins.h library.h clirequest.h calibrationbridge.h

HEADERS += LauncherPadRouter.h LauncherPadDevices.h LauncherApplication.h
# Optional SDL3 development kit: use its mapped positional buttons and families
# instead of XInput. The existing Windows launcher build needs no new SDK.
SDL3_DIR = $$clean_path($$(SDL3_DIR))
!isEmpty(SDL3_DIR) {
    DEFINES += LAUNCHER_SDL_GAMEPAD
    INCLUDEPATH += $$quote($$SDL3_DIR/include)
    exists($$SDL3_DIR/include/x64/SDL3/SDL.h):INCLUDEPATH += $$quote($$SDL3_DIR/include/x64)
    LIBS += $$quote($$SDL3_DIR/lib/x64/SDL3.lib)
}

HEADERS += launcherpreferences.h launcherupdates.h
win32-msvc:QMAKE_CXXFLAGS += /utf-8

# The GUI and companion backend ship together and share the Cargo package version.
CARGO_TOML = $$cat($$PWD/../../client/Cargo.toml, lines)
CARGO_VERSION = $$find(CARGO_TOML, "^version = ")
CARGO_VERSION ~= s/[^0-9]*([0-9][0-9A-Za-z.+-]*).*/\1/
isEmpty(CARGO_VERSION):error(Cannot read Moonlight 7 version from Cargo.toml)
DEFINES += MOONLIGHT7_VERSION=\\\"$$CARGO_VERSION\\\"
UPDATE_REPO = $$(MOONLIGHT7_UPDATE_REPO)
!isEmpty(UPDATE_REPO):DEFINES += MOONLIGHT7_UPDATE_REPO=\\\"$$UPDATE_REPO\\\"
