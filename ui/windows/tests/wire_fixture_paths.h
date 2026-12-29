#pragma once
// Force-include for this test target only, including every generated moc
// translation unit. Keep the production validations and packet construction
// while ensuring there is no UDP socket at the final write.
#include "bridge_fixture_paths.h"
#ifdef QT_CORE_LIB
#include <QHostAddress>
#include <QUdpSocket>

namespace WireFixture {
struct Datagram {
  inline static QByteArray packet;
  inline static QHostAddress address;
  inline static quint16 port = 0;
  inline static int count = 0;
  qint64 writeDatagram(const QByteArray &bytes, const QHostAddress &to, quint16 dest) {
    packet = bytes;
    address = to;
    port = dest;
    ++count;
    return bytes.size();
  }
};
inline QString companion;
} // namespace WireFixture

#define QUdpSocket WireFixture::Datagram
#include <qt/client.h>
#undef QUdpSocket

// A library snapshot requests cached thumbnails asynchronously. Route its
// helper to the recording companion too. The production launcher path used
// by Isolated::start to launch the Windows sandbox remains unchanged.
#include "../clientbridge.h"
#define launcherBackendPath() WireFixture::companion
#include "../isolated/hostbridge.h"
#undef launcherBackendPath
#endif
