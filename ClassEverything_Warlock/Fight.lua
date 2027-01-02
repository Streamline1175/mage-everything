-- Class Everything, Warlock: what to press, for Affliction, Demonology and
-- Destruction. Orders: Method's rotation pages and MaxDPS's simulated loops
-- for WoW Forever, read 27 December 2026.
local ME = ClassEverything
local F, S = ME.Fight, ME.state
local add, keep = F.add, F.keep

local function nightfall() if ME.Proc("Nightfall") then add("ShadowBolt", "Shadow Trance - instant", true) end end
local function curse() if F.long() then keep("CurseOfTheElements", "The target takes more magic damage", 10) end end
-- A boss lives long enough for Bane of Doom's one big hit.
local function bane()
	if S.targetElite and F.grouped() and ME.Known("BaneOfDoom") and F.points() ~= 1 then
		if F.debuff("BaneOfAgony") == 0 then keep("BaneOfDoom", "One big hit after a minute") end
		if F.debuff("BaneOfDoom") > 0 then return end
		if ME.Ready("BaneOfDoom") then return end
	end
	keep("BaneOfAgony", "Keep it on the target")
end
local function crowd()
	if S.enemies == 2 then keep("BaneOfHavoc", "On the other enemy: it takes a share of all you deal") end
	if F.many() then
		F.say("AOE")
		add("RainOfFire", "Several enemies")
		if F.near(3) then add("Hellfire", "They are all around you") end
	end
end

local function affliction()
	nightfall()
	curse()
	keep("Corruption", "Keep it on the target")
	bane()
	keep("SiphonLife", "Heals you as it ticks")
	crowd()
	if not ME.Known("Wrack") then keep("Immolate", "Keep it on the target") end
	-- Soul Siphon, before Wrack: by yourself the drain hits nearly as hard as
	-- the bolt, and gives you the health for Life Tap.
	if not ME.Known("Wrack") and F.talent(17804) > 0 and not F.grouped() and F.debuff("Corruption") > 0 then F.filler("DrainLife", "Filler - and it heals you") end
	F.filler(ME.FirstKnown("Wrack", "ShadowBolt"), "Filler")
end

local function demonology()
	nightfall()
	curse()
	if not S.inCombat then add("SoulFire", "Open with it - needs a shard", nil, "now") end
	if ME.Proc("Decimation") then add("SoulFire", "Decimation - quick cast", true, "now") end
	keep("Corruption", "Keep it on the target")
	bane()
	keep("Immolate", "Keep it on the target")
	crowd()
	F.filler("ShadowBolt", "Filler")
end

local function destruction()
	nightfall()
	curse()
	crowd()
	keep("Immolate", "First: Conflagrate and Incinerate need it")
	-- It uses up your Immolate, until Shadow and Flame leaves it there.
	local burns = F.debuff("Immolate")
	if burns > 0 then
		if F.talent(426316) >= 5 then add("Conflagrate", "On cooldown", nil, "now")
		elseif burns < 4 then add("Conflagrate", "Your Immolate runs out - use it up", nil, "now") end
	end
	if F.long() or S.moving then add("Shadowburn", "On cooldown - costs a shard", nil, "now") end
	keep("Corruption", "Keep it on the target")
	bane()
	F.filler(ME.FirstKnown("Incinerate", "ShadowBolt"), "Filler")
end

F.Kit({
	lists = { TREE1 = affliction, TREE2 = demonology, TREE3 = destruction, NONE = destruction },
	buffs = { DemonArmor = 1800, DemonSkin = 1800, AmplifyCurse = 30, ShadowWard = 30, SoulLink = 1e6 },
	debuffs = { Corruption = { 12, 15, 18 }, BaneOfAgony = 24, BaneOfDoom = 60, BaneOfHavoc = 300, CurseOfTheElements = 300, SiphonLife = 30, Immolate = 15, Shadowburn = 8,
		CurseOfWeakness = 120, CurseOfRecklessness = 120, CurseOfTongues = 30 },
	chans = { Wrack = "clip", -- six seconds; the others are worth finishing
		 DrainLife = true, DrainMana = true, DrainSoul = true, RainOfFire = true, Hellfire = true, HealthFunnel = true },
	interrupts = { "DeathCoil" },
	cooldowns = { "Conflagrate", "Shadowburn", "SoulFire", "DrainLife", "AmplifyCurse", "BaneOfDoom", "DeathCoil", "HowlOfTerror", "ShadowWard", "FelDomination" },
	panic = { "DeathCoil", "HowlOfTerror", "DrainLife", "Fear" },
	procs = {
		Nightfall = { key = "ShadowBolt", up = function() return ME.CastTime("ShadowBolt") == 0 or F.quick("ShadowBolt", 0.45) end, title = "SHADOW TRANCE", text = "Shadow Bolt - instant" },
		Decimation = { key = "SoulFire", up = function() return F.talent(440870) > 0 and F.quick("SoulFire", 0.7) end, title = "DECIMATION", text = "Soul Fire - quick cast" },
	},
	badge = function()
		if S.inCombat and ME.Known("LifeTap") then return "LifeTap", 0.3, "Low mana", true end
	end,
	react = function(r)
		if not S.hasTarget or not S.inCombat then return nil end
		if r.evocation and F.lowMana(0.3) and ME.Ready("LifeTap") then return F.answer("LifeTap", "Low mana - your health for mana") end
		if r.burst and S.targetElite and F.points() == 1 and ME.Ready("AmplifyCurse") and F.debuff("BaneOfAgony") == 0 then
			return F.answer("AmplifyCurse", "Then Bane of Agony: it hits harder")
		end
	end,
	remind = {
		{ keys = { "DemonArmor", "DemonSkin" }, label = "Armor" },
		{ keys = { "SummonVoidwalker", "SummonImp" }, label = "Demon", when = function() return not ME.Bool(IsMounted()) and not ME.Remembered("Sacrificed") end,
			gone = function() return not ME.Bool(UnitExists("pet")) end, tip = "No demon is out. (Not shown for half an hour after Demonic Sacrifice.)" },
		{ keys = { "CreateHealthstone" }, label = "Healthstone", gone = function()
			local n = 0
			for _, id in ipairs({ 5512, 19004, 19005, 5511, 19006, 19007, 5509, 19008, 19009, 5510, 19010, 19011, 9421, 19012, 19013 }) do n = n + (ME.Plain((ME.Try(C_Item.GetItemCount, id)), 0) or 0) end
			return n == 0 and ME.Ready("CreateHealthstone")
		end, tip = "You carry no healthstone. Making one costs a soul shard." },
	},
})
ME:On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, id) if unit == "player" and ME.Plain(id) == 18788 then ME.Remember("Sacrificed", 1800) end end)
