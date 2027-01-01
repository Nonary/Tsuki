using Microsoft.Win32;
using System;

namespace StreamSetup {
    internal static class ReleaseChannel {
        internal const string Stable = "Stable", Preview = "Pre-Release";
        const string Key = @"HKEY_CURRENT_USER\Software\Nonary\Tsuki\Installer";
        internal static bool Valid(string value) => value == Stable || value == Preview;
        internal static string Parse(string value) {
            if (String.Equals(value, Stable, StringComparison.OrdinalIgnoreCase)) return Stable;
            if (String.Equals(value, Preview, StringComparison.OrdinalIgnoreCase)) return Preview;
            throw new ArgumentException("Choose Stable or Pre-Release.");
        }

        static string Get(string field) => Registry.GetValue(Key, field, null) as string;
        internal static string Current(string fallback) {
            string pending = Get("PendingChannel");
            if (Valid(pending)) return pending;
            string automatic = Get("Channel");
            if (Valid(automatic)) return automatic;
            string last = Get("LastChannel");
            return Valid(last) ? last : fallback;
        }
        // Choosing a release channel never turns on automatic MSI installation.
        static void Sync(string channel) {
            string automatic = Get("Channel");
            if (Valid(automatic) && automatic != channel) {
                Registry.SetValue(Key, "LastCheck", 0L, RegistryValueKind.QWord);
                Registry.SetValue(Key, "Channel", channel);
            }
            if (Get("LastChannel") != channel) Registry.SetValue(Key, "LastChannel", channel);
        }
        // A missing preference is distinct from an explicit Off, even after uninstall.
        internal static bool? Automatic {
            get {
                string channel = Get("Channel");
                return channel == null ? (bool?)null : Valid(channel);
            }
        }
        internal static void SetAutomatic(bool enabled, string channel) {
            string choice = enabled ? Parse(channel ?? Current(Stable)) : "Off";
            Registry.SetValue(Key, "LastCheck", 0L, RegistryValueKind.QWord);
            Registry.SetValue(Key, "Channel", choice);
        }
        internal static void Queue(string channel) {
            Registry.SetValue(Key, "PendingChannel", Parse(channel));
            Sync(channel);
        }
    }
}
