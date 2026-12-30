-- Class Everything, Mage: where Bar swap (BarSwap.lua) puts each spell. The
-- first nine places of the main bar mean the same in every build.
local ME = ClassEverything
local BOSS = { { "Berserking", "BloodFury" }, "Racial burst", "want" }
local GEMKEY = { ME.ALLGEMS, "Mana back in a fight, conjures them out of one", "want" }
local UTILITY = {
	{ "FrostNova", "Root" }, { "ConeOfCold", "Close range, slows" }, { "Counterspell", "Interrupt" },
	{ "Polymorph", "Crowd control" }, { "Blink", "Escape" },
}
local BUILDS = {
	FROST = {
		first = { { { "Frostbolt", "Fireball" }, "Main spell" }, { "IceLance", "Shatter and moving" }, { "FireBlast", "Instant" }, { "IceBarrier", "Shield" } },
		pull = { { "Blizzard", "Area, channelled" }, { "ArcaneExplosion", "Area, close" } },
		big = { { "ColdSnap", "Resets Frost cooldowns" }, BOSS, { "IceBlock", "Emergency" }, { "Evocation", "Mana back" }, GEMKEY },
		more = { { "Shoot", "Wand", "want" }, { "ManaShield", "Shield", "want" } },
		old = { { "Fireball", "Not used by this build", "old" }, { "ArcaneMissiles", "Missile Barrage", "old" }, { "Flamestrike", "Not used by this build", "old" },
			{ "Scorch", "Not used by this build", "old" } },
	},
	FIRE = {
		first = { { { "FrostfireBolt", "Fireball", "Frostbolt" }, "Main spell" }, { "Pyroblast", "Opener and Heating Up" }, { "FireBlast", "Instant" }, { "Scorch", "Short cast, Fire Vulnerability" } },
		pull = { { "Flamestrike", "Area" }, { "BlastWave", "Area, close" }, { "ArcaneExplosion", "Area, close" } },
		big = { { "Combustion", "Burst" }, BOSS, { "Evocation", "Mana back" }, GEMKEY, { "IceBlock", "Emergency" } },
		more = { { "Fireball", "Second main spell", "want" }, { "Frostbolt", "Slow", "want" }, { "IceBarrier", "Shield" }, { "Shoot", "Wand", "want" },
			{ "ManaShield", "Shield", "want" } },
		old = { { "IceLance", "Moving", "old" }, { "ArcaneMissiles", "Missile Barrage", "old" }, { "Blizzard", "Not used by this build", "old" } },
	},
	ARCANE = {
		first = { { { "ArcaneBlast", "Frostbolt", "Fireball" }, "Main spell" }, { "ArcaneMissiles", "Missile Barrage, Clearcasting" }, { "FireBlast", "Instant" }, { "ArcaneWrath", "On cooldown" } },
		pull = { { "FireballR1", "Once your Arcane Blast stacks are up: 30 mana", "want" }, { "Pyroblast", "Opener, Presence of Mind, 3 Heating Up" }, { "ArcaneExplosion", "Area, close" } },
		big = { { "ArcanePower", "Burst" }, { "PresenceOfMind", "Instant next cast" }, BOSS, { "Evocation", "Mana back" }, GEMKEY,
			{ "IceBlock", "Emergency" } },
		more = { { { "Frostbolt", "Fireball" }, "Slow, and while your stacks are up" }, { "Blizzard", "Area, channelled" }, { "IceBarrier", "Shield" },
			{ "Shoot", "Wand", "want" }, { "ManaShield", "Shield", "want" } },
		old = { { "IceLance", "Moving", "old" }, { "Fireball", "Not used by this build", "old" }, { "Scorch", "Not used by this build", "old" },
			{ "Flamestrike", "Not used by this build", "old" }, { "BlastWave", "Area, close", "old" } },
	},
}
BUILDS.NONE = BUILDS.FROST
-- Optional: not pressed in a fight, or hardly ever.
local PREP = {
	{ { "IceArmor", "FrostArmor" }, "Armor", "want" }, { "MageArmor", "Armor", "want" }, { "ArcaneIntellect", "Buff", "want" }, { "ArcaneBrilliance", "Group buff", "want" },
	{ "ConjureWater", "Conjure", "want" }, { "ConjureFood", "Conjure", "want" },
	{ "RemoveCurse", "Utility", "want" }, { "SlowFall", "Utility", "want" }, { "WillOfTheForsaken", "Racial", "want" }, { "Cannibalize", "Racial", "want" },
	{ "FireWard", "Ward", "want" }, { "FrostWard", "Ward", "want" }, { "DampenMagic", "Buff", "want" },
}
-- Each gem you can conjure: only when they are not all on one key.
for i, g in ipairs(ME.GEMS) do table.insert(PREP, 6 + i, { g.key, "Mana gem", gem = true }) end
ME.BARS = { utility = UTILITY, builds = BUILDS, prep = PREP }
