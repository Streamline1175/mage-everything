-- MageEverything: reading other addons you have installed.
--
-- Mage Everything keeps no databases of its own; when one of these addons
-- is installed, its data is read through its public interface. Every call
-- is guarded: an addon that is missing, still loading or changed simply
-- adds nothing.
--   Questie / QuestieDB    where an item drops and who sells it
--   Dungeon Quest Atlas    dungeon quests, bosses and boss loot chances
--   Pawn                   upgrade percentages with your Pawn scale
--   Syndicator             how many of an item you own on all characters
--   What's Training?       spells to train and what they cost
--   Deadly Boss Mods       exact boss pull, kill and wipe moments
--   auxForever             auction prices with their age
--   GatherMate2(_Data)     herb nodes (read by HerbMap)
--   TomTom / Polestar      an arrow to a place (the game's map pin otherwise)
--   LibDataBroker          the addon's own feed, for any broker display
local ADDON, ME = ...
local P = ME:NewModule("Providers")

local function G(name) return rawget(_G, name) end
local function try(fn, ...)
	if type(fn) ~= "function" then return nil end
	local r = { pcall(fn, ...) }
	if not r[1] then return nil end
	return unpack(r, 2)
end
P.Try = try

local function loaded(name)
	local A = G("C_AddOns")
	local f = (A and A.IsAddOnLoaded) or G("IsAddOnLoaded")
	return f and try(f, name) and true or false
end
P.Loaded = loaded

---------------------------------------------------------------------------
-- What is installed (for /mage diag and the options page)
---------------------------------------------------------------------------
function P:Status()
	local q = G("LibQuestieDB")
	local list = {
		{ "QuestieDB", type(q) == "table", "item drop sources and vendors" },
		{ "Questie", type(G("Questie")) == "table", "quest marks data" },
		{ "Dungeon Quest Atlas", type(G("DungeonQuestAtlasAPI")) == "table", "dungeon quests and boss loot" },
		{ "Pawn", type(G("PawnIsItemAnUpgrade")) == "function", "upgrade percentages" },
		{ "Syndicator", type(G("Syndicator")) == "table" and type(G("Syndicator").API) == "table", "items on all characters" },
		{ "What's Training?", type(G("WT_API")) == "table", "training costs" },
		{ "Deadly Boss Mods", type(G("DBM")) == "table" and type(G("DBM").RegisterCallback) == "function", "boss pull / kill times" },
		{ "auxForever", type(G("AuxForeverAPI")) == "table", "auction prices with age" },
		{ "TSM", type(G("TSM_API")) == "table", "auction prices" },
		{ "Auctionator", type(G("Auctionator")) == "table", "auction prices" },
		{ "GatherMate2", type(G("GatherMate2HerbDB")) == "table" or loaded("GatherMate2"), "herb nodes" },
		{ "TomTom", type(G("TomTom")) == "table", "waypoint arrow" },
		{ "Polestar", type(G("Polestar")) == "table", "waypoint arrow and travel times" },
	}
	return list
end

function P:Describe()
	local on, off = {}, {}
	for _, e in ipairs(self:Status()) do
		if e[2] then on[#on + 1] = e[1] else off[#off + 1] = e[1] end
	end
	return ("reading: %s; not installed: %s"):format(#on > 0 and table.concat(on, ", ") or "none", #off > 0 and table.concat(off, ", ") or "none")
end

---------------------------------------------------------------------------
-- Stepping aside: conveniences other addons also offer
---------------------------------------------------------------------------
-- When OneForAll or Leatrix Plus has its own version of one of these
-- switched on, Mage Everything's leaves the job to it, so nothing happens
-- twice (two loot passes, two junk sales, two loot feeds, doubled sparkles,
-- messages shown again after the other addon hid them...).
P.FEATURES = {
	fastLoot   = { "faster auto-loot", ofa = { "quickLoot" }, leatrix = { "FasterLooting" } },
	autoQuest  = { "quest accept / hand-in", ofa = { "autoAccept", "autoTurnIn" }, leatrix = { "AutomateQuests" } },
	sellJunk   = { "selling junk", ofa = { "sellJunk" }, leatrix = { "SellJunk" } },
	autoRepair = { "repairing", ofa = { "autoRepair" }, leatrix = { "AutoRepairGear" } },
	lootFeed   = { "the loot feed", ofa = { "lootFeed" } },
	nodeIcons  = { "herb / ore sparkles", ofa = { "nodeGlow" } },
	hideErrors = { "hiding error messages", ofa = { "hideErrors" }, leatrix = { "HideErrorMessages" } },
	gossip     = { "skipping NPC chatter", ofa = { "gossipVendor", "gossipBank", "gossipTrainer", "gossipTabard", "flightMapNow" }, leatrix = { "AutomateGossip" } },
	flight     = { "the flight timer", ofa = { "flightTimes" }, leatrix = { "ShowFlightTimes" } },
	durability = { "the durability warning", ofa = { "durability" } },
	bagsFull   = { "the bags-full helper", ofa = { "bagsFull" } },
}

-- The addon doing this job already, or nil.
function P:Other(feature)
	local f = P.FEATURES[feature]
	if not f then return nil end
	local ofa = G("OneForAll")
	local qol = type(ofa) == "table" and type(ofa.QoL) == "table" and ofa.QoL
	if qol and type(qol.Get) == "function" then
		for _, key in ipairs(f.ofa or {}) do
			local ok, on = pcall(qol.Get, key)
			if ok and on then return "OneForAll" end
		end
	end
	local lp = G("LeaPlusDB")
	if type(lp) == "table" and (loaded("Leatrix_Plus") or G("LeaPlusLC")) then
		for _, key in ipairs(f.leatrix or {}) do
			if lp[key] == "On" then return "Leatrix Plus" end
		end
	end
	return nil
end

-- True when Mage Everything's version should leave the job to another addon.
function P:Yield(feature)
	if ME.db and ME.db.chores and ME.db.chores.stepAside == false then return false end
	return self:Other(feature) ~= nil
end

function P:Yielded()
	local out = {}
	for key, f in pairs(P.FEATURES) do
		local other = self:Other(key)
		if other then out[#out + 1] = ("%s (%s)"):format(f[1], other) end
	end
	table.sort(out)
	return out
end

---------------------------------------------------------------------------
-- QuestieDB: drops and vendors
---------------------------------------------------------------------------
local areaNames = {}
local function areaName(areaID)
	if not areaID or areaID == 0 then return nil end
	if areaNames[areaID] ~= nil then return areaNames[areaID] or nil end
	local M = G("C_Map")
	local name = M and M.GetAreaInfo and try(M.GetAreaInfo, areaID)
	if not name then
		-- QuestieDB's own zone table knows AreaIDs too.
		local q = G("LibQuestieDB")
		local z = q and q.Support and try(q.Support.Get, "ZoneDB")
		local db = type(z) == "table" and (z.db or z)
		local entry = type(db) == "table" and db[areaID]
		name = type(entry) == "table" and (entry.name or entry[1]) or (type(entry) == "string" and entry) or nil
	end
	areaNames[areaID] = name or false
	return name
end

local function npcName(id)
	local npc = G("NpcDB")
	return npc and try(npc.name, id)
end

local function npcZone(id)
	local npc = G("NpcDB")
	local z = npc and try(npc.zoneID, id)
	if (not z or z == 0) and npc then
		local spawns = try(npc.spawns, id)
		if type(spawns) == "table" then z = next(spawns) end
	end
	return areaName(z)
end

-- Mobs (and dungeon bosses) an item drops from:
--   { { name, where, chance (0-100 or nil), source } }, best first.
function P:Drops(itemID, limit)
	local out = {}
	if not itemID then return out end
	local dqa = G("DungeonQuestAtlasAPI")
	for _, s in ipairs(dqa and try(dqa.GetItemSources, itemID) or {}) do
		if type(s) == "table" and s.who then
			out[#out + 1] = { name = s.who, where = s.where, chance = tonumber(s.chance), source = "Dungeon Quest Atlas" }
		end
	end
	local item = G("ItemDB")
	local npcs = item and try(item.npcDrops, itemID)
	if type(npcs) == "table" then
		for _, id in ipairs(npcs) do
			local name = npcName(id)
			if name then out[#out + 1] = { name = name, where = npcZone(id), source = "Questie", npcID = id } end
			if #out >= (limit or 6) * 3 then break end
		end
	end
	table.sort(out, function(a, b) return (a.chance or -1) > (b.chance or -1) end)
	for i = #out, (limit or 6) + 1, -1 do out[i] = nil end
	return out
end

-- Vendors that sell an item: { { name, where, npcID, map, x, y } }.
function P:Vendors(itemID, limit)
	local out = {}
	local item = G("ItemDB")
	local ids = item and itemID and try(item.vendors, itemID)
	if type(ids) ~= "table" then return out end
	for _, id in ipairs(ids) do
		local name = npcName(id)
		if name then out[#out + 1] = { name = name, where = npcZone(id), npcID = id } end
		if #out >= (limit or 5) then break end
	end
	return out
end

-- QuestieDB's AreaID -> uiMapID table (shipped as text to load once).
local areaToMap
local function uiMapOf(areaID)
	if areaToMap == nil then
		areaToMap = false
		local q = G("LibQuestieDB")
		local z = q and q.Support and try(q.Support.Get, "ZoneDB")
		local raw = type(z) == "table" and type(z.private) == "table" and z.private.areaIdToUiMapId
		local load = G("loadstring")
		if type(raw) == "string" and load then
			local chunk = try(load, raw)
			local t = chunk and try(chunk)
			if type(t) == "table" then areaToMap = t end
		elseif type(raw) == "table" then
			areaToMap = raw
		end
	end
	return areaToMap and areaToMap[areaID] or nil
end

P.UiMapOf = uiMapOf

-- Where an NPC stands, as a map point for a waypoint: uiMapID, x, y (0-1).
function P:NpcPlace(npcID)
	local npc = G("NpcDB")
	local spawns = npc and try(npc.spawns, npcID)
	if type(spawns) ~= "table" then return nil end
	for areaID, list in pairs(spawns) do
		local first = type(list) == "table" and list[1]
		local map = uiMapOf(areaID)
		if map and type(first) == "table" and first[1] and first[1] > 0 then return map, first[1] / 100, first[2] / 100 end
	end
	return nil
end

---------------------------------------------------------------------------
-- Pawn: upgrade percentage with your scale
---------------------------------------------------------------------------
-- percent (best of your visible scales), scale name, the item it beats;
-- false when Pawn says it is not an upgrade; nil when Pawn cannot say.
function P:Pawn(link)
	if type(G("PawnGetItemData")) ~= "function" or type(G("PawnIsItemAnUpgrade")) ~= "function" then return nil end
	if type(G("PawnIsReady")) == "function" and not try(PawnIsReady) then return nil end
	local item = try(PawnGetItemData, link)
	if type(item) ~= "table" then return nil end
	local info = try(PawnIsItemAnUpgrade, item)
	if type(info) ~= "table" then return false end
	local best
	for _, u in ipairs(info) do
		if type(u) == "table" and type(u.PercentUpgrade) == "number" and (not best or u.PercentUpgrade > best.PercentUpgrade) then best = u end
	end
	if not best then return false end
	-- Pawn reports a fraction (0.12 for +12%).
	return best.PercentUpgrade * 100, best.LocalizedScaleName or best.ScaleName, best.ExistingItemLink
end

---------------------------------------------------------------------------
-- Syndicator: items on all characters
---------------------------------------------------------------------------
-- total on every character, and a short breakdown ("Bank 20, Alt 5").
function P:Owned(itemID)
	local S = G("Syndicator")
	local api = type(S) == "table" and S.API
	if type(api) ~= "table" or (api.IsReady and not try(api.IsReady)) then return nil end
	local info = try(api.GetInventoryInfoByItemID, itemID, true, false)
	if type(info) ~= "table" or type(info.characters) ~= "table" then return nil end
	local me = ME.Plain((UnitName("player")))
	local total, parts = 0, {}
	for _, c in ipairs(info.characters) do
		local n = (c.bags or 0) + (c.bank or 0) + (c.mail or 0) + (c.equipped or 0) + (c.auctions or 0)
		if n > 0 then
			total = total + n
			local who = tostring(c.character or "?")
			local mine = me and (who == me or who:find("^" .. me .. "[%s%-]"))
			if mine then
				if (c.bank or 0) > 0 then parts[#parts + 1] = ("bank %d"):format(c.bank) end
				if (c.mail or 0) > 0 then parts[#parts + 1] = ("mail %d"):format(c.mail) end
			else
				parts[#parts + 1] = ("%s %d"):format(who:match("^[^%-]+") or who, n)
			end
		end
	end
	return total, table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- What's Training?: spells to train
---------------------------------------------------------------------------
-- Spells you can train now and at your next level: { now = {...}, next = {...},
-- nowCost, nextCost } (each spell: { name, rank, level, cost, icon }).
function P:Training()
	local wt = G("WT_API")
	if type(wt) ~= "table" or (wt.IsReady and not try(wt.IsReady)) then return nil end
	local st = wt.Status or {}
	local out = { now = {}, next = {}, nowCost = 0, nextCost = 0 }
	for _, s in ipairs(try(wt.GetSpells) or {}) do
		local e = { name = s.name, rank = s.subText, level = s.level, cost = s.cost or 0, icon = s.icon }
		if s.status == st.AVAILABLE then
			out.now[#out.now + 1] = e
			out.nowCost = out.nowCost + e.cost
		elseif s.status == st.NEXTLEVEL then
			out.next[#out.next + 1] = e
			out.nextCost = out.nextCost + e.cost
		end
	end
	return out
end

---------------------------------------------------------------------------
-- auxForever: prices with their age
---------------------------------------------------------------------------
function P:AuxPrice(item)
	local a = G("AuxForeverAPI")
	if type(a) ~= "table" or (a.IsReady and not try(a.IsReady)) then return nil end
	local price, age = try(a.GetUsualPrice, item)
	if not price then price, age = try(a.GetLatestPrice, item) end
	if type(price) == "number" and price > 0 then return price, age end
	return nil
end

---------------------------------------------------------------------------
-- Dungeon Quest Atlas: quests and bosses of a dungeon
---------------------------------------------------------------------------
local dqaKeys = {}
function P:DungeonKey(name)
	local dqa = G("DungeonQuestAtlasAPI")
	if type(dqa) ~= "table" or not name then return nil end
	if dqaKeys[name] ~= nil then return dqaKeys[name] or nil end
	local key
	for _, d in ipairs(try(dqa.GetDungeons) or {}) do
		if d.name == name or d.englishName == name then key = d.key break end
	end
	dqaKeys[name] = key or false
	return key
end

-- { { title, status, reason, questID } } for the dungeon, and counts by status.
function P:DungeonQuests(name)
	local dqa = G("DungeonQuestAtlasAPI")
	local key = self:DungeonKey(name)
	if not key then return nil end
	local list = try(dqa.GetDungeonQuests, key) or {}
	local counts = {}
	for _, q in ipairs(list) do counts[q.status] = (counts[q.status] or 0) + 1 end
	return list, counts
end

function P:DungeonBosses(name)
	local dqa = G("DungeonQuestAtlasAPI")
	local key = self:DungeonKey(name)
	return key and try(dqa.GetDungeonBosses, key) or nil
end

---------------------------------------------------------------------------
-- Waypoints: TomTom, Polestar, or the game's own map pin
---------------------------------------------------------------------------
local tomtomUID
function P:Waypoint(map, x, y, title)
	if not (map and x and y) then return false end
	local tt = G("TomTom")
	if type(tt) == "table" and type(tt.AddWaypoint) == "function" then
		if tomtomUID and type(tt.RemoveWaypoint) == "function" then try(tt.RemoveWaypoint, tt, tomtomUID) end
		tomtomUID = try(tt.AddWaypoint, tt, map, x, y, { title = title, from = "Mage Everything", crazy = true, persistent = false })
		if tomtomUID then return true, "TomTom" end
	end
	local ps = G("Polestar")
	local nav = type(ps) == "table" and type(ps.Nav) == "table" and ps.Nav.API
	if type(nav) == "table" and try(nav.Navigate, "Mage Everything", map, x, y, title) then return true, "Polestar" end
	local M, ST, UMP = G("C_Map"), G("C_SuperTrack"), G("UiMapPoint")
	if M and M.SetUserWaypoint and UMP and UMP.CreateFromCoordinates then
		local point = try(UMP.CreateFromCoordinates, map, x, y)
		if point and try(M.SetUserWaypoint, point) ~= false then
			if ST and ST.SetSuperTrackedUserWaypoint then try(ST.SetSuperTrackedUserWaypoint, true) end
			return true, "map pin"
		end
	end
	return false
end

-- Travel time there, when Polestar can work it out (seconds).
function P:TravelTime(map, x, y)
	local ps = G("Polestar")
	local nav = type(ps) == "table" and type(ps.Nav) == "table" and ps.Nav.API
	if type(nav) ~= "table" then return nil end
	local s = try(nav.Estimate, nil, nil, nil, map, x, y)
	return type(s) == "number" and s or nil
end

-- Points the arrow at the nearest vendor (by straight-line guess: the first
-- in the same zone) selling one of the given items (Questie's database).
function P:WaypointVendor(itemIDs, label)
	local zone = G("GetZoneText") and GetZoneText()
	local pick
	for _, id in ipairs(itemIDs) do
		for _, v in ipairs(self:Vendors(id, 10)) do
			local map, x, y = self:NpcPlace(v.npcID)
			if map then
				local e = { name = v.name, where = v.where, map = map, x = x, y = y }
				if v.where == zone then pick = e break end
				pick = pick or e
			end
		end
		if pick and pick.where == zone then break end
	end
	if not pick then
		ME:Print(type(G("ItemDB")) == "table" and ("No vendor found for " .. label .. ".") or "Install Questie (with QuestieDB) to find vendors.")
		return false
	end
	local ok, how = self:Waypoint(pick.map, pick.x, pick.y, pick.name)
	ME:Print(ok and ("Arrow set to %s (%s) for %s (%s)."):format(pick.name, pick.where or "?", label, how) or "Could not set a waypoint.")
	return ok
end

---------------------------------------------------------------------------
-- Deadly Boss Mods: boss pull, kill and wipe
---------------------------------------------------------------------------
local function bossName(mod)
	if type(mod) ~= "table" then return nil end
	local n = type(mod.combatInfo) == "table" and mod.combatInfo.name
	if type(n) ~= "string" or ME.issecret(n) then
		n = type(mod.localization) == "table" and type(mod.localization.general) == "table" and mod.localization.general.name
	end
	return (type(n) == "string" and not ME.issecret(n)) and n or nil
end

local function hookDBM()
	local dbm = G("DBM")
	if P.dbmHooked or type(dbm) ~= "table" or type(dbm.RegisterCallback) ~= "function" then return end
	P.dbmHooked = true
	try(dbm.RegisterCallback, dbm, "DBM_Pull", function(_, mod) ME:Fire("BOSS_PULL", bossName(mod)) end)
	try(dbm.RegisterCallback, dbm, "DBM_Kill", function(_, mod) ME:Fire("BOSS_KILLED", bossName(mod)) end)
	try(dbm.RegisterCallback, dbm, "DBM_Wipe", function(_, mod) ME:Fire("BOSS_WIPE", bossName(mod)) end)
end

---------------------------------------------------------------------------
-- LibDataBroker: publish the addon's own feed
---------------------------------------------------------------------------
local feed
local function publish()
	local LS = G("LibStub")
	-- LibStub is a table you call, so it is called directly (not through try).
	local ldb
	if type(LS) == "table" then
		local ok, lib = pcall(LS, "LibDataBroker-1.1", true)
		ldb = ok and lib or nil
	end
	if not ldb or feed then return end
	feed = try(ldb.NewDataObject, ldb, "Mage Everything", {
		type = "data source", label = "Mage Everything", text = "Mage Everything",
		icon = "Interface\\AddOns\\" .. ADDON .. "\\Media\\Icon",
		OnClick = function(_, button)
			if button == "RightButton" then ME.Options:Open() else ME.LootWindow:Toggle() end
		end,
		OnTooltipShow = function(tip)
			tip:AddLine("|cff69ccf0Mage|r Everything")
			local s = ME.Loot and ME.Loot.session
			if s then
				tip:AddDoubleLine("Loot this session", ME.Value.Money(s.coin + s.items, true), 1, 1, 1, 1, 1, 1)
				tip:AddDoubleLine("Per hour", ME.Value.Money(ME.Loot:PerHour(), true), 1, 1, 1, 1, 1, 1)
			end
			tip:AddLine("Click: loot and gold. Right-click: options.", 0.6, 0.6, 0.6)
		end,
	})
end

function P:UpdateFeed()
	if not feed or not ME.Loot then return end
	feed.text = ME.Loot:Elapsed() < 120 and ME.Value.Money(ME.Loot.session.coin + ME.Loot.session.items)
		or (ME.Value.Money(ME.Loot:PerHour()) .. "/h")
end

function P:OnLogin()
	hookDBM()
	publish()
	ME:On("ADDON_LOADED", function() hookDBM(); publish() end)
	ME:Listen("FARM_UPDATED", function() P:UpdateFeed() end)
	ME:Listen("LOOT_VALUE", function() P:UpdateFeed() end)
	C_Timer.NewTicker(30, function() P:UpdateFeed() end)
end
