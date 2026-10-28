# BloxSync

A zero-config Roblox Studio to IDE synchronization engine built from scratch.

BloxSync provides automatic map detection, multi-map workspace isolation, deep hierarchical script and model reconstruction, declarative GUI synchronization with animation support, and world/lighting settings management.

---

## Key Features

- **Automatic Map Detection & Multi-Place Isolation**: Detects `PlaceId`, `UniverseId`, and place version. Automatically creates an isolated directory (`maps/<MapName>__<PlaceId>/`) for each place to prevent cross-map file contamination, recording full validation history in `map_info.json`.
- **Direct Clean Folder Layout**: Assets live directly in `maps/<MapName>__<PlaceId>/` (no nested `src/` wrapper needed).
- **Deep Hierarchical Asset Mapping**: Faithfully preserves complex DataModel hierarchies:
  - `Workspace > Model > Model > Script` maps directly to `Workspace/Model/Model/Script.server.luau`.
  - `ReplicatedStorage > Folder > ModuleScript` maps to `ReplicatedStorage/Folder/ModuleScript.luau`.
  - Scripts containing child scripts are cleanly structured as directories with `init.server.luau` or `init.client.luau`.
- **Standalone Windows Executable**: Run natively via `bloxsync.exe` without needing complex terminal arguments. Double-clicking starts the server automatically.
- **Declarative GUI with Complex Animations**: Synchronizes GUI screens in `StarterGui/<GuiName>/gui.json` for visual styling and layout, paired with companion client scripts (`*.client.luau`) driving UI animations via Roblox `TweenService` and `CanvasGroup`.
- **3D Model Locations & Duplicate Filtering**: Captures 3D spatial properties (`Position`, `Orientation`, `PrimaryPart`) in `model.json`. Automatically detects high-frequency duplicate models (such as trees or rocks) and groups them into `_duplicates_catalog.json` to prevent IDE folder flooding.
- **Lighting & Game Settings Sync**: Live-synchronizes atmosphere, sky, post-effects, and clock time in `Lighting/lighting.json`, along with physics and streaming properties in `game_settings.json`.
- **Automatic Startup Synchronization**: Connects on Roblox Studio launch and imports game assets to the IDE without requiring manual export commands.
- **Two-Way Real-Time Sync**: File changes made in your IDE update Roblox Studio instances immediately.

---

## Project Structure

```text
├── bloxsync.exe                  # Standalone Windows executable
├── Start-BloxSync.bat            # 1-Click launcher
├── .agents/
│   └── skills/
│       └── bloxsync/
│           └── SKILL.md          # AI agent skill specification
├── bin/
│   └── bloxsync.js               # CLI entrypoint
├── src/
│   ├── server.js                 # HTTP REST API and synchronization server
│   ├── mapManager.js             # Place detection, validation, and history registry
│   ├── syncEngine.js             # DataModel serialization and hierarchical mapping
│   ├── fileWatcher.js            # Live file watcher for IDE modifications
│   ├── dashboard.js              # Web management dashboard
│   ├── config.js                 # Server and workspace configurations
│   ├── launcher.cs               # C# native launcher source
│   └── utils.js                  # Path sanitization and Luau utilities
├── plugin/
│   └── BloxSync.server.luau      # Roblox Studio plugin source
├── maps/                         # Isolated map directories
│   ├── _registry.json            # Registry index of detected maps
│   └── <MapName>__<PlaceId>/     # Clean map directory (no 'src' wrapper)
│       ├── Workspace/
│       ├── ReplicatedStorage/
│       ├── StarterGui/
│       ├── Lighting/
│       ├── game_settings.json
│       └── map_info.json
├── scripts/
│   ├── install-plugin.js         # Studio plugin installer
│   └── create-desktop-shortcut.js # Desktop launcher generator
├── bloxsync.config.json          # Workspace settings
├── AGENTS.md                     # Project instructions for AI agents
├── package.json
└── LICENSE
```

---

## Getting Started

### Option 1: Standalone Executable (`bloxsync.exe`)

You can run `bloxsync.exe` directly:
- **Double-click `bloxsync.exe`**: Automatically starts the server and opens the Web Dashboard.
- **Run from Terminal / Command Prompt**:
  ```powershell
  # Start the sync engine in current folder
  .\bloxsync.exe serve

  # Start and target a specific project folder
  .\bloxsync.exe serve D:\MyRobloxProject

  # Check active map and registered places
  .\bloxsync.exe status

  # List all detected maps
  .\bloxsync.exe maps

  # Install or update Studio plugin
  .\bloxsync.exe install-plugin
  ```

### Option 2: 1-Click Launcher (Windows)

Double-click `Start-BloxSync.bat` or the `BloxSync` shortcut created on your Desktop.

### Option 3: Node / NPM CLI

```bash
npm start
npm run status
npm run install-plugin
```

---

## Working with Roblox Studio

1. Open any place in Roblox Studio.
2. In the **Plugins** ribbon tab, the **BloxSync** panel will show connection status and active map details.
3. On connection, BloxSync validates the place ID:
   - If new, it registers a fresh workspace under `maps/<PlaceName>__<PlaceId>/src/`.
   - If recognized, it synchronizes into the existing folder without altering other projects.
4. Edits to Luau scripts, `gui.json`, `model.json`, or `lighting.json` in your IDE will reflect inside Roblox Studio in real time.

---

## Declarative GUI & Animation Standard

BloxSync pairs visual layout declarations with Luau animation controllers:

- **`gui.json`**: Defines instance classes (`ScreenGui`, `Frame`, `TextButton`, `CanvasGroup`, `UICorner`, `UIStroke`), sizes, positions, colors, and typography.
- **`*.client.luau`**: Implements dynamic behavior and animations using Roblox's `TweenService`.

Refer to [`.agents/skills/bloxsync/SKILL.md`](.agents/skills/bloxsync/SKILL.md) for the complete schema and code conventions.

---

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.
