local ID = {"15655461627","15655479585","15655484186","15655486596","15655488878"}
while task.wait(0.025) do
	local image = ID[math.random(1, #ID)]
	script.Parent.Image = "rbxassetid://"..image
	script.Parent.TileSize = UDim2.new(Random.new():NextNumber(0.9,2.2),0,Random.new():NextNumber(0.9,1.1),0)
end