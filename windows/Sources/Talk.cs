using System;
using System.Collections.Generic;
using System.Linq;

namespace MiniJosh
{
    public enum Kind { None, Movie, Browser, Photo, Video, Code, Music, Chat, Call, Office, Ai }

    public class Remark { public string Line; public Kind Kind; }

    /// Decides when to comment on what you are doing.
    public class Companion
    {
        class Words { public Kind Kind; public string[] Match, Lines; }

        // What he says. Add your own lines here.
        static readonly Words[] All =
        {
            new Words { Kind = Kind.Movie, Match = new[] { "vlc", "iina", "quicktime", "mpc-hc", "potplayer", "wmplayer", "media player", "netflix", "=tv", "=video.ui", "=mpv" },
                Lines = new[] { "Eii chale, what movie is that? Make we watch errr!", "Ei, is it sweet? Let me sit and watch small.", "Chale, where is the popcorn?", "Who is the bad guy in this one?" } },
            new Words { Kind = Kind.Browser, Match = new[] { "chrome", "safari", "firefox", "msedge", "microsoft edge", "brave", "=arc", "=opera" },
                Lines = new[] { "Eii, you opened {app}! Chale, try search good things ooo.", "{app} time! Don't open 50 tabs ooo, the memory will cry.", "What are we searching today, chale?" } },
            new Words { Kind = Kind.Photo, Match = new[] { "photoshop", "lightroom", "illustrator", "capture one", "captureone", "joshgrade" },
                Lines = new[] { "Ei, editing time! Save small small ooo.", "Chale, make the skin tones clean wai.", "{app} is open. This one will be a fine picture!" } },
            new Words { Kind = Kind.Video, Match = new[] { "premiere", "after effects", "afterfx", "resolve", "final cut", "capcut" },
                Lines = new[] { "Video work! This one is heavy ooo. Close the apps you're not using.", "Ei, director! Save before you export wai." } },
            new Words { Kind = Kind.Code, Match = new[] { "visual studio", "xcode", "cursor", "android studio", "antigravity", "devenv", "=code" },
                Lines = new[] { "Let's code, chale! Commit small small ooo.", "Ei, who wrote this bug? Let's fix it.", "{app} is open. Today we build something big!" } },
            new Words { Kind = Kind.Music, Match = new[] { "spotify", "itunes", "=music" },
                Lines = new[] { "Ei, play the jam! Let me dance small.", "Chale, increase the volume small!" } },
            new Words { Kind = Kind.Chat, Match = new[] { "whatsapp", "telegram", "discord", "slack", "=messages" },
                Lines = new[] { "Who are we chatting with, chale?", "Reply them quick, then come back to work ooo." } },
            new Words { Kind = Kind.Call, Match = new[] { "zoom", "facetime", "teams" },
                Lines = new[] { "You're on a call ooo. Let me be quiet." } },
            new Words { Kind = Kind.Office, Match = new[] { "microsoft word", "winword", "excel", "powerpoint", "powerpnt", "keynote", "=pages", "=numbers" },
                Lines = new[] { "Office work! Press save small small ooo.", "Chale, let's finish this one today." } },
            new Words { Kind = Kind.Ai, Match = new[] { "claude", "chatgpt" },
                Lines = new[] { "Ei, you're talking to {app}! Ask good questions ooo." } }
        };
        const string Save = "Chale, have you saved? Press {key} now now.";
        static readonly string[] Rest = { "Chale, you've been here for {h} hours. Stand up small, drink water.", "{h} hours on the machine! Rest your eyes small wai." };
        static readonly string[] Late = { "Chale, it's late ooo. Save your work and go and sleep small." };

        readonly Random dice = new Random();
        readonly Dictionary<string, double> said = new Dictionary<string, double>();
        double lastAt = -1e9, before = -1e9, since, work, sitting, restAt = 7200;
        string front = "";

        /// Matches part of the name, or the whole name when written with "=".
        public static Kind KindOf(string app)
        {
            string n = app.ToLowerInvariant();
            Words w = All.FirstOrDefault(x => x.Match.Any(m => m[0] == '=' ? n == m.Substring(1) : n.Contains(m)));
            return w == null ? Kind.None : w.Kind;
        }

        /// "Adobe Photoshop 2024" -> "Photoshop"
        public static string Short(string app)
        {
            int n;
            return string.Join(" ", app.Split(' ').Where(p => p != "Google" && p != "Microsoft" && p != "Adobe" && !int.TryParse(p, out n)).ToArray());
        }

        string Any(string[] l) { return l[dice.Next(l.Length)]; }

        bool Ready(string key, double now, double every)
        {
            double t;
            if (said.TryGetValue(key, out t) && now - t < every) return false;
            said[key] = lastAt = now;
            return true;
        }

        /// Call every few seconds. now is in seconds.
        public Remark Look(string process, string title, bool movie, bool hot, int hour, double away, string key, double now)
        {
            double gap = Math.Min(15, Math.Max(0, now - before));
            before = now;
            if (away > 300) { sitting = 0; restAt = 7200; } else sitting += gap;
            if (away >= 120 && !movie) return null;
            if (process != front) { front = process; since = now; }
            Kind k = movie ? Kind.Movie : KindOf(process);
            if (k == Kind.Photo || k == Kind.Video || k == Kind.Code || k == Kind.Office) work += gap;
            if (now - since < 3 || now - lastAt < 40) return null;

            if (k != Kind.None && Ready(k == Kind.Movie ? "movie" : process, now, k == Kind.Movie ? 1500 : 2700))
                return new Remark { Kind = k, Line = Any(All.First(x => x.Kind == k).Lines).Replace("{app}", Short(title)) };
            if (k == Kind.Call || k == Kind.Movie) return null;           // don't nag during these
            if (work >= 2700) { work = 0; lastAt = now; return new Remark { Line = Save.Replace("{key}", key) }; }
            if (sitting >= restAt)
            {
                int h = (int)(sitting / 3600);
                restAt = sitting + 3600; lastAt = now;
                return new Remark { Line = Any(Rest).Replace("{h}", h.ToString()) };
            }
            if ((hour >= 23 || hour < 5) && Ready("late", now, 28800)) return new Remark { Line = Any(Late) };
            return null;
        }
    }

    /// Clear advice, with numbered steps.
    public static class Advice
    {
        public static string Heat(string busy, bool screen)
        {
            var s = new List<string> { "Put the laptop on a hard table, not on a bed, cloth or your lap, so cool air can pass under it.",
                "Don't cover the back or the sides where the hot air comes out." };
            if (busy != null) s.Add("Close or pause " + busy + ". It's working the hardest.");
            if (screen) s.Add("Set the HDMI screen to 1080p, or unplug it for some time.");
            return "Chale, save your work ooo! The machine is heating up, and it slows itself down to cool.\n\nDo this:\n"
                + string.Join("\n", s.Select((x, i) => (i + 1) + ". " + x).ToArray());
        }
    }
}
