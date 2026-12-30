-- Class Everything, Priest: where Bar swap (BarSwap.lua) puts each spell.
-- Keys 7, 8 and 9: interrupt, control, drop the threat.
local BOSS = { { "Berserking", "BloodFury" }, "Racial burst", "want" }
local MORE = { { "Shoot", "Wand", "want" }, { "ManaBurn", "Takes its mana", "want" }, { "MindControl", "Control", "want" }, { "ShackleUndead", "Control", "want" }, { "Lightwell", "Heals by itself", "want" }, { "HolyNova", "Area, close", "want" } }
local function more(l) for _, e in ipairs(MORE) do l[#l + 1] = e end return l end
local BIG = { { "InnerFocus", "The next one is free" }, { "PowerInfusion", "Burst for a caster" }, BOSS, { "DesperatePrayer", "Emergency" }, { "FearWard", "Against fear", "want" }, { "ElunesGrace", "Racial", "want" }, { "Feedback", "Racial", "want" },
	{ "DarkSacrifice", "Racial", "want" }, { "DivineGrace", "Racial", "want" }, { "Chastise", "Racial", "want" }, { "ConfoundingFlash", "Racial", "want" }, { "ContingencyPlan", "Racial", "want" } }
local function healer(fourth, ...)
	local pull = { { "Smite", "Damage" }, { "ShadowWordPain", "Damage over time" }, { "DispelMagic", "Takes off magic" }, { "PrayerOfHealing", "Heals the group" }, ... }
	return { first = { { { "GreaterHeal", "Heal", "LesserHeal" }, "Main heal" }, { "FlashHeal", "Quick heal" }, { "Renew", "Heal over time" }, fourth }, pull = pull, big = BIG,
		more = more({ { "MindBlast", "Damage" }, { "HolyFire", "Opener" }, { "ShadowWordDeath", "Damage", "want" }, { { "AbolishDisease", "CureDisease" }, "Takes off diseases" } }) }
end
ClassEverything.BARS = {
	utility = { { "PowerWordShield", "Shield" }, { "PsychicScream", "They run" }, { "Silence", "Interrupt" }, { { "ShackleUndead", "MindControl" }, "Control", "want" }, { "Fade", "Drops the threat" } },
	builds = {
		TREE1 = healer({ "Penance", "On cooldown" }, { "PrayerOfMending", "For the tank" }),
		TREE2 = healer({ "PrayerOfMending", "For the tank" }, { "HolyNova", "Area, close" }, { "Penance", "On cooldown" }),
		TREE3 = {
			first = { { { "MindFlay", "Smite" }, "Filler" }, { "MindBlast", "On cooldown" }, { "ShadowWordPain", "Keep it on" }, { "ShadowWordDeath", "On cooldown, moving" } },
			pull = { { "VampiricEmbrace", "Heals you" }, { "DevouringPlague", "On cooldown" }, { { "FlashHeal", "LesserHeal" }, "Heal" }, { "Renew", "Heal over time" } },
			big = BIG, more = more({ { "Shadowform", "Your form" }, { "DispelMagic", "Takes off magic" }, { "Smite", "Holy damage", "want" }, { "Penance", "On cooldown", "want" }, { { "GreaterHeal", "Heal", "LesserHeal" }, "Big heal", "want" }, { "HolyFire", "Opener", "want" } }) },
		NONE = {
			first = { { "Smite", "Main spell" }, { "MindBlast", "On cooldown" }, { "ShadowWordPain", "Keep it on" }, { { "FlashHeal", "LesserHeal" }, "Heal" } },
			pull = { { "Renew", "Heal over time" } }, big = BIG, more = more({}) },
	},
	prep = { { "PowerWordFortitude", "Buff", "want" }, { "PrayerOfFortitude", "Group buff", "want" }, { "InnerFire", "Buff", "want" }, { "DivineSpirit", "Buff", "want" }, { "PrayerOfSpirit", "Group buff", "want" }, { "ShadowProtection", "Buff", "want" }, { "PrayerOfShadowProtection", "Group buff", "want" },
		{ { "AbolishDisease", "CureDisease" }, "Takes off diseases", "want" }, { "Resurrection", "Brings back the dead", "want" }, { "Levitate", "Utility", "want" }, { "TouchOfWeakness", "Racial", "want" }, { "Shadowguard", "Racial", "want" }, { "Starshards", "Racial", "want" }, { "HexOfWeakness", "Racial", "want" },
		{ "WillOfTheForsaken", "Racial", "want" }, { "Cannibalize", "Racial", "want" }, { "MindVision", "Utility", "want" }, { "MindSoothe", "Utility", "want" } },
}
