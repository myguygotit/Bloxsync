# BloxSync

<p align="center">
  <img src="assets/logo.png" alt="BloxSync Logo" width="128" />
  <br>
  <b>Zero-Config Roblox Studio ↔ IDE Synchronization Bridge</b>
</p>

---

## 📌 Context — What is BloxSync?

**BloxSync** is a lightweight, zero-configuration sync engine for Roblox Studio and modern IDEs (VS Code, Cursor, etc.). It replaces legacy Rojo workflows with:

* **Automatic Map Isolation**: Each place gets its own isolated folder (`maps/<MapName>__<PlaceId>/`) — no project files to configure.
* **Two-Way Live Sync**: Edit Luau scripts in your IDE to update Studio live, or create/edit/delete scripts in Studio to update your IDE instantly.
* **Native Desktop GUI**: Standalone Windows app (`BloxSyncGUI.exe`) with a dark UI, live activity log, and quick folder shortcuts.
* **3D & GUI Tracking**: Automatically tracks spatial coordinates (`model.json`), groups repetitive duplicate models, and captures declarative UI (`gui.json`).

---

## 🚀 Installation & Quick Start

### 1. Launch BloxSync
Run **`BloxSyncGUI.exe`** directly from the project root (or double-click **`Start-BloxSync.bat`**).

> 💡 **Tip**: A desktop shortcut (**`BloxSync.lnk`**) is automatically created on your Desktop for 1-click access.

### 2. Studio Plugin (Automatic)
When BloxSync starts, it automatically installs or updates the native plugin in:
```
%LOCALAPPDATA%\Roblox\Plugins\BloxSync.rbxmx
```
No manual plugin installation or `.rbxm` dragging required.

---

## 📖 Usage Guidelines

1. **Start BloxSync**: Open `BloxSyncGUI.exe`.
2. **Open Roblox Studio**: Open any game place. The Studio plugin will auto-connect to BloxSync within seconds.
3. **Edit Code**: Open your IDE in the project root. Your scripts appear directly under:
   ```
   maps/<MapName>__<PlaceId>/
   ```
4. **Live Synchronization**:
   * **IDE → Studio**: Saving any `.luau` / `.lua` / `.json` file instantly updates the instance in Roblox Studio.
   * **Studio → IDE**: Adding, modifying, or deleting scripts in Roblox Studio immediately mirrors to your IDE files.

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
    └── map_info.json                    # Place metadata & sync timestamps
```

---

## 🤖 AI Agent Guidelines

If you are using AI coding assistants (such as Antigravity, Cursor, or Claude):
* Refer to **`AGENTS.md`** and **`.agents/skills/bloxsync/SKILL.md`**.
* Always check `maps/_registry.json` to find `activePlaceId` and only edit files in the active map directory.
* Never create or assume a `src/` subfolder inside map directories.
