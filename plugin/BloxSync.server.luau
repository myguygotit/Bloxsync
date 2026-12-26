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
local failedPlaceNameRetryAt = {}
local lastObservedPlaceId = game.PlaceId
local lastLoggedMapKey = nil
local lastHandshakeError = nil
local FRAME_BUDGET_SEC = 0.010

local function newYieldBudget()
    return { t = os.clock() }
end

local function maybeYield(budget)
    if budget and (os.clock() - budget.t) >= FRAME_BUDGET_SEC then
        task.wait()
        budget.t = os.clock()
    end
end

local function colorMatches(c, arr)
    return c and arr
        and math.abs(math.floor(c.R * 255) - arr[1]) <= 1
        and math.abs(math.floor(c.G * 255) - arr[2]) <= 1
        and math.abs(math.floor(c.B * 255) - arr[3]) <= 1
end

local function udim2Matches(u, arr)
    return u and arr and arr[1] and arr[2]
        and math.abs(u.X.Scale - arr[1][1]) < 1e-4
        and math.abs(u.X.Offset - arr[1][2]) < 1e-4
        and math.abs(u.Y.Scale - arr[2][1]) < 1e-4
        and math.abs(u.Y.Offset - arr[2][2]) < 1e-4
end

local function udimMatches(u, arr)
    return u and arr
        and math.abs(u.Scale - arr[1]) < 1e-4
        and math.abs(u.Offset - arr[2]) < 1e-4
end

local function vec2Matches(v, arr)
    return v and arr
        and math.abs(v.X - arr[1]) < 1e-4
        and math.abs(v.Y - arr[2]) < 1e-4
end

local function pivotMatches(cf, pos, ori)
    local p = cf.Position
    if math.abs(p.X - (pos[1] or 0)) > 0.005
        or math.abs(p.Y - (pos[2] or 0)) > 0.005
        or math.abs(p.Z - (pos[3] or 0)) > 0.005
    then
        return false
    end
    local rx, ry, rz = cf:ToEulerAnglesXYZ()
    if math.abs(math.deg(rx) - (ori[1] or 0)) > 0.05
        or math.abs(math.deg(ry) - (ori[2] or 0)) > 0.05
        or math.abs(math.deg(rz) - (ori[3] or 0)) > 0.05
    then
        return false
    end
    return true
end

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
            elseif failedPlaceNameRetryAt[placeId] and os.clock() < failedPlaceNameRetryAt[placeId] then
                placeName = "Place_" .. tostring(placeId)
            else
                local success, info = pcall(function()
                    return MarketplaceService:GetProductInfo(placeId)
                end)
                if success and info and info.Name then
                    placeName = info.Name
                    cachedPlaceNames[placeId] = placeName
                else
                    failedPlaceNameRetryAt[placeId] = os.clock() + 60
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

-- Collect Scripts, Models, and GUIs (frame-budget yielded, zero ancestor-array cloning)
local function cloneArray(src)
    local out = table.create(#src)
    for i = 1, #src do
        out[i] = src[i]
    end
    return out
end

local function collectData()
    local scriptsList = {}
    local modelsList = {}
    local guisList = {}
    local budget = newYieldBudget()
    local scanModels = serverSettings.importModels ~= false
    local visited = 0

    -- 1. StarterGui Tree
    for _, gui in ipairs(StarterGui:GetChildren()) do
        if gui:IsA("ScreenGui") or gui:IsA("BillboardGui") or gui:IsA("SurfaceGui") then
            local tree = serializeGuiTree(gui)
            if tree then
                table.insert(guisList, { name = gui.Name, tree = tree })
            end
            maybeYield(budget)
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
        local children = instance:GetChildren()
        for _, child in ipairs(children) do
            visited = visited + 1
            if visited % 120 == 0 then
                maybeYield(budget)
            end

            local childName = child.Name
            local pathLen = #currentPath + 1
            currentPath[pathLen] = childName

            if child:IsA("LuaSourceContainer") then
                local childHasScripts = hasChildScripts(child)
                local runContext = getScriptRunContext(child)

                table.insert(scriptsList, {
                    path = cloneArray(currentPath),
                    className = child.ClassName,
                    runContext = runContext,
                    hasChildren = childHasScripts,
                    source = child.Source,
                    containerTypes = cloneArray(containerTypes)
                })

                traverse(child, currentPath, containerTypes)
            else
                if scanModels and child:IsA("Model") then
                    local okPivot, pivot = pcall(function() return child:GetPivot() end)
                    if okPivot and pivot then
                        local rx, ry, rz = pivot:ToEulerAnglesXYZ()
                        table.insert(modelsList, {
                            name = childName,
                            path = cloneArray(currentPath),
                            className = child.ClassName,
                            position = { pivot.Position.X, pivot.Position.Y, pivot.Position.Z },
                            orientation = { math.deg(rx), math.deg(ry), math.deg(rz) },
                            primaryPart = child.PrimaryPart and child.PrimaryPart.Name or nil
                        })
                    end
                end

                local ctLen = #containerTypes + 1
                containerTypes[ctLen] = {
                    name = childName,
                    className = child.ClassName,
                    path = table.concat(currentPath, "/")
                }

                traverse(child, currentPath, containerTypes)

                containerTypes[ctLen] = nil
            end

            currentPath[pathLen] = nil
        end
    end

    for _, entry in ipairs(scannedServices) do
        local rootParts = {}
        for part in string.gmatch(entry.name, "[^/]+") do table.insert(rootParts, part) end
        traverse(entry.service, rootParts, {})
        maybeYield(budget)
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
    if inst:IsA("LuaSourceContainer") then
        return true
    end
    if inst:IsA("ScreenGui") or inst:IsA("BillboardGui") or inst:IsA("SurfaceGui") then
        return inst.Parent == StarterGui
    end
    -- Avoid attaching persistent Name/AncestryChanged listeners to tens of thousands of static Models/Folders inside Models or GUIs
    if inst:IsA("Folder") or inst:IsA("Tool") then
        return not inst:FindFirstAncestorOfClass("Model")
            and not inst:FindFirstAncestorOfClass("ScreenGui")
            and not inst:FindFirstAncestorOfClass("BillboardGui")
            and not inst:FindFirstAncestorOfClass("SurfaceGui")
    end
    return false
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

-- Apply Declarative GUI Tree to Real Roblox GUI (diff-only + yielded)
local function applyGuiTree(parentInst, node, budget)
    if not node or not node.ClassName then return false end
    maybeYield(budget)

    local changed = false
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
        changed = true
    end

    if target:IsA("ScreenGui") then
        pcall(function()
            if node.Enabled ~= nil and target.Enabled ~= node.Enabled then target.Enabled = node.Enabled; changed = true end
            if node.ResetOnSpawn ~= nil and target.ResetOnSpawn ~= node.ResetOnSpawn then target.ResetOnSpawn = node.ResetOnSpawn; changed = true end
        end)
    elseif target:IsA("BillboardGui") or target:IsA("SurfaceGui") then
        pcall(function()
            if node.Enabled ~= nil and target.Enabled ~= node.Enabled then target.Enabled = node.Enabled; changed = true end
        end)
    end

    if target:IsA("GuiObject") then
        pcall(function()
            if node.Visible ~= nil and target.Visible ~= node.Visible then target.Visible = node.Visible; changed = true end
            if node.Size and not udim2Matches(target.Size, node.Size) then target.Size = UDim2.new(node.Size[1][1], node.Size[1][2], node.Size[2][1], node.Size[2][2]); changed = true end
            if node.Position and not udim2Matches(target.Position, node.Position) then target.Position = UDim2.new(node.Position[1][1], node.Position[1][2], node.Position[2][1], node.Position[2][2]); changed = true end
            if node.AnchorPoint and not vec2Matches(target.AnchorPoint, node.AnchorPoint) then target.AnchorPoint = Vector2.new(node.AnchorPoint[1], node.AnchorPoint[2]); changed = true end
            if node.BackgroundColor3 and not colorMatches(target.BackgroundColor3, node.BackgroundColor3) then target.BackgroundColor3 = Color3.fromRGB(node.BackgroundColor3[1], node.BackgroundColor3[2], node.BackgroundColor3[3]); changed = true end
            if node.BackgroundTransparency ~= nil and math.abs(target.BackgroundTransparency - node.BackgroundTransparency) > 1e-4 then target.BackgroundTransparency = node.BackgroundTransparency; changed = true end
            if node.ZIndex ~= nil and target.ZIndex ~= node.ZIndex then target.ZIndex = node.ZIndex; changed = true end
            if node.ClipsDescendants ~= nil and target.ClipsDescendants ~= node.ClipsDescendants then target.ClipsDescendants = node.ClipsDescendants; changed = true end
        end)
    end

    if target:IsA("TextLabel") or target:IsA("TextButton") or target:IsA("TextBox") then
        pcall(function()
            if node.Text ~= nil and target.Text ~= node.Text then target.Text = node.Text; changed = true end
            if node.TextColor3 and not colorMatches(target.TextColor3, node.TextColor3) then target.TextColor3 = Color3.fromRGB(node.TextColor3[1], node.TextColor3[2], node.TextColor3[3]); changed = true end
            if node.TextSize ~= nil and math.abs(target.TextSize - node.TextSize) > 1e-4 then target.TextSize = node.TextSize; changed = true end
            if node.Font and Enum.Font[node.Font] and target.Font ~= Enum.Font[node.Font] then target.Font = Enum.Font[node.Font]; changed = true end
            if node.TextScaled ~= nil and target.TextScaled ~= node.TextScaled then target.TextScaled = node.TextScaled; changed = true end
            if node.TextWrapped ~= nil and target.TextWrapped ~= node.TextWrapped then target.TextWrapped = node.TextWrapped; changed = true end
            if node.TextXAlignment and Enum.TextXAlignment[node.TextXAlignment] and target.TextXAlignment ~= Enum.TextXAlignment[node.TextXAlignment] then target.TextXAlignment = Enum.TextXAlignment[node.TextXAlignment]; changed = true end
            if node.TextYAlignment and Enum.TextYAlignment[node.TextYAlignment] and target.TextYAlignment ~= Enum.TextYAlignment[node.TextYAlignment] then target.TextYAlignment = Enum.TextYAlignment[node.TextYAlignment]; changed = true end
        end)
    end

    if target:IsA("ImageLabel") or target:IsA("ImageButton") then
        pcall(function()
            if node.Image ~= nil and target.Image ~= node.Image then target.Image = node.Image; changed = true end
            if node.ImageColor3 and not colorMatches(target.ImageColor3, node.ImageColor3) then target.ImageColor3 = Color3.fromRGB(node.ImageColor3[1], node.ImageColor3[2], node.ImageColor3[3]); changed = true end
            if node.ImageTransparency ~= nil and math.abs(target.ImageTransparency - node.ImageTransparency) > 1e-4 then target.ImageTransparency = node.ImageTransparency; changed = true end
        end)
    end

    if target:IsA("UICorner") and node.CornerRadius then
        if not udimMatches(target.CornerRadius, node.CornerRadius) then
            target.CornerRadius = UDim.new(node.CornerRadius[1], node.CornerRadius[2])
            changed = true
        end
    elseif target:IsA("UIStroke") then
        if node.Color and not colorMatches(target.Color, node.Color) then target.Color = Color3.fromRGB(node.Color[1], node.Color[2], node.Color[3]); changed = true end
        if node.Thickness ~= nil and math.abs(target.Thickness - node.Thickness) > 1e-4 then target.Thickness = node.Thickness; changed = true end
        if node.Transparency ~= nil and math.abs(target.Transparency - node.Transparency) > 1e-4 then target.Transparency = node.Transparency; changed = true end
    elseif target:IsA("CanvasGroup") and node.GroupTransparency ~= nil then
        if math.abs(target.GroupTransparency - node.GroupTransparency) > 1e-4 then
            target.GroupTransparency = node.GroupTransparency
            changed = true
        end
    end

    if node.Children and type(node.Children) == "table" then
        for _, childNode in ipairs(node.Children) do
            if applyGuiTree(target, childNode, budget) then
                changed = true
            end
        end
    end
    return changed
end

-- Apply Lighting Update (diff-only; optional waypoint control)
local function applyLightingUpdate(data, useWaypoints)
    if not data then return false end
    if useWaypoints ~= false then
        ChangeHistoryService:SetWaypoint("BloxSync_LightingBefore")
    end

    local changed = false
    if data.ClockTime ~= nil and math.abs(Lighting.ClockTime - data.ClockTime) > 1e-4 then Lighting.ClockTime = data.ClockTime; changed = true end
    if data.Brightness ~= nil and math.abs(Lighting.Brightness - data.Brightness) > 1e-4 then Lighting.Brightness = data.Brightness; changed = true end
    if data.Ambient and not colorMatches(Lighting.Ambient, data.Ambient) then Lighting.Ambient = Color3.fromRGB(data.Ambient[1], data.Ambient[2], data.Ambient[3]); changed = true end
    if data.OutdoorAmbient and not colorMatches(Lighting.OutdoorAmbient, data.OutdoorAmbient) then Lighting.OutdoorAmbient = Color3.fromRGB(data.OutdoorAmbient[1], data.OutdoorAmbient[2], data.OutdoorAmbient[3]); changed = true end
    if data.FogColor and not colorMatches(Lighting.FogColor, data.FogColor) then Lighting.FogColor = Color3.fromRGB(data.FogColor[1], data.FogColor[2], data.FogColor[3]); changed = true end
    if data.FogStart ~= nil and math.abs(Lighting.FogStart - data.FogStart) > 1e-4 then Lighting.FogStart = data.FogStart; changed = true end
    if data.FogEnd ~= nil and math.abs(Lighting.FogEnd - data.FogEnd) > 1e-4 then Lighting.FogEnd = data.FogEnd; changed = true end
    if data.ExposureCompensation ~= nil and math.abs(Lighting.ExposureCompensation - data.ExposureCompensation) > 1e-4 then Lighting.ExposureCompensation = data.ExposureCompensation; changed = true end
    if data.GeographicLatitude ~= nil and math.abs(Lighting.GeographicLatitude - data.GeographicLatitude) > 1e-4 then Lighting.GeographicLatitude = data.GeographicLatitude; changed = true end

    if data.Effects and type(data.Effects) == "table" then
        for _, eff in ipairs(data.Effects) do
            local existing = Lighting:FindFirstChild(eff.Name)
            if not existing then
                existing = Instance.new(eff.ClassName)
                existing.Name = eff.Name
                existing.Parent = Lighting
                changed = true
            end
            if existing:IsA("Atmosphere") then
                if eff.Density ~= nil and math.abs(existing.Density - eff.Density) > 1e-4 then existing.Density = eff.Density; changed = true end
                if eff.Offset ~= nil and math.abs(existing.Offset - eff.Offset) > 1e-4 then existing.Offset = eff.Offset; changed = true end
                if eff.Haze ~= nil and math.abs(existing.Haze - eff.Haze) > 1e-4 then existing.Haze = eff.Haze; changed = true end
                if eff.Glare ~= nil and math.abs(existing.Glare - eff.Glare) > 1e-4 then existing.Glare = eff.Glare; changed = true end
                if eff.Color and not colorMatches(existing.Color, eff.Color) then existing.Color = Color3.fromRGB(eff.Color[1], eff.Color[2], eff.Color[3]); changed = true end
            elseif existing:IsA("ColorCorrectionEffect") then
                if eff.Brightness ~= nil and math.abs(existing.Brightness - eff.Brightness) > 1e-4 then existing.Brightness = eff.Brightness; changed = true end
                if eff.Contrast ~= nil and math.abs(existing.Contrast - eff.Contrast) > 1e-4 then existing.Contrast = eff.Contrast; changed = true end
                if eff.Saturation ~= nil and math.abs(existing.Saturation - eff.Saturation) > 1e-4 then existing.Saturation = eff.Saturation; changed = true end
                if eff.TintColor and not colorMatches(existing.TintColor, eff.TintColor) then existing.TintColor = Color3.fromRGB(eff.TintColor[1], eff.TintColor[2], eff.TintColor[3]); changed = true end
            elseif existing:IsA("BloomEffect") then
                if eff.Intensity ~= nil and math.abs(existing.Intensity - eff.Intensity) > 1e-4 then existing.Intensity = eff.Intensity; changed = true end
                if eff.Size ~= nil and math.abs(existing.Size - eff.Size) > 1e-4 then existing.Size = eff.Size; changed = true end
                if eff.Threshold ~= nil and math.abs(existing.Threshold - eff.Threshold) > 1e-4 then existing.Threshold = eff.Threshold; changed = true end
            elseif existing:IsA("SunRaysEffect") then
                if eff.Intensity ~= nil and math.abs(existing.Intensity - eff.Intensity) > 1e-4 then existing.Intensity = eff.Intensity; changed = true end
                if eff.Spread ~= nil and math.abs(existing.Spread - eff.Spread) > 1e-4 then existing.Spread = eff.Spread; changed = true end
            end
        end
    end

    if useWaypoints ~= false then
        ChangeHistoryService:SetWaypoint("BloxSync_LightingAfter")
    end
    if changed and useWaypoints ~= false then
        print("[BloxSync] Applied Lighting settings from IDE.")
    end
    return changed
end

-- Apply World Settings (diff-only)
local function applyWorldSettings(data, quiet)
    if not data then return false end
    local changed = false
    if data.Gravity ~= nil and math.abs(Workspace.Gravity - data.Gravity) > 1e-4 then Workspace.Gravity = data.Gravity; changed = true end
    if data.FallenPartsDestroyHeight ~= nil and math.abs(Workspace.FallenPartsDestroyHeight - data.FallenPartsDestroyHeight) > 1e-4 then Workspace.FallenPartsDestroyHeight = data.FallenPartsDestroyHeight; changed = true end
    if changed and not quiet then
        print("[BloxSync] Applied World Settings from IDE.")
    end
    return changed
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

local function findUniqueInstanceByPath(pathArray)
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
        local seg = pathArray[i]
        local match = nil
        local count = 0
        for _, child in ipairs(current:GetChildren()) do
            if child.Name == seg then
                count = count + 1
                match = child
                if count > 1 then
                    return nil -- Ambiguous duplicate sibling name: never move the wrong instance!
                end
            end
        end
        if not match then return nil end
        current = match
    end

    return current
end

local function applyModelTransform(pathArray, modelData, useWaypoints, quiet)
    if not pathArray or not modelData then return false end
    if serverSettings.importModels == false or serverSettings.importModelLocations == false then
        return false
    end
    local inst = findUniqueInstanceByPath(pathArray)
    if inst and inst:IsA("Model") and modelData.position then
        local pos = modelData.position
        local ori = modelData.orientation or { 0, 0, 0 }
        local okCur, curPivot = pcall(function() return inst:GetPivot() end)
        if okCur and curPivot and pivotMatches(curPivot, pos, ori) then
            return false
        end
        local targetCFrame = CFrame.new(pos[1] or 0, pos[2] or 0, pos[3] or 0)
            * CFrame.fromEulerAnglesXYZ(math.rad(ori[1] or 0), math.rad(ori[2] or 0), math.rad(ori[3] or 0))
        if useWaypoints ~= false then
            ChangeHistoryService:SetWaypoint("BloxSync_ModelMoveBefore")
        end
        pcall(function() inst:PivotTo(targetCFrame) end)
        if useWaypoints ~= false then
            ChangeHistoryService:SetWaypoint("BloxSync_ModelMoveAfter")
        end
        if not quiet then
            print("[BloxSync] Updated Model transform: " .. table.concat(pathArray, "."))
        end
        return true
    end
    return false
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
            task.defer(function()
                task.spawn(flushPendingDeletes)
            end)
        end
    end)

    local budget = newYieldBudget()
    local descendants = container:GetDescendants()
    for i = 1, #descendants do
        trackInstance(descendants[i])
        if i % 200 == 0 then
            maybeYield(budget)
        end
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
    local quietLogs = #events > 5
    local appliedCount = 0
    local lastLogText = nil
    local budget = newYieldBudget()
    local waypointOpened = false

    local function ensureWaypoint()
        if not waypointOpened then
            waypointOpened = true
            pcall(function() ChangeHistoryService:SetWaypoint("BloxSync_BatchBefore") end)
        end
    end

    local ok, err = pcall(function()
        for _, ev in ipairs(events) do
            maybeYield(budget)
            local evOk, evErr = pcall(function()
                if ev.type == "update" and ev.path and ev.source ~= nil then
                    local inst = resolveOrCreateInstance(ev.path, ev.className, ev.runContext)
                    if inst and inst:IsA("LuaSourceContainer") then
                        suppressSourceUntil[inst] = os.clock() + 1.0
                        lastKnownSource[inst] = ev.source
                        instancePaths[inst] = ev.path
                        if inst.Source ~= ev.source then
                            ensureWaypoint()
                            inst.Source = ev.source
                            appliedCount = appliedCount + 1
                            lastLogText = "Updated: " .. tostring(ev.path[#ev.path])
                            if not quietLogs then
                                print("[BloxSync] Updated script: " .. table.concat(ev.path, "."))
                            end
                        end
                    end

                elseif ev.type == "delete" and ev.path then
                    local inst = findInstanceByPath(ev.path)
                    if inst then
                        ensureWaypoint()
                        suppressSubtreeDelete(inst, 1.5)
                        instancePaths[inst] = nil
                        pcall(function() inst:Destroy() end)
                        appliedCount = appliedCount + 1
                        lastLogText = "Deleted: " .. tostring(ev.path[#ev.path])
                        if not quietLogs then
                            print("[BloxSync] Deleted in Studio: " .. table.concat(ev.path, "."))
                        end
                    end

                elseif ev.type == "rename" and ev.oldPath and ev.newPath then
                    local inst = findInstanceByPath(ev.oldPath)
                    if inst then
                        ensureWaypoint()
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

                        appliedCount = appliedCount + 1
                        lastLogText = "Renamed: " .. tostring(newName)
                        if not quietLogs then
                            print("[BloxSync] Renamed/Moved in Studio: " .. table.concat(ev.oldPath, ".") .. " -> " .. table.concat(ev.newPath, "."))
                        end
                    end

                elseif ev.type == "folder_create" and ev.path then
                    if not findInstanceByPath(ev.path) then
                        ensureWaypoint()
                        resolveOrCreateInstance(ev.path, "Folder")
                        appliedCount = appliedCount + 1
                        lastLogText = "Folder: " .. tostring(ev.path[#ev.path])
                    end

                elseif ev.type == "gui_update" and ev.guiTree then
                    ensureWaypoint()
                    if applyGuiTree(StarterGui, ev.guiTree, budget) then
                        appliedCount = appliedCount + 1
                        lastLogText = "Updated GUI: " .. tostring(ev.guiTree.Name)
                        if not quietLogs then
                            print("[BloxSync] Updated GUI: " .. tostring(ev.guiTree.Name))
                        end
                    end

                elseif ev.type == "model_update" and ev.path and ev.modelData then
                    ensureWaypoint()
                    if applyModelTransform(ev.path, ev.modelData, false, quietLogs) then
                        appliedCount = appliedCount + 1
                        lastLogText = "Moved Model: " .. tostring(ev.path[#ev.path])
                    end

                elseif ev.type == "lighting_update" and ev.lightingData then
                    ensureWaypoint()
                    if applyLightingUpdate(ev.lightingData, false) then
                        appliedCount = appliedCount + 1
                        lastLogText = "Updated Lighting"
                        if not quietLogs then
                            print("[BloxSync] Applied Lighting settings from IDE.")
                        end
                    end

                elseif ev.type == "game_settings_update" and ev.settingsData then
                    if applyWorldSettings(ev.settingsData, quietLogs) then
                        appliedCount = appliedCount + 1
                        lastLogText = "Updated Game Settings"
                    end
                end
            end)
            if not evOk then
                warn("[BloxSync] Error applying event (" .. tostring(ev.type) .. "): " .. tostring(evErr))
            end
        end
    end)

    if waypointOpened then
        pcall(function() ChangeHistoryService:SetWaypoint("BloxSync_BatchAfter") end)
    end
    if quietLogs and appliedCount > 0 then
        print("[BloxSync] Applied batch of " .. tostring(appliedCount) .. " changes from IDE.")
    end
    if lastLogText then
        ui.logLabel.Text = lastLogText
    end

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
            local budget = newYieldBudget()
            local count = 0
            local changedScripts = 0
            local changedModels = 0
            local changedGuis = 0

            pcall(function() ChangeHistoryService:SetWaypoint("BloxSync_PullBefore") end)

            for _, s in ipairs(result.scripts) do
                maybeYield(budget)
                local inst = resolveOrCreateInstance(s.path, s.className, s.runContext)
                if inst and inst:IsA("LuaSourceContainer") then
                    suppressSourceUntil[inst] = os.clock() + 1.0
                    lastKnownSource[inst] = s.source
                    instancePaths[inst] = s.path
                    if inst.Source ~= s.source then
                        inst.Source = s.source
                        changedScripts = changedScripts + 1
                    end
                    count = count + 1
                end
            end

            if result.guis and type(result.guis) == "table" then
                for _, g in ipairs(result.guis) do
                    if g.guiTree then
                        if applyGuiTree(StarterGui, g.guiTree, budget) then
                            changedGuis = changedGuis + 1
                        end
                    end
                end
            end

            if result.models and type(result.models) == "table" and serverSettings.importModels ~= false and serverSettings.importModelLocations ~= false then
                for _, m in ipairs(result.models) do
                    maybeYield(budget)
                    if applyModelTransform(m.path, m, false, true) then
                        changedModels = changedModels + 1
                    end
                end
            end

            if result.lighting then
                applyLightingUpdate(result.lighting, false)
            end

            if result.worldSettings then
                applyWorldSettings(result.worldSettings, true)
            end

            pcall(function() ChangeHistoryService:SetWaypoint("BloxSync_PullAfter") end)

            if result.latestSeq then
                lastEventSeq = result.latestSeq
            end

            ui.logLabel.Text = "Pulled " .. tostring(count) .. " scripts (" .. tostring(changedScripts) .. " changed)."
            print("[BloxSync] Pulled " .. tostring(count) .. " scripts (" .. tostring(changedScripts) .. " updated, " .. tostring(changedGuis) .. " GUIs, " .. tostring(changedModels) .. " models).")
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
                task.delay(1.0, function() pullFromIDEToStudio() end)
            elseif autoFetchOnStart and result.autoFetch then
                task.delay(1.5, function() fetchAllToIDE("auto_fetch_on_startup") end)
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
    local budget = newYieldBudget()
    for inst, _ in pairs(trackedSources) do
        if typeof(inst) == "Instance" and inst:IsDescendantOf(game) and inst:IsA("LuaSourceContainer") then
            lastKnownSource[inst] = inst.Source
        end
        maybeYield(budget)
    end
    for inst, _ in pairs(trackedInstances) do
        if typeof(inst) == "Instance" and inst:IsDescendantOf(game) then
            local p = getInstancePath(inst)
            if #p > 1 then
                instancePaths[inst] = p
            end
        end
        maybeYield(budget)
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
