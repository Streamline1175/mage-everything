-- Class Everything, Mage: what the fight state adds for a mage. Procs,
-- Arcane Blast, Heating Up, Scorch and Winter's Chill stacks, the Fingers of
-- Frost estimate, the sheep, mana gems, and what may be polymorphed.
-- It joins the core's State.lua through State.class (see there).
local ME = ClassEverything
local State, S, seen = ME.State, ME.state, ME.seen
local Plain, Bool, Try, issecret = ME.Plain, ME.Bool, ME.Try, ME.issecret
local class, casts, PLATE_UNITS = State.class, State.casts, ME.PLATE_UNITS
local manaCost = ME.ManaCost
local Fight = ME:NewModule("FightState")

for k, v in pairs({ abStacks = 0, abExpire = 0, huStacks = 0, huExpire = 0, scorchStacks = 0, scorchExpire = 0,
	frozenExpire = 0, frozenHits = 0, wcStacks = 0, wcExpire = 0, sheepStart = 0, sheepDur = 0, sheepBrokeAt = 0, fleeAt = 0 }) do S[k] = v end

local function now() return GetTime() end
local function has(v) return issecret(v) or v ~= nil end

-- Stack count of a readable aura, or nil.
local function stacksOf(aura)
	local n = aura and aura.applications
	if n == nil or issecret(n) then return nil end
	return n
end

---------------------------------------------------------------------------
-- Procs (what the core reads: State.lua, "Costs and cast times")
---------------------------------------------------------------------------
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
	local ct = ME.CastTime("Pyroblast")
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
-- Polymorph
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

---------------------------------------------------------------------------
-- Your group, mana and gems
---------------------------------------------------------------------------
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

-- The most mana a gem gives back, so it is used only once that much is
-- missing and none of it is wasted.
function ME.GemMana(key)
	local id = ME.ItemID(key)
	for _, g in ipairs(ME.GEMS) do if g.item == id then return g.most end end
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
function ME.TargetFleeing()
	if not S.hasTarget or now() - S.fleeAt > 10 then return false end
	if S.fleeGUID then
		local g = Plain(Try(UnitGUID, "target"))
		if g and g ~= S.fleeGUID then return false end
	end
	return true
end

---------------------------------------------------------------------------
-- Your casts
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

function class.cast(key, spellID)
	local t = now()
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
end

State.PROCS = { "MissileBarrage", "Clearcasting", "FingersOfFrost", "HeatingUp" }
class.watch = watchSheep
function class.scan(unit) return S.sheepDur > 0 and isSheep(unit) == true end
function class.target()
	S.scorchStacks, S.wcStacks, S.frozenHits = 0, 0, 0
	S.fleeAt = 0 -- it was the old target that ran
	if Bool(UnitExists("target")) then ME.CanSheep("target") end
end
function class.fightEnd()
	-- Nothing of this fight's sheep tracking may leak into the next one.
	-- A sheep still followed on a live plate keeps its timer (it can
	-- outlast the fight); anything else is ended.
	if S.sheepDur > 0 and (ME.SheepRemaining() <= 0 or not sheepAlive(S.sheepUnit)) then endSheep(false) end
	S.sheepBrokeAt, S.castOnSheep = 0, false
end
function class.dead()
	S.abStacks, S.huStacks, S.scorchStacks, S.frozenHits, S.wcStacks = 0, 0, 0, 0, 0
end
function class.channel()
	S.castOnSheep = S.sheepDur > 0 and isSheep("target") == true
end
function class.start(unit)
	if unit ~= "player" then
		if ME.SheepRemaining() > 0 and (unit == S.sheepUnit or (unit == S.sheepAnchor and anchorValid())) then
			endSheep(true, "it started casting")
		end
		return
	end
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
end

function Fight:OnLogin()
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
		if unit ~= nil then sheepableByPlate[unit] = nil end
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
	-- Baselines for the cost / cast-time readings change with level and rank.
	-- Reset only when the resolved spell (its rank) changes: SPELLS_UPDATED
	-- also fires mid-fight, and a reset then would misread the stacks.
	local abID, pyroID = ME.Spell("ArcaneBlast"), ME.Spell("Pyroblast")
	ME:Listen("SPELLS_UPDATED", function()
		local a, p = ME.Spell("ArcaneBlast"), ME.Spell("Pyroblast")
		if a ~= abID then abBase, abID = nil, a end
		if p ~= pyroID then pyroBase, pyroID = 0, p end
	end)
end
