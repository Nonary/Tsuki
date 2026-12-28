#pragma once
#include <QRegularExpression>
#include <QStringList>
#include <QVariantMap>

// No endpoint is ever chosen from an advertisement without a user selection.
struct CliRequest {
  QVariantMap properties;
  bool valid = true;

  static CliRequest parse(const QStringList &args) {
    if (args.isEmpty())
      return {};
    const auto command = args.first();
    if (command == "--amaterasu-service") {
      const auto port = args.value(1).toUShort();
      const auto tile = args.value(3).toUInt();
      static const QRegularExpression identity(R"(\A[0-9a-f]{64}\z)");
      if (args.size() != 4 || !port || QString::number(port) != args[1] ||
          !identity.match(args[2]).hasMatch() || tile <= 1 || QString::number(tile) != args[3])
        return {{}, false};
      return {{{"serviceEndpoint", "127.0.0.1:" + args[1]},
               {"serviceIdentity", args[2]}, {"serviceTile", args[3]}}, true};
    }
    const auto endpoint = args.value(1);
    const auto selector = args.value(2);
    if (!((command == "pair" && args.size() <= 2) ||
          (command == "start" && args.size() == 3 && !selector.isEmpty()) ||
          (command == "quit" && args.size() == 2)) ||
        (args.size() >= 2 && endpoint.isEmpty()) ||
        (endpoint.startsWith('-') && endpoint != "--search"))
      return {{}, false};
    return {{{"command", command},
             {"endpoint", endpoint == "--search" ? QString() : endpoint},
             {"selector", selector}},
            true};
  }
};
