#!/usr/bin/env node

const { startServer } = require('../src/server');
const { installPlugin } = require('../scripts/install-plugin');
const mapManager = require('../src/mapManager');

const command = process.argv[2] || 'serve';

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
      console.log(`Active Map: ${active ? `${active.placeName} (${active.placeId})` : 'None connected yet'}`);
      console.log(`Total Registered Maps: ${Object.keys(registry.maps).length}`);
      for (const [id, m] of Object.entries(registry.maps)) {
        console.log(` - [${id}] "${m.placeName}" -> maps/${m.folderName} (Synced: ${m.lastSyncedAt || 'Never'})`);
      }
      break;
    }

    case 'maps':
    case 'list': {
      const maps = mapManager.getAllMaps();
      console.log('Detected Maps:');
      for (const [id, m] of Object.entries(maps)) {
        console.log(` • ${m.placeName} (ID: ${id})`);
        console.log(`   Path: maps/${m.folderName}`);
        console.log(`   History Count: ${(m.history || []).length} events`);
      }
      break;
    }

    default:
      console.log('Usage:');
      console.log('  bloxsync serve           Start the sync server & watcher');
      console.log('  bloxsync install-plugin   Install the Studio plugin to %LOCALAPPDATA%/Roblox/Plugins');
      console.log('  bloxsync status           Show active map and sync status');
      console.log('  bloxsync maps             List all registered maps and history');
      process.exit(1);
  }
}

main().catch(err => {
  console.error('[BloxSync CLI Error]:', err);
  process.exit(1);
});
