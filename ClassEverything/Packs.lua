-- ClassEverything: the parts of the add-on that load only when needed.
--
--   ClassEverything            the core: always loaded, for every class
--   ClassEverything_Mage       spell suggestions, bars, sheep... on a mage
--   ClassEverything_Fights     what the suggestions of the other classes share
--   ClassEverything_Warrior    what a warrior presses, and so on for the others
--   ClassEverything_Gathering  herbs, ore, routes, prices: with Herbalism or
--                              Mining, or when you open one of its windows
--   ClassEverything_Windows    options, loot window, charts, guide: the first
--                              time you open one
--
-- The parts are add-ons of their own ("LoadOnDemand"), and work on the core's
-- table. The game cannot unload code: a part stays until the next /reload.
-- ME:Open("Stats", "Toggle") loads what it needs and calls it; code that only
-- wants to know whether a part is there tests ME.Stats.
local ADDON, ME = ...

ME.PARTS = {
	Mage = { class = "MAGE", what = "the mage part", on = "a mage", modules = { "FightState", "Rotation", "SheepButton", "Shield",
		"TalentGuide", "Portals", "Training", "Reagents", "Group", "LowRank", "Gems", "BarKeys", "BarSwap", "Procs" } },
	Gathering = { what = "the herb and ore part", modules = { "Nodes", "Herbs", "Mining", "Trainers", "HerbMap", "Terrain", "LiveNodes", "Layer",
		"Routes", "Overlay", "RouteStats", "FarmHours", "PickLog", "HerbPrices", "Smelt", "Market", "TopPrices", "TSMAge", "Focus" } },
	Windows = { what = "the windows", modules = { "LootWindow", "Charts", "Auction", "Stats", "Welcome", "Demo", "Options", "PlateEditor",
		"PerfMonitor", "Profiles" } },
}
-- The other eight classes: a list of what to press, on the shared engine.
for _, c in ipairs({ "Warrior", "Paladin", "Hunter", "Rogue", "Priest", "Shaman", "Warlock", "Druid" }) do
	ME.PARTS[c] = { class = c:upper(), what = "the " .. c:lower() .. " part", on = "a " .. c:lower(), needs = "Fights", modules = {} }
end
ME.PARTS.Fights = { what = "the spell suggestions", modules = { "Track", "Heals" } }
local PART_OF = {}
for part, p in pairs(ME.PARTS) do for _, m in ipairs(p.modules) do PART_OF[m] = part end end
ME.PART_OF = PART_OF

local function api(name)
	local C = rawget(_G, "C_AddOns")
	return (type(C) == "table" and C[name]) or rawget(_G, name)
end

-- Which class part fits this character ("Mage"), or nil when there is none yet.
function ME:ClassPart()
	for part, p in pairs(ME.PARTS) do if p.class and p.class == ME.class then return part end end
end

function ME:HasPart(part) return ME.PARTS[part] ~= nil and ME.PARTS[part].loaded == true end

-- Loads a part. true when it is there; false, and why, when it is not.
local complained = {}
function ME:LoadPart(part, quiet)
	local p = ME.PARTS[part]
	if not p then return false, "unknown" end
	if p.loaded then return true end
	if p.class and p.class ~= ME.class then return false, "class" end
	if p.loading then return false, "loading" end
	if p.needs then
		local ok, why = ME:LoadPart(p.needs, quiet)
		if not ok then return false, why end
	end
	local folder, first = ADDON .. "_" .. part, #ME.modules + 1
	local load = api("LoadAddOn")
	p.loading, ME.loadingPart, ME.missed = true, part, ME.started and {} or nil
	local ok, done, why = pcall(load, folder)
	if ok and not done and why == "DISABLED" and api("EnableAddOn") then
		-- Switched off in the AddOns list, where it is of no use by itself.
		pcall(api("EnableAddOn"), folder)
		ok, done, why = pcall(load, folder)
	end
	local missed = ME.missed
	p.loading, ME.loadingPart, ME.missed = nil, nil, nil
	if not ok or not done then
		why = tostring(ok and why or done)
		p.why = why
		if not quiet and not complained[part] then
			complained[part] = true
			ME:Print(("Could not load %s (%s). Copy every folder of the download into AddOns, also %s, and restart the game."):format(p.what, why, folder))
		end
		return false, why
	end
	p.loaded = true
	if ME.started then
		-- After login: start it now, and tell it what it has missed.
		ME.missed = missed or {}
		ME:StartModules(first)
		missed, ME.missed = ME.missed, nil
		for _, e in ipairs(missed) do ME.Call(e[1], e[2]) end
	end
	ME:Fire("PART_LOADED", part)
	return true
end

-- Loads the part a module is in, if need be, and calls module:method(...).
function ME:Open(module, method, ...)
	local part = PART_OF[module]
	if part and not ME.PARTS[part].loaded then
		local ok, why = ME:LoadPart(part)
		if not ok then
			if why == "class" then ME:Print(("That is in %s, which only loads on %s."):format(ME.PARTS[part].what, ME.PARTS[part].on)) end
			return nil
		end
	end
	local m = ME[module]
	if type(m) == "table" and type(m[method]) == "function" then return m[method](m, ...) end
end

-- The game's add-on profiler counts through reloads: what it says at login,
-- for the performance panel (which may load much later).
local COUNTS = { CountTimeOver50Ms = 8, CountTimeOver100Ms = 9, CountTimeOver500Ms = 10, CountTimeOver1000Ms = 11 }
local function countAtLogin()
	local P, num, info, loaded = rawget(_G, "C_AddOnProfiler"), api("GetNumAddOns"), api("GetAddOnInfo"), api("IsAddOnLoaded")
	if type(P) ~= "table" or not P.GetAddOnMetric or not (num and info and loaded) then return end
	local E = rawget(_G, "Enum") and Enum.AddOnProfilerMetric or {}
	local counts = {}
	for i = 1, ME.Plain((ME.Try(num))) or 0 do
		local name = ME.Plain((ME.Try(info, i)))
		if type(name) == "string" and ME.Try(loaded, name) then
			-- This add-on's folders count as one.
			local row = name:find("^" .. ADDON .. "_") and ADDON or name
			local b = counts[row] or {}
			counts[row] = b
			for m, fallback in pairs(COUNTS) do b[m] = (b[m] or 0) + (tonumber(ME.Plain((ME.Try(P.GetAddOnMetric, name, E[m] or fallback)))) or 0) end
		end
	end
	ME.perfAtLogin = { at = GetTime(), counts = counts }
end
ME:Listen("READY", countAtLogin)

---------------------------------------------------------------------------
-- Herbalism or Mining?
---------------------------------------------------------------------------
-- Skill lines 182 (Herbalism) and 186 (Mining), and the spells every
-- herbalist and miner has.
local LINES = { [182] = true, [186] = true }
local GATHER_SPELLS = { 2366, 2575, 2383, 2580 }

local function gathers()
	local get, info = rawget(_G, "GetProfessions"), rawget(_G, "GetProfessionInfo")
	if get and info then
		local list = { pcall(get) }
		for i = 2, 7 do
			if list[1] and list[i] then
				local line = select(8, pcall(info, list[i]))
				if LINES[ME.Plain(line) or 0] then return true end
			end
		end
	end
	local known = rawget(_G, "C_SpellBook") and C_SpellBook.IsSpellKnown or rawget(_G, "IsPlayerSpell")
	for _, id in ipairs(GATHER_SPELLS) do if known and ME.Bool((ME.Try(known, id))) then return true end end
	return false
end
ME.Gathers = gathers

-- The professions are not always readable at the very start: a character that
-- had one last time gets the part at once, and one that no longer has it
-- loses it at the next login.
function ME:LoadLoginParts()
	local part = ME:ClassPart()
	if part then ME:LoadPart(part) end
	local seen = ME.root.gathers or {}
	ME.root.gathers = seen
	if gathers() then seen[ME.charKey or "?"] = true end
	if seen[ME.charKey or "?"] then ME:LoadPart("Gathering") end
	if ME.db.seenVersion ~= ME.version then ME:LoadPart("Windows") end -- the guide or "what's new" opens
end

local function check()
	if not ME.active then return end
	if gathers() then
		ME.root.gathers[ME.charKey or "?"] = true
		ME:LoadPart("Gathering")
	end
end
ME:On("SKILL_LINES_CHANGED", function() ME.After(1, function() ME.Call("professions", check) end) end)
ME:On("PLAYER_ENTERING_WORLD", function()
	ME.After(3, function() ME.Call("professions", check) end)
	ME.After(20, function() ME.Call("professions", function() if ME.active then ME.root.gathers[ME.charKey or "?"] = gathers() or nil end end) end)
end)

-- At the auction house a bank alt also gets the herb prices and their scan,
-- when any of your characters gathers.
ME:On("AUCTION_HOUSE_SHOW", function()
	ME.atAH = true
	if ME.active and next(ME.root.gathers or {}) then ME:LoadPart("Gathering") end
end)
ME:On("AUCTION_HOUSE_CLOSED", function() ME.atAH = false end)

---------------------------------------------------------------------------
-- /ce, /mage: the commands live with the options (Options.lua)
---------------------------------------------------------------------------
local function slash(msg)
	local cmd = (msg or ""):match("^%s*(.-)%s*$"):lower()
	if cmd == "on" or cmd == "off" then
		ME.root.enabled = (cmd == "on")
		ME:Print("Addon " .. (cmd == "on" and "enabled" or "disabled") .. ". /reload to apply.")
	elseif not ME.active then
		ME:Print("Disabled. /ce on, then /reload.")
	else
		ME:Open("Options", "Slash", msg)
	end
end
SLASH_CLASSEVERYTHING1 = "/ce"
SLASH_CLASSEVERYTHING2 = "/classeverything"
SLASH_CLASSEVERYTHING3 = "/mage"
SLASH_CLASSEVERYTHING4 = "/mageeverything"
SlashCmdList.CLASSEVERYTHING = slash

-- The add-on's page in the game's own options (AddOns): an empty page here,
-- which Options.lua fills the first time it shows.
local page, category
function ME:OptionsPage()
	if page then return page, category end
	page = CreateFrame("Frame", "ClassEverythingOptions", UIParent)
	page:Hide()
	page:SetScript("OnShow", function(self)
		local mine = self:GetScript("OnShow")
		if ME:LoadPart("Windows") then
			local now = self:GetScript("OnShow")
			if now and now ~= mine then now(self) end
		end
	end)
	local S = rawget(_G, "Settings")
	if S and S.RegisterCanvasLayoutCategory and S.RegisterAddOnCategory then
		category = S.RegisterCanvasLayoutCategory(page, "Class Everything")
		S.RegisterAddOnCategory(category)
	end
	return page, category
end
ME:Listen("READY", function()
	ME.Call("options page", ME.OptionsPage, ME)
	if type(rawget(_G, "MageEverything")) == "table" then
		ME:Print("|cffffaa33The old Mage Everything is still running beside this one.|r Delete the MageEverything folder in AddOns, or copy every folder of the download over it, and restart the game.")
	end
end)

function ClassEverything_OnCompartmentClick(_, button)
	if not ME.active then return end
	-- Ctrl-click hides everything (or shows it again); while hidden, a plain
	-- click brings everything back.
	local ctrl, shift = rawget(_G, "IsControlKeyDown"), rawget(_G, "IsShiftKeyDown")
	if (ctrl and ctrl()) or (ME.hiddenAll and button ~= "RightButton") then ME.Tools:ToggleHidden()
	elseif button == "RightButton" then if ME.isMage then ME:Open("Portals", "Toggle") else ME.Hub:Menu() end
	elseif button == "MiddleButton" or (shift and shift()) then ME:Open("LootWindow", "Toggle")
	else ME:Open("Options", "Open") end
end

---------------------------------------------------------------------------
-- From Mage Everything (before 2.0.0): the settings and everything recorded
---------------------------------------------------------------------------
-- They were saved under the old folder's name. The download brings a folder
-- of that name that holds only that: it is loaded once, copied, and never
-- again, so the old file stays as it was.
local OLD, OLD_DB = "MageEverything", "MageEverythingDB"

local function fill(dst, src)
	for k, v in pairs(src) do
		if dst[k] == nil then dst[k] = type(v) == "table" and CopyTable(v) or v
		elseif type(v) == "table" and type(dst[k]) == "table" and dst[k][1] == nil and v[1] == nil then fill(dst[k], v) end
	end
end

function ME:CarryOver(root)
	if type(root) == "table" and root.carried then return root end
	local load = api("LoadAddOn")
	if not load then return root end
	local ok, done, why = pcall(load, OLD)
	if ok and not done and why == "DISABLED" and api("EnableAddOn") then
		pcall(api("EnableAddOn"), OLD)
		ok, done, why = pcall(load, OLD)
	end
	local old = rawget(_G, OLD_DB)
	if not (ok and done and type(old) == "table" and next(old)) then return root end
	if type(old.profiles) ~= "table" then
		-- One flat table of settings (before 1.4): Core.lua files it.
		if root == nil then root = CopyTable(old) end
	else
		root = type(root) == "table" and root or {}
		fill(root, old)
	end
	root.carried = time and time() or true
	ME.carried = "Your settings, herb spots, pick log and gold history from Mage Everything are here. The old MageEverything folder in AddOns can be deleted after this login."
	return root
end
