-- ClassEverything: live herb detection.
--
-- The game does not tell addons which herbs are up, but its interact
-- system does mark the herb in front of you (the same "soft interact"
-- target the herb icons and sparkles in Nodes.lua use) once you are within
-- the interact range (SoftTargetInteractRange, set by the herb icons
-- option). So:
--   * a herb marked near a known spot: that spot is UP. The arrow and the
--     overlay lead to it until it is picked or left behind.
--   * a known spot well inside that range and in front of you, with nothing
--     marked for a moment: that spot is EMPTY (picked by someone, or not
--     spawned). It counts as regrowing, and the route skips it while so.
-- Each spot keeps how often it was up or empty, and routes weigh spots by
-- that. Empties are only trusted once a herb has been marked at least once
-- (proof that marking works in this client); if herbs keep being picked
-- and none was ever marked, the detection switches itself off.
local ME = ClassEverything
local Live = ME:NewModule("LiveNodes")

local function G(name) return rawget(_G, name) end
local function db() return ME.db.routes end
local function key(x, y) return ("%.4f:%.4f"):format(x, y) end
Live.Key = key

local function root()
	ME.root.live = ME.root.live or { herbs = 0, empties = 0 }
	return ME.root.live
end
local function bucket(name, map)
	ME.root[name] = ME.root[name] or {}
	ME.root[name][map] = ME.root[name][map] or {}
	return ME.root[name][map]
end
local function upOn(map) return bucket("liveUp", map) end         -- key -> { t, id, x, y }
local function emptyOn(map) return bucket("liveEmpty", map) end   -- key -> time()
local function seenOn(map) return bucket("liveSeen", map) end     -- key -> { up, empty }

---------------------------------------------------------------------------
-- Regrowth: learned per zone from spots you picked and later saw up again,
-- else the routes.respawnMinutes setting. A spot is seen again only when you
-- come by, so most of those times are really how long your loop takes; the
-- quick ones among the last few say how fast herbs grow (kept between 3 and
-- 30 minutes).
---------------------------------------------------------------------------
local REGROW_MIN, REGROW_MAX = 180, 1800 -- seconds a learned regrowth is kept between
local REGROW_SAMPLES = 3                 -- regrowths seen in a zone before it is trusted
local REGROW_KEEP = 15                   -- regrowths kept a zone
local function setting() return math.max(1, tonumber(db().respawnMinutes) or 5) * 60 end
local function regrowList(map)
	local all = ME.root.regrow
	return all and map and all[map] or nil
end
local REGROW_QUICK = 0.2                 -- the quickest fifth of them counts
local worked = {}                        -- map -> what its list came to (asked for all the time)
-- Seconds a spot takes to grow back on this map; and whether it is learned
-- (with how many regrowths it comes from).
function Live:Regrow(map)
	local list = regrowList(map)
	if type(list) ~= "table" or #list < REGROW_SAMPLES then return setting(), false, list and #list or 0 end
	local w = worked[map]
	if not (w and w.list == list and w.n == #list and w.last == list[#list]) then
		local s = {}
		for i, v in ipairs(list) do s[i] = v end
		table.sort(s)
		w = { list = list, n = #s, last = list[#list], secs = s[math.max(1, math.ceil(#s * REGROW_QUICK))] }
		worked[map] = w
	end
	return math.max(REGROW_MIN, math.min(REGROW_MAX, w.secs)), true, w.n
end
-- A spot picked `secs` ago is up again: one regrowth seen. Too soon (another
-- herb beside it) or too late (it may have been up long before you came by)
-- says little, and is not kept.
function Live:LearnRegrow(map, secs)
	if not map or type(secs) ~= "number" or secs < 90 or secs > 2700 then return end
	ME.root.regrow = ME.root.regrow or {}
	local list = ME.root.regrow[map] or {}
	ME.root.regrow[map] = list
	list[#list + 1] = math.floor(secs + 0.5)
	while #list > REGROW_KEEP do table.remove(list, 1) end
	worked[map] = nil
end
local herePlace
local function respawn() return (Live:Regrow(herePlace)) end
local function getCVar(name)
	local get = (C_CVar and C_CVar.GetCVar) or G("GetCVar")
	local v = get and ME.Try(get, name)
	if v == nil or ME.issecret(v) then return nil end
	return v
end

-- How far ahead the game marks a herb (yards).
function Live.Range()
	local r = tonumber(getCVar("SoftTargetInteractRange") or "") or ME.db.qol.nodeRange or 20
	return math.max(5, math.min(60, r))
end
-- Half the cone in front of you the game looks in (radians).
local function halfArc()
	local arc = tonumber(getCVar("SoftTargetInteractArc") or "")
	local deg = ({ [0] = 22, [1] = 45, [2] = 90 })[arc or 0] or 22
	return math.rad(deg * 0.8)
end

function Live:On()
	return db().liveNodes ~= false
end
function Live:Proven() return root().proven == true end
-- The game is not marking anything for mouse and keyboard.
local function keyOff() return ME.Nodes and ME.Nodes.InteractKeyOff and ME.Nodes.InteractKeyOff() end

---------------------------------------------------------------------------
-- Known spots near you
---------------------------------------------------------------------------
local cache = { map = nil, at = 0, list = {} }
local function spots(map)
	local now = GetTime()
	if cache.map ~= map or now - cache.at > 5 then
		cache.at = now
		local nodes, stamp = ME.HerbMap:NodesOn(map)
		-- Worked out again only when the zone's spots changed.
		if cache.map ~= map or cache.stamp ~= stamp then
			local list = {}
			for _, n in ipairs(nodes) do
				local best, bc = n.id, 0
				for id, c in pairs(n.ids or {}) do if c > bc then best, bc = id, c end end
				list[#list + 1] = { x = n.x, y = n.y, id = best, ids = n.ids, key = key(n.x, n.y) }
			end
			cache.map, cache.stamp, cache.list = map, stamp, list
		end
	end
	return cache.list
end

local function nearest(map, x, y, maxYd, id)
	local w, h = ME.HerbMap.MapSize(map)
	local best, bd
	for _, s in ipairs(spots(map)) do
		local d = math.sqrt(((s.x - x) * w) ^ 2 + ((s.y - y) * h) ^ 2)
		-- A spot that had this herb counts a little nearer than one that never did.
		local dd = d
		if id and s.ids and not s.ids[id] and s.id ~= id then dd = d + 6 end
		if d <= maxYd and (not bd or dd < bd) then best, bd = s, dd end
	end
	return best
end

---------------------------------------------------------------------------
-- What the game marks now
---------------------------------------------------------------------------
-- nil: nothing marked (or an NPC); false: an object that is not a herb
-- (ore, a chest); a herb's item ID, or true for a herb-like object whose
-- name the game hides.
local function marked()
	local isObj = ME.Bool(ME.Try(G("UnitIsGameObject"), "softinteract"))
	if not isObj then
		local guid = ME.Plain((ME.Try(UnitGUID, "softinteract")))
		isObj = type(guid) == "string" and guid:find("^GameObject") ~= nil
	end
	if not isObj then return nil end
	local name = ME.Plain((ME.Try(UnitName, "softinteract")))
	if type(name) ~= "string" then return true end
	return ME.Herbs.NodeByName(name) or false, name
end
Live.Marked = marked

local stats = { herbs = 0, empties = 0, lastSeen = nil, lastEmpty = nil, lastMarked = nil, picks = 0 }
local chase -- { map, x, y, id, key, name, at }
local watch = {} -- key -> seconds a spot sat in range, in front, with nothing marked

local function count(map, k, what)
	local s = seenOn(map)
	s[k] = s[k] or { up = 0, empty = 0 }
	s[k][what] = s[k][what] + 1
	s[k].t = time()
end

local picked = { guid = nil, at = 0 } -- the herb just picked (still marked a moment)
local UNKNOWN_SNAP = 10                -- yards: a herb where no spot is known keys to this grid when GUIDs are hidden
local function seeHerb(id, name)
	local map, x, y = ME.HerbMap.Here()
	if not map then return end
	herePlace = map
	local guid = ME.Plain((ME.Try(UnitGUID, "softinteract")))
	if type(guid) ~= "string" then guid = nil end
	-- The herb just picked, still marked a moment (its GUID, or any herb for 3 s when GUIDs are hidden).
	local since = GetTime() - picked.at
	if (guid ~= nil and guid == picked.guid and since < 10) or (guid == nil and since < 3) then return end
	local r = Live.Range()
	local known = type(id) == "number" and id or nil
	local spot = nearest(map, x, y, r + 12, known)
	-- An unnamed object counts only where a herb is known to grow.
	if not spot and not known then return end
	local sx, sy, k
	local w, h = ME.HerbMap.MapSize(map)
	if spot then
		sx, sy, k = spot.x, spot.y, spot.key
	elseif guid and chase and chase.guid == guid and chase.unknown then
		-- The same herb as before: it stays where it was first placed.
		sx, sy, k = chase.x, chase.y, chase.key
	else
		-- A herb where none was known: ahead of you, about half the range.
		local facing = G("GetPlayerFacing") and ME.Plain(GetPlayerFacing()) or 0
		local yd = r * 0.5
		sx, sy = x - math.sin(facing) * yd / w, y - math.cos(facing) * yd / h
		if guid then
			-- Keyed by the herb itself, so turning or walking up to it is still one herb.
			k = "g:" .. guid
		else
			-- No GUID: snapped to a grid; one close to the herb chased is that herb.
			if chase and chase.unknown and chase.map == map and math.sqrt(((chase.x - sx) * w) ^ 2 + ((chase.y - sy) * h) ^ 2) < 25 then
				sx, sy, k = chase.x, chase.y, chase.key
			else
				sx = (math.floor(sx * w / UNKNOWN_SNAP) + 0.5) * UNKNOWN_SNAP / w
				sy = (math.floor(sy * h / UNKNOWN_SNAP) + 0.5) * UNKNOWN_SNAP / h
				k = key(sx, sy)
			end
		end
	end
	known = known or (spot and spot.id)
	local ups = upOn(map)
	-- The same herb matched to another spot as you come closer: it moves.
	if chase and guid and chase.guid == guid and chase.key ~= k and chase.map == map then
		local s = seenOn(map)
		if s[chase.key] and s[chase.key].up > 0 then s[chase.key].up = s[chase.key].up - 1 end
		ups[chase.key] = nil
		if spot then count(map, k, "up") end
		ups[k] = { t = time(), id = known, x = sx, y = sy }
	end
	local old = ups[k]
	-- Each sighting counts once (the mark comes and goes as you turn).
	if not old or time() - old.t > respawn() then
		-- Only known spots keep a tally (that is what routes weigh).
		if spot then
			count(map, k, "up")
			-- Picked before, up again now: a regrowth seen. (Found empty says
			-- only that someone took it, not when.)
			local was = ME.root.picked and ME.root.picked[map] and ME.root.picked[map][k]
			-- (Not while a layer change is under way: a herb up on the new
			-- layer says nothing about how fast the old one's grew back.)
			if was and not (ME.Layer and ME.Layer:Switching()) then
				Live:LearnRegrow(map, time() - was)
				ME.root.picked[map][k] = nil
			end
		end
		stats.herbs = stats.herbs + 1
		root().herbs = (root().herbs or 0) + 1
	end
	ups[k] = { t = time(), id = known, x = sx, y = sy }
	emptyOn(map)[k] = nil
	watch[k] = nil
	stats.lastSeen = GetTime()
	if not root().proven then
		root().proven = true
		if Live:On() then
			ME:Print("Live herb detection works here: herbs the game marks in front of you show as UP on the overlay and the arrow leads to them; spots you pass with nothing there count as empty.")
		end
	end
	if not Live:On() then return end
	-- A new herb to go to (not the one already led to, however it is keyed).
	local fresh = not chase or (chase.key ~= k and not (guid and chase.guid == guid))
	chase = { map = map, x = sx, y = sy, id = known, key = k, name = name or (known and ME.Herbs.NodeInfo(known)) or "Herb", at = GetTime(), guid = guid, unknown = not spot or nil }
	if fresh then
		stats.pings = (stats.pings or 0) + 1
		if db().upSound ~= false then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.MAP_PING) or 3175, "SFX") end
		ME:Fire("HERB_SEEN", map, k, sx, sy, known)
	end
end

local function markEmpty(map, s)
	local k = s.key
	emptyOn(map)[k] = time()
	count(map, k, "empty")
	stats.empties = stats.empties + 1
	stats.lastEmpty = GetTime()
	root().empties = (root().empties or 0) + 1
	upOn(map)[k] = nil
	ME:Fire("HERB_EMPTY", map, k, s.x, s.y)
end

-- Seconds a spot still regrows after it was found empty (0: may be up).
function Live:EmptyLeft(map, k)
	local t = ME.root.liveEmpty and ME.root.liveEmpty[map] and ME.root.liveEmpty[map][k]
	if not t then return 0 end
	return math.max(0, t + (Live:Regrow(map)) - time())
end
-- When a spot was last seen up (seconds ago), while that is recent.
function Live:UpAgo(map, k)
	local u = ME.root.liveUp and ME.root.liveUp[map] and ME.root.liveUp[map][k]
	if not u then return nil end
	local ago = time() - u.t
	if ago > 180 then return nil end
	return ago
end
-- The herb to go to now: { map, x, y, id, key, name } or nil.
function Live:Chase(map)
	if not (chase and self:On()) then return nil end
	if map and chase.map ~= map then return nil end
	return chase
end
function Live:Drop() chase = nil end

-- How a spot does against the rest of the zone (1: no idea yet), from
-- how often it was up or empty when you came by. f is the zone's share of
-- spots up (Routes:Active).
function Live:Factor(map, x, y, f)
	if db().liveNodes == false then return 1 end
	local s = ME.root.liveSeen and ME.root.liveSeen[map] and ME.root.liveSeen[map][key(x, y)]
	if not s or s.up + s.empty < 2 then return 1 end
	f = math.max(0.05, math.min(0.95, f or 0.5))
	local K = 3
	local est = (s.up + f * K) / (s.up + s.empty + K)
	return math.max(0.25, math.min(1 / f, est / f))
end

---------------------------------------------------------------------------
-- The watch
---------------------------------------------------------------------------
local lastTick
local function tick()
	local now = GetTime()
	herePlace = ME.HerbMap.Here()
	local dt = lastTick and math.min(0.5, now - lastTick) or 0.2
	lastTick = now
	local m, name = marked()
	if m then
		stats.lastMarked = now
		seeHerb(m, name)
	end
	local map, x, y = ME.HerbMap.Here()
	if not map then return end
	local w, h = ME.HerbMap.MapSize(map)
	-- The herb you were led to: left behind, or long gone.
	if chase then
		local d = math.sqrt(((chase.x - x) * w) ^ 2 + ((chase.y - y) * h) ^ 2)
		if chase.map ~= map or now - chase.at > 90 or (d > Live.Range() + 25 and not m) then chase = nil end
	end
	-- Empty spots: only once marking is known to work, and while nothing
	-- at all is marked (a marked chest could hide a herb behind it).
	if not (Live:On() and Live:Proven()) or m ~= nil or keyOff() then
		for k in pairs(watch) do watch[k] = nil end
		return
	end
	if ME.Bool(UnitAffectingCombat("player")) or ME.Bool(ME.Try(G("UnitOnTaxi"), "player")) or ME.Bool(ME.Try(G("UnitIsDeadOrGhost"), "player")) then return end
	local facing = G("GetPlayerFacing") and ME.Plain(GetPlayerFacing())
	if not facing then return end
	local r = Live.Range() * 0.7
	local arc = halfArc()
	local near = {}
	for _, s in ipairs(spots(map)) do
		local e, n = (s.x - x) * w, -(s.y - y) * h
		local d = math.sqrt(e * e + n * n)
		if d <= r then
			local bearing = math.atan2(-e, n)
			local off = math.abs((bearing - facing + math.pi) % (2 * math.pi) - math.pi)
			if d < 4 or off <= arc then
				near[s.key] = true
				local recent = upOn(map)[s.key]
				-- (Nothing there because you just picked it is not news.)
				if not (recent and time() - recent.t < 20) and (ME.Overlay.RegrowLeft(map, s.key)) <= 0 then
					watch[s.key] = (watch[s.key] or 0) + dt
					if watch[s.key] >= 0.6 then
						watch[s.key] = nil
						markEmpty(map, s)
					end
				end
			end
		end
	end
	for k in pairs(watch) do if not near[k] then watch[k] = nil end end
end

-- For tests: one watch step, as if dt seconds had passed.
Live._Tick = function(dt) lastTick = GetTime() - (dt or 0.2) tick() end
Live._stats = stats

-- A pick: the herb led to is done; and it proves marking works or not.
local function onPick(id)
	if not ME.Herbs.NodeInfo(id) then return end
	picked.guid, picked.at = ME.Plain((ME.Try(UnitGUID, "softinteract"))), GetTime()
	local map, x, y = ME.HerbMap.Here()
	if chase and map == chase.map then
		local w, h = ME.HerbMap.MapSize(map)
		if math.sqrt(((chase.x - x) * w) ^ 2 + ((chase.y - y) * h) ^ 2) <= Live.Range() + 15 then
			if upOn(map)[chase.key] then upOn(map)[chase.key] = nil end
			chase = nil
		end
	end
	-- You stood at that herb to pick it: the game should have marked it.
	if root().proven or not Live:On() or keyOff() then return end
	if stats.lastMarked and GetTime() - stats.lastMarked < 15 then return end
	stats.picks = stats.picks + 1
	if stats.picks >= 6 then
		db().liveNodes = false
		root().off = "never marked a herb"
		ME:Print("Live herb detection switched itself off: the game never marked a herb you picked (6 picks), so it cannot tell here which herbs are up. "
			.. "Turn on 'Show an icon over herbs and ore in front of you', then 'Live herb detection' in /ce options, to try again.")
	end
end

function Live:Status()
	local r = root()
	return {
		on = self:On(), proven = r.proven == true, keyOff = keyOff() and true or false, range = Live.Range(),
		herbs = stats.herbs, empties = stats.empties, allHerbs = r.herbs or 0, allEmpties = r.empties or 0,
		lastSeen = stats.lastSeen, off = r.off, marked = marked(),
	}
end

-- Turned back on by hand: give it another go.
function Live:ApplySettings()
	if self:On() then root().off = nil stats.picks = 0 end
end

-- Started a route: say if the game's settings stop the detection.
function Live:RouteStarted()
	if not self:On() then return end
	if keyOff() then
		ME:Print("Live herb detection needs the game's 'Enable Interact Key' setting (off now): type |cff69ccf0/ce herbicons|r to turn it on.")
	end
end

function Live:OnLogin()
	ME:On("PLAYER_SOFT_INTERACT_CHANGED", function()
		local m, name = marked()
		if m then stats.lastMarked = GetTime() seeHerb(m, name) end
	end)
	ME:Listen("HERB_LOOTED", onPick)
	ME.NewTicker(0.2, function()
		if not (ME.Routes:Following() or (ME.Overlay and ME.Overlay:Shown())) then lastTick = nil return end
		ME.Call("live herbs", tick)
	end)
	-- Old marks go, now and then.
	Live:Prune()
	ME.NewTicker(300, function() ME.Call("live herbs prune", Live.Prune, Live) end)
end

-- Keeps the saved marks small: up and empty marks an hour at most (and
-- SEEN_CAP a zone), tallies a month at most and SEEN_CAP a zone (the
-- oldest go). Tallies of herbs where no spot was known (an old version
-- counted those at a new place every moment) go too.
local SEEN_CAP, MARK_CAP = 1500, 400
local function trim(list, cap, stamp)
	local n, order = 0, {}
	for k, v in pairs(list) do n = n + 1 order[n] = k end
	if n <= cap then return end
	table.sort(order, function(a, b) return (stamp(list[a]) or 0) < (stamp(list[b]) or 0) end)
	for i = 1, n - cap do list[order[i]] = nil end
end
function Live:Prune(now)
	now = now or time()
	local function stampOf(v) return type(v) == "table" and v.t or v end
	for _, name in ipairs({ "liveUp", "liveEmpty" }) do
		for _, list in pairs(ME.root[name] or {}) do
			for k, v in pairs(list) do
				local t = stampOf(v)
				if type(t) ~= "number" or t < now - 3600 or type(k) ~= "string" or k:sub(1, 2) == "g:" and t < now - 1800 then list[k] = nil end
			end
			trim(list, MARK_CAP, stampOf)
		end
	end
	for _, list in pairs(ME.root.liveSeen or {}) do
		for k, v in pairs(list) do
			if type(v) ~= "table" or type(k) ~= "string" or k:sub(1, 2) == "g:" then
				list[k] = nil
			elseif v.t and v.t < now - 30 * 86400 then
				list[k] = nil
			elseif not v.t and (v.empty or 0) == 0 and (v.up or 0) <= 1 then
				-- From before tallies were dated: a single sighting is most likely a stray.
				list[k] = nil
			end
		end
		trim(list, SEEN_CAP, function(v) return v.t end)
	end
end
