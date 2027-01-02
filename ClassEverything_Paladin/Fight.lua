-- Class Everything, Paladin: what to press, for Holy, Protection and
-- Retribution. Orders: Method's rotation pages and MaxDPS's simulated loops
-- for WoW Forever, read 27 December 2026.
local ME = ClassEverything
local F, S = ME.Fight, ME.state
local add = F.add

local SEALS = { "SealOfRighteousness", "SealOfCommand", "SealOfFury", "SealOfLight", "SealOfWisdom", "SealOfJustice", "SealOfTheCrusader" }
local isSeal = {}
for _, k in ipairs(SEALS) do isSeal[k] = true end
local BLESSINGS = { "BlessingOfMight", "BlessingOfWisdom", "BlessingOfKings", "GreaterBlessingOfMight", "GreaterBlessingOfWisdom", "GreaterBlessingOfKings" }
local AURAS = { "DevotionAura", "RetributionAura", "ConcentrationAura", "FireResistanceAura", "FrostResistanceAura", "ShadowResistanceAura" }

-- Judgement can only be cast with a seal on you, and the game says whether
-- it can: the surest sign there is.
local function sealed()
	local ok, why = ME.Ready("Judgement")
	if ok or why == "cooldown" then return true end
	if why == "unusable" then return false end
	return F.anyBuff(unpack(SEALS))
end
local function seal(key, reason)
	if sealed() == false then add(key, reason) end
end

-- Righteousness and Command are within a few percent of each other: the one
-- you cast yourself is kept.
local chosen
local function damageSeal() return chosen and ME.Known(chosen) and chosen or ME.FirstKnown("SealOfRighteousness", "SealOfCommand") end
local evil = function() return F.isType(3, 6) end
local function consecrate(reason) if F.near(1) and not F.lowMana(0.35) then add("Consecration", reason) end end

-- Tanking, whatever your talents are: the group says so, or Righteous Fury
-- is on and there is somebody to keep safe, or a shield to do it with.
local function tanking()
	return F.role() == "TANK" or (F.buff("RighteousFury") or 0) > 0 and (F.grouped() or ME.Known("HolyShield"))
end
local protection

local function retribution()
	if tanking() then protection() return end
	add("HammerOfWrath", "Below 20% health", true, "now")
	seal(damageSeal(), "Your seal is gone")
	if F.many() then consecrate("Several enemies") end
	add("HolyStrike", "On cooldown")
	add("Judgement", "On cooldown", nil, "now")
	add("SwiftJudgement", "A judgement that keeps the seal", nil, "now")
	if evil() then add("Exorcism", "Undead or demon", nil, "now") end
	add("HolyShock", "On cooldown")
	consecrate("With mana to spare")
end

function protection()
	if S.aggro or S.enemies >= 2 then add("HolyShield", "Block, and damage back") end
	F.keepBuff("RighteousFury", "Threat", 0)
	seal(F.grouped() and ME.FirstKnown("SealOfFury", "SealOfRighteousness") or damageSeal(), "Your seal is gone")
	if F.many(2) then consecrate("Threat on all of them") end
	if F.lost() and F.anyBuff("SealOfFury") then add("Judgement", "It is on someone else - this taunts", true, "now") end
	if F.many() then add("HammerOfTheRighteous", "Hits four of them", nil, "now") end
	add("HolyStrike", "On cooldown")
	add("HammerOfTheRighteous", "On cooldown", nil, "now")
	add("Judgement", "On cooldown", nil, "now")
	add("HolyShock", "On cooldown")
	add("HammerOfWrath", "Below 20% health", nil, "now")
	if evil() then add("Exorcism", "Undead or demon", nil, "now") end
	consecrate("With mana to spare")
end

local function holy(heal)
	if heal then
		-- Between heals: Light (or Wisdom) on the target for the group.
		if F.debuff("Judgement") == 0 then
			local key = ME.FirstKnown("SealOfWisdom", "SealOfLight")
			if key and sealed() == false then add(key, "To judge it for the group") elseif key then add("Judgement", "Keeps it on the target", nil, "now") end
		end
		return
	end
	if tanking() then protection() return end
	add("HammerOfWrath", "Below 20% health", true, "now")
	seal(damageSeal(), "Your seal is gone")
	add("Judgement", "On cooldown", nil, "now")
	add("HolyShock", "On cooldown")
	add("HolyStrike", "On cooldown")
	if evil() then add("Exorcism", "Undead or demon", nil, "now") end
	consecrate("With mana to spare")
end

local buffs = { RighteousFury = 1800, HolyShield = 10, DivineFavor = 1e6 }
for _, k in ipairs(SEALS) do buffs[k] = 30 end
for _, k in ipairs(BLESSINGS) do buffs[k] = 3600 end

F.Kit({
	melee = { "HolyStrike" },
	lists = { TREE1 = holy, TREE2 = protection, TREE3 = retribution, NONE = retribution },
	idle = function() seal(damageSeal(), "Before the pull") end,
	buffs = buffs, oneOf = { isSeal },
	debuffs = { Judgement = 40 },
	onGroup = { OathOfLight = 3600, LightsVigil = 30 },
	interrupts = { "HammerOfJustice", "Repentance" },
	cooldowns = { "Judgement", "HolyStrike", "HolyShock", "HolyShield", "Consecration", "HammerOfTheRighteous", "SwiftJudgement", "HammerOfJustice", "Repentance",
		"DivineFavor", "LightsVigil", "BlessingOfProtection", "TemplarsBulwark", "DivineShield", "LayOnHands" },
	panic = { "DivineShield", "TemplarsBulwark", "DivineProtection", "LayOnHands", "HolyShock", "FlashOfLight", "HolyLight" },
	procs = {
		Infusion = { key = "HolyLight", up = function() return F.talent(426065) > 0 and F.quick("HolyLight", 0.75) end, title = "INFUSION OF LIGHT", text = "Holy Light - quick cast" },
	},
	react = function(r)
		if not S.inCombat then return nil end
		if r.burst and F.healing() and S.targetElite and ME.Ready("DivineFavor") then return F.answer("DivineFavor", "Your next heal is a critical one") end
	end,
	cast = function(key) if key == "SealOfCommand" or key == "SealOfRighteousness" then chosen = key end end,
	remind = {
		{ keys = BLESSINGS, label = "Blessing", tip = "No blessing on you." },
		{ keys = AURAS, label = "Aura", gone = function() return F.form() == nil and F.anyBuff(unpack(AURAS)) == false end, tip = "No aura is on." },
		{ keys = { "RighteousFury" }, label = "Threat", when = function() return F.points() == 2 or F.role() == "TANK" end, tip = "Righteous Fury: more threat, for tanking." },
	},
	tanking = tanking,
	healAs = "TREE1",
	heals = { TREE1 = {
		{ 0.55, 0.92, "FlashOfLight", { "HolyLight", without = "FlashOfLight" } },
		{ 0.25, 0.55, "HolyLight", "FlashOfLight" },
		{ 0, 0.25, { "HolyShock", ready = true }, { "LayOnHands", ready = true }, "FlashOfLight", "HolyLight" },
		quick = { "Infusion", "HolyLight" },
	} },
})
