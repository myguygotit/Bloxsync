function getDashboardHtml() {
  return `<!DOCTYPE html>
<html>
<head>
  <meta http-equiv="X-UA-Compatible" content="IE=edge,chrome=1">
  <meta charset="utf-8">
  <title>BloxSync - Studio & IDE Bridge</title>
  <style>
    html, body {
      background-color: #0c0e14;
      color: #e2e8f0;
      font-family: 'Segoe UI', -apple-system, BlinkMacSystemFont, Roboto, Arial, sans-serif;
      margin: 0;
      padding: 0;
      user-select: none;
      -webkit-user-select: none;
    }
    * {
      box-sizing: border-box;
    }
    .app-wrapper {
      max-width: 980px;
      margin: 0 auto;
      padding: 24px 20px;
    }

    /* Header */
    .top-bar {
      display: flex;
      justify-content: space-between;
      align-items: center;
      padding-bottom: 20px;
      border-bottom: 1px solid #1e2433;
      margin-bottom: 24px;
    }
    .brand {
      display: flex;
      align-items: center;
      gap: 12px;
    }
    .brand-icon {
      width: 40px;
      height: 40px;
      background: #1e293b;
      border: 1px solid #3b82f6;
      border-radius: 10px;
      display: flex;
      align-items: center;
      justify-content: center;
      box-shadow: 0 0 12px rgba(59, 130, 246, 0.3);
    }
    .brand-icon svg {
      width: 22px;
      height: 22px;
      fill: #38bdf8;
    }
    .brand-title {
      font-size: 20px;
      font-weight: 700;
      color: #ffffff;
      letter-spacing: -0.3px;
    }
    .brand-desc {
      font-size: 12px;
      color: #94a3b8;
    }
    .status-capsule {
      display: flex;
      align-items: center;
      gap: 8px;
      padding: 6px 14px;
      background: #141824;
      border: 1px solid #242c3d;
      border-radius: 20px;
      font-size: 12px;
      font-weight: 600;
      color: #34d399;
    }
    .status-dot {
      width: 8px;
      height: 8px;
      border-radius: 50%;
      background: #10b981;
      box-shadow: 0 0 8px #10b981;
    }

    /* Cards */
    .card {
      background-color: #141722;
      border: 1px solid #202636;
      border-radius: 12px;
      padding: 22px;
      margin-bottom: 20px;
      box-shadow: 0 4px 16px rgba(0, 0, 0, 0.3);
    }
    .card-header {
      font-size: 12px;
      font-weight: 700;
      color: #64748b;
      text-transform: uppercase;
      letter-spacing: 0.8px;
      margin-bottom: 14px;
    }

    /* Active Map Hero */
    .hero-card {
      background: linear-gradient(135deg, #151a28 0%, #111520 100%);
      border: 1px solid #28334a;
      border-radius: 12px;
      padding: 24px;
      margin-bottom: 20px;
      position: relative;
    }
    .hero-title {
      font-size: 20px;
      font-weight: 700;
      color: #38bdf8;
      margin-bottom: 12px;
    }
    .hero-meta {
      display: flex;
      flex-wrap: wrap;
      gap: 16px;
      margin-bottom: 18px;
      font-size: 13px;
    }
    .meta-item {
      display: flex;
      align-items: center;
      gap: 6px;
      background: #0d1017;
      border: 1px solid #1f2738;
      padding: 4px 10px;
      border-radius: 6px;
    }
    .meta-label {
      color: #64748b;
    }
    .meta-val {
      color: #f1f5f9;
      font-family: monospace;
      font-weight: 600;
    }

    /* Buttons */
    .btn {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      gap: 8px;
      padding: 9px 16px;
      font-size: 13px;
      font-weight: 600;
      border-radius: 7px;
      border: none;
      cursor: pointer;
      background-color: #2563eb;
      color: #ffffff;
      outline: none;
      transition: background 0.15s ease;
    }
    .btn:hover {
      background-color: #1d4ed8;
    }
    .btn-secondary {
      background-color: #1e2433;
      border: 1px solid #2d364a;
      color: #e2e8f0;
    }
    .btn-secondary:hover {
      background-color: #283042;
    }
    .btn-group {
      display: flex;
      gap: 10px;
      flex-wrap: wrap;
    }

    /* Forms */
    .form-row {
      display: flex;
      gap: 10px;
      margin-bottom: 8px;
    }
    .form-input {
      flex: 1;
      background-color: #0b0d14;
      border: 1px solid #273042;
      border-radius: 7px;
      padding: 9px 12px;
      color: #ffffff;
      font-size: 13px;
      outline: none;
    }
    .form-input:focus {
      border-color: #3b82f6;
    }
    .form-tip {
      font-size: 12px;
      color: #64748b;
      margin-top: 4px;
    }
    .check-label {
      display: flex;
      align-items: center;
      gap: 10px;
      margin-bottom: 12px;
      cursor: pointer;
      font-size: 13px;
      color: #cbd5e1;
    }
    .check-label input {
      width: 16px;
      height: 16px;
      accent-color: #2563eb;
    }

    /* Two-column layout */
    .two-col {
      display: flex;
      gap: 20px;
    }
    .col {
      flex: 1;
    }
    @media (max-width: 768px) {
      .two-col { flex-direction: column; }
    }

    /* Table */
    .table-box {
      overflow-x: auto;
    }
    table {
      width: 100%;
      border-collapse: collapse;
      font-size: 13px;
      text-align: left;
    }
    th {
      padding: 10px 12px;
      border-bottom: 1px solid #202636;
      color: #64748b;
      font-size: 11px;
      font-weight: 700;
      text-transform: uppercase;
      letter-spacing: 0.5px;
    }
    td {
      padding: 12px;
      border-bottom: 1px solid #181d2a;
      color: #cbd5e1;
    }
    tr:last-child td {
      border-bottom: none;
    }
    .tag {
      background: #0d1017;
      border: 1px solid #202738;
      padding: 2px 8px;
      border-radius: 4px;
      font-family: monospace;
      color: #60a5fa;
      font-size: 12px;
    }

    /* Toast */
    .toast-msg {
      position: fixed;
      bottom: 24px;
      right: 24px;
      background: #141824;
      border: 1px solid #3b82f6;
      color: #ffffff;
      padding: 12px 20px;
      border-radius: 8px;
      font-size: 13px;
      display: none;
      box-shadow: 0 4px 16px rgba(0,0,0,0.6);
      z-index: 999;
    }
  </style>
</head>
<body>
  <div class="app-wrapper">
    <!-- Top Bar -->
    <div class="top-bar">
      <div class="brand">
        <div class="brand-icon">
          <svg viewBox="0 0 24 24">
            <path d="M13 2L3 14h9l-1 8 10-12h-9l1-8z"/>
          </svg>
        </div>
        <div>
          <div class="brand-title">BloxSync</div>
          <div class="brand-desc">Roblox Studio Synchronization Bridge</div>
        </div>
      </div>
      <div class="status-capsule">
        <div class="status-dot"></div>
        <span id="txtStatus">Ready</span>
      </div>
    </div>

    <!-- Active Map Hero Card -->
    <div class="hero-card">
      <div class="card-header">Current Active Place</div>
      <div class="hero-title" id="lblPlaceName">Waiting for Roblox Studio...</div>
      
      <div class="hero-meta">
        <div class="meta-item">
          <span class="meta-label">Place ID:</span>
          <span class="meta-val" id="lblPlaceId">-</span>
        </div>
        <div class="meta-item">
          <span class="meta-label">Folder:</span>
          <span class="meta-val" id="lblFolderName">-</span>
        </div>
        <div class="meta-item">
          <span class="meta-label">Last Synced:</span>
          <span class="meta-val" id="lblLastSynced">Never</span>
        </div>
      </div>

      <div class="btn-group">
        <button class="btn" onclick="openActiveFolder()">Open Map Folder</button>
        <button class="btn btn-secondary" onclick="openMapsRoot()">View All Maps</button>
        <button class="btn btn-secondary" onclick="reinstallPlugin()">Reinstall Studio Plugin</button>
      </div>
    </div>

    <!-- Storage Directory & Settings -->
    <div class="card">
      <div class="card-header">Storage Directory & Configuration</div>
      
      <div class="two-col">
        <div class="col">
          <div style="margin-bottom: 14px;">
            <div style="font-size: 13px; font-weight: 600; margin-bottom: 6px; color: #f1f5f9;">Maps Output Directory</div>
            <div class="form-row">
              <input type="text" class="form-input" id="txtMapsDir" value="./maps">
              <button class="btn btn-secondary" onclick="browseFolder()">Browse...</button>
            </div>
            <div class="form-tip">Active target: <span id="lblActiveMapsDir" style="color: #60a5fa; font-family: monospace;">...</span></div>
          </div>

          <label class="check-label">
            <input type="checkbox" id="chkModels" checked>
            <span>Import 3D Model folders in Workspace</span>
          </label>
          <label class="check-label">
            <input type="checkbox" id="chkLocations" checked>
            <span>Save Spatial Coordinates (<code>model.json</code> with CFrame)</span>
          </label>
          <label class="check-label">
            <input type="checkbox" id="chkDuplicates" checked>
            <span>Group Duplicates into <code>_duplicates_catalog.json</code></span>
          </label>
        </div>

        <div class="col">
          <div style="margin-bottom: 12px;">
            <div style="font-size: 13px; font-weight: 600; margin-bottom: 6px; color: #f1f5f9;">Duplicate Model Threshold</div>
            <input type="number" class="form-input" id="numThreshold" value="5" min="2" max="1000">
            <div class="form-tip">Count before duplicate models are grouped.</div>
          </div>

          <div style="margin-bottom: 16px;">
            <div style="font-size: 13px; font-weight: 600; margin-bottom: 6px; color: #f1f5f9;">Ignored Model Names</div>
            <input type="text" class="form-input" id="txtIgnoredNames" value="Tree, Rock, Grass, TerrainMesh, Fence">
            <div class="form-tip">Comma-separated names to group into catalog.</div>
          </div>

          <button class="btn" onclick="saveSettings()">Save Configuration</button>
        </div>
      </div>
    </div>

    <!-- Registered Maps Table -->
    <div class="card">
      <div class="card-header">Registered Places History</div>
      <div class="table-box">
        <table>
          <thead>
            <tr>
              <th>Map Name</th>
              <th>Place ID</th>
              <th>Folder</th>
              <th>Last Synced</th>
              <th>Action</th>
            </tr>
          </thead>
          <tbody id="tblMapsBody">
            <tr><td colspan="5" style="text-align:center; padding: 20px; color: #64748b;">Loading registered maps...</td></tr>
          </tbody>
        </table>
      </div>
    </div>
  </div>

  <div class="toast-msg" id="toast"></div>

  <script>
    function notify(msg) {
      var t = document.getElementById('toast');
      t.innerText = msg;
      t.style.display = 'block';
      setTimeout(function() { t.style.display = 'none'; }, 3000);
    }

    function browseFolder() {
      notify('Opening folder browser...');
      fetch('/api/browse-folder', { method: 'POST' })
        .then(function(r) { return r.json(); })
        .then(function(data) {
          if (data.success && data.selectedPath) {
            document.getElementById('txtMapsDir').value = data.selectedPath;
            document.getElementById('lblActiveMapsDir').innerText = data.selectedPath;
            notify('Storage location updated.');
            refreshData();
          } else if (data.cancelled) {
            notify('Folder selection cancelled.');
          }
        })
        .catch(function() {
          notify('Could not open folder picker.');
        });
    }

    function loadSettings() {
      fetch('/api/settings')
        .then(function(r) { return r.json(); })
        .then(function(s) {
          document.getElementById('txtMapsDir').value = s.mapsDir || './maps';
          document.getElementById('lblActiveMapsDir').innerText = s.currentMapsDir || s.mapsDir || './maps';
          document.getElementById('chkModels').checked = !!s.importModels;
          document.getElementById('chkLocations').checked = !!s.importModelLocations;
          document.getElementById('chkDuplicates').checked = !!s.groupDuplicates;
          document.getElementById('numThreshold').value = s.duplicateThreshold || 5;
          document.getElementById('txtIgnoredNames').value = (s.ignoredModelNames || []).join(', ');
        });
    }

    function saveSettings() {
      var ignored = document.getElementById('txtIgnoredNames').value
        .split(',')
        .map(function(s) { return s.trim(); })
        .filter(Boolean);

      var payload = {
        mapsDir: document.getElementById('txtMapsDir').value.trim() || './maps',
        importModels: document.getElementById('chkModels').checked,
        importModelLocations: document.getElementById('chkLocations').checked,
        groupDuplicates: document.getElementById('chkDuplicates').checked,
        duplicateThreshold: parseInt(document.getElementById('numThreshold').value, 10) || 5,
        ignoredModelNames: ignored
      };

      fetch('/api/settings', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload)
      })
      .then(function(r) { return r.json(); })
      .then(function(data) {
        if (data.success) {
          document.getElementById('lblActiveMapsDir').innerText = data.currentMapsDir || payload.mapsDir;
          notify('Settings saved successfully.');
          refreshData();
        }
      })
      .catch(function() {
        notify('Failed to save settings.');
      });
    }

    function refreshData() {
      fetch('/api/status')
        .then(function(r) { return r.json(); })
        .then(function(data) {
          if (data.mapsDir) {
            document.getElementById('lblActiveMapsDir').innerText = data.mapsDir;
          }
          var active = data.activeMap;
          if (active) {
            document.getElementById('lblPlaceName').innerText = active.placeName || 'Unnamed Place';
            document.getElementById('lblPlaceId').innerText = active.placeId;
            document.getElementById('lblFolderName').innerText = active.folderName;
            document.getElementById('lblLastSynced').innerText = active.lastSyncedAt ? new Date(active.lastSyncedAt).toLocaleTimeString() : 'Never';
            document.getElementById('txtStatus').innerText = 'Connected';
          } else {
            document.getElementById('lblPlaceName').innerText = 'Waiting for Roblox Studio...';
            document.getElementById('lblPlaceId').innerText = '-';
            document.getElementById('lblFolderName').innerText = '-';
            document.getElementById('lblLastSynced').innerText = 'Never';
            document.getElementById('txtStatus').innerText = 'Ready';
          }
        })
        .catch(function() {
          document.getElementById('txtStatus').innerText = 'Offline';
        });

      fetch('/api/maps')
        .then(function(r) { return r.json(); })
        .then(function(data) {
          renderMaps(data.maps || {});
        });
    }

    function renderMaps(maps) {
      var tbody = document.getElementById('tblMapsBody');
      var keys = Object.keys(maps);
      if (keys.length === 0) {
        tbody.innerHTML = '<tr><td colspan="5" style="text-align:center; padding: 20px; color: #64748b;">No maps detected yet. Open a place in Roblox Studio.</td></tr>';
        return;
      }

      var html = '';
      for (var i = 0; i < keys.length; i++) {
        var id = keys[i];
        var m = maps[id];
        var lastSync = m.lastSyncedAt ? new Date(m.lastSyncedAt).toLocaleString() : 'Never';
        html += '<tr>' +
          '<td><strong style="color:#ffffff;">' + escapeHtml(m.placeName) + '</strong></td>' +
          '<td><span class="tag">' + m.placeId + '</span></td>' +
          '<td><code style="color:#a5b4fc; font-family:monospace;">' + escapeHtml(m.folderName) + '</code></td>' +
          '<td style="color:#94a3b8; font-size:12px;">' + lastSync + '</td>' +
          '<td><button class="btn btn-secondary" style="padding:4px 10px; font-size:11px;" onclick="openFolderByName(\\'' + escapeHtml(m.folderName) + '\\')">Open</button></td>' +
        '</tr>';
      }
      tbody.innerHTML = html;
    }

    function escapeHtml(str) {
      if (!str) return '';
      return String(str).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
    }

    function openActiveFolder() {
      fetch('/api/open-folder', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({})
      })
      .then(function(r) { return r.json(); })
      .then(function(d) {
        if (d.success) notify('Folder opened in Explorer.');
        else notify('Could not open folder.');
      })
      .catch(function() { notify('Error opening folder.'); });
    }

    function openFolderByName(name) {
      fetch('/api/open-folder', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ folderName: name })
      })
      .then(function(r) { return r.json(); })
      .then(function(d) {
        if (d.success) notify('Opened ' + name);
        else notify('Could not open folder.');
      })
      .catch(function() { notify('Error opening folder.'); });
    }

    function openMapsRoot() {
      fetch('/api/open-folder', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ isRoot: true })
      })
      .then(function() { notify('Opened maps directory.'); })
      .catch(function() { notify('Error opening directory.'); });
    }

    function reinstallPlugin() {
      fetch('/api/install-plugin', { method: 'POST' })
        .then(function(r) { return r.json(); })
        .then(function(d) {
          if (d.success) notify('Plugin installed successfully.');
          else notify('Plugin install failed.');
        })
        .catch(function() { notify('Error installing plugin.'); });
    }

    loadSettings();
    refreshData();
    setInterval(refreshData, 2000);
  </script>
</body>
</html>`;
}

module.exports = {
  getDashboardHtml
};
