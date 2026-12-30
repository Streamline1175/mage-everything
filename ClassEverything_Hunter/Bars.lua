-- Class Everything, Hunter: where Bar swap (BarSwap.lua) puts each spell.
-- Keys 7, 8 and 9: interrupt, trap, drop the threat.
local BOSS = { { "Berserking", "BloodFury" }, "Racial burst", "want" }
local BIG = { { "BestialWrath", "Burst" }, { "RapidFire", "Burst" }, BOSS, { "Readiness", "Resets your cooldowns" }, { "Deterrence", "Emergency" } }
local MORE = { { "MendPet", "Heals your pet" }, { "Disengage", "Out of its reach" }, { "Volley", "Area, channelled" }, { "ConcussiveShot", "Slows it" }, { "ImmolationTrap", "Trap" }, { "ExplosiveTrap", "Trap, area" }, { "FrostTrap", "Trap, slows", "want" },
	{ "ViperSting", "Drains mana", "want" }, { "ScorpidSting", "It hits softer", "want" }, { "BlackArrow", "Damage over time", "want" }, { "TranquilizingShot", "Calms a boss", "want" }, { "ScareBeast", "Beasts run", "want" }, { "DistractingShot", "Taunt", "want" },
	{ "EnchantedFlare", "Utility", "want" }, { "Flare", "Finds stealth", "want" } }
local SHOTS = {
	first = { { { "AimedShot", "ArcaneShot" }, "Main shot" }, { { "SummonHawk", "ArcaneShot" }, "On cooldown" }, { "SerpentSting", "Keep it on" }, { "MultiShot", "Several enemies, moving" } },
	pull = { { "HuntersMark", "Before the first shot" }, { "ArcaneShot", "On cooldown" }, { "SniperShot", "On cooldown" }, { "MongooseBite", "You dodged" }, { "Counterattack", "You parried" } },
	big = BIG, more = MORE }
ClassEverything.BARS = {
	utility = { { "RaptorStrike", "Up close" }, { "WingClip", "Slows it, then step back" }, { "ScatterShot", "Interrupt" }, { "FreezingTrap", "Control" }, { "FeignDeath", "Drops the threat" } },
	builds = { TREE1 = SHOTS, TREE2 = SHOTS, NONE = SHOTS,
		TREE3 = {
			first = { { { "StriderKick", "MongooseBite" }, "On cooldown" }, { "MongooseBite", "Lights up" }, { "Lacerate", "Bleed" }, { { "ExplosiveTrap", "ImmolationTrap" }, "Trap" } },
			pull = { { "HuntersMark", "First of all" }, { "Counterattack", "You parried" }, { { "AimedShot", "ArcaneShot" }, "Shot" }, { "SerpentSting", "Before it reaches you" }, { "MultiShot", "Several enemies" } },
			big = BIG, more = MORE } },
	prep = { { "AspectOfTheHawk", "Aspect", "want" }, { "AspectOfTheMonkey", "Aspect", "want" }, { "AspectOfTheCheetah", "Aspect", "want" }, { "AspectOfTheFalcon", "Aspect", "want" }, { "TrueshotAura", "Buff", "want" }, { "CallPet", "Pet", "want" }, { "RevivePet", "Pet", "want" },
		{ "AspectOfTheBeast", "Aspect", "want" }, { "AspectOfThePack", "Aspect", "want" }, { "AspectOfTheWild", "Aspect", "want" }, { "ArcaneShot", "Shot", "want" }, { "TameBeast", "Pet", "want" }, { "WillOfTheForsaken", "Racial", "want" }, { "Cannibalize", "Racial", "want" } },
}
