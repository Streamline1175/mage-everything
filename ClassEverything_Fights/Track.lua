-- Class Everything, Fights: which of your own effects are up, on the enemy,
-- on you and on your group.
--
-- In a fight the game hides what an aura is, but not that it is there: every
-- aura has a number of its own, and the list of those you put on a unit can
-- be read. A number that turns up right after your Rend is that Rend, and
-- when it goes the Rend is gone, whatever took it away. Out of a fight your
-- own buffs can be read by name and are matched the same way. Where the list
-- is not to be had, a timer from your own casts stands in.
local ME = ClassEverything
local Track = ME:NewModule("Track")
local S, Plain, Bool, Try = ME.state, ME.Plain, ME.Bool, ME.Try

local F = {}
ME.Fight = F
F.Track = Track

local now = GetTime
local recs = {}  -- who -> key -> { key, at, till, dur, n, id, want, loose }
local seen = {}  -- who -> aura number -> when it was first listed
local present = {} -- who -> aura number -> true, as last listed
local readAt = {}
local misses = {} -- who -> key -> times in a row it did not land
local WINDOW = 1.6 -- a new number this soon after the cast belongs to it
local TTL = 0.25
Track.linked, Track.missed, Track.loose = 0, 0, 0

-- Who a unit token is. The target goes by its GUID, as read when you picked
-- it (the game may hide it once the fight starts); where it was hidden even
-- then, by how many targets you have had. The others go by their token.
local targetAt, targetIs
local function whoIs(unit)
	if unit ~= "target" then return unit end
	if targetAt == S.targetSerial then return targetIs end
	local g = Plain((Try(UnitGUID, "target")))
	targetAt, targetIs = S.targetSerial, type(g) == "string" and g or "target" .. S.targetSerial
	return targetIs
end
F.Who = whoIs

local function sameAura(who, id)
	for _, r in pairs(recs[who] or {}) do if r.id == id then return r end end
end

local wants, news = {}, {}
local function byCast(a, b) return a.at < b.at end
-- Reads the list for a unit and gives new numbers to the casts waiting for one.
local function read(unit, who, force)
	local t = now()
	if not force and readAt[who] and t - readAt[who] < TTL then return present[who] end
	readAt[who] = t
	local get = C_UnitAuras and C_UnitAuras.GetUnitAuraInstanceIDs
	local foe = unit == "target" and not Bool(UnitCanAssist("player", "target"))
	local ids = get and Try(get, unit, foe and "HARMFUL|PLAYER" or "HELPFUL|PLAYER")
	if type(ids) ~= "table" then present[who] = nil return nil end
	local first = seen[who] == nil
	local old, list = seen[who] or {}, present[who] or {}
	seen[who], present[who] = old, list
	wipe(list) wipe(news) wipe(wants)
	for i = 1, #ids do
		local id = Plain(ids[i])
		if type(id) == "number" then
			list[id] = true
			-- (What is there when you first look at a unit is old, unless you
			-- have just cast something at it.)
			if not old[id] then old[id] = first and t - S.lastCastTime > WINDOW and 0 or t end
		end
	end
	for id in pairs(old) do if not list[id] then old[id] = nil end end
	-- Back on an enemy whose GUID the game hides: known again by the numbers
	-- of what you left on it (unless the numbers turn out not to be unique).
	if first and who:find("^target") then
		for id in pairs(list) do
			if present.player and present.player[id] then break end
			for other, of in pairs(recs) do
				if other ~= who and other:find("^target") then
					for key, r in pairs(of) do
						if r.id == id and r.till > t then recs[who] = recs[who] or {} recs[who][key] = recs[who][key] or r end
					end
				end
			end
		end
	end
	for _, r in pairs(recs[who] or {}) do if r.want then wants[#wants + 1] = r end end
	if #wants == 0 then return list end
	table.sort(wants, byCast)
	for id in pairs(list) do
		if old[id] >= wants[1].at - 0.5 and not sameAura(who, id) then news[#news + 1] = id end
	end
	table.sort(news) -- handed out in rising order
	if #news > #wants then
		-- Something else of yours landed in the same moment (a bleed from a
		-- critical strike, say): no telling which is which, so the timer it is.
		for _, r in ipairs(wants) do r.want, r.loose = nil, true Track.loose = Track.loose + 1 end
		return list
	end
	for i, id in ipairs(news) do
		wants[i].id, wants[i].want = id, nil
		if misses[who] then misses[who][wants[i].key] = nil end
		Track.linked = Track.linked + 1
	end
	for i = #news + 1, #wants do
		local r = wants[i]
		if t - r.at > (r.wait or WINDOW) then
			r.want = nil
			if foe and Track.linked > 0 then
				-- It never landed: resisted, dodged, missed or immune.
				recs[who][r.key] = nil
				Track.missed = Track.missed + 1
				misses[who] = misses[who] or {}
				misses[who][r.key] = (misses[who][r.key] or 0) + 1
			else r.loose = true end
		end
	end
	return list
end

-- Seconds left of an effect of yours (0: not there).
local function left(unit, key)
	local who = whoIs(unit)
	local of = recs[who]
	if not of or not of[key] then return 0 end
	local list = read(unit, who)
	local r = of[key]
	if not r then return 0 end
	local rest = r.till - now()
	if r.id then
		if list and not list[r.id] then
			if now() - r.at < WINDOW and rest > 0 then
				-- Cast again a moment ago: the new one may have a new number.
				r.id, r.want = nil, true
				return rest
			end
			of[key] = nil
			return 0
		end
		-- Still listed: up, even when the timer thought otherwise.
		if list then return math.max(rest, 0.3) end
	end
	if rest <= 0 then of[key] = nil return 0 end
	return rest
end

-- Notes that you put `key` on a unit for `dur` seconds; max: how often it stacks.
function Track:Note(unit, key, dur, max, wait)
	local who = whoIs(unit)
	recs[who] = recs[who] or {}
	local up = left(unit, key) > 0 and recs[who][key]
	local r = up or { key = key }
	r.at, r.dur, r.till, r.wait = now(), dur, now() + dur, wait
	r.n = max and math.min(max, (up and r.n or 0) + 1) or 1
	if not r.id then r.want, r.loose = true, nil end
	recs[who][key] = r
	if unit ~= "player" then readAt[who] = nil end
end
function Track:Drop(unit, key) local of = recs[whoIs(unit)] if of then of[key] = nil end end

function F.debuff(key) return left("target", key) end
function F.stacks(key)
	if left("target", key) <= 0 then return 0 end
	return recs[whoIs("target")][key].n or 1
end
-- Twice in a row it did not land: this enemy is most likely immune (many
-- elementals do not bleed), so it is not suggested on it again.
function F.immune(key)
	local of = misses[whoIs("target")]
	return of ~= nil and (of[key] or 0) >= 2
end
function F.on(unit, key) return left(unit, key) end

-- A buff on you: seconds left, 0 when it is not there, nil when the game
-- will not say and you have not cast it since it last did.
local knownOff = {}
local FOREVER = 1e6
local function readBuff(key)
	local has, aura = ME.HasBuff(key)
	if has == nil then return nil end
	local of = recs.player or {}
	recs.player = of
	if not has then of[key], knownOff[key] = nil, true return 0 end
	local r = of[key] or { key = key, at = now() }
	of[key] = r
	r.id = type(aura) == "table" and Plain(aura.auraInstanceID) or r.id
	r.want = nil
	local ends = type(aura) == "table" and Plain(aura.expirationTime) or 0
	r.till = (type(ends) == "number" and ends > 0) and ends or now() + FOREVER
	knownOff[key] = true
	return math.max(0.1, r.till - now())
end
function F.buff(key)
	if not ME.Known(key) then return nil end
	if not ME.AurasHidden() then
		local v = readBuff(key)
		if v ~= nil then return v end
	end
	local v = left("player", key)
	if v > 0 then return v end
	if knownOff[key] then return 0 end
	-- The game never said, and you have not cast it: a short one can be taken
	-- as missing (casting it again costs little), a long one stays unknown.
	local d = F.kit.buffs[key]
	if type(d) ~= "number" and d or d and d <= 180 then return 0 end
	return nil
end
-- true when one of these is on you, false when none is, nil when unknown.
function F.anyBuff(...)
	local unknown
	for i = 1, select("#", ...) do
		local v = F.buff((select(i, ...)))
		if v and v > 0 then return true end
		if v == nil and ME.Known((select(i, ...))) then unknown = true end
	end
	if unknown then return nil end
	return false
end

-- Your buffs as they stand when a fight begins, while they can still be read.
function Track:Sync()
	local kit = F.kit
	if not kit or ME.AurasHidden() then return end
	for key in pairs(kit.buffs or {}) do if ME.Known(key) then readBuff(key) end end
end

function Track:Tidy()
	local t = now()
	for who, of in pairs(recs) do
		for key, r in pairs(of) do if r.till < t then of[key] = nil end end
		if who ~= "player" and not next(of) then recs[who], seen[who], present[who], readAt[who] = nil, nil, nil, nil end
	end
	wipe(misses)
	for who in pairs(seen) do if who ~= "player" and not recs[who] then seen[who], present[who], readAt[who] = nil, nil, nil end end
end
function Track:Wipe() for _, t in ipairs({ recs, seen, present, readAt, knownOff, misses }) do wipe(t) end end

function Track:Describe()
	local parts = {}
	for key in pairs(F.kit and F.kit.debuffs or {}) do
		local v = left("target", key)
		if v > 0 then parts[#parts + 1] = ("%s %.0fs%s"):format(key, v, recs[whoIs("target")][key].id and "" or " (timer)") end
	end
	return ("%d matched, %d missed, %d by timer only; on the target: %s"):format(Track.linked, Track.missed, Track.loose,
		#parts > 0 and table.concat(parts, ", ") or "none")
end

function Track:OnLogin()
	ME:On("UNIT_AURA", function(unit)
		if unit ~= "target" and unit ~= "player" then return end
		if recs[whoIs(unit)] or unit == "target" then read(unit, whoIs(unit), true) end
	end)
	-- What is there when you pick a target is old, not from your next cast.
	ME:Listen("TARGET", function() if S.hasTarget then read("target", whoIs("target"), true) end end)
	ME:On("PLAYER_REGEN_DISABLED", function() Track:Sync() end)
	ME:On("PLAYER_REGEN_ENABLED", function() Track:Tidy() end)
	ME.NewTicker(1, function() if not S.inCombat then Track:Sync() end end)
end
