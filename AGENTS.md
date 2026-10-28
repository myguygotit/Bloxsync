# BloxSync Project Guidelines for AI Agents

This repository uses **BloxSync**, a zero-config Roblox Studio <-> IDE synchronization engine.

## Agent Instructions:

1. **Active Map Detection**:
   - Always inspect `maps/_registry.json` to find `activePlaceId` and the active map directory (`maps/<MapName>__<PlaceId>/`).
   - Only make edits inside the **active map's directory**. Never touch inactive maps.
   - **NOTE**: Assets are placed directly in the map folder (e.g. `maps/<MapName>__<PlaceId>/Workspace/`). Do NOT create or use a `src/` subdirectory.

2. **Luau Scripts**:
   - Server scripts: `<Name>.server.luau`
   - Client scripts: `<Name>.client.luau`
   - Module scripts: `<Name>.luau`
   - Nested scripts: use `init.<type>.luau` inside the parent folder.

3. **User Interfaces (GUI) & Complex Animations**:
   - Every GUI screen in `StarterGui/<GuiName>/` has a declarative `gui.json` for visual layout, styling, colors, and hierarchy.
   - Always follow the `gui.json` schema specified in `.agents/skills/bloxsync/SKILL.md`.
   - Complex animations (popups, spring bounces, modal fades, hover states) must be written in a companion `.client.luau` script inside the GUI folder using Roblox's `TweenService`.

4. **3D Models**:
   - Model spatial coordinates (Position, Orientation, PrimaryPart) are stored in `model.json`.
   - Editing `model.json` live-moves the model in Studio.

5. **Lighting & World Settings**:
   - Lighting properties and effects are in `Lighting/lighting.json`.
   - World physics & streaming properties are in `game_settings.json`.
