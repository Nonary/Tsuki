using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;

namespace StreamSetup {
    internal sealed class SetupWindow : Window {
        enum Page { Channel, Discovery, Start, Remove, Working, ConfirmStop, Result, Block }
        readonly Grid root;
        readonly RadioButton stable, preview, allUsers, portable;
        readonly ToggleButton expand;
        readonly CheckBox automatic;
        bool loading, initialAutomatic;
        readonly Action reserve;
        string[] arguments;
        string report;
        internal Process Successor { get; private set; }
        Plan plan;
        readonly Button primary, secondary, remove;
        readonly CheckBox desktop, network;
        readonly TextBlock heading, description, notice;
        readonly ScrollViewer scroll;
        readonly ProgressBar bar;
        bool contrast = SystemParameters.HighContrast;
        bool lakeMoving;
        Page page;
        bool completed => page == Page.Result && Outcome?.Status == Status.Success;
        Step current;
        CancellationTokenSource cancellation;
        bool busy => cancellation != null;
        internal Result Outcome { get; private set; }

        [DllImport("dwmapi.dll")]
        static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);

        T Ui<T>(string name) where T : FrameworkElement => (T)root.FindName(name);
        TextBlock Text(string name) => Ui<TextBlock>(name);
        Button Button(string name) => Ui<Button>(name);
        void ShowPart(string name, bool visible) => Ui<FrameworkElement>(name).Visibility =
            visible ? Visibility.Visible : Visibility.Collapsed;

        internal SetupWindow(Plan plan, Action reserve = null) {
            this.reserve = reserve;
            this.plan = plan;
            var assembly = Assembly.GetExecutingAssembly();
            using (Stream input = assembly.GetManifestResourceStream("Window.xaml"))
                root = (Grid)XamlReader.Load(input);
            Title = Product.DisplayName + " Setup";
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            var area = SystemParameters.WorkArea;
            Width = Math.Min(960,area.Width);
            Height = Math.Min(630,area.Height);
            MinWidth = Math.Min(398,area.Width);
            MinHeight = Math.Min(338,area.Height);
            UseLayoutRounding = true;
            ApplyPalette();
            Background = (Brush)root.Resources["Surface"];
            Content = root;
            var mark = new BitmapImage();
            using (var input = assembly.GetManifestResourceStream("Mark.png")) {
                mark.BeginInit();
                mark.CacheOption = BitmapCacheOption.OnLoad;
                mark.StreamSource = input;
                mark.EndInit();
                mark.Freeze();
            }
            Icon = mark;
            Ui<Image>("Mark").Source = mark;
            Text("Name").Text = Product.Name;
            Text("Tag").Text = "S T R E A M I N G   C L I E N T";
            ShowPart("Landscape",!contrast);
            heading = Text("Heading");
            description = Text("Description");
            notice = Text("Notice");
            scroll = Ui<ScrollViewer>("Scroller");
            bar = Ui<ProgressBar>("Bar");
            bar.Tag = SystemParameters.ClientAreaAnimation && !contrast ? "Animate" : "Still";
            primary = Button("Primary");
            secondary = Button("Secondary");
            remove = Button("Remove");
            stable = Ui<RadioButton>("Stable");
            preview = Ui<RadioButton>("Preview");
            stable.Checked += ChannelChanged;
            preview.Checked += ChannelChanged;
            Button("Bundled").Click += (s,e) => Bundled();
            desktop = Ui<CheckBox>("Desktop");
            network = Ui<CheckBox>("Network");
            allUsers = Ui<RadioButton>("AllUsers");
            portable = Ui<RadioButton>("Portable");
            expand = Ui<ToggleButton>("ShowAdvanced");
            automatic = Ui<CheckBox>("Automatic");
            Button("Browse").Click += (s,e) => Browse();
            AutomationProperties.SetHelpText(desktop,"The Start menu shortcut is always included.");
            allUsers.Checked += SwitchMode;
            portable.Checked += SwitchMode;
            expand.Checked += OptionsChanged;
            expand.Unchecked += OptionsChanged;
            Ui<AccessText>("NetworkTitle").Text = "Private _network firewall rules";
            AutomationProperties.SetName(network,"Private network firewall rules");
            Text("NetworkHint").Text = "Let Tsuki discover PCs on your private network.";
            Text("ShortcutHint").Text = "The Start menu shortcut is always included.";
            AutomationProperties.SetHelpText(network,Text("NetworkHint").Text);
            network.ToolTip = Text("NetworkHint").Text;
            remove.Click += (s,e) => { RememberOptions(); ConfirmRemoval(); };
            primary.Click += (s,e) => Primary();
            secondary.Click += (s,e) => Secondary();
            Button("OpenFolder").Click += (s,e) => Open(new ProcessStartInfo(plan.Root) {UseShellExecute=true});
            Button("Log").Click += (s,e) => Read(Outcome.Log);
            Button("Copy").Click += (s,e) => {
                try {
                    Clipboard.SetText(Result.Join(Title + " " + Product.Version + " (" + Outcome.ExitCode + ")",
                        Result.Join(Outcome.Diagnostic,Outcome.Notice)));
                    Button("Copy").Content = "Copied";
                } catch (ExternalException) {
                    Button("Copy").Content = "Copy again";
                }
            };
            PreviewKeyDown += Keys;
            Closing += ClosingWindow;
            SourceInitialized += (s,e) => {
                int dark = 0;
                DwmSetWindowAttribute(new WindowInteropHelper(this).Handle,20,ref dark,sizeof(int));
            };
            StateChanged += (s,e) => Adapt(root.RenderSize);
            root.SizeChanged += (s,e) => Adapt(e.NewSize);
            Loaded += (s,e) => {
                SystemParameters.StaticPropertyChanged += SystemChanged;
                Adapt(root.RenderSize);
                FocusPage();
            };
            Closed += (s,e) => {
                SystemParameters.StaticPropertyChanged -= SystemChanged;
                SetLakeMotion(false);
            };
            StartPage();
        }

        void SystemChanged(object sender, PropertyChangedEventArgs e) {
            if (e.PropertyName != "HighContrast" && e.PropertyName != "ClientAreaAnimation") return;
            contrast = SystemParameters.HighContrast;
            ApplyPalette();
            Background = (Brush)root.Resources["Surface"];
            ShowPart("Landscape",!contrast);
            bar.Tag = SystemParameters.ClientAreaAnimation && !contrast ? "Animate" : "Still";
            Adapt(root.RenderSize);
        }

        void ApplyPalette() {
            var resources = root.Resources;
            Action<string,string> add = (key,color) => {
                var brush = new SolidColorBrush((Color)ColorConverter.ConvertFromString(color));
                brush.Freeze();
                resources[key] = brush;
            };
            add("Surface","#F8FAFF"); add("Paper","#0C1D44");
            add("OffThumb","#FFFFFF"); add("Raised","#FFFFFF"); add("Line","#D1DBEB"); add("Outline","#8292AC");
            add("Text","#122349"); add("Muted","#4F6080"); add("Ink","#FFFFFF");
            add("Accent","#215BC3"); add("Tint","#E9F2FF");
            add("Danger","#A4293C"); add("Warning","#905614"); add("Focus","#134693");
            add("BrandText","#F7FBFF"); add("BrandTag","#B9E7FF");
            if (!contrast) return;
            foreach (string key in new[] {"Surface","Raised","Paper","Tint"}) resources[key] = SystemColors.WindowBrush;
            foreach (string key in new[] {"BrandText","BrandTag","Text","Muted","Line","Focus","Outline"}) resources[key] = SystemColors.WindowTextBrush;
            resources["OffThumb"] = SystemColors.WindowBrush;
            resources["Accent"] = resources["Warning"] = resources["Danger"] = SystemColors.HighlightBrush;
            resources["Ink"] = SystemColors.HighlightTextBrush;
        }

        static Thickness PaddingFor(double x, double y) => new Thickness(x,y,x,y);

        void Adapt(Size size) {
            if (size.Width <= 0 || size.Height <= 0) return;
            bool wide = size.Width >= 780 && size.Height >= 470;
            bool compact = size.Height < 402;
            bool shortWindow = size.Height < 505;
            bool slim = size.Width < 540;
            var hero = Ui<Grid>("Hero");
            int x = wide ? (size.Width >= 900 ? 46 : 32) : slim ? 20 : 32;
            double art = wide ? Math.Min(size.Width * 0.405, size.Height * 0.85) : size.Width;
            Grid.SetColumnSpan(hero,wide ? 1 : 2);
            Grid.SetRowSpan(hero,wide ? 2 : 1);
            hero.Width = wide ? art : Double.NaN;
            hero.Height = wide ? Double.NaN : compact ? 44 : shortWindow ? 60 : 80;
            var scene = Ui<Viewbox>("Landscape");
            scene.VerticalAlignment = wide ? VerticalAlignment.Center : VerticalAlignment.Bottom;
            scene.Width = wide ? art : hero.Height * 2.8;
            scene.Height = wide ? size.Height : hero.Height;
            scene.OpacityMask = wide ? null : (Brush)root.Resources["FadeLeft"];
            var brand = Ui<StackPanel>("Brand");
            brand.Orientation = wide ? Orientation.Vertical : Orientation.Horizontal;
            brand.HorizontalAlignment = wide ? HorizontalAlignment.Center : HorizontalAlignment.Left;
            brand.VerticalAlignment = wide ? VerticalAlignment.Top : VerticalAlignment.Center;
            brand.Margin = wide ? new Thickness(0,Math.Max(20, size.Height*.066),0,0) : new Thickness(x,0,0,0);
            bool smallBrand = size.Height < 555;
            var logo = Ui<Image>("Mark");
            logo.Width = logo.Height = wide ? (smallBrand ? 48 : 62) : compact ? 28 : 38;
            logo.Margin = wide ? new Thickness(0,0,0,8) : new Thickness(0,0,10,0);
            Text("Name").FontSize = wide ? (smallBrand ? 36 : 43) : compact ? 21 : 26;
            ShowPart("Tag",wide);
            ShowPart("Mark",!contrast);
            SetLakeMotion(wide && IsLoaded && WindowState != WindowState.Minimized &&
                          SystemParameters.ClientAreaAnimation && !contrast);
            ShowPart("Stages",!shortWindow);
            // Position the setup form from the step row, independent of its content height.
            bool form = page == Page.Start || page == Page.Channel;
            bool expanded = page == Page.Start && expand.IsChecked == true;
            double paneHeight = size.Height - (wide ? 0 : hero.Height);
            bool dense = paneHeight < 580;
            bool shortForm = paneHeight < 490;
            bool tight = expanded || shortForm;
            bool smallRows = compact || (expanded && shortForm);
            Ui<Grid>("Stages").Margin = new Thickness(x,dense ? 18 : 32,x,0);
            var body = Ui<StackPanel>("Body");
            body.VerticalAlignment = form ? VerticalAlignment.Top : VerticalAlignment.Center;
            body.Margin = new Thickness(x,shortForm ? 6 : dense ? 12 : 24,x,smallRows ? 4 : 10);
            heading.FontSize = compact ? 22 : dense || slim ? 28 : 35;
            description.Margin = new Thickness(0,compact ? 3 : 6,0,0);
            description.FontSize = compact ? 13 : 15;
            description.LineHeight = compact ? 17 : 22;
            ShowPart("Description",!form || (!compact && !(dense && expanded)));

            double gap = shortForm ? 6 : dense ? 10 : 16;
            Ui<StackPanel>("SetupOptions").Margin = new Thickness(0,gap,0,0);
            Ui<StackPanel>("Channels").Margin = new Thickness(0,gap,0,0);
            bool singleLine = expanded || compact;
            foreach (var mode in new[]{allUsers,portable}) {
                mode.Padding = PaddingFor(slim ? 12 : 16,tight ? 8 : dense ? 10 : 14);
                mode.MinHeight = smallRows ? 36 : 40;
                mode.Tag = singleLine ? "SingleLine" : "";
            }
            foreach (var id in new[]{"AllUsers","Portable"}) {
                Ui<AccessText>(id+"Title").FontSize = slim || tight ? 16 : 18;
                ShowPart(id+"Art",!tight);
                ShowPart(id+"Hint",!singleLine);
            }
            ShowPart("PortableHeading",!compact);
            Ui<Border>("PortableInfo").Padding = compact ? new Thickness(10,4,10,5) : new Thickness(16,12,16,12);
            Ui<DockPanel>("Location").Margin = new Thickness(0,smallRows ? 2 : tight ? 4 : 10,0,0);
            Ui<Border>("OptionLine").Margin = new Thickness(0,smallRows ? 2 : 6,0,2);
            foreach (var check in new[]{desktop,network,automatic})
                check.Padding = PaddingFor(0,smallRows ? 0 : tight ? 3 : dense ? 6 : 10);
            foreach (var icon in new[]{"DesktopIcon","NetworkIcon","UpdateIcon"})
            {
                var glyph = Ui<Border>(icon);
                glyph.Width = glyph.Height = smallRows ? 28 : 36;
                glyph.Margin = smallRows ? new Thickness(4,0,16,0) : new Thickness(0,0,12,0);
            }
            foreach (var hint in new[]{"ShortcutHint","NetworkHint","UpdateHint"})
                ShowPart(hint,!smallRows);

            ShowPart("Sun",!compact);
            ShowPart("Moonrise",!compact);
            foreach (var option in new[]{stable,preview})
                option.Padding = PaddingFor(slim ? 12 : 16,compact ? 8 : dense ? 12 : 16);
            Ui<AccessText>("PreviewTitle").FontSize = Ui<AccessText>("StableTitle").FontSize = slim ? 16 : 19;
            Button("Bundled").Margin = new Thickness(-5,compact ? 2 : 12,0,0);
            Ui<Border>("ActionLine").Margin = new Thickness(x,0,x,0);
            double formWidth = size.Width - (wide ? art : 0) - 2*x;
            primary.MinWidth = formWidth >= 450 ? 156 : 122;
            double footerPadding = compact ? 7 : dense ? 12 : 20;
            Ui<Grid>("Actions").Margin = PaddingFor(0,footerPadding);
            bool note = !slim && !String.IsNullOrEmpty(Text("Footnote").Text);
            ShowPart("Footnote",note);
            ShowPart("SmallNote",slim && (page == Page.Start || page == Page.Remove || page == Page.Result));
            Text("SmallNote").Margin = new Thickness(0,4,0,0);
            ShowPart("InlineCheck",shortWindow && completed);
            ShowPart("ResultIcon",page == Page.Result && !completed && !compact);
        }

        void SetLakeMotion(bool enabled) {
            if (!enabled && !lakeMoving) return;
            var sail = (TranslateTransform)Ui<Canvas>("Sailboat").RenderTransform;
            // Travel between steps, independently of reported installation progress.
            double destination = page == Page.Channel || page == Page.Discovery ? -30 : completed ? 110 : 8;
            if (lakeMoving != enabled) {
                var motion = (Storyboard)root.Resources["LakeMotion"];
                if (enabled) motion.Begin(root,true);
                else motion.Remove(root);
                lakeMoving = enabled;
                sail.BeginAnimation(TranslateTransform.XProperty,null);
                sail.X = enabled ? destination : 0;
                return;
            }
            if ((double)sail.GetAnimationBaseValue(TranslateTransform.XProperty) == destination) return;
            double previous = sail.X;
            sail.X = destination;
            sail.BeginAnimation(TranslateTransform.XProperty,new DoubleAnimation(previous,destination,TimeSpan.FromSeconds(2.4)) {
                EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut }, FillBehavior = FillBehavior.Stop });
        }

        void Stage(int index) {
            for (int i = 1; i <= 3; i++) {
                var badge = Ui<Border>("Badge"+i);
                badge.SetResourceReference(Border.BackgroundProperty,i == index ? "Accent" : i < index ? "Tint" : "Surface");
                badge.SetResourceReference(Border.BorderBrushProperty,i <= index ? "Accent" : "Line");
                Text("Number"+i).SetResourceReference(ForegroundProperty,i == index ? "Ink" : i < index ? "Accent" : "Muted");
                bool done = i < index || (i == 3 && completed);
                ShowPart("Number"+i,!done);
                ShowPart("Done"+i,done);
                Text("Label"+i).SetResourceReference(ForegroundProperty,i == index ? "Accent" : "Muted");
            }
        }

        internal void ChooseChannel(string[] args, string reportPath, string selected) {
            arguments = args;
            report = reportPath;
            stable.IsChecked = selected == ReleaseChannel.Stable;
            preview.IsChecked = !stable.IsChecked.Value;
            Channels();
        }

        void ChannelChanged(object sender, RoutedEventArgs e) {
            if (page != Page.Channel) return;
            ShowPart("ReleaseError",false);
            primary.Content = "_Continue";
        }

        void Channels(string error = null) {
            Reset(Page.Channel, "Choose a release", "Pick a channel for Tsuki and its core modules. You can change it later in Tsuki’s About settings.",
                error == null ? "_Continue" : "_Try again", "_Cancel", "Windows x64");
            string bundled = plan.Action == Operation.Repair ? "_Manage installation" : "Use _bundled version  " + Product.Version;
            Ui<AccessText>("BundledLabel").Text = bundled;
            AutomationProperties.SetName(Button("Bundled"),bundled.Replace("_",""));
            ShowPart("Channels",true);
            Text("ReleaseError").Text = error;
            ShowPart("ReleaseError",error != null);
            if (error != null) Notify(Text("ReleaseError"));
            FocusPage();
        }

        string Selected => stable.IsChecked == true ? ReleaseChannel.Stable : ReleaseChannel.Preview;

        internal void Bundled() {
            if (page != Page.Channel) return;
            if (plan.Action != Operation.Repair && Selected == ReleaseChannel.Stable && Product.Version.Contains("-")) {
                Channels("The included build is a beta. Select Pre-Release to use it, or check online for Stable.");
                return;
            }
            plan.Channel = plan.Action == Operation.Repair ? null : Selected;
            StartPage();
        }

        internal void DownloadStep(Step step) {
            if (page != Page.Discovery) {
                Reset(Page.Discovery,"Getting Tsuki","Setup checks the release and verifies the download before installing.",null,"_Cancel",Selected);
                ShowPart("Progress",true);
                FocusPage();
            }
            DisplayStep(step);
        }

        async void CheckRelease() {
            if (busy) return;
            var channel = Selected;
            cancellation = new CancellationTokenSource();
            var token = cancellation.Token;
            DownloadStep(new Step("Checking releases…"));
            string error = null;
            try {
                string command = Evergreen.Arguments(arguments,channel,report);
                Successor = await Task.Run(() => Evergreen.Discover(channel, command,
                    step => Dispatcher.Invoke(() => DownloadStep(step)), token));
            } catch (Exception ex) {
                if (!token.IsCancellationRequested)
                    error = ex is System.Net.WebException ? "Couldn’t reach the release server. Check your connection or use the bundled version." : ex.Message;
            } finally {
                cancellation.Dispose();
                cancellation = null;
            }
            if (Successor != null) { Close(); return; }
            if (token.IsCancellationRequested || error != null) { Channels(error); return; }
            plan.Channel = channel;
            StartPage();
        }

        void CancelCheck() {
            cancellation?.Cancel();
            secondary.IsEnabled = false;
            Text("Step").Text = "Cancelling…";
        }

        void Keys(object sender, KeyEventArgs e) {
            if (e.Key == Key.Escape) { Secondary(); e.Handled = true; }
            else if (e.Key == Key.PageDown || e.Key == Key.PageUp) {
                if (Ui<TextBox>("Details").IsKeyboardFocusWithin) return;
                if (e.Key == Key.PageDown) scroll.PageDown(); else scroll.PageUp();
                e.Handled = true;
            } else if ((e.Key == Key.O || e.SystemKey == Key.O) && Keyboard.Modifiers == ModifierKeys.Alt && page == Page.Start && !plan.Portable) {
                expand.IsChecked = true;
                network.Focus(); e.Handled = true;
            }
        }

        void ClosingWindow(object sender, CancelEventArgs e) {
            if (!busy) return;
            e.Cancel = true;
            if (page == Page.Working) AskStop();
            else if (page == Page.Discovery) CancelCheck();
        }

        void Reset(Page next, string title, string message, string ok, string alt, string footnote) {
            page = next;
            Stage(next == Page.Channel || next == Page.Discovery ? 1 : next == Page.Result ? 3 : 2);
            primary.Tag = next == Page.Channel || next == Page.Start ? "Forward" : null;
            heading.Text = title;
            description.Text = message;
            foreach (string name in new[] {"Channels","SetupOptions","Progress","Notice","Details","Links","ResultIcon","InlineCheck"})
                ShowPart(name,false);
            ShowPart("Primary",ok != null);
            ShowPart("Secondary",alt != null);
            primary.ToolTip = null;
            primary.Content = ok;
            secondary.Content = alt;
            primary.IsEnabled = true;
            secondary.IsEnabled = true;
            primary.IsDefault = next != Page.Remove && next != Page.ConfirmStop;
            secondary.IsDefault = next == Page.Remove || next == Page.ConfirmStop;
            primary.SetResourceReference(BackgroundProperty,
                next == Page.Remove || next == Page.ConfirmStop ? "Danger" : "Accent");
            Text("Footnote").Text = footnote;
            Text("SmallNote").Text = footnote;
            AutomationProperties.SetHelpText(primary,footnote);
            if (root.ActualWidth > 0) Adapt(root.RenderSize);
            scroll.ScrollToTop();
            Notify(heading);
        }

        static void Notify(FrameworkElement control) {
            if (AutomationPeer.ListenerExists(AutomationEvents.LiveRegionChanged))
                UIElementAutomationPeer.CreatePeerForElement(control)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
        }

        void FocusPage() {
            if (!IsLoaded) return;
            if (page == Page.Channel) (stable.IsChecked == true ? stable : preview).Focus();
            else if (page == Page.Remove || page == Page.ConfirmStop || page == Page.Working || page == Page.Discovery) secondary.Focus();
            else primary.Focus();
        }

        void Browse() {
            if (!plan.Portable && plan.Installed != null) return;
            using (var picker = new System.Windows.Forms.FolderBrowserDialog {
                Description = "Select an empty installation folder, or a parent folder for Tsuki.",
                SelectedPath = Directory.Exists(plan.Root) ? plan.Root : Path.GetDirectoryName(plan.Root),
                ShowNewFolderButton = true
            }) {
                if (picker.ShowDialog() != System.Windows.Forms.DialogResult.OK) return;
                try {
                    string path = picker.SelectedPath;
                    if (Directory.GetParent(path) == null || Directory.EnumerateFileSystemEntries(path).Any())
                        path = Path.Combine(path,plan.Portable ? "Tsuki Portable" : Product.Folder);
                    path = InstallFolder.Normalize(path);
                    if (Directory.Exists(path) && Directory.EnumerateFileSystemEntries(path).Any())
                        throw new IOException("Choose an empty installation folder.");
                    plan.Root = path;
                    ShowPart("Notice",false);
                    UpdateOptions();
                } catch (Exception error) {
                    notice.Text = error.Message;
                    ShowPart("Notice",true);
                    Notify(notice);
                }
            }
        }

        void SwitchMode(object sender, RoutedEventArgs args) {
            if (loading || page != Page.Start) return;
            RememberOptions();
            plan.Portable = sender == portable;
            StartPage();
            ((RadioButton)sender).Focus();
        }

        void OptionsChanged(object sender, RoutedEventArgs args) {
            if (loading || page != Page.Start) return;
            UpdateOptions();
        }

        void UpdateOptions() {
            ShowPart("Modes",!plan.Maintenance);
            ShowPart("Desktop",!plan.Portable);
            ShowPart("OptionLine",!plan.Portable);
            ShowPart("AdvancedHeader",!plan.Portable);
            ShowPart("Advanced",!plan.Portable && expand.IsChecked == true);
            ShowPart("PortableInfo",plan.Portable);
            Text("Folder").Text = plan.Root;
            Text("Folder").ToolTip = plan.Root;
            ShowPart("Browse",plan.Portable || plan.Installed == null);
            Text("ModeNote").Text = "Choose a folder you trust. Tsuki inherits its permissions.";
            ShowPart("ModeNote",!plan.Portable && !InstallFolder.Same(plan.Root,Plan.DefaultRoot));
            primary.ToolTip = (plan.Portable ? "Unpack to " : "Administrator approval required. Install to ") + plan.Root;
            AutomationProperties.SetHelpText(primary,(string)primary.ToolTip);
            if (root.ActualWidth > 0) Adapt(root.RenderSize);
        }

        internal void StartPage() {
            if (plan.Block != null && !plan.Maintenance) {
                // A conflicting machine registration cannot block a separate folder.
                plan.Portable = true;
                allUsers.IsEnabled = false;
                allUsers.ToolTip = plan.Block;
            }
            if (plan.Block != null && !plan.Portable) {
                Reset(Page.Block,"Setup can’t continue",plan.Block,"_Close",null,"No changes made");
                Outcome = Result.Resolve(plan.Action,plan.BlockCode,plan.Block);
            } else if (plan.Action == Operation.Uninstall) {
                ConfirmRemoval();
            } else {
                bool repair = plan.Action == Operation.Repair;
                bool upgrade = plan.Action == Operation.Upgrade;
                string title = repair ? "Manage your installation" : (upgrade ? "An update is ready" : "How should we install Tsuki?");
                string message = repair ? "Repair your installation or change the options below." :
                    upgrade ? "Update from " + plan.Installed.Version + " to " + Product.Version + ". Your settings and pairings stay in place." :
                    Product.Name + " " + Product.Version + (plan.Channel == null ? "" : "  ·  " + plan.Channel);
                if (plan.Portable && plan.Block != null)
                    message = "A different build is already installed. You can make a separate portable copy.";
                string action = plan.Portable ? "_Create copy" : repair ? "_Repair" : upgrade ? "_Update" : "_Install";
                Reset(Page.Start,title,message,action,arguments == null ? "_Cancel" : "_Back",
                    Math.Ceiling(Product.Bytes / 1048576.0) + (plan.Portable ? " MB   ·   No admin required" : " MB   ·   Admin required"));
                loading = true;
                ShowPart("SetupOptions",true);
                ShowPart("Remove",repair);
                expand.IsChecked = false;
                allUsers.IsChecked = !plan.Portable;
                portable.IsChecked = plan.Portable;
                desktop.IsChecked = plan.Desktop;
                network.IsChecked = plan.Lan;
                var saved = !plan.Portable ? ReleaseChannel.Automatic : null;
                initialAutomatic = plan.AutomaticChange(saved) ?? saved ?? false;
                automatic.IsChecked = initialAutomatic;
                loading = false;
                UpdateOptions();
            }
            FocusPage();
        }

        void RememberOptions() {
            if (plan.Portable) {
                if (arguments != null) plan.Channel = Selected;
                return;
            }
            if (automatic.IsChecked != initialAutomatic) plan.AutomaticUpdates = automatic.IsChecked;
            plan.Desktop = desktop.IsChecked == true;
            plan.Lan = network.IsChecked == true;
        }

        internal void ConfirmRemoval() {
            Reset(Page.Remove,"Uninstall " + Product.Name + "?",
                "Setup will remove the app, its shortcuts and its firewall rules. Your settings and paired devices will stay on this PC.",
                "_Uninstall","_Back","Admin required");
            FocusPage();
        }

        internal void Update(Step step) {
            current = step;
            if (page == Page.ConfirmStop && step.CanCancel) return;
            if (page != Page.Working) {
                string title = plan.Portable ? "Unpacking " : plan.Action == Operation.Uninstall ? "Removing " : plan.Action == Operation.Upgrade ?
                    "Updating " : plan.Action == Operation.Repair ? "Repairing " : "Installing ";
                Reset(Page.Working,title + Product.Name,
                    "Keep this window open while Setup finishes.",null,"_Cancel",plan.Portable ? "Portable copy" : "Windows Installer");
                ShowPart("Progress",true);
                FocusPage();
            }
            DisplayStep(step);
        }

        void DisplayStep(Step step) {
            bool cancelling = cancellation?.IsCancellationRequested == true;
            string label = cancelling && step.CanCancel ? "Cancelling safely…" : step.Label;
            if (Text("Step").Text != label) { Text("Step").Text = label; Notify(Text("Step")); }
            bar.IsIndeterminate = step.Percent < 0;
            bar.Value = Math.Max(0,step.Percent);
            Text("Percent").Text = step.Percent < 0 ? "" : step.Percent + "%";
            secondary.IsEnabled = !cancelling && step.CanCancel;
        }

        void AskStop() {
            if (!secondary.IsEnabled) return;
            Reset(Page.ConfirmStop,"Cancel setup?",
                plan.Portable ? "Setup will discard the unfinished copy." : "Windows Installer will undo changes if the transaction can still be cancelled.",
                "_Stop setup","_Continue","Setup is still running");
            FocusPage();
        }

        async void Run() {
            if (busy) return;
            try { reserve?.Invoke(); }
            catch (Exception error) { Complete(Result.Resolve(plan.Action,1603,error.Message)); return; }
            Outcome = null;
            cancellation = new CancellationTokenSource();
            Update(new Step("Checking setup requirements"));
            var updates = new Progress<Step>(s => { if (busy) Update(s); });
            try {
                Result result = await Task.Run(() => Engine.Execute(plan, ((IProgress<Step>)updates).Report,cancellation.Token));
                Complete(result);
            } catch (Exception error) {
                Complete(Result.Resolve(plan.Action,1603,error.Message));
            } finally {
                cancellation.Dispose();
                cancellation = null;
            }
        }

        internal void Complete(Result result) {
            Outcome = result;
            bool removed = result.Action == Operation.Uninstall;
            bool launch = result.Succeeded && !removed && !result.RestartRequired;
            string title, body;
            switch (result.Status) {
                case Status.Success:
                    title = Product.Name + (removed ? " was removed" : " is ready");
                    body = removed ? "Your settings and paired devices are still on this PC." :
                        plan.Portable ? @"Open UI\Tsuki.exe to stream. Move the whole folder to take your settings with you." :
                        "Open Tsuki to select a PC and pair it with this device.";
                    break;
                case Status.RestartRequired:
                    title = "Restart required";
                    body = "Save your work and restart Windows to finish. Setup won’t restart this PC for you.";
                    break;
                case Status.Attention:
                    title = removed ? "Removed with a warning" : result.Action == Operation.Repair ?
                        "Repaired with a warning" : result.Action == Operation.Upgrade ? "Updated with a warning" : "Installed with a warning";
                    body = "Review the details below before continuing.";
                    break;
                case Status.RolledBack:
                    title = "Changes rolled back";
                    body = "The previous installation is back in place. Check the issue below before trying again.";
                    break;
                case Status.Cancelled:
                    title = "Setup cancelled";
                    body = "You can run Setup again when you’re ready.";
                    break;
                default:
                    title = result.Action == Operation.Repair ? "Repair needs attention" : "Setup couldn’t finish";
                    body = "Resolve the issue below, then try again.";
                    break;
            }
            string ok = launch ? "_Open Tsuki" :
                (result.Succeeded ? "_Finish" : plan.Portable ? "_Back to setup" : "_Try again");
            Reset(Page.Result,title,body,ok,launch || !result.Succeeded ? "_Close" : null,
                result.Succeeded ? (result.RestartRequired ? "Restart pending" : Product.Version) : "Code " + result.ExitCode);
            string symbol;
            switch (result.Status) {
                case Status.Success: symbol = null; break;
                case Status.RestartRequired: symbol = "M15 6A6.5 6.5 0 1 0 16 12M15 2V7H10"; break;
                case Status.RolledBack: symbol = "M8 4L3 9L8 14M3 9H12Q17 9 17 14V16"; break;
                case Status.Cancelled: symbol = "M5 10H15"; break;
                default: symbol = "M10 4V11 M10 15V16"; break;
            }
            Ui<System.Windows.Shapes.Path>("StatusMark").Data = symbol == null ? null : Geometry.Parse(symbol);
            Ui<Border>("ResultIcon").SetResourceReference(Border.BackgroundProperty,
                result.Status == Status.Attention ? "Warning" : result.Status == Status.Failed ? "Danger" : "Accent");
            notice.Text = result.Notice;
            if (result.RestartRequired && !result.Succeeded)
                notice.Text = Result.Join(notice.Text,"Restart Windows before trying again.");
            ShowPart("Notice",notice.Text.Length > 0);
            Ui<TextBox>("Details").Text = result.Diagnostic;
            ShowPart("Details",result.Status != Status.Cancelled && result.Diagnostic.Length > 0);
            bool details = result.Status != Status.Cancelled && result.Diagnostic.Length > 0;
            ShowPart("Links",launch || !string.IsNullOrEmpty(result.Log) || details);
            ShowPart("OpenFolder",launch);
            ShowPart("Log",!string.IsNullOrEmpty(result.Log));
            ShowPart("Copy",details);
            Button("Copy").Content = "Copy _details";
            Button("Log").Margin = new Thickness(launch ? 12 : 0,0,0,0);
            Button("Copy").Margin = new Thickness(launch || !string.IsNullOrEmpty(result.Log) ? 12 : 0,0,0,0);
            FocusPage();
        }

        internal void Primary() {
            switch (page) {
                case Page.Channel: CheckRelease(); break;
                case Page.Start: RememberOptions(); Run(); break;
                case Page.Remove: plan.Action = Operation.Uninstall; Run(); break;
                case Page.ConfirmStop: cancellation?.Cancel(); UpdateAfterContinue(); break;
                case Page.Block: Close(); break;
                case Page.Result:
                    if (!Outcome.Succeeded) {
                        if (plan.Portable) {
                            StartPage();
                            Button("Browse").Focus();
                            return;
                        }
                        try {
                            var detected = Installed.Find();
                            if (!Installed.Unchanged(plan.Installed,detected)) {
                                plan = Plan.For(detected);
                                StartPage();
                                return;
                            }
                            if (plan.Action == Operation.Uninstall) ConfirmRemoval();
                            else Run();
                        } catch (Exception ex) { notice.Text = ex.Message; ShowPart("Notice",true); }
                    } else if (Outcome.Action == Operation.Uninstall || Outcome.RestartRequired) Close();
                    else if (Open(new ProcessStartInfo(plan.Target) {
                        WorkingDirectory = Path.GetDirectoryName(plan.Target), UseShellExecute = true
                    })) Close();
                    break;
            }
        }

        internal void Secondary() {
            switch (page) {
                case Page.Working: AskStop(); break;
                case Page.ConfirmStop: UpdateAfterContinue(); break;
                case Page.Discovery: CancelCheck(); break;
                case Page.Start:
                    if (arguments == null) Close();
                    else {
                        RememberOptions();
                        arguments = Evergreen.WithOptions(arguments,plan);
                        Channels();
                    }
                    break;
                case Page.Remove: plan.Action = Operation.Repair; StartPage(); break;
                default: Close(); break;
            }
        }

        void UpdateAfterContinue() {
            page = Page.Start;
            Update(current);
        }

        void Read(string path) {
            Open(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,"notepad.exe"),"\"" + path + "\"") {
                UseShellExecute = false
            });
        }
        bool Open(ProcessStartInfo start) {
            try { using (Process.Start(start)) { } return true; }
            catch (Exception ex) {
                notice.Text = ex.Message;
                ShowPart("Notice",true);
                Notify(notice);
                return false;
            }
        }
    }
}
