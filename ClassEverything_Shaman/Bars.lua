-- Class Everything, Shaman: where Bar swap (BarSwap.lua) puts each spell.
-- Keys 7, 8 and 9: interrupt (Earth Shock), slow them, get away.
local BOSS = { { "Berserking", "BloodFury" }, "Racial burst", "want" }
local TOTEMS = { { "ManaSpringTotem", "Totem" }, { "StrengthOfEarthTotem", "Totem" }, { { "WindfuryTotem", "GraceOfAirTotem" }, "Totem" }, { "MagmaTotem", "Totem, area" }, { "GroundingTotem", "Totem, takes a spell" }, { "TremorTotem", "Totem, against fear" },
	{ "CallOfTheElements", "Several totems at once", "want" }, { "CallOfTheAncestors", "Several totems at once", "want" }, { "CallOfTheSpirits", "Several totems at once", "want" }, { "Purge", "Takes its buffs" }, { "HealingStreamTotem", "Totem", "want" }, { "GraceOfAirTotem", "Totem", "want" },
	{ "FlametongueTotem", "Totem", "want" }, { "StoneskinTotem", "Totem", "want" }, { "PoisonCleansingTotem", "Totem", "want" }, { "DiseaseCleansingTotem", "Totem", "want" }, { "TotemicRecall", "Takes the totems back", "want" } }
local function more(l) for _, e in ipairs(TOTEMS) do l[#l + 1] = e end return l end
local LAST = { { "StoneclawTotem", "Emergency: they hit the totem" } }
local function big(...) local l = { ... } l[#l + 1] = BOSS l[#l + 1] = LAST[1] return l end
local HEAL = { { "LesserHealingWave", "HealingWave" }, "Heal" }
ClassEverything.BARS = {
	utility = { { "FrostShock", "Slows it" }, { "FireNova", "Area, from your fire totem" }, { "EarthShock", "Instant, interrupt" }, { "EarthbindTotem", "Slows all of them" }, { "GhostWolf", "Escape" } },
	builds = {
		TREE1 = {
			first = { { "LightningBolt", "Main spell" }, { "FlameShock", "Keep it on" }, { "ChainLightning", "Several enemies" }, { "SearingTotem", "Totem, shoots by itself" } },
			pull = { HEAL, { "MagmaTotem", "Totem, area" }, { "HealingWave", "Big heal" } },
			big = big({ "LightningMastery", "Burst" }, { "RageOfTheFarseer", "Burst" }, { "NaturesSwiftness", "Instant next cast" }, { "ManaTideTotem", "Mana for the group" }), more = more({ { "ChainHeal", "Heals several", "want" } }) },
		TREE2 = {
			first = { { { "Stormstrike", "LightningBolt" }, "On cooldown" }, { "LightningBolt", "Pull, Maelstrom Weapon" }, { "FlameShock", "Keep it on" }, { "SearingTotem", "Totem, shoots by itself" } },
			pull = { HEAL, { "MagmaTotem", "Totem, area" }, { { "LightningShield", "WaterShield" }, "Shield" } },
			big = big({ "RageOfTheFarseer", "Burst" }, { "LightningMastery", "Burst" }, { "NaturesSwiftness", "Instant next cast" }, { "ManaTideTotem", "Mana for the group" }), more = more({ { "HealingWave", "Big heal" }, { "ChainLightning", "Several enemies", "want" }, { "ChainHeal", "Heals several", "want" } }) },
		TREE3 = {
			first = { { "HealingWave", "Main heal" }, { "LesserHealingWave", "Quick heal" }, { "ChainHeal", "Heals several" }, { "Riptide", "On cooldown" } },
			pull = { { "LightningBolt", "Damage" }, { "FlameShock", "Damage over time" }, { "SearingTotem", "Totem, shoots by itself" } },
			big = big({ "NaturesSwiftness", "Instant next cast" }, { "ManaTideTotem", "Mana for the group" }, { "LightningMastery", "Burst" }, { "RageOfTheFarseer", "Burst" }), more = more({ { { "WaterShield", "LightningShield" }, "Shield" }, { "CurePoison", "Takes off poisons" }, { "CureDisease", "Takes off diseases" }, { "ChainLightning", "Several enemies", "want" } }) },
	},
	prep = { { "WaterShield", "Shield", "want" }, { "LightningShield", "Shield", "want" }, { { "WindfuryWeapon", "RockbiterWeapon" }, "Weapon enchant", "want" }, { "FlametongueWeapon", "Weapon enchant", "want" }, { "FrostbrandWeapon", "Weapon enchant", "want" }, { "RockbiterWeapon", "Weapon enchant", "want" },
		{ "AncestralSpirit", "Brings back the dead", "want" }, { "CurePoison", "Takes off poisons", "want" }, { "CureDisease", "Takes off diseases", "want" }, { "AstralRecall", "Travel", "want" }, { "WaterWalking", "Utility", "want" }, { "WaterBreathing", "Utility", "want" },
		{ "TotemicCall", "Totems", "want" }, { "FireResistanceTotem", "Totem", "want" }, { "FrostResistanceTotem", "Totem", "want" }, { "NatureResistanceTotem", "Totem", "want" }, { "WindwallTotem", "Totem", "want" }, { "SentryTotem", "Totem", "want" }, { "FarSight", "Utility", "want" },
		{ "WillOfTheForsaken", "Racial", "want" }, { "Cannibalize", "Racial", "want" } },
}
ClassEverything.BARS.builds.NONE = ClassEverything.BARS.builds.TREE2
