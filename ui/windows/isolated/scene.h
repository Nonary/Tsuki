#pragma once

#include <QDir>
#include <QRasterWindow>
#include <memory>

class Client;
namespace StreamingQt { class Discovery; }

namespace Isolated {
// Only contiguous, host-sized RGB32 pixels cross the display boundary. Never
// pass native window handles, event objects, textures or encoded image files.
constexpr int maxWidth = 1920;
constexpr int maxHeight = 1080;
constexpr int maxRequest = 2 * 1024 * 1024;
constexpr int maxReply = 128 * 1024;
int runWorker(int argc, char **argv);

class SceneWindow final : public QRasterWindow {
  Q_OBJECT
  Q_PROPERTY(bool gamepadConnected READ gamepadConnected WRITE setGamepadConnected)
  Q_PROPERTY(bool sessionOwnsInput READ sessionOwnsInput)
public:
  SceneWindow(Client &client, StreamingQt::Discovery &discovery, bool smoke);
  ~SceneWindow() override;
  bool open(const QDir &core, const QString &id);
  bool failed() const;
  void present();
  bool sessionOwnsInput() const;
  bool gamepadConnected() const;
  void setGamepadConnected(bool connected);
  Q_INVOKABLE QVariant routePadButton(QVariant family, QVariant button);
  Q_INVOKABLE void markPhysicalInput(QVariant method);

signals:
  void builtInRequested(bool plugins);

protected:
  void paintEvent(QPaintEvent *) override;
  bool event(QEvent *) override;

private:
  struct Impl;
  std::unique_ptr<Impl> scene;
};
} // namespace Isolated
