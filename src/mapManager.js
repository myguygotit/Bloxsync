const path = require('path');
const fs = require('fs');
const config = require('./config');
const { sanitizeName, ensureDirSync, readJsonSync, writeJsonSync } = require('./utils');

class MapManager {
  constructor() {
    this.activeMap = null;
    this.init();
  }

  get mapsDir() {
    return config.getMapsDir();
  }

  get registryFile() {
    return config.getRegistryFile();
  }

  init() {
    ensureDirSync(this.mapsDir);
    if (!fs.existsSync(this.registryFile)) {
      writeJsonSync(this.registryFile, {
        version: 1,
        activePlaceId: null,
        maps: {}
      });
    }
  }

  getRegistry() {
    this.init();
    return readJsonSync(this.registryFile, {
      version: 1,
      activePlaceId: null,
      maps: {}
    });
  }

  saveRegistry(registry) {
    this.init();
    writeJsonSync(this.registryFile, registry);
  }

  /**
   * Resolves or creates a dedicated workspace directory for the incoming Roblox Studio map.
   */
  resolveMap(mapData) {
    this.init();
    const registry = this.getRegistry();
    const rawPlaceId = mapData.placeId != null ? String(mapData.placeId) : '0';
    const placeName = (mapData.placeName && mapData.placeName.trim()) || 'Roblox_Place';
    const universeId = mapData.universeId != null ? String(mapData.universeId) : '0';
    const placeVersion = mapData.placeVersion || 0;

    let mapRecord = registry.maps[rawPlaceId];
    let isNewMap = false;

    if (mapRecord) {
      const mapFolderPath = path.join(this.mapsDir, mapRecord.folderName);
      if (!fs.existsSync(mapFolderPath)) {
        ensureDirSync(path.join(mapFolderPath, 'src'));
      }
      
      mapRecord.lastDetectedAt = new Date().toISOString();
      if (placeName && placeName !== 'Roblox_Place' && mapRecord.placeName !== placeName) {
        mapRecord.placeName = placeName;
      }
      mapRecord.placeVersion = placeVersion;
      mapRecord.universeId = universeId;

      this.activeMap = mapRecord;
      registry.activePlaceId = rawPlaceId;
      registry.maps[rawPlaceId] = mapRecord;
      this.saveRegistry(registry);

      console.log(`[MapManager] Recognized map: "${mapRecord.placeName}" (PlaceId: ${rawPlaceId})`);
      console.log(`[MapManager] Directory: ${path.join(this.mapsDir, mapRecord.folderName)}`);
    } else {
      isNewMap = true;
      const cleanName = sanitizeName(placeName);
      let folderName = rawPlaceId !== '0' ? `${cleanName}__${rawPlaceId}` : `${cleanName}__local_${Date.now()}`;
      
      let targetPath = path.join(this.mapsDir, folderName);
      let counter = 1;
      while (fs.existsSync(targetPath)) {
        folderName = `${cleanName}__${rawPlaceId}_${counter++}`;
        targetPath = path.join(this.mapsDir, folderName);
      }

      ensureDirSync(path.join(targetPath, 'src'));

      const now = new Date().toISOString();
      mapRecord = {
        placeId: rawPlaceId,
        universeId: universeId,
        placeName: placeName,
        placeVersion: placeVersion,
        folderName: folderName,
        createdAt: now,
        lastDetectedAt: now,
        lastSyncedAt: null,
        syncCount: 0,
        history: [
          {
            timestamp: now,
            action: 'map_detected_and_registered',
            placeName: placeName,
            placeId: rawPlaceId,
            universeId: universeId
          }
        ]
      };

      const mapInfoPath = path.join(targetPath, 'map_info.json');
      writeJsonSync(mapInfoPath, mapRecord);

      registry.maps[rawPlaceId] = mapRecord;
      registry.activePlaceId = rawPlaceId;
      this.saveRegistry(registry);
      this.activeMap = mapRecord;

      console.log(`[MapManager] New map detected: "${placeName}" (PlaceId: ${rawPlaceId})`);
      console.log(`[MapManager] Assigned directory: ${path.join(this.mapsDir, folderName)}`);
    }

    return {
      mapRecord,
      isNewMap,
      mapDir: path.join(this.mapsDir, mapRecord.folderName),
      srcDir: path.join(this.mapsDir, mapRecord.folderName, 'src')
    };
  }

  recordSyncHistory(placeId, summary) {
    this.init();
    const registry = this.getRegistry();
    const idKey = String(placeId);
    const mapRecord = registry.maps[idKey];
    if (!mapRecord) return;

    const now = new Date().toISOString();
    mapRecord.lastSyncedAt = now;
    mapRecord.syncCount = (mapRecord.syncCount || 0) + 1;

    const historyEntry = {
      timestamp: now,
      action: summary.action || 'sync',
      scriptCount: summary.scriptCount || 0,
      details: summary.details || {}
    };

    if (!Array.isArray(mapRecord.history)) {
      mapRecord.history = [];
    }
    mapRecord.history.unshift(historyEntry);
    if (mapRecord.history.length > 100) {
      mapRecord.history.pop();
    }

    const mapInfoPath = path.join(this.mapsDir, mapRecord.folderName, 'map_info.json');
    writeJsonSync(mapInfoPath, mapRecord);

    registry.maps[idKey] = mapRecord;
    this.saveRegistry(registry);
  }

  getActiveMap() {
    return this.activeMap;
  }

  getAllMaps() {
    return this.getRegistry().maps;
  }
}

module.exports = new MapManager();
