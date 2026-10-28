const fs = require('fs');
const path = require('path');
const { ensureDirSync } = require('../src/utils');

function getRobloxPluginsDir() {
  const localAppData = process.env.LOCALAPPDATA;
  if (!localAppData) {
    throw new Error('LOCALAPPDATA environment variable not found');
  }
  return path.join(localAppData, 'Roblox', 'Plugins');
}

function installPlugin() {
  const pluginSourcePath = path.resolve(__dirname, '../plugin/BloxSync.server.luau');
  if (!fs.existsSync(pluginSourcePath)) {
    throw new Error(`Plugin file not found at ${pluginSourcePath}`);
  }

  const pluginsDir = getRobloxPluginsDir();
  ensureDirSync(pluginsDir);

  // We can install it both as BloxSync.luau and BloxSync.lua for complete compatibility
  const targetPath = path.join(pluginsDir, 'BloxSync.server.luau');
  const targetPathFallback = path.join(pluginsDir, 'BloxSync.lua');

  const content = fs.readFileSync(pluginSourcePath, 'utf8');
  fs.writeFileSync(targetPath, content, 'utf8');
  fs.writeFileSync(targetPathFallback, content, 'utf8');

  console.log(`[Install] BloxSync Plugin installed successfully.`);
  console.log(`[Install] Location: ${targetPathFallback}`);
  return targetPathFallback;
}

module.exports = {
  installPlugin,
  getRobloxPluginsDir
};

if (require.main === module) {
  try {
    installPlugin();
  } catch (err) {
    console.error('[Install] ❌ Failed to install plugin:', err.message);
    process.exit(1);
  }
}
