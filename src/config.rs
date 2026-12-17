use crate::utils::{normalize_lexical, read_json, write_json_atomic};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::RwLock;

pub const DEFAULT_PORT: u16 = 38888;
pub const DEFAULT_HOST: &str = "127.0.0.1";
pub const AUTO_FETCH_ON_STARTUP: bool = true;
pub const WATCH_DEBOUNCE_MS: u64 = 150;

pub fn default_ignored_model_names() -> Vec<String> {
    vec![
        "Tree".to_string(),
        "Rock".to_string(),
        "Grass".to_string(),
        "TerrainMesh".to_string(),
        "Fence".to_string(),
    ]
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct Settings {
    pub maps_dir: String,
    pub import_models: bool,
    pub import_model_locations: bool,
    pub duplicate_threshold: usize,
    pub ignored_model_names: Vec<String>,
    pub group_duplicates: bool,
    pub auto_fetch_on_startup: bool,
    pub live_sync: bool,
    pub close_action: String,
    pub dont_ask_close_action: bool,
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            maps_dir: "./maps".to_string(),
            import_models: true,
            import_model_locations: true,
            duplicate_threshold: 5,
            ignored_model_names: default_ignored_model_names(),
            group_duplicates: true,
            auto_fetch_on_startup: true,
            live_sync: true,
            close_action: "ask".to_string(),
            dont_ask_close_action: false,
        }
    }
}

#[derive(Debug, Clone)]
struct ConfigInner {
    root_dir: PathBuf,
    package_dir: PathBuf,
    custom_maps_dir: Option<PathBuf>,
    port: u16,
}

pub struct ConfigManager {
    inner: RwLock<ConfigInner>,
}

impl ConfigManager {
    pub fn new(
        root_dir: PathBuf,
        package_dir: PathBuf,
        custom_maps_dir: Option<PathBuf>,
        port: u16,
    ) -> Self {
        Self {
            inner: RwLock::new(ConfigInner {
                root_dir: normalize_lexical(&root_dir),
                package_dir: normalize_lexical(&package_dir),
                custom_maps_dir: custom_maps_dir.map(|p| normalize_lexical(&p)),
                port,
            }),
        }
    }

    pub fn from_env(package_dir: PathBuf) -> Self {
        let cwd = std::env::current_dir().unwrap_or_else(|_| package_dir.clone());
        let root_dir = std::env::var("BLOXSYNC_DIR")
            .ok()
            .filter(|s| !s.trim().is_empty())
            .map(PathBuf::from)
            .unwrap_or(cwd);

        let custom_maps_dir = std::env::var("BLOXSYNC_MAPS_DIR")
            .ok()
            .filter(|s| !s.trim().is_empty())
            .map(PathBuf::from);

        let port = std::env::var("BLOXSYNC_PORT")
            .ok()
            .and_then(|s| s.parse::<u16>().ok())
            .unwrap_or(DEFAULT_PORT);

        Self::new(root_dir, package_dir, custom_maps_dir, port)
    }

    pub fn detect_package_dir() -> PathBuf {
        if let Ok(exe_path) = std::env::current_exe() {
            if let Some(exe_dir) = exe_path.parent() {
                if exe_dir.join("plugin").exists() || exe_dir.join("bloxsync.config.json").exists() {
                    return normalize_lexical(exe_dir);
                }
                // Check parent/target/release fallback during cargo runs
                if let Some(p1) = exe_dir.parent().and_then(|p| p.parent()) {
                    if p1.join("plugin").exists() || p1.join("Cargo.toml").exists() {
                        return normalize_lexical(p1);
                    }
                }
                return normalize_lexical(exe_dir);
            }
        }
        std::env::current_dir().unwrap_or_else(|_| PathBuf::from("."))
    }

    pub fn set_workspace_dir(&self, target_dir: Option<&Path>, custom_maps: Option<&Path>) {
        let mut inner = self.inner.write().expect("config lock poisoned");
        if let Some(dir) = target_dir {
            inner.root_dir = normalize_lexical(dir);
        }
        inner.custom_maps_dir = custom_maps.map(normalize_lexical);
    }

    pub fn set_port(&self, port: u16) {
        let mut inner = self.inner.write().expect("config lock poisoned");
        inner.port = port;
    }

    pub fn get_port(&self) -> u16 {
        self.inner.read().expect("config lock poisoned").port
    }

    pub fn get_root_dir(&self) -> PathBuf {
        self.inner.read().expect("config lock poisoned").root_dir.clone()
    }

    pub fn get_package_dir(&self) -> PathBuf {
        self.inner.read().expect("config lock poisoned").package_dir.clone()
    }

    pub fn get_config_file(&self) -> PathBuf {
        let inner = self.inner.read().expect("config lock poisoned");
        let target = inner.root_dir.join("bloxsync.config.json");
        if target.exists() {
            return target;
        }
        inner.package_dir.join("bloxsync.config.json")
    }

    pub fn get_settings(&self) -> Settings {
        let config_file = self.get_config_file();
        if config_file.exists() {
            if let Some(s) = read_json::<Settings>(&config_file) {
                return s;
            }
        }
        Settings::default()
    }

    pub fn update_settings(&self, patch: &Value) -> io::Result<Settings> {
        let current = self.get_settings();
        let mut merged_val = serde_json::to_value(&current)
            .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e))?;

        if let (Some(base_obj), Some(patch_obj)) = (merged_val.as_object_mut(), patch.as_object()) {
            for (k, v) in patch_obj {
                base_obj.insert(k.clone(), v.clone());
            }
        }

        let mut merged: Settings = serde_json::from_value(merged_val)
            .unwrap_or_else(|_| Settings::default());

        if merged.duplicate_threshold < 1 {
            merged.duplicate_threshold = Settings::default().duplicate_threshold;
        }

        merged.ignored_model_names = merged
            .ignored_model_names
            .into_iter()
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .collect();

        if !matches!(merged.close_action.as_str(), "ask" | "minimize" | "exit") {
            merged.close_action = "ask".to_string();
        }

        let root_dir = self.get_root_dir();
        let target_file = root_dir.join("bloxsync.config.json");
        write_json_atomic(&target_file, &merged)?;
        Ok(merged)
    }

    pub fn get_maps_dir(&self) -> PathBuf {
        let inner = self.inner.read().expect("config lock poisoned");
        if let Some(ref custom) = inner.custom_maps_dir {
            return custom.clone();
        }
        drop(inner);

        let settings = self.get_settings();
        let root_dir = self.get_root_dir();
        let maps_str = settings.maps_dir.trim();
        if !maps_str.is_empty() {
            let candidate = PathBuf::from(maps_str);
            if candidate.is_absolute() {
                return normalize_lexical(&candidate);
            }
            return normalize_lexical(&root_dir.join(candidate));
        }
        normalize_lexical(&root_dir.join("maps"))
    }

    pub fn get_registry_file(&self) -> PathBuf {
        self.get_maps_dir().join("_registry.json")
    }
}
