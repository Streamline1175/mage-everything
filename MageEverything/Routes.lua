-- MageEverything: which herbs pay best in this zone, and a farming route.
--
-- /mage routes opens a window for the zone you are in:
--   * the herbs that grow here (from the spots you have picked yourself and
--     GatherMate2's database), most profitable first: auction price after
--     the cut and how often it sells (TSM or Auctionator), herbs per pick,
--     how many spots are known, and an estimated gold per hour on its own;
--   * the best loop through those spots: a nearest-neighbour tour,
--     straightened with 2-opt, then trimmed of spots that cost more time
--     than they pay, drawn on a small map of the zone (and on the world map);
--   * Start: the arrow (TomTom, Polestar or the game's map pin) leads you
--     from stop to stop; a small bar shows the next stop and live gold/hour.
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

-- Best loop through the spots of these herbs (set: id -> true). Runs
-- inside a coroutine (yields now and then). Returns route, numbers.
function Routes:Build(z, set, nearX, nearY)
	local spots = {}
	for _, s in ipairs(z.spots) do
		local ev, pp = spotValue(z, s, set)
		if ev > 0 then
			spots[#spots + 1] = { x = s.x, y = s.y, px = s.px, py = s.py, probs = s.probs, ev = ev, pp = pp }
		end
	end
	if #spots == 0 then return {}, 0, 0, 0, 0 end
	local start = 1
	if nearX then
		local here, bestD = { px = nearX * z.w, py = nearY * z.h }, math.huge
		for i, s in ipairs(spots) do
			local d = dist(here, s)
			if d < bestD then start, bestD = i, d end
		end
	end
	local route = twoOpt(nearestNeighbour(spots, start))
	route = twoOpt(self:Prune(z, route))
	local L, T, copper, gph = self:Measure(z, route)
	return route, L, T, copper, gph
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
				local _, _, _, _, gph = self:Build(z, { [row.id] = true }, px, py)
				row.gph = gph
			end
		end
		table.sort(z.herbs, function(a, b)
			if a.canPick ~= b.canPick then return a.canPick end
			if (a.gph or 0) ~= (b.gph or 0) then return (a.gph or 0) > (b.gph or 0) end
			return a.perPick > b.perPick
		end)
		-- The mix: every herb you can pick and that sells, unless unticked.
		local skip = db().skip[map] or {}
		local set = {}
		for _, row in ipairs(z.herbs) do
			if row.canPick and row.perPick > 0 and not skip[row.id] then set[row.id] = true end
		end
		plan.set = set
		plan.route, plan.L, plan.T, plan.copper, plan.gph = self:Build(z, set, px, py)
		plan.busy = false
		self:Refresh()
		self:RefreshWorld()
	end)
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
	local s = follow.route[i]
	local ok = ME.Providers:Waypoint(follow.map, s.x, s.y, ("Route %d/%d: %s"):format(i, #follow.route, stopName(s)))
	follow.arrow = ok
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
	ME:Print(("Herb route started: %d stops, about %s a loop. The arrow leads to each stop."):format(#p.route, minutes(p.T)))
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
	if d <= REACH then
		follow.passed = follow.passed + 1
		local c = calib()
		c[map] = c[map] or { passed = 0, found = 0 }
		c[map].passed = c[map].passed + 1
		follow.idx = follow.idx % #follow.route + 1
		if follow.idx == 1 then follow.loops = follow.loops + 1 end
		pointAt(follow.idx)
	end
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
	end
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local win, map, rows = nil, nil, {}
local W, MAPW, MAPH, ROW = 420, 396, 230, 30
local dots, lines = {}, {}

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
		if not (p and p.map and self.id) then return end
		local skip = db().skip
		skip[p.map] = skip[p.map] or {}
		skip[p.map][self.id] = not skip[p.map][self.id] or nil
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

	-- Zone map with the spots and the loop.
	map = CreateFrame("Frame", nil, win)
	map:SetSize(MAPW, MAPH)
	map:SetPoint("TOP", win, "TOP", 0, -50)
	local bg = map:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.05, 0.08, 0.06, 0.85)
	FX.Border(map, 1, 0.35, 0.8, 0.45, 0.3)
	map.me = map:CreateTexture(nil, "OVERLAY", nil, 2)
	map.me:SetSize(9, 9)
	map.me:SetTexture(FX.WHITE)
	map.me:SetVertexColor(1, 1, 1)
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

-- Map coordinates (0-1) to a point on the small map, keeping the zone's shape.
local function mapPoint(z, x, y)
	local aspect = z.w / z.h
	local mw, mh = MAPW - 16, MAPH - 16
	if mw / mh > aspect then mw = mh * aspect else mh = mw / aspect end
	local ox, oy = (MAPW - mw) / 2, (MAPH - mh) / 2
	return ox + x * mw, -(oy + y * mh)
end

local function drawMap(p)
	for _, d in ipairs(dots) do d:Hide() end
	for _, l in ipairs(lines) do l:Hide() end
	map.me:Hide()
	if not (p and p.z) then return end
	local z = p.z
	local inRoute = {}
	for _, s in ipairs(p.route or {}) do inRoute[s.x .. ":" .. s.y] = true end
	for i, s in ipairs(z.spots) do
		local d = dots[i]
		if not d then
			d = map:CreateTexture(nil, "ARTWORK")
			d:SetTexture(FX.WHITE)
			dots[i] = d
		end
		local best, bp
		for id, pr in pairs(s.probs) do if not bp or pr > bp then best, bp = id, pr end end
		local row = z.byId[best]
		local on = inRoute[s.x .. ":" .. s.y]
		d:SetSize(on and 6 or 4, on and 6 or 4)
		if row and row.r then d:SetVertexColor(row.r, row.g, row.b, on and 1 or 0.35) else d:SetVertexColor(0.5, 0.5, 0.5, 0.35) end
		d:ClearAllPoints()
		local mx, my = mapPoint(z, s.x, s.y)
		d:SetPoint("CENTER", map, "TOPLEFT", mx, my)
		d:Show()
	end
	local route = p.route or {}
	local n = #route
	for i = 1, (n >= 2) and n or 0 do
		local a, b = route[i], route[i % n + 1]
		local l = lines[i]
		if not l then
			l = map:CreateLine(nil, "ARTWORK", nil, -1)
			l:SetThickness(2)
			lines[i] = l
		end
		local ax, ay = mapPoint(z, a.x, a.y)
		local bx, by = mapPoint(z, b.x, b.y)
		l:SetStartPoint("TOPLEFT", map, ax, ay)
		l:SetEndPoint("TOPLEFT", map, bx, by)
		l:SetColorTexture(1, 0.82, 0.25, 0.75)
		l:Show()
	end
	local m, x, y = ME.HerbMap.Here()
	if m == z.map then
		local mx, my = mapPoint(z, x, y)
		map.me:ClearAllPoints()
		map.me:SetPoint("CENTER", map, "TOPLEFT", mx, my)
		map.me:Show()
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
		win.summary:SetText(("Best loop: %d stops, %.1f km, %s  -  about %s"):format(#p.route, p.L / 1094, minutes(p.T), perHour(p.gph)))
	elseif z and #z.spots > 0 then
		win.summary:SetText("No herb here you can pick and sell yet.")
	else
		win.summary:SetText("")
	end
	if z then
		local f, ownF = self:Active(z.map)
		local speed, how = self:Speed()
		local src = #ME.Value:Sources() > 0 and table.concat(ME.Value:Sources(), "/") .. " prices" or "vendor prices only (install TSM or Auctionator for auction prices)"
		win.note:SetText(("Estimate: %s; %d%% of spots up (%s); %.0f yd/s %s; %ds a pick."):format(src, f * 100 + 0.5,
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
				local included = row.canPick and row.perPick > 0 and not skip[row.id]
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

function Routes:ApplySettings()
	self:RefreshHUD()
	self:RefreshWorld()
end

function Routes:OnLogin()
	local d = db()
	d.skip = d.skip or {}
	ME:Listen("HERB_LOOTED", onHerb)
	C_Timer.NewTicker(0.5, followTick)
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
