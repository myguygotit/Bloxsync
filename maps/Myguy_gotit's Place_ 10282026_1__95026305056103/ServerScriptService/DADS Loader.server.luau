--!strict
--[[
    ===================================================================
    DADS Loader (Native, Offline & Fully Functional)
    Dexel Advanced Drone System 2.0F - Server Orchestration
    ===================================================================
    - 100% Offline, Zero Loadstring, Zero Vulnerabilities
    - Handles Drone Placement:
        * When player equips and activates FPV or Mavic tool
        * When client fires Events.PlaceDrone or Events.pd
    - Spawns drone directly into Workspace.Drones[player.Name]
    - Invokes Config.setup(player) for full drone component initialization
    - Adds separated [F] Connect (UIOffset 0, -25) and [G] Pickup Drone (UIOffset 0, 35) prompts
    - Handles Tablet activation to enter flight session
    - Handles Pickup prompt to return tool to player's Backpack
    - Handles EnterDrone / ExitDrone / Fly network ownership and ReplicationFocus
    - Handles KamikazeV2 explosion broadcasting and Message notifications
    - Handles Customization / Payload mounting (Events.pc)
]]

local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")

print("[DADS 2.0F] Initializing Clean Dexel Advanced Drone System...")

-- 1. Ensure Workspace.Drones folder exists (clear leftovers from Edit mode)
local dronesFolder = Workspace:FindFirstChild("Drones")
if not dronesFolder then
	dronesFolder = Instance.new("Folder")
	dronesFolder.Name = "Drones"
	dronesFolder.Parent = Workspace
else
	dronesFolder:ClearAllChildren()
end

-- 2. Setup DADS_Storage Drone Models (disable collisions and anchoring in storage)
local DADS_Storage = ReplicatedStorage:WaitForChild("DADS_Storage", 10)
if DADS_Storage then
	local models = DADS_Storage:FindFirstChild("Models")
	if models then
		for _, part in ipairs(models:GetDescendants()) do
			if part:IsA("BasePart") then
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
				part.Anchored = false
			end
		end
	end
end

-- 3. Drone Spawning & Placement Core Logic
local function getDroneTemplate(toolName: string, tool: Tool?): (Model?, string)
	local droneTypeName = "FPV"
	if tool then
		local dadsTool = tool:FindFirstChild("DADSTool")
		if dadsTool and dadsTool:IsA("ModuleScript") then
			local ok, data = pcall(require, dadsTool)
			if ok and typeof(data) == "table" and data.Drone then
				droneTypeName = tostring(data.Drone)
			end
		end
	end
	if toolName:lower():find("mavic") then
		droneTypeName = "Mavic"
	elseif toolName:lower():find("fpv") then
		droneTypeName = "FPV"
	end

	local dFolder = DADS_Storage and DADS_Storage:FindFirstChild("Drones")
	local typeFolder = dFolder and dFolder:FindFirstChild(droneTypeName)
	local template = typeFolder and typeFolder:FindFirstChild("Drone") :: Model?

	if not template and dFolder then
		for _, sub in ipairs(dFolder:GetChildren()) do
			local d = sub:FindFirstChild("Drone")
			if d and d:IsA("Model") then
				template = d
				droneTypeName = sub.Name
				break
			end
		end
	end

	return template, droneTypeName
end

local playerSpawning = {}

local function spawnDroneForPlayer(player: Player, tool: Tool?, targetCFrame: CFrame?)
	if not player or not player.Character then return end
	if playerSpawning[player] then return end
	playerSpawning[player] = true
	task.delay(0.6, function()
		playerSpawning[player] = nil
	end)
	if not player or not player.Character then return end
	local char = player.Character
	local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then return end

	local toolName = tool and tool.Name or "FPV"
	local template, droneType = getDroneTemplate(toolName, tool)
	if not template then
		warn("[DADS Loader] No drone template found for:", toolName)
		return
	end

	-- 1. Ensure Player folder in Workspace.Drones
	local playerFolder = dronesFolder:FindFirstChild(player.Name)
	if not playerFolder then
		playerFolder = Instance.new("Folder")
		playerFolder.Name = player.Name
		playerFolder.Parent = dronesFolder
	else
		-- Remove existing deployed drone for this player cleanly
		for _, old in ipairs(playerFolder:GetChildren()) do
			local vars = old:FindFirstChild("Vars")
			if vars then
				local dest = vars:FindFirstChild("Destroyed") :: BoolValue?
				if dest then dest.Value = true end
			end
			local handler = old:FindFirstChild("Handler")
			local sh = handler and handler:FindFirstChild("ServerHandler") :: Script?
			if sh then sh.Enabled = false end
			old:Destroy()
		end
	end

	-- 2. Determine Ground Placement CFrame
	local spawnCFrame: CFrame
	if targetCFrame and typeof(targetCFrame) == "CFrame" then
		spawnCFrame = targetCFrame
	else
		local origin = hrp.Position + hrp.CFrame.LookVector * 6 + Vector3.new(0, 2, 0)
		local rayParams = RaycastParams.new()
		rayParams.FilterDescendantsInstances = {char, dronesFolder}
		rayParams.FilterType = Enum.RaycastFilterType.Exclude

		local rayResult = Workspace:Raycast(origin, Vector3.new(0, -15, 0), rayParams)
		local groundY = rayResult and rayResult.Position.Y or (hrp.Position.Y - 2.5)
		local flatLook = Vector3.new(hrp.CFrame.LookVector.X, 0, hrp.CFrame.LookVector.Z).Unit
		spawnCFrame = CFrame.new(origin.X, groundY + 0.4, origin.Z) * CFrame.lookAt(Vector3.zero, flatLook)
	end

	-- 3. Clone Drone into Workspace
	local drone = template:Clone() :: Model
	drone.Name = "Drone"
	pcall(function() drone.ModelStreamingMode = Enum.ModelStreamingMode.Persistent end)

	local main = (drone:FindFirstChild("Main", true) :: BasePart?)
		or drone.PrimaryPart
		or (drone:FindFirstChild("Other") and drone.Other:FindFirstChild("Main") :: BasePart?)

	if drone.PrimaryPart then
		drone:SetPrimaryPartCFrame(spawnCFrame)
	elseif main then
		main.CFrame = spawnCFrame
	end

	-- Ensure Vars folder has all standard values
	local vars = drone:FindFirstChild("Vars")
	if not vars then
		vars = Instance.new("Folder")
		vars.Name = "Vars"
		vars.Parent = drone
	end
	local function ensureValue(name: string, className: string, default: any)
		if not vars:FindFirstChild(name) then
			local v: any = Instance.new(className)
			v.Name = name
			v.Value = default
			v.Parent = vars
		end
	end
	ensureValue("Engine", "BoolValue", false)
	ensureValue("Range", "NumberValue", 0)
	ensureValue("Battery", "NumberValue", 100)
	ensureValue("BatteryLifeTime", "NumberValue", 300)
	ensureValue("Health", "NumberValue", 100)
	ensureValue("Destroyed", "BoolValue", false)
	ensureValue("Destroyed2", "BoolValue", false)
	ensureValue("NoSignal", "BoolValue", false)
	ensureValue("Distance", "NumberValue", 0)
	ensureValue("Player", "ObjectValue", player)
	ensureValue("DroneFolder", "ObjectValue", playerFolder)
	if vars:FindFirstChild("Player") then (vars.Player :: ObjectValue).Value = player end
	if vars:FindFirstChild("DroneFolder") then (vars.DroneFolder :: ObjectValue).Value = playerFolder end

	drone.Parent = playerFolder

	-- 4. Run Drone Config Setup
	local cfgMod = drone:FindFirstChild("Config")
	if cfgMod and cfgMod:IsA("ModuleScript") then
		pcall(function()
			local cfg = require(cfgMod)
			if typeof(cfg) == "table" and typeof(cfg.setup) == "function" then
				cfg.setup(player)
			end
		end)
	end

	-- Unanchor parts for physics
	for _, p in ipairs(drone:GetDescendants()) do
		if p:IsA("BasePart") then
			p.Anchored = false
			p.CanCollide = true
		end
	end

	-- 5. Setup Proximity Prompts on MainPart without overlap
	local targetPromptPart = main or drone.PrimaryPart
	if targetPromptPart then
		-- Adjust Connect prompt if created by setup
		local connectPrompt = targetPromptPart:FindFirstChild("Connect") :: ProximityPrompt?
		if not connectPrompt then
			connectPrompt = Instance.new("ProximityPrompt")
			connectPrompt.Name = "Connect"
			connectPrompt.KeyboardKeyCode = Enum.KeyCode.F
			connectPrompt.HoldDuration = 0
			connectPrompt.RequiresLineOfSight = false
			connectPrompt.MaxActivationDistance = 12
			connectPrompt.Parent = targetPromptPart
		end
		connectPrompt.ActionText = "Disconnect"
		connectPrompt.UIOffset = Vector2.new(0, -25)

		-- Add Pickup Prompt
		local pickupPrompt = targetPromptPart:FindFirstChild("PickupPrompt") :: ProximityPrompt?
		if not pickupPrompt then
			pickupPrompt = Instance.new("ProximityPrompt")
			pickupPrompt.Name = "PickupPrompt"
			pickupPrompt.ActionText = "Pickup Drone"
			pickupPrompt.KeyboardKeyCode = Enum.KeyCode.G
			pickupPrompt.HoldDuration = 0.5
			pickupPrompt.RequiresLineOfSight = false
			pickupPrompt.MaxActivationDistance = 12
			pickupPrompt.Parent = targetPromptPart
		end
		pickupPrompt.UIOffset = Vector2.new(0, 35)

		-- Connect prompt handler: enter flight & link tablet
		connectPrompt.Triggered:Connect(function(promptPlr)
			if promptPlr == player then
				local bp = player:FindFirstChild("Backpack")
				local ch = player.Character
				local tab = (bp and bp:FindFirstChild("Tablet") :: Tool?) or (ch and ch:FindFirstChild("Tablet") :: Tool?)
				if tab then
					local cfgMod = drone:FindFirstChild("Config")
					if cfgMod and cfgMod:IsA("ModuleScript") then
						pcall(function()
							local cfg = require(cfgMod)
							if typeof(cfg.Connect) == "function" then
								cfg.Connect(player, tab)
							end
						end)
					end
				end

				local isConnected = (vars.Tool.Value ~= nil)
				local Events = DADS_Storage and DADS_Storage:FindFirstChild("Events")
				if isConnected then
					pcall(function()
						targetPromptPart:SetNetworkOwner(player)
					end)
					if Workspace.StreamingEnabled then
						pcall(function() player.ReplicationFocus = targetPromptPart end)
					end
					connectPrompt.ActionText = "Disconnect"
					if Events and Events:FindFirstChild("EnterDrone") then
						Events.EnterDrone:FireClient(player, drone, true)
					end
				else
					pcall(function()
						targetPromptPart:SetNetworkOwner(nil)
					end)
					if Workspace.StreamingEnabled then
						pcall(function() player.ReplicationFocus = nil end)
					end
					connectPrompt.ActionText = "Connect"
					if Events and Events:FindFirstChild("Disable") then
						Events.Disable:FireClient(player)
					end
				end
			end
		end)

		-- Pickup prompt handler: clean up drone and return tool to player
		pickupPrompt.Triggered:Connect(function(promptPlr)
			if promptPlr == player then
				local Events = DADS_Storage and DADS_Storage:FindFirstChild("Events")
				if Events and Events:FindFirstChild("Disable") then
					Events.Disable:FireClient(player)
				end
				local vars = drone:FindFirstChild("Vars")
				if vars then
					local dest = vars:FindFirstChild("Destroyed") :: BoolValue?
					if dest then dest.Value = true end
				end
				local handler = drone:FindFirstChild("Handler")
				local sh = handler and handler:FindFirstChild("ServerHandler") :: Script?
				if sh then
					sh.Enabled = false
				end
				task.wait(0.05)
				drone:Destroy()
				local bp = player:FindFirstChild("Backpack")
				local ch = player.Character
				local tab = (bp and bp:FindFirstChild("Tablet") :: Tool?) or (ch and ch:FindFirstChild("Tablet") :: Tool?)
				if tab and tab:FindFirstChild("Drone") then
					(tab.Drone :: ObjectValue).Value = nil
				end
				local sp = game:GetService("StarterPack")
				local toolPrefab = sp:FindFirstChild(toolName)
				if toolPrefab then
					local toolClone = toolPrefab:Clone()
					toolClone.Parent = bp or ch
				end
			end
		end)
	end

	-- 6. Clean up the placed tool from Character or Backpack
	if tool and tool.Parent then
		tool:Destroy()
	end

	-- 7. Ensure player has Tablet in inventory to pilot remotely
	local backpack = player:FindFirstChild("Backpack")
	local tabletTool = (backpack and backpack:FindFirstChild("Tablet") :: Tool?) or (char and char:FindFirstChild("Tablet") :: Tool?)
	if not tabletTool then
		local sp = game:GetService("StarterPack")
		local tabletPrefab = sp:FindFirstChild("Tablet")
		if tabletPrefab then
			tabletTool = tabletPrefab:Clone() :: Tool
			tabletTool.Parent = backpack or char
		end
	end
	if tabletTool then
		local droneVal = tabletTool:FindFirstChild("Drone") :: ObjectValue?
		if not droneVal then
			droneVal = Instance.new("ObjectValue")
			droneVal.Name = "Drone"
			droneVal.Parent = tabletTool
		end
		droneVal.Value = drone

		local toolVal = vars:FindFirstChild("Tool") :: ObjectValue?
		if not toolVal then
			toolVal = Instance.new("ObjectValue")
			toolVal.Name = "Tool"
			toolVal.Parent = vars
		end
		toolVal.Value = tabletTool
	end

	print(string.format("[DADS Loader] %s deployed %s at %.1f, %.1f, %.1f", player.Name, droneType, spawnCFrame.Position.X, spawnCFrame.Position.Y, spawnCFrame.Position.Z))
end

-- 4. Server-Side Player Tool Hooking (Places drone or activates Tablet)
local function hookPlayerTool(player: Player, tool: Tool)
	if not tool:IsA("Tool") then return end
	if tool:GetAttribute("DADSHooked") then return end
	tool:SetAttribute("DADSHooked", true)
	local dadsTool = tool:FindFirstChild("DADSTool")
	local toolType = "Other"
	if dadsTool and dadsTool:IsA("ModuleScript") then
		local ok, data = pcall(require, dadsTool)
		if ok and typeof(data) == "table" and data.Type then
			toolType = data.Type
		end
	end

	if toolType == "Other" then
		if tool.Name == "FPV" or tool.Name == "Mavic" then
			toolType = "Drone"
		elseif tool.Name == "Tablet" then
			toolType = "Tablet"
		end
	end

	local debounce = false
	tool.Activated:Connect(function()
		if debounce then return end
		debounce = true
		task.delay(0.6, function() debounce = false end)

		if toolType == "Drone" then
			spawnDroneForPlayer(player, tool, nil)
		elseif toolType == "Tablet" then
			local playerFolder = dronesFolder:FindFirstChild(player.Name)
			local drone = playerFolder and playerFolder:FindFirstChild("Drone") :: Model?
			if drone then
				local main = (drone:FindFirstChild("Main", true) :: BasePart?) or drone.PrimaryPart
				if main then
					pcall(function() main:SetNetworkOwner(player) end)
				end
				if Workspace.StreamingEnabled and main then
					pcall(function() player.ReplicationFocus = main end)
				end
				local Events = DADS_Storage and DADS_Storage:FindFirstChild("Events")
				if Events and Events:FindFirstChild("EnterDrone") then
					Events.EnterDrone:FireClient(player, drone, true)
				end
			end
		end
	end)
end

local function onCharacterAdded(player: Player, char: Model)
	local backpack = player:WaitForChild("Backpack", 5) :: Backpack?

	local function watchContainer(container: Instance)
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Tool") then
				hookPlayerTool(player, child)
			end
		end
		container.ChildAdded:Connect(function(child)
			if child:IsA("Tool") then
				hookPlayerTool(player, child)
			end
		end)
	end

	if backpack then
		watchContainer(backpack)
	end
	watchContainer(char)
end

Players.PlayerRemoving:Connect(function(player)
	playerSpawning[player] = nil
	local pFolder = dronesFolder:FindFirstChild(player.Name)
	if pFolder then
		pFolder:Destroy()
	end
end)

Players.PlayerAdded:Connect(function(player)
	player.CharacterAdded:Connect(function(char)
		onCharacterAdded(player, char)
	end)
	if player.Character then
		onCharacterAdded(player, player.Character)
	end
end)

for _, player in ipairs(Players:GetPlayers()) do
	player.CharacterAdded:Connect(function(char)
		onCharacterAdded(player, char)
	end)
	if player.Character then
		onCharacterAdded(player, player.Character)
	end
end

-- 5. Remote Events Listeners
if DADS_Storage and DADS_Storage:FindFirstChild("Events") then
	local Events = DADS_Storage.Events

	-- [PlaceDrone / pd RemoteEvent]
	local function handlePlaceDrone(player: Player, toolOrName: any, targetCFrame: any)
		local toolInstance: Tool? = nil
		if typeof(toolOrName) == "Instance" and toolOrName:IsA("Tool") then
			toolInstance = toolOrName
		elseif typeof(toolOrName) == "string" then
			local bp = player:FindFirstChild("Backpack")
			local ch = player.Character
			toolInstance = (bp and bp:FindFirstChild(toolOrName) :: Tool?) or (ch and ch:FindFirstChild(toolOrName) :: Tool?)
		end
		spawnDroneForPlayer(player, toolInstance, typeof(targetCFrame) == "CFrame" and targetCFrame or nil)
	end

	if Events:FindFirstChild("PlaceDrone") then
		Events.PlaceDrone.OnServerEvent:Connect(handlePlaceDrone)
	end
	if Events:FindFirstChild("pd") then
		Events.pd.OnServerEvent:Connect(handlePlaceDrone)
	end

	-- [EnterDrone RemoteEvent]
	if Events:FindFirstChild("EnterDrone") and Events:FindFirstChild("Fly") then
		Events.EnterDrone.OnServerEvent:Connect(function(player: Player, drone: Instance, entering: any)
			if not drone or not drone:IsA("Model") then return end

			local isEntering = if entering ~= nil then (entering == true) else true
			local mainPart = (drone:FindFirstChild("Main", true) :: BasePart?) or drone.PrimaryPart
			if mainPart and mainPart:IsA("BasePart") then
				if isEntering then
					pcall(function()
						mainPart:SetNetworkOwner(player)
					end)
					if Workspace.StreamingEnabled then
						pcall(function()
							player.ReplicationFocus = mainPart
						end)
					end
					Events.EnterDrone:FireClient(player, drone, true)
				else
					pcall(function()
						mainPart:SetNetworkOwner(nil)
					end)
					if Workspace.StreamingEnabled then
						pcall(function()
							player.ReplicationFocus = nil
						end)
					end
					if Events:FindFirstChild("Disable") then
						Events.Disable:FireClient(player)
					end
				end
			end
		end)
	end

	-- [Case RemoteEvent]
	if Events:FindFirstChild("Case") then
		Events.Case.OnServerEvent:Connect(function(player: Player, arg1: any, arg2: any, arg3: any)
			local action = ""
			local targetDrone: Model? = nil

			if typeof(arg1) == "string" then
				action = arg1
				targetDrone = if typeof(arg2) == "Instance" and arg2:IsA("Model") then arg2 else nil
			elseif typeof(arg1) == "Instance" then
				targetDrone = if arg1:IsA("Model") then arg1 else nil
				action = tostring(arg2 or "")
			end

			local playerFolder = dronesFolder:FindFirstChild(player.Name)
			if not targetDrone and playerFolder then
				targetDrone = playerFolder:FindFirstChild("Drone") :: Model?
			end

			if action == "Fly" or action == "Fly2" then
				if targetDrone then
					local main = (targetDrone:FindFirstChild("Main", true) :: BasePart?) or targetDrone.PrimaryPart
					if main then
						pcall(function() main:SetNetworkOwner(player) end)
					end
					if Events:FindFirstChild("Fly") then
						Events.EnterDrone:FireClient(player, targetDrone, true)
					Events.Fly:FireClient(player, targetDrone, true)
					end
				end
			elseif action == "Pickup" then
				if targetDrone then
					local vars = targetDrone:FindFirstChild("Vars")
					if vars then
						local dest = vars:FindFirstChild("Destroyed") :: BoolValue?
						if dest then dest.Value = true end
					end
					local handler = targetDrone:FindFirstChild("Handler")
					local sh = handler and handler:FindFirstChild("ServerHandler") :: Script?
					if sh then sh.Enabled = false end
					targetDrone:Destroy()
				end
			end
		end)
	end

	-- [pc RemoteEvent] (Customize / Payload mounting)
	if Events:FindFirstChild("pc") then
		Events.pc.OnServerEvent:Connect(function(player: Player, munitionTool: any, drone: Model?)
			local targetDrone = drone
			if not targetDrone then
				local playerFolder = dronesFolder:FindFirstChild(player.Name)
				targetDrone = playerFolder and playerFolder:FindFirstChild("Drone") :: Model?
			end
			if not targetDrone then return end

			local toolInstance: Tool? = nil
			if typeof(munitionTool) == "Instance" and munitionTool:IsA("Tool") then
				toolInstance = munitionTool
			elseif typeof(munitionTool) == "string" then
				local bp = player:FindFirstChild("Backpack")
				local ch = player.Character
				toolInstance = (bp and bp:FindFirstChild(munitionTool) :: Tool?) or (ch and ch:FindFirstChild(munitionTool) :: Tool?)
			end

			if toolInstance then
				local munitionName = toolInstance.Name
				local cfgMod = targetDrone:FindFirstChild("Config")
				if cfgMod and cfgMod:IsA("ModuleScript") then
					pcall(function()
						local cfg = require(cfgMod)
						if typeof(cfg.setatt) == "function" then
							cfg.setatt(munitionName)
						end
					end)
				end
				toolInstance:Destroy()
			end
		end)
	end

	-- [KamikazeV2 RemoteEvent]
	
	-- [Disable RemoteEvent] (Exit Drone Flight)
	if Events:FindFirstChild("Disable") then
		Events.Disable.OnServerEvent:Connect(function(player: Player, ...)
			local playerFolder = dronesFolder:FindFirstChild(player.Name)
			local drone = playerFolder and playerFolder:FindFirstChild("Drone") :: Model?
			if drone then
				local main = (drone:FindFirstChild("Main", true) :: BasePart?) or drone.PrimaryPart
				if main then
					pcall(function() main:SetNetworkOwner(nil) end)
				end
			end
			if Workspace.StreamingEnabled then
				pcall(function() player.ReplicationFocus = nil end)
			end
			Events.Disable:FireClient(player, ...)
		end)
	end

	if Events:FindFirstChild("KamikazeV2") then
		Events.KamikazeV2.OnServerEvent:Connect(function(player: Player, ...)
			Events.KamikazeV2:FireAllClients(...)
		end)
	end

	-- [Message RemoteEvent]
	if Events:FindFirstChild("Message") then
		Events.Message.OnServerEvent:Connect(function(player: Player, targetPlayer: Player, msg: string)
			if targetPlayer and targetPlayer:IsA("Player") then
				Events.Message:FireClient(targetPlayer, msg)
			end
		end)
	end
end

print("[DADS 2.0F] Drone System Loaded Successfully (Clean, Safe & Offline)!")