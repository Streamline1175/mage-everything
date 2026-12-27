-- Class Everything, Mage: the mage's spells, mana gems and portals, added to
-- the core's catalogue (Spells.lua, which also finds what you know).
local ME = ClassEverything
local Spells = ME.Spells

for key, def in pairs({
	-- Nukes
	Fireball        = { "Fireball", 133 },
	-- Rank 1 on purpose, whatever rank you know: 30 mana. An entry of its
	-- own, only there with the spell it goes with (see arcane() in Rotation).
	FireballR1      = { "Fireball", 133, rank = 1, with = "ArcaneBlast" },
	Frostbolt       = { "Frostbolt", 116 },
	FrostfireBolt   = { "Frostfire Bolt", 401502 },
	ArcaneMissiles  = { "Arcane Missiles", 5143 },
	ArcaneBlast     = { "Arcane Blast", 400574 },
	ArcaneWrath     = { "Arcane Wrath", 1326079 },
	Pyroblast       = { "Pyroblast", 11366 },
	Scorch          = { "Scorch", 2948 },
	FireBlast       = { "Fire Blast", 2136 },
	IceLance        = { "Ice Lance", 1312002, 400640 },
	-- AoE
	ArcaneExplosion = { "Arcane Explosion", 1449 },
	Blizzard        = { "Blizzard", 10 },
	Flamestrike     = { "Flamestrike", 2120 },
	ConeOfCold      = { "Cone of Cold", 120 },
	BlastWave       = { "Blast Wave", 11113 },
	FrostNova       = { "Frost Nova", 122 },
	-- Cooldowns
	Combustion      = { "Combustion", 11129 },
	ArcanePower     = { "Arcane Power", 12042 },
	PresenceOfMind  = { "Presence of Mind", 12043 },
	ColdSnap        = { "Cold Snap", 12472 },
	Evocation       = { "Evocation", 12051 },
	-- Defence / utility
	IceBarrier      = { "Ice Barrier", 11426 },
	IceBlock        = { "Ice Block", 11958 },
	ManaShield      = { "Mana Shield", 1463 },
	FireWard        = { "Fire Ward", 543 },
	FrostWard       = { "Frost Ward", 6143 },
	Blink           = { "Blink", 1953 },
	Counterspell    = { "Counterspell", 2139 },
	Polymorph       = { "Polymorph", 118 },
	-- (the Pig and Turtle variants share the name "Polymorph" in this client)
	PolymorphCow    = { "Polymorph: Cow", 28270 },
	RemoveCurse     = { "Remove Lesser Curse", 475 },
	SlowFall        = { "Slow Fall", 130 },
	-- Buffs
	ArcaneIntellect = { "Arcane Intellect", 1459 },
	ArcaneBrilliance = { "Arcane Brilliance", 23028 },
	FrostArmor      = { "Frost Armor", 168 },
	IceArmor        = { "Ice Armor", 7302 },
	MageArmor       = { "Mage Armor", 6117 },
	DampenMagic     = { "Dampen Magic", 604 },
	AmplifyMagic    = { "Amplify Magic", 1008 },
	-- Conjures
	ConjureWater    = { "Conjure Water", 5504 },
	ConjureFood     = { "Conjure Food", 587 },
	ConjureManaAgate   = { "Conjure Mana Agate", 759 },
	ConjureManaJade    = { "Conjure Mana Jade", 3552 },
	ConjureManaCitrine = { "Conjure Mana Citrine", 10053 },
	ConjureManaRuby    = { "Conjure Mana Ruby", 10054 },
	-- Forever additions
	Study           = { "Study", 1302508 },
	ComprehendScroll = { "Comprehend Scroll", 1296017 },
	-- Proc auras (buff IDs from the Forever 1.60.1 data; the talents that
	-- grant them are 400588 / 400647 / 400624 and share the same names).
	Clearcasting    = { "Clearcasting", 12536 },
	MissileBarrage  = { "Missile Barrage", 400589 },
	FingersOfFrost  = { "Fingers of Frost", 400669 },
	HeatingUp       = { "Heating Up", 400625 },
}) do Spells.DEFS[key] = def end

local Range = ME.Range
-- Spells that are cast at an enemy, checked by range.
Range.HARM = { "FireBlast", "IceLance", "Scorch", "Frostbolt", "Fireball", "FrostfireBolt", "Pyroblast",
	"ArcaneMissiles", "ArcaneBlast", "ArcaneWrath", "Polymorph", "Counterspell", "Shoot" }
-- Damage spells: the longest of these is your casting range.
Range.FILLER = { Frostbolt = true, Fireball = true, FrostfireBolt = true, Pyroblast = true, ArcaneMissiles = true,
	ArcaneBlast = true, Scorch = true }
-- Close-range area spells (no target, so no range check of their own).
Range.CLOSE = { "FrostNova", "ConeOfCold", "ArcaneExplosion", "BlastWave" }
Range.MIDDLE = "FireBlast"

-- Mana gems, biggest first: one of each can be carried, and they share one
-- 2-minute cooldown. least/most: the mana it gives; cost: to conjure it
-- (1.60.1 client data, build 71619).
ME.GEMS = {
	{ item = 8008, key = "ConjureManaRuby", name = "Ruby", level = 58, least = 1000, most = 1200, cost = 1470 },
	{ item = 8007, key = "ConjureManaCitrine", name = "Citrine", level = 48, least = 775, most = 925, cost = 1130 },
	{ item = 5513, key = "ConjureManaJade", name = "Jade", level = 38, least = 550, most = 650, cost = 800 },
	{ item = 5514, key = "ConjureManaAgate", name = "Agate", level = 28, least = 375, most = 425, cost = 530 },
}
-- All of them on one key (Gems.lua).
ME.ALLGEMS = "ManaGems"

-- Teleports / portals (resolved by name like everything else).
Spells.PORTALS = {
	{ city = "Stormwind",     faction = "Alliance", tp = { "Teleport: Stormwind", 3561 },     portal = { "Portal: Stormwind", 10059 } },
	{ city = "Ironforge",     faction = "Alliance", tp = { "Teleport: Ironforge", 3562 },     portal = { "Portal: Ironforge", 11416 } },
	{ city = "Darnassus",     faction = "Alliance", tp = { "Teleport: Darnassus", 3565 },     portal = { "Portal: Darnassus", 11419 } },
	{ city = "Orgrimmar",     faction = "Horde",    tp = { "Teleport: Orgrimmar", 3567 },     portal = { "Portal: Orgrimmar", 11417 } },
	{ city = "Undercity",     faction = "Horde",    tp = { "Teleport: Undercity", 3563 },     portal = { "Portal: Undercity", 11418 } },
	{ city = "Thunder Bluff", faction = "Horde",    tp = { "Teleport: Thunder Bluff", 3566 }, portal = { "Portal: Thunder Bluff", 11420 } },
	{ city = "Dalaran",       faction = "Both",     tp = { "Teleport: Dalaran", 1297659 } }, -- no mage portal exists
}

-- The low rank the build you play uses on purpose: its own key, or nil.
-- (Never offered for an update to a higher rank.)
function ME.CheapKey(spellID)
	if spellID ~= nil and ME.spec == "ARCANE" and spellID == ME.Spell("FireballR1") then return "FireballR1" end
	return nil
end
