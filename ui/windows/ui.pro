QT += quick qml gui svg
CONFIG += c++17 release
win32:TARGET = Tsuki
else:TARGET = tsuki-launcher
SOURCES += main.cpp
HEADERS += confirmation.h streamcontrols.h viewerhost.h launcherbroker.h launchercontrollers.h displayrates.h
win32:DEFINES += TSUKI_ISOLATED_WINDOWS_LAUNCHER
macx:LIBS += -framework Security -framework CoreFoundation
linux|win32|macx {
    win32:LIBS += -ladvapi32
    HEADERS += isolated/hostbridge.h isolated/calibrationhost.h isolated/launchertools.h \
               isolated/workerbridge.h isolated/scene.h
    SOURCES += isolated/scene.cpp isolated/worker.cpp
}
RESOURCES += plugin-settings.qrc ../../sdk/client/qml/elements.qrc ui.qrc
include(core-ui/package.pri)
HEADERS += pluginsettingshost.h ../../sdk/client/qt/pluginsandbox.h
include(../../sdk/client/qt/client.pri)
win32:isEmpty(MDNS):MDNS = $$clean_path($$(USERPROFILE)/sources/moonlight-qt/qmdnsengine)
include(../../sdk/client/qt/discovery.pri)
QMAKE_TARGET_PRODUCT = Tsuki
QMAKE_TARGET_DESCRIPTION = Tsuki
win32:RC_ICONS = $$PWD/assets/Tsuki.ico
macx:ICON = $$PWD/assets/Tsuki.icns
include(../../sdk/client/qt/gamepad.pri)
unix:!contains(DEFINES, LAUNCHER_SDL_GAMEPAD):error(Tsuki needs SDL3 for gamepad navigation)
HEADERS += clientbridge.h clirequest.h LauncherApplication.h
HEADERS += generationupdates.h pluginupdates.h installerpreferences.h launcherpreferences.h launcherupdates.h ../../sdk/client/qt/coreupdates.h
win32-msvc:QMAKE_CXXFLAGS += /utf-8

# The GUI and companion backend ship together and share the Cargo package version.
CARGO_TOML = $$cat($$PWD/../../client/Cargo.toml, lines)
CARGO_VERSION = $$find(CARGO_TOML, "^version = ")
CARGO_VERSION ~= s/[^0-9]*([0-9][0-9A-Za-z.+-]*).*/\1/
isEmpty(CARGO_VERSION):error(Cannot read Tsuki version from Cargo.toml)
# Windows file resources require a numeric version even for prereleases.
win32:isEmpty(VERSION):VERSION = $$section(CARGO_VERSION, -, 0, 0)
DEFINES += TSUKI_VERSION=\\\"$$CARGO_VERSION\\\"
UPDATE_REPO = $$(TSUKI_UPDATE_REPO)
!isEmpty(UPDATE_REPO):DEFINES += TSUKI_UPDATE_REPO=\\\"$$UPDATE_REPO\\\"
