use crate::config::WATCH_DEBOUNCE_MS;
use crate::sync_engine::{
    self, ManifestEntry, ResolvedFileTarget,
};
use crate::utils::{
    hash_text, is_ignored_meta_filename, is_init_script_filename, norm_key, norm_rel,
    normalize_lexical,
};
use notify::{recommended_watcher, Event, EventKind, RecommendedWatcher, RecursiveMode, Watcher};
use serde::Serialize;
use serde_json::Value;
use std::collections::{HashMap, HashSet, VecDeque};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use tokio::sync::oneshot;

const MAX_EVENT_HISTORY: usize = 1000;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SyncEvent {
    #[serde(rename = "type")]
    pub kind: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub path: Option<Vec<String>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub old_path: Option<Vec<String>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub new_path: Option<Vec<String>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub class_name: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub run_context: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub source: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub gui_tree: Option<Value>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub model_data: Option<Value>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub lighting_data: Option<Value>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub settings_data: Option<Value>,
    pub origin_client_id: Option<String>,
    pub seq: u64,
    pub id: String,
    pub timestamp: u128,
}

impl SyncEvent {
    pub fn script_update(
        path: Vec<String>,
        class_name: String,
        run_context: String,
        source: String,
        origin_client_id: Option<String>,
    ) -> Self {
        Self {
            kind: "update".to_string(),
            path: Some(path),
            old_path: None,
            new_path: None,
            class_name: Some(class_name),
            run_context: Some(run_context),
            source: Some(source),
            gui_tree: None,
            model_data: None,
            lighting_data: None,
            settings_data: None,
            origin_client_id,
            seq: 0,
            id: String::new(),
            timestamp: 0,
        }
    }

    pub fn delete(path: Vec<String>, origin_client_id: Option<String>) -> Self {
        Self {
            kind: "delete".to_string(),
            path: Some(path),
            old_path: None,
            new_path: None,
            class_name: None,
            run_context: None,
            source: None,
            gui_tree: None,
            model_data: None,
            lighting_data: None,
            settings_data: None,
            origin_client_id,
            seq: 0,
            id: String::new(),
            timestamp: 0,
        }
    }

    pub fn folder_create(path: Vec<String>, origin_client_id: Option<String>) -> Self {
        Self {
            kind: "folder_create".to_string(),
            path: Some(path),
            old_path: None,
            new_path: None,
            class_name: None,
            run_context: None,
            source: None,
            gui_tree: None,
            model_data: None,
            lighting_data: None,
            settings_data: None,
            origin_client_id,
            seq: 0,
            id: String::new(),
            timestamp: 0,
        }
    }

    pub fn rename(
        old_path: Vec<String>,
        new_path: Vec<String>,
        class_name: Option<String>,
        origin_client_id: Option<String>,
    ) -> Self {
        Self {
            kind: "rename".to_string(),
            path: None,
            old_path: Some(old_path),
            new_path: Some(new_path),
            class_name,
            run_context: None,
            source: None,
            gui_tree: None,
            model_data: None,
            lighting_data: None,
            settings_data: None,
            origin_client_id,
            seq: 0,
            id: String::new(),
            timestamp: 0,
        }
    }
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PollEventsResponse {
    pub server_instance_id: String,
    pub latest_seq: u64,
    pub events: Vec<SyncEvent>,
}

struct PendingListener {
    id: u64,
    since_seq: u64,
    client_id: Option<String>,
    tx: oneshot::Sender<PollEventsResponse>,
}

struct PendingDebounce {
    dir_key: String,
    full_path: PathBuf,
    deadline: Instant,
}

struct WatcherState {
    map_dir: PathBuf,
    watcher: Option<RecommendedWatcher>,
    known_dirs: HashSet<String>,
    known_files: HashMap<String, ResolvedFileTarget>,
    known_hashes: HashMap<String, String>,
    events: VecDeque<SyncEvent>,
    next_seq: u64,
    active_imports: usize,
    suppress_all_until: Option<Instant>,
    suppressed_paths: HashMap<String, Instant>,
    recent_deletes: HashMap<String, Instant>,
    listeners: Vec<PendingListener>,
}

impl WatcherState {
    fn new(map_dir: PathBuf) -> Self {
        Self {
            map_dir,
            watcher: None,
            known_dirs: HashSet::new(),
            known_files: HashMap::new(),
            known_hashes: HashMap::new(),
            events: VecDeque::new(),
            next_seq: 1,
            active_imports: 0,
            suppress_all_until: None,
            suppressed_paths: HashMap::new(),
            recent_deletes: HashMap::new(),
            listeners: Vec::new(),
        }
    }

    fn is_suppressed(&mut self, rel_path: &str, now: Instant) -> bool {
        if self.active_imports > 0 {
            return true;
        }
        if let Some(until) = self.suppress_all_until {
            if until > now {
                return true;
            }
            self.suppress_all_until = None;
        }

        self.suppressed_paths.retain(|_, expiry| *expiry > now);

        let key = norm_key(rel_path);
        if self.suppressed_paths.contains_key(&key) {
            return true;
        }

        // Check ancestors too
        let mut prefix = String::new();
        for (i, part) in key.split('/').enumerate() {
            if i > 0 {
                prefix.push('/');
            }
            prefix.push_str(part);
            if self.suppressed_paths.contains_key(&prefix) {
                return true;
            }
        }
        false
    }
}

fn generate_hex_id() -> String {
    let bytes: [u8; 8] = rand::random();
    hex::encode(bytes)
}

fn epoch_ms() -> u128 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis()
}

pub fn is_ignored_rel_path(rel_path: &str) -> bool {
    if rel_path.is_empty() || rel_path == "." || rel_path.starts_with("..") {
        return true;
    }
    for part in rel_path.split('/') {
        if part.is_empty() {
            continue;
        }
        if part.starts_with('.') || is_ignored_meta_filename(part) || part.ends_with(".tmp") {
            return true;
        }
    }
    false
}

pub type EventObserver = Arc<dyn Fn(&Path, &SyncEvent) + Send + Sync>;

struct Inner {
    server_instance_id: Mutex<String>,
    watchers: Mutex<HashMap<String, WatcherState>>,
    event_observer: Mutex<Option<EventObserver>>,
    pending_debounces: Mutex<HashMap<String, PendingDebounce>>,
    debounce_cvar: Condvar,
    shutdown: AtomicBool,
    next_listener_id: AtomicU64,
}

pub struct FileWatcher {
    inner: Arc<Inner>,
    worker_thread: Mutex<Option<std::thread::JoinHandle<()>>>,
}

impl FileWatcher {
    pub fn new() -> Self {
        let inner = Arc::new(Inner {
            server_instance_id: Mutex::new(generate_hex_id()),
            watchers: Mutex::new(HashMap::new()),
            event_observer: Mutex::new(None),
            pending_debounces: Mutex::new(HashMap::new()),
            debounce_cvar: Condvar::new(),
            shutdown: AtomicBool::new(false),
            next_listener_id: AtomicU64::new(1),
        });

        let inner_bg = Arc::clone(&inner);
        let handle = std::thread::Builder::new()
            .name("bloxsync-debounce".to_string())
            .spawn(move || Self::debounce_loop(inner_bg))
            .expect("failed to spawn debounce thread");

        Self {
            inner,
            worker_thread: Mutex::new(Some(handle)),
        }
    }

    fn debounce_loop(inner: Arc<Inner>) {
        loop {
            let due_items: Vec<(String, PathBuf)> = {
                let mut map = inner
                    .pending_debounces
                    .lock()
                    .expect("debounce lock poisoned");
                loop {
                    if inner.shutdown.load(Ordering::Relaxed) {
                        return;
                    }
                    let now = Instant::now();
                    if let Some(earliest) = map.values().map(|p| p.deadline).min() {
                        if earliest <= now {
                            let due_keys: Vec<String> = map
                                .iter()
                                .filter(|(_, v)| v.deadline <= now)
                                .map(|(k, _)| k.clone())
                                .collect();
                            let mut items = Vec::with_capacity(due_keys.len());
                            for k in due_keys {
                                if let Some(v) = map.remove(&k) {
                                    items.push((v.dir_key, v.full_path));
                                }
                            }
                            break items;
                        } else {
                            let wait_dur = earliest.saturating_duration_since(now);
                            let (guard, _) = inner
                                .debounce_cvar
                                .wait_timeout(map, wait_dur)
                                .expect("debounce condvar poisoned");
                            map = guard;
                        }
                    } else {
                        map = inner
                            .debounce_cvar
                            .wait(map)
                            .expect("debounce condvar poisoned");
                    }
                }
            };

            for (dir_key, full_path) in due_items {
                Self::handle_fs_event(&inner, &dir_key, &full_path);
            }
        }
    }

    pub fn server_instance_id(&self) -> String {
        self.inner
            .server_instance_id
            .lock()
            .expect("instance id lock poisoned")
            .clone()
    }

    pub fn reset_instance_id(&self) -> String {
        let new_id = generate_hex_id();
        *self
            .inner
            .server_instance_id
            .lock()
            .expect("instance id lock poisoned") = new_id.clone();
        new_id
    }

    pub fn set_event_observer(&self, observer: Option<EventObserver>) {
        *self
            .inner
            .event_observer
            .lock()
            .expect("observer lock poisoned") = observer;
    }

    fn dir_key(map_dir: &Path) -> (PathBuf, String) {
        let norm = normalize_lexical(map_dir);
        let key = norm_key(&norm.to_string_lossy());
        (norm, key)
    }

    fn scan_tree_unlocked(map_dir: &Path) -> (HashSet<String>, HashMap<String, ResolvedFileTarget>) {
        let mut known_dirs = HashSet::new();
        let mut known_files = HashMap::new();
        if !map_dir.exists() {
            return (known_dirs, known_files);
        }

        fn walk(
            map_dir: &Path,
            dir: &Path,
            known_dirs: &mut HashSet<String>,
            known_files: &mut HashMap<String, ResolvedFileTarget>,
        ) {
            let Ok(entries) = fs::read_dir(dir) else {
                return;
            };
            for entry in entries.flatten() {
                let full = entry.path();
                let Some(rel) = norm_rel(map_dir, &full) else {
                    continue;
                };
                if is_ignored_rel_path(&rel) {
                    continue;
                }
                let Ok(ft) = entry.file_type() else {
                    continue;
                };
                if ft.is_dir() {
                    known_dirs.insert(rel);
                    walk(map_dir, &full, known_dirs, known_files);
                } else if ft.is_file() {
                    if let Some(resolved) =
                        sync_engine::resolve_instance_path_from_file(map_dir, &full)
                    {
                        known_files.insert(rel, resolved);
                    }
                }
            }
        }

        walk(map_dir, map_dir, &mut known_dirs, &mut known_files);
        (known_dirs, known_files)
    }

    pub fn ensure_watching(&self, map_dir: &Path) {
        let (norm_dir, d_key) = Self::dir_key(map_dir);
        let need_start = {
            let mut watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
            let state = watchers
                .entry(d_key.clone())
                .or_insert_with(|| WatcherState::new(norm_dir.clone()));
            state.watcher.is_none() && norm_dir.exists()
        };

        if !need_start {
            return;
        }

        let (scanned_dirs, scanned_files) = Self::scan_tree_unlocked(&norm_dir);
        {
            let mut watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
            if let Some(state) = watchers.get_mut(&d_key) {
                state.known_dirs = scanned_dirs;
                state.known_files = scanned_files;
            }
        }

        let inner_cb = Arc::clone(&self.inner);
        let d_key_cb = d_key.clone();
        let norm_dir_cb = norm_dir.clone();

        let watcher_res = recommended_watcher(move |res: notify::Result<Event>| {
            let Ok(ev) = res else {
                return;
            };
            if matches!(ev.kind, EventKind::Access(_)) {
                return;
            }

            let suppressed_now = {
                let ws = inner_cb.watchers.lock().expect("watchers lock poisoned");
                ws.get(&d_key_cb)
                    .map(|s| {
                        s.active_imports > 0
                            || s.suppress_all_until
                                .map(|u| u > Instant::now())
                                .unwrap_or(false)
                    })
                    .unwrap_or(false)
            };
            if suppressed_now {
                return;
            }

            let mut any_added = false;
            let mut debounces = inner_cb
                .pending_debounces
                .lock()
                .expect("debounce lock poisoned");

            let deadline = Instant::now() + Duration::from_millis(WATCH_DEBOUNCE_MS);
            for p in ev.paths {
                let norm_p = normalize_lexical(&p);
                let Some(rel) = norm_rel(&norm_dir_cb, &norm_p) else {
                    continue;
                };
                if is_ignored_rel_path(&rel) {
                    continue;
                }
                let debounce_key = format!("{}|{}", d_key_cb, norm_key(&norm_p.to_string_lossy()));
                debounces.insert(
                    debounce_key,
                    PendingDebounce {
                        dir_key: d_key_cb.clone(),
                        full_path: norm_p,
                        deadline,
                    },
                );
                any_added = true;
            }
            if any_added {
                inner_cb.debounce_cvar.notify_one();
            }
        });

        let mut watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
        let state = watchers
            .entry(d_key.clone())
            .or_insert_with(|| WatcherState::new(norm_dir.clone()));
        if state.watcher.is_some() {
            return;
        }
        drop(watchers);

        match watcher_res {
            Ok(mut w) => {
                if let Err(err) = w.watch(&norm_dir, RecursiveMode::Recursive) {
                    eprintln!(
                        "[FileWatcher] Could not watch directory {}: {err}",
                        norm_dir.display()
                    );
                } else {
                    let mut watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
                    if let Some(state) = watchers.get_mut(&d_key) {
                        if state.watcher.is_none() {
                            state.watcher = Some(w);
                        }
                    }
                    println!("[FileWatcher] Watching directory: {}", norm_dir.display());
                }
            }
            Err(err) => {
                eprintln!(
                    "[FileWatcher] Could not create watcher for {}: {err}",
                    norm_dir.display()
                );
            }
        }
    }

    pub fn suppress_map_dir(&self, map_dir: &Path, duration_ms: u64) {
        let (norm_dir, d_key) = Self::dir_key(map_dir);
        {
            let mut watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
            let state = watchers
                .entry(d_key.clone())
                .or_insert_with(|| WatcherState::new(norm_dir));
            state.suppress_all_until = Some(Instant::now() + Duration::from_millis(duration_ms));
        }

        let prefix = format!("{d_key}|");
        let mut debounces = self
            .inner
            .pending_debounces
            .lock()
            .expect("debounce lock poisoned");
        debounces.retain(|k, _| !k.starts_with(&prefix));
    }

    pub fn suppress_path(&self, map_dir: &Path, target_path: &Path, duration_ms: u64) {
        let (norm_dir, d_key) = Self::dir_key(map_dir);
        let rel = if target_path.is_absolute() {
            match norm_rel(&norm_dir, target_path) {
                Some(r) => r,
                None => return,
            }
        } else {
            target_path.to_string_lossy().replace('\\', "/")
        };
        if rel.is_empty() || rel == "." || rel.starts_with("..") {
            return;
        }
        let key = norm_key(&rel);
        let prefix = format!("{key}/");

        {
            let mut watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
            let state = watchers
                .entry(d_key.clone())
                .or_insert_with(|| WatcherState::new(norm_dir.clone()));
            state
                .suppressed_paths
                .insert(key.clone(), Instant::now() + Duration::from_millis(duration_ms));
        }

        let mut debounces = self
            .inner
            .pending_debounces
            .lock()
            .expect("debounce lock poisoned");
        debounces.retain(|_, pending| {
            if pending.dir_key != d_key {
                return true;
            }
            if let Some(pending_rel) = norm_rel(&norm_dir, &pending.full_path) {
                let pk = norm_key(&pending_rel);
                if pk == key || pk.starts_with(&prefix) {
                    return false;
                }
            }
            true
        });
    }

    pub fn begin_import_suppression(&self, map_dir: &Path) {
        let (norm_dir, d_key) = Self::dir_key(map_dir);
        {
            let mut watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
            let state = watchers
                .entry(d_key.clone())
                .or_insert_with(|| WatcherState::new(norm_dir));
            state.active_imports += 1;
        }
        let prefix = format!("{d_key}|");
        let mut debounces = self
            .inner
            .pending_debounces
            .lock()
            .expect("debounce lock poisoned");
        debounces.retain(|k, _| !k.starts_with(&prefix));
    }

    pub fn end_import_suppression(&self, map_dir: &Path) {
        let (_, d_key) = Self::dir_key(map_dir);
        let prefix = format!("{d_key}|");
        {
            let mut debounces = self
                .inner
                .pending_debounces
                .lock()
                .expect("debounce lock poisoned");
            debounces.retain(|k, _| !k.starts_with(&prefix));
        }
        let mut watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
        if let Some(state) = watchers.get_mut(&d_key) {
            state.active_imports = state.active_imports.saturating_sub(1);
            if state.active_imports == 0 {
                state.suppress_all_until = None;
            }
        }
    }

    pub fn clear_map_suppression(&self, map_dir: &Path) {
        let (_, d_key) = Self::dir_key(map_dir);
        let prefix = format!("{d_key}|");
        {
            let mut debounces = self
                .inner
                .pending_debounces
                .lock()
                .expect("debounce lock poisoned");
            debounces.retain(|k, _| !k.starts_with(&prefix));
        }
        let mut watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
        if let Some(state) = watchers.get_mut(&d_key) {
            state.suppress_all_until = None;
        }
    }

    pub fn suppress_paths_batch(&self, map_dir: &Path, target_paths: &[PathBuf], duration_ms: u64) {
        if target_paths.is_empty() {
            return;
        }
        let (norm_dir, d_key) = Self::dir_key(map_dir);
        let expiry = Instant::now() + Duration::from_millis(duration_ms);
        let mut keys = Vec::with_capacity(target_paths.len());
        for target_path in target_paths {
            let rel = if target_path.is_absolute() {
                match norm_rel(&norm_dir, target_path) {
                    Some(r) => r,
                    None => continue,
                }
            } else {
                target_path.to_string_lossy().replace('\\', "/")
            };
            if rel.is_empty() || rel == "." || rel.starts_with("..") {
                continue;
            }
            keys.push(norm_key(&rel));
        }
        if keys.is_empty() {
            return;
        }
        let key_set: HashSet<&str> = keys.iter().map(|s| s.as_str()).collect();
        {
            let mut watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
            let state = watchers
                .entry(d_key.clone())
                .or_insert_with(|| WatcherState::new(norm_dir.clone()));
            for k in &keys {
                state.suppressed_paths.insert(k.clone(), expiry);
            }
        }
        let mut debounces = self
            .inner
            .pending_debounces
            .lock()
            .expect("debounce lock poisoned");
        debounces.retain(|_, pending| {
            if pending.dir_key != d_key {
                return true;
            }
            if let Some(pending_rel) = norm_rel(&norm_dir, &pending.full_path) {
                let pk = norm_key(&pending_rel);
                if key_set.contains(pk.as_str()) {
                    return false;
                }
                let mut prefix = String::new();
                for (i, part) in pk.split('/').enumerate() {
                    if i > 0 {
                        prefix.push('/');
                    }
                    prefix.push_str(part);
                    if key_set.contains(prefix.as_str()) {
                        return false;
                    }
                }
            }
            true
        });
    }

    pub fn seed_file_hashes_from_paths(&self, map_dir: &Path, paths: &[PathBuf]) {
        if paths.is_empty() {
            return;
        }
        let (norm_dir, d_key) = Self::dir_key(map_dir);
        let mut updates = Vec::with_capacity(paths.len());
        for p in paths {
            let Some(rel) = norm_rel(&norm_dir, p) else {
                continue;
            };
            if is_ignored_rel_path(&rel) {
                continue;
            }
            if let Ok(content) = fs::read_to_string(p) {
                let resolved = sync_engine::resolve_instance_path_from_file(&norm_dir, p);
                updates.push((rel, hash_text(&content), resolved));
            }
        }
        if updates.is_empty() {
            return;
        }
        let mut watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
        if let Some(state) = watchers.get_mut(&d_key) {
            for (rel, hash, resolved) in updates {
                if let Some(res) = resolved {
                    state.known_files.insert(rel.clone(), res);
                }
                state.known_hashes.insert(rel, hash);
            }
        }
    }

    pub fn refresh_tree_after_studio_write(&self, map_dir: &Path) {
        let (norm_dir, d_key) = Self::dir_key(map_dir);
        let (scanned_dirs, scanned_files) = Self::scan_tree_unlocked(&norm_dir);
        let mut watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
        if let Some(state) = watchers.get_mut(&d_key) {
            state.known_dirs = scanned_dirs;
            state.known_files = scanned_files;
        }
    }

    pub fn record_studio_paths(&self, map_dir: &Path, touched: &[PathBuf]) {
        let (norm_dir, d_key) = Self::dir_key(map_dir);
        let mut dir_adds = Vec::new();
        let mut file_updates = Vec::new();
        let mut removals = Vec::new();
        for p in touched {
            let Some(rel) = norm_rel(&norm_dir, p) else {
                continue;
            };
            if is_ignored_rel_path(&rel) {
                continue;
            }
            if p.exists() {
                if p.is_dir() {
                    dir_adds.push(rel);
                } else if p.is_file() {
                    let resolved = sync_engine::resolve_instance_path_from_file(&norm_dir, p);
                    let hash = fs::read_to_string(p).ok().map(|c| hash_text(&c));
                    file_updates.push((rel, resolved, hash));
                }
            } else {
                removals.push(rel);
            }
        }
        let mut watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
        if let Some(state) = watchers.get_mut(&d_key) {
            for r in removals {
                let prefix = format!("{r}/");
                state.known_files.retain(|k, _| k != &r && !k.starts_with(&prefix));
                state.known_hashes.retain(|k, _| k != &r && !k.starts_with(&prefix));
                state.known_dirs.retain(|k| k != &r && !k.starts_with(&prefix));
            }
            for d in dir_adds {
                let parts: Vec<&str> = d.split('/').collect();
                for i in 1..=parts.len() {
                    state.known_dirs.insert(parts[..i].join("/"));
                }
            }
            for (rel, resolved, hash) in file_updates {
                let parts: Vec<&str> = rel.split('/').collect();
                for i in 1..parts.len() {
                    state.known_dirs.insert(parts[..i].join("/"));
                }
                if let Some(res) = resolved {
                    state.known_files.insert(rel.clone(), res);
                }
                if let Some(h) = hash {
                    state.known_hashes.insert(rel, h);
                }
            }
        }
    }

    pub fn stop_watching(&self, map_dir: &Path) {
        let (_, d_key) = Self::dir_key(map_dir);
        let server_id = self.server_instance_id();

        let prefix = format!("{d_key}|");
        {
            let mut debounces = self
                .inner
                .pending_debounces
                .lock()
                .expect("debounce lock poisoned");
            debounces.retain(|k, _| !k.starts_with(&prefix));
        }

        let mut watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
        if let Some(mut state) = watchers.remove(&d_key) {
            let latest_seq = state.next_seq - 1;
            for l in state.listeners.drain(..) {
                let _ = l.tx.send(PollEventsResponse {
                    server_instance_id: server_id.clone(),
                    latest_seq,
                    events: Vec::new(),
                });
            }
            drop(state.watcher.take());
        }
    }

    pub fn close_all(&self) {
        let server_id = self.server_instance_id();
        {
            let mut debounces = self
                .inner
                .pending_debounces
                .lock()
                .expect("debounce lock poisoned");
            debounces.clear();
        }
        let mut watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
        for (_, mut state) in watchers.drain() {
            let latest_seq = state.next_seq - 1;
            for l in state.listeners.drain(..) {
                let _ = l.tx.send(PollEventsResponse {
                    server_instance_id: server_id.clone(),
                    latest_seq,
                    events: Vec::new(),
                });
            }
            drop(state.watcher.take());
        }
    }

    fn handle_fs_event(inner: &Arc<Inner>, dir_key: &str, full_path: &Path) {
        let map_dir = {
            let mut watchers = inner.watchers.lock().expect("watchers lock poisoned");
            let Some(state) = watchers.get_mut(dir_key) else {
                return;
            };
            let Some(rel_path) = norm_rel(&state.map_dir, full_path) else {
                return;
            };
            if is_ignored_rel_path(&rel_path) {
                return;
            }
            if state.is_suppressed(&rel_path, Instant::now()) {
                return;
            }
            state.map_dir.clone()
        };

        let rel_path = match norm_rel(&map_dir, full_path) {
            Some(r) => r,
            None => return,
        };

        let mut produced_events: Vec<SyncEvent> = Vec::new();

        if full_path.exists() {
            let Ok(meta) = fs::metadata(full_path) else {
                return;
            };
            if meta.is_dir() {
                Self::process_dir_created(inner, dir_key, &map_dir, full_path, &rel_path, &mut produced_events);
            } else if meta.is_file() {
                if let Some(ev) = Self::process_file_event(inner, dir_key, &map_dir, full_path, &rel_path) {
                    produced_events.push(ev);
                }
            }
        } else {
            Self::process_deleted(inner, dir_key, &map_dir, full_path, &rel_path, &mut produced_events);
        }

        for ev in produced_events {
            Self::publish_event_inner(inner, &map_dir, ev);
        }
    }

    fn process_dir_created(
        inner: &Arc<Inner>,
        dir_key: &str,
        map_dir: &Path,
        full_path: &Path,
        rel_path: &str,
        out_events: &mut Vec<SyncEvent>,
    ) {
        let was_known_dir = {
            let mut watchers = inner.watchers.lock().expect("watchers lock poisoned");
            let Some(state) = watchers.get_mut(dir_key) else {
                return;
            };
            let was = state.known_dirs.contains(rel_path);
            let mut acc = String::new();
            for (i, part) in rel_path.split('/').enumerate() {
                if i > 0 {
                    acc.push('/');
                }
                acc.push_str(part);
                state.known_dirs.insert(acc.clone());
            }
            was
        };

        if !was_known_dir {
            let parts: Vec<String> = rel_path.split('/').map(|s| s.to_string()).collect();
            let has_init_or_special = fs::read_dir(full_path)
                .ok()
                .map(|rd| {
                    rd.flatten().any(|e| {
                        let n = e.file_name().to_string_lossy().into_owned();
                        n == "gui.json" || n == "model.json" || is_init_script_filename(&n)
                    })
                })
                .unwrap_or(false);

            if parts.len() >= 2 && !has_init_or_special {
                println!("[FileWatcher] Folder created: {}", parts.join("."));
                out_events.push(SyncEvent::folder_create(parts, None));
            }

            Self::scan_new_subtree(inner, dir_key, map_dir, full_path, out_events);
        }
    }

    fn scan_new_subtree(
        inner: &Arc<Inner>,
        dir_key: &str,
        map_dir: &Path,
        dir_path: &Path,
        out_events: &mut Vec<SyncEvent>,
    ) {
        let Ok(entries) = fs::read_dir(dir_path) else {
            return;
        };
        let mut sorted: Vec<_> = entries.flatten().collect();
        sorted.sort_by_key(|e| e.file_name());

        for entry in sorted {
            let full = entry.path();
            let Some(rel) = norm_rel(map_dir, &full) else {
                continue;
            };
            if is_ignored_rel_path(&rel) {
                continue;
            }
            let Ok(ft) = entry.file_type() else {
                continue;
            };
            if ft.is_dir() {
                let was_known = {
                    let mut watchers = inner.watchers.lock().expect("watchers lock poisoned");
                    let Some(state) = watchers.get_mut(dir_key) else {
                        return;
                    };
                    let was = state.known_dirs.contains(&rel);
                    state.known_dirs.insert(rel.clone());
                    was
                };
                if !was_known {
                    let parts: Vec<String> = rel.split('/').map(|s| s.to_string()).collect();
                    let has_special = fs::read_dir(&full)
                        .ok()
                        .map(|rd| {
                            rd.flatten().any(|e| {
                                let n = e.file_name().to_string_lossy().into_owned();
                                n == "gui.json" || n == "model.json" || is_init_script_filename(&n)
                            })
                        })
                        .unwrap_or(false);
                    if parts.len() >= 2 && !has_special {
                        out_events.push(SyncEvent::folder_create(parts, None));
                    }
                }
                Self::scan_new_subtree(inner, dir_key, map_dir, &full, out_events);
            } else if ft.is_file() {
                let already_known = {
                    let watchers = inner.watchers.lock().expect("watchers lock poisoned");
                    watchers
                        .get(dir_key)
                        .map(|s| s.known_files.contains_key(&rel))
                        .unwrap_or(false)
                };
                if !already_known {
                    if let Some(ev) = Self::process_file_event(inner, dir_key, map_dir, &full, &rel) {
                        out_events.push(ev);
                    }
                }
            }
        }
    }

    fn process_file_event(
        inner: &Arc<Inner>,
        dir_key: &str,
        map_dir: &Path,
        full_path: &Path,
        rel_path: &str,
    ) -> Option<SyncEvent> {
        let resolved = sync_engine::resolve_instance_path_from_file(map_dir, full_path)?;

        let was_known_file = {
            let mut watchers = inner.watchers.lock().expect("watchers lock poisoned");
            let state = watchers.get_mut(dir_key)?;
            let was = state.known_files.contains_key(rel_path);

            let parts: Vec<&str> = rel_path.split('/').collect();
            for i in 1..parts.len() {
                state.known_dirs.insert(parts[..i].join("/"));
            }
            state.known_files.insert(rel_path.to_string(), resolved.clone());
            was
        };

        let content = fs::read_to_string(full_path).ok()?;
        let new_hash = hash_text(&content);

        // Deduplicate unchanged file events (prevents late OS notification echo storms for GUIs, Models, Lighting, Settings, Scripts)
        {
            let mut watchers = inner.watchers.lock().expect("watchers lock poisoned");
            if let Some(state) = watchers.get_mut(dir_key) {
                if was_known_file {
                    if let Some(prev_hash) = state.known_hashes.get(rel_path) {
                        if prev_hash == &new_hash {
                            return None;
                        }
                    }
                }
                state.known_hashes.insert(rel_path.to_string(), new_hash.clone());
            }
        }

        match resolved {
            ResolvedFileTarget::Gui { path } => {
                let gui_tree: Value = serde_json::from_str(&content).ok()?;
                println!("[FileWatcher] GUI update: {}", path.join("."));
                Some(SyncEvent {
                    kind: "gui_update".to_string(),
                    path: Some(path),
                    old_path: None,
                    new_path: None,
                    class_name: None,
                    run_context: None,
                    source: None,
                    gui_tree: Some(gui_tree),
                    model_data: None,
                    lighting_data: None,
                    settings_data: None,
                    origin_client_id: None,
                    seq: 0,
                    id: String::new(),
                    timestamp: 0,
                })
            }
            ResolvedFileTarget::Lighting { .. } => {
                let lighting_data: Value = serde_json::from_str(&content).ok()?;
                println!("[FileWatcher] Lighting settings update");
                Some(SyncEvent {
                    kind: "lighting_update".to_string(),
                    path: None,
                    old_path: None,
                    new_path: None,
                    class_name: None,
                    run_context: None,
                    source: None,
                    gui_tree: None,
                    model_data: None,
                    lighting_data: Some(lighting_data),
                    settings_data: None,
                    origin_client_id: None,
                    seq: 0,
                    id: String::new(),
                    timestamp: 0,
                })
            }
            ResolvedFileTarget::GameSettings { .. } => {
                let settings_data: Value = serde_json::from_str(&content).ok()?;
                println!("[FileWatcher] Game settings update");
                Some(SyncEvent {
                    kind: "game_settings_update".to_string(),
                    path: None,
                    old_path: None,
                    new_path: None,
                    class_name: None,
                    run_context: None,
                    source: None,
                    gui_tree: None,
                    model_data: None,
                    lighting_data: None,
                    settings_data: Some(settings_data),
                    origin_client_id: None,
                    seq: 0,
                    id: String::new(),
                    timestamp: 0,
                })
            }
            ResolvedFileTarget::Model { path } => {
                let model_data: Value = serde_json::from_str(&content).ok()?;
                println!("[FileWatcher] Model update: {}", path.join("."));
                Some(SyncEvent {
                    kind: "model_update".to_string(),
                    path: Some(path),
                    old_path: None,
                    new_path: None,
                    class_name: None,
                    run_context: None,
                    source: None,
                    gui_tree: None,
                    model_data: Some(model_data),
                    lighting_data: None,
                    settings_data: None,
                    origin_client_id: None,
                    seq: 0,
                    id: String::new(),
                    timestamp: 0,
                })
            }
            ResolvedFileTarget::Script {
                path,
                class_name,
                run_context,
                ..
            } => {
                let mut manifest = sync_engine::load_manifest(map_dir);
                let key = path.join("/");
                if was_known_file {
                    if let Some(existing) = manifest.scripts.get(&key) {
                        if existing.hash == new_hash && existing.rel_file == rel_path {
                            return None;
                        }
                    }
                }

                manifest.scripts.insert(
                    key,
                    ManifestEntry {
                        path: path.clone(),
                        rel_file: rel_path.to_string(),
                        hash: new_hash,
                    },
                );
                sync_engine::save_manifest(map_dir, &manifest);

                println!("[FileWatcher] Script update: {}", path.join("."));
                Some(SyncEvent::script_update(
                    path,
                    class_name,
                    run_context,
                    content,
                    None,
                ))
            }
        }
    }

    fn process_deleted(
        inner: &Arc<Inner>,
        dir_key: &str,
        map_dir: &Path,
        full_path: &Path,
        rel_path: &str,
        out_events: &mut Vec<SyncEvent>,
    ) {
        enum DeleteAction {
            Dir,
            File(ResolvedFileTarget),
            None,
        }

        let action = {
            let mut watchers = inner.watchers.lock().expect("watchers lock poisoned");
            let Some(state) = watchers.get_mut(dir_key) else {
                return;
            };

            if state.known_dirs.remove(rel_path) {
                let prefix = format!("{rel_path}/");
                state.known_dirs.retain(|d| !d.starts_with(&prefix));
                state.known_files.retain(|f, _| !f.starts_with(&prefix));
                DeleteAction::Dir
            } else if let Some(resolved) = state.known_files.remove(rel_path) {
                DeleteAction::File(resolved)
            } else if let Some(resolved) =
                sync_engine::resolve_instance_path_from_file(map_dir, full_path)
            {
                DeleteAction::File(resolved)
            } else {
                DeleteAction::None
            }
        };

        match action {
            DeleteAction::Dir => {
                let prefix = format!("{rel_path}/");
                let mut manifest = sync_engine::load_manifest(map_dir);
                let before = manifest.scripts.len();
                manifest
                    .scripts
                    .retain(|k, _| k != rel_path && !k.starts_with(&prefix));
                if manifest.scripts.len() != before {
                    sync_engine::save_manifest(map_dir, &manifest);
                }
                let parts: Vec<String> = rel_path.split('/').map(|s| s.to_string()).collect();
                if parts.len() >= 2 {
                    println!(
                        "[FileWatcher] Directory deleted in IDE -> Studio: {}",
                        parts.join(".")
                    );
                    out_events.push(SyncEvent::delete(parts, None));
                }
            }
            DeleteAction::File(resolved) => {
                if resolved.is_script() {
                    let key = resolved.path().join("/");
                    let mut manifest = sync_engine::load_manifest(map_dir);
                    if manifest.scripts.remove(&key).is_some() {
                        sync_engine::save_manifest(map_dir, &manifest);
                    }
                }
                let path = resolved.path().to_vec();
                let is_singleton_cfg = matches!(
                    resolved,
                    ResolvedFileTarget::Lighting { .. } | ResolvedFileTarget::GameSettings { .. }
                );
                if !path.is_empty() && !is_singleton_cfg {
                    println!(
                        "[FileWatcher] File deleted in IDE -> Studio: {}",
                        path.join(".")
                    );
                    out_events.push(SyncEvent::delete(path, None));
                }
            }
            DeleteAction::None => {}
        }
    }

    pub fn publish_event(&self, map_dir: &Path, event: SyncEvent) -> Option<SyncEvent> {
        Self::publish_event_inner(&self.inner, map_dir, event)
    }

    fn publish_event_inner(
        inner: &Arc<Inner>,
        map_dir: &Path,
        mut event: SyncEvent,
    ) -> Option<SyncEvent> {
        let (norm_dir, d_key) = Self::dir_key(map_dir);
        let server_id = inner
            .server_instance_id
            .lock()
            .expect("instance id lock poisoned")
            .clone();

        let enriched = {
            let mut watchers = inner.watchers.lock().expect("watchers lock poisoned");
            let state = watchers
                .entry(d_key)
                .or_insert_with(|| WatcherState::new(norm_dir.clone()));

            // Deduplicate rapid double delete events on the exact same instance path
            if event.kind == "delete" {
                if let Some(ref p) = event.path {
                    let now = Instant::now();
                    state
                        .recent_deletes
                        .retain(|_, ts| now.saturating_duration_since(*ts) <= Duration::from_millis(1000));
                    let del_key = norm_key(&p.join("/"));
                    if let Some(last) = state.recent_deletes.get(&del_key) {
                        if now.saturating_duration_since(*last) < Duration::from_millis(300) {
                            return None;
                        }
                    }
                    state.recent_deletes.insert(del_key, now);
                }
            }

            event.seq = state.next_seq;
            state.next_seq += 1;
            if event.id.is_empty() {
                event.id = format!("{}{}", epoch_ms(), &generate_hex_id()[..6]);
            }
            if event.timestamp == 0 {
                event.timestamp = epoch_ms();
            }

            state.events.push_back(event.clone());
            if state.events.len() > MAX_EVENT_HISTORY {
                state.events.pop_front();
            }

            // Wake matching long-poll listeners
            let latest_seq = state.next_seq - 1;
            let mut remaining = Vec::new();
            for listener in state.listeners.drain(..) {
                let matching: Vec<SyncEvent> = state
                    .events
                    .iter()
                    .filter(|ev| {
                        ev.seq > listener.since_seq
                            && (listener.client_id.is_none()
                                || ev.origin_client_id.as_deref()
                                    != listener.client_id.as_deref())
                    })
                    .cloned()
                    .collect();
                if !matching.is_empty() {
                    let _ = listener.tx.send(PollEventsResponse {
                        server_instance_id: server_id.clone(),
                        latest_seq,
                        events: matching,
                    });
                } else {
                    remaining.push(listener);
                }
            }
            state.listeners = remaining;

            event
        };

        let obs = inner
            .event_observer
            .lock()
            .expect("observer lock poisoned")
            .clone();
        if let Some(cb) = obs {
            cb(&norm_dir, &enriched);
        }

        Some(enriched)
    }

    pub fn get_latest_seq(&self, map_dir: &Path) -> u64 {
        let (_, d_key) = Self::dir_key(map_dir);
        let watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
        watchers
            .get(&d_key)
            .map(|s| s.next_seq - 1)
            .unwrap_or(0)
    }

    pub fn poke_listeners(&self, map_dir: &Path) {
        let (_, d_key) = Self::dir_key(map_dir);
        let server_id = self.server_instance_id();
        let mut watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
        let Some(state) = watchers.get_mut(&d_key) else {
            return;
        };
        for listener in state.listeners.drain(..) {
            let _ = listener.tx.send(PollEventsResponse {
                server_instance_id: server_id.clone(),
                latest_seq: listener.since_seq,
                events: Vec::new(),
            });
        }
    }

    pub async fn wait_for_events(
        &self,
        map_dir: &Path,
        since_seq: u64,
        client_id: Option<&str>,
        timeout_ms: u64,
    ) -> PollEventsResponse {
        self.ensure_watching(map_dir);
        let (_, d_key) = Self::dir_key(map_dir);
        let clamped_timeout = timeout_ms.min(25_000);
        let server_id = self.server_instance_id();

        let rx_or_immediate = {
            let mut watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
            let state = watchers
                .entry(d_key.clone())
                .or_insert_with(|| WatcherState::new(normalize_lexical(map_dir)));

            let immediate: Vec<SyncEvent> = state
                .events
                .iter()
                .filter(|ev| {
                    ev.seq > since_seq
                        && (client_id.is_none()
                            || ev.origin_client_id.as_deref() != client_id)
                })
                .cloned()
                .collect();

            if !immediate.is_empty() || clamped_timeout == 0 {
                Ok(PollEventsResponse {
                    server_instance_id: server_id.clone(),
                    latest_seq: state.next_seq - 1,
                    events: immediate,
                })
            } else {
                let id = self.inner.next_listener_id.fetch_add(1, Ordering::Relaxed);
                let (tx, rx) = oneshot::channel();
                state.listeners.push(PendingListener {
                    id,
                    since_seq,
                    client_id: client_id.map(|s| s.to_string()),
                    tx,
                });
                Err((id, rx))
            }
        };

        let (listener_id, rx) = match rx_or_immediate {
            Ok(resp) => return resp,
            Err(pair) => pair,
        };

        match tokio::time::timeout(Duration::from_millis(clamped_timeout), rx).await {
            Ok(Ok(resp)) => resp,
            _ => {
                // Remove stale listener on timeout or closed sender
                let mut watchers = self.inner.watchers.lock().expect("watchers lock poisoned");
                let latest_seq = if let Some(state) = watchers.get_mut(&d_key) {
                    state.listeners.retain(|l| l.id != listener_id);
                    state.next_seq - 1
                } else {
                    since_seq
                };
                PollEventsResponse {
                    server_instance_id: server_id,
                    latest_seq,
                    events: Vec::new(),
                }
            }
        }
    }
}

impl Default for FileWatcher {
    fn default() -> Self {
        Self::new()
    }
}

impl Drop for FileWatcher {
    fn drop(&mut self) {
        self.close_all();
        self.inner.shutdown.store(true, Ordering::Relaxed);
        {
            let _g = self
                .inner
                .pending_debounces
                .lock()
                .expect("debounce lock poisoned");
            self.inner.debounce_cvar.notify_all();
        }
        if let Some(handle) = self.worker_thread.lock().expect("worker lock").take() {
            let _ = handle.join();
        }
    }
}
