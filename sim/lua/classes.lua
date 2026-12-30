-- Class Everything simulator: the other eight classes. Their spells come from
-- the client's tables (data/classes.json); rage, energy, combo points, forms,
-- stealth, seals, totems and weapon enchants are modelled just far enough
-- that "can this be cast now?" has the answer the game would give.
local W, UI = SIMWORLD, SIMUI
local P, A, DATA = W.player, W.API, SIMCLASSES or {}
local reveal = UI.reveal
local C = {}
W.classes = C
local MANA, RAGE, ENERGY = 0, 1, 3

local FORMS = {
	WARRIOR = { "Battle Stance", "Defensive Stance", "Berserker Stance" },
	DRUID = { "Dire Bear Form", "Bear Form", "Aquatic Form", "Cat Form", "Travel Form", "Moonkin Form" },
	ROGUE = { "Stealth" }, PRIEST = { "Shadowform" },
	PALADIN = { "Devotion Aura", "Retribution Aura", "Concentration Aura", "Shadow Resistance Aura", "Frost Resistance Aura", "Fire Resistance Aura" },
}
local STEALTHY = { Garrote = 1, Ambush = 1, ["Cheap Shot"] = 1, Sap = 1, Pounce = 1, Ravage = 1, Premeditation = 1 }
local HEAL = {}
for n in ("Flash Heal,Greater Heal,Heal,Lesser Heal,Renew,Prayer of Healing,Prayer of Mending,Power Word: Shield,Healing Wave,Lesser Healing Wave,Chain Heal,Riptide,Healing Touch,Regrowth,Rejuvenation,Swiftmend,Wild Growth,Holy Light,Flash of Light,Lay on Hands"):gmatch("[^,]+") do HEAL[n] = true end
local EITHER = { Penance = 1, ["Holy Shock"] = 1 } -- heals a friend, hurts an enemy
local HELP = {} -- for a friend, or you
for n in ("Power Word: Fortitude,Divine Spirit,Prayer of Fortitude,Prayer of Spirit,Shadow Protection,Fear Ward,Power Infusion,Mark of the Wild,Gift of the Wild,Thorns,Innervate,Oath of Light,Light's Vigil,Blessing of Might,Blessing of Wisdom,Blessing of Kings,Greater Blessing of Might,Greater Blessing of Wisdom,Greater Blessing of Kings,Slice and Dice,Bestial Wrath,Aspect of the Monkey,Sweeping Strikes"):gmatch("[^,]+") do HELP[n] = true end
local NODMG = {}
for n in ("Hunter's Mark,Faerie Fire,Demoralizing Roar,Demoralizing Shout,Curse of the Elements,Bane of Havoc,Taunt,Growl,Kick,Pummel,Shield Bash,Bash,Silence,Hammer of Justice,Vampiric Embrace,Sunder Armor,Fear,Life Tap"):gmatch("[^,]+") do NODMG[n] = true end
local KICKS = { Kick = 1, Pummel = 1, ["Shield Bash"] = 1, ["Earth Shock"] = 1, Silence = 1, Bash = 1, ["Hammer of Justice"] = 1, ["Scatter Shot"] = 1, Gouge = 1, ["Death Coil"] = 1, ["Feral Charge"] = 1 }
local BUILD = { ["Sinister Strike"] = 1, Backstab = 1, Hemorrhage = 1, ["Ghostly Strike"] = 1, Mutilate = 2, Ambush = 1, Garrote = 1, ["Cheap Shot"] = 2, Gouge = 1, Premeditation = 2,
	Claw = 1, Shred = 1, Rake = 1, Ravage = 1, Pounce = 1 }
local ONEOF = {
	function(n) return n:find("^Seal of") end, function(n) return n:find("^Aspect of") end, function(n) return n:find(" Aura$") and n ~= "Trueshot Aura" end,
	function(n) return n:find("Shield$") and (n:find("^Lightning") or n:find("^Water")) end, function(n) return n:find("^Blessing") or n:find("^Greater Blessing") end,
	function(n) return n == "Demon Armor" or n == "Demon Skin" end,
}
local GAIN = { Shank = { ENERGY, 20 }, Bloodrage = { RAGE, 20 }, ["Reckless Swings"] = { RAGE, 20 }, ["Spearing Strike"] = { RAGE, 15 }, Enrage = { RAGE, 20 }, Charge = { RAGE, 15 }, ["Shifting Power"] = { ENERGY, 60 } }
local AREA = { ["Demoralizing Shout"] = 1, ["Thunder Clap"] = 1, ["Demoralizing Roar"] = 1 }
local MOVEIN = { Charge = 1, Intercept = 1, ["Feral Charge"] = 1, ["Feral Charge (Bear)"] = 1 }
C.HEAL = HEAL

function C.powerType()
	if P.class == "WARRIOR" then return RAGE elseif P.class == "ROGUE" then return ENERGY end
	if P.class == "DRUID" then
		if P.form == "Cat Form" then return ENERGY elseif P.form == "Bear Form" or P.form == "Dire Bear Form" then return RAGE end
	end
	return MANA
end
local function amount(kind)
	if kind == MANA then return P.mana, P.manaMax elseif kind == RAGE then return P.rage or 0, 100 elseif kind == ENERGY then return P.energy or 0, 100
	elseif kind == 4 then return P.combo or 0, 5 end
	return 0, 0
end
local function spend(kind, n)
	if kind == MANA then P.mana = math.max(0, P.mana - n) elseif kind == RAGE then P.rage = math.max(0, math.min(100, P.rage - n)) elseif kind == ENERGY then P.energy = math.max(0, math.min(100, P.energy - n)) end
	W.fire("UNIT_POWER_UPDATE", "player", kind == RAGE and "RAGE" or kind == ENERGY and "ENERGY" or "MANA")
end
C.gain = function(kind, n) spend(kind, -n) end

-- A class spell's price: kind, amount.
local function price(s)
	for _, p in ipairs(s.power or {}) do
		if p[1] ~= 4 then
			local n = p[1] == RAGE and p[2] / 10 or p[2]
			if (p[3] or 0) > 0 then n = n + P.manaMax * p[3] / 400 end
			if W.findAura(P, "Clearcasting") then n = 0 end
			return p[1], math.floor(n)
		end
	end
	return MANA, 0
end
C.price = price
local function finisher(s) for _, p in ipairs(s.power or {}) do if p[1] == 4 then return true end end return false end

local installed = {}
local reset = W.resetPlayer
function W.resetPlayer(o)
	for _, id in ipairs(installed) do
		local s = W.spells[id]
		W.spells[id] = C.kept and C.kept[id] or nil
		local list = W.spellsByName[s.name]
		for i = #(list or {}), 1, -1 do if list[i] == id then table.remove(list, i) end end
		if list and #list == 0 then W.spellsByName[s.name] = nil end
	end
	installed, C.kept = {}, {}
	reset(o)
	local data = DATA[P.class]
	P.rage, P.energy, P.combo, P.lit, P.enchant = 0, 100, 0, {}, {}
	if not data then return end
	W.applyLevel()
	P.mana = P.manaMax
	P.wand = P.class == "PRIEST" or P.class == "WARLOCK"
	P.form = P.class == "WARRIOR" and (o and o.form or "Battle Stance") or o and o.form or nil
	local touched = {}
	for id, t in pairs(data.spells) do
		id = tonumber(id)
		local s = { id = id, kind = "class" }
		for k, v in pairs(t) do s[k] = v end
		C.kept[id] = W.spells[id]
		if not C.kept[id] then
			W.spellsByName[s.name] = W.spellsByName[s.name] or {}
			table.insert(W.spellsByName[s.name], id)
		end
		W.spells[id] = s
		installed[#installed + 1] = id
		touched[s.name] = true
	end
	for n in pairs(touched) do
		table.sort(W.spellsByName[n] or {}, function(a, b) return (W.spells[a].rank or W.spells[a].level or 0) < (W.spells[b].rank or W.spells[b].level or 0) end)
	end
end
local applyLevel = W.applyLevel
function W.applyLevel()
	applyLevel()
	if P.class == "WARRIOR" or P.class == "ROGUE" then P.manaMax, P.mana = 0, 0
	elseif DATA[P.class] then P.manaMax = 200 + P.level * 130 end
end

local knows = W.knows
function W.knows(id)
	local s = W.spells[id]
	if s and s.kind == "class" then
		if P.known and P.known[id] ~= nil then return P.known[id] end
		if (s.level or 0) > P.level then return false end
		if s.need and s.tree and (P.talents[s.tree] or 0) < math.max(1, s.need) then return false end
		return true
	end
	if id == 5019 and P.class ~= "MAGE" then return P.wand == true end
	return knows(id)
end

local spellCost, castTime = W.spellCost, W.castTime
function W.spellCost(s)
	if not s or s.kind ~= "class" then return spellCost(s) end
	local kind, n = price(s)
	return kind == MANA and n or 0
end
function W.castTime(s)
	if not s or s.kind ~= "class" then return castTime(s) end
	local t = (s.cast or 0) / 1000
	return t * ((P.quick or {})[s.name] or 1)
end

local function stealthed() return W.findAura(P, "Stealth") or W.findAura(P, "Prowl") end
local function sealUp() for _, a in ipairs(P.auras) do if a.name:find("^Seal of") then return a end end end
-- Would the game light this button up? ok, whether only power is lacking.
function C.usable(s)
	if s.forms and #s.forms > 0 then
		local fits, caster = false, false
		for _, f in ipairs(s.forms) do
			if f == P.form then fits = true end
			if f:find("^Tree") or f:find("^Moonkin") or P.class == "PRIEST" then caster = true end
		end
		if P.class == "ROGUE" then fits = stealthed() ~= nil or P.lit[s.name] == true
		elseif caster and P.form == nil then fits = true end
		if not fits then return false, false end
	elseif P.class == "DRUID" and P.form and P.form ~= "Moonkin Form" and s.range and s.range > 0 and not (s.name:find("Form$")) then return false, false end
	if STEALTHY[s.name] and not stealthed() and not P.lit[s.name] then return false, false end
	local t = W.unit("target")
	if s.targetState == 2 and not (t and t.alive and t.hp / t.hpMax < 0.2) then return false, false end
	if s.targetState == 15 and not (W.findAura(t or P, "Rejuvenation") or W.findAura(t or P, "Regrowth")) then return false, false end
	if s.casterState == 5 then if not sealUp() then return false, false end
	elseif s.casterState or s.name == "Overpower" then if not P.lit[s.name] then return false, false end end
	if s.name == "Conjugate" then return false, false end
	if s.name == "Conflagrate" and not (t and W.findAura(t, "Immolate")) then return false, false end
	if finisher(s) and s.name ~= "Overpower" and (P.combo or 0) < 1 then return false, false end
	local kind, n = price(s)
	if n > 0 and C.powerType() ~= kind and kind ~= MANA then return false, false end
	if amount(kind) < n then return false, true end
	return true, false
end

local wcast = W.cast
local function fail(s, why)
	W.fire("UNIT_SPELLCAST_FAILED", "player", "Cast-0", s.id)
	W.logf("cast", "failed: " .. s.name .. " (" .. why .. ")")
	W.lastFail = why
	return false, why
end
local function wants(s) -- "self", "help", "harm"
	if HEAL[s.name] or HELP[s.name] then return "help" end
	if not s.range or s.range == 0 then return "self" end
	return "harm"
end
local function finish(s, target, guid)
	local n = s.name
	local cp = P.combo or 0
	W.fire("UNIT_SPELLCAST_SUCCEEDED", "player", guid, s.id)
	W.logf("cast", "cast " .. n .. (target and target ~= P and (" on " .. target.name) or ""))
	C.count = C.count or {}
	C.count[n] = (C.count[n] or 0) + 1
	if s.cd then
		local ids = {}
		for _, id in ipairs(W.spellsByName[n]) do ids[#ids + 1] = id end
		for _, other in ipairs((C.SHARED or {})[n] or {}) do for _, id in ipairs(W.spellsByName[other] or {}) do ids[#ids + 1] = id end end
		for _, id in ipairs(ids) do P.cds[id] = { start = W.now, dur = s.cd / 1000 } end
		W.fire("SPELL_UPDATE_COOLDOWN")
	end
	P.lit[n] = nil
	if n == "Swift Judgement" then P.lit[n] = nil end
	if GAIN[n] then C.gain(GAIN[n][1], GAIN[n][2]) end
	if n == "Life Tap" then P.mana = math.min(P.manaMax, P.mana + P.level * 8) P.hp = math.max(1, P.hp - P.level * 3) end
	if MOVEIN[n] and target then target.dist = 4 W.updatePlates() end
	-- Forms and stealth.
	for _, f in ipairs(FORMS[P.class] or {}) do
		if f == n and P.class ~= "ROGUE" then
			if P.class ~= "PALADIN" and P.form then W.removeAura(P, P.form) end
			P.form = n
			if P.class == "DRUID" then P.rage, P.energy = 0, 60 end
			W.fire("UPDATE_SHAPESHIFT_FORM")
		end
	end
	local hurts = target and target ~= P and target.hostile
	if hurts and stealthed() then W.removeAura(P, "Stealth") W.removeAura(P, "Prowl") end
	if n:find("Weapon$") then P.enchant.main = true end
	if BUILD[n] then P.combo = math.min(5, cp + BUILD[n]) elseif finisher(s) and n ~= "Overpower" then P.combo = 0 end
	if n:find("^Create Healthstone") then W.addItem(5512, 1) end
	if n == "Call Pet" or n:find("^Summon ") and P.class == "WARLOCK" then C.pet(true) end
	-- What it leaves behind.
	local dur = s.dur and s.dur > 0 and s.dur / 1000
	if dur and finisher(s) then dur = dur + ((n == "Slice and Dice") and 3 or n == "Rupture" and 2 or 0) * cp end
	if dur and n == "Slice and Dice" and P.talentRanks then dur = dur * (1 + 0.15 * (P.talentRanks[14165] or 0)) end
	local on = hurts and target or HEAL[n] and target or HELP[n] and target or P
	if n == "Judgement" then
		local seal = sealUp()
		if seal then W.removeAura(P, seal) end
		if P.missing ~= n then W.addAura(target, s.id, { harmful = true, duration = 40, name = n }) end
	elseif (dur or s.dur == -1) and not s.chan and not n:find("Totem$") and not n:find("Trap$") and not n:find("Weapon$") then
		if on == P then
			for _, set in ipairs(ONEOF) do
				if set(n) then for i = #P.auras, 1, -1 do local a = P.auras[i] if a and a.name ~= n and set(a.name) then W.removeAura(P, a) end end end
			end
		end
		if AREA[n] then
			for _, u in pairs(W.units) do if u.alive and u.hostile and u.dist <= 11 and P.missing ~= n then W.addAura(u, s.id, { harmful = true, duration = dur }) end end
		elseif P.missing == n and hurts then W.logf("cast", n .. " was resisted")
		else W.addAura(on, s.id, { harmful = hurts and true or false, duration = dur or 0, stack = s.stacks and s.stacks > 1 or nil, maxStacks = s.stacks }) end
	end
	if hurts then
		W.aggro(target)
		if KICKS[n] and target.cast and target.interruptible then
			local c = target.cast
			target.cast = nil
			W.fireUnit("UNIT_SPELLCAST_INTERRUPTED", target, c.guid, c.id)
			W.fireUnit("UNIT_SPELLCAST_STOP", target, c.guid, c.id)
			C.kicked = (C.kicked or 0) + 1
		end
		if not NODMG[n] then W.damage(target, (C.hit or 1) * (8 + (s.level or 1) * 3) * (finisher(s) and cp or 1)) end
	elseif target and HEAL[n] then
		target.hp = math.min(target.hpMax, target.hp + 40 + (s.level or 1) * 12)
		W.fireUnit("UNIT_HEALTH", target)
	end
	W.fire("SPELL_UPDATE_USABLE")
end
C.finish = finish

function W.cast(spell, unitTok)
	local s = W.spell(spell)
	if not s or s.kind ~= "class" then return wcast(spell, unitTok) end
	if not W.knows(s.id) then return fail(s, "You don't know that spell") end
	if not P.alive then return fail(s, "You are dead") end
	if P.cast then return fail(s, "Another action is in progress") end
	if W.now < P.gcdEnd and (s.gcd or 0) > 0 then return fail(s, "Spell is not ready yet.") end
	if W.cdLeft(s.id) > 0 then return fail(s, "Spell is not ready yet.") end
	local ok, poor = C.usable(s)
	if not ok then return fail(s, poor and "Not enough power" or "You can't do that yet") end
	local kind, target = wants(s), nil
	if kind ~= "self" then
		target = unitTok and W.unit(unitTok) or W.unit("target")
		if kind == "help" and (not target or target.hostile) then target = P end
		if kind == "harm" and EITHER[s.name] and not target then target = P end
		if not target or not target.alive then return fail(s, "Invalid target") end
		if kind == "harm" and target ~= P and not target.hostile and not EITHER[s.name] then return fail(s, "Invalid target") end
		if target ~= P and not W.inRange(s, target) then return fail(s, "Out of range.") end
		if target ~= P and s.minRange and target.dist < s.minRange then return fail(s, "Target too close") end
	end
	local ct = W.castTime(s)
	if (ct > 0 or s.chan) and P.moving then return fail(s, "Can't do that while moving") end
	C.seq = (C.seq or 0) + 1
	local guid = ("Cast-3-4455-0-11-%d-%010X"):format(s.id, C.seq)
	if (s.gcd or 0) > 0 then P.gcdEnd = W.now + s.gcd / 1000 end
	W.fire("UNIT_SPELLCAST_SENT", "player", target and target ~= P and target.name or P.name, guid, s.id)
	local pk, n = price(s)
	if s.chan then
		spend(pk, n)
		local long = s.dur and math.min(8, s.dur / 1000) or 2
		P.cast = { id = s.id, s = s, guid = guid, start = W.now, endAt = W.now + long, channel = true, target = target, nextTick = W.now + 99, step = 99 }
		W.fire("UNIT_SPELLCAST_CHANNEL_START", "player", guid, s.id)
		return true
	end
	if ct > 0 then
		P.cast = { id = s.id, s = s, guid = guid, start = W.now, endAt = W.now + ct, target = target, cost = 0, pay = { pk, n } }
		W.fire("UNIT_SPELLCAST_START", "player", guid, s.id)
		return true
	end
	spend(pk, n)
	if P.quick then P.quick[s.name] = nil end
	finish(s, target, guid)
	return true
end
local wfinish = W.finishCast
function W.finishCast(s, target, guid)
	if s.kind ~= "class" then return wfinish(s, target, guid) end
	if not s.chan and (s.cast or 0) > 0 then
		local pk, n = price(s)
		spend(pk, n)
		if P.quick then P.quick[s.name] = nil end
	end
	return finish(s, target, guid)
end

function C.pet(on)
	if on and not C.petUnit then C.petUnit = W.addUnit({ name = "Pet", hostile = false, level = P.level, kind = "npc", dist = 3 }) end
	W.setToken("pet", on and C.petUnit and C.petUnit.guid or nil)
	W.fire("UNIT_PET", "player")
end

-- Energy and rage come in; swings light the reactive buttons now and then.
local tick, last, swing = W.tickUnits, 0, 0
function W.tickUnits(dt)
	if W.now < last then last, swing = 0, 0 end
	if DATA[P.class] then
		if W.now - last >= 2 then
			last = W.now
			if (P.energy or 0) < 100 then C.gain(ENERGY, C.regen or 20) end
			if P.combat and P.mana < P.manaMax and P.manaMax > 0 then C.gain(MANA, P.level * 1.2) end
			if not P.combat and (P.rage or 0) > 0 then C.gain(RAGE, -2) end
		end
		if P.combat and W.now - swing >= 2.4 then
			swing = W.now
			local t = W.unit("target")
			if t and t.alive and t.hostile and t.dist <= 5.5 then
				if C.powerType() == RAGE then C.gain(RAGE, 16) end
				for _, n in ipairs(C.lights or {}) do if math.random() < 0.35 then P.lit[n] = true end end
			end
		end
	end
	return tick(dt)
end

-- The client's answers.
local function S(x) return W.spell(reveal(x)) end
local function U(t) return W.unit(t) end
local function over(name, fn)
	local old = A[name]
	A[name] = function(...) return fn(old, ...) end
end
over("UnitPowerType", function(old, t) if U(t) == P then local k = C.powerType() return k, k == RAGE and "RAGE" or k == ENERGY and "ENERGY" or "MANA" end return old(t) end)
over("UnitPower", function(old, t, k) if U(t) == P then return math.floor((amount(k or C.powerType()))) end return old(t, k) end)
over("UnitPowerMax", function(old, t, k) if U(t) == P then return (select(2, amount(k or C.powerType()))) end return old(t, k) end)
over("UnitPowerPercent", function(old, t, k, unmod, curve)
	if U(t) ~= P then return old(t, k, unmod, curve) end
	local v, mx = amount(k or C.powerType())
	v = mx > 0 and v / mx or 0
	if curve and curve.Evaluate then v = curve:Evaluate(v) end
	return v
end)
over("C_Spell.IsSpellUsable", function(old, id)
	local s = S(id)
	if not s or s.kind ~= "class" then return old(id) end
	if not W.knows(s.id) then return false, false end
	return C.usable(s)
end)
over("C_Spell.GetSpellPowerCost", function(old, id)
	local s = S(id)
	if not s or s.kind ~= "class" then return old(id) end
	local k, n = price(s)
	return { { type = k, name = k == RAGE and "RAGE" or k == ENERGY and "ENERGY" or "MANA", cost = n, minCost = n, costPercent = 0, costPerSec = 0, requiredAuraID = 0, hasRequiredAura = false } }
end)
over("C_Spell.IsSpellHarmful", function(old, id) local s = S(id) if s and s.kind == "class" then return wants(s) == "harm" end return old(id) end)
over("C_Spell.IsSpellHelpful", function(old, id) local s = S(id) if s and s.kind == "class" then return wants(s) ~= "harm" end return old(id) end)
over("IsStealthed", function() return stealthed() ~= nil end)
A.GetComboPoints = function() return P.combo or 0 end
A.GetShapeshiftForm = function()
	if P.class == "ROGUE" then return stealthed() and 1 or 0 end
	local i = 0
	for _, f in ipairs(FORMS[P.class] or {}) do
		if W.highest(f) then i = i + 1 if f == P.form then return i end end
	end
	return 0
end
A.GetShapeshiftFormInfo = function(i)
	local n = 0
	for _, f in ipairs(FORMS[P.class] or {}) do
		local id = W.highest(f)
		if id then n = n + 1 if n == i then return W.spells[id].icon, f == P.form, true, id end end
	end
end
-- The main bar's other pages (SpellShapeshiftForm.BonusActionBar).
local BONUS = { ["Battle Stance"] = 1, ["Defensive Stance"] = 2, ["Berserker Stance"] = 3, ["Cat Form"] = 1, ["Bear Form"] = 3, ["Dire Bear Form"] = 3 }
function W.bonusBar()
	if P.class == "ROGUE" then return stealthed() and 1 or 0 end
	return (P.class == "WARRIOR" or P.class == "DRUID") and BONUS[P.form or ""] or 0
end
A["C_ActionBar.GetBonusBarOffset"] = function() return W.bonusBar() end
A["C_ActionBar.GetBonusBarIndex"] = function() local n = W.bonusBar() return n > 0 and 6 + n or 0 end
A.GetNumShapeshiftForms = function() local n = 0 for _, f in ipairs(FORMS[P.class] or {}) do if W.highest(f) then n = n + 1 end end return n end
A.GetWeaponEnchantInfo = function()
	local e = P.enchant or {}
	return e.main or false, e.main and 1e6 or nil, nil, e.main and 1 or nil, e.off or false, e.off and 1e6 or nil, nil, e.off and 1 or nil
end
-- Talents of the class, once a scenario names some.
local function nodes()
	if C.nodesOf == P.class then return C.nodes end
	C.nodesOf, C.nodes = P.class, {}
	for id in pairs(DATA[P.class] and DATA[P.class].talents or {}) do C.nodes[#C.nodes + 1] = tonumber(id) end
	table.sort(C.nodes)
	return C.nodes
end
over("C_Traits.GetTreeNodes", function(old, ...)
	if not DATA[P.class] then return old(...) end
	local t = {}
	if P.talentRanks then for i in ipairs(nodes()) do t[i] = 700000 + i end end
	return t
end)
over("C_Traits.GetNodeInfo", function(old, cfg, node)
	if not DATA[P.class] then return old(cfg, node) end
	local id = nodes()[(node or 0) - 700000]
	if not (P.talentRanks and id) then return nil end
	local n = P.talentRanks[id] or 0
	return { ID = node, activeRank = n, currentRank = n, activeEntry = n > 0 and { entryID = node, rank = n } or nil, entryIDs = { node } }
end)
over("C_Traits.GetEntryInfo", function(old, cfg, e) if not DATA[P.class] then return old(cfg, e) end return nodes()[(e or 0) - 700000] and { definitionID = e } end)
over("C_Traits.GetDefinitionInfo", function(old, d) if not DATA[P.class] then return old(d) end local id = nodes()[(d or 0) - 700000] return id and { spellID = id } end)

-- What Forever shares a cooldown between (from the guides).
C.SHARED = { ["Aimed Shot"] = { "Multi-Shot" }, ["Multi-Shot"] = { "Aimed Shot" }, ["Arcane Shot"] = { "Summon Hawk" }, ["Summon Hawk"] = { "Arcane Shot" } }
function C.fresh() C.count, C.kicked, C.lights, C.petUnit, C.hit, C.regen = {}, 0, nil, nil, 1, nil end
