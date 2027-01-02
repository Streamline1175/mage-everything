-- Class Everything, Fights: the priority engine for every class but the mage
-- (which has its own, Rotation.lua). A class part hands over its kit: what to
-- press, in which order, for each talent tree. This file asks the game what
-- is ready, what you can pay for and what is already up, and builds what the
-- HUD shows: the best button now, the two after it, a reaction, a badge for
-- spare rage and the best way out at low health.
local ME = ClassEverything
local Rotation = ME:NewModule("Rotation")
local F, S = ME.Fight, ME.state
local Plain, Bool, Try = ME.Plain, ME.Bool, ME.Try
local now = GetTime

local MANA, RAGE, ENERGY = 0, 1, 3
local out, pool = {}, {}
local short -- the first thing you only lack rage for
local oom, situation, power, points = false, "", MANA, 0
local lastPoints, lastPointsAt = 0, 0

function F.Kit(kit)
	F.kit = kit
	for _, k in ipairs({ "lists", "buffs", "debuffs", "stacks", "onGroup", "chans", "interrupts", "cooldowns", "panic", "procs", "builders", "finishers" }) do kit[k] = kit[k] or {} end
	ME.COOLDOWN_ROW = kit.cooldowns
	-- Procs the HUD names in a banner.
	for name, p in pairs(kit.procs) do table.insert(ME.State.PROCS, name) p.name = name end
	if next(kit.procs) then
		ME.Proc = function(name)
			local p = kit.procs[name]
			return p ~= nil and (not p.key or ME.Known(p.key)) and p.up() == true
		end
	end
	return kit
end

---------------------------------------------------------------------------
-- What the lists ask
---------------------------------------------------------------------------
-- The stance or form you are in, by its spell ("BattleStance"), nil: none.
local formAt, formKey = -1, nil
function F.form()
	local t = now()
	if t - formAt < 0.15 then return formKey end
	formAt, formKey = t, nil
	local i = rawget(_G, "GetShapeshiftForm") and Plain((Try(GetShapeshiftForm)))
	if type(i) == "number" and i > 0 and rawget(_G, "GetShapeshiftFormInfo") then
		local ok, _, _, _, id = pcall(GetShapeshiftFormInfo, i)
		formKey = ok and ME.KeyForSpell(Plain(id)) or "?"
	end
	return formKey
end
function F.stealthed() return Bool(Try(rawget(_G, "IsStealthed"))) end
function F.grouped() return Bool(Try(rawget(_G, "IsInGroup"))) end
function F.combo() return points end
-- The points a finisher just used (they are gone by the time it lands).
function F.spent() return math.max(1, now() - lastPointsAt < 1.5 and lastPoints or points) end
function F.points() -- the talent tree with the most points: 1, 2, 3 or nil
	return tonumber((ME.spec or ""):match("^TREE(%d)$"))
end
function F.talent(id) return ME.TalentRank(id, 0) end
-- The role the group gave you: "TANK", "HEALER", "DAMAGER", nil: none.
function F.role()
	if not F.grouped() then return nil end
	local r = Plain((Try(rawget(_G, "UnitGroupRolesAssigned"), "player")))
	return r ~= "NONE" and type(r) == "string" and r or nil
end
-- Seconds an effect lasts: a number, one for each rank { 9, 12, 15 } (the
-- last stands for every higher one), or a function that says.
function F.lasts(d, key)
	if type(d) == "function" then d = d() end
	if type(d) ~= "table" then return d end
	local rank = ME.SpellRank(key)
	return rank > 0 and d[math.min(rank, #d)] or d[#d]
end
function F.many(n) return S.enemies >= (n or ME.db.hud.aoeThreshold or 3) end
-- n enemies within ten yards. When no range check answers, a melee class is
-- taken to stand in the middle of them.
function F.near(n)
	if S.closeKnown then return (S.close or 0) >= n end
	return F.kit.melee ~= nil and S.enemies >= n
end
-- In reach of your weapon, by the first melee ability of the kit's list you
-- have learned. Before the first one: an enemy within ten yards or not.
local function inReach()
	local list = F.kit.melee
	if not list then return nil end
	for _, key in ipairs(list) do if ME.Known(key) then return ME.InRange(key) end end
	if S.closeKnown and S.enemies == 1 then return (S.close or 0) > 0 end
end
function F.melee() return inReach() == true end
function F.far() return inReach() == false end
-- Worth a long cooldown: an elite, or two enemies and more.
function F.big() return S.inCombat and (S.targetElite or S.enemies >= 2) end
function F.long() return S.targetElite or F.grouped() end
local creature = {}
function F.isType(...) -- creature type numbers: 3 demon, 6 undead, 7 humanoid
	local _, id = Try(UnitCreatureType, "target")
	id = Plain(id)
	wipe(creature)
	for i = 1, select("#", ...) do creature[(select(i, ...))] = true end
	return creature[id or 0] == true
end

-- Costs and cast times, and the highest seen of each: a spell that got
-- cheaper or quicker than that has a proc behind it.
local topCost, topCast = {}, {}
function F.cost(key)
	local id = ME.Spell(key)
	local list = id and C_Spell.GetSpellPowerCost and Try(C_Spell.GetSpellPowerCost, id)
	if type(list) ~= "table" then return nil end
	local sum = 0
	for _, c in ipairs(list) do
		if Plain(c.type) ~= 4 then
			local v = Plain(c.cost)
			if type(v) ~= "number" then return nil end
			sum = sum + v
		end
	end
	return sum
end
function F.free(key)
	local v = F.cost(key)
	if not v then return false end
	local id = ME.Spell(key)
	if v > (topCost[id] or 0) then topCost[id] = v end
	return v == 0 and (topCost[id] or 0) > 0
end
function F.quick(key, share)
	local v, id = ME.CastTime(key), ME.Spell(key)
	if not v then return false end
	if v > (topCast[id] or 0) then topCast[id] = v end
	return (topCast[id] or 0) > 0 and v <= topCast[id] * (share or 0.55)
end

-- Totems and traps stand for as long as they stand: from your own cast.
function F.totem(key) return ME.RememberedLeft("T:" .. key) end
function F.lowMana(at) return ME.ManaBelow(at or 0.3) == true end

---------------------------------------------------------------------------
-- The queue
---------------------------------------------------------------------------
local function entry(i, key, reason, glow, wait)
	local e = pool[i]
	if not e then e = {} pool[i] = e end
	e.key, e.reason, e.glow, e.wait, e.dot, e.clip = key, reason, glow, wait, nil, nil
	return e
end

local function stand(key) -- needs you to stand still
	if F.kit.chans[key] then return true end
	local ct = ME.CastTime(key)
	return ct ~= nil and ct > 0
end

-- Puts a spell in the queue when it can be cast now. how: "now" for one that
-- only counts when the game lights it up (Overpower, Execute); "again" for
-- one you may cast twice in a row. Energy comes back by itself, so what only
-- lacks energy is waited for; rage does not, so the next in line goes first.
local function add(key, reason, glow, how)
	if #out >= 3 or not key or not ME.Known(key) then return false end
	for i = 1, #out do if out[i].key == key then return false end end
	if S.casting == key and how ~= "again" then return false end
	if S.moving and stand(key) then return false end
	local ok, why = ME.Ready(key)
	local wait
	if not ok then
		if why ~= "mana" or how == "now" then return false end
		if power == ENERGY then wait = true
		elseif power == RAGE then
			if not short then short = { key, reason } end
			return false
		else return false end
	end
	out[#out + 1] = entry(#out + 1, key, reason, glow, wait)
	return true
end
F.add = add

-- The spell to fall back on. Out of mana: the wand, for those who have one.
function F.filler(key, reason)
	if key and ME.Known(key) and ME.OutOfMana(key) then
		oom = true
		if ME.db.hud.useWand and ME.Known("Shoot") and ME.HasWand() and not S.moving then return add("Shoot", "Out of mana - wand") end
	end
	return add(key, reason, nil, "again")
end

-- An effect of yours that should be on the target; early: seconds before it
-- ends that you may renew it (0: let it run out).
function F.keep(key, reason, early, how)
	if F.debuff(key) > (early or 0) or F.immune(key) then return false end
	-- One you are casting right now, or that is on its way.
	if S.casting == key or (S.lastCast == key and now() - S.lastCastTime < 0.4) then return false end
	if not add(key, reason, nil, how) then return false end
	out[#out].dot = true
	return true
end
function F.keepBuff(key, reason, early, how)
	local v = F.buff(key)
	if v == nil or v > (early or 0) then return false end
	return add(key, reason, nil, how)
end

function F.say(text) situation = text end

---------------------------------------------------------------------------
-- Reactions
---------------------------------------------------------------------------
local reply = {}
local function answer(key, reason, glow)
	reply.key, reply.reason, reply.glow = key, reason, glow
	return reply
end
F.answer = answer

local function reach(key, unit)
	if unit == "target" then return ME.InRange(key) ~= false end
	local v = Try(C_Spell.IsSpellInRange, ME.Spell(key), unit)
	return Plain(v, true) ~= false
end

local WHY = { heal = "Interrupt the heal!", control = "Interrupt the fear / sleep!" }
local function interrupt()
	local best
	for _, unit in ipairs({ "target", "focus" }) do
		local there = unit == "target" and S.hasTarget
			or unit == "focus" and Bool(UnitExists("focus")) and Bool(UnitCanAttack("player", "focus")) and not Bool(UnitIsUnit("focus", "target"))
		if there and ME.Kickable(unit) then
			for _, key in ipairs(F.kit.interrupts) do
				if ME.Known(key) and ME.Ready(key) and reach(key, unit) then
					local c = ME.CastInfo(unit)
					local why = c and WHY[c.kind]
					if why or not best then
						best = { key, unit == "focus" and ((why or "Interrupt!"):gsub("!$", "") .. " on your FOCUS") or why or "Interrupt!", why }
					end
					break
				end
			end
		end
	end
	if best then return answer(best[1], best[2], true) end
end

-- In a group your target is on someone else: for tanks.
function F.lost()
	return S.inCombat and S.hasTarget and not S.aggro and F.grouped() and now() - (F.foughtAt or 0) > 3
end

local function reaction()
	local r = ME.db.reaction
	if not r.enabled then return nil end
	if r.forsaken and ME.Ready("WillOfTheForsaken") and ME.Controlled() == true then
		return answer("WillOfTheForsaken", "Break the fear / charm!", true)
	end
	if r.counterspell then
		local k = interrupt()
		if k then return k end
	end
	return F.kit.react and F.kit.react(r) or nil
end

-- Healthstones by strength, then what the class has.
local STONES = { 19013, 19012, 9421, 19011, 19010, 5510, 19009, 19008, 5509, 19007, 19006, 5511, 19005, 19004, 5512 }
local function stone()
	local count = C_Item and C_Item.GetItemCount
	if not count then return nil end
	for _, id in ipairs(STONES) do
		if (Plain((Try(count, id)), 0) or 0) > 0 then
			local get = C_Container and C_Container.GetItemCooldown
			local at = get and Plain((Try(get, id)), 0) or 0
			if at == 0 then return "item:" .. id end
			return nil
		end
	end
end
local stoneAt, stoneKey = -1, nil
local function panic()
	if ME.db.reaction.forsaken and ME.Ready("WillOfTheForsaken") and ME.Controlled() == true then return "WillOfTheForsaken" end
	if now() - stoneAt > 1 then stoneAt, stoneKey = now(), stone() end
	local list = F.kit.panic
	if type(list) == "function" then list = list() end
	for i, key in ipairs(list) do
		if i == 2 and stoneKey then return stoneKey end
		if ME.Ready(key) and not (S.moving and stand(key)) then return key end
	end
	return stoneKey or ME.FirstKnown(unpack(list))
end

---------------------------------------------------------------------------
-- Entry point
---------------------------------------------------------------------------
local guess = 0
local function readPoints()
	local get = rawget(_G, "GetComboPoints")
	local v = get and Plain((Try(get, "player", "target")))
	if type(v) ~= "number" then v = Plain((Try(UnitPower, "player", 4))) end
	return type(v) == "number" and v or guess
end

local result, badge = { queue = out }, {}
-- Healing the group: with a healer's talents, or as the group's healer
-- whatever your talents are; not when you are there to tank.
function F.healing()
	local kit = F.kit
	if kit.heals == nil or not F.grouped() then return false end
	local role = F.role()
	if role == "HEALER" then return true end
	return kit.heals[ME.spec] ~= nil and role ~= "TANK" and not (kit.tanking and kit.tanking())
end
-- What to heal with: your tree's rows, or those of the tree that heals best.
function F.bands()
	local kit = F.kit
	return kit.heals and (kit.heals[ME.spec] or kit.heals[kit.healAs])
end
local function listNow(heal)
	local kit = F.kit
	return kit.lists[heal and not kit.heals[ME.spec] and kit.healAs or ME.spec] or kit.lists.TREE1
end

function Rotation:Build()
	local kit = F.kit
	if not kit then return nil end
	ME.State:Refresh()
	for i = #out, 1, -1 do out[i] = nil end
	short, oom, situation = nil, false, S.inCombat and "COMBAT" or ""
	power = Plain((Try(UnitPowerType, "player"))) or MANA
	points = readPoints()
	if points > 0 then lastPoints, lastPointsAt = points, now() end
	local heal = F.healing()
	result.force = false

	if S.channeling and S.channeling ~= "?" and kit.chans[S.channeling] and ME.Known(S.channeling) then
		-- A long channel used as filler gives way when an effect has run out.
		local cut
		if kit.chans[S.channeling] == "clip" and S.hasTarget then
			listNow(heal)(heal)
			for i = 1, #out do
				local e = out[i]
				if e.dot and not cut then cut = e end
			end
			local key, reason = cut and cut.key, cut and cut.reason
			for i = #out, 1, -1 do out[i] = nil end
			if key then
				out[1] = entry(1, key, reason .. " (stop the channel)", true)
				out[1].clip = true
			end
		end
		if not cut then out[1] = entry(1, S.channeling, "Channelling - don't clip") end
	end
	-- A healer in a group: what to keep going first, then damage in between.
	if heal and kit.tend then
		kit.tend()
		if #out > 0 and S.inCombat then result.force = true end
	end
	if S.hasTarget then
		local used
		if ME.db.hud.useBlizzardAssist and C_AssistedCombat and C_AssistedCombat.GetNextCastSpell then
			local key = ME.KeyForSpell(Try(C_AssistedCombat.GetNextCastSpell, false))
			used = key and add(key, "Blizzard assistant")
		end
		if not used then
			listNow(heal)(heal)
		end
		if #out == 0 and short then out[1] = entry(1, short[1], short[2] .. " (needs rage)", nil, true) end
	elseif ME.db.hud.onlyWithTarget == false and kit.idle then
		kit.idle()
	end
	result.reaction = reaction()
	result.panic = panic()
	result.badge = nil
	if kit.badge then
		local key, at, label, below = kit.badge()
		if key then
			badge.key, badge.at, badge.label, badge.below = key, at, label, below
			result.badge = badge
		end
	end
	result.combo = S.hasTarget and kit.combo ~= nil and kit.combo() and points or nil
	result.oom = oom
	result.situation = heal and S.inCombat and "HEALING" or situation
	return result
end

---------------------------------------------------------------------------
-- Your own casts
---------------------------------------------------------------------------
local sentTo -- the name the last spell went to
local function groupUnit(name)
	if type(name) ~= "string" or name == "" then return nil end
	for i = 1, 4 do
		local unit = "party" .. i
		local n = Bool(UnitExists(unit)) and Plain((Try(UnitName, unit)))
		if n and name:match("^[^%-]+") == n:match("^[^%-]+") then return unit end
	end
end
local function onCast(key)
	local kit = F.kit
	local d = kit.debuffs[key]
	if d and Bool(UnitExists("target")) then
		F.Track:Note("target", key, F.lasts(d, key), kit.stacks[key], kit.travel and kit.travel[key])
	end
	d = kit.buffs[key]
	if d then
		F.Track:Note("player", key, F.lasts(d, key))
		-- One of a kind: the new one takes the place of the old.
		for _, set in ipairs(kit.oneOf or {}) do
			if set[key] then for other in pairs(set) do if other ~= key then F.Track:Drop("player", other) end end end
		end
	end
	d = kit.onGroup and kit.onGroup[key]
	if d then
		local unit = groupUnit(sentTo) or (Bool(UnitExists("target")) and Bool(UnitCanAssist("player", "target")) and "target") or "player"
		F.Track:Note(unit, key, d)
		if unit == "target" then
			for i = 1, 4 do if Bool(UnitIsUnit("party" .. i, "target")) then F.Track:Note("party" .. i, key, d) end end
		end
	end
	d = kit.totems and kit.totems[key]
	if d then
		for other, o in pairs(kit.totems) do if o[2] == d[2] then ME.Forget("T:" .. other) end end
		ME.Remember("T:" .. key, d[1])
	end
	if kit.builders[key] then guess = math.min(5, guess + kit.builders[key])
	elseif kit.finishers[key] then guess = 0 end
	if kit.cast then kit.cast(key) end
	formAt = -1
end

function Rotation:OnLogin()
	local class = ME.State.class
	class.cast = onCast
	class.target = function() guess = 0 end
	class.dead = function() F.Track:Wipe() guess = 0 end
	ME:On("UNIT_SPELLCAST_SENT", function(unit, target) if unit == "player" then sentTo = Plain(target) end end)
	ME:On("PLAYER_REGEN_DISABLED", function() F.foughtAt = now() end)
	ME:On("UPDATE_SHAPESHIFT_FORM", function() formAt = -1 end)
	ME:Listen("SPELLS_UPDATED", function() wipe(topCost) wipe(topCast) end)
	ME:Listen("PROC", function(name, on)
		local p = F.kit.procs[name]
		if not (on and p and S.inCombat) then return end
		local t = ME.FX.Theme()
		ME.Alerts:Show("proc" .. name, ME.SpellIcon(p.icon or p.key), p.title, p.text, t.r, t.g, t.b,
			(SOUNDKIT and SOUNDKIT.UI_70_ARTIFACT_FORGE_TRAIT_GOLD_TRAIT) or 54125)
	end)
end

---------------------------------------------------------------------------
-- Reminders: the buffs a class should not fight without
---------------------------------------------------------------------------
-- kit.remind: a list of { keys = { … any of these will do }, label, when(),
-- key = what a click casts (the first you know of the list) }.
local Rem = ME.Reminders
local function missing(e)
	if e.when and not e.when() then return false end
	local known
	for _, k in ipairs(e.keys) do if ME.Known(k) then known = known or k end end
	if not known then return false end
	if e.gone then return e.gone() and known or false end
	for _, k in ipairs(e.keys) do
		if ME.Known(k) then
			local has = ME.HasBuff(k)
			if has ~= false then return false end -- there, or the game will not say
		end
	end
	return known
end
Rem.class.first = function(list, db, lap, t0)
	if db.buffs ~= false and not S.inCombat then
		for _, e in ipairs(F.kit.remind or {}) do
			local key = missing(e)
			if key then list[#list + 1] = { key = key, label = e.label, info = e.info, icon = e.icon, tip = e.tip and { e.tip, not e.info and "Click to cast." or nil } or nil } end
		end
	end
	return nil, lap("reminders: class", t0)
end

-- The weapon enchant (poison, windfury…) on the main or the off hand.
function F.enchanted(off)
	local get = rawget(_G, "GetWeaponEnchantInfo")
	if not get then return nil end
	local ok, main, _, _, _, second = pcall(get)
	if not ok then return nil end
	local v = main
	if off then v = second end
	if ME.issecret(v) then return nil end
	return v and true or false
end
function F.weapon(off) return Plain((Try(GetInventoryItemID, "player", off and 17 or 16))) ~= nil end
