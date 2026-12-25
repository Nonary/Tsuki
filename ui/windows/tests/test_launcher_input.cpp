#include "../LauncherApplication.h"
#include <qt/paddevices.h>
#include <QQmlContext>
#include <QQmlEngine>
#include <QtQuickTest/quicktest.h>

using namespace StreamingQt::LauncherInput;

class FakeDevices : public QObject {
  Q_OBJECT
public:
  explicit FakeDevices(LauncherApplication &app) : app(app) {}

  Q_INVOKABLE void reset(QWindow *window) {
    app.launcher = window;
    router.update(window, {}, false);
  }
  Q_INVOKABLE void sample(QWindow *window, unsigned id, QString family, QString button) {
    static const QHash<QString, Button> buttons = {
        {"south", South}, {"east", East}, {"west", West}, {"north", North},
        {"up", Up}, {"down", Down}, {"left", Left}, {"right", Right}, {"l", L}, {"r", R}};
    router.update(window, {{id, family.toLatin1().constData(), buttons.contains(button) ? bit(buttons.value(button)) : 0}},
                  !window->property("sessionOwnsInput").toBool());
  }
  // Quick Test mouse events are synthesized by the test runner. Feed the
  // production classifier explicit hardware-like events as well.
  Q_INVOKABLE void physical(QWindow *window, bool mouse) {
    QMouseEvent pointer(QEvent::MouseButtonPress, {}, {}, {}, Qt::LeftButton,
                        Qt::LeftButton, Qt::NoModifier, Qt::MouseEventNotSynthesized);
    QKeyEvent keyboard(QEvent::KeyPress, Qt::Key_Shift, Qt::NoModifier);
    QMetaObject::invokeMethod(window, "markPhysicalInput", Q_ARG(QVariant,
        QVariant(QString::fromLatin1(physicalMethod(mouse ? static_cast<QEvent *>(&pointer) : &keyboard)))));
  }

  Q_INVOKABLE bool hasSdl() const {
#ifdef LAUNCHER_SDL_GAMEPAD
    return true;
#else
    return false;
#endif
  }

  Q_INVOKABLE bool sdlVirtualPad() {
#ifdef LAUNCHER_SDL_GAMEPAD
    // An existing SDL owner must get its event preference back on handoff.
    if (!SDL_InitSubSystem(SDL_INIT_GAMEPAD))
      return false;
    SDL_SetGamepadEventsEnabled(true);
    bool restored = false;
    {
      PadDevices nested;
      nested.releaseForPlayback();
      restored = SDL_GamepadEventsEnabled();
    }
    SDL_QuitSubSystem(SDL_INIT_GAMEPAD);
    if (!restored)
      return false;
    PadDevices devices;
    for (int session = 0; session < 2; ++session) {
      devices.releaseForPlayback();
      if (SDL_WasInit(SDL_INIT_GAMEPAD))
        return false;
      devices.samples();
      if (!SDL_WasInit(SDL_INIT_GAMEPAD))
        return false;
    }
    SDL_VirtualJoystickDesc desc;
    SDL_INIT_INTERFACE(&desc);
    desc.type = SDL_JOYSTICK_TYPE_GAMEPAD;
    desc.nbuttons = 1;
    desc.button_mask = 1u << SDL_GAMEPAD_BUTTON_SOUTH;
    desc.name = "Launcher fixture";
    const auto id = SDL_AttachVirtualJoystick(&desc);
    if (!id)
      return false;
    const auto guid = SDL_GetJoystickGUIDForID(id);
    char text[33];
    SDL_GUIDToString(guid, text, sizeof(text));
    const auto mapping = QByteArray(text) + ",Launcher fixture,a:b0,type:ps5,";
    auto joy = SDL_OpenJoystick(id);
    const bool down = SDL_SetGamepadMapping(id, mapping.constData()) && joy &&
                      SDL_SetJoystickVirtualButton(joy, 0, true);
    const auto samples = devices.samples();
    bool detected = false;
    for (const auto &sample : samples) {
      if (sample.id == id)
        detected = QByteArray(sample.family) == "playstation" && sample.buttons == bit(South);
    }
    if (joy)
      SDL_CloseJoystick(joy);
    SDL_DetachVirtualJoystick(id);
    bool detached = true;
    for (const auto &sample : devices.samples())
      detached &= sample.id != id;
    return down && detected && detached;
#else
    return false;
#endif
  }

public slots:
  void qmlEngineAvailable(QQmlEngine *engine) { engine->rootContext()->setContextProperty("fakeDevices", this); }

private:
  LauncherApplication &app;
  PadRouter router;
};

int main(int argc, char **argv) {
  LauncherApplication app(argc, argv);
  FakeDevices fake(app);
  return quick_test_main_with_setup(argc, argv, "launcher_input", nullptr, &fake);
}

#include "test_launcher_input.moc"
