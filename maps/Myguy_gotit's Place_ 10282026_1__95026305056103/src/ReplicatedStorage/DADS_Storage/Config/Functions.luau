local settings2 = {}

local light = game:GetService("Lighting")

local savedbright = light.Brightness

local brig = game.Lighting.Brightness
local savedexp = game.Lighting.ExposureCompensation

local TS = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local nvd2 = false

function settings2.EnterNVD()
	brig = game.Lighting.Brightness
	light.ThermalCC.Enabled = true
	light.ThermalBlur.Enabled = true
	light.ScreenBrightness.Enabled = false
	game.Lighting.GlobalShadows = false
	local tvd = game.Players.LocalPlayer.Character.DADS_Client.TVD
	tvd.Value = true
	savedexp = game.Lighting.ExposureCompensation
	game.Lighting.ExposureCompensation = -1
	task.spawn(function()
		while tvd.Value == true do
			for _, v in pairs (game.workspace:GetDescendants()) do
				if v.Name == 'TVDHL' then
					v.Enabled = true
				end
			end
			local times = game.Lighting
			if times.ClockTime >= 17.5 or times.ClockTime <= 6.7 then
				game.Lighting.Brightness = 150
			elseif times.ClockTime <= 17.5 or times.ClockTime >= 6.7 then
				game.Lighting.Brightness = 4
			end
			task.wait(1)
		end

		task.wait(1)
	end)
	game.Players.LocalPlayer.PlayerGui.Grain.Enabled = true
end

function settings2.ExitNVD()
	local tvd = game.Players.LocalPlayer.Character.DADS_Client.TVD
	tvd.Value = false
	for _, v in pairs (game.workspace:GetDescendants()) do
		if v.Name == 'TVDHL' then
			v.Enabled = false
		end
	end
	light.ThermalCC.Enabled = false
	light.ThermalBlur.Enabled = false
	light.ScreenBrightness.Enabled = true
	game.Players.LocalPlayer.PlayerGui.Grain.Enabled = false
	game.Lighting.GlobalShadows = true
	game.Lighting.ExposureCompensation = savedexp
	light.Brightness = savedbright
end

function settings2.EmitParticle(P:Model)
	for _,v in pairs(P:GetDescendants()) do
		if  v:IsA("ParticleEmitter") and v.Name ~= "AfterExplosionSmoke" then
			task.wait()
			v:Emit(v.Rate)
			Debris:AddItem(P, 40)
		--[[elseif v.Name == "Light" and v.ClassName == "PointLight" then
			v.Enabled = true
			TS:Create(v, TweenInfo.new(0.1), {Brightness = 10}):Play()
			task.wait(0.1)
			TS:Create(v, TweenInfo.new(3), {Brightness = 0}):Play()]]
		--[[elseif v.Name == "AfterExplosionSmoke" and v.ClassName == "ParticleEmitter" then
			spawn(function()
				v.Enabled = true
				task.wait(2)
				v.Enabled = false
			end)]]
		end
	end
end

return settings2
