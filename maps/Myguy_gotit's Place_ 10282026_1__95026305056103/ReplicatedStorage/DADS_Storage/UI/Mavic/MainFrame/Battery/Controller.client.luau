local tweenService = game:GetService('TweenService')

local progress = script.Parent

local left = progress:WaitForChild('Left'):WaitForChild('Frame')
local right = progress:WaitForChild('Right'):WaitForChild('Frame')
local center = progress:WaitForChild('Center')

local percentage = Instance.new('NumberValue')

percentage:GetPropertyChangedSignal('Value'):Connect(function()
	local rotation = math.floor(math.clamp(percentage.Value * 3.6, 0, 360))
	
	right.UIGradient.Rotation = math.clamp(rotation, 0, 180)
	left.UIGradient.Rotation = math.clamp(rotation, 180, 360)
end)

task.wait(1.5)

local tween = tweenService:Create(
	percentage,
	TweenInfo.new(1, Enum.EasingStyle.Quart),
	{
		Value = math.random(50, 100)
	}
)

tween:Play()