const path = require('path');
const fs = require('fs');

// Default package location (where bloxsync source code resides)
const PACKAGE_DIR = path.resolve(__dirname, '..');

// Active working directory (where the user runs the command, or passed via CLI / config)
let currentRootDir = process.env.BLOXSYNC_DIR ? path.resolve(process.env.BLOXSYNC_DIR) : process.cwd();
let customMapsDir = process.env.BLOXSYNC_MAPS_DIR ? path.resolve(process.env.BLOXSYNC_MAPS_DIR) : null;

const DEFAULT_SETTINGS = {
  mapsDir: './maps',
  importModels: true,
  importModelLocations: true,
  duplicateThreshold: 5,
  ignoredModelNames: ['Tree', 'Rock', 'Grass', 'TerrainMesh', 'Fence'],
  groupDuplicates: true,
  autoFetchOnStartup: true,
  liveSync: true,
  closeAction: 'ask',
  dontAskCloseAction: false
};

function getConfigFile(rootDir = currentRootDir) {
  // Check rootDir first, fallback to package dir
  const targetConfig = path.join(rootDir, 'bloxsync.config.json');
  if (fs.existsSync(targetConfig)) {
    return targetConfig;
  }
  return path.join(PACKAGE_DIR, 'bloxsync.config.json');
}

function getSettings() {
  const configFile = getConfigFile();
  try {
    if (fs.existsSync(configFile)) {
      const data = JSON.parse(fs.readFileSync(configFile, 'utf8'));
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
  const targetFile = path.join(currentRootDir, 'bloxsync.config.json');
  fs.writeFileSync(targetFile, JSON.stringify(merged, null, 2), 'utf8');
  return merged;
}

function setWorkspaceDir(targetDir, customMaps = null) {
  if (targetDir) {
    currentRootDir = path.resolve(targetDir);
  }
  if (customMaps) {
    customMapsDir = path.resolve(customMaps);
  } else {
    customMapsDir = null;
  }
}

function getRootDir() {
  return currentRootDir;
}

function getMapsDir() {
  if (customMapsDir) {
    return customMapsDir;
  }
  const settings = getSettings();
  if (settings.mapsDir) {
    return path.isAbsolute(settings.mapsDir)
      ? path.resolve(settings.mapsDir)
      : path.resolve(currentRootDir, settings.mapsDir);
  }
  return path.resolve(currentRootDir, 'maps');
}

function getRegistryFile() {
  return path.join(getMapsDir(), '_registry.json');
}

module.exports = {
  PORT: process.env.BLOXSYNC_PORT ? parseInt(process.env.BLOXSYNC_PORT, 10) : 38888,
  HOST: '127.0.0.1',
  PACKAGE_DIR,
  AUTO_FETCH_ON_STARTUP: true,
  WATCH_DEBOUNCE_MS: 150,
  getRootDir,
  getMapsDir,
  getRegistryFile,
  setWorkspaceDir,
  getSettings,
  updateSettings
};
