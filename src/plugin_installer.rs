use crate::utils::ensure_dir;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::process::Command;

pub const EMBEDDED_PLUGIN_LUAU: &str = include_str!("../plugin/BloxSync.server.luau");

pub fn get_roblox_plugins_dir() -> io::Result<PathBuf> {
    let local_app_data = std::env::var("LOCALAPPDATA")
        .map_err(|_| io::Error::new(io::ErrorKind::NotFound, "LOCALAPPDATA environment variable not found"))?;
    Ok(PathBuf::from(local_app_data).join("Roblox").join("Plugins"))
}

pub fn generate_rbxmx_xml(script_source: &str, script_name: &str) -> String {
    // Ensure CDATA does not break if source contains ]]>
    let safe_source = script_source.replace("]]>", "]]]]><![CDATA[>");
    format!(
        "<roblox xmlns:xmime=\"http://www.w3.org/2005/05/xmlmime\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\" xsi:noNamespaceSchemaLocation=\"http://www.roblox.com/roblox.xsd\" version=\"4\">\n\
         \t<External>null</External>\n\
         \t<External>nil</External>\n\
         \t<Item class=\"Script\" referent=\"RBX_BLOXSYNC_PLUGIN\">\n\
         \t\t<Properties>\n\
         \t\t\t<ProtectedString name=\"Source\"><![CDATA[{safe_source}]]></ProtectedString>\n\
         \t\t\t<string name=\"Name\">{script_name}</string>\n\
         \t\t</Properties>\n\
         \t</Item>\n\
         </roblox>"
    )
}

fn write_if_changed(file_path: &Path, content: &str, force: bool) -> io::Result<bool> {
    if !force && file_path.exists() {
        if let Ok(existing) = fs::read_to_string(file_path) {
            if existing == content {
                return Ok(false);
            }
        }
    }
    if let Some(parent) = file_path.parent() {
        ensure_dir(parent)?;
    }
    fs::write(file_path, content.as_bytes())?;
    Ok(true)
}

pub fn install_plugin(package_dir: Option<&Path>, force: bool) -> io::Result<PathBuf> {
    let lua_source = package_dir
        .map(|d| d.join("plugin").join("BloxSync.server.luau"))
        .filter(|p| p.exists())
        .and_then(|p| fs::read_to_string(p).ok())
        .unwrap_or_else(|| EMBEDDED_PLUGIN_LUAU.to_string());

    let plugins_dir = get_roblox_plugins_dir()?;
    ensure_dir(&plugins_dir)?;

    let rbxmx_content = generate_rbxmx_xml(&lua_source, "BloxSync");

    // Update repo plugin/BloxSync.rbxmx if a plugin directory exists locally
    if let Some(pkg) = package_dir {
        let plugin_dir = pkg.join("plugin");
        if plugin_dir.is_dir() {
            let repo_rbxmx = plugin_dir.join("BloxSync.rbxmx");
            let _ = write_if_changed(&repo_rbxmx, &rbxmx_content, force);
        }
    }

    let target_rbxmx = plugins_dir.join("BloxSync.rbxmx");
    let updated_target = write_if_changed(&target_rbxmx, &rbxmx_content, force)?;

    // Clean up obsolete / colliding plugin filenames
    for obsolete in ["Script.rbxmx", "BloxSync.lua", "BloxSync.server.luau"] {
        let old_path = plugins_dir.join(obsolete);
        if old_path.exists() {
            if fs::remove_file(&old_path).is_ok() {
                println!("[Install] Removed obsolete plugin file: {obsolete}");
            }
        }
    }

    if updated_target {
        println!("[Install] BloxSync Plugin installed successfully as native RBXMX.");
        println!("[Install] Location: {}", target_rbxmx.display());
    }

    Ok(target_rbxmx)
}

pub fn create_desktop_shortcut(app_dir: &Path) -> io::Result<PathBuf> {
    let user_profile = std::env::var("USERPROFILE")
        .map_err(|_| io::Error::new(io::ErrorKind::NotFound, "USERPROFILE not set"))?;
    let desktop_dir = PathBuf::from(user_profile).join("Desktop");
    if !desktop_dir.exists() {
        return Err(io::Error::new(io::ErrorKind::NotFound, "Desktop folder not found"));
    }

    let shortcut_path = desktop_dir.join("BloxSync.lnk");
    let target_exe = app_dir.join("BloxSyncGUI.exe");
    let icon_path = app_dir.join("bloxsync.ico");

    let esc = |p: &Path| p.to_string_lossy().replace('\'', "''");
    let ps_script = format!(
        "$WshShell = New-Object -ComObject WScript.Shell; \
         $Shortcut = $WshShell.CreateShortcut('{}'); \
         $Shortcut.TargetPath = '{}'; \
         $Shortcut.WorkingDirectory = '{}'; \
         $Shortcut.IconLocation = '{},0'; \
         $Shortcut.Description = 'BloxSync - Studio and IDE Synchronization Bridge'; \
         $Shortcut.Save();",
        esc(&shortcut_path),
        esc(&target_exe),
        esc(app_dir),
        esc(&icon_path)
    );

    let status = Command::new("powershell.exe")
        .args(["-NoProfile", "-Command", &ps_script])
        .status()?;

    if !status.success() {
        return Err(io::Error::new(
            io::ErrorKind::Other,
            format!("PowerShell exited with status {status}"),
        ));
    }

    Ok(shortcut_path)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rbxmx_escapes_cdata_terminator() {
        let xml = generate_rbxmx_xml("local s = 'a]]>b'\nprint(s)", "BloxSync");
        assert!(xml.contains("<![CDATA[local s = 'a]]]]><![CDATA[>b'\nprint(s)]]>"));
        assert!(xml.contains("<Item class=\"Script\" referent=\"RBX_BLOXSYNC_PLUGIN\">"));
    }
}
