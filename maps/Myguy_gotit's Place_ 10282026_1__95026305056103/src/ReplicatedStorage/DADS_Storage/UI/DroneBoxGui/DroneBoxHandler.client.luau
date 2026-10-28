local ReplicatedStorage = game:GetService("ReplicatedStorage")

local name = game:GetService("Players").LocalPlayer

local DADS_Storage = ReplicatedStorage:WaitForChild("DADS_Storage")

script.Parent.Background.FlyButton.MouseButton1Click:Connect(function()
	local drone = workspace.Drones:FindFirstChild(name.Name)
	local d = drone:FindFirstChild("Drone")
	
	if drone and d then
		DADS_Storage.Events.Case:FireServer(script.Parent.DroneBox.Value,"Fly2",script.Parent,true,script.Parent.DroneName.Value)
	else
		DADS_Storage.Events.Case:FireServer(script.Parent.DroneBox.Value,"Fly",script.Parent,true,script.Parent.DroneName.Value)
	end
end)

script.Parent.Background.PickupButton.MouseButton1Click:Connect(function()
	DADS_Storage.Events.Case:FireServer(script.Parent.DroneBox.Value,"Pickup",script.Parent)
end)

script.Parent.Background.CloseButton.MouseButton1Click:Connect(function()
	DADS_Storage.Events.Case:FireServer(script.Parent.DroneBox.Value,"Close",script.Parent)
end)