local RunService = game:GetService("RunService")
local prev = 1
while wait(.05) do
	if script.Parent.Enabled then
		local noise = math.random(1,4)
		if noise == prev then
			if noise == 4 then
				noise = 1
			else
				noise += 1
			end
		end
		script.Parent["Grain"..prev].Visible = false
		script.Parent["Grain"..noise].Visible = true
		prev = noise
	end
end