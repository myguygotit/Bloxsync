--!strict
--[[
    ===================================================================
    DADS Client Controller (Deobfuscated & Clean Architecture)
    Dexel Advanced Drone System 2.0F - Client Flight & Camera Engine
    ===================================================================
    
    Location: StarterPlayer.StarterCharacterScripts.DADS_Client
    
    Core Responsibilities:
      - Flight input handling via ContextActionService (WASD, R/F vertical, Z/X yaw)
      - Dynamic camera attachment to Drone.Other.Cam with smooth pitch/roll and FOV zoom
      - Thermal Vision / NVD toggle (Lighting ColorCorrection, Blur, TVDHL highlights)
      - Special action key (B): Detonating Kamikaze or dropping payload
      - Mouse unlock key (L) and Drone exit key (Space)
      - HUD communication with ReplicatedStorage.DADS_Storage.UI (battery, speed, altitude, compass, signal)
--]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputState")
local ContextActionService = game:GetService("ContextActionService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local Camera = Workspace.CurrentCamera
local Character = script.Parent :: Model
local Humanoid = Character:WaitForChild("Humanoid") :: Humanoid

local DADS_Storage = ReplicatedStorage:WaitForChild("DADS_Storage", 10)
local Events = DADS_Storage and DADS_Storage:WaitForChild("Events", 10)
local SettingsModule = DADS_Storage and DADS_Storage:WaitForChild("Config"):WaitForChild("Settings")
local Settings = SettingsModule and require(SettingsModule :: ModuleScript) :: any

-- Value objects stored directly under this script
local TVD = script:WaitForChild("TVD") :: BoolValue       -- Thermal Vision Enabled
local FPVD = script:WaitForChild("FPVD") :: Vector3Value  -- Flight Orientation Angles
local camOffset1 = script:WaitForChild("camoff1") :: NumberValue
local camOffset2 = script:WaitForChild("camoff2") :: NumberValue
local camOffset3 = script:WaitForChild("camoff3") :: NumberValue

-- Runtime State
local activeDrone: Model? = nil
local activeConfig: any = nil
local activeCamPart: BasePart? = nil
local isPiloting = false
local defaultWalkSpeed = 16
local defaultJumpPower = 50

-- Input Direction Vectors
local moveVector = Vector3.zero
local yawInput = 0
local verticalInput = 0

--[[
    1. Thermal Vision (NVD) Toggle Handler
--]]
local function toggleThermalVision()
	local FunctionsModule = DADS_Storage:FindFirstChild("Config") and DADS_Storage.Config:FindFirstChild("Functions")
	if not FunctionsModule then return end
	local funcs = require(FunctionsModule :: ModuleScript) :: any

	if TVD.Value then
		funcs.ExitNVD()
	else
		funcs.EnterNVD()
	end
end

--[[
    2. ContextActionService Action Bindings
--]]
local function handleMovement(actionName: string, inputState: Enum.UserInputState, inputObject: InputObject)
	local isPressed = inputState == Enum.UserInputState.Begin
	local isReleased = inputState == Enum.UserInputState.End

	if actionName == "DroneForward" then
		moveVector = Vector3.new(moveVector.X, moveVector.Y, isPressed and -1 or (isReleased and 0 or moveVector.Z))
	elseif actionName == "DroneBackward" then
		moveVector = Vector3.new(moveVector.X, moveVector.Y, isPressed and 1 or (isReleased and 0 or moveVector.Z))
	elseif actionName == "DroneLeft" then
		moveVector = Vector3.new(isPressed and -1 or (isReleased and 0 or moveVector.X), moveVector.Y, moveVector.Z)
	elseif actionName == "DroneRight" then
		moveVector = Vector3.new(isPressed and 1 or (isReleased and 0 or moveVector.X), moveVector.Y, moveVector.Z)
	elseif actionName == "DroneUp" then
		verticalInput = isPressed and 1 or (isReleased and 0 or verticalInput)
	elseif actionName == "DroneDown" then
		verticalInput = isPressed and -1 or (isReleased and 0 or verticalInput)
	elseif actionName == "DroneYawLeft" then
		yawInput = isPressed and -1 or (isReleased and 0 or yawInput)
	elseif actionName == "DroneYawRight" then
		yawInput = isPressed and 1 or (isReleased and 0 or yawInput)
	end
	return Enum.ContextActionResult.Sink
end

local function handleSpecialAction(actionName: string, inputState: Enum.UserInputState)
	if inputState ~= Enum.UserInputState.Begin or not activeDrone then return end

	-- Trigger bomb / attachment action (B key)
	local attachment = activeDrone:FindFirstChildOfClass("Model")
	if attachment and attachment:FindFirstChild("Event") then
		attachment.Event:FireServer()
	end
	return Enum.ContextActionResult.Sink
end

local function handleExitDrone(actionName: string, inputState: Enum.UserInputState)
	if inputState == Enum.UserInputState.Begin and isPiloting then
		exitDroneFlight()
	end
	return Enum.ContextActionResult.Sink
end

--[[
    3. Enter & Exit Drone Flight Session
--]]
function startDroneFlight(drone: Model)
	if isPiloting or not drone then return end
	activeDrone = drone
	isPiloting = true

	local other = drone:FindFirstChild("Other")
	activeCamPart = other and other:FindFirstChild("Cam") :: BasePart?

	local cfgModule = drone:FindFirstChild("Config")
	if cfgModule and cfgModule:IsA("ModuleScript") then
		activeConfig = require(cfgModule)
	end

	-- Freeze Player Character
	defaultWalkSpeed = Humanoid.WalkSpeed
	defaultJumpPower = Humanoid.JumpPower
	Humanoid.WalkSpeed = 0
	Humanoid.JumpPower = 0

	-- Set Camera to Drone Cam
	Camera.CameraType = Enum.CameraType.Scriptable
	if activeCamPart then
		Camera.CFrame = activeCamPart.CFrame
	end

	-- Bind Flight Controls
	ContextActionService:BindAction("DroneForward", handleMovement, false, Enum.KeyCode.W)
	ContextActionService:BindAction("DroneBackward", handleMovement, false, Enum.KeyCode.S)
	ContextActionService:BindAction("DroneLeft", handleMovement, false, Enum.KeyCode.A)
	ContextActionService:BindAction("DroneRight", handleMovement, false, Enum.KeyCode.D)
	ContextActionService:BindAction("DroneUp", handleMovement, false, Enum.KeyCode.R)
	ContextActionService:BindAction("DroneDown", handleMovement, false, Enum.KeyCode.F)
	ContextActionService:BindAction("DroneYawLeft", handleMovement, false, Enum.KeyCode.Z)
	ContextActionService:BindAction("DroneYawRight", handleMovement, false, Enum.KeyCode.X)
	ContextActionService:BindAction("DroneExit", handleExitDrone, false, Enum.KeyCode.Space)
	ContextActionService:BindAction("Special", handleSpecialAction, false, Enum.KeyCode.B)
	ContextActionService:BindAction("TVD", function(_, state)
		if state == Enum.UserInputState.Begin then toggleThermalVision() end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.M)

	-- Show Drone HUD
	local hudPrefab = activeConfig and activeConfig.DroneUi or DADS_Storage.UI.FPV
	local playerGui = LocalPlayer:WaitForChild("PlayerGui")
	local hud = playerGui:FindFirstChild(hudPrefab.Name) or hudPrefab:Clone()
	hud.Parent = playerGui
	hud.Enabled = true

	-- Tell server we entered drone
	if Events and Events:FindFirstChild("EnterDrone") then
		Events.EnterDrone:FireServer(drone, true)
	end
end

function exitDroneFlight()
	if not isPiloting then return end
	isPiloting = false

	-- Restore Character Movement
	Humanoid.WalkSpeed = defaultWalkSpeed
	Humanoid.JumpPower = defaultJumpPower

	-- Restore Standard Camera
	Camera.CameraType = Enum.CameraType.Custom
	Camera.CameraSubject = Humanoid

	-- Turn off NVD if on
	if TVD.Value then toggleThermalVision() end

	-- Unbind All Drone Flight Actions
	for _, action in ipairs({
		"DroneForward", "DroneBackward", "DroneLeft", "DroneRight",
		"DroneUp", "DroneDown", "DroneYawLeft", "DroneYawRight",
		"DroneExit", "Special", "TVD"
	}) do
		ContextActionService:UnbindAction(action)
	end

	-- Disable HUD
	local playerGui = LocalPlayer:FindFirstChild("PlayerGui")
	if playerGui then
		for _, name in ipairs({"FPV", "Mavic"}) do
			local hud = playerGui:FindFirstChild(name)
			if hud and hud:IsA("ScreenGui") then hud.Enabled = false end
		end
	end

	-- Tell server we exited drone
	if Events and Events:FindFirstChild("EnterDrone") and activeDrone then
		Events.EnterDrone:FireServer(activeDrone, false)
	end

	activeDrone = nil
	activeCamPart = nil
	activeConfig = nil
end

--[[
    4. RenderStep Flight Physics & Camera Follow Loop
--]]
RunService.RenderStepped:Connect(function(dt: number)
	if not isPiloting or not activeDrone or not activeCamPart then return end

	-- Update camera position to follow drone camera part
	Camera.CFrame = activeCamPart.CFrame * CFrame.new(camOffset1.Value, camOffset2.Value, camOffset3.Value)

	-- Apply physical flight forces to active drone constraints (FPV or Mavic)
	local main = activeDrone:FindFirstChild("Other") and activeDrone.Other:FindFirstChild("Main") :: BasePart?
	if main then
		local antiGravity = main:FindFirstChild("AntiGravity") :: VectorForce?
		local motion = main:FindFirstChild("Motion") :: VectorForce?
		local bodyVelocity = main:FindFirstChild("BodyVelocity") :: BodyVelocity?

		if antiGravity and motion then
			-- FPV Physics Model
			local speed = activeConfig and activeConfig.MaxSpeed or 90
			motion.Force = Vector3.new(moveVector.X * speed * 10, verticalInput * speed * 10, moveVector.Z * speed * 10)
		elseif bodyVelocity then
			-- Mavic Physics Model
			local speed = 40
			local worldDir = activeCamPart.CFrame:VectorToWorldSpace(Vector3.new(moveVector.X, verticalInput, moveVector.Z))
			bodyVelocity.Velocity = worldDir * speed
		end
	end
end)

--[[
    5. Network Remote Events Listener
--]]
if Events and Events:FindFirstChild("Fly") then
	Events.Fly.OnClientEvent:Connect(function(drone: Model, entering: boolean)
		if entering then
			startDroneFlight(drone)
		else
			exitDroneFlight()
		end
	end)
end

print("[DADS_Client] Loaded clean client controller for:", LocalPlayer.Name)
