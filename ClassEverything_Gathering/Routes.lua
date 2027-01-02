-- ClassEverything: which herbs pay best in this zone, and a farming route.
--
-- /ce routes opens a window for the zone you are in:
--   * the herbs that grow here (from the spots you have picked yourself and
--     GatherMate2's database), most profitable first: auction price after
--     the cut and how often it sells (TSM or Auctionator), herbs per pick,
--     how many spots are known, and an estimated gold per hour on its own;
--   * the best loop: in the best area of the zone for a loop of about
--     routes.loopMinutes (areas grown from dense, valuable spots; 0 = the
--     whole zone), a nearest-neighbour tour straightened with 2-opt, then
--     trimmed of spots that cost more time than they pay (and of hotspots a
--     long empty ride away: routes.emptyRide), drawn on the
--     zone's own map art (and on the world map); cheap herbs are left out;
--   * Start: a guide arrow points at the next stop and moves on by itself
--     when you reach it or pick it (click it to skip a stop); the loop and
--     the way to the next stop are drawn live on the minimap and on the
--     window's map; a small bar shows the next stop and live gold/hour.
--     TomTom or Polestar can lead instead (an option).
--
-- The legs follow the ground where it is known (Terrain.lua): Polestar's
-- walking maps when Polestar is installed, round cliffs, drops and hills;
-- and round the drops and stuck places you have run into on a route.
--
-- Gold per hour is an estimate: it assumes a share of the spots has a herb
-- up when you pass (35% until your own runs say otherwise), a few seconds
-- per pick, and that a spot needs about 5 minutes to grow back (or what
-- live detection has seen in the zone).
--
-- Also: skill-up mode (rates by Herbalism skill points an hour), your own
-- loop saved per zone and edited by hand, a nudge when Find Herbs is off
-- (a button you click casts it; tracking is never changed for you), and a
-- history of your runs against the estimate.
local ME = ClassEverything
local Routes = ME:NewModule("Routes")
local FX = ME.FX

local function db() return ME.db.routes end
local function G(name) return rawget(_G, name) end

---------------------------------------------------------------------------
-- What the routes gather: herbs, ore or both (routes.kind). Ore only once
-- Mining is learned; herbs when nothing else is (as before).
---------------------------------------------------------------------------
local KINDS = { herb = { herb = true }, ore = { ore = true }, both = { herb = true, ore = true } }
function Routes:Mode()
	local h, o = ME.Gather.Learned("herb"), ME.Gather.Learned("ore")
	if o and not h then return "ore" end
	if not o then return "herb" end
	local k = db().kind
	return (k == "ore" or k == "both") and k or "herb"
end
local function mode() return Routes:Mode() end
function Routes:Kinds(m) return KINDS[m or mode()] end
-- Whether you can choose: both professions learned.
function Routes:CanChoose() return ME.Gather.Learned("herb") and ME.Gather.Learned("ore") end
local WORDS = {
	noun = { herb = "herb", ore = "vein", both = "node" },
	label = { herb = "Herb", ore = "Mining", both = "Gathering" },
	prof = { herb = "Herbalism", ore = "Mining", both = "Herbalism and Mining" },
	saved = { herb = "savedLoops", ore = "savedLoopsOre", both = "savedLoopsBoth" },
}
local function noun(m) return WORDS.noun[m or mode()] end
local function label(m) return WORDS.label[m or mode()] end
Routes.Noun, Routes.Label = noun, label
-- Skill points across the mode's professions (the gain on a run).
function Routes:SkillSum(m)
	local k = KINDS[m or mode()]
	local s, any = 0, false
	if k.herb then local v = ME.Herbs:Skill() if v then s, any = s + v, true end end
	if k.ore then local v = ME.Mining:Skill() if v then s, any = s + v, true end end
	return any and s or nil
end
-- Your share of spots up is learned per zone and per kind (veins regrow
-- slower and are more often taken).
local function calKey(map, m)
	m = m or mode()
	if m == "herb" or not map then return map end
	return m .. ":" .. map
end

local DEFAULT_YIELD = 4       -- herbs a pick until you have picked a herb 5 times (doubled on 17 December 2026)
local DEFAULT_ACTIVE = 0.35   -- share of spots with a herb up when you pass
-- A stop counts as passed this close (routes.passYards): herbs show on the
-- minimap from well off, so there is no need to walk onto each spot.
local function reach() return math.max(10, tonumber(db().passYards) or 100) end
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

-- What a pick gives before it is known from your own: a Black Lotus is one,
-- Mount Hyjal's own herbs about two (herbs that are scarce or belong to one
-- zone were not doubled), a vein about two ore.
Routes.ZONE_HERB = { [248821] = true, [248823] = true }
function Routes.FirstYield(id)
	if Routes.RARE[id] then return 1 end
	return (ME.Gather.KindOf(id) == "ore" or Routes.ZONE_HERB[id]) and 2 or DEFAULT_YIELD
end
-- Herbs per pick of this herb (yours after 5 picks), and whether it is yours.
function Routes:Yield(id)
	local s = stats()[id]
	if s and s.picks >= 5 then return s.qty / s.picks, true end
	return Routes.FirstYield(id), false
end

-- Share of spots on this map with a herb up when you pass, and whether it
-- comes from your own runs (after 15 stops passed).
function Routes:Active(map)
	local c = map and calib()[calKey(map)]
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
	local kind = self:Mode()
	local skills = { herb = (ME.Herbs:Skill()), ore = (ME.Mining:Skill()) }
	local skill = kind == "ore" and skills.ore or skills.herb
	-- Skill-up mode (routes.skillUp): herbs, loops and zones are rated by
	-- skill points an hour instead of gold.
	local z = { map = map, w = w, h = h, spots = {}, herbs = {}, byId = {}, skill = skill, skills = skills, kind = kind, mine = 0, gm = 0, skillUp = db().skillUp == true }
	-- Elite camps and mobs well above you (QuestieDB and elites you have seen).
	z.level = ME.Plain(UnitLevel("player")) or 1
	self:DangerIndex()
	z.grid = self:DangerGrid(map, z.level)
	for _, n in ipairs(HM:GatherNodes(map, KINDS[kind])) do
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
					local name, req, icon, r, g, b = ME.Gather.NodeInfo(id)
					row = { id = id, name = name or ("Item " .. id), req = req or 0, icon = icon, r = r, g = g, b = b, spots = 0, kind = ME.Gather.KindOf(id) or "herb" }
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
		local ks = skills[row.kind]
		row.points, row.colour = ME.Gather.PointsPerPick(row.id, ks)
		-- What comes along: a vein's stones and gems, a herb's finds and, now
		-- and then, a Black Lotus.
		row.extra = (row.kind == "ore" and ME.Mining or ME.Herbs).ExtraValue(row.id, function(i) return (self:Price(i)) end)
		row.goldPick = row.cash * row.yield + row.extra
		row.perPick = z.skillUp and row.points or row.goldPick
		row.canPick = ks ~= nil and ks >= row.req
		row.share, row.shareOwn = Routes.UpShare(row.id, map)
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
			local share = row.share or 1
			ev = ev + p * share * row.perPick
			pp = pp + p * share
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
local function tick(cost)
	ops = ops + (cost or 1)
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

-- Seconds a spot takes to grow back here: the zone's learned regrowth
-- (LiveNodes, from spots seen picked and up again), else the setting.
local function regrowSecs(map)
	local L = ME.LiveNodes
	if L and L.Regrow then return (L:Regrow(map)) end
	return (tonumber(db().respawnMinutes) or 5) * 60
end
Routes.RegrowSecs = regrowSecs

-- Seconds, copper and gold/hour of a loop from its length (yards), the sum
-- of its spots' values (ev) and of their pick chances (pp). In skill-up
-- mode the values are skill points, so "gold/hour" is points an hour.
function Routes:Numbers(map, L, ev, pp)
	local T, grown, f = self:LoopTime(map, L, pp)
	local copper = f * grown * ev
	return T, copper, T > 0 and copper / T * 3600 or 0
end
-- Seconds a loop takes, how much of it has grown back by the next time
-- round (1: everything), and the share of spots up.
-- A spot gives one herb a regrowth at most, so a loop quicker than that
-- finds fewer up; and a tiny one has you waiting for them: it takes 15% of
-- the regrowth at least (one spot by itself is not a gold mine).
function Routes:LoopTime(map, L, pp)
	local f = self:Active(map)
	local walk, picks = L / (self:Speed()), f * pp * (db().pickSeconds or 4)
	local T, respawn = walk + picks, regrowSecs(map)
	if T >= respawn then return T, 1, f end
	T = math.max(walk / (1 - picks / respawn), respawn * 0.15)
	return T, T / respawn, f
end

local function sums(route)
	local ev, pp = 0, 0
	for _, s in ipairs(route) do ev, pp = ev + s.ev, pp + s.pp end
	return ev, pp
end

-- Yards a loop saves by passing each stop at reach() instead of walking
-- onto it: the corner cut at a turn of angle th is 2R(1 - sin(th/2)), less
-- the times the herb is up there (then you go in to pick it).
local function cornerSavings(z, route)
	local n = #route
	if n < 3 then return 0 end
	local R = reach()
	local f = Routes:Active(z.map)
	local save = 0
	for i = 1, n do
		local a, s, b = route[(i - 2) % n + 1], route[i], route[i % n + 1]
		local la, lb = dist(a, s), dist(s, b)
		local r = math.min(R, la / 2, lb / 2)
		if r > 1 then
			local ux, uy = (a.px - s.px) / la, (a.py - s.py) / la
			local vx, vy = (b.px - s.px) / lb, (b.py - s.py) / lb
			local cos = math.max(-1, math.min(1, ux * vx + uy * vy))
			local cut = 2 * r * (1 - math.sin(math.acos(cos) / 2))
			local up = s.via and 0 or math.min(1, f * (s.pp or 0))
			save = save + cut * (1 - up)
		end
	end
	return save
end
Routes.CornerSavings = cornerSavings

-- Loop numbers for a route: length (yards, as walked), seconds, copper per
-- loop, gold/hour.
function Routes:Measure(z, route, L)
	if #route == 0 then return 0, 0, 0, 0 end
	L = L or loopLength(route)
	L = math.max(L * 0.5, L - cornerSavings(z, route))
	local T, copper, gph = self:Numbers(z.map, L, sums(route))
	return L, T, copper, gph
end

-- Empty rides: a stretch of the loop with no spot on it, longer than
-- routes.emptyRide yards. Every yard past that counts GAP.WEIGHT times more
-- when loops are built and compared (never in the numbers shown), so a loop
-- that stays among its spots beats one that rides from hotspot to hotspot
-- for about the same gold. The richest areas get a loop that does not mind
-- them as well ("wide"); it comes first only when the best loop without long
-- rides brings less than GAP.KEEP of its gold.
local GAP = { WEIGHT = 2, FILL = 60, KEEP = 0.85, WIDE = 2 }
Routes.GAP = GAP

-- The longest ride to take without minding it here (z.gap): the setting,
-- or three times the usual way to the next spot where spots are few and
-- far apart (nothing to gain there). nil with the setting at 0.
function GAP.set(z, spots)
	z.gap = nil
	local want = tonumber(db().emptyRide) or 0
	if want <= 0 or #spots < 2 then return end
	local near = {}
	for i, a in ipairs(spots) do
		local best = math.huge
		for j, b in ipairs(spots) do
			if i ~= j then
				local dx, dy = a.px - b.px, a.py - b.py
				local d = dx * dx + dy * dy
				if d < best then best = d end
			end
			tick()
		end
		near[i] = best
	end
	table.sort(near)
	z.gap = math.max(want, 3 * math.sqrt(near[math.floor(#near / 2) + 1]))
end

-- What a ride of d yards from one spot to the next counts as (z.wide: a loop
-- that does not mind long ones is being worked on).
function GAP.cost(z, d)
	local g = not z.wide and z.gap
	return (g and d > g) and d + (d - g) * GAP.WEIGHT or d
end

-- Adds that to the costs of a loop's legs. A way round danger is part of the
-- ride it is on. yards(k): yards of leg k. Returns how much was added.
function GAP.charge(z, route, costs, yards)
	if not z.gap then return 0 end
	local n, first = #route, nil
	for k = 1, n do if not route[k].via then first = k break end end
	if not first then return 0 end
	local added, from, run = 0, first, 0
	for i = 0, n - 1 do
		local k = (first - 1 + i) % n + 1
		run = run + yards(k)
		if not route[k % n + 1].via then
			local more = GAP.cost(z, run) - run
			costs[from] = costs[from] + more
			added, from, run = added + more, k % n + 1, 0
		end
	end
	return added
end

-- Loops, best first: by score, but a wide one first when it clearly pays.
function GAP.order(all)
	table.sort(all, function(a, b) return a.score > b.score end)
	local close, wide
	for _, v in ipairs(all) do
		if v.wide then
			if not wide or v.gph > wide.gph then wide = v end
		elseif not close or v.gph > close.gph then
			close = v
		end
	end
	-- One wide loop is enough, and only one that brings more.
	for i = #all, 1, -1 do
		if all[i].wide and (all[i] ~= wide or (close and wide.gph < close.gph * 1.03)) then table.remove(all, i) end
	end
	local first = all[1]
	for i, v in ipairs(all) do
		if v == wide then
			-- Against the loop that would come first without it.
			local other = first ~= wide and first or all[2]
			table.remove(all, i)
			if not other or other.gph < wide.gph * GAP.KEEP then
				wide.less = other and 1 - other.gph / wide.gph or nil
				table.insert(all, 1, wide)
			else
				table.insert(all, math.min(#all + 1, 2), wide)
			end
			break
		end
	end
	return all
end

-- The longest ride from one spot to the next on a loop, as walked where
-- the walks are known.
function GAP.longest(route, legs)
	local n, first = #route, nil
	for k = 1, n do if not route[k].via then first = k break end end
	if not first or n < 2 then return 0 end
	local top, run = 0, 0
	for i = 0, n - 1 do
		local k = (first - 1 + i) % n + 1
		local leg = legs and legs[k]
		run = run + (leg and leg.yards or dist(route[k], route[k % n + 1]))
		if not route[k % n + 1].via then top, run = math.max(top, run), 0 end
	end
	return top
end

-- Moves runs of up to three stops to another part of the loop while that
-- makes it shorter: stops of a strip run up and back are shared between
-- both ways instead of leaving one of them empty.
function GAP.orOpt(z, route)
	local n, moved = #route, false
	if n < 5 or n > 250 then return route, false end
	local function c(a, b) return GAP.cost(z, dist(a, b)) end
	local edge = {}
	for i = 1, n do edge[i] = c(route[i], route[i % n + 1]) end
	for _ = 1, 8 do
		local better = false
		for len = 1, math.min(3, n - 3) do
			for i = 1, n do
				local pi, ei = (i - 2) % n + 1, (i + len - 2) % n + 1
				local s1, s2 = route[i], route[ei]
				local gain = edge[pi] + edge[ei] - c(route[pi], route[ei % n + 1])
				if gain > 0.01 then
					local bestAt, bestGain, flip = nil, 0.01, false
					local x1, y1, x2, y2 = s1.px, s1.py, s2.px, s2.py
					for k = len, n - 2 do
						local ai = (i - 1 + k) % n + 1
						local a, ab = route[ai], edge[ai]
						-- Worth a look only with an end closer than what it could save.
						local most = gain + ab
						most = most * most
						local dx, dy = a.px - x1, a.py - y1
						local near1 = dx * dx + dy * dy < most
						dx, dy = a.px - x2, a.py - y2
						local near2 = dx * dx + dy * dy < most
						if near1 or near2 then
							local b = route[ai % n + 1]
							local g1, g2 = gain + ab - c(a, s1) - c(s2, b), gain + ab - c(a, s2) - c(s1, b)
							if g1 > bestGain then bestAt, bestGain, flip = k, g1, false end
							if g2 > bestGain then bestAt, bestGain, flip = k, g2, true end
						end
					end
					tick(n / 8)
					if bestAt then
						local out = {}
						local function at(k) return route[(i - 1 + k) % n + 1] end
						for k = len, bestAt do out[#out + 1] = at(k) end
						for k = 0, len - 1 do out[#out + 1] = at(flip and len - 1 - k or k) end
						for k = bestAt + 1, n - 1 do out[#out + 1] = at(k) end
						for k = 1, n do route[k] = out[k] end
						for k = 1, n do edge[k] = c(route[k], route[k % n + 1]) end
						better, moved = true, true
					end
				end
			end
		end
		if not better then break end
	end
	return route, moved
end

-- Adds spots not on the loop while each makes it better: those beside a long
-- empty ride first, then any close enough to pay. maxT: the longest the loop
-- may take (a spot that costs no riding always fits). Returns how many.
function GAP.fill(z, route, spots, maxT)
	if #route < MIN_STOPS then return 0 end
	local function c(a, b) return GAP.cost(z, dist(a, b)) end
	local function seconds(L, pp) return (Routes:LoopTime(z.map, L, pp)) end
	local on, cands = {}, {}
	for _, s in ipairs(route) do on[s] = true end
	local function place(o)
		o.cost = math.huge
		for i = 1, #route do
			local a, b = route[i], route[i % #route + 1]
			local d = c(a, o.s) + c(o.s, b) - c(a, b)
			if d < o.cost then o.cost, o.after = d, a end
			tick()
		end
	end
	for _, s in ipairs(spots) do
		if not on[s] then
			local o = { s = s }
			place(o)
			cands[#cands + 1] = o
		end
	end
	local speed, pick = Routes:Speed(), Routes:Active(z.map) * (db().pickSeconds or 4)
	local L, raw = 0, loopLength(route)
	for i = 1, #route do L = L + c(route[i], route[i % #route + 1]) end
	local ev, pp = sums(route)
	local _, _, g = Routes:Numbers(z.map, L, ev, pp)
	local added, misses = 0, 0
	while #cands > 0 and added < GAP.FILL and misses < 5 do
		local bi, br
		for i, o in ipairs(cands) do
			local r = o.s.ev / math.max(0.5, o.cost / speed + pick * o.s.pp)
			if not br or r > br then bi, br = i, r end
			tick()
		end
		local o = table.remove(cands, bi)
		local at = 1
		for i, s in ipairs(route) do if s == o.after then at = i break end end
		local a, b = route[at], route[at % #route + 1]
		local rawMore = dist(a, o.s) + dist(o.s, b) - dist(a, b)
		local _, _, ng = Routes:Numbers(z.map, L + o.cost, ev + o.s.ev, pp + o.s.pp)
		if ng > g * 1.001 and (o.cost <= 0 or seconds(raw + rawMore, pp + o.s.pp) <= maxT) then
			table.insert(route, at + 1, o.s)
			L, raw, ev, pp, g = L + o.cost, raw + rawMore, ev + o.s.ev, pp + o.s.pp, ng
			added, misses = added + 1, 0
			for _, q in ipairs(cands) do
				if q.after == a then place(q)
				else
					local d1 = c(a, q.s) + c(q.s, o.s) - c(a, o.s)
					local d2 = c(o.s, q.s) + c(q.s, b) - c(o.s, b)
					if d1 < q.cost then q.cost, q.after = d1, a end
					if d2 < q.cost then q.cost, q.after = d2, o.s end
					tick(2)
				end
			end
		else
			misses = misses + 1
		end
	end
	return added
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

-- 2-opt: reverse stretches of the loop while that shortens it (long empty
-- rides counted as GAP.cost has them).
local function twoOpt(route, z)
	local n = #route
	if n < 4 then return route end
	local function d2(a, b)
		local dx, dy = a.px - b.px, a.py - b.py
		return dx * dx + dy * dy
	end
	local function c(sq) return GAP.cost(z, math.sqrt(sq)) end
	local edge = {} -- squared yards of each leg
	for i = 1, n do edge[i] = d2(route[i], route[i % n + 1]) end
	local improved, passes = true, 0
	while improved and passes < 30 do
		improved, passes = false, passes + 1
		for i = 1, n - 2 do
			local a, b = route[i], route[i + 1]
			local ax, ay, bx, by, ab = a.px, a.py, b.px, b.py, edge[i]
			for j = i + 2, (i == 1) and n - 1 or n do
				local cc, d = route[j], route[j % n + 1]
				local dx, dy = ax - cc.px, ay - cc.py
				local ac = dx * dx + dy * dy
				dx, dy = bx - d.px, by - d.py
				local bd, cd = dx * dx + dy * dy, edge[j]
				-- It can only help where one of the new legs is shorter than the
				-- one it takes the place of.
				if (ac < ab or bd < cd) and c(ac) + c(bd) - c(ab) - c(cd) < -0.01 then
					local lo, hi = i + 1, j
					while lo < hi do route[lo], route[hi] = route[hi], route[lo]; lo, hi = lo + 1, hi - 1 end
					for k = i, j do edge[k] = d2(route[k], route[k % n + 1]) end
					b = route[i + 1]
					bx, by, ab = b.px, b.py, edge[i]
					improved = true
				end
			end
			tick(n / 8)
		end
	end
	return route
end

-- 2-opt and moved stops in turn, until neither helps.
function GAP.smooth(z, route)
	twoOpt(route, z)
	if not z.gap then return route end
	for _ = 1, 3 do
		local _, moved = GAP.orOpt(z, route)
		if not moved then break end
		twoOpt(route, z)
	end
	return route
end

-- Drops the stop whose detour costs the most against what it pays, while
-- that raises gold per hour.
function Routes:Prune(z, route)
	local function dist(a, b)
		local dx, dy = a.px - b.px, a.py - b.py
		return GAP.cost(z, math.sqrt(dx * dx + dy * dy))
	end
	while #route > MIN_STOPS do
		local L = 0
		for i = 1, #route do L = L + dist(route[i], route[i % #route + 1]) end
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
-- through them would take about `target` seconds. An area that has to jump a
-- long empty ride (z.gap) to get that big is given once more without what
-- lies past the jump.
function Routes:Areas(z, spots, target, n, nearIdx)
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
	-- The spot nearest you seeds an area of its own ("Near you").
	local seeds = { nearIdx }
	for _, i in ipairs(order) do
		local far = true
		for _, s in ipairs(seeds) do
			if dist(spots[s], spots[i]) < AREA_RADIUS * 2 then far = false break end
		end
		if far then seeds[#seeds + 1] = i end
		if #seeds >= n + (nearIdx and 1 or 0) then break end
	end
	-- And the richest groups of spots no long ride apart that have no seed yet
	-- (a long strip of spots can be worth more than its thickest place shows).
	if z.gap and n >= AREA_SEEDS then
		local group, worth, seeded = {}, {}, {}
		for i = 1, #spots do
			if not group[i] then
				local id, queue, at = #worth + 1, { i }, 1
				group[i], worth[id] = id, { ev = 0, best = i }
				while queue[at] do
					local a = spots[queue[at]]
					local w = worth[id]
					w.ev = w.ev + a.ev
					if a.nv > spots[w.best].nv then w.best = queue[at] end
					for k, b in ipairs(spots) do
						if not group[k] and dist(a, b) <= z.gap then group[k] = id queue[#queue + 1] = k end
						tick()
					end
					at = at + 1
				end
			end
		end
		for _, s in ipairs(seeds) do seeded[group[s]] = true end
		local more = {}
		for id, w in ipairs(worth) do if not seeded[id] then more[#more + 1] = w end end
		table.sort(more, function(a, b) return a.ev > b.ev end)
		for i = 1, math.min(3, #more) do seeds[#seeds + 1] = more[i].best end
	end
	local areas, had = {}, {}
	-- The same spots from another seed: one loop through them is enough.
	local function add(area)
		local sx, sy = 0, 0
		for _, s in ipairs(area) do sx, sy = sx + s.px, sy + s.py end
		local key = ("%d:%.1f:%.1f"):format(#area, sx, sy)
		if had[key] then had[key].near = had[key].near or area.near return end
		had[key] = area
		areas[#areas + 1] = area
	end
	for si, seed in ipairs(seeds) do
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
			if z.gap and bd > z.gap and not area.jump then area.jump = #area end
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
		area.near = nearIdx ~= nil and si == 1
		add(area)
		if area.jump and area.jump >= MIN_STOPS then
			local close = { near = area.near }
			for k = 1, area.jump do close[k] = area[k] end
			add(close)
		end
	end
	return areas
end

---------------------------------------------------------------------------
-- Danger: elite camps and mobs well above you
---------------------------------------------------------------------------
-- From QuestieDB (every NPC's level, rank and spawn points) and from the
-- elites you have seen on nameplates yourself. A spot or a stretch of the
-- loop is unsafe when an elite no more than ELITE_BELOW levels under you,
-- or a mob HIGH_ABOVE or more levels over you, stands within reach of it.
-- Threat is a level: a mob's own, an elite's plus 8 (an elite four levels
-- below you counts like a mob four above), so one number covers both.
local ELITE_R, HIGH_R, SEEN_R = 45, 30, 40 -- yards kept from an elite / a higher mob / an elite you saw
local CELL = 15                            -- yards per square of the danger grid
local ELITE_PLUS, UNSAFE_ABOVE = 8, 4
local QSTEP = 200                          -- QuestieDB spawns pooled in squares of 1/200 of the map

local index, indexState -- map -> { [square] = normalHi + 1000 * eliteHi }; false: no QuestieDB
local gridCache = {}     -- "map:level" -> danger grid (false: nothing known)
local function seen()
	ME.root.dangerSeen = ME.root.dangerSeen or {}
	return ME.root.dangerSeen
end

local run -- the background jobs (below)
local building, abandonBuilding -- the loop whose walks are being worked out (below)

local function buildIndex()
	local npc = ME.Providers.QuestieDB("Npc")
	local out = false
	if type(npc) == "table" and type(npc.GetAllIds) == "function" and type(npc.spawns) == "function" then
		out = {}
		local faction = ME.Plain((UnitFactionGroup("player")))
		local mine = faction == "Horde" and "H" or (faction == "Alliance" and "A" or nil)
		local ids = ME.Try(npc.GetAllIds) or {}
		for _, id in ipairs(ids) do
			local spawns = ME.Try(npc.spawns, id)
			if type(spawns) == "table" then
				local friendly = ME.Try(npc.friendlyToFaction, id)
				local hi = tonumber(ME.Try(npc.maxLevel, id)) or tonumber(ME.Try(npc.minLevel, id)) or 0
				if hi >= 5 and not (type(friendly) == "string" and mine and friendly:find(mine, 1, true)) then
					local rank = tonumber(ME.Try(npc.rank, id)) or 0
					local elite = rank == 1 or rank == 2 or rank == 3
					for areaID, list in pairs(spawns) do
						local map = ME.Providers.UiMapOf(areaID)
						if map and type(list) == "table" then
							local t = out[map]
							if not t then t = {} out[map] = t end
							for _, c in ipairs(list) do
								local x, y = type(c) == "table" and tonumber(c[1]), type(c) == "table" and tonumber(c[2])
								if x and y and x > 0 and y > 0 then
									local key = math.floor(x / 100 * QSTEP) * 1000 + math.floor(y / 100 * QSTEP)
									local code = t[key] or 0
									local nh, eh = code % 1000, math.floor(code / 1000)
									if elite then eh = math.max(eh, hi) else nh = math.max(nh, hi) end
									t[key] = nh + 1000 * eh
								end
							end
						end
					end
				end
			end
			tick(20) -- (QuestieDB unpacks each mob's record when asked for it)
		end
	end
	index, indexState = out, "done"
	for k in pairs(gridCache) do gridCache[k] = nil end
end

-- The QuestieDB index: built once per session by a job of its own (so a
-- new plan never leaves it half done). Inside a job this waits for it;
-- outside one it returns what there is.
function Routes:DangerIndex()
	if indexState == "done" then return index end
	if indexState == nil then
		indexState = "building"
		-- If reading QuestieDB fails, plans go on without it (they wait for it).
		run(buildIndex, "index", function() index, indexState = false, "done" end)
	end
	if not coroutine.running() then return nil end
	while indexState == "building" do coroutine.yield() end
	return index
end

-- Where the threats are on a map, for your level: { {px, py, r, t, elite} }
-- (only threats above you), and whether any data covers this map.
function Routes:Threats(map, level)
	local w, h = ME.HerbMap.MapSize(map)
	local list, known = {}, false
	local t = index and index[map]
	if t then
		known = true
		for key, code in pairs(t) do
			local nh, eh = code % 1000, math.floor(code / 1000)
			local x, y = (math.floor(key / 1000) + 0.5) / QSTEP, (key % 1000 + 0.5) / QSTEP
			if eh > 0 and eh + ELITE_PLUS > level then
				list[#list + 1] = { px = x * w, py = y * h, x = x, y = y, r = ELITE_R, t = eh + ELITE_PLUS, elite = true, lvl = eh }
			elseif nh > level then
				list[#list + 1] = { px = x * w, py = y * h, x = x, y = y, r = HIGH_R, t = nh, lvl = nh }
			end
		end
	end
	for _, s in ipairs(seen()[map] or {}) do
		known = true
		local lvl = s.lvl or level
		list[#list + 1] = { px = s.x * w, py = s.y * h, x = s.x, y = s.y, r = SEEN_R, t = lvl + ELITE_PLUS, elite = true, lvl = lvl, seen = true }
	end
	return list, known
end

-- The danger grid of a map for your level: grid[square] = highest threat
-- in reach of it. nil when nothing is known about the map's mobs.
function Routes:DangerGrid(map, level)
	if db().avoidDanger == false then return nil end
	local key = map .. ":" .. level
	if gridCache[key] ~= nil then return gridCache[key] or nil end
	local threats, known = self:Threats(map, level)
	if not known then
		-- Only cache "no data" once the index is built (it may still be coming).
		if indexState == "done" then gridCache[key] = false end
		return nil
	end
	-- questie: the zone's mobs are all known (not just elites you have seen).
	local grid = { threats = threats, level = level, questie = index and index[map] ~= nil }
	for _, th in ipairs(threats) do
		local r = th.r
		for ix = math.floor((th.px - r) / CELL), math.floor((th.px + r) / CELL) do
			for iy = math.floor((th.py - r) / CELL), math.floor((th.py + r) / CELL) do
				local cx, cy = (ix + 0.5) * CELL - th.px, (iy + 0.5) * CELL - th.py
				if cx * cx + cy * cy <= (r + CELL * 0.7) ^ 2 then
					local k = ix * 100000 + iy
					if (grid[k] or 0) < th.t then grid[k] = th.t end
				end
			end
		end
		tick()
	end
	gridCache[key] = grid
	return grid
end
function Routes:ForgetDanger(map)
	for k in pairs(gridCache) do gridCache[k] = nil end
	if map == true then ME.root.dangerSeen = {} end
end

local function threatAt(grid, px, py)
	if not grid then return 0 end
	return grid[math.floor(px / CELL) * 100000 + math.floor(py / CELL)] or 0
end
-- Highest threat along the way from a to b (yards).
local function threatOn(grid, a, b)
	if not grid then return 0 end
	local dx, dy = b.px - a.px, b.py - a.py
	local n = math.max(1, math.ceil(math.sqrt(dx * dx + dy * dy) / (CELL * 0.6)))
	local top = 0
	for i = 0, n do
		local t = threatAt(grid, a.px + dx * i / n, a.py + dy * i / n)
		if t > top then top = t end
	end
	return top
end
Routes.ThreatAt, Routes.ThreatOn = threatAt, threatOn
local function unsafe(z, t) return z.grid ~= nil and t >= z.level + UNSAFE_ABOVE end

-- Ways around: a leg that passes a camp gets one or two turning points
-- beside it (stops of their own, marked .via), tried further and further out.
local function viaPoint(z, px, py)
	return { px = px, py = py, x = px / z.w, y = py / z.h, probs = {}, ev = 0, pp = 0, via = true }
end
local function inMap(z, px, py) return px >= 0 and py >= 0 and px <= z.w and py <= z.h end
local function goAround(z, a, b)
	local dx, dy = b.px - a.px, b.py - a.py
	local len = math.sqrt(dx * dx + dy * dy)
	if len < 1 then return nil end
	local nx, ny = -dy / len, dx / len
	local mx, my = (a.px + b.px) / 2, (a.py + b.py) / 2
	for _, d in ipairs({ 50, 90, 140, 200, 280, 380, 500 }) do
		for _, side in ipairs({ 1, -1 }) do
			local px, py = mx + nx * d * side, my + ny * d * side
			if inMap(z, px, py) then
				local m = viaPoint(z, px, py)
				if not unsafe(z, threatOn(z.grid, a, m)) and not unsafe(z, threatOn(z.grid, m, b)) then return { m } end
			end
			-- Two corners: out from a, along, back in to b.
			local p1x, p1y, p2x, p2y = a.px + nx * d * side, a.py + ny * d * side, b.px + nx * d * side, b.py + ny * d * side
			if inMap(z, p1x, p1y) and inMap(z, p2x, p2y) then
				local m1, m2 = viaPoint(z, p1x, p1y), viaPoint(z, p2x, p2y)
				if not unsafe(z, threatOn(z.grid, a, m1)) and not unsafe(z, threatOn(z.grid, m1, m2)) and not unsafe(z, threatOn(z.grid, m2, b)) then
					return { m1, m2 }
				end
			end
			tick()
		end
	end
	return nil
end

-- Adds the ways around to a finished loop; returns it, the highest threat
-- left on it, and how many legs still pass danger.
function Routes:Detour(z, route)
	if not z.grid or #route < 2 then return route, 0, 0 end
	local out, top, bad = {}, 0, 0
	local n = #route
	for i = 1, n do
		local a, b = route[i], route[i % n + 1]
		out[#out + 1] = a
		top = math.max(top, threatAt(z.grid, a.px, a.py))
		local t = threatOn(z.grid, a, b)
		if unsafe(z, t) then
			local around = goAround(z, a, b)
			if around then
				for _, m in ipairs(around) do out[#out + 1] = m end
			else
				bad = bad + 1
				top = math.max(top, t)
			end
		else
			top = math.max(top, t)
		end
	end
	return out, top, bad
end

-- How a loop suits you: "safe" (nothing in reach above level + 2),
-- "careful" (mobs a little higher), "risky" (it still passes danger) or
-- "unchecked" (no mob data for the zone).
function Routes:LoopSafety(z, v)
	if not z.grid then return "unchecked" end
	if (v.bad or 0) > 0 or (v.threat or 0) >= z.level + UNSAFE_ABOVE then return "risky" end
	if not z.grid.questie then return "unchecked" end
	if (v.threat or 0) <= z.level + 2 then return "safe" end
	return "careful"
end

-- Herb stops of a loop (ways around do not count).
local function herbStops(route)
	local n = 0
	for _, s in ipairs(route or {}) do if not s.via then n = n + 1 end end
	return n
end
Routes.HerbStops = herbStops

---------------------------------------------------------------------------
-- Out-of-the-way stretches
---------------------------------------------------------------------------
-- A loop can reach a few herbs only by a long way round: the walk bends
-- round a canyon through a town, or goes wide round an elite camp. Prune
-- judges one stop at a time on straight lines, so such a stretch survives
-- it. Here runs of up to CUT_RUN stops are judged with the ways around and
-- (once known) the real walks: a run whose legs cost more walking than its
-- herbs are worth is cut, and the stops either side joined up.
local RISK_YARDS = 600   -- a leg still past danger counts as this much more walking
local CUT_RUN = 8        -- herb stops cut at most at once
local CUT_TRIES = 10     -- cuts tried on the real walks for one loop
Routes.RISK_YARDS, Routes.CUT_RUN = RISK_YARDS, CUT_RUN

-- The best run to cut. cost(k): yards of leg k (stop k to k + 1) as it is,
-- risk included; newCost(a, b): yards of the walk that would replace the
-- run (nil: none). L: the loop's yards on the same terms; skip: runs not to
-- try again. Returns { prev, nxt, herbs, key, g } (the stops kept either
-- side, herb stops cut, the gold/hour it should bring) or nil.
local function bestCut(z, route, L, cost, newCost, skip)
	local H = {}
	for k, s in ipairs(route) do if not s.via then H[#H + 1] = k end end
	local nh, n = #H, #route
	local maxRun = math.min(CUT_RUN, math.floor(nh * 0.4), nh - MIN_STOPS)
	if nh <= MIN_STOPS then return nil end
	local ev, pp = sums(route)
	local _, _, gph = Routes:Numbers(z.map, L, ev, pp)
	local best = { g = gph * 1.01 }
	for a = 1, nh do
		local prev = H[(a - 2) % nh + 1]
		local yards, dev, dpp, k = 0, 0, 0, prev
		while k ~= H[a] do yards = yards + cost(k) k = k % n + 1 end
		for len = 1, maxRun do
			local s = route[H[(a + len - 2) % nh + 1]]
			dev, dpp = dev + s.ev, dpp + s.pp
			local nxt = H[(a + len - 1) % nh + 1]
			while k ~= nxt do yards = yards + cost(k) k = k % n + 1 end
			local key = ("%.4f:%.4f:%d"):format(route[H[a]].x, route[H[a]].y, len)
			if not (skip and skip[key]) then
				local add = newCost(route[prev], route[nxt])
				if add then
					local _, _, g = Routes:Numbers(z.map, math.max(1, L - yards + add), ev - dev, pp - dpp)
					if g > best.g then best = { g = g, prev = prev, nxt = nxt, herbs = len, key = key } end
				end
			end
			tick()
		end
	end
	-- Whole groups of stops with a long empty ride on both sides, however many
	-- stops they have: another hotspot, not worth riding over to.
	if z.gap and not z.wide then
		local upTo, sumEv, sumPp, long = { 0 }, { 0 }, { 0 }, {}
		for i = 1, nh do
			local k, nxt, yards = H[i], H[i % nh + 1], 0
			repeat yards = yards + cost(k) k = k % n + 1 until k == nxt
			if yards > z.gap then long[#long + 1] = { i = i, yards = yards } end
			upTo[i + 1], sumEv[i + 1], sumPp[i + 1] = upTo[i] + yards, sumEv[i] + route[H[i]].ev, sumPp[i] + route[H[i]].pp
		end
		table.sort(long, function(a, b) return a.yards > b.yards end)
		-- From entry i to entry j (past the end: round the loop again).
		local function part(t, i, j)
			if j < i then return t[nh + 1] - t[i] + t[j] end
			return t[j] - t[i]
		end
		for a = 1, math.min(12, #long) do
			for b = 1, math.min(12, #long) do
				local i, j = long[a].i, long[b].i
				local len = (j - i) % nh
				if len > 0 and nh - len >= MIN_STOPS then
					local first, nxt = i % nh + 1, j % nh + 1
					local key = ("%.4f:%.4f:%d"):format(route[H[first]].x, route[H[first]].y, len)
					if not (skip and skip[key]) then
						local add = newCost(route[H[i]], route[H[nxt]])
						if add then
							local yards = part(upTo, i, j) + long[b].yards
							local _, _, g = Routes:Numbers(z.map, math.max(1, L - yards + add), ev - part(sumEv, first, nxt), pp - part(sumPp, first, nxt))
							if g > best.g then best = { g = g, prev = H[i], nxt = H[nxt], herbs = len, key = key } end
						end
					end
				end
				tick()
			end
		end
	end
	return best.prev and best or nil
end
Routes.BestCut = bestCut

-- The loop without the stops between prev and nxt (going forward).
local function cutRun(route, prev, nxt)
	local n, gone = #route, {}
	local k = prev % n + 1
	while k ~= nxt do gone[k] = true k = k % n + 1 end
	local out = {}
	for i, s in ipairs(route) do if not gone[i] then out[#out + 1] = s end end
	return out
end

-- Yards of the way from a to b on straight lines, round danger if it can,
-- and what is added for danger it cannot get round (RISK_YARDS).
local function aroundYards(z, a, b)
	if not unsafe(z, threatOn(z.grid, a, b)) then return dist(a, b), 0 end
	local around = goAround(z, a, b)
	if not around then return dist(a, b), RISK_YARDS end
	local L, p = 0, a
	for _, m in ipairs(around) do L, p = L + dist(p, m), m end
	return L + dist(p, b), 0
end

-- Cuts far groups of stops, adds spots close to what is left, and smooths
-- the loop again, while that helps (straight lines, before danger is looked
-- at). Returns the loop and how many spots were added.
function GAP.tidy(z, route, spots, target)
	local added = 0
	for _ = 1, 3 do
		local was = #route
		for _ = 1, 10 do
			local costs, L = {}, 0
			for k = 1, #route do costs[k] = GAP.cost(z, dist(route[k], route[k % #route + 1])) L = L + costs[k] end
			local c = bestCut(z, route, L, function(k) return costs[k] end, function(a, b) return GAP.cost(z, dist(a, b)) end)
			if not c then break end
			route = GAP.smooth(z, cutRun(route, c.prev, c.nxt))
		end
		local cut = was - #route
		local more = GAP.fill(z, route, spots, target > 0 and target * 1.1 or math.huge)
		added = added + more
		if more > 0 then route = Routes:Prune(z, GAP.smooth(z, route)) end
		if cut == 0 and more == 0 then break end
	end
	return GAP.smooth(z, route), added
end

-- After the ways round danger are in: cuts the runs not worth their walk
-- (on straight lines). Returns the loop, its top threat, legs still past
-- danger and how many herb stops were cut.
function Routes:CutDetours(z, route, threat, bad)
	if db().cutDetours == false then return route, threat, bad, 0 end
	local cut, memo = 0, setmetatable({}, { __mode = "k" })
	local function newCost(a, b)
		local m = memo[a]
		if not m then m = {} memo[a] = m end
		if not m[b] then
			local yards, risk = aroundYards(z, a, b)
			m[b] = GAP.cost(z, yards) + risk
		end
		return m[b]
	end
	for _ = 1, 40 do
		local costs, L = {}, 0
		for k = 1, #route do
			local a, b = route[k], route[k % #route + 1]
			costs[k] = dist(a, b) + (unsafe(z, threatOn(z.grid, a, b)) and RISK_YARDS or 0)
			L = L + costs[k]
		end
		L = L + GAP.charge(z, route, costs, function(k) return dist(route[k], route[k % #route + 1]) end)
		local c = bestCut(z, route, L, function(k) return costs[k] end, newCost)
		if not c then break end
		local herbs = {}
		for _, s in ipairs(cutRun(route, c.prev, c.nxt)) do if not s.via then herbs[#herbs + 1] = s end end
		cut = cut + c.herbs
		route, threat, bad = self:Detour(z, herbs)
	end
	return route, threat, bad, cut
end

-- An elite on a nameplate: remember where you were (it stood within
-- nameplate range), so loops keep away from it next time.
function Routes:SawUnit(unit)
	if db().avoidDanger == false then return end
	local c = ME.Plain(ME.Try(UnitClassification, unit))
	if c ~= "elite" and c ~= "rareelite" and c ~= "worldboss" then return end
	if not ME.Bool(ME.Try(UnitCanAttack, "player", unit)) or ME.Bool(ME.Try(UnitIsDead, unit)) then return end
	local map, x, y = ME.HerbMap.Here()
	if not map then return end
	local lvl = ME.Plain(ME.Try(UnitLevel, unit))
	if type(lvl) ~= "number" or lvl <= 0 then lvl = (ME.Plain(UnitLevel("player")) or 1) + 3 end
	local w, h = ME.HerbMap.MapSize(map)
	local list = seen()[map] or {}
	seen()[map] = list
	for _, s in ipairs(list) do
		local dx, dy = (s.x - x) * w, (s.y - y) * h
		if dx * dx + dy * dy <= 30 * 30 then
			if lvl > (s.lvl or 0) then s.lvl = lvl gridCache = {} end
			return
		end
	end
	if #list >= 400 then table.remove(list, 1) end
	list[#list + 1] = { x = x, y = y, lvl = lvl }
	for k in pairs(gridCache) do if k:find("^" .. map .. ":") then gridCache[k] = nil end end
end

-- The spots worth something for a set of herbs (id -> true), with their value.
-- Spots the live detection found up more often than most count for more,
-- spots mostly found empty for less.
local function valued(z, set)
	local spots = {}
	z.unsafeSpots = 0
	local f = Routes:Active(z.map)
	local L = ME.LiveNodes
	for _, s in ipairs(z.spots) do
		local ev, pp = spotValue(z, s, set)
		if ev > 0 and unsafe(z, threatAt(z.grid, s.px, s.py)) then
			z.unsafeSpots = z.unsafeSpots + 1
		elseif ev > 0 then
			local k = L and L:Factor(z.map, s.x, s.y, f) or 1
			-- And how it does at this time of day (PickLog), once known.
			if ME.PickLog then k = k * ME.PickLog:HourFactor(z.map, s.x, s.y, f) end
			spots[#spots + 1] = { x = s.x, y = s.y, px = s.px, py = s.py, probs = s.probs, ev = ev * k, pp = pp * k, live = k ~= 1 and k or nil }
		end
	end
	return spots
end

local function nearestIndex(z, spots, x, y)
	if not x then return nil end
	local here, best, bestD = { px = x * z.w, py = y * z.h }, nil, math.huge
	for i, s in ipairs(spots) do
		local d = dist(here, s)
		if d < bestD then best, bestD = i, d end
	end
	return best
end

-- The loop through one area: { route, L, T, copper, gph, size, dropped, cx, cy }.
-- score: gold/hour with long empty rides counted extra, to compare loops by.
-- wide: long empty rides do not matter.
function Routes:BuildArea(z, area, nearX, nearY, spots, wide)
	z.wide = wide
	local route = GAP.smooth(z, nearestNeighbour(area, nearestIndex(z, area, nearX, nearY) or 1))
	local size = #route
	route = GAP.smooth(z, self:Prune(z, route))
	if z.gap then
		local added
		route, added = GAP.tidy(z, route, spots or area, (db().loopMinutes or 15) * 60)
		size = math.max(#route, size + added)
	end
	local threat, bad, cut
	route, threat, bad = self:Detour(z, route)
	route, threat, bad, cut = self:CutDetours(z, route, threat, bad)
	local kept = herbStops(route)
	local L, T, copper, gph = self:Measure(z, route)
	local cx, cy = 0, 0
	for _, s in ipairs(route) do cx, cy = cx + s.x, cy + s.y end
	local n = math.max(1, #route)
	local v = { route = route, L = L, T = T, copper = copper, gph = gph, size = size, dropped = size - kept, cx = cx / n, cy = cy / n,
		threat = threat, bad = bad, vias = #route - kept, stops = kept, cutOut = cut, score = gph, wide = wide }
	local extra = GAP.charge(z, route, setmetatable({}, { __index = function() return 0 end }), function(k) return dist(route[k], route[k % #route + 1]) end)
	if extra > 0 then v.score = select(3, self:Numbers(z.map, L + extra, sums(route))) end
	z.wide = nil
	v.safety = self:LoopSafety(z, v)
	return v
end

local function loopTarget() return (db().loopMinutes or 15) * 60 end

-- The loops through these areas, best first.
function Routes:BuildAreas(z, areas, nearX, nearY, spots)
	local all, wide = {}, 0
	for _, area in ipairs(areas) do
		local v = self:BuildArea(z, area, nearX, nearY, spots)
		v.near = area.near
		all[#all + 1] = v
		-- The same area without minding long rides, where it has some.
		if z.gap and wide < GAP.WIDE and (area.jump or area == spots) then
			wide = wide + 1
			all[#all + 1] = self:BuildArea(z, area, nearX, nearY, spots, true)
		end
	end
	return GAP.order(all)
end

-- Best loop through the spots of these herbs (set: id -> true). With a
-- loop length set (routes.loopMinutes), the best area of the zone for a loop
-- that long, else the whole zone. Runs inside a coroutine (yields now and
-- then). Returns route, numbers.
function Routes:Build(z, set, nearX, nearY, seeds)
	local spots = valued(z, set)
	if #spots == 0 then return {}, 0, 0, 0, 0 end
	GAP.set(z, spots)
	local candidates = { spots }
	if loopTarget() > 0 and #spots > 12 then candidates = self:Areas(z, spots, loopTarget(), seeds or AREA_SEEDS) end
	local best = self:BuildAreas(z, candidates, nearX, nearY, spots)[1]
	return best.route, best.L, best.T, best.copper, best.gph, best
end

-- Where in the zone a loop is: "North-east", "Centre" and so on.
local function compass(x, y)
	local ns = y < 0.38 and "North" or (y > 0.62 and "South" or "")
	local ew = x < 0.38 and "west" or (x > 0.62 and "east" or "")
	if ns == "" and ew == "" then return "Centre" end
	if ns == "" then return ew == "west" and "West" or "East" end
	return ew == "" and ns or (ns .. "-" .. ew)
end

local MAX_VARIANTS = 4
Routes.MAX_VARIANTS = MAX_VARIANTS
-- Different loops for the mix: the best few areas (best first), one near
-- you, without near-copies (half their stops shared with a better one).
-- Each: BuildArea's fields plus name and near.
function Routes:Variants(z, set, nearX, nearY)
	local spots = valued(z, set)
	if #spots == 0 then return {} end
	GAP.set(z, spots)
	local nearIdx = nearestIndex(z, spots, nearX, nearY)
	local areas = { spots }
	local zoned = loopTarget() > 0 and #spots > 12
	if zoned then areas = self:Areas(z, spots, loopTarget(), AREA_SEEDS, nearIdx) end
	local all = self:BuildAreas(z, areas, nearX, nearY, spots)
	local kept = {}
	for _, v in ipairs(all) do
		local keys = {}
		for _, s in ipairs(v.route) do keys[s.x .. ":" .. s.y] = true end
		v.keys = keys
		local copyOf
		for _, k in ipairs(kept) do
			local shared = 0
			for key in pairs(keys) do if k.keys[key] then shared = shared + 1 end end
			-- A loop with long rides and one without are a choice, not copies.
			local mixed = (k.wide or false) ~= (v.wide or false)
			if shared > (mixed and math.max(#v.route, #k.route) * 0.9 or #v.route * 0.5) then copyOf = k break end
		end
		if copyOf then
			if v.near then copyOf.near = true end
		elseif #kept < MAX_VARIANTS or (v.near and not kept.hasNear) then
			if #kept >= MAX_VARIANTS then table.remove(kept) end
			kept[#kept + 1] = v
			if v.near then kept.hasNear = true end
		end
	end
	for i, v in ipairs(kept) do
		v.keys = nil
		v.place = zoned and compass(v.cx, v.cy) or "Whole zone"
		v.name = (i == 1 and "Best") or (v.near and "Near you") or (v.wide and "Long rides") or v.place
	end
	kept.hasNear = nil
	return kept
end

-- What a loop brings, herb by herb, and how its time is spent.
function Routes:Breakdown(z, v, set)
	local f, ownF = self:Active(z.map)
	local speed, how = self:Speed()
	local pick = db().pickSeconds or 4
	local respawn = regrowSecs(z.map)
	local route = v.route
	local pp = 0
	for _, s in ipairs(route) do pp = pp + s.pp end
	local _, grown = self:LoopTime(z.map, v.L, pp)
	local up = f * grown
	local travel = v.L / speed
	local picking = math.min(up * pp * pick, math.max(0, v.T - travel))
	local waiting = math.max(0, v.T - travel - picking)
	local loopsH = v.T > 0 and 3600 / v.T or 0
	local herbs, byId = {}, {}
	for _, s in ipairs(route) do
		for id, p in pairs(s.probs) do
			local row = z.byId[id]
			if set[id] and row and row.canPick then
				local h = byId[id]
				if not h then
					h = { row = row, stops = 0 }
					byId[id] = h
					herbs[#herbs + 1] = h
				end
				h.stops = h.stops + p
			end
		end
	end
	local picksLoop, totalH, pointsH = 0, 0, 0
	for _, h in ipairs(herbs) do
		h.picksLoop = up * h.stops * (h.row.share or 1)
		h.picksH = h.picksLoop * loopsH
		h.herbsH = h.picksH * h.row.yield
		h.copperH = h.picksH * h.row.goldPick
		h.pointsH = h.picksH * (h.row.points or 0)
		picksLoop = picksLoop + h.picksLoop
		totalH = totalH + h.copperH
		pointsH = pointsH + h.pointsH
	end
	-- Shares and order by what the mode rates: gold, or skill points.
	local function worth(h) return z.skillUp and h.pointsH or h.copperH end
	local all = z.skillUp and pointsH or totalH
	for _, h in ipairs(herbs) do h.share = all > 0 and worth(h) / all or 0 end
	table.sort(herbs, function(a, b) return worth(a) > worth(b) end)
	return {
		herbs = herbs, f = f, ownF = ownF, grown = grown, up = up, speed = speed, how = how, pick = pick, respawn = respawn,
		travel = travel, picking = picking, waiting = waiting >= 1 and waiting or nil, loopsH = loopsH, picksLoop = picksLoop, copperH = totalH, pointsH = pointsH,

		gap = herbStops(route) > 0 and v.L / herbStops(route) or 0,
	}
end

---------------------------------------------------------------------------
-- Background job: analysis plus the routes (one per herb and the best mix)
---------------------------------------------------------------------------
-- Jobs by name ("plan", "farm"): a new one replaces the job of that name.
local jobs, runner = {}, nil
local fails = setmetatable({}, { __mode = "k" }) -- job -> what to do if it fails
function run(fn, key, onFail)
	if not runner then
		runner = CreateFrame("Frame")
		runner:SetScript("OnUpdate", ME.Timed("Routes update", function()
			local keys = {}
			for k in pairs(jobs) do keys[#keys + 1] = k end
			for _, k in ipairs(keys) do
				local co = jobs[k]
				sliceStart = clock()
				local ok, err = coroutine.resume(co)
				if coroutine.status(co) == "dead" then
					if jobs[k] == co then jobs[k] = nil end
					if not ok then
						ME:Print(label() .. " route failed: " .. tostring(err))
						local onFail = fails[co]
						if onFail then pcall(onFail, err) end
					end
					fails[co] = nil
				end
			end
		end))
	end
	local co = coroutine.create(fn)
	fails[co] = onFail
	jobs[key or "plan"] = co
end

-- A zone's name from its map ID.
local function zoneName(map)
	local C_Map = G("C_Map")
	local info = map and C_Map and C_Map.GetMapInfo and ME.Try(C_Map.GetMapInfo, map)
	local n = type(info) == "table" and ME.Plain(info.name)
	return type(n) == "string" and n or nil
end

Routes.ZoneName = zoneName

function Routes:Plan(map)
	map = map or select(1, ME.HerbMap.Here())
	if not map then
		self.plan = { none = label() .. " routes need an outdoor zone map." }
		self:Refresh()
		return
	end
	-- Your position counts only on the zone you are in.
	local hereMap, px, py = ME.HerbMap.Here()
	if hereMap ~= map then px, py = nil, nil end
	-- The old plan's walks still being worked out are given up (not the
	-- loop you follow).
	abandonBuilding()
	self.plan = { busy = true, map = map }
	self:Refresh()
	self:RefreshDetails()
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
		plan.variants = self:Variants(z, set, px, py)
		-- Your saved loop for this zone comes first, as you left it.
		local sv = self:SavedVariant(z, set)
		if sv then
			if #plan.variants >= MAX_VARIANTS then table.remove(plan.variants) end
			table.insert(plan.variants, 1, sv)
		end
		plan.busy = false
		self:Pick(self:DefaultPick(plan))
	end)
end

-- Shows variant i of the plan (its loop becomes the one Start follows).
function Routes:Pick(i)
	local p = self.plan
	local v = p and p.variants and p.variants[i]
	if v then
		if building and building.v ~= v then abandonBuilding() end
		p.pick = i
		p.route, p.L, p.T, p.copper, p.gph = v.route, v.L, v.T, v.copper, v.gph
		self:Ground(p, v)
	elseif p then
		p.pick, p.route, p.L, p.T, p.copper, p.gph = nil, {}, 0, 0, 0, 0
	end
	self:Refresh()
	self:RefreshWorld()
	self:RefreshDetails()
end

-- Whether a herb is cheap here: under routes.cheapPercent of what the best
-- common herb you can pick brings a pick. Rare ones (Black Lotus) are not the
-- measure: a spot or two of theirs says nothing about the other stops.
function Routes:Cheap(z, row)
	local top = 0
	for _, r in ipairs(z.herbs) do
		if r.canPick and not Routes.RARE[r.id] then top = math.max(top, r.perPick) end
	end
	return row.perPick * (row.share or 1) < top * (db().cheapPercent or 25) / 100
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
local follow -- { map, route, legs, idx, wp, live, passed, found, loops, started, earned }

---------------------------------------------------------------------------
-- The ground: each leg's walk round cliffs and drops (Terrain.lua)
---------------------------------------------------------------------------
-- Leg i runs from stop i to stop i + 1 (the last one back to the first);
-- v.legs[i] = { ok, pts = { {x, y}, ... } between them, yards, source, risky }.
local function legPoly(route, legs, i)
	local n = #route
	local out = { route[i] }
	local leg = legs and legs[i]
	if leg and leg.pts then for _, q in ipairs(leg.pts) do out[#out + 1] = q end end
	out[#out + 1] = route[i % n + 1]
	return out
end
Routes.LegPoly = legPoly

local function withYards(z, q) return { px = q.x * z.w, py = q.y * z.h } end
-- Highest threat along a walk a -> pts -> b.
local function pathThreat(z, a, pts, b)
	if not z.grid then return 0 end
	local top, prev = 0, withYards(z, a)
	for k = 1, #pts + 1 do
		local cur = withYards(z, pts[k] or b)
		local t = threatOn(z.grid, prev, cur)
		if t > top then top = t end
		prev = cur
	end
	return top
end

-- The walk a -> b; one that wanders into danger goes by a turning point beside it.
-- owner: whose searches these are (see Terrain:Cancel).
function Routes:LegPath(z, a, b, cb, owner)
	local T = ME.Terrain
	T:Path(z.map, a, b, function(res)
		if not (z.grid and res.ok and #res.pts > 0) or not unsafe(z, pathThreat(z, a, res.pts, b)) then cb(res) return end
		local around = goAround(z, a, b)
		if not around then
			-- A copy: the answer is the one Terrain keeps for this leg.
			local out = {}
			for k, val in pairs(res) do out[k] = val end
			out.risky = true
			cb(out)
			return
		end
		local stops = { a }
		for _, m in ipairs(around) do stops[#stops + 1] = m end
		stops[#stops + 1] = b
		local parts, left = {}, #stops - 1
		for k = 1, #stops - 1 do
			T:Path(z.map, stops[k], stops[k + 1], function(r2)
				parts[k] = r2
				left = left - 1
				if left > 0 then return end
				local pts, yards, ok = {}, 0, true
				for j, part in ipairs(parts) do
					for _, q in ipairs(part.pts) do pts[#pts + 1] = q end
					if j < #parts then pts[#pts + 1] = { x = stops[j + 1].x, y = stops[j + 1].y } end
					yards = yards + (part.yards or 0)
					ok = ok and part.ok
				end
				local out = { ok = ok, pts = pts, yards = yards, source = parts[1].source, around = true }
				out.risky = unsafe(z, pathThreat(z, a, pts, b))
				cb(out)
			end, nil, owner)
		end
	end, nil, owner)
end

-- Works out the walks of a loop's legs (in the background) and then its
-- numbers again from the walking yards. Only on your continent: Polestar
-- keeps one continent's walking maps in memory.
-- building: the loop whose walks are being worked out for the window, { p, v }.

-- What a cut on trial puts back if it does not pay (nil values included).
local KEEP = { "route", "legs", "L", "T", "copper", "gph", "bent", "cut", "riskyPaths", "ground", "safety", "bad", "threat", "stops", "vias", "dropped", "rawL", "trimmed" }
local function restoreKeep(v, keep) for _, k in ipairs(KEEP) do v[k] = keep[k] end end

-- A loop given up while its walks were still being worked out (another
-- loop picked, Rebuild, a new zone): its searches are dropped and it goes
-- back to how it was, a cut still on trial put back, so it never stays
-- "working out the walks". The loop you follow keeps its searches.
local function abandonGround(p, v)
	if building and building.v == v then building = nil end
	if not (v and v.groundBusy) then return end
	if follow and follow.route == v.route then return end
	ME.Terrain:Cancel(v)
	local r = v.refine
	local trial = r and r.trial
	if trial then
		r.trial = nil
		restoreKeep(v, trial.keep)
		if p and p.variants and p.variants[p.pick] == v then
			p.route, p.L, p.T, p.copper, p.gph = v.route, v.L, v.T, v.copper, v.gph
		end
	else
		v.legs = nil
	end
	v.groundBusy = false
end
Routes.AbandonGround = function(p, v) abandonGround(p, v) end
function abandonBuilding()
	local b = building
	building = nil
	if b then abandonGround(b.p, b.v) end
end

function Routes:Ground(p, v)
	if not (p and p.z and v and #v.route >= 2) or v.legs or db().terrain == false then return false end
	local here = ME.HerbMap.Here()
	local b1, b2 = ME.Terrain.Bounds(p.map), here and ME.Terrain.Bounds(here)
	if not (b1 and b2 and b1.c == b2.c) then return false end
	if building and building.v ~= v then abandonBuilding() end
	building = { p = p, v = v }
	ME.Terrain:Cancel(v)
	local legs, route = {}, v.route
	v.legs, v.groundBusy = legs, true
	local n, left = #route, #route
	for i = 1, n do
		self:LegPath(p.z, route[i], route[i % n + 1], function(res)
			if v.legs ~= legs then return end
			legs[i] = res
			left = left - 1
			if left == 0 then self:GroundDone(p, v) end
		end, v)
	end
	return true
end

-- Yards of each leg as walked, risk (RISK_YARDS) and long empty rides
-- (GAP.cost) included; the sum.
local function legCosts(z, route, legs)
	local n, costs, yards, L = #route, {}, {}, 0
	for k = 1, n do
		local leg = legs[k]
		local c = leg and leg.yards or dist(route[k], route[k % n + 1])
		-- Legs you have walked: their real time (PickLog), once timed twice.
		local real = ME.PickLog and ME.PickLog.LegYards(route[k], route[k % n + 1], c, (Routes:Speed()))
		if real then c = real end
		yards[k] = c
		if leg and leg.risky then c = c + RISK_YARDS end
		if leg and leg.ok == false then c = c + RISK_YARDS / 2 end
		costs[k], L = c, L + c
	end
	return costs, L + GAP.charge(z, route, costs, function(k) return yards[k] end)
end
local function groundScore(z, v)
	local _, L = legCosts(z, v.route, v.legs)
	local ev, pp = sums(v.route)
	local _, _, g = Routes:Numbers(z.map, L, ev, pp)
	return g
end

-- With the real walks known: cuts the run of stops whose walking costs
-- most against its herbs, and works the walks out again (legs already found
-- come from the cache, so only the new one is searched). A cut that turns
-- out worse on the ground is put back and the next one tried, up to
-- CUT_TRIES. Returns true while a cut is being tried (GroundDone comes again).
function Routes:Refine(p, v)
	-- A loop you saved stays as you made it.
	if db().cutDetours == false or v.saved then return false end
	local z = p.z
	local r = v.refine
	if not r then
		r = { tries = 0, tried = {}, cut = 0, saved = 0, gone = {} }
		v.refine = r
	end
	local trial = r.trial
	r.trial = nil
	-- Started on the route meanwhile: it stays as it is.
	if follow and follow.route == v.route then return false end
	z.wide = v.wide
	local score = groundScore(z, v)
	if trial then
		if score < trial.score * 1.003 then
			restoreKeep(v, trial.keep)
			score = trial.score
		else
			r.cut = r.cut + trial.herbs
			for _, st in ipairs(trial.gone) do r.gone[#r.gone + 1] = st end
			r.saved = r.saved + math.max(0, trial.keep.L - v.L)
		end
	end
	if r.tries >= CUT_TRIES then return false end
	-- A new walk is guessed from the straight line, bent like this loop's walks.
	local ratios = {}
	for k, leg in ipairs(v.legs) do
		local d = dist(v.route[k], v.route[k % #v.route + 1])
		if leg.ok and leg.yards and d > 30 then ratios[#ratios + 1] = leg.yards / d end
	end
	table.sort(ratios)
	local bend = math.max(1, math.min(2, ratios[math.floor(#ratios / 2) + 1] or 1.15))
	local costs, L = legCosts(z, v.route, v.legs)
	local c = bestCut(z, v.route, L, function(k) return costs[k] end, function(a, b)
		local yards, risk = aroundYards(z, a, b)
		return GAP.cost(z, yards * bend) + risk
	end, r.tried)
	if not c then return false end
	r.tries = r.tries + 1
	r.tried[c.key] = true
	local keep = {}
	for _, k in ipairs(KEEP) do keep[k] = v[k] end
	local herbs, kept = {}, {}
	for _, s in ipairs(cutRun(v.route, c.prev, c.nxt)) do if not s.via then herbs[#herbs + 1] = s kept[s] = true end end
	local gone = {}
	for _, s in ipairs(v.route) do if not s.via and not kept[s] then gone[#gone + 1] = s end end
	r.trial = { score = score, herbs = c.herbs, keep = keep, gone = gone }
	-- The new leg gets its own way round danger, as the loop's others did.
	local route = self:Detour(z, herbs)
	v.route, v.legs = route, nil
	if p.variants and p.variants[p.pick] == v then p.route = route end
	if self:Ground(p, v) then return true end
	-- No walks now (another continent): put it back.
	r.trial = nil
	restoreKeep(v, keep)
	if p.variants and p.variants[p.pick] == v then p.route = v.route end
	return false
end

function Routes:GroundDone(p, v)
	v.groundBusy = false
	if building and building.v == v then building = nil end
	local z, route, legs = p.z, v.route, v.legs
	local n = #route
	-- A stop no walk reaches from either side (on a peak, in a closed
	-- valley) is left out, once, before the loop is started.
	if not v.trimmed and not v.saved and not (follow and follow.route == route) then
		local out = {}
		for i = 1, n do
			local into, from = legs[(i - 2) % n + 1], legs[i]
			if not (into and into.ok == false and from and from.ok == false and not route[i].via) then out[#out + 1] = route[i] end
		end
		if #out < n and herbStops(out) >= MIN_STOPS then
			v.trimmed = n - #out
			v.route, v.legs = out, nil
			if p.variants and p.variants[p.pick] == v then p.route = out end
			self:Ground(p, v)
			return
		end
	end
	local L, bent, cut, risky, src = 0, 0, 0, 0, nil
	local top = 0
	for i = 1, n do
		local leg = legs[i]
		L = L + (leg and leg.yards or dist(route[i], route[i % n + 1]))
		if z.grid then
			top = math.max(top, threatAt(z.grid, route[i].px, route[i].py),
				leg and pathThreat(z, route[i], leg.pts or {}, route[i % n + 1]) or threatOn(z.grid, route[i], route[i % n + 1]))
		end
		if leg then
			if #leg.pts > 0 then bent = bent + 1 end
			if leg.ok == false then cut = cut + 1 end
			if leg.risky then risky = risky + 1 end
			if leg.source ~= "straight" then src = leg.source end
		end
	end
	v.straightL = v.straightL or v.L
	v.rawL = L
	v.L, v.T, v.copper, v.gph = self:Measure(z, route, L)
	v.bent, v.cut, v.riskyPaths, v.ground = bent, cut, risky, src or "straight"
	-- Safety from the walks themselves (they may pass danger the straight
	-- lines missed, or miss what the straight lines passed).
	v.stops = herbStops(route)
	v.vias, v.dropped = #route - v.stops, (v.size or v.stops) - v.stops
	if z.grid then v.bad, v.threat = risky, top end
	v.safety = self:LoopSafety(z, v)
	if self:Refine(p, v) then return end
	if p.variants and p.variants[p.pick] == v then
		p.route, p.L, p.T, p.copper, p.gph = v.route, v.L, v.T, v.copper, v.gph
	end
	self:Refresh()
	self:RefreshWorld()
	self:RefreshDetails()
end

-- One line on the ground the loop follows.
function Routes:GroundText(z, v)
	local T = ME.Terrain
	local drops, stuck = T:Marks(z.map)
	local learnt = (drops + stuck > 0) and (" %d drop%s and %d stuck place%s you hit here are kept away from."):format(drops, drops == 1 and "" or "s", stuck, stuck == 1 and "" or "s") or ""
	if db().terrain == false then return "Ground: straight lines (option off)." end
	if not v or v.groundBusy then
		if v and v.refine and v.refine.trial then return "Ground: trying the loop without an out-of-the-way stretch..." end
		return "Ground: working out the walks round cliffs..."
	end
	if not v.legs then
		return "Ground: straight lines until you are on this continent." .. learnt
	end
	local bits = {}
	if (v.bent or 0) > 0 then bits[#bits + 1] = ("%d leg%s bend round cliffs or hills"):format(v.bent, v.bent == 1 and "" or "s") end
	if (v.trimmed or 0) > 0 then bits[#bits + 1] = ("%d stop%s no walk reaches left out"):format(v.trimmed, v.trimmed == 1 and "" or "s") end
	if (v.cut or 0) > 0 then bits[#bits + 1] = ("%d leg%s with no walk found (straight, take care)"):format(v.cut, v.cut == 1 and "" or "s") end
	local r = v.refine
	if r and r.cut > 0 then
		bits[#bits + 1] = ("%d out-of-the-way stop%s cut (the walk there cost more than %s brought; %d yd less a loop)"):format(r.cut, r.cut == 1 and "" or "s",
			r.cut == 1 and "it" or "they", r.saved + 0.5)
	end
	local extra = #bits > 0 and (": " .. table.concat(bits, "; ")) or ""
	if v.ground == "polestar" or T:Source() == "polestar" then
		return ("Ground: walks from Polestar's walking maps%s.%s"):format(extra, learnt)
	end
	return ("Ground: straight lines (install Polestar for real walking paths round cliffs)%s.%s"):format(extra, learnt)
end

local function stopName(s)
	if s.via then return "go around (danger)" end
	local best, bp
	for id, p in pairs(s.probs) do if not bp or p > bp then best, bp = id, p end end
	return (best and ME.Gather.NodeInfo(best)) or "Stop"
end

-- A rate for the mode: gold an hour, or skill points an hour.
local function rate(g, skill)
	if not skill then
		if not g or g <= 0 then return "-" end
		return ME.Value.Money(g) .. "/h"
	end
	if not g or g <= 0 then return "no points" end
	return (g >= 10 and "%d points/h" or "%.1f points/h"):format(g)
end
Routes.Rate = rate

local function pointAt(i)
	-- TomTom, Polestar or the map pin, when asked for (or the guide arrow is off).
	if not (db().external or not db().arrow) then return end
	local s = follow.route[i]
	local ok = ME.Providers:Waypoint(follow.map, s.x, s.y, ("Route %d/%d: %s"):format(i, #follow.route, stopName(s)))
	follow.arrow = ok
end

-- On to the next stop; `passed` when you reached this one (it counts
-- towards how often a spot has a herb up).
-- A stop picked or found empty lately (still regrowing).
local function regrowing(s)
	if s.via or db().skipRegrowing == false then return false end
	local O, L = ME.Overlay, ME.LiveNodes
	if not (O and O.RegrowLeft and L) then return false end
	-- Passed over only while well short of the regrowth: how long herbs take
	-- is learned from when you see them again, so a spot that is never looked
	-- at early would keep it too long, and its herbs would go unpicked.
	return O.RegrowLeft(follow.map, L.Key(s.x, s.y)) > math.max(45, regrowSecs(follow.map) * 0.2)
end
local reroute

-- Loops: one is done once you have gone on from as many stops as it has
-- (passed, picked, skipped or regrowing), wherever you started it. Each
-- keeps its time, picks, herbs, gold, stops passed and skipped.
local MAX_LAPS = 200
local function newLap()
	return { t0 = GetTime(), picks = 0, qty = 0, gold = 0, herbs = {}, passed = 0, skipped = 0, atStop = 0, walked = 0 }
end
Routes.NewLap = newLap
local function finishLap()
	local lap = follow.lap
	lap.t1 = GetTime()
	lap.dur = math.max(0, lap.t1 - lap.t0 - (lap.away or 0))
	lap.stops = herbStops(follow.route)
	local laps = follow.laps
	laps[#laps + 1] = lap
	if #laps > MAX_LAPS then table.remove(laps, 1) end
	follow.loops = (follow.loops or 0) + 1
	lap.no = follow.loops
	follow.lap, follow.lapSteps = newLap(), 0
	follow.untold = follow.untold or {}
	table.insert(follow.untold, lap)
	ME:Fire("ROUTE_LAP", lap)
end
-- Says a loop is done, and how it did against the others: once its last
-- stops are settled, so their herbs are in it.
function Routes.TellLaps()
	while follow and follow.untold and follow.untold[1] do
		local lap = follow.untold[1]
		for _, q in ipairs(follow.held or {}) do if q.lap == lap then return end end
		table.remove(follow.untold, 1)
		if db().lapChat ~= false then
			local best
			for _, l in ipairs(follow.laps) do if not best or l.dur < best then best = l.dur end end
			local function mmss(t) return ("%d:%02d"):format(t / 60, t % 60) end
			ME:Print(("Loop %d done in %s: %d herb%s from %d pick%s, %s%s."):format(lap.no, mmss(lap.dur), lap.qty, lap.qty == 1 and "" or "s",
				lap.picks, lap.picks == 1 and "" or "s", ME.Value.Money(lap.gold), best and lap.no > 1 and (" (best %s)"):format(mmss(best)) or ""))
		end
		Routes.NoteLap(lap)
	end
end
local function stepOn()
	follow.idx = follow.idx % #follow.route + 1
	follow.lapSteps = (follow.lapSteps or 0) + 1
	if follow.lapSteps >= #follow.route then finishLap() end
end

-- Layers: when the last stops of a loop are nearly all bare (picked by you
-- or others), and you can switch layers, say so once in a while. A stop
-- counts as having a herb when you picked at it.
-- (A field, not a local: this file is near Lua's 200-locals limit.)
function Routes.noteStop(had, stop)
	local RECENT = 12
	local r = follow.recent or {}
	follow.recent = r
	r[#r + 1] = had and true or false
	while #r > RECENT do table.remove(r, 1) end
	Routes.NoteRare(stop or follow.route[follow.idx])
	if had or #r < RECENT or db().layerHint == false then return end
	local found = 0
	for _, v in ipairs(r) do if v then found = found + 1 end end
	-- Your usual share of stops with a herb here (from your runs), else
	-- this run's so far, else the default.
	local usual = (Routes:Active(follow.map)) * #r
	if usual < 2 or found > usual * 0.45 then return end
	Routes.LayerHint(("Picks are dropping: %d of the last %d stops had a %s (about %d is usual here)."):format(
		found, #r, follow.mode == "ore" and "vein" or (follow.mode == "both" and "node" or "herb"), usual + 0.5))
end

-- Tells you to try another layer (chat and the middle of the screen), at
-- most every 10 minutes and not right after a layer change.
function Routes.LayerHint(why)
	if not follow or db().layerHint == false then return end
	if follow.hintAt and GetTime() - follow.hintAt < 600 then return end
	if follow.hoppedAt and GetTime() - follow.hoppedAt < 120 then return end
	follow.hintAt = GetTime()
	follow.hints = (follow.hints or 0) + 1
	follow.recent = {}
	ME:Print(why .. " |cffffd100Time to layer swap|r (LayerSwap or a group invite): another layer likely has them up. The spots you picked here are kept for this layer.")
	local E = G("UIErrorsFrame")
	if E and E.AddMessage then ME.Try(E.AddMessage, E, "Picks dropping: time to layer swap", 1, 0.82, 0.2) end
	ME:Fire("LAYER_HINT", why)
end

-- A loop finished: its picks a stop against your earlier loops this run
-- (or the zone's usual on the first loop).
function Routes.NoteLap(lap)
	if not follow or db().layerHint == false or (lap.passed or 0) < 8 then return end
	local picks, passed = 0, 0
	for _, l in ipairs(follow.laps) do
		if l == lap then break end
		if not l.edited then picks, passed = picks + (l.picks or 0), passed + (l.passed or 0) end
	end
	local rate = passed >= 16 and picks / passed or (Routes:Active(follow.map))
	local usual = rate * lap.passed
	if usual < 2.5 or lap.picks > usual * 0.7 then return end
	Routes.LayerHint(("Last loop: %d picks, %d%% under your usual (about %d a loop like it)."):format(lap.picks, (1 - lap.picks / usual) * 100 + 0.5, usual + 0.5))
end

-- Rare herbs (Black Lotus): a spot of theirs has one up far less often
-- than a common herb's (few spawns, long regrowth, camped). Their value
-- is counted at that share of the usual; your own runs past their spots
-- refine it.
Routes.RARE = { [13468] = 0.08 }
function Routes.rareStore()
	ME.root.rareUp = ME.root.rareUp or {}
	return ME.root.rareUp
end
function Routes.UpShare(id, map)
	local base = Routes.RARE[id]
	if not base then return 1 end
	local t = Routes.rareStore()[id]
	if t and (t.passes or 0) >= 30 then
		local share = ((t.picks or 0) / t.passes) / (Routes:Active(map))
		return math.max(0.01, math.min(1, share)), true
	end
	return base, false
end
-- A sentence on how rare herbs are counted (Where to farm, the routes window).
function Routes.RareText()
	local share, own = Routes.UpShare(13468)
	local n = 1 / math.max(0.001, share * DEFAULT_ACTIVE)
	return (" Black Lotus counts as up about 1 pass in %d at its spots (%s), not as often as common herbs."):format(n + 0.5,
		own and "from your own runs past them" or "few spawns, long regrowth and camped; your runs refine it")
end
function Routes.NoteRare(stop)
	if not (stop and stop.probs) then return end
	for id, p in pairs(stop.probs) do
		if Routes.RARE[id] and p > 0 then
			local t = Routes.rareStore()[id] or { passes = 0, picks = 0 }
			Routes.rareStore()[id] = t
			t.passes = t.passes + p
		end
	end
end
function Routes.NoteRarePick(id)
	if not Routes.RARE[id] then return end
	local t = Routes.rareStore()[id] or { passes = 0, picks = 0 }
	Routes.rareStore()[id] = t
	t.picks = t.picks + 1
end

-- How often a stop has a herb here: your runs' stops passed, and those you
-- picked at. Old runs fade, so the realm as it is now counts most.
function Routes.Calib(passed, found)
	local all, k = calib(), calKey(follow.map, follow.mode)
	local c = all[k] or { passed = 0, found = 0 }
	all[k] = c
	c.passed, c.found = math.max(0, c.passed + passed), c.found + found
	if c.passed > 300 then c.passed, c.found = c.passed / 2, c.found / 2 end
end

-- A stop counts as passed up to routes.passYards away, and its herb is
-- picked after that. So whether it had one is known only once you ride on:
-- until then the stop is held here, with the loop it belongs to.
-- follow.held = { { stop, had, lap, at } }, the first passed first.
Routes.PICK_YARDS = 45 -- a pick this close to a stop was made at it
-- The held stop you stand at (the nearest); fresh: one not picked at yet.
function Routes.HeldAt(fresh)
	if not (follow.held and follow.held[1]) then return nil end
	local map, x, y = ME.HerbMap.Here()
	if map ~= follow.map then return nil end
	local best, bd
	for _, q in ipairs(follow.held) do
		if not (fresh and q.had) then
			local d = dist({ px = x * follow.w, py = y * follow.h }, q.stop)
			if d <= Routes.PICK_YARDS and (not bd or d < bd) then best, bd = q, d end
		end
	end
	return best
end
-- Whether this stop is still held (passed, and not left since).
function Routes.HeldStop(s)
	for _, q in ipairs(follow.held or {}) do
		if q.stop == s or (q.stop.x == s.x and q.stop.y == s.y) then return q end
	end
	return nil
end
-- Settles the stops you have left behind (you are at x, y), the held stop
-- given, or every one ("all": the route ends here).
function Routes.Settle(x, y, which)
	local held = follow.held
	local far, now, i = math.max(60, reach() * 1.2), GetTime(), 1
	while held and held[i] do
		local q = held[i]
		-- Still beside it a minute and a half on (out of any fight): settled all
		-- the same, so a loop of a few stops close together keeps going round.
		if which == "all" or which == q or (x and (dist({ px = x * follow.w, py = y * follow.h }, q.stop) > far or now - math.max(q.at, follow.foughtAt or 0) > 90)) then
			table.remove(held, i)
			if which == "all" and not q.had then
				Routes.Calib(-1, 0) -- you stopped on your way to it: not known
			else
				if ME.PickLog then ME.Call("Pick log stop", ME.PickLog.NotePass, ME.PickLog, follow.map, q.stop.x, q.stop.y, q.had) end
				Routes.noteStop(q.had, q.stop)
			end
		else
			i = i + 1
		end
	end
	Routes.TellLaps()
end

local function advance(passed)
	local stop = follow.route[follow.idx]
	if passed and not stop.via then
		local before = Routes.HeldStop(stop)
		if before then Routes.Settle(nil, nil, before) end
		if ME.PickLog then ME.Call("Pick log leg", ME.PickLog.StopPassed, ME.PickLog, follow, stop) end
		follow.held = follow.held or {}
		table.insert(follow.held, { stop = stop, had = follow.hadHerb == follow.idx, lap = follow.lap, at = GetTime() })
		follow.hadHerb = nil
		follow.passed = follow.passed + 1
		follow.lap.passed = follow.lap.passed + 1
		Routes.Calib(1, 0)
	end
	local n = #follow.route
	stepOn()
	-- Stops still regrowing are skipped (the way on is then worked out from you).
	local skipped = 0
	while skipped < n - 1 and regrowing(follow.route[follow.idx]) do
		skipped = skipped + 1
		stepOn()
	end
	follow.lap.skipped = follow.lap.skipped + skipped
	follow.skipped = (follow.skipped or 0) + skipped
	follow.dist, follow.live, follow.wp, follow.ptsRef, follow.stuck, follow.stray = nil, nil, 1, nil, nil, nil
	follow.direct = skipped > 0 or nil
	pointAt(follow.idx)
	if skipped > 0 and reroute then follow.rerouteAt = nil reroute() end
end

-- Steering along the walk: the corner to head for now (follow.wp) on the
-- walk into the stop you are heading to, or a walk from where you stand
-- (follow.live) after a drop, getting stuck or wandering off.
local CORNER = 9      -- yards: a corner counts as passed this close
local OVERLOOK = 0.6  -- share of reach: a stop this close counts even when the walk to it is long
local LINGER = 2      -- seconds in reach, not getting nearer along the walk, before a stop counts
local STRAY = 40      -- yards off the walk before it is worked out again from you
local function yd(x1, y1, x2, y2)
	local dx, dy = (x2 - x1) * follow.w, (y2 - y1) * follow.h
	return math.sqrt(dx * dx + dy * dy)
end
local function curPts()
	if follow.live then return follow.live end
	if follow.direct then return nil end
	local n = #follow.route
	local leg = follow.legs and follow.legs[(follow.idx - 2) % n + 1]
	return leg and leg.pts or nil
end
local function syncWp(x, y)
	local pts = curPts()
	follow.ptsRef, follow.wp = pts, 1
	if not pts or #pts == 0 then return end
	local best, bd = 1, math.huge
	for i, q in ipairs(pts) do
		local d = yd(x, y, q.x, q.y)
		if d < bd then best, bd = i, d end
	end
	-- Past the nearest corner already (nearer the next one than it is)?
	local nxt = pts[best + 1] or follow.route[follow.idx]
	if yd(x, y, nxt.x, nxt.y) < yd(pts[best].x, pts[best].y, nxt.x, nxt.y) then best = best + 1 end
	follow.wp = best
end
local function stepWp(x, y)
	local pts = curPts()
	if pts ~= follow.ptsRef then syncWp(x, y) pts = follow.ptsRef end
	if not pts then return end
	local wp = follow.wp or 1
	for i = math.min(#pts, wp + 4), wp, -1 do
		if yd(x, y, pts[i].x, pts[i].y) < CORNER then wp = i + 1 break end
	end
	follow.wp = wp
end
-- Where to head now, and the yards left to the stop along the walk.
local function aim(x, y)
	local s = follow.route[follow.idx]
	local pts = curPts()
	local wp = follow.wp or 1
	local target = (pts and pts[wp]) or s
	if not x then return target end
	local left = yd(x, y, target.x, target.y)
	if pts and pts[wp] then
		for i = wp, #pts - 1 do left = left + yd(pts[i].x, pts[i].y, pts[i + 1].x, pts[i + 1].y) end
		left = left + yd(pts[#pts].x, pts[#pts].y, s.x, s.y)
	end
	return target, left
end
Routes.Aim = function() if follow then return aim() end end
-- For the gathering overlay: what is being followed, and the walk ahead.
Routes.FollowState = function() return follow end
Routes.CurPts = function() if follow then return curPts() end end
Routes.Reach = function() return reach() end
Routes.StopName = function(s) return stopName(s) end
-- The legs drawn for the loop shown or followed.
function Routes:ShownLegs()
	if follow then return follow.route, follow.legs, follow.map end
	local p = self.plan
	local v = p and p.variants and p.variants[p.pick]
	return p and p.route, v and v.route == p.route and v.legs or nil, p and p.map
end

-- Yards from you to a stop of the route being followed (nil when elsewhere).
local function yardsTo(s)
	local map, x, y = ME.HerbMap.Here()
	if not follow or map ~= follow.map then return nil end
	return dist({ px = x * follow.w, py = y * follow.h }, s), x, y
end

function Routes:Start()
	local p = self.plan
	if not (p and p.route and #p.route >= 1) then ME:Print(("No %s route here yet: open /ce routes first."):format(label():lower())) return end
	local map, x, y = ME.HerbMap.Here()
	-- A shorter loop still on trial (an out-of-the-way stretch cut, its
	-- walks not yet checked): the checked loop is the one followed.
	local cur = p.variants and p.variants[p.pick]
	if cur and cur.refine and cur.refine.trial then abandonGround(p, cur) end
	if map ~= p.map then
		-- Another zone (picked from Where to farm): point the way to the loop.
		local s = p.route[1]
		local ok = ME.Providers:Waypoint(p.map, s.x, s.y, ("%s loop: %s"):format(label(), zoneName(p.map) or "zone"))
		ME:Print(("That loop is in %s.%s Press Start again when you get there."):format(zoneName(p.map) or "another zone",
			ok and " A waypoint marks its first stop." or ""))
		return
	end
	-- Begin at the stop nearest to you.
	local w, h = p.z.w, p.z.h
	local idx, bestD = 1, math.huge
	for i, s in ipairs(p.route) do
		local d = dist({ px = x * w, py = y * h }, s)
		if d < bestD then idx, bestD = i, d end
	end
	local v = p.variants and p.variants[p.pick]
	if v and v.route == p.route and not v.legs then self:Ground(p, v) end
	local m = p.z.kind or mode()
	local skill0 = self:SkillSum(m)
	follow = { mode = m, map = map, route = p.route, legs = v and v.route == p.route and v.legs or nil, idx = idx, passed = 0, found = 0, loops = 0,
		started = GetTime(), earned = 0, w = w, h = h, v = v, skillUp = p.z.skillUp or nil, est = p.gph or 0, skill0 = skill0,
		laps = {}, lap = newLap(), lapSteps = 0, walked = 0, qty = 0, rerouted = 0, overlooked = 0, offRoute = 0, skipped = 0 }
	self.lastRun = nil
	syncWp(x, y)
	pointAt(idx)
	ME:Print(("%s route started: %d stops, about %s a loop. Follow the arrow; a stop counts once you are within %d yd (%ss that are up show on your minimap). Click the arrow to skip a stop, right-click to stop."):format(
		label(m), herbStops(p.route), minutes(p.T), reach(), noun(m)))
	if v and (v.safety == "risky" or v.safety == "unchecked") then ME:Print(self:SafetyText(p.z, v)) end
	if ME.QoL and ME.QoL.ApplyNodeIcons and ME.db.qol.nodeIcons then ME.QoL:ApplyNodeIcons() end -- route arc on
	if ME.LiveNodes then ME.LiveNodes:RouteStarted() end
	ME:Fire("ROUTE_STARTED")
	self:CheckFindHerbs()
	self:RefreshHUD()
	self:Refresh()
end

-- Seconds farmed on a run: since Start, without the time you were away from
-- its zone or from the keyboard.
function Routes.RunSeconds(r)
	return math.max(0, (r.ended or GetTime()) - r.started - (r.away or 0))
end
-- Skill points gained on the run you follow.
function Routes.RunSkill()
	return (Routes:SkillSum(follow.mode) or follow.skill0 or 0) - (follow.skill0 or 0)
end

function Routes:Stop()
	if not follow then return end
	Routes.Settle(nil, nil, "all")
	local mins = Routes.RunSeconds(follow) / 60
	local live = ""
	if (follow.skipped or 0) > 0 then live = (" %d regrowing stops skipped."):format(follow.skipped) end
	local perH = mins >= 1 and (", %s/h"):format(ME.Value.Money(follow.earned / mins * 60)) or ""
	local gained = Routes.RunSkill()
	if gained > 0 then live = live .. (" %s +%d."):format(WORDS.prof[follow.mode] or "Skill", gained) end
	ME:Print(("%s route stopped: %d %ss gathered in %d min (%s%s), %d loop%s.%s"):format(label(follow.mode), follow.found, noun(follow.mode), mins + 0.5, ME.Value.Money(follow.earned), perH,
		follow.loops, follow.loops == 1 and "" or "s", live))
	self:RecordRun(follow, mins, gained)
	follow.ended, follow.gained = GetTime(), gained
	self.lastRun = follow
	-- What you gathered, most first.
	local got = {}
	for id, n in pairs(follow.herbs or {}) do got[#got + 1] = { id = id, n = n } end
	table.sort(got, function(a, b) return a.n > b.n end)
	if #got > 0 then
		local parts = {}
		for i = 1, math.min(6, #got) do parts[#parts + 1] = ("%dx %s"):format(got[i].n, (ME.Gather.NodeInfo(got[i].id)) or ME.Value.ItemName and ME.Value.ItemName(got[i].id) or ("item " .. got[i].id)) end
		ME:Print("  Gathered: " .. table.concat(parts, ", ") .. (#got > 6 and ", ..." or ""))
	end
	follow = nil
	ME:Fire("ROUTE_STOPPED")
	self:FindHerbsButton(false)
	self:RefreshHUD()
	self:Refresh()
	self:RefreshDetails()
end

function Routes:Skip()

	if not follow then return end
	advance(false)
	local map, x, y = ME.HerbMap.Here()
	if map == follow.map then syncWp(x, y) end
	self:RefreshHUD()
end

function Routes:Following() return follow ~= nil end
-- Key binding: stop the route, or start the one planned for this zone
-- (planning it first when there is none).
function Routes:StartOrStop()
	if follow then self:Stop() return end
	local map = ME.HerbMap.Here()
	if self.plan and self.plan.route and #self.plan.route > 0 and self.plan.map == map and not self.plan.busy then self:Start() return end
	if not map then ME:Print("No herb route here.") return end
	ME:Print("Working out the best herb loop here...")
	self:Plan(map)
	local tries, t = 0, nil
	t = ME.NewTicker(0.5, function()
		tries = tries + 1
		local p = self.plan
		-- Started by hand meanwhile: nothing more to do.
		if follow then t:Cancel() return end
		if p and p.map == map and not p.busy and p.route then
			t:Cancel()
			if #p.route > 0 then self:Start() else ME:Print("No herb loop worth running here yet (no known spots of herbs you can pick).") end
		elseif tries > 60 then
			t:Cancel()
		end
	end)
end
-- Current stop: index, stop, stops passed, herbs picked (nil when not following).
function Routes:Current()
	if not follow then return nil end
	return follow.idx, follow.route[follow.idx], follow.passed, follow.found
end

-- The walk into the stop worked out again from where you stand (after a
-- drop, getting stuck or wandering off); legs near a new drop or stuck
-- place are worked out again too.
local said = {}
local function sayOnce(key, text, gap)
	local now = GetTime()
	if said[key] and now - said[key] < (gap or 30) then return end
	said[key] = now
	ME:Print(text)
end
reroute = function()
	if not follow then return end
	-- Only on the route's own map (in a cave or another zone the position
	-- means nothing for it).
	local map, x, y = ME.HerbMap.Here()
	if not map or map ~= follow.map then return end
	local now = GetTime()
	if follow.rerouteAt and now - follow.rerouteAt < 8 then return end
	follow.rerouteAt = now
	follow.rerouted = (follow.rerouted or 0) + 1
	local f, idx = follow, follow.idx
	ME.Terrain:Path(map, { x = x, y = y }, follow.route[idx], function(res)
		if follow ~= f or follow.idx ~= idx or not res.ok then return end
		follow.live = res.pts
		local m, px, py = ME.HerbMap.Here()
		if m == follow.map then syncWp(px, py) end
		Routes:RefreshHUD()
	end, true)
end
local function redoLegsNear(mx, my)
	if not follow.legs then return end
	local p = Routes.plan
	local z = p and p.z
	if not (z and z.map == follow.map) then return end
	local route, legs, f = follow.route, follow.legs, follow
	for i = 1, #route do
		local poly = legPoly(route, legs, i)
		local near = false
		for k = 1, #poly - 1 do
			local a, b = poly[k], poly[k + 1]
			local dx, dy = (b.x - a.x) * f.w, (b.y - a.y) * f.h
			local dd = dx * dx + dy * dy
			local t = dd > 0 and math.max(0, math.min(1, (((mx - a.x) * f.w) * dx + ((my - a.y) * f.h) * dy) / dd)) or 0
			if yd(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, mx, my) < 30 then near = true break end
		end
		if near then
			Routes:LegPath(z, route[i], route[i % #route + 1], function(res)
				if follow == f and f.legs == legs then legs[i] = res end
			end)
		end
	end
end
local function onDrop(fx, fy)
	sayOnce("drop", "You dropped off a ledge there: it is remembered, and routes here keep away from it from now on.")
	redoLegsNear(fx, fy)
	reroute()
end
local function watchStuck(map, x, y, target)
	local now = GetTime()
	local speed = G("GetUnitSpeed") and tonumber(ME.Plain((GetUnitSpeed("player")))) or 0
	local fighting = G("UnitAffectingCombat") and ME.Plain(UnitAffectingCombat("player"))
	local d = yd(x, y, target.x, target.y)
	local st = follow.stuck
	local away = ME.Bool((ME.Try(G("UnitOnTaxi"), "player"))) or ME.Bool((ME.Try(G("UnitIsDeadOrGhost"), "player")))
	-- Stuck is running on the spot: riding off after another herb is not.
	if speed <= 0 or fighting or away or not st or st.target ~= target or now - st.seen > 2 or yd(x, y, st.x, st.y) > 15 then
		follow.stuck = { target = target, best = d, at = now, x = x, y = y, seen = now }
		return
	end
	st.seen = now
	if d < st.best - 4 then st.best, st.at = d, now return end
	if now - st.at > 10 then
		follow.stuck = nil
		if db().learnGround ~= false then ME.Terrain:Stuck(map, x, y) end
		sayOnce("stuck", "No way through there: remembered, and the way on is worked out again.")
		redoLegsNear(x, y)
		reroute()
	end
end
-- Off the walk for a while: work it out again from you (Polestar only).
local function watchStray(x, y, pts)
	if not (pts and #pts > 0 and ME.Terrain:Engine()) then follow.stray = nil return end
	local wp = follow.wp or 1
	local s = follow.route[follow.idx]
	local prev = pts[wp - 1] or follow.route[(follow.idx - 2) % #follow.route + 1]
	local nxt = pts[wp] or s
	local dx, dy = (nxt.x - prev.x) * follow.w, (nxt.y - prev.y) * follow.h
	local dd = dx * dx + dy * dy
	local t = dd > 0 and math.max(0, math.min(1, (((x - prev.x) * follow.w) * dx + ((y - prev.y) * follow.h) * dy) / dd)) or 0
	local off = yd(prev.x + (nxt.x - prev.x) * t, prev.y + (nxt.y - prev.y) * t, x, y)
	local now = GetTime()
	if off < STRAY then follow.stray = nil return end
	follow.stray = follow.stray or now
	if now - follow.stray > 4 then follow.stray = nil reroute() end
end

---------------------------------------------------------------------------
-- Your own loop: saved per zone, edited by hand
---------------------------------------------------------------------------
-- ME.root.savedLoops[map] = { s = { x1, y1, x2, y2, ... } (the herb stops,
-- four decimals), t = when saved, off = true while not used }. It is built
-- again from these stops whatever the prices or settings (the stops never
-- change by themselves), with no stops cut or reordered.
-- A loop keeps up to SAVED_STOPS stops: a safety limit on saved data and on
-- the walks worked out per loop (one per leg), far above any loop worth
-- running (a whole zone's best loop is rarely past 150).
local SAVED_STOPS, SAVED_ZONES = 300, 40
-- One saved loop per zone for each kind of route: herbs, ore, both.
local function savedLoops(m)
	local k = WORDS.saved[m or (follow and follow.mode) or mode()]
	ME.root[k] = ME.root[k] or {}
	return ME.root[k]
end
Routes.SavedLoops = savedLoops
local function r4(v) return tonumber(("%.4f"):format(v)) end
local function stopKey(s) return ("%.4f:%.4f"):format(s.x, s.y) end

function Routes:Saved(map) return map and savedLoops()[map] or nil end

-- Stops you left out by hand, per zone: Bigger never adds them back.
-- ME.root.routeOut[map] = { [stop key] = true }; Forget clears them.
local function leftOut(map)
	ME.root.routeOut = ME.root.routeOut or {}
	ME.root.routeOut[map] = ME.root.routeOut[map] or {}
	return ME.root.routeOut[map]
end

local NEAR_SPOT = 25 -- yards

-- The loop made of your saved stops, as a variant ("Saved").
function Routes:SavedVariant(z, set)
	local sv = savedLoops()[z.map]
	if type(sv) ~= "table" or type(sv.s) ~= "table" or #sv.s < 6 then return nil end
	local byKey = {}
	for _, s in ipairs(z.spots) do byKey[stopKey(s)] = s end
	local f = self:Active(z.map)
	local L = ME.LiveNodes
	local stops = {}
	-- A saved stop keeps its herbs when the spot it was made from is now
	-- known a few yards off (a GatherMate2 spot gives way to the one you
	-- picked yourself beside it): the nearest spot within NEAR_SPOT yards.
	local function nearSpot(x, y)
		local best, bd = nil, NEAR_SPOT * NEAR_SPOT
		local px, py = x * z.w, y * z.h
		for _, s in ipairs(z.spots) do
			local dx, dy = s.px - px, s.py - py
			local d = dx * dx + dy * dy
			if d <= bd then best, bd = s, d end
		end
		return best
	end
	for i = 1, #sv.s - 1, 2 do
		local x, y = tonumber(sv.s[i]), tonumber(sv.s[i + 1])
		if x and y then
			local sp = byKey[("%.4f:%.4f"):format(x, y)] or nearSpot(x, y)
			local probs = sp and sp.probs or {}
			local ev, pp = spotValue(z, { probs = probs }, set or {})
			local k = L and L:Factor(z.map, x, y, f) or 1
			stops[#stops + 1] = { x = x, y = y, px = x * z.w, py = y * z.h, probs = probs, ev = ev * k, pp = pp * k }
		end
	end
	if #stops < MIN_STOPS then return nil end
	local route, threat, bad = self:Detour(z, stops)
	local L_, T, copper, gph = self:Measure(z, route)
	local cx, cy = 0, 0
	for _, s in ipairs(stops) do cx, cy = cx + s.x, cy + s.y end
	local v = { route = route, L = L_, T = T, copper = copper, gph = gph, size = #stops, dropped = 0, cx = cx / #stops, cy = cy / #stops,
		threat = threat, bad = bad, vias = #route - #stops, stops = #stops, cutOut = 0, saved = true }
	v.safety = self:LoopSafety(z, v)
	v.place = compass(v.cx, v.cy)
	v.name = "Saved"
	return v
end

-- The loop a plan opens on: your saved one (unless set aside), else the
-- one near you (with routes.nearMe), else the best.
function Routes:DefaultPick(p)
	local vs = p and p.variants or {}
	local sv = p and savedLoops()[p.map]
	if sv and not sv.off then
		for i, v in ipairs(vs) do if v.saved then return i end end
	end
	if db().nearMe then
		for i, v in ipairs(vs) do if v.near then return i end end
	end
	for i, v in ipairs(vs) do if not v.saved then return i end end
	return 1
end

local function writeSaved(map, stops)
	local flat, extra = {}, 0
	for _, s in ipairs(stops) do
		if not s.via then
			if #flat < SAVED_STOPS * 2 then
				flat[#flat + 1] = r4(s.x)
				flat[#flat + 1] = r4(s.y)
			else
				extra = extra + 1
			end
		end
	end
	if extra > 0 then ME:Print(("This loop has more than %d stops: the first %d were saved, %d left off."):format(SAVED_STOPS, SAVED_STOPS, extra)) end
	local all = savedLoops()
	all[map] = { s = flat, t = time() }
	-- A few zones at most: the one saved longest ago goes.
	local n, oldest, oldT = 0, nil, nil
	for m, e in pairs(all) do
		n = n + 1
		if m ~= map and (not oldT or (e.t or 0) < oldT) then oldest, oldT = m, e.t or 0 end
	end
	if n > SAVED_ZONES and oldest then all[oldest] = nil end
end

-- Puts a freshly built saved variant into the plan, in place of the old one.
local function placeSaved(p, sv)
	for i = #p.variants, 1, -1 do
		local o = p.variants[i]
		if o.saved and not (follow and follow.route == o.route) then table.remove(p.variants, i) end
	end
	if #p.variants >= MAX_VARIANTS then
		for i = #p.variants, 1, -1 do
			if not p.variants[i].saved and not (follow and follow.route == p.variants[i].route) then table.remove(p.variants, i) break end
		end
	end
	table.insert(p.variants, 1, sv)
	return 1
end

local function refreshAll()
	Routes:Refresh()
	Routes:RefreshWorld()
	Routes:RefreshDetails()
	Routes:RefreshHUD()
end

-- The loop with these herb stops becomes your saved loop here and is
-- shown (and followed on, from the stop you were heading to, when you are
-- following it).
function Routes:EditLoop(stops)
	local p = self.plan
	if not (p and p.z and p.variants) then return false end
	local map = p.map
	writeSaved(map, stops)
	local sv = self:SavedVariant(p.z, p.set or {})
	if not sv then return false end
	if follow and follow.map == map then
		local old = follow.route
		local keep = {}
		for _, s in ipairs(sv.route) do if not s.via then keep[stopKey(s)] = true end end
		-- The next stop still in the loop, from where you were heading.
		local want
		for k = 0, #old - 1 do
			local s = old[(follow.idx - 1 + k) % #old + 1]
			if not s.via and keep[stopKey(s)] then want = stopKey(s) break end
		end
		local idx = 1
		for i, s in ipairs(sv.route) do if not s.via and stopKey(s) == want then idx = i break end end
		follow.route, follow.legs, follow.idx, follow.v = sv.route, nil, idx, sv
		if follow.lap then follow.lap.edited = true end
		local i = placeSaved(p, sv)
		-- The old followed loop is no longer followed: drop it from the tabs.
		for j = #p.variants, 2, -1 do if p.variants[j].route == old then table.remove(p.variants, j) end end
		p.pick = i
		p.route, p.L, p.T, p.copper, p.gph = sv.route, sv.L, sv.T, sv.copper, sv.gph
		self:Ground(p, sv)
		follow.legs = sv.legs
		follow.dist, follow.live, follow.wp, follow.ptsRef, follow.stuck, follow.stray, follow.direct = nil, nil, 1, nil, nil, nil, nil
		local m, x, y = ME.HerbMap.Here()
		if m == follow.map then syncWp(x, y) end
		pointAt(follow.idx)
		refreshAll()
	else
		self:Pick(placeSaved(p, sv))
	end
	return true
end

-- Whether the loop you follow is your saved loop for its zone (in use).
function Routes:FollowedSaved()
	if not follow then return false end
	local sv = savedLoops()[follow.map]
	return follow.v ~= nil and follow.v.saved == true and sv ~= nil and not sv.off
end

-- Saves the loop shown, as it is, for this zone.
function Routes:SaveLoop()
	local p = self.plan
	if follow and not (p and p.map == follow.map) then ME:Print("Open the routes window in this loop's zone first (/ce routes).") return end
	if not (p and p.route and herbStops(p.route) >= MIN_STOPS) then ME:Print("No loop to save here yet.") return end
	local v = p.variants and p.variants[p.pick]
	if v and v.saved and savedLoops()[p.map] and not savedLoops()[p.map].off then ME:Print("This loop is already your saved loop here.") return end
	if self:EditLoop(p.route) then
		ME:Print(("Loop saved for %s: %d stops. It stays as it is when prices or settings change; Forget in the routes window lets the best loop back."):format(zoneName(p.map) or "this zone", herbStops(p.route)))
	end
end

-- Shows your saved loop again (after another one was picked).
function Routes:UseSaved()
	local p = self.plan
	local sv = p and savedLoops()[p.map]
	if not sv then ME:Print("No saved loop for this zone.") return end
	sv.off = nil
	for i, v in ipairs(p.variants or {}) do
		if v.saved then if not follow then self:Pick(i) end return end
	end
	self:Plan(p.map)
end

-- Forgets the saved loop here: the best loop is worked out as before.
function Routes:ForgetSaved()
	local p = self.plan
	local map = p and p.map
	if not (map and savedLoops()[map]) then return end
	if follow and follow.map == map then ME:Print("Stop the route first, then forget the saved loop.") return end
	savedLoops()[map] = nil
	if ME.root.routeOut then ME.root.routeOut[map] = nil end
	for i = #(p.variants or {}), 1, -1 do if p.variants[i].saved then table.remove(p.variants, i) end end
	ME:Print("Saved loop forgotten: the best loop here is back.")
	if #(p.variants or {}) == 0 then self:Plan(map) return end
	self:Pick(self:DefaultPick(p))
end

-- Leaves one stop out of the loop for good (the loop is saved).
function Routes:RemoveStop(stop)
	local p = self.plan
	local route = (follow and follow.map == (p and p.map) and follow.route) or (p and p.route)
	if not (route and stop) or stop.via then return false end
	local out = {}
	for _, s in ipairs(route) do if not s.via and s ~= stop and stopKey(s) ~= stopKey(stop) then out[#out + 1] = s end end
	if #out < MIN_STOPS then ME:Print(("A loop needs at least %d stops."):format(MIN_STOPS)) return false end
	if not self:EditLoop(out) then return false end
	leftOut(p.map)[stopKey(stop)] = true
	ME:Print(("%s left out of this loop for good (saved for %s; Forget in the routes window undoes it)."):format(stopName(stop), zoneName(p.map) or "this zone"))
	return true
end

-- While following: the stop you are heading to, left out for good.
function Routes:LeaveOut()
	if not follow then ME:Print("Start a herb route first: this leaves the stop you are heading to out of the loop.") return false end
	if not (self.plan and self.plan.map == follow.map and self.plan.variants) then
		ME:Print("Open the routes window in this loop's zone first (/ce routes).")
		return false
	end
	local s = follow.route[follow.idx]
	if s.via then self:Skip() return false end
	return self:RemoveStop(s)
end

-- The known herb spot nearest you (not in the loop yet) goes into the
-- loop where it adds the least walking.
function Routes:AddNearest()
	local p = self.plan
	if not (p and p.z and p.route and #p.route >= 2) then ME:Print("No loop here yet.") return false end
	local map, x, y = ME.HerbMap.Here()
	if map ~= p.map then ME:Print("Go to this loop's zone to add the spot nearest you.") return false end
	local route = (follow and follow.map == map and follow.route) or p.route
	local inLoop = {}
	for _, s in ipairs(route) do inLoop[stopKey(s)] = true end
	local me = { px = x * p.z.w, py = y * p.z.h }
	local best, bd
	for _, s in ipairs(p.z.spots) do
		if not inLoop[stopKey(s)] then
			local d = dist(me, s)
			if d <= 250 and (not bd or d < bd) then best, bd = s, d end
		end
	end
	if not best then ME:Print("No known herb spot within 250 yd of you that is not in the loop already.") return false end
	local herbs = {}
	for _, s in ipairs(route) do if not s.via then herbs[#herbs + 1] = s end end
	local at, cost = #herbs + 1, nil
	for i = 1, #herbs do
		local a, b = herbs[i], herbs[i % #herbs + 1]
		local c = dist(a, best) + dist(best, b) - dist(a, b)
		if not cost or c < cost then at, cost = i + 1, c end
	end
	table.insert(herbs, at, { x = best.x, y = best.y, px = best.px, py = best.py, probs = best.probs })
	if not self:EditLoop(herbs) then return false end
	ME:Print(("Added the %s spot %d yd from you to this loop (saved for %s)."):format(stopName({ probs = best.probs }), bd + 0.5, zoneName(p.map) or "this zone"))
	return true
end

-- Bigger or smaller: the loop shown (any loop, built or saved) grows by
-- about a third, or shrinks by about a quarter, and is saved for the zone.
-- Bigger adds the known spots that bring the most for the walking they add
-- (each where it adds the least walking): only herbs the loop is for, never
-- spots in danger (with Avoid danger on) or stops you left out by hand.
-- Smaller drops the stops that bring the least for the walking they cost.
local GROW, SHRINK, MIN_EDGE = 1.33, 0.75, 20
Routes.GROW, Routes.SHRINK = GROW, SHRINK
local function herbList(route)
	local out = {}
	for _, s in ipairs(route) do if not s.via then out[#out + 1] = s end end
	return out
end
local function loopYards(stops)
	local n, L = #stops, 0
	if n < 2 then return 0 end
	for i = 1, n do L = L + dist(stops[i], stops[i % n + 1]) end
	return L
end
-- What a spot brings for the loop's herbs (live detection counted in).
local function stopWorth(z, s, set, f)
	local ev = spotValue(z, s, set)
	local L = ME.LiveNodes
	return ev * (L and L:Factor(z.map, s.x, s.y, f) or 1)
end

-- The new list of herb stops, or nil and why not.
function Routes:Resized(z, set, stops, bigger)
	local f = self:Active(z.map)
	local L0 = loopYards(stops)
	local out = {}
	for i, s in ipairs(stops) do out[i] = { x = s.x, y = s.y, px = s.px, py = s.py, probs = s.probs } end
	if bigger then
		if #out >= SAVED_STOPS then return nil, ("This loop already has the most stops a loop can keep (%d)."):format(SAVED_STOPS) end
		local inLoop, skip = {}, leftOut(z.map)
		for _, s in ipairs(out) do inLoop[stopKey(s)] = true end
		local safe = db().avoidDanger ~= false
		local cands = {}
		for _, s in ipairs(z.spots) do
			local key = stopKey(s)
			if not inLoop[key] and not skip[key] and not (safe and unsafe(z, threatAt(z.grid, s.px, s.py))) then
				local ev = stopWorth(z, s, set, f)
				if ev > 0 then cands[#cands + 1] = { s = s, ev = ev } end
			end
		end
		if #cands == 0 then return nil, "No other known spots of this loop's herbs to add here (left-out and dangerous spots are not added)." end
		-- Each candidate's cheapest place in the loop (the stop it goes after).
		local function place(c)
			local cost, after
			for i = 1, #out do
				local a, b = out[i], out[i % #out + 1]
				local d = dist(a, c.s) + dist(c.s, b) - dist(a, b)
				if not cost or d < cost then cost, after = d, a end
			end
			c.cost, c.after = cost, after
		end
		for _, c in ipairs(cands) do place(c) end
		local want, added = math.max(L0 * GROW, L0 + 1), 0
		while #out < SAVED_STOPS and #cands > 0 and (loopYards(out) < want or added < 2) do
			local bi, br
			for i, c in ipairs(cands) do
				local r = c.ev / math.max(MIN_EDGE, c.cost)
				if not br or r > br then bi, br = i, r end
			end
			local c = table.remove(cands, bi)
			local at = 1
			for i, s in ipairs(out) do if s == c.after then at = i break end end
			local a, b = out[at], out[at % #out + 1]
			local n = { x = c.s.x, y = c.s.y, px = c.s.px, py = c.s.py, probs = c.s.probs }
			table.insert(out, at + 1, n)
			added = added + 1
			-- Only the edge a-b changed: a-n and n-b replace it.
			for _, o in ipairs(cands) do
				if o.after == a then place(o)
				else
					local d1 = dist(a, o.s) + dist(o.s, n) - dist(a, n)
					local d2 = dist(n, o.s) + dist(o.s, b) - dist(n, b)
					if d1 < o.cost then o.cost, o.after = d1, a end
					if d2 < o.cost then o.cost, o.after = d2, n end
				end
			end
		end
		return out, nil, added
	end
	local floor = MIN_STOPS + 1
	if #out <= floor then return nil, ("This loop is as small as a loop gets (%d stops)."):format(#out) end
	local want, removed = L0 * SHRINK, 0
	while #out > floor and (loopYards(out) > want or removed < 1) do
		local wi, wr
		for i, st in ipairs(out) do
			local a, b = out[(i - 2) % #out + 1], out[i % #out + 1]
			local save = dist(a, st) + dist(st, b) - dist(a, b)
			local r = stopWorth(z, st, set, f) / math.max(MIN_EDGE, save)
			if not wr or r < wr then wi, wr = i, r end
		end
		table.remove(out, wi)
		removed = removed + 1
	end
	return out, nil, removed
end

-- Makes the loop shown (or followed) bigger (true) or smaller (false).
function Routes:Resize(bigger)
	local p = self.plan
	if not (p and p.z and p.route and herbStops(p.route) >= MIN_STOPS) then ME:Print("No loop here yet: open the routes window in a zone with herb spots (/ce routes).") return false end
	if p.busy then ME:Print("The loop is still being worked out; try again in a moment.") return false end
	if follow and follow.map ~= p.map then ME:Print("Open the routes window in this loop's zone first (/ce routes).") return false end
	local route = (follow and follow.route) or p.route
	local stops = herbList(route)
	local before, L0 = #stops, loopYards(stops)
	local new, why, n = self:Resized(p.z, p.set or {}, stops, bigger)
	if not new then ME:Print(why) return false end
	if not self:EditLoop(new) then return false end
	local v = p.variants and p.variants[p.pick]
	ME:Print(("Loop made %s: %d stops (was %d), %.1f km (was %.1f)%s. Saved for %s; Bigger / Smaller again to change it more, Forget for the automatic loop."):format(
		bigger and "bigger" or "smaller", #new, before, loopYards(new) / 1094, L0 / 1094,
		v and v.T and (", about " .. minutes(v.T)) or "", zoneName(p.map) or "this zone"))
	return true, n
end

---------------------------------------------------------------------------
-- Find Herbs: herbs that are up show on the minimap only with it on
---------------------------------------------------------------------------
-- Only read here: tracking is never changed by the add-on. While it is off
-- on a route, a small button casts Find Herbs when you click it.
-- Find Herbs for herb routes, Find Minerals for mining routes; a route of
-- both is happy with either (the game tracks one at a time).
local Track = {
	herb = { spell = 2383, icon = 133939, name = "Find Herbs", art = "inv_misc_flower_02", what = "herbs" },
	ore = { spell = 2580, icon = 136025, name = "Find Minerals", art = "spell_nature_earthquake", what = "veins" },
}
function Track.list()
	local m = (follow and follow.mode) or mode()
	if m == "ore" then return { Track.ore } end
	if m == "both" then return { Track.herb, Track.ore } end
	return { Track.herb }
end
function Track.name(t)
	local C = G("C_Spell")
	local n = C and C.GetSpellName and ME.Plain((ME.Try(C.GetSpellName, t.spell)))
	if type(n) ~= "string" and G("GetSpellInfo") then n = ME.Plain((ME.Try(GetSpellInfo, t.spell))) end
	return type(n) == "string" and n or t.name
end
-- The tracking the button casts: the first of the route's you know.
Track.cast = Track.herb
local function findHerbsName() return Track.name(Track.cast) end
local function trackingEntry(fn, i)
	local a, b, c, _, _, f = ME.Try(fn, i)
	if type(a) == "table" then return ME.Plain(a.name), ME.Plain(a.texture), ME.Bool(a.active), ME.Plain(a.spellID) end
	return ME.Plain(a), ME.Plain(b), ME.Bool(c), ME.Plain(f)
end
function Track.isArt(t, tex)
	if tex == t.icon then return true end
	return type(tex) == "string" and tex:lower():find(t.art, 1, true) ~= nil
end
-- One tracking spell: true on, false known and off, nil unknown.
function Track.on(t)
	local isArt = Track.isArt
	if not ME.Gather.Learned(t == Track.ore and "ore" or "herb") then return nil end
	local known = G("IsPlayerSpell") and ME.Try(IsPlayerSpell, t.spell)
	if known == nil and G("IsSpellKnown") then known = ME.Try(IsSpellKnown, t.spell) end
	if known ~= nil and not ME.Bool(known, true) then return nil end
	local name = Track.name(t)
	local C = G("C_Minimap")
	local num = (C and C.GetNumTrackingTypes) or G("GetNumTrackingTypes")
	local info = (C and C.GetTrackingInfo) or G("GetTrackingInfo")
	if num and info then
		local n = tonumber(ME.Plain((ME.Try(num)))) or 0
		for i = 1, math.min(n, 40) do
			local nm, tex, active, spell = trackingEntry(info, i)
			if spell == t.spell or (nm ~= nil and nm == name) or isArt(t, tex) then return active and true or false end
		end
		if n > 0 then return nil end
	end
	local tt = G("GetTrackingTexture")
	if tt then return isArt(t, ME.Plain((ME.Try(tt)))) end
	return nil
end
-- true: the route's tracking is on (Find Herbs, Find Minerals, or either
-- for both); false: you have it and it is off; nil: not learned, or the
-- game does not say.
function Routes:FindHerbsOn()
	local any
	for _, t in ipairs(Track.list()) do
		local on = Track.on(t)
		if on then Track.cast = t return true end
		if on == false and any == nil then any = false Track.cast = t end
	end
	return any
end

-- The click-to-cast button (made and shown out of combat only).
local herbBtn
local function buildHerbButton()
	herbBtn = CreateFrame("Button", "ClassEverythingFindHerbs", UIParent, "SecureActionButtonTemplate")
	herbBtn:SetSize(160, 26)
	ME.SecureClicks(herbBtn)
	herbBtn:SetAttribute("type", "spell")
	herbBtn:SetAttribute("spell", findHerbsName())
	ME:MakeMovable(herbBtn, "findherbs", "Find Herbs / Minerals button", "TOP", 0, -446)
	FX.Glass(herbBtn, 0.35, 0.8, 0.45, { tint = 40 })
	herbBtn.icon = herbBtn:CreateTexture(nil, "ARTWORK")
	herbBtn.icon:SetSize(18, 18)
	herbBtn.icon:SetPoint("LEFT", 5, 0)
	herbBtn.icon:SetTexture(Track.cast.icon)
	herbBtn.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	herbBtn.text = herbBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(herbBtn.text, 11)
	herbBtn.text:SetTextColor(0.5, 1, 0.55)
	herbBtn.text:SetJustifyH("LEFT")
	herbBtn.text:SetWordWrap(false)
	herbBtn.text:SetPoint("LEFT", herbBtn.icon, "RIGHT", 5, 0)
	herbBtn.text:SetPoint("RIGHT", -5, 0)
	herbBtn.text:SetText("Turn on " .. findHerbsName())
	herbBtn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(findHerbsName())
		GameTooltip:AddLine(("Click to cast it: %s that are up then show on your minimap. It takes the place of any other tracking you have on."):format(Track.cast.what), 1, 1, 1, true)
		GameTooltip:Show()
	end)
	herbBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
	herbBtn:Hide()
end
local herbPending
function Routes:FindHerbsButton(show)
	if InCombatLockdown() then
		-- A secure button: shown or hidden after the fight (once).
		if not herbPending then
			herbPending = true
			ME:AfterCombat(function()
				herbPending = nil
				Routes:FindHerbsButton(follow ~= nil and Routes:FindHerbsOn() == false)
			end)
		end
		return
	end
	if show and not herbBtn then buildHerbButton() end
	if show and herbBtn then
		-- Out of combat here: the spell can follow the route's kind.
		herbBtn:SetAttribute("spell", findHerbsName())
		herbBtn.icon:SetTexture(Track.cast.icon)
		herbBtn.text:SetText("Turn on " .. findHerbsName())
	end
	if herbBtn then herbBtn:SetShown(show and true or false) end
end

-- At the start of a route and now and then on it: Find Herbs off is said
-- once a session, and the button shows until it is on.
local findSaid = false
function Routes:CheckFindHerbs()
	local on = self:FindHerbsOn()
	local show = follow ~= nil and on == false
	if show and not findSaid then
		findSaid = true
		ME:Print(("%s is off, so %s that are up do not show on your minimap. Click the |cff73ff80Turn on %s|r button that came up to cast it (tracking is never changed for you)."):format(findHerbsName(), Track.cast.what, findHerbsName()))
	end
	if show ~= (herbBtn ~= nil and herbBtn:IsShown()) then self:FindHerbsButton(show) end
	return on
end

---------------------------------------------------------------------------
-- Run history: what each run brought against what was expected
---------------------------------------------------------------------------
local HISTORY = 50
local function history()
	ME.root.runHistory = ME.root.runHistory or {}
	return ME.root.runHistory
end
Routes.History = history

function Routes:RecordRun(f, mins, gained)
	if not f or (mins < 1 and (f.found or 0) == 0) then return end
	local h = history()
	h[#h + 1] = {
		map = f.map, t = time(), min = math.floor(mins * 10 + 0.5) / 10, loops = f.loops or 0, herbs = f.found or 0,
		gold = math.floor(f.earned or 0), est = not f.skillUp and math.floor(f.est or 0) or nil,
		skill = f.skillUp and true or nil, estPts = f.skillUp and math.floor((f.est or 0) * 10 + 0.5) / 10 or nil,
		pts = (gained or 0) > 0 and gained or nil, stops = f.passed or 0,
		qty = f.qty, walked = f.walked and math.floor(f.walked) or nil,
		kind = f.mode ~= "herb" and f.mode or nil,
	}
	-- Each finished loop: seconds, picks, herbs, copper (up to 30 a run).
	local laps = f.laps or {}
	if #laps > 0 then
		local list = {}
		for i = math.max(1, #laps - 29), #laps do
			local l = laps[i]
			list[#list + 1] = { math.floor(l.dur + 0.5), l.picks, l.qty, math.floor(l.gold) }
		end
		h[#h].laps = list
	end
	while #h > HISTORY do table.remove(h, 1) end
end

-- The last runs on a map, newest first.
-- Runs of the kind shown (herbs, ore or both) count for each other only.
local function runKind() return (follow and follow.mode) or mode() end
local function sameKind(r, m) return (r.kind or "herb") == (m or runKind()) end
function Routes:RunsOn(map, n)
	local out = {}
	local h = history()
	for i = #h, 1, -1 do
		if h[i].map == map and sameKind(h[i]) then out[#out + 1] = h[i] end
		if #out >= (n or 5) then break end
	end
	return out
end

-- How the gold runs here did against the estimate: actual / estimate, runs.
function Routes:EstimateScore(map)
	local act, est, n = 0, 0, 0
	for _, r in ipairs(history()) do
		if r.map == map and sameKind(r) and not r.skill and (r.est or 0) > 0 and (r.min or 0) >= 3 then
			act, est, n = act + r.gold / r.min * 60, est + r.est, n + 1
		end
	end
	if n == 0 or est <= 0 then return nil, 0 end
	return act / est, n
end

-- The run for the stats panel: the one you follow (live), else the last
-- one this session; nil before any. Fields as follow's.
function Routes:RunStats()
	return follow or self.lastRun, follow ~= nil
end

-- Every run saved on a map (or all maps): runs, loops, herbs, minutes,
-- copper, best gold an hour, best loop seconds.
function Routes:Totals(map, kind)
	local t = { runs = 0, loops = 0, herbs = 0, picks = 0, min = 0, gold = 0, bestGph = 0, bestLap = nil, walked = 0 }
	for _, r in ipairs(history()) do
		if (not map or r.map == map) and sameKind(r, kind) then
			t.runs, t.loops = t.runs + 1, t.loops + (r.loops or 0)
			t.picks, t.herbs = t.picks + (r.herbs or 0), t.herbs + (r.qty or r.herbs or 0)
			t.min, t.gold, t.walked = t.min + (r.min or 0), t.gold + (r.gold or 0), t.walked + (r.walked or 0)
			if not r.skill and (r.min or 0) >= 3 then t.bestGph = math.max(t.bestGph, (r.gold or 0) / r.min * 60) end
			for _, l in ipairs(r.laps or {}) do
				if not t.bestLap or l[1] < t.bestLap then t.bestLap = l[1] end
			end
		end
	end
	return t
end

local findTick = 0
local function followTick()
	watchSpeed()
	if not follow then return end
	findTick = findTick + 1
	if findTick >= 40 then findTick = 0 Routes:CheckFindHerbs() end
	local map, x, y = ME.HerbMap.Here()
	-- Time away from the route's zone or from the keyboard is not farming.
	local now = GetTime()
	local out = map ~= follow.map or ME.Bool((ME.Try(G("UnitIsAFK"), "player")))
	if out or follow.out then
		local gap = now - (follow.tickAt or now)
		follow.away, follow.lap.away = (follow.away or 0) + gap, (follow.lap.away or 0) + gap
	end
	follow.out, follow.tickAt = out, now
	if map ~= follow.map then Routes:RefreshHUD() return end
	if ME.Bool((ME.Try(G("UnitAffectingCombat"), "player"))) then follow.foughtAt = now end
	Routes.Settle(x, y)

	-- Yards walked (jumps of more than 60 yd between ticks are not walking).
	local lx, ly = follow.lastX, follow.lastY
	if lx then
		local dx, dy = (x - lx) * follow.w, (y - ly) * follow.h
		local d = math.sqrt(dx * dx + dy * dy)
		if d < 60 then follow.walked = follow.walked + d follow.lap.walked = follow.lap.walked + d end
	end
	follow.lastX, follow.lastY = x, y
	local ev, fx, fy = ME.Terrain:Track(map, x, y, follow.w, follow.h)
	if ev == "drop" then onDrop(fx, fy) end
	stepWp(x, y)
	local s = follow.route[follow.idx]
	local target, left = aim(x, y)
	local d = dist({ px = x * follow.w, py = y * follow.h }, s)
	follow.dist = left
	-- Close enough to see whether its herb is up. When the walk there is
	-- much longer than the gap (you stand on a ledge or cliff above it, or
	-- across a ravine), it still counts if you are well inside reach, or
	-- once you stay in reach for a moment without getting nearer along the
	-- walk (looking down at it): no walking down among its mobs to check.
	local R = reach()
	local near, short, over = d <= R, left <= R * 1.6, false
	if near and not short then
		local ln = follow.linger
		if d <= R * OVERLOOK then
			over = true
		elseif not ln or ln.idx ~= follow.idx or left < ln.left - 5 then
			follow.linger = { idx = follow.idx, left = left, at = GetTime() }
		elseif GetTime() - ln.at >= LINGER then
			over = true
		end
	else
		follow.linger = nil
	end
	if near and (short or over) and Routes.HeldStop(s) then
		follow.linger = nil -- passed already, and you have not left it since
	elseif near and (short or over) then
		advance(true)
		follow.linger = nil
		if over then
			follow.overlooked = (follow.overlooked or 0) + 1
			sayOnce("overlook", ("Stop counted from up here (%d yd away; the walk down is %d yd). If its herb is up it shows on your minimap; the arrow leads on from where you stand."):format(d + 0.5, left + 0.5), 300)
			follow.rerouteAt = nil
			reroute()
		end
		syncWp(x, y)
	else
		watchStuck(map, x, y, target)
		watchStray(x, y, curPts())
	end
	Routes:RefreshHUD()
end

-- The loop a pick belongs to: that of the stop you are at. Reaching the last
-- stop of a loop closes it, and its herb is picked a moment later.
function Routes.LapFor()
	local q = Routes.HeldAt()
	return q and q.lap or follow.lap
end

-- What comes along with a pick (Swiftthistle, stones, gems, a bonus Black
-- Lotus): its worth counts on the run and in the pick list, but it is not a
-- pick.
local function onExtra(id, qty)
	if not follow then return end
	local kind = ME.Mining.IsExtra(id) and "ore" or "herb"
	if not KINDS[follow.mode][kind] then return end
	local worth = (Routes:Price(id)) * (qty or 1)
	follow.earned = follow.earned + worth
	follow.herbs = follow.herbs or {}
	follow.herbs[id] = (follow.herbs[id] or 0) + (qty or 1)
	local lap = Routes.LapFor()
	lap.gold = lap.gold + worth
	lap.herbs[id] = (lap.herbs[id] or 0) + (qty or 1)
	lap.extra = (lap.extra or 0) + (qty or 1)
end

local function onHerb(id, qty)
	local kind = ME.Gather.KindOf(id)
	if not kind then return onExtra(id, qty) end
	local s = stats()
	s[id] = s[id] or { picks = 0, qty = 0 }
	s[id].picks = s[id].picks + 1
	s[id].qty = s[id].qty + (qty or 1)
	if follow and KINDS[follow.mode][kind] then
		follow.found = follow.found + 1
		-- The stop it grew at: one you passed and have not left yet (the nearest
		-- not picked at), else the one you head for.
		local head = follow.route[follow.idx]
		local q = Routes.HeldAt(true)
		local d = not q and yardsTo(head) or nil
		local atHead = d ~= nil and not head.via and d <= Routes.PICK_YARDS
		-- How often a stop has a herb counts only those (not herbs chased off
		-- the loop, at a stop skipped as regrowing, or in another zone).
		if q or atHead then
			Routes.Calib(0, 1)
			Routes.NoteRarePick(id)
		else
			local map, x, y = ME.HerbMap.Here()
			local near = false
			for _, st in ipairs(map == follow.map and follow.route or {}) do
				if not st.via and dist({ px = x * follow.w, py = y * follow.h }, st) <= math.max(Routes.PICK_YARDS, reach()) then near = true break end
			end
			if not near then follow.offRoute = (follow.offRoute or 0) + 1 end
		end
		local worth = (Routes:Price(id)) * (qty or 1)
		follow.earned = follow.earned + worth
		follow.herbs = follow.herbs or {}
		follow.herbs[id] = (follow.herbs[id] or 0) + (qty or 1)
		follow.qty = (follow.qty or 0) + (qty or 1)
		local lap = q and q.lap or Routes.LapFor()
		lap.picks, lap.qty, lap.gold = lap.picks + 1, lap.qty + (qty or 1), lap.gold + worth
		lap.herbs[id] = (lap.herbs[id] or 0) + (qty or 1)
		if q or atHead then lap.atStop = lap.atStop + 1 end
		if q then
			q.had = true
		elseif d and d <= math.max(Routes.PICK_YARDS, reach()) then
			-- Picked at the stop you head for (spots from other sources sit a
			-- little off): on you go.
			if atHead then follow.hadHerb = follow.idx end
			advance(true)
		end
		Routes:RefreshHUD()
	end
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local win, map, rows = nil, nil, {}
local W, MAPW, MAPH, ROW = 460, 436, 290, 30
local dots, lines, shades, warns = {}, {}, {}, {}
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
-- Rates of the plan shown, or of Where to farm, in their mode.
local function planSkill() local p = Routes.plan return p and p.z and p.z.skillUp or false end
local function planRate(g) return rate(g, planSkill()) end
local function farmRate(g) return rate(g, Routes.farm and Routes.farm.skillUp) end
local function rateLabel(skill) return skill and "Skill points per hour" or "Gold per hour" end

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
		GameTooltip:AddDoubleLine(row.kind == "ore" and "Ore per vein" or "Herbs per pick", ("%.1f%s"):format(row.yield, row.ownYield and "" or " (assumed)"), 1, 1, 1, 1, 1, 1)
		if (row.extra or 0) >= 1 then
			GameTooltip:AddDoubleLine(row.kind == "ore" and "Stones and gems, a vein" or "Finds and the odd lotus, a pick", money(row.extra), 1, 1, 1, 1, 1, 1)
		end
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
	win = CreateFrame("Frame", "ClassEverythingRoutes", UIParent)
	win:SetSize(W, 600)
	win:SetFrameStrata("HIGH")
	win:SetClampedToScreen(true)
	ME:MakeMovable(win, "routes", "Gathering routes", "CENTER", 260, 20)
	if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingRoutes") end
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
	-- Shift-click a stop on the map: leave it out of the loop (saved).
	map:EnableMouse(true)
	map:SetScript("OnMouseUp", function(_, button) ME.Call("routes map click", Routes.MapClick, Routes, button) end)
	map:SetScript("OnEnter", function(self)
		local p = Routes.plan
		if not (p and p.route and #p.route > 0) then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Shift-click a stop to leave it out of the loop (the loop is then saved for this zone).", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	map:SetScript("OnLeave", function() GameTooltip:Hide() end)
	map.empty = fs(map, 12, 0.75, 0.75, 0.75)
	map.empty:SetPoint("CENTER")
	map.empty:SetWidth(MAPW - 40)
	map.empty:SetWordWrap(true)
	map.empty:SetJustifyH("CENTER")

	-- The loops on offer: best, near you, other areas.
	win.tabs = {}
	local TW = (MAPW - 3 * 4) / 4
	for i = 1, 4 do
		local b = FX.Button(win, "", TW, 30, { tab = true, accent = { 0.35, 0.8, 0.45 } })
		b:SetPoint("TOPLEFT", map, "BOTTOMLEFT", (i - 1) * (TW + 4), -4)
		b.name = fs(b, 11)
		b.name:SetPoint("TOPLEFT", 6, -3)
		b.name:SetPoint("TOPRIGHT", -6, -3)
		b.name:SetJustifyH("CENTER")
		b.sub = fs(b, 10, 1, 0.82, 0.25)
		b.sub:SetPoint("BOTTOMLEFT", 6, 4)
		b.sub:SetPoint("BOTTOMRIGHT", -6, 4)
		b.sub:SetJustifyH("CENTER")
		b:SetScript("OnClick", function() if not follow then Routes:Pick(i) end end)
		b:SetScript("OnEnter", function(self)
			local p = Routes.plan
			local v = p and p.variants and p.variants[i]
			if not v then return end
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
			GameTooltip:AddLine(("%s  -  %s of the zone"):format(v.name, v.place))
			GameTooltip:AddDoubleLine(rateLabel(planSkill()), planRate(v.gph), 1, 1, 1, 1, 0.82, 0.25)
			GameTooltip:AddDoubleLine("Stops", ("%d (%d left out as not worth the detour)"):format(herbStops(v.route), v.dropped), 1, 1, 1, 1, 1, 1)
			if v.saved then GameTooltip:AddLine("Your saved loop: it stays as you made it.", 0.5, 1, 0.55, true) end
			local st = v.safety and Routes.SAFETY[v.safety]
			if st then GameTooltip:AddDoubleLine("For you", st[4], 1, 1, 1, st[1], st[2], st[3]) end
			GameTooltip:AddDoubleLine("Loop", ("%.1f km, %s"):format(v.L / 1094, minutes(v.T)), 1, 1, 1, 1, 1, 1)
			if v.near then GameTooltip:AddLine("Starts where you are.", 0.5, 1, 0.55) end
			GameTooltip:AddLine(follow and "Stop the route to switch loops." or "Click to show this loop; Start follows the one shown.", 0.7, 0.7, 0.7, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		b:Hide()
		win.tabs[i] = b
	end

	win.summary = fs(win, 13, 1, 0.82, 0.25)
	win.summary:SetPoint("TOPLEFT", map, "BOTTOMLEFT", 2, -42)
	win.summary:SetWidth(MAPW - 124)
	win.summary:SetHeight(17) -- one line, even when empty: the note stays clear of the buttons
	win.summary:SetJustifyV("MIDDLE")
	win.summary:SetWordWrap(false)
	-- Bigger / Smaller: the loop shown grows or shrinks (and is saved).
	local function sizeButton(text, bigger, tip)
		local b = FX.Button(win, text, 58, 18)
		b:SetScript("OnClick", function() ME.Call("routes resize", Routes.Resize, Routes, bigger) end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(text .. " loop")
			GameTooltip:AddLine(tip, 1, 1, 1, true)
			GameTooltip:AddLine("Works on the loop shown, also while you follow it. The loop is then saved for this zone; Forget brings the automatic loop back.", 0.7, 0.7, 0.7, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		return b
	end
	win.bigger = sizeButton("Bigger", true, "About a third longer: adds the known spots of this loop's herbs that bring the most for the walking they add. Never spots in danger or stops you left out.")
	win.smaller = sizeButton("Smaller", false, "About a quarter shorter: drops the stops that bring the least for the walking they cost.")
	-- Beside the summary line, wherever it sits (higher when there are no loop tabs).
	win.smaller:SetPoint("LEFT", win.summary, "RIGHT", 4, 0)
	win.bigger:SetPoint("LEFT", win.smaller, "RIGHT", 4, 0)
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

	win.start = FX.Button(win, "Start route", 110, 24, { accent = { 0.35, 0.8, 0.45 } })
	win.start:SetPoint("BOTTOMLEFT", 12, 12)
	win.start:SetScript("OnClick", function() if follow then Routes:Stop() else Routes:Start() end end)
	win.rebuild = FX.Button(win, "Rebuild", 80, 24)
	win.rebuild:SetPoint("LEFT", win.start, "RIGHT", 8, 0)
	win.rebuild:SetScript("OnClick", function() Routes:Plan() end)
	win.details = FX.Button(win, "Details", 90, 24)
	win.details:SetPoint("LEFT", win.rebuild, "RIGHT", 8, 0)
	win.details:SetScript("OnClick", function() Routes:ToggleDetails() end)
	win.chat = FX.Button(win, "To chat", 64, 24)
	win.chat:SetPoint("LEFT", win.details, "RIGHT", 8, 0)
	win.chat:SetScript("OnClick", function() Routes:Announce() end)
	win.chat:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Tell me in chat")
		GameTooltip:AddLine("Prints the best herbs here and the loop's numbers in your chat window (only you see it).", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	win.chat:SetScript("OnLeave", function() GameTooltip:Hide() end)
	win.farm = FX.Button(win, "Where to farm", 104, 22, { accent = { 0.35, 0.8, 0.45 } })
	win.farm:SetPoint("RIGHT", win, "TOPRIGHT", -34, -20)
	win.farm:SetScript("OnClick", function() Routes:ToggleFarm() end)
	win.farm:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("Where to farm herbs")
		GameTooltip:AddLine(("Every zone's best loop for your level, side and %s skill, best gold per hour first."):format(WORDS.prof[mode()]), 1, 1, 1, true)
		GameTooltip:Show()
	end)
	win.farm:SetScript("OnLeave", function() GameTooltip:Hide() end)
	win.stats = FX.Button(win, "Stats", 52, 24)
	win.stats:SetPoint("LEFT", win.chat, "RIGHT", 8, 0)
	win.stats:SetScript("OnClick", function() if ME.RouteStats then ME.RouteStats:Toggle() end end)
	win.stats:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("Route stats")
		GameTooltip:AddLine("The run live: loop times, the herbs you pick, gold, and (More) every number kept, the loops and all runs here (/ce routes stats).", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	win.stats:SetScript("OnLeave", function() GameTooltip:Hide() end)
	-- Skill-up mode: rate by Herbalism skill points an hour instead of gold.
	-- (at the right of the herb list's heading)
	win.mode = FX.Button(win, "Skill-up mode", 96, 18, { accent = { 1, 0.5, 0.25 } })
	win.mode:SetPoint("BOTTOMRIGHT", win.list, "TOPRIGHT", -2, 1)
	win.mode:SetScript("OnClick", function() ME.Call("routes skill-up", Routes.ToggleSkillUp, Routes) end)
	win.mode:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("Skill-up mode")
		GameTooltip:AddLine(("Rates %ss, loops and Where to farm by %s skill points an hour instead of gold: orange gives a point a pick, yellow most picks, green now and then, grey none."):format(noun(), WORDS.prof[mode()]), 1, 1, 1, true)
		GameTooltip:AddLine(db().skillUp and "On: click for gold again." or ("Off: click to level %s."):format(WORDS.prof[mode()]), 0.5, 1, 0.55, true)
		GameTooltip:Show()
	end)
	win.mode:SetScript("OnLeave", function() GameTooltip:Hide() end)
	-- Herbs, ore or both (only when you know Herbalism and Mining).
	win.kind = FX.Button(win, "Herbs", 84, 18, { accent = { 0.85, 0.72, 0.45 } })
	win.kind:SetPoint("RIGHT", win.mode, "LEFT", -4, 0)
	win.kind:SetScript("OnClick", function() ME.Call("routes kind", Routes.CycleKind, Routes) end)
	win.kind:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("What to gather")
		GameTooltip:AddLine("Herbs, ore, or both in one loop. Each keeps its own saved loops and numbers.", 1, 1, 1, true)
		GameTooltip:AddLine(follow and "Stop the route to change it." or "Click for the next one.", 0.5, 1, 0.55, true)
		GameTooltip:Show()
	end)
	win.kind:SetScript("OnLeave", function() GameTooltip:Hide() end)
	-- Your own loop: save it, use it, forget it, add or leave out stops.
	local function loopButton(text, w, fn, tip)
		local b = FX.Button(win, text, w, 22)
		b:SetScript("OnClick", function() ME.Call("routes loop", fn) end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(text)
			GameTooltip:AddLine(tip, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		return b
	end
	win.save = loopButton("Save loop", 76, function() Routes:SaveLoop() end,
		"Keeps this loop for the zone, as it is: it no longer changes when prices or settings do, and opens first next time (also after a reload).")
	win.save:SetPoint("BOTTOMLEFT", 12, 42)
	win.useSaved = loopButton("Use saved", 76, function() Routes:UseSaved() end, "Shows your saved loop for this zone again.")
	win.useSaved:SetPoint("LEFT", win.save, "RIGHT", 3, 0)
	win.forget = loopButton("Forget", 60, function() Routes:ForgetSaved() end, "Forgets your saved loop here: the best loop is worked out again.")
	win.forget:SetPoint("LEFT", win.useSaved, "RIGHT", 3, 0)
	win.addNear = loopButton("Add spot near me", 112, function() Routes:AddNearest() end,
		"Adds the known herb spot nearest you (within 250 yd) to the loop, where it adds the least walking. The loop is saved.")
	win.addNear:SetPoint("LEFT", win.forget, "RIGHT", 3, 0)
	win.leaveOut = loopButton("Leave stop out", 100, function() Routes:LeaveOut() end,
		"While following: leaves the stop you are heading to out of the loop for good (or shift-click the arrow, or shift-click a stop on the map). The loop is saved.")
	win.leaveOut:SetPoint("LEFT", win.addNear, "RIGHT", 3, 0)
	win:HookScript("OnHide", function() if Routes.detailsFrame then Routes.detailsFrame:Hide() end end)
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
	for _, w in ipairs(warns) do w:Hide() end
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
	-- Danger in red: elite camps and mobs well above you, kept away from.
	if z.grid then
		local used = 0
		for _, th in ipairs(z.grid.threats) do
			if th.t >= z.level + 4 and used < 300 then
				used = used + 1
				local w = warns[used]
				if not w then
					w = map.canvas:CreateTexture(nil, "ARTWORK", nil, 1)
					w:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
					warns[used] = w
				end
				local size = math.max(4, th.r * 2 * view.w / z.w)
				w:SetSize(size, size)
				if th.elite then w:SetVertexColor(1, 0.12, 0.1, 0.32) else w:SetVertexColor(1, 0.5, 0.1, 0.25) end
				w:ClearAllPoints()
				local mx, my = mapPoint(th.x, th.y)
				w:SetPoint("CENTER", map.canvas, "TOPLEFT", mx, my)
				w:Show()
			end
		end
	end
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
	local v = p.variants and p.variants[p.pick]
	local legs = v and v.route == route and v.legs or nil
	local used = 0
	for i = 1, (n >= 2) and n or 0 do
		-- Each leg as walked: round cliffs where the ground is known.
		local poly = legPoly(route, legs, i)
		local leg = legs and legs[i]
		for k = 1, #poly - 1 do
			local a, b = poly[k], poly[k + 1]
			used = used + 1
			local l, sh = lines[used], shades[used]
			if not l then
				-- A dark line under each so the loop reads on the map art.
				sh = map.canvas:CreateLine(nil, "ARTWORK", nil, 0)
				sh:SetThickness(5)
				sh:SetColorTexture(0, 0, 0, 0.55)
				shades[used] = sh
				l = map.canvas:CreateLine(nil, "ARTWORK", nil, 1)
				l:SetThickness(2.5)
				lines[used] = l
			end
			local ax, ay = mapPoint(a.x, a.y)
			local bx, by = mapPoint(b.x, b.y)
			for _, x in ipairs({ sh, l }) do
				x:SetStartPoint("TOPLEFT", map.canvas, ax, ay)
				x:SetEndPoint("TOPLEFT", map.canvas, bx, by)
			end
			-- No walk found (or one still passing danger): red, take care.
			if leg and (leg.ok == false or leg.risky) then l:SetColorTexture(1, 0.35, 0.3, 0.9) else l:SetColorTexture(1, 0.82, 0.25, 0.9) end
			sh:Show()
			l:Show()
		end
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
		-- To the next corner of the walk (or the stop).
		local t = aim()
		local tx, ty = mapPoint(t.x, t.y)
		map.leg:SetStartPoint("TOPLEFT", map.canvas, mx, my)
		map.leg:SetEndPoint("TOPLEFT", map.canvas, tx, ty)
		map.leg:Show()
	else
		map.next:Hide()
		map.leg:Hide()
	end
end

-- One line on how safe the loop shown is, coloured.
function Routes:SafetyText(z, v)
	if db().avoidDanger == false then return "|cff999999Elite camps are not checked (option off).|r" end
	if not z.grid or (not z.grid.questie and (not v or v.safety == "unchecked")) then
		return "|cffff9933Unchecked: no mob data for this zone. Install Questie (QuestieDB) so loops keep away from elite camps; elites you see on nameplates are remembered too.|r"
	end
	local bits = {}
	if (z.unsafeSpots or 0) > 0 then bits[#bits + 1] = ("%d spots near elites or high mobs left out"):format(z.unsafeSpots) end
	if v and (v.vias or 0) > 0 then bits[#bits + 1] = ("goes around danger at %d turning point%s"):format(v.vias, v.vias == 1 and "" or "s") end
	local extra = #bits > 0 and (" (" .. table.concat(bits, "; ") .. ")") or ""
	local s = v and v.safety
	if s == "safe" then return "|cff73ff80Safe for level " .. z.level .. ": no elites in reach, nothing above level " .. (z.level + 2) .. extra .. ".|r" end
	if s == "careful" then return ("|cffffd040Careful: mobs a level or so above you (or elites well below you) in reach%s.|r"):format(extra) end
	if s == "risky" then
		if (v.bad or 0) > 0 then
			return ("|cffff5050Risky: %d stretch%s of the loop still pass%s an elite camp or mobs well above you, with no way around found%s.|r"):format(
				v.bad, v.bad == 1 and "" or "es", v.bad == 1 and "es" or "", extra)
		end
		return "|cffff5050Risky: the loop passes an elite camp or mobs well above you" .. extra .. ".|r"
	end
	return ""
end

function Routes:Refresh()
	if not (win and win:IsShown()) then return end
	local p = self.plan or {}
	local z = p.z
	local zone = zoneName(p and p.map) or (G("GetZoneText") and GetZoneText()) or ""
	if ME.issecret(zone) then zone = "" end
	win.w.subtitle:SetText(z and ("%s  -  %d spots known (%d yours, %d GatherMate2)"):format(zone, #z.spots, z.mine, z.gm) or zone)
	local m = (z and z.kind) or mode()
	win.w.title:SetText(label(m) .. " routes")
	win.kind:SetShown(self:CanChoose())
	win.kind:SetText(m == "ore" and "Ore" or (m == "both" and "Herbs + ore" or "Herbs"))
	win.kind:SetEnabled(follow == nil)
	drawMap(p)
	map.empty:SetText("")
	local skill = self:SkillSum(m)
	if p.none then
		map.empty:SetText(p.none)
	elseif not z then
		map.empty:SetText(p.busy and "Working out the best route..." or "")
	elseif #z.spots == 0 then
		map.empty:SetText(m == "ore" and "No veins known in this zone yet.\nMine here and they are saved, or install GatherMate2 with GatherMate2_Data for the whole map."
			or ("No %s spots known in this zone yet.\nGather here and they are saved, or install GatherMate2 with GatherMate2_Data for the whole map."):format(noun(m)))
	end
	if not skill then
		win.summary:SetText(("Learn %s to gather these."):format(WORDS.prof[m]))
	elseif p.busy then
		win.summary:SetText("Working out the best route...")
	elseif p.route and #p.route > 0 then
		local v = p.variants and p.variants[p.pick]
		win.summary:SetText(("%s: %d stops, %.1f km, %s  -  about %s"):format(v and (v.name == v.place and v.name or (v.name .. ", " .. v.place)) or "Loop",
			herbStops(p.route), p.L / 1094, minutes(p.T), planRate(p.gph)))
	elseif z and #z.spots > 0 then
		win.summary:SetText("No herb here you can pick and sell yet.")
	else
		win.summary:SetText("")
	end
	-- One line beside Bigger / Smaller: a long one shrinks to fit.
	win.summary:SetWordWrap(true)
	ME.FitText(win.summary, 17, 13, 10)
	win.summary:SetWordWrap(false)
	local canSize = p.route and herbStops(p.route) >= MIN_STOPS and not p.busy and skill
	win.bigger:SetEnabled(canSize and true or false)
	win.smaller:SetEnabled(canSize and true or false)
	if z then
		local f, ownF = self:Active(z.map)
		local speed, how = self:Speed()
		local src = #ME.Value:Sources() > 0 and table.concat(ME.Value:Sources(), "/") .. " prices" or "vendor prices only (install TSM or Auctionator for auction prices)"
		local scanAge = ME.HerbPrices:Age()
		if scanAge and ME.HerbPrices:Get(z.herbs[1] and z.herbs[1].id or 0) then src = ("auction scan %s (then %s)"):format(ME.HerbPrices.AgeText(scanAge), src) end
		local loop = (db().loopMinutes or 15) > 0 and ("the best %d-min area"):format(db().loopMinutes) or "the whole zone"
		local cur = p.variants and p.variants[p.pick]
		if cur and cur.saved then loop = "your saved loop (kept as you made it)" end
		local regrow, learned, nReg = regrowSecs(z.map)
		if ME.LiveNodes and ME.LiveNodes.Regrow then regrow, learned, nReg = ME.LiveNodes:Regrow(z.map) end
		local grow = learned and ("spots regrow in about %d min here (seen %d times)"):format(regrow / 60 + 0.5, nReg) or ("spots regrow in about %d min"):format(regrow / 60 + 0.5)
		local skillLine = ""
		if z.skillUp then
			local give, grey = {}, {}
			for _, row in ipairs(z.herbs) do
				if row.canPick and (row.points or 0) > 0 then give[#give + 1] = ("%s (%s)"):format(row.name, row.colour or "?")
				elseif row.canPick then grey[#grey + 1] = row.name end
			end
			skillLine = "\n" .. (#give > 0 and ("%s that still give skill points here: %s."):format(m == "ore" and "Veins" or (m == "both" and "Herbs and veins" or "Herbs"), table.concat(give, ", ")) or ("No %s here gives skill points at your skill any more."):format(noun(m)))
				.. (#grey > 0 and (" Grey now: %s."):format(table.concat(grey, ", ")) or "")
		end
		win.note:SetText(Routes:SafetyText(z, cur) .. "\n" .. Routes:GroundText(z, cur) .. "\n" .. ("Loop: %s (options). Estimate: %s; %d%% of spots up (%s); %.0f yd/s %s; %ds a pick; %s; stops passed within %d yd.%s"):format(loop, src, f * 100 + 0.5,
			ownF and "from your runs" or "assumed until you run it", speed, how, db().pickSeconds or 4, grow, reach(),
			cur and #cur.route > 1 and (" Longest ride without a spot: %d yd."):format(GAP.longest(cur.route, cur.legs) + 0.5) or "") .. skillLine)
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
				r.icon:SetTexture(row.icon or ME.Gather.ItemIcon(row.id))
				r.icon:SetDesaturated(not row.canPick)
				r.name:SetText(row.name)
				if row.r then r.name:SetTextColor(row.r, row.g, row.b) end
				if z.skillUp then
					r.info:SetText(("%s  -  %s each  -  %d spots"):format(row.colour == "locked" and "not yet" or (row.colour or "?"), money(row.cash), row.spots + 0.5))
				else
					r.info:SetText(("%s each  x%.1f  -  %d spots"):format(money(row.cash), row.yield, row.spots + 0.5))
				end
				local included = self:Included(z, row)
				r.check:SetTexture(included and "Interface\\Buttons\\UI-CheckBox-Check" or "Interface\\Buttons\\UI-CheckBox-Up")
				r.check:SetAlpha(row.canPick and 1 or 0.3)
				if not row.canPick then
					r.gph:SetText(("needs %d"):format(row.req))
					r.gph:SetTextColor(0.6, 0.6, 0.6)
					r.sub:SetText("")
				elseif z.skillUp then
					r.gph:SetText(planRate(row.gph))
					r.gph:SetTextColor(1, 0.6, 0.3)
					r.sub:SetText((row.points or 0) > 0 and ("%.2f points a pick"):format(row.points) or "no points (grey)")
				else
					r.gph:SetText(perHour(row.gph))
					r.gph:SetTextColor(1, 0.82, 0.25)
					r.sub:SetText(money(row.perPick) .. " a pick" .. ((row.share or 1) < 1 and ", rare" or ""))
				end
				r:Show()
			else
				r:Hide()
			end
		end
	end
	local vs = p.variants or {}
	for i, b in ipairs(win.tabs) do
		local v = vs[i]
		if v and #vs > 1 and not p.busy then
			b.name:SetText(v.name)
			b.sub:SetText(planRate(v.gph))
			b:SetSelected(p.pick == i)
			b:SetAlpha((follow and p.pick ~= i) and 0.45 or 1)
			b:Show()
		else
			b:Hide()
		end
	end
	win.summary:ClearAllPoints()
	win.summary:SetPoint("TOPLEFT", map, "BOTTOMLEFT", 2, (#vs > 1 and not p.busy) and -42 or -8)
	win.start:SetText(follow and "Stop route" or ((p.map and p.map ~= ME.HerbMap.Here()) and "Lead me there" or "Start route"))
	win.start:SetEnabled(follow ~= nil or (p.route ~= nil and #p.route > 0))
	local what = m == "ore" and "ORE" or (m == "both" and "HERBS AND ORE" or "HERBS")
	win.head:SetText(z and z.skillUp and (what .. " FOR SKILL POINTS HERE") or ("MOST PROFITABLE " .. what .. " HERE"))
	win.mode:SetSelected(db().skillUp == true)
	-- The loop buttons: what makes sense now.
	local saved = p.map and self:Saved(p.map)
	local cur = p.variants and p.variants[p.pick]
	local hereOn = p.map ~= nil and p.map == ME.HerbMap.Here()
	local followingHere = follow ~= nil and follow.map == p.map
	win.save:SetEnabled(not p.busy and p.route ~= nil and herbStops(p.route) >= MIN_STOPS and not (cur and cur.saved))
	win.useSaved:SetEnabled(saved ~= nil and not follow and not (cur and cur.saved))
	win.forget:SetEnabled(saved ~= nil and not followingHere)
	win.addNear:SetEnabled(not p.busy and hereOn and p.route ~= nil and #p.route >= 2)
	win.leaveOut:SetEnabled(followingHere)
	local listH = math.min(8, #list) * ROW
	-- The note grows by a line or two with the safety line: make room for it.
	local nh = tonumber(ME.Plain(ME.Try(win.note.GetStringHeight, win.note))) or 24
	win:SetHeight(50 + MAPH + 8 + 16 + 30 + 18 + math.max(0, nh - 26) + listH + 52 + 30 + ((#vs > 1 and not p.busy) and 34 or 0))
end

-- Shift-click on the window's map: the stop under the mouse leaves the loop.
function Routes:MapClick(button)
	if button ~= "LeftButton" or not (G("IsShiftKeyDown") and IsShiftKeyDown()) then return end
	local p = self.plan
	if not (p and p.route and map.canvas and G("GetCursorPosition")) then return end
	local cx, cy = GetCursorPosition()
	local sc = map.canvas:GetEffectiveScale() or 1
	local left, top = map.canvas:GetLeft(), map.canvas:GetTop()
	if not (cx and left and top) then return end
	local x, y = (cx / sc - left) / view.w, (top - cy / sc) / view.h
	local best, bd
	for _, s in ipairs(p.route) do
		if not s.via then
			local d = math.sqrt(((s.x - x) * view.w) ^ 2 + ((s.y - y) * view.h) ^ 2)
			if d <= 10 and (not bd or d < bd) then best, bd = s, d end
		end
	end
	if best then self:RemoveStop(best) end
end

-- Herbs -> ore -> both -> herbs (when you know both professions).
local NEXT_KIND = { herb = "ore", ore = "both", both = "herb" }
function Routes:CycleKind() return self:SetKind(NEXT_KIND[self:Mode()]) end
function Routes:SetKind(k)
	if follow then ME:Print("Stop the route first to change what it gathers.") return end
	if not self:CanChoose() then
		ME:Print(("Routes gather %s: the only gathering profession you know."):format(self:Mode() == "ore" and "ore" or "herbs"))
		return
	end
	local d = db()
	d.kind = KINDS[k] and k or "herb"
	ME:Print(("Routes now gather %s."):format(d.kind == "ore" and "ore" or (d.kind == "both" and "herbs and ore together" or "herbs")))
	self:ApplySettings()
	if self.plan and not (win and win:IsShown()) then self.plan = nil end
	if self:FarmShown() then self:RankZones() end
	self:Refresh()
end

-- Skill-up mode on or off: everything is rated again.
function Routes:ToggleSkillUp()
	local d = db()
	d.skillUp = not d.skillUp
	ME:Print(d.skillUp and ("%s routes now rate %ss, loops and zones by %s skill points an hour."):format(label(), noun(), WORDS.prof[mode()]) or (label() .. " routes rate by gold an hour again."))
	self:ApplySettings()
	if self.plan and not follow and not (win and win:IsShown()) then self.plan = nil end
	if self:FarmShown() then self:RankZones() end
	self:Refresh()
end

---------------------------------------------------------------------------
-- Details: the full breakdown of the loop shown
---------------------------------------------------------------------------
local DW = 400
local det

local function clockText(T)
	T = math.floor((T or 0) + 0.5)
	if T >= 3600 then return ("%dh %02dm"):format(T / 3600, T % 3600 / 60) end
	if T >= 60 then return ("%dm %02ds"):format(T / 60, T % 60) end
	return ("%ds"):format(T)
end
local function num(x) return x >= 100 and ("%d"):format(x + 0.5) or ("%.1f"):format(x) end

-- Table columns: x, width, justify.
local COLS = { { 12, 118, "LEFT" }, { 132, 44, "RIGHT" }, { 178, 50, "RIGHT" }, { 230, 52, "RIGHT" }, { 284, 70, "RIGHT" }, { 356, 34, "RIGHT" } }

local function buildDetails()
	det = CreateFrame("Frame", "ClassEverythingRouteDetails", UIParent)
	det:SetSize(DW, 300)
	det:SetFrameStrata("HIGH")
	det:SetClampedToScreen(true)
	det.w = FX.Window(det, { title = "Route details", subtitle = true, icon = "Interface\\Icons\\INV_Misc_Note_01", header = 40, accent = { 0.35, 0.8, 0.45 } })
	det.lines = {}
	if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingRouteDetails") end
	det:Hide()
	Routes.detailsFrame = det
end

local y, used
local function line(kind, a, b2, ...)
	used = used + 1
	local l = det.lines[used]
	if not l then
		l = { cols = {} }
		for c = 1, #COLS do l.cols[c] = fs(det, 11) end
		det.lines[used] = l
	end
	for _, t in ipairs(l.cols) do t:Hide() t:ClearAllPoints() t:SetWordWrap(false) end
	local h = 14
	local c1, c2 = l.cols[1], l.cols[2]
	if kind == "head" then
		y = y - 6
		FX.Font(c1, 10)
		c1:SetTextColor(0.5, 0.85, 0.55)
		c1:SetPoint("TOPLEFT", det, "TOPLEFT", 12, y)
		c1:SetWidth(DW - 24)
		c1:SetJustifyH("LEFT")
		c1:SetText(a)
		c1:Show()
	elseif kind == "kv" then
		FX.Font(c1, 11)
		c1:SetTextColor(0.65, 0.65, 0.65)
		c1:SetPoint("TOPLEFT", det, "TOPLEFT", 12, y)
		c1:SetWidth(126)
		c1:SetJustifyH("LEFT")
		c1:SetText(a)
		c1:Show()
		FX.Font(c2, 11)
		c2:SetTextColor(1, 1, 1)
		c2:SetPoint("TOPLEFT", det, "TOPLEFT", 142, y)
		c2:SetWidth(DW - 154)
		c2:SetJustifyH("LEFT")
		c2:SetWordWrap(true)
		c2:SetText(b2)
		c2:Show()
		h = math.max(14, (tonumber(ME.Plain(ME.Try(c2.GetStringHeight, c2))) or 12) + 2)
	elseif kind == "row" or kind == "rowhead" then
		local vals = { a, b2, ... }
		for c, spec in ipairs(COLS) do
			local t = l.cols[c]
			FX.Font(t, kind == "rowhead" and 10 or 11)
			if kind == "rowhead" then t:SetTextColor(0.6, 0.6, 0.6)
			elseif c == 1 and vals.r then t:SetTextColor(vals.r, vals.g, vals.b)
			elseif c == 5 then t:SetTextColor(1, 0.82, 0.25)
			else t:SetTextColor(1, 1, 1) end
			t:SetPoint("TOPLEFT", det, "TOPLEFT", spec[1], y)
			t:SetWidth(spec[2])
			t:SetJustifyH(spec[3])
			t:SetText(vals[c] or "")
			t:Show()
		end
	else -- note
		FX.Font(c1, 10)
		c1:SetTextColor(0.7, 0.7, 0.7)
		c1:SetPoint("TOPLEFT", det, "TOPLEFT", 12, y)
		c1:SetWidth(DW - 24)
		c1:SetJustifyH("LEFT")
		c1:SetWordWrap(true)
		c1:SetText(a)
		c1:Show()
		h = math.max(13, (tonumber(ME.Plain(ME.Try(c1.GetStringHeight, c1))) or 12) + 2)
	end
	y = y - h - 3
	return l
end

function Routes:RefreshDetails()
	if not (det and det:IsShown()) then return end
	y, used = -50, 0
	local p = self.plan
	local v = p and p.variants and p.pick and p.variants[p.pick]
	local zone = zoneName(p and p.map) or (G("GetZoneText") and GetZoneText()) or ""
	if ME.issecret(zone) then zone = "" end
	if not (v and p.z and #v.route > 0) then
		det.w.subtitle:SetText(zone)
		line("note", p and p.busy and "Working out the routes..." or "No loop here yet: open the routes window in a zone with herb spots you can pick.")
	else
		local z = p.z
		local b = self:Breakdown(z, v, p.set)
		det.w.subtitle:SetText(("%s  -  %s (%s)"):format(zone, v.name, v.place))
		line("head", "THE LOOP")
		if z.skillUp then
			line("kv", "Skill points/h", ("%s  (%.1f a loop); gold on the way: %s"):format(planRate(v.gph), v.copper, perHour(b.copperH)))
		else
			line("kv", "Gold per hour", ("%s  (%s a loop)"):format(perHour(v.gph), money(v.copper)))
		end
		if v.saved then line("kv", "Your loop", "saved for this zone: kept as you made it, whatever prices or settings do (Forget lets the best loop back)") end
		local outOfWay = (v.cutOut or 0) + (v.refine and v.refine.cut or 0)
		line("kv", "Stops", ("%d of %d spots in the zone; %d dropped as not worth the detour%s"):format(herbStops(v.route), #z.spots, v.dropped,
			outOfWay > 0 and (" (%d in out-of-the-way stretches)"):format(outOfWay) or ""))
		line("kv", "Safety", Routes:SafetyText(z, v))
		line("kv", "Ground", Routes:GroundText(z, v))
		line("kv", "Length", ("%.2f km (%d yd) as walked, passing stops within %d yd; %d yd between stops on average"):format(v.L / 1094, v.L + 0.5, reach(), b.gap + 0.5))
		local ride = GAP.longest(v.route, v.legs)
		line("kv", "Empty rides", ("the longest way from one spot to the next is %d yd (about %d s)%s"):format(ride + 0.5, ride / b.speed + 0.5,
			(not z.gap or v.saved) and "" or (v.less and v.wide and ("; the best loop without rides over %d yd brings %d%% less"):format(z.gap + 0.5, v.less * 100 + 0.5))
				or ("; rides over %d yd are avoided unless they clearly pay (options)"):format(z.gap + 0.5)))
		line("kv", "Loop time", ("%s: %s moving at %.1f yd/s (%s), %s picking%s"):format(clockText(v.T), clockText(b.travel), b.speed, b.how, clockText(b.picking),
			b.waiting and (", %s waiting for herbs"):format(clockText(b.waiting)) or ""))
		line("kv", "Time split", ("%d%% moving, %d%% picking"):format(v.T > 0 and b.travel / v.T * 100 + 0.5 or 0, v.T > 0 and b.picking / v.T * 100 + 0.5 or 0))
		line("kv", "Loops per hour", ("%.1f"):format(b.loopsH))
		line("kv", "Picks per loop", ("%.1f of %d stops have a herb up (%d%%)%s"):format(b.picksLoop, herbStops(v.route), b.up * 100 + 0.5,
			b.grown < 1 and (" - the loop is quicker than regrowth, so only %d%% of the usual"):format(b.grown * 100 + 0.5) or ""))
		local picksH, herbsH = 0, 0
		for _, h in ipairs(b.herbs) do picksH, herbsH = picksH + h.picksH, herbsH + h.herbsH end
		line("kv", "Per hour", ("%s picks, %s herbs"):format(num(picksH), num(herbsH)))
		line("kv", "Each pick", ("%s on average; each stop passed %s"):format(money(b.picksLoop > 0 and v.copper / b.picksLoop or 0), money(v.copper / math.max(1, herbStops(v.route)))))
		line("head", "BY HERB, PER HOUR")
		line("rowhead", "Herb", "Stops", "Picks", "Herbs", z.skillUp and "Points" or "Gold", "Share")
		local slow = {}
		for _, h in ipairs(b.herbs) do
			local l = line("row", h.row.name, num(h.stops), num(h.picksH), num(h.herbsH), z.skillUp and num(h.pointsH) or money(h.copperH), ("%d%%"):format(h.share * 100 + 0.5))
			if h.row.r then l.cols[1]:SetTextColor(h.row.r, h.row.g, h.row.b) end
			local t = h.row.trust
			if t and t.perDay and t.perDay > 0 then
				slow[#slow + 1] = ("%s: an average auction house sells %s a day (TSM); an hour here gathers %s.%s"):format(h.row.name, num(t.perDay), num(h.herbsH),
					h.herbsH > t.perDay and " That is more than the market takes in a day: list a little at a time, or the price will drop." or "")
			end
		end
		line("note", "Stops: loop stops where the herb grows (a spot shared by herbs counts by its share). Gold: cash after the auction cut, weighted by how often it sells.")
		if #slow > 0 then
			line("head", "THE MARKET")
			for _, n in ipairs(slow) do line("note", n) end
		end
		line("head", "WHAT THE ESTIMATE ASSUMES")
		local src = #ME.Value:Sources() > 0 and table.concat(ME.Value:Sources(), "/") or "vendor prices only (no TSM or Auctionator)"
		line("kv", "Prices", ("%s; after the 5%% cut and a deposit, weighted by sale rate"):format(src))
		local c = calib()[calKey(z.map, z.kind)]
		line("kv", "Spots with a herb", ("%d%% %s"):format(b.f * 100 + 0.5, b.ownF and ("(your runs here: %d found at the last %d stops)"):format(c.found, c.passed)
			or ("(assumed until you pass 15 stops here; so far %d)"):format(c and c.passed or 0)))
		local own = {}
		for _, h in ipairs(b.herbs) do if h.row.ownYield then own[#own + 1] = ("%s %.1f"):format(h.row.name, h.row.yield) end end
		local first = b.herbs[1] and Routes.FirstYield(b.herbs[1].row.id) or DEFAULT_YIELD
		line("kv", "Herbs per pick", #own > 0 and ("yours: %s; others about %d until you pick them 5 times"):format(table.concat(own, ", "), first)
			or ("about %d (assumed until you pick a herb 5 times)"):format(first))
		line("kv", "Speed", ("%.1f yd/s %s (your fastest seen%s)"):format(b.speed, b.how, b.how == "on foot" and "; mounted speed is learned when you ride" or ""))
		local _, learnedGrow, nGrow = regrowSecs(z.map)
		if ME.LiveNodes and ME.LiveNodes.Regrow then _, learnedGrow, nGrow = ME.LiveNodes:Regrow(z.map) end
		line("kv", "Picking", ("%d s a pick; spots regrow in about %d min%s"):format(b.pick, b.respawn / 60 + 0.5,
			learnedGrow and (" (learned here, %d seen)"):format(nGrow) or ""))
		if z.skillUp then
			line("kv", "Skill points", "orange herbs give a point every pick, yellow most picks, green now and then, grey none (the colour is for your skill now)")
		end
		local cheap = {}
		for _, row in ipairs(z.herbs) do
			if row.canPick and row.perPick > 0 and not p.set[row.id] then cheap[#cheap + 1] = row.name end
		end
		line("kv", "Loop", ("%s; herbs under %d%% of the best pick left out%s"):format((db().loopMinutes or 15) > 0 and ("about %d min, best areas of the zone"):format(db().loopMinutes) or "the whole zone",
			db().cheapPercent or 25, #cheap > 0 and (": " .. table.concat(cheap, ", ")) or " (none here)"))
		if #p.variants > 1 then
			line("head", "OTHER LOOPS HERE")
			for i, o in ipairs(p.variants) do
				if i ~= p.pick then
					line("kv", o.name, ("%s  -  %d stops, %s, %s"):format(planRate(o.gph), #o.route, minutes(o.T), o.place))
				end
			end
		end
		-- Your last runs here: what they brought against the estimate.
		local runs = self:RunsOn(p.map, 3)
		if #runs > 0 then
			line("head", "YOUR LAST RUNS HERE")
			local date = G("date")
			for _, r in ipairs(runs) do
				local when = date and ME.Try(date, "%d %b, %H:%M", r.t) or ""
				local actual, est
				if r.skill then
					actual = rate((r.pts or 0) / math.max(1, r.min) * 60, true)
					est = r.estPts and rate(r.estPts, true) or "-"
				else
					actual = perHour(r.gold / math.max(1, r.min) * 60)
					est = perHour(r.est)
				end
				line("kv", when ~= "" and when or "A run", ("%d min, %d herbs%s: %s (est. %s)"):format(r.min + 0.5, r.herbs,
					r.skill and (", +%d skill"):format(r.pts or 0) or "", actual, est))
			end
			local score, n = self:EstimateScore(p.map)
			if score then
				line("note", ("Your gold runs here (%d of 3 min or more) brought %d%% of the estimate on average%s."):format(n, score * 100 + 0.5,
					score < 0.8 and ": the estimate is high here (more herbs taken by others, or more fighting)" or (score > 1.25 and ": better than expected" or "")))
			end
		end
	end
	for i = used + 1, #det.lines do for _, t in ipairs(det.lines[i].cols) do t:Hide() end end
	det:SetHeight(-y + 10)
end

function Routes:ToggleDetails()
	if not det then buildDetails() end
	if det:IsShown() then det:Hide() return end
	det:ClearAllPoints()
	-- Beside the window, on the side with room.
	local sw = (UIParent.GetWidth and UIParent:GetWidth()) or 1920
	local ws = (win.GetEffectiveScale and win:GetEffectiveScale() or 1) / ((UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1)
	if ((win:GetRight() or 0) * ws) + 6 + DW <= sw then
		det:SetPoint("TOPLEFT", win, "TOPRIGHT", 6, 0)
	else
		det:SetPoint("TOPRIGHT", win, "TOPLEFT", -6, 0)
	end
	det:Show()
	self:RefreshDetails()
end

function Routes:Announce()
	local best = self:Best(3)
	if #best == 0 then ME:Print("No herb here you can pick with a known price and spots yet.") return end
	local parts = {}
	if planSkill() then
		for i, row in ipairs(best) do parts[#parts + 1] = ("%d. %s (~%s, %s)"):format(i, row.name, planRate(row.gph), row.colour or "?") end
		ME:Print("Best herbs for skill points here: " .. table.concat(parts, "  "))
	else
		for i, row in ipairs(best) do parts[#parts + 1] = ("%d. %s (~%s, %s a pick)"):format(i, row.name, perHour(row.gph), money(row.perPick)) end
		ME:Print("Most profitable herbs here: " .. table.concat(parts, "  "))
	end
	local p = self.plan
	if p and p.variants and #p.variants > 0 then
		local parts = {}
		for _, v in ipairs(p.variants) do
			parts[#parts + 1] = ("%s (%s, %d stops, %s, ~%s, %s)"):format(v.name, v.place, herbStops(v.route), minutes(v.T), planRate(v.gph), v.safety or "?")
		end
		ME:Print("Loops here: " .. table.concat(parts, "; "))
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
-- Where to farm: every zone's best loop, for your level, side and skill
---------------------------------------------------------------------------
-- uiMapID, name, zone level range, side ("A", "H"; nil = contested).
-- Level ranges are the zones' usual ones; the loop can cross the higher end.
local ZONES = {
	{ 1420, "Tirisfal Glades", 1, 10, "H" }, { 1426, "Dun Morogh", 1, 10, "A" }, { 1429, "Elwynn Forest", 1, 10, "A" },
	{ 1411, "Durotar", 1, 10, "H" }, { 1412, "Mulgore", 1, 10, "H" }, { 1438, "Teldrassil", 1, 10, "A" },
	{ 1421, "Silverpine Forest", 10, 20, "H" }, { 1436, "Westfall", 10, 20, "A" }, { 1432, "Loch Modan", 10, 20, "A" },
	{ 1439, "Darkshore", 10, 20, "A" }, { 1413, "The Barrens", 10, 25, "H" }, { 1433, "Redridge Mountains", 15, 25, "A" },
	{ 1442, "Stonetalon Mountains", 15, 27 }, { 1431, "Duskwood", 18, 30, "A" }, { 1440, "Ashenvale", 18, 30 },
	{ 1437, "Wetlands", 20, 30, "A" }, { 1424, "Hillsbrad Foothills", 20, 30 }, { 1441, "Thousand Needles", 25, 35 },
	{ 1416, "Alterac Mountains", 30, 40 }, { 1417, "Arathi Highlands", 30, 40 }, { 1443, "Desolace", 30, 40 },
	{ 1434, "Stranglethorn Vale", 30, 45 }, { 1435, "Swamp of Sorrows", 35, 45 }, { 1418, "Badlands", 35, 45 },
	{ 1445, "Dustwallow Marsh", 35, 45 }, { 1425, "The Hinterlands", 40, 50 }, { 1444, "Feralas", 40, 50 },
	{ 1446, "Tanaris", 40, 50 }, { 1427, "Searing Gorge", 43, 50 }, { 1419, "Blasted Lands", 45, 55 },
	{ 1447, "Azshara", 45, 55 }, { 1448, "Felwood", 48, 55 }, { 1449, "Un'Goro Crater", 48, 55 },
	{ 1428, "Burning Steppes", 50, 58 }, { 1422, "Western Plaguelands", 51, 58 }, { 1423, "Eastern Plaguelands", 53, 60 },
	{ 1430, "Deadwind Pass", 55, 60 }, { 1451, "Silithus", 55, 60 }, { 1452, "Winterspring", 55, 60 },
	-- Forever's own.
	{ 2548, "Riverglades", 35, 45 }, { 2652, "Shen'dralas", 35, 45 }, { 2482, "Mount Hyjal", 60, 60 },
}
Routes.ZONES = ZONES
-- The continent a zone or city is on; nil for a dungeon or an island.
Routes.CONTINENT = { [1453] = "Eastern Kingdoms", [1455] = "Eastern Kingdoms", [1458] = "Eastern Kingdoms" }
for _, m in ipairs({ 1411, 1412, 1413, 1438, 1439, 1440, 1441, 1442, 1443, 1444, 1445, 1446, 1447, 1448, 1449, 1450, 1451, 1452,
	1454, 1456, 1457, 2482, 2652 }) do Routes.CONTINENT[m] = "Kalimdor" end
for _, z in ipairs(ZONES) do Routes.CONTINENT[z[1]] = Routes.CONTINENT[z[1]] or "Eastern Kingdoms" end
local function continent(map) return map and Routes.CONTINENT[map] or nil end

-- How a zone suits your level: "safe" (its mobs top out at most 2 levels
-- above you), "careful" (it starts at or below your level, but parts go up
-- to routes.farmAbove levels above you) or "high".
function Routes:Safety(lo, hi, level)
	if hi <= level + 2 then return "safe" end
	if lo <= level + 1 and hi <= level + (db().farmAbove or 10) then return "careful" end
	return "high"
end

-- Ranks the zones (in the background). Each row: map, name, lo, hi, side,
-- safety, enemy, other (continent), spots, gph, stops, T, place, herbs
-- (names, best first) and locked (good herbs above your skill).
function Routes:RankZones()
	local level = ME.Plain(UnitLevel("player")) or 1
	local faction = ME.Plain((UnitFactionGroup("player")))
	local mine = faction == "Horde" and "H" or (faction == "Alliance" and "A" or nil)
	local here = continent((ME.HerbMap.Here()))
	local farm = { busy = true, rows = {}, level = level, skill = self:SkillSum(), kind = mode(), done = 0, total = #ZONES, skillUp = db().skillUp == true }
	self.farm = farm
	self:RefreshFarm()
	run(function()
		for _, zd in ipairs(ZONES) do
			local map = zd[1]
			local row = { map = map, name = zoneName(map) or zd[2], lo = zd[3], hi = zd[4], side = zd[5], spots = 0, gph = 0 }
			row.safety = self:Safety(row.lo, row.hi, level)
			row.enemy = row.side ~= nil and mine ~= nil and row.side ~= mine
			row.other = here ~= nil and continent(map) ~= here
			local z = self:Analyze(map)
			row.spots = #z.spots
			if #z.spots > 0 then
				local set = {}
				for _, h in ipairs(z.herbs) do if self:Included(z, h) then set[h.id] = true end end
				local route, _, T, _, gph, best = self:Build(z, set, nil, nil, 3)
				row.gph, row.stops, row.T = gph or 0, herbStops(route), T or 0
				row.place = best and best.cx and compass(best.cx, best.cy)
				row.vias, row.unsafeSpots = best and best.vias or 0, z.unsafeSpots or 0
				-- The loop itself decides, not the zone's level range: a zone
				-- can be your level and still have elite camps in the middle.
				if row.safety ~= "high" and best and best.safety then row.safety = best.safety end
				-- The herbs that carry the loop, and good ones you cannot pick yet.
				local list, locked = {}, {}
				for _, h in ipairs(z.herbs) do
					if set[h.id] then list[#list + 1] = h
					elseif not h.canPick and h.cash > 0 and h.spots >= 5 then locked[#locked + 1] = h end
				end
				table.sort(list, function(a, b) return a.perPick * a.spots * (a.share or 1) > b.perPick * b.spots * (b.share or 1) end)
				row.herbs = {}
				for i = 1, math.min(3, #list) do row.herbs[i] = list[i].name end
				table.sort(locked, function(a, b) return a.cash * a.spots > b.cash * b.spots end)
				row.locked = locked[1] and { name = locked[1].name, req = locked[1].req } or nil
			end
			farm.rows[#farm.rows + 1] = row
			farm.done = farm.done + 1
			if farm.done % 4 == 0 then self:RefreshFarm() end
		end
		local order = { safe = 1, careful = 1, unchecked = 2, risky = 3, high = 3 }
		table.sort(farm.rows, function(a, b)
			local oa, ob = (a.enemy and 3 or order[a.safety]), (b.enemy and 3 or order[b.safety])
			if oa ~= ob then return oa < ob end
			return a.gph > b.gph
		end)
		farm.busy = false
		self:RefreshFarm()
	end, "farm")
end

-- The zones worth showing: those you can farm (best first; enemy-side zones
-- only with routes.enemyZones), then up to three for a few levels on.
function Routes:FarmPicks()
	local f = self.farm
	local now, later = {}, {}
	if not f then return now, later end
	for _, r in ipairs(f.rows) do
		if r.gph > 0 and (db().enemyZones or not r.enemy) then
			if r.safety == "safe" or r.safety == "careful" or r.safety == "unchecked" then
				if #now < 10 then now[#now + 1] = r end
			elseif #later < 3 then
				later[#later + 1] = r
			end
		end
	end
	table.sort(later, function(a, b) return a.gph > b.gph end)
	return now, later
end

local FW = 500
local farmF
local function goalCopper() return math.max(0, tonumber(db().goldGoal) or 0) * 10000 end

local function buildFarm()
	farmF = CreateFrame("Frame", "ClassEverythingFarmZones", UIParent)
	farmF:SetSize(FW, 300)
	farmF:SetFrameStrata("HIGH")
	farmF:SetClampedToScreen(true)
	ME:MakeMovable(farmF, "farmzones", "Where to farm", "CENTER", -260, 20)
	farmF.w = FX.Window(farmF, { title = "Where to farm herbs", subtitle = true, icon = "Interface\\Icons\\INV_Misc_Map_01", header = 40, accent = { 0.35, 0.8, 0.45 } })
	if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingFarmZones") end

	-- Gold goal: each zone then says how long it takes.
	local gl = fs(farmF, 11, 0.75, 0.75, 0.75)
	gl:SetPoint("TOPLEFT", farmF, "TOPLEFT", 12, -50)
	gl:SetText("Gold I need:")
	local goal = CreateFrame("EditBox", "ClassEverythingFarmGoal", farmF)
	goal:SetSize(60, 20)
	goal:SetPoint("LEFT", gl, "RIGHT", 6, 0)
	goal:SetAutoFocus(false)
	goal:SetNumeric(true)
	goal:SetMaxLetters(5)
	goal:SetFontObject("GameFontHighlightSmall")
	goal:SetTextInsets(6, 6, 0, 0)
	local gbg = goal:CreateTexture(nil, "BACKGROUND")
	gbg:SetAllPoints()
	gbg:SetColorTexture(1, 1, 1, 0.05)
	FX.Border(goal, 1, 1, 1, 1, 0.12)
	local function setGoal(self)
		db().goldGoal = tonumber(self:GetText()) or 0
		Routes:RefreshFarm()
	end
	goal:SetScript("OnEnterPressed", function(self) setGoal(self) self:ClearFocus() end)
	goal:SetScript("OnEditFocusLost", setGoal)
	goal:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	farmF.goal = goal
	farmF.goalNote = fs(farmF, 10, 0.6, 0.6, 0.6)
	farmF.goalNote:SetPoint("LEFT", goal, "RIGHT", 8, 0)

	farmF.refresh = FX.Button(farmF, "Check again", 96, 20)
	farmF.refresh:SetPoint("TOPRIGHT", farmF, "TOPRIGHT", -12, -50)
	farmF.refresh:SetScript("OnClick", function() Routes:RankZones() end)

	farmF.status = fs(farmF, 10, 0.7, 0.7, 0.7)
	farmF.status:SetPoint("TOPLEFT", farmF, "TOPLEFT", 12, -76)
	farmF.status:SetWidth(FW - 24)
	farmF.status:SetWordWrap(true)
	farmF.status:SetJustifyH("LEFT")
	farmF.rows = {}
	farmF.later = fs(farmF, 10, 0.5, 0.85, 0.55)
	farmF.foot = fs(farmF, 10, 0.55, 0.55, 0.55)
	farmF.foot:SetWidth(FW - 24)
	farmF.foot:SetWordWrap(true)
	farmF.foot:SetJustifyH("LEFT")
	farmF:Hide()
end

local SAFETY = { safe = { 0.45, 1, 0.5, "Safe" }, careful = { 1, 0.82, 0.25, "Careful" }, high = { 0.6, 0.6, 0.6, "Too high" },
	risky = { 1, 0.3, 0.3, "Risky" }, unchecked = { 1, 0.6, 0.2, "Unchecked" } }
Routes.SAFETY = SAFETY

local function farmRow(i)
	local r = farmF.rows[i]
	if r then return r end
	r = CreateFrame("Button", nil, farmF)
	r:SetSize(FW - 16, 34)
	r:RegisterForClicks("LeftButtonUp")
	local hl = r:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.06)
	r.rank = fs(r, 12, 0.6, 0.6, 0.6)
	r.rank:SetPoint("TOPLEFT", 4, -3)
	r.rank:SetWidth(18)
	r.rank:SetJustifyH("RIGHT")
	r.name = fs(r, 12)
	r.name:SetPoint("TOPLEFT", 28, -3)
	r.name:SetWidth(200)
	r.name:SetJustifyH("LEFT")
	r.gph = fs(r, 12, 1, 0.82, 0.25)
	r.gph:SetPoint("TOPRIGHT", -6, -3)
	r.gph:SetJustifyH("RIGHT")
	r.tag = fs(r, 10)
	r.tag:SetPoint("RIGHT", r.gph, "LEFT", -10, 0)
	r.sub = fs(r, 10, 0.65, 0.65, 0.65)
	r.sub:SetPoint("TOPLEFT", 28, -18)
	r.sub:SetWidth(FW - 16 - 28 - 140)
	r.sub:SetJustifyH("LEFT")
	r.goal = fs(r, 10, 0.85, 0.75, 0.45)
	r.goal:SetPoint("TOPRIGHT", -6, -18)
	r.goal:SetWidth(134)
	r.goal:SetJustifyH("RIGHT")
	r:SetScript("OnClick", function(self)
		if not self.row then return end
		Routes:Show(self.row.map)
	end)
	r:SetScript("OnEnter", function(self)
		local z = self.row
		if not z then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(z.name)
		GameTooltip:AddDoubleLine("Zone levels", ("%d-%d"):format(z.lo, z.hi), 1, 1, 1, 1, 1, 1)
		local s = SAFETY[z.safety]
		GameTooltip:AddDoubleLine("For you", s[4], 1, 1, 1, s[1], s[2], s[3])
		local why = {
			safe = "No elites in reach of the loop and nothing more than 2 levels above you (QuestieDB's spawns and the elites you have seen).",
			careful = "Mobs a level or so above you (or elites well below you) are in reach of the loop.",
			risky = "Part of the loop still passes an elite camp or mobs well above you.",
			unchecked = "No mob data for this zone, so elite camps are not checked: install Questie (QuestieDB).",
			high = ("The zone starts at level %d."):format(z.lo),
		}
		GameTooltip:AddLine(why[z.safety] or "", s[1], s[2], s[3], true)
		if (z.unsafeSpots or 0) > 0 or (z.vias or 0) > 0 then
			GameTooltip:AddLine(("Keeps away from danger: %d spots left out, %d turning points to go around camps."):format(z.unsafeSpots or 0, z.vias or 0), 0.75, 0.75, 0.75, true)
		end
		GameTooltip:AddDoubleLine("Best loop", ("%s, %d stops, %s"):format(z.place or "whole zone", z.stops or 0, minutes(z.T or 0)), 1, 1, 1, 1, 1, 1)
		GameTooltip:AddDoubleLine(rateLabel(Routes.farm and Routes.farm.skillUp), farmRate(z.gph), 1, 1, 1, 1, 0.82, 0.25)
		GameTooltip:AddDoubleLine("Spots known", z.spots, 1, 1, 1, 1, 1, 1)
		if #z.herbs > 0 then GameTooltip:AddDoubleLine("Herbs in the loop", table.concat(z.herbs, ", "), 1, 1, 1, 1, 1, 1) end
		if z.locked then GameTooltip:AddLine(("%s grows here too, from Herbalism %d."):format(z.locked.name, z.locked.req), 0.6, 0.8, 1, true) end
		if z.enemy then GameTooltip:AddLine("Enemy territory: their guards and towns.", 1, 0.4, 0.4, true) end
		if z.other then GameTooltip:AddLine("On the other continent.", 0.7, 0.7, 0.7) end
		GameTooltip:AddLine("Click to open this zone's loop in Herb routes.", 0.5, 1, 0.55)
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	farmF.rows[i] = r
	return r
end

local function fillRow(r, i, z, y)
	r.row = z
	r:ClearAllPoints()
	r:SetPoint("TOPLEFT", farmF, "TOPLEFT", 8, y)
	r.rank:SetText(i and tostring(i) or "")
	local s = SAFETY[z.safety]
	r.name:SetText(("%s  |cff999999%d-%d|r"):format(z.name, z.lo, z.hi))
	r.name:SetTextColor(z.safety == "high" and 0.7 or 1, z.safety == "high" and 0.7 or 1, z.safety == "high" and 0.7 or 1)
	r.tag:SetText(z.enemy and "|cffff6060Enemy|r" or s[4])
	r.tag:SetTextColor(s[1], s[2], s[3])
	r.gph:SetText(farmRate(z.gph))
	-- The two herbs that pay most here (all of them in the tooltip).
	r.sub:SetText(table.concat({ z.herbs[1], z.herbs[2] }, ", ") .. (z.other and "  ·  other continent" or ""))
	local goal = goalCopper()
	if goal > 0 and z.gph > 0 and not (Routes.farm and Routes.farm.skillUp) then
		local m = goal / z.gph * 60
		r.goal:SetText(m >= 60 and ("%dh %02dm to your gold"):format(m / 60, m % 60) or ("%d min to your gold"):format(m + 0.5))
	else
		r.goal:SetText("")
	end
	r:Show()
end

function Routes:RefreshFarm()
	if not (farmF and farmF:IsShown()) then return end
	local f = self.farm
	local skill = f and f.skill
	farmF.w.subtitle:SetText(f and ("Level %d%s"):format(f.level, skill and (", Herbalism " .. skill) or ", no Herbalism") or "")
	if not farmF.goal:HasFocus() then
		local g = tonumber(db().goldGoal) or 0
		farmF.goal:SetText(g > 0 and tostring(g) or "")
	end
	local have = ME.Plain(G("GetMoney") and GetMoney()) or 0
	farmF.goalNote:SetText(("you have %s"):format(money(have)))
	local now, later = self:FarmPicks()
	if not f then
		farmF.status:SetText("")
	elseif f.busy then
		farmF.status:SetText(indexState == "building" and "Reading where every zone's mobs and elite camps are (QuestieDB)..."
			or ("Working out every zone's best loop... %d of %d"):format(f.done, f.total))
	elseif not skill then
		farmF.status:SetText("You need Herbalism to farm herbs: learn it from a herbalism trainer in a capital.")
	elseif #now == 0 then
		farmF.status:SetText("No zone for your level has herb spots known yet. Install GatherMate2 with GatherMate2_Data for every zone's spots.")
	else
		farmF.status:SetText(f.skillUp and "Best loops for your level, Herbalism skill points per hour (skill-up mode), best first. Click a zone to open its loop."
			or "Best loops for your level, gold per hour, best first. Click a zone to open its loop.")
	end
	local y = -76 - math.max(14, (tonumber(ME.Plain(ME.Try(farmF.status.GetStringHeight, farmF.status))) or 12)) - 6
	local used = 0
	for i, z in ipairs(now) do
		used = used + 1
		fillRow(farmRow(used), i, z, y)
		y = y - 36
	end
	farmF.later:ClearAllPoints()
	if #later > 0 and not (f and f.busy) then
		farmF.later:SetPoint("TOPLEFT", farmF, "TOPLEFT", 12, y - 4)
		farmF.later:SetText("NOT FOR NOW (TOO HIGH, OR THE LOOP PASSES ELITES)")
		farmF.later:Show()
		y = y - 22
		for _, z in ipairs(later) do
			used = used + 1
			fillRow(farmRow(used), nil, z, y)
			y = y - 36
		end
	else
		farmF.later:Hide()
	end
	for i = used + 1, #farmF.rows do farmF.rows[i]:Hide() end
	farmF.foot:ClearAllPoints()
	farmF.foot:SetPoint("TOPLEFT", farmF, "TOPLEFT", 12, y - 6)
	farmF.foot:SetText(("Each zone's best %s loop is checked against where its mobs stand (QuestieDB) and the elites you have seen: spots near elite camps or mobs 4+ levels above you are left out, and the loop goes around camps. Safe: nothing in reach above level %d. Careful: a little higher. Unchecked: no mob data. Zones starting above level %d are not offered.%s"):format(
		(db().loopMinutes or 15) > 0 and ("%d-minute"):format(db().loopMinutes) or "whole-zone", (self.farm and self.farm.level or 1) + 2,
		(self.farm and self.farm.level or 1) + 1, (db().enemyZones and "" or " Enemy-side zones are left out (an option).") .. Routes.RareText()))
	local fh = (tonumber(ME.Plain(ME.Try(farmF.foot.GetStringHeight, farmF.foot))) or 24)
	farmF:SetHeight(-y + 14 + fh)
end

function Routes:FarmShown() return farmF ~= nil and farmF:IsShown() end

function Routes:ToggleFarm()
	if not farmF then buildFarm() end
	if farmF:IsShown() then farmF:Hide() return end
	farmF:Show()
	local f = self.farm
	local level = ME.Plain(UnitLevel("player")) or 1
	if not f or (not f.busy and (f.level ~= level or f.skill ~= self:SkillSum() or f.kind ~= mode() or (f.skillUp or false) ~= (db().skillUp == true))) then self:RankZones() else self:RefreshFarm() end
end

-- Opens Herb routes on a zone's loop (from Where to farm).
function Routes:Show(map)
	if not win then build() end
	win:Show()
	self:Plan(map)
end

-- The top zones in chat.
function Routes:AnnounceFarm()
	local f = self.farm
	if not f or f.busy then
		if not f then self:RankZones() end
		ME:Print("Working out where to farm; ask again in a moment (or open /ce farm).")
		return
	end
	local now = self:FarmPicks()
	if #now == 0 then ME:Print("No zone for your level has herb spots known yet.") return end
	local parts = {}
	for i = 1, math.min(3, #now) do
		local z = now[i]
		parts[#parts + 1] = ("%d. %s (%d-%d, %s) ~%s%s"):format(i, z.name, z.lo, z.hi, SAFETY[z.safety][4]:lower(), farmRate(z.gph),
			#z.herbs > 0 and (": " .. table.concat(z.herbs, ", ")) or "")
	end
	ME:Print("Where to farm herbs at level " .. f.level .. ": " .. table.concat(parts, "  "))
end

---------------------------------------------------------------------------
-- Route bar (while following) and the world map line
---------------------------------------------------------------------------
local hud
-- The gathering overlay, when it shows, has its own way ahead and header.
local function overlayTakesOver()
	return ME.Overlay and ME.Overlay:Shown() and ME.db.overlay.replaceHud ~= false
end

function Routes:RefreshHUD()
	self:RefreshArrow()
	if not follow or not db().hud or overlayTakesOver() then if hud then hud:Hide() end return end
	if not hud then
		hud = CreateFrame("Button", "ClassEverythingRouteBar", UIParent)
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
	local mins = math.max(1 / 60, Routes.RunSeconds(follow) / 60)
	local gained = follow.skillUp and Routes.RunSkill() or 0
	hud.sub:SetText(("Loop %d  -  %d picked%s  -  %s (%s/h)"):format(follow.loops + 1, follow.found, gained > 0 and ("  -  +%d skill"):format(gained) or "",
		money(follow.earned), money(follow.earned / mins * 60)))
	hud:Show()
end

---------------------------------------------------------------------------
-- Guide arrow: points at the next stop, turning as you turn
---------------------------------------------------------------------------
local arrow
local MEDIA = "Interface\\AddOns\\ClassEverything\\Media\\"
local ARROW = 92   -- the compass ring's size (pixels, before arrowScale)

local function stopIcon(s)
	if s.via then return "Interface\\Icons\\INV_Misc_Map_01" end
	local best, bp
	for id, pr in pairs(s.probs) do if not bp or pr > bp then best, bp = id, pr end end
	local _, _, icon = best and ME.Gather.NodeInfo(best)
	return icon or (best and ME.Gather.ItemIcon(best)) or ME.Gather.GenericIcon(best and ME.Gather.KindOf(best))
end

Routes.StopIcon = stopIcon

local function savedArrowSpot(self)
	self:StopMovingOrSizing()
	local pt, _, rp, px, py = self:GetPoint(1)
	if pt then ME.db.pos.routearrow = { pt, rp, px, py } end
end

-- The guide arrow: a bevelled arrow in a compass ring over a soft dark
-- disc, the distance under it and the stop with its herb's icon. Drag it
-- anywhere; the mouse wheel over it resizes it.
local function buildArrow()
	arrow = CreateFrame("Button", "ClassEverythingRouteArrow", UIParent)
	arrow:SetSize(170, ARROW + 46)
	ME:MakeMovable(arrow, "routearrow", "Herb route arrow", "TOP", 0, -300)
	arrow:SetScale(db().arrowScale or 1)
	arrow:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	arrow:RegisterForDrag("LeftButton")
	arrow:EnableMouseWheel(true)
	local pad = CreateFrame("Frame", nil, arrow)
	pad:SetSize(ARROW, ARROW)
	pad:SetPoint("TOP", 0, 0)
	arrow.pad = pad
	local function tex(file, layer, sub, size)
		local t = pad:CreateTexture(nil, layer, nil, sub)
		t:SetTexture(MEDIA .. file)
		t:SetSize(size, size)
		t:SetPoint("CENTER")
		return t
	end
	arrow.disc = tex("ArrowDisc", "BACKGROUND", 0, ARROW)
	arrow.disc:SetVertexColor(0.02, 0.03, 0.05, 0.55)
	arrow.ring = tex("ArrowRing", "BORDER", 0, ARROW)
	arrow.shadow = tex("ArrowShadow", "ARTWORK", 0, ARROW * 0.74)
	arrow.shadow:SetVertexColor(0, 0, 0, 0.75)
	arrow.fill = tex("ArrowFill", "ARTWORK", 1, ARROW * 0.7)
	arrow.rim = tex("ArrowRim", "ARTWORK", 2, ARROW * 0.7)
	arrow.rim:SetVertexColor(1, 1, 1, 0.55)
	arrow.dist = fs(arrow, 16, 1, 1, 1)
	FX.Font(arrow.dist, 16, "OUTLINE")
	arrow.dist:SetPoint("TOP", pad, "BOTTOM", 0, -3)
	arrow.dist:SetJustifyH("CENTER")
	arrow.icon = arrow:CreateTexture(nil, "ARTWORK")
	arrow.icon:SetSize(15, 15)
	arrow.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	arrow.what = fs(arrow, 11, 0.9, 0.9, 0.9)
	FX.Font(arrow.what, 11, "OUTLINE")
	arrow.what:SetPoint("TOP", arrow.dist, "BOTTOM", 9, -4)
	arrow.icon:SetPoint("RIGHT", arrow.what, "LEFT", -4, 0)
	arrow:SetScript("OnDragStart", function(self)
		self.dragged = true
		ME.Call("route arrow drag", self.StartMoving, self)
	end)
	arrow:SetScript("OnDragStop", function(self)
		ME.Call("route arrow drag", savedArrowSpot, self)
		-- The release that ends a drag is not a click (some clients send one).
		ME.After(0.05, function() self.dragged = nil end)
	end)
	arrow:SetScript("OnClick", function(self, button)
		if self.dragged then self.dragged = nil return end -- the end of a drag, not a click
		ME.Call("route arrow click", function()
			if button == "RightButton" then Routes:Stop()
			elseif G("IsShiftKeyDown") and IsShiftKeyDown() then Routes:LeaveOut()
			else Routes:Skip() end
		end)
	end)
	arrow:SetScript("OnMouseWheel", function(self, delta)
		ME.Call("route arrow size", function()
			local d = db()
			d.arrowScale = math.max(0.6, math.min(2, math.floor(((d.arrowScale or 1) + delta * 0.1) * 10 + 0.5) / 10))
			self:SetScale(d.arrowScale)
		end)
	end)
	arrow:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("Herb route arrow")
		GameTooltip:AddLine("Points along the walk to the next stop, and moves on once you are close enough to see its herb on the minimap.", 1, 1, 1, true)
		GameTooltip:AddLine("Drag: move it.  Mouse wheel: resize.", 0.6, 0.85, 1, true)
		GameTooltip:AddLine("Click: skip this stop.  Right-click: stop the route.", 0.5, 1, 0.55, true)
		GameTooltip:AddLine("Shift-click: leave this stop out of the loop for good (the loop is saved).", 0.5, 1, 0.55, true)

		GameTooltip:Show()
	end)
	arrow:SetScript("OnLeave", function() GameTooltip:Hide() end)
	arrow:SetScript("OnUpdate", ME.Timed("route arrow", function(_, elapsed) Routes:UpdateArrow(elapsed) end))
end

-- Green when you are heading at it, gold when it is to the side, red when
-- it is behind you.
local function arrowColour(off)
	local function mix(a, b, t) return a + (b - a) * t end
	if off < 0.35 then
		local t = off / 0.35
		return mix(0.3, 1, t), mix(1, 0.84, t), mix(0.55, 0.25, t)
	end
	local t = math.min(1, (off - 0.35) / 0.65)
	return 1, mix(0.84, 0.3, t), mix(0.25, 0.22, t)
end

function Routes:UpdateArrow(elapsed)
	if not (arrow and arrow:IsShown() and follow) then return end
	local s = follow.route[follow.idx]
	local d, x, y = yardsTo(s)
	local target, left
	if d then target, left = aim(x, y) end
	-- A herb the game marks in front of you: the arrow leads to it.
	local c = d and ME.LiveNodes and ME.LiveNodes:Chase(follow.map)
	if c then target, left = c, yd(x, y, c.x, c.y) end
	arrow.icon:SetTexture((c and select(3, ME.Gather.NodeInfo(c.id or 0))) or stopIcon(s))
	arrow.what:SetText(("%d/%d  %s"):format(follow.idx, #follow.route, stopName(s)))
	if not d then
		arrow.fill:Hide() arrow.rim:Hide() arrow.shadow:Hide()
		arrow.ring:SetVertexColor(0.6, 0.6, 0.6, 0.5)
		arrow.dist:SetText("Paused")
		arrow.dist:SetTextColor(0.75, 0.75, 0.75)
		arrow.what:SetText("Back to the route's zone to go on")
		arrow.icon:Hide()
		return
	end
	arrow.fill:Show() arrow.rim:Show() arrow.shadow:Show() arrow.icon:Show()
	local east, north = (target.x - x) * follow.w, -(target.y - y) * follow.h
	-- Bearing to the corner or stop, counter-clockwise from north (as GetPlayerFacing).
	local bearing = math.atan2(-east, north)
	local facing = G("GetPlayerFacing") and ME.Plain(GetPlayerFacing())
	local rel = bearing - (facing or 0)
	local r, g, b = 0.75, 0.75, 0.75 -- no facing (some places hide it): north-up, grey
	if facing then
		local off = math.abs((rel + math.pi) % (2 * math.pi) - math.pi) / math.pi
		r, g, b = arrowColour(off)
	end
	-- Turns smoothly rather than jumping.
	local cur = arrow.rot or rel
	local diff = (rel - cur + math.pi) % (2 * math.pi) - math.pi
	cur = cur + diff * math.min(1, (elapsed or 1) * 14)
	arrow.rot = cur
	arrow.fill:SetRotation(cur)
	arrow.rim:SetRotation(cur)
	arrow.shadow:SetRotation(cur)
	arrow.fill:SetVertexColor(r, g, b, 1)
	arrow.ring:SetVertexColor(r, g, b, 0.55)
	local speed = self:Speed()
	if c then
		arrow.dist:SetText(("|cff59ff73UP|r  %d yd"):format(left + 0.5))
		arrow.what:SetText(("%s is up: go and pick it"):format(tostring(c.name)))
	elseif d <= reach() then
		arrow.dist:SetText("In view")
		arrow.what:SetText(("%d/%d  %s: check your minimap"):format(follow.idx, #follow.route, stopName(s)))
	else
		arrow.dist:SetText(("%d yd  |cffbbbbbb%s|r"):format(left + 0.5, minutes(left / speed)))
	end
	arrow.dist:SetTextColor(r, g, b)
end

function Routes:RefreshArrow()
	if not follow or not db().arrow or overlayTakesOver() then if arrow then arrow:Hide() end return end
	if not arrow then buildArrow() end
	arrow:SetScale(db().arrowScale or 1)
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

Routes.ClipSegment = clipSegment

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
		-- A ring wide enough that the herb icon at the stop shows inside it.
		mini.next:SetSize(20, 20)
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
	-- Thin, see-through lines that stop short of each stop, so the game's
	-- own herb icon there stays in view (anything drawn on the minimap
	-- covers its icons).
	local thick = db().miniThickness or 1
	local alpha = db().miniAlpha or 0.55
	local GAP = 8
	local function trim(ax, ay, bx, by, cutA, cutB)
		local dx, dy = bx - ax, by - ay
		local len = math.sqrt(dx * dx + dy * dy)
		local cut = (cutA and GAP or 0) + (cutB and GAP or 0)
		if len <= cut + 2 then return nil end
		local ux, uy = dx / len, dy / len
		if cutA then ax, ay = ax + ux * GAP, ay + uy * GAP end
		if cutB then bx, by = bx - ux * GAP, by - uy * GAP end
		return ax, ay, bx, by
	end
	local legs = follow and follow.legs
	if not follow then
		local v = p and p.variants and p.variants[p.pick]
		legs = v and v.route == route and v.legs or nil
	end
	local function seg(a, b, cutA, cutB, r, g, bl, al)
		local ax, ay, bx, by = trim(a[1], a[2], b[1], b[2], cutA, cutB)
		local x1, y1, x2, y2
		if ax then x1, y1, x2, y2 = clipSegment(ax, ay, bx, by, R, square) end
		if not x1 then return end
		used = used + 1
		local l = miniLine(used)
		l:SetThickness(thick)
		l:SetColorTexture(r, g, bl, al)
		l:SetStartPoint("CENTER", mini, x1, y1)
		l:SetEndPoint("CENTER", mini, x2, y2)
		l:Show()
	end
	for i = 1, n do
		local poly = legPoly(route, legs, i)
		-- The leg into the stop you are heading to stands out.
		local into = nextIdx and i % n + 1 == nextIdx
		local r, g, bl, al = 1, 0.82, 0.25, alpha
		if into then r, g, bl, al = 0.45, 1, 0.55, math.min(1, alpha + 0.3) end
		for k = 1, #poly - 1 do
			local a, b = { proj(poly[k]) }, { proj(poly[k + 1]) }
			seg(a, b, k == 1 and not route[i].via, k == #poly - 1 and not route[i % n + 1].via, r, g, bl, al)
		end
	end
	if follow then
		local s = route[follow.idx]
		local sx, sy = proj(s)
		-- From you along the walk to the stop (short of it, and of your arrow).
		local pts = curPts()
		local chain = { { 0, 0 } }
		if pts then for k = follow.wp or 1, #pts do chain[#chain + 1] = { proj(pts[k]) } end end
		chain[#chain + 1] = { sx, sy }
		for k = 1, #chain - 1 do
			seg(chain[k], chain[k + 1], k == 1, k == #chain - 1 and not s.via, 1, 1, 1, math.min(1, alpha + 0.2))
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
	local v = p.variants and p.variants[p.pick]
	local legs = v and v.route == p.route and v.legs or nil
	local used = 0
	for i = 1, n do
		local poly = legPoly(p.route, legs, i)
		for k = 1, #poly - 1 do
			local a, b = poly[k], poly[k + 1]
			used = used + 1
			local l = worldLines[used]
			if not l then
				l = canvas:CreateLine(nil, "OVERLAY")
				worldLines[used] = l
			end
			l:SetThickness(3)
			l:SetColorTexture(1, 0.82, 0.25, 0.8)
			l:SetStartPoint("TOPLEFT", canvas, a.x * cw, -a.y * ch)
			l:SetEndPoint("TOPLEFT", canvas, b.x * cw, -b.y * ch)
			l:Show()
		end
	end
end

local builtWith
function Routes:ApplySettings()
	self:RefreshHUD()
	self:RefreshMinimap()
	-- A new loop length or cheap-herb limit: work the route out again.
	local key = (db().loopMinutes or 15) .. ":" .. (db().cheapPercent or 25) .. ":" .. tostring(db().avoidDanger ~= false) .. ":" .. reach() .. ":" .. tostring(db().terrain ~= false) .. ":" .. tostring(db().skillUp == true) .. ":" .. mode()
	if builtWith and builtWith ~= key then self:ForgetDanger() end
	if builtWith and builtWith ~= key then
		if win and win:IsShown() then self:Plan() elseif self.plan and not follow then self.plan = nil end
	end
	builtWith = key
	-- Near me switched: open the matching loop.
	local p = self.plan
	if p and p.variants and not follow and self.nearMeWas ~= nil and self.nearMeWas ~= (db().nearMe and true or false) then
		self:Pick(self:DefaultPick(p))
	end
	self.nearMeWas = db().nearMe and true or false
	self:RefreshWorld()
end

function Routes:OnLogin()
	local d = db()
	-- 1.30.0 passed stops at 45 yd; herbs show on the minimap from further off.
	if not d.passMoved then
		if d.passYards == 45 then d.passYards = 100 end
		d.passMoved = true
	end
	builtWith = (d.loopMinutes or 15) .. ":" .. (d.cheapPercent or 25) .. ":" .. tostring(d.avoidDanger ~= false) .. ":" .. reach() .. ":" .. tostring(d.terrain ~= false) .. ":" .. tostring(d.skillUp == true) .. ":" .. mode()
	d.skip = d.skip or {}
	d.take = d.take or {}
	ME:Listen("HERB_LOOTED", onHerb)
	ME:Listen("ORE_LOOTED", onHerb)
	ME:Listen("ORE_EXTRA", onExtra)
	ME:Listen("HERB_EXTRA", onExtra)
	-- Logging out or a /reload ends the route without Stop: the run is kept.
	ME:On("PLAYER_LOGOUT", function()
		if not follow then return end
		Routes.Settle(nil, nil, "all")
		Routes:RecordRun(follow, Routes.RunSeconds(follow) / 60, Routes.RunSkill())
	end)
	-- Herbalism or Mining learned or dropped: what the routes gather follows.
	ME:Listen("PROFESSIONS_CHANGED", function()
		if follow then return end
		Routes:ApplySettings()
		Routes:Refresh()
	end)
	-- A new layer: its spots are not the old one's, so the bare streak
	-- starts again and stops passed over as regrowing may be up here.
	ME:Listen("LAYER_CHANGED", function()
		if not follow then return end
		follow.recent, follow.layers, follow.hoppedAt = {}, (follow.layers or 0) + 1, GetTime()
		Routes:RefreshHUD()
	end)
	-- Live herb detection: the stop you head for found empty, on you go;
	-- a herb up, the arrow and bar show it.
	ME:Listen("HERB_EMPTY", function(map, k)
		if not follow or follow.map ~= map then return end
		local s = follow.route[follow.idx]
		if not s.via and ME.LiveNodes.Key(s.x, s.y) == k then
			advance(true)
			local m, x, y = ME.HerbMap.Here()
			if m == follow.map then syncWp(x, y) end
		end
		Routes:RefreshHUD()
	end)
	ME:Listen("HERB_SEEN", function() if follow then Routes:RefreshHUD() end end)
	-- Find Herbs turned on or off (by you, or any add-on): the button follows.
	ME:On("MINIMAP_UPDATE_TRACKING", function() if follow then Routes:CheckFindHerbs() end end)

	ME.NewTicker(0.25, function() ME.Call("route follow", followTick) end)
	ME.NewTicker(0.1, function() ME.Call("route live", liveTick) end)
	-- Elites on nameplates: remembered so loops keep away from them.
	ME:On("NAME_PLATE_UNIT_ADDED", function(unit) Routes:SawUnit(unit) end)
	ME:On("ZONE_CHANGED_NEW_AREA", function()
		if win and win:IsShown() then ME.After(1, function() Routes:Plan() end) end
	end)
	local wm = G("WorldMapFrame")
	if type(wm) == "table" then
		pcall(function()
			local refresh = ME.Timed("world map: route", function() Routes:RefreshWorld() end)
			wm:HookScript("OnShow", refresh)
			if wm.OnMapChanged then hooksecurefunc(wm, "OnMapChanged", refresh) end
		end)
	end
end
