--!strict
--[[
    ===================================================================
    DADS ServerHandler (Deobfuscated & Clean Architecture)
    Dexel Advanced Drone System 2.0F - Drone Runtime Server Controller
    ===================================================================
    
    Location: ReplicatedStorage.DADS_Storage.Drones.FPV.Drone.Handler.ServerHandler
              (and ReplicatedStorage.DADS_Storage.Drones.Mavic.Drone.Handler.ServerHandler)
              
    Responsibilities:
      - Initializes physical constraints and rotor Motor/HingeConstraints via Config.setup
      - Manages engine state (Vars.Engine): toggles rotor rotation speeds and pitches engine sound
      - Simulates realistic battery consumption while flying and recharging while docked
      - Computes distance to pilot (Head to Drone) and flags NoSignal when out of range
      - Casts downward ray to detect ground proximity and toggle realistic dust effects
      - Monitors high-velocity crashes on CollisionPart and triggers structural damage/destruction
--]]

local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local Drone = script.Parent:FindFirstAncestor("Drone") or script.Parent.Parent :: Model
local ConfigModule = Drone:WaitForChild("Config", 10) :: ModuleScript
local Config = require(ConfigModule) :: any

local Other = Drone:WaitForChild("Other", 10) :: Folder
local MainPart = Other:WaitForChild("Main", 10) :: BasePart
local Vars = Drone:WaitForChild("Vars", 10) :: Folder

local EngineVal = Vars:WaitForChild("Engine", 5) :: BoolValue
local BatteryVal = Vars:WaitForChild("Battery", 5) :: NumberValue
local HealthVal = Vars:WaitForChild("Health", 5) :: NumberValue
local DestroyedVal = Vars:WaitForChild("Destroyed", 5) :: BoolValue
local NoSignalVal = Vars:WaitForChild("NoSignal", 5) :: BoolValue
local DistanceVal = Vars:WaitForChild("Distance", 5) :: NumberValue
local PlayerVal = Vars:WaitForChild("Player", 5) :: ObjectValue
local IsChargingVal = Vars:FindFirstChild("IsCharging") :: BoolValue?

-- Audio reference
local engineSound = MainPart:FindFirstChild("Drone_Engine") :: Sound?

-- Rotor HingeConstraints table
local rotorHinges: {HingeConstraint} = {}
local rotorsFolder = Other:FindFirstChild("Rotors")
if rotorsFolder then
	for _, desc in ipairs(rotorsFolder:GetDescendants()) do
		if desc:IsA("HingeConstraint") then
			table.insert(rotorHinges, desc)
		end
	end
end

-- Ground Dust Effect Setup
local dustRayParams = RaycastParams.new()
dustRayParams.FilterDescendantsInstances = {Drone, Workspace:FindFirstChild("Drones")}
dustRayParams.FilterType = Enum.RaycastFilterType.Exclude

--[[
    1. Engine RPM and Sound Pitch Shift Controller
--]]
local function updateEngineState(active: boolean)
	local targetRPM = active and (Config.MaxSpeed or 90) or 0
	local targetAngularVelocity = active and 100 or 0
	
	-- Rotate rotors
	for _, hinge in ipairs(rotorHinges) do
		hinge.AngularVelocity = targetAngularVelocity
	end

	-- Pitch engine sound
	if engineSound then
		if active then
			if not engineSound.IsPlaying then engineSound:Play() end
			TweenService:Create(engineSound, TweenInfo.new(0.8), {
				PlaybackSpeed = 1.2,
				Volume = 1
			}):Play()
		else
			TweenService:Create(engineSound, TweenInfo.new(1.2), {
				PlaybackSpeed = 0.2,
				Volume = 0
			}):Play()
			task.delay(1.2, function()
				if not EngineVal.Value then engineSound:Stop() end
			end)
		end
	end
end

EngineVal.Changed:Connect(updateEngineState)

--[[
    2. Battery Drain & Charging Loop (runs every second)
--]]
task.spawn(function()
	local batteryLifeTimeSecs = (Config.BatteryLifeTime or 6) * 60
	local batteryChargeTimeSecs = (Config.BatteryChargeTime or 1) * 60
	local drainPerSec = 100 / batteryLifeTimeSecs
	local chargePerSec = 100 / batteryChargeTimeSecs

	while not DestroyedVal.Value and Drone:IsDescendantOf(Workspace) do
		task.wait(1)

		if IsChargingVal and IsChargingVal.Value then
			-- Recharging
			BatteryVal.Value = math.clamp(BatteryVal.Value + chargePerSec, 0, 100)
		elseif EngineVal.Value and Config.BatteryEnabled ~= false then
			-- Draining during flight
			BatteryVal.Value = math.clamp(BatteryVal.Value - drainPerSec, 0, 100)
			if BatteryVal.Value <= 0 then
				EngineVal.Value = false
				NoSignalVal.Value = true
			end
		end
	end
end)

--[[
    3. Range & Signal Tracking Loop (distance from pilot to drone)
--]]
task.spawn(function()
	while not DestroyedVal.Value and Drone:IsDescendantOf(Workspace) do
		task.wait(0.5)
		local pilot = PlayerVal.Value :: Player?
		if pilot and pilot.Character and pilot.Character:FindFirstChild("Head") then
			local headPos = pilot.Character.Head.Position
			local dronePos = MainPart.Position
			local dist = math.round((headPos - dronePos).Magnitude)
			DistanceVal.Value = dist

			if Config.RangeEnabled and Config.MaxRange and dist > Config.MaxRange then
				NoSignalVal.Value = true
			elseif BatteryVal.Value > 0 then
				NoSignalVal.Value = false
			end
		end
	end
end)

--[[
    4. Proximity Ground Dust Particle Effect
--]]
task.spawn(function()
	while not DestroyedVal.Value and Drone:IsDescendantOf(Workspace) do
		task.wait(0.2)
		if EngineVal.Value then
			local rayResult = Workspace:Raycast(MainPart.Position, Vector3.new(0, -12, 0), dustRayParams)
			local nearGround = rayResult ~= nil
			
			-- Toggle dust particle emitter if present under rotors
			if rotorsFolder then
				for _, p in ipairs(rotorsFolder:GetDescendants()) do
					if p:IsA("ParticleEmitter") and p.Name:find("Dust") then
						p.Enabled = nearGround
					end
				end
			end
		end
	end
end)

--[[
    5. High-Velocity Crash & Collision Damage Detection
--]]
local collisionPart = Other:FindFirstChild("Parts") and Other.Parts:FindFirstChild("CollisionPart") :: BasePart?
if collisionPart then
	collisionPart.Touched:Connect(function(hitPart: BasePart)
		if DestroyedVal.Value or not Config.DamageOnTouch then return end
		if hitPart:IsDescendantOf(Drone) then return end

		local currentSpeed = collisionPart.AssemblyLinearVelocity.Magnitude
		local damageThreshold = Config.SpeedToDamage or 50

		if currentSpeed >= damageThreshold then
			local damageAmount = math.round((currentSpeed - damageThreshold) * 1.5)
			HealthVal.Value = math.clamp(HealthVal.Value - damageAmount, 0, Config.MaxHealth or 100)
			
			if HealthVal.Value <= 0 then
				if Config.Destroy then
					Config.Destroy(true)
				else
					DestroyedVal.Value = true
				end
			end
		end
	end)
end

--[[
    6. Drone Health / Destroyed Listener
--]]
HealthVal:GetPropertyChangedSignal("Value"):Connect(function()
	if HealthVal.Value <= 0 and not DestroyedVal.Value then
		if Config.Destroy then
			Config.Destroy(false)
		else
			DestroyedVal.Value = true
			EngineVal.Value = false
			NoSignalVal.Value = true
		end
	end
end)

print("[ServerHandler] Initialized for drone:", Drone.Name)
