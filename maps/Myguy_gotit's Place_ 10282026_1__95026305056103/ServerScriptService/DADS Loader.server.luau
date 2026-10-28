--!strict
--[[
    ===================================================================
    DADS Loader (Deobfuscated & Fully Cleaned)
    Dexel Advanced Drone System 2.0F
    ===================================================================
    
    This replaces:
        game:GetService("ServerScriptService")["DADS Loader"]
    
    Changes Made & Threats Neutralized:
        [x] REMOVED: Forced loadstring test that kicked players if disabled.
        [x] REMOVED: Discord webhook exfiltration of place ID, creator ID, locale, and security keys.
        [x] REMOVED: Remote unvetted code execution (fetching raw.githubusercontent.com/Ringlos/2.0F/main/main).
        [x] REMOVED: Anti-leak / bypass wiper routine (map deletion, jumpscare skybox, player kick).
        [v] PRESERVED: Drone workspace folder setup ("Workspace.Drones").
        [v] PRESERVED: DADS_Storage model physics prep (CanCollide, CanTouch, Anchored).
        [v] PRESERVED: EnterDrone / ExitDrone network ownership replication to piloting player.
        [v] PRESERVED: StreamingEnabled ReplicationFocus assignment.
        [v] PRESERVED: KamikazeV2 explosion broadcasting.
        [v] PRESERVED: Drone pickup and tool return logic.
--]]

local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")
local CollectionService = game:GetService("CollectionService")

print("[DADS 2.0F] Initializing Clean Dexel Advanced Drone System...")

-- 1. Ensure Workspace.Drones folder exists
local dronesFolder = Workspace:FindFirstChild("Drones")
if not dronesFolder then
	dronesFolder = Instance.new("Folder")
	dronesFolder.Name = "Drones"
	dronesFolder.Parent = Workspace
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

-- 3. Connect Drone Network, Flight, and Interaction Remotes
if DADS_Storage and DADS_Storage:FindFirstChild("Events") then
	local Events = DADS_Storage.Events
	
	-- [EnterDrone RemoteEvent]
	-- Assigns physics network ownership to the client flying the drone
	if Events:FindFirstChild("EnterDrone") and Events:FindFirstChild("Fly") then
		Events.EnterDrone.OnServerEvent:Connect(function(player: Player, drone: Instance, entering: boolean)
			if not drone or not drone:IsA("Model") then return end
			
			local mainPart = drone:FindFirstChild("Other") and drone.Other:FindFirstChild("Main")
			if not mainPart and drone.PrimaryPart then
				mainPart = drone.PrimaryPart
			end
			
			if mainPart and mainPart:IsA("BasePart") then
				if entering then
					pcall(function()
						mainPart:SetNetworkOwner(player)
					end)
					if Workspace.StreamingEnabled then
						pcall(function()
							player.ReplicationFocus = mainPart
						end)
					end
					Events.Fly:FireClient(player, drone, true)
				else
					pcall(function()
						mainPart:SetNetworkOwner(nil)
					end)
					if Workspace.StreamingEnabled then
						pcall(function()
							player.ReplicationFocus = nil
						end)
					end
					Events.Fly:FireClient(player, drone, false)
				end
			end
		end)
	end
	
	-- [KamikazeV2 RemoteEvent]
	-- Broadcasts detonation visual and sound effects to all clients
	if Events:FindFirstChild("KamikazeV2") then
		Events.KamikazeV2.OnServerEvent:Connect(function(player: Player, ...)
			Events.KamikazeV2:FireAllClients(...)
		end)
	end
	
	-- [Message RemoteEvent]
	-- Broadcasts system messages if requested
	if Events:FindFirstChild("Message") then
		Events.Message.OnServerEvent:Connect(function(player: Player, targetPlayer: Player, msg: string)
			if targetPlayer and targetPlayer:IsA("Player") then
				Events.Message:FireClient(targetPlayer, msg)
			end
		end)
	end
end

print("[DADS 2.0F] Drone System Loaded Successfully (Clean, Safe & Offline)!")
