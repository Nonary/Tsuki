# Build the SDK renderer and the same codec and wire parser used by Linux.
TEMPLATE = lib
TARGET = moonlight7-pyro
CONFIG -= qt debug_and_release
CONFIG += release dll c++17 warn_off skip_target_version_ext
QMAKE_CXXFLAGS += /MP
ROOT = $$clean_path($$PWD/../..)
CODEC = $$ROOT/deps/qt/pyrowave
FRAMING = $$ROOT/deps/qt/app/streaming/video/pyrowave
PROVIDER = $$ROOT/sdk/modules/client/pyro
include($$CODEC/pyrowave.pri)
include($$CODEC/compression/compression.pri)
INCLUDEPATH += $$FRAMING
SOURCES += $$PROVIDER/renderer.cpp $$PROVIDER/calibration.cpp $$FRAMING/pyrowaveframing.cpp
DEF_FILE = $$PROVIDER/renderer.def
LIBS += user32.lib advapi32.lib shell32.lib ole32.lib dxgi.lib gdi32.lib
