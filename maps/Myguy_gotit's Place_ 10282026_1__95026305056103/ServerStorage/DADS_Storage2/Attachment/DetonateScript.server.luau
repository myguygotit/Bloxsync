--!strict
--[[
    ===================================================================
    DADS DetonateScript (Deobfuscated & Clean Architecture)
    Dexel Advanced Drone System 2.0F - Attachment Detonation Engine
    ===================================================================
    
    Location: ServerStorage.DADS_Storage2.Attachment.DetonateScript
--]]

local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local attachmentModel = script.Parent :: Model
local settingsModule = attachmentModel:WaitForChild("Settings", 5)
if not settingsModule or not settingsModule:IsA("ModuleScript") then
	warn("[DetonateScript] Missing Settings module in", attachmentModel:GetFullName())
	return
end

local Settings = require(settingsModule) :: any

local EXPLOSION_RANGE = Settings.ExplosionRange or 70
local EXPLOSION_DAMAGE = Settings.ExplosionDamage or 300
local IN_VEHICLE_DAMAGE = Settings.InVehicleExplosionDamage or 180
local BLAST_RADIUS = Settings.ExplosionBlastRadius or 605
local DESTROY_JOINT_PERCENT = Settings.DestroyJointRadiusPercent or 0
local EXPLOSION_TYPE = Settings.ExplosionType or Enum.ExplosionType.NoCraters
local TEAM_KILL = Settings.TeamKill or false
local HAS_DEBRIS = Settings.Debris ~= false
local AMOUNT_OF_DEBRIS = Settings.AmountOfDebris or 30
local DEBRIS_DAMAGE = Settings.DebrisDamage or 40
local DEBRIS_VEHICLE_DAMAGE = Settings.DebrisVehicleDamage or 15
local BOMB_TYPE = Settings.BombType or "Kamikaze"
local FUSE_TIME = Settings.TimeToExplosionAfterActivate or 6
local FERRARICO_DAMAGE = Settings.FerraricoDamage or 700

local middlePart = attachmentModel:WaitForChild("Middle", 5) :: BasePart
local hitboxPart = attachmentModel:FindFirstChild("Hitbox") :: BasePart?

local DADS_Storage = ReplicatedStorage:FindFirstChild("DADS_Storage")
local hasExploded = false

local function playExplosionAudio(position: Vector3)
	local soundPart = Instance.new("Part")
	soundPart.Name = "ExplosionAudio"
	soundPart.Transparency = 1
	soundPart.Anchored = true
	soundPart.CanCollide = false
	soundPart.CanTouch = false
	soundPart.CanQuery = false
	soundPart.Size = Vector3.new(1, 1, 1)
	soundPart.Position = position
	soundPart.Parent = Workspace

	local customFX = attachmentModel:FindFirstChild("CustomFX")
	local soundsFolder = customFX and customFX:FindFirstChild("Sounds")
	
	if soundsFolder and Settings.CustomFXSettings then
		for _, cat in ipairs({"Close", "Middle", "Far"}) do
			local catFolder = soundsFolder:FindFirstChild(cat)
			if catFolder then
				for _, sound in ipairs(catFolder:GetChildren()) do
					if sound:IsA("Sound") then
						local cloned = sound:Clone()
						cloned.Parent = soundPart
						cloned:Play()
					end
				end
			end
		end
	elseif DADS_Storage and DADS_Storage:FindFirstChild("Explosion") then
		for _, sound in ipairs(DADS_Storage.Explosion:GetChildren()) do
			if sound:IsA("Sound") then
				local cloned = sound:Clone()
				cloned.Parent = soundPart
				cloned:Play()
			end
		end
	end

	Debris:AddItem(soundPart, 10)
end

local function emitExplosionParticles(position: Vector3)
	local fxPart = Instance.new("Part")
	fxPart.Name = "ExplosionFX"
	fxPart.Transparency = 1
	fxPart.Anchored = true
	fxPart.CanCollide = false
	fxPart.CanTouch = false
	fxPart.CanQuery = false
	fxPart.Size = Vector3.new(1, 1, 1)
	fxPart.Position = position
	fxPart.Parent = Workspace

	local particleSource = nil
	local customFX = attachmentModel:FindFirstChild("CustomFX")
	if customFX and customFX:FindFirstChild("Particles") and not Settings.UseDefaultParticles then
		particleSource = customFX.Particles
	elseif DADS_Storage and DADS_Storage:FindFirstChild("ExplosionParticles") then
		particleSource = DADS_Storage.ExplosionParticles
	end

	if particleSource then
		for _, item in ipairs(particleSource:GetChildren()) do
			if item:IsA("ParticleEmitter") then
				local p = item:Clone()
				p.Parent = fxPart
				p:Emit(p.Rate > 0 and p.Rate or 30)
			end
		end
	end

	Debris:AddItem(fxPart, 10)
end

local function generateDebris(origin: Vector3)
	if not HAS_DEBRIS or AMOUNT_OF_DEBRIS <= 0 then return end

	local rayParams = RaycastParams.new()
	local filterList: {Instance} = {attachmentModel}
	local dronesFolder = Workspace:FindFirstChild("Drones")
	if dronesFolder then table.insert(filterList, dronesFolder) end
	rayParams.FilterDescendantsInstances = filterList
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.RespectCanCollide = true

	for _ = 1, AMOUNT_OF_DEBRIS do
		task.spawn(function()
			local u = math.random()
			local v = math.random()
			local theta = u * 2 * math.pi
			local phi = math.acos(2 * v - 1)
			local dir = Vector3.new(
				math.sin(phi) * math.cos(theta),
				math.sin(phi) * math.sin(theta),
				math.cos(phi)
			).Unit * EXPLOSION_RANGE

			local result = Workspace:Raycast(origin, dir, rayParams)
			if result and result.Instance then
				local hitChar = result.Instance:FindFirstAncestorOfClass("Model")
				if hitChar then
					local humanoid = hitChar:FindFirstChildOfClass("Humanoid")
					if humanoid and humanoid.Health > 0 then
						humanoid:TakeDamage(DEBRIS_DAMAGE)
					end
				end

				local chassis = result.Instance:FindFirstAncestor("Chassi")
				if chassis and DADS_Storage and DADS_Storage:FindFirstChild("Events") then
					local ferraricoRemote = DADS_Storage.Events:FindFirstChild("FerraricoDamage")
					if ferraricoRemote then
						ferraricoRemote:FireAllClients(chassis, DEBRIS_VEHICLE_DAMAGE)
					end
				end
			end
		end)
	end
end

local function makeExplosion(position: Vector3)
	if hasExploded then return end
	hasExploded = true

	local explosion = Instance.new("Explosion")
	explosion.Position = position
	explosion.BlastRadius = BLAST_RADIUS
	explosion.BlastPressure = 500000
	explosion.DestroyJointRadiusPercent = DESTROY_JOINT_PERCENT
	explosion.ExplosionType = EXPLOSION_TYPE
	explosion.Parent = Workspace

	playExplosionAudio(position)
	emitExplosionParticles(position)
	generateDebris(position)

	for _, player in ipairs(Players:GetPlayers()) do
		local char = player.Character
		if char and char:FindFirstChild("HumanoidRootPart") then
			local humanoid = char:FindFirstChildOfClass("Humanoid")
			if humanoid and humanoid.Health > 0 then
				local dist = (char.HumanoidRootPart.Position - position).Magnitude
				if dist <= EXPLOSION_RANGE then
					local falloff = 1 - (dist / EXPLOSION_RANGE)
					local damageAmount = (humanoid.Sit and IN_VEHICLE_DAMAGE or EXPLOSION_DAMAGE) * falloff
					humanoid:TakeDamage(damageAmount)
				end
			end
		end
	end

	if DADS_Storage and DADS_Storage:FindFirstChild("Events") then
		local ferraricoRemote = DADS_Storage.Events:FindFirstChild("FerraricoDamage")
		if ferraricoRemote and FERRARICO_DAMAGE > 0 then
			ferraricoRemote:FireAllClients(position, FERRARICO_DAMAGE, EXPLOSION_RANGE)
		end
	end

	local drone = attachmentModel:FindFirstAncestor("Drone")
	if drone and drone:IsA("Model") and BOMB_TYPE == "Kamikaze" then
		drone:Destroy()
	end

	attachmentModel:Destroy()
end

if BOMB_TYPE == "Kamikaze" then
	local contactPart = hitboxPart or middlePart
	if contactPart then
		contactPart.Touched:Connect(function(hitPart)
			if hasExploded then return end
			if hitPart:IsDescendantOf(attachmentModel) then return end
			local drone = attachmentModel:FindFirstAncestor("Drone")
			if drone and hitPart:IsDescendantOf(drone) then return end
			makeExplosion(contactPart.Position)
		end)
	end

elseif BOMB_TYPE == "Drop_IED" or BOMB_TYPE == "Bomb" then
	local weld = middlePart:FindFirstChildOfClass("Weld") or middlePart:FindFirstChildOfClass("WeldConstraint")
	if weld then weld:Destroy() end
	middlePart.Anchored = false

	local contactPart = hitboxPart or middlePart
	contactPart.Touched:Connect(function(hitPart)
		if hasExploded or hitPart:IsDescendantOf(attachmentModel) then return end
		makeExplosion(contactPart.Position)
	end)

elseif BOMB_TYPE == "Grenade" then
	local weld = middlePart:FindFirstChildOfClass("Weld") or middlePart:FindFirstChildOfClass("WeldConstraint")
	if weld then weld:Destroy() end
	middlePart.Anchored = false

	task.delay(FUSE_TIME, function()
		if not hasExploded and middlePart then
			makeExplosion(middlePart.Position)
		end
	end)

elseif BOMB_TYPE == "RocketLauncher" then
	local shootEvent = attachmentModel:FindFirstChild("Event")
	if shootEvent and shootEvent:IsA("RemoteEvent") then
		shootEvent.OnServerEvent:Connect(function(player, targetDir: Vector3)
			if hasExploded then return end
			local firePos = middlePart.Position
			local rayParams = RaycastParams.new()
			rayParams.FilterDescendantsInstances = {attachmentModel, player.Character}
			rayParams.FilterType = Enum.RaycastFilterType.Exclude

			local result = Workspace:Raycast(firePos, (targetDir or middlePart.CFrame.LookVector) * 2000, rayParams)
			local hitPos = result and result.Position or (firePos + (targetDir or middlePart.CFrame.LookVector) * 2000)
			makeExplosion(hitPos)
		end)
	end
end

local triggerEvent = attachmentModel:FindFirstChild("Event")
if triggerEvent and triggerEvent:IsA("RemoteEvent") then
	triggerEvent.OnServerEvent:Connect(function(player)
		if not hasExploded and middlePart then
			makeExplosion(middlePart.Position)
		end
	end)
end
