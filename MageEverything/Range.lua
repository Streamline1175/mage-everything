-- MageEverything: distance to an enemy, as a range band ("20-25 yd").
--
-- The game never gives addons an exact distance to an enemy, but it does
-- answer "is this spell / item in range of that unit", in combat too. So a
-- set of checks at known ranges is run from short to long; the first one in
-- range gives the upper end of the band, the last one out of range the
-- lower end. The checks are:
--   * your own spells that target an enemy, at their real range (read from
--     the spell, so talents that add range are included),
--   * items with a fixed use range, to fill the gaps (the item does not
--     have to be in your bags; the item list for WoW Forever comes from
--     LibRangeCheck-3.0),
--   * the duel distance (about 8 yards; 7 for Undead, 6 for Tauren).
-- If the client gives addons real positions (UnitDistanceSquared or
-- UnitPosition answering for enemies), the exact distance in yards is shown
-- instead, updated as the mob moves; the in-range checks then still decide
-- the colour and the spell icon, since spell range counts from the edge of
-- a large mob, not its centre.
-- Each band also names the shortest-range spell you can now cast, so the
-- plate shows Frost Nova when the enemy is close, Fire Blast inside 20
-- yards, Frostbolt inside 30, and so on.
local _, ME = ...
local Range = ME:NewModule("Range")
local Plain, Try = ME.Plain, ME.Try

local function G(name) return rawget(_G, name) end

-- Spells that are cast at an enemy, checked by range.
local HARM = { "FireBlast", "IceLance", "Scorch", "Frostbolt", "Fireball", "FrostfireBolt", "Pyroblast",
	"ArcaneMissiles", "ArcaneBlast", "ArcaneWrath", "Polymorph", "Counterspell", "Shoot" }
-- Damage spells: the longest of these is your casting range.
local FILLER = { Frostbolt = true, Fireball = true, FrostfireBolt = true, Pyroblast = true, ArcaneMissiles = true,
	ArcaneBlast = true, Scorch = true }
-- Close-range area spells (no target, so no range check of their own).
local CLOSE = { "FrostNova", "ConeOfCold", "ArcaneExplosion", "BlastWave" }
Range.CLOSE_YARDS = 10

-- Items with a fixed range, for WoW Forever (from LibRangeCheck-3.0). Any
-- one of each list answering is enough.
local ITEMS = {
	[5]  = { 8149, 15826, 16308, 17117, 22259, 22432 },
	[10] = { 9606, 9618, 9619, 9620, 9621, 10699, 17626, 17689 },
	[15] = { 4559 },
	[20] = { 1191, 4388, 10645, 13892, 17757, 18209 },
	[25] = { 13289 },
	[30] = { 835, 1404, 1434, 2091, 3434, 4479, 4941, 17202 },
	[35] = { 1399, 1402, 18904 },
	[40] = { 4945, 8348 },
	[45] = { 221316 },
}

local checkers = {}   -- sorted by range: { range, kind = "spell" | "item" | "interact", id, key, items }
local itemOK = {}     -- range -> item ID that answered
local fillerRange, fireBlastRange = 30, 20

local function spellRange(id)
	local info = C_Spell and C_Spell.GetSpellInfo and Try(C_Spell.GetSpellInfo, id)
	local r = type(info) == "table" and Plain(info.maxRange)
	if type(r) == "number" and r > 0 then return math.floor(r + 0.5) end
	return nil
end

-- The game's duel and follow distances (they differ a little by race).
local function race()
	local f = G("UnitRace")
	return f and select(2, f("player"))
end
local function duelYards()
	local r = race()
	if r == "Tauren" then return 6 end
	if r == "Scourge" then return 7 end
	return 8
end
local function followYards()
	local r = race()
	if r == "Tauren" then return 25 end
	if r == "Scourge" then return 27 end
	return 28
end

function Range:Rebuild()
	Range.gen = (Range.gen or 0) + 1 -- plates repaint their colours
	local byRange = {}
	-- Spells first: they are exact for your own character.
	fillerRange, fireBlastRange = nil, nil
	for _, key in ipairs(HARM) do
		local id = ME.Spell(key)
		local r = id and spellRange(id)
		if r then
			if not byRange[r] or byRange[r].kind ~= "spell" then
				byRange[r] = { range = r, kind = "spell", id = id, key = key }
			end
			if FILLER[key] then fillerRange = math.max(fillerRange or 0, r) end
			if key == "FireBlast" then fireBlastRange = r end
		end
	end
	fillerRange = fillerRange or 30
	fireBlastRange = fireBlastRange or 20
	-- Items fill the gaps.
	if C_Item and C_Item.IsItemInRange then
		for r, ids in pairs(ITEMS) do
			if not byRange[r] then byRange[r] = { range = r, kind = "item", items = ids } end
			for _, id in ipairs(ids) do
				if C_Item.RequestLoadItemDataByID then Try(C_Item.RequestLoadItemDataByID, id) end
			end
		end
	end
	local duel = duelYards()
	if not byRange[duel] then byRange[duel] = { range = duel, kind = "interact", id = 3 } end
	local follow = followYards()
	if not byRange[follow] then byRange[follow] = { range = follow, kind = "interact", id = 4 } end
	wipe(checkers)
	for _, c in pairs(byRange) do checkers[#checkers + 1] = c end
	table.sort(checkers, function(a, b) return a.range < b.range end)
end

-- In combat the modern engine blocks item and interact-distance checks on
-- anything but an enemy. On enemies they were blocked for a few weeks in
-- 2023 and have been allowed again since. A block is not an error pcall can
-- catch, it only comes as an event, so the first fight starts with one
-- single check: no block within half a second and all of them are used. If
-- this client does block it, that is remembered for this build and only the
-- spell checks are used in fights.
local PROBE = 0.5
local allowed, probeAt -- nil: not tried yet
local function build() return G("GetBuildInfo") and tostring((select(2, GetBuildInfo()))) or "?" end
local modern
local function modernEngine()
	if modern == nil then
		local sec = rawget(_G, "C_Secrets")
		modern = rawget(_G, "C_RestrictedActions") ~= nil or (type(sec) == "table" and sec.HasSecretRestrictions ~= nil)
	end
	return modern
end
local function restricted(unit)
	if not (InCombatLockdown() and modernEngine()) then return false end
	if not ME.Bool(UnitCanAttack("player", unit)) then return true end
	if allowed == nil then
		if ME.root and ME.root.rangeBlocked == build() then
			allowed = false
		elseif not probeAt then
			probeAt = GetTime()
			Try(CheckInteractDistance, unit, 3)
		elseif GetTime() - probeAt > PROBE then
			allowed = true
		end
	end
	return allowed ~= true
end
Range.Restricted = restricted

-- The game blocked something: true when it was one of these checks (then
-- it is no error, just the answer to the question above).
function Range.OnBlocked(func)
	func = tostring(func)
	if not (func:find("IsItemInRange") or func:find("CheckInteractDistance")) then return false end
	allowed = false
	if ME.root then ME.root.rangeBlocked = build() end
	return true
end

local ATTACK = 6603
-- true / false, or nil when the check cannot answer (hidden, invalid target,
-- item not loaded yet, or blocked: `blocked` skips item / interact checks).
local function check(c, unit, blocked)
	local r
	if c.kind ~= "spell" and blocked then
		-- Melee range has a check of its own (Auto Attack).
		if c.range == 5 and Plain(Try(C_Spell.IsSpellInRange, ATTACK, unit)) == true then return true end
		return nil
	end
	if c.kind == "spell" then
		r = Plain(Try(C_Spell.IsSpellInRange, c.id, unit))
	elseif c.kind == "interact" then
		r = Plain(Try(CheckInteractDistance, unit, c.id))
	else
		local known = itemOK[c.range]
		if known then
			r = Plain(Try(C_Item.IsItemInRange, known, unit))
		else
			for _, id in ipairs(c.items) do
				r = Plain(Try(C_Item.IsItemInRange, id, unit))
				if r ~= nil then itemOK[c.range] = id break end
			end
		end
	end
	if r == nil then return nil end
	return r and true or false
end

-- Exact distance in yards, when the client tells addons where the enemy is.
Range.exactSource = nil -- "distance" / "position" once one has answered
local function num(v)
	v = Plain(v)
	return type(v) == "number" and v or nil
end

function Range:Exact(unit)
	local f = G("UnitDistanceSquared")
	if f then
		local ok, d2, checked = pcall(f, unit)
		d2, checked = ok and num(d2), ok and Plain(checked)
		if d2 and checked == true and d2 > 0 then
			Range.exactSource = "distance"
			return math.sqrt(d2)
		end
	end
	local pos = G("UnitPosition")
	if pos then
		local ok1, px, py, pz, pm = pcall(pos, "player")
		local ok2, ux, uy, uz, um = pcall(pos, unit)
		if ok1 and ok2 then
			px, py, pz, ux, uy, uz = num(px), num(py), num(pz) or 0, num(ux), num(uy), num(uz) or 0
			pm, um = Plain(pm), Plain(um)
			-- (0, 0) means "not given", not a real spot.
			if px and py and ux and uy and pm ~= nil and pm == um and (ux ~= 0 or uy ~= 0) then
				local d = math.sqrt((px - ux) ^ 2 + (py - uy) ^ 2 + (pz - uz) ^ 2)
				if d > 0 and d < 250 then
					Range.exactSource = "position"
					return d
				end
			end
		end
	end
	Range.exactSource = nil
	return nil
end

-- lo, hi in yards: the enemy is farther than lo and no farther than hi.
-- hi is nil when it is beyond every check; returns nil when nothing could
-- be checked.
function Range:Get(unit)
	local lo, answered = 0, false
	local blocked = restricted(unit)
	for _, c in ipairs(checkers) do
		local r = check(c, unit, blocked)
		if r == true then return lo, c.range end
		if r == false then lo, answered = c.range, true end
	end
	if not answered then return nil end
	return lo, nil
end

-- Is the enemy inside Cone of Cold / Frost Nova range (10 yd)? true / false,
-- or nil when no check at or under that range can answer. Uses only the
-- checks up to 10 yards, so it is cheap enough to run on every plate.
-- Where item checks are blocked it falls back to the exact distance when the
-- client gives one, then to melee range.
function Range:Close(unit, yards)
	yards = yards or Range.CLOSE_YARDS
	local blocked = restricted(unit)
	for i = #checkers, 1, -1 do
		local c = checkers[i]
		if c.range <= yards then
			local r = check(c, unit, blocked)
			if r ~= nil then return r end
		end
	end
	if not blocked then return nil end
	local d = Range:Exact(unit)
	if d then return d <= yards end
	local melee = Plain(Try(C_Spell.IsSpellInRange, ATTACK, unit))
	if melee == true then return true end
	return nil
end

-- Estimated distance inside the band, so the number moves with the mob
-- (the same idea as the Good Range addon: the game only gives range steps,
-- so the distance between steps is worked out from movement).
--   * Crossing a step pins the enemy to that step's distance at that moment.
--   * Two crossings in the same direction give the closing speed.
--   * Movement speeds (GetUnitSpeed for you and the enemy) cap that speed:
--     when neither of you is moving the number holds still. In a fight the
--     game hides them: then the number runs from the step just crossed to
--     the middle of the band and waits there for the next step. The steps
--     are at most 5 yards apart, so it is never more than 2 or 3 yards off,
--     also when the enemy has stopped. With wider steps the band is shown.
--   * Between crossings the estimate moves on at that speed, kept half a
--     yard inside the band (it has not reached the next step yet).
-- st is a table kept per plate.
local function speedOf(unit)
	local f = G("GetUnitSpeed")
	if not f then return nil end
	local ok, v = pcall(f, unit)
	v = ok and Plain(v)
	return type(v) == "number" and v or nil
end

-- Keeps an estimate inside its band, a little in from either edge.
local function clampIn(d, lo, hi, margin)
	return math.max(lo + margin, math.min(hi - margin, d))
end

local NARROW, RUN = 6, 7
function Range:Estimate(st, lo, hi, now, unit)
	if not hi or hi - lo > 15 then st.lo, st.hi, st.est = lo, hi, nil return nil end
	local margin = math.min(0.5, (hi - lo) / 4)
	-- Closing speed limit from both movement speeds.
	local mine, theirs = speedOf("player"), unit and speedOf(unit)
	local hidden = not (mine and theirs)
	if hidden and hi - lo > NARROW then st.lo, st.hi, st.est, st.edge, st.dir, st.speed = lo, hi, nil, nil, nil, nil return nil end
	local cap = hidden and RUN or mine + theirs
	if st.lo ~= lo or st.hi ~= hi then
		local edge, dir
		if st.lo ~= nil then
			if st.lo and hi == st.lo then edge, dir = st.lo, -1        -- came closer
			elseif st.hi and lo == st.hi then edge, dir = st.hi, 1     -- moved away
			end
		end
		if edge then
			if st.edge and st.dir == dir and edge ~= st.edge and now > st.edgeT then
				st.speed = math.min(14, math.abs(edge - st.edge) / (now - st.edgeT))
			elseif st.dir ~= dir then
				st.speed = nil
			end
			st.edge, st.edgeT, st.dir = edge, now, dir
			st.est = edge
		else
			-- First reading, or jumped several steps: start in the middle.
			st.edge, st.speed, st.dir = nil, nil, nil
			st.est = (lo + hi) / 2
		end
		st.lo, st.hi, st.t = lo, hi, now
		return clampIn(st.est, lo, hi, margin)
	end
	local dt = now - (st.t or now)
	st.t = now
	if st.dir and st.est then
		local to = st.est + st.dir * math.min(st.speed or cap, cap) * dt
		if hidden then
			-- Not past the middle (and not back to it, if already beyond).
			local mid = (lo + hi) / 2
			to = st.dir < 0 and math.max(to, math.min(mid, st.est)) or st.dir > 0 and math.min(to, math.max(mid, st.est)) or st.est
		end
		st.est = to
	end
	st.est = clampIn(st.est or (lo + hi) / 2, lo, hi, margin)
	return st.est
end

-- The shortest-range spell you can cast at that distance (a spell key).
function Range:Ability(hi)
	if not hi then return nil end
	if hi <= Range.CLOSE_YARDS then
		for _, key in ipairs(CLOSE) do if ME.Known(key) then return key end end
	end
	local best, bestRange
	for _, c in ipairs(checkers) do
		if c.kind == "spell" and c.range >= hi and (not bestRange or c.range < bestRange) then
			best, bestRange = c.key, c.range
		end
	end
	return best
end

-- Band text and colour: orange close (Frost Nova / cone range), yellow in
-- Fire Blast range, green in casting range, red beyond it. With an exact
-- distance the text is that number; the colour still comes from the band.
function Range:Format(lo, hi, exact, estimate)
	local text
	if exact then text = ("%d"):format(math.floor(exact + 0.5))
	elseif estimate then text = ("~%d"):format(math.floor(estimate + 0.5))
	else text = hi and (lo > 0 and ("%d-%d"):format(lo, hi) or ("<%d"):format(hi)) or ("%d+"):format(lo) end
	local r, g, b
	if not hi or hi > fillerRange then r, g, b = 1, 0.3, 0.25
	elseif hi <= Range.CLOSE_YARDS then r, g, b = 1, 0.55, 0.2
	elseif hi <= fireBlastRange then r, g, b = 1, 0.9, 0.3
	else r, g, b = 0.45, 1, 0.45 end
	return text, r, g, b
end

function Range:Describe()
	local parts = {}
	for _, c in ipairs(checkers) do
		local what = c.kind == "spell" and (ME.SpellLabel and ME.SpellLabel(c.key) or c.key)
			or (c.kind == "item" and (itemOK[c.range] and ("item " .. itemOK[c.range]) or "item, not answered yet")
			or (c.id == 4 and "follow distance" or "duel distance"))
		parts[#parts + 1] = ("%d yd %s"):format(c.range, what)
	end
	local exact = Range.exactSource and ("yes (" .. Range.exactSource .. ")") or "not given by the client so far (bands only)"
	exact = exact .. "; fine steps on enemies in combat: " .. (allowed and "work" or allowed == false and "blocked by the game" or "not tried yet")
	return ("exact distance: %s; casting range %d yd; checks: %s"):format(exact, fillerRange, table.concat(parts, ", "))
end

function Range:OnLogin()
	self:Rebuild()
	ME:Listen("SPELLS_UPDATED", function() Range:Rebuild() end)
end
