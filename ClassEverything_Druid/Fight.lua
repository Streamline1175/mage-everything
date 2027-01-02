-- Class Everything, Druid: what to press, for Balance, Feral (cat and bear)
-- and Restoration. Orders: Method's rotation pages and MaxDPS's simulated
-- loops for WoW Forever, read 27 December 2026.
local ME = ClassEverything
local F, S = ME.Fight, ME.state
local add, keep = F.add, F.keep

local function bearForm() local f = F.form() return f == "BearForm" or f == "DireBearForm" end
local feralForm -- the one you fought in last: "cat" or "bear"
-- The form to fight in: the one you chose, as far as you have learned it. A
-- tank is a bear.
local function wanted()
	local bearIs = ME.FirstKnown("DireBearForm", "BearForm")
	if (feralForm == "bear" or F.role() == "TANK") and bearIs then return bearIs end
	return ME.FirstKnown("CatForm") or bearIs
end

local function caster(heal)
	if ME.Known("MoonkinForm") and F.form() ~= "MoonkinForm" and not heal then add("MoonkinForm", "Your form is off") end
	if F.many(4) then add("Hurricane", "A crowd") end
	if not S.inCombat and not S.moving then add(ME.FirstKnown("Starfire", "Wrath"), "Open with it") end
	if F.grouped() and S.targetElite then keep("FaerieFire", "Less armour, for the group", 3) end
	keep("Moonfire", "Keep it on the target")
	keep("InsectSwarm", "Keep it on the target")
	if ME.Proc("Eclipse") then add("Starfire", "Eclipse - quick cast", true, "again") end
	-- Eclipse: a Wrath, then the Starfires it quickens.
	-- Starfire's first rank is no better than Wrath, and costs twice as much.
	local wrath = F.talent(408248) > 0 or not ME.Known("Starfire") or (UnitLevel("player") or 60) < 24
	F.filler(wrath and "Wrath" or "Starfire", F.talent(408248) > 0 and ME.Known("Starfire") and "Quickens your next Starfires" or "Filler")
end

local function cat()
	local cp = F.combo()
	if F.stealthed() then
		F.say("PROWL")
		add("Ravage", "From behind")
		keep("Pounce", "Stun and a bleed")
		return
	end
	-- An enemy that faces you cannot be shredded.
	local build = (S.aggro and ME.FirstKnown("Claw", "Shred")) or ME.FirstKnown("Shred", "Claw")
	keep("FaerieFire", "Less armour", 3)
	if ME.Proc("OmenCat") then add("Shred", "Omen of Clarity - free", true, "now") end
	if ME.OutOfMana(build) then add("ShiftingPower", "Mana into energy", nil, "now") end
	-- (Before Ferocious Bite, at 24, Rip is all there is to spend them on.)
	if cp >= 4 and (F.long() or not ME.Known("FerociousBite")) then keep("Rip", ("%d combo points"):format(cp)) end
	if cp >= 5 and (not F.long() or F.debuff("Rip") > 4) then add("FerociousBite", ("%d combo points"):format(cp), true) end
	keep("Rake", "Bleed")
	add(build, "Combo points", nil, "again")
end

local function bear()
	if F.lost() then add("Growl", "It is on someone else", true, "now") end
	if F.far() then add("FeralCharge", "Close the gap", nil, "now") add("FeralChargeBear", "Close the gap", nil, "now") end
	local n, left = F.stacks("Lacerate"), F.debuff("Lacerate")
	if n >= 5 and left < 3.5 then add("Lacerate", "Before the five run out", true) end
	keep("FaerieFire", "Less armour, and threat", 3)
	if F.many() then
		keep("DemoralizingRoar", "They hit softer", 3)
		add("Swipe", "Several enemies")
	end
	add("PrimalBite", "On cooldown")
	if n < 5 then add("Lacerate", ("Lacerate %d of 5"):format(n + 1)) end
	if F.long() then keep("DemoralizingRoar", "It hits softer", 3) end
	add("Lacerate", "Threat")
	if not ME.FirstKnown("Lacerate", "PrimalBite") then
		if F.many(2) then add("Swipe", "Hits up to three") end
		add("Maul", "Spend your rage")
		if F.grouped() then keep("DemoralizingRoar", "It hits softer", 3) end
	end
end

local function feral()
	local f = F.form()
	if f == "CatForm" then return cat() end
	if bearForm() then return bear() end
	local want = wanted()
	if want then
		if not S.inCombat then keep("Moonfire", "Pull with it") end
		add(want, "Fight in your form")
		keep("Moonfire", "Keep it on the target")
		return
	end
	caster()
end

local function byForm(list)
	return function(heal)
		local f = F.form()
		if f == "CatForm" then return cat() elseif bearForm() then return bear() end
		return list(heal)
	end
end

F.Kit({
	melee = { "Claw", "Maul" },
	lists = { TREE1 = byForm(caster), TREE2 = feral, TREE3 = byForm(caster), NONE = byForm(caster) },
	combo = function() return F.form() == "CatForm" end,
	buffs = { MarkOfTheWild = 3600, GiftOfTheWild = 3600, Thorns = 600, Barkskin = 15, FrenziedRegeneration = 10, TigersFury = 6 },
	debuffs = { Moonfire = function() return (ME.SpellRank("Moonfire") == 1 and 9 or 12) + (F.talent(1223083) > 0 and 3 or 0) end, InsectSwarm = function() return F.talent(1223083) > 0 and 14 or 12 end,
		FaerieFire = 40, Rake = 9, Rip = 12, Lacerate = 15, DemoralizingRoar = 30, Pounce = 18 },
	stacks = { Lacerate = 5 },
	onGroup = { Rejuvenation = 12, Regrowth = 21, WildGrowth = 7 },
	chans = { Hurricane = true, Tranquility = true },
	builders = { Claw = 1, Shred = 1, Rake = 1, Ravage = 1, Pounce = 1 },
	finishers = { Rip = true, FerociousBite = true },
	interrupts = { "Bash", "FeralCharge", "FeralChargeBear" },
	cooldowns = { "Bash", "FeralCharge", "PrimalBite", "ShiftingPower", "TigersFury", "Enrage", "Swiftmend", "NaturesSwiftness", "Innervate", "Barkskin", "FrenziedRegeneration", "NaturesGrasp", "Dash", "Tranquility" },
	panic = function()
		if bearForm() then return { "FrenziedRegeneration", "Barkskin", "Bash" } end
		if F.form() == "CatForm" then return { "Barkskin", "DireBearForm", "BearForm", "Dash" } end
		return { "Barkskin", "NaturesSwiftness", "Swiftmend", "Regrowth", "HealingTouch", "Rejuvenation" }
	end,
	procs = {
		Eclipse = { key = "Starfire", up = function() return F.talent(408248) > 0 and F.quick("Starfire", 0.8) end, title = "ECLIPSE", text = "Starfire - quick cast" },
		OmenCat = { key = "Shred", up = function() return F.form() == "CatForm" and F.free("Shred") end, title = "OMEN OF CLARITY", text = "Shred - free" },
		OmenHeal = { key = "HealingTouch", up = function() return F.healing() and F.free("HealingTouch") end, title = "OMEN OF CLARITY", text = "Your next heal is free" },
	},
	badge = function()
		if not S.inCombat then return nil end
		if bearForm() and ME.Known("Maul") then return "Maul", 0.35, "Spare rage" end
		if F.healing() and ME.Ready("Innervate") then return "Innervate", 0.35, "Low mana", true end
	end,
	react = function(r)
		if not S.inCombat or not S.hasTarget or not r.burst then return nil end
		if bearForm() and ME.Ready("Enrage") then return F.answer("Enrage", "Free rage") end
		if F.form() == "CatForm" and S.targetElite and ME.Ready("TigersFury") then return F.answer("TigersFury", "More damage") end
	end,
	cast = function(key)
		if key == "CatForm" or key == "BearForm" or key == "DireBearForm" then feralForm = key == "CatForm" and "cat" or "bear" end
	end,
	remind = {
		{ keys = { "MarkOfTheWild", "GiftOfTheWild" }, label = "Mark" },
		{ keys = { "Thorns" }, label = "Thorns", when = function() return not F.grouped() or F.points() == 2 end },
		{ keys = { "MoonkinForm" }, label = "Form", when = function() return F.points() == 1 end, gone = function() return F.form() == nil end },
	},
	tend = function()
		if ME.Proc("OmenHeal") then add("WildGrowth", "Omen of Clarity - free", true) end
	end,
	healAs = "TREE3",
	heals = { TREE3 = {
		{ 0.75, 0.95, { "Rejuvenation", hot = true } },
		{ 0.5, 0.75, { "Regrowth", hot = true }, { "Rejuvenation", hot = true }, "HealingTouch" },
		{ 0.25, 0.5, { "Swiftmend", ready = true, over = { "Rejuvenation", "Regrowth" } }, "HealingTouch" },
		{ 0, 0.25, { "Swiftmend", ready = true, over = { "Rejuvenation", "Regrowth" } }, { "NaturesSwiftness", ready = true }, "Regrowth", "HealingTouch" },
	} },
})
-- Cat Form, at 20: the bear was no choice until then.
ME:Listen("NEW_SPELL", function(key) if key == "CatForm" then feralForm = nil end end)
