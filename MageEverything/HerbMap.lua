-- MageEverything: remembers where you picked herbs, and shows them.
--
-- Each time you loot a herb the spot is saved (account-wide, per zone map).
-- The spots show as herb icons on the world map and, when you are near,
-- on the minimap, coloured by the skill-up chance the herb gives you now.
-- If GatherMate2 is installed its herb database is shown too (dimmer), so
-- the pins are useful before you have gathered anywhere yourself.
local _, ME = ...
local HerbMap = ME:NewModule("HerbMap")

local function db() return ME.db.herbs end
local function G(name) return rawget(_G, name) end

local MERGE_YARDS = 15       -- loots this close together are one node
local MINIMAP_PINS = 14
-- Minimap radius in yards per zoom level (outdoors).
local MINIMAP_RADIUS = { [0] = 233.3, 200, 166.7, 133.3, 100, 66.7 }

-- Your own spots per kind: herbs in ME.root.nodes, veins in ME.root.oreNodes.
local function nodes(kind)
	if kind == "ore" then
		ME.root.oreNodes = ME.root.oreNodes or {}
		return ME.root.oreNodes
	end
	ME.root.nodes = ME.root.nodes or {}
	return ME.root.nodes
end

---------------------------------------------------------------------------
-- Positions
---------------------------------------------------------------------------
local sizes = {}
-- Width and height of a zone map in yards (falls back to a typical zone).
local function mapSize(map)
	if sizes[map] then return sizes[map][1], sizes[map][2] end
	local w, h = 4000, 2667
	local C_Map = G("C_Map")
	if C_Map and C_Map.GetWorldPosFromMapPos and G("CreateVector2D") then
		pcall(function()
			local _, p0 = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(0, 0))
			local _, p1 = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(1, 1))
			local top0, left0 = p0:GetXY()
			local top1, left1 = p1:GetXY()
			local hh, ww = math.abs(top0 - top1), math.abs(left0 - left1)
			if hh > 0 and ww > 0 then w, h = ww, hh end
		end)
	end
	sizes[map] = { w, h }
	return w, h
end

-- Current zone map and your position on it (0-1), or nil (instances).
-- Many timers ask for this, and reading the map position makes a new table
-- each time, so the answer is kept until you move: UnitPosition (no garbage)
-- tells when you did. Where it gives nothing, the answer is kept for the
-- rest of the frame.
local hereCache = {}
local function here()
	local C_Map = G("C_Map")
	if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
	local map = ME.Plain(ME.Try(C_Map.GetBestMapForUnit, "player"))
	if not map then return nil end
	local c = hereCache
	local wy, wx
	local up = G("UnitPosition")
	if up then
		local ok, a, b = pcall(up, "player")
		if ok then wy, wx = ME.Plain(a), ME.Plain(b) end
	end
	local now = GetTime()
	if c.map == map and c.x then
		if wy and wx and wy == c.wy and wx == c.wx then return map, c.x, c.y end
		if not (wy and wx) and now == c.at then return map, c.x, c.y end
	end
	local pos = ME.Try(C_Map.GetPlayerMapPosition, map, "player")
	if not pos or not pos.GetXY then c.map = nil return nil end
	local x, y = pos:GetXY()
	x, y = ME.Plain(x), ME.Plain(y)
	if not x or not y or (x == 0 and y == 0) then c.map = nil return nil end
	c.map, c.x, c.y, c.wy, c.wx, c.at = map, x, y, wy, wx, now
	return map, x, y
end
HerbMap.Here = here
HerbMap.MapSize = mapSize

-- The minimap's view: yards from its centre to its edge, half its size in
-- pixels, the facing to turn by (nil while north stays up) and whether it
-- is square (GetMinimapShape, set by minimap add-ons).
function HerbMap.MinimapView(mm)
	local zoom = ME.Plain((ME.Try(mm.GetZoom or function() return 0 end, mm))) or 0
	local radius = MINIMAP_RADIUS[zoom] or MINIMAP_RADIUS[0]
	local half = (mm:GetWidth() or 140) / 2
	local facing
	local get = (G("C_CVar") and C_CVar.GetCVar) or G("GetCVar")
	if get and ME.Try(get, "rotateMinimap") == "1" and G("GetPlayerFacing") then facing = ME.Plain(GetPlayerFacing()) end
	local shape = G("GetMinimapShape") and ME.Plain((ME.Try(GetMinimapShape)))
	return radius, half, facing, shape == "SQUARE"
end

-- Saves a herb (or a vein's ore: kind "ore") looted where you stand.
-- Returns the node.
function HerbMap:Record(id, kind)
	local map, x, y = here()
	if not map then return nil end
	local list = nodes(kind)
	list[map] = list[map] or {}
	local w, h = mapSize(map)
	for _, n in ipairs(list[map]) do
		local dx, dy = (n.x - x) * w, (n.y - y) * h
		if dx * dx + dy * dy <= MERGE_YARDS * MERGE_YARDS then
			n.ids[id] = (n.ids[id] or 0) + 1
			n.n = n.n + 1
			self:Refresh()
			return n
		end
	end
	local n = { x = x, y = y, n = 1, ids = { [id] = 1 } }
	table.insert(list[map], n)
	self:Refresh()
	return n
end

-- The herb seen most often at a node.
local function mainHerb(n)
	local best, count
	for id, c in pairs(n.ids) do
		if not count or c > count then best, count = id, c end
	end
	return best
end
HerbMap.MainHerb = mainHerb

-- Every known node on a map: your own, then GatherMate2's (marked .gm).
-- GatherMate2 draws its own herb pins. While it is loaded, the addon's
-- pins stay off (unless you ask for both), so nothing is drawn twice; its
-- data is still used for the nearest-herb arrow.
function HerbMap:GatherMateDraws(kind)
	return G("GatherMate2") ~= nil and type(G(kind == "ore" and "GatherMate2MineDB" or "GatherMate2HerbDB")) == "table"
end

-- Ore pins only while Mining is learned (and their own options are on).
local function pinsWanted(key, kind)
	local d = db()
	if kind == "ore" then
		if not ME.Gather.Learned("ore") then return false end
		key = key == "pins" and "orePins" or "oreMinimapPins"
		if d[key] == false then return false end
	elseif not d[key] then
		return false
	end
	if HerbMap:GatherMateDraws(kind) and not d.pinsWithGatherMate then return false end
	return true
end

-- GatherMate2's herb numbers (its Constants.lua) -> the herb's item, for
-- the herbs with a node of their own (406 Swiftthistle, 419 Wildvine and
-- 430 Bloodvine only come along with others).
local GM_HERB = {
	[401] = 2447, [402] = 765, [403] = 2449, [404] = 785, [405] = 2450, [407] = 3820, [408] = 2453,
	[409] = 3355, [410] = 3369, [411] = 3356, [412] = 3357, [413] = 3818, [414] = 3821, [415] = 3358, [416] = 3819,
	[417] = 4625, [418] = 8831, [420] = 8836, [421] = 8838, [422] = 8839, [423] = 8845, [424] = 8846,
	[425] = 13464, [426] = 13463, [427] = 13465, [428] = 13466, [429] = 13467, [431] = 13468,
}
HerbMap.GM_HERB = GM_HERB

local KIND = {
	herb = { tables = { "GatherMate2HerbDB", "GatherMateData2HerbDB" }, cat = "Herb Gathering",
		byName = function(n) return ME.Herbs.NodeByName(n) end, numbers = GM_HERB },
	ore = { tables = { "GatherMate2MineDB", "GatherMateData2MineDB" }, cat = "Mining",
		byName = function(n) return ME.Mining.NodeByName(n) end, numbers = ME.Mining.GM_ORE },
}

-- Every known node of a kind on a map ("herb" when not given): yours, then
-- GatherMate2's (marked .gm). Each node carries its kind.
function HerbMap:NodesOn(map, kind)
	kind = kind == "ore" and "ore" or "herb"
	local K = KIND[kind]
	local out = {}
	for _, n in ipairs(nodes(kind)[map] or {}) do n.kind = kind out[#out + 1] = n end
	if db().gatherMate == false then return out end
	-- GatherMate2's own table first, then its bundled Forever data set.
	local zone
	for _, tname in ipairs(K.tables) do
		local t = G(tname)
		if type(t) == "table" and type(t[map]) == "table" and next(t[map]) then zone = t[map] break end
	end
	if type(zone) == "table" then
		local w, h = mapSize(map)
		local addon = G("GatherMate2")
		for coord, nodeID in pairs(zone) do
			if type(coord) == "number" then
				-- GatherMate2 packs x and y (four decimals each) into one number.
				local x = math.floor(coord / 1000000) / 10000
				local y = math.floor(coord % 1000000 / 100) / 10000
				local dup = false
				for _, n in ipairs(nodes(kind)[map] or {}) do
					local dx, dy = (n.x - x) * w, (n.y - y) * h
					if dx * dx + dy * dy <= MERGE_YARDS * MERGE_YARDS then dup = true break end
				end
				if not dup then
					local name
					if type(addon) == "table" and addon.GetNameForNode then
						local ok, nm = pcall(addon.GetNameForNode, addon, K.cat, nodeID)
						if ok then name = nm end
					end
					-- By name (any language the game uses), else by GatherMate2's own
					-- node number (also when only its data add-on is loaded).
					local id = K.byName(name) or K.numbers[tonumber(nodeID) or 0]
					out[#out + 1] = { x = x, y = y, n = 0, gm = true, name = name, ids = {}, id = id, kind = kind }
				end
			end
		end
	end
	return out
end

-- Nodes of several kinds together: kinds = { herb = true, ore = true }.
function HerbMap:GatherNodes(map, kinds)
	local out = {}
	for _, k in ipairs({ "herb", "ore" }) do
		if kinds[k] then
			for _, n in ipairs(self:NodesOn(map, k)) do out[#out + 1] = n end
		end
	end
	return out
end

function HerbMap:Count(kind)
	local zones, total = 0, 0
	for _, list in pairs(nodes(kind)) do
		zones = zones + 1
		total = total + #list
	end
	return total, zones
end

---------------------------------------------------------------------------
-- Pins
---------------------------------------------------------------------------
local worldPins, miniPins = {}, {}

local function makePin(parent, size)
	local p = CreateFrame("Frame", nil, parent)
	p:SetSize(size, size)
	p.ring = p:CreateTexture(nil, "BACKGROUND")
	p.ring:SetPoint("TOPLEFT", -1, 1)
	p.ring:SetPoint("BOTTOMRIGHT", 1, -1)
	p.ring:SetColorTexture(0, 0, 0, 1)
	p.tex = p:CreateTexture(nil, "ARTWORK")
	p.tex:SetAllPoints()
	p.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	p:SetScript("OnEnter", function(self)
		local n = self.node
		if not n then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		local any = false
		local ore = n.kind == "ore"
		for id, c in pairs(n.ids) do
			local name, skill, _, r, g, b = ME.Gather.NodeInfo(id)
			if name then
				GameTooltip:AddDoubleLine(name, ("skill %d  -  %s %d"):format(skill, ore and "mined" or "picked", c), r, g, b, 1, 1, 1)
				any = true
			end
		end
		if not any then
			local name, skill, _, r, g, b = ME.Gather.NodeInfo(n.id or 0)
			if name then GameTooltip:AddDoubleLine(n.gm and n.name or name, ("skill %d"):format(skill), r, g, b, 1, 1, 1)
			else GameTooltip:AddLine(n.name or (ore and "Ore" or "Herb"), 0.5, 1, 0.55) end
		end
		GameTooltip:AddLine(n.gm and "From GatherMate2" or (ore and "Mage Everything: you mined here" or "Mage Everything: you gathered here"), 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	p:SetScript("OnLeave", function() GameTooltip:Hide() end)
	p:Hide()
	return p
end

local function dress(p, n)
	p.node = n
	local id = n.id or mainHerb(n)
	local _, _, icon, r, g, b = ME.Gather.NodeInfo(id or 0)
	p.tex:SetTexture(icon or (id and ME.Gather.ItemIcon(id)) or ME.Gather.GenericIcon(n.kind))
	if r then p.ring:SetColorTexture(r, g, b, 1) else p.ring:SetColorTexture(0.3, 0.8, 0.4, 1) end
	p:SetAlpha(n.gm and 0.6 or 1)
end

local function worldCanvas()
	local wm = G("WorldMapFrame")
	if type(wm) ~= "table" or not wm.GetCanvas then return nil end
	local ok, c = pcall(wm.GetCanvas, wm)
	return ok and c or nil, wm
end

function HerbMap:RefreshWorld()
	local canvas, wm = worldCanvas()
	for _, p in ipairs(worldPins) do p:Hide() end
	if not canvas or not wm:IsShown() then return end
	local ok, map = pcall(wm.GetMapID, wm)
	if not ok or not map then return end
	local list = self:GatherNodes(map, { herb = pinsWanted("pins", "herb"), ore = pinsWanted("pins", "ore") })
	local w, h = canvas:GetWidth(), canvas:GetHeight()
	-- Keep pins the same size on screen whatever the map zoom.
	local cs = (canvas.GetScale and canvas:GetScale()) or 1
	if not cs or cs <= 0 then cs = 1 end
	local scale = 1 / cs
	for i, n in ipairs(list) do
		local p = worldPins[i]
		if not p then
			p = makePin(canvas, 12)
			p:SetFrameStrata("HIGH")
			worldPins[i] = p
		end
		dress(p, n)
		p:SetScale(scale)
		p:ClearAllPoints()
		p:SetPoint("CENTER", canvas, "TOPLEFT", n.x * w / scale, -n.y * h / scale)
		p:Show()
	end
end

-- Minimap pins follow you every frame. The refresh tickers pick which pins
-- show (a few times a second); this only moves the ones shown, from the map
-- position each keeps (p.mmMap, p.mmX, p.mmY), and only when you have moved,
-- turned or zoomed. Without it they jumped along in steps while you ran.
-- Kept cheap: nothing at all runs while no pin is shown, movement is noticed
-- with UnitPosition (no garbage), and the map position (which makes a new
-- table each time it is read) is only read after you moved.
local followed, last = {}, {}
local rotateCVar, rotateAt = false, -10
function HerbMap.FollowPins(list)
	for _, l in ipairs(followed) do if l == list then return end end
	followed[#followed + 1] = list
end
local function anyShown()
	for i = 1, #followed do
		local list = followed[i]
		for j = 1, #list do if list[j].mmMap and list[j]:IsShown() then return true end end
	end
	return false
end
local unitPos = G("UnitPosition")
function HerbMap.FollowTick()
	if not anyShown() then last.map = nil return end
	local now = GetTime()
	if last.map and now - (last.at or 0) < 0.03 then return end -- about 30 times a second is smooth
	local mm = G("Minimap")
	if type(mm) ~= "table" or not mm:IsVisible() then return end
	-- What the view depends on, read without making garbage.
	if now - rotateAt > 1 then
		rotateAt = now
		local get = (G("C_CVar") and C_CVar.GetCVar) or G("GetCVar")
		rotateCVar = get and ME.Try(get, "rotateMinimap") == "1" or false
	end
	local facing = rotateCVar and G("GetPlayerFacing") and ME.Plain(GetPlayerFacing()) or nil
	local zoom = mm.GetZoom and ME.Plain(mm:GetZoom()) or 0
	local half = (mm:GetWidth() or 140) / 2
	local wy, wx
	if unitPos then
		local ok, a, b = pcall(unitPos, "player")
		if ok then wy, wx = ME.Plain(a), ME.Plain(b) end
	end
	if wy and wx then
		if wy == last.wy and wx == last.wx and facing == last.f and zoom == last.z and half == last.h and last.map then return end
	elseif now - (last.at or 0) < 0.1 then
		return -- no world position here: ten times a second is enough
	end
	last.wy, last.wx, last.f, last.z, last.h, last.at = wy, wx, facing, zoom, half, now
	local map, px, py = here()
	if not map then return end
	last.map = map
	local radius = MINIMAP_RADIUS[zoom] or MINIMAP_RADIUS[0]
	local w, h = mapSize(map)
	local cf, sf = 1, 0
	if facing then cf, sf = math.cos(facing), math.sin(facing) end
	local k, edge = half / radius, (radius * 0.92) ^ 2
	for i = 1, #followed do
		local list = followed[i]
		for j = 1, #list do
			local p = list[j]
			if p.mmMap == map and p:IsShown() then
				local e, n = (p.mmX - px) * w, -(p.mmY - py) * h
				if e * e + n * n < edge then
					p:ClearAllPoints()
					p:SetPoint("CENTER", mm, "CENTER", (e * cf + n * sf) * k, (-e * sf + n * cf) * k)
				else
					p:Hide()
				end
			end
		end
	end
end
-- The refresh tickers moved the pins themselves: let the next frame redo it.
function HerbMap.FollowReset() last.map = nil end

function HerbMap:RefreshMinimap()
	for _, p in ipairs(miniPins) do p:Hide() end
	local mm = G("Minimap")
	if type(mm) ~= "table" or not mm:IsVisible() then return end
	local herbs, ores = pinsWanted("minimapPins", "herb"), pinsWanted("minimapPins", "ore")
	if not (herbs or ores) then return end
	local map, px, py = here()
	if not map then return end
	local list = self.cache and self.cacheMap == map and self.cache or self:GatherNodes(map, { herb = herbs, ore = ores })
	self.cache, self.cacheMap = list, map
	if #list == 0 then return end
	local w, h = mapSize(map)
	local radius, half, facing = HerbMap.MinimapView(mm)
	local shown = 0
	for _, n in ipairs(list) do
		local east, north = (n.x - px) * w, -(n.y - py) * h
		local dist = math.sqrt(east * east + north * north)
		if dist < radius * 0.92 and shown < MINIMAP_PINS then
			local sx, sy = east, north
			if facing then
				sx = east * math.cos(facing) + north * math.sin(facing)
				sy = -east * math.sin(facing) + north * math.cos(facing)
			end
			shown = shown + 1
			local p = miniPins[shown]
			if not p then
				p = makePin(mm, 10)
				p:SetFrameLevel((mm:GetFrameLevel() or 1) + 5)
				miniPins[shown] = p
			end
			dress(p, n)
			p.mmMap, p.mmX, p.mmY = map, n.x, n.y
			p:ClearAllPoints()
			p:SetPoint("CENTER", mm, "CENTER", sx / radius * half, sy / radius * half)
			p:Show()
		end
	end
end

function HerbMap:Refresh()
	self.cache = nil
	self:RefreshWorld()
	self:RefreshMinimap()
end

function HerbMap:ApplySettings() self:Refresh() end

function HerbMap:Clear(kind)
	if kind == "ore" then ME.root.oreNodes = {} else ME.root.nodes = {} end
	self:Refresh()
end

-- The nearest herb node that still gives you skill-ups (or the nearest of
-- any kind when none does): node, its name, distance in yards.
function HerbMap:Nearest(anyKind)
	local map, px, py = here()
	if not map then return nil end
	local w, h = mapSize(map)
	local best, bestD, bestName
	for _, n in ipairs(self:NodesOn(map)) do
		local id = n.id or mainHerb(n)
		local name, _, _, r, g, b = ME.Herbs.NodeInfo(id or 0)
		local useful = name and not (r and r < 0.6 and g < 0.6 and b < 0.7) -- grey and locked give nothing
		if anyKind or useful then
			local dx, dy = (n.x - px) * w, (n.y - py) * h
			local d = math.sqrt(dx * dx + dy * dy)
			if d > 15 and (not bestD or d < bestD) then best, bestD, bestName = n, d, name or n.name end
		end
	end
	return best, bestName, bestD, map
end

-- Points the arrow (TomTom, Polestar or the game's map pin) at it.
function HerbMap:WaypointNearest()
	local n, name, d, map = self:Nearest()
	if not n then n, name, d, map = self:Nearest(true) end
	if not n then ME:Print("No herb spot known in this zone yet.") return false end
	local ok, how = ME.Providers:Waypoint(map, n.x, n.y, name or "Herb")
	if ok then
		local secs = ME.Providers:TravelTime(map, n.x, n.y)
		ME:Print(("Arrow set to %s, %d yards away%s (%s)."):format(name or "the nearest herb", d + 0.5,
			secs and (", about %d min"):format(secs / 60 + 0.5) or "", how))
	else
		ME:Print("Could not set a waypoint here.")
	end
	return ok
end

-- GatherMate2's bundled Forever herb data loads on demand: load it once if
-- GatherMate2 itself has not imported it yet, so the arrow has data.
function HerbMap:LoadGatherMateData()
	if db().gatherMate == false or InCombatLockdown() then return end
	if type(G("GatherMateData2HerbDB")) == "table" or type(G("GatherMateData2MineDB")) == "table" then return end
	local A = G("C_AddOns")
	local load = (A and A.LoadAddOn) or G("LoadAddOn")
	local exists = (A and A.GetAddOnInfo) and pcall(A.GetAddOnInfo, "GatherMate2_Data")
	if load and exists then pcall(load, "GatherMate2_Data") end
end

function HerbMap:Describe()
	local total, zones = self:Count()
	local ores = ME.Gather.Learned("ore") and (", %d vein spots"):format((self:Count("ore"))) or ""
	local gm = type(G("GatherMate2HerbDB")) == "table"
	return ("%d herb spots saved in %d zones%s; GatherMate2: %s%s"):format(total, zones, ores, gm and "found" or "not installed",
		self:GatherMateDraws() and (db().pinsWithGatherMate and ", both draw pins" or ", it draws the pins (mine stay off)") or "")
end

function HerbMap:OnLogin()
	ME:Listen("HERB_LOOTED", function(id)
		-- Only herbs with a node of their own mark the spot (extras come along).
		if ME.Herbs.NodeInfo(id) then HerbMap:Record(id) end
	end)
	-- A vein's ore marks it too (stones and gems come along).
	ME:Listen("ORE_LOOTED", function(id) HerbMap:Record(id, "ore") end)
	ME:Listen("PROFESSIONS_CHANGED", function() HerbMap:Refresh() end)
	local _, wm = worldCanvas()
	if wm then
		pcall(function()
			wm:HookScript("OnShow", function() HerbMap:RefreshWorld() end)
			if wm.OnMapChanged then hooksecurefunc(wm, "OnMapChanged", function() HerbMap:RefreshWorld() end) end
			if wm.OnCanvasScaleChanged then hooksecurefunc(wm, "OnCanvasScaleChanged", function() HerbMap:RefreshWorld() end) end
		end)
	end
	C_Timer.NewTicker(0.25, function() ME.Call("herb minimap", HerbMap.RefreshMinimap, HerbMap) end)
	HerbMap.FollowPins(miniPins)
	local follower = CreateFrame("Frame")
	follower:SetScript("OnUpdate", function() ME.Call("minimap pins", HerbMap.FollowTick) end)
	C_Timer.After(15, function() HerbMap:LoadGatherMateData() end)
	ME:On("ZONE_CHANGED_NEW_AREA", function() HerbMap.cache = nil end)
	ME:On("SKILL_LINES_CHANGED", function() HerbMap.cache = nil end)
end
