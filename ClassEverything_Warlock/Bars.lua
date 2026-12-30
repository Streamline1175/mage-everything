-- Class Everything, Warlock: where Bar swap (BarSwap.lua) puts each spell.
-- Keys 7, 8 and 9: stop it, control, emergency.
local BOSS = { { "Berserking", "BloodFury" }, "Racial burst", "want" }
local BIG = { { "AmplifyCurse", "Then Bane of Agony" }, { "BaneOfDoom", "One big hit after a minute" }, BOSS, { "FelDomination", "A demon at once" }, { "Inferno", "Calls an Infernal", "want" } }
local MORE = { { "Hellfire", "Area, round you" }, { "HealthFunnel", "Heals your demon" }, { "BaneOfHavoc", "On a second enemy" }, { "SoulFire", "Costs a shard" }, { "Banish", "Demons and elementals", "want" }, { "ShadowWard", "Against shadow", "want" }, { "Shoot", "Wand", "want" },
	{ "CurseOfTongues", "It casts slower", "want" }, { "CurseOfWeakness", "It hits softer", "want" }, { "CurseOfRecklessness", "It does not run", "want" }, { "CurseOfExhaustion", "Slows it", "want" }, { "CurseOfIdiocy", "Curse", "want" }, { "DrainMana", "Takes its mana", "want" },
	{ "SearingPain", "Quick, much threat", "want" }, { "ShadowCleave", "Area, close", "want" } }
local LAST = { { "CurseOfTheElements", "It takes more magic damage" }, { "LifeTap", "Health for mana" }, { "DrainSoul", "A shard from a dying one" } }
local function build(first, pull) for _, e in ipairs(LAST) do pull[#pull + 1] = e end return { first = first, pull = pull, big = BIG, more = MORE } end
ClassEverything.BARS = {
	utility = { { "DrainLife", "Heals you" }, { "RainOfFire", "Area" }, { "DeathCoil", "Stops it, heals you" }, { "Fear", "Control" }, { "HowlOfTerror", "They all run" } },
	builds = {
		TREE1 = build({ { { "Wrack", "ShadowBolt" }, "Filler" }, { "Corruption", "Keep it on" }, { "BaneOfAgony", "Keep it on" }, { { "SiphonLife", "Immolate" }, "Keep it on" } }, { { "ShadowBolt", "Shadow Trance" } }),
		TREE2 = build({ { "ShadowBolt", "Filler" }, { "Corruption", "Keep it on" }, { "BaneOfAgony", "Keep it on" }, { "Immolate", "Keep it on" } }, { { "SoulFire", "Opener, Decimation" } }),
		TREE3 = build({ { { "Incinerate", "ShadowBolt" }, "Filler" }, { "Immolate", "First of all" }, { { "Conflagrate", "Corruption" }, "On cooldown" }, { { "Shadowburn", "BaneOfAgony" }, "On cooldown" } }, { { "Corruption", "Keep it on" }, { "BaneOfAgony", "Keep it on" } }),
	},
	prep = { { { "DemonArmor", "DemonSkin" }, "Armor", "want" }, { "SoulLink", "Buff", "want" }, { "SummonImp", "Demon", "want" }, { "SummonVoidwalker", "Demon", "want" }, { "SummonSuccubus", "Demon", "want" }, { "SummonFelhunter", "Demon", "want" }, { "SummonIncubus", "Demon", "want" },
		{ "CreateHealthstone", "Conjure", "want" }, { "CreateSoulstone", "Conjure", "want" }, { "CreateSpellstone", "Conjure", "want" }, { "CreateFirestone", "Conjure", "want" }, { "UnendingBreath", "Buff", "want" }, { "DetectInvisibility", "Buff", "want" }, { "RitualOfSummoning", "Utility", "want" },
		{ "SubjugateDemon", "Control", "want" }, { "Immolate", "Damage", "want" }, { "EyeOfKilrogg", "Utility", "want" }, { "SenseDemons", "Utility", "want" }, { "PortalOfSummoning", "Utility", "want" }, { "RitualOfDoom", "Utility", "want" }, { "WillOfTheForsaken", "Racial", "want" }, { "Cannibalize", "Racial", "want" } },
}
ClassEverything.BARS.builds.NONE = ClassEverything.BARS.builds.TREE3
