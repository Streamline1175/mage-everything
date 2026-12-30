-- Class Everything, Warrior: where Bar swap (BarSwap.lua) puts each spell.
-- A warrior's main bar is another one in every stance; each gets what you
-- press there. Keys 7, 8 and 9: interrupt, control, charge or taunt.
local BOSS = { { "Berserking", "BloodFury" }, "Racial burst", "want" }
local STANCES = { { "BattleStance", "Stance", "want" }, { "DefensiveStance", "Stance", "want" }, { "BerserkerStance", "Stance", "want" } }
local function more(l) for _, e in ipairs(STANCES) do l[#l + 1] = e end return l end
ClassEverything.BARS = {
	change = "stance",
	pages = {
		BATTLE = { first = 73, name = "Battle Stance", short = "Battle", needs = { "BattleStance" }, list = {
			{ { "MortalStrike", "Bloodthirst", "HeroicStrike" }, "Main hit" }, { "Overpower", "It dodged" }, { "Slam", "On cooldown", "want" }, { "Rend", "Bleed" },
			{ "Execute", "Below 20% health" }, { "ThunderClap", "Area, slows its swings" }, { "ShieldBash", "Interrupt, with a shield" }, { "Hamstring", "Slows it" }, { "Charge", "Opener" },
			{ "HeroicStrike", "Spare rage" }, { "VictoryRush", "After a kill" }, { "SpearingStrike", "On cooldown" }, { "SweepingStrikes", "Your swings hit two" }, { "Cleave", "Hits two" } } },
		DEFENSIVE = { first = 85, name = "Defensive Stance", short = "Defensive", needs = { "DefensiveStance" }, list = {
			{ { "ShieldSlam", "Bloodthirst", "MortalStrike", "SunderArmor" }, "Main hit" }, { "Revenge", "After a block, dodge or parry" }, { "SunderArmor", "Threat" }, { "ShieldBlock", "Block" },
			{ "DemoralizingShout", "They hit softer" }, { "ThunderClap", "Area, slows their swings" }, { "ShieldBash", "Interrupt" }, { { "ConcussionBlow", "Disarm" }, "Control" }, { "Taunt", "It is on someone else" },
			{ "HeroicStrike", "Spare rage" }, { "Cleave", "Hits two" }, { "VictoryRush", "After a kill" }, { "Disarm", "Takes its weapon", "want" } } },
		BERSERKER = { first = 97, name = "Berserker Stance", short = "Berserker", needs = { "BerserkerStance" }, list = {
			{ { "Bloodthirst", "MortalStrike", "ShieldSlam", "HeroicStrike" }, "Main hit" }, { "Whirlwind", "On cooldown, area" }, { "Slam", "On cooldown", "want" }, { "HeroicStrike", "Spare rage" },
			{ "Execute", "Below 20% health" }, { "Cleave", "Hits two" }, { "Pummel", "Interrupt" }, { "Hamstring", "Slows it" }, { "Intercept", "Back to it" },
			{ "BerserkerRage", "Rage, and no fear" }, { "VictoryRush", "After a kill" }, { "SunderArmor", "Less armour", "want" } } },
	},
	builds = {
		TREE1 = { base = { "BATTLE" },
			big = { { "DeathWish", "Burst" }, BOSS, { "LastStand", "Emergency" }, { "IntimidatingShout", "Emergency: they run" }, { "Retaliation", "Many attackers", "want" }, { "ShieldWall", "Emergency", "want" }, { "Recklessness", "Burst", "want" } },
			more = more({ { "BattleShout", "Attack power" }, { "Bloodrage", "Free rage" }, { "DemoralizingShout", "They hit softer", "want" }, { "SunderArmor", "Less armour", "want" }, { "PiercingHowl", "Slows all of them", "want" } }) },
		TREE2 = { base = { "BERSERKER", "BATTLE" },
			big = { { "DeathWish", "Burst" }, { "RecklessSwings", "Rage for health" }, BOSS, { "Recklessness", "Burst" }, { "IntimidatingShout", "Emergency: they run" }, { "LastStand", "Emergency" }, { "Retaliation", "Many attackers", "want" }, { "ShieldWall", "Emergency", "want" } },
			more = more({ { "BattleShout", "Attack power" }, { "Bloodrage", "Free rage" }, { "PiercingHowl", "Slows all of them" }, { "DemoralizingShout", "They hit softer", "want" }, { "SunderArmor", "Less armour", "want" } }) },
		TREE3 = { base = { "DEFENSIVE", "BATTLE" },
			big = { { "ShieldWall", "Emergency" }, { "LastStand", "Emergency" }, BOSS, { "ChallengingShout", "All of them on you" }, { "IntimidatingShout", "Emergency: they run" }, { "Retaliation", "Many attackers", "want" }, { "DeathWish", "Burst", "want" }, { "Recklessness", "Burst", "want" } },
			more = more({ { "BattleShout", "Attack power" }, { "Bloodrage", "Free rage" }, { "ConcussionBlow", "Stun" }, { "PiercingHowl", "Slows all of them", "want" } }) },
		NONE = { base = { "BATTLE" }, big = { BOSS }, more = more({ { "BattleShout", "Attack power" }, { "Bloodrage", "Free rage" }, { "DemoralizingShout", "They hit softer", "want" }, { "SunderArmor", "Less armour", "want" } }) },
	},
	prep = { { "MockingBlow", "It is on someone else", "want" }, { "ChallengingShout", "All of them on you", "want" }, { "ValorOfAzeroth", "Utility", "want" }, { "WillOfTheForsaken", "Racial", "want" }, { "Cannibalize", "Racial", "want" } },
}
