using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;
using Timer = System.Windows.Forms.Timer;

namespace MiniJosh
{
    /// Remembers choices in one small text file.
    class Settings
    {
        readonly string file;
        readonly Dictionary<string, string> d = new Dictionary<string, string>();
        public Settings(string file)
        {
            this.file = file;
            if (File.Exists(file)) foreach (string l in File.ReadAllLines(file)) { int i = l.IndexOf('='); if (i > 0) d[l.Substring(0, i)] = l.Substring(i + 1); }
        }
        public string Get(string k, string other) { string v; return d.TryGetValue(k, out v) ? v : other; }
        public bool On(string k) { return Get(k, "") == "1"; }
        public void Set(string k, string v) { d[k] = v; try { File.WriteAllLines(file, d.Select(p => p.Key + "=" + p.Value)); } catch (IOException) { } }
        public void Flip(string k) { Set(k, On(k) ? "0" : "1"); }
    }

    class Buddy : ApplicationContext
    {
        // Settings you can change
        const int CheckEvery = 10;               // seconds between checks
        const double UnusedAfter = 45 * 60;      // an app counts as unused after this long
        const double UnusedMinMB = 150;          // ignore small apps
        const double SnoozeHours = 2;            // "Not now" lasts this long
        const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";

        readonly string log, faceFile;
        readonly Settings set;
        readonly PetForm pet;
        readonly Play play;
        readonly Bubble bubble = new Bubble(false), chatter = new Bubble(true);
        readonly NotifyIcon tray = new NotifyIcon();
        readonly ContextMenuStrip menu = new ContextMenuStrip();
        readonly Sampler sampler = new Sampler();
        readonly BatteryWatch battery = new BatteryWatch();
        readonly Dictionary<string, double> unused = new Dictionary<string, double>();
        readonly Dictionary<string, DateTime> quiet = new Dictionary<string, DateTime>();
        readonly List<string> news = new List<string>();
        readonly List<Timer> timers = new List<Timer>();
        Dictionary<string, Drive> drives;         // null until the first look
        Snapshot now = new Snapshot();
        int ticks, bad, screens = Screen.AllScreens.Length;
        DateTime lastAlert = DateTime.MinValue, newsAt;
        Mood lastMood = Mood.Happy;
        bool sampling, looking;
        string ejecting;
        readonly Companion companion = new Companion();
        bool watchingMovie, updating;
        Release update;
        DateTime updateAskAt = DateTime.MinValue;
        DateTime hushUntil = DateTime.MinValue;

        public Buddy(string home)
        {
            string data = Path.Combine(home, "data");
            Directory.CreateDirectory(data);
            log = Path.Combine(data, "history.csv");
            faceFile = Path.Combine(data, "face.png");
            set = new Settings(Path.Combine(data, "settings.txt"));

            pet = new PetForm(Path.Combine(home, "Resources"));
            int tone; if (int.TryParse(set.Get("tone", "2"), out tone) && tone >= 0 && tone < 4) pet.Tone = tone;
            LoadFace();
            play = new Play(pet);
            play.Roam = () => !set.On("bottomOnly");
            play.Speak = line => { chatter.Hide1(); if (line != null && !set.On("noTalk") && !bubble.Visible && pet.Visible && DateTime.Now > hushUntil) chatter.Say(line, pet.OnScreen, Math.Max(3.5, line.Length * 0.09)); };
            play.Moved = () => { if (chatter.Visible) chatter.Follow(pet.OnScreen); };
            pet.Grabbed = () => play.Stop(false);
            pet.Clicked = ShowStatus;
            pet.Dropped = () => { bubble.Hide1(); play.Settle(); if (set.On("bottomOnly") && Energy != "still") play.Fall(); };
            pet.MenuWanted = p => { Fill(); Native.SetForegroundWindow(pet.Handle); menu.Show(p); };
            Resize(Number("size", 0.75));
            GoHome();
            pet.Show();

            tray.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            tray.Text = "Mini Josh";
            tray.ContextMenuStrip = menu;
            tray.Visible = true;
            tray.MouseClick += (s, e) => { if (e.Button == MouseButtons.Left) { if (!pet.Visible) { GoHome(); pet.Show(); } ShowStatus(); } };
            menu.Opening += (s, e) => { Fill(); e.Cancel = false; };

            Every(0.05, CloseMenuOutside);
            Every(CheckEvery, Check);
            Every(1, Entertain);
            Every(3, LookAround);
            Every(3, LookAtWork);
            Every(6 * 3600, () => CheckForUpdate(false));
            After(45, () => CheckForUpdate(false));
            Every(6, BlinkOnce);
            Check(); LookAround();
            if (set.Get("updatedTo", "") == Release.Mine.ToString()) { set.Set("updatedTo", ""); Say("Ei, I'm the new me! Your settings are still here.", 8); return; }
            Say("Chale, I'm here! I'll watch your PC and tell you when something is slowing it down. Click me any time, or pick me up and drop me!", 8);
        }

        void Every(double seconds, Action run) { var t = new Timer { Interval = (int)(seconds * 1000) }; t.Tick += delegate { run(); }; t.Start(); timers.Add(t); }
        void After(double seconds, Action run) { var t = new Timer { Interval = (int)(seconds * 1000) }; t.Tick += delegate { t.Dispose(); run(); }; t.Start(); }
        void OnUi(Action a) { try { if (pet.IsHandleCreated) pet.BeginInvoke(a); } catch (InvalidOperationException) { } }
        double Number(string k, double other) { double v; return double.TryParse(set.Get(k, ""), System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out v) ? v : other; }
        string Energy { get { return set.Get("energy", "playful"); } }

        // ---- Watching

        void Check()
        {
            if (sampling) return;
            sampling = true;
            bool two = Screen.AllScreens.Length > 1;
            ThreadPool.QueueUserWorkItem(delegate
            {
                Snapshot s = null;
                try { s = sampler.Read(); } catch (Exception) { }     // one bad reading must not stop him
                OnUi(() => { sampling = false; if (s != null) { s.SecondScreen = two; Got(s); } });
            });
        }

        void Got(Snapshot s)
        {
            now = s; ticks++;
            Mood m = Core.MoodOf(s);
            if (pet.Mood != m) { pet.Mood = m; pet.Refresh1(); }
            tray.Text = "Mini Josh: memory " + (int)s.Mem + "%, processor " + (int)s.Cpu + "%";
            if (ticks % 6 == 0) WriteLog(s);
            if (Native.SecondsAway() < 120)       // only count time when you're at the PC
            {
                var open = s.Apps.Where(a => a.HasWindow).ToList();
                foreach (string gone in unused.Keys.Except(open.Select(a => a.Name)).ToList()) unused.Remove(gone);
                foreach (AppUse a in open) { double t; unused.TryGetValue(a.Name, out t); unused[a.Name] = a.Active ? 0 : t + CheckEvery; }
            }
            bad = m == Mood.Happy ? 0 : bad + 1;
            if (bad >= 3)
            {
                bool worse = m == Mood.Panic && lastMood == Mood.Worried;
                if (!bubble.Visible && (worse || (DateTime.Now - lastAlert).TotalSeconds > (m == Mood.Panic ? 300 : 900)))
                { lastAlert = DateTime.Now; lastMood = m; Warn(s); return; }
            }
            if (m == Mood.Happy) lastMood = Mood.Happy;
            if (!bubble.Visible) OfferUnused(s);
        }

        void WriteLog(Snapshot s)
        {
            try
            {
                var f = new FileInfo(log);
                if (f.Exists && f.Length > 1500000) { var l = File.ReadAllLines(log); File.WriteAllLines(log, l.Skip(l.Length / 2)); }
                File.AppendAllText(log, Core.LogLine(s, (long)(DateTime.UtcNow - new DateTime(1970, 1, 1)).TotalSeconds) + Environment.NewLine);
            }
            catch (IOException) { }
        }

        HashSet<string> Never { get { return new HashSet<string>(set.Get("never", "WindowsTerminal|cmd|powershell|Claude|Spotify").Split(new[] { '|' }, StringSplitOptions.RemoveEmptyEntries)); } }
        void SaveNever(HashSet<string> n) { set.Set("never", string.Join("|", n.OrderBy(x => x).ToArray())); }
        bool MayClose(AppUse a) { DateTime t; return a.HasWindow && !a.Active && !Never.Contains(a.Name) && !(quiet.TryGetValue(a.Name, out t) && t > DateTime.Now); }

        void Warn(Snapshot s)
        {
            if ((s.Mem >= 88 || s.Hot) && IdleApps().Count >= 2)
            {
                OfferRefresh(s.Mem >= 88 ? "Chale, memory is almost full ooo. Let me refresh the PC."
                    : "Chale, save your work ooo! The machine is heating up. Put it on a hard table so cool air can pass under it, and let me refresh it.");
                return;
            }
            if (s.Mem >= 88)
            {
                AppUse big = s.Apps.Where(MayClose).OrderByDescending(a => a.MemMB).FirstOrDefault();
                if (big != null && big.MemMB > 200)
                    Ask("Chale, memory is almost full. " + big.Title + " is holding about " + Core.Size(big.MemMB) + " and you're not on it. Should I close it?", big);
                else
                    Say("Chale, memory is almost full ooo, so everything will be slow.\n\nDo this:\n1. Close browser tabs you're not reading.\n2. Close apps you've finished with.\n3. If it's still slow, save your work and restart the PC.\n\nBiggest now: " + string.Join(", ", s.Apps.Take(3).Select(a => a.Title + " " + Core.Size(a.MemMB)).ToArray()) + ".", 40);
                return;
            }
            AppUse top = s.Apps.OrderByDescending(a => a.Cpu).FirstOrDefault();
            if (top == null) return;
            if (s.Hot)
            {
                string text = Advice.Heat(top.Cpu > 8 ? top.Title : null, s.SecondScreen);
                if (MayClose(top) && top.Cpu > 8) Ask(text, top); else Say(text, 40);
                return;
            }
            if (MayClose(top)) Ask("Chale, " + top.Title + " is working the processor hard in the background. If it isn't exporting or rendering something, should I close it?", top);
            else Say("Chale, the machine is working very hard ooo! It's mostly " + top.Title + ". If you're exporting or rendering, just wait small. If not, save your work, close it and open it again.", 25);
        }

        void OfferUnused(Snapshot s)
        {
            double t;
            AppUse a = s.Apps.Where(x => MayClose(x) && unused.TryGetValue(x.Name, out t) && t >= UnusedAfter && x.MemMB >= UnusedMinMB && x.Cpu < 1)
                .OrderByDescending(x => x.MemMB).FirstOrDefault();
            if (a == null) return;
            if (set.On("autoClose")) Close(a, "You weren't using " + a.Title + ", so I closed it. About " + Core.Size(a.MemMB) + " back.");
            else Ask("You haven't touched " + a.Title + " for " + (int)(unused[a.Name] / 60) + " minutes and it's holding about " + Core.Size(a.MemMB) + ". Close it?", a);
        }

        // ---- Refresh

        /// Open apps you haven't touched for 10 minutes and that aren't busy with something.
        List<AppUse> IdleApps()
        {
            var never = Never;
            return now.Apps.Where(a => a.HasWindow && !a.Active && !never.Contains(a.Name) && a.Cpu < 1 && unused.ContainsKey(a.Name) && unused[a.Name] >= 600)
                .OrderByDescending(a => a.MemMB).ToList();
        }

        void OfferRefresh(string intro)
        {
            var list = IdleApps();
            Say(intro + "\n\nI'll close the apps you're not using: " + Core.Names(list.Select(a => a.Title).ToList()) + ". They're holding about " + Core.Size(list.Sum(a => a.MemMB)) + ".", 60,
                Button("Refresh now", () => RefreshPc(list)), Button("Not now", () => { }));
        }

        void AskRefresh()
        {
            bubble.Hide1();
            if (IdleApps().Count > 0) { OfferRefresh("Let me refresh the PC."); return; }
            Say("There's no unused app to close right now. I count an app as unused after 10 minutes.\n\n"
                + (Core.RestartTip(Native.DaysSinceRestart()) ?? "If it still feels slow, close some browser tabs, or save your work and restart."), 15);
        }

        void RefreshPc(List<AppUse> list)
        {
            double before = now.Mem;
            foreach (AppUse a in list) { quiet[a.Name] = DateTime.Now.AddHours(SnoozeHours); Native.CloseApp(a.Name); }
            Say("Refreshing, wait small...", 14);
            After(8, () =>
            {
                var open = list.Where(a => Native.HasWindows(a.Name)).ToList();
                var back = list.Where(a => !open.Contains(a) && Native.IsRunning(a.Name)).Select(a => a.Title).ToList();
                Say(Core.Refreshed(before, Native.MemoryLoad(), list.Count - open.Count - back.Count, open.Select(a => a.Title).ToList(), back), 15);
            });
        }

        void Ask(string text, AppUse a)
        {
            quiet[a.Name] = DateTime.Now.AddHours(SnoozeHours);
            Say(text, 45, Button("Close it", () => Close(a, "Done, " + a.Title + " is closed.")), Button("Not now", () => { }),
                Button("Never", () => { var n = Never; n.Add(a.Name); SaveNever(n); Say("OK, I'll never offer to close " + a.Title + ".", 5); }));
        }

        void Close(AppUse a, string done)
        {
            quiet[a.Name] = DateTime.Now.AddHours(SnoozeHours);
            Native.CloseApp(a.Name);
            After(6, () => Say(Native.HasWindows(a.Name) ? a.Title + " is still open. It may be asking you to save something, so check it."
                : Native.IsRunning(a.Name) ? a.Title + "'s window is closed, but it still runs in the background. To stop it fully, right-click its icon near the clock and choose Quit." : done, 10));
        }

        // ---- Drives, charger, screens

        void LookAround()
        {
            int n = Screen.AllScreens.Length;
            if (n != screens)
            {
                Tell(n > screens ? "Second screen connected. I'll watch if the PC slows down." : "Second screen disconnected.");
                screens = n;
                play.Stop(true); play.Settle();
            }
            PowerStatus p = SystemInformation.PowerStatus;
            if ((p.BatteryChargeStatus & (BatteryChargeStatus.NoSystemBattery)) == 0 && p.BatteryChargeStatus != BatteryChargeStatus.Unknown && p.BatteryLifePercent <= 1)
            {
                string words = battery.Update((int)Math.Round(p.BatteryLifePercent * 100), p.PowerLineStatus != PowerLineStatus.Offline);
                if (words != null) Tell(words);
            }
            if (looking) return;
            looking = true;
            ThreadPool.QueueUserWorkItem(delegate { var d = FindDrives(); OnUi(() => { looking = false; if (d != null) GotDrives(d); }); });
        }

        static Dictionary<string, Drive> FindDrives()
        {
            try
            {
                var found = new Dictionary<string, Drive>();
                foreach (DriveInfo d in DriveInfo.GetDrives())
                {
                    try
                    {
                        if ((d.DriveType != DriveType.Removable && d.DriveType != DriveType.Fixed) || !d.IsReady || !Native.IsExternal(d)) continue;
                        string l = d.Name.Substring(0, 2);
                        found[l] = new Drive { Letter = l, Name = d.VolumeLabel.Length > 0 ? d.VolumeLabel : "USB drive", FreeMB = d.AvailableFreeSpace / 1e6, TotalMB = d.TotalSize / 1e6 };
                    }
                    catch (IOException) { }
                    catch (UnauthorizedAccessException) { }
                }
                return found;
            }
            catch (Exception) { return null; }
        }

        void GotDrives(Dictionary<string, Drive> d)
        {
            if (drives != null)
            {
                foreach (var x in d) if (!drives.ContainsKey(x.Key)) Tell(x.Value.Hello);
                foreach (var x in drives) if (!d.ContainsKey(x.Key) && x.Key != ejecting) Tell(x.Value.Label + " was removed.");
            }
            drives = d;
        }

        /// Windows' own Eject, never forced.
        void Eject(Drive d)
        {
            Say("Ejecting " + d.Label + ", wait small. Don't pull it out yet.", 20);
            ejecting = d.Letter;
            try { Native.Eject(d.Letter); } catch (Exception) { }
            int tries = 0;
            Action look = null;
            look = () => ThreadPool.QueueUserWorkItem(delegate
            {
                bool there; try { there = new DriveInfo(d.Letter).IsReady; } catch (Exception) { there = false; }
                OnUi(() =>
                {
                    if (there && ++tries < 8) { After(1, look); return; }
                    if (!there) { Say(d.Label + " is ejected. You can remove it now.", 12); After(8, () => ejecting = null); }
                    else { ejecting = null; Say("Chale, I couldn't eject " + d.Label + ". Something is still using it. Close its files and apps, then try again. Don't pull it out yet.", 14); }
                });
            });
            After(1, look);
        }

        // ---- Updates

        void CheckForUpdate(bool asked)
        {
            if (updating) return;
            ThreadPool.QueueUserWorkItem(delegate
            {
                Release r = Updater.Check();
                OnUi(() =>
                {
                    if (r != null && r.Version > Release.Mine) { update = r; if (asked) OfferUpdate(); }
                    else if (asked) Say(r == null ? "I couldn't check. Is the internet on?" : "I'm already the newest me!", 6);
                });
            });
        }

        void OfferUpdate()
        {
            Release r = update;
            updateAskAt = DateTime.Now.AddHours(24);
            Say("Chale, a new version of me is out!\n\n" + r.Note, 60, Button("Update now", () => Install(r)), Button("Later", () => { }));
        }

        void Install(Release r)
        {
            if (updating) return;
            updating = true;
            Say("Updating myself. It takes a minute, keep working.", 8);
            ThreadPool.QueueUserWorkItem(delegate
            {
                string problem = Updater.Install(r);
                OnUi(() =>
                {
                    updating = false;
                    if (problem != null) { Say(problem, 12); return; }
                    set.Set("updatedTo", r.Version.ToString());
                    Say("Done! Let me change my clothes small...", 5);
                    After(2, () => { tray.Visible = false; System.Diagnostics.Process.Start(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "MiniJosh.exe"), "--updated"); ExitThread(); });
                });
            });
        }

        // ---- Talking

        static KeyValuePair<string, Action> Button(string t, Action a) { return new KeyValuePair<string, Action>(t, a); }

        void Say(string text, double seconds, params KeyValuePair<string, Action>[] buttons)
        {
            play.Stop(true);
            if (!pet.Visible) { GoHome(); pet.Show(); }
            bubble.Say(text, pet.OnScreen, seconds, buttons);
        }

        /// Short news. Waits a moment, joins up, and never covers a question you haven't answered.
        void Tell(string text)
        {
            if (set.On("quietDevices") || !pet.Visible) return;
            if (news.Count == 0) newsAt = DateTime.Now.AddSeconds(1.5);
            news.Add(text);
        }

        void ShowStatus()
        {
            if (bubble.Visible) { bubble.Hide1(); return; }
            string word = now.Mem >= 95 ? "very full" : now.Mem >= 88 ? "getting full" : "fine";
            AppUse top = now.Apps.OrderByDescending(a => a.Cpu).FirstOrDefault();
            var t = new StringBuilder();
            t.Append("Memory " + (int)now.Mem + "% (" + word + ")\nProcessor " + (int)now.Cpu + "%\nSecond screen: " + (now.SecondScreen ? "connected" : "no") + "\n\nUsing the most memory:\n");
            foreach (AppUse a in now.Apps.Take(4)) t.Append("   " + a.Title + ": " + Core.Size(a.MemMB) + "\n");
            t.Append("Busiest: " + (top == null ? "-" : top.Title));
            Say(t.ToString(), 25, Button("Refresh", AskRefresh), Button("Why is it slow?", ShowReport));
        }

        void ShowReport()
        {
            string[] l; try { l = File.Exists(log) ? File.ReadAllLines(log) : new string[0]; } catch (IOException) { l = new string[0]; }
            MessageBox.Show(Core.Report(l), "Why is it slow?", MessageBoxButtons.OK, MessageBoxIcon.Information);
        }

        // ---- Moving

        static readonly string[] VideoSites = { "YouTube", "Netflix", "Prime Video", "Showmax", "Disney+" };

        /// Comments on what you're doing. Uses the app's name. For browsers it checks the window title for
        /// a video site; nothing is stored or sent anywhere.
        void LookAtWork()
        {
            if (set.On("noWatch") || !pet.Visible || bubble.Visible) return;
            string name;
            try { using (var p = System.Diagnostics.Process.GetProcessById((int)Native.ActivePid())) name = p.ProcessName; } catch (Exception) { return; }
            Kind k = Companion.KindOf(name);
            string window = k == Kind.Browser ? Native.ActiveTitle() : "";
            watchingMovie = k == Kind.Movie || VideoSites.Any(v => window.Contains(v));
            AppUse a = now.Apps.FirstOrDefault(x => x.Name == name);
            Remark r = companion.Look(name, a != null && a.HasWindow ? a.Title : name, watchingMovie, now.Hot, DateTime.Now.Hour, Native.SecondsAway(), "Ctrl + S", (DateTime.UtcNow - DateTime.MinValue).TotalSeconds);
            if (r == null || DateTime.Now < hushUntil) return;
            if (Energy == "still") play.Speak(r.Line);
            else play.Remark(r.Line, r.Kind == Kind.Movie ? Trick.Sit : r.Kind == Kind.Music ? Trick.Dance : Trick.Wave);
            if (r.Kind == Kind.Call) hushUntil = DateTime.Now.AddMinutes(30);
        }

        void Entertain()
        {
            if (news.Count > 0 && DateTime.Now >= newsAt && !bubble.Asking) { string t = string.Join("\n", news.ToArray()); news.Clear(); Say(t, 9); return; }
            if (update != null && !updating && DateTime.Now > updateAskAt && pet.Visible && !bubble.Visible && !menu.Visible && !watchingMovie && DateTime.Now > hushUntil) { OfferUpdate(); return; }
            if (Energy == "still" || !pet.Visible || bubble.Visible || menu.Visible || Native.MouseHeld) return;
            bool struggling = now.Mem >= 95 || now.Cpu >= 85;      // don't add to the problem
            bool quiet = watchingMovie || DateTime.Now < hushUntil;
            play.Beat(struggling || quiet || Energy == "calm", Native.SecondsAway() > 150 && !watchingMovie);
        }

        void BlinkOnce()
        {
            if (pet.Mood != Mood.Happy || pet.Face != null || !pet.Visible || play.Busy) return;
            pet.Blink = true; pet.Refresh1();
            After(0.15, () => { pet.Blink = false; pet.Refresh1(); });
        }

        void Resize(double size)
        {
            play.Stop(true);
            Rectangle o = pet.OnScreen;
            float dpi; using (var g = pet.CreateGraphics()) dpi = g.DpiX / 96f;
            pet.Resize1((float)size * dpi);
            pet.Spot = new Point(o.Left + o.Width / 2 - pet.Side / 2, o.Bottom - pet.Side);
            play.Settle();
        }

        void GoHome() { Rectangle a = Screen.PrimaryScreen.WorkingArea; pet.Spot = new Point(a.Right - pet.Side - 20, a.Bottom - pet.Side); play.Settle(); }

        void LoadFace()
        {
            pet.Face = null;
            if (!File.Exists(faceFile)) return;
            try { using (var s = new MemoryStream(File.ReadAllBytes(faceFile))) using (var i = Image.FromStream(s)) pet.Face = new Bitmap(i); } catch (Exception) { }
        }

        void PickFace()
        {
            using (var d = new OpenFileDialog { Title = "Pick a close-up photo of your face", Filter = "Photos|*.jpg;*.jpeg;*.png;*.bmp" })
            {
                if (d.ShowDialog() != DialogResult.OK) return;
                try
                {
                    using (var i = Image.FromFile(d.FileName))
                    {
                        if (i.PropertyIdList.Contains(0x112))            // phone photos carry their rotation
                        {
                            int r = i.GetPropertyItem(0x112).Value[0];
                            if (r == 3) i.RotateFlip(RotateFlipType.Rotate180FlipNone); else if (r == 6) i.RotateFlip(RotateFlipType.Rotate90FlipNone); else if (r == 8) i.RotateFlip(RotateFlipType.Rotate270FlipNone);
                        }
                        int s = Math.Min(i.Width, i.Height);
                        using (var o = new Bitmap(312, 312))
                        {
                            using (var g = Graphics.FromImage(o))
                            {
                                g.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic;
                                g.DrawImage(i, new Rectangle(0, 0, 312, 312), new Rectangle((i.Width - s) / 2, (i.Height - s) / 3, s, s), GraphicsUnit.Pixel);
                            }
                            o.Save(faceFile, System.Drawing.Imaging.ImageFormat.Png);
                        }
                    }
                    LoadFace(); pet.Refresh1();
                    Say("Now I look like you!", 5);
                }
                catch (Exception) { Say("I couldn't open that photo. Try a JPEG or PNG.", 8); }
            }
        }

        // ---- Menu

        static ToolStripMenuItem Item(string text, bool on, Action run) { var i = new ToolStripMenuItem(text.Replace("&", "&&")) { Checked = on }; i.Click += delegate { run(); }; return i; }
        static ToolStripMenuItem Group(string text, params ToolStripItem[] items) { var i = new ToolStripMenuItem(text); i.DropDownItems.AddRange(items); return i; }

        /// He never takes focus, so Windows doesn't always close his menu when you click elsewhere.
        void CloseMenuOutside()
        {
            if (!menu.Visible || !Native.MouseHeld || Over(menu)) return;
            menu.Close();
        }

        static bool Over(ToolStripDropDown d)
        {
            if (d.Bounds.Contains(Cursor.Position)) return true;
            foreach (ToolStripMenuItem i in d.Items.OfType<ToolStripMenuItem>())
                if (i.HasDropDownItems && i.DropDown.Visible && Over(i.DropDown)) return true;
            return false;
        }

        void Fill()
        {
            var m = menu.Items;
            m.Clear();
            m.Add(Item("How is my PC doing?", false, () => { bubble.Hide1(); ShowStatus(); }));
            m.Add(Item("Refresh my PC", false, AskRefresh));
            m.Add(Item("Why is it slow?", false, ShowReport));
            m.Add(new ToolStripSeparator());
            var list = drives == null ? new List<Drive>() : drives.Values.OrderBy(d => d.Letter).ToList();
            foreach (Drive d in list) { Drive x = d; m.Add(Item("Eject " + x.Label, false, () => Eject(x))); }
            if (list.Count == 0) m.Add(new ToolStripMenuItem("No drives to eject") { Enabled = false });
            m.Add(new ToolStripSeparator());
            m.Add(Item("Close unused apps without asking", set.On("autoClose"), () => set.Flip("autoClose")));
            m.Add(Item("Tell me when things connect", !set.On("quietDevices"), () => set.Flip("quietDevices")));
            var never = Never.OrderBy(x => x).Select(x => (ToolStripItem)Item(x, true, () => { var n = Never; n.Remove(x); SaveNever(n); })).ToArray();
            if (never.Length > 0) m.Add(Group("Never close (click to remove)", never));
            m.Add(new ToolStripSeparator());
            m.Add(Item("Use my photo as the face...", false, PickFace));
            if (pet.Face != null) m.Add(Item("Back to the cartoon face", false, () => { try { File.Delete(faceFile); } catch (IOException) { } pet.Face = null; pet.Refresh1(); }));
            var tones = new[] { "Light", "Tan", "Brown", "Dark" };
            m.Add(Group("Skin tone", tones.Select((t, i) => (ToolStripItem)Item(t, pet.Tone == i, () => { pet.Tone = i; set.Set("tone", i.ToString()); pet.Refresh1(); })).ToArray()));
            var sizes = new[] { new { T = "Tiny", V = "0.4" }, new { T = "Small", V = "0.55" }, new { T = "Medium", V = "0.75" }, new { T = "Big", V = "1" } };
            string size = set.Get("size", "0.75");
            m.Add(Group("Size", sizes.Select(s => (ToolStripItem)Item(s.T, size == s.V, () => { set.Set("size", s.V); bubble.Hide1(); Resize(Number("size", 0.75)); })).ToArray()));
            m.Add(Item("Walk everywhere", !set.On("bottomOnly"), () => set.Flip("bottomOnly")));
            m.Add(Item("Comment on what I'm doing", !set.On("noWatch"), () => set.Flip("noWatch")));
            m.Add(Item("Let him talk", !set.On("noTalk"), () => { set.Flip("noTalk"); chatter.Hide1(); }));
            var moods = new[] { new { T = "Playful", V = "playful" }, new { T = "Calm", V = "calm" }, new { T = "Stand still", V = "still" } };
            m.Add(Group("Energy", moods.Select(s => (ToolStripItem)Item(s.T, Energy == s.V, () => { set.Set("energy", s.V); play.Stop(true); })).ToArray()));
            m.Add(Group("Do a trick", Play.Names.Select(p => (ToolStripItem)Item(p.Value, false, () => { bubble.Hide1(); if (!pet.Visible) pet.Show(); play.Perform(p.Key); })).ToArray()));
            m.Add(Item(pet.Visible ? "Hide me" : "Show me", false, () => { if (pet.Visible) { bubble.Hide1(); play.Stop(true); pet.Hide(); } else { GoHome(); pet.Show(); pet.Refresh1(); } }));
            m.Add(new ToolStripSeparator());
            m.Add(Item("Start when I log in", StartsAtLogin, FlipLogin));
            m.Add(Item("Check for updates (this is version " + Release.Mine + ")", false, () => CheckForUpdate(true)));
            m.Add(Item("Quit Mini Josh", false, () => { tray.Visible = false; ExitThread(); }));
        }

        static bool StartsAtLogin { get { using (var k = Registry.CurrentUser.OpenSubKey(RunKey)) return k != null && k.GetValue("MiniJosh") != null; } }
        static void FlipLogin()
        {
            bool on = StartsAtLogin;
            using (var k = Registry.CurrentUser.CreateSubKey(RunKey)) { if (on) k.DeleteValue("MiniJosh", false); else k.SetValue("MiniJosh", "\"" + Application.ExecutablePath + "\""); }
        }
    }

    static class Program
    {
        [STAThread]
        static void Main(string[] args)
        {
            bool first;
            using (var one = new Mutex(true, "MiniJosh-one-only", out first))
            {
                if (!first)
                {
                    if (args.Length == 0 || args[0] != "--updated") return;
                    try { if (!one.WaitOne(15000)) return; } catch (AbandonedMutexException) { }     // the old me is leaving
                }
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                string home = AppDomain.CurrentDomain.BaseDirectory;
                try { File.Delete(Path.Combine(home, "MiniJosh.old")); } catch (Exception) { }
                Application.ThreadException += (s, e) => { try { File.AppendAllText(Path.Combine(home, "error.log"), DateTime.Now + " " + e.Exception + Environment.NewLine); } catch (IOException) { } };
                Application.Run(new Buddy(home));
            }
        }
    }
}
