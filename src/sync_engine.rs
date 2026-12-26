use crate::config::Settings;
use crate::utils::{
    deserialize_vec_lenient, ensure_dir, get_init_filename, get_script_extension, hash_text,
    is_ignored_meta_filename, is_init_script_filename, norm_rel, parse_script_filename, read_json,
    safe_rename, sanitize_name, write_json_atomic, write_json_if_changed, SCRIPT_EXTENSIONS,
};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct ManifestEntry {
    pub path: Vec<String>,
    pub rel_file: String,
    pub hash: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SyncManifest {
    pub version: u32,
    #[serde(default)]
    pub scripts: BTreeMap<String, ManifestEntry>,
}

impl Default for SyncManifest {
    fn default() -> Self {
        Self {
            version: 1,
            scripts: BTreeMap::new(),
        }
    }
}

#[derive(Debug, Clone)]
pub struct DiskScript {
    pub rel_file: String,
    pub full_path: PathBuf,
    pub path: Vec<String>,
    pub class_name: String,
    pub run_context: String,
    pub has_children: bool,
    pub source: String,
    pub hash: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReconcileUpdate {
    #[serde(rename = "type")]
    pub kind: String,
    pub path: Vec<String>,
    pub class_name: String,
    pub run_context: String,
    pub source: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReconcileDelete {
    #[serde(rename = "type")]
    pub kind: String,
    pub path: Vec<String>,
}

#[derive(Debug, Clone, Default)]
pub struct ReconcileResult {
    pub reconcile_updates: Vec<ReconcileUpdate>,
    pub reconcile_deletes: Vec<ReconcileDelete>,
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct ContainerTypeInfo {
    pub path: String,
    pub class_name: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct ImportScriptItem {
    #[serde(default, deserialize_with = "deserialize_vec_lenient")]
    pub path: Vec<String>,
    pub class_name: String,
    pub run_context: Option<String>,
    pub has_children: bool,
    pub source: Option<String>,
    #[serde(default, deserialize_with = "deserialize_vec_lenient")]
    pub container_types: Vec<ContainerTypePayload>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct ContainerTypePayload {
    pub path: String,
    pub class_name: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct ImportModelItem {
    #[serde(default, deserialize_with = "deserialize_vec_lenient")]
    pub path: Vec<String>,
    pub name: Option<String>,
    pub class_name: Option<String>,
    pub position: Option<Vec<f64>>,
    pub orientation: Option<Vec<f64>>,
    pub primary_part: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct ImportGuiItem {
    pub name: Option<String>,
    pub tree: Option<Value>,
}

#[derive(Debug, Clone, Default)]
pub struct ImportPayload {
    pub scripts: Vec<ImportScriptItem>,
    pub models: Vec<ImportModelItem>,
    pub guis: Vec<ImportGuiItem>,
    pub lighting: Option<Value>,
    pub world_settings: Option<Value>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ImportResult {
    pub total_processed: usize,
    pub imported_count: usize,
    pub modified_count: usize,
    pub imported_models_count: usize,
    pub imported_guis_count: usize,
    pub written_files_count: usize,
    pub written_files: Vec<PathBuf>,
    pub created_dirs: Vec<PathBuf>,
    pub duplicate_warnings: Vec<crate::map_manager::DuplicateWarning>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ExportScriptItem {
    pub path: Vec<String>,
    pub class_name: String,
    pub run_context: String,
    pub has_children: bool,
    pub source: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ExportModelItem {
    pub path: Vec<String>,
    pub class_name: String,
    pub position: Option<Value>,
    pub orientation: Option<Value>,
    pub primary_part: Option<Value>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ExportGuiItem {
    pub path: Vec<String>,
    pub gui_tree: Value,
}

#[derive(Debug, Clone, Serialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct ExportResult {
    pub scripts: Vec<ExportScriptItem>,
    pub models: Vec<ExportModelItem>,
    pub guis: Vec<ExportGuiItem>,
    pub lighting: Option<Value>,
    pub world_settings: Option<Value>,
    pub structure_meta: Map<String, Value>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ResolvedFileTarget {
    Gui {
        path: Vec<String>,
    },
    Lighting {
        path: Vec<String>,
    },
    GameSettings {
        path: Vec<String>,
    },
    Model {
        path: Vec<String>,
    },
    Script {
        is_init: bool,
        path: Vec<String>,
        class_name: String,
        run_context: String,
    },
}

impl ResolvedFileTarget {
    pub fn path(&self) -> &[String] {
        match self {
            Self::Gui { path }
            | Self::Lighting { path }
            | Self::GameSettings { path }
            | Self::Model { path }
            | Self::Script { path, .. } => path,
        }
    }

    pub fn is_script(&self) -> bool {
        matches!(self, Self::Script { .. })
    }
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CreateFolderResult {
    pub success: bool,
    pub already_existed: bool,
    pub folder_path: Option<PathBuf>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RenamedPathPair {
    pub from: PathBuf,
    pub to: PathBuf,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RenameResult {
    pub success: bool,
    pub renamed_paths: Vec<RenamedPathPair>,
    pub old_segments: Vec<String>,
    pub new_segments: Vec<String>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DeleteResult {
    pub success: bool,
    pub deleted_paths: Vec<PathBuf>,
}

#[derive(Debug, Clone)]
pub struct UpdateScriptInput {
    pub path: Vec<String>,
    pub class_name: String,
    pub run_context: Option<String>,
    pub has_children: bool,
    pub source: String,
}

#[derive(Debug, Clone)]
pub struct UpdateScriptResult {
    pub success: bool,
    pub file_path: Option<PathBuf>,
    pub touched_paths: Vec<PathBuf>,
    pub path_segments: Vec<String>,
    pub has_children: bool,
    pub class_name: String,
    pub run_context: String,
}

fn join_segments(base: &Path, segments: &[String]) -> PathBuf {
    let mut p = base.to_path_buf();
    for s in segments {
        p.push(s);
    }
    p
}

fn ensure_dir_tracked(dir_path: &Path, created_dirs: &mut Vec<PathBuf>, stop_at_dir: &Path) {
    if dir_path.as_os_str().is_empty() || dir_path.exists() {
        return;
    }
    let mut to_record = Vec::new();
    let mut cur = dir_path.to_path_buf();
    while !cur.as_os_str().is_empty() && cur != stop_at_dir && !cur.exists() {
        to_record.push(cur.clone());
        match cur.parent() {
            Some(parent) if parent != cur => cur = parent.to_path_buf(),
            _ => break,
        }
    }
    if ensure_dir(dir_path).is_ok() {
        created_dirs.extend(to_record);
    }
}

pub fn get_manifest_path(map_dir: &Path) -> PathBuf {
    map_dir.join(".sync_manifest.json")
}

pub fn load_manifest(map_dir: &Path) -> SyncManifest {
    let manifest_path = get_manifest_path(map_dir);
    read_json::<SyncManifest>(&manifest_path).unwrap_or_default()
}

pub fn save_manifest(map_dir: &Path, manifest: &SyncManifest) {
    let _ = ensure_dir(map_dir);
    if let Err(err) = write_json_if_changed(&get_manifest_path(map_dir), manifest) {
        eprintln!("[SyncEngine] Failed to save manifest in {}: {err}", map_dir.display());
    }
}

pub fn scan_disk_scripts(map_dir: &Path) -> BTreeMap<String, DiskScript> {
    let mut results = BTreeMap::new();
    if !map_dir.exists() {
        return results;
    }

    fn scan(
        map_dir: &Path,
        dir: &Path,
        relative_path: &[String],
        results: &mut BTreeMap<String, DiskScript>,
    ) {
        let Ok(entries) = fs::read_dir(dir) else {
            return;
        };
        let mut sorted_entries: Vec<_> = entries.flatten().collect();
        sorted_entries.sort_by_key(|e| e.file_name());

        for entry in sorted_entries {
            let name_os = entry.file_name();
            let name = name_os.to_string_lossy().into_owned();
            if name.starts_with('.') || is_ignored_meta_filename(&name) {
                continue;
            }
            let full_path = entry.path();
            let Ok(ft) = entry.file_type() else {
                continue;
            };

            if ft.is_dir() {
                if let Ok(sub_entries) = fs::read_dir(&full_path) {
                    let mut init_name: Option<String> = None;
                    for se in sub_entries.flatten() {
                        let sn = se.file_name().to_string_lossy().into_owned();
                        if is_init_script_filename(&sn) {
                            init_name = Some(sn);
                            break;
                        }
                    }
                    if let Some(init_file) = init_name {
                        if let Some(parsed) = parse_script_filename(&init_file) {
                            let init_full = full_path.join(&init_file);
                            if let Ok(source) = fs::read_to_string(&init_full) {
                                let mut inst_path = relative_path.to_vec();
                                inst_path.push(name.clone());
                                let key = inst_path.join("/");
                                let rel_file = norm_rel(map_dir, &init_full).unwrap_or_default();
                                let hash = hash_text(&source);
                                results.insert(
                                    key,
                                    DiskScript {
                                        rel_file,
                                        full_path: init_full,
                                        path: inst_path,
                                        class_name: parsed.class_name,
                                        run_context: parsed.run_context,
                                        has_children: true,
                                        source,
                                        hash,
                                    },
                                );
                            }
                        }
                    }
                }
                let mut next_rel = relative_path.to_vec();
                next_rel.push(name);
                scan(map_dir, &full_path, &next_rel, results);
            } else if ft.is_file() {
                if name.starts_with("init.")
                    || matches!(
                        name.as_str(),
                        "model.json" | "gui.json" | "lighting.json" | "game_settings.json"
                    )
                {
                    continue;
                }
                if let Some(parsed) = parse_script_filename(&name) {
                    if let Ok(source) = fs::read_to_string(&full_path) {
                        let mut inst_path = relative_path.to_vec();
                        inst_path.push(parsed.name);
                        let key = inst_path.join("/");
                        let rel_file = norm_rel(map_dir, &full_path).unwrap_or_default();
                        let hash = hash_text(&source);
                        results.insert(
                            key,
                            DiskScript {
                                rel_file,
                                full_path,
                                path: inst_path,
                                class_name: parsed.class_name,
                                run_context: parsed.run_context,
                                has_children: false,
                                source,
                                hash,
                            },
                        );
                    }
                }
            }
        }
    }

    scan(map_dir, map_dir, &[], &mut results);
    results
}

pub fn reconcile_offline_changes(map_dir: &Path) -> ReconcileResult {
    if !map_dir.exists() || !get_manifest_path(map_dir).exists() {
        return ReconcileResult::default();
    }

    let mut manifest = load_manifest(map_dir);
    let disk_scripts = scan_disk_scripts(map_dir);
    let mut reconcile_updates = Vec::new();
    let mut reconcile_deletes = Vec::new();
    let mut manifest_dirty = false;

    let keys: Vec<String> = manifest.scripts.keys().cloned().collect();
    for key in keys {
        let entry = match manifest.scripts.get(&key) {
            Some(e) => e.clone(),
            None => continue,
        };
        if let Some(disk_item) = disk_scripts.get(&key) {
            if disk_item.hash != entry.hash {
                reconcile_updates.push(ReconcileUpdate {
                    kind: "update".to_string(),
                    path: disk_item.path.clone(),
                    class_name: disk_item.class_name.clone(),
                    run_context: disk_item.run_context.clone(),
                    source: disk_item.source.clone(),
                });
                manifest.scripts.insert(
                    key,
                    ManifestEntry {
                        path: disk_item.path.clone(),
                        rel_file: disk_item.rel_file.clone(),
                        hash: disk_item.hash.clone(),
                    },
                );
                manifest_dirty = true;
            }
        } else {
            let del_path = if entry.path.is_empty() {
                key.split('/').map(|s| s.to_string()).collect()
            } else {
                entry.path.clone()
            };
            reconcile_deletes.push(ReconcileDelete {
                kind: "delete".to_string(),
                path: del_path,
            });
            manifest.scripts.remove(&key);
            manifest_dirty = true;
        }
    }

    for (key, disk_item) in &disk_scripts {
        if !manifest.scripts.contains_key(key) {
            reconcile_updates.push(ReconcileUpdate {
                kind: "update".to_string(),
                path: disk_item.path.clone(),
                class_name: disk_item.class_name.clone(),
                run_context: disk_item.run_context.clone(),
                source: disk_item.source.clone(),
            });
            manifest.scripts.insert(
                key.clone(),
                ManifestEntry {
                    path: disk_item.path.clone(),
                    rel_file: disk_item.rel_file.clone(),
                    hash: disk_item.hash.clone(),
                },
            );
            manifest_dirty = true;
        }
    }

    if manifest_dirty {
        save_manifest(map_dir, &manifest);
    }

    ReconcileResult {
        reconcile_updates,
        reconcile_deletes,
    }
}

pub fn import_data_from_studio(
    map_dir: &Path,
    settings: &Settings,
    payload: &ImportPayload,
) -> ImportResult {
    let _ = ensure_dir(map_dir);

    let mut imported_count = 0usize;
    let mut modified_count = 0usize;
    let mut written_files_set: HashSet<PathBuf> = HashSet::new();
    let mut written_files: Vec<PathBuf> = Vec::new();
    let mut created_dirs: Vec<PathBuf> = Vec::new();
    let mut model_meta_map: Map<String, Value> = Map::new();
    let mut manifest = load_manifest(map_dir);

    let mut record_written = |p: PathBuf| {
        if written_files_set.insert(p.clone()) {
            written_files.push(p);
        }
    };

    // 1. Duplicate model detection (keyed by sanitized model name)
    let mut model_frequencies: HashMap<String, usize> = HashMap::new();
    for m in &payload.models {
        let raw_name = m
            .name
            .as_deref()
            .or_else(|| m.path.last().map(|s| s.as_str()));
        if let Some(rn) = raw_name {
            let clean = sanitize_name(rn);
            *model_frequencies.entry(clean).or_insert(0) += 1;
        }
    }

    let ignored_set: HashSet<String> = settings
        .ignored_model_names
        .iter()
        .map(|s| s.to_ascii_lowercase())
        .collect();

    let mut duplicate_warnings = Vec::new();
    for (name, count) in &model_frequencies {
        if *count >= settings.duplicate_threshold {
            let is_ignored = ignored_set.contains(&name.to_ascii_lowercase());
            duplicate_warnings.push(crate::map_manager::DuplicateWarning {
                name: name.clone(),
                count: *count,
                is_ignored,
            });
        }
    }

    // 2. Import scripts directly into mapDir/<Service>/...
    for item in &payload.scripts {
        if item.path.is_empty() {
            continue;
        }
        let path_segments: Vec<String> = item.path.iter().map(|s| sanitize_name(s)).collect();
        let script_name = path_segments.last().unwrap().clone();
        let parent_segments = &path_segments[..path_segments.len() - 1];

        let parent_dir = join_segments(map_dir, parent_segments);
        ensure_dir_tracked(&parent_dir, &mut created_dirs, map_dir);

        let run_ctx = item.run_context.as_deref();
        let ext = get_script_extension(&item.class_name, run_ctx);
        let target_file_path: PathBuf;

        if item.has_children {
            let script_folder = parent_dir.join(&script_name);
            ensure_dir_tracked(&script_folder, &mut created_dirs, map_dir);
            let init_name = get_init_filename(&item.class_name, run_ctx);
            target_file_path = script_folder.join(init_name);

            for old_ext in SCRIPT_EXTENSIONS {
                let flat_sibling = parent_dir.join(format!("{script_name}{old_ext}"));
                if flat_sibling.exists() {
                    if fs::remove_file(&flat_sibling).is_ok() {
                        record_written(flat_sibling);
                    }
                }
            }
            for old_ext in SCRIPT_EXTENSIONS {
                let cand_init = format!("init{old_ext}");
                if cand_init == init_name {
                    continue;
                }
                let stale_init = script_folder.join(cand_init);
                if stale_init.exists() {
                    if fs::remove_file(&stale_init).is_ok() {
                        record_written(stale_init);
                    }
                }
            }
        } else {
            target_file_path = parent_dir.join(format!("{script_name}{ext}"));
            for old_ext in SCRIPT_EXTENSIONS {
                if *old_ext == ext {
                    continue;
                }
                let stale_sibling = parent_dir.join(format!("{script_name}{old_ext}"));
                if stale_sibling.exists() {
                    if fs::remove_file(&stale_sibling).is_ok() {
                        record_written(stale_sibling);
                    }
                }
            }
        }

        let source = item.source.as_deref().unwrap_or("");
        let mut should_write = true;
        if target_file_path.exists() {
            if let Ok(existing) = fs::read_to_string(&target_file_path) {
                if existing == source {
                    should_write = false;
                } else {
                    modified_count += 1;
                }
            }
        } else {
            imported_count += 1;
        }

        if should_write {
            let _ = fs::write(&target_file_path, source.as_bytes());
            record_written(target_file_path.clone());
        }

        let manifest_key = path_segments.join("/");
        let rel_file = norm_rel(map_dir, &target_file_path).unwrap_or_default();
        manifest.scripts.insert(
            manifest_key,
            ManifestEntry {
                path: path_segments,
                rel_file,
                hash: hash_text(source),
            },
        );

        for c in &item.container_types {
            if !c.path.is_empty() && !c.class_name.is_empty() {
                model_meta_map.insert(c.path.clone(), Value::String(c.class_name.clone()));
            }
        }
    }

    // 3. Import Models directly into mapDir/Workspace/...
    let mut imported_models_count = 0usize;
    let mut grouped_duplicates: BTreeMap<String, Vec<Value>> = BTreeMap::new();

    if settings.import_models && !payload.models.is_empty() {
        // Count exact sanitized model paths so ambiguous duplicate sibling models never overwrite one shared model.json
        // and cause Studio to teleport the wrong instance.
        let mut model_path_counts: HashMap<String, usize> = HashMap::new();
        for m in &payload.models {
            if m.path.is_empty() {
                continue;
            }
            let key = m.path.iter().map(|s| sanitize_name(s)).collect::<Vec<_>>().join("/");
            *model_path_counts.entry(key).or_insert(0) += 1;
        }

        for m in &payload.models {
            if m.path.is_empty() {
                continue;
            }
            let path_segments: Vec<String> = m.path.iter().map(|s| sanitize_name(s)).collect();
            let path_key = path_segments.join("/");
            let model_name = path_segments.last().unwrap().clone();
            let is_ambiguous_path = model_path_counts.get(&path_key).copied().unwrap_or(0) > 1;
            let is_dup_heavy =
                model_frequencies.get(&model_name).copied().unwrap_or(0) >= settings.duplicate_threshold;
            let is_ignored = ignored_set.contains(&model_name.to_ascii_lowercase());

            if is_ambiguous_path || (is_dup_heavy && is_ignored) {
                if settings.group_duplicates {
                    grouped_duplicates.entry(model_name).or_default().push(serde_json::json!({
                        "path": m.path.join("/"),
                        "position": m.position,
                        "orientation": m.orientation,
                        "primaryPart": m.primary_part
                    }));
                }
                continue;
            }

            let model_folder = join_segments(map_dir, &path_segments);
            ensure_dir_tracked(&model_folder, &mut created_dirs, map_dir);

            if settings.import_model_locations
                && (m.position.is_some() || m.orientation.is_some() || m.primary_part.is_some())
            {
                let model_meta_path = model_folder.join("model.json");
                let model_obj = serde_json::json!({
                    "className": m.class_name.as_deref().unwrap_or("Model"),
                    "name": model_name,
                    "position": m.position.as_ref().cloned().unwrap_or_else(|| vec![0.0, 0.0, 0.0]),
                    "orientation": m.orientation.as_ref().cloned().unwrap_or_else(|| vec![0.0, 0.0, 0.0]),
                    "primaryPart": m.primary_part
                });
                if let Ok(changed) = write_json_if_changed(&model_meta_path, &model_obj) {
                    imported_models_count += 1;
                    if changed {
                        record_written(model_meta_path);
                    }
                }
            }
        }

        if !grouped_duplicates.is_empty() {
            let ws_dir = map_dir.join("Workspace");
            ensure_dir_tracked(&ws_dir, &mut created_dirs, map_dir);
            let catalog_path = ws_dir.join("_duplicates_catalog.json");
            let _ = write_json_if_changed(
                &catalog_path,
                &serde_json::json!({
                    "description": "Catalog of duplicate models grouped to prevent IDE folder flooding",
                    "duplicates": grouped_duplicates
                }),
            );
        }
    }

    // 4. Import GUI Declarative Trees
    let mut imported_guis_count = 0usize;
    for g in &payload.guis {
        let (Some(name), Some(tree)) = (g.name.as_deref(), g.tree.as_ref()) else {
            continue;
        };
        if name.is_empty() {
            continue;
        }
        let gui_folder = map_dir.join("StarterGui").join(sanitize_name(name));
        ensure_dir_tracked(&gui_folder, &mut created_dirs, map_dir);
        let gui_file_path = gui_folder.join("gui.json");
        if let Ok(changed) = write_json_if_changed(&gui_file_path, tree) {
            imported_guis_count += 1;
            if changed {
                record_written(gui_file_path);
            }
        }
    }

    // 5. Import Lighting Settings
    if let Some(ref lighting) = payload.lighting {
        if !lighting.is_null() {
            let lighting_dir = map_dir.join("Lighting");
            ensure_dir_tracked(&lighting_dir, &mut created_dirs, map_dir);
            let lighting_path = lighting_dir.join("lighting.json");
            if let Ok(true) = write_json_if_changed(&lighting_path, lighting) {
                record_written(lighting_path);
            }
        }
    }

    // 6. Import World Settings
    if let Some(ref world) = payload.world_settings {
        if !world.is_null() {
            let world_path = map_dir.join("game_settings.json");
            if let Ok(true) = write_json_if_changed(&world_path, world) {
                record_written(world_path);
            }
        }
    }

    // Save structure metadata & prune stale manifest entries
    if !model_meta_map.is_empty() {
        let meta_path = map_dir.join(".structure_meta.json");
        let mut merged_meta = read_json::<Map<String, Value>>(&meta_path).unwrap_or_default();
        let mut meta_changed = false;
        for (k, v) in model_meta_map {
            if merged_meta.get(&k) != Some(&v) {
                merged_meta.insert(k, v);
                meta_changed = true;
            }
        }
        if meta_changed {
            let _ = write_json_if_changed(&meta_path, &merged_meta);
        }
    }

    manifest
        .scripts
        .retain(|_, entry| !entry.rel_file.is_empty() && map_dir.join(&entry.rel_file).exists());

    save_manifest(map_dir, &manifest);

    ImportResult {
        total_processed: payload.scripts.len(),
        imported_count,
        modified_count,
        imported_models_count,
        imported_guis_count,
        written_files_count: written_files.len(),
        written_files,
        created_dirs,
        duplicate_warnings,
    }
}

pub fn export_scripts_to_studio(map_dir: &Path) -> ExportResult {
    if !map_dir.exists() {
        return ExportResult::default();
    }

    let mut script_results = Vec::new();
    let mut model_results = Vec::new();
    let mut gui_results = Vec::new();
    let meta_path = map_dir.join(".structure_meta.json");
    let structure_meta = read_json::<Map<String, Value>>(&meta_path).unwrap_or_default();

    fn scan(
        dir: &Path,
        relative_path: &[String],
        script_results: &mut Vec<ExportScriptItem>,
        model_results: &mut Vec<ExportModelItem>,
        gui_results: &mut Vec<ExportGuiItem>,
    ) {
        let Ok(entries) = fs::read_dir(dir) else {
            return;
        };
        let mut sorted: Vec<_> = entries.flatten().collect();
        sorted.sort_by_key(|e| e.file_name());

        for entry in sorted {
            let name = entry.file_name().to_string_lossy().into_owned();
            if name.starts_with('.') || is_ignored_meta_filename(&name) {
                continue;
            }
            let full_path = entry.path();
            let Ok(ft) = entry.file_type() else {
                continue;
            };

            if ft.is_dir() {
                let mut child_path = relative_path.to_vec();
                child_path.push(name);

                let model_file = full_path.join("model.json");
                if model_file.exists() {
                    if let Some(model_data) = read_json::<Value>(&model_file) {
                        let class_name = model_data
                            .get("className")
                            .and_then(|v| v.as_str())
                            .unwrap_or("Model")
                            .to_string();
                        model_results.push(ExportModelItem {
                            path: child_path.clone(),
                            class_name,
                            position: model_data.get("position").cloned(),
                            orientation: model_data.get("orientation").cloned(),
                            primary_part: model_data.get("primaryPart").cloned(),
                        });
                    }
                }

                let gui_file = full_path.join("gui.json");
                if gui_file.exists() {
                    if let Some(gui_tree) = read_json::<Value>(&gui_file) {
                        gui_results.push(ExportGuiItem {
                            path: child_path.clone(),
                            gui_tree,
                        });
                    }
                }

                if let Ok(sub_entries) = fs::read_dir(&full_path) {
                    let mut init_name: Option<String> = None;
                    for se in sub_entries.flatten() {
                        let sn = se.file_name().to_string_lossy().into_owned();
                        if is_init_script_filename(&sn) {
                            init_name = Some(sn);
                            break;
                        }
                    }
                    if let Some(init_file) = init_name {
                        if let Some(parsed) = parse_script_filename(&init_file) {
                            if let Ok(source) = fs::read_to_string(full_path.join(&init_file)) {
                                script_results.push(ExportScriptItem {
                                    path: child_path.clone(),
                                    class_name: parsed.class_name,
                                    run_context: parsed.run_context,
                                    has_children: true,
                                    source,
                                });
                            }
                        }
                    }
                }

                scan(
                    &full_path,
                    &child_path,
                    script_results,
                    model_results,
                    gui_results,
                );
            } else if ft.is_file() {
                if name.starts_with("init.")
                    || matches!(
                        name.as_str(),
                        "model.json" | "gui.json" | "lighting.json" | "game_settings.json"
                    )
                {
                    continue;
                }
                if let Some(parsed) = parse_script_filename(&name) {
                    if let Ok(source) = fs::read_to_string(&full_path) {
                        let mut inst_path = relative_path.to_vec();
                        inst_path.push(parsed.name);
                        script_results.push(ExportScriptItem {
                            path: inst_path,
                            class_name: parsed.class_name,
                            run_context: parsed.run_context,
                            has_children: false,
                            source,
                        });
                    }
                }
            }
        }
    }

    scan(
        map_dir,
        &[],
        &mut script_results,
        &mut model_results,
        &mut gui_results,
    );

    let lighting_path = map_dir.join("Lighting").join("lighting.json");
    let lighting = if lighting_path.exists() {
        read_json::<Value>(&lighting_path)
    } else {
        None
    };

    let world_path = map_dir.join("game_settings.json");
    let world_settings = if world_path.exists() {
        read_json::<Value>(&world_path)
    } else {
        None
    };

    ExportResult {
        scripts: script_results,
        models: model_results,
        guis: gui_results,
        lighting,
        world_settings,
        structure_meta,
    }
}

pub fn resolve_instance_path_from_file(
    map_dir: &Path,
    file_path: &Path,
) -> Option<ResolvedFileTarget> {
    let rel = norm_rel(map_dir, file_path)?;
    if rel.is_empty() || rel.starts_with("..") {
        return None;
    }

    let parts: Vec<String> = rel
        .split('/')
        .filter(|s| !s.is_empty())
        .map(|s| s.to_string())
        .collect();
    let file_name = parts.last()?.clone();

    if file_name.starts_with('.') || is_ignored_meta_filename(&file_name) {
        return None;
    }

    let parent_parts = parts[..parts.len() - 1].to_vec();

    if file_name == "gui.json" {
        return Some(ResolvedFileTarget::Gui { path: parent_parts });
    }
    if file_name == "lighting.json" {
        return Some(ResolvedFileTarget::Lighting {
            path: vec!["Lighting".to_string()],
        });
    }
    if file_name == "game_settings.json" {
        return Some(ResolvedFileTarget::GameSettings {
            path: vec!["Workspace".to_string()],
        });
    }
    if file_name == "model.json" {
        return Some(ResolvedFileTarget::Model { path: parent_parts });
    }

    if file_name.starts_with("init.") {
        let parsed = parse_script_filename(&file_name)?;
        return Some(ResolvedFileTarget::Script {
            is_init: true,
            path: parent_parts,
            class_name: parsed.class_name,
            run_context: parsed.run_context,
        });
    }

    let parsed = parse_script_filename(&file_name)?;
    let mut inst_path = parent_parts;
    inst_path.push(parsed.name);

    Some(ResolvedFileTarget::Script {
        is_init: false,
        path: inst_path,
        class_name: parsed.class_name,
        run_context: parsed.run_context,
    })
}

pub fn create_folder_in_ide(map_dir: &Path, path_array: &[String]) -> CreateFolderResult {
    if path_array.is_empty() {
        return CreateFolderResult {
            success: false,
            already_existed: false,
            folder_path: None,
        };
    }
    let path_segments: Vec<String> = path_array.iter().map(|s| sanitize_name(s)).collect();
    let target_dir = join_segments(map_dir, &path_segments);
    let already_existed = target_dir.exists();
    if ensure_dir(&target_dir).is_err() {
        return CreateFolderResult {
            success: false,
            already_existed,
            folder_path: None,
        };
    }
    CreateFolderResult {
        success: true,
        already_existed,
        folder_path: Some(target_dir),
    }
}

pub fn rename_instance_in_ide(
    map_dir: &Path,
    old_path_array: &[String],
    new_path_array: &[String],
) -> RenameResult {
    if old_path_array.is_empty() || new_path_array.is_empty() {
        return RenameResult {
            success: false,
            renamed_paths: Vec::new(),
            old_segments: Vec::new(),
            new_segments: Vec::new(),
        };
    }

    let old_segments: Vec<String> = old_path_array.iter().map(|s| sanitize_name(s)).collect();
    let new_segments: Vec<String> = new_path_array.iter().map(|s| sanitize_name(s)).collect();

    let old_name = old_segments.last().unwrap();
    let new_name = new_segments.last().unwrap();

    let old_parent_dir = join_segments(map_dir, &old_segments[..old_segments.len() - 1]);
    let new_parent_dir = join_segments(map_dir, &new_segments[..new_segments.len() - 1]);
    let _ = ensure_dir(&new_parent_dir);

    let mut renamed = false;
    let mut renamed_paths = Vec::new();
    let mut manifest = load_manifest(map_dir);
    let old_prefix = old_segments.join("/");
    let new_prefix = new_segments.join("/");

    // 1. Rename any matching script files
    for ext in SCRIPT_EXTENSIONS {
        let old_file = old_parent_dir.join(format!("{old_name}{ext}"));
        let new_file = new_parent_dir.join(format!("{new_name}{ext}"));
        if old_file == new_file {
            continue;
        }
        if old_file.exists() {
            match safe_rename(&old_file, &new_file) {
                Ok(()) => {
                    renamed = true;
                    println!(
                        "[SyncEngine] Renamed script file in IDE: {} -> {}",
                        old_file.display(),
                        new_file.display()
                    );
                    renamed_paths.push(RenamedPathPair {
                        from: old_file,
                        to: new_file,
                    });
                }
                Err(err) => {
                    eprintln!(
                        "[SyncEngine] Could not rename {} to {}: {err}",
                        old_file.display(),
                        new_file.display()
                    );
                }
            }
        }
    }

    // 2. Rename directory if one exists (folder, init script folder, GUI, or model)
    let old_folder = old_parent_dir.join(old_name);
    let new_folder = new_parent_dir.join(new_name);
    if old_folder != new_folder && old_folder.is_dir() {
        match safe_rename(&old_folder, &new_folder) {
            Ok(()) => {
                renamed = true;
                println!(
                    "[SyncEngine] Renamed directory in IDE: {} -> {}",
                    old_folder.display(),
                    new_folder.display()
                );
                renamed_paths.push(RenamedPathPair {
                    from: old_folder,
                    to: new_folder,
                });
            }
            Err(err) => {
                eprintln!(
                    "[SyncEngine] Could not rename folder {} to {}: {err}",
                    old_folder.display(),
                    new_folder.display()
                );
            }
        }
    }

    // 3. Update manifest entries matching oldPrefix or oldPrefix + '/'
    let mut manifest_dirty = false;
    let mut updated_scripts = BTreeMap::new();
    let old_prefix_slash = format!("{old_prefix}/");

    for (k, entry) in manifest.scripts {
        if k == old_prefix {
            let new_rel_file = if entry.rel_file.starts_with(&old_prefix) {
                format!("{new_prefix}{}", &entry.rel_file[old_prefix.len()..])
            } else {
                let ext = Path::new(&entry.rel_file)
                    .extension()
                    .and_then(|e| e.to_str())
                    .map(|e| format!(".{e}"))
                    .unwrap_or_else(|| ".luau".to_string());
                format!("{new_prefix}{ext}")
            };
            updated_scripts.insert(
                new_prefix.clone(),
                ManifestEntry {
                    path: new_segments.clone(),
                    rel_file: new_rel_file,
                    hash: entry.hash,
                },
            );
            manifest_dirty = true;
        } else if k.starts_with(&old_prefix_slash) {
            let rest = &k[old_prefix.len()..];
            let new_key = format!("{new_prefix}{rest}");
            let new_rel_file = if entry.rel_file.starts_with(&old_prefix_slash) {
                format!("{new_prefix}{}", &entry.rel_file[old_prefix.len()..])
            } else {
                entry.rel_file
            };
            let new_path_segs: Vec<String> = new_key.split('/').map(|s| s.to_string()).collect();
            updated_scripts.insert(
                new_key,
                ManifestEntry {
                    path: new_path_segs,
                    rel_file: new_rel_file,
                    hash: entry.hash,
                },
            );
            manifest_dirty = true;
        } else {
            updated_scripts.insert(k, entry);
        }
    }

    if manifest_dirty {
        manifest.scripts = updated_scripts;
        save_manifest(map_dir, &manifest);
    }

    // 4. Update .structure_meta.json keys
    let meta_path = map_dir.join(".structure_meta.json");
    if meta_path.exists() {
        if let Some(existing_meta) = read_json::<Map<String, Value>>(&meta_path) {
            let mut meta_dirty = false;
            let mut updated_meta = Map::new();
            for (mk, mv) in existing_meta {
                if mk == old_prefix {
                    updated_meta.insert(new_prefix.clone(), mv);
                    meta_dirty = true;
                } else if mk.starts_with(&old_prefix_slash) {
                    let new_mk = format!("{new_prefix}{}", &mk[old_prefix.len()..]);
                    updated_meta.insert(new_mk, mv);
                    meta_dirty = true;
                } else {
                    updated_meta.insert(mk, mv);
                }
            }
            if meta_dirty {
                let _ = write_json_atomic(&meta_path, &updated_meta);
            }
        }
    }

    RenameResult {
        success: renamed,
        renamed_paths,
        old_segments,
        new_segments,
    }
}

pub fn get_candidate_paths(map_dir: &Path, path_array: &[String]) -> Vec<PathBuf> {
    if path_array.is_empty() {
        return Vec::new();
    }
    let path_segments: Vec<String> = path_array.iter().map(|s| sanitize_name(s)).collect();
    let instance_name = path_segments.last().unwrap();
    let parent_dir = join_segments(map_dir, &path_segments[..path_segments.len() - 1]);
    let mut candidates: Vec<PathBuf> = SCRIPT_EXTENSIONS
        .iter()
        .map(|ext| parent_dir.join(format!("{instance_name}{ext}")))
        .collect();
    candidates.push(parent_dir.join(instance_name));
    candidates
}

pub fn delete_instance_from_ide(map_dir: &Path, path_array: &[String]) -> DeleteResult {
    if path_array.is_empty() {
        return DeleteResult {
            success: false,
            deleted_paths: Vec::new(),
        };
    }

    let path_segments: Vec<String> = path_array.iter().map(|s| sanitize_name(s)).collect();
    let instance_name = path_segments.last().unwrap();
    let parent_dir = join_segments(map_dir, &path_segments[..path_segments.len() - 1]);

    let mut deleted = false;
    let mut deleted_paths = Vec::new();

    for ext in SCRIPT_EXTENSIONS {
        let candidate = parent_dir.join(format!("{instance_name}{ext}"));
        if candidate.exists() {
            match fs::remove_file(&candidate) {
                Ok(()) => {
                    deleted = true;
                    println!("[SyncEngine] Deleted script file: {}", candidate.display());
                    deleted_paths.push(candidate);
                }
                Err(err) => {
                    eprintln!("[SyncEngine] Could not delete {}: {err}", candidate.display());
                }
            }
        }
    }

    let folder_candidate = parent_dir.join(instance_name);
    if folder_candidate.is_dir() {
        match fs::remove_dir_all(&folder_candidate) {
            Ok(()) => {
                deleted = true;
                println!("[SyncEngine] Deleted folder: {}", folder_candidate.display());
                deleted_paths.push(folder_candidate);
            }
            Err(err) => {
                eprintln!(
                    "[SyncEngine] Could not delete folder {}: {err}",
                    folder_candidate.display()
                );
            }
        }
    }

    let mut manifest = load_manifest(map_dir);
    let prefix = path_segments.join("/");
    let prefix_slash = format!("{prefix}/");
    let before_len = manifest.scripts.len();
    manifest
        .scripts
        .retain(|k, _| k != &prefix && !k.starts_with(&prefix_slash));
    if manifest.scripts.len() != before_len {
        save_manifest(map_dir, &manifest);
    }

    let meta_path = map_dir.join(".structure_meta.json");
    if meta_path.exists() {
        if let Some(mut existing_meta) = read_json::<Map<String, Value>>(&meta_path) {
            let meta_before = existing_meta.len();
            existing_meta.retain(|k, _| k != &prefix && !k.starts_with(&prefix_slash));
            if existing_meta.len() != meta_before {
                let _ = write_json_atomic(&meta_path, &existing_meta);
            }
        }
    }

    DeleteResult {
        success: deleted,
        deleted_paths,
    }
}

pub fn update_script_from_studio(map_dir: &Path, item: &UpdateScriptInput) -> UpdateScriptResult {
    if item.path.is_empty() {
        return UpdateScriptResult {
            success: false,
            file_path: None,
            touched_paths: Vec::new(),
            path_segments: Vec::new(),
            has_children: false,
            class_name: item.class_name.clone(),
            run_context: item
                .run_context
                .clone()
                .unwrap_or_else(|| "Legacy".to_string()),
        };
    }

    let path_segments: Vec<String> = item.path.iter().map(|s| sanitize_name(s)).collect();
    let script_name = path_segments.last().unwrap().clone();
    let parent_segments = &path_segments[..path_segments.len() - 1];
    let mut touched_paths = Vec::new();
    let mut manifest = load_manifest(map_dir);

    // Promote any flat ancestor script file to <seg>/init.<ext> if a child is added under it
    for i in 1..=parent_segments.len() {
        let anc_segments = &parent_segments[..i];
        let anc_name = anc_segments.last().unwrap();
        let anc_parent_dir = join_segments(map_dir, &anc_segments[..anc_segments.len() - 1]);
        let anc_folder = anc_parent_dir.join(anc_name);

        for old_ext in SCRIPT_EXTENSIONS {
            let flat_anc_file = anc_parent_dir.join(format!("{anc_name}{old_ext}"));
            if flat_anc_file.is_file() {
                let parsed_anc = parse_script_filename(&format!("{anc_name}{old_ext}"));
                let init_name = parsed_anc
                    .as_ref()
                    .map(|p| get_init_filename(&p.class_name, Some(&p.run_context)))
                    .unwrap_or("init.server.luau");
                let _ = ensure_dir(&anc_folder);
                let init_dst = anc_folder.join(init_name);

                if let Ok(anc_content) = fs::read_to_string(&flat_anc_file) {
                    let move_ok = if !init_dst.exists() {
                        fs::rename(&flat_anc_file, &init_dst).is_ok()
                    } else {
                        fs::remove_file(&flat_anc_file).is_ok()
                    };
                    if move_ok {
                        let anc_key = anc_segments.join("/");
                        let rel_file = norm_rel(map_dir, &init_dst).unwrap_or_default();
                        manifest.scripts.insert(
                            anc_key,
                            ManifestEntry {
                                path: anc_segments.to_vec(),
                                rel_file,
                                hash: hash_text(&anc_content),
                            },
                        );
                        touched_paths.push(flat_anc_file);
                        touched_paths.push(anc_folder);
                        touched_paths.push(init_dst);
                    }
                }
                break;
            }
        }
    }

    let parent_dir = join_segments(map_dir, parent_segments);
    let _ = ensure_dir(&parent_dir);

    let run_ctx_opt = item.run_context.as_deref();
    let ext = get_script_extension(&item.class_name, run_ctx_opt);
    let mut has_children = item.has_children;

    let script_folder = parent_dir.join(&script_name);
    if script_folder.is_dir() {
        let folder_has_init = fs::read_dir(&script_folder)
            .ok()
            .map(|rd| {
                rd.flatten()
                    .any(|e| is_init_script_filename(&e.file_name().to_string_lossy()))
            })
            .unwrap_or(false);
        if folder_has_init || has_children {
            has_children = true;
        }
    }

    let target_file_path = if has_children {
        let _ = ensure_dir(&script_folder);
        let init_name = get_init_filename(&item.class_name, run_ctx_opt);
        let target = script_folder.join(init_name);
        touched_paths.push(script_folder.clone());

        for old_ext in SCRIPT_EXTENSIONS {
            let flat_sibling = parent_dir.join(format!("{script_name}{old_ext}"));
            if flat_sibling.exists() && fs::remove_file(&flat_sibling).is_ok() {
                touched_paths.push(flat_sibling);
            }
        }
        for old_ext in SCRIPT_EXTENSIONS {
            let cand_init = format!("init{old_ext}");
            if cand_init == init_name {
                continue;
            }
            let stale_init = script_folder.join(cand_init);
            if stale_init.exists() && fs::remove_file(&stale_init).is_ok() {
                touched_paths.push(stale_init);
            }
        }
        target
    } else {
        let target = parent_dir.join(format!("{script_name}{ext}"));
        for old_ext in SCRIPT_EXTENSIONS {
            if *old_ext == ext {
                continue;
            }
            let stale_sibling = parent_dir.join(format!("{script_name}{old_ext}"));
            if stale_sibling.exists() && fs::remove_file(&stale_sibling).is_ok() {
                touched_paths.push(stale_sibling);
            }
        }
        target
    };

    let write_ok = fs::write(&target_file_path, item.source.as_bytes()).is_ok();
    if !write_ok {
        return UpdateScriptResult {
            success: false,
            file_path: None,
            touched_paths,
            path_segments,
            has_children,
            class_name: item.class_name.clone(),
            run_context: item
                .run_context
                .clone()
                .unwrap_or_else(|| "Legacy".to_string()),
        };
    }
    touched_paths.push(target_file_path.clone());
    println!(
        "[SyncEngine] Updated script in IDE from Studio: {}",
        target_file_path.display()
    );

    let rel_file = norm_rel(map_dir, &target_file_path).unwrap_or_default();
    manifest.scripts.insert(
        path_segments.join("/"),
        ManifestEntry {
            path: path_segments.clone(),
            rel_file,
            hash: hash_text(&item.source),
        },
    );
    save_manifest(map_dir, &manifest);

    UpdateScriptResult {
        success: true,
        file_path: Some(target_file_path),
        touched_paths,
        path_segments,
        has_children,
        class_name: if item.class_name.is_empty() {
            "Script".to_string()
        } else {
            item.class_name.clone()
        },
        run_context: item
            .run_context
            .clone()
            .unwrap_or_else(|| "Legacy".to_string()),
    }
}
