local FFlagUserClampClassicThumbstick do
    local success, result = pcall(function()
        return UserSettings():IsUserFeatureEnabled("UserClampClassicThumbstick")
    end)
    FFlagUserClampClassicThumbstick = success and result
end

local UserInputService = game:GetService("UserInputService")

local deadZone = 0.05

local function DoMove(direction: Vector2)

    local currentMoveVector = direction / (200/2)

    -- Scaled Radial Dead Zone
    local inputAxisMagnitude = currentMoveVector.magnitude
    if inputAxisMagnitude < deadZone then
        currentMoveVector = Vector3.new()
    else
        if FFlagUserClampClassicThumbstick then
            currentMoveVector = currentMoveVector.unit * math.min(1, (inputAxisMagnitude - deadZone) / (1 - deadZone))
        else
            currentMoveVector = currentMoveVector.unit * ((inputAxisMagnitude - deadZone) / (1 - deadZone))
        end
        -- NOTE: Making currentMoveVector a unit vector will cause the player to instantly go max speed
        -- must check for zero length vector is using unit
        currentMoveVector = Vector3.new(currentMoveVector.X, 0, currentMoveVector.Y)
    end

    local moveVector = currentMoveVector
    print(moveVector)
end

UserInputService.TouchMoved:Connect(function(inputObject: InputObject, isProcessed: boolean)
        local centerPosition = Vector2.new(0.5,0.5)
        local direction = Vector2.new(inputObject.Position.X - centerPosition.X, inputObject.Position.Y - centerPosition.Y)
        DoMove(direction)
        script.Parent.Joystick.Button.Position = UDim2.new(math.clamp(inputObject.Position.X, -1,1),0,math.clamp(inputObject.Position.Y, -1,1),0)
end)