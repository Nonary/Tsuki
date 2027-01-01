// Run in a separate test executable. No production switch can inject a
// simulated installation result, skip a check.
using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.Serialization.Json;
using System.Text;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Media.Animation;

namespace StreamSetup {
    internal static class Smoke {
        static int checks;
        static Grid view;
        static SetupWindow window;
        static readonly string folder = "renders";
        static T Get<T>(string name) where T : FrameworkElement => (T)view.FindName(name);
        static void Require(bool yes, string message) {
            if (!yes) throw new Exception(message);
            checks++;
        }
        static Rect Bounds(FrameworkElement element) =>
            element.TransformToAncestor(view).TransformBounds(new Rect(element.RenderSize));

        static void CheckAlignment(string name) {
            var footer = Bounds(Get<Border>("ActionLine"));
            foreach (var id in new[]{"Stages","Body"}) {
                var panel = Get<FrameworkElement>(id);
                if (panel.Visibility != Visibility.Visible) continue;
                var bounds = Bounds(panel);
                Require(Math.Abs(bounds.Left-footer.Left) <= 1 && Math.Abs(bounds.Right-footer.Right) <= 1,
                        id + " out of alignment with footer at " + name);
            }
            if (Get<StackPanel>("SetupOptions").Visibility != Visibility.Visible ||
                Get<Grid>("Modes").Visibility != Visibility.Visible) return;

            var portable = Get<RadioButton>("Portable");
            var card = Bounds(portable);
            var other = Bounds(Get<RadioButton>("AllUsers"));
            Require(Math.Abs(card.Width-other.Width) <= 1 && Math.Abs(card.Top-other.Top) <= 1 &&
                    Math.Abs(card.Bottom-other.Bottom) <= 1, "Uneven mode cards at " + name);
            if ((string)portable.Tag == "SingleLine") {
                var dot = Bounds((FrameworkElement)portable.Template.FindName("Dot",portable));
                Require(Math.Abs((card.Top+card.Bottom-dot.Top-dot.Bottom)/2) <= 1, "Off-center mode indicator at " + name);
            }
            if (Get<StackPanel>("Advanced").Visibility != Visibility.Visible) return;

            var network = Get<CheckBox>("Network");
            var toggle = Bounds((FrameworkElement)network.Template.FindName("Switch",network));
            Require(Math.Abs(toggle.Right-footer.Right) <= 1, "Switch outside the action column at " + name);
            Require(Math.Abs(Bounds(Get<TextBlock>("Folder")).Left-Bounds(Get<AccessText>("NetworkTitle")).Left) <= 1,
                    "Folder and settings text misaligned at " + name);
        }

        static void Render(string name, int width = 944, int height = 590, double scale = 1, bool save = true) {
            VisualTreeHelper.SetRootDpi(view,new DpiScale(scale,scale));
            view.Measure(new Size(width,height));
            view.Arrange(new Rect(0,0,width,height));
            view.UpdateLayout();
            view.Measure(new Size(width,height));
            view.Arrange(new Rect(0,0,width,height));
            view.UpdateLayout();
            foreach (var id in new[] {"Primary","Secondary"}) {
                var button = Get<Button>(id);
                if (button.Visibility != Visibility.Visible) continue;
                Rect area = Bounds(button);
                Require(area.Left >= 0 && area.Right <= width + 0.5 && area.Bottom <= height + 0.5 &&
                        button.ActualHeight >= 41 && area.Top >= 0, id + " clipped at " + name+" "+area);
            }
            var scroll = Get<ScrollViewer>("Scroller");
            Require(scroll.ViewportHeight > 64, "No room for content");
            CheckAlignment(name);
            if (name == "start" || name == "start-medium" || name == "start-small" ||
                name == "options" || name == "options-medium" || name == "options-125" || name == "options-150" ||
                name == "portable" || name == "portable-150")
                Require(scroll.ScrollableHeight < 1, name + " requires an unnecessary scroll of " + scroll.ScrollableHeight);
            if (save) {
                var target = new RenderTargetBitmap((int)(width * scale), (int)(height * scale),
                    scale*96,scale*96,PixelFormats.Pbgra32);
                target.Render(view);
                var png = new PngBitmapEncoder();
                png.Frames.Add(BitmapFrame.Create(target));
                using (var file = File.Create(Path.Combine(folder,Product.Name + "-" + name + ".png"))) png.Save(file);
            }
            if (scroll.ScrollableHeight > 0) {
                scroll.ScrollToEnd();
                view.UpdateLayout();
                Require(Math.Abs(scroll.VerticalOffset-scroll.ScrollableHeight) < 1, "Cannot reach end of options");
                scroll.ScrollToTop();
                view.UpdateLayout();
            }
        }

        static void Open(Plan plan) {
            window = new SetupWindow(plan);
            view = (Grid)window.Content;
            window.Content = null;
        }

        static Installed Existing() => new Installed { Code=Product.ProductCode, Version=new Version(Product.PackageVersion),
            Package=Product.PackageCode, Lan=true, Desktop=true, Root=Plan.DefaultRoot };

        const string failure = "Display repair failed: the existing device could not be started. Check the display service and try again.";
        const string retained = "The virtual display driver is already at this version and was retained.";
        const string unavailable = "The optional component was not available.";

        static int Child(string args, out string output, out string error) {
            using (var self = Process.GetCurrentProcess())
            using (var child = Process.Start(new ProcessStartInfo(self.MainModule.FileName,args) {
                RedirectStandardOutput=true, RedirectStandardError=true, UseShellExecute=false, CreateNoWindow=true
            })) {
                output = child.StandardOutput.ReadToEnd().Trim();
                error = child.StandardError.ReadToEnd().Trim();
                child.WaitForExit();
                return child.ExitCode;
            }
        }

        // This executable is only a fixture. No driver, service, install action,
        // simulator flag or test entry point is included in the shipping setup.
        static Result Sample(string name) {
            switch (name) {
                case "repair-error":
                    string notice, diagnostic;
                    int code = Child("--retained-error",out notice,out diagnostic);
                    Require(code == 0 && diagnostic == failure && notice == retained,"Child fixture did not run");
                    var session = new InstallerSession(s=>{},CancellationToken.None);
                    session.RecordError(diagnostic);
                    session.RecordError("Another error must not erase the first diagnostic.");
                    return Result.Resolve(Operation.Repair,code,session.Diagnostic,null,false,ComponentState.Retained,notice);
                case "retained": return Result.Resolve(Operation.Repair,0,null,null,false,ComponentState.Retained,retained);
                case "unavailable": return Result.Resolve(Operation.Install,0,null,unavailable,false,ComponentState.Unavailable);
                case "restart": return Result.Resolve(Operation.Upgrade,3010);
                case "rollback": return Result.Resolve(Operation.Upgrade,1603,"The installation folder is in use. Close the running app and try again.",null,true);
                case "cancelled": return Result.Resolve(Operation.Install,1602);
                case "success": return Result.Resolve(Operation.Install,0);
                default: throw new ArgumentException("Invalid fixture name");
            }
        }

        static void Regression() {
            var log = Path.GetTempFileName();
            try {
                var session = new InstallerSession(s=>{},CancellationToken.None);
                File.WriteAllText(log,"ExecFirewallExceptions:  Error 0x0: All interfaces are empty values\r\n");
                session.ReadLog(log,0);
                Require(session.NetworkWarning == null, "WiX success mistaken for a network failure");
                const string denied = "ExecFirewallExceptions:  Error 0x00000005: Access denied";
                File.AppendAllText(log,denied+"\r\n");
                session.ReadLog(log,0);
                Require(session.NetworkWarning == denied,"Network failure lost after a WiX success");
            } finally { File.Delete(log); }
            foreach (var scenario in new[]{"success","retained","unavailable","restart","rollback","cancelled","repair-error"}) {
                string output, error;
                int code = Child("--fixture " + scenario,out output,out error);
                Require(string.IsNullOrEmpty(error),"Unexpected fixture error: " + error);
                var sample = Sample(scenario);
                using (var data = new MemoryStream(Encoding.UTF8.GetBytes(output))) {
                    var report = (SetupReport)new DataContractJsonSerializer(typeof(SetupReport)).ReadObject(data);
                    Require(report.ExitCode == code && report.ExitCode == sample.ExitCode &&
                        report.RestartRequired == sample.RestartRequired && report.State == sample.State &&
                        report.OptionalComponent == sample.OptionalComponent && report.Diagnostic == sample.Diagnostic &&
                        report.Notice == sample.Notice,"Report mismatch for " + scenario);
                }
                File.WriteAllText(Path.Combine(folder,Product.Name+"-"+scenario+".json"),output);
                window.Complete(sample);
                Render(scenario);
                bool success = sample.Status == Status.Success;
                Require((Get<FrameworkElement>("Done3").Visibility == Visibility.Visible) == success &&
                        (Get<Border>("ResultIcon").Visibility == Visibility.Visible) != success,
                        "Incorrect finish indicator for " + scenario);
                Console.WriteLine(scenario + " => " + code + ", " + sample.State + ", " + sample.OptionalComponent);
            }
            var bad = Sample("repair-error");
            Require(bad.ExitCode == 1603 && !bad.Succeeded && bad.Diagnostic == failure, "Lost child diagnostic");
            Require(Program.Json(bad).Contains(failure) && Program.Json(bad).Contains("Retained"),"Lost CLI evidence");
            window.Complete(bad);
            Require(Get<TextBox>("Details").Text == failure && Get<TextBlock>("Notice").Text == retained, "Lost UI evidence");
            Require(Sample("success").Status == Status.Success && Sample("retained").Status == Status.Success &&
                Sample("unavailable").Status == Status.Attention && Sample("rollback").Status == Status.RolledBack &&
                Sample("cancelled").Status == Status.Cancelled,"Status classification");
            var restart = Result.Resolve(Operation.Upgrade,3010);
            Require(restart.RestartRequired && restart.Succeeded && restart.ExitCode == 3010, "Lost restart");
            Require(Result.Resolve(Operation.Upgrade,1641).RestartRequired,"Lost reboot-initiated status");
            Require(Result.Resolve(Operation.Repair,1603,failure,null,false,ComponentState.Unavailable).Status ==
                Status.Failed,"Optional warning displaced a hard error");
            Require(Result.Resolve(Operation.Repair,1223).Status == Status.Cancelled,"Elevation cancelled");
            var warning = Result.Resolve(Operation.Install,0,null,null,false,ComponentState.Unavailable,
                "Setup couldn’t verify local network access. Check Windows Firewall, then run Repair.");
            warning.Log = @"C:\Disposable\Setup.log";
            warning.Diagnostic = "Windows Firewall did not accept the private network rule.";
            window.Complete(warning);
            Render("network-warning",652,448);
            Require(Get<Button>("Copy").Visibility == Visibility.Visible && Get<Button>("Log").Visibility == Visibility.Visible,
                "Missing diagnostic actions");
            var interrupted = Result.Resolve(Operation.Repair,3010,failure);
            Require(!interrupted.Succeeded && interrupted.RestartRequired && interrupted.ExitCode==1603,"Error with pending restart");
            window.Complete(Sample("rollback"));
            Render("rollback-small",420,316,2);
        }

        static void Arguments() {
            string report;
            var first = Program.Parse(new[]{"/qn","/desktop","/lan"},()=>null,out report);
            Require(first.Desktop && first.Quiet && first.Action == Operation.Install,"CLI defaults");
            var existing = Existing();
            Require(Plan.For(existing).Action == Operation.Repair,"repair detection");
            var release = new Version(Product.PackageVersion);
            if (release > new Version(1,0,0)) {
                existing.Version = new Version(1,0,0);
                existing.Lan = false;
                existing.Desktop = true;
                var update = Plan.For(existing);
                Require(update.Action == Operation.Upgrade && update.AutomaticChange(null) == null && !update.Lan && update.Desktop && update.Block == null, "Preserve update selections");
            }
            foreach (var newer in new[]{new Version(release.Major,release.Minor,release.Build+1),
                     new Version(release.Major,release.Minor+1,0),new Version(release.Major+1,0,0),new Version(255,255,65535)}) {
                existing.Version = newer;
                Require(Plan.For(existing).Block != null && Plan.For(existing).BlockCode == 1638,"Newer release guard");
            }
            existing = Existing();
            existing.Package = Guid.NewGuid().ToString("B");
            Require(Plan.For(existing).Block != null,"different package with same version");
            existing = Existing();
            existing.Code = Guid.NewGuid().ToString("B");
            Require(Plan.For(existing).Block != null,"different product code with same version");
            foreach (var bad in new[]{new[]{"/repair","/install"},new[]{"/desktop","/nodesktop"},new[]{"/bogus"},new[]{"/verify","/uninstall"},
                    new[]{"/lan","/local"},new[]{"/drivers","/nodrivers"},new[]{"/uninstall","/desktop"}}) {
                try { Program.Parse(bad,()=>null,out report); throw new Exception("Accepted conflicting options"); }
                catch (ArgumentException) { checks++; }
            }
            Require(Plan.For(null).Lan && !Plan.For(null).Portable, "First install choices");
            var fresh = Program.Parse(new[]{"/quiet"},()=>null,out report);
            Require(fresh.AutomaticChange(null) == true, "Fresh setup enables automatic installer updates");
            Require(fresh.AutomaticChange(false) == null && fresh.AutomaticChange(true) == null,
                    "Fresh setup respects saved update preferences");
            var manual = Program.Parse(new[]{"/noautoupdates"},()=>null,out report);
            Require(manual.AutomaticChange(null) == false && manual.AutomaticChange(true) == false &&
                    Evergreen.WithOptions(new string[0],manual).Contains("/noautoupdates"), "Preserve explicit update opt-out");
            Require(Program.Parse(new[]{"/autoupdates"},()=>null,out report).AutomaticChange(false) == true,
                    "Explicit opt-in overrides a saved Off");
            var personal = Existing();
            personal.Lan = false;
            personal.Desktop = true;
            var retainedPlan = Program.Parse(new[]{"/quiet","/repair"},()=>personal,out report);
            Require(retainedPlan.AutomaticChange(null) == null && retainedPlan.AutomaticChange(false) == null,
                    "Repair preserves existing installer update settings");
            Require(!retainedPlan.Lan && retainedPlan.Desktop, "Repair keeps selections");
            var progress = new List<Step>();
            var session = new InstallerSession(progress.Add,CancellationToken.None);
            session.Progress(0,500,0,1); Require(progress.Last().Percent < 0,"Planning progress fabricated");
            session.Progress(0,500,0,0); session.Progress(2,250,0,0); Require(progress.Last().Percent == 50,"Tick count");
            session.Progress(3,500,0,0); Require(progress.Last().Percent == 25,"Progress extension");
            session.Progress(0,500,1,0); Require(session.RolledBack && !progress.Last().CanCancel,"Rollback state");
        }

        [STAThread]
        static int Main(string[] args) {
            try {
                if (args.Length == 1 && args[0] == "--retained-error") {
                    Console.WriteLine(retained);
                    Console.Error.WriteLine(failure);
                    return 0;
                }
                if (args.Length == 2 && args[0] == "--fixture")
                    return Program.WriteResult(Sample(args[1]),null);
                Directory.CreateDirectory(folder);
                var app = new Application {ShutdownMode=ShutdownMode.OnExplicitShutdown};
                Arguments();
                Open(Plan.For(null));
                {
                    window.ChooseChannel(new string[0],null,ReleaseChannel.Preview);
                    Render("channels");
                    Render("channels-small",420,316,2);
                    Get<RadioButton>("Stable").IsChecked = true;
                    Render("stable");
                    if (Product.Version.Contains("-")) {
                        window.Bundled();
                        Require(Get<TextBlock>("ReleaseError").Visibility == Visibility.Visible,"Bundled beta accepted as Stable");
                        Render("channel-error");
                    }
                    Get<RadioButton>("Preview").IsChecked = true;
                    Require(Get<TextBlock>("ReleaseError").Visibility == Visibility.Collapsed,"Stale channel error");
                    window.DownloadStep(new Step("Downloading Tsuki",43));
                    Require(Get<TextBlock>("Percent").Text == "43%" && Get<Button>("Secondary").IsEnabled,"Download progress");
                    Render("download");
                    window.DownloadStep(new Step("Verifying the installer…"));
                    Require(Get<TextBlock>("Percent").Text == "" && Get<ProgressBar>("Bar").IsIndeterminate,"Stale download percentage");
                    window.ChooseChannel(new string[0],null,ReleaseChannel.Preview);
                    window.Bundled();
                    var expanded = Get<System.Windows.Controls.Primitives.ToggleButton>("ShowAdvanced");
                    var portable = Get<RadioButton>("Portable");
                    var allUsers = Get<RadioButton>("AllUsers");
                    Require(Get<StackPanel>("Advanced").Visibility == Visibility.Collapsed,"Advanced must start closed");
                    Require(allUsers.IsChecked == true && Get<CheckBox>("Desktop").IsChecked == true, "All-users shortcut default");
                    portable.IsChecked = true;
                    Require(Get<CheckBox>("Desktop").Visibility == Visibility.Collapsed &&
                        Get<DockPanel>("AdvancedHeader").Visibility == Visibility.Collapsed,"Portable must avoid system changes");
                    Render("portable");
                    Render("portable-150",652,448,1.5);
                    Render("portable-small",420,316,2);
                    window.Secondary();
                    Require(Get<StackPanel>("Channels").Visibility == Visibility.Visible,"Back lost release page");
                    window.Bundled();
                    Require(portable.IsChecked == true && expanded.IsChecked == false,"Back lost mode");
                    allUsers.IsChecked = true;
                }
                Render("start");
                var headingTop = Bounds(Get<TextBlock>("Heading")).Top;
                var modesTop = Bounds(Get<Grid>("Modes")).Top;
                Render("start-medium",800,510);
                Render("start-150",650,500,1.5);
                Render("start-small",420,316,2);

                Require(Get<CheckBox>("Network").IsChecked == true, "Private network default");
                Require(Get<Button>("Primary").IsEnabled,"Valid options");
                Get<System.Windows.Controls.Primitives.ToggleButton>("ShowAdvanced").IsChecked = true;
                Require(Get<CheckBox>("Automatic").IsChecked == (ReleaseChannel.Automatic ?? true),
                        "Advanced must show the saved preference or the fresh install default");
                Render("options");
                Require(Math.Abs(Bounds(Get<TextBlock>("Heading")).Top-headingTop) <= 1 &&
                        Math.Abs(Bounds(Get<Grid>("Modes")).Top-modesTop) <= 1, "Advanced moved the setup heading or mode cards");
                Render("options-medium",800,510);
                Render("options-125",944,590,1.25);
                Render("options-narrow",398,520);
                Render("options-150",652,448,1.5);
                Render("options-small",420,316,2);

                window.Update(new Step("Preparing Windows Installer"));
                Render("working");
                window.Update(new Step("Installing application files",57));
                Render("progress");
                Render("progress-150",652,448,1.5);
                Render("progress-small",420,316,2);
                window.Secondary();
                Require(!Get<Button>("Primary").IsDefault && Get<Button>("Secondary").IsDefault,"Unsafe cancellation");
                Render("confirm-stop");
                window.Secondary();
                Require(Get<TextBlock>("Percent").Text=="57%","Lost progress while confirming cancellation");
                window.Update(new Step("Undoing changes",-1,false));
                Require(!Get<Button>("Secondary").IsEnabled,"Can cancel rollback");
                window.Complete(Result.Resolve(Operation.Install,0));
                Render("finish");
                Require(Get<FrameworkElement>("Done3").Visibility == Visibility.Visible &&
                        Get<TextBlock>("Number3").Visibility == Visibility.Collapsed &&
                        Get<Border>("InlineCheck").Visibility == Visibility.Collapsed, "Expected one check in Finish");
                Render("finish-small",420,316,2);
                var check = Bounds(Get<Border>("InlineCheck"));
                var title = Bounds(Get<TextBlock>("Heading"));
                Require(Get<Grid>("Stages").Visibility == Visibility.Collapsed && check.Width > 0 &&
                        check.Right < title.Left && Math.Abs((check.Top+check.Bottom-title.Top-title.Bottom)/2) <= 1.5,
                        "Compact check must sit beside the heading");
                var removed = Result.Resolve(Operation.Uninstall,0);
                window.Complete(removed);
                Require(Get<Button>("OpenFolder").Visibility == Visibility.Collapsed,"Launch after removal");
                Render("removed");
                Open(Plan.For(Existing()));
                Render("manage");
                window.ConfirmRemoval();
                Require(!Get<Button>("Primary").IsDefault && Get<Button>("Secondary").IsDefault,"Unsafe removal");
                Render("remove");
                Regression();
                var prior = Existing();
                if (prior.Version > new Version(1,0,0)) {
                    prior.Version = new Version(1,0,0);
                    Open(Plan.For(prior));
                    Render("upgrade");
                }
                prior.Version = new Version(99,0,0);
                Open(Plan.For(prior));
                Require(Get<RadioButton>("Portable").IsChecked == true && !Get<RadioButton>("AllUsers").IsEnabled,
                    "Machine conflict should allow an independent portable copy");
                Render("portable-only");
                var blocked = Plan.For(prior);
                blocked.Maintenance = true;
                Open(blocked);
                Render("blocked");

                // Detached views start still. Seek the storyboard explicitly to check the XAML targets.
                var lake = (Storyboard)view.Resources["LakeMotion"];
                var swell = (TranslateTransform)view.FindName("Swell");
                Require(!swell.HasAnimatedProperties, "Unexpected motion in static layout");
                lake.Begin(view,true);
                lake.SeekAlignedToLastTick(view,TimeSpan.FromSeconds(1.7),TimeSeekOrigin.BeginTime);
                Require(swell.Y > 1 && Get<Canvas>("Meteor").Opacity > 0, "Lake animation did not advance");
                lake.Remove(view);
                Console.WriteLine(Product.Name + ": "+ checks + " UI, CLI and result checks passed");
                return 0;
            } catch (Exception error) { Console.WriteLine(error); return 1; }
        }
    }
}
