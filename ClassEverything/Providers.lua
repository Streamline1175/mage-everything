-- ClassEverything: reading other addons you have installed.
--
-- Class Everything keeps no databases of its own; when one of these addons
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
local told = {} -- jobs already explained this session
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

-- QuestieDB's data: kind is "Npc", "Item" or "Support". Asked for through
-- its library function (contract 7); older versions only have the globals,
-- which it means to drop.
local questieLib
function P.QuestieDB(kind)
	local get = G("GetLibQuestieDB")
	if questieLib == nil and type(get) == "function" then
		local lib = try(get, 7, "ClassEverything")
		questieLib = type(lib) == "table" and lib or false
	end
	local part = questieLib and questieLib[kind]
	if type(part) == "table" then return part end
	if kind == "Npc" then return G("NpcDB") end
	if kind == "Item" then return G("ItemDB") end
	local old = G("LibQuestieDB")
	return type(old) == "table" and old[kind] or nil
end
local function questieHere() return type(G("GetLibQuestieDB")) == "function" or type(G("LibQuestieDB")) == "table" end

---------------------------------------------------------------------------
-- What is installed (for /ce diag and the options page)
---------------------------------------------------------------------------
function P:Status()
	local list = {
		{ "QuestieDB", questieHere(), "item drop sources and vendors" },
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
-- Recommended add-ons (the Add-ons tab in Options)
---------------------------------------------------------------------------
-- Add-ons whose data powers parts of Class Everything, grouped by what they
-- help with. An add-on is found by its folder name or its title (colour
-- codes and punctuation ignored), so a renamed or repackaged copy still
-- counts; `active` says it is running even when its folder is unusual.
--   any = true    one add-on of the group is enough (auction prices, arrow)
--   top = true    worth getting first: several features use it
P.RECOMMENDED = {
	{ "Auction prices", any = true, top = true,
		why = "Loot value, gold per hour, likely cash, herb route profits and the keep-good-greys check use auction prices; without one, vendor prices are used.",
		list = {
			{ "Auctionator", names = { "Auctionator" }, active = function() return type(G("Auctionator")) == "table" end, powers = "auction prices" },
			{ "TradeSkillMaster", names = { "TradeSkillMaster", "TSM" }, active = function() return type(G("TSM_API")) == "table" end, powers = "auction prices and sale rates (for likely cash)" },
			{ "auxForever", names = { "auxForever", "aux-addon", "aux" }, active = function() return type(G("AuxForeverAPI")) == "table" end, powers = "auction prices and how old each one is" },
		} },
	{ "Quests, drops and danger", top = true,
		why = "Where an item drops and who sells it, vendor arrows, quest-mark data, and the elite camps and high-level mobs herb routes steer around.",
		list = {
			{ "Questie", names = { "Questie" }, active = function() return type(G("Questie")) == "table" end, powers = "quest marks, drop sources, vendors and route danger" },
			{ "QuestieDB", names = { "QuestieDB", "LibQuestieDB" }, active = questieHere, powers = "the item, NPC and spawn data Questie reads" },
		} },
	{ "Herbs and getting there", top = true,
		why = "Herb spots you have never visited, walking paths around cliffs and water, and an arrow to the next stop.",
		list = {
			{ "GatherMate2", names = { "GatherMate2" }, active = function() return type(G("GatherMate2HerbDB")) == "table" end, powers = "herb nodes for routes, the nearest-herb arrow and map pins" },
			{ "GatherMate2_Data", names = { "GatherMate2_Data" }, active = function() return type(G("GatherMateData2HerbDB")) == "table" end, powers = "the herb spots GatherMate2 ships with, so new zones have routes at once" },
			{ "Polestar", names = { "Polestar" }, active = function() return type(G("Polestar")) == "table" end, powers = "walking paths for routes, travel times, the arrow and a cleaner font" },
			{ "TomTom", names = { "TomTom" }, active = function() return type(G("TomTom")) == "table" end, powers = "the arrow, if you prefer it to Polestar's" },
		} },
	{ "Gear, dungeons and training",
		why = "Extra detail in loot banners, quest rewards, goals, the Dungeon tab and at the trainer.",
		list = {
			{ "Pawn", names = { "Pawn" }, active = function() return type(G("PawnIsItemAnUpgrade")) == "function" end, powers = "upgrade percentages in loot banners, quest rewards and roll advice" },
			{ "Syndicator", names = { "Syndicator" }, active = function() local S = G("Syndicator") return type(S) == "table" and type(S.API) == "table" end, powers = "how many of a goal item are in your bank, mail and on other characters" },
			{ "Dungeon Quest Atlas", names = { "DungeonQuestAtlas", "Dungeon Quest Atlas" }, active = function() return type(G("DungeonQuestAtlasAPI")) == "table" end, powers = "dungeon quests, bosses and boss drop chances" },
			{ "Deadly Boss Mods", names = { "DBM-Core", "DBM", "Deadly Boss Mods" }, active = function() local D = G("DBM") return type(D) == "table" and type(D.RegisterCallback) == "function" end, powers = "exact boss pull and kill moments for dungeon splits" },
			{ "What's Training?", names = { "WhatsTraining", "What's Training?" }, active = function() return type(G("WT_API")) == "table" end, powers = "what the spells at your trainer cost against your gold" },
		} },
	{ "Handy extras",
		why = "Nice to have; Class Everything works the same without them.",
		list = {
			{ "BugSack", names = { "BugSack", "!BugGrabber" }, active = function() return type(G("BugGrabber")) == "table" end, powers = "names the add-on behind any error (Class Everything logs its own in /ce errors)" },
			{ "A broker display", names = { "Titan", "TitanPanel", "Titan Panel", "ChocolateBar", "Bazooka", "Broker2FuBar" }, powers = "shows the Class Everything feed (loot per hour) on a bar" },
		} },
}

local RANK = { missing = 0, off = 1, demand = 2, on = 3 }
local function norm(s)
	s = tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	return (s:lower():gsub("[^%w]", ""))
end

-- Every installed add-on: { [normalised folder or title] = state }, where
-- state is "on" (loaded), "demand" (turned on, loads when needed) or "off"
-- (installed but turned off, or it could not load).
local function installed()
	local A = G("C_AddOns")
	local num = (A and A.GetNumAddOns) or G("GetNumAddOns")
	local info = (A and A.GetAddOnInfo) or G("GetAddOnInfo")
	local isLoaded = (A and A.IsAddOnLoaded) or G("IsAddOnLoaded")
	local onDemand = (A and A.IsAddOnLoadOnDemand) or G("IsAddOnLoadOnDemand")
	local out = {}
	if not (num and info) then return out end
	for i = 1, (try(num) or 0) do
		local name, title, _, loadable, reason = try(info, i)
		if type(name) == "string" then
			local state
			if isLoaded and try(isLoaded, i) then state = "on"
			elseif loadable and onDemand and try(onDemand, i) then state = "demand"
			elseif reason == "DEMAND_LOADED" then state = "demand"
			else state = "off" end
			for _, key in ipairs({ norm(name), norm(title) }) do
				-- Two copies under one name: the better state wins.
				if key ~= "" and RANK[state] > RANK[out[key] or "missing"] then out[key] = state end
			end
		end
	end
	return out
end
P.Installed = installed

-- The recommended list with what you have:
--   { { group, why, any, top, have = n, list = { { name, powers, state } } } }
-- state: "on", "demand", "off" or "missing".
function P:Recommended()
	local have = installed()
	local out, total, found = {}, 0, 0
	for _, g in ipairs(P.RECOMMENDED) do
		local grp = { group = g[1], why = g.why, any = g.any, top = g.top, have = 0, list = {} }
		for _, e in ipairs(g.list) do
			local state = (e.active and try(e.active)) and "on" or "missing"
			for _, n in ipairs(e.names) do
				local s = have[norm(n)]
				if s and RANK[s] > RANK[state] then state = s end
			end
			if state == "on" or state == "demand" then grp.have = grp.have + 1 end
			grp.list[#grp.list + 1] = { name = e[1], powers = e.powers, state = state }
		end
		-- "Any one" groups count once; the rest count each add-on.
		if g.any then
			total, found = total + 1, found + (grp.have > 0 and 1 or 0)
		else
			total, found = total + #grp.list, found + grp.have
		end
		out[#out + 1] = grp
	end
	return out, found, total
end

-- Add-on names of the recommended ones you do not have, as text to copy.
function P:MissingText()
	local lines = { "Add-ons that power parts of Class Everything (from the Add-ons tab):", "" }
	for _, g in ipairs((self:Recommended())) do
		local miss = {}
		for _, e in ipairs(g.list) do
			if e.state == "missing" then miss[#miss + 1] = e.name end
		end
		if #miss > 0 and not (g.any and g.have > 0) then
			lines[#lines + 1] = ("%s%s: %s"):format(g.group, g.any and " (any one)" or "", table.concat(miss, ", "))
		end
	end
	if #lines == 2 then lines[#lines + 1] = "You have all of them." end
	return table.concat(lines, "\n")
end

---------------------------------------------------------------------------
-- When another addon does the same job
---------------------------------------------------------------------------
-- OneForAll, Leatrix Plus, Postal and others offer some of the same
-- conveniences. Class Everything's own version is used by default; for each
-- such job you can choose the other addon instead (Options), and then
-- Class Everything's leaves it alone. Their settings, saved data and frames
-- are never touched.
--   ofa      OneForAll QoL settings that mean it does this job
--   leatrix  Leatrix Plus settings ("On") that mean it does this job
--   addons   addons that do this job whenever they are loaded
--   globals  a global (frame) that shows the addon's version is there
P.FEATURES = {
	fastLoot   = { "faster auto-loot", ofa = { "quickLoot" }, leatrix = { "FasterLooting" } },
	autoQuest  = { "quest accept / hand-in", ofa = { "autoAccept", "autoTurnIn" }, leatrix = { "AutomateQuests" } },
	-- Leatrix Plus names it AutoSellJunk; older copies SellJunk.
	sellJunk   = { "selling junk", ofa = { "sellJunk" }, leatrix = { "AutoSellJunk", "SellJunk" }, addons = { "Scrap" } },
	autoRepair = { "repairing", ofa = { "autoRepair" }, leatrix = { "AutoRepairGear" } },
	lootFeed   = { "the loot feed", ofa = { "lootFeed" } },
	nodeIcons  = { "herb / ore sparkles", ofa = { "nodeGlow" } },
	hideErrors = { "hiding error messages", ofa = { "hideErrors" }, leatrix = { "HideErrorMessages" } },
	gossip     = { "skipping NPC chatter", ofa = { "gossipVendor", "gossipBank", "gossipTrainer", "gossipTabard", "flightMapNow" }, leatrix = { "AutomateGossip" } },
	flight     = { "the flight timer", ofa = { "flightTimes" }, leatrix = { "ShowFlightTimes" } },
	durability = { "the durability warning", ofa = { "durability" } },
	bagsFull   = { "the bags-full helper", ofa = { "bagsFull" } },
	openMail   = { "opening all mail", addons = { "Postal" }, globals = { "PostalOpenAllButton" } },
}
-- Display order for Options and /ce diag.
P.ORDER = { "fastLoot", "autoQuest", "sellJunk", "autoRepair", "openMail", "lootFeed", "nodeIcons", "hideErrors", "gossip", "flight", "durability", "bagsFull" }

-- The addon doing this job as well, or nil.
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
	for _, name in ipairs(f.addons or {}) do
		if loaded(name) then return name end
	end
	for _, name in ipairs(f.globals or {}) do
		if G(name) ~= nil then return (f.addons and f.addons[1]) or name end
	end
	return nil
end

-- Your choice per job. Saved settings from before the per-job choice have
-- no providers table: the old single "step aside" switch then decides
-- (on: every overlapping job goes to the other addon), until the default
-- table exists.
local LEGACY = setmetatable({}, { __index = function() return "other" end })
local function prefs()
	local p = ME.db and ME.db.providers
	if type(p) == "table" and type(p.prefer) == "table" then return p.prefer end
	if p == nil and ME.db and type(ME.db.chores) == "table" and ME.db.chores.stepAside ~= false then return LEGACY end
	return {}
end

-- The other addon's name when you chose it for this job (Class Everything
-- then leaves the job to it); nil when Class Everything does it, which is
-- the default even while the other addon has it switched on.
function P:Yield(feature)
	if prefs()[feature] ~= "other" then return nil end
	return self:Other(feature)
end

-- Jobs another loaded addon also does:
--   { { feature, label, other, prefer = "me" | "other" } }.
function P:Overlaps()
	local out = {}
	for _, key in ipairs(P.ORDER) do
		local f = P.FEATURES[key]
		local other = f and self:Other(key)
		if other then
			out[#out + 1] = { feature = key, label = f[1], other = other, prefer = prefs()[key] == "other" and "other" or "me" }
		end
	end
	return out
end

-- Who does a job: "me" (Class Everything, the default) or "other".
function P:Prefer(feature, who)
	if not (ME.db and P.FEATURES[feature]) then return end
	ME.db.providers = type(ME.db.providers) == "table" and ME.db.providers or {}
	ME.db.providers.prefer = type(ME.db.providers.prefer) == "table" and ME.db.providers.prefer or {}
	ME.db.providers.prefer[feature] = who == "other" and "other" or nil
	told[feature] = nil
	ME:Fire("PROVIDERS_CHANGED", feature)
end

-- Jobs left to other addons, as text ("selling junk (Leatrix Plus)").
function P:Yielded()
	local out = {}
	for key, f in pairs(P.FEATURES) do
		local other = self:Yield(key)
		if other then out[#out + 1] = ("%s (%s)"):format(f[1], other) end
	end
	table.sort(out)
	return out
end

-- Once per session, when Class Everything does a job another addon also
-- does: says so, and where to change it.
function P:Note(feature)
	local f = P.FEATURES[feature]
	local other = f and self:Other(feature)
	if not other or told[feature] or prefs()[feature] == "other" then return end
	told[feature] = true
	ME:Print(("%s also does %s; Class Everything does it. To leave it to %s, choose %s in Options (When another add-on does the same thing), or turn it off in %s."):format(
		other, f[1], other, other, other))
end

-- One line per overlap for /ce diag: "selling junk: Class Everything (Leatrix Plus also)".
function P:OverlapText()
	local out = {}
	for _, o in ipairs(self:Overlaps()) do
		out[#out + 1] = ("%s: %s does it (%s %s)"):format(o.label, o.prefer == "other" and o.other or "Class Everything",
			o.prefer == "other" and "Class Everything" or o.other, o.prefer == "other" and "stands down" or "also has it")
	end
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
		local q = P.QuestieDB("Support")
		local z = type(q) == "table" and try(q.Get, "ZoneDB")
		local db = type(z) == "table" and (z.db or z)
		local entry = type(db) == "table" and db[areaID]
		name = type(entry) == "table" and (entry.name or entry[1]) or (type(entry) == "string" and entry) or nil
	end
	areaNames[areaID] = name or false
	return name
end

local function npcName(id)
	local npc = P.QuestieDB("Npc")
	return npc and try(npc.name, id)
end

local function npcZone(id)
	local npc = P.QuestieDB("Npc")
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
	local item = P.QuestieDB("Item")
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
	local item = P.QuestieDB("Item")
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
		local q = P.QuestieDB("Support")
		local z = type(q) == "table" and try(q.Get, "ZoneDB")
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
	local npc = P.QuestieDB("Npc")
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
	-- Pawn reports a fraction (0.12 for +12%), and 100 for an empty slot.
	return math.min(best.PercentUpgrade * 100, 999), best.LocalizedScaleName or best.ScaleName, best.ExistingItemLink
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
	local total, parts = 0, {}
	for _, c in ipairs(info.characters) do
		local n = (c.bags or 0) + (c.bank or 0) + (c.mail or 0) + (c.equipped or 0) + (c.auctions or 0)
		if n > 0 then
			total = total + n
			local who = tostring(c.character or "?")
			if ME.FromMe(who) then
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
-- Its spell list takes What's Training? a while to build, so the answer is
-- kept for a minute, or until you level or learn a spell.
local trainingMemo, trainingAt, trainingLevel = nil, -1e9, nil
ME:Listen("SPELLS_UPDATED", function() trainingMemo = nil end)
function P:Training()
	local wt = G("WT_API")
	if type(wt) ~= "table" or (wt.IsReady and not try(wt.IsReady)) then return nil end
	local now, level = GetTime(), UnitLevel("player")
	if trainingMemo and level == trainingLevel and now - trainingAt < 60 and now >= trainingAt then return trainingMemo end
	local out = self:BuildTraining(wt)
	trainingMemo, trainingAt, trainingLevel = out, now, level
	return out
end
function P:BuildTraining(wt)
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
		tomtomUID = try(tt.AddWaypoint, tt, map, x, y, { title = title, from = "Class Everything", crazy = true, persistent = false })
		if tomtomUID then return true, "TomTom" end
	end
	local ps = G("Polestar")
	local nav = type(ps) == "table" and type(ps.Nav) == "table" and ps.Nav.API
	if type(nav) == "table" and try(nav.Navigate, "Class Everything", map, x, y, title) then return true, "Polestar" end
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
		ME:Print(P.QuestieDB("Item") and ("No vendor found for " .. label .. ".") or "Install Questie (with QuestieDB) to find vendors.")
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
	feed = try(ldb.NewDataObject, ldb, "Class Everything", {
		type = "data source", label = "Class Everything", text = "Class Everything",
		icon = "Interface\\AddOns\\" .. ADDON .. "\\Media\\Icon",
		OnClick = function(_, button)
			if button == "RightButton" then ME:Open("Options", "Open") else ME:Open("LootWindow", "Toggle") end
		end,
		OnTooltipShow = function(tip)
			tip:AddLine(ME.FX.Title())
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
	ME.NewTicker(30, function() P:UpdateFeed() end)
end
