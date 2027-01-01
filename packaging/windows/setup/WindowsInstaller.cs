using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace StreamSetup {
    // Windows Installer owns registration, transaction boundaries, rollback,
    // firewall rules and shortcuts. There are no product-specific uninstall scripts.
    internal static class Msi {
        internal delegate int Handler(IntPtr context, uint kind, uint record);
        const string Library = "msi.dll";

        [DllImport(Library, CharSet=CharSet.Unicode)]
        internal static extern uint MsiEnumRelatedProducts(string family, uint reserved, uint index, StringBuilder product);
        [DllImport(Library, CharSet=CharSet.Unicode)]
        static extern uint MsiGetProductInfoEx(string product, string sid, uint context, string name, StringBuilder value, ref uint size);
        [DllImport(Library, CharSet=CharSet.Unicode)]
        static extern uint MsiGetProductInfo(string product,string name,StringBuilder value,ref uint size);
        [DllImport(Library, CharSet=CharSet.Unicode)]
        static extern int MsiQueryFeatureState(string product, string feature);
        [DllImport(Library, CharSet=CharSet.Unicode)]
        internal static extern uint MsiInstallProduct(string path, string args);
        [DllImport(Library, CharSet=CharSet.Unicode)]
        internal static extern uint MsiConfigureProductEx(string code, int level, int state, string args);
        [DllImport(Library)]
        internal static extern uint MsiSetInternalUI(uint level, IntPtr window);
        [DllImport(Library)]
        internal static extern uint MsiSetExternalUIRecord(Handler handler, uint filter, IntPtr data, out IntPtr previous);
        [DllImport(Library, CharSet=CharSet.Unicode)]
        internal static extern uint MsiEnableLog(uint modes, string file, uint flags);
        [DllImport(Library)]
        internal static extern int MsiRecordGetInteger(uint record, uint index);
        [DllImport(Library, CharSet=CharSet.Unicode)]
        static extern uint MsiRecordGetString(uint record, uint index, StringBuilder value, ref uint size);
        [DllImport(Library, CharSet=CharSet.Unicode)]
        static extern uint MsiFormatRecord(uint session, uint record, StringBuilder value, ref uint size);
        [DllImport(Library,CharSet=CharSet.Unicode)]
        static extern uint MsiOpenDatabase(string msi, IntPtr mode, out uint database);
        [DllImport(Library,CharSet=CharSet.Unicode)]
        static extern uint MsiDatabaseOpenView(uint database, string sql, out uint view);
        [DllImport(Library)] static extern uint MsiViewExecute(uint view, uint record);
        [DllImport(Library)] static extern uint MsiViewFetch(uint view, out uint record);
        [DllImport(Library)] static extern uint MsiRecordReadStream(uint record, uint field, [Out] byte[] data, ref uint size);
        [DllImport(Library)] static extern uint MsiCloseHandle(uint handle);

        static void Fetch(uint db, string query, Action<uint> read, bool all = false) {
            uint view = 0, row = 0;
            try {
                Check(MsiDatabaseOpenView(db,query,out view));
                Check(MsiViewExecute(view,0));
                do {
                    uint status = MsiViewFetch(view,out row);
                    if (all && status == 259) break;
                    Check(status);
                    read(row);
                    MsiCloseHandle(row);
                    row = 0;
                } while (all);
            } finally {
                if (row != 0) MsiCloseHandle(row);
                if (view != 0) MsiCloseHandle(view);
            }
        }

        // Portable reads the embedded cabinets as data. Never start a
        // Windows Installer transaction or run an action from the MSI.
        internal static void ReadCabinets(string package, CancellationToken stop, Action<string> unpack) {
            uint db = 0;
            try {
                Check(MsiOpenDatabase(package,IntPtr.Zero,out db));
                var cabinets = new List<string>();
                Fetch(db,"SELECT `Cabinet` FROM `Media` ORDER BY `DiskId`",row => cabinets.Add(Text(row,1)),true);
                foreach (var cabinet in cabinets) {
                    if (!Regex.IsMatch(cabinet,@"\A#[A-Za-z0-9_.-]+\z"))
                        throw new InvalidDataException("Missing embedded installation files.");
                    var path = Path.ChangeExtension(package,"cab");
                    using (var output = new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.None)) {
                        Fetch(db,"SELECT `Data` FROM `_Streams` WHERE `Name` = '" + cabinet.Substring(1) + "'",row => {
                            var bytes = new byte[65536];
                            while (true) {
                                stop.ThrowIfCancellationRequested();
                                uint size = (uint)bytes.Length;
                                Check(MsiRecordReadStream(row,1,bytes,ref size));
                                if (size == 0) break;
                                output.Write(bytes,0,(int)size);
                            }
                        });
                    }
                    unpack(path);
                    File.Delete(path);
                }
            } finally { if (db != 0) MsiCloseHandle(db); }
        }

        internal static Dictionary<string,string> RecoveryManifest(string path, Installed expected) {
            uint db = 0;
            try {
                Check(MsiOpenDatabase(path,IntPtr.Zero,out db)); // MSIDBOPEN_READONLY
                foreach (var field in new Dictionary<string,string> {
                    {"ProductCode",expected.Code}, {"UpgradeCode",Product.UpgradeCode},
                    {"ProductName",Product.DisplayName}, {"ProductVersion",expected.Version.ToString()}
                }) {
                    Fetch(db,"SELECT `Value` FROM `Property` WHERE `Property` = '" + field.Key + "'",row => {
                        if (!string.Equals(Text(row,1),field.Value,StringComparison.OrdinalIgnoreCase))
                            throw new InvalidDataException("Wrong previous installer. Run Repair with the original build.");
                    });
                }
                var files = new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
                using (var manifest = new MemoryStream()) {
                    Fetch(db,"SELECT `Data` FROM `Binary` WHERE `Name` = 'SetupManifest'",row => {
                        var bytes = new byte[8192];
                        while (true) {
                            uint size = (uint)bytes.Length;
                            Check(MsiRecordReadStream(row,1,bytes,ref size));
                            if (size == 0) break;
                            if (manifest.Length + size > 8 * 1024 * 1024) throw new InvalidDataException("Oversized recovery manifest.");
                            manifest.Write(bytes,0,(int)size);
                        }
                    });
                    manifest.Position = 0;
                    using (var reader = new StreamReader(manifest)) {
                        string line;
                        while ((line = reader.ReadLine()) != null) {
                            if (!Regex.IsMatch(line,@"\A[A-F0-9]{64}  [A-Za-z0-9_@./+() -]+\z"))
                                throw new InvalidDataException("The recovery manifest is invalid.");
                            string full = Path.GetFullPath(Path.Combine(expected.Root,line.Substring(66)));
                            if (!full.StartsWith(expected.Root + "\\",StringComparison.OrdinalIgnoreCase))
                                throw new InvalidDataException("Unexpected recovery file location.");
                            files.Add(full,line.Substring(0,64));
                        }
                    }
                }
                if (!files.ContainsKey(Path.Combine(expected.Root,Product.Launcher))) throw new InvalidDataException("Missing previous launcher.");
                return files;
            } finally { if (db != 0) MsiCloseHandle(db); }
        }

        internal static void Check(uint status) {
            if (status != 0) throw new Win32Exception((int)status);
        }

        internal static bool Selected(string product,string feature) {
            var state = MsiQueryFeatureState(product,feature);
            return state == 3 || state == 4; // local or run from source
        }
        internal static string Info(string product, string name) {
            uint size = 32767;
            var text = new StringBuilder((int)size);
            Check(MsiGetProductInfoEx(product, null, 4 /* machine */, name, text, ref size));
            // Some engines expose the packed registry representation via Ex.
            // Query the public GUID, never compare a packed value to a GUID.
            if (name == "PackageCode" && text.Length == 32) {
                size = (uint)text.Capacity;
                Check(MsiGetProductInfo(product,name,text,ref size));
            }
            return text.ToString();
        }

        internal static string Text(uint record, int field = -1) {
            uint size = 8192;
            var text = new StringBuilder((int)size);
            uint code = field < 0 ? MsiFormatRecord(0, record, text, ref size)
                                  : MsiRecordGetString(record, (uint)field, text, ref size);
            return code == 0 ? text.ToString().Trim() : "";
        }
    }

    internal sealed class InstallerSession {
        readonly Action<Step> publish;
        readonly CancellationToken stop;
        long total, count, delta;
        bool executing, backwards;
        string label = "Preparing Windows Installer";
        int last = -2;
        string priorLabel = "";
        internal bool RolledBack { get; private set; }
        internal string Diagnostic { get; private set; }
        internal string Warning { get; private set; }
        internal string NetworkWarning { get; private set; }

        internal InstallerSession(Action<Step> publish, CancellationToken stop) {
            this.publish = publish;
            this.stop = stop;
        }

        void Update() {
            // MSI resets the progress scale for script generation and execution.
            // Show only the real execution percentage. A backwards count is rollback.
            int percent = !executing || total <= 0 || backwards ? -1
                : (int)Math.Max(0, Math.Min(99, count * 100 / total));
            if (last == percent && priorLabel == label) return;
            last = percent;
            priorLabel = label;
            publish(new Step(label, percent, !RolledBack));
        }

        internal void Progress(int kind, int a, int b, int c) {
            switch (kind) {
                case 0:
                    total = Math.Max(0, a);
                    executing = c == 0;
                    backwards = b != 0;
                    count = delta = 0;
                    if (backwards && executing) Rollback();
                    break;
                case 1: delta = b == 1 ? a : 0; break;
                case 2: count += a; break;
                case 3: total += a; break;
            }
            Update();
        }

        void Rollback() {
            RolledBack = true;
            label = "Undoing changes";
        }

        void ActionStarted(string id) {
            switch (id) {
                case "Rollback": Rollback(); break;
                case "InstallValidate": label = "Checking disk space and open files"; break;
                case "InstallInitialize": label = "Preparing the transaction"; break;
                case "RemoveExistingProducts": label = "Replacing the previous version"; break;
                case "InstallFiles": label = "Installing application files"; break;
                case "RemoveFiles": label = "Removing application files"; break;
                case "CreateShortcuts": label = "Creating shortcuts"; break;
                case "RemoveShortcuts": label = "Removing shortcuts"; break;
                case "WriteRegistryValues": label = "Saving installation options"; break;
                case "RegisterProduct": label = "Registering with Windows"; break;
                case "InstallFinalize": label = "Applying changes"; break;
                default: if (id.Contains("Firewall")) label = "Updating network access"; break;
            }
            if (RolledBack) label = "Undoing changes";
            Update();
        }

        internal void RecordError(string error) {
            if (!string.IsNullOrWhiteSpace(error) && string.IsNullOrWhiteSpace(Diagnostic))
                Diagnostic = error;
        }

        static string Message(uint record) {
            var formatted = Msi.Text(record);
            if (!string.IsNullOrWhiteSpace(formatted)) return formatted;
            // A custom action can supply its own string with no format field.
            var detail = Msi.Text(record,2);
            return !string.IsNullOrWhiteSpace(detail) ? detail : Msi.Text(record,1);
        }

        // Some engines omit the record callback. Fall back to named actions
        // on a failed transaction only. 'Note: 1: 2205' and other routine MSI
        // diagnostics must not change a successful result.
        internal void ReadLog(string log, int code) {
            bool failed = code != 0 && code != 3010 && code != 1641 && code != 1602 && code != 1223;
            string action = null, detail = null;
            try {
                foreach (string line in File.ReadLines(log,Encoding.Default)) {
                    if (line.Length > 4096) continue;
                    if (line.IndexOf("FirewallExceptions:",StringComparison.OrdinalIgnoreCase) >= 0 &&
                        // WiX emits “Error 0x0” for an omitted interface filter. Zero is
                        // success; still require the installed private-subnet rules to match.
                        Regex.IsMatch(line, @"\bError 0x(?!0+\b)", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)) {
                        if (NetworkWarning == null) NetworkWarning = line.Trim();
                        if (failed && detail == null) detail = line.Trim();
                    }
                    if (!failed || detail != null) continue;
                    if (Regex.IsMatch(line,@"^(?:Product: [^\r\n]+? -- )?Error [0-9]{3,5}[.: ]"))
                        detail = line.Trim();
                    if (action == null && line.StartsWith("Action ended ",StringComparison.Ordinal)) {
                        var match = Regex.Match(line, @": ([a-zA-Z0-9_.]+)\. Return value [03]\.");
                        if (match.Success && match.Groups[1].Value != "INSTALL") action = match.Groups[1].Value;
                    }
                }
            } catch (IOException) { } catch (UnauthorizedAccessException) { }
            if (failed) RecordError(detail ?? (action == null ? null :
                "Windows Installer stopped at " + action + ". " + Result.Explain(code)));
        }

        int Receive(IntPtr context, uint kind, uint record) {
            // No exceptions may cross the MSI callback boundary.
            try {
                uint type = kind >> 24;
                switch (type) {
                    case 0: case 1: case 7:
                        RecordError(Message(record));
                        return 1; // IDOK. MSI determines whether the action fails.
                    case 2:
                        if (string.IsNullOrWhiteSpace(Warning)) Warning = Message(record);
                        return 1;
                    case 5: case 25: // FilesInUse, RMFilesInUse
                        RecordError("Close " + Product.DisplayName + " and any running sessions, then try again. " + Message(record));
                        return 2; // IDCANCEL, never terminate an application
                    case 8: ActionStarted(Msi.Text(record,1)); break;
                    case 9: if (delta != 0) { count += delta; Update(); } break;
                    case 10:
                        Progress(Msi.MsiRecordGetInteger(record,1), Msi.MsiRecordGetInteger(record,2),
                            Msi.MsiRecordGetInteger(record,3), Msi.MsiRecordGetInteger(record,4));
                        break;
                }
                if (stop.IsCancellationRequested && !RolledBack && type == 10) return 2;
            } catch (Exception ex) {
                RecordError(ex.Message);
                return 2;
            }
            return 1;
        }

        internal int Run(Plan plan, string package, string log) {
            // INSTALLUILEVEL_NONE | INSTALLUILEVEL_UACONLY. MSI elevates its
            // machine transaction. The interactive UI and Qt launch stay as user.
            uint previous = Msi.MsiSetInternalUI(plan.Quiet ? 2u : 0x202u, IntPtr.Zero);
            var handler = new Msi.Handler(Receive);
            IntPtr unused;
            int code;
            try {
                Msi.Check(Msi.MsiEnableLog(0x1fff, log, 0));
                Msi.Check(Msi.MsiSetExternalUIRecord(handler, 0x020007a7u, IntPtr.Zero, out unused));
                Update();
                code = plan.Action == Operation.Uninstall
                    ? (int)Msi.MsiConfigureProductEx(plan.Installed.Code, 0, 2 /* absent */, Plan.Safety)
                    : (int)Msi.MsiInstallProduct(package, plan.Properties());
            } finally {
                Msi.MsiSetExternalUIRecord(null, 0, IntPtr.Zero, out unused);
                Msi.MsiEnableLog(0, null, 0);
                Msi.MsiSetInternalUI(previous, IntPtr.Zero);
                GC.KeepAlive(handler);
            }
            ReadLog(log,code);
            return code;
        }
    }
}
