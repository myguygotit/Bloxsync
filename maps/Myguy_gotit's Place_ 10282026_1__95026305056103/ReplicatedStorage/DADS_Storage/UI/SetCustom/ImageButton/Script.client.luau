script.Parent.MouseButton1Click:Connect(function()
	local mid = script.Parent.Parent.Adornee.Parent.Parent
	local m = script.Parent.Parent.Adornee.Parent.xd.Value
	local tool = script.Parent.Parent.Adornee.Parent.ToolObj.Value
	local drone = mid:FindFirstAncestor("Drone")
	print("YESSSS")
	print(mid,m,tool,drone)
	game.ReplicatedStorage.DADS_Storage.Events.pc:FireServer(m,mid,tool,drone)
end)
--[[






████  ████ ████  ███     ████   ████
█   █ █  █ █   █ █       █  █   █  █
█   █ ████ █   █ ███       ██   █  █
█   █ █  █ █   █   █     ██     █  █
████  █  █ ████  ███     ████ █ ████ ʙʏ ʀɪɴɢʟᴏs



	
	
	
	
]]