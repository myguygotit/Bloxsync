local set = {
	
	--Drone Settings
	 DroneType = "FPV" -- Default or FPV
	,DroneUi = game.ReplicatedStorage.DADS_Storage.UI.FPV
	,CustomizeEnabled = true
	,Supported = {"OG7", "PG7VS", "TBG7B", "DroneAT4", "PG7VSwithWire"} -- Customize dystem
	,HealthEnabled = true
	,MaxHealth = 100
	,MaxSpeed = 90
    ,DamageOnTouch = true
    ,SpeedToDamage = 50
	,DefaultFOV = 100
	,ZoomEnabled = false
	,MaxZoomFov = 4
	
	--Battery Settings
	,BatteryEnabled = true
	,BatteryLifeTime = 6 -- in mins
	,BatteryChargeTime = 1 -- in mins
	
	--MaxRange Settings
	,RangeEnabled = true
	,MaxRange = 3000 -- in studs
	
	--Other
	,ThermalVision = false

}

--[[

	██████╗ ███████╗██╗  ██╗███████╗██╗       ██████╗  █████╗ ██████╗  ██████╗  ██████╗     █████╗
	██╔══██╗██╔════╝╚██╗██╔╝██╔════╝██║       ██╔══██╗██╔══██╗██╔══██╗██╔════╝  ╚════██╗   ██╔══██╗
	██║  ██║█████╗   ╚███╔╝ █████╗  ██║       ██║  ██║███████║██║  ██║╚█████╗     ███╔═╝   ██║  ██║
	██║  ██║██╔══╝   ██╔██╗ ██╔══╝  ██║       ██║  ██║██╔══██║██║  ██║ ╚═══██╗  ██╔══╝     ██║  ██║
	██████╔╝███████╗██╔╝╚██╗███████╗███████╗  ██████╔╝██║  ██║██████╔╝██████╔╝  ███████╗██╗╚█████╔╝
	╚═════╝ ╚══════╝╚═╝  ╚═╝╚══════╝╚══════╝  ╚═════╝ ╚═╝  ╚═╝╚═════╝ ╚═════╝   ╚══════╝╚═╝ ╚════╝
	
]]

-- FUNCTIONS --


set.setup = function(plr:Player)
	local Drone = script.Parent
	local components = Drone.Other
	local vars = Drone.Vars
	local MainPart = components:WaitForChild("Main")
	local connect = Instance.new("ProximityPrompt",MainPart)
	connect.Name = "Connect"
	connect.ActionText = "Connect"
	connect.HoldDuration = 0
	connect.KeyboardKeyCode = Enum.KeyCode.F
	connect.ClickablePrompt = true
	connect.RequiresLineOfSight = false
	local click = Instance.new("ClickDetector",MainPart)

	vars.BatteryLifeTime.Value = set.BatteryLifeTime
	
	

	for _,obj in pairs(components.Parts:GetDescendants()) do
		if (obj:IsA("BasePart")) then
			local weld = Instance.new("WeldConstraint",MainPart)
			weld.Part0 = MainPart
			weld.Part1 = obj
			weld.Name = obj.Name
			obj.Anchored = false
			obj.Massless = true
		end
	end
	for _,obj in pairs(components.Other:GetChildren()) do
		if (obj:IsA("BasePart")) and obj.Name ~= "Cam" then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = MainPart
			weld.Part1 = obj
			weld.Name = obj.Name
			weld.Parent = MainPart

			obj.Anchored = false
			obj.Massless = true
		elseif (obj:IsA("BasePart")) and obj.Name == "Cam" then
			obj.Massless = true
			obj.Anchored = false
		end
	end
	for _,obj in pairs(components.Rotors:GetChildren()) do
		if (obj:IsA("Model")) then

			local att1 = Instance.new("Attachment")
			att1.Parent = obj.Axis
			att1.CFrame = CFrame.fromEulerAngles(math.rad(0),math.rad(0),math.rad(90))

			local att2 = Instance.new("Attachment")
			att2.Parent = obj.Parts.Main
			att2.CFrame = CFrame.fromEulerAngles(math.rad(0),math.rad(0),math.rad(90))

			local hinge = Instance.new("HingeConstraint")
			hinge.Parent = obj.Axis
			hinge.ActuatorType = Enum.ActuatorType.Motor
			hinge.MotorMaxTorque = 500000
			hinge.MotorMaxAcceleration = 500000
			hinge.Attachment0 = att2
			hinge.Attachment1 = att1
			
		
			local weld = Instance.new("WeldConstraint",MainPart)
			weld.Part0 = MainPart
			weld.Part1 = obj.Axis
			weld.Name = obj.Axis.Name
			
			obj.Axis.Anchored = false
			obj.Axis.Massless = true

			obj.Parts.Main.Anchored = false
			obj.Parts.Main.CanCollide = false
		end
	end
	if set.DroneType == "FPV" then
		local main_Attachment = Instance.new("Attachment", MainPart)
		main_Attachment.Name = "Main_Attachment"
		local antiGravity = script.Constraints.AntiGravity:Clone()
		antiGravity.Attachment0 = main_Attachment
		antiGravity.Parent = MainPart
		local aerodynamics = script.Constraints.Aerodynamics:Clone()
		aerodynamics.Attachment0 = main_Attachment
		aerodynamics.Parent = MainPart
		local lift = script.Constraints.Lift:Clone()
		lift.Attachment0 = main_Attachment
		lift.Parent = MainPart
		local motion = script.Constraints.Motion:Clone()
		motion.Attachment0 = main_Attachment
		motion.Parent = MainPart

	else
		local gyro = Instance.new("BodyGyro")
		gyro.Parent = MainPart
		gyro.CFrame = CFrame.Angles(0,0,0)
		gyro.MaxTorque = Vector3.new(4000,4000,4000)
		local velocity = Instance.new("BodyVelocity")
		velocity.Parent = MainPart
		velocity.Velocity = Vector3.new(0,0,0)
	end
	MainPart.Anchored = false
	MainPart.Massless = false
	vars.Player.Value = plr
end

set.setatt = function(object,middle,tool)
	local model2 = game.ServerStorage.DADS_Storage2.Attachment:FindFirstChild(object):Clone()
	local scriptt = game.ServerStorage.DADS_Storage2.Attachment.DetonateScript:Clone()
	scriptt.Parent = model2
	scriptt.Enabled = true
	
	for _,v in pairs(model2:GetDescendants()) do
		if v:IsA("BasePart") then
			v.Anchored = false
		end
	end
	model2.Parent = middle
	local d = Instance.new("Weld", model2.Middle)
	d.Part0 = model2.Middle
	d.Part1 = middle
	
	tool.Parent = game.ReplicatedStorage.DADS_Storage.TempFolder
	game.Debris:AddItem(tool, "10")
end

set.enter = function(plr)
	local Drone = script.Parent
	local components = Drone.Other
	local vars = Drone.Vars

	local MainPart = components:WaitForChild("Main")

	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local DADS_Storage = ReplicatedStorage:WaitForChild("DADS_Storage")

	vars.Player.Value = plr

	DADS_Storage.Events.EnterDrone:FireServer(Drone)
end

set.Connect = function(plr,tool)
	local vars = script.Parent.Vars
	local MainPart = script.Parent.Other.Main
	local Drone = script.Parent
	
	
	
	
	if vars.Tool.Value == nil and vars.Blocked.Value == false then
		tool.Drone.Value = Drone
		vars.Tool.Value = tool
		vars.Player.Value = plr
		MainPart:FindFirstChild("Connect").ActionText = "Disconnect"
	elseif vars.Tool.Value ~= nil and vars.Blocked.Value == false then
		tool.Drone.Value = nil
		vars.Tool.Value = nil
		vars.Player.Value = nil
		MainPart:FindFirstChild("Connect").ActionText = "Connect"
	end
	
end

set.Destroy = function(pre)
	local vars = script.Parent.Vars
	if vars.Destroyed.Value ~= true then
		vars.Destroyed.Value = true
		vars.Health.Value = 0
		vars.NoSignal.Value = true

		local dronefolder = script.Parent.Parent

		dronefolder.Parent = game.Workspace

		for _,v in pairs(script.Parent:GetDescendants()) do
			if v:IsA("WeldConstraint") or v:IsA("Weld") and pre == true then
				v:Destroy()
			elseif v:IsA("Sound") or v:IsA("HingeConstraint") then
				v:Destroy()
			end
		end
		if set.DroneType == "FPV" then
			local main = script.Parent.Other.Main
			main.Aerodynamics:Destroy()
			main.AntiGravity:Destroy()
			main.Lift:Destroy()
			main.Motion:Destroy()
		else
			script.Parent.Other.Main.BodyVelocity:Destroy()
			script.Parent.Other.Main.BodyGyro:Destroy()
		end


		for _,v in pairs(dronefolder:GetDescendants()) do
			if v:IsA("BasePart") then
				if pre == true then
					v.CanCollide = true
				end
				v.CanTouch = false
			end
		end
		if pre == nil or pre == false then
			script.Parent.Other.Main.Smoke.Enabled = true
		end
		game.Debris:AddItem(dronefolder, "60")
	end
end

set.Destroy2 = function()
    local vars = script.Parent.Vars
    if vars.Destroyed.Value ~= true then
        vars.Destroyed.Value = true
        vars.Destroyed2.Value = true
        vars.Health.Value = 0
        vars.NoSignal.Value = true

        local dronefolder = script.Parent.Parent

        dronefolder.Parent = game.Workspace

        for _,v in pairs(script.Parent:GetDescendants()) do
            if v:IsA("BasePart") then
                v.CanCollide = true
            end
            if v:IsA("WeldConstraint") or v:IsA("Weld") and math.random(0,1) == 1 and v.Name ~= "Cam" then
                v:Destroy()
            elseif v:IsA("Sound") or v:IsA("HingeConstraint") then
                v:Destroy()
            end
        end
        if set.DroneType == "FPV" then
            local main = script.Parent.Other.Main
            main.Aerodynamics:Destroy()
            main.AntiGravity:Destroy()
            main.Lift:Destroy()
            main.Motion:Destroy()
        else
            script.Parent.Other.Main.BodyVelocity:Destroy()
            script.Parent.Other.Main.BodyGyro:Destroy()
        end
        game.Debris:AddItem(dronefolder, "60")
    end
end


set.Stop = function()
	for _,v in pairs(script.Parent:GetDescendants()) do
		if not v:IsA("BasePart") and not v:IsA("Weld") then
			v:Destroy()
		end
	end
end

set.Signal = function()
	local vars = script.Parent.Vars

	if vars.NoSignal.Value == true then
		vars.NoSignal.Value = false
	end
end

local lol = false

set.NoSignal = function()
	local vars = script.Parent.Vars
	
	if vars.NoSignal.Value == false then
		vars.NoSignal.Value = true
	end
    
    game.Debris:AddItem(script.Parent.Parent, "60")
    
	local ppp = 10
	
	local Drone = script.Parent
	local MainPart = Drone.Other.Main
	
	if set.DroneType == "Default" then
		lol = true
		while lol do
			task.wait()
			local direction = Vector3.new(0, -5000, 0)
	
			local raycastParams = RaycastParams.new()
			raycastParams.FilterDescendantsInstances = {Drone}
			raycastParams.FilterType = Enum.RaycastFilterType.Exclude
			local result = workspace:Raycast(MainPart.Position, direction, raycastParams)
			if result then
				ppp = math.round(result.Distance)
			end

			if ppp > 4 then
				game.TweenService:Create(MainPart.BodyVelocity, TweenInfo.new(0.5), {Velocity = (MainPart.CFrame.LookVector + (MainPart.CFrame.UpVector * -15 + (MainPart.CFrame.RightVector)))}):Play()
			else
				game.TweenService:Create(MainPart.BodyVelocity, TweenInfo.new(0.5), {Velocity = (MainPart.CFrame.LookVector + (MainPart.CFrame.UpVector  + (MainPart.CFrame.RightVector))) * 0}):Play()
				lol = false
				break
			end
		end
	end
end

return set