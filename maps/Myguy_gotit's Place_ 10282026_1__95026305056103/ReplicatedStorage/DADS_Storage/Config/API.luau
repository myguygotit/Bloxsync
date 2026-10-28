local API = {}

function API.SpawnDrone(Player: Player, Drone: Model, Position: CFrame, Tool: Tool) --Server
	print(Player, Drone, Position, Tool)
end

function API.ExitDrone(Player: Player, Drone: Model) --Server
	print(Player, Drone)
end

function API.DroneConnect(Player: Player, Drone: Model, Tool: Tool) --Server
	print(Player, Drone, Tool)
end

function API.DestroyDrone(Drone: Model) -- Server
	print("Destroy "..Drone)
end

function API.DroneNoSignal(Drone: Model) -- Server
	print(Drone)
end

function API.DroneDamage(Drone: Model, Damage: number) --Server
	print(Drone,Damage)
end

return API

--[[

	██████╗ ███████╗██╗  ██╗███████╗██╗       ██████╗  █████╗ ██████╗  ██████╗  ██████╗     █████╗
	██╔══██╗██╔════╝╚██╗██╔╝██╔════╝██║       ██╔══██╗██╔══██╗██╔══██╗██╔════╝  ╚════██╗   ██╔══██╗
	██║  ██║█████╗   ╚███╔╝ █████╗  ██║       ██║  ██║███████║██║  ██║╚█████╗     ███╔═╝   ██║  ██║
	██║  ██║██╔══╝   ██╔██╗ ██╔══╝  ██║       ██║  ██║██╔══██║██║  ██║ ╚═══██╗  ██╔══╝     ██║  ██║
	██████╔╝███████╗██╔╝╚██╗███████╗███████╗  ██████╔╝██║  ██║██████╔╝██████╔╝  ███████╗██╗╚█████╔╝
	╚═════╝ ╚══════╝╚═╝  ╚═╝╚══════╝╚══════╝  ╚═════╝ ╚═╝  ╚═╝╚═════╝ ╚═════╝   ╚══════╝╚═╝ ╚════╝
	
]]