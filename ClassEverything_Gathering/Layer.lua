-- ClassEverything: which layer of the world you are on, and herb spots kept
-- per layer.
--
-- A busy realm runs several copies ("layers") of each continent, and
-- LayerSwap and group invites move you between them. Every layer has its
-- own herbs and veins: a spot you picked on one layer is very likely up on
-- another. So the spots you picked, found empty or saw up (Overlay.lua,
-- LiveNodes.lua) are kept per layer: switching layers puts away this
-- layer's and brings back the new one's (empty for a layer you have not
-- been on lately), and switching back restores them. Routes then lead
-- straight back to spots that are fresh on the new layer.
--
-- The game does not name the layer, but every creature's ID carries it:
-- Creature-0-<server>-<instance>-<zone UID>-<npc>-<spawn>, where the zone
-- UID differs between layers. IDs are readable out of combat only, from
-- nameplates, your target and the mouse; two creatures must agree before a
-- new layer counts.
local ME = ClassEverything
local Layer = ME:NewModule("Layer")

local function G(name) return rawget(_G, name) end
local SWAP = { "picked", "liveEmpty", "liveUp" } -- ME.root tables kept per layer
local KEEP_SECS = 3 * 3600  -- a layer's spots are kept this long after you leave it
local KEEP_LAYERS = 8
local CONFIRM = 2           -- different creatures that must agree on a new layer
local SEEN_SECS = 6 * 3600  -- "layers seen here" counts this far back

local current        -- the layer now ("<instance>-<zone UID>"), once known this session
local pending        -- { key, n, guids = {} } a new layer seen, not yet confirmed
local herePlace      -- the map you were on when the current layer was last seen

local function db() return ME.db.routes end
local function on() return db().perLayer ~= false end

local function store()
	ME.root.layers = ME.root.layers or {}
	local s = ME.root.layers
	s.saved = s.saved or {}
	s.seen = s.seen or {}
	return s
end

local function realm()
	local r = G("GetRealmName") and ME.Plain((ME.Try(GetRealmName)))
	return type(r) == "string" and r ~= "" and r or "?"
end

-- The layer a creature is on, from its ID: "<instance>-<zone UID>", and the
-- instance (the continent or dungeon copy). nil for players, pets, objects
-- and IDs the game keeps secret (in combat).
function Layer.FromGUID(guid)
	guid = ME.Plain(guid)
	if type(guid) ~= "string" then return nil end
	local inst, zone = guid:match("^Creature%-%d+%-%d+%-(%d+)%-(%d+)%-")
	if not zone or zone == "0" then return nil end
	return inst .. "-" .. zone, inst
end

-- The layer you are on ("<instance>-<zone UID>"), or nil while not known.
function Layer:Current() return current end
-- Known, and no other layer seen since.
function Layer:Steady() return current ~= nil and pending == nil end
-- A new layer seen moments ago and not yet confirmed: you may be between
-- layers, so what is up or empty right now says nothing about the old one.
function Layer:Switching() return pending ~= nil and GetTime() - pending.at < 30 end

-- A short name for a layer: its zone UID.
function Layer.Label(key)
	if type(key) ~= "string" then return "?" end
	return key:match("%-(%d+)$") or key
end

-- How many layers of this continent you have been on in the last hours.
function Layer:Count()
	if not current then return 0 end
	local inst = current:match("^(%d+)%-")
	local list = store().seen[realm() .. "/" .. inst]
	local n, cutoff = 0, time() - SEEN_SECS
	for _, t in pairs(list or {}) do if t >= cutoff then n = n + 1 end end
	return n
end

local function prune(s)
	local cutoff = time() - KEEP_SECS
	local list = {}
	for k, v in pairs(s.saved) do
		if type(v) ~= "table" or (v.at or 0) < cutoff then s.saved[k] = nil else list[#list + 1] = k end
	end
	table.sort(list, function(a, b) return (s.saved[a].at or 0) > (s.saved[b].at or 0) end)
	for i = KEEP_LAYERS + 1, #list do s.saved[list[i]] = nil end
	for inst, l in pairs(s.seen) do
		for z, t in pairs(l) do if t < time() - SEEN_SECS then l[z] = nil end end
		if next(l) == nil then s.seen[inst] = nil end
	end
end

-- Spots of one map waiting in a saved layer: picked or found empty (and
-- still regrowing there by the clock).
local function waiting(saved, map)
	local n = 0
	if type(saved) ~= "table" or not map then return 0 end
	local regrow = ME.LiveNodes and ME.LiveNodes.Regrow and (ME.LiveNodes:Regrow(map)) or 300
	for _, name in ipairs({ "picked", "liveEmpty" }) do
		local t = saved[name] and saved[name][map]
		for _, when in pairs(t or {}) do
			if type(when) == "number" and when + regrow > time() then n = n + 1 end
		end
	end
	return n
end

-- Now on layer `key`: put this layer's spots away and bring the new one's.
local function switch(key)
	local s = store()
	local full = realm() .. "/" .. key
	local old = s.now
	local map = ME.HerbMap and (ME.HerbMap.Here())
	current, pending = key, nil
	-- Layers seen on this continent.
	local inst, zone = key:match("^(%d+)%-(%d+)$")
	local sk = realm() .. "/" .. (inst or "?")
	s.seen[sk] = s.seen[sk] or {}
	s.seen[sk][zone or key] = time()
	if old == full then
		herePlace = map
		return
	end
	local left
	if old and on() then
		-- The tables in use belong to the layer you were on (also across a /reload).
		left = { at = time() }
		for _, name in ipairs(SWAP) do left[name] = ME.root[name] end
		s.saved[old] = left
		local back = s.saved[full]
		for _, name in ipairs(SWAP) do ME.root[name] = back and back[name] or nil end
		s.saved[full] = nil
	end
	s.now, s.since = full, time()
	prune(s)
	-- A hop is a new layer of the same continent, in the same zone; a new
	-- continent, a dungeon or a new zone only swaps quietly.
	local oldInst = old and old:match("/(%d+)%-")
	local hop = old ~= nil and oldInst == inst and old:match("^(.-)/") == realm() and herePlace ~= nil and herePlace == map
	herePlace = map
	if hop then
		Layer.hops = (Layer.hops or 0) + 1
		local fresh = left and waiting(left, map) or 0
		if on() and db().layerChat ~= false then
			local zoneName = G("GetZoneText") and ME.Plain((ME.Try(GetZoneText))) or "this zone"
			if fresh > 0 then
				ME:Print(("New layer (%s). %d spot%s you picked or found empty in %s are fresh on this layer: the route goes back to them."):format(
					Layer.Label(key), fresh, fresh == 1 and "" or "s", zoneName))
			else
				ME:Print(("New layer (%s)."):format(Layer.Label(key)))
			end
		end
		ME:Fire("LAYER_CHANGED", key, old, fresh)
	end
end

-- One creature seen on layer `key` (its ID tells which creature).
function Layer:Saw(key, guid)
	if not key then return end
	if key == current then
		pending = nil
		local map = ME.HerbMap and (ME.HerbMap.Here())
		if map then herePlace = map end
		return
	end
	if not pending or pending.key ~= key then pending = { key = key, n = 0, guids = {}, at = GetTime() } end
	if guid and not pending.guids[guid] then
		pending.guids[guid] = true
		pending.n = pending.n + 1
	end
	if pending.n >= CONFIRM then switch(key) end
end

-- What creature IDs have shown (for /ce layer): reads, hidden ones, and
-- the last 60 IDs' server, instance and zone parts.
local diag = { reads = 0, hidden = 0, recent = {} }
Layer.diag = diag
local function look(unit)
	if not unit then return end
	local raw = ME.Try(UnitGUID, unit)
	if raw == nil then return end
	local guid = ME.Plain(raw)
	diag.reads = diag.reads + 1
	if guid == nil then diag.hidden = diag.hidden + 1 return end
	if type(guid) ~= "string" or not guid:find("^Creature%-") then return end
	local server, inst, zone = guid:match("^Creature%-%d+%-(%d+)%-(%d+)%-(%d+)%-")
	if server then
		local r = diag.recent
		r[#r + 1] = { t = time(), server = server, inst = inst, zone = zone }
		if #r > 60 then table.remove(r, 1) end
	end
	local key = Layer.FromGUID(guid)
	if key then Layer:Saw(key, guid) end
end
Layer.Look = look

function Layer:OnLogin()
	store()
	ME:On("NAME_PLATE_UNIT_ADDED", look)
	ME:On("PLAYER_TARGET_CHANGED", function() look("target") end)
	ME:On("UPDATE_MOUSEOVER_UNIT", function() look("mouseover") end)
end

-- The parts of the creature IDs seen lately: "4455 (12), 4467 (3)".
local function partsLine(field)
	local n, order = {}, {}
	local cutoff = time() - 1800
	for _, r in ipairs(diag.recent) do
		if r.t >= cutoff then
			local v = r[field]
			if not n[v] then n[v] = 0 order[#order + 1] = v end
			n[v] = n[v] + 1
		end
	end
	local out = {}
	for _, v in ipairs(order) do out[#out + 1] = ("%s (%d)"):format(v, n[v]) end
	return #out > 0 and table.concat(out, ", ") or "none"
end

-- /ce layer
function Layer:Report()
	local s = store()
	if not current then
		ME:Print("Layer: not known yet (it is read from creatures near you out of combat).")
	end
	local function details()
		ME:Print(("  Creature IDs read this session: %d (%d hidden by the game). In the last 30 minutes, server part: %s; instance: %s; zone part (the layer): %s."):format(
			diag.reads, diag.hidden, partsLine("server"), partsLine("inst"), partsLine("zone")))
	end
	if not current then details() return end
	local parked = 0
	for _ in pairs(s.saved) do parked = parked + 1 end
	ME:Print(("Layer %s (%d of this continent seen in the last %d hours; spots kept for %d other layer%s)%s."):format(
		Layer.Label(current), self:Count(), SEEN_SECS / 3600, parked, parked == 1 and "" or "s",
		on() and "" or ". Keeping spots per layer is off (Options, Gathering)"))
	details()
end
