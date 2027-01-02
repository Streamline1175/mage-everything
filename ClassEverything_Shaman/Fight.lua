-- Class Everything, Shaman: what to press, for Elemental, Enhancement and
-- Restoration. Orders: Method's rotation pages and MaxDPS's simulated loops
-- for WoW Forever, read 27 December 2026.
local ME = ClassEverything
local F, S = ME.Fight, ME.state
local add, keep = F.add, F.keep

local TOTEMS = { -- seconds, element
	SearingTotem = { 55, "fire" }, MagmaTotem = { 20, "fire" }, FlametongueTotem = { 300, "fire" }, FrostResistanceTotem = { 300, "fire" },
	StrengthOfEarthTotem = { 300, "earth" }, StoneskinTotem = { 300, "earth" }, StoneclawTotem = { 15, "earth" }, EarthbindTotem = { 45, "earth" }, TremorTotem = { 300, "earth" },
	ManaSpringTotem = { 300, "water" }, HealingStreamTotem = { 300, "water" }, ManaTideTotem = { 13, "water" }, PoisonCleansingTotem = { 300, "water" },
	DiseaseCleansingTotem = { 300, "water" }, FireResistanceTotem = { 300, "water" },
	WindfuryTotem = { 300, "air" }, GraceOfAirTotem = { 300, "air" }, GroundingTotem = { 45, "air" }, NatureResistanceTotem = { 300, "air" }, WindwallTotem = { 300, "air" }, SentryTotem = { 300, "air" },
}
-- Down already, or its place taken by one of yours of the same element.
local function standing(key)
	for other, t in pairs(TOTEMS) do if t[2] == TOTEMS[key][2] and F.totem(other) > 0 then return true end end
	return false
end
local function totem(key, reason) if key and ME.Known(key) and not standing(key) then add(key, reason) end end
local function fireTotem()
	if not S.inCombat then return end
	if F.many() and F.near(2) and ME.Known("MagmaTotem") then
		if F.totem("MagmaTotem") == 0 then add("MagmaTotem", "Several enemies") end
	else totem("SearingTotem", "It shoots by itself") end
end
local function group(...) -- the totems for a longer fight
	if not S.inCombat or not F.long() then return end
	for i = 1, select("#", ...) do totem((select(i, ...)), "For the group") end
end

local function elemental()
	if not S.inCombat then F.filler("LightningBolt", "Open with it") end
	fireTotem()
	if F.many(2) then
		if F.totem("SearingTotem") > 0 or F.totem("MagmaTotem") > 0 then add("FireNova", "Several enemies") end
		add("ChainLightning", "Several enemies")
	end
	keep("FlameShock", "Keep it on the target")
	if ME.Remembered("Mastery") then add("ChainLightning", "Lightning Mastery - no cooldown", true) end
	if S.moving then add("EarthShock", "Can be cast on the move") end
	F.filler("LightningBolt", "Filler")
end

local function enhancement()
	if not S.inCombat then add("LightningBolt", "Pull with it") end
	fireTotem()
	if not F.far() then add("Stormstrike", "On cooldown") end
	if ME.Proc("Maelstrom") then add("LightningBolt", "Maelstrom Weapon - instant", true) end
	if F.many(2) and (F.totem("SearingTotem") > 0 or F.totem("MagmaTotem") > 0) then add("FireNova", "Several enemies") end
	if not ME.Known("Stormstrike") and F.long() then keep("FlameShock", "Keep it on the target") end
	add("EarthShock", "On cooldown")
	group("WindfuryTotem", "StrengthOfEarthTotem", "ManaSpringTotem")
	if not ME.Known("WindfuryTotem") then group("GraceOfAirTotem") end
	-- Out of reach, and while your weapon is all else you have, lightning.
	if F.far() or not ME.Known("EarthShock") or (UnitLevel("player") or 60) < 18 and not F.lowMana(0.5) then F.filler("LightningBolt", F.far() and "Out of reach of your weapon" or "Filler") end
end

local function restoration(heal)
	if heal then group("ManaSpringTotem", "StrengthOfEarthTotem", "WindfuryTotem") return end
	elemental()
end

F.Kit({
	melee = { "Stormstrike" },
	lists = { TREE1 = elemental, TREE2 = enhancement, TREE3 = restoration, NONE = enhancement },
	buffs = { LightningShield = 600, WaterShield = 600 }, oneOf = { { LightningShield = true, WaterShield = true } },
	debuffs = { FlameShock = function() return 12 + 3 * F.talent(16038) end, Stormstrike = 12, FrostShock = 8 },
	onGroup = { Riptide = 15 },
	totems = TOTEMS,
	interrupts = { "EarthShock", "GroundingTotem" },
	cooldowns = { "EarthShock", "Stormstrike", "FireNova", "ChainLightning", "Riptide", "LightningMastery", "RageOfTheFarseer", "NaturesSwiftness", "ManaTideTotem", "GroundingTotem", "StoneclawTotem" },
	panic = { "StoneclawTotem", "LesserHealingWave", "HealingWave", "EarthbindTotem" },
	procs = {
		Maelstrom = { key = "LightningBolt", up = function() return F.talent(408498) > 0 and ME.CastTime("LightningBolt") == 0 end, title = "MAELSTROM WEAPON x5", text = "Lightning Bolt - instant" },
	},
	-- Mana Tide when you run low: the game shows it below that much mana.
	badge = function()
		if S.inCombat and F.points() == 3 and ME.Ready("ManaTideTotem") then return "ManaTideTotem", 0.35, "Low mana", true end
	end,
	react = function(r)
		if not S.inCombat or not S.hasTarget or not r.burst or not F.big() or not S.targetElite then return nil end
		if ME.Ready("LightningMastery") then return F.answer("LightningMastery", "Big fight: faster lightning") end
		if ME.Ready("RageOfTheFarseer") then return F.answer("RageOfTheFarseer", "Big fight: attack speed") end
	end,
	cast = function(key)
		if key == "LightningMastery" then ME.Remember("Mastery", 15) end
		if key == "TotemicRecall" then for k in pairs(TOTEMS) do ME.Forget("T:" .. k) end end
	end,
	remind = {
		{ keys = { "WaterShield", "LightningShield" }, label = "Shield" },
		{ keys = { "WindfuryWeapon", "RockbiterWeapon" }, label = "Weapon", when = function() return (F.points() or 2) == 2 end,
			gone = function() return F.weapon() and F.enchanted() == false end, tip = "No enchant on your weapon." },
		{ keys = { "FlametongueWeapon", "RockbiterWeapon" }, label = "Weapon", when = function() return (F.points() or 2) ~= 2 end,
			gone = function() return F.weapon() and F.enchanted() == false end, tip = "No enchant on your weapon." },
	},
	tend = function() end,
	healAs = "TREE3",
	heals = { TREE3 = {
		{ 0.7, 0.95, { "Riptide", hot = true, ready = true }, { "HealingWave", without = "Riptide" } },
		{ 0.35, 0.7, "HealingWave" },
		{ 0, 0.35, { "NaturesSwiftness", ready = true }, "LesserHealingWave", "HealingWave" },
	} },
})
ME:On("PLAYER_ENTERING_WORLD", function() for k in pairs(TOTEMS) do ME.Forget("T:" .. k) end end)
