const path = require('path');
const fs = require('fs');

const ROOT_DIR = path.resolve(__dirname, '..');
const MAPS_DIR = path.resolve(ROOT_DIR, 'maps');
const CONFIG_FILE = path.resolve(ROOT_DIR, 'bloxsync.config.json');

const DEFAULT_SETTINGS = {
  importModels: true,
  importModelLocations: true,
  duplicateThreshold: 5,
  ignoredModelNames: ['Tree', 'Rock', 'Grass', 'TerrainMesh', 'Fence'],
  groupDuplicates: true,
  autoFetchOnStartup: true,
  liveSync: true
};

function getSettings() {
  try {
    if (fs.existsSync(CONFIG_FILE)) {
      const data = JSON.parse(fs.readFileSync(CONFIG_FILE, 'utf8'));
      return { ...DEFAULT_SETTINGS, ...data };
    }
  } catch (err) {
    console.error('[Config] Error reading bloxsync.config.json:', err.message);
  }
  return { ...DEFAULT_SETTINGS };
}

function updateSettings(newSettings) {
  const current = getSettings();
  const merged = { ...current, ...newSettings };
  fs.writeFileSync(CONFIG_FILE, JSON.stringify(merged, null, 2), 'utf8');
  return merged;
}

module.exports = {
  PORT: process.env.BLOXSYNC_PORT ? parseInt(process.env.BLOXSYNC_PORT, 10) : 38888,
  HOST: '127.0.0.1',
  ROOT_DIR,
  MAPS_DIR,
  REGISTRY_FILE: path.join(MAPS_DIR, '_registry.json'),
  CONFIG_FILE,
  AUTO_FETCH_ON_STARTUP: true,
  WATCH_DEBOUNCE_MS: 150,
  getSettings,
  updateSettings
};
