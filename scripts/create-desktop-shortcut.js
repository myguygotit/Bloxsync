const fs = require('fs');
const path = require('path');
const { execSync } = require('child_process');

function createDesktopShortcut() {
  const userProfile = process.env.USERPROFILE;
  if (!userProfile) return;

  const desktopDir = path.join(userProfile, 'Desktop');
  if (!fs.existsSync(desktopDir)) return;

  const rootDir = path.resolve(__dirname, '..');
  const shortcutPath = path.join(desktopDir, 'BloxSync.lnk');
  const targetExe = path.join(rootDir, 'BloxSyncGUI.exe');
  const iconPath = path.join(rootDir, 'bloxsync.ico');

  const psScript = `
    $WshShell = New-Object -ComObject WScript.Shell;
    $Shortcut = $WshShell.CreateShortcut('${shortcutPath.replace(/\\/g, '\\\\')}');
    $Shortcut.TargetPath = '${targetExe.replace(/\\/g, '\\\\')}';
    $Shortcut.WorkingDirectory = '${rootDir.replace(/\\/g, '\\\\')}';
    $Shortcut.IconLocation = '${iconPath.replace(/\\/g, '\\\\')},0';
    $Shortcut.Description = 'BloxSync - Studio and IDE Synchronization Bridge';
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
