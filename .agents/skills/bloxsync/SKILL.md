---
name: bloxsync
description: >-
  Expert guide for AI agents working on Roblox games synchronized via BloxSync.
  Automatically detect if the project uses BloxSync, understand the isolated map structure,
  and follow the exact declarative specifications for GUIs (with complex animations),
  Luau scripts, 3D model locations, and lighting settings.
---

# BloxSync Agent Guide & Workflow Reference

When working on a Roblox game in this workspace, BloxSync is the synchronization bridge connecting the filesystem/IDE to Roblox Studio. All changes made to files in the active map directory are synchronized to Roblox Studio in real time.

---

## 1. How to Detect if BloxSync is Active

Always check if the project is using BloxSync:
1. Check if `bloxsync.config.json` or `bloxsync.exe` exists in the workspace.
2. Check if the `maps/` directory exists with `maps/_registry.json`.
3. Read `maps/_registry.json` to find `activePlaceId` and the active map directory:
   - Active map path: `maps/<MapName>__<PlaceId>/`
   - **CRITICAL**: Never create or edit files in old or inactive map folders. Always perform your work inside the active map's directory!
   - **NO `src` FOLDER**: All assets live directly in `maps/<MapName>__<PlaceId>/` (e.g. `Workspace/`, `ReplicatedStorage/`).

---

## 2. Directory Layout & Hierarchical Rules

Inside `maps/<MapName>__<PlaceId>/`:

```
<MapName>__<PlaceId>/
├── Workspace/
│   ├── _duplicates_catalog.json   # Grouped high-frequency models (e.g. Trees, Rocks)
│   └── <ModelName>/
│       ├── model.json             # Spatial location & CFrame
│       └── <ScriptName>.server.luau
├── ReplicatedStorage/             # Shared ModuleScripts (.luau) & Remote definitions
├── ServerScriptService/           # Dedicated server logic (.server.luau)
├── StarterPlayer/
│   ├── StarterPlayerScripts/      # Client scripts (.client.luau)
│   └── StarterCharacterScripts/   # Character scripts (.client.luau)
├── StarterGui/
│   └── <GuiName>/
│       ├── gui.json               # Declarative GUI Tree & layout
│       └── <Controller>.client.luau # Complex animation & interaction logic
├── Lighting/
│   └── lighting.json              # TimeOfDay, Atmosphere, Sky, Bloom, SunRays
├── game_settings.json             # World Gravity, Streaming, FallenParts height
└── map_info.json                  # Map metadata & validation history
```

---

## 3. GUI Specification & Complex Animation Guidelines

BloxSync uses a companion format for Roblox user interfaces:
- Visual structure & properties live in `gui.json`.
- Interactive logic & animations live in a companion `.client.luau` script.

### 3.1 Declarative `gui.json` Format
When creating or modifying GUI elements, ALWAYS adhere to this schema:

```json
{
  "ClassName": "ScreenGui",
  "Name": "ShopGui",
  "ResetOnSpawn": false,
  "Children": [
    {
      "ClassName": "CanvasGroup",
      "Name": "MainModal",
      "Visible": true,
      "GroupTransparency": 0,
      "Size": [[0.5, 0], [0.6, 0]],
      "Position": [[0.25, 0], [0.2, 0]],
      "AnchorPoint": [0, 0],
      "BackgroundColor3": [25, 27, 36],
      "BackgroundTransparency": 0,
      "ClipsDescendants": true,
      "ZIndex": 1,
      "Children": [
        {
          "ClassName": "UICorner",
          "Name": "Corner",
          "CornerRadius": [0, 12]
        },
        {
          "ClassName": "UIStroke",
          "Name": "Stroke",
          "Color": [60, 130, 245],
          "Thickness": 2,
          "Transparency": 0.2
        },
        {
          "ClassName": "TextLabel",
          "Name": "Title",
          "Size": [[1, -24], [0, 40]],
          "Position": [[0, 12], [0, 12]],
          "BackgroundTransparency": 1,
          "Text": "ITEM SHOP",
          "TextColor3": [255, 255, 255],
          "TextSize": 22,
          "Font": "GothamBold",
          "TextScaled": false
        },
        {
          "ClassName": "TextButton",
          "Name": "BuyButton",
          "Size": [[0, 160], [0, 44]],
          "Position": [[0.5, -80], [1, -60]],
          "BackgroundColor3": [35, 180, 95],
          "Text": "PURCHASE",
          "TextColor3": [255, 255, 255],
          "TextSize": 16,
          "Font": "GothamBold",
          "Children": [
            {
              "ClassName": "UICorner",
              "Name": "ButtonCorner",
              "CornerRadius": [0, 8]
            }
          ]
        }
      ]
    }
  ]
}
```

### 3.2 Complex Animation Pattern (`.client.luau`)
When implementing complex animations (smooth popups, hover states, bouncy springs, modal fades):
1. Use `TweenService` with `Enum.EasingStyle.Back` or `Quad` for modern Roblox game feel.
2. Put the animation controller inside the GUI folder (e.g. `StarterGui/ShopGui/ShopAnimation.client.luau`).
3. Example animation controller:
   ```lua
   local TweenService = game:GetService("TweenService")
   local Players = game:GetService("Players")

   local player = Players.LocalPlayer
   local playerGui = player:WaitForChild("PlayerGui")
   local shopGui = playerGui:WaitForChild("ShopGui")
   local modal = shopGui:WaitForChild("MainModal")
   local buyButton = modal:WaitForChild("BuyButton")

   -- Entrance Animation
   modal.Position = UDim2.new(0.25, 0, 0.4, 0)
   modal.GroupTransparency = 1

   local openTween = TweenService:Create(
       modal,
       TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
       { Position = UDim2.new(0.25, 0, 0.2, 0), GroupTransparency = 0 }
   )
   openTween:Play()

   -- Button Hover Animation
   local originalSize = buyButton.Size
   buyButton.MouseEnter:Connect(function()
       TweenService:Create(buyButton, TweenInfo.new(0.15), {
           Size = UDim2.new(originalSize.X.Scale, originalSize.X.Offset + 10, originalSize.Y.Scale, originalSize.Y.Offset + 4)
       }):Play()
   end)
   buyButton.MouseLeave:Connect(function()
       TweenService:Create(buyButton, TweenInfo.new(0.15), { Size = originalSize }):Play()
   end)
   ```

---

## 4. Model Locations (`model.json`)

To change the 3D position or orientation of a model:
Edit `Workspace/<ModelName>/model.json`:
```json
{
  "className": "Model",
  "name": "BankDoor",
  "position": [10.5, 5.0, -20.2],
  "orientation": [0, 90, 0],
  "primaryPart": "DoorFrame"
}
```
BloxSync immediately updates the model's CFrame in Roblox Studio via `model:PivotTo(...)`.

---

## 5. Lighting & World Settings

### Lighting (`Lighting/lighting.json`)
```json
{
  "ClockTime": 14.5,
  "Brightness": 2.5,
  "Ambient": [50, 50, 50],
  "OutdoorAmbient": [128, 128, 128],
  "ExposureCompensation": 0.2,
  "Effects": [
    {
      "ClassName": "Atmosphere",
      "Name": "Atmosphere",
      "Density": 0.35,
      "Offset": 0.25,
      "Haze": 1.2,
      "Color": [200, 220, 255]
    },
    {
      "ClassName": "BloomEffect",
      "Name": "Bloom",
      "Intensity": 0.8,
      "Size": 24,
      "Threshold": 2
    }
  ]
}
```

### World Settings (`game_settings.json`)
```json
{
  "Gravity": 196.2,
  "FallenPartsDestroyHeight": -500,
  "StreamingEnabled": true
}
```

---

## 6. Summary Checklist for AI Agents
- [ ] Determine the active map from `maps/_registry.json`.
- [ ] Place assets directly in `maps/<MapName>__<PlaceId>/` without using `src/`.
- [ ] Write Luau files using the proper suffixes: `.server.luau` for Server, `.client.luau` for Client, `.luau` for Modules.
- [ ] Use `gui.json` with standard Roblox UI classes for GUI layout and styling.
- [ ] Write smooth UI animations in companion `*.client.luau` files using `TweenService`.
- [ ] Edit `model.json` to move or orient 3D models.
- [ ] Edit `lighting.json` to set time of day, fog, atmosphere, and visual effects.
