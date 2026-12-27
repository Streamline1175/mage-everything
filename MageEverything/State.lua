-- MageEverything: combat state built only from data addons may read in combat.
--
-- Readable in combat: whether a spell is usable / on cooldown, proc glow
-- events, the player's own casts, unit existence / hostility / combat flags,
-- threat status. Not readable: health, mana, aura contents, the combat log.
-- Where the game hides something, this module remembers it from the player's
-- own casts instead (for example "Frost Nova was cast 3s ago, so the pack is
-- frozen").
local _, ME = ...
local State = ME:NewModule("State")
local Plain, Bool, Try, issecret = ME.Plain, ME.Bool, ME.Try, ME.issecret

local S = {
	inCombat = false, enemies = 0, close = 0, closeKnown = false, hasTarget = false, targetElite = false,
	aggro = false, moving = false, casting = nil, channeling = nil,
	targetCasting = false, targetChanneling = false, focusChanneling = false,
	overlay = {}, lastCast = nil, lastCastTime = 0,
	abStacks = 0, abExpire = 0, huStacks = 0, huExpire = 0,
	scorchStacks = 0, scorchExpire = 0, frozenExpire = 0, frozenHits = 0,
	wcStacks = 0, wcExpire = 0, sheepStart = 0, sheepDur = 0, sheepBrokeAt = 0, focusCasting = false, addsAt = 0,
}
ME.state = S

local mem = {} -- remembered effect -> expiry time

-- Session counters for /mage diag: which signals has the client delivered?
local seen = { casts = 0, unknown = {}, glows = 0, targetCasts = 0, focusCasts = 0, auraEvents = 0 }
ME.seen = seen

-- true when enemy nameplates are switched off (nil if it cannot be told).
function ME.EnemyNameplatesOff()
	local get = (C_CVar and C_CVar.GetCVar) or GetCVar
	local v = get and ME.Try(get, "nameplateShowEnemies")
	if v == nil or ME.issecret(v) then return nil end
	return tostring(v) == "0"
end

local function now() return GetTime() end

-- "nameplate1".."nameplate40", built once (joining them on every scan
-- makes fresh strings for the collector).
local PLATE_UNITS = {}
for i = 1, 40 do PLATE_UNITS[i] = "nameplate" .. i end
ME.PLATE_UNITS = PLATE_UNITS

-- Long buffs you cast are also saved (real clock time), so they survive a
-- /reload or logging out and back in.
local PERSIST = { Dampen = true, Amplify = true, Armor = true, ChillArmor = true, Intellect = true }
local function saved()
	local db = ME.db
	if not db then return nil end
	db.memory = db.memory or {}
	return db.memory
end
function ME.Remember(name, seconds)
	mem[name] = now() + seconds
	local sv = PERSIST[name] and time and saved()
	if sv then sv[name] = time() + seconds end
end
function ME.Forget(name)
	mem[name] = nil
	local sv = PERSIST[name] and saved()
	if sv then sv[name] = nil end
end
function ME.RestoreMemory()
	local sv = saved()
	if not sv or not time then return end
	local clock = time()
	for name, untilTime in pairs(sv) do
		if untilTime > clock then mem[name] = now() + (untilTime - clock) else sv[name] = nil end
	end
end
function ME.RememberedLeft(name)
	local t = mem[name]
	return t and math.max(0, t - now()) or 0
end
function ME.Remembered(name)
	local t = mem[name]
	return t ~= nil and now() < t
end

---------------------------------------------------------------------------
-- Auras (readable out of combat; in combat only for never-secret auras)
---------------------------------------------------------------------------
-- Returns: true (present), false (known absent), nil (hidden by the client),
-- plus the aura table when present.
-- Remembers the real spell ID of a proc buff seen out of combat (the
-- game-drawn proc strip asks for it by ID; shown by /mage diag).
local PROC_KEYS = { FingersOfFrost = true, HeatingUp = true, MissileBarrage = true, Clearcasting = true, ArcaneBlast = true }
local function noteID(key, aura)
	if not PROC_KEYS[key] or not ME.root or type(aura) ~= "table" then return end
	local sid = Plain(aura.spellId)
	if type(sid) == "number" then
		ME.root.procIDs = ME.root.procIDs or {}
		ME.root.procIDs[key] = sid
	end
end

local function readBuff(key)
	local def = ME.Spells.DEFS[key]
	if not def then return false end
	local UA = C_UnitAuras
	if UA then
		local id = ME.Spell(key)
		if id and UA.GetPlayerAuraBySpellID then
			local aura = Try(UA.GetPlayerAuraBySpellID, id)
			if type(aura) == "table" then return true, aura end
		end
		for i = 2, #def do
			if UA.GetPlayerAuraBySpellID then
				local aura = Try(UA.GetPlayerAuraBySpellID, def[i])
				if type(aura) == "table" then return true, aura end
			end
		end
		if UA.GetAuraDataBySpellName then
			local aura = Try(UA.GetAuraDataBySpellName, "player", ME.SpellLabel(key), "HELPFUL")
			if type(aura) == "table" then noteID(key, aura) return true, aura end
		end
		-- Walk your buffs and match by spell ID where the IDs are readable.
		if UA.GetAuraDataByIndex then
			local want = {}
			if id then want[id] = true end
			for i = 2, #def do want[def[i]] = true end
			local name = ME.SpellLabel(key)
			for i = 1, 40 do
				local aura = Try(UA.GetAuraDataByIndex, "player", i, "HELPFUL")
				if type(aura) ~= "table" then break end
				local sid, an = Plain(aura.spellId), Plain(aura.name)
				if (sid and want[sid]) or (an and an == name) then noteID(key, aura) return true, aura end
			end
		end
	end
	if ME.AurasHidden() then return nil end
	-- Some buffs are hidden from addons at all times. "Not found" then means
	-- "can't tell", not "you don't have it".
	if C_Secrets and C_Secrets.ShouldSpellAuraBeSecret then
		local id = ME.Spell(key) or def[2]
		local hidden = id and Try(C_Secrets.ShouldSpellAuraBeSecret, id)
		if hidden == nil or issecret(hidden) or hidden then return nil end
	end
	return false
end

-- Asking for a buff you do not have walks all your buffs, and the game
-- makes a new table for each one. The HUD asks many times a second, so an
-- answer is kept until your auras change (or ten seconds at most; the
-- buff sync every 2 seconds then reuses it too).
local buffGen = 0
local buffAt, buffGenOf, buffHas, buffAura = {}, {}, {}, {}
local BUFF_TTL = 10
function ME.HasBuff(key)
	local t = now()
	if buffGenOf[key] == buffGen and t - buffAt[key] < BUFF_TTL and t >= buffAt[key] then
		return buffHas[key], buffAura[key]
	end
	local has, aura = readBuff(key)
	buffGenOf[key], buffAt[key], buffHas[key], buffAura[key] = buffGen, t, has, aura
	return has, aura
end
function ME.ForgetBuffs() buffGen = buffGen + 1 end
ME:On("PLAYER_REGEN_DISABLED", ME.ForgetBuffs) -- buffs can turn hidden in combat
ME:On("PLAYER_REGEN_ENABLED", ME.ForgetBuffs)
ME:On("PLAYER_ENTERING_WORLD", ME.ForgetBuffs)

function ME.AurasHidden()
	if C_Secrets and C_Secrets.ShouldAurasBeSecret then
		local v = Try(C_Secrets.ShouldAurasBeSecret)
		if v ~= nil and not issecret(v) then return v and true or false end
	end
	-- No predicate available: assume hidden whenever we are in combat.
	return S.inCombat
end

-- Stack count of a readable aura, or nil.
local function stacksOf(aura)
	local n = aura and aura.applications
	if n == nil or issecret(n) then return nil end
	return n
end

---------------------------------------------------------------------------
-- Cached spell reads
-- GetSpellCooldown, GetSpellPowerCost and GetSpellInfo build new tables on
-- every call, and the HUD, cooldown bar, plates and reminders ask about the
-- same spells many times a second. Each answer is kept for a moment and
-- dropped early by the events that change it (a generation number per kind,
-- so nothing is allocated to forget them).
---------------------------------------------------------------------------
-- Costs and cast times only change with auras, casts, ranks, gear and
-- level, which all clear them below; the time limit is a safety net.
local CD_TTL, COST_TTL = 0.2, 5
local cdGen, costGen = 1, 1
local cdAt, cdTill, cdData = {}, {}, {}
local costAt, costTill, costData = {}, {}, {}
local castAt, castTill, castData = {}, {}, {}
local reads = { cooldown = 0, cost = 0, info = 0 }
ME.SpellReads = reads

-- C_Spell.GetSpellCooldown(id), shared by every caller. Do not change the
-- returned table.
function ME.SpellCooldown(id)
	if not id then return nil end
	local t = now()
	if cdAt[id] == cdGen and t < cdTill[id] then return cdData[id] or nil end
	reads.cooldown = reads.cooldown + 1
	local cd = Try(C_Spell.GetSpellCooldown, id)
	local till = t + CD_TTL
	if type(cd) == "table" then
		-- Readable numbers (out of combat): a cooldown only starts with an
		-- event, which clears this, and its end is known, so keep it longer
		-- but re-read the moment it ends.
		local st, dur = cd.startTime, cd.duration
		if st ~= nil and dur ~= nil and not issecret(st) and not issecret(dur) then
			till = t + 1
			local e = st + dur
			if dur > 0 and e > t and e < till then till = e end
		end
	else
		cd = nil
	end
	cdData[id], cdAt[id], cdTill[id] = cd or false, cdGen, till
	return cd
end

-- Changes whenever the game reports a cooldown change.
function ME.CooldownGen() return cdGen end

-- Forget every cached spell read (events below, and tests).
function ME.ForgetSpellReads(cooldowns, costs)
	if cooldowns ~= false then cdGen = cdGen + 1 end
	if costs ~= false then costGen = costGen + 1 end
end

ME:On("SPELL_UPDATE_COOLDOWN", function() cdGen = cdGen + 1 end)
-- Clearcasting, Arcane Blast stacks and Heating Up change costs and cast
-- times through auras; a cast or a new rank can change them too.
ME:On("UNIT_AURA", function(unit) if unit == "player" then costGen = costGen + 1; ME.ForgetBuffs() end end)
ME:On("UNIT_SPELLCAST_SUCCEEDED", function(unit)
	if unit == "player" then cdGen, costGen = cdGen + 1, costGen + 1 end
end)
ME:On("PLAYER_EQUIPMENT_CHANGED", function() costGen = costGen + 1 end)
ME:On("PLAYER_LEVEL_UP", function() costGen = costGen + 1 end)
ME:Listen("SPELLS_UPDATED", function() cdGen, costGen = cdGen + 1, costGen + 1 end)

---------------------------------------------------------------------------
-- Spell readiness
---------------------------------------------------------------------------
-- Returns ready(bool), reason ("mana" | "cooldown" | "unknown" | "unusable").
function ME.Ready(key)
	local id = ME.Spell(key)
	if not id then return false, "unknown" end
	local usable, noMana = C_Spell.IsSpellUsable(id)
	if not Bool(usable) then
		return false, Bool(noMana) and "mana" or "unusable"
	end
	local cd = ME.SpellCooldown(id)
	if cd then
		local active = cd.isActive
		if active ~= nil and not issecret(active) then
			-- isActive / isOnGCD are never secret: usable for logic in combat.
			if active and not Bool(cd.isOnGCD) then return false, "cooldown" end
		else
			local dur = Plain(cd.duration)
			if dur and dur > 1.6 then return false, "cooldown" end
		end
	end
	return true
end

function ME.OnCooldown(key)
	local _, why = ME.Ready(key)
	return why == "cooldown"
end

function ME.OutOfMana(key)
	local _, why = ME.Ready(key)
	return why == "mana"
end

-- true / false / nil (no target or not applicable)
function ME.InRange(key)
	local id = ME.Spell(key)
	if not id or not S.hasTarget then return nil end
	local r = Try(C_Spell.IsSpellInRange, id, "target")
	if r == nil or issecret(r) then return nil end
	return r and true or false
end

---------------------------------------------------------------------------
-- Procs
-- Auras are hidden in combat and this build has no proc-glow data, so procs
-- are also read from two things that stay visible: a spell's current mana
-- cost (Clearcasting / Missile Barrage make spells free; Arcane Blast stacks
-- double its cost) and its current cast time (Heating Up shortens Pyroblast).
---------------------------------------------------------------------------
local function readManaCost(id)
	reads.cost = reads.cost + 1
	local costs = Try(C_Spell.GetSpellPowerCost, id)
	if type(costs) ~= "table" then return nil end
	for _, c in ipairs(costs) do
		local kind = Plain(c.type)
		if kind == nil or kind == 0 then return Plain(c.cost) end
	end
	return nil
end

local function manaCost(key)
	local id = ME.Spell(key)
	if not id or not C_Spell.GetSpellPowerCost then return nil end
	local t = now()
	if costAt[id] == costGen and t < costTill[id] then return costData[id] or nil end
	local v = readManaCost(id)
	costData[id], costAt[id], costTill[id] = v or false, costGen, t + COST_TTL
	return v
end
ME.ManaCost = manaCost

local function castTime(key)
	local id = ME.Spell(key)
	if not id or not C_Spell.GetSpellInfo then return nil end
	local t = now()
	if castAt[id] == costGen and t < castTill[id] then return castData[id] or nil end
	reads.info = reads.info + 1
	local info = Try(C_Spell.GetSpellInfo, id)
	local v = type(info) == "table" and Plain(info.castTime) or nil
	castData[id], castAt[id], castTill[id] = v or false, costGen, t + COST_TTL
	return v
end

-- Is mana below `fraction` of maximum? Mana itself is hidden, but maximum
-- mana, each spell's cost and "not enough mana for this spell" are not, so
-- an unaffordable spell that costs no more than the threshold proves it.
-- Returns true (definitely below), false (not shown to be below), or nil
-- when this cannot be worked out. The second value is the highest share of
-- maximum mana this method can detect (the dearest spell under the threshold).
function ME.ManaBelow(fraction)
	local max = Plain(UnitPowerMax("player", 0))
	if not max or max <= 0 then return nil end
	local limit, best, any = fraction * max, 0, false
	for key in pairs(ME.Spells.DEFS) do
		local id = ME.Spell(key)
		local cost = id and manaCost(key)
		if cost and cost > 0 then
			any = true
			if cost <= limit then
				if cost > best then best = cost end
				local _, noMana = C_Spell.IsSpellUsable(id)
				if Bool(noMana) then return true, cost / max end
			end
		end
	end
	if not any or best == 0 then return nil end
	return false, best / max
end

-- Clearcasting: the next damage spell is free, so every nuke costs 0.
local function clearcastByCost()
	local key = ME.FirstKnown("Frostbolt", "Fireball")
	local c = key and manaCost(key)
	return c ~= nil and c == 0
end

local pyroBase = 0
-- Heating Up stacks from Pyroblast's cast time (each stack removes 25%).
local function heatingUpByCastTime()
	if ME.Remembered("PoM") then return nil end
	local ct = castTime("Pyroblast")
	if not ct or ct <= 0 then return nil end
	if ct > pyroBase then pyroBase = ct end
	if pyroBase <= 0 then return nil end
	return math.floor((1 - ct / pyroBase) * 4 + 0.5)
end

local abBase
-- Arcane Blast stacks from its mana cost (+100% per stack).
local function arcaneBlastByCost()
	local c = manaCost("ArcaneBlast")
	if not c or c <= 0 then return nil end
	local base = abBase
	if ME.Remembered("ArcanePower") then
		-- Arcane Power adds 30%. The timer and the real buff start and end a
		-- moment apart, so a cost read now never becomes the new base.
		c = c / 1.3
		base = base or c
	elseif not base or c < base then
		abBase, base = c, c
	end
	return math.max(0, math.min(4, math.floor(c / base + 0.5) - 1))
end

-- Talents that make each proc possible (Forever 1.60.1 data).
local PROC_TALENT = { Clearcasting = 11213, MissileBarrage = 400588, FingersOfFrost = 400647, HeatingUp = 400624 }

function ME.Proc(name)
	local talent = PROC_TALENT[name]
	if talent and ME.TalentRank(talent, 1) == 0 then return false end
	if name == "Clearcasting" then
		return ME.HasBuff("Clearcasting") == true or clearcastByCost()
	elseif name == "MissileBarrage" then
		if S.overlay.ArcaneMissiles or ME.HasBuff("MissileBarrage") == true then return true end
		-- Free Arcane Missiles while other spells still cost mana.
		local c = manaCost("ArcaneMissiles")
		return c ~= nil and c == 0 and not clearcastByCost()
	elseif name == "FingersOfFrost" then
		if S.overlay.IceLance then return true end
		local has = ME.HasBuff("FingersOfFrost")
		if has ~= nil then return has end
		-- Hidden in combat: use the estimate (see "Fingers of Frost estimate").
		return ME.FingersEstimate() > 0
	elseif name == "HeatingUp" then
		return ME.HeatingUpStacks() >= 3
	elseif name == "Frozen" then
		return S.frozenHits > 0 and now() < S.frozenExpire
	end
	return false
end

-- The game may report what a cast changed a moment after the cast itself.
local function justCast(key) return S.lastCast == key and now() - (S.lastCastTime or 0) < 0.5 end

function ME.ArcaneBlastStacks()
	local byCost = arcaneBlastByCost()
	local counted = now() < S.abExpire and S.abStacks or 0
	if not byCost then return counted end
	if justCast("ArcaneBlast") then return math.max(byCost, counted) end
	-- Keep the count in step: Clearcasting makes Blast free, and then only
	-- the count is left.
	S.abStacks = byCost
	if byCost > 0 and now() >= S.abExpire then S.abExpire = now() + 18 end
	return byCost
end

function ME.HeatingUpStacks()
	-- Heating Up is a Fire talent: without it there are no stacks at all.
	if ME.TalentRank(400624, 1) == 0 then return 0 end
	if justCast("Pyroblast") then return 0 end -- it has just used them up
	if S.overlay.Pyroblast then return 3 end
	local has, aura = ME.HasBuff("HeatingUp")
	local n = has and stacksOf(aura)
	if n then return n end
	local byCast = heatingUpByCastTime()
	if byCast then
		-- Kept: under Presence of Mind the cast time says nothing.
		if byCast > 0 and (S.huStacks ~= byCast or now() >= S.huExpire) then S.huExpire = now() + 20 end
		S.huStacks = byCast
		return byCast
	end
	-- Lower bound from Fire Blast casts (crits add more, unseen).
	return now() < S.huExpire and S.huStacks or 0
end

-- Do you have the Heating Up talent? (When the talents themselves cannot
-- be read: it opens at 15 points in Fire, so it is the 16th at the least.)
function ME.HasHeatingUp()
	return ME.TalentRank(400624, (ME.specPoints.FIRE or 0) >= 16 and 1 or 0) > 0
end

function ME.ScorchStacks()
	return now() < S.scorchExpire and S.scorchStacks or 0
end
function ME.ScorchRemaining()
	return math.max(0, S.scorchExpire - now())
end

-- Winter's Chill: Frostbolts stack it on the target (5 max, 15 s) and the
-- next Cone of Cold spends it.
function ME.WintersChill()
	return now() < S.wcExpire and S.wcStacks or 0
end

---------------------------------------------------------------------------
-- Polymorph, wand, mana gem
---------------------------------------------------------------------------
-- Polymorph ranks 1-4, then Pig, Turtle and Cow (each its own spell ID).
local SHEEP_SECONDS = { [118] = 20, [12824] = 30, [12825] = 40, [12826] = 50,
	[28272] = 50, [28271] = 50, [28270] = 50 }

-- Seconds left on the player's last Polymorph. The debuff itself is hidden,
-- so this is a timer from the cast, ended early when a break is detected
-- (see the sheep tracking below).
function ME.SheepRemaining()
	return math.max(0, S.sheepStart + S.sheepDur - now())
end

-- Sheep tracking. The sheeped enemy is followed by its nameplate unit, and
-- the timer is ended as soon as any of these is seen:
--   * you land a damaging spell while targeting it,
--   * it starts casting,
--   * it picks a target again (a polymorphed enemy has none),
--   * it dies or its nameplate goes away (and does not come back: the
--     game often drops and re-creates a plate when the enemy turns into a
--     sheep, so a plate that returns within a moment is followed again).
--
-- Which enemy is the sheep. In combat the game hides enemies' GUIDs, so a
-- plate that is dropped and re-created cannot be matched by GUID. Your
-- focus and target are exact (UnitIsUnit is never hidden): when the sheep
-- was your focus or target as the cast began, and still is, that "anchor"
-- names it. Only without an anchor is a re-created plate matched by
-- timing, and then only a plate that looks sheeped (no target, no cast)
-- and is the only such one; if two qualify, the sheep is "unknown": its
-- timer runs on, but nothing is called a break.
S.targetSerial, S.focusSerial = 0, 0
local function anchorValid()
	local a = S.sheepAnchor
	if a == "focus" then return S.focusSerial == S.sheepAnchorSerial and Bool(UnitExists("focus")) end
	if a == "target" then return S.targetSerial == S.sheepAnchorSerial and Bool(UnitExists("target")) end
	return false
end
-- Is `unit` the sheep? true / false, or nil when it cannot be told.
local function isSheep(unit)
	if anchorValid() then return Bool(UnitIsUnit(unit, S.sheepAnchor)) end
	if S.sheepUnit then return Bool(UnitIsUnit(unit, S.sheepUnit)) end
	return nil
end
ME.IsSheep = isSheep

local function endSheep(broke, why)
	if S.sheepDur == 0 then return end
	-- A sheep whose timer has run out cannot "break": it simply ended.
	if broke and ME.SheepRemaining() <= 0 then broke = false end
	S.sheepStart, S.sheepDur, S.sheepUnit, S.sheepSignal = 0, 0, nil, nil
	S.sheepGUID, S.sheepLostAt, S.sheepAnchor, S.sheepAdopted = nil, nil, nil, nil
	if broke then
		S.sheepBrokeAt = now()
		S.sheepBrokeWhy = why
		ME:Fire("SHEEP_BROKE", why)
	else
		ME:Fire("SHEEP_ENDED")
	end
end
ME.EndSheep = endSheep

local function nameplateFor(token)
	if not Bool(UnitExists(token)) then return nil end
	for i = 1, 40 do
		local unit = PLATE_UNITS[i]
		if Bool(UnitExists(unit)) and Bool(UnitIsUnit(unit, token)) then return unit end
	end
end

ME.NameplateFor = nameplateFor

local function sheepAlive(unit)
	return unit and Bool(UnitExists(unit)) and not Bool(UnitIsDead(unit))
end

-- Set by the re-sheep button just before it casts (see SheepButton.lua).
ME.resheepClickAt, ME.resheepMode = 0, nil

local function startSheep(duration)
	local t = now()
	local unit, anchor, serial
	if not (S.castStartKey and S.castStartKey:find("^Polymorph") and t - (S.castStartAt or 0) < 10) then
		-- No cast start seen (Presence of Mind makes it instant): it went to
		-- the target of this moment.
		S.castTargetPlate = nameplateFor("target")
		S.castTargetGUID = Plain(ME.Try(UnitGUID, "target"))
		S.castTargetSerial, S.castFocusSerial = S.targetSerial, S.focusSerial
		S.castAnchor = Bool(UnitExists("target")) and (Bool(UnitIsUnit("target", "focus")) and "focus" or "target") or nil
	end
	-- The enemy targeted when the cast began. If you have tabbed away since,
	-- the current target is not the sheep: never fall back to it.
	local sameTarget = S.castTargetSerial == S.targetSerial
	if S.castAnchor == "focus" and S.castFocusSerial == S.focusSerial then
		anchor, serial = "focus", S.focusSerial
	elseif S.castAnchor and sameTarget then
		anchor, serial = "target", S.targetSerial
	end
	if t - ME.resheepClickAt < 3 and ME.resheepMode == "focus" and not anchor then
		-- Cast from the re-sheep button on the focus.
		anchor, serial = "focus", S.focusSerial
	end
	unit = S.castTargetPlate or (anchor and nameplateFor(anchor)) or nil
	S.sheepStart, S.sheepDur = t, duration
	S.sheepUnit, S.lastSheepUnit = unit, unit
	S.sheepAnchor, S.sheepAnchorSerial, S.sheepAdopted = anchor, serial, nil
	S.sheepGUID = S.castTargetGUID or (unit and Plain(ME.Try(UnitGUID, unit))) or nil
	S.castTargetPlate, S.castTargetGUID, S.castAnchor = nil, nil, nil
	S.sheepLostAt = nil
	S.sheepSignal, S.sheepCalibrateAt, S.sheepTargetSince = nil, t + 1, nil
	ME:Fire("SHEEP", duration)
end

-- Seconds a lost sheep plate may take to come back before the sheep is
-- counted as dead or out of sight.
local SHEEP_GRACE = 2

local function watchSheep()
	if S.sheepDur == 0 then return end
	-- Timer run out: the sheep is over. Clearing it here keeps a stale
	-- nameplate token from "breaking" it later (a recycled plate starting
	-- a cast, or a Frostbolt on that mob in the next fight).
	if now() >= S.sheepStart + S.sheepDur then
		endSheep(false)
		return
	end
	if S.sheepLostAt and now() - S.sheepLostAt >= SHEEP_GRACE then
		endSheep(false)
		return
	end
	-- With an anchor, the plate is always the anchor's (re-found if lost).
	if anchorValid() then
		local a = S.sheepAnchor
		if Bool(UnitIsDead(a)) then endSheep(false) return end
		local g = S.sheepGUID and S.sheepUnit and Plain(Try(UnitGUID, S.sheepUnit))
		if g ~= S.sheepGUID and not (S.sheepUnit and Bool(UnitIsUnit(S.sheepUnit, a))) then
			local plate = nameplateFor(a)
			local pg = plate and S.sheepGUID and Plain(Try(UnitGUID, plate))
			if plate and (not pg or pg == S.sheepGUID) then S.sheepUnit, S.lastSheepUnit, S.sheepLostAt = plate, plate, nil end
		end
	end
	local unit = S.sheepUnit
	if not unit then return end
	if Bool(UnitIsDead(unit)) then
		endSheep(false)
		return
	end
	if not Bool(UnitExists(unit)) then
		S.sheepUnit, S.sheepLostAt = nil, now()
		return
	end
	-- The plate token now shows another enemy: the game re-used it.
	local guid = S.sheepGUID and Plain(Try(UnitGUID, unit))
	if guid and guid ~= S.sheepGUID then
		S.sheepUnit, S.sheepLostAt = nil, now()
		return
	end
	local hasTarget = Bool(UnitExists(unit .. "target"))
	if S.sheepSignal == nil then
		-- One second after the cast: a sheeped enemy should have no target.
		-- If it still shows one, this signal cannot be trusted for this sheep.
		if now() >= S.sheepCalibrateAt then S.sheepSignal = not hasTarget end
	elseif S.sheepSignal and hasTarget then
		-- Must hold for a full second: a flicker is not a broken sheep.
		S.sheepTargetSince = S.sheepTargetSince or now()
		if now() - S.sheepTargetSince >= 1.0 then endSheep(true, "it is attacking again") end
	else
		S.sheepTargetSince = nil
	end
end

local rangedSlot
function ME.HasWand()
	if rangedSlot == nil then
		rangedSlot = (GetInventorySlotInfo and Try(GetInventorySlotInfo, "RANGEDSLOT")) or 18
	end
	return GetInventoryItemID("player", rangedSlot) ~= nil
end

-- Is the target a spellcaster? Its power type is readable: casters use
-- mana. A cast seen from it this fight also counts.
function ME.TargetIsCaster()
	if not S.hasTarget then return false end
	if S.targetIsCaster then return true end
	-- Read both returns: passing the call straight into Plain would make
	-- the token its fallback.
	local pType, token = Try(UnitPowerType, "target")
	pType, token = Plain(pType), Plain(token)
	return pType == 0 or token == "MANA"
end

-- Unit tokens of everyone else in your group: raid1..raid40 in a raid
-- (yourself left out), party1..party4 in a party, none alone.
function ME.GroupUnits()
	local out = {}
	if not (IsInGroup and Bool(IsInGroup())) then return out end
	if IsInRaid and Bool(IsInRaid()) then
		local n = Plain(GetNumGroupMembers and GetNumGroupMembers()) or 40
		for i = 1, math.min(40, n) do
			local unit = "raid" .. i
			if not Bool(UnitIsUnit(unit, "player")) then out[#out + 1] = unit end
		end
	else
		for i = 1, 4 do out[#out + 1] = "party" .. i end
	end
	return out
end

local HEALERS = { PRIEST = true, DRUID = true, SHAMAN = true, PALADIN = true }
-- A healing class in the group (Amplify Magic boosts their heals on you).
function ME.HealerInGroup()
	if not (IsInGroup and IsInGroup()) then return false end
	local prefix = (IsInRaid and IsInRaid()) and "raid" or "party"
	for i = 1, (GetNumGroupMembers() or 0) do
		local _, class = UnitClass(prefix .. i)
		if HEALERS[Plain(class)] then return true end
	end
	return false
end

-- Cannibalize needs a humanoid or undead corpse within 5 yards. Returns
-- true / false, or nil when the corpse type is hidden from addons.
local CANNIBAL_TYPES = { [6] = true, [7] = true } -- creature type IDs: Undead, Humanoid
function ME.CannibalizeCorpse()
	if not (Bool(UnitExists("target")) and Bool(UnitIsDead("target"))) then return false end
	local hidden = false
	if not Bool(UnitIsPlayer("target")) then -- player corpses always qualify
		local _, typeID = Try(UnitCreatureType, "target")
		typeID = Plain(typeID)
		if typeID ~= nil and not CANNIBAL_TYPES[typeID] then return false end
		hidden = (typeID == nil)
		S.corpseTypeHidden = hidden
	end
	-- Range: the spell's own check if it answers, otherwise the ~10 yard check.
	local id = ME.Spell("Cannibalize")
	local r = id and Plain(Try(C_Spell.IsSpellInRange, id, "target"))
	-- (That one may be blocked in combat.)
	local blocked = ME.Range and ME.Range.Restricted and ME.Range.Restricted("target")
	if r == nil and not blocked then r = Plain(Try(CheckInteractDistance, "target", 3)) end
	if r == false then return false end
	if hidden then return nil end
	return true
end

-- The most mana a gem gives back, so it is used only once that much is
-- missing and none of it is wasted.
function ME.GemMana(key)
	local id = ME.ItemID(key)
	for _, g in ipairs(ME.GEMS) do if g.item == id then return g.most end end
end

-- In a dungeon or a raid.
function ME.InDungeon()
	local inside, kind = Try(rawget(_G, "IsInInstance"))
	kind = Plain(kind)
	return Bool(inside) and (kind == "party" or kind == "raid")
end

-- Is at least `amount` mana missing? Reads mana directly where the game
-- allows it; otherwise "mana below max - amount" from unaffordable spells.
-- true / false / nil (cannot tell).
function ME.ManaMissingAtLeast(amount)
	local max = Plain(UnitPowerMax("player", 0))
	if not max or max <= 0 then return nil end
	local cur = Plain(UnitPower("player", 0))
	if type(cur) == "number" then return max - cur >= amount end
	if amount >= max then return false end
	local below = ME.ManaBelow((max - amount) / max)
	return below
end
-- Loss of control that Will of the Forsaken breaks (fear, charm, sleep).
-- Returns true when one of those is on you, "unknown" when you have lost
-- control but the game hides the kind, false when in control, nil when the
-- client cannot say.
local FORSAKEN_BREAKS = { FEAR = true, FEAR_MECHANIC = true, CHARM = true, SLEEP = true, POSSESS = true }
function ME.Controlled()
	local L = rawget(_G, "C_LossOfControl")
	if not (L and L.GetActiveLossOfControlDataCount and L.GetActiveLossOfControlData) then return nil end
	local n = Plain(Try(L.GetActiveLossOfControlDataCount))
	if type(n) ~= "number" then return nil end
	local unknown = false
	for i = 1, n do
		local d = Try(L.GetActiveLossOfControlData, i)
		if type(d) == "table" then
			local kind = d.locType
			if issecret(kind) then unknown = true
			elseif FORSAKEN_BREAKS[kind or ""] then return true end
		end
	end
	-- The game hides the kind. Fear and charm take your control away, a stun
	-- or a root does not, and that much it does tell.
	if unknown then
		local full = Try(rawget(_G, "HasFullControl"))
		if full ~= nil and not issecret(full) and not full then return true end
	end
	return unknown and "unknown" or false
end

-- The biggest mana gem in the bags that is off cooldown, as an "item:<id>"
-- key, and how many more you carry.
function ME.ReadyManaGem()
	if not (C_Item and C_Item.GetItemCount) then return nil end
	local best, more = nil, 0
	for _, g in ipairs(ME.GEMS) do
		local n = Plain(Try(C_Item.GetItemCount, g.item), 0) or 0
		if n > 0 and best then more = more + 1
		elseif n > 0 then
			local start, dur = Try(C_Item.GetItemCooldown, g.item)
			start, dur = Plain(start), Plain(dur)
			-- Unreadable cooldown: assume ready rather than hide the option.
			-- (Shared: with this one not ready, none is.)
			if start and dur and dur > 1.6 and start + dur > now() then return nil end
			best = "item:" .. g.item
		end
	end
	return best, more
end

---------------------------------------------------------------------------
-- World scan (target, enemy count, threat, movement)
---------------------------------------------------------------------------
local function hostile(unit)
	return Bool(UnitExists(unit)) and Bool(UnitCanAttack("player", unit)) and not Bool(UnitIsDead(unit))
end

---------------------------------------------------------------------------
-- Enemy casts: what the target, the focus and nearby enemies are casting.
-- The spell's name comes from the cast event's spell ID or from
-- UnitCastingInfo, whichever the game shows; hidden values count as
-- "unknown" and are never compared.
---------------------------------------------------------------------------
-- Casts worth an interrupt above all others: heals, and fears / other
-- crowd control on you.
local HEALS = {}
for _, n in ipairs({ "Heal", "Lesser Heal", "Greater Heal", "Flash Heal", "Renew", "Prayer of Healing",
	"Healing Wave", "Lesser Healing Wave", "Chain Heal", "Healing Touch", "Regrowth", "Rejuvenation",
	"Holy Light", "Flash of Light", "Dark Mending", "Healing Ward", "Mend", "Heal Brethren" }) do HEALS[n] = true end
local CONTROL = {}
for _, n in ipairs({ "Fear", "Howl of Terror", "Psychic Scream", "Intimidating Shout", "Terrify", "Terrifying Screech",
	"Bellowing Roar", "Death Coil", "Sleep", "Hibernate", "Hex", "Polymorph", "Mind Control", "Seduction",
	"Entangling Roots", "Banish", "Domination" }) do CONTROL[n] = true end
-- Fire and Frost spells (for Fire Ward / Frost Ward), by name.
local function schoolOf(name)
	local n = name:lower()
	if n:find("ward") then return nil end
	if n:find("fire") or n:find("flame") or n:find("scorch") or n:find("pyro") or n:find("immolat")
		or n:find("incinerat") or n:find("lava") or n:find("searing") or n:find("hellfire") then
		return "FIRE"
	end
	if n:find("frost") or n:find("^ice ") or n:find(" ice ") or n:find("blizzard") or n:find("cone of cold")
		or n:find("chill") or n:find("freez") or n:find("icicle") then
		return "FROST"
	end
	return nil
end
ME.CastSchool = schoolOf

local function has(v) return issecret(v) or v ~= nil end
local casts = {} -- unit token -> { channel, name, kind, school, noKick, at }

-- What `unit` is casting now (nil when nothing is seen). spellID is the
-- cast event's, when there is one.
local function readCast(unit, spellID, channel)
	local name, noKick, sid
	local ok, n, _, _, _, _, _, _, ni, id = pcall(UnitCastingInfo, unit)
	if ok and has(n) then
		name, noKick, sid, channel = n, ni, id, false
	elseif rawget(_G, "UnitChannelInfo") then
		local ok2, cn, _, _, _, _, _, cni, cid = pcall(UnitChannelInfo, unit)
		if ok2 and has(cn) then name, noKick, sid, channel = cn, cni, cid, true end
	end
	if has(name) then S.castInfoSeen = true end
	if name == nil and spellID == nil then return nil end
	local info = { channel = channel and true or false, at = now() }
	if issecret(name) or type(name) ~= "string" then name = nil end
	if not name then
		local idv = (spellID ~= nil and not issecret(spellID)) and spellID or ((sid ~= nil and not issecret(sid)) and sid or nil)
		name = idv and ME.Spells.SpellName(idv) or nil
	end
	info.name = name
	if name then
		info.kind = (HEALS[name] and "heal") or (CONTROL[name] and "control") or nil
		info.school = schoolOf(name)
	end
	if noKick ~= nil and not issecret(noKick) then info.noKick = noKick and true or false end
	return info
end

-- The cast seen on `unit` ("target", "focus", "nameplateN"), or nil.
function ME.CastInfo(unit) return casts[unit] end

-- Is the unit casting something Counterspell can stop? false when it is
-- not casting or the cast cannot be interrupted.
function ME.Kickable(unit)
	local busy = (unit == "target" and S.targetCasting) or (unit == "focus" and S.focusCasting)
	if not busy then return false end
	local c = casts[unit]
	return not (c and c.noKick == true)
end

-- A Fire or Frost spell coming at you: from your target, or from an enemy
-- that has you targeted. Returns "FIRE", "FROST" or nil.
function ME.IncomingSchool()
	for unit, c in pairs(casts) do
		if c.school and now() - c.at < 10 then
			local onMe
			if unit == "target" or unit == "focus" then
				onMe = true
			else
				local v = Try(UnitIsUnit, unit .. "target", "player")
				onMe = issecret(v) or v == true
			end
			if onMe then return c.school end
		end
	end
	return nil
end

---------------------------------------------------------------------------
-- Creature types (Polymorph works on Beasts, Humanoids and Critters).
-- Remembered per enemy while readable, since the game may hide it later.
---------------------------------------------------------------------------
local TYPE_NAMES = { Beast = true, Humanoid = true, Critter = true, Dragonkin = false, Demon = false,
	Elemental = false, Giant = false, Undead = false, Mechanical = false, Totem = false,
	["Not specified"] = false, ["Non-combat Pet"] = true, ["Gas Cloud"] = false }
local TYPE_IDS = { [1] = true, [7] = true, [8] = true, [12] = true }
-- Remembered by GUID, and by nameplate token while that plate stays up
-- (in combat the GUID can be hidden too).
local sheepableByGUID, sheepableByPlate = {}, {}
-- true / false, or nil when the game does not say (counts as "allowed").
function ME.CanSheep(unit)
	if not Bool(UnitExists(unit)) then return nil end
	if Bool(UnitIsPlayer(unit)) then return true end
	local guid = Plain(Try(UnitGUID, unit))
	local name, id = Try(UnitCreatureType, unit)
	name, id = Plain(name), Plain(id)
	local ok
	if type(name) == "string" and TYPE_NAMES[name] ~= nil then ok = TYPE_NAMES[name]
	elseif type(id) == "number" and id > 0 then ok = TYPE_IDS[id] or false end
	local plate = unit:find("^nameplate") and unit or nil
	if ok ~= nil then
		if guid then sheepableByGUID[guid] = ok end
		if plate then sheepableByPlate[plate] = ok end
	else
		ok = (guid and sheepableByGUID[guid])
		if ok == nil and plate then ok = sheepableByPlate[plate] end
	end
	return ok
end

-- Can any enemy in the fight other than your target be polymorphed?
function ME.SheepableAdd()
	for i = 1, 40 do
		local unit = PLATE_UNITS[i]
		if Bool(UnitExists(unit)) and not Bool(UnitIsUnit(unit, "target")) and Bool(UnitCanAttack("player", unit))
			and not Bool(UnitIsDead(unit)) and Bool(UnitAffectingCombat(unit)) and ME.CanSheep(unit) ~= false
			and ME.InMyFight(unit) then
			return true
		end
	end
	return false
end

---------------------------------------------------------------------------
-- A humanoid running away at low health ("attempts to run away in fear").
---------------------------------------------------------------------------
S.fleeAt = 0
function ME.TargetFleeing()
	if not S.hasTarget or now() - S.fleeAt > 10 then return false end
	if S.fleeGUID then
		local g = Plain(Try(UnitGUID, "target"))
		if g and g ~= S.fleeGUID then return false end
	end
	return true
end

-- Are you moving? Your speed is hidden in a fight, this answer is not.
local function playerMoving()
	local v = Try(rawget(_G, "IsPlayerMoving"))
	if has(v) and not issecret(v) then return v and true or false end
	return (Plain((Try(GetUnitSpeed, "player")), 0) or 0) > 0
end

-- Is this enemy, already in combat, in YOUR fight? Alone, that is one with
-- you or your pet on its threat list: another player's enemies next to you
-- are not. In a group, any but those someone outside it hit first. When the
-- game does not say, it counts.
local function inMyFight(unit)
	if Bool(Try(rawget(_G, "IsInGroup"))) then return not Bool(Try(rawget(_G, "UnitIsTapDenied"), unit)) end
	local ok, v = pcall(UnitThreatSituation, "player", unit)
	if not ok or has(v) then return true end
	if Bool(UnitExists("pet")) then
		ok, v = pcall(UnitThreatSituation, "pet", unit)
		if not ok or has(v) then return true end
	end
	return Bool(Try(UnitIsUnit, unit .. "target", "player"))
end
ME.InMyFight = inMyFight

local WATCHED = { "MissileBarrage", "Clearcasting", "FingersOfFrost", "HeatingUp" }
local procState = {}

local lastScan = 0
function State:Refresh(force)
	local t = now()
	if not force and t - lastScan < 0.2 then return end
	lastScan = t

	S.inCombat = Bool(UnitAffectingCombat("player"))
	S.hasTarget = hostile("target")
	S.moving = playerMoving()

	-- The same for your own cast: when the game plainly shows none, none is
	-- running, whatever event got lost.
	if S.casting and t - (S.castStartAt or 0) > 0.5 then
		local ok1, a = pcall(UnitCastingInfo, "player")
		local ok2, b = pcall(UnitChannelInfo, "player")
		if ok1 and ok2 and not has(a) and not has(b) then S.casting, S.channeling = nil, nil end
	end

	-- A missed stop event must not leave "casting" on: once the game has
	-- shown cast info at all, a target that plainly casts nothing is idle.
	if S.targetCasting and S.castInfoSeen and t - (S.targetCastAt or 0) > 0.5 then
		local ok1, a = pcall(UnitCastingInfo, "target")
		local ch = rawget(_G, "UnitChannelInfo")
		local ok2, b = true, nil
		if ch then ok2, b = pcall(ch, "target") end
		if ok1 and ok2 and not has(a) and not has(b) then
			S.targetCasting, S.targetChanneling, casts.target = false, false, nil
		end
	end

	if S.hasTarget then
		local c = Plain(UnitClassification("target"), "normal")
		S.targetElite = (c == "elite" or c == "worldboss" or c == "rareelite")
		local threat = Plain(Try(UnitThreatSituation, "player", "target"))
		S.aggro = threat ~= nil and threat >= 2
	else
		S.targetElite, S.aggro = false, false
	end

	-- Enemies = hostile nameplates in your fight (the target counts once).
	-- S.sheeped: your sheep is one of them.
	-- S.close counts those within 10 yards (Cone of Cold, Frost Nova,
	-- Arcane Explosion); S.closeKnown is false when no range check answered.
	local n, targetCounted, sheeped = 0, false, false
	local close, closeKnown = 0, false
	local R = ME.Range
	for i = 1, 40 do
		local unit = PLATE_UNITS[i]
		if hostile(unit) and Bool(UnitAffectingCombat(unit)) and inMyFight(unit) then
			n = n + 1
			if Bool(UnitIsUnit(unit, "target")) then targetCounted = true end
			if S.sheepDur > 0 and isSheep(unit) == true then sheeped = true end
			local c = R and R.Close and R:Close(unit)
			if c ~= nil then closeKnown = true end
			if c == true then close = close + 1 end
		end
	end
	S.close, S.closeKnown = close, closeKnown
	if S.hasTarget and not targetCounted and (n == 0 or S.inCombat) then
		n = math.max(n, 1)
	end
	if n >= 2 and S.enemies < 2 then S.addsAt = t end -- a second enemy just joined
	watchSheep()
	S.enemies = n
	S.sheeped = sheeped and ME.SheepRemaining() > 0

	-- Announce procs as they appear (drives the banners).
	for i = 1, #WATCHED do
		local name = WATCHED[i]
		local on = ME.Proc(name) and true or false
		if on ~= (procState[name] or false) then
			procState[name] = on
			ME:Fire("PROC", name, on)
		end
	end
end

---------------------------------------------------------------------------
-- Cast tracking
---------------------------------------------------------------------------
local DAMAGE = {
	Fireball = true, Frostbolt = true, FrostfireBolt = true, ArcaneBlast = true, ArcaneWrath = true,
	Pyroblast = true, Scorch = true, FireBlast = true, IceLance = true, ConeOfCold = true,
	ArcaneExplosion = true, BlastWave = true, Flamestrike = true,
}
-- Spells that damage only the current target (used to spot a broken sheep).
local SINGLE_TARGET = { Fireball = true, Frostbolt = true, FrostfireBolt = true, ArcaneBlast = true,
	ArcaneWrath = true, Pyroblast = true, Scorch = true, FireBlast = true, IceLance = true,
	ArcaneMissiles = true, Shoot = true }
local CAST_TIME = { Fireball = true, Frostbolt = true, FrostfireBolt = true, ArcaneBlast = true,
	ArcaneWrath = true, Pyroblast = true, Scorch = true, Flamestrike = true, Polymorph = true }

local BUFF_MEMORY = {
	ArcaneIntellect = { "Intellect", 3600 }, ArcaneBrilliance = { "Intellect", 3600 },
	FrostArmor = { "Armor", 1800 }, IceArmor = { "Armor", 1800 }, MageArmor = { "Armor", 1800 },
	IceBarrier = { "IceBarrier", 60 }, ManaShield = { "ManaShield", 60 },
	ArcanePower = { "ArcanePower", 15 },
	-- Presence of Mind has no duration: it lasts until the next cast-time spell.
	PresenceOfMind = { "PoM", 600 }, Evocation = { "Evocation", 8 },
	DampenMagic = { "Dampen", 600 }, AmplifyMagic = { "Amplify", 600 },
	FireWard = { "FireWard", 30 }, FrostWard = { "FrostWard", 30 },
}
-- Frost Armor and Ice Armor chill melee attackers; Mage Armor does not.
-- They share the "Armor" memory (for the reminder), so this one is apart.
local CHILL_ARMOR = { FrostArmor = true, IceArmor = true }

---------------------------------------------------------------------------
-- Fingers of Frost estimate. In combat the buff is hidden, and the game's
-- "buff gained" combat-text event says only that *a* buff started, not
-- which. With the talent, a buff that starts shortly after one of your
-- Chill effects, when you have not just cast a buff yourself, is taken to
-- be Fingers of Frost: 2 charges, 15 s, one used by each damaging spell.
---------------------------------------------------------------------------
local CHILL = { Frostbolt = true, ConeOfCold = true, Blizzard = true, FrostfireBolt = true }
S.fofCharges, S.fofExpire, S.lastChillAt, S.lastOwnBuffAt = 0, 0, 0, 0
seen.auraStarts, seen.fofGuesses = 0, 0

function ME.FingersEstimate()
	if now() >= S.fofExpire then S.fofCharges = 0 end
	return S.fofCharges
end

local function onAuraStart()
	seen.auraStarts = seen.auraStarts + 1
	if not S.inCombat or ME.TalentRank(400647, 0) == 0 then return end
	local t = now()
	local chilled = (t - S.lastChillAt < 2.5) or S.channeling == "Blizzard"
	-- Frost Armor chills melee attackers, so being hit counts too.
	if S.aggro and (ME.Remembered("ChillArmor") or ME.HasBuff("FrostArmor") == true or ME.HasBuff("IceArmor") == true) then
		chilled = true
	end
	if chilled and t - S.lastOwnBuffAt > 1.0 then
		S.fofCharges, S.fofExpire = 2, t + 15
		seen.fofGuesses = seen.fofGuesses + 1
	end
end

local function onPlayerCast(key, spellID)
	local t = now()
	S.lastCast, S.lastCastTime = key, t
	if CHILL[key] then S.lastChillAt = t end
	if BUFF_MEMORY[key] then S.lastOwnBuffAt = t end
	-- Each damaging spell uses one Fingers of Frost charge.
	if DAMAGE[key] and S.fofCharges > 0 and t < S.fofExpire then
		S.fofCharges = S.fofCharges - 1
	end
	-- Counterspell: the target is locked out for 10 s; Counterspell is back in 30 s.
	if key == "Counterspell" then
		S.lockUnit, S.lockUntil = ME.NameplateFor and ME.NameplateFor("target") or nil, t + 10
		ME.Remember("CSCooldown", 30)
	end

	local b = BUFF_MEMORY[key]
	if b then ME.Remember(b[1], b[2]) end
	if CHILL_ARMOR[key] then ME.Remember("ChillArmor", 1800) elseif key == "MageArmor" then ME.Forget("ChillArmor") end
	-- Dampen and Amplify Magic replace each other.
	if key == "DampenMagic" then ME.Forget("Amplify") elseif key == "AmplifyMagic" then ME.Forget("Dampen") end

	if key:find("^Polymorph") then
		-- The rank actually cast decides the duration (a low rank from the
		-- action bar lasts less than the top one).
		local id = (type(spellID) == "number" and SHEEP_SECONDS[spellID]) and spellID or ME.Spell(key)
		startSheep((id and SHEEP_SECONDS[id]) or 50)
	elseif SINGLE_TARGET[key] and (S.sheepUnit or anchorValid()) and ME.SheepRemaining() > 0 then
		-- Any damage breaks Polymorph. What counts is the target when the cast
		-- began (you may have tabbed away mid-cast); instants use the target now.
		local onSheep
		if S.castStartKey == key and now() - S.castStartAt < 10 then
			onSheep = S.castOnSheep
		else
			onSheep = isSheep("target")
		end
		if onSheep then endSheep(true, "you hit it") end
	end
	S.castStartKey = nil
	if key == "FrostNova" then
		-- Frost Nova reaches about 10 yards; a target further away is not frozen.
		-- Arctic Reach widens it (~12 yd): use the 11 yd check instead of 10 yd.
		local reach = ME.TalentRank(16757, 0) > 0 and 12 or 10
		local near
		if S.hasTarget and ME.Range and ME.Range.Close then near = ME.Range:Close("target", reach) end
		if near == nil and S.hasTarget then near = S.aggro end
		if near then
			-- Damage can break the root, so allow a single shatter spell.
			S.frozenExpire, S.frozenHits = t + 8, 1
			ME:Fire("MEM_PROC", "Frozen")
		else
			S.frozenHits = 0
		end
	elseif DAMAGE[key] and S.frozenHits > 0 then
		-- Damage breaks the root: allow a couple of shatter casts, then stop.
		S.frozenHits = S.frozenHits - 1
	end

	if key == "ArcaneBlast" then
		-- The buff lasts 18 s from its first application and is not refreshed.
		local live = t < S.abExpire and S.abStacks or 0
		if live == 0 then S.abExpire = t + 18 end
		S.abStacks = math.min(4, live + 1)
		if S.abStacks == 4 and live < 4 then ME:Fire("MEM_PROC", "ArcaneBlast4") end
	end
	if key == "FireBlast" then
		local before = t < S.huExpire and S.huStacks or 0
		S.huStacks = math.min(3, before + 1)
		S.huExpire = t + 20
	elseif key == "Pyroblast" then
		S.huStacks = 0
	end
	if key == "Frostbolt" then
		S.wcStacks = math.min(5, ME.WintersChill() + 1)
		S.wcExpire = t + 15
	elseif key == "ConeOfCold" then
		S.wcStacks = 0
	end
	if key == "Scorch" then
		S.scorchStacks = math.min(5, ME.ScorchStacks() + 1)
		S.scorchExpire = t + 30
	end
	if CAST_TIME[key] and ME.Remembered("PoM") and key ~= "PresenceOfMind" then
		ME.Forget("PoM")
	end
	ME:Fire("PLAYER_CAST", key, spellID)
end

function State:OnLogin()
	ME.RestoreMemory()
	ME:On("PLAYER_REGEN_DISABLED", function()
		S.inCombat = true
		ME:Fire("COMBAT", true)
	end)
	ME:On("PLAYER_REGEN_ENABLED", function()
		S.inCombat = false
		S.targetCasting, S.focusCasting, S.targetChanneling, S.focusChanneling = false, false, false, false
		wipe(casts)
		-- Nothing of this fight's sheep tracking may leak into the next one.
		-- A sheep still followed on a live plate keeps its timer (it can
		-- outlast the fight); anything else is ended.
		if S.sheepDur > 0 and (ME.SheepRemaining() <= 0 or not sheepAlive(S.sheepUnit)) then endSheep(false) end
		S.sheepBrokeAt, S.castOnSheep, S.castStartKey = 0, false, nil
		ME:Fire("COMBAT", false)
	end)

	-- Starts (or restarts) tracking `unit`'s cast from what the game shows now.
	local function noteCast(unit, spellID, channel)
		local info = readCast(unit, spellID, channel)
		if not info then
			casts[unit] = nil
			return false, false
		end
		casts[unit] = info
		return true, info.channel
	end

	ME:On("PLAYER_TARGET_CHANGED", function()
		S.targetSerial = S.targetSerial + 1
		S.targetIsCaster = false
		S.scorchStacks, S.wcStacks, S.frozenHits = 0, 0, 0
		S.fleeAt = 0 -- it was the old target that ran
		-- The new target may already be casting or channelling.
		local busy, chan = noteCast("target")
		S.targetCasting, S.targetChanneling = busy, chan
		S.targetCastAt = now()
		if busy then S.targetIsCaster = true end
		if Bool(UnitExists("target")) then ME.CanSheep("target") end
		State:Refresh(true)
		ME:Fire("TARGET")
	end)
	ME:On("PLAYER_FOCUS_CHANGED", function()
		S.focusSerial = S.focusSerial + 1
		local busy, chan = noteCast("focus")
		S.focusCasting, S.focusChanneling = busy, chan
	end)

	ME:On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
		if unit == "player" then
			local key = ME.KeyForSpell(spellID)
			seen.casts = seen.casts + 1
			if key then
				onPlayerCast(key, (not issecret(spellID)) and spellID or nil)
			elseif not issecret(spellID) then
				-- Casts the addon has no entry for (shown by /mage diag).
				local name = ME.Spells.SpellName(spellID) or "?"
				seen.unknown[name .. " (" .. tostring(spellID) .. ")"] = true
				S.lastOwnBuffAt = now() -- a potion or racial may have given a buff
			end
			if not S.channeling then S.casting = nil end
			return
		end
		-- A channel also reports "succeeded" as it starts: it keeps going
		-- until its channel-stop event.
		if unit == "target" then
			if not S.targetChanneling then S.targetCasting = false casts.target = nil end
		elseif unit == "focus" then
			if not S.focusChanneling then S.focusCasting = false casts.focus = nil end
		elseif unit and casts[unit] and not casts[unit].channel then
			casts[unit] = nil
		end
	end)
	ME:On("UNIT_SPELLCAST_START", function(unit, _, spellID)
		if unit ~= nil and unit ~= "player" and ME.SheepRemaining() > 0
			and (unit == S.sheepUnit or (unit == S.sheepAnchor and anchorValid())) then
			endSheep(true, "it started casting")
		end
		if unit == "player" then
			S.casting = ME.KeyForSpell(spellID) or "?"
			-- Remember what was targeted as the cast began.
			S.castStartKey, S.castStartAt = S.casting, now()
			S.castOnSheep = S.sheepDur > 0 and isSheep("target") == true
			if S.casting:find("^Polymorph") then
				-- What the Polymorph is going to: the target as the cast begins.
				-- If it is also your focus (the sheep keys set it), the focus
				-- names it for the rest of the sheep.
				S.castTargetPlate = nameplateFor("target")
				S.castTargetGUID = Plain(ME.Try(UnitGUID, "target"))
				S.castTargetSerial, S.castFocusSerial = S.targetSerial, S.focusSerial
				S.castAnchor = Bool(UnitExists("target")) and (Bool(UnitIsUnit("target", "focus")) and "focus" or "target") or nil
			end
			return
		end
		if type(unit) ~= "string" then return end
		casts[unit] = readCast(unit, spellID, false) or { channel = false, at = now() }
		if unit == "target" then
			S.targetCasting, S.targetChanneling, S.targetCastAt = true, false, now()
			S.targetIsCaster = true
			seen.targetCasts = seen.targetCasts + 1
		elseif unit == "focus" then
			S.focusCasting, S.focusChanneling = true, false
			seen.focusCasts = seen.focusCasts + 1
		end
	end)
	-- Some casts become (un)interruptible part way through.
	ME:On("UNIT_SPELLCAST_NOT_INTERRUPTIBLE", function(unit)
		if unit and casts[unit] then casts[unit].noKick = true end
	end)
	ME:On("UNIT_SPELLCAST_INTERRUPTIBLE", function(unit)
		if unit and casts[unit] then casts[unit].noKick = false end
	end)
	-- "<Name> attempts to run away in fear!": a humanoid fleeing at low
	-- health. Matched to your target by GUID or name where readable.
	ME:On("CHAT_MSG_MONSTER_EMOTE", function(text, sender, ...)
		text = Plain(text)
		if type(text) ~= "string" or not (text:find("run away in fear") or text:find("flee")) then return end
		if not S.hasTarget then return end
		local guid = Plain((select(10, ...)))
		sender = Plain(sender)
		local tg = Plain(Try(UnitGUID, "target"))
		local tn = Plain((Try(UnitName, "target")))
		local match = true
		if type(guid) == "string" and guid ~= "" and tg then
			match = guid == tg
		elseif type(sender) == "string" and sender ~= "" and type(tn) == "string" then
			match = sender == tn
		end
		if match then
			S.fleeAt, S.fleeGUID = now(), tg
			ME:Fire("TARGET_FLEEING")
		end
	end)
	-- Out of combat buffs are readable: carry them into the next fight (where
	-- they are hidden) as remembered timers. Done on buff changes, at login
	-- and every couple of seconds, so a buff cast before logging in counts.
	local function syncBuffs()
		if S.inCombat or ME.AurasHidden() then return end
		if now() < S.abExpire then ME.HasBuff("ArcaneBlast") end -- note its ID for the proc strip
		for key, mem in pairs({ DampenMagic = "Dampen", AmplifyMagic = "Amplify" }) do
			local has, aura = ME.HasBuff(key)
			if has == true then
				local left = aura and Plain(aura.expirationTime)
				left = (left and left > 0) and (left - now()) or 600
				ME.Remember(mem, math.max(1, left))
			elseif has == false then
				ME.Forget(mem)
			end
		end
		-- Frost / Ice Armor (they chill attackers, which feeds the Fingers of
		-- Frost estimate in combat).
		local fa, faAura = ME.HasBuff("FrostArmor")
		local ia, iaAura = ME.HasBuff("IceArmor")
		if fa == true or ia == true then
			local aura = (fa == true) and faAura or iaAura
			local left = aura and Plain(aura.expirationTime)
			left = (left and left > 0) and (left - now()) or 1800
			ME.Remember("ChillArmor", math.max(1, left))
		elseif fa == false and ia == false then
			ME.Forget("ChillArmor")
		end
	end
	ME.NewTicker(2, syncBuffs)
	ME:On("PLAYER_ENTERING_WORLD", function() ME.After(2, syncBuffs) end)
	ME:On("UNIT_AURA", function(unit)
		if unit ~= "player" then return end
		seen.auraEvents = seen.auraEvents + 1
		for key, mem in pairs({ DampenMagic = "Dampen", AmplifyMagic = "Amplify" }) do
			local has, aura = ME.HasBuff(key)
			if has == true then
				local left = aura and Plain(aura.expirationTime)
				left = (left and left > 0) and (left - now()) or 600
				ME.Remember(mem, math.max(1, left))
			elseif has == false then
				ME.Forget(mem)
			end
		end
	end)
	-- "A buff started on you" (floating combat text; the name is hidden).
	ME:On("COMBAT_TEXT_UPDATE", function(kind)
		if kind == "SPELL_AURA_START" then onAuraStart() end
	end)
	-- The sheep's nameplate went away: it died, is out of sight, or the game
	-- is re-creating the plate for the sheep model. Wait a moment for it.
	ME:On("NAME_PLATE_UNIT_REMOVED", function(unit)
		if unit ~= nil then casts[unit], sheepableByPlate[unit] = nil, nil end
		if unit ~= nil and unit == S.sheepUnit and S.sheepDur > 0 then
			S.sheepUnit, S.sheepLostAt = nil, now()
			S.sheepSignal, S.sheepCalibrateAt, S.sheepTargetSince = nil, now() + 1, nil
		end
	end)
	ME:On("NAME_PLATE_UNIT_ADDED", function(unit)
		-- Note its creature type while the game still shows it.
		if unit then sheepableByPlate[unit] = nil ME.CanSheep(unit) end
		if not unit or S.sheepDur == 0 then return end
		local same
		local guid = Plain(ME.Try(UnitGUID, unit))
		if S.sheepGUID and guid then
			-- GUIDs readable (out of combat): exact.
			same = guid == S.sheepGUID
		elseif anchorValid() then
			-- Exact too: the sheep is still your focus or target.
			same = Bool(UnitIsUnit(unit, S.sheepAnchor))
		else
			if S.sheepAdopted and S.sheepAdopted ~= unit and now() - S.sheepAdoptedAt < 0.5 then
				-- A second plate that could be the sheep: cannot tell which.
				S.sheepUnit, S.sheepAdopted = nil, nil
				return
			elseif S.sheepLostAt then
				-- No GUID: a plate that appears right after, and looks
				-- sheeped (no target, not casting), is taken as the sheep's.
				same = now() - S.sheepLostAt < 0.5 and not Bool(UnitExists(unit .. "target")) and not casts[unit]
				if same then S.sheepAdopted, S.sheepAdoptedAt = unit, now() end
			end
		end
		if same and S.sheepUnit ~= unit then
			S.sheepUnit, S.lastSheepUnit, S.sheepLostAt = unit, unit, nil
			S.sheepCalibrateAt = now() + 1
		end
	end)
	ME:On("UNIT_SPELLCAST_CHANNEL_START", function(unit, _, spellID)
		if unit == "player" then
			S.channeling = ME.KeyForSpell(spellID) or "?"
			S.casting = S.channeling
			S.castStartKey, S.castStartAt = S.channeling, now()
			S.castOnSheep = S.sheepDur > 0 and isSheep("target") == true
			return
		end
		if type(unit) ~= "string" then return end
		casts[unit] = readCast(unit, spellID, true) or { channel = true, at = now() }
		casts[unit].channel = true
		if unit == "target" then
			S.targetCasting, S.targetChanneling, S.targetCastAt = true, true, now()
			S.targetIsCaster = true
			seen.targetCasts = seen.targetCasts + 1
		elseif unit == "focus" then
			S.focusCasting, S.focusChanneling = true, true
			seen.focusCasts = seen.focusCasts + 1
		end
	end)
	-- A cast ended. Stop / failed / interrupted belong to a normal cast, so a
	-- channel running on that unit is left alone; the channel's own stop
	-- event ends it.
	local function stop(unit)
		if unit == "player" then
			S.casting, S.channeling = nil, nil
		elseif unit == "target" then
			if not S.targetChanneling then S.targetCasting = false casts.target = nil end
		elseif unit == "focus" then
			if not S.focusChanneling then S.focusCasting = false casts.focus = nil end
		elseif unit and casts[unit] and not casts[unit].channel then
			casts[unit] = nil
		end
	end
	ME:On("UNIT_SPELLCAST_STOP", stop)
	ME:On("UNIT_SPELLCAST_INTERRUPTED", stop)
	-- Also sent for a key pressed while another spell is still under way (a
	-- refused press): that one goes on.
	ME:On("UNIT_SPELLCAST_FAILED", function(unit)
		if unit == "player" and S.casting then
			local ok1, a = pcall(UnitCastingInfo, "player")
			local ok2, b = pcall(UnitChannelInfo, "player")
			if (ok1 and has(a)) or (ok2 and has(b)) then return end
		end
		stop(unit)
	end)
	ME:On("UNIT_SPELLCAST_CHANNEL_STOP", function(unit)
		if unit == "player" then
			S.casting, S.channeling = nil, nil
		elseif unit == "target" then
			S.targetCasting, S.targetChanneling, casts.target = false, false, nil
		elseif unit == "focus" then
			S.focusCasting, S.focusChanneling, casts.focus = false, false, nil
		elseif unit then
			casts[unit] = nil
		end
	end)

	-- Proc glows: Blizzard tells the UI which button to light up; that event
	-- carries a plain spell ID and is the most reliable proc signal in combat.
	ME:On("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", function(spellID)
		seen.glows = seen.glows + 1
		local key = ME.KeyForSpell(spellID)
		if key and not S.overlay[key] then
			S.overlay[key] = true
			ME:Fire("OVERLAY", key, true)
		end
	end)
	ME:On("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", function(spellID)
		local key = ME.KeyForSpell(spellID)
		if key and S.overlay[key] then
			S.overlay[key] = nil
			ME:Fire("OVERLAY", key, false)
		end
	end)
	ME:On("PLAYER_DEAD", function()
		wipe(S.overlay)
		S.abStacks, S.huStacks, S.scorchStacks, S.frozenHits, S.wcStacks = 0, 0, 0, 0, 0
		for k in pairs(mem) do mem[k] = nil end
	end)

	-- Baselines for the cost / cast-time readings change with level and rank.
	-- Reset only when the resolved spell (its rank) changes: SPELLS_UPDATED
	-- also fires mid-fight, and a reset then would misread the stacks.
	local abID, pyroID = ME.Spell("ArcaneBlast"), ME.Spell("Pyroblast")
	ME:Listen("SPELLS_UPDATED", function()
		local a, p = ME.Spell("ArcaneBlast"), ME.Spell("Pyroblast")
		if a ~= abID then abBase, abID = nil, a end
		if p ~= pyroID then pyroBase, pyroID = 0, p end
	end)

	self:Refresh(true)
	-- Keep state (and proc banners) current even when the HUD is hidden.
	ME.NewTicker(0.2, function()
		local ok, err = pcall(State.Refresh, State)
		if not ok then ME:Error("State", err) end
	end)
end
