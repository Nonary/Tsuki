using System;
using System.IO;
using System.Text.RegularExpressions;

namespace StreamSetup {
    internal static class InstallFolder {
        internal static bool Same(string a, string b) => String.Equals(a,b,StringComparison.OrdinalIgnoreCase);

        // The value is also a quoted MSI property. Reject relative names,
        // devices, streams and paths which would be normalized differently.
        internal static string Normalize(string value) {
            string path = (value ?? "").TrimEnd('\\');
            if (!Regex.IsMatch(path, @"\A[A-Za-z]:\\[^\\]") || path.Contains("..") ||
                path.IndexOfAny(new[]{'/', '"', '*', '?', '<', '>', '|', '[', ']'}) >= 0 ||
                path.IndexOf(':',2) >= 0 || Regex.IsMatch(path,@"[\x00-\x1f]"))
                throw new ArgumentException(@"Choose a local folder such as D:\Apps\Tsuki.");
            foreach (string part in path.Substring(3).Split('\\')) {
                if (part.Length == 0 || part.EndsWith(".") || part.EndsWith(" ") ||
                    Regex.IsMatch(part, @"^(CON|PRN|NUL|AUX|COM[0-9]|LPT[0-9])(\.|$)",RegexOptions.IgnoreCase))
                    throw new ArgumentException("Choose a valid Windows folder name.");
            }
            if (!Same(Path.GetFullPath(path),path)) throw new ArgumentException("Choose a fully qualified local folder.");
            return path;
        }

        internal static void Validate(Plan plan) {
            string root = Normalize(plan.Root);
            if (!plan.Portable && plan.Installed != null && !Same(plan.Installed.Root,root))
                throw new IOException("The installation folder changed. Reopen Setup.");
            var drive = new DriveInfo(Path.GetPathRoot(root));
            if (drive.DriveType != DriveType.Fixed && !(plan.Portable && drive.DriveType == DriveType.Removable))
                throw new IOException(plan.Portable ? "Choose a local or removable drive." : "Choose a local fixed drive.");
            for (var current = new DirectoryInfo(root); current != null; current = current.Parent) {
                if (current.Exists && (current.Attributes & FileAttributes.ReparsePoint) != 0)
                    throw new IOException("Choose a folder without links or junctions. Check " + current.FullName);
            }
        }
    }
}
