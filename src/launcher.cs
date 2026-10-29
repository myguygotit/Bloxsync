using System;
using System.IO;
using System.Net;
using System.Text;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Diagnostics;
using System.Reflection;
using System.Windows.Forms;
using System.Collections.Generic;

[assembly: AssemblyTitle("BloxSync")]
[assembly: AssemblyDescription("Roblox Studio Synchronization Bridge")]
[assembly: AssemblyVersion("1.3.0.0")]

namespace BloxSync
{
    // ════════════════════════════════════════════════════════════════════════════
    //  Design System & Palette
    // ════════════════════════════════════════════════════════════════════════════
    static class Theme
    {
        public static readonly Color Bg           = Color.FromArgb(11, 13, 20);
        public static readonly Color SidebarBg    = Color.FromArgb(15, 18, 27);
        public static readonly Color CardBg       = Color.FromArgb(19, 23, 34);
        public static readonly Color CardBorder   = Color.FromArgb(32, 40, 58);

        public static readonly Color RedPrimary   = Color.FromArgb(220, 38, 38);
        public static readonly Color RedHover     = Color.FromArgb(239, 68, 68);
        public static readonly Color RedPressed   = Color.FromArgb(185, 28, 28);

        public static readonly Color GhostBg      = Color.FromArgb(26, 33, 49);
        public static readonly Color GhostBorder  = Color.FromArgb(43, 53, 78);
        public static readonly Color GhostHover   = Color.FromArgb(35, 45, 68);

        public static readonly Color TextPri      = Color.FromArgb(248, 250, 252);
        public static readonly Color TextSec      = Color.FromArgb(148, 163, 184);
        public static readonly Color TextMuted    = Color.FromArgb(80, 95, 120);

        public static readonly Color GreenDot     = Color.FromArgb(16, 185, 129);
        public static readonly Color AmberDot     = Color.FromArgb(245, 158, 11);

        public static readonly Color InputBg      = Color.FromArgb(9, 11, 16);
        public static readonly Color InputBorder  = Color.FromArgb(30, 38, 56);
        public static readonly Color InputFocus   = Color.FromArgb(220, 38, 38);

        public static GraphicsPath GetRoundedPath(Rectangle rect, int radius)
        {
            var path = new GraphicsPath();
            int d = radius * 2;
            if (d > rect.Width) d = rect.Width;
            if (d > rect.Height) d = rect.Height;
            if (d <= 0) { path.AddRectangle(rect); return path; }

            path.AddArc(rect.X, rect.Y, d, d, 180, 90);
            path.AddArc(rect.Right - d, rect.Y, d, d, 270, 90);
            path.AddArc(rect.Right - d, rect.Bottom - d, d, d, 0, 90);
            path.AddArc(rect.X, rect.Bottom - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
        }
    }

    // ════════════════════════════════════════════════════════════════════════════
    //  Clean UI Controls
    // ════════════════════════════════════════════════════════════════════════════

    class ModernCard : Panel
    {
        public int CornerRadius { get; set; }
        public Color BorderColor { get; set; }

        public ModernCard()
        {
            CornerRadius = 10;
            BorderColor = Theme.CardBorder;
            BackColor = Theme.CardBg;
            DoubleBuffered = true;
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer, true);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            if (Parent != null)
            {
                using (var bg = new SolidBrush(Parent.BackColor))
                    e.Graphics.FillRectangle(bg, ClientRectangle);
            }

            var r = new Rectangle(0, 0, Width - 1, Height - 1);
            using (var path = Theme.GetRoundedPath(r, CornerRadius))
            {
                using (var brush = new SolidBrush(BackColor))
                    e.Graphics.FillPath(brush, path);
                using (var pen = new Pen(BorderColor, 1.2f))
                    e.Graphics.DrawPath(pen, path);
            }
        }
    }

    class ModernButton : Button
    {
        public bool IsPrimary { get; set; }
        public int CornerRadius { get; set; }
        bool _hovered, _pressed;
        float _hoverProgress; // 0.0 to 1.0
        Timer _animTimer;

        public ModernButton(string text, bool primary = false, int radius = 6)
        {
            Text = text;
            IsPrimary = primary;
            CornerRadius = radius;
            FlatStyle = FlatStyle.Flat;
            FlatAppearance.BorderSize = 0;
            Font = new Font("Segoe UI", 9f, FontStyle.Bold);
            Cursor = Cursors.Hand;
            DoubleBuffered = true;
            SetStyle(ControlStyles.Selectable, false);
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer, true);

            _hoverProgress = 0f;
            _animTimer = new Timer { Interval = 16 };
            _animTimer.Tick += (s, e) =>
            {
                float target = _hovered ? 1f : 0f;
                float step = 0.22f;
                if (Math.Abs(_hoverProgress - target) <= step)
                {
                    _hoverProgress = target;
                    _animTimer.Stop();
                }
                else
                {
                    _hoverProgress += (_hoverProgress < target) ? step : -step;
                }
                Invalidate();
            };
        }

        protected override void OnMouseEnter(EventArgs e) { _hovered = true; _animTimer.Start(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { _hovered = false; _pressed = false; _animTimer.Start(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { _pressed = true; Invalidate(); base.OnMouseDown(e); }
        protected override void OnMouseUp(MouseEventArgs e) { _pressed = false; Invalidate(); base.OnMouseUp(e); }

        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            e.Graphics.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;

            if (Parent != null)
            {
                using (var bg = new SolidBrush(Parent.BackColor))
                    e.Graphics.FillRectangle(bg, ClientRectangle);
            }

            var r = new Rectangle(0, 0, Width - 1, Height - 1);
            Color fill, border;

            if (IsPrimary)
            {
                if (_pressed)
                {
                    fill = Theme.RedPressed;
                    border = Theme.RedHover;
                }
                else
                {
                    int red = (int)(220 + (239 - 220) * _hoverProgress);
                    int green = (int)(38 + (68 - 38) * _hoverProgress);
                    int blue = (int)(38 + (68 - 38) * _hoverProgress);
                    fill = Color.FromArgb(red, green, blue);

                    int br = (int)(220 + (248 - 220) * _hoverProgress);
                    int bg = (int)(38 + (113 - 38) * _hoverProgress);
                    int bb = (int)(38 + (113 - 38) * _hoverProgress);
                    border = Color.FromArgb(br, bg, bb);
                }
            }
            else
            {
                if (_pressed)
                {
                    fill = Theme.CardBg;
                    border = Theme.GhostBorder;
                }
                else
                {
                    int red = (int)(26 + (35 - 26) * _hoverProgress);
                    int green = (int)(33 + (45 - 33) * _hoverProgress);
                    int blue = (int)(49 + (68 - 49) * _hoverProgress);
                    fill = Color.FromArgb(red, green, blue);

                    int br = (int)(43 + (70 - 43) * _hoverProgress);
                    int bg = (int)(53 + (85 - 53) * _hoverProgress);
                    int bb = (int)(78 + (120 - 78) * _hoverProgress);
                    border = Color.FromArgb(br, bg, bb);
                }
            }

            using (var path = Theme.GetRoundedPath(r, CornerRadius))
            {
                using (var brush = new SolidBrush(fill))
                    e.Graphics.FillPath(brush, path);
                using (var pen = new Pen(border, 1.2f))
                    e.Graphics.DrawPath(pen, path);
            }

            TextRenderer.DrawText(e.Graphics, Text, Font, r, Theme.TextPri,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing && _animTimer != null)
            {
                _animTimer.Stop();
                _animTimer.Dispose();
                _animTimer = null;
            }
            base.Dispose(disposing);
        }
    }

    class NavButton : Button
    {
        public bool IsActive { get; set; }
        bool _hovered;
        float _hoverProgress;
        Timer _animTimer;

        public NavButton(string text)
        {
            Text = text;
            FlatStyle = FlatStyle.Flat;
            FlatAppearance.BorderSize = 0;
            Font = new Font("Segoe UI", 9.25f, FontStyle.Regular);
            Cursor = Cursors.Hand;
            TextAlign = ContentAlignment.MiddleLeft;
            DoubleBuffered = true;
            SetStyle(ControlStyles.Selectable, false);
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer, true);

            _hoverProgress = 0f;
            _animTimer = new Timer { Interval = 16 };
            _animTimer.Tick += (s, e) =>
            {
                float target = _hovered ? 1f : 0f;
                float step = 0.2f;
                if (Math.Abs(_hoverProgress - target) <= step)
                {
                    _hoverProgress = target;
                    _animTimer.Stop();
                }
                else
                {
                    _hoverProgress += (_hoverProgress < target) ? step : -step;
                }
                Invalidate();
            };
        }

        protected override void OnMouseEnter(EventArgs e) { _hovered = true; _animTimer.Start(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { _hovered = false; _animTimer.Start(); base.OnMouseLeave(e); }

        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            e.Graphics.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;

            using (var bg = new SolidBrush(Theme.SidebarBg))
                e.Graphics.FillRectangle(bg, ClientRectangle);

            var r = new Rectangle(6, 2, Width - 12, Height - 4);

            if (IsActive)
            {
                using (var path = Theme.GetRoundedPath(r, 6))
                using (var brush = new SolidBrush(Color.FromArgb(28, 35, 52)))
                    e.Graphics.FillPath(brush, path);

                using (var barPath = Theme.GetRoundedPath(new Rectangle(6, 7, 3, Height - 14), 1))
                using (var brush = new SolidBrush(Theme.RedPrimary))
                    e.Graphics.FillPath(brush, barPath);
            }
            else if (_hoverProgress > 0.01f)
            {
                int alpha = (int)(255 * _hoverProgress);
                using (var path = Theme.GetRoundedPath(r, 6))
                using (var brush = new SolidBrush(Color.FromArgb(alpha, 22, 27, 40)))
                    e.Graphics.FillPath(brush, path);
            }

            int dotY = Height / 2 - 3;
            Color dotColor;
            if (IsActive)
            {
                dotColor = Theme.RedPrimary;
            }
            else
            {
                int dr = (int)(80 + (148 - 80) * _hoverProgress);
                int dg = (int)(95 + (163 - 95) * _hoverProgress);
                int db = (int)(120 + (184 - 120) * _hoverProgress);
                dotColor = Color.FromArgb(dr, dg, db);
            }

            using (var brush = new SolidBrush(dotColor))
                e.Graphics.FillEllipse(brush, 18, dotY, 6, 6);

            Color textCol;
            if (IsActive)
            {
                textCol = Theme.TextPri;
            }
            else
            {
                int tr = (int)(148 + (248 - 148) * _hoverProgress);
                int tg = (int)(163 + (250 - 163) * _hoverProgress);
                int tb = (int)(184 + (252 - 184) * _hoverProgress);
                textCol = Color.FromArgb(tr, tg, tb);
            }

            var textRect = new Rectangle(34, 0, Width - 42, Height);
            TextRenderer.DrawText(e.Graphics, Text, Font, textRect, textCol,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing && _animTimer != null)
            {
                _animTimer.Stop();
                _animTimer.Dispose();
                _animTimer = null;
            }
            base.Dispose(disposing);
        }
    }

    class StatusBeacon : Control
    {
        public bool IsOnline
        {
            get { return _isOnline; }
            set
            {
                if (_isOnline != value)
                {
                    _isOnline = value;
                    Invalidate();
                }
            }
        }
        bool _isOnline;
        float _pulsePhase;
        Timer _pulseTimer;

        public StatusBeacon()
        {
            Size = new Size(26, 26);
            DoubleBuffered = true;
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer, true);

            _pulsePhase = 0f;
            _pulseTimer = new Timer { Interval = 35 };
            _pulseTimer.Tick += (s, e) =>
            {
                _pulsePhase += 0.04f;
                if (_pulsePhase > 1f) _pulsePhase = 0f;
                Invalidate();
            };
            _pulseTimer.Start();
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            if (Parent != null)
            {
                using (var bg = new SolidBrush(Parent.BackColor))
                    e.Graphics.FillRectangle(bg, ClientRectangle);
            }

            float cx = Width / 2f;
            float cy = Height / 2f;

            if (_isOnline)
            {
                // Expanding radar pulse wave
                float waveRadius = 4f + 8f * _pulsePhase;
                int waveAlpha = (int)(110f * (1f - _pulsePhase));
                using (var wavePen = new Pen(Color.FromArgb(waveAlpha, 16, 185, 129), 1.6f))
                {
                    e.Graphics.DrawEllipse(wavePen, cx - waveRadius, cy - waveRadius, waveRadius * 2f, waveRadius * 2f);
                }

                // Ambient glow
                using (var halo = new SolidBrush(Color.FromArgb(40, 16, 185, 129)))
                    e.Graphics.FillEllipse(halo, cx - 8f, cy - 8f, 16f, 16f);

                // Core solid green dot
                using (var core = new SolidBrush(Theme.GreenDot))
                    e.Graphics.FillEllipse(core, cx - 4f, cy - 4f, 8f, 8f);

                // Specular highlight on core
                using (var spec = new SolidBrush(Color.FromArgb(220, 255, 255, 255)))
                    e.Graphics.FillEllipse(spec, cx - 1.5f, cy - 2.5f, 3f, 3f);
            }
            else
            {
                // Amber pulsating slow breathe
                float breatheRadius = 4f + 3f * (float)Math.Sin(_pulsePhase * Math.PI);
                using (var halo = new SolidBrush(Color.FromArgb(35, 245, 158, 11)))
                    e.Graphics.FillEllipse(halo, cx - breatheRadius, cy - breatheRadius, breatheRadius * 2f, breatheRadius * 2f);

                using (var core = new SolidBrush(Theme.AmberDot))
                    e.Graphics.FillEllipse(core, cx - 4f, cy - 4f, 8f, 8f);
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing && _pulseTimer != null)
            {
                _pulseTimer.Stop();
                _pulseTimer.Dispose();
                _pulseTimer = null;
            }
            base.Dispose(disposing);
        }
    }

    class ModernInput : Panel
    {
        public TextBox InnerBox { get; private set; }
        bool _focused;

        public ModernInput()
        {
            BackColor = Theme.InputBg;
            Padding = new Padding(10, 6, 10, 6);
            Height = 34;
            DoubleBuffered = true;
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer, true);

            InnerBox = new TextBox
            {
                BorderStyle = BorderStyle.None,
                BackColor = Theme.InputBg,
                ForeColor = Theme.TextPri,
                Font = new Font("Consolas", 9.5f),
                Dock = DockStyle.Fill
            };

            InnerBox.Enter += (s, e) => { _focused = true; Invalidate(); };
            InnerBox.Leave += (s, e) => { _focused = false; Invalidate(); };

            Controls.Add(InnerBox);
        }

        public string Value
        {
            get { return InnerBox.Text; }
            set { InnerBox.Text = value; }
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            if (Parent != null)
            {
                using (var bg = new SolidBrush(Parent.BackColor))
                    e.Graphics.FillRectangle(bg, ClientRectangle);
            }

            var r = new Rectangle(0, 0, Width - 1, Height - 1);
            using (var path = Theme.GetRoundedPath(r, 6))
            {
                using (var brush = new SolidBrush(Theme.InputBg))
                    e.Graphics.FillPath(brush, path);
                using (var pen = new Pen(_focused ? Theme.InputFocus : Theme.InputBorder, _focused ? 1.5f : 1f))
                    e.Graphics.DrawPath(pen, path);
            }
        }
    }

    class ModernCheckBox : Control
    {
        public bool Checked
        {
            get { return _checked; }
            set { if (_checked != value) { _checked = value; Invalidate(); if (CheckedChanged != null) CheckedChanged(this, EventArgs.Empty); } }
        }
        bool _checked;
        bool _hovered;

        public event EventHandler CheckedChanged;

        public ModernCheckBox(string text)
        {
            Text = text;
            Height = 24;
            Cursor = Cursors.Hand;
            DoubleBuffered = true;
            Font = new Font("Segoe UI", 9f);
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer, true);
        }

        protected override void OnMouseEnter(EventArgs e) { _hovered = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { _hovered = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnClick(EventArgs e) { Checked = !Checked; base.OnClick(e); }

        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            e.Graphics.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;

            if (Parent != null)
            {
                using (var bg = new SolidBrush(Parent.BackColor))
                    e.Graphics.FillRectangle(bg, ClientRectangle);
            }

            int boxSize = 16;
            int boxY = (Height - boxSize) / 2;
            var boxRect = new Rectangle(0, boxY, boxSize, boxSize);

            using (var path = Theme.GetRoundedPath(boxRect, 4))
            {
                if (Checked)
                {
                    using (var brush = new SolidBrush(Theme.RedPrimary))
                        e.Graphics.FillPath(brush, path);
                    using (var pen = new Pen(_hovered ? Theme.RedHover : Theme.RedPrimary, 1f))
                        e.Graphics.DrawPath(pen, path);

                    using (var checkPen = new Pen(Color.White, 2f))
                    {
                        checkPen.StartCap = LineCap.Round;
                        checkPen.EndCap = LineCap.Round;
                        e.Graphics.DrawLines(checkPen, new[] {
                            new Point(boxRect.Left + 4, boxRect.Top + 8),
                            new Point(boxRect.Left + 7, boxRect.Top + 12),
                            new Point(boxRect.Left + 12, boxRect.Top + 4)
                        });
                    }
                }
                else
                {
                    using (var brush = new SolidBrush(Theme.InputBg))
                        e.Graphics.FillPath(brush, path);
                    using (var pen = new Pen(_hovered ? Color.FromArgb(70, 85, 120) : Theme.InputBorder, 1.2f))
                        e.Graphics.DrawPath(pen, path);
                }
            }

            var textRect = new Rectangle(boxSize + 8, 0, Width - boxSize - 8, Height);
            TextRenderer.DrawText(e.Graphics, Text, Font, textRect, _hovered ? Theme.TextPri : Theme.TextSec,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter);
        }
    }

    class ModernToggleSwitch : Control
    {
        public bool Checked
        {
            get { return _checked; }
            set
            {
                if (_checked != value)
                {
                    _checked = value;
                    _animTimer.Start();
                    Invalidate();
                    if (CheckedChanged != null) CheckedChanged(this, EventArgs.Empty);
                }
            }
        }
        bool _checked;
        bool _hovered;

        public event EventHandler CheckedChanged;

        float _animProgress;
        Timer _animTimer;

        public ModernToggleSwitch(string text)
        {
            Text = text;
            Height = 28;
            Cursor = Cursors.Hand;
            DoubleBuffered = true;
            Font = new Font("Segoe UI", 9f);
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer, true);

            _animProgress = 0f;
            _animTimer = new Timer { Interval = 15 };
            _animTimer.Tick += (s, e) =>
            {
                float target = _checked ? 1f : 0f;
                float step = 0.2f;
                if (Math.Abs(_animProgress - target) <= step)
                {
                    _animProgress = target;
                    _animTimer.Stop();
                }
                else
                {
                    _animProgress += (_animProgress < target) ? step : -step;
                }
                Invalidate();
            };
        }

        protected override void OnMouseEnter(EventArgs e) { _hovered = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { _hovered = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnClick(EventArgs e) { Checked = !Checked; base.OnClick(e); }

        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            e.Graphics.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;

            if (Parent != null)
            {
                using (var bg = new SolidBrush(Parent.BackColor))
                    e.Graphics.FillRectangle(bg, ClientRectangle);
            }

            int switchWidth = 38;
            int switchHeight = 20;
            int switchY = (Height - switchHeight) / 2;
            var trackRect = new Rectangle(0, switchY, switchWidth, switchHeight);

            int r = (int)(26 + (220 - 26) * _animProgress);
            int g = (int)(33 + (38 - 33) * _animProgress);
            int b = (int)(49 + (38 - 49) * _animProgress);
            Color trackBg = Color.FromArgb(r, g, b);

            int br = (int)(45 + (248 - 45) * _animProgress);
            int bgCol = (int)(55 + (113 - 55) * _animProgress);
            int bb = (int)(80 + (113 - 80) * _animProgress);
            Color trackBorder = _hovered ? Color.FromArgb(Math.Min(255, br + 25), Math.Min(255, bgCol + 25), Math.Min(255, bb + 25)) : Color.FromArgb(br, bgCol, bb);

            using (var path = Theme.GetRoundedPath(trackRect, switchHeight / 2))
            {
                using (var brush = new SolidBrush(trackBg))
                    e.Graphics.FillPath(brush, path);
                using (var pen = new Pen(trackBorder, 1.2f))
                    e.Graphics.DrawPath(pen, path);
            }

            int knobDiameter = 14;
            int knobY = switchY + (switchHeight - knobDiameter) / 2;
            float knobMinX = 3f;
            float knobMaxX = switchWidth - knobDiameter - 3f;
            float knobX = knobMinX + (knobMaxX - knobMinX) * _animProgress;

            var knobRect = new RectangleF(knobX, knobY, knobDiameter, knobDiameter);

            using (var shadowBrush = new SolidBrush(Color.FromArgb(40, 0, 0, 0)))
                e.Graphics.FillEllipse(shadowBrush, knobX, knobY + 1f, knobDiameter, knobDiameter);

            using (var knobBrush = new SolidBrush(Color.FromArgb(248, 250, 252)))
                e.Graphics.FillEllipse(knobBrush, knobRect);

            int textLeft = switchWidth + 12;
            int textWidth = Width - textLeft;
            var textRect = new Rectangle(textLeft, 0, textWidth, Height);
            Color textCol = _hovered ? Theme.TextPri : (_checked ? Theme.TextPri : Theme.TextSec);

            TextRenderer.DrawText(e.Graphics, Text, Font, textRect, textCol,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter);
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing && _animTimer != null)
            {
                _animTimer.Stop();
                _animTimer.Dispose();
                _animTimer = null;
            }
            base.Dispose(disposing);
        }
    }

    class ModernRadioButton : Control
    {
        public bool Checked
        {
            get { return _checked; }
            set
            {
                if (_checked != value)
                {
                    _checked = value;
                    if (_checked && Parent != null)
                    {
                        foreach (Control c in Parent.Controls)
                        {
                            if (c != this && c is ModernRadioButton)
                                ((ModernRadioButton)c).Checked = false;
                        }
                    }
                    Invalidate();
                    if (CheckedChanged != null) CheckedChanged(this, EventArgs.Empty);
                }
            }
        }
        bool _checked;
        bool _hovered;

        public event EventHandler CheckedChanged;

        public ModernRadioButton(string text)
        {
            Text = text;
            Height = 24;
            Cursor = Cursors.Hand;
            DoubleBuffered = true;
            Font = new Font("Segoe UI", 9f);
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer, true);
        }

        protected override void OnMouseEnter(EventArgs e) { _hovered = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { _hovered = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnClick(EventArgs e) { if (!Checked) Checked = true; base.OnClick(e); }

        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            e.Graphics.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;

            if (Parent != null)
            {
                using (var bg = new SolidBrush(Parent.BackColor))
                    e.Graphics.FillRectangle(bg, ClientRectangle);
            }

            int radioSize = 16;
            int radioY = (Height - radioSize) / 2;
            var circleRect = new Rectangle(0, radioY, radioSize, radioSize);

            if (Checked)
            {
                using (var brush = new SolidBrush(Theme.InputBg))
                    e.Graphics.FillEllipse(brush, circleRect);
                using (var pen = new Pen(Theme.RedPrimary, 1.5f))
                    e.Graphics.DrawEllipse(pen, circleRect);

                var dotRect = new Rectangle(4, radioY + 4, 8, 8);
                using (var dotBrush = new SolidBrush(Theme.RedPrimary))
                    e.Graphics.FillEllipse(dotBrush, dotRect);
            }
            else
            {
                using (var brush = new SolidBrush(Theme.InputBg))
                    e.Graphics.FillEllipse(brush, circleRect);
                using (var pen = new Pen(_hovered ? Color.FromArgb(70, 85, 120) : Theme.InputBorder, 1.2f))
                    e.Graphics.DrawEllipse(pen, circleRect);
            }

            var textRect = new Rectangle(radioSize + 8, 0, Width - radioSize - 8, Height);
            TextRenderer.DrawText(e.Graphics, Text, Font, textRect, _hovered ? Theme.TextPri : Theme.TextSec,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter);
        }
    }

    enum CloseChoice
    {
        Minimize,
        Exit,
        Cancel
    }

    class CloseConfirmDialog : Form
    {
        public CloseChoice Choice { get; private set; }
        public bool DontAskAgain { get { return _chkDontAsk.Checked; } }

        ModernToggleSwitch _chkDontAsk;

        public CloseConfirmDialog()
        {
            Choice = CloseChoice.Cancel;
            Text = "BloxSync - Background Sync";
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            MinimizeBox = false;
            ShowInTaskbar = false;
            StartPosition = FormStartPosition.CenterParent;
            ClientSize = new Size(540, 260);
            BackColor = Theme.CardBg;
            DoubleBuffered = true;
            KeyPreview = true;
            KeyDown += (s, e) => { if (e.KeyCode == Keys.Escape) { Choice = CloseChoice.Cancel; Close(); } };

            try
            {
                string exeDir = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
                string icoPath = Path.Combine(exeDir, "bloxsync.ico");
                if (File.Exists(icoPath)) Icon = new Icon(icoPath, 32, 32);
            }
            catch { }

            BuildUI();
        }

        void BuildUI()
        {
            var pnlBody = new Panel
            {
                Dock = DockStyle.Fill,
                Padding = new Padding(24, 20, 24, 16),
                BackColor = Theme.CardBg
            };

            var lblTitle = new Label
            {
                Text = "BloxSync Background Sync",
                ForeColor = Theme.TextPri,
                Font = new Font("Segoe UI", 12f, FontStyle.Bold),
                Location = new Point(24, 18),
                AutoSize = true
            };

            var lblDesc = new Label
            {
                Text = "BloxSync keeps your Roblox Studio places synchronized with your local workspace.\n\n" +
                       "• Minimize to Tray: BloxSync keeps running in the background and continues live synchronization.\n" +
                       "• Fully Close: Stops the background sync server and terminates the bridge.",
                ForeColor = Theme.TextSec,
                Font = new Font("Segoe UI", 9f),
                Location = new Point(24, 50),
                Size = new Size(490, 86)
            };

            _chkDontAsk = new ModernToggleSwitch("Don't ask again (remember my choice)")
            {
                Location = new Point(24, 144),
                Width = 420,
                Height = 28
            };

            var pnlButtons = new Panel
            {
                Dock = DockStyle.Bottom,
                Height = 60,
                BackColor = Theme.SidebarBg,
                Padding = new Padding(20, 12, 20, 12)
            };

            var btnMinimize = new ModernButton("Minimize to Tray", true, 6)
            {
                Width = 145, Height = 36,
                Left = 20, Top = 12
            };
            btnMinimize.Click += (s, e) => {
                Choice = CloseChoice.Minimize;
                DialogResult = DialogResult.OK;
                Close();
            };

            var btnExit = new ModernButton("Fully Close", false, 6)
            {
                Width = 110, Height = 36,
                Left = 175, Top = 12
            };
            btnExit.Click += (s, e) => {
                Choice = CloseChoice.Exit;
                DialogResult = DialogResult.OK;
                Close();
            };

            var btnCancel = new ModernButton("Cancel", false, 6)
            {
                Width = 90, Height = 36,
                Left = 430, Top = 12
            };
            btnCancel.Click += (s, e) => {
                Choice = CloseChoice.Cancel;
                DialogResult = DialogResult.Cancel;
                Close();
            };

            pnlButtons.Controls.Add(btnMinimize);
            pnlButtons.Controls.Add(btnExit);
            pnlButtons.Controls.Add(btnCancel);

            pnlBody.Controls.Add(lblTitle);
            pnlBody.Controls.Add(lblDesc);
            pnlBody.Controls.Add(_chkDontAsk);

            Controls.Add(pnlBody);
            Controls.Add(pnlButtons);
        }
    }

    // ════════════════════════════════════════════════════════════════════════════
    //  Main Form
    // ════════════════════════════════════════════════════════════════════════════
    class MainForm : Form
    {
        Label  _lblPlaceName, _lblPlaceId, _lblFolder, _lblSynced, _lblStatus, _lblMapsDir, _connSub;
        StatusBeacon _statusBeacon;
        Panel  _sbDot;
        ModernInput _txtMapsDir, _txtIgnored, _txtThreshold;
        ModernToggleSwitch _chkModels, _chkLocations, _chkDups;
        ModernRadioButton _radCloseAsk, _radCloseMin, _radCloseExit;
        ModernToggleSwitch _chkDontAskClose;
        Panel  _tabDash, _tabSettings, _tabMaps;
        NavButton _btnNavDash, _btnNavSettings, _btnNavMaps;
        Panel  _mapsListPanel;
        Timer  _pollTimer;
        ListBox _activityListBox;
        List<string> _feedLines = new List<string>();

        int _tabAnimProgress;
        Timer _tabAnimTimer;
        Panel _currentAnimTab;

        string _serverUrl = "http://127.0.0.1:38888";
        string _lastPlaceId = null;

        Process _serverProcess;
        NotifyIcon _trayIcon;
        ContextMenuStrip _trayMenu;
        bool _hasShownTrayBalloon = false;
        bool _isExiting = false;
        string _closeAction = "ask";
        bool _dontAskCloseAction = false;

        public MainForm(Process serverProcess = null)
        {
            _serverProcess = serverProcess;
            SuspendLayout();
            Text = "BloxSync  •  Roblox Studio Synchronization Bridge";
            Size = new Size(1100, 720);
            MinimumSize = new Size(900, 600);
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = Theme.Bg;
            DoubleBuffered = true;

            try
            {
                string exeDir = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
                string icoPath = Path.Combine(exeDir, "bloxsync.ico");
                if (File.Exists(icoPath))
                {
                    Icon = new Icon(icoPath, 32, 32);
                }
                else
                {
                    Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
                }
            }
            catch { }

            BuildLayout();
            InitTrayIcon();
            ResumeLayout(false);

            _pollTimer = new Timer { Interval = 2500 };
            _pollTimer.Tick += (s, e) => PollStatus();
            _pollTimer.Start();

            Shown += (s, e) => { LoadSettings(); PollStatus(); };
        }

        void BuildLayout()
        {
            string exeDir = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);

            // ── Sidebar ──────────────────────────────────────────────────────────
            var sidebar = new Panel
            {
                Dock = DockStyle.Left,
                Width = 220,
                BackColor = Theme.SidebarBg
            };

            // Brand Header with framed logo
            var logoPanel = new Panel { Dock = DockStyle.Top, Height = 126, BackColor = Theme.SidebarBg };
            try
            {
                string logoPath = Path.Combine(exeDir, "assets", "logo.png");
                if (!File.Exists(logoPath)) logoPath = Path.Combine(exeDir, "..", "assets", "logo.png");
                if (File.Exists(logoPath))
                {
                    var logoWrap = new Panel
                    {
                        Width = 60, Height = 60,
                        Left = (220 - 60) / 2, Top = 14,
                        BackColor = Color.Transparent
                    };
                    logoWrap.Paint += (s, e) => {
                        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                        using (var pen = new Pen(Color.FromArgb(60, 220, 38, 38), 2f))
                            e.Graphics.DrawEllipse(pen, 2, 2, 55, 55);
                    };

                    var pb = new PictureBox
                    {
                        Image = Image.FromFile(logoPath),
                        SizeMode = PictureBoxSizeMode.Zoom,
                        Width = 50, Height = 50,
                        BackColor = Color.Transparent,
                        Left = 5, Top = 5
                    };
                    logoWrap.Controls.Add(pb);
                    logoPanel.Controls.Add(logoWrap);
                }
            }
            catch { }

            var lblBrand = new Label
            {
                Text = "BloxSync",
                ForeColor = Theme.TextPri,
                BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 13f, FontStyle.Bold),
                TextAlign = ContentAlignment.MiddleCenter,
                Dock = DockStyle.Bottom,
                Height = 24
            };
            var lblSub = new Label
            {
                Text = "Roblox Studio Bridge",
                ForeColor = Theme.TextMuted,
                BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 8f),
                TextAlign = ContentAlignment.MiddleCenter,
                Dock = DockStyle.Bottom,
                Height = 20
            };
            logoPanel.Controls.Add(lblBrand);
            logoPanel.Controls.Add(lblSub);

            var divTop = new Panel { Dock = DockStyle.Top, Height = 1, BackColor = Theme.CardBorder };

            // Nav buttons
            _btnNavDash     = new NavButton("Dashboard") { Width = 204, Height = 36, IsActive = true, Margin = new Padding(8, 2, 8, 2) };
            _btnNavSettings = new NavButton("Settings")  { Width = 204, Height = 36, Margin = new Padding(8, 2, 8, 2) };
            _btnNavMaps     = new NavButton("Maps")      { Width = 204, Height = 36, Margin = new Padding(8, 2, 8, 2) };

            _btnNavDash.Click     += (s, e) => ShowTab(0);
            _btnNavSettings.Click += (s, e) => ShowTab(1);
            _btnNavMaps.Click     += (s, e) => ShowTab(2);

            var navQuick1 = new NavButton("Reinstall Plugin") { Width = 204, Height = 32, Margin = new Padding(8, 2, 8, 2) };
            var navQuick2 = new NavButton("Open Maps Folder") { Width = 204, Height = 32, Margin = new Padding(8, 2, 8, 2) };
            var navQuick3 = new NavButton("Open App Folder")  { Width = 204, Height = 32, Margin = new Padding(8, 2, 8, 2) };
            var navQuick4 = new NavButton("Desktop Shortcut") { Width = 204, Height = 32, Margin = new Padding(8, 2, 8, 2) };

            navQuick1.Click += (s, e) => ApiPost("/api/install-plugin", "{}", r => Toast("Studio plugin reinstalled.", true));
            navQuick2.Click += (s, e) => ApiPost("/api/open-folder", "{\"isRoot\":true}", r => Toast("Opened maps directory.", true));
            navQuick3.Click += (s, e) => {
                try { Process.Start("explorer.exe", exeDir); Toast("Opened app folder.", true); }
                catch { Toast("Could not open app folder."); }
            };
            navQuick4.Click += (s, e) => {
                try {
                    string desk = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
                    string lnk = Path.Combine(desk, "BloxSync.lnk");
                    string exe = Assembly.GetExecutingAssembly().Location;
                    string ico = Path.Combine(exeDir, "bloxsync.ico");
                    string ps = string.Format("$w=New-Object -ComObject WScript.Shell;$s=$w.CreateShortcut('{0}');$s.TargetPath='{1}';$s.WorkingDirectory='{2}';$s.IconLocation='{3},0';$s.Save();",
                        lnk.Replace("'", "''"), exe.Replace("'", "''"), exeDir.Replace("'", "''"), ico.Replace("'", "''"));
                    Process.Start(new ProcessStartInfo { FileName = "powershell.exe", Arguments = "-NoProfile -Command \"" + ps + "\"", CreateNoWindow = true, UseShellExecute = false });
                    Toast("Desktop shortcut refreshed!", true);
                } catch { Toast("Shortcut creation failed."); }
            };

            var lblSecNav = new Label { Text = "NAVIGATION", ForeColor = Theme.TextMuted, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 7f, FontStyle.Bold), Padding = new Padding(16, 12, 0, 4), Width = 220, Height = 28 };
            var lblSecAct = new Label { Text = "ACTIONS", ForeColor = Theme.TextMuted, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 7f, FontStyle.Bold), Padding = new Padding(16, 16, 0, 4), Width = 220, Height = 32 };

            // Sidebar footer status
            var sbFooter = new Panel { Dock = DockStyle.Bottom, Height = 46, BackColor = Color.FromArgb(12, 14, 22) };
            var sbFootDiv = new Panel { Dock = DockStyle.Top, Height = 1, BackColor = Theme.CardBorder };
            _sbDot = new Panel { Width = 8, Height = 8, BackColor = Color.Gray, Left = 18, Top = 19 };
            _sbDot.Paint += (s, e) => {
                e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                using (var b = new SolidBrush(_sbDot.BackColor)) e.Graphics.FillEllipse(b, 0, 0, 7, 7);
            };
            _lblStatus = new Label { Text = "Connecting...", ForeColor = Theme.TextMuted, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 8.5f), Left = 34, Top = 14, Width = 160, Height = 18 };
            sbFooter.Controls.Add(sbFootDiv);
            sbFooter.Controls.Add(_sbDot);
            sbFooter.Controls.Add(_lblStatus);

            var navFlow = new FlowLayoutPanel
            {
                Dock = DockStyle.Fill,
                FlowDirection = FlowDirection.TopDown,
                WrapContents = false,
                AutoScroll = false,
                BackColor = Theme.SidebarBg,
                Padding = new Padding(0, 4, 0, 0)
            };
            navFlow.Controls.Add(lblSecNav);
            navFlow.Controls.Add(_btnNavDash);
            navFlow.Controls.Add(_btnNavSettings);
            navFlow.Controls.Add(_btnNavMaps);
            navFlow.Controls.Add(lblSecAct);
            navFlow.Controls.Add(navQuick1);
            navFlow.Controls.Add(navQuick2);
            navFlow.Controls.Add(navQuick3);
            navFlow.Controls.Add(navQuick4);

            sidebar.Controls.Add(navFlow);
            sidebar.Controls.Add(sbFooter);
            sidebar.Controls.Add(divTop);
            sidebar.Controls.Add(logoPanel);

            // ── Content container ────────────────────────────────────────────────
            var content = new Panel { Dock = DockStyle.Fill, BackColor = Theme.Bg, AutoScroll = true };
            var divSide = new Panel { Dock = DockStyle.Left, Width = 1, BackColor = Theme.CardBorder };

            _tabDash     = BuildDashTab();
            _tabSettings = BuildSettingsTab();
            _tabMaps     = BuildMapsTab();

            _tabDash.Visible = true;
            _tabSettings.Visible = false;
            _tabMaps.Visible = false;

            content.Controls.Add(_tabDash);
            content.Controls.Add(_tabSettings);
            content.Controls.Add(_tabMaps);

            Controls.Add(content);
            Controls.Add(divSide);
            Controls.Add(sidebar);
        }

        // ── Dashboard Tab ────────────────────────────────────────────────────────
        Panel BuildDashTab()
        {
            var tab = new Panel { Dock = DockStyle.Fill, BackColor = Theme.Bg, Padding = new Padding(28, 22, 28, 24) };

            var hdr = new Label { Text = "Dashboard", ForeColor = Theme.TextPri, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 16f, FontStyle.Bold), AutoSize = true, Left = 0, Top = 0 };
            var hdrSub = new Label { Text = "Live real-time bidirectional synchronization bridge with Roblox Studio",
                ForeColor = Theme.TextMuted, BackColor = Color.Transparent, Font = new Font("Segoe UI", 9f),
                AutoSize = true, Left = 0, Top = 30 };
            var hdrDiv = new Panel { BackColor = Theme.CardBorder, Height = 1, Left = 0, Top = 56, Width = 1000 };

            // Connection banner card (with Docked Button Container to prevent overlap)
            var connCard = new ModernCard { Left = 0, Top = 70, Height = 76, Width = 1000, CornerRadius = 10 };

            _statusBeacon = new StatusBeacon { Left = 18, Top = 26 };

            var btnContainer = new Panel { Dock = DockStyle.Right, Width = 164, BackColor = Color.Transparent };
            var btnOpenFolder = new ModernButton("Open Map Folder", true, 6)
            { Width = 140, Height = 36, Left = 12, Top = 20 };
            btnOpenFolder.Click += (s, e) => ApiPost("/api/open-folder", "{}", r => Toast("Opened map folder.", true));
            btnContainer.Controls.Add(btnOpenFolder);

            _lblPlaceName = new Label { Text = "Waiting for Roblox Studio...", ForeColor = Theme.TextSec,
                BackColor = Color.Transparent, Font = new Font("Segoe UI", 12f, FontStyle.Bold),
                Left = 52, Top = 16, Width = 600, Height = 24 };

            _connSub = new Label { Text = "Open any place in Roblox Studio to start live-syncing files",
                ForeColor = Theme.TextMuted, BackColor = Color.Transparent, Font = new Font("Segoe UI", 8.5f),
                Left = 52, Top = 42, Width = 600, Height = 18 };

            connCard.Controls.Add(_statusBeacon);
            connCard.Controls.Add(_lblPlaceName);
            connCard.Controls.Add(_connSub);
            connCard.Controls.Add(btnContainer);

            // Active place stats card
            var metaCard = new ModernCard { Left = 0, Top = 160, Height = 104, Width = 1000, CornerRadius = 10 };
            var lblMetaSec = new Label { Text = "ACTIVE PLACE METRICS", ForeColor = Theme.RedPrimary, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 7.5f, FontStyle.Bold), Left = 18, Top = 12, AutoSize = true };

            var statsTable = new TableLayoutPanel
            {
                Left = 18, Top = 34, Width = 964, Height = 56,
                ColumnCount = 3, RowCount = 1,
                BackColor = Color.Transparent
            };
            statsTable.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 33.33f));
            statsTable.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 33.33f));
            statsTable.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 33.34f));

            statsTable.Controls.Add(MakeStatBox("PLACE ID", out _lblPlaceId), 0, 0);
            statsTable.Controls.Add(MakeStatBox("FOLDER NAME", out _lblFolder), 1, 0);
            statsTable.Controls.Add(MakeStatBox("LAST SYNCED", out _lblSynced), 2, 0);

            metaCard.Controls.Add(lblMetaSec);
            metaCard.Controls.Add(statsTable);

            // Activity Log Card (with Sleek Terminal Header)
            var actCard = new ModernCard { Left = 0, Top = 280, Height = 280, Width = 1000, CornerRadius = 10 };
            var lblActSec = new Label { Text = "LIVE ACTIVITY FEED", ForeColor = Theme.RedPrimary, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 7.5f, FontStyle.Bold), Left = 18, Top = 12, AutoSize = true };

            var actHeader = new Panel { Left = 18, Top = 34, Height = 28, Width = 964, BackColor = Color.FromArgb(14, 17, 26) };
            actHeader.Paint += (s, e) => {
                e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                using (var b1 = new SolidBrush(Color.FromArgb(239, 68, 68))) e.Graphics.FillEllipse(b1, 12, 9, 10, 10);
                using (var b2 = new SolidBrush(Color.FromArgb(245, 158, 11))) e.Graphics.FillEllipse(b2, 28, 9, 10, 10);
                using (var b3 = new SolidBrush(Color.FromArgb(16, 185, 129))) e.Graphics.FillEllipse(b3, 44, 9, 10, 10);
                TextRenderer.DrawText(e.Graphics, "REALTIME SYNC STREAM", new Font("Segoe UI", 7.5f, FontStyle.Bold),
                    new Point(64, 7), Theme.TextMuted);
            };

            _activityListBox = new ListBox
            {
                Left = 18, Top = 62, Width = 964, Height = 200,
                BackColor = Theme.InputBg,
                ForeColor = Theme.TextSec,
                BorderStyle = BorderStyle.None,
                Font = new Font("Consolas", 9f),
                ItemHeight = 22,
                DrawMode = DrawMode.OwnerDrawFixed
            };
            _activityListBox.DrawItem += DrawActivityItem;

            actCard.Controls.Add(lblActSec);
            actCard.Controls.Add(actHeader);
            actCard.Controls.Add(_activityListBox);

            tab.Controls.Add(hdr);
            tab.Controls.Add(hdrSub);
            tab.Controls.Add(hdrDiv);
            tab.Controls.Add(connCard);
            tab.Controls.Add(metaCard);
            tab.Controls.Add(actCard);

            tab.Resize += (s, e) =>
            {
                int w = tab.Width - 56;
                if (w < 100) return;
                hdrDiv.Width = connCard.Width = metaCard.Width = actCard.Width = w;
                statsTable.Width = w - 36;
                actHeader.Width = w - 36;
                _activityListBox.Width = w - 36;
                int textW = Math.Max(200, connCard.Width - 230);
                _lblPlaceName.Width = textW;
                _connSub.Width = textW;
            };

            return tab;
        }

        Panel MakeStatBox(string title, out Label valueLabel)
        {
            var p = new Panel { Dock = DockStyle.Fill, Height = 52, BackColor = Color.FromArgb(14, 17, 26), Margin = new Padding(0, 0, 8, 0) };
            var lblT = new Label { Text = title, ForeColor = Theme.TextMuted, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 7f, FontStyle.Bold), Left = 12, Top = 7, AutoSize = true };
            valueLabel = new Label { Text = "\u2014", ForeColor = Theme.TextPri, BackColor = Color.Transparent,
                Font = new Font("Consolas", 9.5f, FontStyle.Bold), Left = 12, Top = 24, Width = 260, Height = 20 };
            p.Controls.Add(lblT);
            p.Controls.Add(valueLabel);
            p.Paint += (s, e) => {
                e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                using (var pen = new Pen(Theme.CardBorder, 1f))
                    e.Graphics.DrawRectangle(pen, 0, 0, p.Width - 1, p.Height - 1);
            };
            return p;
        }

        void DrawActivityItem(object sender, DrawItemEventArgs e)
        {
            if (e.Index < 0 || e.Index >= _activityListBox.Items.Count) return;
            string text = _activityListBox.Items[e.Index].ToString();

            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            e.Graphics.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;

            Color rowBg = (e.Index % 2 == 0) ? Theme.InputBg : Color.FromArgb(11, 14, 21);
            using (var b = new SolidBrush(rowBg))
                e.Graphics.FillRectangle(b, e.Bounds);

            int splitIdx = text.IndexOf("  ");
            string timePart = splitIdx > 0 ? text.Substring(0, splitIdx) : "";
            string msgPart = splitIdx > 0 ? text.Substring(splitIdx + 2) : text;

            int x = e.Bounds.X + 8;
            if (!string.IsNullOrEmpty(timePart))
            {
                TextRenderer.DrawText(e.Graphics, timePart, new Font("Consolas", 8.5f),
                    new Point(x, e.Bounds.Y + 4), Theme.TextMuted);
                x += 74;
            }

            Color msgCol = Theme.TextSec;
            if (msgPart.StartsWith("Connected", StringComparison.OrdinalIgnoreCase)) msgCol = Theme.GreenDot;
            else if (msgPart.StartsWith("Settings", StringComparison.OrdinalIgnoreCase)) msgCol = Theme.AmberDot;
            else if (msgPart.StartsWith("Maps directory", StringComparison.OrdinalIgnoreCase)) msgCol = Color.FromArgb(96, 165, 250);

            TextRenderer.DrawText(e.Graphics, msgPart, new Font("Consolas", 9f),
                new Point(x, e.Bounds.Y + 3), msgCol);
        }

        // ── Settings Tab ─────────────────────────────────────────────────────────
        Panel BuildSettingsTab()
        {
            var tab = new Panel { Dock = DockStyle.Fill, BackColor = Theme.Bg, Padding = new Padding(28, 22, 28, 24), Visible = false, AutoScroll = true };

            var hdr = new Label { Text = "Settings", ForeColor = Theme.TextPri, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 16f, FontStyle.Bold), AutoSize = true, Left = 0, Top = 0 };
            var hdrSub = new Label { Text = "Configure storage locations, map isolation, background behavior, and model import parameters",
                ForeColor = Theme.TextMuted, BackColor = Color.Transparent, Font = new Font("Segoe UI", 9f),
                AutoSize = true, Left = 0, Top = 30 };
            var hdrDiv = new Panel { BackColor = Theme.CardBorder, Height = 1, Left = 0, Top = 56, Width = 1000 };

            // 1. Storage Card
            var storeCard = new ModernCard { Left = 0, Top = 70, Height = 114, Width = 1000, CornerRadius = 10 };
            var lblStoreSec = new Label { Text = "MAPS OUTPUT DIRECTORY", ForeColor = Theme.RedPrimary, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 7.5f, FontStyle.Bold), Left = 18, Top = 12, AutoSize = true };

            _txtMapsDir = new ModernInput { Left = 18, Top = 36, Width = 640, Height = 34 };
            var btnBrowse = new ModernButton("Browse...", true, 6) { Width = 96, Height = 34, Left = 668, Top = 36 };
            btnBrowse.Click += (s, e) => BrowseFolder();

            _lblMapsDir = new Label { Text = "Active Target: ...", ForeColor = Theme.TextMuted, BackColor = Color.Transparent,
                Font = new Font("Consolas", 8.5f), Left = 18, Top = 78, AutoSize = true };

            storeCard.Controls.Add(lblStoreSec);
            storeCard.Controls.Add(_txtMapsDir);
            storeCard.Controls.Add(btnBrowse);
            storeCard.Controls.Add(_lblMapsDir);

            // 2. Sync Options Card
            var optCard = new ModernCard { Left = 0, Top = 198, Height = 210, Width = 1000, CornerRadius = 10 };
            var lblOptSec = new Label { Text = "SYNCHRONIZATION OPTIONS", ForeColor = Theme.RedPrimary, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 7.5f, FontStyle.Bold), Left = 18, Top = 12, AutoSize = true };

            _chkModels    = new ModernToggleSwitch("Import 3D Model folders in Workspace") { Left = 18, Top = 38, Width = 440, Checked = true };
            _chkLocations = new ModernToggleSwitch("Save Spatial Coordinates (model.json with CFrame)") { Left = 18, Top = 78, Width = 440, Checked = true };
            _chkDups      = new ModernToggleSwitch("Group duplicate models into _duplicates_catalog.json") { Left = 18, Top = 118, Width = 440, Checked = true };

            var lblThresh = new Label { Text = "Duplicate Model Threshold", ForeColor = Theme.TextSec, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 8.5f, FontStyle.Bold), Left = 500, Top = 38, AutoSize = true };
            _txtThreshold = new ModernInput { Left = 500, Top = 58, Width = 100, Height = 32, Value = "5" };
            var lblThreshHint = new Label { Text = "Instances before models are categorized into catalog.", ForeColor = Theme.TextMuted,
                BackColor = Color.Transparent, Font = new Font("Segoe UI", 8f), Left = 500, Top = 94, AutoSize = true };

            var lblIgn = new Label { Text = "Ignored Model Names", ForeColor = Theme.TextSec, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 8.5f, FontStyle.Bold), Left = 500, Top = 122, AutoSize = true };
            _txtIgnored = new ModernInput { Left = 500, Top = 142, Width = 380, Height = 32, Value = "Tree, Rock, Grass, TerrainMesh, Fence" };
            var lblIgnHint = new Label { Text = "Comma-separated model names to group automatically.", ForeColor = Theme.TextMuted,
                BackColor = Color.Transparent, Font = new Font("Segoe UI", 8f), Left = 500, Top = 178, AutoSize = true };

            optCard.Controls.Add(lblOptSec);
            optCard.Controls.Add(_chkModels);
            optCard.Controls.Add(_chkLocations);
            optCard.Controls.Add(_chkDups);
            optCard.Controls.Add(lblThresh);
            optCard.Controls.Add(_txtThreshold);
            optCard.Controls.Add(lblThreshHint);
            optCard.Controls.Add(lblIgn);
            optCard.Controls.Add(_txtIgnored);
            optCard.Controls.Add(lblIgnHint);

            // 3. Application & Close Behavior Card
            var closeCard = new ModernCard { Left = 0, Top = 422, Height = 175, Width = 1000, CornerRadius = 10 };
            var lblCloseSec = new Label { Text = "WINDOW & BACKGROUND BEHAVIOR", ForeColor = Theme.RedPrimary, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 7.5f, FontStyle.Bold), Left = 18, Top = 12, AutoSize = true };

            var lblCloseOpt = new Label { Text = "When closing the application window [X]:", ForeColor = Theme.TextPri, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 8.5f, FontStyle.Bold), Left = 18, Top = 34, AutoSize = true };

            _radCloseAsk = new ModernRadioButton("Ask every time (show background sync confirmation)") { Left = 18, Top = 58, Width = 460, Checked = true };
            _radCloseMin = new ModernRadioButton("Minimize to system tray (keep Roblox Studio live sync active in background)") { Left = 18, Top = 84, Width = 560 };
            _radCloseExit = new ModernRadioButton("Fully close application (stop synchronization server and exit)") { Left = 18, Top = 110, Width = 520 };

            _chkDontAskClose = new ModernToggleSwitch("Don't ask confirmation when closing (remember my choice)") { Left = 18, Top = 144, Width = 500, Checked = false };

            _radCloseAsk.CheckedChanged += (s, e) => {
                if (_radCloseAsk.Checked) _chkDontAskClose.Checked = false;
            };
            _chkDontAskClose.CheckedChanged += (s, e) => {
                if (_chkDontAskClose.Checked && _radCloseAsk.Checked) _radCloseMin.Checked = true;
            };

            closeCard.Controls.Add(lblCloseSec);
            closeCard.Controls.Add(lblCloseOpt);
            closeCard.Controls.Add(_radCloseAsk);
            closeCard.Controls.Add(_radCloseMin);
            closeCard.Controls.Add(_radCloseExit);
            closeCard.Controls.Add(_chkDontAskClose);

            // 4. Save Button
            var btnSave = new ModernButton("Save Configuration", true, 6)
            { Width = 170, Height = 38, Left = 0, Top = 612 };
            btnSave.Click += (s, e) => SaveSettings();

            var spacer = new Panel { Left = 0, Top = 658, Height = 40, Width = 100, BackColor = Color.Transparent };

            tab.Controls.Add(hdr);
            tab.Controls.Add(hdrSub);
            tab.Controls.Add(hdrDiv);
            tab.Controls.Add(storeCard);
            tab.Controls.Add(optCard);
            tab.Controls.Add(closeCard);
            tab.Controls.Add(btnSave);
            tab.Controls.Add(spacer);

            tab.Resize += (s, e) =>
            {
                int w = tab.Width - 56 - (tab.VerticalScroll.Visible ? SystemInformation.VerticalScrollBarWidth : 0);
                if (w < 100) return;
                hdrDiv.Width = storeCard.Width = optCard.Width = closeCard.Width = w;
                _txtMapsDir.Width = Math.Max(200, w - 146);
                btnBrowse.Left = _txtMapsDir.Width + 28;
                _txtIgnored.Width = Math.Max(200, w - 520);
            };

            return tab;
        }

        // ── Maps Tab ─────────────────────────────────────────────────────────────
        Panel BuildMapsTab()
        {
            var tab = new Panel { Dock = DockStyle.Fill, BackColor = Theme.Bg, Padding = new Padding(28, 22, 28, 24), Visible = false };

            var hdr = new Label { Text = "Registered Maps", ForeColor = Theme.TextPri, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 16f, FontStyle.Bold), AutoSize = true, Left = 0, Top = 0 };
            var hdrSub = new Label { Text = "Every Roblox place mapped and isolated in your local workspace",
                ForeColor = Theme.TextMuted, BackColor = Color.Transparent, Font = new Font("Segoe UI", 9f),
                AutoSize = true, Left = 0, Top = 30 };
            var hdrDiv = new Panel { BackColor = Theme.CardBorder, Height = 1, Left = 0, Top = 56, Width = 1000 };

            var mapsCard = new ModernCard { Left = 0, Top = 70, Height = 540, Width = 1000, CornerRadius = 10 };
            var lblMapsSec = new Label { Text = "SYNCED PLACES REPOSITORY", ForeColor = Theme.RedPrimary, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 7.5f, FontStyle.Bold), Left = 18, Top = 12, AutoSize = true };

            // Dynamic Table Header using Docking
            var tblHeader = new Panel { Left = 18, Top = 34, Height = 32, Width = 964, BackColor = Color.FromArgb(14, 18, 27) };
            var thAction = new Label { Text = "ACTION", ForeColor = Theme.TextMuted, Font = new Font("Segoe UI", 7.5f, FontStyle.Bold),
                Dock = DockStyle.Right, Width = 90, TextAlign = ContentAlignment.MiddleCenter };
            var thSync   = new Label { Text = "LAST SYNCED", ForeColor = Theme.TextMuted, Font = new Font("Segoe UI", 7.5f, FontStyle.Bold),
                Dock = DockStyle.Right, Width = 120, TextAlign = ContentAlignment.MiddleCenter };
            var thPid    = new Label { Text = "PLACE ID", ForeColor = Theme.TextMuted, Font = new Font("Segoe UI", 7.5f, FontStyle.Bold),
                Dock = DockStyle.Right, Width = 140, TextAlign = ContentAlignment.MiddleLeft, Padding = new Padding(10, 0, 0, 0) };
            var thName   = new Label { Text = "PLACE NAME", ForeColor = Theme.TextMuted, Font = new Font("Segoe UI", 7.5f, FontStyle.Bold),
                Dock = DockStyle.Left, Width = 260, TextAlign = ContentAlignment.MiddleLeft, Padding = new Padding(12, 0, 0, 0) };
            var thFolder = new Label { Text = "FOLDER NAME", ForeColor = Theme.TextMuted, Font = new Font("Segoe UI", 7.5f, FontStyle.Bold),
                Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleLeft, Padding = new Padding(10, 0, 0, 0) };

            tblHeader.Controls.Add(thFolder);
            tblHeader.Controls.Add(thPid);
            tblHeader.Controls.Add(thSync);
            tblHeader.Controls.Add(thAction);
            tblHeader.Controls.Add(thName);

            _mapsListPanel = new Panel { Left = 18, Top = 68, Width = 964, Height = 450, BackColor = Theme.CardBg, AutoScroll = true };

            mapsCard.Controls.Add(lblMapsSec);
            mapsCard.Controls.Add(tblHeader);
            mapsCard.Controls.Add(_mapsListPanel);

            tab.Controls.Add(hdr);
            tab.Controls.Add(hdrSub);
            tab.Controls.Add(hdrDiv);
            tab.Controls.Add(mapsCard);

            tab.Resize += (s, e) =>
            {
                int w = tab.Width - 56;
                if (w < 100) return;
                hdrDiv.Width = mapsCard.Width = w;
                tblHeader.Width = _mapsListPanel.Width = w - 36;
                mapsCard.Height = tab.Height - 96;
                _mapsListPanel.Height = mapsCard.Height - 78;
            };

            return tab;
        }

        // ── Tab Switching ────────────────────────────────────────────────────────
        void ShowTab(int idx)
        {
            _tabDash.Visible     = idx == 0;
            _tabSettings.Visible = idx == 1;
            _tabMaps.Visible     = idx == 2;

            _btnNavDash.IsActive     = idx == 0;
            _btnNavSettings.IsActive = idx == 1;
            _btnNavMaps.IsActive     = idx == 2;

            _btnNavDash.Invalidate();
            _btnNavSettings.Invalidate();
            _btnNavMaps.Invalidate();

            if (idx == 1) LoadSettings();
            if (idx == 2) RefreshMaps();

            // Smooth entrance glide animation
            _currentAnimTab = idx == 0 ? _tabDash : (idx == 1 ? _tabSettings : _tabMaps);
            StartTabEntranceAnim(_currentAnimTab);
        }

        void StartTabEntranceAnim(Panel targetTab)
        {
            if (targetTab == null) return;
            if (_tabAnimTimer == null)
            {
                _tabAnimTimer = new Timer { Interval = 16 };
                _tabAnimTimer.Tick += (s, e) =>
                {
                    _tabAnimProgress++;
                    if (_tabAnimProgress >= 4 || _currentAnimTab == null)
                    {
                        _tabAnimTimer.Stop();
                        if (_currentAnimTab != null)
                            _currentAnimTab.Padding = new Padding(28, 22, 28, 24);
                    }
                    else
                    {
                        int[] offsets = { 12, 7, 3, 0 };
                        int offset = offsets[Math.Min(_tabAnimProgress, offsets.Length - 1)];
                        _currentAnimTab.Padding = new Padding(28, 22 + offset, 28, 24);
                    }
                };
            }
            _tabAnimProgress = 0;
            targetTab.Padding = new Padding(28, 34, 28, 24);
            _tabAnimTimer.Stop();
            _tabAnimTimer.Start();
        }

        // ── HTTP API ─────────────────────────────────────────────────────────────
        void ApiGet(string path, Action<string> callback)
        {
            try
            {
                var wc = new WebClient();
                wc.DownloadStringCompleted += (s, e) =>
                {
                    if (e.Error == null && callback != null)
                        BeginInvoke(new Action(() => callback(e.Result)));
                    wc.Dispose();
                };
                wc.DownloadStringAsync(new Uri(_serverUrl + path));
            }
            catch { }
        }

        void ApiPost(string path, string json, Action<string> callback)
        {
            try
            {
                var wc = new WebClient();
                wc.Headers[HttpRequestHeader.ContentType] = "application/json";
                wc.UploadStringCompleted += (s, e) =>
                {
                    if (callback != null)
                        BeginInvoke(new Action(() => callback(e.Error == null ? e.Result : null)));
                    wc.Dispose();
                };
                wc.UploadStringAsync(new Uri(_serverUrl + path), "POST", json);
            }
            catch { }
        }

        // ── Animated Toast Notification ──────────────────────────────────────────
        ModernCard _toastCard;
        Label _toastText;
        Timer _toastTimer;
        Timer _toastSlideTimer;
        int _toastTargetTop;
        int _toastCurrentTop;
        bool _toastHiding;

        void Toast(string msg, bool ok = false)
        {
            if (_toastCard == null)
            {
                _toastCard = new ModernCard { CornerRadius = 8, Height = 42, Width = 280, Visible = false };
                _toastText = new Label
                {
                    Dock = DockStyle.Fill,
                    TextAlign = ContentAlignment.MiddleCenter,
                    Font = new Font("Segoe UI", 9f, FontStyle.Bold),
                    ForeColor = Theme.TextPri,
                    BackColor = Color.Transparent
                };
                _toastCard.Controls.Add(_toastText);
                Controls.Add(_toastCard);
                _toastCard.BringToFront();

                _toastTimer = new Timer { Interval = 3200 };
                _toastTimer.Tick += (s, e) =>
                {
                    _toastTimer.Stop();
                    _toastHiding = true;
                    _toastSlideTimer.Start();
                };

                _toastSlideTimer = new Timer { Interval = 15 };
                _toastSlideTimer.Tick += (s, e) =>
                {
                    if (_toastHiding)
                    {
                        _toastCurrentTop += 6;
                        _toastCard.Top = _toastCurrentTop;
                        if (_toastCurrentTop >= Height)
                        {
                            _toastSlideTimer.Stop();
                            _toastCard.Visible = false;
                        }
                    }
                    else
                    {
                        if (_toastCurrentTop > _toastTargetTop)
                        {
                            int diff = _toastCurrentTop - _toastTargetTop;
                            int step = Math.Max(2, (int)(diff * 0.35f));
                            _toastCurrentTop -= step;
                            _toastCard.Top = _toastCurrentTop;
                        }
                        else
                        {
                            _toastCurrentTop = _toastTargetTop;
                            _toastCard.Top = _toastCurrentTop;
                            _toastSlideTimer.Stop();
                        }
                    }
                };
            }

            _toastText.Text = msg;
            _toastText.ForeColor = ok ? Theme.GreenDot : Theme.TextPri;
            _toastCard.Width = Math.Max(240, TextRenderer.MeasureText(msg, _toastText.Font).Width + 44);
            _toastCard.Left = Width - _toastCard.Width - 28;
            _toastTargetTop = Height - 82;
            _toastCurrentTop = Height - 30;
            _toastCard.Top = _toastCurrentTop;
            _toastCard.Visible = true;
            _toastCard.BringToFront();
            _toastHiding = false;

            _toastTimer.Stop();
            _toastSlideTimer.Stop();
            _toastSlideTimer.Start();
            _toastTimer.Start();
        }

        void FeedLog(string msg)
        {
            string ts = DateTime.Now.ToString("HH:mm:ss");
            _feedLines.Add(ts + "  " + msg);
            if (_feedLines.Count > 100) _feedLines.RemoveAt(0);

            if (_activityListBox != null)
            {
                _activityListBox.BeginUpdate();
                _activityListBox.Items.Clear();
                for (int i = _feedLines.Count - 1; i >= 0; i--)
                    _activityListBox.Items.Add(_feedLines[i]);
                _activityListBox.EndUpdate();
            }
        }

        // ── Status Poll ──────────────────────────────────────────────────────────
        void PollStatus()
        {
            ApiGet("/api/status", json =>
            {
                try
                {
                    bool connected = false;
                    string name = null, pid = null, folder = null, synced = null, mapsDir = null;

                    name     = JsonVal(json, "placeName");
                    pid      = JsonVal(json, "placeId");
                    folder   = JsonVal(json, "folderName");
                    synced   = JsonVal(json, "lastSyncedAt");
                    mapsDir  = JsonVal(json, "mapsDir");
                    string activeBlock = JsonBlock(json, "activeMap");
                    if (!string.IsNullOrEmpty(activeBlock) && activeBlock != "null")
                    {
                        connected = true;
                        name   = JsonVal(activeBlock, "placeName");
                        pid    = JsonVal(activeBlock, "placeId");
                        folder = JsonVal(activeBlock, "folderName");
                        synced = JsonVal(activeBlock, "lastSyncedAt");
                    }

                    _sbDot.BackColor = connected ? Theme.GreenDot : Color.Gray;
                    _sbDot.Invalidate();
                    _lblStatus.Text  = connected ? "Connected" : "Ready";

                    if (_statusBeacon != null)
                    {
                        _statusBeacon.IsOnline = connected;
                        _statusBeacon.Invalidate();
                    }

                    if (connected)
                    {
                        _lblPlaceName.Text    = name ?? "Unnamed Place";
                        _lblPlaceName.ForeColor = Theme.TextPri;
                        _lblPlaceId.Text     = pid ?? "-";
                        _lblFolder.Text      = folder ?? "-";
                        _connSub.Text        = "Place ID: " + pid + "  •  Folder: " + folder;

                        if (!string.IsNullOrEmpty(synced) && synced != "null")
                        {
                            try
                            {
                                var dt = DateTime.Parse(synced).ToLocalTime();
                                _lblSynced.Text = dt.ToString("HH:mm:ss");
                            }
                            catch { _lblSynced.Text = synced; }
                        }
                        else _lblSynced.Text = "Never";

                        if (pid != _lastPlaceId)
                        {
                            FeedLog("Connected to \"" + (name ?? "Unnamed") + "\" (ID " + pid + ")");
                            _lastPlaceId = pid;
                        }
                    }
                    else
                    {
                        _lblPlaceName.Text     = "Waiting for Roblox Studio...";
                        _lblPlaceName.ForeColor = Theme.TextMuted;
                        _connSub.Text          = "Open any place in Roblox Studio to start live-syncing files";
                        _lblPlaceId.Text = _lblFolder.Text = "\u2014";
                        _lblSynced.Text = "Never";
                        _lastPlaceId = null;
                    }

                    if (!string.IsNullOrEmpty(mapsDir) && mapsDir != "null")
                        _lblMapsDir.Text = "Active Target: " + mapsDir;
                }
                catch { }
            });
        }

        // ── Load Settings ────────────────────────────────────────────────────────
        void LoadSettings()
        {
            ApiGet("/api/settings", json =>
            {
                try
                {
                    string md  = JsonVal(json, "mapsDir");
                    string cmd = JsonVal(json, "currentMapsDir");
                    string im  = JsonVal(json, "importModels");
                    string il  = JsonVal(json, "importModelLocations");
                    string gd  = JsonVal(json, "groupDuplicates");
                    string dt  = JsonVal(json, "duplicateThreshold");
                    string ns  = JsonVal(json, "ignoredModelNames");
                    string ca  = JsonVal(json, "closeAction");
                    string da  = JsonVal(json, "dontAskCloseAction");

                    if (!string.IsNullOrEmpty(md))  _txtMapsDir.Value = md;
                    if (!string.IsNullOrEmpty(cmd)) _lblMapsDir.Text  = "Active Target: " + cmd;
                    if (!string.IsNullOrEmpty(im))  _chkModels.Checked    = im == "true" || im == "True";
                    if (!string.IsNullOrEmpty(il))  _chkLocations.Checked = il == "true" || il == "True";
                    if (!string.IsNullOrEmpty(gd))  _chkDups.Checked      = gd == "true" || gd == "True";
                    if (!string.IsNullOrEmpty(dt))  _txtThreshold.Value   = dt;

                    if (!string.IsNullOrEmpty(ca))
                    {
                        _closeAction = ca;
                        if (ca == "minimize") _radCloseMin.Checked = true;
                        else if (ca == "exit") _radCloseExit.Checked = true;
                        else _radCloseAsk.Checked = true;
                    }
                    if (!string.IsNullOrEmpty(da))
                    {
                        _dontAskCloseAction = da == "true" || da == "True";
                        _chkDontAskClose.Checked = _dontAskCloseAction;
                    }

                    if (!string.IsNullOrEmpty(ns) && ns.StartsWith("["))
                    {
                        var items = new List<string>();
                        bool inStr = false; var cur = new StringBuilder();
                        foreach (char ch in ns)
                        {
                            if (ch == '"') { if (inStr && cur.Length > 0) items.Add(cur.ToString()); cur.Clear(); inStr = !inStr; }
                            else if (inStr) cur.Append(ch);
                        }
                        _txtIgnored.Value = string.Join(", ", items.ToArray());
                    }
                }
                catch { }
            });
        }

        // ── Save Settings ────────────────────────────────────────────────────────
        void SaveSettings()
        {
            string md = _txtMapsDir.Value.Trim();
            if (string.IsNullOrEmpty(md)) md = "./maps";
            string[] parts = _txtIgnored.Value.Split(',');
            var names = new List<string>();
            foreach (var p in parts) { string t = p.Trim(); if (t.Length > 0) names.Add("\"" + t + "\""); }
            int thresh = 5;
            int.TryParse(_txtThreshold.Value.Trim(), out thresh);

            string act = _radCloseMin.Checked ? "minimize" : (_radCloseExit.Checked ? "exit" : "ask");
            bool da = _chkDontAskClose.Checked;
            _closeAction = act;
            _dontAskCloseAction = da;

            string payload = "{" +
                "\"mapsDir\":\"" + md.Replace("\\", "\\\\") + "\"," +
                "\"importModels\":" + (_chkModels.Checked ? "true" : "false") + "," +
                "\"importModelLocations\":" + (_chkLocations.Checked ? "true" : "false") + "," +
                "\"groupDuplicates\":" + (_chkDups.Checked ? "true" : "false") + "," +
                "\"duplicateThreshold\":" + thresh + "," +
                "\"ignoredModelNames\":[" + string.Join(",", names.ToArray()) + "]," +
                "\"closeAction\":\"" + act + "\"," +
                "\"dontAskCloseAction\":" + (da ? "true" : "false") +
                "}";

            ApiPost("/api/settings", payload, r =>
            {
                if (r != null)
                {
                    string cmd = JsonVal(r, "currentMapsDir");
                    if (!string.IsNullOrEmpty(cmd)) _lblMapsDir.Text = "Active Target: " + cmd;
                    Toast("Configuration saved successfully.", true);
                    FeedLog("Settings saved. Maps directory: " + md);
                    PollStatus();
                }
                else Toast("Failed to save configuration.");
            });
        }

        // ── Browse Folder ────────────────────────────────────────────────────────
        void BrowseFolder()
        {
            Toast("Opening folder picker...");
            ApiPost("/api/browse-folder", "{}", r =>
            {
                if (r == null) { Toast("Browse folder failed."); return; }
                string sp = JsonVal(r, "selectedPath");
                string ok = JsonVal(r, "success");
                string cn = JsonVal(r, "cancelled");
                if (ok == "true" && !string.IsNullOrEmpty(sp) && sp != "null")
                {
                    _txtMapsDir.Value = sp;
                    _lblMapsDir.Text = "Active Target: " + sp;
                    Toast("Storage folder set: " + sp, true);
                    FeedLog("Maps directory updated: " + sp);
                }
                else if (cn == "true") Toast("Folder selection cancelled.");
                else Toast("Browse failed.");
            });
        }

        // ── System Tray & Window Close Behavior ──────────────────────────────────
        void InitTrayIcon()
        {
            _trayMenu = new ContextMenuStrip();
            _trayMenu.BackColor = Theme.CardBg;
            _trayMenu.ForeColor = Theme.TextPri;
            _trayMenu.ShowImageMargin = false;

            var itemOpen = new ToolStripMenuItem("Open BloxSync");
            itemOpen.Font = new Font("Segoe UI", 9f, FontStyle.Bold);
            itemOpen.Click += (s, e) => RestoreFromTray();

            var itemFolder = new ToolStripMenuItem("Open Map Folder");
            itemFolder.Click += (s, e) => ApiPost("/api/open-folder", "{}", r => Toast("Opened map folder.", true));

            var itemReinstall = new ToolStripMenuItem("Reinstall Studio Plugin");
            itemReinstall.Click += (s, e) => ApiPost("/api/install-plugin", "{}", r => Toast("Studio plugin reinstalled.", true));

            var itemExit = new ToolStripMenuItem("Exit BloxSync");
            itemExit.Click += (s, e) => ExitApplication();

            _trayMenu.Items.Add(itemOpen);
            _trayMenu.Items.Add(new ToolStripSeparator());
            _trayMenu.Items.Add(itemFolder);
            _trayMenu.Items.Add(itemReinstall);
            _trayMenu.Items.Add(new ToolStripSeparator());
            _trayMenu.Items.Add(itemExit);

            _trayIcon = new NotifyIcon();
            _trayIcon.Text = "BloxSync - Roblox Studio Bridge";
            _trayIcon.Icon = this.Icon;
            _trayIcon.ContextMenuStrip = _trayMenu;
            _trayIcon.Visible = false;

            _trayIcon.DoubleClick += (s, e) => RestoreFromTray();
        }

        public void RestoreFromTray()
        {
            Show();
            WindowState = FormWindowState.Normal;
            ShowInTaskbar = true;
            Activate();
            BringToFront();
        }

        public void MinimizeToTray(bool showBalloon = true)
        {
            Hide();
            if (_trayIcon != null)
            {
                _trayIcon.Visible = true;
                if (showBalloon && !_hasShownTrayBalloon)
                {
                    _hasShownTrayBalloon = true;
                    _trayIcon.ShowBalloonTip(3000, "BloxSync Running in Background", "BloxSync is minimized to the system tray and continuing to sync. Double-click this icon to reopen.", ToolTipIcon.Info);
                }
            }
        }

        public void ExitApplication()
        {
            _isExiting = true;
            if (_trayIcon != null)
            {
                _trayIcon.Visible = false;
                _trayIcon.Dispose();
            }
            if (_serverProcess != null && !_serverProcess.HasExited)
            {
                try { _serverProcess.Kill(); } catch { }
            }
            Application.Exit();
        }

        void SaveCloseActionSettings(string action, bool dontAsk)
        {
            _closeAction = action;
            _dontAskCloseAction = dontAsk;
            string payload = "{\"closeAction\":\"" + action + "\",\"dontAskCloseAction\":" + (dontAsk ? "true" : "false") + "}";
            ApiPost("/api/settings", payload, r => { });
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            if (_isExiting || e.CloseReason == CloseReason.WindowsShutDown || e.CloseReason == CloseReason.ApplicationExitCall)
            {
                _isExiting = true;
                if (_trayIcon != null) { _trayIcon.Visible = false; _trayIcon.Dispose(); }
                if (_serverProcess != null && !_serverProcess.HasExited)
                {
                    try { _serverProcess.Kill(); } catch { }
                }
                base.OnFormClosing(e);
                return;
            }

            if (_dontAskCloseAction)
            {
                if (_closeAction == "minimize")
                {
                    e.Cancel = true;
                    MinimizeToTray();
                    return;
                }
                else if (_closeAction == "exit")
                {
                    _isExiting = true;
                    if (_trayIcon != null) { _trayIcon.Visible = false; _trayIcon.Dispose(); }
                    if (_serverProcess != null && !_serverProcess.HasExited)
                    {
                        try { _serverProcess.Kill(); } catch { }
                    }
                    base.OnFormClosing(e);
                    return;
                }
            }

            e.Cancel = true;
            using (var dlg = new CloseConfirmDialog())
            {
                dlg.ShowDialog(this);
                if (dlg.Choice == CloseChoice.Minimize)
                {
                    if (dlg.DontAskAgain)
                    {
                        _closeAction = "minimize";
                        _dontAskCloseAction = true;
                        SaveCloseActionSettings("minimize", true);
                    }
                    MinimizeToTray();
                }
                else if (dlg.Choice == CloseChoice.Exit)
                {
                    if (dlg.DontAskAgain)
                    {
                        _closeAction = "exit";
                        _dontAskCloseAction = true;
                        SaveCloseActionSettings("exit", true);
                    }
                    ExitApplication();
                }
            }
        }

        // ── Refresh Maps (Rock-Solid Dock Layout) ────────────────────────────────
        void RefreshMaps()
        {
            ApiGet("/api/maps", json =>
            {
                try
                {
                    _mapsListPanel.Controls.Clear();
                    string activePid = JsonVal(json, "activePlaceId");
                    string mapsBlock = JsonBlock(json, "maps");
                    if (string.IsNullOrEmpty(mapsBlock) || mapsBlock == "null" || mapsBlock == "{}")
                    {
                        var empty = new Label { Text = "No maps registered yet. Open a place in Roblox Studio to begin.",
                            ForeColor = Theme.TextMuted, BackColor = Color.Transparent, Font = new Font("Segoe UI", 9.5f),
                            Left = 20, Top = 20, AutoSize = true };
                        _mapsListPanel.Controls.Add(empty);
                        return;
                    }

                    int y = 0;
                    var entries = SplitMapEntries(mapsBlock);
                    foreach (var entry in entries)
                    {
                        string pname  = JsonVal(entry, "placeName");
                        string pid    = JsonVal(entry, "placeId");
                        string folder = JsonVal(entry, "folderName");
                        string lsync  = JsonVal(entry, "lastSyncedAt");
                        bool isActive = !string.IsNullOrEmpty(pid) && pid == activePid;

                        var row = new Panel
                        {
                            Dock = DockStyle.Top,
                            Height = 48,
                            BackColor = isActive ? Color.FromArgb(22, 28, 42) : (y % 2 == 0 ? Color.FromArgb(17, 21, 31) : Color.FromArgb(14, 18, 27)),
                            Padding = new Padding(0)
                        };

                        // 1. Open Button (Dock Right)
                        string capturedFolder = folder ?? "";
                        var btnOpenContainer = new Panel { Dock = DockStyle.Right, Width = 90, BackColor = Color.Transparent };
                        var btnOpen = new ModernButton("Open", false, 5)
                        { Width = 64, Height = 28, Left = 12, Top = 10 };
                        btnOpen.Click += (s, e) =>
                            ApiPost("/api/open-folder", "{\"folderName\":\"" + capturedFolder.Replace("\\", "\\\\") + "\"}", r => Toast("Opened " + capturedFolder, true));
                        btnOpenContainer.Controls.Add(btnOpen);

                        // 2. Last Synced (Dock Right)
                        string syncText = "Never";
                        if (!string.IsNullOrEmpty(lsync) && lsync != "null")
                        {
                            try { syncText = DateTime.Parse(lsync).ToLocalTime().ToString("MM/dd HH:mm"); } catch { }
                        }
                        var lSync = new Label
                        {
                            Text = syncText,
                            ForeColor = Theme.TextMuted,
                            BackColor = Color.Transparent,
                            Font = new Font("Segoe UI", 8.5f),
                            Dock = DockStyle.Right,
                            Width = 120,
                            TextAlign = ContentAlignment.MiddleCenter
                        };

                        // 3. Place ID badge (Dock Right)
                        var pidContainer = new Panel { Dock = DockStyle.Right, Width = 140, BackColor = Color.Transparent };
                        var lPid = new Label
                        {
                            Text = pid ?? "-",
                            ForeColor = Color.FromArgb(248, 113, 113),
                            BackColor = Color.FromArgb(9, 12, 18),
                            Font = new Font("Consolas", 8.5f, FontStyle.Bold),
                            Left = 6, Top = 12, Width = 124, Height = 24,
                            TextAlign = ContentAlignment.MiddleCenter
                        };
                        lPid.Paint += (s, e) => {
                            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                            using (var pen = new Pen(Theme.CardBorder, 1f))
                                e.Graphics.DrawRectangle(pen, 0, 0, lPid.Width - 1, lPid.Height - 1);
                        };
                        pidContainer.Controls.Add(lPid);

                        // 4. Place Name (Dock Left)
                        var lName = new Label
                        {
                            Text = (pname ?? "Unnamed") + (isActive ? "  [ACTIVE]" : ""),
                            ForeColor = isActive ? Theme.GreenDot : Theme.TextPri,
                            BackColor = Color.Transparent,
                            Font = new Font("Segoe UI", 9.5f, FontStyle.Bold),
                            Dock = DockStyle.Left,
                            Width = 260,
                            TextAlign = ContentAlignment.MiddleLeft,
                            Padding = new Padding(12, 0, 0, 0)
                        };

                        // 5. Folder Name (Dock Fill)
                        var lFolder = new Label
                        {
                            Text = folder ?? "-",
                            ForeColor = Theme.TextMuted,
                            BackColor = Color.Transparent,
                            Font = new Font("Consolas", 8.5f),
                            Dock = DockStyle.Fill,
                            TextAlign = ContentAlignment.MiddleLeft,
                            Padding = new Padding(10, 0, 0, 0)
                        };

                        row.Controls.Add(lFolder);
                        row.Controls.Add(pidContainer);
                        row.Controls.Add(lSync);
                        row.Controls.Add(btnOpenContainer);
                        row.Controls.Add(lName);

                        row.Paint += (s, e) => {
                            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                            using (var pen = new Pen(Theme.CardBorder, 1f))
                                e.Graphics.DrawLine(pen, 0, row.Height - 1, row.Width, row.Height - 1);
                        };

                        _mapsListPanel.Controls.Add(row);
                        row.BringToFront();
                        y++;
                    }
                }
                catch { }
            });
        }

        // ── JSON Parsers ─────────────────────────────────────────────────────────
        static string JsonVal(string json, string key)
        {
            if (string.IsNullOrEmpty(json)) return null;
            string q = "\"" + key + "\"";
            int ki = json.IndexOf(q);
            if (ki < 0) return null;
            int ci = json.IndexOf(':', ki + q.Length);
            if (ci < 0) return null;
            int vi = ci + 1;
            while (vi < json.Length && json[vi] == ' ') vi++;
            if (vi >= json.Length) return null;
            if (json[vi] == '"')
            {
                int end = vi + 1;
                while (end < json.Length && !(json[end] == '"' && json[end - 1] != '\\')) end++;
                return json.Substring(vi + 1, end - vi - 1);
            }
            int ve = vi;
            while (ve < json.Length && json[ve] != ',' && json[ve] != '}' && json[ve] != ']' && json[ve] != '\n') ve++;
            return json.Substring(vi, ve - vi).Trim();
        }

        static string JsonBlock(string json, string key)
        {
            if (string.IsNullOrEmpty(json)) return null;
            string q = "\"" + key + "\"";
            int ki = json.IndexOf(q);
            if (ki < 0) return null;
            int ci = json.IndexOf(':', ki + q.Length);
            if (ci < 0) return null;
            int vi = ci + 1;
            while (vi < json.Length && json[vi] == ' ') vi++;
            if (vi >= json.Length) return null;
            char open = json[vi];
            char close = open == '{' ? '}' : (open == '[' ? ']' : '\0');
            if (close == '\0') return null;
            int depth = 0, i = vi;
            while (i < json.Length) { if (json[i] == open) depth++; else if (json[i] == close) { depth--; if (depth == 0) return json.Substring(vi, i - vi + 1); } i++; }
            return null;
        }

        static List<string> SplitMapEntries(string mapsJson)
        {
            var result = new List<string>();
            if (string.IsNullOrEmpty(mapsJson) || mapsJson.Length < 2) return result;
            int i = 1;
            while (i < mapsJson.Length)
            {
                while (i < mapsJson.Length && mapsJson[i] != '"') i++;
                if (i >= mapsJson.Length) break;
                i++;
                while (i < mapsJson.Length && mapsJson[i] != '"') i++;
                i++;
                while (i < mapsJson.Length && mapsJson[i] != '{') i++;
                if (i >= mapsJson.Length) break;
                int depth = 0, start = i;
                while (i < mapsJson.Length)
                {
                    if (mapsJson[i] == '{') depth++;
                    else if (mapsJson[i] == '}') { depth--; if (depth == 0) { result.Add(mapsJson.Substring(start, i - start + 1)); i++; break; } }
                    i++;
                }
            }
            return result;
        }
    }

    // ════════════════════════════════════════════════════════════════════════════
    //  Entry Point
    // ════════════════════════════════════════════════════════════════════════════
    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            string nodePath = FindNode();
            string binJs    = FindBin();

            if (string.IsNullOrEmpty(nodePath) || string.IsNullOrEmpty(binJs))
            {
                MessageBox.Show("Node.js or BloxSync files could not be found.\nPlease ensure Node.js is installed.",
                    "BloxSync", MessageBoxButtons.OK, MessageBoxIcon.Information);
                return 1;
            }

            string exeDir = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
            Process server = null;
            try
            {
                server = Process.Start(new ProcessStartInfo
                {
                    FileName = nodePath,
                    Arguments = "\"" + binJs + "\" serve",
                    WorkingDirectory = exeDir,
                    UseShellExecute = false,
                    CreateNoWindow = true
                });
            }
            catch (Exception ex)
            {
                MessageBox.Show("Failed to start server: " + ex.Message, "BloxSync", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }

            System.Threading.Thread.Sleep(1500);

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            var form = new MainForm(server);
            Application.Run(form);

            try { if (server != null && !server.HasExited) server.Kill(); } catch { }
            return 0;
        }

        static string FindBin()
        {
            string exeDir = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
            string p1 = Path.Combine(exeDir, "bin", "bloxsync.js");
            if (File.Exists(p1)) return p1;
            DirectoryInfo parent = Directory.GetParent(exeDir);
            if (parent != null) { string p2 = Path.Combine(parent.FullName, "bin", "bloxsync.js"); if (File.Exists(p2)) return p2; }
            return null;
        }

        static string FindNode()
        {
            string env = Environment.GetEnvironmentVariable("PATH") ?? "";
            foreach (string p in env.Split(';'))
            {
                if (string.IsNullOrWhiteSpace(p)) continue;
                string c = Path.Combine(p.Trim(), "node.exe");
                if (File.Exists(c)) return c;
            }
            string lad = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            string pf  = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
            string[] candidates = {
                Path.Combine(lad, "Programs", "node", "node-v20.18.0-win-x64", "node.exe"),
                Path.Combine(pf, "nodejs", "node.exe")
            };
            foreach (string c in candidates) if (File.Exists(c)) return c;
            return null;
        }
    }
}
