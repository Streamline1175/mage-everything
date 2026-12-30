-- Class Everything, Paladin: where Bar swap (BarSwap.lua) puts each spell.
-- Keys 7, 8 and 9: stun, control, emergency.
local BOSS = { { "Berserking", "BloodFury" }, "Racial burst", "want" }
local HEAL = { { "FlashOfLight", "HolyLight" }, "Heal" }
ClassEverything.BARS = {
	utility = { { "Consecration", "Area" }, { "Exorcism", "Undead and demons" }, { "HammerOfJustice", "Stun, stops a cast" }, { { "Repentance", "TurnUndead" }, "Control" }, { { "DivineShield", "DivineProtection" }, "Emergency" } },
	builds = {
		TREE1 = {
			first = { HEAL, { "HolyLight", "Big heal" }, { "HolyShock", "Instant" }, { "Judgement", "On cooldown" } },
			pull = { { { "SealOfWisdom", "SealOfLight", "SealOfRighteousness" }, "Seal" }, { { "Cleanse", "Purify" }, "Takes off debuffs" }, { "HolyStrike", "On cooldown" }, { "HammerOfWrath", "Below 20% health", "want" } },
			big = { { "DivineFavor", "Sure critical heal" }, { "LightsVigil", "For the tank" }, { "LayOnHands", "Emergency" }, { "BlessingOfProtection", "Saves a friend" }, BOSS, { "VoiceOfTruth", "Big cooldown", "want" }, { "TemplarsBulwark", "Emergency", "want" } },
			more = { { "OathOfLight", "For the tank" }, { "BlessingOfFreedom", "Frees a friend" }, { "BlessingOfSacrifice", "Takes a friend's damage", "want" }, { "SealOfRighteousness", "Seal", "want" } } },
		TREE2 = {
			first = { { "HolyStrike", "On cooldown" }, { "Judgement", "On cooldown" }, { { "SealOfFury", "SealOfRighteousness", "SealOfCommand" }, "Seal" }, { "HolyShield", "Block, and damage back" } },
			pull = { { "HammerOfTheRighteous", "On cooldown" }, { "SwiftJudgement", "Keeps the seal" }, { "HammerOfWrath", "Below 20% health" }, HEAL },
			big = { { "TemplarsBulwark", "Emergency" }, { "LayOnHands", "Emergency" }, { "BlessingOfProtection", "Saves a friend" }, BOSS, { "HolyWrath", "Undead and demons, area" }, { "VoiceOfTruth", "Big cooldown", "want" }, { "DivineFavor", "Sure critical", "want" } },
			more = { { "RighteousFury", "Threat" }, { "HolyShock", "On cooldown" }, { "SealOfRighteousness", "Seal" }, { "HolyLight", "Big heal", "want" }, { "SealOfWisdom", "Seal, for mana", "want" }, { "SealOfLight", "Seal", "want" }, { "BlessingOfFreedom", "Frees you or a friend", "want" } } },
		TREE3 = {
			first = { { "HolyStrike", "On cooldown" }, { "Judgement", "On cooldown" }, { { "SealOfCommand", "SealOfRighteousness" }, "Seal" }, { "HammerOfWrath", "Below 20% health" } },
			pull = { { "SwiftJudgement", "Keeps the seal" }, { "HolyShock", "On cooldown" }, HEAL, { "HammerOfTheRighteous", "On cooldown", "want" } },
			big = { { "DivineFavor", "Sure critical", "want" }, BOSS, { "LayOnHands", "Emergency" }, { "BlessingOfProtection", "Saves a friend" }, { "HolyWrath", "Undead and demons, area" }, { "VoiceOfTruth", "Big cooldown", "want" }, { "TemplarsBulwark", "Emergency", "want" } },
			more = { { "SealOfRighteousness", "Seal" }, { "SealOfTheCrusader", "Seal", "want" }, { "HolyLight", "Big heal", "want" }, { "BlessingOfFreedom", "Frees you or a friend" }, { "SealOfWisdom", "Seal, for mana", "want" }, { "SealOfLight", "Seal", "want" } } },
	},
	prep = { { "BlessingOfMight", "Blessing", "want" }, { "BlessingOfWisdom", "Blessing", "want" }, { "BlessingOfKings", "Blessing", "want" }, { "GreaterBlessingOfMight", "Blessing", "want" }, { "GreaterBlessingOfWisdom", "Blessing", "want" },
		{ "GreaterBlessingOfKings", "Blessing", "want" }, { "DevotionAura", "Aura", "want" }, { "RetributionAura", "Aura", "want" }, { "ConcentrationAura", "Aura", "want" }, { { "Cleanse", "Purify" }, "Takes off debuffs", "want" },
		{ "Redemption", "Brings back the dead", "want" }, { "SealOfJustice", "Seal", "want" }, { "BlessingOfSacrifice", "Takes a friend's damage", "want" }, { "RighteousFury", "Threat", "want" }, { { "SummonCharger", "SummonWarhorse" }, "Mount", "want" },
		{ "TurnUndead", "Undead run", "want" }, { "DivineIntervention", "Saves a friend, you die", "want" }, { "FireResistanceAura", "Aura", "want" }, { "FrostResistanceAura", "Aura", "want" }, { "ShadowResistanceAura", "Aura", "want" },
		{ "WillOfTheForsaken", "Racial", "want" }, { "Cannibalize", "Racial", "want" } },
}
ClassEverything.BARS.builds.NONE = ClassEverything.BARS.builds.TREE3
