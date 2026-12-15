-- MageEverything: the best time of day to farm, from your own route runs.
--
-- Herbs and veins up at a spot depend on how many others farm the zone,
-- and that changes with the hour and the day. While you follow a herb or
-- ore route, each few seconds of it are filed under the hour of the day
-- (your computer's clock) and the day of the week, per zone and kind of
-- route: minutes farmed, stops passed (and skipped while regrowing), picks,
-- herbs and gold. Picks a loop is the measure: picks over loops gone round
-- (stops passed and skipped over the stops in the loop), so it is fair to
-- part loops, any loop size and a loop made bigger or smaller.
--
-- Shown in the Stats window (Gathering: a bar per hour), in Route stats
-- (More: best hours here and this hour against your usual), in chat when
-- a route starts at a weak or a good hour, and with /mage hours.
-- Old numbers fade: a slot with more than 6 hours farmed is halved, so
-- what the realm is like now counts most.
local _, ME = ...
local FH = ME:NewModule("FarmHours")

local function G(name) return rawget(_G, name) end
local MIN_SEC = 900        -- an hour counts once you have farmed it 15 minutes
local MIN_LOOPS = 1        -- ...and gone round at least a loop in it
local HALVE_AT = 6 * 3600  -- a slot past this many seconds is halved
local TICK = 5
local FIELDS = { "sec", "st", "f", "q", "g", "l" } -- seconds, stops, picks, herbs, copper, loops

-- The clock (stubbed by the simulator).
function FH.Now() return date("*t") end

-- ME.root.farmHours[kind][map][(wday - 1) * 24 + hour] = { sec, st, f, q, g, l }
local function slots(kind, map, create)
	local root = ME.root.farmHours
	if not root then
		if not create then return nil end
		root = {}
		ME.root.farmHours = root
	end
	local k = root[kind]
	if not k then
		if not create then return nil end
		k = {}
		root[kind] = k
	end
	local m = k[map]
	if not m and create then m = {} k[map] = m end
	return m
end

local function add(kind, map, d)
	local t = FH.Now()
	local key = ((t.wday or 1) - 1) * 24 + (t.hour or 0)
	local m = slots(kind, map, true)
	local s = m[key]
	if not s then s = {} m[key] = s end
	for _, f in ipairs(FIELDS) do s[f] = (s[f] or 0) + (d[f] or 0) end
	if s.sec > HALVE_AT then
		for _, f in ipairs(FIELDS) do s[f] = s[f] / 2 end
	end
end
FH.Add = add

-- Stops in a loop (not the walk-around points).
local function stopsIn(route)
	local n = 0
	for _, s in ipairs(route or {}) do if not s.via then n = n + 1 end end
	return n
end

local last -- what the run held at the last tick
local function snap(f)
	return { t = GetTime(), f = f, passed = (f.passed or 0) + (f.skipped or 0), found = f.found or 0, qty = f.qty or 0, earned = f.earned or 0 }
end

-- File what the run gained since the last tick under the hour now.
local function tick(f)
	local R = ME.Routes
	f = f or (R and R:Following() and R.FollowState())
	if not f then last = nil return end
	local now = snap(f)
	local prev = last
	last = now
	if not prev or prev.f ~= f then return end
	local map = ME.HerbMap and (ME.HerbMap.Here())
	local afk = G("UnitIsAFK") and ME.Bool((ME.Try(UnitIsAFK, "player")))
	-- Time away from the route's zone or AFK is not farming; a long gap
	-- (a loading screen, a freeze) counts as one tick at most.
	local dt = (map == f.map and not afk) and math.min(math.max(0, now.t - prev.t), TICK * 3) or 0
	local n = stopsIn(f.route)
	local ds = math.max(0, now.passed - prev.passed)
	local d = {
		sec = dt, st = ds,
		f = math.max(0, now.found - prev.found), q = math.max(0, now.qty - prev.qty), g = math.max(0, now.earned - prev.earned),
		l = n > 0 and ds / n or 0,
	}
	if d.sec > 0 or d.f > 0 or d.st > 0 then add(f.mode or "herb", f.map, d) end
end
FH.Tick = tick

---------------------------------------------------------------------------
-- Reading the numbers
---------------------------------------------------------------------------
local function rate(s) return (s and (s.l or 0) > 0) and s.f / s.l or nil end
FH.Rate = rate
local function reliable(s) return s ~= nil and (s.sec or 0) >= MIN_SEC and (s.l or 0) >= MIN_LOOPS end
FH.Reliable = reliable

local function sum(into, s)
	for _, f in ipairs(FIELDS) do into[f] = (into[f] or 0) + (s[f] or 0) end
	return into
end

-- One zone's numbers: hours[0..23] (every day of the week together),
-- days[1..7] (Sunday first), all, and nil when nothing is kept.
function FH:Zone(map, kind)
	local m = map and slots(kind or "herb", map)
	if not m or next(m) == nil then return nil end
	local z = { hours = {}, days = {}, all = {}, map = map, kind = kind or "herb" }
	for key, s in pairs(m) do
		local h, w = key % 24, math.floor(key / 24) + 1
		z.hours[h] = sum(z.hours[h] or {}, s)
		z.days[w] = sum(z.days[w] or {}, s)
		sum(z.all, s)
	end
	z.avg = rate(z.all)
	-- The best two hours in a row (round midnight too) with enough farmed,
	-- else the best single hour.
	local best
	for h = 0, 23 do
		local a, b = z.hours[h], z.hours[(h + 1) % 24]
		if a and b then
			local s = sum(sum({}, a), b)
			if (s.sec or 0) >= 2 * MIN_SEC and (s.l or 0) >= 2 * MIN_LOOPS then
				local r = rate(s)
				if r and (not best or r > best.rate) then best = { from = h, to = (h + 2) % 24, rate = r, s = s } end
			end
		end
	end
	if not best then
		for h = 0, 23 do
			local s = z.hours[h]
			if reliable(s) and (not best or rate(s) > best.rate) then best = { from = h, to = (h + 1) % 24, rate = rate(s), s = s } end
		end
	end
	z.best = best
	local worst
	for h = 0, 23 do
		local s = z.hours[h]
		if reliable(s) and (not worst or rate(s) < worst.rate) then worst = { from = h, to = (h + 1) % 24, rate = rate(s), s = s } end
	end
	z.worst = worst
	local n = 0
	for h = 0, 23 do if reliable(z.hours[h]) then n = n + 1 end end
	z.reliable = n
	local t = FH.Now()
	z.hour = t.hour or 0
	z.now = z.hours[z.hour]
	return z
end

-- The zone to show: the one you farm now, else your latest run's, else
-- the one with most time farmed.
function FH:Pick()
	local R = ME.Routes
	local f = R and R:Following() and R.FollowState()
	if f then return f.map, f.mode or "herb" end
	local h = R and R.History and R.History() or {}
	for i = #h, 1, -1 do
		local r = h[i]
		local m = slots(r.kind or "herb", r.map)
		if m and next(m) then return r.map, r.kind or "herb" end
	end
	local bestMap, bestKind, most = nil, nil, 0
	for kind, maps in pairs(ME.root.farmHours or {}) do
		for map, m in pairs(maps) do
			local s = 0
			for _, x in pairs(m) do s = s + (x.sec or 0) end
			if s > most then bestMap, bestKind, most = map, kind, s end
		end
	end
	return bestMap, bestKind
end

---------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------
local function military()
	local get = (C_CVar and C_CVar.GetCVar) or G("GetCVar")
	return get and ME.Plain((ME.Try(get, "timeMgrUseMilitaryTime"))) == "1"
end
-- An hour of the day: "7 pm" or "19:00".
function FH.HourName(h)
	h = h % 24
	if military() then return ("%02d:00"):format(h) end
	local n = h % 12
	if n == 0 then n = 12 end
	return ("%d %s"):format(n, h < 12 and "am" or "pm")
end
-- A short label for a chart axis: "7p" or "19".
function FH.HourShort(h)
	h = h % 24
	if military() then return tostring(h) end
	local n = h % 12
	if n == 0 then n = 12 end
	return n .. (h < 12 and "a" or "p")
end
-- "7-9 pm", "11 pm-1 am", "19:00-21:00".
function FH.Span(from, to)
	if military() then return ("%02d:00-%02d:00"):format(from % 24, to % 24) end
	local a, b = FH.HourName(from), FH.HourName(to)
	if (from < 12) == (to % 24 < 12) and to % 24 ~= 0 and to > from then
		return a:gsub(" [ap]m$", "") .. "-" .. b
	end
	return a .. "-" .. b
end
local DAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
FH.DAYS = DAYS

local function zoneName(map)
	local C = G("C_Map")
	local info = C and C.GetMapInfo and ME.Try(C.GetMapInfo, map)
	local n = type(info) == "table" and ME.Plain(info.name)
	return type(n) == "string" and n or ("zone " .. tostring(map))
end
FH.ZoneName = zoneName
-- What is counted a loop: picks (herbs or veins gathered, not the items).
local function per() return "picks" end
FH.Per = per

-- The chat line when a route starts, or nil (not enough known, or an
-- ordinary hour).
function FH:StartHint(map, kind)
	local z = self:Zone(map, kind)
	if not (z and z.avg and z.best and z.reliable >= 3) then return nil end
	local inBest = (z.hour - z.best.from) % 24 < (z.best.to - z.best.from) % 24
	local nowRate = reliable(z.now) and rate(z.now) or nil
	if inBest and z.best.rate >= z.avg * 1.1 then
		return ("Good time to farm here: %s has been your best (%.1f %s a loop, against %.1f usually)."):format(FH.Span(z.best.from, z.best.to), z.best.rate, per(kind), z.avg)
	end
	if nowRate and nowRate <= z.avg * 0.85 and z.best.rate >= z.avg * 1.1 then
		return ("%s here has been slow on your runs: %.1f %s a loop, %d%% under your usual %.1f. Your best time here is %s (%.1f a loop)."):format(
			FH.HourName(z.hour), nowRate, per(kind), (1 - nowRate / z.avg) * 100 + 0.5, z.avg, FH.Span(z.best.from, z.best.to), z.best.rate)
	end
	return nil
end

-- /mage hours
function FH:Report()
	local map, kind = self:Pick()
	local z = map and self:Zone(map, kind)
	if not z then
		ME:Print("Best time to farm: nothing yet. Follow a herb or ore route (/mage routes) and each hour you farm is filed by the hour of the day.")
		return
	end
	local mins = (z.all.sec or 0) / 60
	ME:Print(("Best time to farm in %s (%s, %d min on routes, %.1f %s a loop overall):"):format(zoneName(map), kind == "ore" and "ore" or (kind == "both" and "herbs and ore" or "herbs"), mins + 0.5, z.avg or 0, per(kind)))
	if z.reliable == 0 then
		ME:Print("  No hour farmed 15 minutes yet. Hours so far:")
	end
	local list = {}
	for h = 0, 23 do
		local s = z.hours[h]
		if s and (s.sec or 0) >= 60 and rate(s) then list[#list + 1] = { h = h, r = rate(s), s = s } end
	end
	table.sort(list, function(a, b) return a.r > b.r end)
	for i = 1, math.min(8, #list) do
		local x = list[i]
		ME:Print(("  %s: %.1f a loop, %s an hour, %d min%s"):format(FH.HourName(x.h), x.r,
			ME.Value.Money(math.floor((x.s.g or 0) / math.max(60, x.s.sec) * 3600)), x.s.sec / 60 + 0.5, reliable(x.s) and "" or " (little farmed yet)"))
	end
	if z.best then ME:Print(("  Best: %s, %.1f a loop."):format(FH.Span(z.best.from, z.best.to), z.best.rate)) end
	local days = {}
	for w = 1, 7 do
		local s = z.days[w]
		if s and (s.sec or 0) >= 1800 and rate(s) then days[#days + 1] = ("%s %.1f"):format(DAYS[w], rate(s)) end
	end
	if #days >= 2 then ME:Print("  By day: " .. table.concat(days, ", ") .. " a loop.") end
end

function FH:OnLogin()
	ME.NewTicker(TICK, function() tick() end)
	ME:Listen("ROUTE_STARTED", function()
		last = nil
		tick()
		if ME.db.routes.hourHint == false then return end
		local R = ME.Routes
		local f = R and R.FollowState()
		if not f then return end
		local line = FH:StartHint(f.map, f.mode or "herb")
		if line then ME:Print(line) end
	end)
	ME:Listen("ROUTE_LAP", function() tick() end)
	ME:Listen("ROUTE_STOPPED", function()
		local R = ME.Routes
		if R and R.lastRun and last and last.f == R.lastRun then tick(R.lastRun) end
		last = nil
	end)
end
