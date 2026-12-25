using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Windows.Forms;

namespace MiniJosh
{
    /// How he looks at one moment.
    struct Look
    {
        public string Pose, Extra;
        public bool Shut;
        public float Tilt, Lift, Squash;
        public static Look Stand { get { return new Look { Pose = "stand", Squash = 1 }; } }
    }

    /// The character: a borderless see-through window.
    class PetForm : Form
    {
        // Drawn on a 200 x 200 canvas so there is room to flip. The art itself is 120 x 160 at (40, 40).
        public float Scale1 = 0.75f;
        public int Side { get { return (int)Math.Round(200 * Scale1); } }
        public Rectangle Art { get { return new Rectangle((int)(40 * Scale1), (int)(40 * Scale1), (int)(120 * Scale1), (int)(160 * Scale1)); } }
        public Rectangle OnScreen { get { var a = Art; a.Offset(Spot); return a; } }

        public int Tone = 2;
        public Mood Mood;
        public bool FacingLeft, Blink;
        public Image Face;
        public Look Look = Look.Stand;
        public Point Spot { get; set; }    // top left of the window
        public Action Grabbed = delegate { }, Clicked = delegate { }, Dropped = delegate { };
        public Action<Point> MenuWanted = delegate { };

        readonly string folder;
        readonly Dictionary<string, Bitmap> pics = new Dictionary<string, Bitmap>();
        Point grab, start; bool held, moved;

        public PetForm(string resources)
        {
            folder = resources;
            FormBorderStyle = FormBorderStyle.None;
            ShowInTaskbar = false;
            StartPosition = FormStartPosition.Manual;
            TopMost = true;
            Text = "Mini Josh";
        }

        protected override CreateParams CreateParams
        {
            get { var c = base.CreateParams; c.ExStyle |= 0x80000 | 0x80 | 0x08000000 | 0x8; return c; }   // layered, tool, no focus, on top
        }
        protected override bool ShowWithoutActivation { get { return true; } }

        Bitmap Pic(string n)
        {
            Bitmap b;
            if (pics.TryGetValue(n, out b)) return b;
            using (var big = new Bitmap(Path.Combine(folder, n + ".png")))
            {
                b = new Bitmap((int)Math.Ceiling(120 * Scale1 * 1.5f), (int)Math.Ceiling(160 * Scale1 * 1.5f), PixelFormat.Format32bppPArgb);
                using (var g = Graphics.FromImage(b)) { g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality; g.DrawImage(big, 0, 0, b.Width, b.Height); }
            }
            return pics[n] = b;
        }

        public void Resize1(float scale)
        {
            Scale1 = scale;
            foreach (var b in pics.Values) b.Dispose();
            pics.Clear();
        }

        public Bitmap Render()
        {
            var bmp = new Bitmap(Side, Side, PixelFormat.Format32bppPArgb);
            using (var g = Graphics.FromImage(bmp))
            {
                g.InterpolationMode = InterpolationMode.HighQualityBilinear;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.SmoothingMode = SmoothingMode.AntiAlias;
                // Squash from the feet, turn around his middle.
                float sit = Look.Pose == "sit" ? 18 : 0;
                g.ScaleTransform(Scale1, Scale1);
                g.TranslateTransform(100, 200 - Look.Lift + sit);
                g.ScaleTransform(2 - Look.Squash, Look.Squash);
                g.TranslateTransform(0, -80);
                g.RotateTransform(Look.Tilt);
                var straight = g.Save();
                if (FacingLeft) g.ScaleTransform(-1, 1);
                Draw(g, "body_" + Tone + "_" + Look.Pose);
                if (Face == null)
                    Draw(g, "head_" + Tone + "_" + (Blink || Look.Shut ? "blink" : Mood == Mood.Panic ? "panic" : Mood == Mood.Worried ? "worried" : "happy"));
                g.Restore(straight);
                if (Face != null)                       // never mirrored: it's a real face
                {
                    g.FillEllipse(Brushes.White, -42, -75, 84, 84);
                    using (var c = new GraphicsPath())
                    {
                        c.AddEllipse(-39, -72, 78, 78);
                        var before = g.Save();
                        g.SetClip(c, CombineMode.Intersect);
                        g.DrawImage(Face, new RectangleF(-39, -72, 78, 78));
                        g.Restore(before);
                    }
                }
                if (Look.Extra != null) Draw(g, Look.Extra);
                else if (Mood == Mood.Worried) Draw(g, "sweat");
                else if (Mood == Mood.Panic) Draw(g, "alarm");
            }
            return bmp;
        }

        void Draw(Graphics g, string n) { g.DrawImage(Pic(n), new RectangleF(-60, -80, 120, 160)); }

        public void Refresh1()
        {
            if (!IsHandleCreated || !Visible) return;
            using (var b = Render()) Native.Show(Handle, b, Spot.X, Spot.Y);
        }

        protected override void OnShown(EventArgs e) { base.OnShown(e); Refresh1(); }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            if (e.Button != MouseButtons.Left) return;
            Grabbed();
            held = true; moved = false; grab = Cursor.Position; start = Spot;
            Capture = true;
        }
        protected override void OnMouseMove(MouseEventArgs e)
        {
            if (!held) return;
            Point m = Cursor.Position;
            int dx = m.X - grab.X, dy = m.Y - grab.Y;
            if (!moved && Math.Abs(dx) + Math.Abs(dy) < 5) return;
            moved = true;
            var to = new Point(start.X + dx, start.Y + dy);
            var l = Look.Stand; l.Pose = "cheer"; l.Tilt = Math.Max(-18, Math.Min(18, (to.X - Spot.X) * 1.5f));   // dangling
            Look = l; Spot = to;
            Refresh1();
        }
        protected override void OnMouseUp(MouseEventArgs e)
        {
            if (e.Button == MouseButtons.Right) { MenuWanted(Cursor.Position); return; }
            if (!held) return;
            held = false; Capture = false;
            Look = Look.Stand; Refresh1();
            if (moved) Dropped(); else Clicked();
        }
    }

    /// The speech bubble. The small one is for chatter and never catches clicks.
    class Bubble : Form
    {
        readonly bool small;
        readonly Timer closer = new Timer();
        readonly float dpi;
        public bool Asking { get; private set; }

        public Bubble(bool small)
        {
            this.small = small;
            FormBorderStyle = FormBorderStyle.None;
            ShowInTaskbar = false; TopMost = true;
            StartPosition = FormStartPosition.Manual;
            BackColor = Color.White; ForeColor = Color.FromArgb(30, 28, 34);
            Font = new Font("Segoe UI", small ? 9f : 9.75f);
            using (var g = CreateGraphics()) dpi = g.DpiX / 96f;
            if (small) Opacity = 0.97;
            closer.Tick += delegate { Hide1(); };
        }

        protected override CreateParams CreateParams
        {
            get { var c = base.CreateParams; c.ExStyle |= 0x80 | 0x08000000 | 0x8; if (small) c.ExStyle |= 0x20 | 0x80000; return c; }
        }
        protected override bool ShowWithoutActivation { get { return true; } }

        int D(float v) { return (int)Math.Round(v * dpi); }

        public void Say(string text, Rectangle pet, double seconds, params KeyValuePair<string, Action>[] buttons)
        {
            closer.Stop();
            Asking = buttons.Length > 0;
            SuspendLayout();
            while (Controls.Count > 0) Controls[0].Dispose();
            int pad = D(small ? 9 : 14), wide = D(300);
            var label = new Label { AutoSize = true, MaximumSize = new Size(wide, 0), Text = text, UseMnemonic = false, Location = new Point(pad, pad - D(2)) };
            Controls.Add(label);
            Size want = label.GetPreferredSize(new Size(wide, 0));
            int w = want.Width, h = want.Height, x = pad;
            if (Asking)
            {
                int y = pad + h + D(10), tall = D(28);
                foreach (var b in buttons)
                {
                    Action run = b.Value;
                    var k = new Button { Text = b.Key, FlatStyle = FlatStyle.System, Height = tall, Width = TextRenderer.MeasureText(b.Key, Font).Width + D(22), Location = new Point(x, y), TabStop = false };
                    k.Click += delegate { BeginInvoke((Action)delegate { Hide1(); run(); }); };
                    Controls.Add(k);
                    x += k.Width + D(6);
                }
                w = Math.Max(w, x - D(6) - pad);
                h += D(10) + tall;
            }
            ClientSize = new Size(w + pad * 2, h + pad * 2 - D(2));
            ResumeLayout();

            Follow(pet);
            using (var p = Round(new Rectangle(0, 0, Width, Height), D(small ? 9 : 13))) { var old = Region; Region = new Region(p); if (old != null) old.Dispose(); }
            if (!Visible) Show();
            Invalidate();
            closer.Interval = (int)(seconds * 1000);
            closer.Start();
        }

        /// Stays next to him when he moves.
        public void Follow(Rectangle pet)
        {
            Rectangle area = Screen.FromRectangle(pet).WorkingArea;
            int px = Math.Max(area.Left + 8, Math.Min(pet.Left + pet.Width / 2 - Width / 2, area.Right - Width - 8));
            int py = pet.Top - Height - 4;
            if (py < area.Top) py = Math.Min(pet.Bottom + 4, area.Bottom - Height - 8);
            Location = new Point(px, py);
        }

        static GraphicsPath Round(Rectangle r, int c)
        {
            var p = new GraphicsPath(); int d = c * 2;
            p.AddArc(r.Left, r.Top, d, d, 180, 90); p.AddArc(r.Right - d, r.Top, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90); p.AddArc(r.Left, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure(); return p;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            using (var p = Round(new Rectangle(0, 0, Width - 1, Height - 1), D(small ? 9 : 13)))
            using (var pen = new Pen(Color.FromArgb(150, 145, 155), 1.5f)) e.Graphics.DrawPath(pen, p);
        }

        public void Hide1() { closer.Stop(); Asking = false; if (Visible) Hide(); }
    }
}
