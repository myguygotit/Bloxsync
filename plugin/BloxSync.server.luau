--[[
    BloxSync - Studio Plugin
    Zero-config Roblox Studio <-> IDE Synchronizer
    Supports:
      - Automatic Map Detection & History Isolation (Published + Local Places)
      - Multi-Studio Simultaneous Sync (Multiple Studios on same or different places)
      - Deep Hierarchical Script & Model Location Import
      - Duplicate Model Detection & Filtering
      - Declarative GUI Sync (with Complex Animations & Components)
      - Lighting & World/Game Settings JSON Sync
      - Real-time Bidirectional Sync (Create, Edit, Rename, Move, Delete)
      - Seamless Play Mode Pause & Catch-Up
]]

local HttpService = game:GetService("HttpService")
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local MarketplaceService = game:GetService("MarketplaceService")
local Lighting = game:GetService("Lighting")
local StarterGui = game:GetService("StarterGui")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")

local SERVER_URL = "http://localhost:38888"
local POLL_TIMEOUT_MS = 5000
local CLIENT_ID = HttpService:GenerateGUID(false)

-- Plugin State
local isConnected = false
local activeMapInfo = nil
local activeMapKey = nil
local lastEventSeq = 0
local lastServerInstanceId = nil
local liveSyncEnabled = true
local autoFetchOnStart = true
local syncDepth = 0
local remotePlaytestActive = false
local forceImmediatePoll = false
local cachedPlaceNames = {}
local lastObservedPlaceId = game.PlaceId
local lastLoggedMapKey = nil
local lastHandshakeError = nil

local function isSyncingNow()
    return syncDepth > 0
end

local function beginSync()
    syncDepth = syncDepth + 1
end

local function endSync()
    if syncDepth > 0 then
        syncDepth = syncDepth - 1
    end
end

local function hasChildScripts(inst)
    for _, sub in ipairs(inst:GetChildren()) do
        if sub:IsA("LuaSourceContainer") then
            return true
        end
    end
    return false
end

local function isEffectivePlayMode()
    return (not RunService:IsEdit()) or remotePlaytestActive
end
local serverSettings = {
    importModels = true,
    importModelLocations = true,
    duplicateThreshold = 5,
    ignoredModelNames = { "Tree", "Rock", "Grass", "TerrainMesh", "Fence" }
}

local function urlEncode(str)
    return HttpService:UrlEncode(tostring(str or ""))
end

-- Create Toolbar & Button
local toolbar = plugin:CreateToolbar("BloxSync")
local toggleButton = toolbar:CreateButton(
    "BloxSync",
    "Open BloxSync Control Panel",
    "rbxassetid://4458901886"
)
toggleButton.ClickableWhenViewportHidden = true

local widgetInfo = DockWidgetPluginGuiInfo.new(
    Enum.InitialDockState.Right,
    false,
    false,
    320,
    460,
    260,
    300
)

local dockWidget = plugin:CreateDockWidgetPluginGui("BloxSyncControlPanel", widgetInfo)
dockWidget.Title = "BloxSync IDE Bridge"

toggleButton.Click:Connect(function()
    dockWidget.Enabled = not dockWidget.Enabled
end)

-- UI Construction
local function createUI()
    local bg = Instance.new("Frame")
    bg.Size = UDim2.new(1, 0, 1, 0)
    bg.BackgroundColor3 = Color3.fromRGB(30, 32, 40)
    bg.BorderSizePixel = 0
    bg.Parent = dockWidget

    local padding = Instance.new("UIPadding")
    padding.PaddingTop = UDim.new(0, 12)
    padding.PaddingBottom = UDim.new(0, 12)
    padding.PaddingLeft = UDim.new(0, 14)
    padding.PaddingRight = UDim.new(0, 14)
    padding.Parent = bg

    local layout = Instance.new("UIListLayout")
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Padding = UDim.new(0, 10)
    layout.Parent = bg

    local header = Instance.new("Frame")
    header.Size = UDim2.new(1, 0, 0, 36)
    header.BackgroundTransparency = 1
    header.LayoutOrder = 1
    header.Parent = bg

    local title = Instance.new("TextLabel")
    title.Text = "BloxSync"
    title.Font = Enum.Font.GothamBold
    title.TextSize = 20
    title.TextColor3 = Color3.fromRGB(255, 255, 255)
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Size = UDim2.new(0.55, 0, 1, 0)
    title.BackgroundTransparency = 1
    title.Parent = header

    local statusBadge = Instance.new("TextLabel")
    statusBadge.Name = "StatusBadge"
    statusBadge.Text = "Offline"
    statusBadge.Font = Enum.Font.GothamMedium
    statusBadge.TextSize = 12
    statusBadge.TextColor3 = Color3.fromRGB(240, 80, 80)
    statusBadge.Size = UDim2.new(0.45, 0, 1, 0)
    statusBadge.Position = UDim2.new(0.55, 0, 0, 0)
    statusBadge.TextXAlignment = Enum.TextXAlignment.Right
    statusBadge.BackgroundTransparency = 1
    statusBadge.Parent = header

    local mapCard = Instance.new("Frame")
    mapCard.Name = "MapCard"
    mapCard.Size = UDim2.new(1, 0, 0, 140)
    mapCard.BackgroundColor3 = Color3.fromRGB(40, 44, 55)
    mapCard.BorderSizePixel = 0
    mapCard.LayoutOrder = 2
    mapCard.Parent = bg

    local mapCardCorner = Instance.new("UICorner")
    mapCardCorner.CornerRadius = UDim.new(0, 8)
    mapCardCorner.Parent = mapCard

    local mapCardPadding = Instance.new("UIPadding")
    mapCardPadding.PaddingTop = UDim.new(0, 8)
    mapCardPadding.PaddingBottom = UDim.new(0, 8)
    mapCardPadding.PaddingLeft = UDim.new(0, 10)
    mapCardPadding.PaddingRight = UDim.new(0, 10)
    mapCardPadding.Parent = mapCard

    local mapCardLayout = Instance.new("UIListLayout")
    mapCardLayout.SortOrder = Enum.SortOrder.LayoutOrder
    mapCardLayout.Padding = UDim.new(0, 4)
    mapCardLayout.Parent = mapCard

    local mapTitle = Instance.new("TextLabel")
    mapTitle.Name = "MapTitle"
    mapTitle.Text = "Map: Detecting..."
    mapTitle.Font = Enum.Font.GothamBold
    mapTitle.TextSize = 13
    mapTitle.TextColor3 = Color3.fromRGB(120, 200, 255)
    mapTitle.TextXAlignment = Enum.TextXAlignment.Left
    mapTitle.Size = UDim2.new(1, 0, 0, 18)
    mapTitle.BackgroundTransparency = 1
    mapTitle.Parent = mapCard

    local mapPlaceId = Instance.new("TextLabel")
    mapPlaceId.Name = "PlaceIdLabel"
    mapPlaceId.Text = "Place ID: " .. tostring(game.PlaceId)
    mapPlaceId.Font = Enum.Font.Gotham
    mapPlaceId.TextSize = 11
    mapPlaceId.TextColor3 = Color3.fromRGB(180, 185, 200)
    mapPlaceId.TextXAlignment = Enum.TextXAlignment.Left
    mapPlaceId.Size = UDim2.new(1, 0, 0, 16)
    mapPlaceId.BackgroundTransparency = 1
    mapPlaceId.Parent = mapCard

    local mapFolder = Instance.new("TextLabel")
    mapFolder.Name = "FolderLabel"
    mapFolder.Text = "Target: Not connected"
    mapFolder.Font = Enum.Font.Code
    mapFolder.TextSize = 11
    mapFolder.TextColor3 = Color3.fromRGB(140, 220, 160)
    mapFolder.TextXAlignment = Enum.TextXAlignment.Left
    mapFolder.Size = UDim2.new(1, 0, 0, 16)
    mapFolder.BackgroundTransparency = 1
    mapFolder.Parent = mapCard

    local statsLabel = Instance.new("TextLabel")
    statsLabel.Name = "StatsLabel"
    statsLabel.Text = "Sync: 0 items"
    statsLabel.Font = Enum.Font.Gotham
    statsLabel.TextSize = 11
    statsLabel.TextColor3 = Color3.fromRGB(180, 185, 200)
    statsLabel.TextXAlignment = Enum.TextXAlignment.Left
    statsLabel.Size = UDim2.new(1, 0, 0, 16)
    statsLabel.BackgroundTransparency = 1
    statsLabel.Parent = mapCard

    local warningLabel = Instance.new("TextLabel")
    warningLabel.Name = "WarningLabel"
    warningLabel.Text = ""
    warningLabel.Font = Enum.Font.GothamMedium
    warningLabel.TextSize = 10
    warningLabel.TextColor3 = Color3.fromRGB(250, 190, 80)
    warningLabel.TextXAlignment = Enum.TextXAlignment.Left
    warningLabel.Size = UDim2.new(1, 0, 0, 16)
    warningLabel.BackgroundTransparency = 1
    warningLabel.Parent = mapCard

    local logLabel = Instance.new("TextLabel")
    logLabel.Name = "LogLabel"
    logLabel.Text = "Ready"
    logLabel.Font = Enum.Font.Gotham
    logLabel.TextSize = 10
    logLabel.TextColor3 = Color3.fromRGB(150, 155, 170)
    logLabel.TextXAlignment = Enum.TextXAlignment.Left
    logLabel.Size = UDim2.new(1, 0, 0, 16)
    logLabel.BackgroundTransparency = 1
    logLabel.Parent = mapCard

    local function makeButton(name, text, color, order)
        local btn = Instance.new("TextButton")
        btn.Name = name
        btn.Text = text
        btn.Font = Enum.Font.GothamBold
        btn.TextSize = 13
        btn.TextColor3 = Color3.fromRGB(255, 255, 255)
        btn.BackgroundColor3 = color
        btn.Size = UDim2.new(1, 0, 0, 36)
        btn.BorderSizePixel = 0
        btn.LayoutOrder = order
        btn.Parent = bg

        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 6)
        corner.Parent = btn
        return btn
    end

    local fetchBtn = makeButton("FetchBtn", "Fetch All (Scripts, GUI, Models)", Color3.fromRGB(50, 120, 220), 3)
    local pullBtn = makeButton("PullBtn", "Pull from IDE to Studio", Color3.fromRGB(40, 160, 100), 4)
    local reconnectBtn = makeButton("ReconnectBtn", "Reconnect Server", Color3.fromRGB(70, 75, 90), 5)

    return {
        statusBadge = statusBadge,
        mapTitle = mapTitle,
        mapPlaceId = mapPlaceId,
        mapFolder = mapFolder,
        statsLabel = statsLabel,
        warningLabel = warningLabel,
        logLabel = logLabel,
        fetchBtn = fetchBtn,
        pullBtn = pullBtn,
        reconnectBtn = reconnectBtn
    }
end

local ui = createUI()

local function updateUIStatus(connected, message, log, badgeOverride)
    isConnected = connected
    if connected then
        ui.statusBadge.Text = badgeOverride or "Connected"
        ui.statusBadge.TextColor3 = Color3.fromRGB(80, 220, 100)
    else
        ui.statusBadge.Text = badgeOverride or "Disconnected"
        ui.statusBadge.TextColor3 = Color3.fromRGB(240, 80, 80)
    end
    if message then ui.mapFolder.Text = message end
    if log then ui.logLabel.Text = log end
end

local function getPlaceMetadata()
    local placeId = game.PlaceId
    local placeName = game.Name
    if placeName == "" or placeName == "Place1" or placeName == "Place2" or not placeName then
        if placeId > 0 then
            if cachedPlaceNames[placeId] then
                placeName = cachedPlaceNames[placeId]
            else
                local success, info = pcall(function()
                    return MarketplaceService:GetProductInfo(placeId)
                end)
                if success and info and info.Name then
                    placeName = info.Name
                    cachedPlaceNames[placeId] = placeName
                else
                    placeName = "Place_" .. tostring(placeId)
                end
            end
        else
            placeName = "New_Unsaved_Place"
        end
    end

    return {
        placeId = placeId,
        universeId = game.GameId,
        placeName = placeName,
        placeVersion = game.PlaceVersion,
        mapKey = activeMapKey,
        clientId = CLIENT_ID,
        isPlayMode = not RunService:IsEdit()
    }
end

local function withMapContext(extra)
    local meta = getPlaceMetadata()
    local payload = {
        placeId = meta.placeId,
        placeName = meta.placeName,
        mapKey = activeMapKey,
        clientId = CLIENT_ID
    }
    if extra then
        for k, v in pairs(extra) do
            payload[k] = v
        end
    end
    return payload
end

local function apiRequest(endpoint, method, payload)
    local url = SERVER_URL .. endpoint
    local body = payload and HttpService:JSONEncode(payload) or nil

    local response = nil
    local success, err = pcall(function()
        response = HttpService:RequestAsync({
            Url = url,
            Method = method or "GET",
            Headers = { ["Content-Type"] = "application/json" },
            Body = body
        })
    end)

    if not success or not response then
        return false, tostring(err)
    end

    if response.StatusCode >= 200 and response.StatusCode < 300 then
        local decodeSuccess, decoded = pcall(function()
            return HttpService:JSONDecode(response.Body)
        end)
        return true, decodeSuccess and decoded or response.Body
    else
        return false, "HTTP " .. tostring(response.StatusCode) .. ": " .. tostring(response.Body)
    end
end

local function getScriptRunContext(s)
    local runCtx = "Legacy"
    if s:IsA("Script") then
        local ok, rc = pcall(function() return tostring(s.RunContext.Name) end)
        if ok and rc then
            runCtx = rc
        else
            local ok2, rc2 = pcall(function() return tostring(s.RunContext) end)
            if ok2 then
                if rc2 == "Enum.RunContext.Server" then runCtx = "Server"
                elseif rc2 == "Enum.RunContext.Client" then runCtx = "Client"
                elseif rc2 == "Enum.RunContext.Plugin" then runCtx = "Plugin"
                else runCtx = "Legacy" end
            end
        end
    end
    return runCtx
end

-- Serialize GUI Instance Tree into clean Declarative JSON
local function serializeGuiTree(inst)
    if inst:IsA("LuaSourceContainer") then return nil end

    local props = {}
    props.ClassName = inst.ClassName
    props.Name = inst.Name

    if inst:IsA("ScreenGui") then
        props.Enabled = inst.Enabled
        props.ResetOnSpawn = inst.ResetOnSpawn
    elseif inst:IsA("BillboardGui") or inst:IsA("SurfaceGui") then
        props.Enabled = inst.Enabled
    end

    if inst:IsA("GuiObject") then
        props.Visible = inst.Visible
        props.Size = { { inst.Size.X.Scale, inst.Size.X.Offset }, { inst.Size.Y.Scale, inst.Size.Y.Offset } }
        props.Position = { { inst.Position.X.Scale, inst.Position.X.Offset }, { inst.Position.Y.Scale, inst.Position.Y.Offset } }
        props.AnchorPoint = { inst.AnchorPoint.X, inst.AnchorPoint.Y }
        props.BackgroundColor3 = { math.floor(inst.BackgroundColor3.R * 255), math.floor(inst.BackgroundColor3.G * 255), math.floor(inst.BackgroundColor3.B * 255) }
        props.BackgroundTransparency = inst.BackgroundTransparency
        props.ZIndex = inst.ZIndex
        props.ClipsDescendants = inst.ClipsDescendants
    end

    if inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox") then
        props.Text = inst.Text
        props.TextColor3 = { math.floor(inst.TextColor3.R * 255), math.floor(inst.TextColor3.G * 255), math.floor(inst.TextColor3.B * 255) }
        props.TextSize = inst.TextSize
        props.Font = tostring(inst.Font.Name)
        props.TextScaled = inst.TextScaled
        props.TextWrapped = inst.TextWrapped
        props.TextXAlignment = tostring(inst.TextXAlignment.Name)
        props.TextYAlignment = tostring(inst.TextYAlignment.Name)
    end

    if inst:IsA("ImageLabel") or inst:IsA("ImageButton") then
        props.Image = inst.Image
        props.ImageColor3 = { math.floor(inst.ImageColor3.R * 255), math.floor(inst.ImageColor3.G * 255), math.floor(inst.ImageColor3.B * 255) }
        props.ImageTransparency = inst.ImageTransparency
    end

    if inst:IsA("UICorner") then
        props.CornerRadius = { inst.CornerRadius.Scale, inst.CornerRadius.Offset }
    elseif inst:IsA("UIStroke") then
        props.Color = { math.floor(inst.Color.R * 255), math.floor(inst.Color.G * 255), math.floor(inst.Color.B * 255) }
        props.Thickness = inst.Thickness
        props.Transparency = inst.Transparency
    elseif inst:IsA("CanvasGroup") then
        props.GroupTransparency = inst.GroupTransparency
    end

    local children = {}
    for _, child in ipairs(inst:GetChildren()) do
        if not child:IsA("LuaSourceContainer") then
            local childTree = serializeGuiTree(child)
            if childTree then
                table.insert(children, childTree)
            end
        end
    end
    if #children > 0 then
        props.Children = children
    end

    return props
end

-- Collect Lighting & World Settings
local function collectLightingAndWorld()
    local techName = "ShadowMap"
    local okTech, tVal = pcall(function() return Lighting.Technology.Name end)
    if okTech and tVal then
        techName = tVal
    end

    local lightingProps = {
        ClockTime = Lighting.ClockTime,
        Brightness = Lighting.Brightness,
        Ambient = { math.floor(Lighting.Ambient.R * 255), math.floor(Lighting.Ambient.G * 255), math.floor(Lighting.Ambient.B * 255) },
        OutdoorAmbient = { math.floor(Lighting.OutdoorAmbient.R * 255), math.floor(Lighting.OutdoorAmbient.G * 255), math.floor(Lighting.OutdoorAmbient.B * 255) },
        FogColor = { math.floor(Lighting.FogColor.R * 255), math.floor(Lighting.FogColor.G * 255), math.floor(Lighting.FogColor.B * 255) },
        FogStart = Lighting.FogStart,
        FogEnd = Lighting.FogEnd,
        ExposureCompensation = Lighting.ExposureCompensation,
        GeographicLatitude = Lighting.GeographicLatitude,
        Technology = techName,
        Effects = {}
    }

    for _, child in ipairs(Lighting:GetChildren()) do
        if child:IsA("PostEffect") or child:IsA("Atmosphere") or child:IsA("Sky") then
            local eff = { ClassName = child.ClassName, Name = child.Name }
            if child:IsA("Atmosphere") then
                eff.Density = child.Density
                eff.Offset = child.Offset
                eff.Haze = child.Haze
                eff.Glare = child.Glare
                eff.Color = { math.floor(child.Color.R * 255), math.floor(child.Color.G * 255), math.floor(child.Color.B * 255) }
            elseif child:IsA("BloomEffect") then
                eff.Intensity = child.Intensity
                eff.Size = child.Size
                eff.Threshold = child.Threshold
            elseif child:IsA("ColorCorrectionEffect") then
                eff.Brightness = child.Brightness
                eff.Contrast = child.Contrast
                eff.Saturation = child.Saturation
                eff.TintColor = { math.floor(child.TintColor.R * 255), math.floor(child.TintColor.G * 255), math.floor(child.TintColor.B * 255) }
            elseif child:IsA("SunRaysEffect") then
                eff.Intensity = child.Intensity
                eff.Spread = child.Spread
            end
            table.insert(lightingProps.Effects, eff)
        end
    end

    local worldProps = {
        Gravity = Workspace.Gravity,
        FallenPartsDestroyHeight = Workspace.FallenPartsDestroyHeight,
        StreamingEnabled = Workspace.StreamingEnabled
    }

    return lightingProps, worldProps
end

-- Collect Scripts, Models, and GUIs
local function collectData()
    local scriptsList = {}
    local modelsList = {}
    local guisList = {}

    -- 1. StarterGui Tree
    for _, gui in ipairs(StarterGui:GetChildren()) do
        if gui:IsA("ScreenGui") or gui:IsA("BillboardGui") or gui:IsA("SurfaceGui") then
            local tree = serializeGuiTree(gui)
            if tree then
                table.insert(guisList, { name = gui.Name, tree = tree })
            end
        end
    end

    -- 2. Services & Hierarchy Traversal
    local scannedServices = {
        { service = Workspace, name = "Workspace" },
        { service = game:GetService("ReplicatedFirst"), name = "ReplicatedFirst" },
        { service = game:GetService("ReplicatedStorage"), name = "ReplicatedStorage" },
        { service = game:GetService("ServerScriptService"), name = "ServerScriptService" },
        { service = game:GetService("ServerStorage"), name = "ServerStorage" },
        { service = StarterGui, name = "StarterGui" },
        { service = game:GetService("StarterPack"), name = "StarterPack" },
        { service = Lighting, name = "Lighting" }
    }

    local starterPlayer = game:GetService("StarterPlayer")
    local sps = starterPlayer:FindFirstChild("StarterPlayerScripts")
    if sps then table.insert(scannedServices, { service = sps, name = "StarterPlayer/StarterPlayerScripts" }) end
    local scs = starterPlayer:FindFirstChild("StarterCharacterScripts")
    if scs then table.insert(scannedServices, { service = scs, name = "StarterPlayer/StarterCharacterScripts" }) end

    local function traverse(instance, currentPath, containerTypes)
        for _, child in ipairs(instance:GetChildren()) do
            local childName = child.Name
            local childPath = {}
            for _, seg in ipairs(currentPath) do table.insert(childPath, seg) end
            table.insert(childPath, childName)

            if child:IsA("LuaSourceContainer") then
                local hasChildScripts = false
                for _, sub in ipairs(child:GetChildren()) do
                    if sub:IsA("LuaSourceContainer") then
                        hasChildScripts = true
                        break
                    end
                end

                local runContext = getScriptRunContext(child)

                table.insert(scriptsList, {
                    path = childPath,
                    className = child.ClassName,
                    runContext = runContext,
                    hasChildren = hasChildScripts,
                    source = child.Source,
                    containerTypes = containerTypes
                })

                traverse(child, childPath, containerTypes)
            else
                if child:IsA("Model") then
                    local pivot = child:GetPivot()
                    local rx, ry, rz = pivot:ToEulerAnglesXYZ()
                    table.insert(modelsList, {
                        name = childName,
                        path = childPath,
                        className = child.ClassName,
                        position = { pivot.Position.X, pivot.Position.Y, pivot.Position.Z },
                        orientation = { math.deg(rx), math.deg(ry), math.deg(rz) },
                        primaryPart = child.PrimaryPart and child.PrimaryPart.Name or nil
                    })
                end

                local nextContainers = {}
                for _, c in ipairs(containerTypes) do table.insert(nextContainers, c) end
                table.insert(nextContainers, {
                    name = childName,
                    className = child.ClassName,
                    path = table.concat(childPath, "/")
                })

                traverse(child, childPath, nextContainers)
            end
        end
    end

    for _, entry in ipairs(scannedServices) do
        local rootParts = {}
        for part in string.gmatch(entry.name, "[^/]+") do table.insert(rootParts, part) end
        traverse(entry.service, rootParts, {})
    end

    local lightingData, worldSettings = collectLightingAndWorld()

    return scriptsList, modelsList, guisList, lightingData, worldSettings
end

local function fetchAllToIDE(actionType)
    if isEffectivePlayMode() then
        warn("[BloxSync] Cannot fetch assets while Studio is running in Play/Simulation mode.")
        ui.logLabel.Text = "Paused: In Play Mode"
        return
    end
    if isSyncingNow() then return end
    beginSync()
    ui.logLabel.Text = "Scanning game assets..."

    local ok, err = pcall(function()
        local meta = getPlaceMetadata()
        local scripts, models, guis, lighting, world = collectData()

        ui.logLabel.Text = "Sending data to IDE..."
        local success, result = apiRequest("/api/import", "POST", {
            map = meta,
            mapKey = activeMapKey,
            clientId = CLIENT_ID,
            action = actionType or "manual_fetch",
            scripts = scripts,
            models = models,
            guis = guis,
            lighting = lighting,
            worldSettings = world
        })

        if success and type(result) == "table" then
            if result.mapKey then activeMapKey = result.mapKey end
            local sCount = result.summary and result.summary.totalProcessed or #scripts
            local mCount = result.summary and result.summary.importedModelsCount or 0
            local gCount = result.summary and result.summary.importedGuisCount or #guis
            ui.statsLabel.Text = "Synced: " .. tostring(sCount) .. " scripts, " .. tostring(gCount) .. " GUIs, " .. tostring(mCount) .. " models"
            ui.logLabel.Text = "Synced to IDE successfully."

            if result.duplicateWarnings and #result.duplicateWarnings > 0 then
                local warnText = "Duplicates: "
                for i, w in ipairs(result.duplicateWarnings) do
                    if i <= 2 then warnText = warnText .. w.name .. " (" .. tostring(w.count) .. ") " end
                end
                ui.warningLabel.Text = warnText
            else
                ui.warningLabel.Text = ""
            end
        else
            ui.logLabel.Text = "Sync failed."
        end
    end)

    if not ok then
        warn("[BloxSync] fetchAllToIDE error: " .. tostring(err))
        ui.logLabel.Text = "Sync error."
    end
    endSync()
end

-- Forward declarations for instance tracking & suppression
local trackedSources = setmetatable({}, { __mode = "k" })
local trackedInstances = setmetatable({}, { __mode = "k" })
local instancePaths = setmetatable({}, { __mode = "k" })
local lastKnownSource = setmetatable({}, { __mode = "k" })
local suppressSourceUntil = setmetatable({}, { __mode = "k" })
local suppressRenameUntil = setmetatable({}, { __mode = "k" })
local suppressDeleteUntil = setmetatable({}, { __mode = "k" })
local suppressAddUntil = setmetatable({}, { __mode = "k" })
local renameSeq = setmetatable({}, { __mode = "k" })
local pendingOldPath = setmetatable({}, { __mode = "k" })
local ancestrySeq = setmetatable({}, { __mode = "k" })
local pendingAncestryOldPath = setmetatable({}, { __mode = "k" })
local sourceSeq = setmetatable({}, { __mode = "k" })

local function shouldTrack(inst)
    return inst:IsA("LuaSourceContainer")
        or inst:IsA("ScreenGui")
        or inst:IsA("BillboardGui")
        or inst:IsA("SurfaceGui")
        or inst:IsA("Model")
        or inst:IsA("Folder")
        or inst:IsA("Tool")
end

local function getInstancePath(inst)
    local segments = {}
    local curr = inst
    while curr and curr ~= game do
        table.insert(segments, 1, curr.Name)
        curr = curr.Parent
    end
    return segments
end

local function suppressSubtreeDelete(inst, duration)
    local untilT = os.clock() + (duration or 1.5)
    suppressDeleteUntil[inst] = untilT
    for _, desc in ipairs(inst:GetDescendants()) do
        suppressDeleteUntil[desc] = untilT
    end
end

-- Apply Declarative GUI Tree to Real Roblox GUI
local function applyGuiTree(parentInst, node)
    if not node or not node.ClassName then return end

    local existing = parentInst:FindFirstChild(node.Name)
    local target = existing
    if not target or target.ClassName ~= node.ClassName then
        if existing and not existing:IsA("LuaSourceContainer") then
            suppressSubtreeDelete(existing, 1.5)
            existing:Destroy()
        end
        target = Instance.new(node.ClassName)
        suppressAddUntil[target] = os.clock() + 1.0
        target.Name = node.Name or node.ClassName
        target.Parent = parentInst
    end

    if target:IsA("ScreenGui") then
        pcall(function()
            if node.Enabled ~= nil then target.Enabled = node.Enabled end
            if node.ResetOnSpawn ~= nil then target.ResetOnSpawn = node.ResetOnSpawn end
        end)
    elseif target:IsA("BillboardGui") or target:IsA("SurfaceGui") then
        pcall(function()
            if node.Enabled ~= nil then target.Enabled = node.Enabled end
        end)
    end

    if target:IsA("GuiObject") then
        pcall(function()
            if node.Visible ~= nil then target.Visible = node.Visible end
            if node.Size then target.Size = UDim2.new(node.Size[1][1], node.Size[1][2], node.Size[2][1], node.Size[2][2]) end
            if node.Position then target.Position = UDim2.new(node.Position[1][1], node.Position[1][2], node.Position[2][1], node.Position[2][2]) end
            if node.AnchorPoint then target.AnchorPoint = Vector2.new(node.AnchorPoint[1], node.AnchorPoint[2]) end
            if node.BackgroundColor3 then target.BackgroundColor3 = Color3.fromRGB(node.BackgroundColor3[1], node.BackgroundColor3[2], node.BackgroundColor3[3]) end
            if node.BackgroundTransparency ~= nil then target.BackgroundTransparency = node.BackgroundTransparency end
            if node.ZIndex ~= nil then target.ZIndex = node.ZIndex end
            if node.ClipsDescendants ~= nil then target.ClipsDescendants = node.ClipsDescendants end
        end)
    end

    if target:IsA("TextLabel") or target:IsA("TextButton") or target:IsA("TextBox") then
        pcall(function()
            if node.Text ~= nil then target.Text = node.Text end
            if node.TextColor3 then target.TextColor3 = Color3.fromRGB(node.TextColor3[1], node.TextColor3[2], node.TextColor3[3]) end
            if node.TextSize ~= nil then target.TextSize = node.TextSize end
            if node.Font and Enum.Font[node.Font] then target.Font = Enum.Font[node.Font] end
            if node.TextScaled ~= nil then target.TextScaled = node.TextScaled end
            if node.TextWrapped ~= nil then target.TextWrapped = node.TextWrapped end
            if node.TextXAlignment and Enum.TextXAlignment[node.TextXAlignment] then target.TextXAlignment = Enum.TextXAlignment[node.TextXAlignment] end
            if node.TextYAlignment and Enum.TextYAlignment[node.TextYAlignment] then target.TextYAlignment = Enum.TextYAlignment[node.TextYAlignment] end
        end)
    end

    if target:IsA("ImageLabel") or target:IsA("ImageButton") then
        pcall(function()
            if node.Image ~= nil then target.Image = node.Image end
            if node.ImageColor3 then target.ImageColor3 = Color3.fromRGB(node.ImageColor3[1], node.ImageColor3[2], node.ImageColor3[3]) end
            if node.ImageTransparency ~= nil then target.ImageTransparency = node.ImageTransparency end
        end)
    end

    if target:IsA("UICorner") and node.CornerRadius then
        target.CornerRadius = UDim.new(node.CornerRadius[1], node.CornerRadius[2])
    elseif target:IsA("UIStroke") then
        if node.Color then target.Color = Color3.fromRGB(node.Color[1], node.Color[2], node.Color[3]) end
        if node.Thickness ~= nil then target.Thickness = node.Thickness end
        if node.Transparency ~= nil then target.Transparency = node.Transparency end
    elseif target:IsA("CanvasGroup") and node.GroupTransparency ~= nil then
        target.GroupTransparency = node.GroupTransparency
    end

    if node.Children and type(node.Children) == "table" then
        for _, childNode in ipairs(node.Children) do
            applyGuiTree(target, childNode)
        end
    end
end

-- Apply Lighting Update
local function applyLightingUpdate(data)
    if not data then return end
    ChangeHistoryService:SetWaypoint("BloxSync_LightingBefore")

    if data.ClockTime ~= nil then Lighting.ClockTime = data.ClockTime end
    if data.Brightness ~= nil then Lighting.Brightness = data.Brightness end
    if data.Ambient then Lighting.Ambient = Color3.fromRGB(data.Ambient[1], data.Ambient[2], data.Ambient[3]) end
    if data.OutdoorAmbient then Lighting.OutdoorAmbient = Color3.fromRGB(data.OutdoorAmbient[1], data.OutdoorAmbient[2], data.OutdoorAmbient[3]) end
    if data.FogColor then Lighting.FogColor = Color3.fromRGB(data.FogColor[1], data.FogColor[2], data.FogColor[3]) end
    if data.FogStart ~= nil then Lighting.FogStart = data.FogStart end
    if data.FogEnd ~= nil then Lighting.FogEnd = data.FogEnd end
    if data.ExposureCompensation ~= nil then Lighting.ExposureCompensation = data.ExposureCompensation end
    if data.GeographicLatitude ~= nil then Lighting.GeographicLatitude = data.GeographicLatitude end

    if data.Effects and type(data.Effects) == "table" then
        for _, eff in ipairs(data.Effects) do
            local existing = Lighting:FindFirstChild(eff.Name) or Instance.new(eff.ClassName)
            existing.Name = eff.Name
            if existing:IsA("Atmosphere") then
                if eff.Density ~= nil then existing.Density = eff.Density end
                if eff.Offset ~= nil then existing.Offset = eff.Offset end
                if eff.Haze ~= nil then existing.Haze = eff.Haze end
                if eff.Glare ~= nil then existing.Glare = eff.Glare end
                if eff.Color then existing.Color = Color3.fromRGB(eff.Color[1], eff.Color[2], eff.Color[3]) end
            elseif existing:IsA("ColorCorrectionEffect") then
                if eff.Brightness ~= nil then existing.Brightness = eff.Brightness end
                if eff.Contrast ~= nil then existing.Contrast = eff.Contrast end
                if eff.Saturation ~= nil then existing.Saturation = eff.Saturation end
                if eff.TintColor then existing.TintColor = Color3.fromRGB(eff.TintColor[1], eff.TintColor[2], eff.TintColor[3]) end
            elseif existing:IsA("BloomEffect") then
                if eff.Intensity ~= nil then existing.Intensity = eff.Intensity end
                if eff.Size ~= nil then existing.Size = eff.Size end
                if eff.Threshold ~= nil then existing.Threshold = eff.Threshold end
            elseif existing:IsA("SunRaysEffect") then
                if eff.Intensity ~= nil then existing.Intensity = eff.Intensity end
                if eff.Spread ~= nil then existing.Spread = eff.Spread end
            end
            existing.Parent = Lighting
        end
    end

    ChangeHistoryService:SetWaypoint("BloxSync_LightingAfter")
    print("[BloxSync] Applied Lighting settings from IDE.")
end

-- Apply World Settings
local function applyWorldSettings(data)
    if not data then return end
    if data.Gravity ~= nil then Workspace.Gravity = data.Gravity end
    if data.FallenPartsDestroyHeight ~= nil then Workspace.FallenPartsDestroyHeight = data.FallenPartsDestroyHeight end
    print("[BloxSync] Applied World Settings from IDE.")
end

local function resolveServiceRoot(pathArray)
    if not pathArray or #pathArray == 0 then return nil, 2 end
    local rootName = pathArray[1]
    local current = nil
    local startIdx = 2

    if rootName == "Workspace" then current = Workspace
    elseif rootName == "ReplicatedFirst" then current = game:GetService("ReplicatedFirst")
    elseif rootName == "ReplicatedStorage" then current = game:GetService("ReplicatedStorage")
    elseif rootName == "ServerScriptService" then current = game:GetService("ServerScriptService")
    elseif rootName == "ServerStorage" then current = game:GetService("ServerStorage")
    elseif rootName == "StarterGui" then current = StarterGui
    elseif rootName == "StarterPack" then current = game:GetService("StarterPack")
    elseif rootName == "Lighting" then current = Lighting
    elseif rootName == "StarterPlayer" then
        local sp = game:GetService("StarterPlayer")
        local sub = pathArray[2]
        if sub and sp:FindFirstChild(sub) then
            current = sp:FindFirstChild(sub)
            startIdx = 3
        else
            current = sp
            startIdx = 2
        end
    else
        current = Workspace:FindFirstChild(rootName)
        if not current then
            current = Instance.new("Folder")
            suppressAddUntil[current] = os.clock() + 1.0
            current.Name = rootName
            current.Parent = Workspace
        end
    end

    return current, startIdx
end

local function resolveOrCreateInstance(pathArray, className, runContext)
    if not pathArray or #pathArray == 0 then return nil end

    local current, startIdx = resolveServiceRoot(pathArray)
    if not current then return nil end
    if #pathArray < startIdx then
        return current
    end

    for i = startIdx, #pathArray - 1 do
        local segment = pathArray[i]
        local child = current:FindFirstChild(segment)
        if not child then
            child = Instance.new("Folder")
            suppressAddUntil[child] = os.clock() + 1.0
            child.Name = segment
            child.Parent = current
            instancePaths[child] = getInstancePath(child)
        end
        current = child
    end

    local targetName = pathArray[#pathArray]
    local target = current:FindFirstChild(targetName)
    if not target then
        local newInst = Instance.new(className or "Script")
        suppressAddUntil[newInst] = os.clock() + 1.0
        suppressRenameUntil[newInst] = os.clock() + 1.0
        newInst.Name = targetName
        if newInst:IsA("Script") and runContext and runContext ~= "Legacy" then
            pcall(function() newInst.RunContext = Enum.RunContext[runContext] end)
        end
        newInst.Parent = current
        instancePaths[newInst] = getInstancePath(newInst)
        target = newInst
    end

    return target
end

local function findInstanceByPath(pathArray)
    if not pathArray or #pathArray == 0 then return nil end

    local rootName = pathArray[1]
    local current = nil

    if rootName == "Workspace" then current = Workspace
    elseif rootName == "ReplicatedFirst" then current = game:GetService("ReplicatedFirst")
    elseif rootName == "ReplicatedStorage" then current = game:GetService("ReplicatedStorage")
    elseif rootName == "ServerScriptService" then current = game:GetService("ServerScriptService")
    elseif rootName == "ServerStorage" then current = game:GetService("ServerStorage")
    elseif rootName == "StarterGui" then current = StarterGui
    elseif rootName == "StarterPack" then current = game:GetService("StarterPack")
    elseif rootName == "Lighting" then current = Lighting
    elseif rootName == "StarterPlayer" then current = game:GetService("StarterPlayer")
    else
        current = Workspace:FindFirstChild(rootName)
    end

    if not current then return nil end

    for i = 2, #pathArray do
        current = current:FindFirstChild(pathArray[i])
        if not current then return nil end
    end

    return current
end

local function applyModelTransform(pathArray, modelData)
    if not pathArray or not modelData then return end
    local inst = findInstanceByPath(pathArray)
    if inst and inst:IsA("Model") and modelData.position then
        local pos = modelData.position
        local ori = modelData.orientation or { 0, 0, 0 }
        local targetCFrame = CFrame.new(pos[1] or 0, pos[2] or 0, pos[3] or 0)
            * CFrame.fromEulerAnglesXYZ(math.rad(ori[1] or 0), math.rad(ori[2] or 0), math.rad(ori[3] or 0))
        ChangeHistoryService:SetWaypoint("BloxSync_ModelMoveBefore")
        pcall(function() inst:PivotTo(targetCFrame) end)
        ChangeHistoryService:SetWaypoint("BloxSync_ModelMoveAfter")
        print("[BloxSync] Updated Model transform: " .. table.concat(pathArray, "."))
    end
end

-- Studio -> IDE Realtime Listeners
local function hookScript(s)
    if not s:IsA("LuaSourceContainer") then return end
    if trackedSources[s] then return end
    trackedSources[s] = true
    lastKnownSource[s] = s.Source

    s:GetPropertyChangedSignal("Source"):Connect(function()
        if isEffectivePlayMode() then return end
        if isSyncingNow() or not isConnected or not liveSyncEnabled then return end
        if suppressSourceUntil[s] and os.clock() < suppressSourceUntil[s] then return end

        local seq = (sourceSeq[s] or 0) + 1
        sourceSeq[s] = seq
        task.wait(0.25)
        if sourceSeq[s] ~= seq then return end
        if isEffectivePlayMode() then return end
        if not s:IsDescendantOf(game) then return end
        if isSyncingNow() or not isConnected or not liveSyncEnabled then return end
        if suppressSourceUntil[s] and os.clock() < suppressSourceUntil[s] then return end

        local currentSource = s.Source
        if currentSource == lastKnownSource[s] then return end

        local path = getInstancePath(s)
        if #path > 1 then
            instancePaths[s] = path
            lastKnownSource[s] = currentSource
            local runCtx = getScriptRunContext(s)

            apiRequest("/api/update-script", "POST", withMapContext({
                path = path,
                className = s.ClassName,
                runContext = runCtx,
                hasChildren = hasChildScripts(s),
                source = currentSource
            }))
            print("[BloxSync] Synced script edit to IDE: " .. table.concat(path, "."))
        end
    end)

    if s:IsA("Script") then
        pcall(function()
            s:GetPropertyChangedSignal("RunContext"):Connect(function()
                if isEffectivePlayMode() then return end
                if isSyncingNow() or not isConnected or not liveSyncEnabled then return end
                if suppressSourceUntil[s] and os.clock() < suppressSourceUntil[s] then return end
                if not s:IsDescendantOf(game) then return end

                local path = getInstancePath(s)
                if #path > 1 then
                    instancePaths[s] = path
                    lastKnownSource[s] = s.Source
                    apiRequest("/api/update-script", "POST", withMapContext({
                        path = path,
                        className = s.ClassName,
                        runContext = getScriptRunContext(s),
                        hasChildren = hasChildScripts(s),
                        source = s.Source
                    }))
                    print("[BloxSync] Synced RunContext change to IDE: " .. table.concat(path, "."))
                end
            end)
        end)
    end
end

local function trackInstance(inst)
    if not shouldTrack(inst) then return end

    local currentPath = getInstancePath(inst)
    if #currentPath > 1 then
        instancePaths[inst] = currentPath
    end

    if trackedInstances[inst] then return end
    trackedInstances[inst] = true

    -- 1. Hook Name change (Rename in Studio)
    inst:GetPropertyChangedSignal("Name"):Connect(function()
        if isEffectivePlayMode() then return end
        if isSyncingNow() or not isConnected or not liveSyncEnabled then
            local p = getInstancePath(inst)
            if #p > 1 then instancePaths[inst] = p end
            return
        end
        if suppressRenameUntil[inst] and os.clock() < suppressRenameUntil[inst] then
            local p = getInstancePath(inst)
            if #p > 1 then instancePaths[inst] = p end
            return
        end

        if not pendingOldPath[inst] then
            pendingOldPath[inst] = instancePaths[inst]
        end

        local seq = (renameSeq[inst] or 0) + 1
        renameSeq[inst] = seq
        task.wait(0.25)
        if renameSeq[inst] ~= seq then return end

        local oldPath = pendingOldPath[inst]
        pendingOldPath[inst] = nil

        if isEffectivePlayMode() then return end
        if not inst:IsDescendantOf(game) then return end
        if isSyncingNow() or not isConnected or not liveSyncEnabled then return end
        if suppressRenameUntil[inst] and os.clock() < suppressRenameUntil[inst] then return end

        local newPath = getInstancePath(inst)
        if oldPath and #oldPath > 1 and #newPath > 1 and oldPath[#oldPath] ~= newPath[#newPath] then
            instancePaths[inst] = newPath
            for _, desc in ipairs(inst:GetDescendants()) do
                if shouldTrack(desc) then
                    instancePaths[desc] = getInstancePath(desc)
                end
            end

            apiRequest("/api/rename-instance", "POST", withMapContext({
                oldPath = oldPath,
                newPath = newPath,
                className = inst.ClassName
            }))
            print("[BloxSync] Renamed in IDE: " .. table.concat(oldPath, ".") .. " -> " .. table.concat(newPath, "."))
            ui.logLabel.Text = "Renamed: " .. tostring(newPath[#newPath])
        else
            instancePaths[inst] = newPath
        end
    end)

    -- 2. Hook Ancestry change (Move/Reparent in Studio)
    inst.AncestryChanged:Connect(function(_, parent)
        if isEffectivePlayMode() then return end
        if parent == nil then return end
        if isSyncingNow() or not isConnected or not liveSyncEnabled then
            local p = getInstancePath(inst)
            if #p > 1 then instancePaths[inst] = p end
            return
        end
        if suppressRenameUntil[inst] and os.clock() < suppressRenameUntil[inst] then
            local p = getInstancePath(inst)
            if #p > 1 then instancePaths[inst] = p end
            return
        end

        if not pendingAncestryOldPath[inst] then
            pendingAncestryOldPath[inst] = instancePaths[inst]
        end

        local seq = (ancestrySeq[inst] or 0) + 1
        ancestrySeq[inst] = seq
        task.wait(0.25)
        if ancestrySeq[inst] ~= seq then return end

        local oldPath = pendingAncestryOldPath[inst]
        pendingAncestryOldPath[inst] = nil

        if isEffectivePlayMode() then return end
        if not inst:IsDescendantOf(game) then return end
        if isSyncingNow() or not isConnected or not liveSyncEnabled then return end
        if suppressRenameUntil[inst] and os.clock() < suppressRenameUntil[inst] then return end

        local newPath = getInstancePath(inst)
        if oldPath and #oldPath > 1 and #newPath > 1 and table.concat(oldPath, "/") ~= table.concat(newPath, "/") then
            instancePaths[inst] = newPath
            for _, desc in ipairs(inst:GetDescendants()) do
                if shouldTrack(desc) then
                    instancePaths[desc] = getInstancePath(desc)
                end
            end

            apiRequest("/api/rename-instance", "POST", withMapContext({
                oldPath = oldPath,
                newPath = newPath,
                className = inst.ClassName
            }))
            print("[BloxSync] Moved in IDE: " .. table.concat(oldPath, ".") .. " -> " .. table.concat(newPath, "."))
            ui.logLabel.Text = "Moved: " .. tostring(newPath[#newPath])
        else
            instancePaths[inst] = newPath
        end
    end)

    -- 3. If it's a script, hook Source
    if inst:IsA("LuaSourceContainer") then
        hookScript(inst)
    end
end

local function hookContainer(container)
    container.DescendantAdded:Connect(function(inst)
        if isEffectivePlayMode() then return end
        local wasAlreadyTracked = trackedInstances[inst] == true
        trackInstance(inst)

        if wasAlreadyTracked then
            -- Instance was moved/reparented; AncestryChanged handles moving it cleanly without duplicating
            return
        end

        if suppressAddUntil[inst] and os.clock() < suppressAddUntil[inst] then
            return
        end

        if inst:IsA("LuaSourceContainer") then
            if not isSyncingNow() and isConnected and liveSyncEnabled then
                task.wait(0.3)
                if isEffectivePlayMode() then return end
                if isSyncingNow() or not isConnected or not liveSyncEnabled then return end
                if suppressAddUntil[inst] and os.clock() < suppressAddUntil[inst] then return end
                if inst:IsDescendantOf(game) then
                    local path = getInstancePath(inst)
                    if #path > 1 then
                        instancePaths[inst] = path
                        lastKnownSource[inst] = inst.Source
                        apiRequest("/api/update-script", "POST", withMapContext({
                            path = path,
                            className = inst.ClassName,
                            runContext = getScriptRunContext(inst),
                            hasChildren = hasChildScripts(inst),
                            source = inst.Source
                        }))
                        print("[BloxSync] Added new script to IDE: " .. table.concat(path, "."))
                    end
                end
            end
        elseif inst:IsA("Folder") then
            if not isSyncingNow() and isConnected and liveSyncEnabled then
                task.wait(0.3)
                if isEffectivePlayMode() then return end
                if isSyncingNow() or not isConnected or not liveSyncEnabled then return end
                if suppressAddUntil[inst] and os.clock() < suppressAddUntil[inst] then return end
                if inst:IsDescendantOf(game) and not inst:FindFirstAncestorOfClass("ScreenGui") and not inst:FindFirstAncestorOfClass("Model") then
                    local path = getInstancePath(inst)
                    if #path > 1 then
                        instancePaths[inst] = path
                        apiRequest("/api/create-folder", "POST", withMapContext({
                            path = path
                        }))
                    end
                end
            end
        end
    end)

    local pendingDeletes = {}
    local deleteFlushScheduled = false

    local function flushPendingDeletes()
        deleteFlushScheduled = false
        if #pendingDeletes == 0 then return end
        local batch = pendingDeletes
        pendingDeletes = {}
        if isEffectivePlayMode() or isSyncingNow() or not isConnected or not liveSyncEnabled then
            return
        end

        -- Collect surviving deleted items and their path strings
        local active = {}
        local pathSet = {}
        for _, item in ipairs(batch) do
            if not item.inst:IsDescendantOf(game) and item.path and #item.path > 1 then
                if not (suppressDeleteUntil[item.inst] and os.clock() < suppressDeleteUntil[item.inst]) then
                    local key = table.concat(item.path, "/")
                    if not pathSet[key] then
                        pathSet[key] = true
                        item.key = key
                        table.insert(active, item)
                    end
                end
            end
        end

        -- Filter out descendants when an ancestor is in the same batch
        for _, item in ipairs(active) do
            local hasDeletedAncestor = false
            for i = 1, #item.path - 1 do
                local ancParts = {}
                for j = 1, i do table.insert(ancParts, item.path[j]) end
                if pathSet[table.concat(ancParts, "/")] then
                    hasDeletedAncestor = true
                    break
                end
            end
            if not hasDeletedAncestor then
                instancePaths[item.inst] = nil
                apiRequest("/api/delete-instance", "POST", withMapContext({
                    path = item.path,
                    className = item.className
                }))
                print("[BloxSync] Deleted in IDE: " .. table.concat(item.path, "."))
                ui.logLabel.Text = "Deleted: " .. tostring(item.path[#item.path])
            else
                instancePaths[item.inst] = nil
            end
        end
    end

    container.DescendantRemoving:Connect(function(inst)
        if isEffectivePlayMode() then return end
        if not shouldTrack(inst) then return end
        if isSyncingNow() or not isConnected or not liveSyncEnabled then return end
        if suppressDeleteUntil[inst] and os.clock() < suppressDeleteUntil[inst] then return end

        -- Capture the cached full path before unparenting completes
        local path = instancePaths[inst]
        if not path or #path <= 1 then
            path = getInstancePath(inst)
        end
        if not path or #path <= 1 then return end

        table.insert(pendingDeletes, {
            inst = inst,
            path = path,
            className = inst.ClassName
        })
        if not deleteFlushScheduled then
            deleteFlushScheduled = true
            task.defer(flushPendingDeletes)
        end
    end)

    for _, desc in ipairs(container:GetDescendants()) do
        trackInstance(desc)
    end
end

local function initStudioListeners()
    local services = {
        Workspace,
        game:GetService("ReplicatedFirst"),
        game:GetService("ReplicatedStorage"),
        game:GetService("ServerScriptService"),
        game:GetService("ServerStorage"),
        StarterGui,
        game:GetService("StarterPack"),
        game:GetService("StarterPlayer"),
        Lighting
    }

    for _, svc in ipairs(services) do
        pcall(function() hookContainer(svc) end)
    end
end

local function applyServerEvents(events)
    if not events or #events == 0 then return end

    beginSync()
    local ok, err = pcall(function()
        for _, ev in ipairs(events) do
            local evOk, evErr = pcall(function()
                if ev.type == "update" and ev.path and ev.source ~= nil then
                    local inst = resolveOrCreateInstance(ev.path, ev.className, ev.runContext)
                    if inst and inst:IsA("LuaSourceContainer") then
                        suppressSourceUntil[inst] = os.clock() + 1.0
                        lastKnownSource[inst] = ev.source
                        instancePaths[inst] = ev.path
                        if inst.Source ~= ev.source then
                            inst.Source = ev.source
                            print("[BloxSync] Updated script: " .. table.concat(ev.path, "."))
                            ui.logLabel.Text = "Updated: " .. tostring(ev.path[#ev.path])
                        end
                    end

                elseif ev.type == "delete" and ev.path then
                    local inst = findInstanceByPath(ev.path)
                    if inst then
                        suppressSubtreeDelete(inst, 1.5)
                        instancePaths[inst] = nil
                        pcall(function() inst:Destroy() end)
                        print("[BloxSync] Deleted in Studio: " .. table.concat(ev.path, "."))
                        ui.logLabel.Text = "Deleted: " .. tostring(ev.path[#ev.path])
                    end

                elseif ev.type == "rename" and ev.oldPath and ev.newPath then
                    local inst = findInstanceByPath(ev.oldPath)
                    if inst then
                        suppressRenameUntil[inst] = os.clock() + 1.5
                        suppressAddUntil[inst] = os.clock() + 1.5

                        local newParentPath = {}
                        for i = 1, #ev.newPath - 1 do
                            table.insert(newParentPath, ev.newPath[i])
                        end
                        local newParent = resolveOrCreateInstance(newParentPath, "Folder")
                        if newParent and inst.Parent ~= newParent then
                            inst.Parent = newParent
                        end

                        local newName = ev.newPath[#ev.newPath]
                        if newName and inst.Name ~= newName then
                            inst.Name = newName
                        end

                        instancePaths[inst] = ev.newPath
                        for _, desc in ipairs(inst:GetDescendants()) do
                            if shouldTrack(desc) then
                                instancePaths[desc] = getInstancePath(desc)
                            end
                        end

                        print("[BloxSync] Renamed/Moved in Studio: " .. table.concat(ev.oldPath, ".") .. " -> " .. table.concat(ev.newPath, "."))
                        ui.logLabel.Text = "Renamed: " .. tostring(newName)
                    end

                elseif ev.type == "folder_create" and ev.path then
                    if not findInstanceByPath(ev.path) then
                        resolveOrCreateInstance(ev.path, "Folder")
                        ui.logLabel.Text = "Folder: " .. tostring(ev.path[#ev.path])
                    end

                elseif ev.type == "gui_update" and ev.guiTree then
                    applyGuiTree(StarterGui, ev.guiTree)
                    print("[BloxSync] Updated GUI: " .. tostring(ev.guiTree.Name))
                    ui.logLabel.Text = "Updated GUI: " .. tostring(ev.guiTree.Name)

                elseif ev.type == "model_update" and ev.path and ev.modelData then
                    applyModelTransform(ev.path, ev.modelData)
                    ui.logLabel.Text = "Moved Model: " .. tostring(ev.path[#ev.path])

                elseif ev.type == "lighting_update" and ev.lightingData then
                    applyLightingUpdate(ev.lightingData)
                    ui.logLabel.Text = "Updated Lighting"

                elseif ev.type == "game_settings_update" and ev.settingsData then
                    applyWorldSettings(ev.settingsData)
                    ui.logLabel.Text = "Updated Game Settings"
                end
            end)
            if not evOk then
                warn("[BloxSync] Error applying event (" .. tostring(ev.type) .. "): " .. tostring(evErr))
            end
        end
    end)
    endSync()
    if not ok then
        warn("[BloxSync] applyServerEvents error: " .. tostring(err))
    end
end

local function pullFromIDEToStudio()
    if isEffectivePlayMode() then
        warn("[BloxSync] Cannot pull files while Studio is in Play/Simulation mode.")
        ui.logLabel.Text = "Paused: In Play Mode"
        return
    end
    if isSyncingNow() then return end
    beginSync()
    ui.logLabel.Text = "Pulling files from IDE..."

    local ok, err = pcall(function()
        local meta = getPlaceMetadata()
        local qs = "?mapKey=" .. urlEncode(activeMapKey or "")
            .. "&placeId=" .. urlEncode(meta.placeId)
            .. "&placeName=" .. urlEncode(meta.placeName)

        local success, result = apiRequest("/api/export" .. qs, "GET")
        if success and type(result) == "table" and result.scripts then
            local count = 0
            for _, s in ipairs(result.scripts) do
                local inst = resolveOrCreateInstance(s.path, s.className, s.runContext)
                if inst and inst:IsA("LuaSourceContainer") then
                    suppressSourceUntil[inst] = os.clock() + 1.0
                    lastKnownSource[inst] = s.source
                    instancePaths[inst] = s.path
                    if inst.Source ~= s.source then
                        inst.Source = s.source
                    end
                    count = count + 1
                end
            end

            if result.guis and type(result.guis) == "table" then
                for _, g in ipairs(result.guis) do
                    if g.guiTree then
                        applyGuiTree(StarterGui, g.guiTree)
                    end
                end
            end

            if result.models and type(result.models) == "table" then
                for _, m in ipairs(result.models) do
                    applyModelTransform(m.path, m)
                end
            end

            if result.lighting then
                applyLightingUpdate(result.lighting)
            end

            if result.worldSettings then
                applyWorldSettings(result.worldSettings)
            end

            if result.latestSeq then
                lastEventSeq = result.latestSeq
            end

            ui.logLabel.Text = "Pulled " .. tostring(count) .. " scripts from IDE."
            print("[BloxSync] Pulled " .. tostring(count) .. " scripts from IDE.")
        else
            ui.logLabel.Text = "Pull failed."
        end
    end)

    if not ok then
        warn("[BloxSync] pullFromIDEToStudio error: " .. tostring(err))
        ui.logLabel.Text = "Pull error."
    end
    endSync()
end

-- Handshake
local function performHandshake()
    lastObservedPlaceId = game.PlaceId
    local meta = getPlaceMetadata()
    if meta and meta.placeName then
        ui.mapTitle.Text = "Map: " .. tostring(meta.placeName)
    end
    if meta and meta.placeId then
        ui.mapPlaceId.Text = "Place ID: " .. tostring(meta.placeId)
    end

    local success, result = apiRequest("/api/handshake", "POST", meta)
    if success and type(result) == "table" and result.status == "connected" then
        lastHandshakeError = nil
        activeMapInfo = result.map
        activeMapKey = result.mapKey
        lastServerInstanceId = result.serverInstanceId
        if result.latestSeq ~= nil then
            lastEventSeq = result.latestSeq
        end
        if result.settings then serverSettings = result.settings end

        local badge = nil
        if result.otherActiveClients and result.otherActiveClients > 0 then
            badge = "Connected (" .. tostring(result.otherActiveClients + 1) .. " Studios)"
        end
        updateUIStatus(true, "Folder: " .. tostring(result.folderPath), "Connected to BloxSync!", badge)

        if lastLoggedMapKey ~= activeMapKey then
            lastLoggedMapKey = activeMapKey
            print("[BloxSync] Connected to \"" .. tostring(meta.placeName) .. "\" -> " .. tostring(result.folderPath))
        end

        if RunService:IsEdit() then
            -- Reconcile any offline IDE edits/deletions before startup sync
            if result.reconcileDeletes and #result.reconcileDeletes > 0 then
                applyServerEvents(result.reconcileDeletes)
            end
            if result.reconcileUpdates and #result.reconcileUpdates > 0 then
                applyServerEvents(result.reconcileUpdates)
            end

            if result.autoPull then
                task.defer(function() pullFromIDEToStudio() end)
            elseif autoFetchOnStart and result.autoFetch then
                task.defer(function() fetchAllToIDE("auto_fetch_on_startup") end)
            end
        end
        return true
    else
        local errStr = tostring(result or "Offline")
        if errStr ~= lastHandshakeError then
            lastHandshakeError = errStr
            warn("[BloxSync] Handshake failed: " .. errStr)
        end
        updateUIStatus(false, "Waiting for BloxSync...", "Err: " .. string.sub(errStr, 1, 45))
        return false
    end
end

local function refreshBaselinesAfterPlaytest()
    -- Absorb/ignore any edits made inside Studio during playtesting so they never push back to IDE
    for inst, _ in pairs(trackedSources) do
        if typeof(inst) == "Instance" and inst:IsDescendantOf(game) and inst:IsA("LuaSourceContainer") then
            lastKnownSource[inst] = inst.Source
        end
    end
    for inst, _ in pairs(trackedInstances) do
        if typeof(inst) == "Instance" and inst:IsDescendantOf(game) then
            local p = getInstancePath(inst)
            if #p > 1 then
                instancePaths[inst] = p
            end
        end
    end
end

local lastDisplayedPlayMode = nil
local function setPlayModeVisualState(inPlay)
    if lastDisplayedPlayMode == inPlay then return end
    lastDisplayedPlayMode = inPlay
    if inPlay then
        print("[BloxSync] Playtest active — ignoring Studio changes and pausing IDE apply until stop.")
        ui.statusBadge.Text = "In Play Mode"
        ui.statusBadge.TextColor3 = Color3.fromRGB(240, 180, 50)
        ui.logLabel.Text = "Playtest active (sync paused)"
    else
        print("[BloxSync] Playtest stopped — checking IDE for changes to apply to Studio.")
        ui.statusBadge.Text = isConnected and "Connected" or "Disconnected"
        ui.statusBadge.TextColor3 = isConnected and Color3.fromRGB(80, 220, 100) or Color3.fromRGB(240, 80, 80)
        ui.logLabel.Text = "Checking IDE changes after playtest..."
    end
end

-- Long Poll Loop (with per-client cursor + multi-Studio isolation + Playtest check-IDE-on-stop)
local function startLiveSyncLoop()
    task.spawn(function()
        while true do
            if not isConnected or not liveSyncEnabled then
                task.wait(1)
                continue
            end

            local meta = getPlaceMetadata()

            if meta.placeId ~= lastObservedPlaceId then
                activeMapKey = nil
                cachedPlaceNames[meta.placeId] = nil
                lastLoggedMapKey = nil
                performHandshake()
                task.wait(0.2)
                continue
            end

            if not RunService:IsEdit() then
                setPlayModeVisualState(true)
                -- Send lightweight heartbeat while in Play Mode without mutating Studio instances
                local hbUrl = "/api/poll-changes?timeout=100&isPlayMode=1"
                    .. "&mapKey=" .. urlEncode(activeMapKey or "")
                    .. "&placeId=" .. urlEncode(meta.placeId)
                    .. "&placeName=" .. urlEncode(meta.placeName)
                    .. "&clientId=" .. urlEncode(CLIENT_ID)
                    .. "&since=" .. tostring(lastEventSeq or 0)
                apiRequest(hbUrl, "GET")

                for _ = 1, 20 do
                    if forceImmediatePoll or RunService:IsEdit() then
                        break
                    end
                    task.wait(0.1)
                end
                continue
            end

            local wasImmediate = forceImmediatePoll
            forceImmediatePoll = false
            local reqTimeout = (wasImmediate and 0) or (remotePlaytestActive and 800) or POLL_TIMEOUT_MS

            local pollUrl = "/api/poll-changes?timeout=" .. tostring(reqTimeout)
                .. "&mapKey=" .. urlEncode(activeMapKey or "")
                .. "&placeId=" .. urlEncode(meta.placeId)
                .. "&placeName=" .. urlEncode(meta.placeName)
                .. "&clientId=" .. urlEncode(CLIENT_ID)
                .. "&since=" .. tostring(lastEventSeq or 0)

            local success, result = apiRequest(pollUrl, "GET")
            if not success then
                updateUIStatus(false, "Reconnecting to BloxSync...", "Connection lost")
                task.wait(1.5)
                continue
            end

            if result and result.needsHandshake then
                activeMapKey = nil
                lastLoggedMapKey = nil
                performHandshake()
                task.wait(0.2)
                continue
            end

            if result and result.serverInstanceId and lastServerInstanceId and result.serverInstanceId ~= lastServerInstanceId then
                -- BloxSync server restarted: re-handshake cleanly to reset seq cursor
                performHandshake()
                task.wait(0.2)
                continue
            end

            if result and result.playtestActive then
                remotePlaytestActive = true
                setPlayModeVisualState(true)
                -- Wait briefly while playtest simulation is running without advancing seq
                task.wait(0.75)
                continue
            end

            if remotePlaytestActive then
                remotePlaytestActive = false
                refreshBaselinesAfterPlaytest()
                setPlayModeVisualState(false)
            end

            if result then
                if result.latestSeq ~= nil then
                    lastEventSeq = result.latestSeq
                end

                if result.events and #result.events > 0 then
                    while isEffectivePlayMode() do
                        task.wait(0.3)
                    end
                    applyServerEvents(result.events)
                end
            end

            task.wait(0.05)
        end
    end)
end

ui.fetchBtn.MouseButton1Click:Connect(function() fetchAllToIDE("manual_fetch") end)
ui.pullBtn.MouseButton1Click:Connect(pullFromIDEToStudio)
ui.reconnectBtn.MouseButton1Click:Connect(function() performHandshake() end)

-- Simulation Mode Monitor (Ignore Studio edits during Playtest; check & apply IDE edits on Stop)
local wasEditMode = RunService:IsEdit()
RunService.Heartbeat:Connect(function()
    local isEdit = RunService:IsEdit()
    if isEdit ~= wasEditMode then
        wasEditMode = isEdit
        if not isEdit then
            setPlayModeVisualState(true)
        else
            -- Ignore any Studio edits that occurred during playtest, then immediately check IDE for changes
            refreshBaselinesAfterPlaytest()
            setPlayModeVisualState(remotePlaytestActive)
            forceImmediatePoll = true
        end
    end
end)

task.defer(function()
    -- In Play Solo / Server / Client simulation DataModels, never handshake or sync assets;
    -- only notify the server of playtest start/stop from the Server DataModel so Edit mode pauses & pulls on Stop.
    if not RunService:IsEdit() or RunService:IsRunning() then
        ui.statusBadge.Text = "Playtest (Ignored)"
        ui.statusBadge.TextColor3 = Color3.fromRGB(240, 180, 50)
        ui.logLabel.Text = "Playtest active (Studio changes ignored)"

        if RunService:IsServer() then
            local ptMeta = getPlaceMetadata()
            local ptAlive = true

            apiRequest("/api/playtest-state", "POST", {
                map = ptMeta,
                active = true
            })

            task.spawn(function()
                while ptAlive do
                    task.wait(4)
                    if ptAlive then
                        apiRequest("/api/playtest-state", "POST", {
                            map = ptMeta,
                            active = true
                        })
                    end
                end
            end)

            plugin.Unloading:Connect(function()
                ptAlive = false
                pcall(function()
                    apiRequest("/api/playtest-state", "POST", {
                        map = ptMeta,
                        active = false
                    })
                end)
            end)
        end
        return
    end

    task.wait(0.5)
    initStudioListeners()
    pcall(function()
        game:GetPropertyChangedSignal("PlaceId"):Connect(function()
            if not RunService:IsEdit() then return end
            activeMapKey = nil
            cachedPlaceNames[game.PlaceId] = nil
            lastLoggedMapKey = nil
            performHandshake()
        end)
    end)
    performHandshake()
    startLiveSyncLoop()

    -- Auto-reconnect loop
    task.spawn(function()
        while true do
            task.wait(3)
            if not isConnected then
                performHandshake()
            end
        end
    end)
end)

plugin.Unloading:Connect(function()
    if not RunService:IsEdit() or RunService:IsRunning() then return end
    pcall(function()
        apiRequest("/api/disconnect", "POST", { clientId = CLIENT_ID })
    end)
end)
