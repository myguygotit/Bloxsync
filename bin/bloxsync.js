#!/usr/bin/env node

const path = require('path');
const config = require('../src/config');
const { startServer } = require('../src/server');
const { installPlugin } = require('../scripts/install-plugin');
const mapManager = require('../src/mapManager');

const args = process.argv.slice(2);
let command = 'serve';
let targetDir = process.cwd();
let customMapsDir = null;

// Parse CLI flags and arguments
for (let i = 0; i < args.length; i++) {
  const arg = args[i];
  if (arg === 'serve' || arg === 'start' || arg === 'install-plugin' || arg === 'plugin' || arg === 'status' || arg === 'info' || arg === 'maps' || arg === 'list') {
    command = arg;
  } else if (arg === '--dir' || arg === '-d') {
    targetDir = args[++i];
  } else if (arg === '--maps' || arg === '-m') {
    customMapsDir = args[++i];
  } else if (!arg.startsWith('-') && i === 1) {
    // e.g. bloxsync serve D:\MyProject
    targetDir = arg;
  }
}

// Set active workspace directory
config.setWorkspaceDir(targetDir, customMapsDir);

async function main() {
  switch (command) {
    case 'serve':
    case 'start': {
      await startServer();
      break;
    }

    case 'install-plugin':
    case 'plugin': {
      installPlugin();
      break;
    }

    case 'status':
    case 'info': {
      const active = mapManager.getActiveMap();
      const registry = mapManager.getRegistry();
      console.log('--- BloxSync Status ---');
      console.log(`Working Directory: ${config.getRootDir()}`);
      console.log(`Maps Directory: ${config.getMapsDir()}`);
      console.log(`Active Map: ${active ? `${active.placeName} (${active.placeId})` : 'None connected yet'}`);
      console.log(`Total Registered Maps: ${Object.keys(registry.maps).length}`);
      for (const [id, m] of Object.entries(registry.maps)) {
        console.log(` - [${id}] "${m.placeName}" -> ${m.folderName} (Synced: ${m.lastSyncedAt || 'Never'})`);
      }
      break;
    }

    case 'maps':
    case 'list': {
      const maps = mapManager.getAllMaps();
      console.log(`Maps Directory: ${config.getMapsDir()}`);
      for (const [id, m] of Object.entries(maps)) {
        console.log(` • ${m.placeName} (ID: ${id})`);
        console.log(`   Path: ${m.folderName}`);
        console.log(`   History: ${(m.history || []).length} events`);
      }
      break;
    }

    default:
      console.log('BloxSync CLI Usage:');
      console.log('  bloxsync serve [path]            Start sync server in current folder or specified path');
      console.log('  bloxsync serve --dir <path>      Specify custom project root directory');
      console.log('  bloxsync serve --maps <path>     Specify custom maps output directory');
      console.log('  bloxsync install-plugin          Install Studio plugin to %LOCALAPPDATA%/Roblox/Plugins');
      console.log('  bloxsync status                  Show active map and sync status');
      console.log('  bloxsync maps                    List all registered maps in active directory');
      process.exit(1);
  }
}

main().catch(err => {
  console.error('[BloxSync CLI Error]:', err);
  process.exit(1);
});
