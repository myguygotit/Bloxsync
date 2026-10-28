local ID = {"15655543926","15655545831","15655547459","15655549876","15655551667"}
while task.wait(0.025) do
	local image = ID[math.random(1, #ID)]
	script.Parent.Image = "rbxassetid://"..image
	script.Parent.TileSize = UDim2.new(Random.new():NextNumber(0.4,1.7),0,Random.new():NextNumber(0.4,1.7),0)
end