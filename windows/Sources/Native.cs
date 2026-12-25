using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;

namespace MiniJosh
{
    /// Everything that talks to Windows directly.
    static class Native
    {
        [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; public POINT(int x, int y) { X = x; Y = y; } }
        [StructLayout(LayoutKind.Sequential)] public struct SIZE { public int W, H; public SIZE(int w, int h) { W = w; H = h; } }
        [StructLayout(LayoutKind.Sequential, Pack = 1)] public struct BLEND { public byte Op, Flags, Alpha, Format; }
        [StructLayout(LayoutKind.Sequential)] struct MEM
        {
            public uint Length, Load;
            public ulong TotalPhys, AvailPhys, TotalPage, AvailPage, TotalVirtual, AvailVirtual, AvailExt;
        }
        [StructLayout(LayoutKind.Sequential)] struct LASTINPUT { public uint Size, Time; }

        [DllImport("user32.dll")] static extern bool UpdateLayeredWindow(IntPtr h, IntPtr dst, ref POINT pos, ref SIZE size, IntPtr src, ref POINT srcPos, int key, ref BLEND blend, int flags);
        [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
        [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
        [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr dc);
        [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr dc);
        [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc, IntPtr o);
        [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr o);
        [DllImport("kernel32.dll")] static extern bool GetSystemTimes(out long idle, out long kernel, out long user);
        [DllImport("kernel32.dll")] static extern bool GlobalMemoryStatusEx(ref MEM m);
        [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LASTINPUT i);
        [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
        /// True while a mouse button is held anywhere, also in other apps.
        public static bool MouseHeld { get { return ((GetAsyncKeyState(1) | GetAsyncKeyState(2)) & 0x8000) != 0; } }
        [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
        delegate bool EnumProc(IntPtr h, IntPtr l);
        [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
        [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
        [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);
        [DllImport("user32.dll")] static extern int GetWindowTextLength(IntPtr h);
        [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern IntPtr CreateFile(string name, uint access, uint share, IntPtr sec, uint how, uint flags, IntPtr template);
        [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
        [DllImport("kernel32.dll")] static extern bool DeviceIoControl(IntPtr h, uint code, byte[] input, int inSize, byte[] output, int outSize, out int got, IntPtr o);

        /// Puts a see-through picture on the screen as a window.
        public static void Show(IntPtr window, Bitmap picture, int x, int y)
        {
            IntPtr screen = GetDC(IntPtr.Zero), dc = CreateCompatibleDC(screen), bmp = IntPtr.Zero, old = IntPtr.Zero;
            try
            {
                bmp = picture.GetHbitmap(Color.FromArgb(0));
                old = SelectObject(dc, bmp);
                var pos = new POINT(x, y); var size = new SIZE(picture.Width, picture.Height); var zero = new POINT(0, 0);
                var blend = new BLEND { Op = 0, Flags = 0, Alpha = 255, Format = 1 };
                UpdateLayeredWindow(window, screen, ref pos, ref size, dc, ref zero, 0, ref blend, 2);
            }
            finally
            {
                if (bmp != IntPtr.Zero) { SelectObject(dc, old); DeleteObject(bmp); }
                DeleteDC(dc);
                ReleaseDC(IntPtr.Zero, screen);
            }
        }

        public static double SecondsAway()
        {
            var i = new LASTINPUT(); i.Size = (uint)Marshal.SizeOf(i);
            return GetLastInputInfo(ref i) ? unchecked((uint)Environment.TickCount - i.Time) / 1000.0 : 0;
        }

        public static double MemoryLoad()
        {
            var m = new MEM(); m.Length = (uint)Marshal.SizeOf(m);
            return GlobalMemoryStatusEx(ref m) ? m.Load : 0;
        }

        [DllImport("kernel32.dll")] static extern ulong GetTickCount64();
        public static int DaysSinceRestart() { return (int)(GetTickCount64() / 86400000); }

        static long lastIdle, lastAll;
        public static double CpuLoad()
        {
            long idle, kernel, user;
            if (!GetSystemTimes(out idle, out kernel, out user)) return 0;
            long all = kernel + user;                       // kernel time already includes idle time
            double r = lastAll > 0 && all > lastAll ? 100.0 * (1 - (double)(idle - lastIdle) / (all - lastAll)) : 0;
            lastIdle = idle; lastAll = all;
            return Math.Max(0, Math.Min(100, r));
        }

        static uint PidOf(IntPtr h) { uint p; GetWindowThreadProcessId(h, out p); return p; }
        public static uint ActivePid() { return PidOf(GetForegroundWindow()); }

        /// Normal app windows: visible, titled, not owned by another window.
        static Dictionary<IntPtr, uint> Windows()
        {
            var d = new Dictionary<IntPtr, uint>();
            EnumWindows((h, l) => { if (IsWindowVisible(h) && GetWindow(h, 4) == IntPtr.Zero && GetWindowTextLength(h) > 0) d[h] = PidOf(h); return true; }, IntPtr.Zero);
            return d;
        }

        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int max);
        public static string ActiveTitle() { var s = new StringBuilder(300); GetWindowText(GetForegroundWindow(), s, 300); return s.ToString(); }

        public static HashSet<uint> PidsWithWindows() { return new HashSet<uint>(Windows().Values); }

        static HashSet<uint> Pids(string name)
        {
            var s = new HashSet<uint>();
            foreach (Process p in Process.GetProcessesByName(name)) using (p) s.Add((uint)p.Id);
            return s;
        }

        /// The same as pressing X on each window. Never kills, so apps can ask about unsaved work.
        public static void CloseApp(string name)
        {
            var pids = Pids(name);
            foreach (var w in Windows()) if (pids.Contains(w.Value)) PostMessage(w.Key, 0x0010, IntPtr.Zero, IntPtr.Zero);
        }

        public static bool HasWindows(string name) { var p = Pids(name); return Windows().Values.Any(p.Contains); }
        public static bool IsRunning(string name) { return Pids(name).Count > 0; }

        /// USB sticks, USB disks and memory cards. Not the PC's own disks or network drives.
        public static bool IsExternal(DriveInfo d)
        {
            if (d.DriveType == DriveType.Removable) return true;
            if (d.DriveType != DriveType.Fixed) return false;
            IntPtr h = CreateFile(@"\\.\" + d.Name.Substring(0, 2), 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
            if (h == new IntPtr(-1)) return false;
            try
            {
                var o = new byte[1024]; int got;            // IOCTL_STORAGE_QUERY_PROPERTY
                if (!DeviceIoControl(h, 0x2D1400, new byte[12], 12, o, o.Length, out got, IntPtr.Zero) || got < 32) return false;
                int bus = BitConverter.ToInt32(o, 28);
                return bus == 7 || bus == 4 || bus == 12 || bus == 13;     // USB, FireWire, SD, MMC
            }
            finally { CloseHandle(h); }
        }

        /// Explorer's own Eject command. If a file is open, Windows refuses.
        public static void Eject(string letter)
        {
            Type t = Type.GetTypeFromProgID("Shell.Application");
            object shell = Activator.CreateInstance(t);
            var call = System.Reflection.BindingFlags.InvokeMethod;
            object pc = t.InvokeMember("NameSpace", call, null, shell, new object[] { 17 });
            object drive = pc.GetType().InvokeMember("ParseName", call, null, pc, new object[] { letter + "\\" });
            drive.GetType().InvokeMember("InvokeVerb", call, null, drive, new object[] { "Eject" });
        }
    }

    /// Windows' own temperature reading. Many PCs don't offer it: then this stays quiet.
    static class Heat
    {
        static int misses;
        static DateTime next;
        static bool hot;

        public static bool IsHot()
        {
            if (misses > 2 || DateTime.UtcNow < next) return hot;
            next = DateTime.UtcNow.AddSeconds(30);
            try
            {
                bool now = false;
                using (var q = new System.Management.ManagementObjectSearcher("SELECT Temperature, PercentPassiveLimit FROM Win32_PerfFormattedData_Counters_ThermalZoneInformation"))
                using (var found = q.Get())
                    foreach (System.Management.ManagementBaseObject z in found)
                        using (z)
                        {
                            double kelvin = Convert.ToDouble(z["Temperature"]), limit = Convert.ToDouble(z["PercentPassiveLimit"]);
                            if (kelvin >= 363 && kelvin < 400 || limit > 0 && limit < 90) now = true;     // 90 C, or already slowed down
                        }
                hot = now;
                misses = 0;
            }
            catch (Exception) { misses++; hot = false; }
            return hot;
        }
    }

    /// Reads which apps use what. Runs on a background thread.
    class Sampler
    {
        class Seen { public TimeSpan Cpu; public DateTime At; }
        Dictionary<int, Seen> before = new Dictionary<int, Seen>();
        readonly HashSet<int> denied = new HashSet<int>();
        readonly Dictionary<string, string> titles = new Dictionary<string, string>();
        static readonly HashSet<string> system = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
            { "explorer", "ApplicationFrameHost", "TextInputHost", "ShellExperienceHost", "StartMenuExperienceHost", "SearchHost", "SearchApp", "LockApp", "SystemSettings", "MiniJosh", "Taskmgr" };

        public Snapshot Read()
        {
            var s = new Snapshot { Cpu = Native.CpuLoad(), Mem = Native.MemoryLoad(), Hot = Heat.IsHot() };
            var windows = Native.PidsWithWindows();
            uint active = Native.ActivePid();
            var now = new Dictionary<int, Seen>();
            var apps = new Dictionary<string, AppUse>();
            foreach (Process p in Process.GetProcesses())
            {
                using (p)
                {
                    try
                    {
                        if (p.Id == 0) continue;
                        string n = p.ProcessName;
                        AppUse a;
                        if (!apps.TryGetValue(n, out a)) apps[n] = a = new AppUse { Name = n, Title = n };
                        a.MemMB += p.WorkingSet64 / 1048576.0;
                        bool win = windows.Contains((uint)p.Id) && !system.Contains(n);
                        if (win) { a.HasWindow = true; a.Title = Title(p, n); }
                        if (p.Id == active) a.Active = true;
                        if (denied.Contains(p.Id)) continue;
                        try
                        {
                            var t = new Seen { Cpu = p.TotalProcessorTime, At = DateTime.UtcNow };
                            now[p.Id] = t;
                            Seen b;
                            if (before.TryGetValue(p.Id, out b) && t.Cpu >= b.Cpu && t.At > b.At)
                                a.Cpu += (t.Cpu - b.Cpu).TotalSeconds / (t.At - b.At).TotalSeconds / Environment.ProcessorCount * 100;
                        }
                        catch (System.ComponentModel.Win32Exception) { denied.Add(p.Id); }
                    }
                    catch (InvalidOperationException) { }              // it closed while we looked
                    catch (System.ComponentModel.Win32Exception) { }
                }
            }
            before = now;
            s.Apps = apps.Values.OrderByDescending(a => a.MemMB).ToList();
            return s;
        }

        string Title(Process p, string name)
        {
            string t;
            if (titles.TryGetValue(name, out t)) return t;
            try { t = p.MainModule.FileVersionInfo.FileDescription; } catch { t = null; }
            if (string.IsNullOrWhiteSpace(t)) t = name;
            return titles[name] = t.Trim();
        }
    }
}
