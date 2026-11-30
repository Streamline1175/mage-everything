-- MageEverything: distance to an enemy, as a range band ("20-25 yd").
--
-- The game never gives addons an exact distance to an enemy, but it does
-- answer "is this spell / item in range of that unit", in combat too. So a
-- set of checks at known ranges is run from short to long; the first one in
-- range gives the upper end of the band, the last one out of range the
-- lower end. The checks are:
--   * your own spells that target an enemy, at their real range (read from
--     the spell, so talents that add range are included),
--   * items with a fixed use range, to fill the gaps (the item does not
--     have to be in your bags; the item list for WoW Forever comes from
--     LibRangeCheck-3.0),
--   * the duel distance (about 8 yards; 7 for Undead, 6 for Tauren).
-- Each band also names the shortest-range spell you can now cast, so the
-- plate shows Frost Nova when the enemy is close, Fire Blast inside 20
-- yards, Frostbolt inside 30, and so on.
local _, ME = ...
local Range = ME:NewModule("Range")
local Plain, Try = ME.Plain, ME.Try

local function G(name) return rawget(_G, name) end

-- Spells that are cast at an enemy, checked by range.
local HARM = { "FireBlast", "IceLance", "Scorch", "Frostbolt", "Fireball", "FrostfireBolt", "Pyroblast",
	"ArcaneMissiles", "ArcaneBlast", "ArcaneWrath", "Polymorph", "Counterspell", "Shoot" }
-- Damage spells: the longest of these is your casting range.
local FILLER = { Frostbolt = true, Fireball = true, FrostfireBolt = true, Pyroblast = true, ArcaneMissiles = true,
	ArcaneBlast = true, Scorch = true }
-- Close-range area spells (no target, so no range check of their own).
local CLOSE = { "FrostNova", "ConeOfCold", "ArcaneExplosion", "BlastWave" }
Range.CLOSE_YARDS = 10

-- Items with a fixed range, for WoW Forever (from LibRangeCheck-3.0). Any
-- one of each list answering is enough.
local ITEMS = {
	[5]  = { 8149, 15826, 16308, 17117, 22259, 22432 },
	[10] = { 9606, 9618, 9619, 9620, 9621, 10699, 17626, 17689 },
	[20] = { 1191, 4388, 10645, 13892, 17757, 18209 },
	[25] = { 13289 },
	[30] = { 835, 1404, 1434, 2091, 3434, 4479, 4941, 17202 },
	[35] = { 1399, 1402, 18904 },
	[40] = { 4945, 8348 },
	[45] = { 221316 },
}

local checkers = {}   -- sorted by range: { range, kind = "spell" | "item" | "interact", id, key, items }
local itemOK = {}     -- range -> item ID that answered
local fillerRange, fireBlastRange = 30, 20

local function spellRange(id)
	local info = C_Spell and C_Spell.GetSpellInfo and Try(C_Spell.GetSpellInfo, id)
	local r = type(info) == "table" and Plain(info.maxRange)
	if type(r) == "number" and r > 0 then return math.floor(r + 0.5) end
	return nil
end

local function duelYards()
	local f = G("UnitRace")
	local race = f and select(2, f("player"))
	if race == "Tauren" then return 6 end
	if race == "Scourge" then return 7 end
	return 8
end

function Range:Rebuild()
	local byRange = {}
	-- Spells first: they are exact for your own character.
	fillerRange, fireBlastRange = nil, nil
	for _, key in ipairs(HARM) do
		local id = ME.Spell(key)
		local r = id and spellRange(id)
		if r then
			if not byRange[r] or byRange[r].kind ~= "spell" then
				byRange[r] = { range = r, kind = "spell", id = id, key = key }
			end
			if FILLER[key] then fillerRange = math.max(fillerRange or 0, r) end
			if key == "FireBlast" then fireBlastRange = r end
		end
	end
	fillerRange = fillerRange or 30
	fireBlastRange = fireBlastRange or 20
	-- Items fill the gaps.
	if C_Item and C_Item.IsItemInRange then
		for r, ids in pairs(ITEMS) do
			if not byRange[r] then byRange[r] = { range = r, kind = "item", items = ids } end
			for _, id in ipairs(ids) do
				if C_Item.RequestLoadItemDataByID then Try(C_Item.RequestLoadItemDataByID, id) end
			end
		end
	end
	local duel = duelYards()
	if not byRange[duel] then byRange[duel] = { range = duel, kind = "interact", id = 3 } end
	wipe(checkers)
	for _, c in pairs(byRange) do checkers[#checkers + 1] = c end
	table.sort(checkers, function(a, b) return a.range < b.range end)
end

-- true / false, or nil when the check cannot answer (hidden, invalid target,
-- item not loaded yet).
local function check(c, unit)
	local r
	if c.kind == "spell" then
		r = Plain(Try(C_Spell.IsSpellInRange, c.id, unit))
	elseif c.kind == "interact" then
		r = Plain(Try(CheckInteractDistance, unit, c.id))
	else
		local known = itemOK[c.range]
		if known then
			r = Plain(Try(C_Item.IsItemInRange, known, unit))
		else
			for _, id in ipairs(c.items) do
				r = Plain(Try(C_Item.IsItemInRange, id, unit))
				if r ~= nil then itemOK[c.range] = id break end
			end
		end
	end
	if r == nil then return nil end
	return r and true or false
end

-- lo, hi in yards: the enemy is farther than lo and no farther than hi.
-- hi is nil when it is beyond every check; returns nil when nothing could
-- be checked.
function Range:Get(unit)
	local lo, answered = 0, false
	for _, c in ipairs(checkers) do
		local r = check(c, unit)
		if r == true then return lo, c.range end
		if r == false then lo, answered = c.range, true end
	end
	if not answered then return nil end
	return lo, nil
end

-- The shortest-range spell you can cast at that distance (a spell key).
function Range:Ability(hi)
	if not hi then return nil end
	if hi <= Range.CLOSE_YARDS then
		for _, key in ipairs(CLOSE) do if ME.Known(key) then return key end end
	end
	local best, bestRange
	for _, c in ipairs(checkers) do
		if c.kind == "spell" and c.range >= hi and (not bestRange or c.range < bestRange) then
			best, bestRange = c.key, c.range
		end
	end
	return best
end

-- Band text and colour: orange close (Frost Nova / cone range), yellow in
-- Fire Blast range, green in casting range, red beyond it.
function Range:Format(lo, hi)
	local text = hi and (lo > 0 and ("%d-%d"):format(lo, hi) or ("<%d"):format(hi)) or ("%d+"):format(lo)
	local r, g, b
	if not hi or hi > fillerRange then r, g, b = 1, 0.3, 0.25
	elseif hi <= Range.CLOSE_YARDS then r, g, b = 1, 0.55, 0.2
	elseif hi <= fireBlastRange then r, g, b = 1, 0.9, 0.3
	else r, g, b = 0.45, 1, 0.45 end
	return text, r, g, b
end

function Range:Describe()
	local parts = {}
	for _, c in ipairs(checkers) do
		local what = c.kind == "spell" and (ME.SpellLabel and ME.SpellLabel(c.key) or c.key)
			or (c.kind == "item" and (itemOK[c.range] and ("item " .. itemOK[c.range]) or "item, not answered yet") or "duel distance")
		parts[#parts + 1] = ("%d yd %s"):format(c.range, what)
	end
	return ("casting range %d yd; checks: %s"):format(fillerRange, table.concat(parts, ", "))
end

function Range:OnLogin()
	self:Rebuild()
	ME:Listen("SPELLS_UPDATED", function() Range:Rebuild() end)
end
