use crate::config::ConfigManager;
use crate::utils::{ensure_dir, now_iso, read_json, sanitize_name, write_json_atomic};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};

const GENERIC_PLACE_NAMES: &[&str] = &[
    "Roblox_Place",
    "New_Unsaved_Place",
    "Place1",
    "Place2",
];

fn is_generic_place_name(name: &str) -> bool {
    GENERIC_PLACE_NAMES.contains(&name)
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DuplicateWarning {
    pub name: String,
    pub count: usize,
    pub is_ignored: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct MapRecord {
    pub map_key: String,
    pub place_id: String,
    pub universe_id: String,
    pub place_name: String,
    pub place_version: i64,
    pub folder_name: String,
    pub created_at: String,
    pub last_detected_at: String,
    pub last_synced_at: Option<String>,
    pub sync_count: u64,
    pub history: Vec<Value>,
    #[serde(skip_serializing_if = "Vec::is_empty", default)]
    pub duplicate_warnings: Vec<DuplicateWarning>,
    #[serde(flatten)]
    pub extra: Map<String, Value>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Registry {
    pub version: u32,
    pub active_place_id: Option<String>,
    pub maps: BTreeMap<String, MapRecord>,
}

impl Default for Registry {
    fn default() -> Self {
        Self {
            version: 1,
            active_place_id: None,
            maps: BTreeMap::new(),
        }
    }
}

#[derive(Debug, Clone, Default)]
pub struct MapQuery {
    pub map_key: Option<String>,
    pub place_id: Option<String>,
    pub place_name: Option<String>,
    pub universe_id: Option<String>,
    pub place_version: Option<i64>,
}

#[derive(Debug, Clone)]
pub struct ResolvedMap {
    pub map_key: String,
    pub map_record: MapRecord,
    pub is_new_map: bool,
    pub map_dir: PathBuf,
}

pub struct SyncSummary {
    pub action: String,
    pub script_count: usize,
    pub details: Value,
}

pub struct MapManager {
    config: Arc<ConfigManager>,
    active_map: Mutex<Option<MapRecord>>,
    registry_lock: Mutex<()>,
}

impl MapManager {
    pub fn new(config: Arc<ConfigManager>) -> Self {
        let mgr = Self {
            config,
            active_map: Mutex::new(None),
            registry_lock: Mutex::new(()),
        };
        mgr.init();
        mgr
    }

    pub fn maps_dir(&self) -> PathBuf {
        self.config.get_maps_dir()
    }

    pub fn registry_file(&self) -> PathBuf {
        self.config.get_registry_file()
    }

    fn init_locked(&self) {
        let maps_dir = self.maps_dir();
        let _ = ensure_dir(&maps_dir);
        let reg_file = self.registry_file();
        if !reg_file.exists() {
            let _ = write_json_atomic(&reg_file, &Registry::default());
        }
    }

    pub fn init(&self) {
        let _guard = self.registry_lock.lock().expect("registry lock poisoned");
        self.init_locked();
    }

    fn read_registry_locked(&self) -> Registry {
        self.init_locked();
        read_json::<Registry>(&self.registry_file()).unwrap_or_default()
    }

    fn save_registry_locked(&self, registry: &Registry) {
        self.init_locked();
        if let Err(err) = write_json_atomic(&self.registry_file(), registry) {
            eprintln!("[MapManager] Failed to save registry: {err}");
        }
    }

    pub fn get_registry(&self) -> Registry {
        let _guard = self.registry_lock.lock().expect("registry lock poisoned");
        self.read_registry_locked()
    }

    pub fn compute_map_key(&self, query: &MapQuery, registry: &Registry) -> String {
        if let Some(ref mk) = query.map_key {
            if !mk.is_empty() {
                return mk.clone();
            }
        }

        let raw_place_id = query.place_id.as_deref().unwrap_or("0");
        if raw_place_id != "0" && !raw_place_id.is_empty() {
            return raw_place_id.to_string();
        }

        let raw_name = query.place_name.as_deref().unwrap_or("").trim();
        if !raw_name.is_empty() && !is_generic_place_name(raw_name) {
            if let Some(zero_rec) = registry.maps.get("0") {
                if zero_rec.place_name == raw_name {
                    return "0".to_string();
                }
            }
            return format!("local_{}", sanitize_name(raw_name));
        }

        "0".to_string()
    }

    pub fn find_by_key(&self, map_key: &str) -> Option<ResolvedMap> {
        let _guard = self.registry_lock.lock().expect("registry lock poisoned");
        let reg = self.read_registry_locked();
        let record = reg.maps.get(map_key)?.clone();
        let map_dir = self.maps_dir().join(&record.folder_name);
        Some(ResolvedMap {
            map_key: map_key.to_string(),
            map_record: record,
            is_new_map: false,
            map_dir,
        })
    }

    pub fn find_map(&self, query: &MapQuery) -> Option<ResolvedMap> {
        let _guard = self.registry_lock.lock().expect("registry lock poisoned");
        let reg = self.read_registry_locked();
        let key = self.compute_map_key(query, &reg);
        let mut record = reg.maps.get(&key).cloned();
        if record.is_none() {
            if let Some(ref pid) = query.place_id {
                record = reg.maps.get(pid.as_str()).cloned();
            }
        }
        let rec = record?;
        let effective_key = if rec.map_key.is_empty() {
            key
        } else {
            rec.map_key.clone()
        };
        let map_dir = self.maps_dir().join(&rec.folder_name);
        Some(ResolvedMap {
            map_key: effective_key,
            map_record: rec,
            is_new_map: false,
            map_dir,
        })
    }

    pub fn resolve_map<F>(
        &self,
        query: &MapQuery,
        set_active: bool,
        before_rename_hook: Option<F>,
    ) -> ResolvedMap
    where
        F: FnOnce(&Path),
    {
        let _guard = self.registry_lock.lock().expect("registry lock poisoned");
        let mut registry = self.read_registry_locked();
        let maps_dir = self.maps_dir();

        let raw_place_id = query
            .place_id
            .as_deref()
            .filter(|s| !s.is_empty())
            .unwrap_or("0")
            .to_string();
        let place_name = query
            .place_name
            .as_deref()
            .map(|s| s.trim())
            .filter(|s| !s.is_empty())
            .unwrap_or("Roblox_Place")
            .to_string();
        let universe_id = query
            .universe_id
            .as_deref()
            .filter(|s| !s.is_empty())
            .unwrap_or("0")
            .to_string();
        let place_version = query.place_version.unwrap_or(0);
        let map_key = self.compute_map_key(query, &registry);

        let existing = registry.maps.get(&map_key).cloned().or_else(|| {
            if raw_place_id != "0" {
                registry.maps.get(&raw_place_id).cloned()
            } else {
                None
            }
        });

        let (mut map_record, is_new_map) = if let Some(mut rec) = existing {
            let folder_path = maps_dir.join(&rec.folder_name);
            let _ = ensure_dir(&folder_path);

            rec.map_key = map_key.clone();
            rec.last_detected_at = now_iso();

            if !place_name.is_empty()
                && !is_generic_place_name(&place_name)
                && rec.place_name != place_name
            {
                let old_folder_name = rec.folder_name.clone();
                rec.place_name = place_name.clone();

                if old_folder_name.starts_with("Place")
                    || old_folder_name.starts_with("Roblox_Place")
                    || old_folder_name.starts_with("New_Unsaved_Place")
                {
                    let clean_name = sanitize_name(&place_name);
                    let suffix = if raw_place_id != "0" {
                        raw_place_id.as_str()
                    } else {
                        map_key.as_str()
                    };
                    let new_folder_name = format!("{clean_name}__{suffix}");
                    let old_path = maps_dir.join(&old_folder_name);
                    let new_path = maps_dir.join(&new_folder_name);
                    if old_path != new_path && old_path.exists() && !new_path.exists() {
                        if let Some(hook) = before_rename_hook {
                            hook(&old_path);
                        }
                        match fs::rename(&old_path, &new_path) {
                            Ok(()) => {
                                rec.folder_name = new_folder_name.clone();
                                println!(
                                    "[MapManager] Renamed map folder from \"{}\" to \"{}\"",
                                    old_folder_name, new_folder_name
                                );
                            }
                            Err(err) => {
                                eprintln!("[MapManager] Could not rename map folder: {err}");
                            }
                        }
                    } else if new_path.exists() {
                        rec.folder_name = new_folder_name;
                    }
                }
            }

            rec.place_version = place_version;
            rec.universe_id = universe_id;

            let map_info_path = maps_dir.join(&rec.folder_name).join("map_info.json");
            if !map_info_path.exists() || rec.place_name == place_name {
                let _ = write_json_atomic(&map_info_path, &rec);
            }

            if set_active {
                *self.active_map.lock().expect("active_map lock poisoned") = Some(rec.clone());
                registry.active_place_id = Some(map_key.clone());
            }
            registry.maps.insert(map_key.clone(), rec.clone());
            self.save_registry_locked(&registry);

            println!(
                "[MapManager] Recognized map: \"{}\" (Key: {}, PlaceId: {})",
                rec.place_name, map_key, raw_place_id
            );

            (rec, false)
        } else {
            let clean_name = sanitize_name(&place_name);
            let mut folder_name = if raw_place_id != "0" {
                format!("{clean_name}__{raw_place_id}")
            } else if map_key != "0" {
                format!("{clean_name}__local")
            } else {
                let ms = SystemTime::now()
                    .duration_since(UNIX_EPOCH)
                    .unwrap_or_default()
                    .as_millis();
                format!("{clean_name}__local_{ms}")
            };

            let mut target_path = maps_dir.join(&folder_name);
            let mut counter = 1usize;
            while target_path.exists() {
                let suffix = if raw_place_id != "0" {
                    raw_place_id.as_str()
                } else {
                    "local"
                };
                folder_name = format!("{clean_name}__{suffix}_{counter}");
                counter += 1;
                target_path = maps_dir.join(&folder_name);
            }

            let _ = ensure_dir(&target_path);

            let now = now_iso();
            let rec = MapRecord {
                map_key: map_key.clone(),
                place_id: raw_place_id.clone(),
                universe_id: universe_id.clone(),
                place_name: place_name.clone(),
                place_version,
                folder_name: folder_name.clone(),
                created_at: now.clone(),
                last_detected_at: now.clone(),
                last_synced_at: None,
                sync_count: 0,
                history: vec![serde_json::json!({
                    "timestamp": now,
                    "action": "map_detected_and_registered",
                    "placeName": place_name,
                    "placeId": raw_place_id,
                    "universeId": universe_id
                })],
                duplicate_warnings: Vec::new(),
                extra: Map::new(),
            };

            let _ = write_json_atomic(&target_path.join("map_info.json"), &rec);

            registry.maps.insert(map_key.clone(), rec.clone());
            if set_active {
                registry.active_place_id = Some(map_key.clone());
                *self.active_map.lock().expect("active_map lock poisoned") = Some(rec.clone());
            }
            self.save_registry_locked(&registry);

            println!(
                "[MapManager] New map detected: \"{}\" (Key: {}, PlaceId: {})",
                rec.place_name, map_key, rec.place_id
            );
            println!("[MapManager] Assigned directory: {}", target_path.display());

            (rec, true)
        };

        // Ensure map_key is populated on returned record
        if map_record.map_key.is_empty() {
            map_record.map_key = map_key.clone();
        }
        let map_dir = maps_dir.join(&map_record.folder_name);

        ResolvedMap {
            map_key,
            map_record,
            is_new_map,
            map_dir,
        }
    }

    pub fn record_sync_history(&self, map_key: &str, summary: SyncSummary) -> Option<MapRecord> {
        let _guard = self.registry_lock.lock().expect("registry lock poisoned");
        let mut registry = self.read_registry_locked();
        let mut map_record = registry.maps.get(map_key)?.clone();

        let now = now_iso();
        map_record.last_synced_at = Some(now.clone());
        map_record.sync_count += 1;

        let entry = serde_json::json!({
            "timestamp": now,
            "action": summary.action,
            "scriptCount": summary.script_count,
            "details": summary.details
        });
        map_record.history.insert(0, entry);
        if map_record.history.len() > 100 {
            map_record.history.truncate(100);
        }

        let map_info_path = self.maps_dir().join(&map_record.folder_name).join("map_info.json");
        let _ = write_json_atomic(&map_info_path, &map_record);

        registry.maps.insert(map_key.to_string(), map_record.clone());
        self.save_registry_locked(&registry);
        Some(map_record)
    }

    pub fn get_map_by_key(&self, map_key: &str) -> Option<MapRecord> {
        if map_key.is_empty() {
            return None;
        }
        let _guard = self.registry_lock.lock().expect("registry lock poisoned");
        let reg = self.read_registry_locked();
        if let Some(rec) = reg.maps.get(map_key) {
            return Some(rec.clone());
        }
        for rec in reg.maps.values() {
            if rec.map_key == map_key || rec.place_id == map_key {
                return Some(rec.clone());
            }
        }
        None
    }

    pub fn get_active_map(&self) -> Option<MapRecord> {
        let _guard = self.registry_lock.lock().expect("registry lock poisoned");
        let reg = self.read_registry_locked();
        if let Some(ref active_id) = reg.active_place_id {
            if let Some(rec) = reg.maps.get(active_id) {
                *self.active_map.lock().expect("active_map lock poisoned") = Some(rec.clone());
                return Some(rec.clone());
            }
        }
        let cached = self.active_map.lock().expect("active_map lock poisoned").clone();
        if let Some(ref c) = cached {
            let key = if c.map_key.is_empty() {
                &c.place_id
            } else {
                &c.map_key
            };
            if reg.maps.contains_key(key) {
                return Some(c.clone());
            }
        }
        None
    }

    pub fn get_all_maps(&self) -> BTreeMap<String, MapRecord> {
        self.get_registry().maps
    }
}
