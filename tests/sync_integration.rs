use bloxsync::config::ConfigManager;
use bloxsync::server::{self, AppState, RunningServer};
use bloxsync::sync_engine;
use serde_json::{json, Value};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tempfile::TempDir;

struct TestHarness {
    _tmp: TempDir,
    maps_dir: PathBuf,
    port: u16,
    ipv6_bound: bool,
    server: Option<RunningServer>,
    client: reqwest::Client,
}

impl TestHarness {
    async fn start() -> Self {
        let tmp = TempDir::new().expect("create temp dir");
        let root_dir = tmp.path().to_path_buf();
        let maps_dir = root_dir.join("maps");
        fs::create_dir_all(&maps_dir).expect("create maps dir");

        let config = Arc::new(ConfigManager::new(
            root_dir.clone(),
            root_dir.clone(),
            None,
            0,
        ));
        config
            .update_settings(&json!({
                "mapsDir": maps_dir.to_string_lossy(),
                "autoFetchOnStartup": true,
                "liveSync": true
            }))
            .expect("write test settings");

        let state = AppState::new(config);
        let running = server::start_server(state, 0, false)
            .await
            .expect("start test server");

        let port = running.port;
        let ipv6_bound = running.ipv6_bound;
        let client = reqwest::Client::builder()
            .timeout(Duration::from_secs(30))
            .build()
            .expect("build reqwest client");

        Self {
            _tmp: tmp,
            maps_dir,
            port,
            ipv6_bound,
            server: Some(running),
            client,
        }
    }

    fn url(&self, path: &str) -> String {
        format!("http://127.0.0.1:{}{}", self.port, path)
    }

    async fn get_json(&self, path: &str) -> (u16, Value) {
        let resp = self
            .client
            .get(self.url(path))
            .send()
            .await
            .expect("GET request failed");
        let status = resp.status().as_u16();
        let val: Value = resp.json().await.expect("parse GET json");
        (status, val)
    }

    async fn post_json(&self, path: &str, body: Value) -> (u16, Value) {
        let resp = self
            .client
            .post(self.url(path))
            .json(&body)
            .send()
            .await
            .expect("POST request failed");
        let status = resp.status().as_u16();
        let val: Value = resp.json().await.expect("parse POST json");
        (status, val)
    }

    async fn poll_until<F>(
        &self,
        map_key: &str,
        client_id: &str,
        initial_since: u64,
        predicate: F,
    ) -> (Vec<Value>, u64, bool)
    where
        F: Fn(&[Value]) -> bool,
    {
        let deadline = Instant::now() + Duration::from_secs(5);
        let mut since = initial_since;
        let mut collected = Vec::new();

        while Instant::now() < deadline {
            let qs = format!(
                "/api/poll-changes?timeout=400&since={since}&clientId={}&mapKey={}",
                urlencoded(client_id),
                urlencoded(map_key)
            );
            let (status, data) = self.get_json(&qs).await;
            assert_eq!(status, 200);
            if let Some(ls) = data.get("latestSeq").and_then(|v| v.as_u64()) {
                if ls > since {
                    since = ls;
                }
            }
            if let Some(arr) = data.get("events").and_then(|v| v.as_array()) {
                if !arr.is_empty() {
                    collected.extend(arr.iter().cloned());
                    if predicate(&collected) {
                        return (collected, since, false);
                    }
                }
            }
            tokio::time::sleep(Duration::from_millis(40)).await;
        }
        (collected, since, true)
    }

    async fn shutdown(mut self) {
        if let Some(s) = self.server.take() {
            s.shutdown().await;
        }
    }
}

fn urlencoded(s: &str) -> String {
    let mut out = String::new();
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{:02X}", b));
        }
    }
    out
}

fn ev_path_str(ev: &Value) -> String {
    ev.get("path")
        .and_then(|v| v.as_array())
        .map(|arr| {
            arr.iter()
                .filter_map(|x| x.as_str())
                .collect::<Vec<_>>()
                .join("/")
        })
        .unwrap_or_default()
}

fn ev_type(ev: &Value) -> &str {
    ev.get("type").and_then(|v| v.as_str()).unwrap_or("")
}

#[tokio::test]
async fn full_bloxsync_integration_suite() {
    let h = TestHarness::start().await;

    // -------------------------------------------------------------------------
    // TEST 1: Handshake + Import + Studio -> IDE create/update/rename/delete
    // -------------------------------------------------------------------------
    {
        let client_a = "studio-client-a1";
        let (st, hs) = h
            .post_json(
                "/api/handshake",
                json!({ "placeId": "100001", "placeName": "Alpha Arena", "clientId": client_a }),
            )
            .await;
        assert_eq!(st, 200);
        assert_eq!(hs["status"], "connected");
        assert_eq!(hs["autoFetch"], true);
        let map_key_a = hs["mapKey"].as_str().unwrap().to_string();
        let map_dir_a = h.maps_dir.join(hs["map"]["folderName"].as_str().unwrap());

        let (st, _) = h
            .post_json(
                "/api/import",
                json!({
                    "placeId": "100001",
                    "placeName": "Alpha Arena",
                    "mapKey": map_key_a,
                    "clientId": client_a,
                    "scripts": [
                        { "path": ["ServerScriptService", "GameLoop"], "className": "Script", "source": "print(\"GameLoop v1\")" },
                        { "path": ["ReplicatedStorage", "Modules", "Combat", "DamageCalc"], "className": "ModuleScript", "source": "return function(x) return x * 2 end" }
                    ],
                    "models": [],
                    "guis": []
                }),
            )
            .await;
        assert_eq!(st, 200);

        let game_loop_file = map_dir_a.join("ServerScriptService/GameLoop.server.luau");
        let damage_file = map_dir_a.join("ReplicatedStorage/Modules/Combat/DamageCalc.luau");
        assert!(game_loop_file.exists());
        assert!(damage_file.exists());

        let (st, _) = h
            .post_json(
                "/api/create-folder",
                json!({ "mapKey": map_key_a, "clientId": client_a, "path": ["ReplicatedStorage", "SharedData"] }),
            )
            .await;
        assert_eq!(st, 200);
        assert!(map_dir_a.join("ReplicatedStorage/SharedData").is_dir());

        let (st, _) = h
            .post_json(
                "/api/update-script",
                json!({
                    "mapKey": map_key_a,
                    "clientId": client_a,
                    "path": ["ServerScriptService", "GameLoop"],
                    "className": "Script",
                    "source": "print(\"GameLoop v2\")"
                }),
            )
            .await;
        assert_eq!(st, 200);
        assert_eq!(
            fs::read_to_string(&game_loop_file).unwrap(),
            "print(\"GameLoop v2\")"
        );

        let (st, ren_script) = h
            .post_json(
                "/api/rename-instance",
                json!({
                    "mapKey": map_key_a,
                    "clientId": client_a,
                    "className": "Script",
                    "oldPath": ["ServerScriptService", "GameLoop"],
                    "newPath": ["ServerScriptService", "MainLoop"]
                }),
            )
            .await;
        assert_eq!(st, 200);
        assert_eq!(ren_script["success"], true);
        let main_loop_file = map_dir_a.join("ServerScriptService/MainLoop.server.luau");
        assert!(!game_loop_file.exists());
        assert!(main_loop_file.exists());

        let (st, ren_folder) = h
            .post_json(
                "/api/rename-instance",
                json!({
                    "mapKey": map_key_a,
                    "clientId": client_a,
                    "className": "Folder",
                    "oldPath": ["ReplicatedStorage", "Modules", "Combat"],
                    "newPath": ["ReplicatedStorage", "Modules", "Battle"]
                }),
            )
            .await;
        assert_eq!(st, 200);
        assert_eq!(ren_folder["success"], true);
        assert!(!map_dir_a.join("ReplicatedStorage/Modules/Combat").exists());
        assert!(map_dir_a
            .join("ReplicatedStorage/Modules/Battle/DamageCalc.luau")
            .exists());

        let (st, del_script) = h
            .post_json(
                "/api/delete-instance",
                json!({
                    "mapKey": map_key_a,
                    "clientId": client_a,
                    "path": ["ServerScriptService", "MainLoop"]
                }),
            )
            .await;
        assert_eq!(st, 200);
        assert_eq!(del_script["success"], true);
        assert!(!main_loop_file.exists());

        let (st, del_folder) = h
            .post_json(
                "/api/delete-instance",
                json!({
                    "mapKey": map_key_a,
                    "clientId": client_a,
                    "path": ["ReplicatedStorage", "Modules", "Battle"]
                }),
            )
            .await;
        assert_eq!(st, 200);
        assert_eq!(del_folder["success"], true);
        assert!(!map_dir_a.join("ReplicatedStorage/Modules/Battle").exists());
    }

    // -------------------------------------------------------------------------
    // TEST 2: IDE -> Studio subtree paste, edit, file/folder/GUI deletion
    // -------------------------------------------------------------------------
    {
        let client = "studio-client-a1";
        let (_, hs) = h
            .post_json(
                "/api/handshake",
                json!({ "placeId": "100001", "placeName": "Alpha Arena", "clientId": client }),
            )
            .await;
        let map_key_a = hs["mapKey"].as_str().unwrap().to_string();
        let map_dir_a = h.maps_dir.join(hs["map"]["folderName"].as_str().unwrap());
        let cursor = hs["latestSeq"].as_u64().unwrap();

        tokio::time::sleep(Duration::from_millis(250)).await;

        let ide_subdir = map_dir_a.join("ServerStorage/Weapons/SwordPack");
        fs::create_dir_all(&ide_subdir).unwrap();
        let ide_script = ide_subdir.join("Slash.luau");
        fs::write(&ide_script, "return { damage = 25 }").unwrap();

        let (_, cursor, timed_out) = h
            .poll_until(&map_key_a, client, cursor, |evs| {
                evs.iter()
                    .any(|e| ev_type(e) == "update" && ev_path_str(e) == "ServerStorage/Weapons/SwordPack/Slash")
            })
            .await;
        assert!(!timed_out, "IDE subtree creation should emit update event");

        fs::write(&ide_script, "return { damage = 50 }").unwrap();
        let (_, cursor, timed_out) = h
            .poll_until(&map_key_a, client, cursor, |evs| {
                evs.iter()
                    .any(|e| ev_type(e) == "update" && e["source"] == "return { damage = 50 }")
            })
            .await;
        assert!(!timed_out, "IDE edit should emit update event");

        let single_file = map_dir_a.join("ServerStorage/TempFlag.luau");
        fs::write(&single_file, "return true").unwrap();
        let (_, cursor, timed_out) = h
            .poll_until(&map_key_a, client, cursor, |evs| {
                evs.iter()
                    .any(|e| ev_type(e) == "update" && ev_path_str(e) == "ServerStorage/TempFlag")
            })
            .await;
        assert!(!timed_out);

        fs::remove_file(&single_file).unwrap();
        let (_, cursor, timed_out) = h
            .poll_until(&map_key_a, client, cursor, |evs| {
                evs.iter()
                    .any(|e| ev_type(e) == "delete" && ev_path_str(e) == "ServerStorage/TempFlag")
            })
            .await;
        assert!(!timed_out, "IDE single file delete should emit delete");

        fs::remove_dir_all(map_dir_a.join("ServerStorage/Weapons")).unwrap();
        let (_, cursor, timed_out) = h
            .poll_until(&map_key_a, client, cursor, |evs| {
                evs.iter()
                    .any(|e| ev_type(e) == "delete" && ev_path_str(e) == "ServerStorage/Weapons")
            })
            .await;
        assert!(!timed_out, "IDE folder delete should emit delete");

        let gui_dir = map_dir_a.join("StarterGui/HudGui");
        fs::create_dir_all(&gui_dir).unwrap();
        fs::write(gui_dir.join("gui.json"), "{\"Enabled\":true}").unwrap();
        let (_, cursor, timed_out) = h
            .poll_until(&map_key_a, client, cursor, |evs| {
                evs.iter()
                    .any(|e| ev_type(e) == "gui_update" && ev_path_str(e) == "StarterGui/HudGui")
            })
            .await;
        assert!(!timed_out);

        fs::remove_dir_all(&gui_dir).unwrap();
        let (_, _, timed_out) = h
            .poll_until(&map_key_a, client, cursor, |evs| {
                evs.iter()
                    .any(|e| ev_type(e) == "delete" && ev_path_str(e) == "StarterGui/HudGui")
            })
            .await;
        assert!(!timed_out, "IDE GUI folder delete should emit delete");
    }

    // -------------------------------------------------------------------------
    // TEST 3: Two Studios on DIFFERENT places stay strictly isolated
    // -------------------------------------------------------------------------
    {
        let studio1 = "studio-place-1";
        let studio2 = "studio-place-2";
        let (_, hs1) = h
            .post_json(
                "/api/handshake",
                json!({ "placeId": "200001", "placeName": "Place One", "clientId": studio1 }),
            )
            .await;
        let (_, hs2) = h
            .post_json(
                "/api/handshake",
                json!({ "placeId": "200002", "placeName": "Place Two", "clientId": studio2 }),
            )
            .await;
        assert_ne!(hs1["mapKey"], hs2["mapKey"]);

        let k1 = hs1["mapKey"].as_str().unwrap().to_string();
        let k2 = hs2["mapKey"].as_str().unwrap().to_string();
        let d1 = h.maps_dir.join(hs1["map"]["folderName"].as_str().unwrap());
        let d2 = h.maps_dir.join(hs2["map"]["folderName"].as_str().unwrap());
        let c1 = hs1["latestSeq"].as_u64().unwrap();
        let c2 = hs2["latestSeq"].as_u64().unwrap();

        tokio::time::sleep(Duration::from_millis(250)).await;

        fs::create_dir_all(d1.join("Workspace")).unwrap();
        fs::write(d1.join("Workspace/ScriptA.server.luau"), "print(\"one\")").unwrap();
        fs::create_dir_all(d2.join("Workspace")).unwrap();
        fs::write(d2.join("Workspace/ScriptB.server.luau"), "print(\"two\")").unwrap();

        let (p1, p2) = tokio::join!(
            h.poll_until(&k1, studio1, c1, |evs| evs
                .iter()
                .any(|e| ev_path_str(e) == "Workspace/ScriptA")),
            h.poll_until(&k2, studio2, c2, |evs| evs
                .iter()
                .any(|e| ev_path_str(e) == "Workspace/ScriptB"))
        );

        assert!(!p1.2);
        assert!(!p2.2);
        assert!(!p1.0.iter().any(|e| ev_path_str(e) == "Workspace/ScriptB"));
        assert!(!p2.0.iter().any(|e| ev_path_str(e) == "Workspace/ScriptA"));

        let (_, status_res) = h.get_json("/api/status").await;
        assert!(status_res["connectedStudioCount"].as_u64().unwrap() >= 2);
    }

    // -------------------------------------------------------------------------
    // TEST 4: Two Studios on SAME place + Play Mode
    // -------------------------------------------------------------------------
    {
        let s1 = "same-place-studio-1";
        let s2 = "same-place-studio-2";
        let (_, hs1) = h
            .post_json(
                "/api/handshake",
                json!({ "placeId": "300001", "placeName": "Shared Arena", "clientId": s1 }),
            )
            .await;
        assert_eq!(hs1["autoFetch"], true);

        let (_, hs2) = h
            .post_json(
                "/api/handshake",
                json!({ "placeId": "300001", "placeName": "Shared Arena", "clientId": s2 }),
            )
            .await;
        assert_eq!(hs2["otherActiveClients"], 1);
        assert_eq!(hs2["autoFetch"], false);
        assert_eq!(hs2["autoPull"], true);

        let shared_key = hs1["mapKey"].as_str().unwrap().to_string();
        let cur1 = hs1["latestSeq"].as_u64().unwrap();
        let cur2 = hs2["latestSeq"].as_u64().unwrap();

        h.post_json(
            "/api/update-script",
            json!({
                "mapKey": shared_key,
                "clientId": s1,
                "path": ["ReplicatedStorage", "SharedConfig"],
                "className": "ModuleScript",
                "source": "return { version = 99 }"
            }),
        )
        .await;

        let (_, cur2, timed_out) = h
            .poll_until(&shared_key, s2, cur2, |evs| {
                evs.iter().any(|e| {
                    ev_type(e) == "update"
                        && ev_path_str(e) == "ReplicatedStorage/SharedConfig"
                        && e["source"] == "return { version = 99 }"
                })
            })
            .await;
        assert!(!timed_out);

        let (_, echo_res) = h
            .get_json(&format!(
                "/api/poll-changes?timeout=150&since={cur1}&clientId={s1}&mapKey={}",
                urlencoded(&shared_key)
            ))
            .await;
        assert_eq!(echo_res["events"].as_array().unwrap().len(), 0);
        let cur1 = echo_res["latestSeq"].as_u64().unwrap();

        h.post_json(
            "/api/rename-instance",
            json!({
                "mapKey": shared_key,
                "clientId": s2,
                "className": "ModuleScript",
                "oldPath": ["ReplicatedStorage", "SharedConfig"],
                "newPath": ["ReplicatedStorage", "GlobalConfig"]
            }),
        )
        .await;

        let (_, _, timed_out) = h
            .poll_until(&shared_key, s1, cur1, |evs| {
                evs.iter().any(|e| {
                    ev_type(e) == "rename"
                        && e["oldPath"] == json!(["ReplicatedStorage", "SharedConfig"])
                        && e["newPath"] == json!(["ReplicatedStorage", "GlobalConfig"])
                })
            })
            .await;
        assert!(!timed_out);

        let (_, play_poll) = h
            .get_json(&format!(
                "/api/poll-changes?timeout=100&since={cur2}&clientId={s2}&mapKey={}&isPlayMode=1",
                urlencoded(&shared_key)
            ))
            .await;
        assert_eq!(play_poll["events"].as_array().unwrap().len(), 0);
        assert_eq!(play_poll["latestSeq"].as_u64().unwrap(), cur2);

        h.post_json(
            "/api/delete-instance",
            json!({
                "mapKey": shared_key,
                "clientId": s1,
                "path": ["ReplicatedStorage", "GlobalConfig"]
            }),
        )
        .await;

        let (_, _, timed_out) = h
            .poll_until(&shared_key, s2, cur2, |evs| {
                evs.iter().any(|e| {
                    ev_type(e) == "delete" && ev_path_str(e) == "ReplicatedStorage/GlobalConfig"
                })
            })
            .await;
        assert!(!timed_out);
    }

    // -------------------------------------------------------------------------
    // TEST 5: Two unsaved local places (placeId = 0 with distinct names)
    // -------------------------------------------------------------------------
    {
        let (_, a) = h
            .post_json(
                "/api/handshake",
                json!({ "placeId": "0", "placeName": "Prototype One", "clientId": "local-1" }),
            )
            .await;
        let (_, b) = h
            .post_json(
                "/api/handshake",
                json!({ "placeId": "0", "placeName": "Prototype Two", "clientId": "local-2" }),
            )
            .await;
        assert_ne!(a["mapKey"], b["mapKey"]);
        assert_ne!(a["map"]["folderName"], b["map"]["folderName"]);
    }

    // -------------------------------------------------------------------------
    // TEST 6: 3-way offline reconciliation (.sync_manifest.json)
    // -------------------------------------------------------------------------
    {
        let c = "offline-reconcile-client";
        let (_, hs) = h
            .post_json(
                "/api/handshake",
                json!({ "placeId": "400001", "placeName": "Offline Test Place", "clientId": c }),
            )
            .await;
        let map_dir = h.maps_dir.join(hs["map"]["folderName"].as_str().unwrap());

        h.post_json(
            "/api/import",
            json!({
                "placeId": "400001",
                "placeName": "Offline Test Place",
                "mapKey": hs["mapKey"],
                "clientId": c,
                "scripts": [
                    { "path": ["ServerScriptService", "KeepAndEdit"], "className": "Script", "source": "print(\"before\")" },
                    { "path": ["ServerScriptService", "DeleteWhileOffline"], "className": "Script", "source": "print(\"bye\")" }
                ]
            }),
        )
        .await;

        h.post_json("/api/disconnect", json!({ "clientId": c })).await;

        fs::write(
            map_dir.join("ServerScriptService/KeepAndEdit.server.luau"),
            "print(\"edited offline\")",
        )
        .unwrap();
        fs::remove_file(map_dir.join("ServerScriptService/DeleteWhileOffline.server.luau")).unwrap();

        let (_, hs_next) = h
            .post_json(
                "/api/handshake",
                json!({ "placeId": "400001", "placeName": "Offline Test Place", "clientId": "offline-restarted" }),
            )
            .await;

        assert!(hs_next["reconcileDeletes"]
            .as_array()
            .unwrap()
            .iter()
            .any(|d| d["path"] == json!(["ServerScriptService", "DeleteWhileOffline"])));
        assert!(hs_next["reconcileUpdates"]
            .as_array()
            .unwrap()
            .iter()
            .any(|u| {
                u["path"] == json!(["ServerScriptService", "KeepAndEdit"])
                    && u["source"] == "print(\"edited offline\")"
            }));
    }

    // -------------------------------------------------------------------------
    // TEST 7: Playtest lockstep pauses Studio updates and resumes on Stop
    // -------------------------------------------------------------------------
    {
        let pt_client = "playtest-edit-client";
        let (_, hs) = h
            .post_json(
                "/api/handshake",
                json!({ "placeId": "500001", "placeName": "Playtest Lockstep", "clientId": pt_client }),
            )
            .await;
        let pt_key = hs["mapKey"].as_str().unwrap().to_string();
        let pt_dir = h.maps_dir.join(hs["map"]["folderName"].as_str().unwrap());

        h.post_json(
            "/api/import",
            json!({
                "mapKey": pt_key,
                "placeId": "500001",
                "placeName": "Playtest Lockstep",
                "clientId": pt_client,
                "scripts": [
                    { "path": ["ServerScriptService", "PlayScript"], "className": "Script", "source": "print(\"initial\")" },
                    { "path": ["ServerScriptService", "ToRemoveDuringPlay"], "className": "Script", "source": "print(\"remove\")" }
                ]
            }),
        )
        .await;

        tokio::time::sleep(Duration::from_millis(1000)).await;
        let (_, post_imp) = h
            .get_json(&format!("/api/export?mapKey={}", urlencoded(&pt_key)))
            .await;
        let cursor = post_imp["latestSeq"].as_u64().unwrap();

        let (_, pt_start) = h
            .post_json(
                "/api/playtest-state",
                json!({ "mapKey": pt_key, "active": true }),
            )
            .await;
        assert_eq!(pt_start["playtestActive"], true);

        fs::write(
            pt_dir.join("ServerScriptService/PlayScript.server.luau"),
            "print(\"updated during playtest\")",
        )
        .unwrap();
        fs::remove_file(pt_dir.join("ServerScriptService/ToRemoveDuringPlay.server.luau")).unwrap();
        tokio::time::sleep(Duration::from_millis(400)).await;

        let (_, during) = h
            .get_json(&format!(
                "/api/poll-changes?timeout=200&clientId={pt_client}&mapKey={}&since={cursor}",
                urlencoded(&pt_key)
            ))
            .await;
        assert_eq!(during["playtestActive"], true);
        assert_eq!(during["events"].as_array().unwrap().len(), 0);
        assert_eq!(during["latestSeq"].as_u64().unwrap(), cursor);

        let (_, pt_stop) = h
            .post_json(
                "/api/playtest-state",
                json!({ "mapKey": pt_key, "active": false }),
            )
            .await;
        assert_eq!(pt_stop["playtestActive"], false);

        let (_, _, timed_out) = h
            .poll_until(&pt_key, pt_client, cursor, |evs| {
                evs.iter().any(|e| {
                    ev_type(e) == "update"
                        && ev_path_str(e) == "ServerScriptService/PlayScript"
                        && e["source"] == "print(\"updated during playtest\")"
                }) && evs.iter().any(|e| {
                    ev_type(e) == "delete"
                        && ev_path_str(e) == "ServerScriptService/ToRemoveDuringPlay"
                })
            })
            .await;
        assert!(!timed_out);
    }

    // -------------------------------------------------------------------------
    // TEST 8: /api/status strictly reflects live connected Studios
    // -------------------------------------------------------------------------
    {
        let (_, before) = h.get_json("/api/status").await;
        for c in before["connectedStudios"].as_array().unwrap() {
            h.post_json("/api/disconnect", json!({ "clientId": c["clientId"] }))
                .await;
        }

        let (_, idle) = h.get_json("/api/status").await;
        assert_eq!(idle["connectedStudioCount"], 0);
        assert_eq!(idle["activeMap"], Value::Null);
        assert!(idle["lastActiveMap"] != Value::Null);

        let live_client = "live-status-client";
        let (_, hs_live) = h
            .post_json(
                "/api/handshake",
                json!({ "placeId": "600001", "placeName": "Live Status Place", "clientId": live_client }),
            )
            .await;
        let (_, conn) = h.get_json("/api/status").await;
        assert_eq!(conn["connectedStudioCount"], 1);
        assert_eq!(conn["activeMap"]["mapKey"], hs_live["mapKey"]);

        h.post_json("/api/disconnect", json!({ "clientId": live_client }))
            .await;
        let (_, after) = h.get_json("/api/status").await;
        assert_eq!(after["connectedStudioCount"], 0);
        assert_eq!(after["activeMap"], Value::Null);
    }

    // -------------------------------------------------------------------------
    // TEST 9: Cross-map isolation rejects unknown mapKey
    // -------------------------------------------------------------------------
    {
        let (st, poll_unknown) = h
            .get_json("/api/poll-changes?timeout=100&mapKey=nonexistent-999&clientId=lost")
            .await;
        assert_eq!(st, 200);
        assert_eq!(poll_unknown["needsHandshake"], true);
        assert_eq!(poll_unknown["events"].as_array().unwrap().len(), 0);

        let (st, _) = h
            .post_json(
                "/api/update-script",
                json!({
                    "mapKey": "nonexistent-999",
                    "clientId": "lost",
                    "path": ["ServerScriptService", "Ghost"],
                    "className": "Script",
                    "source": "print(1)"
                }),
            )
            .await;
        assert_eq!(st, 404);

        let (st, _) = h.get_json("/api/export?mapKey=nonexistent-999").await;
        assert_eq!(st, 404);
    }

    // -------------------------------------------------------------------------
    // TEST 10: init.* promotion, RunContext switch, init.txt ignore, $, case rename
    // -------------------------------------------------------------------------
    {
        let client_e = "edge-case-client";
        let (_, hs) = h
            .post_json(
                "/api/handshake",
                json!({ "placeId": "700001", "placeName": "Edge Case Place", "clientId": client_e }),
            )
            .await;
        let map_key = hs["mapKey"].as_str().unwrap().to_string();
        let map_dir = h.maps_dir.join(hs["map"]["folderName"].as_str().unwrap());

        h.post_json(
            "/api/update-script",
            json!({
                "mapKey": map_key,
                "clientId": client_e,
                "path": ["ServerScriptService", "ParentMod"],
                "className": "ModuleScript",
                "source": "return { parent = true }"
            }),
        )
        .await;
        let flat_parent = map_dir.join("ServerScriptService/ParentMod.luau");
        assert!(flat_parent.exists());

        h.post_json(
            "/api/update-script",
            json!({
                "mapKey": map_key,
                "clientId": client_e,
                "path": ["ServerScriptService", "ParentMod", "ChildHelper"],
                "className": "ModuleScript",
                "source": "return { child = true }"
            }),
        )
        .await;
        assert!(!flat_parent.exists());
        assert!(map_dir.join("ServerScriptService/ParentMod/init.luau").exists());
        assert!(map_dir
            .join("ServerScriptService/ParentMod/ChildHelper.luau")
            .exists());

        h.post_json(
            "/api/update-script",
            json!({
                "mapKey": map_key,
                "clientId": client_e,
                "path": ["ServerScriptService", "Runner"],
                "className": "Script",
                "runContext": "Server",
                "source": "print(\"server\")"
            }),
        )
        .await;
        assert!(map_dir.join("ServerScriptService/Runner.server.luau").exists());

        h.post_json(
            "/api/update-script",
            json!({
                "mapKey": map_key,
                "clientId": client_e,
                "path": ["ServerScriptService", "Runner"],
                "className": "Script",
                "runContext": "Client",
                "source": "print(\"client\")"
            }),
        )
        .await;
        assert!(!map_dir.join("ServerScriptService/Runner.server.luau").exists());
        assert!(map_dir.join("ServerScriptService/Runner.client.luau").exists());

        assert_eq!(
            sync_engine::resolve_instance_path_from_file(
                &map_dir,
                Path::new(&map_dir.join("ServerScriptService/ParentMod/init.txt"))
            ),
            None
        );

        h.post_json(
            "/api/update-script",
            json!({
                "mapKey": map_key,
                "clientId": client_e,
                "path": ["ServerScriptService", "Money$Calc"],
                "className": "ModuleScript",
                "source": "return 1"
            }),
        )
        .await;
        let (_, ren_dollar) = h
            .post_json(
                "/api/rename-instance",
                json!({
                    "mapKey": map_key,
                    "clientId": client_e,
                    "oldPath": ["ServerScriptService", "Money$Calc"],
                    "newPath": ["ServerScriptService", "Cash$Calc"]
                }),
            )
            .await;
        assert_eq!(ren_dollar["success"], true);
        let manifest = sync_engine::load_manifest(&map_dir);
        assert_eq!(
            manifest.scripts["ServerScriptService/Cash$Calc"].rel_file,
            "ServerScriptService/Cash$Calc.luau"
        );

        let (_, ren_case) = h
            .post_json(
                "/api/rename-instance",
                json!({
                    "mapKey": map_key,
                    "clientId": client_e,
                    "oldPath": ["ServerScriptService", "Cash$Calc"],
                    "newPath": ["ServerScriptService", "cash$calc"]
                }),
            )
            .await;
        assert_eq!(ren_case["success"], true);
        let entries: Vec<String> = fs::read_dir(map_dir.join("ServerScriptService"))
            .unwrap()
            .flatten()
            .map(|e| e.file_name().to_string_lossy().into_owned())
            .collect();
        assert!(entries.contains(&"cash$calc.luau".to_string()));
    }

    // -------------------------------------------------------------------------
    // TEST 11: Live activity logs & identical-hash echo deduplication
    // -------------------------------------------------------------------------
    {
        let (st, log_res) = h.get_json("/api/logs?sinceId=0").await;
        assert_eq!(st, 200);
        assert!(!log_res["logs"].as_array().unwrap().is_empty());

        let dedup_client = "dedup-client";
        let (_, hs) = h
            .post_json(
                "/api/handshake",
                json!({ "placeId": "800001", "placeName": "Dedup Place", "clientId": dedup_client }),
            )
            .await;
        let map_key = hs["mapKey"].as_str().unwrap().to_string();
        let map_dir = h.maps_dir.join(hs["map"]["folderName"].as_str().unwrap());

        h.post_json(
            "/api/import",
            json!({
                "mapKey": map_key,
                "placeId": "800001",
                "placeName": "Dedup Place",
                "clientId": dedup_client,
                "scripts": [
                    { "path": ["ReplicatedStorage", "Const"], "className": "ModuleScript", "source": "return 42" }
                ]
            }),
        )
        .await;
        tokio::time::sleep(Duration::from_millis(1200)).await;

        let (_, exp) = h
            .get_json(&format!("/api/export?mapKey={}", urlencoded(&map_key)))
            .await;
        let cur_before = exp["latestSeq"].as_u64().unwrap();
        fs::write(map_dir.join("ReplicatedStorage/Const.luau"), "return 42").unwrap();
        tokio::time::sleep(Duration::from_millis(350)).await;

        let (_, poll_same) = h
            .get_json(&format!(
                "/api/poll-changes?timeout=150&since={cur_before}&clientId={dedup_client}&mapKey={}",
                urlencoded(&map_key)
            ))
            .await;
        assert_eq!(poll_same["events"].as_array().unwrap().len(), 0);
    }

    // -------------------------------------------------------------------------
    // TEST 12: Dual-stack IPv4 + IPv6
    // -------------------------------------------------------------------------
    if h.ipv6_bound {
        let (_, st4) = h.get_json("/api/status").await;
        let v6_resp = h
            .client
            .get(format!("http://[::1]:{}/api/status", h.port))
            .send()
            .await
            .expect("IPv6 request failed");
        assert_eq!(v6_resp.status().as_u16(), 200);
        let st6: Value = v6_resp.json().await.unwrap();
        assert_eq!(st4["serverInstanceId"], st6["serverInstanceId"]);
    }

    // -------------------------------------------------------------------------
    // TEST 13: Input validation, path traversal guard, dashboard & logo, mapsDir reset
    // -------------------------------------------------------------------------
    {
        let bad_resp = h
            .client
            .post(h.url("/api/handshake"))
            .header("Content-Type", "application/json")
            .body("{invalid-json")
            .send()
            .await
            .unwrap();
        assert_eq!(bad_resp.status().as_u16(), 400);

        let (st, _) = h
            .post_json(
                "/api/open-folder",
                json!({ "folderName": "../../Windows" }),
            )
            .await;
        assert_eq!(st, 400);

        let html_resp = h.client.get(h.url("/")).send().await.unwrap();
        assert_eq!(html_resp.status().as_u16(), 200);
        let html = html_resp.text().await.unwrap();
        assert!(html.contains("BloxSync"));

        let logo_resp = h.client.get(h.url("/api/logo.png")).send().await.unwrap();
        assert_eq!(logo_resp.status().as_u16(), 200);
        let png_bytes = logo_resp.bytes().await.unwrap();
        assert!(png_bytes.starts_with(b"\x89PNG"));

        let (_, before_st) = h.get_json("/api/status").await;
        let new_maps = h._tmp.path().join("maps2");
        fs::create_dir_all(&new_maps).unwrap();
        let (st, _) = h
            .post_json(
                "/api/settings",
                json!({ "mapsDir": new_maps.to_string_lossy() }),
            )
            .await;
        assert_eq!(st, 200);
        let (_, after_st) = h.get_json("/api/status").await;
        assert_ne!(before_st["serverInstanceId"], after_st["serverInstanceId"]);
        assert_eq!(after_st["connectedStudioCount"], 0);
    }

    h.shutdown().await;
}
