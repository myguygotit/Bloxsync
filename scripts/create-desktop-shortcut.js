const fs = require('fs');
const path = require('path');
const { execSync } = require('child_process');

function createDesktopShortcut() {
  const userProfile = process.env.USERPROFILE;
  if (!userProfile) return;

  const desktopDir = path.join(userProfile, 'Desktop');
  if (!fs.existsSync(desktopDir)) return;

  const shortcutPath = path.join(desktopDir, 'BloxSync.lnk');
  const targetBat = path.resolve(__dirname, '../Start-BloxSync.bat');
  const iconPath = path.resolve(__dirname, '../Start-BloxSync.bat');

  // PowerShell command to create WScript.Shell shortcut
  const psScript = `
    $WshShell = New-Object -ComObject WScript.Shell;
    $Shortcut = $WshShell.CreateShortcut('${shortcutPath.replace(/\\/g, '\\\\')}');
    $Shortcut.TargetPath = '${targetBat.replace(/\\/g, '\\\\')}';
    $Shortcut.WorkingDirectory = '${path.resolve(__dirname, '..').replace(/\\/g, '\\\\')}';
    $Shortcut.Description = 'BloxSync - 1-Click Roblox Studio Sync';
    $Shortcut.Save();
  `;

  try {
    execSync(`powershell -NoProfile -Command "${psScript.replace(/\n/g, ' ')}"`);
    console.log(`[Shortcut] Desktop shortcut created: ${shortcutPath}`);
  } catch (err) {
    // Non-fatal
  }
}

module.exports = { createDesktopShortcut };

if (require.main === module) {
  createDesktopShortcut();
}
