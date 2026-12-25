// Pure logic: no windows in here, so it can be tested on its own.
// Written in C# 5 on purpose: that is the compiler every Windows PC already has.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace MiniJosh
{
    public enum Mood { Happy, Worried, Panic }

    public class AppUse
    {
        public string Name;          // process name, e.g. "chrome"
        public string Title;         // friendly name, e.g. "Google Chrome"
        public double Cpu;           // percent of the whole PC
        public double MemMB;
        public bool HasWindow;
        public bool Active;
    }

    public class Snapshot
    {
        public double Cpu;
        public double Mem;
        public bool SecondScreen, Hot;
        public List<AppUse> Apps = new List<AppUse>();
    }

    /// version.txt on GitHub: one "name=value" per line.
    public class Release
    {
        public const int Mine = 6;
        public int Version;
        public string Note, Hash;

        public static Release Parse(string text)
        {
            var d = new Dictionary<string, string>();
            foreach (string l in text.Split('\n')) { int i = l.IndexOf('='); if (i > 0) d[l.Substring(0, i)] = l.Substring(i + 1).Trim(); }
            int v; string h, n;
            if (!d.ContainsKey("version") || !int.TryParse(d["version"], out v) || !d.TryGetValue("windows", out h) || h.Length != 64) return null;
            d.TryGetValue("note", out n);
            n = n ?? "";
            return new Release { Version = v, Hash = h, Note = n.Length > 200 ? n.Substring(0, 200) : n };
        }
    }

    public class Drive
    {
        public string Letter;        // "E:"
        public string Name;
        public double FreeMB, TotalMB;

        static string Gb(double mb)
        {
            if (mb >= 1000000) return (mb / 1000000).ToString("0.0", CultureInfo.InvariantCulture) + " TB";
            if (mb >= 1000) return Math.Round(mb / 1000) + " GB";
            return Math.Round(mb) + " MB";
        }

        public string Label { get { return Name + " (" + Letter + ")"; } }

        public string Hello
        {
            get
            {
                if (TotalMB <= 0) return "Drive connected: " + Label + ".";
                string s = "Drive connected: " + Label + ". " + Gb(FreeMB) + " free of " + Gb(TotalMB) + ".";
                return FreeMB / TotalMB < 0.1 ? s + " Chale, it's nearly full!" : s;
            }
        }
    }

    /// Decides when the battery is worth mentioning. Each warning comes once per discharge.
    public class BatteryWatch
    {
        bool known, wasPlugged;
        int warned = 100;

        public string Update(int percent, bool plugged)
        {
            bool changed = known && wasPlugged != plugged;
            known = true;
            wasPlugged = plugged;
            if (plugged) warned = 100;
            if (changed && plugged) return "Charger connected. Battery at " + percent + "%.";
            if (changed && percent > 20) return "Charger removed. Battery at " + percent + "%.";
            if (plugged) return null;
            if (percent <= 10 && warned > 10) { warned = 10; return "Chale, battery is at " + percent + "%! Plug in now and save your work."; }
            if (percent <= 20 && warned > 20) { warned = 20; return "Battery is at " + percent + "%. Find your charger."; }
            return null;
        }
    }

    public static class Core
    {
        public static Mood MoodOf(Snapshot s)
        {
            if (s.Mem >= 95 || s.Cpu >= 95) return Mood.Panic;
            if (s.Mem >= 88 || s.Cpu >= 80 || s.Hot) return Mood.Worried;
            return Mood.Happy;
        }

        public static string Size(double mb)
        {
            return mb >= 1024 ? (mb / 1024).ToString("0.0", CultureInfo.InvariantCulture) + " GB" : Math.Round(mb) + " MB";
        }

        public static string Names(List<string> n)
        {
            return n.Count > 4 ? string.Join(", ", n.Take(4).ToArray()) + " and " + (n.Count - 4) + " more" : string.Join(", ", n.ToArray());
        }

        public static string Refreshed(double before, double after, int closed, List<string> open, List<string> background)
        {
            string t = closed == 0 ? "Nothing closed yet." : "Refreshed! I closed " + closed + (closed == 1 ? " app." : " apps.");
            if (closed > 0 && before - after >= 1) t += " Memory went from " + (int)before + "% to " + (int)after + "%.";
            if (open.Count > 0) t += "\n\nStill open: " + Names(open) + ". They may be asking you to save something, so check them.";
            if (background.Count > 0) t += "\n\nStill running near the clock: " + Names(background) + ". Right-click their icon there and choose Quit.";
            return t;
        }

        /// Restarting is the real refresh. Worth saying after a week.
        public static string RestartTip(int days)
        {
            return days >= 7 ? "The PC has been on for " + days + " days. Save your work and restart it: that's the real refresh." : null;
        }

        public static string LogLine(Snapshot s, long time)
        {
            var top = s.Apps.OrderByDescending(a => a.Cpu).FirstOrDefault();
            string name = top == null ? "" : top.Title.Replace(",", " ");
            return string.Join(",", new[] { time.ToString(), ((int)s.Cpu).ToString(), ((int)s.Mem).ToString(), s.SecondScreen ? "1" : "0", name });
        }

        class Side
        {
            public int N, Tight, Busy;
            public double Cpu, Mem;
            public Dictionary<string, int> Top = new Dictionary<string, int>();
            public double C { get { return N == 0 ? 0 : Cpu / N; } }
            public double M { get { return N == 0 ? 0 : Mem / N; } }
            public int Pct(int v) { return N == 0 ? 0 : v * 100 / N; }
            public string Text(string title)
            {
                if (N == 0) return title + ": nothing recorded yet";
                string usual = Top.OrderByDescending(p => p.Value).ThenBy(p => p.Key).First().Key;
                return title + " (" + N + " min recorded)\n   Processor " + (int)C + "%   Memory " + (int)M + "%\n   Short of memory " + Pct(Tight)
                    + "% of the time, processor very busy " + Pct(Busy) + "%\n   Usually busiest: " + usual;
            }
        }

        public static string Report(IEnumerable<string> lines)
        {
            Side one = new Side(), two = new Side();
            foreach (string l in lines)
            {
                string[] f = l.Split(',');
                long t; double c, m;
                if (f.Length != 5 || !long.TryParse(f[0], out t) || !double.TryParse(f[1], out c) || !double.TryParse(f[2], out m)) continue;
                Side s = f[3] == "1" ? two : one;
                s.N++; s.Cpu += c; s.Mem += m;
                if (m >= 88) s.Tight++;
                if (c >= 80) s.Busy++;
                int n; s.Top.TryGetValue(f[4], out n); s.Top[f[4]] = n + 1;
            }
            string r = one.Text("One screen") + "\n\n" + two.Text("With HDMI / second screen") + "\n\n";
            int total = one.N + two.N;
            if (total < 30) return r + "Give me at least 30 minutes before I say what is to blame. Keep working, I'm watching.";
            var why = new List<string>();
            if (one.N >= 30 && two.N >= 30)
            {
                if (two.C - one.C > 15) why.Add("SECOND SCREEN: the processor works much harder with it. Try a lower resolution or refresh rate in Settings > System > Display.");
                if (two.Pct(two.Tight) - one.Pct(one.Tight) > 15) why.Add("SECOND SCREEN: you run out of memory more often with it, probably because more apps are open.");
            }
            int tight = (one.Tight + two.Tight) * 100 / total, busy = (one.Busy + two.Busy) * 100 / total;
            if (tight > 25) why.Add("MEMORY is your main problem: it's nearly full " + tight + "% of the time. Close the apps I point out, and keep fewer browser tabs open.");
            if (busy > 25) why.Add("PROCESSOR: it's very busy " + busy + "% of the time. Look at the busiest app above.");
            if (why.Count == 0) why.Add("Memory and processor look fine so far. If it still feels slow, it may be heat or an old hard disk, which I can't see.");
            return r + string.Join("\n\n", why.ToArray());
        }
    }
}
