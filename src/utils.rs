use chrono::{SecondsFormat, Utc};
use md5::{Digest, Md5};
use serde::de::{DeserializeOwned, Deserializer, MapAccess, SeqAccess, Visitor};
use serde::Serialize;
use serde_json::Value;
use std::fmt;
use std::fs;
use std::io;
use std::marker::PhantomData;
use std::path::{Component, Path, PathBuf, Prefix};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

pub const SCRIPT_EXTENSIONS: &[&str] = &[
    ".server.luau",
    ".client.luau",
    ".luau",
    ".plugin.luau",
    ".server.lua",
    ".client.lua",
    ".lua",
];

pub fn is_ignored_meta_filename(name: &str) -> bool {
    matches!(
        name,
        "map_info.json" | "_duplicates_catalog.json" | ".structure_meta.json" | ".sync_manifest.json"
    )
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParsedScript {
    pub name: String,
    pub class_name: String,
    pub run_context: String,
}

/// Sanitizes a string to make it safe for filesystem paths across Windows, macOS, and Linux.
pub fn sanitize_name(name: &str) -> String {
    let mut clean = String::with_capacity(name.len());
    for ch in name.chars() {
        match ch {
            '\\' | '/' | ':' | '*' | '?' | '"' | '<' | '>' | '|' | '\r' | '\n' | '\t' => {
                clean.push('_')
            }
            _ => clean.push(ch),
        }
    }
    let trimmed = clean.trim();
    let stripped = trimmed.trim_end_matches(['.', ' ']);
    if stripped.is_empty() {
        return "Unnamed".to_string();
    }

    // Guard Windows reserved device names (CON, PRN, AUX, NUL, COM1-9, LPT1-9)
    let stem = stripped.split('.').next().unwrap_or(stripped);
    let is_reserved = matches!(
        stem.to_ascii_lowercase().as_str(),
        "con"
            | "prn"
            | "aux"
            | "nul"
            | "com1"
            | "com2"
            | "com3"
            | "com4"
            | "com5"
            | "com6"
            | "com7"
            | "com8"
            | "com9"
            | "lpt1"
            | "lpt2"
            | "lpt3"
            | "lpt4"
            | "lpt5"
            | "lpt6"
            | "lpt7"
            | "lpt8"
            | "lpt9"
    );
    if is_reserved {
        format!("_{stripped}")
    } else {
        stripped.to_string()
    }
}

/// Strips Windows `\\?\` extended-length UNC prefix where possible.
pub fn strip_unc_prefix(path: &Path) -> PathBuf {
    let s = path.to_string_lossy();
    if let Some(rest) = s.strip_prefix(r"\\?\UNC\") {
        return PathBuf::from(format!(r"\\{rest}"));
    }
    if let Some(rest) = s.strip_prefix(r"\\?\") {
        return PathBuf::from(rest);
    }
    path.to_path_buf()
}

/// Lexically normalizes a path (resolving `.` and `..`, absolutizing against cwd if relative).
pub fn normalize_lexical(path: &Path) -> PathBuf {
    let abs = if path.is_absolute() {
        path.to_path_buf()
    } else {
        std::env::current_dir()
            .unwrap_or_else(|_| PathBuf::from("."))
            .join(path)
    };
    let abs = strip_unc_prefix(&abs);

    let mut out = PathBuf::new();
    for comp in abs.components() {
        match comp {
            Component::Prefix(p) => {
                // Uppercase drive letters consistently on Windows
                match p.kind() {
                    Prefix::Disk(d) => {
                        let drive = format!("{}:", (d as char).to_ascii_uppercase());
                        out.push(drive);
                    }
                    Prefix::VerbatimDisk(d) => {
                        let drive = format!("{}:", (d as char).to_ascii_uppercase());
                        out.push(drive);
                    }
                    _ => out.push(comp.as_os_str()),
                }
            }
            Component::RootDir => out.push(comp.as_os_str()),
            Component::CurDir => {}
            Component::ParentDir => {
                if !matches!(
                    out.components().next_back(),
                    Some(Component::RootDir | Component::Prefix(_)) | None
                ) {
                    out.pop();
                }
            }
            Component::Normal(seg) => out.push(seg),
        }
    }
    out
}

/// Checks whether `target_path` resolves strictly inside `base_dir`.
pub fn is_path_inside(base_dir: &Path, target_path: &Path) -> bool {
    if base_dir.as_os_str().is_empty() || target_path.as_os_str().is_empty() {
        return false;
    }
    let base = normalize_lexical(base_dir);
    let target = normalize_lexical(target_path);

    let base_comps: Vec<String> = base
        .components()
        .map(|c| {
            let s = c.as_os_str().to_string_lossy().into_owned();
            if cfg!(windows) {
                s.to_ascii_lowercase()
            } else {
                s
            }
        })
        .collect();
    let target_comps: Vec<String> = target
        .components()
        .map(|c| {
            let s = c.as_os_str().to_string_lossy().into_owned();
            if cfg!(windows) {
                s.to_ascii_lowercase()
            } else {
                s
            }
        })
        .collect();

    target_comps.len() > base_comps.len() && target_comps.starts_with(&base_comps)
}

/// Returns the appropriate file extension for a Roblox script instance.
pub fn get_script_extension(class_name: &str, run_context: Option<&str>) -> &'static str {
    if class_name == "ModuleScript" {
        ".luau"
    } else if class_name == "LocalScript" {
        ".client.luau"
    } else if class_name == "Script" {
        match run_context {
            Some("Client") | Some("client") => ".client.luau",
            Some("Plugin") | Some("plugin") => ".plugin.luau",
            _ => ".server.luau",
        }
    } else {
        ".luau"
    }
}

/// Returns the init filename for a container script that has child scripts.
pub fn get_init_filename(class_name: &str, run_context: Option<&str>) -> &'static str {
    if class_name == "ModuleScript" {
        return "init.luau";
    }
    if class_name == "LocalScript"
        || matches!(run_context, Some("Client") | Some("client"))
    {
        return "init.client.luau";
    }
    if matches!(run_context, Some("Plugin") | Some("plugin")) {
        return "init.plugin.luau";
    }
    "init.server.luau"
}

/// Returns true if `filename` matches `^init\.(server\.|client\.|plugin\.)?luau?$`.
pub fn is_init_script_filename(filename: &str) -> bool {
    matches!(
        filename,
        "init.luau"
            | "init.lua"
            | "init.server.luau"
            | "init.server.lua"
            | "init.client.luau"
            | "init.client.lua"
            | "init.plugin.luau"
            | "init.plugin.lua"
    )
}

/// Parses a filename to determine script type and instance name.
pub fn parse_script_filename(filename: &str) -> Option<ParsedScript> {
    if let Some(stem) = filename
        .strip_suffix(".server.luau")
        .or_else(|| filename.strip_suffix(".server.lua"))
    {
        return Some(ParsedScript {
            name: stem.to_string(),
            class_name: "Script".to_string(),
            run_context: "Server".to_string(),
        });
    }
    if let Some(stem) = filename
        .strip_suffix(".client.luau")
        .or_else(|| filename.strip_suffix(".client.lua"))
    {
        return Some(ParsedScript {
            name: stem.to_string(),
            class_name: "LocalScript".to_string(),
            run_context: "Client".to_string(),
        });
    }
    if let Some(stem) = filename
        .strip_suffix(".plugin.luau")
        .or_else(|| filename.strip_suffix(".plugin.lua"))
    {
        return Some(ParsedScript {
            name: stem.to_string(),
            class_name: "Script".to_string(),
            run_context: "Plugin".to_string(),
        });
    }
    if let Some(stem) = filename
        .strip_suffix(".luau")
        .or_else(|| filename.strip_suffix(".lua"))
    {
        return Some(ParsedScript {
            name: stem.to_string(),
            class_name: "ModuleScript".to_string(),
            run_context: "Legacy".to_string(),
        });
    }
    None
}

pub fn ensure_dir(dir_path: &Path) -> io::Result<()> {
    if !dir_path.exists() {
        fs::create_dir_all(dir_path)?;
    }
    Ok(())
}

pub fn hash_text(text: &str) -> String {
    let mut hasher = Md5::new();
    hasher.update(text.as_bytes());
    hex::encode(hasher.finalize())
}

pub fn norm_rel(base: &Path, full: &Path) -> Option<String> {
    let nb = normalize_lexical(base);
    let nf = normalize_lexical(full);
    let nb_comps: Vec<_> = nb.components().collect();
    let nf_comps: Vec<_> = nf.components().collect();

    if nf_comps.len() < nb_comps.len() {
        return None;
    }

    let prefix_matches = nb_comps.iter().zip(nf_comps.iter()).all(|(a, b)| {
        if cfg!(windows) {
            a.as_os_str()
                .to_string_lossy()
                .eq_ignore_ascii_case(&b.as_os_str().to_string_lossy())
        } else {
            a == b
        }
    });

    if !prefix_matches {
        return None;
    }

    let joined: Vec<String> = nf_comps[nb_comps.len()..]
        .iter()
        .map(|c| c.as_os_str().to_string_lossy().into_owned())
        .collect();
    Some(joined.join("/"))
}

pub fn norm_key(s: &str) -> String {
    if cfg!(windows) {
        s.to_ascii_lowercase()
    } else {
        s.to_string()
    }
}

pub fn now_iso() -> String {
    Utc::now().to_rfc3339_opts(SecondsFormat::Millis, true)
}

pub fn read_json<T: DeserializeOwned>(file_path: &Path) -> Option<T> {
    let raw = match fs::read_to_string(file_path) {
        Ok(s) => s,
        Err(err) => {
            if err.kind() != io::ErrorKind::NotFound {
                eprintln!("[Utils] Error reading JSON from {}: {}", file_path.display(), err);
            }
            return None;
        }
    };
    let clean = raw.strip_prefix('\u{FEFF}').unwrap_or(&raw);
    match serde_json::from_str::<T>(clean) {
        Ok(val) => Some(val),
        Err(err) => {
            eprintln!("[Utils] Error parsing JSON from {}: {}", file_path.display(), err);
            None
        }
    }
}

pub fn write_json_atomic<T: Serialize + ?Sized>(file_path: &Path, data: &T) -> io::Result<()> {
    if let Some(parent) = file_path.parent() {
        ensure_dir(parent)?;
    }
    let json = serde_json::to_string_pretty(data)
        .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e))?;

    let ms = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis();
    let rand_num: u32 = rand::random();
    let file_name = file_path
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| "file.json".to_string());
    let tmp_path = file_path.with_file_name(format!(
        "{}.{}.{}.{:05x}.tmp",
        file_name,
        std::process::id(),
        ms,
        rand_num & 0xfffff
    ));

    write_bytes_atomic(file_path, &tmp_path, json.as_bytes())
}

fn write_bytes_atomic(file_path: &Path, tmp_path: &Path, bytes: &[u8]) -> io::Result<()> {
    let write_res = (|| -> io::Result<()> {
        fs::write(tmp_path, bytes)?;
        let mut renamed = false;
        for attempt in 0..3 {
            match fs::rename(tmp_path, file_path) {
                Ok(()) => {
                    renamed = true;
                    break;
                }
                Err(err) => {
                    if attempt < 2
                        && matches!(
                            err.kind(),
                            io::ErrorKind::PermissionDenied | io::ErrorKind::WouldBlock
                        )
                    {
                        thread::sleep(Duration::from_millis(15));
                        continue;
                    }
                    fs::write(file_path, bytes)?;
                    renamed = true;
                    break;
                }
            }
        }
        if !renamed {
            fs::write(file_path, bytes)?;
        }
        Ok(())
    })();

    if tmp_path.exists() {
        let _ = fs::remove_file(tmp_path);
    }
    write_res
}

/// Writes pretty-printed JSON atomically only when the serialized bytes differ from disk.
/// Returns `Ok(true)` if the file was created or updated, `Ok(false)` if unchanged.
pub fn write_json_if_changed<T: Serialize + ?Sized>(file_path: &Path, data: &T) -> io::Result<bool> {
    let json = serde_json::to_string_pretty(data)
        .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e))?;
    let bytes = json.as_bytes();

    if let Ok(existing) = fs::read(file_path) {
        if existing == bytes {
            return Ok(false);
        }
    }

    if let Some(parent) = file_path.parent() {
        ensure_dir(parent)?;
    }

    let ms = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis();
    let rand_num: u32 = rand::random();
    let file_name = file_path
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| "file.json".to_string());
    let tmp_path = file_path.with_file_name(format!(
        "{}.{}.{}.{:05x}.tmp",
        file_name,
        std::process::id(),
        ms,
        rand_num & 0xfffff
    ));

    write_bytes_atomic(file_path, &tmp_path, bytes)?;
    Ok(true)
}

/// Renames a file or directory safely, handling Windows case-only renames via a two-step temporary rename.
pub fn safe_rename(src: &Path, dst: &Path) -> io::Result<()> {
    if src == dst {
        return Ok(());
    }
    let src_str = src.to_string_lossy();
    let dst_str = dst.to_string_lossy();
    if cfg!(windows) && src_str.eq_ignore_ascii_case(&dst_str) {
        let ms = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_millis();
        let rand_num: u16 = rand::random();
        let base_name = src
            .file_name()
            .map(|n| n.to_string_lossy().into_owned())
            .unwrap_or_else(|| "item".to_string());
        let tmp = src.with_file_name(format!(
            "{}.__bloxsync_case_{}_{:04x}",
            base_name, ms, rand_num
        ));
        fs::rename(src, &tmp)?;
        fs::rename(&tmp, dst)?;
    } else {
        fs::rename(src, dst)?;
    }
    Ok(())
}

pub fn value_to_string(v: &Value) -> Option<String> {
    match v {
        Value::Null => None,
        Value::String(s) => Some(s.clone()),
        Value::Number(n) => Some(n.to_string()),
        Value::Bool(b) => Some(b.to_string()),
        _ => None,
    }
}

pub fn deserialize_opt_string_or_num<'de, D>(deserializer: D) -> Result<Option<String>, D::Error>
where
    D: Deserializer<'de>,
{
    let opt: Option<Value> = Option::deserialize(deserializer)?;
    Ok(opt.and_then(|v| value_to_string(&v)))
}

/// Deserializes a JSON array while safely treating `null` or empty JSON objects `{}` (from Luau) as empty vectors.
pub fn deserialize_vec_lenient<'de, D, T>(deserializer: D) -> Result<Vec<T>, D::Error>
where
    D: Deserializer<'de>,
    T: DeserializeOwned,
{
    struct LenientVecVisitor<T>(PhantomData<T>);

    impl<'de, T> Visitor<'de> for LenientVecVisitor<T>
    where
        T: DeserializeOwned,
    {
        type Value = Vec<T>;

        fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
            formatter.write_str("a sequence, null, or an empty object")
        }

        fn visit_unit<E>(self) -> Result<Self::Value, E> {
            Ok(Vec::new())
        }

        fn visit_none<E>(self) -> Result<Self::Value, E> {
            Ok(Vec::new())
        }

        fn visit_seq<A>(self, mut seq: A) -> Result<Self::Value, A::Error>
        where
            A: SeqAccess<'de>,
        {
            let mut vec = Vec::new();
            while let Some(item) = seq.next_element()? {
                vec.push(item);
            }
            Ok(vec)
        }

        fn visit_map<A>(self, mut map: A) -> Result<Self::Value, A::Error>
        where
            A: MapAccess<'de>,
        {
            while map
                .next_entry::<serde::de::IgnoredAny, serde::de::IgnoredAny>()?
                .is_some()
            {}
            Ok(Vec::new())
        }
    }

    deserializer.deserialize_any(LenientVecVisitor(PhantomData))
}

use serde::Deserialize;

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sanitize_handles_illegal_and_reserved_names() {
        assert_eq!(sanitize_name("My:Script*Name?"), "My_Script_Name_");
        assert_eq!(sanitize_name("Folder... "), "Folder");
        assert_eq!(sanitize_name("   "), "Unnamed");
        assert_eq!(sanitize_name("CON"), "_CON");
        assert_eq!(sanitize_name("nul.txt"), "_nul.txt");
        assert_eq!(sanitize_name("COM3"), "_COM3");
        assert_eq!(sanitize_name("Money$Calc"), "Money$Calc");
    }

    #[test]
    fn parse_script_ignores_non_scripts() {
        assert_eq!(
            parse_script_filename("Main.server.luau"),
            Some(ParsedScript {
                name: "Main".into(),
                class_name: "Script".into(),
                run_context: "Server".into(),
            })
        );
        assert_eq!(
            parse_script_filename("HUD.client.lua"),
            Some(ParsedScript {
                name: "HUD".into(),
                class_name: "LocalScript".into(),
                run_context: "Client".into(),
            })
        );
        assert_eq!(
            parse_script_filename("Tool.plugin.luau"),
            Some(ParsedScript {
                name: "Tool".into(),
                class_name: "Script".into(),
                run_context: "Plugin".into(),
            })
        );
        assert_eq!(
            parse_script_filename("Util.luau"),
            Some(ParsedScript {
                name: "Util".into(),
                class_name: "ModuleScript".into(),
                run_context: "Legacy".into(),
            })
        );
        assert_eq!(parse_script_filename("init.txt"), None);
        assert_eq!(parse_script_filename("README.md"), None);
    }

    #[test]
    fn path_inside_prevents_traversal() {
        let base = Path::new(r"E:\Code\Roblox");
        assert!(is_path_inside(base, Path::new(r"E:\Code\Roblox\Water physic__123")));
        assert!(!is_path_inside(base, base));
        assert!(!is_path_inside(base, Path::new(r"E:\Code\Roblox\..\Other")));
        assert!(!is_path_inside(base, Path::new(r"C:\Windows\System32")));
    }
}
