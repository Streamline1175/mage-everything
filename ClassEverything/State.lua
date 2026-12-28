-- ClassEverything: combat state built only from data addons may read in combat.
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
	overlay = {}, lastCast = nil, lastCastTime = 0, lastOwnBuffAt = 0, focusCasting = false, addsAt = 0,
	targetSerial = 0, focusSerial = 0,
}
ME.state = S

local mem = {} -- remembered effect -> expiry time

-- Session counters for /ce diag: which signals has the client delivered?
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
-- game-drawn proc strip asks for it by ID; shown by /ce diag).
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
-- Costs and cast times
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

function ME.CastTime(key)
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

local rangedSlot
function ME.HasWand()
	if not (ME.isMage or ME.class == "PRIEST" or ME.class == "WARLOCK") then return false end
	if rangedSlot == nil then
		rangedSlot = GetInventorySlotInfo and Plain((Try(GetInventorySlotInfo, "RANGEDSLOT"))) or 18
		if rangedSlot == 0 then rangedSlot = 18 end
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

-- In a dungeon or a raid.
function ME.InDungeon()
	local inside, kind = Try(rawget(_G, "IsInInstance"))
	kind = Plain(kind)
	return Bool(inside) and (kind == "party" or kind == "raid")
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

-- What the class part adds (Mage: FightState.lua). Each is a function called
-- at that moment, in the middle of what this file does there:
--   scan(unit) an enemy counted, watch() after each scan, target() a new
--   target, fightEnd(), start(unit) and channel() a cast begins, cast(key,
--   spellID) one of your own spells went off, dead().
-- State.PROCS lists the procs to watch (ME.Proc says whether one is up).
local class = {}
State.class = class
State.PROCS = {}
State.casts = casts
local procState = {}

-- Without a class part: no procs, nothing sheeped.
function ME.Proc() return false end
local function none() return 0 end
ME.SheepRemaining, ME.ScorchStacks, ME.ScorchRemaining, ME.WintersChill, ME.FingersEstimate = none, none, none, none, none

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
			if class.scan and class.scan(unit) then sheeped = true end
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
	if class.watch then class.watch() end
	S.enemies = n
	S.sheeped = sheeped and ME.SheepRemaining() > 0

	-- Announce procs as they appear (drives the banners).
	for i = 1, #State.PROCS do
		local name = State.PROCS[i]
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
local function onPlayerCast(key, spellID)
	S.lastCast, S.lastCastTime = key, now()
	if class.cast then class.cast(key, spellID) end
	S.castStartKey = nil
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
		if class.fightEnd then class.fightEnd() end
		S.castStartKey = nil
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
		if class.target then class.target() end
		-- The new target may already be casting or channelling.
		local busy, chan = noteCast("target")
		S.targetCasting, S.targetChanneling = busy, chan
		S.targetCastAt = now()
		if busy then S.targetIsCaster = true end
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
				-- Casts the addon has no entry for (shown by /ce diag).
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
		if unit == "player" then
			S.casting = ME.KeyForSpell(spellID) or "?"
			-- Remember what was targeted as the cast began.
			S.castStartKey, S.castStartAt = S.casting, now()
			if class.start then class.start(unit) end
			return
		end
		if type(unit) ~= "string" then return end
		if class.start then class.start(unit) end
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
	ME:On("UNIT_SPELLCAST_CHANNEL_START", function(unit, _, spellID)
		if unit == "player" then
			S.channeling = ME.KeyForSpell(spellID) or "?"
			S.casting = S.channeling
			S.castStartKey, S.castStartAt = S.channeling, now()
			if class.channel then class.channel() end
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

	ME:On("NAME_PLATE_UNIT_REMOVED", function(unit) if unit ~= nil then casts[unit] = nil end end)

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
		if class.dead then class.dead() end
		for k in pairs(mem) do mem[k] = nil end
	end)

	self:Refresh(true)
	-- Keep state (and proc banners) current even when the HUD is hidden.
	ME.NewTicker(0.2, function()
		local ok, err = pcall(State.Refresh, State)
		if not ok then ME:Error("State", err) end
	end)
end
