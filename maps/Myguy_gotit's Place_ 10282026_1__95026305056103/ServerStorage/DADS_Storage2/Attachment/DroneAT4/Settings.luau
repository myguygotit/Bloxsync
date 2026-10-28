local set = {
	----------------------------------------------------------------------------------
	--Explosion--
	----------------------------------------------------------------------------------
	ExplosionRange = 90,
	ExplosionDamage = 400,
	InVehicleExplosionDamage = 300,
	ExplosionBlastRadius = 705,
	DestroyJointRadiusPercent = 0, -- Between 0 and 1 Weld Destoy Radius set 0 if u dont want to destroy welds
	ExplosionType = Enum.ExplosionType.NoCraters, --Enum.ExplosionType.NoCraters/Craters
	TeamKill = false,
	Debris = true,
	AmountOfDebris = 55,
	DebrisDamage = 30,
	DebrisVehicleDamage = 15,
	----------------------------------------------------------------------------------
	--BombSettings--
	----------------------------------------------------------------------------------
	BombType = "RocketLauncher",  --Grenade, IED, Bomb, Kamikaze, Drop_IED, RocketLauncher
	DropAfterShoot = true, --RocketLauncher function
	TimeToExplosionAfterActivate = 6, -- Grenade function
	----------------------------------------------------------------------------------
	--Other--
	----------------------------------------------------------------------------------
	FerraricoDamage = 800,
	UseDefaultSounds = true,
	UseDefaultParticles = false,
	CustomFXSettings = {
		--Sounds
		CloseSound = false,
		MidSounds = false,
		FarSounds = false,
		CloseSoundsFolder = script.Parent.CustomFX.Sounds.Close,
		MidSoundsFolder = script.Parent.CustomFX.Sounds.Middle,
		FarSoundsFolder = script.Parent.CustomFX.Sounds.Far,

		--Explosion
		ParticlesFolder = script.Parent.CustomFX.Particles
	}


}

--[[

	██████╗ ███████╗██╗  ██╗███████╗██╗       ██████╗  █████╗ ██████╗  ██████╗  ██████╗     █████╗
	██╔══██╗██╔════╝╚██╗██╔╝██╔════╝██║       ██╔══██╗██╔══██╗██╔══██╗██╔════╝  ╚════██╗   ██╔══██╗
	██║  ██║█████╗   ╚███╔╝ █████╗  ██║       ██║  ██║███████║██║  ██║╚█████╗     ███╔═╝   ██║  ██║
	██║  ██║██╔══╝   ██╔██╗ ██╔══╝  ██║       ██║  ██║██╔══██║██║  ██║ ╚═══██╗  ██╔══╝     ██║  ██║
	██████╔╝███████╗██╔╝╚██╗███████╗███████╗  ██████╔╝██║  ██║██████╔╝██████╔╝  ███████╗██╗╚█████╔╝
	╚═════╝ ╚══════╝╚═╝  ╚═╝╚══════╝╚══════╝  ╚═════╝ ╚═╝  ╚═╝╚═════╝ ╚═════╝   ╚══════╝╚═╝ ╚════╝
	
]]


return set
