local RunService = game:GetService("RunService")
local ts = game:GetService("TweenService")

script.Parent.TextButton.MouseButton1Click:Connect(function()
	ts:Create(script.Parent, TweenInfo.new(1), {Position = UDim2.new(0.5,0,-0.5,0)}):Play()
	task.wait(1)
	script.Parent:Destroy()
end)


local TARGET_TIME = 1728979200

local MIN = 60
local HOUR = MIN * 60
local DAY = HOUR * 24

function formatDiff( diffSeconds )
	local parts = {}
	parts.days = math.floor( diffSeconds / DAY )
	diffSeconds = diffSeconds - parts.days * DAY
	parts.hours = math.floor( diffSeconds / HOUR )
	diffSeconds = diffSeconds - parts.hours * HOUR 
	parts.mins = math.floor( diffSeconds / MIN )
	diffSeconds = diffSeconds - parts.mins * MIN 
	parts.secs = diffSeconds
	return parts
end

RunService.Heartbeat:Connect( function()
	local diffSeconds = TARGET_TIME - os.time()
	--local countdown = os.date( '!*t', diffSeconds )
	local parts = formatDiff(diffSeconds)
	
	if diffSeconds < 0 then
		print("bye bye")
	else
        script.Parent.TextLabel2.Text = "Please update your DADS to 2.0F 😎. You have "..parts.days.." Days "..parts.hours.." Hours "..parts.mins.." Minutes "..parts.secs.." Seconds until support for your version ends. Please notify the creator of the game."	
	end
end)