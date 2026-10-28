local ID = {"8865267457","2338128455","8777483264"}
while task.wait(0.025) do
	local image = ID[math.random(1, #ID)]
	script.Parent.Image = "rbxassetid://"..image
	script.Parent.TileSize = UDim2.new(Random.new():NextNumber(0.4,1.7),0,Random.new():NextNumber(0.4,1.7),0)
end