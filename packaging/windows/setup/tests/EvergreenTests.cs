// Offline checks for the real setup routing, release verifier and installer handoff.
// The handoff child is this inert test program. It performs no installation.
using System;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.Versioning;
using System.Security.Cryptography;
using Updates = Streaming.Distribution.InstallerUpdates;

namespace StreamSetup {
    static class EvergreenTests {
        static void Expect(bool ok, string message) {
            if (!ok) throw new Exception(message);
            Console.WriteLine("PASS " + message);
        }
        static void Reject(Action action, string message) {
            try { action(); }
            catch (Exception e) when (e is ArgumentException || e is IOException || e is InvalidDataException) {
                Expect(true, message);
                return;
            }
            throw new Exception(message);
        }
        static Plan Parse(params string[] args) {
            string ignored;
            return Program.Parse(args, () => null, out ignored);
        }
        static void CheckArguments() {
            foreach (var maintenance in new[] {"/repair", "/uninstall", "/verify"})
                Expect(!Evergreen.Eligible(Parse(maintenance)), maintenance + " stays local");
            Expect(!Evergreen.Eligible(Parse("/extract", "copy.msi")), "extract stays local");
            Expect(!Evergreen.Eligible(Parse("/install", "/bundled")), "no recursive handoff");
            Reject(() => Parse("/channel", "nightly"), "unknown channel");
            Reject(() => Parse("/channel", "stable", "/channel", "pre-release"), "duplicate channel");
            Reject(() => Parse("/repair", "/channel", "stable"), "no channel mutation on repair");
            string report;
            var args = new[] { "/install", "/qn", "/nodesktop", "/local", "/allusers", "/channel", "pre-release", "/report", "my report.json" };
            var plan = Program.Parse(args, () => null, out report);
            Expect(Evergreen.Eligible(plan) && plan.Channel == "Pre-Release" &&
                Evergreen.Arguments(args, plan.Channel, report) ==
                "/install /qn /nodesktop /local /allusers /bundled /channel Pre-Release /report \"" + report + "\"",
                "handoff preserves options and absolute report path");
            var portable = Parse("/portable","/dir",@"D:\My Apps\Client");
            var handoff = Evergreen.Arguments(Evergreen.WithOptions(args,portable),"Stable",report);
            Expect(handoff.Contains("/dir \"D:\\My Apps\\Client\"") && handoff.Contains("/portable") &&
                !handoff.Contains("/allusers") && !handoff.Contains("/local"),"portable folder survives channel switch");
            var machine = Parse("/allusers","/dir",@"D:\My Apps\Client","/autoupdates");
            Expect(machine.Properties().Contains(" INSTALLFOLDER=\"D:\\My Apps\\Client\""),"MSI uses selected path");
            var existing = new Installed {Code=Product.ProductCode, Package=Product.PackageCode,
                Version=new Version(Product.PackageVersion), Root=machine.Root, Lan=true};
            Expect(Plan.For(existing).Root == machine.Root && !Plan.For(existing).Portable,"repair keeps machine path");
            var upgrade = Plan.For(new Installed { Version=new Version(0,1,0), Root=existing.Root });
            Expect(upgrade.Action == Operation.Upgrade && upgrade.Properties().Contains(" REINSTALLMODE=amus ") &&
                !upgrade.Properties().Contains(" REINSTALL="),"replace versioned files with unversioned launchers on upgrade");
            Expect(!Plan.For(null).Properties().Contains(" REINSTALLMODE=") &&
                Plan.For(existing).Properties().Contains(" REINSTALLMODE=amusv"),"preserve fresh and repair file policies");
            Reject(() => Program.Parse(new[]{"/repair","/dir",@"D:\Elsewhere"},()=>existing,out report),"no implicit move on repair");
            Reject(() => Parse("/portable","/allusers"),"conflicting install modes");
            foreach (var arg in new[]{"/startup","/repair","/uninstall","/desktop","/lan","/autoupdates"})
                Reject(() => Parse("/portable",arg),"no portable machine change " + arg);
            Reject(() => Parse("/alwayson"),"no host service");
            Reject(() => Parse("/drivers"),"no drivers");
            Reject(() => Parse("/uninstall","/dir",@"D:\Elsewhere"),"uninstall uses registered path");
            foreach (string bad in new[]{@"C:\",@"\\server\share",@"C:\..\Apps","relative",@"D:\host:bad",@"C:\NUL","C:\\a\" /lan"})
                Reject(() => Parse("/dir",bad),"invalid install folder " + bad);
        }

        static void CheckReleases() {
            Func<string,Updates.Release> release = tag => new Updates.Release {
                tag_name = tag, immutable = true, prerelease = tag.Contains("-"),
                assets = new[] { new Updates.Asset { name = "TsukiSetup.exe", state = "uploaded",
                    digest = "sha256:" + new string('a',64), size = 50, browser_download_url =
                    "https://github.com/Nonary/Tsuki/releases/download/" + tag + "/TsukiSetup.exe" } }
            };
            var beta = release("v80.0.1-beta.1");
            var stable = release("v80.0.0");
            var mutable = release("v81.0.0");
            mutable.immutable = false;
            Func<int,Updates.Release[]> pages = page => page == 1 ?
                Enumerable.Repeat(beta,100).ToArray() : new[] { mutable, stable };
            Expect(Evergreen.Latest("Stable", pages).File == stable.assets[0], "Stable beyond a page of betas");
            Expect(Evergreen.Latest("Pre-Release", pages).File == beta.assets[0], "newest eligible beta");
            Expect(Evergreen.Latest("Stable", _ => new[] { release("v0.0.1"), mutable }) == null,
                "no downgrade or mutable release");
        }
        static void CheckHandoff() {
            var self = typeof(EvergreenTests).Assembly.Location;
            var args = new[] { "/install", "/qn", "/allusers", "/report", "my report.json" };
            string report;
            Program.Parse(args, () => null, out report);
            var command = Evergreen.Arguments(args, "Pre-Release", report);
            using (var stream = File.OpenRead(self))
            using (var sha = SHA256.Create()) {
                var file = new Updates.Asset { size = stream.Length,
                    digest = "sha256:" + BitConverter.ToString(sha.ComputeHash(stream)).Replace("-", "").ToLowerInvariant() };
                var offer = new Updates.Offer { File = file, Version = new Version(Product.PackageVersion) };
                stream.Position = 0;
                using (var child = Evergreen.Handoff(offer, command, System.Threading.CancellationToken.None, stream.CopyTo)) {
                    string path = child.StartInfo.FileName;
                    try {
                        if (!child.WaitForExit(15000)) throw new Exception("Setup child timed out");
                        Expect(child.ExitCode == 17, "verified child received flags and returned its own exit code");
                    } finally {
                        File.Delete(path);
                        Directory.Delete(Path.GetDirectoryName(path));
                    }
                }
                Reject(() => Evergreen.Handoff(offer, command, System.Threading.CancellationToken.None,
                    output => output.WriteByte(0)), "truncated download rejected before launch");
            }
        }
        static void CheckBinary(string setup) {
            using (var stream = File.OpenRead(setup))
            using (var sha = SHA256.Create()) {
                var file = new Updates.Asset { size = stream.Length,
                    digest = "sha256:" + BitConverter.ToString(sha.ComputeHash(stream)).Replace("-", "").ToLowerInvariant() };
                var offer = new Updates.Offer { File = file, Version = new Version(Product.PackageVersion) };
                Evergreen.Verify(stream, offer);
                Expect(true, "matching setup digest and product version");
                offer.Version = new Version("99.0.1");
                Reject(() => Evergreen.Verify(stream, offer), "wrong setup version");
                file.size++;
                Reject(() => Evergreen.Verify(stream, offer), "wrong setup length");
            }
        }

        static void CheckFramework(string path) {
            var assembly = Assembly.LoadFile(Path.GetFullPath(path));
            var target = assembly.GetCustomAttribute<TargetFrameworkAttribute>();
            var inbox = new[] { "mscorlib", "System", "System.Core", "System.Xml", "System.Xaml",
                "WindowsBase", "PresentationFramework", "PresentationCore", "System.Windows.Forms",
                "System.Management", "System.Drawing", "System.Runtime.Serialization" };
            Expect(target != null && target.FrameworkName == ".NETFramework,Version=v4.8" &&
                assembly.GetReferencedAssemblies().All(r => r.Version.Major == 4 && inbox.Contains(r.Name)),
                Path.GetFileName(path) + " uses only Windows .NET Framework 4.8 assemblies");
        }
        static int Main(string[] args) {
            if (args.Length > 0 && args[0] == "/install") {
                return args.Length == 8 && args[1] == "/qn" && args[2] == "/allusers" &&
                    args[3] == "/bundled" && args[4] == "/channel" && args[5] == "Pre-Release" &&
                    args[6] == "/report" && Path.IsPathRooted(args[7]) && Path.GetFileName(args[7]) == "my report.json"
                    ? 17 : 1;
            }
            CheckFramework(args[0]);
            CheckArguments();
            CheckReleases();
            CheckBinary(args[0]);
            CheckHandoff();
            return 0;
        }
    }
}
