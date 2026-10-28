local set = {
	----------------------------------------------------------------------------------
	--Explosion--
	----------------------------------------------------------------------------------
	ExplosionRange = 70,
	ExplosionDamage = 550,
	InVehicleExplosionDamage = 350,	
	ExplosionBlastRadius = 425,
	DestroyJointRadiusPercent = 0, -- Between 0 and 1 Weld Destoy Radius set 0 if u dont want to destroy welds
	ExplosionType = Enum.ExplosionType.NoCraters, --Enum.ExplosionType.NoCraters/Craters
	TeamKill = false,
	Debris = true,
	AmountOfDebris = 45,
	DebrisDamage = 20,
	DebrisVehicleDamage = 5,
	----------------------------------------------------------------------------------
	--BombSettings--
	----------------------------------------------------------------------------------
	BombType = "Drop_IED",  --Grenade, IED, Bomb, Kamikaze, Drop_IED
	TimeToExplosionAfterActivate = 6, -- Grenade function
	----------------------------------------------------------------------------------
	--Other--
	----------------------------------------------------------------------------------
	FerraricoDamage = 850,
	
	UseDefaultSounds = true,
	UseDefaultParticles = true,
	CustomFXSettings = {
		--Sounds
		CloseSound = true,
		MidSounds = true,
		FarSounds = true,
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
