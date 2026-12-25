#include <qt/discovery.h>
#include <QtTest>

using StreamingQt::Discovery;

class DiscoveryTest : public QObject {
  Q_OBJECT
private slots:
#ifdef Q_OS_UNIX
  void providerCandidates() {
    QTemporaryDir dir;
    QFile backend(dir.filePath("discover"));
    QVERIFY(backend.open(QIODevice::WriteOnly));
    backend.write(R"SH(#!/bin/sh
[ "$1" = discover ] || exit 1
echo '{"hosts":[{"address":"example:room","name":"Room"},{"address":"example:room"},{"address":"../bad"}]}'
)SH");
    backend.close();
    QVERIFY(backend.setPermissions(QFile::ReadOwner | QFile::ExeOwner));
    Discovery browse(backend.fileName());
    QSignalSpy candidates(&browse, &Discovery::candidate);
    QSignalSpy finished(&browse, &Discovery::finished);
    browse.scan();
    QVERIFY(finished.wait());
    QCOMPARE(candidates.size(), 1);
    QCOMPARE(candidates.first().first().toString(), QString("example:room"));
    QVERIFY(!browse.findChild<QMdnsEngine::Server *>());
  }
#endif
  void bundledAdvertisement() {
    Discovery browse(QCoreApplication::applicationFilePath());
    QSignalSpy candidates(&browse, &Discovery::candidate);
    browse.scan();
    QTRY_VERIFY(browse.findChild<QMdnsEngine::Server *>());
    auto *server = browse.findChild<QMdnsEngine::Server *>();
    QVERIFY(server);
    // A single DNS label contains the literal dot in "Vibeshine 3.0".
    // The first answer is PTR; SRV, TXT and A are additional records.
    auto packet = QByteArray::fromHex(
        "af2184000001000100000003095f6e7673747265616d045f746370056c6f63616c0000"
        "0c0001"
        "c00c000c00010000000a00100d566962657368696e6520332e30c00c"
        "c032002100010000000a000d00000000bf5d0474657374c01b"
        "c032001000010000000a000100c054000100010000000a0004c0000210");
    QMdnsEngine::Message reply;
    QVERIFY(QMdnsEngine::fromPacket(packet, reply));
    server->messageReceived(reply);
    server->messageReceived(reply);
    QList<QVariant> expected{QStringLiteral("192.0.2.16:48989"),
                             QStringLiteral("Vibeshine 3.0")};
    QTRY_COMPARE(candidates.count(expected), 1);
  }
  void stopAndRestart() {
    Discovery browse(QCoreApplication::applicationFilePath());
    QSignalSpy finished(&browse, &Discovery::finished);
    browse.scan();
    QTRY_VERIFY(browse.findChild<QMdnsEngine::Server *>());
    browse.stop();
    browse.scan();
    QTRY_COMPARE_WITH_TIMEOUT(finished.count(), 2, 6500);
    QTest::qWait(250);
    QCOMPARE(finished.count(), 2);
    browse.stop();
    QCOMPARE(finished.count(), 2);
  }
};
int main(int argc, char **argv) {
  QCoreApplication app(argc, argv);
  if (app.arguments().mid(1) == QStringList{"discover"}) {
    puts(R"({"service":"_nvstream._tcp.local."})");
    return 0;
  }
  DiscoveryTest test;
  return QTest::qExec(&test, argc, argv);
}
#include "test_discovery.moc"
