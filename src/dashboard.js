function getDashboardHtml() {
  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>BloxSync - Studio & IDE Bridge</title>
  <style>
    :root {
      --bg: #0f1117;
      --card-bg: #181b24;
      --card-border: #282d3d;
      --accent: #2563eb;
      --accent-hover: #1d4ed8;
      --success: #10b981;
      --warning: #f59e0b;
      --danger: #ef4444;
      --text: #f3f4f6;
      --text-muted: #9ca3af;
    }
    * { box-sizing: border-box; margin: 0; padding: 0; }
    body {
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
      background: var(--bg);
      color: var(--text);
      line-height: 1.5;
      padding: 24px;
    }
    .container {
      max-width: 1040px;
      margin: 0 auto;
    }
    header {
      display: flex;
      justify-content: space-between;
      align-items: center;
      padding-bottom: 24px;
      border-bottom: 1px solid var(--card-border);
      margin-bottom: 24px;
    }
    .logo-group {
      display: flex;
      align-items: center;
      gap: 12px;
    }
    .logo-badge {
      width: 36px;
      height: 36px;
      background: #1e293b;
      border: 1px solid var(--card-border);
      border-radius: 8px;
      display: flex;
      align-items: center;
      justify-content: center;
      font-size: 14px;
      font-weight: 700;
      color: #60a5fa;
    }
    h1 { font-size: 22px; font-weight: 700; letter-spacing: -0.5px; }
    .status-badge {
      display: inline-flex;
      align-items: center;
      gap: 8px;
      padding: 6px 14px;
      border-radius: 20px;
      font-size: 13px;
      font-weight: 600;
      background: #1e293b;
      border: 1px solid var(--card-border);
    }
    .dot {
      width: 9px;
      height: 9px;
      border-radius: 50%;
      background: var(--danger);
    }
    .dot.online {
      background: var(--success);
      box-shadow: 0 0 6px var(--success);
    }
    .warning-banner {
      background: rgba(245, 158, 11, 0.1);
      border: 1px solid var(--warning);
      border-radius: 8px;
      padding: 14px 18px;
      margin-bottom: 24px;
      display: none;
      align-items: center;
      justify-content: space-between;
    }
    .warning-text {
      color: #fbbf24;
      font-size: 14px;
    }
    .grid {
      display: grid;
      grid-template-columns: 1fr 1fr;
      gap: 20px;
      margin-bottom: 24px;
    }
    @media (max-width: 820px) {
      .grid { grid-template-columns: 1fr; }
    }
    .card {
      background: var(--card-bg);
      border: 1px solid var(--card-border);
      border-radius: 10px;
      padding: 20px;
      margin-bottom: 24px;
    }
    .card h2 {
      font-size: 14px;
      font-weight: 600;
      color: var(--text-muted);
      margin-bottom: 16px;
      text-transform: uppercase;
      letter-spacing: 0.5px;
    }
    .stat-row {
      display: flex;
      justify-content: space-between;
      margin-bottom: 10px;
      font-size: 14px;
    }
    .stat-label { color: var(--text-muted); }
    .stat-val { font-weight: 600; font-family: ui-monospace, monospace; }
    .map-title {
      font-size: 18px;
      font-weight: 700;
      color: var(--text);
      margin-bottom: 8px;
    }
    .btn {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      gap: 8px;
      padding: 8px 14px;
      font-size: 13px;
      font-weight: 600;
      border-radius: 6px;
      border: none;
      cursor: pointer;
      background: var(--accent);
      color: white;
      transition: background 0.15s ease;
      text-decoration: none;
    }
    .btn:hover { background: var(--accent-hover); }
    .btn-secondary {
      background: #272d3d;
      color: var(--text);
    }
    .btn-secondary:hover { background: #32394d; }
    .btn-warning {
      background: #d97706;
      color: white;
    }
    .btn-warning:hover { background: #b45309; }
    .button-group {
      display: flex;
      gap: 10px;
      margin-top: 16px;
      flex-wrap: wrap;
    }
    .table-container {
      overflow-x: auto;
    }
    table {
      width: 100%;
      border-collapse: collapse;
      font-size: 14px;
      text-align: left;
    }
    th {
      padding: 12px 14px;
      border-bottom: 1px solid var(--card-border);
      color: var(--text-muted);
      font-weight: 600;
      font-size: 12px;
      text-transform: uppercase;
    }
    td {
      padding: 12px 14px;
      border-bottom: 1px solid #1f2433;
    }
    tr:last-child td { border-bottom: none; }
    .history-tag {
      background: #1e293b;
      padding: 3px 8px;
      border-radius: 4px;
      font-size: 12px;
      font-family: monospace;
      color: #93c5fd;
    }
    .form-group {
      margin-bottom: 14px;
    }
    .form-label {
      display: block;
      font-size: 13px;
      font-weight: 600;
      color: var(--text);
      margin-bottom: 6px;
    }
    .form-hint {
      font-size: 12px;
      color: var(--text-muted);
      margin-top: 3px;
    }
    .input-row {
      display: flex;
      gap: 8px;
    }
    .form-input {
      flex: 1;
      background: #12141c;
      border: 1px solid var(--card-border);
      border-radius: 6px;
      padding: 8px 12px;
      color: white;
      font-size: 13px;
    }
    .form-check {
      display: flex;
      align-items: center;
      gap: 10px;
      margin-bottom: 12px;
      cursor: pointer;
      font-size: 13px;
    }
    .toast {
      position: fixed;
      bottom: 24px;
      right: 24px;
      background: #1e293b;
      border: 1px solid var(--accent);
      color: white;
      padding: 12px 20px;
      border-radius: 8px;
      font-size: 13px;
      display: none;
      box-shadow: 0 4px 16px rgba(0,0,0,0.6);
      z-index: 1000;
    }
  </style>
</head>
<body>
  <div class="container">
    <header>
      <div class="logo-group">
        <div class="logo-badge">BS</div>
        <div>
          <h1>BloxSync</h1>
          <p style="font-size: 13px; color: var(--text-muted);">Roblox Studio & IDE Bridge</p>
        </div>
      </div>
      <div class="status-badge">
        <div class="dot online" id="statusDot"></div>
        <span id="statusText">Active</span>
      </div>
    </header>

    <div class="warning-banner" id="warningBanner">
      <div class="warning-text" id="warningBannerText">
        <strong>Notice:</strong> High frequency duplicate models detected.
      </div>
      <div id="warningActions" style="display: flex; gap: 8px;"></div>
    </div>

    <div class="grid">
      <div class="card">
        <h2>Active Map</h2>
        <div id="activeMapContainer">
          <div class="map-title" id="activeMapTitle">Waiting for Roblox Studio...</div>
          <div class="stat-row">
            <span class="stat-label">Place ID</span>
            <span class="stat-val" id="activePlaceId">-</span>
          </div>
          <div class="stat-row">
            <span class="stat-label">Directory</span>
            <span class="stat-val" id="activeFolder">-</span>
          </div>
          <div class="stat-row">
            <span class="stat-label">Last Synced</span>
            <span class="stat-val" id="activeLastSynced">Never</span>
          </div>
          <div class="button-group">
            <button class="btn" onclick="openActiveFolder()">Open Active Map Folder</button>
            <button class="btn btn-secondary" onclick="openMapsRoot()">View All Maps</button>
          </div>
        </div>
      </div>

      <div class="card">
        <h2>Quick Actions</h2>
        <p style="font-size: 13px; color: var(--text-muted); margin-bottom: 14px;">
          BloxSync automatically tracks map changes and synchronizes scripts, GUIs, and model locations on startup.
        </p>
        <div class="button-group">
          <button class="btn btn-secondary" onclick="reinstallPlugin()">Reinstall Studio Plugin</button>
          <button class="btn btn-secondary" onclick="refreshData()">Refresh Status</button>
        </div>
        <div style="margin-top: 18px; padding: 12px; background: #13151f; border-radius: 6px; border-left: 3px solid var(--accent); font-size: 12px; color: #cbd5e1;">
          Open any place in Roblox Studio to start auto-synchronization.
        </div>
      </div>
    </div>

    <div class="card">
      <h2>Storage Location & Settings</h2>
      <div style="display: grid; grid-template-columns: 1fr 1fr; gap: 24px;">
        <div>
          <div class="form-group">
            <label class="form-label">Maps Storage Directory</label>
            <div class="input-row">
              <input type="text" class="form-input" id="inputMapsDir" value="./maps">
              <button class="btn btn-secondary" style="white-space:nowrap;" onclick="browseFolder()">Browse...</button>
            </div>
            <div class="form-hint" style="margin-top:4px;">
              Active: <code id="activeMapsDirDisplay" style="color:#93c5fd;">...</code>
            </div>
          </div>

          <label class="form-check">
            <input type="checkbox" id="checkImportModels" checked>
            <span><strong>Import Model Folders</strong> (Create directories for Workspace models)</span>
          </label>
          <label class="form-check">
            <input type="checkbox" id="checkImportLocations" checked>
            <span><strong>Import Spatial Locations</strong> (Save <code>model.json</code> with Position & CFrame)</span>
          </label>
          <label class="form-check">
            <input type="checkbox" id="checkGroupDuplicates" checked>
            <span><strong>Group Duplicates</strong> into <code>_duplicates_catalog.json</code></span>
          </label>
        </div>

        <div>
          <div class="form-group">
            <label class="form-label">Duplicate Model Threshold</label>
            <input type="number" class="form-input" id="inputThreshold" value="5" min="2" max="1000">
            <div class="form-hint">Number of duplicates before grouping occurs.</div>
          </div>

          <div class="form-group">
            <label class="form-label">Ignored Model Names</label>
            <input type="text" class="form-input" id="inputIgnoredNames" value="Tree, Rock, Grass, TerrainMesh, Fence">
            <div class="form-hint">Comma-separated names to group into catalog.</div>
          </div>

          <button class="btn" style="margin-top: 6px;" onclick="saveSettings()">Save Settings</button>
        </div>
      </div>
    </div>

    <div class="card">
      <h2>Registered Maps</h2>
      <div class="table-container">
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
          <tbody id="mapsTableBody">
            <tr><td colspan="5" style="text-align:center; color: var(--text-muted);">Loading maps...</td></tr>
          </tbody>
        </table>
      </div>
    </div>
  </div>

  <div class="toast" id="toastMsg"></div>

  <script>
    function showToast(msg) {
      const t = document.getElementById('toastMsg');
      t.innerText = msg;
      t.style.display = 'block';
      setTimeout(() => { t.style.display = 'none'; }, 3000);
    }

    async function browseFolder() {
      showToast('Opening folder browser...');
      try {
        const res = await fetch('/api/browse-folder', { method: 'POST' });
        const data = await res.json();
        if (data.success && data.selectedPath) {
          document.getElementById('inputMapsDir').value = data.selectedPath;
          document.getElementById('activeMapsDirDisplay').innerText = data.selectedPath;
          showToast('Updated storage location: ' + data.selectedPath);
          refreshData();
        } else if (data.cancelled) {
          showToast('Folder selection cancelled.');
        }
      } catch (e) {
        showToast('Could not open folder picker.');
      }
    }

    async function loadSettings() {
      try {
        const res = await fetch('/api/settings');
        const settings = await res.json();
        document.getElementById('inputMapsDir').value = settings.mapsDir || './maps';
        document.getElementById('activeMapsDirDisplay').innerText = settings.currentMapsDir || settings.mapsDir || './maps';
        document.getElementById('checkImportModels').checked = !!settings.importModels;
        document.getElementById('checkImportLocations').checked = !!settings.importModelLocations;
        document.getElementById('checkGroupDuplicates').checked = !!settings.groupDuplicates;
        document.getElementById('inputThreshold').value = settings.duplicateThreshold || 5;
        document.getElementById('inputIgnoredNames').value = (settings.ignoredModelNames || []).join(', ');
      } catch (err) {
        console.error('Failed to load settings', err);
      }
    }

    async function saveSettings() {
      const ignoredArr = document.getElementById('inputIgnoredNames').value
        .split(',')
        .map(s => s.trim())
        .filter(Boolean);

      const payload = {
        mapsDir: document.getElementById('inputMapsDir').value.trim() || './maps',
        importModels: document.getElementById('checkImportModels').checked,
        importModelLocations: document.getElementById('checkImportLocations').checked,
        groupDuplicates: document.getElementById('checkGroupDuplicates').checked,
        duplicateThreshold: parseInt(document.getElementById('inputThreshold').value, 10) || 5,
        ignoredModelNames: ignoredArr
      };

      try {
        const res = await fetch('/api/settings', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(payload)
        });
        const data = await res.json();
        if (data.success) {
          document.getElementById('activeMapsDirDisplay').innerText = data.currentMapsDir || payload.mapsDir;
          showToast('Settings saved successfully.');
          refreshData();
        }
      } catch (err) {
        showToast('Failed to save settings.');
      }
    }

    function addIgnoredModel(name) {
      const input = document.getElementById('inputIgnoredNames');
      const current = input.value.split(',').map(s => s.trim()).filter(Boolean);
      if (!current.includes(name)) {
        current.push(name);
        input.value = current.join(', ');
        saveSettings();
        showToast('Added ' + name + ' to ignored models list.');
      }
    }

    async function refreshData() {
      try {
        const res = await fetch('/api/status');
        const data = await res.json();
        
        if (data.mapsDir) {
          document.getElementById('activeMapsDirDisplay').innerText = data.mapsDir;
        }

        const active = data.activeMap;
        if (active) {
          document.getElementById('activeMapTitle').innerText = active.placeName || 'Unnamed Place';
          document.getElementById('activePlaceId').innerText = active.placeId;
          document.getElementById('activeFolder').innerText = active.folderName;
          document.getElementById('activeLastSynced').innerText = active.lastSyncedAt ? new Date(active.lastSyncedAt).toLocaleTimeString() : 'Never';

          const banner = document.getElementById('warningBanner');
          const bannerText = document.getElementById('warningBannerText');
          const bannerActions = document.getElementById('warningActions');

          if (active.duplicateWarnings && active.duplicateWarnings.length > 0) {
            banner.style.display = 'flex';
            let warnMsg = '<strong>Notice:</strong> High frequency models detected: ';
            let actionBtns = '';

            active.duplicateWarnings.forEach(w => {
              warnMsg += \`\${escapeHtml(w.name)} (\${w.count}x) \`;
              actionBtns += \`<button class="btn btn-warning" style="font-size:11px; padding:3px 8px;" onclick="addIgnoredModel('\${escapeHtml(w.name)}')">Ignore \${escapeHtml(w.name)}</button>\`;
            });

            bannerText.innerHTML = warnMsg;
            bannerActions.innerHTML = actionBtns;
          } else {
            banner.style.display = 'none';
          }
        } else {
          document.getElementById('activeMapTitle').innerText = 'Waiting for Roblox Studio...';
          document.getElementById('activePlaceId').innerText = '-';
          document.getElementById('activeFolder').innerText = '-';
          document.getElementById('activeLastSynced').innerText = 'Never';
          document.getElementById('warningBanner').style.display = 'none';
        }

        const mapsRes = await fetch('/api/maps');
        const mapsData = await mapsRes.json();
        renderMaps(mapsData.maps || {});
      } catch (err) {
        document.getElementById('statusDot').className = 'dot';
        document.getElementById('statusText').innerText = 'Offline';
      }
    }

    function renderMaps(maps) {
      const tbody = document.getElementById('mapsTableBody');
      const keys = Object.keys(maps);
      if (keys.length === 0) {
        tbody.innerHTML = '<tr><td colspan="5" style="text-align:center; color: var(--text-muted); padding: 24px;">No maps detected yet. Open a place in Roblox Studio.</td></tr>';
        return;
      }

      let html = '';
      for (const id of keys) {
        const m = maps[id];
        const lastSync = m.lastSyncedAt ? new Date(m.lastSyncedAt).toLocaleString() : 'Never';
        html += \`
          <tr>
            <td><strong>\${escapeHtml(m.placeName)}</strong></td>
            <td><span class="history-tag">\${m.placeId}</span></td>
            <td><code style="font-size:12px; color:#93c5fd;">\${escapeHtml(m.folderName)}</code></td>
            <td style="font-size:12px; color:var(--text-muted);">\${lastSync}</td>
            <td>
              <button class="btn btn-secondary" style="padding:4px 10px; font-size:12px;" onclick="openFolderByName('\${escapeHtml(m.folderName)}')">Open</button>
            </td>
          </tr>
        \`;
      }
      tbody.innerHTML = html;
    }

    function escapeHtml(str) {
      if (!str) return '';
      return String(str).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
    }

    async function openActiveFolder() {
      try {
        const res = await fetch('/api/open-folder', { method: 'POST' });
        const data = await res.json();
        if (data.success) {
          showToast('Folder opened in Explorer.');
        } else {
          showToast('Failed to open folder.');
        }
      } catch (e) {
        showToast('Error opening folder.');
      }
    }

    async function openFolderByName(name) {
      try {
        const res = await fetch('/api/open-folder', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ folderName: name })
        });
        const data = await res.json();
        if (data.success) {
          showToast('Opened ' + name);
        } else {
          showToast('Failed to open folder.');
        }
      } catch (e) {
        showToast('Error opening folder.');
      }
    }

    async function openMapsRoot() {
      try {
        await fetch('/api/open-folder', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ isRoot: true })
        });
        showToast('Opened maps directory.');
      } catch (e) {
        showToast('Error opening directory.');
      }
    }

    async function reinstallPlugin() {
      try {
        const res = await fetch('/api/install-plugin', { method: 'POST' });
        const data = await res.json();
        if (data.success) {
          showToast('Plugin installed successfully.');
        } else {
          showToast('Plugin install failed.');
        }
      } catch (e) {
        showToast('Error installing plugin.');
      }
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
