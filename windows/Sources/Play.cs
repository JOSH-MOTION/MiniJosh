using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Linq;
using System.Windows.Forms;

namespace MiniJosh
{
    enum Trick { Walk, Run, Jump, Backflip, Dance, Wave, Chase, Sit, Stand, Top, Drop }

    /// All the moving about. Every move is based on time, so it stays right on a slow PC.
    class Play
    {
        public static readonly Dictionary<Trick, string> Names = new Dictionary<Trick, string>
        {
            { Trick.Walk, "Walk" }, { Trick.Run, "Run" }, { Trick.Jump, "Jump" }, { Trick.Backflip, "Backflip" }, { Trick.Dance, "Dance" }, { Trick.Wave, "Wave" },
            { Trick.Chase, "Chase the mouse" }, { Trick.Sit, "Sit down" }, { Trick.Stand, "Stand small" }, { Trick.Top, "Climb to the top" }, { Trick.Drop, "Jump down" }
        };

        /// What he says. Add your own lines here.
        static readonly Dictionary<Trick, string[]> Lines = new Dictionary<Trick, string[]>
        {
            { Trick.Stand, new[] { "Chale, I want to stand small wai.", "Let me stand here small.", "I'm just standing ooo.", "Let me rest my legs small." } },
            { Trick.Sit, new[] { "OK, let me sit.", "Chale, let me sit small wai.", "I'm tired ooo. Let me sit.", "Let me check my phone small." } },
            { Trick.Wave, new[] { "Chale, how far?", "I'm here ooo!", "You're working hard ooo." } },
            { Trick.Walk, new[] { "Let me go round small.", "I'm just checking the place." } },
            { Trick.Run, new[] { "Let me stretch my legs ooo!" } },
            { Trick.Top, new[] { "I'm going up ooo!", "Let me see what's up there." } },
            { Trick.Drop, new[] { "I'm coming down ooo!" } },
            { Trick.Dance, new[] { "Ei, this is my song!", "Chale, let's dance small!" } }
        };

        readonly PetForm pet;
        readonly Random dice = new Random();
        readonly Timer timer = new Timer();
        readonly Stopwatch clock = new Stopwatch();
        Func<double, bool> step;
        DateTime nextAt = DateTime.Now;
        Trick? last;
        int? feet;                                   // where to land if a jump is cut short
        public bool Sleeping { get; private set; }
        public bool Busy { get { return step != null; } }
        public Func<bool> Roam = () => true;         // false: only along the bottom
        public Action Moved = delegate { };
        public Action<string> Speak = delegate { };  // null means stop talking

        public Play(PetForm pet)
        {
            this.pet = pet;
            timer.Tick += delegate { var s = step; if (s == null) { timer.Stop(); return; } bool more = s(clock.Elapsed.TotalSeconds); if (step != s) return; if (more) { pet.Refresh1(); Moved(); } else Finish(); };
        }

        // Where he may go.
        Rectangle Area { get { return Screen.FromRectangle(pet.OnScreen).WorkingArea; } }
        int MinX { get { return Area.Left - pet.Art.Left; } }
        int MaxX { get { return Math.Max(MinX, Area.Right - pet.Art.Right); } }
        int Top { get { return Area.Top - pet.Art.Top; } }
        int Floor { get { return Math.Max(Top, Area.Bottom - pet.Side); } }
        void Place(double x, double y) { pet.Spot = new Point((int)Math.Max(MinX, Math.Min(x, MaxX)), (int)Math.Max(Top, Math.Min(y, Floor))); }
        public void Settle() { Place(pet.Spot.X, pet.Spot.Y); pet.Refresh1(); }

        void Animate(int fps, Func<double, bool> s) { step = s; clock.Restart(); timer.Interval = 1000 / fps; timer.Start(); }

        void Finish()
        {
            timer.Stop(); step = null; feet = null; Sleeping = false;
            pet.Look = Look.Stand;
            pet.Refresh1();
        }

        public void Stop(bool land)
        {
            int? f = feet;
            Finish();
            Speak(null);
            if (land && f != null) { Place(pet.Spot.X, f.Value); pet.Refresh1(); }
            nextAt = DateTime.Now.AddSeconds(2);
        }

        /// Called once a second.
        public void Beat(bool gentle, bool away)
        {
            if (Sleeping) { if (!away) { Stop(true); Wave(); Speak("Ei, you're back!"); } return; }
            if (Busy || DateTime.Now < nextAt) return;
            if (!Roam() && pet.Spot.Y < Floor - 2) { Fall(); return; }
            if (away) { Sleep(); return; }
            var bag = gentle ? new List<Trick> { Trick.Walk, Trick.Walk, Trick.Wave, Trick.Sit, Trick.Stand }
                : new List<Trick> { Trick.Walk, Trick.Walk, Trick.Run, Trick.Run, Trick.Jump, Trick.Backflip, Trick.Dance, Trick.Dance, Trick.Wave, Trick.Chase, Trick.Sit, Trick.Sit, Trick.Stand, Trick.Stand };
            if (Roam() && !gentle) { bag.Add(Trick.Top); if (pet.Spot.Y < Floor - 200) { bag.Add(Trick.Drop); bag.Add(Trick.Drop); } }
            bag.RemoveAll(t => t == last);
            Perform(bag[dice.Next(bag.Count)]);
            nextAt = DateTime.Now.AddSeconds(gentle ? 14 + dice.NextDouble() * 10 : 5 + dice.NextDouble() * 5);
        }

        public void Perform(Trick t)
        {
            Finish();
            last = t;
            Settle();
            switch (t)
            {
                case Trick.Walk: Go(Somewhere(150, 400), 48, 2); break;
                case Trick.Run: Go(Somewhere(300, 800), 120, 6); break;
                case Trick.Jump: Hop(dice.Next(2, 4), 0.78, 75, false); break;
                case Trick.Backflip: Hop(1, 1.2, 120, true); break;
                case Trick.Dance: Dance(); break;
                case Trick.Wave: Wave(); break;
                case Trick.Chase:                    // stops just under the pointer, not on what you're clicking
                    Point m = Cursor.Position;
                    Go(new Point(m.X - pet.Side / 2, Roam() ? m.Y + 30 - pet.Art.Top : Floor), 135, 6); break;
                case Trick.Sit: Rest("sit"); break;
                case Trick.Stand: Rest("stand"); break;
                case Trick.Top: Go(new Point(dice.Next(MinX, MaxX + 1), Top), 80, 3); break;
                case Trick.Drop: Fall(); break;
            }
            string[] l;
            if ((t == Trick.Walk || t == Trick.Run) && dice.Next(3) > 0) return;     // not on every walk
            Speak(Lines.TryGetValue(t, out l) ? l[dice.Next(l.Length)] : null);
        }

        /// Stops, waves and says something about what you're doing.
        public void Remark(string line, Trick t) { Perform(t); Speak(line); nextAt = DateTime.Now.AddSeconds(8); }

        Point Somewhere(int near, int far)
        {
            Point o = pet.Spot;
            for (int i = 0; i < 40; i++)
            {
                var p = new Point(dice.Next(MinX, MaxX + 1), Roam() ? dice.Next(Top, Floor + 1) : Floor);
                double d = Math.Sqrt(Math.Pow(p.X - o.X, 2) + Math.Pow(p.Y - o.Y, 2));
                if (d >= near && d <= far) return p;
            }
            return new Point(o.X - MinX > MaxX - o.X ? MinX : MaxX, Roam() ? (Top + Floor) / 2 : Floor);
        }

        void Go(Point target, double speed, float hop)
        {
            Point from = pet.Spot;
            double tx = Math.Max(MinX, Math.Min(target.X, MaxX)), ty = Math.Max(Top, Math.Min(target.Y, Floor));
            double dx = tx - from.X, dy = ty - from.Y, far = Math.Sqrt(dx * dx + dy * dy);
            if (far < 20) { Wave(); return; }
            int dir = dx < 0 ? -1 : 1;
            pet.FacingLeft = dir < 0;
            bool climbing = -dy > Math.Abs(dx) * 1.2;
            double curve = Roam() && Math.Abs(dx) > 60 ? Math.Min(60, far * 0.12) * (dice.Next(2) == 0 ? 1 : -1) : 0;
            double steps = speed / pet.Scale1 / 32 + 1.5;
            Animate(24, t =>
            {
                double p = Math.Min(1, speed * t / far), s = t * steps;
                Place(from.X + dx * p, from.Y + dy * p + curve * Math.Sin(p * Math.PI));
                bool odd = (int)s % 2 == 0;
                var l = Look.Stand;
                l.Pose = climbing ? (odd ? "cheer" : "wave2") : (odd ? "walk1" : "walk2");
                l.Lift = (float)Math.Abs(Math.Sin(s * Math.PI)) * hop;
                l.Tilt = climbing ? (odd ? 6 : -6) : hop > 5 ? 5 * dir : 0;
                pet.Look = l;
                return p < 1;
            });
        }

        void Hop(int times, double one, double high, bool spin)
        {
            Point o = pet.Spot;
            int turn = pet.FacingLeft ? 360 : -360;
            Animate(30, t =>
            {
                if (t >= one * times) { Place(o.X, o.Y); return false; }
                double p = t / one % 1;
                Place(o.X, o.Y - 4 * high * pet.Scale1 * p * (1 - p));
                var l = Look.Stand;
                l.Pose = p > 0.12 && p < 0.88 || spin ? "cheer" : "stand";
                if (spin) { l.Tilt = (float)(turn * p * p * (3 - 2 * p)); l.Lift = (float)(20 * Math.Sin(p * Math.PI)); }
                else l.Squash = p < 0.1 || p > 0.92 ? 0.9f : 1;
                pet.Look = l;
                return true;
            });
            feet = o.Y;
        }

        void Dance()
        {
            Point o = pet.Spot;
            var poses = new[] { "cheer", "walk1", "cheer", "walk2" };
            Animate(20, t =>
            {
                int beat = (int)(t * 3);
                float w = (float)Math.Sin(t * 3 * Math.PI);
                Place(o.X + Math.Sin(t * Math.PI * 0.75) * 22 * pet.Scale1, o.Y);
                pet.FacingLeft = beat / 8 % 2 == 1;
                var l = Look.Stand;
                l.Pose = poses[beat % 4]; l.Tilt = w * 8; l.Lift = Math.Abs(w) * 9;
                l.Shut = beat / 4 % 2 == 1; l.Extra = beat % 2 == 0 ? "notes1" : "notes2";
                pet.Look = l;
                return t < 8;
            });
        }

        void Wave()
        {
            Animate(8, t => { var l = Look.Stand; l.Pose = (int)(t * 3.5) % 2 == 0 ? "wave1" : "wave2"; l.Tilt = -3; pet.Look = l; return t < 2.6; });
        }

        void Rest(string pose)
        {
            Animate(4, t => { var l = Look.Stand; l.Pose = pose; l.Shut = (int)(t * 4) % 13 == 12; l.Tilt = (float)Math.Sin(t * 1.3) * 2; pet.Look = l; return t < 7; });
        }

        /// Naps while you are away. Almost free to run.
        void Sleep()
        {
            Animate(1, t => { var l = Look.Stand; l.Pose = "sit"; l.Shut = true; l.Tilt = -5; l.Extra = (int)t % 2 == 0 ? "zzz1" : "zzz2"; pet.Look = l; return true; });
            Sleeping = true;
        }

        /// Drops to the bottom of the screen and bounces.
        public void Fall()
        {
            Finish();
            int x = pet.Spot.X;
            double h = Floor - pet.Spot.Y, v = 0, before = 0;
            Animate(30, t =>
            {
                double dt = Math.Min(0.08, t - before); before = t;
                v -= 1500 * dt; h += v * dt;
                var l = Look.Stand;
                if (h <= 0) { h = 0; v = -v * 0.38; l.Squash = 0.85f; } else l.Pose = "cheer";
                Place(x, Floor - h);
                pet.Look = l;
                return h > 0 || v > 110;
            });
            nextAt = DateTime.Now.AddSeconds(1.5);
        }
    }
}
