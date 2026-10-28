local c = script.Parent.Parent.Parent.Parent.Components

script.Parent.Triggered:Connect(function()
	c.Scripts.BatteryCharge.Enabled = true
end)

script.Parent.Parent.Parent.Parent.StopCharge.OnServerEvent:Connect(function()
	c.Scripts.BatteryCharge.Enabled = false
end)

c.Parent.Cable.OnServerEvent:Connect(function(plr,v)
	print(v)
	if v == 1 then
		c.Required:WaitForChild("DroneBox").Value.Main.Cable.Attachment0 = c.Required:WaitForChild("DroneBox").Value.Main.Start
		c.Required:WaitForChild("DroneBox").Value.Main.Cable.Attachment1 = script.Parent.Parent.End
		c.Required:WaitForChild("DroneBox").Value.Main.Cable.Enabled = true
	elseif v == 2 then
		c.Required:WaitForChild("DroneBox").Value.Main.Cable.Enabled = false
	end
end)