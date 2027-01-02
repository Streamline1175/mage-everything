-- Class Everything, Hunter: what to press, for Beast Mastery, Marksmanship
-- and Survival. Orders: Method's rotation pages and MaxDPS's simulated loops
-- for WoW Forever, read 27 December 2026.
local ME = ClassEverything
local F, S = ME.Fight, ME.state
local add, keep = F.add, F.keep

local ASPECTS = { "AspectOfTheHawk", "AspectOfTheBeast", "AspectOfTheMonkey", "AspectOfTheFalcon", "AspectOfTheWild", "AspectOfTheCheetah", "AspectOfThePack" }

local function mark()
	if not S.inCombat or F.long() then keep("HuntersMark", "Before the first shot", 5) end
end

local function shots()
	mark()
	if F.many() and ME.InRange("Volley") ~= false and F.many(4) then add("Volley", "A crowd") end
	-- Multi-Shot and Aimed Shot share a cooldown.
	if F.many(2) or S.moving then add("MultiShot", S.moving and "Can be shot on the move" or "Several enemies") end
	add("AimedShot", "On cooldown")
	if not ME.Known("AimedShot") then add("MultiShot", "On cooldown") end
	add(ME.FirstKnown("SummonHawk", "ArcaneShot"), "On cooldown")
	keep("SerpentSting", "Keep it on the target")
	if not S.inCombat or F.long() then add("SniperShot", "On cooldown") end
	add("ArcaneShot", "On cooldown")
end

local function close()
	add("MongooseBite", F.talent(1310532) > 0 and "Expose Prey, or you dodged" or "You dodged", true, "now")
	add("Counterattack", "You parried", true, "now")
end

local function ranged()
	if F.melee() then
		close()
		add("RaptorStrike", "Up close")
		if S.aggro then keep("WingClip", "Slow it, then step back") end
		return
	end
	shots()
end

local function survival()
	if not F.melee() then shots() return end
	keep("HuntersMark", "Lets Mongoose Bite light up", 5)
	-- Until Strider Kick and Lacerate (30) a trap is half of what you have.
	if F.many(2) and ME.Known("ExplosiveTrap") then add("ExplosiveTrap", "Several enemies", nil, "now")
	elseif F.long() or not ME.FirstKnown("StriderKick", "Lacerate") then add("ImmolationTrap", "On cooldown", nil, "now") end
	add("RaptorStrike", "On cooldown")
	add("StriderKick", "On cooldown")
	close()
	keep("Lacerate", "Bleed")
	if not ME.Known("StriderKick") and S.aggro then keep("WingClip", "Slow it") end
end

F.Kit({
	melee = { "RaptorStrike" },
	lists = { TREE1 = ranged, TREE2 = ranged, TREE3 = survival, NONE = ranged },
	buffs = { TrueshotAura = 1800, RapidFire = 15, BestialWrath = 18 },
	debuffs = { HuntersMark = 120, SerpentSting = 15, Lacerate = 21, WingClip = 10, ScorpidSting = 20, BlackArrow = 30 },
	travel = { SerpentSting = 3 },
	chans = { Volley = true },
	interrupts = { "ScatterShot" },
	cooldowns = { "AimedShot", "SummonHawk", "ArcaneShot", "MultiShot", "SniperShot", "StriderKick", "RaptorStrike", "ScatterShot", "ImmolationTrap", "RapidFire", "BestialWrath",
		"Readiness", "FeignDeath", "Deterrence" },
	panic = { "Deterrence", "FeignDeath", "ScatterShot", "Disengage", "WingClip" },
	react = function(r)
		if not S.inCombat or not S.hasTarget then return nil end
		if r.shields and S.aggro and F.grouped() and ME.Ready("FeignDeath") then return F.answer("FeignDeath", "It is on you - drop the threat", true) end
		if r.burst and F.big() then
			if ME.Ready("BestialWrath") and ME.Bool(UnitExists("pet")) then return F.answer("BestialWrath", "Big fight: more damage") end
			if S.targetElite and ME.Ready("RapidFire") then return F.answer("RapidFire", "Big fight: faster shots") end
		end
	end,
	remind = {
		{ keys = ASPECTS, label = "Aspect", gone = function() return F.form() == nil and F.anyBuff(unpack(ASPECTS)) == false end, tip = "No aspect is on." },
		{ keys = { "TrueshotAura" }, label = "Trueshot" },
		{ keys = { "CallPet" }, label = "Pet", when = function() return F.talent(415370) == 0 and not ME.Bool(IsMounted()) end,
			gone = function() return not ME.Bool(UnitExists("pet")) end, tip = "Your pet is not out." },
	},
})
