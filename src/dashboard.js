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
            <img class="brand-logo" src="data:image/png;base64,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" alt="Logo" onerror="this.style.display='none'">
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

