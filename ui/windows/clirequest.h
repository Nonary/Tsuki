#pragma once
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
