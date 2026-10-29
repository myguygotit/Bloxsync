const http = require('http');
const path = require('path');
const fs = require('fs');
const { spawn, exec } = require('child_process');
const config = require('./config');
const { PORT, HOST, AUTO_FETCH_ON_STARTUP, getSettings, updateSettings } = config;
const mapManager = require('./mapManager');
const syncEngine = require('./syncEngine');
const fileWatcher = require('./fileWatcher');
const { getDashboardHtml } = require('./dashboard');
const { installPlugin } = require('../scripts/install-plugin');

function readRequestBody(req) {
  return new Promise((resolve, reject) => {
    let body = '';
    req.on('data', chunk => {
      body += chunk;
      if (body.length > 50 * 1024 * 1024) {
        reject(new Error('Payload too large'));
      }
    });
    req.on('end', () => {
      try {
        if (!body) return resolve({});
        const parsed = JSON.parse(body);
        resolve(parsed);
      } catch (err) {
        reject(err);
      }
    });
    req.on('error', reject);
  });
}

function sendJson(res, statusCode, data) {
  const json = JSON.stringify(data);
  res.writeHead(statusCode, {
    'Content-Type': 'application/json',
    'Content-Length': Buffer.byteLength(json),
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type, Authorization'
  });
  res.end(json);
}

function openFolderInExplorer(targetDir) {
  return new Promise((resolve, reject) => {
    if (!targetDir) {
      targetDir = config.getMapsDir();
    }
    if (!fs.existsSync(targetDir)) {
      try {
        fs.mkdirSync(targetDir, { recursive: true });
      } catch (err) {
        return reject(err);
      }
    }

    try {
      const child = spawn('explorer.exe', [targetDir], { detached: true, stdio: 'ignore' });
      child.unref();
      resolve(targetDir);
    } catch (err) {
      reject(err);
    }
  });
}

function promptBrowseFolder() {
  return new Promise((resolve, reject) => {
    const os = require('os');
    const tmpScript = path.join(os.tmpdir(), 'bloxsync_browse_' + Date.now() + '.ps1');
    const ps1 = [
      'Add-Type -AssemblyName System.Windows.Forms',
      '$f = New-Object System.Windows.Forms.FolderBrowserDialog',
      "$f.Description = 'Select where you want BloxSync to place your game maps:'",
      '$f.ShowNewFolderButton = $true',
      '$top = New-Object System.Windows.Forms.Form',
      '$top.TopMost = $true',
      '$top.WindowState = [System.Windows.Forms.FormWindowState]::Minimized',
      '$top.Show()',
      'if ($f.ShowDialog($top) -eq [System.Windows.Forms.DialogResult]::OK) {',
      '  [Console]::OutputEncoding = [System.Text.Encoding]::UTF8',
      '  Write-Output $f.SelectedPath',
      '}'
    ].join('\r\n');

    try {
      fs.writeFileSync(tmpScript, ps1, 'utf8');
    } catch (e) {
      return reject(e);
    }

    exec(
      `powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "${tmpScript}"`,
      { timeout: 120000 },
      (err, stdout) => {
        try { fs.unlinkSync(tmpScript); } catch (_) {}
        if (err && !stdout) return reject(err);
        const chosen = (stdout || '').trim();
        resolve(chosen || null);
      }
    );
  });
}

function createServer() {
  const server = http.createServer(async (req, res) => {
    // Use WHATWG URL API instead of legacy url.parse to prevent deprecation warning
    const hostHeader = req.headers.host || `${HOST}:${PORT}`;
    const parsedUrl = new URL(req.url, `http://${hostHeader}`);
    const pathname = parsedUrl.pathname;
    const searchParams = parsedUrl.searchParams;
    const method = req.method;

    if (method === 'OPTIONS') {
      res.writeHead(204, {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type, Authorization'
      });
      return res.end();
    }

    try {
      // 0. Visual Web Dashboard
      if (pathname === '/' && method === 'GET') {
        const html = getDashboardHtml();
        res.writeHead(200, {
          'Content-Type': 'text/html; charset=utf-8',
          'Content-Length': Buffer.byteLength(html),
          'Cache-Control': 'no-cache, no-store, must-revalidate',
          'Pragma': 'no-cache',
          'Expires': '0'
        });
        return res.end(html);
      }

      // 0.1 Brand Logo
      if (pathname === '/api/logo.png' && method === 'GET') {
        const logoPath = path.resolve(__dirname, '..', 'assets', 'logo.png');
        if (fs.existsSync(logoPath)) {
          const imgBuffer = fs.readFileSync(logoPath);
          res.writeHead(200, {
            'Content-Type': 'image/png',
            'Content-Length': imgBuffer.length,
            'Cache-Control': 'public, max-age=86400'
          });
          return res.end(imgBuffer);
        }
      }

      // 1. Health / Status check
      if (pathname === '/api/status' && method === 'GET') {
        const activeMap = mapManager.getActiveMap();
        return sendJson(res, 200, {
          server: 'BloxSync',
          version: '1.0.0',
          status: 'online',
          rootDir: config.getRootDir(),
          mapsDir: config.getMapsDir(),
          settings: getSettings(),
          activeMap: activeMap ? {
            placeId: activeMap.placeId,
            placeName: activeMap.placeName,
            folderName: activeMap.folderName,
            lastSyncedAt: activeMap.lastSyncedAt,
            duplicateWarnings: activeMap.duplicateWarnings || []
          } : null,
          allMapsCount: Object.keys(mapManager.getAllMaps()).length
        });
      }

      // 1.1 Settings Endpoints
      if (pathname === '/api/settings' && method === 'GET') {
        return sendJson(res, 200, {
          ...getSettings(),
          currentMapsDir: config.getMapsDir(),
          currentRootDir: config.getRootDir()
        });
      }

      if (pathname === '/api/settings' && method === 'POST') {
        const body = await readRequestBody(req);
        const updated = updateSettings(body);
        mapManager.init();
        return sendJson(res, 200, {
          success: true,
          settings: updated,
          currentMapsDir: config.getMapsDir()
        });
      }

      // 1.2 Interactive Folder Browser Dialog
      if (pathname === '/api/browse-folder' && method === 'POST') {
        try {
          const selectedPath = await promptBrowseFolder();
          if (selectedPath) {
            updateSettings({ mapsDir: selectedPath });
            mapManager.init();
            return sendJson(res, 200, {
              success: true,
              selectedPath: selectedPath,
              currentMapsDir: config.getMapsDir()
            });
          }
          return sendJson(res, 200, { success: false, cancelled: true });
        } catch (err) {
          return sendJson(res, 500, { error: err.message });
        }
      }

      // 2. Handshake from Studio
      if (pathname === '/api/handshake' && method === 'POST') {
        const body = await readRequestBody(req);
        if (!body.placeId && body.placeId !== 0) {
          return sendJson(res, 400, { error: 'Missing placeId in handshake payload' });
        }

        const resolved = mapManager.resolveMap(body);
        fileWatcher.setWatchTarget(resolved.mapDir);

        return sendJson(res, 200, {
          status: 'connected',
          isNewMap: resolved.isNewMap,
          map: resolved.mapRecord,
          folderPath: resolved.mapRecord.folderName,
          mapsDir: config.getMapsDir(),
          settings: getSettings(),
          autoFetch: AUTO_FETCH_ON_STARTUP,
          message: resolved.isNewMap
            ? `New map registered! Workspace isolated to ${resolved.mapRecord.folderName}`
            : `Connected to existing map: ${resolved.mapRecord.folderName}`
        });
      }

      // 3. Batch Import scripts & models from Studio
      if (pathname === '/api/import' && method === 'POST') {
        const body = await readRequestBody(req);
        const resolved = mapManager.resolveMap(body.map || { placeId: body.placeId, placeName: body.placeName });
        
        const importResult = syncEngine.importDataFromStudio(resolved.mapDir, {
          scripts: body.scripts || [],
          models: body.models || [],
          guis: body.guis || [],
          lighting: body.lighting || null,
          worldSettings: body.worldSettings || null
        });

        resolved.mapRecord.duplicateWarnings = importResult.duplicateWarnings;

        mapManager.recordSyncHistory(resolved.mapRecord.placeId, {
          action: body.action || 'auto_fetch_on_startup',
          scriptCount: importResult.totalProcessed,
          details: {
            imported: importResult.importedCount,
            modified: importResult.modifiedCount,
            models: importResult.importedModelsCount,
            guis: importResult.importedGuisCount,
            duplicates: importResult.duplicateWarnings.length
          }
        });

        fileWatcher.setWatchTarget(resolved.mapDir);

        console.log(`[SyncEngine] Synced ${importResult.totalProcessed} scripts, ${importResult.importedModelsCount} models into ${resolved.mapRecord.folderName}`);

        return sendJson(res, 200, {
          success: true,
          map: resolved.mapRecord,
          summary: importResult,
          duplicateWarnings: importResult.duplicateWarnings
        });
      }

      // 3.0 Rename instance in IDE when renamed in Studio
      if (pathname === '/api/rename-instance' && method === 'POST') {
        const body = await readRequestBody(req);
        if (!body.oldPath || !body.newPath || !Array.isArray(body.oldPath) || !Array.isArray(body.newPath)) {
          return sendJson(res, 400, { error: 'Missing oldPath or newPath array in rename-instance payload' });
        }

        let targetDir = null;
        if (body.map || body.placeId) {
          const resolved = mapManager.resolveMap(body.map || { placeId: body.placeId });
          targetDir = resolved.mapDir;
        }
        if (!targetDir) {
          targetDir = mapManager.getActiveMapDir();
        }

        const result = syncEngine.renameInstanceInIDE(targetDir, body.oldPath, body.newPath);
        return sendJson(res, 200, {
          success: result.success,
          oldPath: body.oldPath,
          newPath: body.newPath,
          renamedPaths: result.renamedPaths
        });
      }

      // 3.1 Delete instance in IDE when deleted in Studio
      if (pathname === '/api/delete-instance' && method === 'POST') {
        const body = await readRequestBody(req);
        if (!body.path || !Array.isArray(body.path) || body.path.length === 0) {
          return sendJson(res, 400, { error: 'Missing path array in delete-instance payload' });
        }

        let targetDir = null;
        if (body.map || body.placeId) {
          const resolved = mapManager.resolveMap(body.map || { placeId: body.placeId });
          targetDir = resolved.mapDir;
        }
        if (!targetDir) {
          targetDir = mapManager.getActiveMapDir();
        }

        const result = syncEngine.deleteInstanceFromIDE(targetDir, body.path);
        return sendJson(res, 200, {
          success: result.success,
          path: body.path,
          deletedPaths: result.deletedPaths
        });
      }

      // 3.2 Update script in IDE when edited in Studio
      if (pathname === '/api/update-script' && method === 'POST') {
        const body = await readRequestBody(req);
        if (!body.path || !Array.isArray(body.path) || body.path.length === 0) {
          return sendJson(res, 400, { error: 'Missing path array in update-script payload' });
        }

        let targetDir = null;
        if (body.map || body.placeId) {
          const resolved = mapManager.resolveMap(body.map || { placeId: body.placeId });
          targetDir = resolved.mapDir;
        }
        if (!targetDir) {
          targetDir = mapManager.getActiveMapDir();
        }

        const result = syncEngine.updateScriptFromStudio(targetDir, body);
        return sendJson(res, 200, {
          success: result.success,
          path: body.path,
          filePath: result.filePath
        });
      }

      // 4. Poll for IDE changes
      if (pathname === '/api/poll-changes' && method === 'GET') {
        const timeoutMs = parseInt(searchParams.get('timeout') || '10000', 10);
        const events = await fileWatcher.waitForEvents(timeoutMs);
        return sendJson(res, 200, {
          events: events
        });
      }

      // 5. Export IDE files to Studio
      if (pathname === '/api/export' && method === 'GET') {
        const placeId = searchParams.get('placeId');
        const registry = mapManager.getRegistry();
        const mapRecord = placeId ? registry.maps[String(placeId)] : mapManager.getActiveMap();

        if (!mapRecord) {
          return sendJson(res, 404, { error: 'No active map found' });
        }

        const mapDir = path.join(mapManager.mapsDir, mapRecord.folderName);
        const exportData = syncEngine.exportScriptsToStudio(mapDir);

        return sendJson(res, 200, {
          map: mapRecord,
          ...exportData
        });
      }

      // 6. List all maps
      if (pathname === '/api/maps' && method === 'GET') {
        return sendJson(res, 200, {
          mapsDir: config.getMapsDir(),
          activePlaceId: mapManager.getRegistry().activePlaceId,
          maps: mapManager.getAllMaps()
        });
      }

      // 7. Open Folder in Explorer
      if (pathname === '/api/open-folder' && method === 'POST') {
        const body = await readRequestBody(req);
        let targetDir = mapManager.mapsDir;
        if (!body.isRoot) {
          if (body.folderName) {
            targetDir = path.join(mapManager.mapsDir, body.folderName);
          } else {
            const active = mapManager.getActiveMap();
            if (active && active.folderName) {
              targetDir = path.join(mapManager.mapsDir, active.folderName);
            }
          }
        }

        try {
          const opened = await openFolderInExplorer(targetDir);
          return sendJson(res, 200, { success: true, path: opened });
        } catch (err) {
          console.error('[OpenFolder Error]:', err.message);
          return sendJson(res, 500, { error: err.message });
        }
      }

      // 8. Reinstall Plugin
      if (pathname === '/api/install-plugin' && method === 'POST') {
        try {
          const installedPath = installPlugin();
          return sendJson(res, 200, { success: true, path: installedPath });
        } catch (e) {
          return sendJson(res, 500, { error: e.message });
        }
      }

      return sendJson(res, 404, { error: 'Endpoint not found' });
    } catch (err) {
      console.error(`[Server] Error processing request ${pathname}:`, err);
      return sendJson(res, 500, { error: err.message });
    }
  });

  return server;
}

function startServer(port = PORT, host = HOST) {
  try {
    installPlugin();
  } catch (err) {
    console.warn('[Server] Could not auto-install plugin to Studio:', err.message);
  }

  const server = createServer();
  return new Promise((resolve, reject) => {
    server.listen(port, host, () => {
      console.log(`-----------------------------------------------------------`);
      console.log(`BloxSync Server running at http://${host}:${port}`);
      console.log(`Maps Directory: ${config.getMapsDir()}`);
      console.log(`Web Dashboard: http://${host}:${port}`);
      console.log(`Roblox Studio Plugin installed & up to date.`);
      console.log(`-----------------------------------------------------------`);
      resolve(server);
    });
    server.on('error', reject);
  });
}

module.exports = {
  createServer,
  startServer
};

if (require.main === module) {
  startServer().catch(err => {
    console.error('Failed to start BloxSync server:', err);
    process.exit(1);
  });
}
