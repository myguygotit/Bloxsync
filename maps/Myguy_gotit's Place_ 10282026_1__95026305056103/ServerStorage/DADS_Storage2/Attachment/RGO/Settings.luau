local set = {
	----------------------------------------------------------------------------------
	--Explosion--
	----------------------------------------------------------------------------------
	ExplosionRange = 60,
	ExplosionDamage = 250,
	InVehicleExplosionDamage = 150,
	ExplosionBlastRadius = 605,
	DestroyJointRadiusPercent = 0, -- Between 0 and 1 Weld Destoy Radius set 0 if u dont want to destroy welds
	ExplosionType = Enum.ExplosionType.NoCraters, --Enum.ExplosionType.NoCraters/Craters
	TeamKill = false,
	Debris = true,
	AmountOfDebris = 80,
	DebrisDamage = 25,
	DebrisVehicleDamage = 10,
	----------------------------------------------------------------------------------
	--BombSettings--
	----------------------------------------------------------------------------------
	BombType = "Impact_Grenade",  --Grenade, IED, Bomb, Kamikaze, Drop_IED
	TimeToExplosionAfterActivate = 4, -- Grenade function
	----------------------------------------------------------------------------------
	--Other--
	----------------------------------------------------------------------------------
	FerraricoDamage = 150,
	UseDefaultSounds = true,
	UseDefaultParticles = true,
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
