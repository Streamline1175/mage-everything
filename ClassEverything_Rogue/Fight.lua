-- Class Everything, Rogue: what to press, for Assassination, Combat and
-- Subtlety. Orders: Method's rotation pages and MaxDPS's simulated loops for
-- WoW Forever, read 27 December 2026.
local ME = ClassEverything
local F, S = ME.Fight, ME.state
local add, keep = F.add, F.keep

local function stealth()
	F.say("STEALTH")
	if F.combo() == 0 then add("Premeditation", "Free combo points", true, "now") end
	if F.points() ~= 2 then keep("Garrote", "Opens with a bleed") end
	add("Ambush", "From behind, with a dagger", nil, "now")
	keep("Garrote", "Opens with a bleed")
	add("CheapShot", "Opens with a stun")
	add("SinisterStrike", "Open")
end

local BUILD = { { "Mutilate", "Backstab", "Hemorrhage", "SinisterStrike" }, { "Hemorrhage", "SinisterStrike" }, { "Hemorrhage", "Backstab", "SinisterStrike" } }
-- Usable apart from energy: Mutilate wants two daggers.
local function can(key)
	if not ME.Known(key) then return false end
	local ok, why = ME.Ready(key)
	return ok or why == "mana"
end
local function builder()
	for _, key in ipairs(BUILD[F.points() or 2]) do
		-- (Backstab only from behind: with the enemy on you that is out.)
		if can(key) and not (key == "Backstab" and S.aggro) then return key end
	end
	return "SinisterStrike"
end

local function finishers(tree, build)
	local cp = F.combo()
	if cp == 0 then return end
	local worth = F.long() or S.enemies >= 2 -- lives long enough for a bleed
	local full = tree == 1 and build ~= "SinisterStrike" and 4 or 5
	-- Gone: put it back with whatever you have. Running out: only a full
	-- one is worth renewing early.
	if cp >= (worth and 1 or 2) then F.keepBuff("SliceAndDice", "Attack speed", cp >= full and 3 or 0) end
	if worth and tree ~= 2 and cp >= (tree == 3 and 3 or full) then keep("Rupture", "Bleed") end
	if tree == 3 and cp >= 5 and S.targetElite then keep("DeathMark", "Stores your damage") end
	if cp >= full then add("Eviscerate", ("%d combo points"):format(cp), true) end
end

local function fight()
	if F.stealthed() or F.form() == "Stealth" then stealth() return end
	local tree = F.points() or 2
	local build = builder()
	add("Riposte", "You parried", true, "now")
	finishers(tree, build)
	add("Shank", "On cooldown - gives energy")
	if tree == 3 then
		add("GhostlyStrike", "On cooldown")
		-- Ghostly Strike lets Garrote out of stealth for a while.
		keep("Garrote", "Ghostly Strike allows it", 0, "now")
	end
	add(build, "Combo points", nil, "again")
end

-- (Blood Splatter: Rupture lasts 6 seconds longer, Garrote 9.)
local function splatter(more) return F.talent(1329256) > 0 and more or 0 end

F.Kit({
	melee = { "SinisterStrike" },
	lists = { TREE1 = fight, TREE2 = fight, TREE3 = fight, NONE = fight },
	combo = function() return true end,
	-- (Improved Slice and Dice: 15% longer a rank. The game's own list of
	-- your buffs has the last word on when it ends.)
	buffs = { SliceAndDice = function() return (6 + 3 * F.spent()) * (1 + 0.15 * F.talent(14165)) end, BladeFlurry = 15, AdrenalineRush = 15, Evasion = 15, ColdBlood = 1e6 },
	debuffs = { Rupture = function() return 6 + 2 * F.spent() + splatter(6) end, Garrote = function() return 18 + splatter(9) end, DeathMark = 6, Hemorrhage = 15, ExposeArmor = 30 },
	builders = { SinisterStrike = 1, Backstab = 1, Hemorrhage = 1, GhostlyStrike = 1, Mutilate = 2, Ambush = 1, Garrote = 1, CheapShot = 2, Gouge = 1, Premeditation = 2 },
	finishers = { Eviscerate = true, SliceAndDice = true, Rupture = true, DeathMark = true, ExposeArmor = true, KidneyShot = true },
	interrupts = { "Kick", "Gouge", "KidneyShot", "Blind" },
	cooldowns = { "Kick", "Shank", "GhostlyStrike", "Gouge", "KidneyShot", "BladeFlurry", "AdrenalineRush", "ColdBlood", "Premeditation", "Sprint", "Evasion", "Vanish", "Blind", "Preparation" },
	panic = { "Evasion", "Vanish", "Gouge", "Blind", "Sprint" },
	react = function(r)
		if not S.inCombat or not S.hasTarget or not r.burst then return nil end
		if F.many(2) and F.near(2) and ME.Ready("BladeFlurry") then return F.answer("BladeFlurry", "Every hit strikes a second enemy") end
		if S.targetElite then
			if ME.Ready("BladeFlurry") then return F.answer("BladeFlurry", "Big fight: attack speed") end
			if ME.Ready("AdrenalineRush") then return F.answer("AdrenalineRush", "Big fight: twice the energy") end
			if F.combo() >= 4 and F.buff("ColdBlood") == 0 and ME.Ready("ColdBlood") then return F.answer("ColdBlood", "Then Eviscerate: a sure critical") end
		end
	end,
	remind = {
		{ keys = { "SinisterStrike" }, label = "Poison", info = true, icon = "Interface\\Icons\\Ability_Poisons",
			when = function() return (UnitLevel("player") or 1) >= 20 end,
			gone = function() return F.enchanted() == false and F.weapon() or F.weapon(true) and F.enchanted(true) == false end,
			tip = "A weapon has no poison on it. Instant Poison on the main hand, Deadly on the off hand." },
	},
})
