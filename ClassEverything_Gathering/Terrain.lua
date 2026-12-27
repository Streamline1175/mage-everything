-- ClassEverything: walking paths over the real ground for herb routes.
--
-- The game gives addons no heights or walkable ground, so a straight line
-- from one herb to the next can run up a cliff or over a drop. Two sources
-- bend the legs of a loop round them:
--   * Polestar's walking router (the load-on-demand Polestar_Nav, its global
--     Polestar_NavEngine), when Polestar is installed: real walking maps with
--     slopes, drops and climbs, the same paths its own arrow follows. It is
--     loaded out of combat the first time a loop wants it (as Polestar does).
--   * What you run into yourself, kept per zone: where you dropped off a
--     ledge (falling more than about a second) and where you got stuck
--     (moving without getting closer). Without Polestar a leg that passes
--     one goes round it, preferring ground you have walked before.
-- Terrain:Path(map, a, b, cb) answers cb(res) once, later or at once:
--   res = { ok, pts = { {x, y}, ... } between a and b (0-1 map coords),
--           yards, source = "polestar" | "learned" | "straight", why }
local ME = ClassEverything
local Terrain = ME:NewModule("Terrain")

local function G(name) return rawget(_G, name) end
local function db() return ME.db.routes end
local function num(v) v = ME.Plain(v) return type(v) == "number" and v or nil end

local DROP_SECONDS = 1.1   -- falling longer than this is a drop off a ledge, not a jump
local DROP_RADIUS = 18     -- yards kept away from a drop's edge
local STUCK_RADIUS = 14    -- yards kept away from a place you got stuck
local CELL = 8             -- yards: the learned path's grid
local MARGIN = 160         -- yards round a leg that its learned path may use
local WALK_CELL = 15       -- yards: cells of ground you have walked
local WALK_CAP = 25000     -- walked cells kept a zone
local WALK_TOTAL = 80000   -- walked cells kept in all (the zones walked longest ago go first)
local MARK_CAP = 300       -- drops and stuck places kept a zone
local TIMEOUT = 25         -- seconds a Polestar search may take

---------------------------------------------------------------------------
-- Map <-> world (yards, UnitPosition's frame: x north, y west)
---------------------------------------------------------------------------
local bounds = {}
local function xyOf(v)
	if type(v) ~= "table" then return nil end
	if v.GetXY then return v:GetXY() end
	return v.x, v.y
end
local function worldAt(map, x, y)
	local C_Map, V = G("C_Map"), G("CreateVector2D")
	if not (C_Map and C_Map.GetWorldPosFromMapPos and V) then return nil end
	local ok, c, pos = pcall(C_Map.GetWorldPosFromMapPos, map, V(x, y))
	if not ok then return nil end
	local wx, wy = xyOf(pos)
	return num(c), num(wx), num(wy)
end
-- A zone map's corners in the world, worked out once.
function Terrain.Bounds(map)
	if not map then return nil end
	local b = bounds[map]
	if b == nil then
		b = false
		local c1, top, left = worldAt(map, 0, 0)
		local c2, bottom, right = worldAt(map, 1, 1)
		if c1 and c1 == c2 and top and bottom and top ~= bottom and left ~= right then
			b = { c = c1, top = top, bottom = bottom, left = left, right = right }
		end
		bounds[map] = b
	end
	return b or nil
end
function Terrain.ToWorld(map, x, y)
	local b = Terrain.Bounds(map)
	if not b then return nil end
	return b.c, b.top + (b.bottom - b.top) * y, b.left + (b.right - b.left) * x
end
function Terrain.ToMap(map, wx, wy)
	local b = Terrain.Bounds(map)
	if not b then return nil end
	return (wy - b.left) / (b.right - b.left), (wx - b.top) / (b.bottom - b.top)
end

---------------------------------------------------------------------------
-- Polestar's walking router
---------------------------------------------------------------------------
local loadTried
local function addonLoaded(name)
	local C = G("C_AddOns")
	local f = (C and C.IsAddOnLoaded) or G("IsAddOnLoaded")
	if not f then return false end
	local ok, loaded = pcall(f, name)
	return ok and ME.Plain(loaded) and true or false
end
-- The router (nil when off, not installed or not loadable now) and why not.
function Terrain:Engine()
	if db().terrain == false then return nil, "off" end
	local P = G("Polestar_NavEngine")
	if type(P) ~= "table" and not loadTried and addonLoaded("Polestar") then
		if InCombatLockdown() then return nil, "combat" end
		loadTried = true
		local C = G("C_AddOns")
		local load = (C and C.LoadAddOn) or G("LoadAddOn")
		if load then pcall(load, "Polestar_Nav") end
		P = G("Polestar_NavEngine")
	end
	if type(P) == "table" and type(P.Find) == "function" then return P end
	return nil, addonLoaded("Polestar") and "unloaded" or "none"
end

-- Polestar's walking maps are big: loading them freezes the game for a
-- moment. Who follows routes gets them behind the loading screen instead of
-- at the first route.
function Terrain:LoadEarly()
	local h = ME.root.runHistory
	local last = h and h[#h]
	if not (last and (tonumber(last.t) or 0) > time() - 14 * 86400) then return end
	if ME.Gather.Learned("herb") or ME.Gather.Learned("ore") then self:Engine() end
end
function Terrain:OnLogin()
	local done
	ME:On("PLAYER_ENTERING_WORLD", function()
		if done then return end
		done = true
		ME.Call("walking maps", Terrain.LoadEarly, Terrain)
	end)
end

-- What the paths come from, for the windows: "polestar", "learned" or "off".
function Terrain:Source()
	if db().terrain == false then return "off" end
	if type(G("Polestar_NavEngine")) == "table" or (not loadTried and addonLoaded("Polestar")) then return "polestar" end
	return "learned"
end

---------------------------------------------------------------------------
-- What you ran into: drops, stuck places and ground walked (per zone)
---------------------------------------------------------------------------
local function ground(map)
	ME.root.ground = ME.root.ground or {}
	local g = ME.root.ground[map]
	if not g then
		g = { drops = {}, stuck = {}, walked = {}, cells = 0 }
		ME.root.ground[map] = g
	end
	return g
end
Terrain.Ground = ground

local function addMark(list, x, y)
	-- Close to one already kept: count it there instead.
	for _, m in ipairs(list) do
		if math.abs(m.x - x) < 0.004 and math.abs(m.y - y) < 0.004 then
			m.n = (m.n or 1) + 1
			m.t = time and time() or 0
			return m
		end
	end
	if #list >= MARK_CAP then table.remove(list, 1) end
	local m = { x = x, y = y, n = 1, t = time and time() or 0 }
	list[#list + 1] = m
	return m
end
function Terrain:Drop(map, x, y) Terrain.changed = (Terrain.changed or 0) + 1 return addMark(ground(map).drops, x, y) end
function Terrain:Stuck(map, x, y) Terrain.changed = (Terrain.changed or 0) + 1 return addMark(ground(map).stuck, x, y) end
function Terrain:Marks(map)
	local g = ME.root.ground and ME.root.ground[map]
	return g and #g.drops or 0, g and #g.stuck or 0
end
function Terrain:Forget(map)
	if map then
		if ME.root.ground then ME.root.ground[map] = nil end
	else
		ME.root.ground = {}
	end
	Terrain.walkTotal = nil
	Terrain.changed = (Terrain.changed or 0) + 1
end

-- Called 4 times a second while a route is followed: ground walked, and
-- drops (a fall of more than DROP_SECONDS, kept where it began).
-- Returns "drop", x, y (where you went over) when one just ended.
local track = {}
function Terrain:Track(map, x, y, w, h)
	if db().learnGround == false then return end
	local now = GetTime()
	local falling = G("IsFalling") and ME.Plain(IsFalling()) and true or false
	local flying = (G("IsFlying") and ME.Plain(IsFlying())) or (G("UnitOnTaxi") and ME.Plain(UnitOnTaxi("player")))
	local swimming = G("IsSwimming") and ME.Plain(IsSwimming())
	if flying or swimming or track.map ~= map then
		track.map, track.fallAt, track.x, track.y = map, nil, x, y
		return
	end
	if falling then
		if not track.fallAt then track.fallAt, track.fx, track.fy = now, track.x or x, track.y or y end
		return
	end
	local went
	if track.fallAt and now - track.fallAt >= DROP_SECONDS then
		self:Drop(map, track.fx, track.fy)
		went = true
	end
	local fx, fy = track.fx, track.fy
	local px, py = track.x, track.y
	track.fallAt, track.x, track.y = nil, x, y
	-- Ground walked (on foot or mounted): moving, or (speed hidden) moved.
	local speed = G("GetUnitSpeed") and num(GetUnitSpeed("player")) or 0
	local moved = px and w and h and ((x - px) * w) ^ 2 + ((y - py) * h) ^ 2 > 0.25
	if (speed > 0 or moved) and w and h then
		local g = ground(map)
		local key = math.floor(x * w / WALK_CELL) * 100000 + math.floor(y * h / WALK_CELL)
		if not g.walked[key] and (g.cells or 0) < WALK_CAP then
			g.walked[key] = true
			g.cells = (g.cells or 0) + 1
			g.walkedAt = time and time() or 0
			Terrain.walkTotal = (Terrain.walkTotal or Terrain.WalkedTotal()) + 1
			if Terrain.walkTotal > WALK_TOTAL then Terrain.TrimWalked(map) end
		end
	end
	if went then return "drop", fx, fy end
end

-- Walked cells kept in all zones.
function Terrain.WalkedTotal()
	local n = 0
	for _, g in pairs(ME.root.ground or {}) do
		if type(g) == "table" then n = n + (tonumber(g.cells) or 0) end
	end
	return n
end
-- Over the total: the walked ground of the zones walked longest ago goes
-- (drops and stuck places stay), never the zone you are in.
function Terrain.TrimWalked(keepMap, cap)
	cap = cap or WALK_TOTAL
	local total = Terrain.WalkedTotal()
	while total > cap do
		local oldMap, oldAt
		for m, g in pairs(ME.root.ground or {}) do
			if m ~= keepMap and type(g) == "table" and (tonumber(g.cells) or 0) > 0 and (not oldAt or (g.walkedAt or 0) < oldAt) then
				oldMap, oldAt = m, g.walkedAt or 0
			end
		end
		if not oldMap then break end
		local g = ME.root.ground[oldMap]
		total = total - (tonumber(g.cells) or 0)
		g.walked, g.cells = {}, 0
	end
	Terrain.walkTotal = total
	return total
end

---------------------------------------------------------------------------
-- Learned paths: round the drops and stuck places near a leg
---------------------------------------------------------------------------
local function marksNear(map, w, h, ax, ay, bx, by)
	local g = ME.root.ground and ME.root.ground[map]
	if not g then return {} end
	local out = {}
	local lo_x, hi_x = math.min(ax, bx) - MARGIN, math.max(ax, bx) + MARGIN
	local lo_y, hi_y = math.min(ay, by) - MARGIN, math.max(ay, by) + MARGIN
	for _, kind in ipairs({ "drops", "stuck" }) do
		for _, m in ipairs(g[kind]) do
			local px, py = m.x * w, m.y * h
			if px >= lo_x and px <= hi_x and py >= lo_y and py <= hi_y then
				out[#out + 1] = { px = px, py = py, r = kind == "drops" and DROP_RADIUS or STUCK_RADIUS }
			end
		end
	end
	return out, g
end

local function segHits(marks, ax, ay, bx, by, pad)
	local dx, dy = bx - ax, by - ay
	local dd = dx * dx + dy * dy
	for _, m in ipairs(marks) do
		local t = dd > 0 and math.max(0, math.min(1, ((m.px - ax) * dx + (m.py - ay) * dy) / dd)) or 0
		local ex, ey = ax + t * dx - m.px, ay + t * dy - m.py
		local r = m.r + (pad or 0)
		if ex * ex + ey * ey < r * r then return true end
	end
	return false
end

-- A binary heap of { f, i }.
local function push(h, f, i)
	local n = #h + 1
	h[n] = { f, i }
	while n > 1 do
		local p = math.floor(n / 2)
		if h[p][1] <= h[n][1] then break end
		h[p], h[n] = h[n], h[p]
		n = p
	end
end
local function pop(h)
	local top = h[1]
	local n = #h
	h[1] = h[n]
	h[n] = nil
	n = n - 1
	local i = 1
	while true do
		local l, r, s = i * 2, i * 2 + 1, i
		if l <= n and h[l][1] < h[s][1] then s = l end
		if r <= n and h[r][1] < h[s][1] then s = r end
		if s == i then break end
		h[i], h[s] = h[s], h[i]
		i = s
	end
	return top
end

-- The leg a -> b (yards on a w x h map) round what you ran into: points
-- between them, or nil when the straight line is clear (or no way is found).
function Terrain.LearnedPath(map, w, h, a, b)
	local ax, ay, bx, by = a.x * w, a.y * h, b.x * w, b.y * h
	local marks, g = marksNear(map, w, h, ax, ay, bx, by)
	if #marks == 0 or not segHits(marks, ax, ay, bx, by) then return nil end
	local ox, oy = math.min(ax, bx) - MARGIN, math.min(ay, by) - MARGIN
	local cols = math.ceil((math.abs(bx - ax) + 2 * MARGIN) / CELL) + 1
	local rows = math.ceil((math.abs(by - ay) + 2 * MARGIN) / CELL) + 1
	local function cellOf(px, py)
		return math.max(0, math.min(cols - 1, math.floor((px - ox) / CELL))), math.max(0, math.min(rows - 1, math.floor((py - oy) / CELL)))
	end
	local function centre(c, r) return ox + (c + 0.5) * CELL, oy + (r + 0.5) * CELL end
	-- Cost of entering a cell: near a mark dear (passable, so a herb on a
	-- ledge's edge still has a way), walked ground cheapest.
	local costs = {}
	local function cost(c, r)
		local k = r * cols + c
		local v = costs[k]
		if v then return v end
		local px, py = centre(c, r)
		v = 1.3
		for _, m in ipairs(marks) do
			local dx, dy = px - m.px, py - m.py
			if dx * dx + dy * dy < m.r * m.r then v = 40 break end
		end
		if v < 40 and g.walked[math.floor(px / WALK_CELL) * 100000 + math.floor(py / WALK_CELL)] then v = 1 end
		costs[k] = v
		return v
	end
	local sc, sr = cellOf(ax, ay)
	local gc, gr = cellOf(bx, by)
	local start, goal = sr * cols + sc, gr * cols + gc
	local gs, from, closed = { [start] = 0 }, {}, {}
	local heap = {}
	local function hcost(c, r) local dx, dy = (c - gc), (r - gr) return math.sqrt(dx * dx + dy * dy) end
	push(heap, hcost(sc, sr), start)
	local found
	local steps = 0
	while #heap > 0 do
		local cur = pop(heap)[2]
		if cur == goal then found = true break end
		if not closed[cur] then
			closed[cur] = true
			steps = steps + 1
			if steps > 60000 then break end
			local c, r = cur % cols, math.floor(cur / cols)
			for dc = -1, 1 do
				for dr = -1, 1 do
					if dc ~= 0 or dr ~= 0 then
						local nc, nr = c + dc, r + dr
						if nc >= 0 and nr >= 0 and nc < cols and nr < rows then
							local k = nr * cols + nc
							if not closed[k] then
								local step = (dc ~= 0 and dr ~= 0) and 1.4142 or 1
								local ng = gs[cur] + step * cost(nc, nr)
								if not gs[k] or ng < gs[k] then
									gs[k], from[k] = ng, cur
									push(heap, ng + hcost(nc, nr), k)
								end
							end
						end
					end
				end
			end
		end
	end
	if not found then return nil end
	local cells = {}
	local k = goal
	while k and k ~= start do
		table.insert(cells, 1, k)
		k = from[k]
	end
	-- Pull the string: keep a corner only where skipping it would pass a mark.
	local raw = { { px = ax, py = ay } }
	for i = 1, #cells - 1 do
		local c, r = cells[i] % cols, math.floor(cells[i] / cols)
		local px, py = centre(c, r)
		raw[#raw + 1] = { px = px, py = py }
	end
	raw[#raw + 1] = { px = bx, py = by }
	local keep = { raw[1] }
	local i = 1
	while i < #raw do
		local j = #raw
		while j > i + 1 and segHits(marks, raw[i].px, raw[i].py, raw[j].px, raw[j].py, 2) do j = j - 1 end
		keep[#keep + 1] = raw[j]
		i = j
	end
	local pts = {}
	for n = 2, #keep - 1 do pts[#pts + 1] = { x = keep[n].px / w, y = keep[n].py / h } end
	return pts
end

---------------------------------------------------------------------------
-- Asking for a leg's path (one Polestar search at a time)
---------------------------------------------------------------------------
local cache, cached = {}, {}
local queue, busy = {}, nil

local function yardsOf(w, h, a, pts, b)
	local L, px, py = 0, a.x * w, a.y * h
	for _, p in ipairs(pts) do
		local x, y = p.x * w, p.y * h
		L = L + math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
		px, py = x, y
	end
	return L + math.sqrt((b.x * w - px) ^ 2 + (b.y * h - py) ^ 2)
end

local function keep(key, res)
	if not key then return end
	if not cache[key] then
		cached[#cached + 1] = key
		if #cached > 600 then cache[table.remove(cached, 1)] = nil end
	end
	cache[key] = res
end

local pump
local function learnedOrStraight(q, why)
	local w, h = ME.HerbMap.MapSize(q.map)
	local pts = Terrain.LearnedPath(q.map, w, h, q.a, q.b)
	local res = { ok = true, pts = pts or {}, source = pts and "learned" or "straight", why = why }
	res.yards = yardsOf(w, h, q.a, res.pts, q.b)
	return res
end

-- Answers that only say why no search was made now (in combat, the
-- walking map not loaded, a timeout or an error) are not kept: the next ask
-- searches again. Polestar's own "no walk there" answers are kept.
local LASTING = { unreachable = true, offmesh = true, outside = true }
Terrain.LASTING = LASTING

-- Answers go out on the next frame, outside any search's coroutine.
local function finish(q, res)
	if not q.live and (res.why == nil or LASTING[res.why]) then keep(q.key, res) end
	ME.After(0, function()
		local ok, err = pcall(q.cb, res)
		if not ok then ME:Print("Herb route path failed: " .. tostring(err)) end
	end)
end

function pump()
	if busy or #queue == 0 then return end
	local q = table.remove(queue, 1)
	local P, notWhy = Terrain:Engine()
	local c, ax, ay = Terrain.ToWorld(q.map, q.a.x, q.a.y)
	local c2, bx, by = Terrain.ToWorld(q.map, q.b.x, q.b.y)
	if not (P and c and c == c2) or (P.Available and not ME.Plain((ME.Try(P.Available, c)))) then
		-- No router for now (combat, not loaded yet): straight, not kept.
		local why = P and "nomap" or ((notWhy == "combat" or notWhy == "unloaded") and notWhy or nil)
		finish(q, learnedOrStraight(q, why))
		return pump()
	end
	local token = {}
	busy = token
	local function done(res)
		if busy ~= token then return end
		busy = nil
		finish(q, res)
		-- The next search starts on the next frame, never from inside the
		-- router's own callback: a chain of searches there would all run on
		-- the router's script time.
		ME.After(0, pump)
	end
	local faction = G("UnitFactionGroup") and ME.Plain((UnitFactionGroup("player")))
	local opts = { profile = (faction == "Alliance" or faction == "Horde") and faction or nil }
	local t0 = G("debugprofilestop") and debugprofilestop()
	local ok, err = pcall(P.Find, c, { x = ax, y = ay }, { x = bx, y = by }, function(points, cost, job)
		if type(points) ~= "table" then
			-- No walk: unreachable or off the walking maps. Keep the straight
			-- line (or what you learned) and say why.
			local res = learnedOrStraight(q, type(cost) == "string" and cost or "unreachable")
			res.ok = not (cost == "unreachable" or cost == "offmesh" or cost == "outside")
			done(res)
			return
		end
		local w, h = ME.HerbMap.MapSize(q.map)
		local pts = {}
		for i = 2, #points do
			local p = points[i]
			local x, y = Terrain.ToMap(q.map, p.x, p.y)
			if x and y then pts[#pts + 1] = { x = x, y = y } end
		end
		-- The last point is the goal itself (or as near as the walk gets).
		local last = pts[#pts]
		if last and math.abs((last.x - q.b.x) * w) < 4 and math.abs((last.y - q.b.y) * h) < 4 then pts[#pts] = nil end
		done({ ok = true, pts = pts, source = "polestar", yards = num(job and job.yards) or yardsOf(w, h, q.a, pts, q.b), reached = job and job.reached ~= nil })
	end, opts)
	-- How long asking took (/ce perf): a slow ask is the router working
	-- on our time.
	if t0 and ME.PerfNote then ME.PerfNote("Polestar path request", debugprofilestop() - t0) end
	if not ok then
		busy = nil
		finish(q, learnedOrStraight(q, "error"))
		Terrain.lastError = tostring(err)
		return pump()
	end
	ME.After(TIMEOUT, function() if busy == token then done(learnedOrStraight(q, "timeout")) end end)
end

-- The walk from a to b ({x, y} 0-1 on map); cb(res) once. live: from where
-- you stand (not kept, and first in line). owner: who asked (Cancel(owner)
-- drops only that one's searches). The answer is shared with the cache:
-- copy it before changing it.
function Terrain:Path(map, a, b, cb, live, owner)
	if not map then return end
	local key = not live and ("%d:%.4f:%.4f:%.4f:%.4f:%d"):format(map, a.x, a.y, b.x, b.y, Terrain.changed or 0) or nil
	if key and cache[key] then
		local res = cache[key]
		ME.After(0, function() cb(res) end)
		return
	end
	local q = { map = map, a = { x = a.x, y = a.y }, b = { x = b.x, y = b.y }, cb = cb, key = key, live = live, owner = owner }
	if live then table.insert(queue, 1, q) else queue[#queue + 1] = q end
	pump()
end

-- Drops what is waiting for this owner (a loop given up, or replaced). Their
-- callbacks never come: the owner resets itself. Without an owner, every
-- search that is not from where you stand.
function Terrain:Cancel(owner)
	for i = #queue, 1, -1 do
		local q = queue[i]
		if not q.live and (owner == nil or q.owner == owner) then table.remove(queue, i) end
	end
end
-- Searches waiting for this owner (for tests and the window).
function Terrain:Waiting(owner)
	local n = 0
	for _, q in ipairs(queue) do if owner == nil or q.owner == owner then n = n + 1 end end
	return n
end

function Terrain:Busy() return busy ~= nil or #queue > 0 end
