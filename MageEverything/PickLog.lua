-- MageEverything: the pick log, and what routes learn from it.
--
--   * Every herb, ore and extra you loot: when, where (zone and map
--     position to four decimals, about a yard), what and how many, the
--     layer and whether you were on a route. The newest 20,000 are kept,
--     one short line each (about 1 MB in the saved-variables file).
--   * Spots by time of day: each route stop you pass is noted with whether
--     it had a herb, per three-hour band of your clock. Routes then weigh a
--     spot by how it does at this time of day against how it does overall
--     (a spot usually picked clean in the evening counts for less then).
--   * Real leg times: the seconds from one route stop to the next, picking
--     and fights left out. Once a leg has been timed twice, route building
--     uses its real time instead of the distance alone (a leg up a cliff
--     path or round a camp costs what it really costs).
--   * /mage export picks | spots | legs: the data as CSV to copy into a
--     spreadsheet. /mage picklog: a summary.
local _, ME = ...
local PL = ME:NewModule("PickLog")

local function G(name) return rawget(_G, name) end
local function db() return ME.db.picklog end

local CAP = 20000
local BANDS = 8            -- three-hour bands of the day
local K = 3                -- how many passes the smoothing is worth
local MIN_BAND = 3         -- passes in a band before it counts
local MIN_LEGS = 2         -- timings of a leg before it counts
local LEG_CAP = 4000       -- legs kept (the ones walked longest ago go)

PL.Now = function() return time() end

---------------------------------------------------------------------------
-- Storage
---------------------------------------------------------------------------
local function root()
	ME.root.pickLog = ME.root.pickLog or {}
	local r = ME.root.pickLog
	r.list = r.list or {}
	r.spots = r.spots or {}
	r.legs = r.legs or {}
	return r
end

local function key(x, y) return ("%.4f:%.4f"):format(x, y) end
local function pairKey(a, b)
	local ka, kb = key(a.x, a.y), key(b.x, b.y)
	if ka > kb then ka, kb = kb, ka end
	return ka .. "|" .. kb
end
PL.PairKey = pairKey

local function band(t)
	local h = tonumber(date("%H", t or PL.Now())) or 0
	return math.floor(h / 3) % BANDS
end
PL.Band = band
function PL.BandName(b)
	local FH = ME.FarmHours
	if FH and FH.Span then return FH.Span(b * 3, b * 3 + 3) end
	return ("%02d:00-%02d:00"):format(b * 3, (b * 3 + 3) % 24)
end

---------------------------------------------------------------------------
-- The log
---------------------------------------------------------------------------
-- One line: time,map,x,y,item,qty,layer,route (x and y in 1/10000 of the map).
function PL:Add(id, qty, map, x, y, onRoute, layer, t)
	if db().log == false or not (id and map and x and y) then return end
	local list = root().list
	list[#list + 1] = ("%d,%d,%d,%d,%d,%d,%s,%d"):format(t or self.Now(), map, math.floor(x * 10000 + 0.5), math.floor(y * 10000 + 0.5),
		id, qty or 1, tostring(layer or ""):gsub(",", ""), onRoute and 1 or 0)
	-- Trimmed in a batch, not one line at a time.
	if #list > CAP + 500 then
		local keep = {}
		for i = #list - CAP + 1, #list do keep[#keep + 1] = list[i] end
		root().list = keep
	end
end

function PL.Parse(line)
	local t, map, x, y, id, qty, layer, r = tostring(line):match("^(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),([^,]*),(%d)$")
	if not t then return nil end
	return { t = tonumber(t), map = tonumber(map), x = tonumber(x) / 10000, y = tonumber(y) / 10000, id = tonumber(id),
		qty = tonumber(qty), layer = layer ~= "" and layer or nil, route = r == "1" }
end

function PL:Count() return #root().list end

local function onLoot(id, qty)
	local map, x, y = ME.HerbMap.Here()
	if not map then return end
	local R = ME.Routes
	local onRoute = R and R.FollowState and R.FollowState() ~= nil
	local layer = ME.Layer and ME.Layer.Current and ME.Layer:Current()
	PL:Add(id, qty, map, x, y, onRoute, layer)
end

---------------------------------------------------------------------------
-- Spots by time of day
---------------------------------------------------------------------------
local function spotRec(map, x, y, make)
	local s = root().spots
	if not s[map] then
		if not make then return nil end
		s[map] = {}
	end
	local k = key(x, y)
	if not s[map][k] and make then s[map][k] = {} end
	return s[map][k]
end

-- A stop passed on a route: had it a herb? Kept per band as "passes,had".
function PL:NotePass(map, x, y, had, t)
	if not (map and x and y) then return end
	local rec = spotRec(map, x, y, true)
	local b = band(t) + 1
	local p, h = tostring(rec[b] or "0,0"):match("^(%d+),(%d+)$")
	p, h = (tonumber(p) or 0) + 1, (tonumber(h) or 0) + (had and 1 or 0)
	rec[b] = p .. "," .. h
end

local function bandNums(rec, b)
	local p, h = tostring(rec and rec[b] or "0,0"):match("^(%d+),(%d+)$")
	return tonumber(p) or 0, tonumber(h) or 0
end

-- How a spot does now against how it does at all hours: 1 when there is
-- not enough to tell. f is the zone's usual share of stops with a herb.
function PL:HourFactor(map, x, y, f, t)
	if db().hours == false then return 1 end
	local rec = spotRec(map, x, y, false)
	if not rec then return 1 end
	local b = band(t) + 1
	local bp, bh = bandNums(rec, b)
	if bp < MIN_BAND then return 1 end
	local P, H = 0, 0
	for i = 1, BANDS do
		local p, h = bandNums(rec, i)
		P, H = P + p, H + h
	end
	f = math.max(0.05, math.min(0.95, f or 0.35))
	local all = (H + f * K) / (P + K)
	local now = (bh + all * K) / (bp + K)
	return math.max(0.3, math.min(3, now / all))
end

-- Per spot: passes and picks in each band ({ {p, h} x 8 }), total.
function PL:Spot(map, x, y)
	local rec = spotRec(map, x, y, false)
	if not rec then return nil end
	local out, P, H = {}, 0, 0
	for i = 1, BANDS do
		local p, h = bandNums(rec, i)
		out[i] = { p = p, h = h }
		P, H = P + p, H + h
	end
	return out, P, H
end

---------------------------------------------------------------------------
-- Real leg times
---------------------------------------------------------------------------
local fought = false

-- From Routes when a stop is passed: f is the run, stop the stop. (Whether
-- it had a herb comes later, to NotePass: you have not reached it yet.)
function PL:StopPassed(f, stop)
	if not (f and stop) or stop.via then return end
	local now = GetTime()
	local last = f.plLast
	f.plLast = { x = stop.x, y = stop.y, t = now, picks = f.found }
	local wasFight = fought
	fought = false
	if not last or db().legs == false or wasFight then return end
	if last.x == stop.x and last.y == stop.y then return end
	local picks = math.max(0, (f.found or 0) - (last.picks or f.found or 0))
	local dt = now - last.t - picks * (tonumber(ME.db.routes.pickSeconds) or 4)
	local yards = math.sqrt(((stop.x - last.x) * (f.w or 1)) ^ 2 + ((stop.y - last.y) * (f.h or 1)) ^ 2)
	local speed = ME.Routes:Speed()
	local expect = yards / speed
	-- Off chasing something, stopped, or flown: not a leg's time.
	if dt < 2 or dt > 300 or dt > expect * 4 + 30 or dt < expect * 0.3 then return end
	self:NoteLeg(f.map, last, stop, dt, yards)
end

local legCount -- how many are kept (counted once a session)
function PL:TrimLegs()
	local legs = root().legs
	if not legCount then legCount = 0 for _ in pairs(legs) do legCount = legCount + 1 end end
	if legCount < LEG_CAP then return end
	local all = {}
	for k, e in pairs(legs) do all[#all + 1] = { k, e.t or 0 } end
	table.sort(all, function(x, y) return x[2] > y[2] end)
	-- Trimmed in a batch, not one at a time.
	for i = math.floor(LEG_CAP * 0.9) + 1, #all do legs[all[i][1]] = nil end
	legCount = math.min(#all, math.floor(LEG_CAP * 0.9))
end

function PL:NoteLeg(map, a, b, secs, yards)
	local legs = root().legs
	local k = pairKey(a, b)
	local e = legs[k]
	if not e then
		self:TrimLegs()
		e = { n = 0, s = 0, m = map, y = yards }
		legs[k] = e
		legCount = legCount + 1
	end
	e.n = e.n + 1
	-- A running average that leans on the last few walks.
	local w = 1 / math.min(e.n, 5)
	e.s = e.s + (secs - e.s) * w
	e.y = yards
	e.t = self.Now()
end

-- Route building: the yards a leg costs, from its real time once timed
-- often enough (seconds at your speed, blended with the yards walked).
-- nil: not timed yet.
function PL.LegYards(a, b, yards, speed)
	if db().legs == false or not (a and b and a.x and b.x) then return nil end
	local e = root().legs[pairKey(a, b)]
	if not e or e.n < MIN_LEGS then return nil end
	local real = e.s * (speed or 7)
	local w = math.min(e.n, 4)
	return (yards + real * w) / (1 + w)
end

function PL:Leg(a, b) return root().legs[pairKey(a, b)] end

---------------------------------------------------------------------------
-- Summaries
---------------------------------------------------------------------------
-- For a map: spots rated for this band, how many count for less or more
-- now, legs timed and how real times compare with the distance alone.
function PL:Summary(map, f)
	local out = { spots = 0, lower = 0, higher = 0, legs = 0, ratio = nil, band = band() + 1 }
	local s = map and root().spots[map]
	if s then
		for k in pairs(s) do
			local x, y = k:match("^([%d%.]+):([%d%.]+)$")
			x, y = tonumber(x), tonumber(y)
			if x then
				local hf = self:HourFactor(map, x, y, f)
				local bp = bandNums(s[k], out.band)
				if bp >= MIN_BAND then
					out.spots = out.spots + 1
					if hf < 0.8 then out.lower = out.lower + 1 elseif hf > 1.25 then out.higher = out.higher + 1 end
				end
			end
		end
	end
	local real, est = 0, 0
	local speed = ME.Routes:Speed()
	for _, e in pairs(root().legs) do
		if e.n >= MIN_LEGS and (not map or e.m == map) then
			out.legs = out.legs + 1
			real, est = real + e.s, est + (e.y or 0) / speed
		end
	end
	if est > 0 then out.ratio = real / est end
	return out
end

function PL:Report()
	local list = root().list
	local first = list[1] and PL.Parse(list[1])
	local days = first and math.max(1, math.floor((self.Now() - first.t) / 86400 + 0.5)) or 0
	ME:Print(("Pick log: %d picks kept (newest %d), over about %d day%s."):format(#list, CAP, days, days == 1 and "" or "s"))
	local map = ME.HerbMap.Here()
	local f = ME.Routes and (ME.Routes:Active(map)) or 0.35
	local s = self:Summary(map, f)
	ME:Print(("Here, %s: %d spots rated for this time of day (%d count for less now, %d for more). %d legs timed%s."):format(
		PL.BandName(s.band - 1), s.spots, s.lower, s.higher, s.legs,
		s.ratio and (", real walks take %d%% of what the distance alone says"):format(s.ratio * 100 + 0.5) or ""))
	ME:Print("Copy it out: /mage export picks (last 7 days; or: picks 30, picks all), /mage export spots, /mage export legs.")
end

---------------------------------------------------------------------------
-- Export (CSV for a spreadsheet)
---------------------------------------------------------------------------
local MAX_TEXT = 450000

local zoneNames, itemNames = {}, {}
local function zoneName(map)
	if zoneNames[map] == nil then
		local C = G("C_Map")
		local info = C and C.GetMapInfo and ME.Try(C.GetMapInfo, map)
		zoneNames[map] = (type(info) == "table" and ME.Plain(info.name)) or tostring(map)
	end
	return zoneNames[map]
end
local function itemName(id)
	if not itemNames[id] then
		local name = ME.Gather.NodeInfo(id)
		if not name then
			local C = G("C_Item")
			name = C and C.GetItemNameByID and ME.Plain((ME.Try(C.GetItemNameByID, id)))
		end
		if type(name) == "string" then itemNames[id] = name else return "item " .. id end
	end
	return itemNames[id]
end
local function csv(v)
	v = tostring(v == nil and "" or v)
	if v:find('[,"\n]') then v = '"' .. v:gsub('"', '""') .. '"' end
	return v
end
local function row(t) for i, v in ipairs(t) do t[i] = csv(v) end return table.concat(t, ",") end

-- what: "picks" (days: number or "all"), "spots" or "legs". Returns the
-- text and a note on what it holds.
function PL:Export(what, days)
	local lines = {}
	if what == "spots" then
		lines[1] = "zone,map_id,x,y,band,passes,had_herb,share"
		for map, spots in pairs(root().spots) do
			for k, rec in pairs(spots) do
				local x, y = k:match("^([%d%.]+):([%d%.]+)$")
				for b = 1, BANDS do
					local p, h = bandNums(rec, b)
					if p > 0 then lines[#lines + 1] = row({ zoneName(map), map, x, y, PL.BandName(b - 1), p, h, ("%.2f"):format(h / p) }) end
				end
			end
		end
		return table.concat(lines, "\n"), ("%d rows: every route stop you passed, per three-hour band."):format(#lines - 1)
	elseif what == "legs" then
		lines[1] = "zone,map_id,from_x,from_y,to_x,to_y,yards,times_walked,avg_seconds,yards_per_second"
		for k, e in pairs(root().legs) do
			local ax, ay, bx, by = k:match("^([%d%.]+):([%d%.]+)|([%d%.]+):([%d%.]+)$")
			lines[#lines + 1] = row({ zoneName(e.m), e.m, ax, ay, bx, by, math.floor((e.y or 0) + 0.5), e.n, ("%.1f"):format(e.s), e.s > 0 and ("%.1f"):format((e.y or 0) / e.s) or "" })
		end
		return table.concat(lines, "\n"), ("%d legs between route stops, with their real walking times."):format(#lines - 1)
	end
	local cutoff = (days == "all") and 0 or (self.Now() - (tonumber(days) or 7) * 86400)
	local header = "time,date,zone,map_id,x,y,item_id,item,qty,layer,on_route"
	local list, out, size, cut = root().list, {}, #header, false
	-- Newest first while gathering (so a cut keeps the newest), then in order.
	for i = #list, 1, -1 do
		local e = PL.Parse(list[i])
		if e and e.t >= cutoff then
			local r = row({ e.t, date("%Y-%m-%d %H:%M:%S", e.t), zoneName(e.map), e.map, ("%.4f"):format(e.x), ("%.4f"):format(e.y),
				e.id, itemName(e.id), e.qty, e.layer or "", e.route and 1 or 0 })
			size = size + #r + 1
			if size > MAX_TEXT then cut = true break end
			out[#out + 1] = r
		elseif e and e.t < cutoff then
			break
		end
	end
	lines[1] = header
	for i = #out, 1, -1 do lines[#lines + 1] = out[i] end
	local span = days == "all" and "all kept" or ("the last %d day%s"):format(tonumber(days) or 7, (tonumber(days) or 7) == 1 and "" or "s")
	return table.concat(lines, "\n"), ("%d picks, %s%s."):format(#out, span, cut and " (cut to the newest that fit the copy box; use fewer days)" or "")
end

function PL:ShowExport(what, days)
	local text, note = self:Export(what, days)
	ME:Print("Export: " .. note .. " Ctrl+A, Ctrl+C, then paste into a spreadsheet.")
	if ME.Options and ME.Options.ShowCopy then ME.Options:ShowCopy(text) end
end

function PL:Forget()
	ME.root.pickLog = nil
	legCount = nil
end

---------------------------------------------------------------------------
-- Once, for what versions before 1.44 saved wrong
---------------------------------------------------------------------------
-- A stop was noted the moment it came near, before its herb was picked:
-- every one as bare, so routes kept away from the very spots you farm most
-- at that hour. Herbs taken from the mailbox counted as picks there, and a
-- Black Lotus found in another herb as a Black Lotus spot. The log knows
-- better. What is taken out is kept in ME.root.before144 for 30 days.
local DOUBLED = 1797552000   -- 18 December 2026: a day before, herbs per pick doubled
local LOTUS = 13468
local MAIL_QTY = 12          -- more than a pick ever gives: a stack from the mail
local MAIL_TIME = 120        -- seconds at that very place that are the mailbox too
local function place(e) return ("%d:%.4f:%.4f"):format(e.map, e.x, e.y) end

-- The log read, with what was not a pick (e.mail) or not its own (e.bonus).
local function readLog()
	local all, goes = {}, {}
	for _, line in ipairs(root().list) do
		local e = PL.Parse(line)
		if e then
			e.line, e.kind = line, ME.Gather.KindOf(e.id)
			all[#all + 1] = e
			-- What came at one place within a second came in one go.
			local g = goes[#goes]
			local last = g and g[#g]
			if last and place(last) == place(e) and e.t >= last.t and e.t - last.t <= 1 then g[#g + 1] = e else goes[#goes + 1] = { e } end
		end
	end
	local mail = {}
	for _, g in ipairs(goes) do
		local kinds, n, lotus, big = {}, 0, nil, false
		for _, e in ipairs(g) do
			if e.kind and e.qty > MAIL_QTY then big = true end
			if e.id == LOTUS then lotus = e
			elseif e.kind == "herb" and not kinds[e.id] then kinds[e.id], n = true, n + 1 end
		end
		if big or n >= 3 then
			local k = place(g[1])
			mail[k] = mail[k] or {}
			table.insert(mail[k], g[1].t)
		elseif lotus and n >= 1 then
			lotus.bonus = true
		end
	end
	for _, e in ipairs(all) do
		for _, t in ipairs(mail[place(e)] or {}) do
			if math.abs(t - e.t) <= MAIL_TIME then e.mail = true break end
		end
	end
	return all
end

-- One pick less at the spot it was saved at.
local function unpick(e)
	local lists = e.kind == "ore" and ME.root.oreNodes or ME.root.nodes
	local list = lists and lists[e.map]
	if not list then return end
	local w, h = ME.HerbMap.MapSize(e.map)
	local best, bd
	for i, n in ipairs(list) do
		if n.ids and n.ids[e.id] then
			local d = ((n.x - e.x) * w) ^ 2 + ((n.y - e.y) * h) ^ 2
			if d <= 256 and (not bd or d < bd) then best, bd = i, d end
		end
	end
	local n = best and list[best]
	if not n then return end
	n.ids[e.id] = n.ids[e.id] > 1 and n.ids[e.id] - 1 or nil
	n.n = math.max(0, (n.n or 1) - 1)
	if not next(n.ids) then table.remove(list, best) end
end

-- Had each stop a herb? A pick on a route counts for the stop nearest to it.
local function recount(picks)
	local near, passes, had = ME.Routes.PICK_YARDS, 0, 0
	for map, spots in pairs(root().spots) do
		local w, h = ME.HerbMap.MapSize(map)
		local squares, got = {}, {}
		for k in pairs(spots) do
			local x, y = k:match("^([%d%.]+):([%d%.]+)$")
			if x then
				local s = { k = k, x = tonumber(x) * w, y = tonumber(y) * h }
				local q = math.floor(s.x / near) * 100000 + math.floor(s.y / near)
				squares[q] = squares[q] or {}
				table.insert(squares[q], s)
			end
		end
		for _, e in ipairs(picks[map] or {}) do
			local x, y = e.x * w, e.y * h
			local cx, cy = math.floor(x / near), math.floor(y / near)
			local best, bd
			for i = cx - 1, cx + 1 do
				for j = cy - 1, cy + 1 do
					for _, s in ipairs(squares[i * 100000 + j] or {}) do
						local d = (s.x - x) ^ 2 + (s.y - y) ^ 2
						if d <= near * near and (not bd or d < bd) then best, bd = s.k, d end
					end
				end
			end
			if best then
				got[best] = got[best] or {}
				local b = band(e.t) + 1
				got[best][b] = (got[best][b] or 0) + 1
			end
		end
		for k, rec in pairs(spots) do
			for b = 1, BANDS do
				local p, h0 = bandNums(rec, b)
				if p > 0 then
					local n = math.min(p, math.max(h0, got[k] and got[k][b] or 0))
					rec[b] = p .. "," .. n
					passes, had = passes + p, had + n
				end
			end
		end
	end
	return passes, had
end

function PL:Repair()
	local R = ME.root
	if R.repaired144 then
		if R.before144 and (tonumber(R.before144.t) or 0) < self.Now() - 30 * 86400 then R.before144 = nil end
		return
	end
	R.repaired144 = true
	local back = { t = self.Now(), lines = {}, spots = {}, herbStats = R.herbStats, regrow = R.regrow }
	local keep, picks, stats, bonus = {}, {}, {}, 0
	for _, e in ipairs(readLog()) do
		if e.mail then
			back.lines[#back.lines + 1] = e.line
			if e.kind then unpick(e) end
		else
			keep[#keep + 1] = e.line
			if e.bonus then
				bonus = bonus + 1
				unpick(e)
			elseif e.kind then
				if e.route then
					picks[e.map] = picks[e.map] or {}
					table.insert(picks[e.map], e)
				end
				if e.kind == "herb" and e.t >= DOUBLED then
					local s = stats[e.id] or { picks = 0, qty = 0 }
					stats[e.id] = s
					s.picks, s.qty = s.picks + 1, s.qty + e.qty
				end
			end
		end
	end
	root().list = keep
	-- A place with six kinds of herb is a mailbox from before the log.
	for map, list in pairs(R.nodes or {}) do
		for i = #list, 1, -1 do
			local n = 0
			for _ in pairs(list[i].ids or {}) do n = n + 1 end
			if n >= 6 then back.spots[#back.spots + 1] = { map = map, node = table.remove(list, i) } end
		end
	end
	ME.HerbMap.Touched("herb")
	ME.HerbMap.Touched("ore")
	local passes, had = recount(picks)
	-- Herbs per pick: from the picks since they doubled (ore stays as it was).
	for id, s in pairs(R.herbStats or {}) do if ME.Gather.KindOf(id) ~= "herb" then stats[id] = s end end
	R.herbStats = stats
	-- How often a stop has a herb: kept, but soon outweighed by new runs.
	for _, c in pairs(R.routeCalib or {}) do
		local p, f = tonumber(c.passed) or 0, tonumber(c.found) or 0
		local s = p > 60 and 60 / p or 1
		c.passed, c.found = p * s, math.min(f, p) * s
	end
	local rare = R.rareUp and R.rareUp[LOTUS]
	if rare then rare.picks = math.min(rare.passes or 0, math.max(0, (rare.picks or 0) - bonus)) end
	-- Your own picks counted as found empty; regrowth came from such marks;
	-- "no way through" was often only you stopping to pick.
	for _, list in pairs(R.liveSeen or {}) do
		for _, v in pairs(list) do
			if type(v) == "table" then v.empty = math.max(0, (v.empty or 0) - (v.up or 0)) end
		end
	end
	R.regrow = nil
	for _, g in pairs(R.ground or {}) do g.stuck = {} end
	if ME.Terrain then ME.Terrain.changed = (ME.Terrain.changed or 0) + 1 end
	R.before144 = back
	if passes > 0 or #back.lines > 0 then
		ME:Print(("Your route data was put right once: %d of the %d stops you passed had a herb (all counted as empty before)%s."):format(had, passes,
			#back.lines > 0 and (", and %d herbs from the mailbox are no longer picks"):format(#back.lines) or ""))
	end
end

function PL:OnLogin()
	ME.Call("Pick log repair", PL.Repair, PL)
	ME:Listen("HERB_LOOTED", function(id, qty) ME.Call("Pick log", onLoot, id, qty) end)
	ME:Listen("ORE_LOOTED", function(id, qty) ME.Call("Pick log", onLoot, id, qty) end)
	ME:Listen("ORE_EXTRA", function(id, qty) ME.Call("Pick log", onLoot, id, qty) end)
	ME:Listen("HERB_EXTRA", function(id, qty) ME.Call("Pick log", onLoot, id, qty) end)
	ME:On("PLAYER_REGEN_DISABLED", function()
		local R = ME.Routes
		if R and R.FollowState and R.FollowState() then fought = true end
	end)
	ME:Listen("ROUTE_STARTED", function() fought = false end)
end
