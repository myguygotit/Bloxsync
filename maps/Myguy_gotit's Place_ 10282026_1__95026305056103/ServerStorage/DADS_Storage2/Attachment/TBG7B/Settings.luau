local set = {
	----------------------------------------------------------------------------------
	--Explosion--
	----------------------------------------------------------------------------------
	ExplosionRange = 120,
	ExplosionDamage = 1050,
	InVehicleExplosionDamage = 850,
	ExplosionBlastRadius = 605,
	DestroyJointRadiusPercent = 0, -- Between 0 and 1 Weld Destoy Radius set 0 if u dont want to destroy welds
	ExplosionType = Enum.ExplosionType.NoCraters, --Enum.ExplosionType.NoCraters/Craters
	TeamKill = false,
	Debris = true,
	AmountOfDebris = 25,
	DebrisDamage = 50,
	DebrisVehicleDamage = 20,
	----------------------------------------------------------------------------------
	--BombSettings--
	----------------------------------------------------------------------------------
	BombType = "Kamikaze",  --Grenade, IED, Bomb, Kamikaze, Drop_IED
	TimeToExplosionAfterActivate = 6, -- Grenade function
	----------------------------------------------------------------------------------
	--Other--
	----------------------------------------------------------------------------------
	FerraricoDamage = 1550,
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
