-- Main Server Script
local Replicated = game:GetService('ReplicatedStorage')
local Config = require(Replicated.ConfigFolder.GameConfig)
print('Server started with version:', Config.Version)
