--[[
    BloxSync - Studio Plugin
    Zero-config Roblox Studio <-> IDE Synchronizer
    Supports:
      - Automatic Map Detection & History Isolation
      - Deep Hierarchical Script & Model Location Import
      - Duplicate Model Detection & Filtering
      - Declarative GUI Sync (with Complex Animations & Components)
      - Lighting & World/Game Settings JSON Sync
      - Real-time Two-Way Sync
]]

local HttpService = game:GetService("HttpService")
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local MarketplaceService = game:GetService("MarketplaceService")
local Lighting = game:GetService("Lighting")
local StarterGui = game:GetService("StarterGui")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")

local SERVER_URL = "http://127.0.0.1:38888"
local POLL_TIMEOUT = 5

-- Plugin State
local isConnected = false
local activeMapInfo = nil
local liveSyncEnabled = true
local autoFetchOnStart = true
local isSyncing = false
local serverSettings = {
    importModels = true,
    importModelLocations = true,
    duplicateThreshold = 5,
    ignoredModelNames = { "Tree", "Rock", "Grass", "TerrainMesh", "Fence" }
}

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
    title.Size = UDim2.new(0.6, 0, 1, 0)
    title.BackgroundTransparency = 1
    title.Parent = header

    local statusBadge = Instance.new("TextLabel")
    statusBadge.Name = "StatusBadge"
    statusBadge.Text = "🔴 Offline"
    statusBadge.Font = Enum.Font.GothamMedium
    statusBadge.TextSize = 12
    statusBadge.TextColor3 = Color3.fromRGB(240, 80, 80)
    statusBadge.Size = UDim2.new(0.4, 0, 1, 0)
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

local function updateUIStatus(connected, message, log)
    isConnected = connected
    if connected then
        ui.statusBadge.Text = "Connected"
        ui.statusBadge.TextColor3 = Color3.fromRGB(80, 220, 100)
    else
        ui.statusBadge.Text = "Disconnected"
        ui.statusBadge.TextColor3 = Color3.fromRGB(240, 80, 80)
    end
    if message then ui.mapFolder.Text = message end
    if log then ui.logLabel.Text = log end
end

local function getPlaceMetadata()
    local placeName = game.Name
    if placeName == "" or placeName == "Place1" or not placeName then
        if game.PlaceId > 0 then
            local success, info = pcall(function()
                return MarketplaceService:GetProductInfo(game.PlaceId)
            end)
            if success and info and info.Name then
                placeName = info.Name
            else
                placeName = "Place_" .. tostring(game.PlaceId)
            end
        else
            placeName = "New_Unsaved_Place"
        end
    end

    return {
        placeId = game.PlaceId,
        universeId = game.GameId,
        placeName = placeName,
        placeVersion = game.PlaceVersion
    }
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

-- Serialize GUI Instance Tree into clean Declarative JSON
local function serializeGuiTree(inst)
    if inst:IsA("LuaSourceContainer") then return nil end

    local props = {}
    props.ClassName = inst.ClassName
    props.Name = inst.Name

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
        Technology = "ShadowMap",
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

                local runContext = "Legacy"
                if child:IsA("Script") then
                    pcall(function() runContext = tostring(child.RunContext.Name) end)
                end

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
    if not RunService:IsEdit() then
        warn("[BloxSync] Cannot fetch assets while Studio is running in Play/Simulation mode.")
        ui.logLabel.Text = "Paused: In Play Mode"
        return
    end
    if isSyncing then return end
    isSyncing = true
    ui.logLabel.Text = "Scanning game assets..."

    local meta = getPlaceMetadata()
    local scripts, models, guis, lighting, world = collectData()

    ui.logLabel.Text = "Sending data to IDE..."
    local success, result = apiRequest("/api/import", "POST", {
        map = meta,
        action = actionType or "manual_fetch",
        scripts = scripts,
        models = models,
        guis = guis,
        lighting = lighting,
        worldSettings = world
    })

    if success then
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

    isSyncing = false
end

-- Apply Declarative GUI Tree to Real Roblox GUI
local function applyGuiTree(parentInst, node)
    if not node or not node.ClassName then return end

    local existing = parentInst:FindFirstChild(node.Name)
    local target = existing
    if not target or target.ClassName ~= node.ClassName then
        if existing and not existing:IsA("LuaSourceContainer") then
            existing:Destroy()
        end
        target = Instance.new(node.ClassName)
        target.Name = node.Name or node.ClassName
        target.Parent = parentInst
    end

    -- Apply properties
    if target:IsA("GuiObject") then
        if node.Visible ~= nil then target.Visible = node.Visible end
        if node.Size then target.Size = UDim2.new(node.Size[1][1], node.Size[1][2], node.Size[2][1], node.Size[2][2]) end
        if node.Position then target.Position = UDim2.new(node.Position[1][1], node.Position[1][2], node.Position[2][1], node.Position[2][2]) end
        if node.AnchorPoint then target.AnchorPoint = Vector2.new(node.AnchorPoint[1], node.AnchorPoint[2]) end
        if node.BackgroundColor3 then target.BackgroundColor3 = Color3.fromRGB(node.BackgroundColor3[1], node.BackgroundColor3[2], node.BackgroundColor3[3]) end
        if node.BackgroundTransparency ~= nil then target.BackgroundTransparency = node.BackgroundTransparency end
        if node.ZIndex ~= nil then target.ZIndex = node.ZIndex end
        if node.ClipsDescendants ~= nil then target.ClipsDescendants = node.ClipsDescendants end
    end

    if target:IsA("TextLabel") or target:IsA("TextButton") or target:IsA("TextBox") then
        if node.Text ~= nil then target.Text = node.Text end
        if node.TextColor3 then target.TextColor3 = Color3.fromRGB(node.TextColor3[1], node.TextColor3[2], node.TextColor3[3]) end
        if node.TextSize ~= nil then target.TextSize = node.TextSize end
        if node.Font and Enum.Font[node.Font] then target.Font = Enum.Font[node.Font] end
        if node.TextScaled ~= nil then target.TextScaled = node.TextScaled end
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

    -- Recurse children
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
            elseif existing:IsA("BloomEffect") then
                if eff.Intensity ~= nil then existing.Intensity = eff.Intensity end
                if eff.Size ~= nil then existing.Size = eff.Size end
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

local function resolveOrCreateInstance(pathArray, className, runContext)
    if #pathArray == 0 then return nil end

    local current = nil
    local rootName = pathArray[1]

    if rootName == "Workspace" then current = Workspace
    elseif rootName == "ReplicatedStorage" then current = game:GetService("ReplicatedStorage")
    elseif rootName == "ServerScriptService" then current = game:GetService("ServerScriptService")
    elseif rootName == "ServerStorage" then current = game:GetService("ServerStorage")
    elseif rootName == "StarterGui" then current = StarterGui
    elseif rootName == "StarterPack" then current = game:GetService("StarterPack")
    elseif rootName == "Lighting" then current = Lighting
    elseif rootName == "StarterPlayer" then
        local sub = pathArray[2]
        if sub and game:GetService("StarterPlayer"):FindFirstChild(sub) then
            current = game:GetService("StarterPlayer")[sub]
            local newPath = {}
            for i = 3, #pathArray do table.insert(newPath, pathArray[i]) end
            pathArray = newPath
        else
            current = game:GetService("StarterPlayer")
            local newPath = {}
            for i = 2, #pathArray do table.insert(newPath, pathArray[i]) end
            pathArray = newPath
        end
    else
        current = Workspace:FindFirstChild(rootName)
    end

    if not current then return nil end

    for i = 2, #pathArray - 1 do
        local segment = pathArray[i]
        local child = current:FindFirstChild(segment)
        if not child then
            child = Instance.new("Folder")
            child.Name = segment
            child.Parent = current
        end
        current = child
    end

    local targetName = pathArray[#pathArray]
    local target = current:FindFirstChild(targetName)
    if not target then
        local newInst = Instance.new(className or "Script")
        newInst.Name = targetName
        if newInst:IsA("Script") and runContext and runContext ~= "Legacy" then
            pcall(function() newInst.RunContext = Enum.RunContext[runContext] end)
        end
        newInst.Parent = current
        target = newInst
    end

    return target
end

local function findInstanceByPath(pathArray)
    if not pathArray or #pathArray == 0 then return nil end

    local rootName = pathArray[1]
    local current = nil

    if rootName == "Workspace" then current = Workspace
    elseif rootName == "ReplicatedStorage" then current = game:GetService("ReplicatedStorage")
    elseif rootName == "ServerScriptService" then current = game:GetService("ServerScriptService")
    elseif rootName == "ServerStorage" then current = game:GetService("ServerStorage")
    elseif rootName == "StarterGui" then current = StarterGui
    elseif rootName == "StarterPack" then current = game:GetService("StarterPack")
    elseif rootName == "Lighting" then current = Lighting
    elseif rootName == "StarterPlayer" then
        current = game:GetService("StarterPlayer")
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

local function getInstancePath(inst)
    local segments = {}
    local curr = inst
    while curr and curr ~= game do
        table.insert(segments, 1, curr.Name)
        curr = curr.Parent
    end
    return segments
end

-- Studio -> IDE Realtime Listeners
local trackedSources = {}
local trackedInstances = {}
local instancePaths = {}
setmetatable(instancePaths, { __mode = "k" })

local function shouldTrack(inst)
    return inst:IsA("LuaSourceContainer") or inst:IsA("ScreenGui") or inst:IsA("Model") or inst:IsA("Folder")
end

local function hookScript(s)
    if not s:IsA("LuaSourceContainer") then return end
    if trackedSources[s] then return end
    trackedSources[s] = true

    s:GetPropertyChangedSignal("Source"):Connect(function()
        if not RunService:IsEdit() then return end
        if isSyncing or not isConnected or not liveSyncEnabled then return end
        task.wait(0.3)
        if not RunService:IsEdit() then return end
        if isSyncing or not isConnected then return end
        local path = getInstancePath(s)
        if #path > 1 then
            instancePaths[s] = path
            local runCtx = s:IsA("Script") and tostring(s.RunContext) or nil
            if runCtx == "Enum.RunContext.Server" then runCtx = "Server"
            elseif runCtx == "Enum.RunContext.Client" then runCtx = "Client"
            elseif runCtx == "Enum.RunContext.Plugin" then runCtx = "Plugin"
            else runCtx = "Legacy" end

            apiRequest("/api/update-script", "POST", {
                placeId = game.PlaceId,
                path = path,
                className = s.ClassName,
                runContext = runCtx,
                source = s.Source
            })
            print("[BloxSync] Synced script edit to IDE: " .. table.concat(path, "."))
        end
    end)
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
        if not RunService:IsEdit() then return end
        if isSyncing or not isConnected or not liveSyncEnabled then return end

        local oldPath = instancePaths[inst]
        task.wait(0.25)
        if not RunService:IsEdit() then return end
        if not inst.Parent then return end
        if isSyncing or not isConnected or not liveSyncEnabled then return end

        local newPath = getInstancePath(inst)
        if oldPath and #oldPath > 1 and #newPath > 1 and oldPath[#oldPath] ~= newPath[#newPath] then
            instancePaths[inst] = newPath
            for _, desc in ipairs(inst:GetDescendants()) do
                if shouldTrack(desc) then
                    instancePaths[desc] = getInstancePath(desc)
                end
            end

            apiRequest("/api/rename-instance", "POST", {
                placeId = game.PlaceId,
                oldPath = oldPath,
                newPath = newPath,
                className = inst.ClassName
            })
            print("[BloxSync] Renamed in IDE: " .. table.concat(oldPath, ".") .. " -> " .. table.concat(newPath, "."))
            ui.logLabel.Text = "Renamed: " .. tostring(newPath[#newPath])
        else
            instancePaths[inst] = newPath
        end
    end)

    -- 2. Hook Ancestry change (Move/Reparent in Studio)
    inst.AncestryChanged:Connect(function(_, parent)
        if not RunService:IsEdit() then return end
        if parent == nil then return end
        if isSyncing or not isConnected or not liveSyncEnabled then return end

        local oldPath = instancePaths[inst]
        task.wait(0.25)
        if not RunService:IsEdit() then return end
        if not inst.Parent then return end
        if isSyncing or not isConnected or not liveSyncEnabled then return end

        local newPath = getInstancePath(inst)
        if oldPath and #oldPath > 1 and #newPath > 1 and table.concat(oldPath, "/") ~= table.concat(newPath, "/") then
            instancePaths[inst] = newPath
            for _, desc in ipairs(inst:GetDescendants()) do
                if shouldTrack(desc) then
                    instancePaths[desc] = getInstancePath(desc)
                end
            end

            apiRequest("/api/rename-instance", "POST", {
                placeId = game.PlaceId,
                oldPath = oldPath,
                newPath = newPath,
                className = inst.ClassName
            })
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
        if not RunService:IsEdit() then return end
        trackInstance(inst)

        if inst:IsA("LuaSourceContainer") then
            if not isSyncing and isConnected and liveSyncEnabled then
                task.wait(0.3)
                if not RunService:IsEdit() then return end
                if isSyncing or not isConnected or not liveSyncEnabled then return end
                if inst.Parent then
                    local path = getInstancePath(inst)
                    if #path > 1 then
                        apiRequest("/api/update-script", "POST", {
                            placeId = game.PlaceId,
                            path = path,
                            className = inst.ClassName,
                            source = inst.Source
                        })
                        print("[BloxSync] Added new script to IDE: " .. table.concat(path, "."))
                    end
                end
            end
        end
    end)

    container.DescendantRemoving:Connect(function(inst)
        if not RunService:IsEdit() then return end
        if isSyncing or not isConnected or not liveSyncEnabled then return end
        if not shouldTrack(inst) then return end

        -- Fetch the cached path stored before removal, with fallback
        local path = instancePaths[inst]
        if not path or #path <= 1 then
            path = getInstancePath(inst)
        end
        local className = inst.ClassName

        task.defer(function()
            if not RunService:IsEdit() then return end
            -- Confirm the instance was truly deleted from the DataModel (Parent == nil)
            if inst.Parent == nil and path and #path > 1 then
                instancePaths[inst] = nil
                apiRequest("/api/delete-instance", "POST", {
                    placeId = game.PlaceId,
                    path = path,
                    className = className
                })
                print("[BloxSync] Deleted in IDE: " .. table.concat(path, "."))
                ui.logLabel.Text = "Deleted: " .. tostring(path[#path])
            end
        end)
    end)

    for _, desc in ipairs(container:GetDescendants()) do
        trackInstance(desc)
    end
end

local function initStudioListeners()
    local services = {
        Workspace,
        game:GetService("ReplicatedStorage"),
        game:GetService("ServerScriptService"),
        game:GetService("ServerStorage"),
        StarterGui,
        game:GetService("StarterPack"),
        game:GetService("StarterPlayer")
    }

    for _, svc in ipairs(services) do
        pcall(function() hookContainer(svc) end)
    end
end

-- Long Poll Loop
local function startLiveSyncLoop()
    task.spawn(function()
        while true do
            if not RunService:IsEdit() then
                -- Studio is running in Play mode: pause polling and importing IDE changes
                task.wait(1)
                continue
            end

            if isConnected and liveSyncEnabled then
                local success, result = apiRequest("/api/poll-changes?timeout=" .. tostring(POLL_TIMEOUT), "GET")
                if success and result and result.events and #result.events > 0 then
                    -- Re-check IsEdit before applying in case Studio entered play mode while waiting for poll response
                    while not RunService:IsEdit() do
                        task.wait(1)
                    end

                    for _, ev in ipairs(result.events) do
                        if ev.type == "update" and ev.path and ev.source then
                            isSyncing = true
                            local inst = resolveOrCreateInstance(ev.path, ev.className, ev.runContext)
                            if inst and inst:IsA("LuaSourceContainer") then
                                inst.Source = ev.source
                                print("[BloxSync] Updated script: " .. table.concat(ev.path, "."))
                                ui.logLabel.Text = "Updated: " .. tostring(ev.path[#ev.path])
                            end
                            task.defer(function() isSyncing = false end)
                        elseif ev.type == "delete" and ev.path then
                            local inst = findInstanceByPath(ev.path)
                            if inst then
                                isSyncing = true
                                pcall(function() inst:Destroy() end)
                                task.defer(function() isSyncing = false end)
                                print("[BloxSync] Deleted in Studio from IDE: " .. table.concat(ev.path, "."))
                                ui.logLabel.Text = "Deleted: " .. tostring(ev.path[#ev.path])
                            end
                        elseif ev.type == "gui_update" and ev.guiTree then
                            isSyncing = true
                            applyGuiTree(StarterGui, ev.guiTree)
                            task.defer(function() isSyncing = false end)
                            print("[BloxSync] Updated GUI: " .. tostring(ev.guiTree.Name))
                            ui.logLabel.Text = "Updated GUI: " .. tostring(ev.guiTree.Name)
                        elseif ev.type == "lighting_update" and ev.lightingData then
                            isSyncing = true
                            applyLightingUpdate(ev.lightingData)
                            task.defer(function() isSyncing = false end)
                            ui.logLabel.Text = "Updated Lighting"
                        elseif ev.type == "game_settings_update" and ev.settingsData then
                            isSyncing = true
                            applyWorldSettings(ev.settingsData)
                            task.defer(function() isSyncing = false end)
                            ui.logLabel.Text = "Updated Game Settings"
                        end
                    end
                end
            end
            task.wait(1)
        end
    end)
end

local function pullFromIDEToStudio()
    if not RunService:IsEdit() then
        warn("[BloxSync] Cannot pull files while Studio is in Play/Simulation mode.")
        ui.logLabel.Text = "Paused: In Play Mode"
        return
    end
    if isSyncing then return end
    isSyncing = true
    ui.logLabel.Text = "Pulling files from IDE..."

    local success, result = apiRequest("/api/export", "GET")
    if success and result and result.scripts then
        local count = 0
        for _, s in ipairs(result.scripts) do
            local inst = resolveOrCreateInstance(s.path, s.className, s.runContext)
            if inst and inst:IsA("LuaSourceContainer") then
                inst.Source = s.source
                count = count + 1
            end
        end
        ui.logLabel.Text = "Pulled " .. tostring(count) .. " scripts from IDE."
        print("[BloxSync] Pulled " .. tostring(count) .. " scripts from IDE.")
    else
        ui.logLabel.Text = "Pull failed."
    end
    isSyncing = false
end

-- Handshake
local function performHandshake()
    local meta = getPlaceMetadata()
    if meta and meta.placeName then
        ui.mapTitle.Text = "Map: " .. tostring(meta.placeName)
    end
    if meta and meta.placeId then
        ui.mapPlaceId.Text = "Place ID: " .. tostring(meta.placeId)
    end

    local success, result = apiRequest("/api/handshake", "POST", meta)
    if success and result and result.status == "connected" then
        activeMapInfo = result.map
        if result.settings then serverSettings = result.settings end
        updateUIStatus(true, "Folder: maps/" .. tostring(result.folderPath), "Connected to BloxSync!")
        if autoFetchOnStart and result.autoFetch and RunService:IsEdit() then
            task.defer(function() fetchAllToIDE("auto_fetch_on_startup") end)
        end
        return true
    else
        updateUIStatus(false, "Waiting for BloxSync...", "Connecting...")
        return false
    end
end

ui.fetchBtn.MouseButton1Click:Connect(function() fetchAllToIDE("manual_fetch") end)
ui.pullBtn.MouseButton1Click:Connect(pullFromIDEToStudio)
ui.reconnectBtn.MouseButton1Click:Connect(function() performHandshake() end)

-- Simulation Mode Monitor (Seamlessly pause on Play / resume on Stop)
local wasEditMode = RunService:IsEdit()
RunService.Heartbeat:Connect(function()
    local isEdit = RunService:IsEdit()
    if isEdit ~= wasEditMode then
        wasEditMode = isEdit
        if not isEdit then
            print("[BloxSync] ⏸ Play mode active — synchronization paused until simulation stops.")
            ui.statusBadge.Text = "⏸ In Play Mode"
            ui.statusBadge.TextColor3 = Color3.fromRGB(240, 180, 50)
            ui.logLabel.Text = "Simulation active (sync paused)"
        else
            print("[BloxSync] ▶ Edit mode resumed — synchronization resumed seamlessly.")
            ui.statusBadge.Text = isConnected and "Connected" or "Disconnected"
            ui.statusBadge.TextColor3 = isConnected and Color3.fromRGB(80, 220, 100) or Color3.fromRGB(240, 80, 80)
            ui.logLabel.Text = "Edit mode resumed"
        end
    end
end)

task.defer(function()
    task.wait(0.5)
    performHandshake()
    startLiveSyncLoop()
    initStudioListeners()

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
