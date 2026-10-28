function getDashboardHtml() {
  return `<!DOCTYPE html>
<html>
<head>
  <meta http-equiv="X-UA-Compatible" content="IE=edge,chrome=1">
  <meta charset="utf-8">
  <title>BloxSync - Studio & IDE Bridge</title>
  <style>
    html, body {
      background-color: #0b0d13;
      color: #e2e8f0;
      font-family: 'Segoe UI', -apple-system, BlinkMacSystemFont, Roboto, Arial, sans-serif;
      margin: 0;
      padding: 0;
      font-size: 13px;
      line-height: 1.5;
    }
    * {
      box-sizing: border-box;
    }
    .app-container {
      max-width: 960px;
      margin: 0 auto;
      padding: 24px 20px 40px 20px;
    }

    /* Top Navigation Bar */
    .header-bar {
      display: table;
      width: 100%;
      padding-bottom: 20px;
      border-bottom: 1px solid #1a202c;
      margin-bottom: 24px;
    }
    .header-left {
      display: table-cell;
      vertical-align: middle;
    }
    .header-right {
      display: table-cell;
      vertical-align: middle;
      text-align: right;
    }
    .brand-wrap {
      display: table;
    }
    .brand-logo-cell {
      display: table-cell;
      vertical-align: middle;
      padding-right: 14px;
    }
    .brand-logo {
      width: 44px;
      height: 44px;
      border-radius: 50%;
      border: 2px solid #ef4444;
      box-shadow: 0 0 16px rgba(239, 68, 68, 0.35);
      display: block;
    }
    .brand-text-cell {
      display: table-cell;
      vertical-align: middle;
    }
    .brand-title {
      font-size: 21px;
      font-weight: 700;
      color: #ffffff;
      letter-spacing: -0.3px;
      line-height: 1.1;
    }
    .brand-subtitle {
      font-size: 12px;
      color: #94a3b8;
      margin-top: 3px;
    }

    /* Status Capsule */
    .status-capsule {
      display: inline-block;
      padding: 5px 14px;
      border-radius: 20px;
      font-size: 12px;
      font-weight: 600;
      background: #111827;
      border: 1px solid #1f2937;
      color: #10b981;
    }
    .status-dot {
      display: inline-block;
      width: 8px;
      height: 8px;
      border-radius: 50%;
      background: #10b981;
      margin-right: 6px;
      vertical-align: middle;
      box-shadow: 0 0 8px #10b981;
    }

    /* Cards */
    .card {
      background-color: #121620;
      border: 1px solid #1e2638;
      border-radius: 12px;
      padding: 22px;
      margin-bottom: 20px;
      box-shadow: 0 4px 20px rgba(0, 0, 0, 0.4);
    }
    .card-title {
      font-size: 11px;
      font-weight: 700;
      text-transform: uppercase;
      letter-spacing: 1px;
      color: #ef4444;
      margin-bottom: 14px;
    }

    /* Active Place Hero */
    .hero-card {
      background: #131722;
      border: 1px solid #232c3f;
      border-radius: 12px;
      padding: 24px;
      margin-bottom: 20px;
      box-shadow: 0 4px 24px rgba(0, 0, 0, 0.45);
    }
    .hero-place-name {
      font-size: 20px;
      font-weight: 700;
      color: #ffffff;
      margin-bottom: 16px;
      letter-spacing: -0.2px;
    }

    /* Metadata Table */
    .meta-table {
      display: table;
      width: 100%;
      margin-bottom: 20px;
      border-spacing: 12px 0;
      margin-left: -12px;
    }
    .meta-box {
      display: table-cell;
      background: #0d1017;
      border: 1px solid #1c2436;
      border-radius: 8px;
      padding: 10px 14px;
      vertical-align: middle;
    }
    .meta-k {
      font-size: 11px;
      color: #64748b;
      text-transform: uppercase;
      font-weight: 600;
      letter-spacing: 0.5px;
      margin-bottom: 3px;
    }
    .meta-v {
      font-size: 13px;
      font-weight: 600;
      color: #f1f5f9;
      font-family: Consolas, 'Segoe UI', monospace;
    }

    /* Buttons */
    .btn {
      display: inline-block;
      padding: 9px 18px;
      font-size: 13px;
      font-weight: 600;
      border-radius: 7px;
      border: none;
      cursor: pointer;
      text-decoration: none;
      text-align: center;
      outline: none;
      vertical-align: middle;
      font-family: inherit;
    }
    .btn-red {
      background-color: #dc2626;
      border: 1px solid #ef4444;
      color: #ffffff;
      box-shadow: 0 2px 10px rgba(220, 38, 38, 0.35);
    }
    .btn-red:hover {
      background-color: #b91c1c;
    }
    .btn-dark {
      background-color: #1a2233;
      border: 1px solid #2a3752;
      color: #e2e8f0;
      margin-left: 8px;
    }
    .btn-dark:hover {
      background-color: #243048;
    }
    .btn-small {
      padding: 4px 12px;
      font-size: 12px;
      border-radius: 5px;
    }

    /* Forms & Inputs */
    .form-group {
      margin-bottom: 16px;
    }
    .form-label {
      font-size: 12px;
      font-weight: 600;
      color: #cbd5e1;
      margin-bottom: 6px;
      display: block;
    }
    .form-input {
      width: 100%;
      background-color: #0b0e14;
      border: 1px solid #232c3f;
      border-radius: 7px;
      padding: 9px 12px;
      color: #ffffff;
      font-size: 13px;
      outline: none;
      font-family: inherit;
    }
    .form-input:focus {
      border-color: #ef4444;
    }
    .form-tip {
      font-size: 11px;
      color: #64748b;
      margin-top: 5px;
    }

    /* Layout Split */
    .layout-split {
      display: table;
      width: 100%;
      table-layout: fixed;
    }
    .layout-col-left {
      display: table-cell;
      width: 50%;
      vertical-align: top;
      padding-right: 15px;
    }
    .layout-col-right {
      display: table-cell;
      width: 50%;
      vertical-align: top;
      padding-left: 15px;
    }

    /* Checkbox list */
    .checkbox-row {
      margin-bottom: 12px;
    }
    .checkbox-label {
      display: block;
      cursor: pointer;
      font-size: 13px;
      color: #cbd5e1;
    }
    .checkbox-label input {
      margin-right: 8px;
      vertical-align: middle;
    }

    /* Tables */
    .history-table {
      width: 100%;
      border-collapse: collapse;
      font-size: 13px;
      text-align: left;
    }
    .history-table th {
      padding: 10px 12px;
      border-bottom: 1px solid #1f2738;
      color: #64748b;
      font-size: 11px;
      font-weight: 700;
      text-transform: uppercase;
      letter-spacing: 0.5px;
    }
    .history-table td {
      padding: 12px;
      border-bottom: 1px solid #161c28;
      color: #cbd5e1;
      vertical-align: middle;
    }
    .history-table tr:last-child td {
      border-bottom: none;
    }
    .badge {
      display: inline-block;
      background: #0d1017;
      border: 1px solid #232c3f;
      padding: 2px 8px;
      border-radius: 4px;
      font-family: Consolas, monospace;
      color: #f87171;
      font-size: 12px;
    }

    /* Toast Notification */
    .toast-box {
      position: fixed;
      bottom: 24px;
      right: 24px;
      background: #161c29;
      border: 1px solid #ef4444;
      color: #ffffff;
      padding: 12px 20px;
      border-radius: 8px;
      font-size: 13px;
      font-weight: 600;
      display: none;
      box-shadow: 0 6px 20px rgba(0, 0, 0, 0.7);
      z-index: 9999;
    }
  </style>
</head>
<body>
  <div class="app-container">
    
    <!-- Top Header Bar -->
    <div class="header-bar">
      <div class="header-left">
        <div class="brand-wrap">
          <div class="brand-logo-cell">
            <img class="brand-logo" src="/api/logo.png" alt="Logo" onerror="this.style.display='none'">
          </div>
          <div class="brand-text-cell">
            <div class="brand-title">BloxSync</div>
            <div class="brand-subtitle">Roblox Studio Synchronization Bridge</div>
          </div>
        </div>
      </div>
      <div class="header-right">
        <div class="status-capsule">
          <span class="status-dot"></span>
          <span id="txtStatus">Ready</span>
        </div>
      </div>
    </div>

    <!-- Active Map Hero -->
    <div class="hero-card">
      <div class="card-title">Current Active Place</div>
      <div class="hero-place-name" id="lblPlaceName">Waiting for Roblox Studio...</div>

      <div class="meta-table">
        <div class="meta-box">
          <div class="meta-k">Place ID</div>
          <div class="meta-v" id="lblPlaceId">-</div>
        </div>
        <div class="meta-box">
          <div class="meta-k">Active Folder</div>
          <div class="meta-v" id="lblFolderName">-</div>
        </div>
        <div class="meta-box">
          <div class="meta-k">Last Synced</div>
          <div class="meta-v" id="lblLastSynced">Never</div>
        </div>
      </div>

      <div>
        <button class="btn btn-red" onclick="openActiveFolder()">Open Map Folder</button>
        <button class="btn btn-dark" onclick="openMapsRoot()">View All Maps</button>
        <button class="btn btn-dark" onclick="reinstallPlugin()">Reinstall Studio Plugin</button>
      </div>
    </div>

    <!-- Storage Directory & Settings -->
    <div class="card">
      <div class="card-title">Storage Directory & Configuration</div>

      <div class="layout-split">
        <!-- Left Column -->
        <div class="layout-col-left">
          <div class="form-group">
            <label class="form-label">Maps Output Directory</label>
            <div style="display: table; width: 100%;">
              <div style="display: table-cell; vertical-align: middle;">
                <input type="text" class="form-input" id="txtMapsDir" value="./maps">
              </div>
              <div style="display: table-cell; width: 100px; padding-left: 10px; vertical-align: middle;">
                <button class="btn btn-red" onclick="browseFolder()" style="width: 100%; padding: 9px 0;">Browse...</button>
              </div>
            </div>
            <div class="form-tip">Active target: <span id="lblActiveMapsDir" style="color: #ef4444; font-family: Consolas, monospace; font-weight: 600;">...</span></div>
          </div>

          <div class="checkbox-row">
            <label class="checkbox-label">
              <input type="checkbox" id="chkModels" checked>
              <span>Import 3D Model folders in Workspace</span>
            </label>
          </div>
          <div class="checkbox-row">
            <label class="checkbox-label">
              <input type="checkbox" id="chkLocations" checked>
              <span>Save Spatial Coordinates (<code>model.json</code> with CFrame)</span>
            </label>
          </div>
          <div class="checkbox-row">
            <label class="checkbox-label">
              <input type="checkbox" id="chkDuplicates" checked>
              <span>Group Duplicates into <code>_duplicates_catalog.json</code></span>
            </label>
          </div>
        </div>

        <!-- Right Column -->
        <div class="layout-col-right">
          <div class="form-group">
            <label class="form-label">Duplicate Model Threshold</label>
            <input type="number" class="form-input" id="numThreshold" value="5" min="2" max="1000">
            <div class="form-tip">Count before duplicate models are grouped into catalog.</div>
          </div>

          <div class="form-group">
            <label class="form-label">Ignored Model Names</label>
            <input type="text" class="form-input" id="txtIgnoredNames" value="Tree, Rock, Grass, TerrainMesh, Fence">
            <div class="form-tip">Comma-separated names to group into catalog.</div>
          </div>

          <div style="margin-top: 20px;">
            <button class="btn btn-red" onclick="saveSettings()">Save Configuration</button>
          </div>
        </div>
      </div>
    </div>

    <!-- Registered Maps History -->
    <div class="card">
      <div class="card-title">Registered Places History</div>
      <table class="history-table">
        <thead>
          <tr>
            <th>Map Name</th>
            <th>Place ID</th>
            <th>Folder Name</th>
            <th>Last Synced</th>
            <th>Action</th>
          </tr>
        </thead>
        <tbody id="tblMapsBody">
          <tr><td colspan="5" style="text-align: center; padding: 20px; color: #64748b;">Loading registered places...</td></tr>
        </tbody>
      </table>
    </div>

  </div>

  <div class="toast-box" id="toast"></div>

  <script>
    // Robust XMLHttpRequest helper compatible with IE11 and all browsers
    function apiCall(method, url, data, callback) {
      try {
        var xhr = new XMLHttpRequest();
        xhr.open(method, url, true);
        xhr.setRequestHeader('Content-Type', 'application/json');
        xhr.onreadystatechange = function() {
          if (xhr.readyState === 4) {
            var parsed = null;
            try {
              if (xhr.responseText) {
                parsed = JSON.parse(xhr.responseText);
              }
            } catch (e) {}
            if (callback) {
              callback(parsed, xhr.status);
            }
          }
        };
        xhr.send(data ? JSON.stringify(data) : null);
      } catch (err) {
        if (callback) callback(null, 500);
      }
    }

    function showToast(msg) {
      var t = document.getElementById('toast');
      t.innerText = msg;
      t.style.display = 'block';
      setTimeout(function() {
        t.style.display = 'none';
      }, 3500);
    }

    function browseFolder() {
      showToast('Opening folder browser dialog...');
      apiCall('POST', '/api/browse-folder', {}, function(data, status) {
        if (data && data.success && data.selectedPath) {
          document.getElementById('txtMapsDir').value = data.selectedPath;
          document.getElementById('lblActiveMapsDir').innerText = data.selectedPath;
          showToast('Storage folder updated: ' + data.selectedPath);
          refreshData();
        } else if (data && data.cancelled) {
          showToast('Folder selection cancelled.');
        } else {
          showToast('Failed to select folder.');
        }
      });
    }

    function loadSettings() {
      apiCall('GET', '/api/settings', null, function(s) {
        if (!s) return;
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
      var raw = document.getElementById('txtIgnoredNames').value;
      var list = raw.split(',');
      var cleaned = [];
      for (var i = 0; i < list.length; i++) {
        var item = list[i].replace(/^\\s+|\\s+$/g, '');
        if (item.length > 0) cleaned.push(item);
      }

      var payload = {
        mapsDir: document.getElementById('txtMapsDir').value.replace(/^\\s+|\\s+$/g, '') || './maps',
        importModels: document.getElementById('chkModels').checked,
        importModelLocations: document.getElementById('chkLocations').checked,
        groupDuplicates: document.getElementById('chkDuplicates').checked,
        duplicateThreshold: parseInt(document.getElementById('numThreshold').value, 10) || 5,
        ignoredModelNames: cleaned
      };

      apiCall('POST', '/api/settings', payload, function(data) {
        if (data && data.success) {
          document.getElementById('lblActiveMapsDir').innerText = data.currentMapsDir || payload.mapsDir;
          showToast('Configuration saved successfully.');
          refreshData();
        } else {
          showToast('Failed to save configuration.');
        }
      });
    }

    function refreshData() {
      apiCall('GET', '/api/status', null, function(data) {
        if (!data) {
          document.getElementById('txtStatus').innerText = 'Offline';
          return;
        }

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
      });

      apiCall('GET', '/api/maps', null, function(data) {
        if (data && data.maps) {
          renderMaps(data.maps);
        }
      });
    }

    function renderMaps(maps) {
      var tbody = document.getElementById('tblMapsBody');
      var keys = [];
      for (var k in maps) {
        if (maps.hasOwnProperty(k)) keys.push(k);
      }

      if (keys.length === 0) {
        tbody.innerHTML = '<tr><td colspan="5" style="text-align: center; padding: 20px; color: #64748b;">No maps registered yet. Open a place in Roblox Studio.</td></tr>';
        return;
      }

      var html = '';
      for (var i = 0; i < keys.length; i++) {
        var id = keys[i];
        var m = maps[id];
        var last = m.lastSyncedAt ? new Date(m.lastSyncedAt).toLocaleString() : 'Never';
        html += '<tr>' +
          '<td><strong style="color: #ffffff;">' + escapeHtml(m.placeName) + '</strong></td>' +
          '<td><span class="badge">' + m.placeId + '</span></td>' +
          '<td><code style="color: #fca5a5; font-family: Consolas, monospace;">' + escapeHtml(m.folderName) + '</code></td>' +
          '<td style="color: #94a3b8; font-size: 12px;">' + last + '</td>' +
          '<td><button class="btn btn-dark btn-small" onclick="openFolderByName(\\'' + escapeHtml(m.folderName) + '\\')">Open</button></td>' +
        '</tr>';
      }
      tbody.innerHTML = html;
    }

    function escapeHtml(str) {
      if (!str) return '';
      return String(str).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
    }

    function openActiveFolder() {
      apiCall('POST', '/api/open-folder', {}, function(d) {
        if (d && d.success) showToast('Opened active map folder in Explorer.');
        else showToast('Could not open map folder.');
      });
    }

    function openFolderByName(name) {
      apiCall('POST', '/api/open-folder', { folderName: name }, function(d) {
        if (d && d.success) showToast('Opened ' + name);
        else showToast('Could not open folder.');
      });
    }

    function openMapsRoot() {
      apiCall('POST', '/api/open-folder', { isRoot: true }, function(d) {
        if (d && d.success) showToast('Opened maps directory.');
        else showToast('Could not open maps directory.');
      });
    }

    function reinstallPlugin() {
      apiCall('POST', '/api/install-plugin', {}, function(d) {
        if (d && d.success) showToast('Roblox Studio plugin reinstalled successfully.');
        else showToast('Plugin reinstallation failed.');
      });
    }

    // Initial boot
    loadSettings();
    refreshData();
    setInterval(refreshData, 2500);
  </script>
</body>
</html>`;
}

module.exports = {
  getDashboardHtml
};
