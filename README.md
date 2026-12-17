# BloxSync

<p align="center">
  <img src="assets/logo.png" alt="BloxSync Logo" width="128" />
  <br>
  <b>Zero-Config Roblox Studio ↔ IDE Synchronization Bridge (Rust Edition)</b>
</p>

---

## 📌 Context — What is BloxSync?

**BloxSync** is a lightweight, zero-configuration sync engine for Roblox Studio and modern IDEs (VS Code, Cursor, etc.), written in pure Rust (`2.0.0`). It replaces legacy Rojo workflows with:

* **Single Self-Contained Executables**: Native Windows desktop GUI (`BloxSyncGUI.exe` built with `eframe`/`egui` + system tray + embedded HTTP sync server) and CLI (`bloxsync.exe`) with zero Node.js or external runtime dependencies.
* **Automatic Map Isolation**: Each place gets its own isolated folder (`maps/<MapName>__<PlaceId>/` or `<MapName>__local/`) — no project files to configure.
* **True Two-Way Live Sync**: Create, edit, rename, move, or delete scripts and folders in either your IDE or Roblox Studio — deletions, renames, `init.*` promotion, `RunContext` changes, and subtree pastes mirror cleanly both ways with zero duplicates.
* **Multi-Studio Support**: Open 2 or more Roblox Studio windows at the same time (on different places or the exact same place) with isolated watchers, per-client cursors, and zero echo loops.
* **Seamless Play Mode & Offline Sync**: Automatically pauses sync while playtesting in Studio and reconciles offline IDE edits/deletions via `.sync_manifest.json` when Studio reconnects.
* **Native Desktop GUI + Web Dashboard**: Dark UI with live activity feed, animated connection beacon, system tray minimization, native folder picker, and a local web dashboard at `http://localhost:38888`.
* **3D, GUI & World Tracking**: Captures `model.json`, declarative `gui.json`, `Lighting/lighting.json`, and `game_settings.json`.

---

## 🚀 Quick Start

### Requirements
* **Windows** (x64) + **Roblox Studio**
* Optional (to build from source): **Rust toolchain** (`cargo` / `rustc`)

### 1. Clone & Launch BloxSync
```bash
git clone https://github.com/myguygotit/Bloxsync.git
cd Bloxsync
```
Run **`BloxSyncGUI.exe`** directly from the project root (or double-click **`Start-BloxSync.bat`**, or run `bloxsync.exe serve` via CLI).

> 💡 **Tip**: Run `bloxsync.exe shortcut` (or click **Desktop Shortcut** in the GUI) to create **`BloxSync.lnk`** on your Desktop.

### 2. Studio Plugin (Automatic)
When BloxSync starts, it automatically installs or updates the native Luau plugin (`plugin/BloxSync.server.luau`) as:
```text
%LOCALAPPDATA%\Roblox\Plugins\BloxSync.rbxmx
```
No manual plugin installation or `.rbxm` dragging required.

---

## 📖 Usage Guidelines

1. **Start BloxSync**: Open `BloxSyncGUI.exe` (or run `bloxsync.exe serve`).
2. **Open Roblox Studio**: Open one or multiple places. Each Studio window auto-connects over `http://localhost:38888` (dual-stack `127.0.0.1` + `[::1]`).
3. **Edit Code**: Open your IDE in your configured maps directory (default `./maps`). Your synced places appear directly under:
   ```text
   maps/<MapName>__<PlaceId>/
   ```
4. **Live Synchronization**:
   * **IDE ↔ Studio**: Creating, saving, renaming, moving, or deleting `.luau` / `.lua` scripts, folders, or `.json` descriptors syncs bidirectionally in real time.
   * **Play Mode**: Playtesting (`Run` / `Play`) pauses sync cleanly and delivers queued edits immediately on stop.
   * **Multi-Studio**: Opening a second Studio window on another place or the same place keeps every session synchronized cleanly.

---

## 🛠️ Development & Testing

```bash
# Run unit tests + full 13-scenario HTTP/FileWatcher integration suite
cargo test -- --nocapture

# Build optimized release binaries (bloxsync.exe and BloxSyncGUI.exe)
cargo build --release

# CLI commands
bloxsync.exe serve [--dir <path>] [--maps <path>] [--port 38888]
bloxsync.exe install-plugin
bloxsync.exe status
bloxsync.exe maps
bloxsync.exe shortcut
```

---

## 📁 Workspace & Maps Structure

BloxSync places assets directly inside the active map directory (no nested `src/` wrapper):

```text
maps/
├── _registry.json                       # Master list of all detected places
└── <MapName>__<PlaceId>/                # Isolated active game place
    ├── Workspace/                       # 3D models & Workspace scripts
    │   └── *.server.luau
    ├── ServerScriptService/             # Server logic
    │   └── *.server.luau
    ├── ReplicatedStorage/               # Shared modules
    │   └── *.luau
    ├── StarterPlayer/
    │   └── StarterPlayerScripts/        # Client scripts (*.client.luau)
    ├── StarterGui/                      # UI screens & declarative gui.json
    ├── Lighting/                        # lighting.json (atmosphere, sky, post-fx)
    ├── game_settings.json               # Physics, streaming & world settings
    ├── .sync_manifest.json              # Offline 3-way reconciliation state
    └── map_info.json                    # Place metadata & sync timestamps
```

---

## 🤖 AI Agent Guidelines

If you are using AI coding assistants (such as Antigravity, Cursor, or Claude):
* Refer to **`AGENTS.md`** and **`.agents/skills/bloxsync/SKILL.md`**.
* Always check `_registry.json` inside your configured maps directory to find `activePlaceId` and only edit files in the active map directory.
* Never create or assume a `src/` subfolder inside map directories.
