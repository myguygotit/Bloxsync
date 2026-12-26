use crate::config::{ConfigManager, Settings, AUTO_FETCH_ON_STARTUP};
use crate::dashboard;
use crate::file_watcher::{FileWatcher, SyncEvent};
use crate::map_manager::{MapManager, MapQuery, MapRecord, ResolvedMap, SyncSummary};
use crate::plugin_installer;
use crate::sync_engine::{
    self, ImportGuiItem, ImportModelItem, ImportPayload, ImportScriptItem, UpdateScriptInput,
};
use crate::utils::{
    deserialize_opt_string_or_num, deserialize_vec_lenient, ensure_dir, is_path_inside,
    normalize_lexical, now_iso, value_to_string,
};
use axum::body::Bytes;
use axum::extract::{DefaultBodyLimit, Query, State};
use axum::http::{header, HeaderMap, Method, StatusCode};
use axum::response::{Html, IntoResponse, Response};
use axum::routing::{get, post};
use axum::{Json, Router};
use serde::{de::DeserializeOwned, Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashMap, HashSet, VecDeque};
use std::io;
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr};
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::net::TcpListener;
use tokio::sync::watch;
use tokio::task::JoinHandle;
use tower_http::cors::{Any, CorsLayer};

const CLIENT_STALE_MS: u64 = 25_000;
const PLAYTEST_STALE_MS: u64 = 12_000;
const MAX_ACTIVITY_LOGS: usize = 200;
const MAX_BODY_BYTES: usize = 50 * 1024 * 1024;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ActivityLogEntry {
    pub id: u64,
    pub timestamp: String,
    pub level: String,
    pub message: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ConnectedClientInfo {
    pub client_id: String,
    pub map_key: String,
    pub place_id: String,
    pub place_name: String,
    pub folder_name: String,
    #[serde(skip_serializing)]
    pub map_dir: PathBuf,
    pub is_play_mode: bool,
    pub last_seen_at: u64,
    #[serde(skip_serializing)]
    pub last_seen_instant: Instant,
}

#[derive(Debug, Clone)]
struct PlaytestState {
    active: bool,
    updated_at: Instant,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ActiveMapSummary {
    pub map_key: String,
    pub place_id: String,
    pub place_name: String,
    pub folder_name: String,
    pub last_synced_at: Option<String>,
    pub duplicate_warnings: Vec<crate::map_manager::DuplicateWarning>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LastActiveMapSummary {
    pub map_key: String,
    pub place_id: String,
    pub place_name: String,
    pub folder_name: String,
    pub last_synced_at: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct StatusSnapshot {
    pub server: String,
    pub version: String,
    pub status: String,
    pub server_instance_id: String,
    pub root_dir: PathBuf,
    pub maps_dir: PathBuf,
    pub settings: Settings,
    pub active_map: Option<ActiveMapSummary>,
    pub last_active_map: Option<LastActiveMapSummary>,
    pub all_maps_count: usize,
    pub connected_studio_count: usize,
    pub connected_studios: Vec<ConnectedClientInfo>,
    pub latest_log_id: u64,
    pub recent_logs: Vec<ActivityLogEntry>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct MapsSnapshot {
    pub maps_dir: PathBuf,
    pub active_place_id: Option<String>,
    pub last_active_place_id: Option<String>,
    pub connected_studio_count: usize,
    pub connected_map_keys: Vec<String>,
    pub maps: BTreeMap<String, MapRecord>,
}

pub struct AppState {
    pub config: Arc<ConfigManager>,
    pub map_manager: Arc<MapManager>,
    pub file_watcher: Arc<FileWatcher>,
    connected_clients: Mutex<HashMap<String, ConnectedClientInfo>>,
    playtest_states: Mutex<HashMap<String, PlaytestState>>,
    activity_log: Mutex<VecDeque<ActivityLogEntry>>,
    next_log_id: AtomicU64,
    start_instant: Instant,
}

impl AppState {
    pub fn new(config: Arc<ConfigManager>) -> Arc<Self> {
        let map_manager = Arc::new(MapManager::new(Arc::clone(&config)));
        let file_watcher = Arc::new(FileWatcher::new());

        let state = Arc::new(Self {
            config,
            map_manager,
            file_watcher,
            connected_clients: Mutex::new(HashMap::new()),
            playtest_states: Mutex::new(HashMap::new()),
            activity_log: Mutex::new(VecDeque::new()),
            next_log_id: AtomicU64::new(1),
            start_instant: Instant::now(),
        });

        let weak = Arc::downgrade(&state);
        state.file_watcher.set_event_observer(Some(Arc::new(move |_dir, ev| {
            let Some(st) = weak.upgrade() else {
                return;
            };
            if ev.origin_client_id.is_some() {
                return;
            }
            let p = ev
                .path
                .as_ref()
                .map(|parts| parts.join("."))
                .unwrap_or_default();
            match ev.kind.as_str() {
                "update" => st.push_activity("info", &format!("IDE -> Studio: Updated {p}")),
                "delete" => st.push_activity("del", &format!("IDE -> Studio: Deleted {p}")),
                "folder_create" => {
                    st.push_activity("ok", &format!("IDE -> Studio: Created folder {p}"))
                }
                "gui_update" => {
                    st.push_activity("info", &format!("IDE -> Studio: Updated GUI {p}"))
                }
                "model_update" => {
                    st.push_activity("info", &format!("IDE -> Studio: Updated Model {p}"))
                }
                "lighting_update" => st.push_activity("info", "IDE -> Studio: Updated Lighting"),
                "game_settings_update" => {
                    st.push_activity("info", "IDE -> Studio: Updated Game Settings")
                }
                _ => {}
            }
        })));

        state
    }

    pub fn push_activity(&self, level: &str, message: &str) {
        if message.is_empty() {
            return;
        }
        let id = self.next_log_id.fetch_add(1, Ordering::Relaxed);
        let entry = ActivityLogEntry {
            id,
            timestamp: now_iso(),
            level: if level.is_empty() {
                "info".to_string()
            } else {
                level.to_string()
            },
            message: message.to_string(),
        };
        let mut logs = self.activity_log.lock().expect("activity_log lock poisoned");
        logs.push_back(entry);
        if logs.len() > MAX_ACTIVITY_LOGS {
            logs.pop_front();
        }
    }

    fn logs_since(&self, since_id: u64) -> (u64, Vec<ActivityLogEntry>) {
        let logs = self.activity_log.lock().expect("activity_log lock poisoned");
        let latest = self.next_log_id.load(Ordering::Relaxed).saturating_sub(1);
        let filtered = logs.iter().filter(|e| e.id > since_id).cloned().collect();
        (latest, filtered)
    }

    fn prune_stale_clients(&self) {
        let now = Instant::now();
        let stale_dur = Duration::from_millis(CLIENT_STALE_MS);
        let removed: Vec<String> = {
            let mut clients = self
                .connected_clients
                .lock()
                .expect("connected_clients lock poisoned");
            let mut removed_names = Vec::new();
            clients.retain(|_, info| {
                if now.saturating_duration_since(info.last_seen_instant) > stale_dur {
                    removed_names.push(info.place_name.clone());
                    false
                } else {
                    true
                }
            });
            removed_names
        };
        for name in removed {
            let label = if name.is_empty() { "Studio" } else { &name };
            self.push_activity("info", &format!("Disconnected from \"{label}\" (timeout)"));
        }
    }

    fn touch_client(
        &self,
        client_id: &str,
        map_key: &str,
        place_id: &str,
        place_name: &str,
        folder_name: &str,
        map_dir: PathBuf,
        is_play_mode: bool,
    ) {
        if client_id.is_empty() {
            return;
        }
        self.prune_stale_clients();
        let now = Instant::now();
        let ms = now
            .saturating_duration_since(self.start_instant)
            .as_millis() as u64;
        let mut clients = self
            .connected_clients
            .lock()
            .expect("connected_clients lock poisoned");
        clients.insert(
            client_id.to_string(),
            ConnectedClientInfo {
                client_id: client_id.to_string(),
                map_key: map_key.to_string(),
                place_id: place_id.to_string(),
                place_name: place_name.to_string(),
                folder_name: folder_name.to_string(),
                map_dir,
                is_play_mode,
                last_seen_at: ms,
                last_seen_instant: now,
            },
        );
    }

    fn is_single_studio_playtesting(&self, map_key: &str, current_client_id: Option<&str>) -> bool {
        if map_key.is_empty() {
            return false;
        }
        self.prune_stale_clients();
        let now = Instant::now();
        let active_play = {
            let mut states = self
                .playtest_states
                .lock()
                .expect("playtest_states lock poisoned");
            match states.get(map_key) {
                Some(st) if st.active => {
                    if now.saturating_duration_since(st.updated_at)
                        > Duration::from_millis(PLAYTEST_STALE_MS)
                    {
                        states.remove(map_key);
                        false
                    } else {
                        true
                    }
                }
                _ => false,
            }
        };
        if !active_play {
            return false;
        }
        let clients = self
            .connected_clients
            .lock()
            .expect("connected_clients lock poisoned");
        let other_count = clients
            .values()
            .filter(|c| c.map_key == map_key && Some(c.client_id.as_str()) != current_client_id)
            .count();
        other_count == 0
    }

    pub fn get_active_clients_list(&self) -> Vec<ConnectedClientInfo> {
        self.prune_stale_clients();
        let clients = self
            .connected_clients
            .lock()
            .expect("connected_clients lock poisoned");
        clients.values().cloned().collect()
    }

    pub fn get_live_active_map(&self) -> Option<ActiveMapSummary> {
        self.prune_stale_clients();
        let latest_client = {
            let clients = self
                .connected_clients
                .lock()
                .expect("connected_clients lock poisoned");
            clients
                .values()
                .max_by_key(|c| c.last_seen_instant)
                .cloned()?
        };

        if let Some(found) = self.map_manager.find_by_key(&latest_client.map_key) {
            let rec = found.map_record;
            return Some(ActiveMapSummary {
                map_key: if rec.map_key.is_empty() {
                    rec.place_id.clone()
                } else {
                    rec.map_key
                },
                place_id: rec.place_id,
                place_name: rec.place_name,
                folder_name: rec.folder_name,
                last_synced_at: rec.last_synced_at,
                duplicate_warnings: rec.duplicate_warnings,
            });
        }

        Some(ActiveMapSummary {
            map_key: latest_client.map_key,
            place_id: latest_client.place_id,
            place_name: latest_client.place_name,
            folder_name: latest_client.folder_name,
            last_synced_at: None,
            duplicate_warnings: Vec::new(),
        })
    }

    pub fn status_snapshot(&self) -> StatusSnapshot {
        let active_studios = self.get_active_clients_list();
        let live_map = self.get_live_active_map();
        let last_map = self.map_manager.get_active_map().map(|m| LastActiveMapSummary {
            map_key: if m.map_key.is_empty() {
                m.place_id.clone()
            } else {
                m.map_key
            },
            place_id: m.place_id,
            place_name: m.place_name,
            folder_name: m.folder_name,
            last_synced_at: m.last_synced_at,
        });
        let all_maps_count = self.map_manager.get_all_maps().len();
        let latest_log_id = self.next_log_id.load(Ordering::Relaxed).saturating_sub(1);
        let recent_logs: Vec<ActivityLogEntry> = {
            let logs = self.activity_log.lock().expect("activity_log lock poisoned");
            let start = logs.len().saturating_sub(50);
            logs.iter().skip(start).cloned().collect()
        };

        StatusSnapshot {
            server: "BloxSync".to_string(),
            version: "2.0.0".to_string(),
            status: "online".to_string(),
            server_instance_id: self.file_watcher.server_instance_id(),
            root_dir: self.config.get_root_dir(),
            maps_dir: self.config.get_maps_dir(),
            settings: self.config.get_settings(),
            active_map: live_map,
            last_active_map: last_map,
            all_maps_count,
            connected_studio_count: active_studios.len(),
            connected_studios: active_studios,
            latest_log_id,
            recent_logs,
        }
    }

    pub fn maps_snapshot(&self) -> MapsSnapshot {
        let active_studios = self.get_active_clients_list();
        let connected_map_keys: Vec<String> = active_studios
            .iter()
            .filter(|c| !c.map_key.is_empty())
            .map(|c| c.map_key.clone())
            .collect::<HashSet<_>>()
            .into_iter()
            .collect();
        let live_map = self.get_live_active_map();
        let reg = self.map_manager.get_registry();

        MapsSnapshot {
            maps_dir: self.config.get_maps_dir(),
            active_place_id: live_map.map(|m| m.place_id),
            last_active_place_id: reg.active_place_id,
            connected_studio_count: active_studios.len(),
            connected_map_keys,
            maps: reg.maps,
        }
    }

    pub fn update_settings_and_reset(&self, patch: &Value, quiet_log: Option<&str>) -> io::Result<Settings> {
        let prev_maps_dir = normalize_lexical(&self.config.get_maps_dir());
        let updated = self.config.update_settings(patch)?;
        let next_maps_dir = normalize_lexical(&self.config.get_maps_dir());

        if prev_maps_dir != next_maps_dir {
            self.file_watcher.close_all();
            self.file_watcher.reset_instance_id();
            self.connected_clients
                .lock()
                .expect("connected_clients lock poisoned")
                .clear();
            self.playtest_states
                .lock()
                .expect("playtest_states lock poisoned")
                .clear();
            self.push_activity(
                "info",
                &format!("Maps directory changed to {}", next_maps_dir.display()),
            );
        } else if let Some(msg) = quiet_log {
            self.push_activity("info", msg);
        }
        self.map_manager.init();
        Ok(updated)
    }

    pub fn open_folder(&self, is_root: bool, folder_name: Option<&str>) -> Result<PathBuf, (StatusCode, String)> {
        let maps_dir = self.map_manager.maps_dir();
        let target_dir = if is_root {
            maps_dir
        } else if let Some(name) = folder_name.filter(|s| !s.is_empty()) {
            let candidate = maps_dir.join(name);
            if !is_path_inside(&maps_dir, &candidate) {
                return Err((StatusCode::BAD_REQUEST, "Invalid folderName path".to_string()));
            }
            candidate
        } else if let Some(live) = self.get_live_active_map() {
            if !live.folder_name.is_empty() {
                maps_dir.join(&live.folder_name)
            } else {
                maps_dir
            }
        } else if let Some(active) = self.map_manager.get_active_map() {
            if !active.folder_name.is_empty() {
                maps_dir.join(&active.folder_name)
            } else {
                maps_dir
            }
        } else {
            maps_dir
        };

        if !target_dir.exists() {
            ensure_dir(&target_dir)
                .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
        }

        Command::new("explorer.exe")
            .arg(&target_dir)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;

        Ok(target_dir)
    }

    pub fn reinstall_plugin(&self) -> io::Result<PathBuf> {
        let pkg = self.config.get_package_dir();
        let path = plugin_installer::install_plugin(Some(&pkg), true)?;
        self.push_activity("ok", "Reinstalled Roblox Studio plugin");
        Ok(path)
    }

    fn resolve_target_map_from_value(&self, body: &Value, set_active: bool) -> Option<ResolvedMap> {
        let source = body.get("map").unwrap_or(body);
        let map_key = source.get("mapKey").and_then(value_to_string);
        let place_id = source.get("placeId").and_then(value_to_string);
        let place_name = source.get("placeName").and_then(value_to_string);
        let universe_id = source.get("universeId").and_then(value_to_string);
        let place_version = source.get("placeVersion").and_then(|v| v.as_i64());

        if let Some(ref mk) = map_key {
            if let Some(found) = self.map_manager.find_by_key(mk) {
                return Some(found);
            }
        }

        if place_id.is_some() || place_name.is_some() {
            let query = MapQuery {
                map_key,
                place_id,
                place_name,
                universe_id,
                place_version,
            };
            if let Some(found) = self.map_manager.find_map(&query) {
                return Some(found);
            }
            let fw = Arc::clone(&self.file_watcher);
            return Some(self.map_manager.resolve_map(
                &query,
                set_active,
                Some(move |old_dir: &std::path::Path| {
                    fw.stop_watching(old_dir);
                }),
            ));
        }

        None
    }

    fn resolve_map_for_handshake(&self, query: &MapQuery) -> ResolvedMap {
        let fw = Arc::clone(&self.file_watcher);
        self.map_manager.resolve_map(
            query,
            true,
            Some(move |old_dir: &std::path::Path| {
                fw.stop_watching(old_dir);
            }),
        )
    }
}

fn parse_json_bytes<T: DeserializeOwned>(bytes: &[u8]) -> Result<T, (StatusCode, Json<Value>)> {
    let slice = if bytes.is_empty() { b"{}" } else { bytes };
    serde_json::from_slice::<T>(slice).map_err(|err| {
        (
            StatusCode::BAD_REQUEST,
            Json(json!({ "error": format!("Invalid JSON body: {err}") })),
        )
    })
}

fn err_json(status: StatusCode, msg: &str) -> (StatusCode, Json<Value>) {
    (status, Json(json!({ "error": msg })))
}

async fn handle_dashboard() -> Response {
    let html = dashboard::get_dashboard_html();
    let mut headers = HeaderMap::new();
    headers.insert(
        header::CONTENT_TYPE,
        "text/html; charset=utf-8".parse().unwrap(),
    );
    headers.insert(
        header::CACHE_CONTROL,
        "no-cache, no-store, must-revalidate".parse().unwrap(),
    );
    headers.insert(header::PRAGMA, "no-cache".parse().unwrap());
    headers.insert(header::EXPIRES, "0".parse().unwrap());
    (StatusCode::OK, headers, Html(html)).into_response()
}

async fn handle_logo() -> Response {
    let bytes = dashboard::get_logo_png();
    let mut headers = HeaderMap::new();
    headers.insert(header::CONTENT_TYPE, "image/png".parse().unwrap());
    headers.insert(
        header::CACHE_CONTROL,
        "public, max-age=86400".parse().unwrap(),
    );
    (StatusCode::OK, headers, bytes).into_response()
}

async fn handle_status(State(state): State<Arc<AppState>>) -> Json<StatusSnapshot> {
    Json(state.status_snapshot())
}

#[derive(Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
struct LogsQuery {
    since_id: Option<u64>,
}

async fn handle_logs(
    State(state): State<Arc<AppState>>,
    Query(q): Query<LogsQuery>,
) -> Json<Value> {
    let since_id = q.since_id.unwrap_or(0);
    let (latest_log_id, logs) = state.logs_since(since_id);
    Json(json!({
        "latestLogId": latest_log_id,
        "logs": logs
    }))
}

async fn handle_get_settings(State(state): State<Arc<AppState>>) -> Json<Value> {
    let settings = state.config.get_settings();
    let mut val = serde_json::to_value(&settings).unwrap_or_else(|_| json!({}));
    if let Some(obj) = val.as_object_mut() {
        obj.insert(
            "currentMapsDir".to_string(),
            Value::String(state.config.get_maps_dir().to_string_lossy().into_owned()),
        );
        obj.insert(
            "currentRootDir".to_string(),
            Value::String(state.config.get_root_dir().to_string_lossy().into_owned()),
        );
    }
    Json(val)
}

async fn handle_post_settings(
    State(state): State<Arc<AppState>>,
    body: Bytes,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let patch: Value = parse_json_bytes(&body)?;
    let updated = state
        .update_settings_and_reset(&patch, Some("Settings updated"))
        .map_err(|e| err_json(StatusCode::INTERNAL_SERVER_ERROR, &e.to_string()))?;

    Ok(Json(json!({
        "success": true,
        "settings": updated,
        "currentMapsDir": state.config.get_maps_dir()
    })))
}

async fn handle_browse_folder(
    State(state): State<Arc<AppState>>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let picked = tokio::task::spawn_blocking(|| {
        rfd::FileDialog::new()
            .set_title("Select where you want BloxSync to place your game maps:")
            .pick_folder()
    })
    .await
    .map_err(|e| err_json(StatusCode::INTERNAL_SERVER_ERROR, &e.to_string()))?;

    if let Some(selected) = picked {
        let selected_str = selected.to_string_lossy().into_owned();
        state
            .update_settings_and_reset(&json!({ "mapsDir": selected_str }), None)
            .map_err(|e| err_json(StatusCode::INTERNAL_SERVER_ERROR, &e.to_string()))?;

        return Ok(Json(json!({
            "success": true,
            "selectedPath": selected_str,
            "currentMapsDir": state.config.get_maps_dir()
        })));
    }

    Ok(Json(json!({
        "success": false,
        "cancelled": true
    })))
}

#[derive(Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
struct HandshakeBody {
    map_key: Option<String>,
    #[serde(default, deserialize_with = "deserialize_opt_string_or_num")]
    place_id: Option<String>,
    place_name: Option<String>,
    #[serde(default, deserialize_with = "deserialize_opt_string_or_num")]
    universe_id: Option<String>,
    place_version: Option<i64>,
    client_id: Option<String>,
    is_play_mode: Option<bool>,
}

async fn handle_handshake(
    State(state): State<Arc<AppState>>,
    body_bytes: Bytes,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let body: HandshakeBody = parse_json_bytes(&body_bytes)?;
    if body.place_id.is_none() && body.map_key.is_none() {
        return Err(err_json(
            StatusCode::BAD_REQUEST,
            "Missing placeId in handshake payload",
        ));
    }

    let query = MapQuery {
        map_key: body.map_key,
        place_id: body.place_id,
        place_name: body.place_name,
        universe_id: body.universe_id,
        place_version: body.place_version,
    };
    let resolved = state.resolve_map_for_handshake(&query);
    state.file_watcher.ensure_watching(&resolved.map_dir);
    state.prune_stale_clients();

    let client_id = body.client_id.unwrap_or_default();
    let existing_same_map = if !client_id.is_empty() {
        let clients = state
            .connected_clients
            .lock()
            .expect("connected_clients lock poisoned");
        clients
            .get(&client_id)
            .map(|c| c.map_key == resolved.map_key)
            .unwrap_or(false)
    } else {
        false
    };

    let other_clients_on_map = {
        let clients = state
            .connected_clients
            .lock()
            .expect("connected_clients lock poisoned");
        clients
            .values()
            .filter(|c| {
                c.map_key == resolved.map_key
                    && (client_id.is_empty() || c.client_id != client_id)
            })
            .count()
    };

    if !client_id.is_empty() {
        state.touch_client(
            &client_id,
            &resolved.map_key,
            &resolved.map_record.place_id,
            &resolved.map_record.place_name,
            &resolved.map_record.folder_name,
            resolved.map_dir.clone(),
            body.is_play_mode.unwrap_or(false),
        );
    }

    if !existing_same_map {
        state.push_activity(
            "ok",
            &format!(
                "Connected to \"{}\" (ID {})",
                resolved.map_record.place_name, resolved.map_record.place_id
            ),
        );
    }

    let settings = state.config.get_settings();
    let mut auto_fetch = settings.auto_fetch_on_startup && AUTO_FETCH_ON_STARTUP;
    let mut auto_pull = false;
    let mut reconcile = sync_engine::ReconcileResult::default();

    if other_clients_on_map > 0 {
        auto_fetch = false;
        auto_pull = true;
    } else if !resolved.is_new_map {
        reconcile = sync_engine::reconcile_offline_changes(&resolved.map_dir);
    }

    let latest_seq = state.file_watcher.get_latest_seq(&resolved.map_dir);
    let msg = if resolved.is_new_map {
        format!(
            "New map registered! Workspace isolated to {}",
            resolved.map_record.folder_name
        )
    } else {
        format!("Connected to existing map: {}", resolved.map_record.folder_name)
    };

    Ok(Json(json!({
        "status": "connected",
        "serverInstanceId": state.file_watcher.server_instance_id(),
        "latestSeq": latest_seq,
        "mapKey": resolved.map_key,
        "isNewMap": resolved.is_new_map,
        "map": resolved.map_record,
        "folderPath": resolved.map_record.folder_name,
        "mapsDir": state.config.get_maps_dir(),
        "settings": settings,
        "autoFetch": auto_fetch,
        "autoPull": auto_pull,
        "otherActiveClients": other_clients_on_map,
        "reconcileUpdates": reconcile.reconcile_updates,
        "reconcileDeletes": reconcile.reconcile_deletes,
        "message": msg
    })))
}

#[derive(Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
struct DisconnectBody {
    client_id: Option<String>,
}

async fn handle_disconnect(
    State(state): State<Arc<AppState>>,
    body_bytes: Bytes,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let body: DisconnectBody = parse_json_bytes(&body_bytes)?;
    if let Some(cid) = body.client_id.filter(|s| !s.is_empty()) {
        let removed = state
            .connected_clients
            .lock()
            .expect("connected_clients lock poisoned")
            .remove(&cid);
        if let Some(existing) = removed {
            let label = if existing.place_name.is_empty() {
                &existing.map_key
            } else {
                &existing.place_name
            };
            state.push_activity("info", &format!("Studio disconnected from \"{label}\""));
        }
    }
    Ok(Json(json!({ "success": true })))
}

async fn handle_playtest_state(
    State(state): State<Arc<AppState>>,
    body_bytes: Bytes,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let body: Value = parse_json_bytes(&body_bytes)?;
    let Some(resolved) = state.resolve_target_map_from_value(&body, false) else {
        return Ok(Json(json!({ "success": false, "playtestActive": false })));
    };

    let active = body
        .get("active")
        .and_then(|v| v.as_bool())
        .unwrap_or(false);

    let was_active = {
        let mut states = state
            .playtest_states
            .lock()
            .expect("playtest_states lock poisoned");
        let prev = states.get(&resolved.map_key).map(|s| s.active).unwrap_or(false);
        if active {
            states.insert(
                resolved.map_key.clone(),
                PlaytestState {
                    active: true,
                    updated_at: Instant::now(),
                },
            );
        } else {
            states.remove(&resolved.map_key);
        }
        prev
    };

    state.file_watcher.poke_listeners(&resolved.map_dir);
    if active && !was_active {
        state.push_activity(
            "info",
            &format!(
                "Playtest started in \"{}\" (sync paused)",
                resolved.map_record.place_name
            ),
        );
    } else if !active && was_active {
        state.push_activity(
            "info",
            &format!(
                "Playtest stopped in \"{}\" (resuming sync)",
                resolved.map_record.place_name
            ),
        );
    }

    Ok(Json(json!({
        "success": true,
        "mapKey": resolved.map_key,
        "playtestActive": active
    })))
}

#[derive(Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
struct ImportBody {
    map: Option<HandshakeBody>,
    map_key: Option<String>,
    #[serde(default, deserialize_with = "deserialize_opt_string_or_num")]
    place_id: Option<String>,
    place_name: Option<String>,
    client_id: Option<String>,
    action: Option<String>,
    #[serde(default, deserialize_with = "deserialize_vec_lenient")]
    scripts: Vec<ImportScriptItem>,
    #[serde(default, deserialize_with = "deserialize_vec_lenient")]
    models: Vec<ImportModelItem>,
    #[serde(default, deserialize_with = "deserialize_vec_lenient")]
    guis: Vec<ImportGuiItem>,
    lighting: Option<Value>,
    world_settings: Option<Value>,
}

async fn handle_import(
    State(state): State<Arc<AppState>>,
    body_bytes: Bytes,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let body: ImportBody = parse_json_bytes(&body_bytes)?;
    let query = if let Some(ref m) = body.map {
        MapQuery {
            map_key: m.map_key.clone(),
            place_id: m.place_id.clone(),
            place_name: m.place_name.clone(),
            universe_id: m.universe_id.clone(),
            place_version: m.place_version,
        }
    } else {
        MapQuery {
            map_key: body.map_key.clone(),
            place_id: body.place_id.clone(),
            place_name: body.place_name.clone(),
            universe_id: None,
            place_version: None,
        }
    };

    let mut resolved = state.resolve_map_for_handshake(&query);
    let map_dir = resolved.map_dir.clone();
    state.file_watcher.ensure_watching(&map_dir);

    // Hold an import suppression counter for the ENTIRE duration of import (never expires mid-import).
    state.file_watcher.begin_import_suppression(&map_dir);

    let settings = state.config.get_settings();
    let payload = ImportPayload {
        scripts: body.scripts,
        models: body.models,
        guis: body.guis,
        lighting: body.lighting,
        world_settings: body.world_settings,
    };

    let map_dir_bg = map_dir.clone();
    let watcher_bg = Arc::clone(&state.file_watcher);
    let import_res = tokio::task::spawn_blocking(move || {
        let res = sync_engine::import_data_from_studio(&map_dir_bg, &settings, &payload);
        // Seed content hashes for all written files so late OS notifications cannot echo back.
        watcher_bg.seed_file_hashes_from_paths(&map_dir_bg, &res.written_files);
        watcher_bg.refresh_tree_after_studio_write(&map_dir_bg);
        res
    })
    .await;

    let import_result = match import_res {
        Ok(res) => res,
        Err(e) => {
            state.file_watcher.end_import_suppression(&map_dir);
            return Err(err_json(StatusCode::INTERNAL_SERVER_ERROR, &e.to_string()));
        }
    };

    // Suppress touched paths briefly BEFORE releasing the import suppression counter.
    state
        .file_watcher
        .suppress_paths_batch(&map_dir, &import_result.created_dirs, 600);
    state
        .file_watcher
        .suppress_paths_batch(&map_dir, &import_result.written_files, 600);
    state.file_watcher.end_import_suppression(&map_dir);

    resolved.map_record.duplicate_warnings = import_result.duplicate_warnings.clone();

    if let Some(updated_rec) = state.map_manager.record_sync_history(
        &resolved.map_key,
        SyncSummary {
            action: body
                .action
                .unwrap_or_else(|| "auto_fetch_on_startup".to_string()),
            script_count: import_result.total_processed,
            details: json!({
                "imported": import_result.imported_count,
                "modified": import_result.modified_count,
                "models": import_result.imported_models_count,
                "guis": import_result.imported_guis_count,
                "duplicates": import_result.duplicate_warnings.len()
            }),
        },
    ) {
        resolved.map_record = updated_rec;
        resolved.map_record.duplicate_warnings = import_result.duplicate_warnings.clone();
    }

    if let Some(cid) = body.client_id.filter(|s| !s.is_empty()) {
        state.touch_client(
            &cid,
            &resolved.map_key,
            &resolved.map_record.place_id,
            &resolved.map_record.place_name,
            &resolved.map_record.folder_name,
            resolved.map_dir.clone(),
            false,
        );
    }

    println!(
        "[SyncEngine] Synced {} scripts, {} models into {}",
        import_result.total_processed,
        import_result.imported_models_count,
        resolved.map_record.folder_name
    );
    state.push_activity(
        "ok",
        &format!(
            "Synced {} scripts into {}",
            import_result.total_processed, resolved.map_record.folder_name
        ),
    );

    Ok(Json(json!({
        "success": true,
        "mapKey": resolved.map_key,
        "map": resolved.map_record,
        "summary": import_result,
        "duplicateWarnings": import_result.duplicate_warnings
    })))
}

async fn handle_create_folder(
    State(state): State<Arc<AppState>>,
    body_bytes: Bytes,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let body: Value = parse_json_bytes(&body_bytes)?;
    let path: Vec<String> = body
        .get("path")
        .and_then(|v| serde_json::from_value(v.clone()).ok())
        .unwrap_or_default();
    if path.is_empty() {
        return Err(err_json(
            StatusCode::BAD_REQUEST,
            "Missing path array in create-folder payload",
        ));
    }

    let Some(resolved) = state.resolve_target_map_from_value(&body, false) else {
        return Ok((
            StatusCode::NOT_FOUND,
            Json(json!({ "error": "Map not resolved; re-handshake required", "needsHandshake": true })),
        ))
        .and_then(|r| Err(r));
    };

    let target_dir = resolved.map_dir.clone();
    state.file_watcher.ensure_watching(&target_dir);

    let candidates = sync_engine::get_candidate_paths(&target_dir, &path);
    state.file_watcher.suppress_paths_batch(&target_dir, &candidates, 1500);

    let target_dir_bg = target_dir.clone();
    let path_bg = path.clone();
    let result = tokio::task::spawn_blocking(move || sync_engine::create_folder_in_ide(&target_dir_bg, &path_bg))
        .await
        .map_err(|e| err_json(StatusCode::INTERNAL_SERVER_ERROR, &e.to_string()))?;
    if let Some(ref fp) = result.folder_path {
        state.file_watcher.suppress_path(&target_dir, fp, 1500);
        state.file_watcher.record_studio_paths(&target_dir, std::slice::from_ref(fp));
    }

    let origin_client_id = body
        .get("clientId")
        .and_then(|v| v.as_str())
        .map(|s| s.to_string());
    if result.success && !result.already_existed {
        state
            .file_watcher
            .publish_event(&target_dir, SyncEvent::folder_create(path.clone(), origin_client_id));
        state.push_activity(
            "ok",
            &format!("Studio -> IDE: Created folder {}", path.join(".")),
        );
    }

    Ok(Json(json!({
        "success": result.success,
        "path": path
    })))
}

async fn handle_rename_instance(
    State(state): State<Arc<AppState>>,
    body_bytes: Bytes,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let body: Value = parse_json_bytes(&body_bytes)?;
    let old_path: Vec<String> = body
        .get("oldPath")
        .and_then(|v| serde_json::from_value(v.clone()).ok())
        .unwrap_or_default();
    let new_path: Vec<String> = body
        .get("newPath")
        .and_then(|v| serde_json::from_value(v.clone()).ok())
        .unwrap_or_default();
    if old_path.is_empty() || new_path.is_empty() {
        return Err(err_json(
            StatusCode::BAD_REQUEST,
            "Missing oldPath or newPath array in rename-instance payload",
        ));
    }

    let Some(resolved) = state.resolve_target_map_from_value(&body, false) else {
        return Err((
            StatusCode::NOT_FOUND,
            Json(json!({ "error": "Map not resolved; re-handshake required", "needsHandshake": true })),
        ));
    };

    let target_dir = resolved.map_dir.clone();
    state.file_watcher.ensure_watching(&target_dir);

    let mut pre_suppress = sync_engine::get_candidate_paths(&target_dir, &old_path);
    pre_suppress.extend(sync_engine::get_candidate_paths(&target_dir, &new_path));
    state.file_watcher.suppress_paths_batch(&target_dir, &pre_suppress, 1500);

    let target_dir_bg = target_dir.clone();
    let old_bg = old_path.clone();
    let new_bg = new_path.clone();
    let result = tokio::task::spawn_blocking(move || sync_engine::rename_instance_in_ide(&target_dir_bg, &old_bg, &new_bg))
        .await
        .map_err(|e| err_json(StatusCode::INTERNAL_SERVER_ERROR, &e.to_string()))?;
    let mut touched = Vec::with_capacity(result.renamed_paths.len() * 2);
    for rp in &result.renamed_paths {
        touched.push(rp.from.clone());
        touched.push(rp.to.clone());
    }
    state.file_watcher.suppress_paths_batch(&target_dir, &touched, 1500);
    state.file_watcher.record_studio_paths(&target_dir, &touched);

    let class_name = body
        .get("className")
        .and_then(|v| v.as_str())
        .map(|s| s.to_string());
    let origin_client_id = body
        .get("clientId")
        .and_then(|v| v.as_str())
        .map(|s| s.to_string());

    if result.success {
        state.file_watcher.publish_event(
            &target_dir,
            SyncEvent::rename(old_path.clone(), new_path.clone(), class_name, origin_client_id),
        );
        state.push_activity(
            "info",
            &format!(
                "Studio -> IDE: Renamed {} -> {}",
                old_path.join("."),
                new_path.join(".")
            ),
        );
    }

    Ok(Json(json!({
        "success": result.success,
        "oldPath": old_path,
        "newPath": new_path,
        "renamedPaths": result.renamed_paths
    })))
}

async fn handle_delete_instance(
    State(state): State<Arc<AppState>>,
    body_bytes: Bytes,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let body: Value = parse_json_bytes(&body_bytes)?;
    let path: Vec<String> = body
        .get("path")
        .and_then(|v| serde_json::from_value(v.clone()).ok())
        .unwrap_or_default();
    if path.is_empty() {
        return Err(err_json(
            StatusCode::BAD_REQUEST,
            "Missing path array in delete-instance payload",
        ));
    }

    let Some(resolved) = state.resolve_target_map_from_value(&body, false) else {
        return Err((
            StatusCode::NOT_FOUND,
            Json(json!({ "error": "Map not resolved; re-handshake required", "needsHandshake": true })),
        ));
    };

    let target_dir = resolved.map_dir.clone();
    state.file_watcher.ensure_watching(&target_dir);

    let candidates = sync_engine::get_candidate_paths(&target_dir, &path);
    state.file_watcher.suppress_paths_batch(&target_dir, &candidates, 1500);

    let target_dir_bg = target_dir.clone();
    let path_bg = path.clone();
    let result = tokio::task::spawn_blocking(move || sync_engine::delete_instance_from_ide(&target_dir_bg, &path_bg))
        .await
        .map_err(|e| err_json(StatusCode::INTERNAL_SERVER_ERROR, &e.to_string()))?;
    state.file_watcher.suppress_paths_batch(&target_dir, &result.deleted_paths, 1500);
    state.file_watcher.record_studio_paths(&target_dir, &result.deleted_paths);

    let origin_client_id = body
        .get("clientId")
        .and_then(|v| v.as_str())
        .map(|s| s.to_string());
    if result.success {
        state
            .file_watcher
            .publish_event(&target_dir, SyncEvent::delete(path.clone(), origin_client_id));
        state.push_activity(
            "del",
            &format!("Studio -> IDE: Deleted {}", path.join(".")),
        );
    }

    Ok(Json(json!({
        "success": result.success,
        "path": path,
        "deletedPaths": result.deleted_paths
    })))
}

async fn handle_update_script(
    State(state): State<Arc<AppState>>,
    body_bytes: Bytes,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let body: Value = parse_json_bytes(&body_bytes)?;
    let path: Vec<String> = body
        .get("path")
        .and_then(|v| serde_json::from_value(v.clone()).ok())
        .unwrap_or_default();
    if path.is_empty() {
        return Err(err_json(
            StatusCode::BAD_REQUEST,
            "Missing path array in update-script payload",
        ));
    }

    let Some(resolved) = state.resolve_target_map_from_value(&body, false) else {
        return Err((
            StatusCode::NOT_FOUND,
            Json(json!({ "error": "Map not resolved; re-handshake required", "needsHandshake": true })),
        ));
    };

    let target_dir = resolved.map_dir.clone();
    state.file_watcher.ensure_watching(&target_dir);

    let candidates = sync_engine::get_candidate_paths(&target_dir, &path);
    state.file_watcher.suppress_paths_batch(&target_dir, &candidates, 1500);

    let class_name = body
        .get("className")
        .and_then(|v| v.as_str())
        .unwrap_or("Script")
        .to_string();
    let run_context = body
        .get("runContext")
        .and_then(|v| v.as_str())
        .map(|s| s.to_string());
    let has_children = body
        .get("hasChildren")
        .and_then(|v| v.as_bool())
        .unwrap_or(false);
    let source = body
        .get("source")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();

    let target_dir_bg = target_dir.clone();
    let input = UpdateScriptInput {
        path: path.clone(),
        class_name: class_name.clone(),
        run_context: run_context.clone(),
        has_children,
        source: source.clone(),
    };
    let result = tokio::task::spawn_blocking(move || sync_engine::update_script_from_studio(&target_dir_bg, &input))
        .await
        .map_err(|e| err_json(StatusCode::INTERNAL_SERVER_ERROR, &e.to_string()))?;

    let mut touched = result.touched_paths.clone();
    if let Some(ref fp) = result.file_path {
        touched.push(fp.clone());
    }
    state.file_watcher.suppress_paths_batch(&target_dir, &touched, 1500);
    state.file_watcher.record_studio_paths(&target_dir, &touched);

    let origin_client_id = body
        .get("clientId")
        .and_then(|v| v.as_str())
        .map(|s| s.to_string());
    if result.success {
        state.file_watcher.publish_event(
            &target_dir,
            SyncEvent::script_update(
                path.clone(),
                result.class_name.clone(),
                result.run_context.clone(),
                source,
                origin_client_id,
            ),
        );
        state.push_activity(
            "info",
            &format!("Studio -> IDE: Updated {}", path.join(".")),
        );
    }

    Ok(Json(json!({
        "success": result.success,
        "path": path,
        "filePath": result.file_path
    })))
}

#[derive(Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
struct PollChangesQuery {
    timeout: Option<u64>,
    client_id: Option<String>,
    map_key: Option<String>,
    place_id: Option<String>,
    place_name: Option<String>,
    is_play_mode: Option<String>,
    since: Option<u64>,
}

async fn handle_poll_changes(
    State(state): State<Arc<AppState>>,
    Query(q): Query<PollChangesQuery>,
) -> Json<Value> {
    let timeout_ms = q.timeout.unwrap_or(5000);
    let client_id = q.client_id.filter(|s| !s.is_empty());
    let is_play_mode = matches!(q.is_play_mode.as_deref(), Some("1") | Some("true"));

    let mut resolved = None;
    if let Some(ref mk) = q.map_key {
        if !mk.is_empty() {
            resolved = state.map_manager.find_by_key(mk);
        }
    }
    if resolved.is_none() && (q.place_id.is_some() || q.place_name.is_some()) {
        resolved = state.map_manager.find_map(&MapQuery {
            map_key: q.map_key.clone(),
            place_id: q.place_id.clone(),
            place_name: q.place_name.clone(),
            universe_id: None,
            place_version: None,
        });
    }

    let Some(resolved) = resolved else {
        return Json(json!({
            "serverInstanceId": state.file_watcher.server_instance_id(),
            "needsHandshake": true,
            "latestSeq": 0,
            "playtestActive": false,
            "events": []
        }));
    };

    let target_dir = resolved.map_dir.clone();

    if let Some(ref cid) = client_id {
        state.touch_client(
            cid,
            &resolved.map_key,
            &resolved.map_record.place_id,
            &resolved.map_record.place_name,
            &resolved.map_record.folder_name,
            target_dir.clone(),
            is_play_mode,
        );
    }

    let since_seq = q
        .since
        .unwrap_or_else(|| state.file_watcher.get_latest_seq(&target_dir));

    let server_playtesting =
        state.is_single_studio_playtesting(&resolved.map_key, client_id.as_deref());
    if is_play_mode || server_playtesting {
        return Json(json!({
            "serverInstanceId": state.file_watcher.server_instance_id(),
            "latestSeq": since_seq,
            "playtestActive": true,
            "events": []
        }));
    }

    let poll_result = state
        .file_watcher
        .wait_for_events(&target_dir, since_seq, client_id.as_deref(), timeout_ms)
        .await;

    if let Some(ref cid) = client_id {
        state.touch_client(
            cid,
            &resolved.map_key,
            &resolved.map_record.place_id,
            &resolved.map_record.place_name,
            &resolved.map_record.folder_name,
            target_dir.clone(),
            is_play_mode,
        );
    }

    if state.is_single_studio_playtesting(&resolved.map_key, client_id.as_deref()) {
        return Json(json!({
            "serverInstanceId": state.file_watcher.server_instance_id(),
            "latestSeq": since_seq,
            "playtestActive": true,
            "events": []
        }));
    }

    Json(json!({
        "serverInstanceId": poll_result.server_instance_id,
        "latestSeq": poll_result.latest_seq,
        "events": poll_result.events,
        "playtestActive": false
    }))
}

#[derive(Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
struct ExportQuery {
    map_key: Option<String>,
    place_id: Option<String>,
    place_name: Option<String>,
}

async fn handle_export(
    State(state): State<Arc<AppState>>,
    Query(q): Query<ExportQuery>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let has_identifier = q
        .map_key
        .as_deref()
        .map(|s| !s.is_empty())
        .unwrap_or(false)
        || q.place_id.is_some()
        || q.place_name
            .as_deref()
            .map(|s| !s.is_empty())
            .unwrap_or(false);

    let mut found = None;
    if let Some(ref mk) = q.map_key {
        if !mk.is_empty() {
            found = state.map_manager.find_by_key(mk);
        }
    }
    if found.is_none() && (q.place_id.is_some() || q.place_name.is_some()) {
        found = state.map_manager.find_map(&MapQuery {
            map_key: q.map_key.clone(),
            place_id: q.place_id.clone(),
            place_name: q.place_name.clone(),
            universe_id: None,
            place_version: None,
        });
    }

    if has_identifier && found.is_none() {
        return Err(err_json(StatusCode::NOT_FOUND, "Requested map not found"));
    }

    let (map_key, map_val, map_dir) = if let Some(res) = found {
        let mk = if res.map_record.map_key.is_empty() {
            res.map_record.place_id.clone()
        } else {
            res.map_record.map_key.clone()
        };
        (
            mk,
            serde_json::to_value(&res.map_record).unwrap_or(Value::Null),
            res.map_dir,
        )
    } else if let Some(live) = state.get_live_active_map() {
        let dir = state.map_manager.maps_dir().join(&live.folder_name);
        let mk = live.map_key.clone();
        (
            mk,
            serde_json::to_value(&live).unwrap_or(Value::Null),
            dir,
        )
    } else if let Some(active) = state.map_manager.get_active_map() {
        let dir = state.map_manager.maps_dir().join(&active.folder_name);
        let mk = if active.map_key.is_empty() {
            active.place_id.clone()
        } else {
            active.map_key.clone()
        };
        (
            mk,
            serde_json::to_value(&active).unwrap_or(Value::Null),
            dir,
        )
    } else {
        return Err(err_json(StatusCode::NOT_FOUND, "No active map found"));
    };

    let export_data = sync_engine::export_scripts_to_studio(&map_dir);
    let latest_seq = state.file_watcher.get_latest_seq(&map_dir);

    Ok(Json(json!({
        "mapKey": map_key,
        "map": map_val,
        "latestSeq": latest_seq,
        "scripts": export_data.scripts,
        "models": export_data.models,
        "guis": export_data.guis,
        "lighting": export_data.lighting,
        "worldSettings": export_data.world_settings,
        "structureMeta": export_data.structure_meta
    })))
}

async fn handle_maps(State(state): State<Arc<AppState>>) -> Json<MapsSnapshot> {
    Json(state.maps_snapshot())
}

#[derive(Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
struct OpenFolderBody {
    is_root: Option<bool>,
    folder_name: Option<String>,
}

async fn handle_open_folder(
    State(state): State<Arc<AppState>>,
    body_bytes: Bytes,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let body: OpenFolderBody = parse_json_bytes(&body_bytes)?;
    let opened = state
        .open_folder(body.is_root.unwrap_or(false), body.folder_name.as_deref())
        .map_err(|(code, msg)| err_json(code, &msg))?;

    Ok(Json(json!({
        "success": true,
        "path": opened
    })))
}

async fn handle_install_plugin(
    State(state): State<Arc<AppState>>,
) -> Result<Json<Value>, (StatusCode, Json<Value>)> {
    let path = state
        .reinstall_plugin()
        .map_err(|e| err_json(StatusCode::INTERNAL_SERVER_ERROR, &e.to_string()))?;
    Ok(Json(json!({
        "success": true,
        "path": path
    })))
}

pub fn build_router(state: Arc<AppState>) -> Router {
    let cors = CorsLayer::new()
        .allow_origin(Any)
        .allow_methods([Method::GET, Method::POST, Method::OPTIONS])
        .allow_headers(Any);

    Router::new()
        .route("/", get(handle_dashboard))
        .route("/api/logo.png", get(handle_logo))
        .route("/api/status", get(handle_status))
        .route("/api/logs", get(handle_logs))
        .route("/api/settings", get(handle_get_settings).post(handle_post_settings))
        .route("/api/browse-folder", post(handle_browse_folder))
        .route("/api/handshake", post(handle_handshake))
        .route("/api/disconnect", post(handle_disconnect))
        .route("/api/playtest-state", post(handle_playtest_state))
        .route("/api/import", post(handle_import))
        .route("/api/create-folder", post(handle_create_folder))
        .route("/api/rename-instance", post(handle_rename_instance))
        .route("/api/delete-instance", post(handle_delete_instance))
        .route("/api/update-script", post(handle_update_script))
        .route("/api/poll-changes", get(handle_poll_changes))
        .route("/api/export", get(handle_export))
        .route("/api/maps", get(handle_maps))
        .route("/api/open-folder", post(handle_open_folder))
        .route("/api/install-plugin", post(handle_install_plugin))
        .layer(DefaultBodyLimit::max(MAX_BODY_BYTES))
        .layer(cors)
        .with_state(state)
}

pub struct RunningServer {
    pub port: u16,
    pub ipv6_bound: bool,
    shutdown_tx: watch::Sender<bool>,
    handles: Vec<JoinHandle<()>>,
}

impl RunningServer {
    pub async fn shutdown(self) {
        let _ = self.shutdown_tx.send(true);
        for h in self.handles {
            let _ = h.await;
        }
    }

    pub fn signal_shutdown(&self) {
        let _ = self.shutdown_tx.send(true);
    }
}

pub async fn start_server(
    state: Arc<AppState>,
    port: u16,
    auto_install_plugin: bool,
) -> io::Result<RunningServer> {
    if auto_install_plugin {
        let pkg = state.config.get_package_dir();
        if let Err(err) = plugin_installer::install_plugin(Some(&pkg), false) {
            eprintln!("[Server] Could not auto-install plugin to Studio: {err}");
        }
    }

    let router = build_router(Arc::clone(&state));
    let addr_v4 = SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), port);
    let listener_v4 = TcpListener::bind(addr_v4).await?;
    let actual_port = listener_v4.local_addr()?.port();

    // Best-effort IPv6 loopback listener so Windows `localhost` (::1 + 127.0.0.1) connects instantaneously
    let addr_v6 = SocketAddr::new(IpAddr::V6(Ipv6Addr::LOCALHOST), actual_port);
    let listener_v6 = TcpListener::bind(addr_v6).await.ok();
    let ipv6_bound = listener_v6.is_some();

    let (shutdown_tx, shutdown_rx) = watch::channel(false);
    let mut handles = Vec::new();

    let router_v4 = router.clone();
    let mut rx_v4 = shutdown_rx.clone();
    handles.push(tokio::spawn(async move {
        let _ = axum::serve(listener_v4, router_v4)
            .with_graceful_shutdown(async move {
                let _ = rx_v4.wait_for(|v| *v).await;
            })
            .await;
    }));

    if let Some(l6) = listener_v6 {
        let mut rx_v6 = shutdown_rx;
        handles.push(tokio::spawn(async move {
            let _ = axum::serve(l6, router)
                .with_graceful_shutdown(async move {
                    let _ = rx_v6.wait_for(|v| *v).await;
                })
                .await;
        }));
    }

    println!("-----------------------------------------------------------");
    println!(
        "BloxSync Server running at http://localhost:{actual_port} (127.0.0.1:{actual_port}{})",
        if ipv6_bound {
            format!(", [::1]:{actual_port}")
        } else {
            String::new()
        }
    );
    println!("Maps Directory: {}", state.config.get_maps_dir().display());
    println!("Web Dashboard: http://localhost:{actual_port}");
    if auto_install_plugin {
        println!("Roblox Studio Plugin installed & up to date.");
    }
    println!("-----------------------------------------------------------");

    Ok(RunningServer {
        port: actual_port,
        ipv6_bound,
        shutdown_tx,
        handles,
    })
}
