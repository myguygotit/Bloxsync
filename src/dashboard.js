// BloxSync Dashboard — IE11-compatible HTML (no fetch, no CSS vars, no flexbox)
// Logo is embedded as base64 at build time via assets/logo-base64.txt
const fs = require('fs');
const path = require('path');

function getLogoBase64() {
  const candidates = [
    path.join(__dirname, '..', 'assets', 'logo-base64.txt'),
    path.join(__dirname, '..', 'assets', 'logo.png')
  ];
  for (const f of candidates) {
    if (fs.existsSync(f)) {
      if (f.endsWith('.txt')) return fs.readFileSync(f, 'utf8').trim();
      return fs.readFileSync(f).toString('base64');
    }
  }
  return '';
}

function getDashboardHtml() {
  const logoB64 = getLogoBase64();
  const logoSrc = logoB64 ? ('data:image/png;base64,' + logoB64) : '/api/logo.png';

  return `<!DOCTYPE html>
<html>
<head>
  <meta http-equiv="X-UA-Compatible" content="IE=edge,chrome=1">
  <meta charset="utf-8">
  <title>BloxSync - Studio & IDE Bridge</title>
  <style>
    /* ─── Reset & Base ─────────────────────────────────────── */
    html, body {
      background: #0a0c10;
      color: #dde3ec;
      font-family: 'Segoe UI', Arial, sans-serif;
      margin: 0; padding: 0;
      font-size: 13px;
      line-height: 1.55;
      height: 100%;
      overflow: hidden;
    }
    * { box-sizing: border-box; }
    code { font-family: Consolas, 'Courier New', monospace; }

    /* ─── Layout Shell ──────────────────────────────────────── */
    .shell {
      display: table;
      width: 100%;
      height: 100%;
      table-layout: fixed;
    }
    .sidebar {
      display: table-cell;
      width: 200px;
      background: #0d1018;
      border-right: 1px solid #161c2a;
      vertical-align: top;
      padding: 0;
    }
    .main {
      display: table-cell;
      vertical-align: top;
      overflow-y: auto;
      height: 100vh;
    }
    .main-inner {
      padding: 28px 28px 60px 28px;
      max-width: 820px;
    }

    /* ─── Sidebar Logo & Nav ───────────────────────────────── */
    .sb-logo {
      padding: 22px 18px 16px 18px;
      border-bottom: 1px solid #141a26;
    }
    .sb-logo-img {
      width: 38px;
      height: 38px;
      border-radius: 50%;
      border: 2px solid #dc2626;
      display: block;
      margin: 0 auto 10px auto;
    }
    .sb-logo-name {
      font-size: 15px;
      font-weight: 700;
      color: #fff;
      text-align: center;
      letter-spacing: -0.3px;
    }
    .sb-logo-sub {
      font-size: 10px;
      color: #4a5568;
      text-align: center;
      margin-top: 2px;
      line-height: 1.3;
    }

    .sb-section {
      padding: 10px 10px 6px 10px;
    }
    .sb-section-label {
      font-size: 10px;
      font-weight: 700;
      text-transform: uppercase;
      letter-spacing: 1px;
      color: #374151;
      padding: 0 8px;
      margin-bottom: 6px;
    }
    .sb-nav-btn {
      display: block;
      width: 100%;
      padding: 9px 12px;
      background: transparent;
      border: none;
      border-radius: 6px;
      color: #8898aa;
      font-size: 13px;
      font-family: 'Segoe UI', Arial, sans-serif;
      text-align: left;
      cursor: pointer;
      margin-bottom: 2px;
      outline: none;
    }
    .sb-nav-btn:hover { background: #131824; color: #dde3ec; }
    .sb-nav-btn.active { background: #1b2235; color: #fff; font-weight: 600; }
    .sb-nav-dot {
      display: inline-block;
      width: 7px; height: 7px;
      border-radius: 50%;
      background: #dc2626;
      margin-right: 8px;
      vertical-align: middle;
    }

    .sb-status {
      padding: 14px 18px;
      border-top: 1px solid #141a26;
      position: absolute;
      bottom: 0;
      width: 200px;
    }
    .sb-status-dot {
      display: inline-block;
      width: 7px; height: 7px;
      border-radius: 50%;
      background: #10b981;
      margin-right: 6px;
      vertical-align: middle;
    }
    .sb-status-dot.offline { background: #ef4444; }
    .sb-status-text { font-size: 12px; color: #6b7280; vertical-align: middle; }

    /* ─── Page Tabs ────────────────────────────────────────── */
    .tab-panel { display: none; }
    .tab-panel.active { display: block; }

    /* ─── Page Header ──────────────────────────────────────── */
    .page-header {
      margin-bottom: 22px;
      padding-bottom: 16px;
      border-bottom: 1px solid #141a26;
    }
    .page-title {
      font-size: 18px;
      font-weight: 700;
      color: #fff;
      letter-spacing: -0.3px;
    }
    .page-sub {
      font-size: 12px;
      color: #4a5568;
      margin-top: 2px;
    }

    /* ─── Cards ────────────────────────────────────────────── */
    .card {
      background: #0f1420;
      border: 1px solid #1a2236;
      border-radius: 10px;
      padding: 20px;
      margin-bottom: 18px;
    }
    .card-title {
      font-size: 10px;
      font-weight: 700;
      text-transform: uppercase;
      letter-spacing: 1px;
      color: #dc2626;
      margin-bottom: 14px;
    }

    /* ─── Hero Place Card ─────────────────────────────────── */
    .hero-place {
      font-size: 22px;
      font-weight: 700;
      color: #fff;
      margin-bottom: 18px;
      letter-spacing: -0.5px;
    }
    .hero-place.waiting { color: #4a5568; font-style: italic; font-size: 16px; }

    /* ─── Meta Row ─────────────────────────────────────────── */
    .meta-row {
      display: table;
      width: 100%;
      border-spacing: 10px 0;
      margin: 0 -10px 18px -10px;
    }
    .meta-cell {
      display: table-cell;
      background: #090c12;
      border: 1px solid #161e2e;
      border-radius: 7px;
      padding: 10px 14px;
      vertical-align: top;
    }
    .meta-label {
      font-size: 10px;
      font-weight: 700;
      text-transform: uppercase;
      letter-spacing: 0.5px;
      color: #374151;
      margin-bottom: 4px;
    }
    .meta-value {
      font-size: 13px;
      font-weight: 600;
      color: #e2e8f0;
      font-family: Consolas, monospace;
      word-break: break-all;
    }
    .meta-value.dim { color: #374151; }

    /* ─── Action Buttons ───────────────────────────────────── */
    .btn-row { margin-top: 4px; }
    .btn {
      display: inline-block;
      padding: 8px 16px;
      font-size: 12px;
      font-weight: 600;
      border-radius: 6px;
      border: none;
      cursor: pointer;
      font-family: 'Segoe UI', Arial, sans-serif;
      outline: none;
      margin-right: 8px;
      margin-bottom: 6px;
      vertical-align: middle;
    }
    .btn-red {
      background: #dc2626;
      border: 1px solid #ef4444;
      color: #fff;
      box-shadow: 0 2px 8px rgba(220,38,38,0.3);
    }
    .btn-red:hover { background: #b91c1c; }
    .btn-ghost {
      background: #121826;
      border: 1px solid #1e2d42;
      color: #8898aa;
    }
    .btn-ghost:hover { background: #1a2438; color: #dde3ec; }
    .btn-sm { padding: 5px 11px; font-size: 11px; border-radius: 5px; }

    /* ─── Form Controls ────────────────────────────────────── */
    .form-label {
      display: block;
      font-size: 11px;
      font-weight: 700;
      color: #6b7280;
      text-transform: uppercase;
      letter-spacing: 0.5px;
      margin-bottom: 6px;
    }
    .form-input {
      width: 100%;
      background: #080b10;
      border: 1px solid #1a2236;
      border-radius: 6px;
      padding: 9px 12px;
      color: #dde3ec;
      font-size: 13px;
      font-family: Consolas, monospace;
      outline: none;
    }
    .form-input:focus { border-color: #dc2626; }
    .form-hint {
      font-size: 11px;
      color: #374151;
      margin-top: 5px;
    }
    .form-group { margin-bottom: 18px; }

    /* ─── Browse Row ───────────────────────────────────────── */
    .browse-row { display: table; width: 100%; }
    .browse-input-cell { display: table-cell; vertical-align: middle; }
    .browse-btn-cell {
      display: table-cell;
      width: 96px;
      padding-left: 10px;
      vertical-align: middle;
    }

    /* ─── Two-Column Settings ──────────────────────────────── */
    .two-col { display: table; width: 100%; table-layout: fixed; }
    .col-l { display: table-cell; width: 50%; vertical-align: top; padding-right: 18px; }
    .col-r { display: table-cell; width: 50%; vertical-align: top; padding-left: 18px; }

    /* ─── Checkbox ─────────────────────────────────────────── */
    .chk-row { margin-bottom: 12px; }
    .chk-label { display: block; cursor: pointer; color: #8898aa; font-size: 13px; }
    .chk-label input { margin-right: 8px; vertical-align: middle; }
    .chk-label:hover { color: #dde3ec; }

    /* ─── Activity Feed ────────────────────────────────────── */
    .activity-feed {
      background: #070a0f;
      border: 1px solid #111827;
      border-radius: 8px;
      height: 200px;
      overflow-y: auto;
      padding: 10px 14px;
      font-family: Consolas, monospace;
      font-size: 11px;
    }
    .feed-line { margin-bottom: 4px; color: #4a5568; }
    .feed-line .ts { color: #1f2937; margin-right: 8px; }
    .feed-line .ev-add { color: #10b981; }
    .feed-line .ev-del { color: #ef4444; }
    .feed-line .ev-upd { color: #f59e0b; }
    .feed-line .ev-info { color: #3b82f6; }
    .feed-line .ev-ok { color: #10b981; }
    .feed-empty { color: #1f2937; font-style: italic; padding: 4px 0; }

    /* ─── Maps History Table ───────────────────────────────── */
    .maps-table {
      width: 100%;
      border-collapse: collapse;
      font-size: 12px;
    }
    .maps-table th {
      padding: 9px 12px;
      border-bottom: 1px solid #161e2e;
      color: #374151;
      font-size: 10px;
      font-weight: 700;
      text-transform: uppercase;
      letter-spacing: 0.5px;
      text-align: left;
    }
    .maps-table td {
      padding: 11px 12px;
      border-bottom: 1px solid #0f1620;
      vertical-align: middle;
    }
    .maps-table tr:last-child td { border-bottom: none; }
    .maps-table tr:hover td { background: #0c1018; }
    .badge {
      display: inline-block;
      background: #090c12;
      border: 1px solid #1a2236;
      padding: 2px 8px;
      border-radius: 4px;
      font-family: Consolas, monospace;
      color: #f87171;
      font-size: 11px;
    }
    .pill-active {
      display: inline-block;
      background: rgba(16,185,129,0.1);
      border: 1px solid #064e3b;
      color: #10b981;
      font-size: 10px;
      font-weight: 700;
      padding: 2px 7px;
      border-radius: 20px;
      margin-left: 6px;
      vertical-align: middle;
    }

    /* ─── Connection Banner ────────────────────────────────── */
    .conn-banner {
      background: #0b1020;
      border: 1px solid #1a2236;
      border-radius: 8px;
      padding: 14px 18px;
      margin-bottom: 18px;
      display: table;
      width: 100%;
    }
    .conn-banner-l { display: table-cell; vertical-align: middle; }
    .conn-banner-r { display: table-cell; vertical-align: middle; text-align: right; width: 160px; }
    .conn-status-dot {
      display: inline-block;
      width: 9px; height: 9px;
      border-radius: 50%;
      background: #10b981;
      margin-right: 8px;
      vertical-align: middle;
    }
    .conn-status-dot.offline { background: #ef4444; }
    .conn-label { font-size: 13px; font-weight: 600; color: #dde3ec; vertical-align: middle; }
    .conn-sub { font-size: 11px; color: #374151; margin-top: 2px; }

    /* ─── Toast ────────────────────────────────────────────── */
    .toast {
      position: fixed;
      bottom: 20px;
      right: 20px;
      background: #0f1420;
      border: 1px solid #1e2d42;
      color: #dde3ec;
      padding: 11px 18px;
      border-radius: 8px;
      font-size: 12px;
      font-weight: 600;
      display: none;
      z-index: 9999;
      box-shadow: 0 8px 30px rgba(0,0,0,0.7);
      max-width: 320px;
    }
    .toast.success { border-color: #065f46; color: #6ee7b7; }
    .toast.error { border-color: #7f1d1d; color: #fca5a5; }

    /* ─── Scrollbar ─────────────────────────────────────────── */
    ::-webkit-scrollbar { width: 5px; }
    ::-webkit-scrollbar-track { background: #0a0c10; }
    ::-webkit-scrollbar-thumb { background: #1a2236; border-radius: 3px; }
  </style>
</head>
<body>
  <div class="shell">

    <!-- ── Sidebar ──────────────────────────────────────── -->
    <div class="sidebar">
      <div class="sb-logo">
        <img class="sb-logo-img" src="${logoSrc}" alt="BloxSync" onerror="this.style.display='none'">
        <div class="sb-logo-name">BloxSync</div>
        <div class="sb-logo-sub">Studio &amp; IDE Bridge</div>
      </div>

      <div class="sb-section">
        <div class="sb-section-label">Navigation</div>
        <button class="sb-nav-btn active" id="navDashboard" onclick="showTab('dashboard')">
          <span class="sb-nav-dot"></span>Dashboard
        </button>
        <button class="sb-nav-btn" id="navSettings" onclick="showTab('settings')">
          <span class="sb-nav-dot"></span>Settings
        </button>
        <button class="sb-nav-btn" id="navMaps" onclick="showTab('maps')">
          <span class="sb-nav-dot"></span>Maps
        </button>
      </div>

      <div class="sb-section" style="margin-top: 10px;">
        <div class="sb-section-label">Actions</div>
        <button class="sb-nav-btn" onclick="reinstallPlugin()">Reinstall Plugin</button>
        <button class="sb-nav-btn" onclick="openMapsRoot()">Open Maps Folder</button>
      </div>

      <div class="sb-status">
        <span class="sb-status-dot" id="sbDot"></span>
        <span class="sb-status-text" id="sbStatusText">Connecting...</span>
      </div>
    </div>

    <!-- ── Main Panel ───────────────────────────────────── -->
    <div class="main">
      <div class="main-inner">

        <!-- ─── Dashboard Tab ─────────────────────────── -->
        <div class="tab-panel active" id="tabDashboard">
          <div class="page-header">
            <div class="page-title">Dashboard</div>
            <div class="page-sub">Live sync status for the active Roblox Studio session</div>
          </div>

          <!-- Connection Banner -->
          <div class="conn-banner">
            <div class="conn-banner-l">
              <span class="conn-status-dot" id="connDot"></span>
              <span class="conn-label" id="connLabel">Waiting for Roblox Studio...</span>
              <div class="conn-sub" id="connSub">Open a place in Studio to connect</div>
            </div>
            <div class="conn-banner-r">
              <button class="btn btn-red btn-sm" onclick="openActiveFolder()">Open Folder</button>
            </div>
          </div>

          <!-- Active Place Meta -->
          <div class="card">
            <div class="card-title">Active Place</div>
            <div class="hero-place waiting" id="lblPlaceName">No active session</div>
            <div class="meta-row">
              <div class="meta-cell">
                <div class="meta-label">Place ID</div>
                <div class="meta-value dim" id="lblPlaceId">&mdash;</div>
              </div>
              <div class="meta-cell">
                <div class="meta-label">Folder</div>
                <div class="meta-value dim" id="lblFolderName">&mdash;</div>
              </div>
              <div class="meta-cell">
                <div class="meta-label">Last Synced</div>
                <div class="meta-value dim" id="lblLastSynced">Never</div>
              </div>
            </div>
          </div>

          <!-- Activity Feed -->
          <div class="card">
            <div class="card-title">Activity Log</div>
            <div class="activity-feed" id="feedBox">
              <div class="feed-empty">Waiting for sync events...</div>
            </div>
          </div>
        </div>

        <!-- ─── Settings Tab ──────────────────────────── -->
        <div class="tab-panel" id="tabSettings">
          <div class="page-header">
            <div class="page-title">Settings</div>
            <div class="page-sub">Configure BloxSync storage and sync behaviour</div>
          </div>

          <div class="card">
            <div class="card-title">Storage Directory</div>
            <div class="form-group">
              <label class="form-label">Maps Output Directory</label>
              <div class="browse-row">
                <div class="browse-input-cell">
                  <input type="text" class="form-input" id="txtMapsDir" value="./maps">
                </div>
                <div class="browse-btn-cell">
                  <button class="btn btn-red" onclick="browseFolder()" style="width:100%;padding:9px 0;">Browse...</button>
                </div>
              </div>
              <div class="form-hint">Active: <code id="lblActiveMapsDir" style="color:#dc2626;">...</code></div>
            </div>
          </div>

          <div class="card">
            <div class="card-title">Sync Options</div>
            <div class="two-col">
              <div class="col-l">
                <div class="chk-row">
                  <label class="chk-label">
                    <input type="checkbox" id="chkModels" checked>
                    Import 3D Model folders from Workspace
                  </label>
                </div>
                <div class="chk-row">
                  <label class="chk-label">
                    <input type="checkbox" id="chkLocations" checked>
                    Save Spatial Coordinates (<code>model.json</code>)
                  </label>
                </div>
                <div class="chk-row">
                  <label class="chk-label">
                    <input type="checkbox" id="chkDuplicates" checked>
                    Group duplicates into <code>_duplicates_catalog.json</code>
                  </label>
                </div>
              </div>
              <div class="col-r">
                <div class="form-group">
                  <label class="form-label">Duplicate Threshold</label>
                  <input type="number" class="form-input" id="numThreshold" value="5" min="2" max="1000">
                  <div class="form-hint">Min occurrences before grouping.</div>
                </div>
                <div class="form-group">
                  <label class="form-label">Ignored Model Names</label>
                  <input type="text" class="form-input" id="txtIgnoredNames" value="Tree, Rock, Grass, TerrainMesh, Fence">
                  <div class="form-hint">Comma-separated names to auto-group.</div>
                </div>
              </div>
            </div>
            <div style="margin-top:6px;">
              <button class="btn btn-red" onclick="saveSettings()">Save Configuration</button>
            </div>
          </div>
        </div>

        <!-- ─── Maps Tab ──────────────────────────────── -->
        <div class="tab-panel" id="tabMaps">
          <div class="page-header">
            <div class="page-title">Registered Maps</div>
            <div class="page-sub">All places that have been synced through BloxSync</div>
          </div>

          <div class="card">
            <table class="maps-table">
              <thead>
                <tr>
                  <th>Place Name</th>
                  <th>Place ID</th>
                  <th>Folder</th>
                  <th>Last Synced</th>
                  <th></th>
                </tr>
              </thead>
              <tbody id="tblMapsBody">
                <tr><td colspan="5" style="text-align:center;padding:24px;color:#374151;">Loading...</td></tr>
              </tbody>
            </table>
          </div>
        </div>

      </div><!-- /.main-inner -->
    </div><!-- /.main -->
  </div><!-- /.shell -->

  <div class="toast" id="toast"></div>

  <script>
    // ── Globals ────────────────────────────────────────────────
    var activeTab = 'dashboard';
    var feedLines = [];
    var MAX_FEED = 80;
    var lastActivePlaceId = null;

    // ── Tab Navigation ─────────────────────────────────────────
    function showTab(name) {
      var tabs = ['dashboard', 'settings', 'maps'];
      for (var i = 0; i < tabs.length; i++) {
        var panel = document.getElementById('tab' + cap(tabs[i]));
        var btn   = document.getElementById('nav' + cap(tabs[i]));
        if (tabs[i] === name) {
          panel.className = 'tab-panel active';
          btn.className = 'sb-nav-btn active';
        } else {
          panel.className = 'tab-panel';
          btn.className = 'sb-nav-btn';
        }
      }
      activeTab = name;
      if (name === 'maps') refreshMaps();
      if (name === 'settings') loadSettings();
    }

    function cap(s) { return s.charAt(0).toUpperCase() + s.slice(1); }

    // ── XHR Helper ─────────────────────────────────────────────
    function apiCall(method, url, data, cb) {
      try {
        var xhr = new XMLHttpRequest();
        xhr.open(method, url, true);
        xhr.setRequestHeader('Content-Type', 'application/json');
        xhr.onreadystatechange = function() {
          if (xhr.readyState === 4) {
            var parsed = null;
            try { if (xhr.responseText) parsed = JSON.parse(xhr.responseText); } catch(e) {}
            if (cb) cb(parsed, xhr.status);
          }
        };
        xhr.send(data ? JSON.stringify(data) : null);
      } catch(e) {
        if (cb) cb(null, 0);
      }
    }

    // ── Toast ──────────────────────────────────────────────────
    var _toastTimer = null;
    function showToast(msg, type) {
      var t = document.getElementById('toast');
      t.innerText = msg;
      t.className = 'toast' + (type ? ' ' + type : '');
      t.style.display = 'block';
      if (_toastTimer) clearTimeout(_toastTimer);
      _toastTimer = setTimeout(function() { t.style.display = 'none'; }, 3800);
    }

    // ── Activity Feed ──────────────────────────────────────────
    function feedLog(msg, cls) {
      var now = new Date();
      var ts = pad(now.getHours()) + ':' + pad(now.getMinutes()) + ':' + pad(now.getSeconds());
      feedLines.push({ ts: ts, msg: msg, cls: cls || 'ev-info' });
      if (feedLines.length > MAX_FEED) feedLines.shift();
      renderFeed();
    }

    function pad(n) { return n < 10 ? '0' + n : String(n); }

    function renderFeed() {
      var box = document.getElementById('feedBox');
      if (!box) return;
      if (feedLines.length === 0) {
        box.innerHTML = '<div class="feed-empty">Waiting for sync events...</div>';
        return;
      }
      var html = '';
      for (var i = feedLines.length - 1; i >= 0; i--) {
        var l = feedLines[i];
        html += '<div class="feed-line"><span class="ts">' + l.ts + '</span><span class="' + l.cls + '">' + escHtml(l.msg) + '</span></div>';
      }
      box.innerHTML = html;
    }

    // ── Status Poll ────────────────────────────────────────────
    function refreshStatus() {
      apiCall('GET', '/api/status', null, function(data, status) {
        var dot = document.getElementById('sbDot');
        var txt = document.getElementById('sbStatusText');
        var connDot = document.getElementById('connDot');
        var connLabel = document.getElementById('connLabel');
        var connSub = document.getElementById('connSub');

        if (!data || status !== 200) {
          dot.className = 'sb-status-dot offline';
          txt.innerText = 'Offline';
          if (connDot) { connDot.className = 'conn-status-dot offline'; }
          if (connLabel) connLabel.innerText = 'Server offline';
          if (connSub) connSub.innerText = 'BloxSync server is not responding';
          return;
        }

        dot.className = 'sb-status-dot';
        var active = data.activeMap;

        if (active) {
          txt.innerText = 'Connected';
          if (connDot) connDot.className = 'conn-status-dot';
          if (connLabel) connLabel.innerText = active.placeName || 'Connected';
          if (connSub) connSub.innerText = 'Place ID: ' + active.placeId;

          document.getElementById('lblPlaceName').innerText = active.placeName || 'Unnamed Place';
          document.getElementById('lblPlaceName').className = 'hero-place';
          document.getElementById('lblPlaceId').innerText = active.placeId;
          document.getElementById('lblPlaceId').className = 'meta-value';
          document.getElementById('lblFolderName').innerText = active.folderName;
          document.getElementById('lblFolderName').className = 'meta-value';
          document.getElementById('lblLastSynced').innerText = active.lastSyncedAt
            ? new Date(active.lastSyncedAt).toLocaleTimeString() : 'Never';
          document.getElementById('lblLastSynced').className = 'meta-value';

          if (active.placeId !== lastActivePlaceId) {
            feedLog('Connected to "' + (active.placeName || 'Unnamed') + '" (ID ' + active.placeId + ')', 'ev-ok');
            lastActivePlaceId = active.placeId;
          }
        } else {
          txt.innerText = 'Ready';
          if (connDot) connDot.className = 'conn-status-dot offline';
          if (connLabel) connLabel.innerText = 'Waiting for Roblox Studio...';
          if (connSub) connSub.innerText = 'Open a place in Studio to connect';

          document.getElementById('lblPlaceName').innerText = 'No active session';
          document.getElementById('lblPlaceName').className = 'hero-place waiting';
          document.getElementById('lblPlaceId').innerText = '\u2014';
          document.getElementById('lblPlaceId').className = 'meta-value dim';
          document.getElementById('lblFolderName').innerText = '\u2014';
          document.getElementById('lblFolderName').className = 'meta-value dim';
          document.getElementById('lblLastSynced').innerText = 'Never';
          document.getElementById('lblLastSynced').className = 'meta-value dim';
          lastActivePlaceId = null;
        }

        if (data.mapsDir) {
          var el = document.getElementById('lblActiveMapsDir');
          if (el) el.innerText = data.mapsDir;
        }
      });
    }

    function refreshMaps() {
      apiCall('GET', '/api/maps', null, function(data) {
        if (data && data.maps) renderMaps(data.maps, data.activePlaceId);
      });
    }

    function renderMaps(maps, activePid) {
      var tbody = document.getElementById('tblMapsBody');
      var keys = [];
      for (var k in maps) { if (maps.hasOwnProperty(k)) keys.push(k); }

      if (keys.length === 0) {
        tbody.innerHTML = '<tr><td colspan="5" style="text-align:center;padding:28px;color:#374151;">No maps registered yet. Open a place in Roblox Studio.</td></tr>';
        return;
      }

      // Sort newest first
      keys.sort(function(a, b) {
        var ta = maps[a].lastSyncedAt || 0;
        var tb = maps[b].lastSyncedAt || 0;
        return (new Date(tb)) - (new Date(ta));
      });

      var html = '';
      for (var i = 0; i < keys.length; i++) {
        var id = keys[i];
        var m = maps[id];
        var last = m.lastSyncedAt ? new Date(m.lastSyncedAt).toLocaleString() : 'Never';
        var isActive = String(m.placeId) === String(activePid);
        var fn = escHtml(m.folderName || '');
        html += '<tr>' +
          '<td><strong style="color:#dde3ec;">' + escHtml(m.placeName || 'Unnamed') + '</strong>' +
          (isActive ? '<span class="pill-active">ACTIVE</span>' : '') + '</td>' +
          '<td><span class="badge">' + escHtml(String(m.placeId)) + '</span></td>' +
          '<td><code style="color:#fca5a5;font-size:11px;">' + fn + '</code></td>' +
          '<td style="color:#374151;font-size:11px;">' + last + '</td>' +
          '<td><button class="btn btn-ghost btn-sm" onclick="openFolderByName(\'' + fn.replace(/'/g, "\\'") + '\')">Open</button></td>' +
          '</tr>';
      }
      tbody.innerHTML = html;
    }

    // ── Settings ───────────────────────────────────────────────
    function loadSettings() {
      apiCall('GET', '/api/settings', null, function(s) {
        if (!s) return;
        var md = document.getElementById('txtMapsDir');
        var la = document.getElementById('lblActiveMapsDir');
        var cm = document.getElementById('chkModels');
        var cl = document.getElementById('chkLocations');
        var cd = document.getElementById('chkDuplicates');
        var nt = document.getElementById('numThreshold');
        var ti = document.getElementById('txtIgnoredNames');
        if (md) md.value = s.mapsDir || './maps';
        if (la) la.innerText = s.currentMapsDir || s.mapsDir || './maps';
        if (cm) cm.checked = !!s.importModels;
        if (cl) cl.checked = !!s.importModelLocations;
        if (cd) cd.checked = !!s.groupDuplicates;
        if (nt) nt.value = s.duplicateThreshold || 5;
        if (ti) ti.value = (s.ignoredModelNames || []).join(', ');
      });
    }

    function saveSettings() {
      var rawDir = document.getElementById('txtMapsDir').value;
      var mapsDir = rawDir.replace(/^\s+|\s+$/g, '') || './maps';
      var rawNames = document.getElementById('txtIgnoredNames').value;
      var parts = rawNames.split(',');
      var names = [];
      for (var i = 0; i < parts.length; i++) {
        var n = parts[i].replace(/^\s+|\s+$/g, '');
        if (n.length > 0) names.push(n);
      }
      var payload = {
        mapsDir: mapsDir,
        importModels: document.getElementById('chkModels').checked,
        importModelLocations: document.getElementById('chkLocations').checked,
        groupDuplicates: document.getElementById('chkDuplicates').checked,
        duplicateThreshold: parseInt(document.getElementById('numThreshold').value, 10) || 5,
        ignoredModelNames: names
      };
      apiCall('POST', '/api/settings', payload, function(data) {
        if (data && data.success) {
          var la = document.getElementById('lblActiveMapsDir');
          if (la) la.innerText = data.currentMapsDir || mapsDir;
          showToast('Configuration saved.', 'success');
          feedLog('Settings saved — maps dir: ' + (data.currentMapsDir || mapsDir), 'ev-info');
          refreshStatus();
        } else {
          showToast('Failed to save configuration.', 'error');
        }
      });
    }

    // ── Browse Folder ──────────────────────────────────────────
    function browseFolder() {
      showToast('Opening folder picker...');
      feedLog('Opening folder browser dialog...', 'ev-info');
      apiCall('POST', '/api/browse-folder', {}, function(data, status) {
        if (data && data.success && data.selectedPath) {
          var md = document.getElementById('txtMapsDir');
          var la = document.getElementById('lblActiveMapsDir');
          if (md) md.value = data.selectedPath;
          if (la) la.innerText = data.selectedPath;
          showToast('Folder set: ' + data.selectedPath, 'success');
          feedLog('Maps directory updated: ' + data.selectedPath, 'ev-ok');
          refreshStatus();
        } else if (data && data.cancelled) {
          showToast('Cancelled.', '');
          feedLog('Folder selection cancelled.', 'ev-info');
        } else {
          showToast('Browse failed. Check server logs.', 'error');
          feedLog('Browse folder failed (status ' + status + ')', 'ev-del');
        }
      });
    }

    // ── Folder Actions ─────────────────────────────────────────
    function openActiveFolder() {
      apiCall('POST', '/api/open-folder', {}, function(d) {
        if (d && d.success) {
          showToast('Opened active map folder.', 'success');
          feedLog('Opened map folder in Explorer.', 'ev-ok');
        } else {
          showToast('Could not open folder.', 'error');
        }
      });
    }

    function openMapsRoot() {
      apiCall('POST', '/api/open-folder', { isRoot: true }, function(d) {
        if (d && d.success) {
          showToast('Opened maps directory.', 'success');
          feedLog('Opened maps root in Explorer.', 'ev-ok');
        } else {
          showToast('Could not open maps directory.', 'error');
        }
      });
    }

    function openFolderByName(name) {
      apiCall('POST', '/api/open-folder', { folderName: name }, function(d) {
        if (d && d.success) showToast('Opened ' + name, 'success');
        else showToast('Could not open ' + name, 'error');
      });
    }

    // ── Plugin ─────────────────────────────────────────────────
    function reinstallPlugin() {
      feedLog('Reinstalling Studio plugin...', 'ev-info');
      apiCall('POST', '/api/install-plugin', {}, function(d) {
        if (d && d.success) {
          showToast('Studio plugin reinstalled.', 'success');
          feedLog('Plugin reinstalled successfully.', 'ev-ok');
        } else {
          showToast('Plugin reinstallation failed.', 'error');
          feedLog('Plugin reinstallation failed.', 'ev-del');
        }
      });
    }

    // ── Utilities ──────────────────────────────────────────────
    function escHtml(str) {
      if (!str) return '';
      return String(str)
        .replace(/&/g, '&amp;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;')
        .replace(/"/g, '&quot;');
    }

    // ── Boot ───────────────────────────────────────────────────
    feedLog('BloxSync dashboard loaded.', 'ev-info');
    loadSettings();
    refreshStatus();
    setInterval(refreshStatus, 2500);
  </script>
</body>
</html>`;
}

module.exports = { getDashboardHtml };
