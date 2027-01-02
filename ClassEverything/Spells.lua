-- ClassEverything: spell catalogue and runtime resolution.
--
-- The spells every class may have are here; a class part adds its own
-- (Mage: Catalogue.lua) before the spellbook is first read.
--
-- WoW Forever has spell ranks (each rank has its own spell ID) and several
-- new spells whose IDs differ from older clients. Nothing here trusts a
-- hard-coded ID: every spell is resolved against the player's spellbook by
-- name (using the IDs below only to obtain the localised name), and the
-- highest known rank wins.
local _, ME = ...
local Spells = ME:NewModule("Spells")

-- key = { English name, candidate IDs (rank 1 / known variants) }
-- IDs checked against the datamined tables for Forever build 1.60.1.70938,
-- and re-checked unchanged in builds 71346 (9 December 2026) and 71619
-- (22 December 2026).
local DEFS = {
	Shoot           = { "Shoot", 5019 },
	-- Racial
	Cannibalize     = { "Cannibalize", 20577 },
	WillOfTheForsaken = { "Will of the Forsaken", 7744 },
	Berserking      = { "Berserking", 20554 },
	BloodFury       = { "Blood Fury", 20572 },
}
Spells.DEFS = DEFS

local book = {}        -- localised name -> { id = highest-rank spellID, rank = n }
local resolved = {}    -- key -> spellID
local nameToKey = {}   -- localised (and English) name -> key
local localName = {}   -- key -> localised name
local rankNow = {}     -- key -> the rank you know (0: has none, or unknown)

local function spellName(id)
	if C_Spell and C_Spell.GetSpellName then
		local ok, name = pcall(C_Spell.GetSpellName, id)
		if ok and type(name) == "string" and name ~= "" and not ME.issecret(name) then return name end
	end
end
Spells.SpellName = spellName

local function scanBook()
	wipe(book)
	if not (C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines) then return end
	local bank = Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
	local spellType = Enum.SpellBookItemType and Enum.SpellBookItemType.Spell
	for i = 1, C_SpellBook.GetNumSpellBookSkillLines() do
		local line = C_SpellBook.GetSpellBookSkillLineInfo(i)
		if line and line.numSpellBookItems then
			local first = (line.itemIndexOffset or 0) + 1
			for slot = first, first + line.numSpellBookItems - 1 do
				local ok, info = pcall(C_SpellBook.GetSpellBookItemInfo, slot, bank)
				if ok and info and info.spellID and info.name
					and (spellType == nil or info.itemType == spellType)
					and not info.isOffSpec then
					local rank = tonumber((info.subName or ""):match("%d+")) or 0
					local cur = book[info.name]
					-- Later entries / higher ranks replace earlier ones.
					if not cur or rank >= cur.rank then
						book[info.name] = { id = info.spellID, rank = rank, passive = info.isPassive }
					end
				end
			end
		end
	end
end

local function isKnownID(id)
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		local ok, known = pcall(C_SpellBook.IsSpellKnown, id)
		if ok and known then return true end
	end
	if IsPlayerSpell then
		local ok, known = pcall(IsPlayerSpell, id)
		if ok and known then return true end
	end
	return false
end

-- Resolve one definition {englishName, id, id...} to the known spell ID.
local function resolveDef(def)
	local names = { def[1] }
	for i = 2, #def do
		local n = spellName(def[i])
		if n then names[#names + 1] = n end
	end
	for _, n in ipairs(names) do
		local hit = book[n]
		if hit then return hit.id, n, names, hit.rank end
	end
	for i = 2, #def do
		if isKnownID(def[i]) then return def[i], spellName(def[i]) or def[1], names end
	end
	return nil, names[#names], names
end
Spells.ResolveDef = resolveDef

-- An entry fixed to one rank: known when you have that rank, a higher one
-- too, and the spell it goes with.
local function resolveRank(def)
	local id = def[2]
	local n = spellName(id) or def[1]
	local best, u, m = book[n], nil, nil
	if not isKnownID(id) then
		-- A rank the spellbook hides can still be cast: "usable" or "not
		-- enough mana" is only ever said of a spell you have.
		u, m = ME.Try(C_Spell.IsSpellUsable, id)
		if not (ME.Bool(u) or ME.Bool(m)) then id = nil end
	end
	if not best or best.id == def[2] or (def.with and not resolved[def.with]) then id = nil end
	return id, ("%s (Rank %d)"):format(n, def.rank)
end

function Spells:Rebuild()
	scanBook()
	local before = self.built and CopyTable(resolved) or nil
	wipe(resolved) wipe(rankNow)
	for key, def in pairs(DEFS) do
		if not def.rank then
			local id, name, names, rank = resolveDef(def)
			resolved[key], rankNow[key] = id, rank
			if before and id and not before[key] then
				ME:Fire("NEW_SPELL", key)
			end
			localName[key] = name
			for _, n in ipairs(names) do nameToKey[n] = key end
		end
	end
	for key, def in pairs(DEFS) do
		if def.rank then resolved[key], localName[key] = resolveRank(def) end
	end
	-- Only start announcing new spells once the spellbook has loaded.
	if next(book) then self.built = true end
	ME:Fire("SPELLS_UPDATED")
end

-- Highest-rank spell ID the spellbook holds under a (localised) name.
function Spells.BookID(name)
	local hit = book[name]
	return hit and hit.id or nil
end

-- Active spellbook spells the addon has no entry for (for /ce diag).
function Spells.Uncatalogued()
	local list = {}
	for name, hit in pairs(book) do
		if not nameToKey[name] and not hit.passive and hit.id ~= 6603 -- 6603 = Attack
			and not name:find("^Teleport") and not name:find("^Portal") then -- portal menu
			list[#list + 1] = name .. "=" .. tostring(hit.id)
		end
	end
	table.sort(list)
	return list
end

-- Entries may also be items, written "item:<id>" (the mana gem).
local function itemID(key)
	return type(key) == "string" and tonumber(key:match("^item:(%d+)$")) or nil
end
ME.ItemID = itemID

-- Public accessors ---------------------------------------------------------
function ME.Spell(key) return resolved[key] end
function ME.Known(key) return resolved[key] ~= nil end
function ME.SpellRank(key) return rankNow[key] or 0 end
function ME.SpellLabel(key)
	local item = itemID(key)
	if item then
		local n = C_Item and C_Item.GetItemNameByID and ME.Try(C_Item.GetItemNameByID, item)
		return type(n) == "string" and n or "Item"
	end
	if key ~= nil and key == ME.ALLGEMS then return "Mana gems" end
	return localName[key] or (DEFS[key] and DEFS[key][1]) or key
end

-- Maps any spell ID (any rank) back to a catalogue key via its name.
function ME.KeyForSpell(spellID)
	if not spellID or ME.issecret(spellID) then return nil end
	local n = spellName(spellID)
	return n and nameToKey[n] or nil
end

-- The low rank a build uses on purpose (a class part says so): its own key.
function ME.CheapKey() return nil end

-- How many of your spells the add-on knows.
function Spells.CountKnown()
	local n = 0
	for key, def in pairs(DEFS) do if resolved[key] and not def.rank then n = n + 1 end end
	return n
end

function ME.SpellIcon(key)
	local item = itemID(key)
	if item then
		local tex = C_Item and C_Item.GetItemIconByID and ME.Try(C_Item.GetItemIconByID, item)
		return tex or "Interface\\Icons\\INV_Misc_Gem_Ruby_01"
	end
	if key ~= nil and key == ME.ALLGEMS then
		-- The biggest gem you can conjure.
		for _, g in ipairs(ME.GEMS) do if resolved[g.key] then return ME.SpellIcon("item:" .. g.item) end end
		return ME.SpellIcon("item:" .. ME.GEMS[1].item)
	end
	local id = resolved[key]
	if not id then
		local def = DEFS[key]
		id = def and def[2]
	end
	if id and C_Spell.GetSpellTexture then
		local ok, tex = pcall(C_Spell.GetSpellTexture, id)
		if ok and tex then return tex end
	end
	return "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- First known key from a list.
function ME.FirstKnown(...)
	for i = 1, select("#", ...) do
		local k = select(i, ...)
		if resolved[k] then return k end
	end
end

function Spells:OnLogin()
	self:Rebuild()
	local pending
	local function queue()
		if pending then return end
		pending = true
		ME.After(0.3, function()
			pending = false
			Spells:Rebuild()
		end)
	end
	ME:On("SPELLS_CHANGED", queue)
	ME:On("LEARNED_SPELL_IN_SKILL_LINE", queue)
	ME:On("PLAYER_LEVEL_UP", queue)
	ME:On("PLAYER_ENTERING_WORLD", queue)
	-- Talents can grant spells (Ice Lance, Pyroblast, Arcane Blast...).
	ME:On("TRAIT_CONFIG_UPDATED", queue)
	ME:On("PLAYER_TALENT_UPDATE", queue)
	ME:On("ACTIVE_TALENT_GROUP_CHANGED", queue)
	ME:On("TRAIT_TREE_CURRENCY_INFO_UPDATED", queue)
	-- Safety net: the spellbook sometimes settles a moment after the event.
	ME:On("PLAYER_REGEN_ENABLED", queue)
end
