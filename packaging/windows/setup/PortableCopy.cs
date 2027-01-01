using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace StreamSetup {
    internal static class PortableCopy {
        delegate uint Callback(IntPtr context, uint message, IntPtr first, IntPtr second);
        [DllImport("setupapi.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern bool SetupIterateCabinet(string cabinet, uint reserved, Callback callback, IntPtr context);

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct CabinetEntry {
            public IntPtr Name;
            public uint Size, Error;
            public ushort Date, Time, Attributes;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string Target;
        }

        // WiX stores File identifiers inside the cabinet. Match Package.Id,
        // and take every destination exclusively from the embedded manifest.
        static void Unpack(string package, string stage, Action<Step> update, CancellationToken stop) {
            var targets = new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
            var hashes = new Dictionary<string,string>();
            using (var reader = new StreamReader(Assembly.GetExecutingAssembly().GetManifestResourceStream("files.sha256"))) {
                string line;
                while ((line = reader.ReadLine()) != null) {
                    string relative = line.Substring(66);
                    var path = Path.GetFullPath(Path.Combine(stage,relative));
                    if (!path.StartsWith(stage + "\\",StringComparison.OrdinalIgnoreCase) || path.Length >= 260)
                        throw new IOException("Choose a shorter folder path for Tsuki.");
                    using (var name = new MemoryStream(Encoding.UTF8.GetBytes(relative.ToLowerInvariant())))
                        targets.Add("F" + Engine.Hash(name).Substring(0,30),path);
                    hashes.Add(path,line.Substring(0,64));
                }
            }
            int offset = Marshal.OffsetOf(typeof(CabinetEntry),"Target").ToInt32();
            Msi.ReadCabinets(package,stop,cabinet => {
                Exception failure = null;
                bool ok = SetupIterateCabinet(cabinet,0,(context,message,first,second) => {
                    if (message == 0x12) return 13; // No external cabinets.
                    if (message != 0x11) return 0; // SPFILENOTIFY_FILEINCABINET
                    try {
                        stop.ThrowIfCancellationRequested();
                        var id = Marshal.PtrToStringUni(Marshal.ReadIntPtr(first));
                        string path;
                        if (!targets.TryGetValue(id,out path)) throw new InvalidDataException("Unexpected package file.");
                        targets.Remove(id);
                        Directory.CreateDirectory(Path.GetDirectoryName(path));
                        Marshal.Copy((path + "\0").ToCharArray(),0,IntPtr.Add(first,offset),path.Length+1);
                        return 1; // FILEOP_DOIT
                    } catch (Exception ex) { failure = ex; return 0; }
                },IntPtr.Zero);
                if (failure != null) throw failure;
                if (!ok) throw new Win32Exception(Marshal.GetLastWin32Error());
            });
            if (targets.Count != 0) throw new InvalidDataException("The portable copy is incomplete.");
            int count = 0, last = -1;
            foreach (var file in hashes) {
                stop.ThrowIfCancellationRequested();
                if (Engine.FileHash(file.Key) != file.Value) throw new InvalidDataException("Could not verify " + file.Key);
                int percent = ++count * 100 / hashes.Count;
                if (percent != last) update(new Step("Checking portable files",last = percent));
            }
        }

        internal static void Create(Plan plan, string package, Action<Step> update, CancellationToken stop) {
            string root = plan.Root;
            if (Directory.Exists(root) && Directory.EnumerateFileSystemEntries(root).Any())
                throw new IOException("Choose an empty folder. Setup leaves existing files and settings untouched.");
            string cabinet = Path.ChangeExtension(package,"cab");
            string stage = Path.Combine(Path.GetDirectoryName(root),".tsuki-" + Guid.NewGuid().ToString("N"));
            try {
                Directory.CreateDirectory(stage);
                update(new Step("Unpacking Tsuki"));
                Unpack(package,stage,update,stop);
                File.Delete(Path.Combine(stage,"InstallerUpdates.exe"));
                File.WriteAllBytes(Path.Combine(stage,"portable.dat"),new byte[0]);
                Directory.CreateDirectory(Path.Combine(stage,"data"));
                var channel = plan.Channel ?? (Product.Version.Contains("-") ? ReleaseChannel.Preview : ReleaseChannel.Stable);
                File.WriteAllText(Path.Combine(stage,"data","setup.ini"),"[General]\r\nPendingChannel=" +
                    ReleaseChannel.Parse(channel) + "\r\n");
                stop.ThrowIfCancellationRequested();
                update(new Step("Finishing the portable copy",-1,false));
                if (!Directory.Exists(root)) Directory.Move(stage,root);
                else {
                    // Preserve the existing empty directory and its permissions.
                    foreach (var item in new DirectoryInfo(stage).GetFileSystemInfos()) {
                        string dest = Path.Combine(root,item.Name);
                        if (item is DirectoryInfo dir) dir.MoveTo(dest);
                        else ((FileInfo)item).MoveTo(dest);
                    }
                }
            } finally {
                try { File.Delete(cabinet); }
                catch (IOException) { }
                if (Directory.Exists(stage)) Directory.Delete(stage,true);
            }
        }
    }
}
