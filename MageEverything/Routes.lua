-- MageEverything: which herbs pay best in this zone, and a farming route.
--
-- /mage routes opens a window for the zone you are in:
--   * the herbs that grow here (from the spots you have picked yourself and
--     GatherMate2's database), most profitable first: auction price after
--     the cut and how often it sells (TSM or Auctionator), herbs per pick,
--     how many spots are known, and an estimated gold per hour on its own;
--   * the best loop: in the best area of the zone for a loop of about
--     routes.loopMinutes (areas grown from dense, valuable spots; 0 = the
--     whole zone), a nearest-neighbour tour straightened with 2-opt, then
--     trimmed of spots that cost more time than they pay, drawn on the
--     zone's own map art (and on the world map); cheap herbs are left out;
--   * Start: a guide arrow points at the next stop and moves on by itself
--     when you reach it or pick it (click it to skip a stop); the loop and
--     the way to the next stop are drawn live on the minimap and on the
--     window's map; a small bar shows the next stop and live gold/hour.
--     TomTom or Polestar can lead instead (an option).
--
-- The arrow points straight at the stop: it does not path around cliffs.
--
-- Gold per hour is an estimate: it assumes a share of the spots has a herb
-- up when you pass (35% until your own runs say otherwise), a few seconds
-- per pick, and that a spot needs about 5 minutes to grow back.
local _, ME = ...
local Routes = ME:NewModule("Routes")
local FX = ME.FX

local function db() return ME.db.routes end
local function G(name) return rawget(_G, name) end

local DEFAULT_YIELD = 2.0     -- herbs per pick until you have picked a herb 5 times
local DEFAULT_ACTIVE = 0.35   -- share of spots with a herb up when you pass
local REACH = 25              -- yards: a stop counts as passed this close
local MIN_STOPS = 3
local AREA_RADIUS = 250       -- yards: the neighbourhood that rates a spot's area
local AREA_SEEDS = 6          -- areas tried for the mixed loop (3 for one herb)
local TOUR_PER_TREE = 1.3     -- a loop is about this much longer than the spanning tree

---------------------------------------------------------------------------
-- Your own numbers: herbs per pick, how often a spot has a herb, speed
---------------------------------------------------------------------------
local function stats()
	ME.root.herbStats = ME.root.herbStats or {}
	return ME.root.herbStats
end
local function calib()
	ME.root.routeCalib = ME.root.routeCalib or {}
	return ME.root.routeCalib
end

-- Herbs per pick of this herb (yours after 5 picks), and whether it is yours.
function Routes:Yield(id)
	local s = stats()[id]
	if s and s.picks >= 5 then return s.qty / s.picks, true end
	return DEFAULT_YIELD, false
end

-- Share of spots on this map with a herb up when you pass, and whether it
-- comes from your own runs (after 15 stops passed).
function Routes:Active(map)
	local c = map and calib()[map]
	if c and c.passed >= 15 then return math.max(0.05, math.min(1, c.found / c.passed)), true end
	return DEFAULT_ACTIVE, false
end

-- Yards per second: your fastest mounted speed seen, else on foot.
function Routes:Speed()
	local d = db()
	if (d.mountSpeed or 0) > 0 then return d.mountSpeed, "mounted" end
	return math.max(d.footSpeed or 0, 7), "on foot"
end

local function watchSpeed()
	local get = G("GetUnitSpeed")
	if not get then return end
	local s = ME.Plain((ME.Try(get, "player")))
	if type(s) ~= "number" or s <= 0 or s > 30 then return end
	if ME.Bool(G("UnitOnTaxi") and UnitOnTaxi("player")) then return end
	local d = db()
	if ME.Bool(G("IsMounted") and IsMounted()) then
		if s > (d.mountSpeed or 0) then d.mountSpeed = s end
	elseif s > (d.footSpeed or 0) and s <= 10 then
		d.footSpeed = s
	end
end

---------------------------------------------------------------------------
-- Prices
---------------------------------------------------------------------------
-- Cash one herb is likely to bring (auction after cut and deposit, weighted
-- by sale rate; vendor when that pays more), the auction price, and trust.
function Routes:Price(id)
	local V = ME.Value
	local _, auction = V:BestByID(id)
	local info = V:Info(id)
	local vendor = info and info.vendor or 0
	local trust = auction and V:Trust("item:" .. id) or nil
	local cash = V:Sellable(auction, vendor, trust)
	return cash or 0, auction, trust
end

---------------------------------------------------------------------------
-- The zone: spots, herbs and what each is worth
---------------------------------------------------------------------------
-- Returns { map, w, h, spots = { {x, y, px, py, probs = {id = share}} },
-- herbs = { sorted rows }, skill, mine, gm }.
function Routes:Analyze(map)
	local HM = ME.HerbMap
	local w, h = HM.MapSize(map)
	local skill = ME.Herbs:Skill()
	local z = { map = map, w = w, h = h, spots = {}, herbs = {}, byId = {}, skill = skill, mine = 0, gm = 0 }
	for _, n in ipairs(HM:NodesOn(map)) do
		local probs, total = {}, 0
		for id, c in pairs(n.ids or {}) do probs[id] = c total = total + c end
		if total > 0 then
			for id, c in pairs(probs) do probs[id] = c / total end
		elseif n.id then
			probs[n.id] = 1
		end
		if next(probs) then
			z.spots[#z.spots + 1] = { x = n.x, y = n.y, px = n.x * w, py = n.y * h, probs = probs, gm = n.gm }
			if n.gm then z.gm = z.gm + 1 else z.mine = z.mine + 1 end
			for id, p in pairs(probs) do
				local row = z.byId[id]
				if not row then
					local name, req, icon, r, g, b = ME.Herbs.NodeInfo(id)
					row = { id = id, name = name or ("Herb " .. id), req = req or 0, icon = icon, r = r, g = g, b = b, spots = 0 }
					z.byId[id] = row
					z.herbs[#z.herbs + 1] = row
				end
				row.spots = row.spots + p
			end
		end
	end
	for _, row in ipairs(z.herbs) do
		row.cash, row.auction, row.trust = self:Price(row.id)
		row.yield, row.ownYield = self:Yield(row.id)
		row.perPick = row.cash * row.yield
		row.canPick = skill ~= nil and skill >= row.req
	end
	return z
end

-- Expected value of one spot for a set of herbs (id -> true): copper per
-- herb that is up, and the chance the herb there is one you take.
local function spotValue(z, spot, set)
	local ev, pp = 0, 0
	for id, p in pairs(spot.probs) do
		local row = z.byId[id]
		if set[id] and row and row.canPick then
			ev = ev + p * row.perPick
			pp = pp + p
		end
	end
	return ev, pp
end

---------------------------------------------------------------------------
-- Route building
---------------------------------------------------------------------------
-- The work runs a few milliseconds per frame, so the game never stutters.
local ops, sliceStart = 0, 0
local function clock() return (G("debugprofilestop") and debugprofilestop()) or GetTime() * 1000 end
local function tick()
	ops = ops + 1
	if ops >= 400 then
		ops = 0
		if coroutine.running() and clock() - sliceStart > 6 then coroutine.yield() end
	end
end

local function minutes(T)
	if T < 60 then return ("%d s"):format(T + 0.5) end
	return ("%d min"):format(T / 60 + 0.5)
end

local function dist(a, b)
	local dx, dy = a.px - b.px, a.py - b.py
	return math.sqrt(dx * dx + dy * dy)
end

local function loopLength(route)
	local n, L = #route, 0
	for i = 1, n do L = L + dist(route[i], route[i % n + 1]) end
	return L
end

-- Seconds, copper and gold/hour of a loop from its length (yards), the sum
-- of its spots' values (ev) and of their pick chances (pp).
function Routes:Numbers(map, L, ev, pp)
	local f = self:Active(map)
	local speed = self:Speed()
	local pick = db().pickSeconds or 4
	local respawn = (db().respawnMinutes or 5) * 60
	local T = L / speed + f * pp * pick
	-- A loop shorter than the regrowth time finds fewer herbs up.
	local grown = T < respawn and math.max(0.15, T / respawn) or 1
	T = L / speed + f * grown * pp * pick
	local copper = f * grown * ev
	return T, copper, T > 0 and copper / T * 3600 or 0
end

local function sums(route)
	local ev, pp = 0, 0
	for _, s in ipairs(route) do ev, pp = ev + s.ev, pp + s.pp end
	return ev, pp
end

-- Loop numbers for a route: length (yards), seconds, copper per loop, gold/hour.
function Routes:Measure(z, route)
	if #route == 0 then return 0, 0, 0, 0 end
	local L = loopLength(route)
	local T, copper, gph = self:Numbers(z.map, L, sums(route))
	return L, T, copper, gph
end

local function nearestNeighbour(spots, startIdx)
	local left = {}
	for i, s in ipairs(spots) do left[i] = s end
	local route = { table.remove(left, startIdx or 1) }
	while #left > 0 do
		local last, best, bestD = route[#route], 1, math.huge
		for i, s in ipairs(left) do
			local d = dist(last, s)
			if d < bestD then best, bestD = i, d end
			tick()
		end
		route[#route + 1] = table.remove(left, best)
	end
	return route
end

-- 2-opt: reverse stretches of the loop while that shortens it.
local function twoOpt(route)
	local n = #route
	if n < 4 then return route end
	local improved, passes = true, 0
	while improved and passes < 30 do
		improved, passes = false, passes + 1
		for i = 1, n - 2 do
			local a, b = route[i], route[i + 1]
			for j = i + 2, (i == 1) and n - 1 or n do
				local c, d = route[j], route[j % n + 1]
				local delta = dist(a, c) + dist(b, d) - dist(a, b) - dist(c, d)
				if delta < -0.01 then
					local lo, hi = i + 1, j
					while lo < hi do route[lo], route[hi] = route[hi], route[lo]; lo, hi = lo + 1, hi - 1 end
					a, b = route[i], route[i + 1]
					improved = true
				end
				tick()
			end
		end
	end
	return route
end

-- Drops the stop whose detour costs the most against what it pays, while
-- that raises gold per hour.
function Routes:Prune(z, route)
	while #route > MIN_STOPS do
		local L = loopLength(route)
		local ev, pp = sums(route)
		local _, _, best = self:Numbers(z.map, L, ev, pp)
		local n, pickI, pickG = #route, nil, best
		for i = 1, n do
			local prev, s, nxt = route[(i - 2) % n + 1], route[i], route[i % n + 1]
			local saved = dist(prev, s) + dist(s, nxt) - dist(prev, nxt)
			local _, _, g = self:Numbers(z.map, L - saved, ev - s.ev, pp - s.pp)
			if g > pickG * 1.002 then pickI, pickG = i, g end
			tick()
		end
		if not pickI then break end
		table.remove(route, pickI)
	end
	return route
end

-- Areas worth a loop of about `target` seconds: up to n subsets of the
-- spots, each grown from a dense, valuable spot (the most value within
-- AREA_RADIUS, seeds kept apart) by adding the nearest spot until the loop
-- through them would take about `target` seconds.
function Routes:Areas(z, spots, target, n)
	local f = self:Active(z.map)
	local speed = self:Speed()
	local pick = db().pickSeconds or 4
	for _, a in ipairs(spots) do
		local v = 0
		for _, b in ipairs(spots) do
			if math.abs(a.px - b.px) < AREA_RADIUS and math.abs(a.py - b.py) < AREA_RADIUS and dist(a, b) < AREA_RADIUS then v = v + b.ev end
			tick()
		end
		a.nv = v
	end
	local order = {}
	for i = 1, #spots do order[i] = i end
	table.sort(order, function(i, j) return spots[i].nv > spots[j].nv end)
	local seeds = {}
	for _, i in ipairs(order) do
		local far = true
		for _, s in ipairs(seeds) do
			if dist(spots[s], spots[i]) < AREA_RADIUS * 2 then far = false break end
		end
		if far then seeds[#seeds + 1] = i end
		if #seeds >= n then break end
	end
	local areas = {}
	for _, seed in ipairs(seeds) do
		local inSet, attach = { [seed] = true }, {}
		local area = { spots[seed] }
		local tree, pp = 0, spots[seed].pp
		for k, s in ipairs(spots) do attach[k] = dist(spots[seed], s) end
		while #area < #spots do
			local best, bd
			for k = 1, #spots do
				if not inSet[k] and (not bd or attach[k] < bd) then best, bd = k, attach[k] end
				tick()
			end
			local s = spots[best]
			local T = (tree + bd) * TOUR_PER_TREE / speed + f * (pp + s.pp) * pick
			if T > target and #area >= MIN_STOPS then break end
			inSet[best] = true
			area[#area + 1] = s
			tree, pp = tree + bd, pp + s.pp
			for k, o in ipairs(spots) do
				if not inSet[k] then
					local d = dist(s, o)
					if d < attach[k] then attach[k] = d end
				end
				tick()
			end
		end
		areas[#areas + 1] = area
	end
	return areas
end

-- Best loop through the spots of these herbs (set: id -> true). With a
-- loop length set (routes.loopMinutes), the best area of the zone for a loop
-- that long, else the whole zone. Runs inside a coroutine (yields now and
-- then). Returns route, numbers.
function Routes:Build(z, set, nearX, nearY, seeds)
	local spots = {}
	for _, s in ipairs(z.spots) do
		local ev, pp = spotValue(z, s, set)
		if ev > 0 then
			spots[#spots + 1] = { x = s.x, y = s.y, px = s.px, py = s.py, probs = s.probs, ev = ev, pp = pp }
		end
	end
	if #spots == 0 then return {}, 0, 0, 0, 0 end
	local target = (db().loopMinutes or 15) * 60
	local candidates = { spots }
	if target > 0 and #spots > 12 then candidates = self:Areas(z, spots, target, seeds or AREA_SEEDS) end
	local best
	for _, area in ipairs(candidates) do
		local start = 1
		if nearX then
			local here, bestD = { px = nearX * z.w, py = nearY * z.h }, math.huge
			for i, s in ipairs(area) do
				local d = dist(here, s)
				if d < bestD then start, bestD = i, d end
			end
		end
		local route = twoOpt(nearestNeighbour(area, start))
		route = twoOpt(self:Prune(z, route))
		local L, T, copper, gph = self:Measure(z, route)
		if not best or gph > best[5] then best = { route, L, T, copper, gph } end
	end
	return best[1], best[2], best[3], best[4], best[5]
end

---------------------------------------------------------------------------
-- Background job: analysis plus the routes (one per herb and the best mix)
---------------------------------------------------------------------------
local job, runner
local function run(fn)
	if not runner then
		runner = CreateFrame("Frame")
		runner:SetScript("OnUpdate", function()
			if not job then return end
			sliceStart = clock()
			local ok, err = coroutine.resume(job)
			if coroutine.status(job) == "dead" then
				job = nil
				if not ok then ME:Print("Herb route failed: " .. tostring(err)) end
			end
		end)
	end
	job = coroutine.create(fn)
end

function Routes:Plan(map)
	map = map or select(1, ME.HerbMap.Here())
	if not map then
		self.plan = { none = "Herb routes need an outdoor zone map." }
		self:Refresh()
		return
	end
	local px, py = select(2, ME.HerbMap.Here())
	self.plan = { busy = true, map = map }
	self:Refresh()
	run(function()
		local z = self:Analyze(map)
		local plan = { map = map, z = z, busy = true }
		self.plan = plan
		-- Each herb on its own.
		for _, row in ipairs(z.herbs) do
			if row.canPick and row.perPick > 0 then
				local _, _, _, _, gph = self:Build(z, { [row.id] = true }, px, py, 3)
				row.gph = gph
			end
		end
		table.sort(z.herbs, function(a, b)
			if a.canPick ~= b.canPick then return a.canPick end
			if (a.gph or 0) ~= (b.gph or 0) then return (a.gph or 0) > (b.gph or 0) end
			return a.perPick > b.perPick
		end)
		-- The mix: every herb you can pick and that sells, unless unticked or
		-- cheap (under routes.cheapPercent of the best herb's pick, unless ticked).
		local set = {}
		for _, row in ipairs(z.herbs) do
			if self:Included(z, row) then set[row.id] = true end
		end
		plan.set = set
		plan.route, plan.L, plan.T, plan.copper, plan.gph = self:Build(z, set, px, py)
		plan.busy = false
		self:Refresh()
		self:RefreshWorld()
	end)
end

-- Whether a herb is cheap here: under routes.cheapPercent of what the best
-- herb you can pick brings a pick.
function Routes:Cheap(z, row)
	local top = 0
	for _, r in ipairs(z.herbs) do
		if r.canPick and r.perPick > top then top = r.perPick end
	end
	return row.perPick < top * (db().cheapPercent or 25) / 100
end

-- Whether a herb goes in the mixed loop: one you can pick that sells, not
-- left out by you, and not cheap unless you took it.
function Routes:Included(z, row)
	if not (row.canPick and row.perPick > 0) then return false end
	local skip = db().skip[z.map] or {}
	local take = db().take[z.map] or {}
	if skip[row.id] then return false end
	return take[row.id] or not self:Cheap(z, row)
end

-- The most profitable herbs here, best first: { {name, gph, perPick} } (for chat).
function Routes:Best(n)
	local p = self.plan
	if not (p and p.z) then return {} end
	local out = {}
	for _, row in ipairs(p.z.herbs) do
		if row.canPick and row.gph and row.gph > 0 and #out < (n or 3) then out[#out + 1] = row end
	end
	return out
end

---------------------------------------------------------------------------
-- Following a route
---------------------------------------------------------------------------
local follow -- { map, route, idx, passed, found, loops, started, earned }

local function stopName(s)
	local best, bp
	for id, p in pairs(s.probs) do if not bp or p > bp then best, bp = id, p end end
	return (best and ME.Herbs.NodeInfo(best)) or "Herb"
end

local function pointAt(i)
	-- TomTom, Polestar or the map pin, when asked for (or the guide arrow is off).
	if not (db().external or not db().arrow) then return end
	local s = follow.route[i]
	local ok = ME.Providers:Waypoint(follow.map, s.x, s.y, ("Route %d/%d: %s"):format(i, #follow.route, stopName(s)))
	follow.arrow = ok
end

-- On to the next stop; `passed` when you reached this one (it counts
-- towards how often a spot has a herb up).
local function advance(passed)
	if passed then
		follow.passed = follow.passed + 1
		local c = calib()
		c[follow.map] = c[follow.map] or { passed = 0, found = 0 }
		c[follow.map].passed = c[follow.map].passed + 1
	end
	follow.idx = follow.idx % #follow.route + 1
	if follow.idx == 1 then follow.loops = follow.loops + 1 end
	follow.dist = nil
	pointAt(follow.idx)
end

-- Yards from you to a stop of the route being followed (nil when elsewhere).
local function yardsTo(s)
	local map, x, y = ME.HerbMap.Here()
	if not follow or map ~= follow.map then return nil end
	return dist({ px = x * follow.w, py = y * follow.h }, s), x, y
end

function Routes:Start()
	local p = self.plan
	if not (p and p.route and #p.route >= 1) then ME:Print("No herb route here yet: open /mage routes first.") return end
	local map, x, y = ME.HerbMap.Here()
	if map ~= p.map then ME:Print("That route is for another zone.") return end
	-- Begin at the stop nearest to you.
	local w, h = p.z.w, p.z.h
	local idx, bestD = 1, math.huge
	for i, s in ipairs(p.route) do
		local d = dist({ px = x * w, py = y * h }, s)
		if d < bestD then idx, bestD = i, d end
	end
	follow = { map = map, route = p.route, idx = idx, passed = 0, found = 0, loops = 0, started = GetTime(), earned = 0, w = w, h = h }
	pointAt(idx)
	ME:Print(("Herb route started: %d stops, about %s a loop. Follow the arrow; click it to skip a stop, right-click to stop."):format(#p.route, minutes(p.T)))
	self:RefreshHUD()
	self:Refresh()
end

function Routes:Stop()
	if not follow then return end
	local mins = (GetTime() - follow.started) / 60
	ME:Print(("Herb route stopped: %d herbs picked in %d min (%s)."):format(follow.found, mins + 0.5, ME.Value.Money(follow.earned)))
	follow = nil
	self:RefreshHUD()
	self:Refresh()
end

function Routes:Skip()
	if not follow then return end
	advance(false)
	self:RefreshHUD()
end

function Routes:Following() return follow ~= nil end
-- Current stop: index, stop, stops passed, herbs picked (nil when not following).
function Routes:Current()
	if not follow then return nil end
	return follow.idx, follow.route[follow.idx], follow.passed, follow.found
end

local function followTick()
	watchSpeed()
	if not follow then return end
	local map, x, y = ME.HerbMap.Here()
	if map ~= follow.map then Routes:RefreshHUD() return end
	local s = follow.route[follow.idx]
	local d = dist({ px = x * follow.w, py = y * follow.h }, s)
	follow.dist = d
	if d <= REACH then advance(true) end
	Routes:RefreshHUD()
end

local function onHerb(id, qty)
	if not ME.Herbs.NodeInfo(id) then return end -- extras ride along with a pick
	local s = stats()
	s[id] = s[id] or { picks = 0, qty = 0 }
	s[id].picks = s[id].picks + 1
	s[id].qty = s[id].qty + (qty or 1)
	if follow then
		follow.found = follow.found + 1
		local c = calib()
		c[follow.map] = c[follow.map] or { passed = 0, found = 0 }
		c[follow.map].found = c[follow.map].found + 1
		follow.earned = follow.earned + (Routes:Price(id)) * (qty or 1)
		-- Picked at the stop (spots from other sources sit a little off): on you go.
		local d = yardsTo(follow.route[follow.idx])
		if d and d <= 45 then advance(true) Routes:RefreshHUD() end
	end
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local win, map, rows = nil, nil, {}
local W, MAPW, MAPH, ROW = 460, 436, 290, 30
local dots, lines, shades = {}, {}, {}
local view = { w = MAPW, h = MAPH } -- the zone's drawn size inside the map box

local function fs(parent, size, r, g, b)
	local t = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(t, size or 11)
	t:SetJustifyH("LEFT")
	t:SetWordWrap(false)
	if r then t:SetTextColor(r, g, b) end
	return t
end

local function money(c)
	return ME.Value.Money(c or 0)
end
local function perHour(g)
	if not g or g <= 0 then return "-" end
	return money(g) .. "/h"
end

local function buildRow(i)
	local r = CreateFrame("Button", nil, win)
	r:SetSize(W - 24, ROW)
	r:SetPoint("TOPLEFT", win.list, "TOPLEFT", 0, -(i - 1) * ROW)
	FX.RowHighlight(r)
	r.check = r:CreateTexture(nil, "ARTWORK")
	r.check:SetSize(14, 14)
	r.check:SetPoint("LEFT", 4, 0)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(22, 22)
	r.icon:SetPoint("LEFT", 24, 0)
	r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	r.name = fs(r, 12)
	r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 6, 1)
	r.name:SetWidth(150)
	r.info = fs(r, 10, 0.7, 0.7, 0.7)
	r.info:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 6, -1)
	r.info:SetPoint("RIGHT", r, "RIGHT", -96, 0)
	r.gph = fs(r, 12, 1, 0.82, 0.25)
	r.gph:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, -3)
	r.gph:SetJustifyH("RIGHT")
	r.sub = fs(r, 10, 0.6, 0.6, 0.6)
	r.sub:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -4, 3)
	r.sub:SetJustifyH("RIGHT")
	r:SetScript("OnClick", function(self)
		local p = Routes.plan
		if not (p and p.map and p.z and self.row) then return end
		local d = db()
		d.skip[p.map] = d.skip[p.map] or {}
		d.take[p.map] = d.take[p.map] or {}
		local id = self.row.id
		if Routes:Included(p.z, self.row) then
			d.skip[p.map][id], d.take[p.map][id] = true, nil
		else
			d.skip[p.map][id] = nil
			if Routes:Cheap(p.z, self.row) then d.take[p.map][id] = true end
		end
		Routes:Plan(p.map)
	end)
	r:SetScript("OnEnter", function(self)
		local row = self.row
		if not row then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(row.name, row.r or 1, row.g or 1, row.b or 1)
		GameTooltip:AddDoubleLine("Auction price", row.auction and money(row.auction) or "none (vendor only)", 1, 1, 1, 1, 1, 1)
		GameTooltip:AddDoubleLine("Cash per herb", money(row.cash), 1, 1, 1, 1, 1, 1)
		local note = ME.Value.TrustText(row.trust)
		if note then GameTooltip:AddLine(note, 0.7, 0.7, 0.7) end
		GameTooltip:AddDoubleLine("Herbs per pick", ("%.1f%s"):format(row.yield, row.ownYield and "" or " (assumed)"), 1, 1, 1, 1, 1, 1)
		GameTooltip:AddDoubleLine("Spots known here", ("%d"):format(row.spots + 0.5), 1, 1, 1, 1, 1, 1)
		GameTooltip:AddDoubleLine("Skill needed", ("%d"):format(row.req), 1, 1, 1, 1, 1, 1)
		local p = Routes.plan
		if p and p.z and row.canPick and not Routes:Included(p.z, row) and Routes:Cheap(p.z, row) and not (db().skip[p.map] or {})[row.id] then
			GameTooltip:AddLine(("Left out: it brings under %d%% of what the best herb here does a pick."):format(db().cheapPercent or 25), 1, 0.6, 0.3, true)
		end
		GameTooltip:AddLine("Click to leave it out of the route, or take it back.", 0.5, 1, 0.55, true)
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	rows[i] = r
	return r
end

local function build()
	win = CreateFrame("Frame", "MageEverythingRoutes", UIParent)
	win:SetSize(W, 600)
	win:SetFrameStrata("HIGH")
	win:SetClampedToScreen(true)
	ME:MakeMovable(win, "routes", "Herb routes", "CENTER", 260, 20)
	if UISpecialFrames then table.insert(UISpecialFrames, "MageEverythingRoutes") end
	local w = FX.Window(win, { title = "Herb routes", subtitle = true, icon = "Interface\\Icons\\INV_Misc_Flower_02", header = 40, accent = { 0.35, 0.8, 0.45 } })
	win.w = w

	-- Zone map (the client's own map art) with the spots, the loop and you.
	map = CreateFrame("Frame", nil, win)
	map:SetSize(MAPW, MAPH)
	map:SetPoint("TOP", win, "TOP", 0, -50)
	local bg = map:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.05, 0.08, 0.06, 0.85)
	FX.Border(map, 1, 0.35, 0.8, 0.45, 0.3)
	map.canvas = CreateFrame("Frame", nil, map)
	map.canvas:SetPoint("CENTER")
	map.canvas:SetSize(MAPW, MAPH)
	if map.canvas.SetClipsChildren then map.canvas:SetClipsChildren(true) end
	map.tiles = {}
	map.leg = map.canvas:CreateLine(nil, "OVERLAY", nil, 1)
	map.leg:SetThickness(3)
	map.leg:SetColorTexture(0.45, 1, 0.55, 0.95)
	map.next = map.canvas:CreateTexture(nil, "OVERLAY", nil, 2)
	map.next:SetSize(16, 16)
	FX.SetAtlasOr(map.next, "plunderstorm-waypoint-ring", FX.WHITE)
	map.next:SetVertexColor(0.45, 1, 0.55, 1)
	map.me = map.canvas:CreateTexture(nil, "OVERLAY", nil, 3)
	map.me:SetSize(20, 20)
	map.me:SetTexture("Interface\\Minimap\\MinimapArrow")
	map.empty = fs(map, 12, 0.75, 0.75, 0.75)
	map.empty:SetPoint("CENTER")
	map.empty:SetWidth(MAPW - 40)
	map.empty:SetWordWrap(true)
	map.empty:SetJustifyH("CENTER")

	win.summary = fs(win, 13, 1, 0.82, 0.25)
	win.summary:SetPoint("TOPLEFT", map, "BOTTOMLEFT", 2, -8)
	win.summary:SetWidth(MAPW)
	win.note = fs(win, 10, 0.65, 0.65, 0.65)
	win.note:SetPoint("TOPLEFT", win.summary, "BOTTOMLEFT", 0, -3)
	win.note:SetWidth(MAPW)
	win.note:SetWordWrap(true)

	win.head = fs(win, 10, 0.6, 0.6, 0.6)
	win.head:SetPoint("TOPLEFT", win.note, "BOTTOMLEFT", 0, -8)
	win.head:SetText("MOST PROFITABLE HERBS HERE")
	win.list = CreateFrame("Frame", nil, win)
	win.list:SetPoint("TOPLEFT", win.head, "BOTTOMLEFT", -2, -4)
	win.list:SetSize(W - 24, ROW * 8)

	win.start = FX.Button(win, "Start route", 120, 24, { accent = { 0.35, 0.8, 0.45 } })
	win.start:SetPoint("BOTTOMLEFT", 12, 12)
	win.start:SetScript("OnClick", function() if follow then Routes:Stop() else Routes:Start() end end)
	win.rebuild = FX.Button(win, "Rebuild", 90, 24)
	win.rebuild:SetPoint("LEFT", win.start, "RIGHT", 8, 0)
	win.rebuild:SetScript("OnClick", function() Routes:Plan() end)
	win.chat = FX.Button(win, "Tell me in chat", 120, 24)
	win.chat:SetPoint("LEFT", win.rebuild, "RIGHT", 8, 0)
	win.chat:SetScript("OnClick", function() Routes:Announce() end)
	win:Hide()
end

-- The zone's map art: the client's tiles for this map (nil when the API is
-- missing or the map has none), as { w, h, tw, th, cols, tiles }.
local function mapArt(m)
	local C = G("C_Map")
	if not (C and C.GetMapArtLayers and C.GetMapArtLayerTextures) then return nil end
	local layers = ME.Try(C.GetMapArtLayers, m)
	local L = type(layers) == "table" and layers[1]
	if type(L) ~= "table" then return nil end
	local w, h = ME.Plain(L.layerWidth), ME.Plain(L.layerHeight)
	local tw, th = ME.Plain(L.tileWidth), ME.Plain(L.tileHeight)
	if not (w and h and tw and th) or w <= 0 or h <= 0 or tw <= 0 or th <= 0 then return nil end
	local tiles = ME.Try(C.GetMapArtLayerTextures, m, 1)
	if type(tiles) ~= "table" or #tiles == 0 then return nil end
	return { w = w, h = h, tw = tw, th = th, cols = math.ceil(w / tw), tiles = tiles }
end

-- Sizes the map to the zone's shape and lays its art tiles out (once per zone).
local function layoutMap(z)
	if map.laidOut == z.map then return end
	map.laidOut = z.map
	local art = mapArt(z.map)
	local aspect = art and art.w / art.h or z.w / z.h
	local pad = art and 0 or 8
	local mw, mh = MAPW - 2 * pad, MAPH - 2 * pad
	if mw / mh > aspect then mw = mh * aspect else mh = mw / aspect end
	view.w, view.h = mw, mh
	map.canvas:SetSize(mw, mh)
	for _, t in ipairs(map.tiles) do t:Hide() end
	map.hasArt = art ~= nil
	if not art then return end
	local k = mw / art.w
	for i, file in ipairs(art.tiles) do
		local col, row = (i - 1) % art.cols, math.floor((i - 1) / art.cols)
		local x0, y0 = col * art.tw, row * art.th
		-- Tiles run past the map's edge: draw only the part inside it.
		local vw, vh = math.min(art.tw, art.w - x0), math.min(art.th, art.h - y0)
		if vw > 0 and vh > 0 then
			local t = map.tiles[i]
			if not t then
				t = map.canvas:CreateTexture(nil, "BACKGROUND", nil, 1)
				map.tiles[i] = t
			end
			t:SetTexture(file)
			t:SetTexCoord(0, vw / art.tw, 0, vh / art.th)
			t:SetSize(vw * k, vh * k)
			t:ClearAllPoints()
			t:SetPoint("TOPLEFT", map.canvas, "TOPLEFT", x0 * k, -y0 * k)
			t:SetVertexColor(0.8, 0.8, 0.8)
			t:Show()
		end
	end
end

-- Map coordinates (0-1) to a point on the window's map.
local function mapPoint(x, y)
	return x * view.w, -y * view.h
end

local function drawMap(p)
	for _, d in ipairs(dots) do d:Hide() end
	for _, l in ipairs(lines) do l:Hide() end
	for _, l in ipairs(shades) do l:Hide() end
	map.me:Hide()
	map.next:Hide()
	map.leg:Hide()
	if not (p and p.z) then
		for _, t in ipairs(map.tiles) do t:Hide() end
		map.laidOut = nil
		return
	end
	local z = p.z
	layoutMap(z)
	local inRoute = {}
	for _, s in ipairs(p.route or {}) do inRoute[s.x .. ":" .. s.y] = true end
	for i, s in ipairs(z.spots) do
		local d = dots[i]
		if not d then
			d = map.canvas:CreateTexture(nil, "ARTWORK", nil, 2)
			d:SetTexture(FX.WHITE)
			dots[i] = d
		end
		local best, bp
		for id, pr in pairs(s.probs) do if not bp or pr > bp then best, bp = id, pr end end
		local row = z.byId[best]
		local on = inRoute[s.x .. ":" .. s.y]
		d:SetSize(on and 7 or 3, on and 7 or 3)
		if row and row.r then d:SetVertexColor(row.r, row.g, row.b, on and 1 or 0.3) else d:SetVertexColor(0.6, 0.6, 0.6, 0.3) end
		d:ClearAllPoints()
		local mx, my = mapPoint(s.x, s.y)
		d:SetPoint("CENTER", map.canvas, "TOPLEFT", mx, my)
		d:Show()
	end
	local route = p.route or {}
	local n = #route
	for i = 1, (n >= 2) and n or 0 do
		local a, b = route[i], route[i % n + 1]
		local l, sh = lines[i], shades[i]
		if not l then
			-- A dark line under each so the loop reads on the map art.
			sh = map.canvas:CreateLine(nil, "ARTWORK", nil, 0)
			sh:SetThickness(5)
			sh:SetColorTexture(0, 0, 0, 0.55)
			shades[i] = sh
			l = map.canvas:CreateLine(nil, "ARTWORK", nil, 1)
			l:SetThickness(2.5)
			lines[i] = l
		end
		local ax, ay = mapPoint(a.x, a.y)
		local bx, by = mapPoint(b.x, b.y)
		for _, x in ipairs({ sh, l }) do
			x:SetStartPoint("TOPLEFT", map.canvas, ax, ay)
			x:SetEndPoint("TOPLEFT", map.canvas, bx, by)
		end
		l:SetColorTexture(1, 0.82, 0.25, 0.9)
		sh:Show()
		l:Show()
	end
	Routes:UpdateLiveMap()
end

-- You, your facing and the way to the next stop, on the window's map (10 a second).
function Routes:UpdateLiveMap()
	if not (win and win:IsShown()) then return end
	local p = self.plan
	local z = p and p.z
	if not z then return end
	local m, x, y = ME.HerbMap.Here()
	if m ~= z.map then map.me:Hide() map.leg:Hide() map.next:Hide() return end
	local mx, my = mapPoint(x, y)
	map.me:ClearAllPoints()
	map.me:SetPoint("CENTER", map.canvas, "TOPLEFT", mx, my)
	local facing = G("GetPlayerFacing") and ME.Plain(GetPlayerFacing())
	map.me:SetRotation(facing or 0)
	map.me:Show()
	if follow and follow.map == z.map then
		local s = follow.route[follow.idx]
		local sx, sy = mapPoint(s.x, s.y)
		map.next:ClearAllPoints()
		map.next:SetPoint("CENTER", map.canvas, "TOPLEFT", sx, sy)
		map.next:Show()
		map.leg:SetStartPoint("TOPLEFT", map.canvas, mx, my)
		map.leg:SetEndPoint("TOPLEFT", map.canvas, sx, sy)
		map.leg:Show()
	else
		map.next:Hide()
		map.leg:Hide()
	end
end

function Routes:Refresh()
	if not (win and win:IsShown()) then return end
	local p = self.plan or {}
	local z = p.z
	local zone = (G("GetZoneText") and GetZoneText()) or ""
	if ME.issecret(zone) then zone = "" end
	win.w.subtitle:SetText(z and ("%s  -  %d spots known (%d yours, %d GatherMate2)"):format(zone, #z.spots, z.mine, z.gm) or zone)
	drawMap(p)
	map.empty:SetText("")
	local skill = ME.Herbs:Skill()
	if p.none then
		map.empty:SetText(p.none)
	elseif not z then
		map.empty:SetText(p.busy and "Working out the best route..." or "")
	elseif #z.spots == 0 then
		map.empty:SetText("No herb spots known in this zone yet.\nPick herbs here and they are saved, or install GatherMate2 with GatherMate2_Data for the whole map.")
	end
	if not skill then
		win.summary:SetText("Learn Herbalism to gather these.")
	elseif p.busy then
		win.summary:SetText("Working out the best route...")
	elseif p.route and #p.route > 0 then
		win.summary:SetText(("%s: %d stops, %.1f km, %s  -  about %s"):format((db().loopMinutes or 15) > 0 and "Best area loop" or "Best loop",
			#p.route, p.L / 1094, minutes(p.T), perHour(p.gph)))
	elseif z and #z.spots > 0 then
		win.summary:SetText("No herb here you can pick and sell yet.")
	else
		win.summary:SetText("")
	end
	if z then
		local f, ownF = self:Active(z.map)
		local speed, how = self:Speed()
		local src = #ME.Value:Sources() > 0 and table.concat(ME.Value:Sources(), "/") .. " prices" or "vendor prices only (install TSM or Auctionator for auction prices)"
		local loop = (db().loopMinutes or 15) > 0 and ("the best %d-min area"):format(db().loopMinutes) or "the whole zone"
		win.note:SetText(("Loop: %s (options). Estimate: %s; %d%% of spots up (%s); %.0f yd/s %s; %ds a pick."):format(loop, src, f * 100 + 0.5,
			ownF and "from your runs" or "assumed until you run it", speed, how, db().pickSeconds or 4))
	else
		win.note:SetText("")
	end
	local list = z and z.herbs or {}
	local skip = (p.map and db().skip[p.map]) or {}
	for i = 1, math.max(#rows, #list) do
		local row = list[i]
		local r = rows[i] or (row and buildRow(i))
		if r then
			if row and i <= 8 then
				r.id, r.row = row.id, row
				r.icon:SetTexture(row.icon or "Interface\\Icons\\INV_Misc_Flower_02")
				r.icon:SetDesaturated(not row.canPick)
				r.name:SetText(row.name)
				if row.r then r.name:SetTextColor(row.r, row.g, row.b) end
				r.info:SetText(("%s each  x%.1f  -  %d spots"):format(money(row.cash), row.yield, row.spots + 0.5))
				local included = self:Included(z, row)
				r.check:SetTexture(included and "Interface\\Buttons\\UI-CheckBox-Check" or "Interface\\Buttons\\UI-CheckBox-Up")
				r.check:SetAlpha(row.canPick and 1 or 0.3)
				if not row.canPick then
					r.gph:SetText(("needs %d"):format(row.req))
					r.gph:SetTextColor(0.6, 0.6, 0.6)
					r.sub:SetText("")
				else
					r.gph:SetText(perHour(row.gph))
					r.gph:SetTextColor(1, 0.82, 0.25)
					r.sub:SetText(money(row.perPick) .. " a pick")
				end
				r:Show()
			else
				r:Hide()
			end
		end
	end
	win.start:SetText(follow and "Stop route" or "Start route")
	win.start:SetEnabled(follow ~= nil or (p.route ~= nil and #p.route > 0))
	local listH = math.min(8, #list) * ROW
	win:SetHeight(50 + MAPH + 8 + 16 + 30 + 18 + listH + 52)
end

function Routes:Announce()
	local best = self:Best(3)
	if #best == 0 then ME:Print("No herb here you can pick with a known price and spots yet.") return end
	local parts = {}
	for i, row in ipairs(best) do parts[#parts + 1] = ("%d. %s (~%s, %s a pick)"):format(i, row.name, perHour(row.gph), money(row.perPick)) end
	ME:Print("Most profitable herbs here: " .. table.concat(parts, "  "))
	local p = self.plan
	if p and p.route and #p.route > 0 then
		ME:Print(("Best mixed loop: %d stops, about %s."):format(#p.route, perHour(p.gph)))
	end
end

function Routes:Toggle()
	if not win then build() end
	if win:IsShown() then win:Hide() return end
	win:Show()
	local m = ME.HerbMap.Here()
	if not self.plan or self.plan.map ~= m or not self.plan.z then self:Plan(m) else self:Refresh() end
end

---------------------------------------------------------------------------
-- Route bar (while following) and the world map line
---------------------------------------------------------------------------
local hud
function Routes:RefreshHUD()
	self:RefreshArrow()
	if not follow or not db().hud then if hud then hud:Hide() end return end
	if not hud then
		hud = CreateFrame("Button", "MageEverythingRouteBar", UIParent)
		hud:SetSize(260, 40)
		ME:MakeMovable(hud, "routebar", "Herb route", "TOP", 0, -140)
		FX.Glass(hud, 0.35, 0.8, 0.45, { tint = 40 })
		hud.title = fs(hud, 12, 0.5, 1, 0.55)
		hud.title:SetPoint("TOPLEFT", 8, -6)
		hud.title:SetPoint("RIGHT", -8, 0)
		hud.sub = fs(hud, 10, 0.8, 0.8, 0.8)
		hud.sub:SetPoint("BOTTOMLEFT", 8, 6)
		hud.sub:SetPoint("RIGHT", -8, 0)
		hud:SetScript("OnClick", function() Routes:Toggle() end)
	end
	local s = follow.route[follow.idx]
	local m = ME.HerbMap.Here()
	if m ~= follow.map then
		hud.title:SetText("Herb route paused: back to the zone to go on")
	else
		hud.title:SetText(("Stop %d/%d: %s  -  %d yd"):format(follow.idx, #follow.route, stopName(s), (follow.dist or 0) + 0.5))
	end
	local mins = math.max(1 / 60, (GetTime() - follow.started) / 60)
	hud.sub:SetText(("Loop %d  -  %d picked  -  %s (%s/h)"):format(follow.loops + 1, follow.found, money(follow.earned), money(follow.earned / mins * 60)))
	hud:Show()
end

---------------------------------------------------------------------------
-- Guide arrow: points at the next stop, turning as you turn
---------------------------------------------------------------------------
local arrow
-- The arrow drawn with lines (shaft and head, pointing up, from its centre),
-- so it stays sharp at any size.
local SHAPE = { { 0, 24, 0, -20 }, { 0, 24, -15, 7 }, { 0, 24, 15, 7 } }

local function buildArrow()
	arrow = CreateFrame("Button", "MageEverythingRouteArrow", UIParent)
	arrow:SetSize(170, 108)
	ME:MakeMovable(arrow, "routearrow", "Herb route arrow", "TOP", 0, -260)
	arrow:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	arrow.pad = CreateFrame("Frame", nil, arrow)
	arrow.pad:SetSize(64, 64)
	arrow.pad:SetPoint("TOP", 0, -2)
	arrow.back, arrow.front = {}, {}
	for i = 1, #SHAPE do
		local b = arrow.pad:CreateLine(nil, "ARTWORK")
		b:SetThickness(10)
		b:SetColorTexture(0, 0, 0, 0.65)
		arrow.back[i] = b
		local f = arrow.pad:CreateLine(nil, "OVERLAY")
		f:SetThickness(5)
		arrow.front[i] = f
	end
	arrow.dist = fs(arrow, 15, 1, 1, 1)
	arrow.dist:SetPoint("TOP", arrow.pad, "BOTTOM", 0, -2)
	arrow.dist:SetWidth(170)
	arrow.dist:SetJustifyH("CENTER")
	arrow.what = fs(arrow, 10, 0.85, 0.85, 0.85)
	arrow.what:SetPoint("TOP", arrow.dist, "BOTTOM", 0, -2)
	arrow.what:SetWidth(170)
	arrow.what:SetJustifyH("CENTER")
	arrow:SetScript("OnClick", function(_, button)
		if button == "RightButton" then Routes:Stop() else Routes:Skip() end
	end)
	arrow:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("Herb route arrow")
		GameTooltip:AddLine("Points straight at the next stop; it moves on when you get there or pick the herb.", 1, 1, 1, true)
		GameTooltip:AddLine("Click: skip this stop.  Right-click: stop the route.", 0.5, 1, 0.55, true)
		GameTooltip:Show()
	end)
	arrow:SetScript("OnLeave", function() GameTooltip:Hide() end)
	arrow:SetScript("OnUpdate", function() Routes:UpdateArrow() end)
end

-- Green when you are heading at the stop, yellow when it is to the side,
-- red when it is behind you.
local function arrowColour(off)
	if off < 0.5 then return 0.35 + 1.3 * off, 1, 0.4 - 0.4 * off end
	return 1, 1 - 1.2 * (off - 0.5), 0.2
end

function Routes:UpdateArrow()
	if not (arrow and arrow:IsShown() and follow) then return end
	local s = follow.route[follow.idx]
	local d, x, y = yardsTo(s)
	if not d then
		for i = 1, #SHAPE do arrow.back[i]:Hide() arrow.front[i]:Hide() end
		arrow.dist:SetText("Paused")
		arrow.what:SetText("Back to the route's zone to go on")
		return
	end
	local east, north = (s.x - x) * follow.w, -(s.y - y) * follow.h
	-- Bearing to the stop, counter-clockwise from north (as GetPlayerFacing).
	local bearing = math.atan2(-east, north)
	local facing = G("GetPlayerFacing") and ME.Plain(GetPlayerFacing())
	local rel = bearing - (facing or 0)
	local r, g, b = 0.75, 0.75, 0.75 -- no facing (some places hide it): the arrow is north-up, grey
	if facing then
		local off = math.abs((rel + math.pi) % (2 * math.pi) - math.pi) / math.pi
		r, g, b = arrowColour(off)
	end
	local c, sn = math.cos(rel), math.sin(rel)
	for i, seg in ipairs(SHAPE) do
		local x1, y1 = seg[1] * c - seg[2] * sn, seg[1] * sn + seg[2] * c
		local x2, y2 = seg[3] * c - seg[4] * sn, seg[3] * sn + seg[4] * c
		local bk, fr = arrow.back[i], arrow.front[i]
		bk:SetStartPoint("CENTER", arrow.pad, x1, y1)
		bk:SetEndPoint("CENTER", arrow.pad, x2, y2)
		fr:SetStartPoint("CENTER", arrow.pad, x1, y1)
		fr:SetEndPoint("CENTER", arrow.pad, x2, y2)
		bk:Show()
		fr:Show()
		arrow.front[i]:SetColorTexture(r, g, b, 1)
	end
	local speed = self:Speed()
	arrow.dist:SetText(d <= REACH and "Here" or ("%d yd  -  %s"):format(d + 0.5, minutes(d / speed)))
	arrow.dist:SetTextColor(r, g, b)
	arrow.what:SetText(("Stop %d/%d: %s"):format(follow.idx, #follow.route, stopName(s)))
end

function Routes:RefreshArrow()
	if not follow or not db().arrow then if arrow then arrow:Hide() end return end
	if not arrow then buildArrow() end
	arrow:Show()
	self:UpdateArrow()
end

---------------------------------------------------------------------------
-- The loop on the minimap, live
---------------------------------------------------------------------------
local mini
local miniLines = {}

-- Part of the segment a-b (pixels from the minimap's centre) inside its
-- round (radius R) or square (half-side R) face; nil when none of it is.
local function clipSegment(ax, ay, bx, by, R, square)
	local dx, dy = bx - ax, by - ay
	local t0, t1 = 0, 1
	if square then
		local function edge(p, q)
			if not t0 then return end
			if p == 0 then
				if q < 0 then t0 = nil end
				return
			end
			local r = q / p
			if p < 0 then
				if r > t1 then t0 = nil elseif r > t0 then t0 = r end
			else
				if r < t0 then t0 = nil elseif r < t1 then t1 = r end
			end
		end
		edge(-dx, ax + R) edge(dx, R - ax) edge(-dy, ay + R) edge(dy, R - ay)
		if not t0 or t0 >= t1 then return nil end
	else
		local a = dx * dx + dy * dy
		if a < 1e-6 then return nil end
		local b = 2 * (ax * dx + ay * dy)
		local c = ax * ax + ay * ay - R * R
		local disc = b * b - 4 * a * c
		if disc <= 0 then return nil end
		local sq = math.sqrt(disc)
		t0, t1 = math.max(0, (-b - sq) / (2 * a)), math.min(1, (-b + sq) / (2 * a))
		if t0 >= t1 then return nil end
	end
	return ax + t0 * dx, ay + t0 * dy, ax + t1 * dx, ay + t1 * dy
end

local function miniLine(i)
	local l = miniLines[i]
	if not l then
		l = mini:CreateLine(nil, "OVERLAY")
		miniLines[i] = l
	end
	return l
end

-- While a route is followed, or the window is open: the loop, the stop
-- you are heading to (on the rim when it is off the minimap) and a line to it.
function Routes:RefreshMinimap()
	local mm = G("Minimap")
	local p = self.plan
	local route = follow and follow.route or (win and win:IsShown() and p and p.route) or nil
	local rmap = follow and follow.map or (p and p.map)
	local m, px, py
	local show = db().minimap and type(mm) == "table" and route and #route >= 2 and mm:IsVisible()
	if show then
		m, px, py = ME.HerbMap.Here()
		show = m ~= nil and m == rmap
	end
	if not show then
		if mini then mini:Hide() end
		return
	end
	if not mini then
		mini = CreateFrame("Frame", nil, mm)
		mini:SetAllPoints(mm)
		mini.next = mini:CreateTexture(nil, "OVERLAY", nil, 2)
		mini.next:SetSize(14, 14)
		FX.SetAtlasOr(mini.next, "plunderstorm-waypoint-ring", FX.WHITE)
		mini.next:SetVertexColor(0.45, 1, 0.55, 1)
	end
	mini:SetFrameLevel((mm:GetFrameLevel() or 1) + 6)
	mini:Show()
	local radius, half, facing, square = ME.HerbMap.MinimapView(mm)
	local w, h = ME.HerbMap.MapSize(m)
	local k = half / radius
	local cf, sf = 1, 0
	if facing then cf, sf = math.cos(facing), math.sin(facing) end
	local function proj(s)
		local e, n = (s.x - px) * w, -(s.y - py) * h
		return (e * cf + n * sf) * k, (-e * sf + n * cf) * k
	end
	local R = half * (square and 0.97 or 0.93)
	local used, n = 0, #route
	local nextIdx = follow and follow.idx
	for i = 1, n do
		local ax, ay = proj(route[i])
		local bx, by = proj(route[i % n + 1])
		local x1, y1, x2, y2 = clipSegment(ax, ay, bx, by, R, square)
		if x1 then
			used = used + 1
			local l = miniLine(used)
			l:SetThickness(2.5)
			-- The leg into the stop you are heading to stands out.
			if nextIdx and i % n + 1 == nextIdx then l:SetColorTexture(0.45, 1, 0.55, 0.95) else l:SetColorTexture(1, 0.82, 0.25, 0.7) end
			l:SetStartPoint("CENTER", mini, x1, y1)
			l:SetEndPoint("CENTER", mini, x2, y2)
			l:Show()
		end
	end
	if follow then
		local sx, sy = proj(route[follow.idx])
		-- A line from you to the stop.
		local x1, y1, x2, y2 = clipSegment(0, 0, sx, sy, R, square)
		if x1 then
			used = used + 1
			local l = miniLine(used)
			l:SetThickness(2)
			l:SetColorTexture(1, 1, 1, 0.85)
			l:SetStartPoint("CENTER", mini, x1, y1)
			l:SetEndPoint("CENTER", mini, x2, y2)
			l:Show()
		end
		local far = square and math.max(math.abs(sx), math.abs(sy)) or math.sqrt(sx * sx + sy * sy)
		if far > R then sx, sy = sx * R / far, sy * R / far end
		mini.next:ClearAllPoints()
		mini.next:SetPoint("CENTER", mini, "CENTER", sx, sy)
		mini.next:Show()
	else
		mini.next:Hide()
	end
	for i = used + 1, #miniLines do miniLines[i]:Hide() end
end

-- 10 times a second: the minimap and the window's map follow you.
local function liveTick()
	Routes:RefreshMinimap()
	Routes:UpdateLiveMap()
end

local worldLines = {}
function Routes:RefreshWorld()
	for _, l in ipairs(worldLines) do l:Hide() end
	local p = self.plan
	if not (p and p.route and #p.route >= 2) or not db().worldLine then return end
	local wm = G("WorldMapFrame")
	if type(wm) ~= "table" or not wm.GetCanvas or not wm:IsShown() then return end
	local ok, canvas = pcall(wm.GetCanvas, wm)
	local ok2, m = pcall(wm.GetMapID, wm)
	if not (ok and ok2 and canvas and m == p.map) then return end
	local cw, ch = canvas:GetWidth(), canvas:GetHeight()
	local n = #p.route
	for i = 1, n do
		local a, b = p.route[i], p.route[i % n + 1]
		local l = worldLines[i]
		if not l then
			l = canvas:CreateLine(nil, "OVERLAY")
			worldLines[i] = l
		end
		l:SetThickness(3)
		l:SetColorTexture(1, 0.82, 0.25, 0.8)
		l:SetStartPoint("TOPLEFT", canvas, a.x * cw, -a.y * ch)
		l:SetEndPoint("TOPLEFT", canvas, b.x * cw, -b.y * ch)
		l:Show()
	end
end

local builtWith
function Routes:ApplySettings()
	self:RefreshHUD()
	self:RefreshMinimap()
	-- A new loop length or cheap-herb limit: work the route out again.
	local key = (db().loopMinutes or 15) .. ":" .. (db().cheapPercent or 25)
	if builtWith and builtWith ~= key then
		if win and win:IsShown() then self:Plan() elseif self.plan and not follow then self.plan = nil end
	end
	builtWith = key
	self:RefreshWorld()
end

function Routes:OnLogin()
	local d = db()
	builtWith = (d.loopMinutes or 15) .. ":" .. (d.cheapPercent or 25)
	d.skip = d.skip or {}
	d.take = d.take or {}
	ME:Listen("HERB_LOOTED", onHerb)
	C_Timer.NewTicker(0.25, followTick)
	C_Timer.NewTicker(0.1, liveTick)
	ME:On("ZONE_CHANGED_NEW_AREA", function()
		if win and win:IsShown() then C_Timer.After(1, function() Routes:Plan() end) end
	end)
	local wm = G("WorldMapFrame")
	if type(wm) == "table" then
		pcall(function()
			wm:HookScript("OnShow", function() Routes:RefreshWorld() end)
			if wm.OnMapChanged then hooksecurefunc(wm, "OnMapChanged", function() Routes:RefreshWorld() end) end
		end)
	end
end
