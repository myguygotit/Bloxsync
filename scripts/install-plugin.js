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

function generateRbxmxXml(scriptSource, scriptName = 'BloxSync') {
  // Ensure CDATA does not break if source contains ]]>
  const safeSource = scriptSource.replace(/]]>/g, ']]]]><![CDATA[>');
  return `<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">
\t<External>null</External>
\t<External>nil</External>
\t<Item class="Script" referent="RBX_BLOXSYNC_PLUGIN">
\t\t<Properties>
\t\t\t<ProtectedString name="Source"><![CDATA[${safeSource}]]></ProtectedString>
\t\t\t<string name="Name">${scriptName}</string>
\t\t</Properties>
\t</Item>
</roblox>`;
}

function installPlugin() {
  const pluginSourcePath = path.resolve(__dirname, '../plugin/BloxSync.server.luau');
  if (!fs.existsSync(pluginSourcePath)) {
    throw new Error(`Plugin source file not found at ${pluginSourcePath}`);
  }

  const pluginsDir = getRobloxPluginsDir();
  ensureDirSync(pluginsDir);

  const luaSource = fs.readFileSync(pluginSourcePath, 'utf8');

  // 1. Generate BloxSync.rbxmx (Roblox XML Model plugin)
  const rbxmxContent = generateRbxmxXml(luaSource, 'BloxSync');
  
  // Save directly in the project plugin/ folder
  const repoRbxmxPath = path.resolve(__dirname, '../plugin/BloxSync.rbxmx');
  fs.writeFileSync(repoRbxmxPath, rbxmxContent, 'utf8');

  // Save to Roblox Studio Plugins folder
  const targetRbxmxPath = path.join(pluginsDir, 'BloxSync.rbxmx');
  fs.writeFileSync(targetRbxmxPath, rbxmxContent, 'utf8');

  // 2. Remove obsolete or colliding local plugin files
  const obsoleteFiles = [
    'Script.rbxmx',
    'BloxSync.lua',
    'BloxSync.server.luau'
  ];

  for (const f of obsoleteFiles) {
    const oldPath = path.join(pluginsDir, f);
    if (fs.existsSync(oldPath)) {
      try {
        fs.unlinkSync(oldPath);
        console.log(`[Install] Removed obsolete plugin file: ${f}`);
      } catch (e) {
        // file might be locked by Studio; ignore if so
      }
    }
  }

  console.log(`[Install] BloxSync Plugin installed successfully as native RBXMX.`);
  console.log(`[Install] Location: ${targetRbxmxPath}`);
  return targetRbxmxPath;
}

module.exports = {
  installPlugin,
  getRobloxPluginsDir
};

if (require.main === module) {
  try {
    installPlugin();
  } catch (err) {
    console.error('[Install] Failed to install plugin:', err.message);
    process.exit(1);
  }
}
