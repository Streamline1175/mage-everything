-- Class Everything, Druid: where Bar swap (BarSwap.lua) puts each spell.
-- The main bar is another one as a cat and as a bear (Moonkin and Tree Form
-- keep the one of a caster); each gets what you press there, Bars 2 and 3
-- what every form shares. Keys 7, 8 and 9: interrupt, control, charge or get
-- away.
local BOSS = { { "Berserking", "BloodFury" }, "Racial burst", "want" }
local FORMS = { { "CatForm", "Form" }, { { "DireBearForm", "BearForm" }, "Form" }, { "TravelForm", "Form" }, { "AquaticForm", "Form", "want" } }
local CURE = { { "AbolishPoison", "CurePoison" }, "Takes off poisons" }
local function more(l) for i, e in ipairs(FORMS) do table.insert(l, i, e) end return l end
local function big(...)
	local l = { ... }
	for _, e in ipairs({ { "Barkskin", "Emergency" }, { "Innervate", "Mana back" }, BOSS, { "Tranquility", "Heals the group" }, { "Rebirth", "Brings back the dead in a fight" }, { "NaturesGrasp", "Roots who hits you", "want" } }) do l[#l + 1] = e end
	return l
end
ClassEverything.BARS = {
	change = "form",
	pages = {
		CASTER = { first = 1, name = "no form", short = "No form", list = {
			{ "Moonfire", "Pull, damage over time" }, { "HealingTouch", "Heal" }, { "Regrowth", "Heal" }, { "Rejuvenation", "Heal over time" }, { "EntanglingRoots", "Root" }, { "Wrath", "Damage" }, CURE, { "Hibernate", "Control" }, { "Starfire", "Damage" },
			{ "RemoveCurse", "Takes off curses" }, { "Hurricane", "Area, channelled", "want" }, { "Swiftmend", "Instant heal" } } },
		CAT = { first = 73, name = "Cat Form", short = "Cat Form", needs = { "CatForm" }, list = {
			{ { "Shred", "Claw" }, "Combo points" }, { "Rake", "Bleed" }, { "Rip", "Finisher: bleed" }, { "FerociousBite", "Finisher" }, { "FaerieFire", "Less armour" }, { "TigersFury", "More damage" }, { "FeralCharge", "Interrupt, back to it" }, { "Pounce", "From Prowl: stun" }, { "Dash", "Escape" },
			{ "Claw", "Combo points from the front" }, { "Prowl", "Before the pull" }, { "Ravage", "From Prowl, from behind" }, { "ShiftingPower", "Mana into energy" }, { "Cower", "Less threat", "want" } } },
		BEAR = { first = 97, name = "Bear Form", short = "Bear Form", needs = { "DireBearForm", "BearForm" }, list = {
			{ { "Lacerate", "Maul" }, "Threat" }, { { "PrimalBite", "Swipe" }, "On cooldown" }, { "Swipe", "Several enemies" }, { "Maul", "Spare rage" }, { "DemoralizingRoar", "They hit softer" }, { "FaerieFire", "Less armour, threat" }, { "Bash", "Stun, stops a cast" }, { "Growl", "It is on someone else" },
			{ { "FeralChargeBear", "FeralCharge" }, "Back to it" }, { "Enrage", "Rage" }, { "FrenziedRegeneration", "Emergency" }, { "ChallengingRoar", "All of them on you", "want" } } },
	},
	builds = {
		TREE1 = { base = { "CASTER" }, pages = { CASTER = {
				{ "Wrath", "Main spell" }, { "Starfire", "Second spell, Eclipse" }, { "Moonfire", "Keep it on" }, { "InsectSwarm", "Keep it on" }, { "EntanglingRoots", "Root" }, { "Hurricane", "Area, channelled" }, { "FaerieFire", "Less armour" }, { "Hibernate", "Control" }, { { "Regrowth", "HealingTouch" }, "Heal" },
				{ "Rejuvenation", "Heal over time" }, { "HealingTouch", "Big heal" } } },
			big = big({ "NaturesSwiftness", "Instant next cast" }), more = more({ { "MoonkinForm", "Your form" }, { "RemoveCurse", "Takes off curses" }, CURE }) },
		TREE2 = { base = { "CAT", "BEAR", "CASTER" }, big = big(), more = more({ { "NaturesSwiftness", "Instant next cast", "want" } }) },
		TREE3 = { base = { "CASTER" }, pages = { CASTER = {
				{ "HealingTouch", "Main heal" }, { "Regrowth", "Quick heal" }, { "Rejuvenation", "Heal over time" }, { "Swiftmend", "Instant heal" }, { "EntanglingRoots", "Root" }, { "WildGrowth", "Heals several" }, { "RemoveCurse", "Takes off curses" }, { "Hibernate", "Control" }, { "Moonfire", "Damage over time" },
				CURE, { "Wrath", "Damage" }, { "InsectSwarm", "Damage over time" }, { "Starfire", "Damage", "want" } } },
			big = big({ "NaturesSwiftness", "Instant next cast" }), more = more({ { "Hurricane", "Area, channelled", "want" } }) },
	},
	prep = { { "MarkOfTheWild", "Buff", "want" }, { "GiftOfTheWild", "Group buff", "want" }, { "Thorns", "Buff", "want" }, { "FaerieFire", "Less armour", "want" }, { "Revive", "Brings back the dead", "want" }, { "TeleportMoonglade", "Travel", "want" }, { "SootheAnimal", "Beasts look away", "want" }, { "TrackHumanoids", "Tracking", "want" },
		{ "WillOfTheForsaken", "Racial", "want" }, { "Cannibalize", "Racial", "want" } },
}
ClassEverything.BARS.builds.NONE = ClassEverything.BARS.builds.TREE1
