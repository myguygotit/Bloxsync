using System;
using System.IO;
using System.Net;
using System.Text;
using System.Drawing;
using System.Diagnostics;
using System.Reflection;
using System.Windows.Forms;
using System.Collections.Generic;
using System.Runtime.InteropServices;

[assembly: AssemblyTitle("BloxSync")]
[assembly: AssemblyDescription("Roblox Studio Synchronization Bridge")]
[assembly: AssemblyVersion("1.0.0.0")]

namespace BloxSync
{
    // ─── Colour palette ─────────────────────────────────────────────────────────
    static class C
    {
        public static readonly Color Bg       = Color.FromArgb(10, 12, 16);
        public static readonly Color Panel    = Color.FromArgb(15, 20, 30);
        public static readonly Color Border   = Color.FromArgb(26, 34, 54);
        public static readonly Color Red      = Color.FromArgb(220, 38, 38);
        public static readonly Color RedHov   = Color.FromArgb(185, 28, 28);
        public static readonly Color Ghost    = Color.FromArgb(20, 28, 44);
        public static readonly Color GhostHov = Color.FromArgb(28, 38, 58);
        public static readonly Color TextPri  = Color.FromArgb(221, 227, 236);
        public static readonly Color TextSec  = Color.FromArgb(107, 114, 128);
        public static readonly Color TextDim  = Color.FromArgb(55, 65, 81);
        public static readonly Color Green    = Color.FromArgb(16, 185, 129);
        public static readonly Color Input    = Color.FromArgb(8, 11, 16);
    }

    // ─── Flat button helper ──────────────────────────────────────────────────────
    class FlatBtn : Button
    {
        Color _normal, _hover;
        bool _over;
        public FlatBtn(Color normal, Color hover, Color fore)
        {
            _normal = normal; _hover = hover;
            FlatStyle = FlatStyle.Flat;
            FlatAppearance.BorderSize = 0;
            BackColor = normal;
            ForeColor = fore;
            Font = new Font("Segoe UI", 9f, FontStyle.Bold);
            Cursor = Cursors.Hand;
            UseVisualStyleBackColor = false;
        }
        protected override void OnMouseEnter(EventArgs e) { _over = true;  BackColor = _hover; base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { _over = false; BackColor = _normal; base.OnMouseLeave(e); }
        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            // draw subtle border
            using (var pen = new Pen(Color.FromArgb(40, 255, 255, 255), 1))
                e.Graphics.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
        }
    }

    // ─── Dark text-box ───────────────────────────────────────────────────────────
    class DarkBox : TextBox
    {
        public DarkBox()
        {
            BackColor = C.Input;
            ForeColor = C.TextPri;
            BorderStyle = BorderStyle.FixedSingle;
            Font = new Font("Consolas", 9f);
        }
    }

    // ─── Dark checkbox ───────────────────────────────────────────────────────────
    class DarkCheck : CheckBox
    {
        public DarkCheck(string text)
        {
            Text = text;
            ForeColor = C.TextSec;
            BackColor = Color.Transparent;
            Font = new Font("Segoe UI", 9f);
            Cursor = Cursors.Hand;
        }
    }

    // ─── Section label ───────────────────────────────────────────────────────────
    class SectionLabel : Label
    {
        public SectionLabel(string text)
        {
            Text = text.ToUpper();
            ForeColor = C.Red;
            BackColor = Color.Transparent;
            Font = new Font("Segoe UI", 7.5f, FontStyle.Bold);
            AutoSize = true;
        }
    }

    // ─── Sub label ───────────────────────────────────────────────────────────────
    class SubLabel : Label
    {
        public SubLabel(string text, Color? col = null, float size = 9f, bool bold = false)
        {
            Text = text;
            ForeColor = col ?? C.TextSec;
            BackColor = Color.Transparent;
            Font = new Font("Segoe UI", size, bold ? FontStyle.Bold : FontStyle.Regular);
            AutoSize = true;
        }
    }

    // ─── Rounded panel (drawn border) ────────────────────────────────────────────
    class CardPanel : Panel
    {
        public CardPanel()
        {
            BackColor = C.Panel;
            Padding = new Padding(18);
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            using (var pen = new Pen(C.Border, 1))
                e.Graphics.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
        }
    }

    // ════════════════════════════════════════════════════════════════════════════
    //  Main Form
    // ════════════════════════════════════════════════════════════════════════════
    class MainForm : Form
    {
        // UI refs
        Label  _lblPlaceName, _lblPlaceId, _lblFolder, _lblSynced, _lblStatus, _lblMapsDir;
        Label  _lblConnDot, _lblSbDot;
        DarkBox _txtMapsDir, _txtIgnored, _txtThreshold;
        DarkCheck _chkModels, _chkLocations, _chkDups;
        Panel  _tabDash, _tabSettings, _tabMaps;
        FlatBtn _btnNavDash, _btnNavSettings, _btnNavMaps;
        Panel  _mapsListPanel;
        Timer  _pollTimer;
        Label  _lblActivityBox;
        Panel  _activityWrap;
        List<string> _feedLines = new List<string>();

        string _serverUrl = "http://127.0.0.1:38888";

        public MainForm()
        {
            SuspendLayout();
            Text = "BloxSync  –  Studio & IDE Bridge";
            Size = new Size(1060, 700);
            MinimumSize = new Size(860, 580);
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = C.Bg;
            DoubleBuffered = true;

            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }

            BuildUI();
            ResumeLayout(false);

            _pollTimer = new Timer { Interval = 2500 };
            _pollTimer.Tick += (s, e) => PollStatus();
            _pollTimer.Start();

            Shown += (s, e) => { LoadSettings(); PollStatus(); };
        }

        // ── Build UI ────────────────────────────────────────────────────────────
        void BuildUI()
        {
            // ── Sidebar ──────────────────────────────────────────────────────────
            var sidebar = new Panel
            {
                Dock = DockStyle.Left,
                Width = 190,
                BackColor = Color.FromArgb(13, 16, 24)
            };

            // Logo area
            var logoPanel = new Panel { Dock = DockStyle.Top, Height = 100, BackColor = Color.FromArgb(13, 16, 24) };
            try
            {
                string exeDir = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
                string logoPath = Path.Combine(exeDir, "assets", "logo.png");
                if (!File.Exists(logoPath)) logoPath = Path.Combine(exeDir, "..", "assets", "logo.png");
                if (File.Exists(logoPath))
                {
                    var pb = new PictureBox
                    {
                        Image = Image.FromFile(logoPath),
                        SizeMode = PictureBoxSizeMode.Zoom,
                        Width = 44, Height = 44,
                        BackColor = Color.Transparent,
                        Left = 73, Top = 12
                    };
                    logoPanel.Controls.Add(pb);
                }
            }
            catch { }
            var lblBrand = new Label
            {
                Text = "BloxSync",
                ForeColor = Color.White,
                BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 13f, FontStyle.Bold),
                TextAlign = ContentAlignment.MiddleCenter,
                Dock = DockStyle.Bottom,
                Height = 26
            };
            var lblSub = new Label
            {
                Text = "Studio & IDE Bridge",
                ForeColor = C.TextDim,
                BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 7.5f),
                TextAlign = ContentAlignment.MiddleCenter,
                Dock = DockStyle.Bottom,
                Height = 18
            };
            logoPanel.Controls.Add(lblBrand);
            logoPanel.Controls.Add(lblSub);

            // Divider
            var divTop = new Panel { Dock = DockStyle.Top, Height = 1, BackColor = C.Border };

            // Nav buttons
            _btnNavDash     = MakeNavBtn("Dashboard");
            _btnNavSettings = MakeNavBtn("Settings");
            _btnNavMaps     = MakeNavBtn("Maps");
            _btnNavDash.BackColor = C.Ghost;
            _btnNavDash.ForeColor = Color.White;

            _btnNavDash.Click     += (s, e) => ShowTab(0);
            _btnNavSettings.Click += (s, e) => ShowTab(1);
            _btnNavMaps.Click     += (s, e) => ShowTab(2);

            var navQuick1 = MakeNavBtn("Reinstall Plugin");
            var navQuick2 = MakeNavBtn("Open Maps Folder");
            navQuick1.Click += (s, e) => ApiPost("/api/install-plugin", "{}", r => Toast("Plugin reinstalled.", true));
            navQuick2.Click += (s, e) => ApiPost("/api/open-folder", "{\"isRoot\":true}", r => Toast("Opened maps folder.", true));

            var navSection1 = new Label { Text = "NAVIGATION", ForeColor = C.TextDim, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 7f, FontStyle.Bold), Left = 14, Width = 162, Height = 18 };
            var navSection2 = new Label { Text = "ACTIONS", ForeColor = C.TextDim, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 7f, FontStyle.Bold), Left = 14, Width = 162, Height = 18 };

            // Status at bottom of sidebar
            _lblSbDot = new Label { Width = 9, Height = 9, BackColor = Color.Gray, Left = 16 };
            _lblStatus = new Label { Text = "Connecting...", ForeColor = C.TextDim, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 8.5f), Left = 30, Width = 150, Height = 20 };
            var sbStatusPanel = new Panel { Dock = DockStyle.Bottom, Height = 36, BackColor = Color.FromArgb(10, 13, 20) };
            var sbBorderTop = new Panel { Dock = DockStyle.Top, Height = 1, BackColor = C.Border };
            sbStatusPanel.Controls.Add(sbBorderTop);
            sbStatusPanel.Controls.Add(_lblSbDot);
            sbStatusPanel.Controls.Add(_lblStatus);
            _lblSbDot.Top  = 13; _lblStatus.Top = 10;

            // Assemble sidebar (use FlowLayout for the nav)
            var navFlow = new FlowLayoutPanel
            {
                Dock = DockStyle.Fill,
                FlowDirection = FlowDirection.TopDown,
                WrapContents = false,
                AutoScroll = false,
                BackColor = Color.FromArgb(13, 16, 24),
                Padding = new Padding(8, 8, 8, 8)
            };
            navSection1.Margin = new Padding(6, 10, 0, 4);
            navSection2.Margin = new Padding(6, 14, 0, 4);
            _btnNavDash.Margin = _btnNavSettings.Margin = _btnNavMaps.Margin =
                navQuick1.Margin = navQuick2.Margin = new Padding(0, 0, 0, 2);
            navFlow.Controls.Add(navSection1);
            navFlow.Controls.Add(_btnNavDash);
            navFlow.Controls.Add(_btnNavSettings);
            navFlow.Controls.Add(_btnNavMaps);
            navFlow.Controls.Add(navSection2);
            navFlow.Controls.Add(navQuick1);
            navFlow.Controls.Add(navQuick2);

            sidebar.Controls.Add(navFlow);
            sidebar.Controls.Add(sbStatusPanel);
            sidebar.Controls.Add(divTop);
            sidebar.Controls.Add(logoPanel);

            // ── Content area ─────────────────────────────────────────────────────
            var content = new Panel { Dock = DockStyle.Fill, BackColor = C.Bg, AutoScroll = true };

            // Vertical divider between sidebar and content
            var divSide = new Panel { Dock = DockStyle.Left, Width = 1, BackColor = C.Border };

            // Build each tab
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

        FlatBtn MakeNavBtn(string text)
        {
            return new FlatBtn(Color.Transparent, C.GhostHov, C.TextSec)
            {
                Text = text,
                Width = 170,
                Height = 34,
                TextAlign = ContentAlignment.MiddleLeft,
                Padding = new Padding(10, 0, 0, 0),
                FlatAppearance = { BorderSize = 0 }
            };
        }

        // ── Dashboard Tab ────────────────────────────────────────────────────────
        Panel BuildDashTab()
        {
            var tab = new Panel { Dock = DockStyle.Fill, BackColor = C.Bg, Padding = new Padding(28, 24, 28, 28) };

            // Page header
            var hdr = new Label { Text = "Dashboard", ForeColor = Color.White, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 15f, FontStyle.Bold), AutoSize = true, Left = 0, Top = 0 };
            var hdrSub = new Label { Text = "Live sync status for the active Roblox Studio session",
                ForeColor = C.TextDim, BackColor = Color.Transparent, Font = new Font("Segoe UI", 9f),
                AutoSize = true, Left = 0, Top = 28 };
            var hdrDiv = new Panel { BackColor = C.Border, Height = 1, Left = 0, Top = 52, Width = 1000 };

            // Connection banner card
            var connCard = new CardPanel { Left = 0, Top = 66, Height = 64, Width = 1000 };
            _lblConnDot = new Label { Width = 10, Height = 10, BackColor = Color.Gray, Left = 18, Top = 27 };
            _lblPlaceName = new Label { Text = "Waiting for Roblox Studio...", ForeColor = C.TextSec,
                BackColor = Color.Transparent, Font = new Font("Segoe UI", 11f, FontStyle.Bold),
                Left = 38, Top = 12, Width = 600, Height = 22 };
            var connSub = new Label { Text = "Open a place in Roblox Studio to connect",
                ForeColor = C.TextDim, BackColor = Color.Transparent, Font = new Font("Segoe UI", 8.5f),
                Left = 38, Top = 36, Width = 500, Height = 18 };
            var btnOpenFolder = new FlatBtn(C.Red, C.RedHov, Color.White)
            { Text = "Open Map Folder", Width = 130, Height = 30, Top = 17, Left = 820 };
            btnOpenFolder.Click += (s, e) => ApiPost("/api/open-folder", "{}", r => Toast("Opened map folder.", true));
            connCard.Controls.Add(_lblConnDot);
            connCard.Controls.Add(_lblPlaceName);
            connCard.Controls.Add(connSub);
            connCard.Controls.Add(btnOpenFolder);

            // Meta info card
            var metaCard = new CardPanel { Left = 0, Top = 148, Height = 90, Width = 1000 };
            var lblMetaSec = new SectionLabel("Active Place") { Left = 0, Top = 0 };
            // Three mini-boxes
            var box1 = MakeMetaBox("Place ID",      out _lblPlaceId,  0);
            var box2 = MakeMetaBox("Folder",         out _lblFolder,  258);
            var box3 = MakeMetaBox("Last Synced",    out _lblSynced,  516);
            box1.Top = box2.Top = box3.Top = 20;
            metaCard.Controls.Add(lblMetaSec);
            metaCard.Controls.Add(box1);
            metaCard.Controls.Add(box2);
            metaCard.Controls.Add(box3);

            // Activity card
            var actCard = new CardPanel { Left = 0, Top = 256, Height = 260, Width = 1000 };
            var lblActSec = new SectionLabel("Activity Log") { Left = 0, Top = 0 };
            _activityWrap = new Panel
            {
                Left = 0, Top = 22, Width = 940, Height = 206,
                BackColor = Color.FromArgb(7, 10, 15),
                AutoScroll = true
            };
            var borderAct = new Panel { Left = 0, Top = 22, Width = 940, Height = 206, BackColor = C.Border };
            var innerAct  = new Panel { Dock = DockStyle.Fill, BackColor = Color.FromArgb(7, 10, 15), Margin = new Padding(1) };
            _lblActivityBox = new Label
            {
                Text = "Waiting for sync events...",
                ForeColor = C.TextDim,
                BackColor = Color.FromArgb(7, 10, 15),
                Font = new Font("Consolas", 8.5f),
                Dock = DockStyle.Fill,
                Padding = new Padding(10, 8, 10, 8),
                AutoSize = false
            };
            innerAct.Controls.Add(_lblActivityBox);
            borderAct.Controls.Add(innerAct);
            Padding bp = new Padding(1);
            innerAct.Dock = DockStyle.Fill;
            actCard.Controls.Add(lblActSec);
            actCard.Controls.Add(borderAct);

            tab.Controls.Add(hdr);
            tab.Controls.Add(hdrSub);
            tab.Controls.Add(hdrDiv);
            tab.Controls.Add(connCard);
            tab.Controls.Add(metaCard);
            tab.Controls.Add(actCard);

            // Anchor widths on resize
            tab.Resize += (s, e) =>
            {
                int w = tab.Width - 56;
                if (w < 100) return;
                hdrDiv.Width = connCard.Width = metaCard.Width = actCard.Width = w;
                int bw = (w - 36) / 3;
                box1.Width = box2.Width = box3.Width = bw;
                box2.Left = bw + 18; box3.Left = (bw + 18) * 2;
                borderAct.Width = w - 36;
                btnOpenFolder.Left = w - 148;
            };

            return tab;
        }

        Panel MakeMetaBox(string label, out Label valueLabel, int left)
        {
            var box = new Panel { Left = left, Width = 240, Height = 56, BackColor = Color.FromArgb(9, 12, 18) };
            var lbl = new Label { Text = label.ToUpper(), ForeColor = C.TextDim, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 7f, FontStyle.Bold), Left = 12, Top = 8, AutoSize = true };
            valueLabel = new Label { Text = "\u2014", ForeColor = C.TextDim, BackColor = Color.Transparent,
                Font = new Font("Consolas", 9f, FontStyle.Bold), Left = 12, Top = 26, Width = 220, Height = 20 };
            box.Controls.Add(lbl);
            box.Controls.Add(valueLabel);
            box.Paint += (s, e) => {
                using (var pen = new Pen(C.Border)) e.Graphics.DrawRectangle(pen, 0, 0, box.Width - 1, box.Height - 1);
            };
            return box;
        }

        // ── Settings Tab ─────────────────────────────────────────────────────────
        Panel BuildSettingsTab()
        {
            var tab = new Panel { Dock = DockStyle.Fill, BackColor = C.Bg, Padding = new Padding(28, 24, 28, 28), Visible = false };

            var hdr = new Label { Text = "Settings", ForeColor = Color.White, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 15f, FontStyle.Bold), AutoSize = true, Left = 0, Top = 0 };
            var hdrSub = new Label { Text = "Configure BloxSync storage and sync behaviour",
                ForeColor = C.TextDim, BackColor = Color.Transparent, Font = new Font("Segoe UI", 9f),
                AutoSize = true, Left = 0, Top = 28 };
            var hdrDiv = new Panel { BackColor = C.Border, Height = 1, Left = 0, Top = 52, Width = 1000 };

            // Storage card
            var storeCard = new CardPanel { Left = 0, Top = 66, Height = 100, Width = 1000 };
            var lblStore = new SectionLabel("Storage Directory") { Left = 0, Top = 0 };
            var lblDirLbl = new SubLabel("Maps Output Directory") { Left = 0, Top = 20 };
            _txtMapsDir = new DarkBox { Left = 0, Top = 40, Width = 580, Height = 24 };
            var btnBrowse = new FlatBtn(C.Red, C.RedHov, Color.White)
            { Text = "Browse...", Width = 90, Height = 26, Left = 588, Top = 39 };
            btnBrowse.Click += (s, e) => BrowseFolder();
            _lblMapsDir = new Label { Text = "Active: ...", ForeColor = C.TextDim, BackColor = Color.Transparent,
                Font = new Font("Consolas", 8f), Left = 0, Top = 72, AutoSize = true };
            storeCard.Controls.Add(lblStore);
            storeCard.Controls.Add(lblDirLbl);
            storeCard.Controls.Add(_txtMapsDir);
            storeCard.Controls.Add(btnBrowse);
            storeCard.Controls.Add(_lblMapsDir);

            // Options card
            var optCard = new CardPanel { Left = 0, Top = 184, Height = 200, Width = 1000 };
            var lblOpt = new SectionLabel("Sync Options") { Left = 0, Top = 0 };
            _chkModels    = new DarkCheck("Import 3D Model folders from Workspace")  { Left = 0,   Top = 22, Width = 340, Checked = true };
            _chkLocations = new DarkCheck("Save Spatial Coordinates (model.json)")   { Left = 0,   Top = 50, Width = 340, Checked = true };
            _chkDups      = new DarkCheck("Group duplicates into _duplicates_catalog.json") { Left = 0, Top = 78, Width = 380, Checked = true };

            var lblThresh = new SubLabel("Duplicate Threshold") { Left = 420, Top = 22 };
            _txtThreshold = new DarkBox { Left = 420, Top = 42, Width = 80, Height = 24, Text = "5" };
            var lblThreshHint = new SubLabel("Min occurrences before grouping.", C.TextDim, 8f) { Left = 420, Top = 70 };

            var lblIgn = new SubLabel("Ignored Model Names") { Left = 420, Top = 96 };
            _txtIgnored = new DarkBox { Left = 420, Top = 116, Width = 300, Height = 24, Text = "Tree, Rock, Grass, TerrainMesh, Fence" };
            var lblIgnHint = new SubLabel("Comma-separated names to auto-group.", C.TextDim, 8f) { Left = 420, Top = 144 };

            var btnSave = new FlatBtn(C.Red, C.RedHov, Color.White)
            { Text = "Save Configuration", Width = 150, Height = 30, Left = 0, Top = 150 };
            btnSave.Click += (s, e) => SaveSettings();

            optCard.Controls.Add(lblOpt);
            optCard.Controls.Add(_chkModels);
            optCard.Controls.Add(_chkLocations);
            optCard.Controls.Add(_chkDups);
            optCard.Controls.Add(lblThresh);
            optCard.Controls.Add(_txtThreshold);
            optCard.Controls.Add(lblThreshHint);
            optCard.Controls.Add(lblIgn);
            optCard.Controls.Add(_txtIgnored);
            optCard.Controls.Add(lblIgnHint);
            optCard.Controls.Add(btnSave);

            tab.Controls.Add(hdr);
            tab.Controls.Add(hdrSub);
            tab.Controls.Add(hdrDiv);
            tab.Controls.Add(storeCard);
            tab.Controls.Add(optCard);

            tab.Resize += (s, e) =>
            {
                int w = tab.Width - 56; if (w < 100) return;
                hdrDiv.Width = storeCard.Width = optCard.Width = w;
                _txtMapsDir.Width = Math.Max(200, w - 130);
                btnBrowse.Left = _txtMapsDir.Width + 8;
                _txtIgnored.Width = Math.Min(400, w - 440);
            };

            return tab;
        }

        // ── Maps Tab ─────────────────────────────────────────────────────────────
        Panel BuildMapsTab()
        {
            var tab = new Panel { Dock = DockStyle.Fill, BackColor = C.Bg, Padding = new Padding(28, 24, 28, 28), Visible = false };

            var hdr = new Label { Text = "Registered Maps", ForeColor = Color.White, BackColor = Color.Transparent,
                Font = new Font("Segoe UI", 15f, FontStyle.Bold), AutoSize = true, Left = 0, Top = 0 };
            var hdrSub = new Label { Text = "All places that have been synced through BloxSync",
                ForeColor = C.TextDim, BackColor = Color.Transparent, Font = new Font("Segoe UI", 9f),
                AutoSize = true, Left = 0, Top = 28 };
            var hdrDiv = new Panel { BackColor = C.Border, Height = 1, Left = 0, Top = 52, Width = 1000 };

            var mapsCard = new CardPanel { Left = 0, Top = 66, Height = 500, Width = 1000 };
            var lblMapsSec = new SectionLabel("Maps") { Left = 0, Top = 0 };
            _mapsListPanel = new Panel { Left = 0, Top = 22, Width = 940, BackColor = C.Panel, AutoScroll = true };
            mapsCard.Controls.Add(lblMapsSec);
            mapsCard.Controls.Add(_mapsListPanel);

            tab.Controls.Add(hdr);
            tab.Controls.Add(hdrSub);
            tab.Controls.Add(hdrDiv);
            tab.Controls.Add(mapsCard);

            tab.Resize += (s, e) =>
            {
                int w = tab.Width - 56; if (w < 100) return;
                hdrDiv.Width = mapsCard.Width = w;
                _mapsListPanel.Width = w - 36;
                mapsCard.Height = tab.Height - 100;
                _mapsListPanel.Height = mapsCard.Height - 36;
            };

            return tab;
        }

        // ── Tab switching ────────────────────────────────────────────────────────
        void ShowTab(int idx)
        {
            _tabDash.Visible     = idx == 0;
            _tabSettings.Visible = idx == 1;
            _tabMaps.Visible     = idx == 2;

            Color norm = Color.Transparent, normFg = C.TextSec;
            Color act  = C.Ghost,           actFg  = Color.White;

            _btnNavDash.BackColor     = idx == 0 ? act  : norm;
            _btnNavDash.ForeColor     = idx == 0 ? actFg : normFg;
            _btnNavSettings.BackColor = idx == 1 ? act  : norm;
            _btnNavSettings.ForeColor = idx == 1 ? actFg : normFg;
            _btnNavMaps.BackColor     = idx == 2 ? act  : norm;
            _btnNavMaps.ForeColor     = idx == 2 ? actFg : normFg;

            if (idx == 1) LoadSettings();
            if (idx == 2) RefreshMaps();
        }

        // ── HTTP helpers ─────────────────────────────────────────────────────────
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

        // ── Toast ────────────────────────────────────────────────────────────────
        Label _toastLabel;
        Timer _toastTimer;
        void Toast(string msg, bool ok = false)
        {
            if (_toastLabel == null)
            {
                _toastLabel = new Label
                {
                    AutoSize = false,
                    Height = 36,
                    BackColor = Color.FromArgb(15, 20, 30),
                    ForeColor = C.TextPri,
                    Font = new Font("Segoe UI", 9f, FontStyle.Bold),
                    TextAlign = ContentAlignment.MiddleLeft,
                    Padding = new Padding(14, 0, 14, 0),
                    Visible = false
                };
                Controls.Add(_toastLabel);
                _toastLabel.BringToFront();
                _toastTimer = new Timer { Interval = 3500 };
                _toastTimer.Tick += (s, e) => { _toastTimer.Stop(); _toastLabel.Visible = false; };
            }
            _toastLabel.Text = msg;
            _toastLabel.ForeColor = ok ? C.Green : C.TextPri;
            _toastLabel.Width = Math.Max(200, TextRenderer.MeasureText(msg, _toastLabel.Font).Width + 32);
            _toastLabel.Left  = Width - _toastLabel.Width - 20;
            _toastLabel.Top   = Height - 70;
            _toastLabel.Visible = true;
            _toastTimer.Stop();
            _toastTimer.Start();
        }

        // ── Feed Log ─────────────────────────────────────────────────────────────
        void FeedLog(string msg)
        {
            string ts = DateTime.Now.ToString("HH:mm:ss");
            _feedLines.Add(ts + "  " + msg);
            if (_feedLines.Count > 80) _feedLines.RemoveAt(0);
            if (_lblActivityBox != null)
            {
                var sb = new StringBuilder();
                for (int i = _feedLines.Count - 1; i >= 0; i--)
                    sb.AppendLine(_feedLines[i]);
                _lblActivityBox.Text = sb.ToString();
            }
        }

        // ── Poll /api/status ─────────────────────────────────────────────────────
        string _lastPlaceId = null;
        void PollStatus()
        {
            ApiGet("/api/status", json =>
            {
                try
                {
                    bool connected = false;
                    string name = null, pid = null, folder = null, synced = null, mapsDir = null;

                    // Simple JSON parse (no external deps)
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

                    // Status dot
                    _lblSbDot.BackColor = connected ? C.Green : Color.Gray;
                    _lblStatus.Text     = connected ? "Connected" : "Ready";
                    _lblConnDot.BackColor = connected ? C.Green : Color.Gray;

                    if (connected)
                    {
                        _lblPlaceName.Text    = name   ?? "Unnamed Place";
                        _lblPlaceName.ForeColor = Color.White;
                        _lblPlaceId.Text     = pid    ?? "-";
                        _lblPlaceId.ForeColor = C.TextPri;
                        _lblFolder.Text      = folder ?? "-";
                        _lblFolder.ForeColor = C.TextPri;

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
                        _lblSynced.ForeColor = C.TextPri;

                        if (pid != _lastPlaceId)
                        {
                            FeedLog("Connected to \"" + (name ?? "Unnamed") + "\" (ID " + pid + ")");
                            _lastPlaceId = pid;
                        }
                    }
                    else
                    {
                        _lblPlaceName.Text     = "Waiting for Roblox Studio...";
                        _lblPlaceName.ForeColor = C.TextDim;
                        _lblPlaceId.Text = _lblFolder.Text = "\u2014";
                        _lblPlaceId.ForeColor = _lblFolder.ForeColor = C.TextDim;
                        _lblSynced.Text = "Never"; _lblSynced.ForeColor = C.TextDim;
                        _lastPlaceId = null;
                    }

                    if (!string.IsNullOrEmpty(mapsDir) && mapsDir != "null")
                        _lblMapsDir.Text = "Active: " + mapsDir;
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

                    if (!string.IsNullOrEmpty(md))  _txtMapsDir.Text   = md;
                    if (!string.IsNullOrEmpty(cmd)) _lblMapsDir.Text   = "Active: " + cmd;
                    if (!string.IsNullOrEmpty(im))  _chkModels.Checked    = im == "true" || im == "True";
                    if (!string.IsNullOrEmpty(il))  _chkLocations.Checked = il == "true" || il == "True";
                    if (!string.IsNullOrEmpty(gd))  _chkDups.Checked      = gd == "true" || gd == "True";
                    if (!string.IsNullOrEmpty(dt))  _txtThreshold.Text = dt;
                    // ignoredModelNames is a JSON array — extract quoted strings
                    if (!string.IsNullOrEmpty(ns) && ns.StartsWith("["))
                    {
                        var items = new List<string>();
                        bool inStr = false; var cur = new StringBuilder();
                        foreach (char ch in ns)
                        {
                            if (ch == '"') { if (inStr && cur.Length > 0) items.Add(cur.ToString()); cur.Clear(); inStr = !inStr; }
                            else if (inStr) cur.Append(ch);
                        }
                        _txtIgnored.Text = string.Join(", ", items.ToArray());
                    }
                }
                catch { }
            });
        }

        // ── Save Settings ────────────────────────────────────────────────────────
        void SaveSettings()
        {
            string md = _txtMapsDir.Text.Trim();
            if (string.IsNullOrEmpty(md)) md = "./maps";
            string[] parts = _txtIgnored.Text.Split(',');
            var names = new List<string>();
            foreach (var p in parts) { string t = p.Trim(); if (t.Length > 0) names.Add("\"" + t + "\""); }
            int thresh = 5;
            int.TryParse(_txtThreshold.Text.Trim(), out thresh);

            string payload = "{" +
                "\"mapsDir\":\"" + md.Replace("\\", "\\\\") + "\"," +
                "\"importModels\":" + (_chkModels.Checked ? "true" : "false") + "," +
                "\"importModelLocations\":" + (_chkLocations.Checked ? "true" : "false") + "," +
                "\"groupDuplicates\":" + (_chkDups.Checked ? "true" : "false") + "," +
                "\"duplicateThreshold\":" + thresh + "," +
                "\"ignoredModelNames\":[" + string.Join(",", names.ToArray()) + "]" +
                "}";

            ApiPost("/api/settings", payload, r =>
            {
                if (r != null)
                {
                    string cmd = JsonVal(r, "currentMapsDir");
                    if (!string.IsNullOrEmpty(cmd)) _lblMapsDir.Text = "Active: " + cmd;
                    Toast("Configuration saved.", true);
                    FeedLog("Settings saved. Maps dir: " + md);
                    PollStatus();
                }
                else Toast("Failed to save settings.");
            });
        }

        // ── Browse Folder ────────────────────────────────────────────────────────
        void BrowseFolder()
        {
            Toast("Opening folder picker...");
            ApiPost("/api/browse-folder", "{}", r =>
            {
                if (r == null) { Toast("Browse failed."); return; }
                string sp = JsonVal(r, "selectedPath");
                string ok = JsonVal(r, "success");
                string cn = JsonVal(r, "cancelled");
                if (ok == "true" && !string.IsNullOrEmpty(sp) && sp != "null")
                {
                    _txtMapsDir.Text = sp;
                    _lblMapsDir.Text = "Active: " + sp;
                    Toast("Folder set: " + sp, true);
                    FeedLog("Maps directory updated: " + sp);
                }
                else if (cn == "true") Toast("Cancelled.");
                else Toast("Browse failed.");
            });
        }

        // ── Refresh Maps ─────────────────────────────────────────────────────────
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
                        var empty = new Label { Text = "No maps registered yet. Open a place in Roblox Studio.",
                            ForeColor = C.TextDim, BackColor = Color.Transparent, Font = new Font("Segoe UI", 9f),
                            Left = 20, Top = 20, AutoSize = true };
                        _mapsListPanel.Controls.Add(empty);
                        return;
                    }

                    // Parse map entries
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
                            Left = 0, Top = y, Width = _mapsListPanel.Width, Height = 44,
                            BackColor = y % 2 == 0 ? Color.FromArgb(12, 16, 24) : Color.FromArgb(10, 14, 20)
                        };
                        var lName = new Label { Text = (pname ?? "Unnamed") + (isActive ? "  [ACTIVE]" : ""),
                            ForeColor = isActive ? C.Green : Color.White,
                            BackColor = Color.Transparent, Font = new Font("Segoe UI", 9f, FontStyle.Bold),
                            Left = 12, Top = 6, Width = 280, Height = 18 };
                        var lPid = new Label { Text = pid ?? "-",
                            ForeColor = Color.FromArgb(248, 113, 113),
                            BackColor = Color.FromArgb(9, 12, 18),
                            Font = new Font("Consolas", 8.5f),
                            Left = 300, Top = 12, Width = 130, Height = 20, TextAlign = ContentAlignment.MiddleLeft,
                            Padding = new Padding(6, 0, 0, 0) };
                        var lFolder = new Label { Text = folder ?? "-",
                            ForeColor = C.TextSec, BackColor = Color.Transparent,
                            Font = new Font("Consolas", 8f), Left = 440, Top = 14, Width = 280, Height = 16 };

                        string syncText = "Never";
                        if (!string.IsNullOrEmpty(lsync) && lsync != "null")
                        {
                            try { syncText = DateTime.Parse(lsync).ToLocalTime().ToString("MM/dd HH:mm"); } catch { }
                        }
                        var lSync = new Label { Text = syncText, ForeColor = C.TextDim,
                            BackColor = Color.Transparent, Font = new Font("Segoe UI", 8f),
                            Left = 730, Top = 14, Width = 110, Height = 16 };

                        string capturedFolder = folder ?? "";
                        var btnOpen = new FlatBtn(C.Ghost, C.GhostHov, C.TextSec)
                        { Text = "Open", Width = 58, Height = 26, Left = _mapsListPanel.Width - 76, Top = 9 };
                        btnOpen.Click += (s, e) =>
                            ApiPost("/api/open-folder", "{\"folderName\":\"" + capturedFolder.Replace("\\", "\\\\") + "\"}", r => Toast("Opened " + capturedFolder, true));

                        row.Controls.Add(lName);
                        row.Controls.Add(lPid);
                        row.Controls.Add(lFolder);
                        row.Controls.Add(lSync);
                        row.Controls.Add(btnOpen);
                        row.Paint += (s, e) => {
                            using (var pen = new Pen(C.Border)) e.Graphics.DrawLine(pen, 0, row.Height - 1, row.Width, row.Height - 1);
                        };
                        _mapsListPanel.Controls.Add(row);
                        y += 44;
                    }
                    _mapsListPanel.Height = Math.Max(y, 44);
                }
                catch { }
            });
        }

        // ── Minimal JSON helpers (no external deps) ──────────────────────────────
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
            // number / bool / null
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
            // mapsJson is an object: {"pid": {...}, "pid2": {...}}
            int i = 1;
            while (i < mapsJson.Length)
            {
                // Skip to next '"' (key start)
                while (i < mapsJson.Length && mapsJson[i] != '"') i++;
                if (i >= mapsJson.Length) break;
                // Skip past key
                i++;
                while (i < mapsJson.Length && mapsJson[i] != '"') i++;
                i++; // past closing "
                // Skip to '{'
                while (i < mapsJson.Length && mapsJson[i] != '{') i++;
                if (i >= mapsJson.Length) break;
                // Extract object block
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

            var form = new MainForm();
            form.FormClosing += (s, e) => { try { if (server != null && !server.HasExited) server.Kill(); } catch { } };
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
