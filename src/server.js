const http = require('http');
const url = require('url');
const path = require('path');
const { exec } = require('child_process');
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

function createServer() {
  const server = http.createServer(async (req, res) => {
    const parsedUrl = url.parse(req.url, true);
    const pathname = parsedUrl.pathname;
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
          'Content-Length': Buffer.byteLength(html)
        });
        return res.end(html);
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

      // 2. Handshake from Studio
      if (pathname === '/api/handshake' && method === 'POST') {
        const body = await readRequestBody(req);
        if (!body.placeId && body.placeId !== 0) {
          return sendJson(res, 400, { error: 'Missing placeId in handshake payload' });
        }

        const resolved = mapManager.resolveMap(body);
        fileWatcher.setWatchTarget(resolved.srcDir);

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
        
        const importResult = syncEngine.importDataFromStudio(resolved.srcDir, {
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

        fileWatcher.setWatchTarget(resolved.srcDir);

        console.log(`[SyncEngine] Synced ${importResult.totalProcessed} scripts, ${importResult.importedModelsCount} models into ${resolved.mapRecord.folderName}`);

        return sendJson(res, 200, {
          success: true,
          map: resolved.mapRecord,
          summary: importResult,
          duplicateWarnings: importResult.duplicateWarnings
        });
      }

      // 4. Poll for IDE changes
      if (pathname === '/api/poll-changes' && method === 'GET') {
        const timeoutMs = parseInt(parsedUrl.query.timeout || '10000', 10);
        const events = await fileWatcher.waitForEvents(timeoutMs);
        return sendJson(res, 200, {
          events: events
        });
      }

      // 5. Export IDE files to Studio
      if (pathname === '/api/export' && method === 'GET') {
        const placeId = parsedUrl.query.placeId;
        const registry = mapManager.getRegistry();
        const mapRecord = placeId ? registry.maps[String(placeId)] : mapManager.getActiveMap();

        if (!mapRecord) {
          return sendJson(res, 404, { error: 'No active map found' });
        }

        const srcDir = path.join(mapManager.mapsDir, mapRecord.folderName, 'src');
        const exportData = syncEngine.exportScriptsToStudio(srcDir);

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

      // 7. Open Folder
      if (pathname === '/api/open-folder' && method === 'POST') {
        const body = await readRequestBody(req);
        let targetDir = mapManager.mapsDir;
        if (!body.isRoot) {
          if (body.folderName) {
            targetDir = path.join(mapManager.mapsDir, body.folderName, 'src');
          } else {
            const active = mapManager.getActiveMap();
            if (active) {
              targetDir = path.join(mapManager.mapsDir, active.folderName, 'src');
            }
          }
        }

        exec(`explorer.exe "${targetDir}"`, (err) => {
          if (err) {
            return sendJson(res, 500, { error: err.message });
          }
          return sendJson(res, 200, { success: true, path: targetDir });
        });
        return;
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
