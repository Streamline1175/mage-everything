-- Class Everything, Warrior: what to press, for Arms, Fury and Protection.
-- Orders: Method's rotation pages and MaxDPS's simulated loops for WoW
-- Forever, read 27 December 2026.
local ME = ClassEverything
local F, S = ME.Fight, ME.state
local add, keep = F.add, F.keep

local function tanking() return F.points() == 3 or F.form() == "DefensiveStance" or F.role() == "TANK" end

local function opener()
	if not S.inCombat then
		if ME.InRange("Charge") == true then add("Charge", "Open with it: rage and a stun", true, "now") end
	elseif F.far() and ME.InRange("Intercept") == true then add("Intercept", "Out of reach - get back to it", nil, "now") end
end
local function shout() F.keepBuff("BattleShout", "Attack power for the group", 5) end

-- Before Mortal Strike, Bloodthirst or Shield Slam there is only this to
-- spend rage on; later it is the badge for spare rage.
local function early()
	if ME.FirstKnown("MortalStrike", "Bloodthirst", "ShieldSlam") then return end
	if F.many(2) and add("Cleave", "Hits two") then return end
	add("HeroicStrike", "Spend your rage")
end

local function arms()
	opener()
	shout()
	if F.many(2) then add("SweepingStrikes", "Your next swings hit two") end
	add("Execute", "Below 20% health", true, "now")
	add("Overpower", F.talent(1289682) > 0 and "Dodged, or Bloodthrill" or "It dodged", true, "now")
	add("VictoryRush", "Free, and heals you", true, "now")
	if F.many() and F.near(2) then
		add("Whirlwind", "Several enemies", nil, "now")
		keep("ThunderClap", "Several enemies", 3)
	end
	keep("Rend", F.talent(1289682) > 0 and "Bleed: lets Overpower light up" or "Bleed")
	add("Slam", "On cooldown")
	add("SpearingStrike", "On cooldown - gives rage")
	add("MortalStrike", "On cooldown")
	early()
end

local function fury()
	opener()
	shout()
	add("Execute", "Below 20% health", true, "now")
	add("Overpower", "It dodged", true, "now")
	add("VictoryRush", "Free, and heals you", true, "now")
	if F.many(2) and F.near(2) then
		add("Whirlwind", "Several enemies", nil, "now")
		if not ME.Known("Whirlwind") then keep("ThunderClap", "Several enemies", 3) end
	end
	add("Bloodthirst", "On cooldown")
	add("Whirlwind", "On cooldown", nil, "now")
	-- Rend and Whirlwind want different stances.
	if F.form() == "BattleStance" then
		keep("Rend", "Bleed")
		if S.inCombat and ME.Known("Whirlwind") and not ME.OnCooldown("Whirlwind") then add("BerserkerStance", "Whirlwind needs it") end
	end
	early()
end

local function protection()
	opener()
	if F.lost() then add("Taunt", "It is on someone else", true, "now") add("MockingBlow", "It is on someone else", true, "now") end
	if F.many(2) and F.near(2) then keep("ThunderClap", "Threat on all of them", 5) end
	local n, left = F.stacks("SunderArmor"), F.debuff("SunderArmor")
	if n >= 5 and left < 5 then add("SunderArmor", "Before the five run out", true) end
	add("Revenge", "Blocked, dodged or parried", true, "now")
	add("ShieldSlam", "On cooldown")
	add("VictoryRush", "Free, and heals you", nil, "now")
	if n < 5 then add("SunderArmor", ("Sunder %d of 5"):format(n + 1)) end
	shout()
	keep("ThunderClap", "Slows its swings", 5)
	keep("DemoralizingShout", "It hits softer", 5)
	add("SunderArmor", "Threat")
	early()
end

F.Kit({
	melee = { "Rend", "HeroicStrike" },
	lists = {
		TREE1 = function() if F.form() == "DefensiveStance" then protection() else arms() end end,
		TREE2 = function() if F.form() == "DefensiveStance" then protection() else fury() end end,
		TREE3 = protection,
	},
	idle = shout,
	buffs = { BattleShout = 180, ShieldBlock = 7, SweepingStrikes = 20, DeathWish = 30, RecklessSwings = 8, BerserkerRage = 10 },
	debuffs = { Rend = { 9, 12, 15, 18, 21 }, SunderArmor = 30, ThunderClap = { 10, 14, 18, 22, 26, 30 }, DemoralizingShout = 45, MortalStrike = 10, Hamstring = 15 },
	stacks = { SunderArmor = 5 },
	interrupts = { "Pummel", "ShieldBash", "ConcussionBlow" },
	cooldowns = { "Charge", "Intercept", "Pummel", "ShieldBash", "MortalStrike", "Bloodthirst", "ShieldSlam", "Bloodrage", "BerserkerRage",
		"SweepingStrikes", "DeathWish", "Recklessness", "LastStand", "ShieldWall" },
	panic = { "LastStand", "ShieldWall", "VictoryRush", "Retaliation", "IntimidatingShout", "ShieldBlock" },
	-- Rage nobody else needs: Heroic Strike, or Cleave on two. The game shows
	-- the badge above that much rage; the number itself stays hidden.
	badge = function()
		if not S.inCombat then return nil end
		return F.many(2) and ME.Known("Cleave") and "Cleave" or "HeroicStrike", tanking() and (F.many(2) and 0.5 or 0.4) or 0.6, "Spare rage"
	end,
	react = function(r)
		if not S.inCombat or not S.hasTarget then return nil end
		if r.shields and tanking() and S.aggro and F.buff("ShieldBlock") == 0 and ME.Ready("ShieldBlock") then
			return F.answer("ShieldBlock", "Block, and Revenge lights up")
		end
		if r.burst then
			if ME.Ready("Bloodrage") then return F.answer("Bloodrage", "Free rage") end
			if F.points() == 2 and ME.Ready("BerserkerRage") then return F.answer("BerserkerRage", "Rage from hits") end
			if F.big() and S.targetElite and not tanking() then
				if ME.Ready("DeathWish") then return F.answer("DeathWish", "Big fight: more damage") end
				if ME.Ready("RecklessSwings") then return F.answer("RecklessSwings", "Rage, for some of your health") end
			end
		end
	end,
	remind = {
		{ keys = { "DefensiveStance" }, label = "Stance", when = function() return F.points() == 3 or F.role() == "TANK" end,
			gone = function() return F.form() ~= nil and F.form() ~= "DefensiveStance" end, tip = "You tank best in Defensive Stance." },
	},
})
