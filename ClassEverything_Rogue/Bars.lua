-- Class Everything, Rogue: where Bar swap (BarSwap.lua) puts each spell.
-- In stealth the main bar is another one: it gets the openers. Keys 7, 8
-- and 9: interrupt, control, emergency.
local BOSS = { { "Berserking", "BloodFury" }, "Racial burst", "want" }
local BIG = { { "BladeFlurry", "Burst, hits two" }, { "AdrenalineRush", "Burst" }, { "ColdBlood", "Sure critical" }, BOSS, { "Vanish", "Emergency, back to stealth" }, { "Blind", "Control" }, { "Sprint", "Escape" }, { "Preparation", "Resets your cooldowns" } }
local MORE = { { "Stealth", "Before the pull" }, { "KidneyShot", "Stun" }, { "Backstab", "From behind, with a dagger", "want" }, { "SinisterStrike", "Combo points", "want" }, { "Feint", "Less threat", "want" }, { "ExposeArmor", "Less armour", "want" },
	{ "ShurikenToss", "At range", "want" }, { "QuickDraw", "At range", "want" }, { "Distract", "Turns them round", "want" } }
local OUT = { { "Kick", "Interrupt" }, { "Gouge", "Control" }, { "Evasion", "Emergency" } }
local function build(main, fourth, pull)
	local list = { main, { "Eviscerate", "Finisher" }, { "SliceAndDice", "Finisher: attack speed" }, fourth, { "Rupture", "Finisher: bleed" }, { "Shank", "Gives energy" }, unpack(OUT) }
	for _, e in ipairs(pull) do list[#list + 1] = e end
	return { base = { "NORMAL" }, pages = { NORMAL = list }, big = BIG, more = MORE }
end
ClassEverything.BARS = {
	change = "stealth",
	pages = {
		NORMAL = { first = 1, name = "no stealth", short = "" },
		STEALTH = { first = 73, name = "stealth", short = "Stealth", needs = { "Stealth" }, list = {
			{ "Ambush", "From behind, with a dagger" }, { "Garrote", "Opens with a bleed" }, { "CheapShot", "Opens with a stun" }, { "Premeditation", "Free combo points" }, { "SinisterStrike", "Opens all the same" }, { "Shadowstrike", "Opener", "want" },
			{ "Distract", "Turns them round", "want" }, { "Sap", "Control" }, { "Sprint", "Gets you there", "want" } } },
	},
	builds = {
		TREE1 = build({ { "Mutilate", "Backstab", "SinisterStrike" }, "Combo points" }, { "SinisterStrike", "Combo points from the front" }, { { "KidneyShot", "Stun" }, { "Riposte", "You parried" } }),
		TREE2 = build({ "SinisterStrike", "Combo points" }, { "Riposte", "You parried" }, { { "KidneyShot", "Stun" } }),
		TREE3 = build({ { "Hemorrhage", "SinisterStrike" }, "Combo points" }, { "GhostlyStrike", "On cooldown" }, { { "DeathMark", "Finisher: stores damage" }, { "KidneyShot", "Stun" }, { "Garrote", "Ghostly Strike allows it", "want" }, { "Riposte", "You parried" } }),
	},
	prep = { { "WillOfTheForsaken", "Racial", "want" }, { "Cannibalize", "Racial", "want" } },
}
ClassEverything.BARS.builds.NONE = ClassEverything.BARS.builds.TREE2
