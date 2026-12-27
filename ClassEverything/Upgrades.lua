-- ClassEverything: gear upgrade alerts.
--
-- On a mage, scores an item from its stats (weights per spec below) and
-- compares it with what is equipped in the same slot. Every other class is
-- judged by Pawn alone, which knows the stat weights of them all: without
-- Pawn there is no advice rather than a wrong one. Used for:
--   * a banner when you loot an upgrade,
--   * the best pick among quest reward choices,
--   * a line on item tooltips ("Upgrade +12%").
-- Only gear the class can wear counts. Trinkets and other
-- "Use:" / "Equip:" effects are not in an item's stats, so they are not
-- counted; treat the score as a guide.
local _, ME = ...
local Up = ME:NewModule("Upgrades")
local Value = ME.Value

local function db() return ME.db.upgrades end
local function G(name) return rawget(_G, name) end

-- Stat keys as C_Item.GetItemStats names them -> our stat names.
local STAT = {
	ITEM_MOD_INTELLECT_SHORT = "int", ITEM_MOD_STAMINA_SHORT = "stam", ITEM_MOD_SPIRIT_SHORT = "spi",
	ITEM_MOD_SPELL_POWER_SHORT = "sp", ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "sp",
	ITEM_MOD_CRIT_RATING_SHORT = "crit", ITEM_MOD_CRIT_SPELL_RATING_SHORT = "crit",
	ITEM_MOD_HIT_RATING_SHORT = "hit", ITEM_MOD_HIT_SPELL_RATING_SHORT = "hit",
	ITEM_MOD_HASTE_RATING_SHORT = "haste", ITEM_MOD_HASTE_SPELL_RATING_SHORT = "haste",
	ITEM_MOD_POWER_REGEN0_SHORT = "mp5", ITEM_MOD_MANA_REGENERATION_SHORT = "mp5",
	-- Spell damage of one school: full value for the spec that casts it.
	ITEM_MOD_FROST_DAMAGE_SHORT = "frost", ITEM_MOD_FROST_DAMAGE_DONE_SHORT = "frost", ITEM_MOD_SPELL_DAMAGE_FROST_SHORT = "frost",
	ITEM_MOD_FIRE_DAMAGE_SHORT = "fire", ITEM_MOD_FIRE_DAMAGE_DONE_SHORT = "fire", ITEM_MOD_SPELL_DAMAGE_FIRE_SHORT = "fire",
	ITEM_MOD_ARCANE_DAMAGE_SHORT = "arcane", ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT = "arcane", ITEM_MOD_SPELL_DAMAGE_ARCANE_SHORT = "arcane",
	ITEM_MOD_SPELL_PENETRATION_SHORT = "pen",
	ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "dps", RESISTANCE0_NAME = "armor",
}

-- Value of one point of each stat. Spell power is the yardstick (1).
-- Leveling leans on Intellect and Stamina more than raid weights would.
local WEIGHTS = {
	FROST  = { sp = 1, int = 0.55, stam = 0.35, spi = 0.2, crit = 0.6, hit = 0.8, haste = 0.5, mp5 = 0.8, pen = 0.1, armor = 0.01 },
	FIRE   = { sp = 1, int = 0.5, stam = 0.35, spi = 0.2, crit = 0.75, hit = 0.8, haste = 0.55, mp5 = 0.7, pen = 0.1, armor = 0.01 },
	ARCANE = { sp = 1, int = 0.65, stam = 0.35, spi = 0.3, crit = 0.55, hit = 0.8, haste = 0.5, mp5 = 0.8, pen = 0.1, armor = 0.01 },
	NONE   = { sp = 1, int = 0.6, stam = 0.45, spi = 0.3, crit = 0.5, hit = 0.6, haste = 0.4, mp5 = 0.8, pen = 0, armor = 0.02 },
}
-- School damage counts as spell power for the spec that uses that school
-- and a little for the others (a Frost mage still casts Fire Blast).
local SCHOOL = { FROST = "frost", FIRE = "fire", ARCANE = "arcane" }
local OFF_SCHOOL = 0.25

-- Early on, Intellect, Stamina and Spirit carry a leveling mage (more mana,
-- fewer deaths, less drinking); spell power and ratings take over towards
-- level 60. The spec weights above are the level-60 end; below that they
-- are blended with these.
local LOW = { sp = 0.8, int = 0.85, stam = 0.6, spi = 0.45, crit = 0.4, hit = 0.4, haste = 0.3, mp5 = 0.9, pen = 0, armor = 0.02 }

local function weights()
	local high = WEIGHTS[ME.spec or "NONE"] or WEIGHTS.NONE
	local t = math.max(0, math.min(1, ((UnitLevel("player") or 1) - 10) / 50))
	local w = {}
	for k, v in pairs(high) do w[k] = (LOW[k] or v) + (v - (LOW[k] or v)) * t end
	return w
end
Up.Weights = weights

-- A wand's damage matters while leveling; other weapons are stat sticks.
local WAND_DPS = 0.6

-- Where each kind of item goes (inventory slot numbers).
local SLOTS = {
	INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
	INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
	INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
	INVTYPE_WEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_2HWEAPON = { 16 },
	INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_RANGED = { 18 },
	INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}
-- Weapon subclasses each class can learn (0 axe, 1 two-handed axe, 2 bow,
-- 3 gun, 4 mace, 5 two-handed mace, 6 polearm, 7 sword, 8 two-handed sword,
-- 10 staff, 13 fist, 15 dagger, 16 thrown, 18 crossbow, 19 wand), and the
-- armor: 1 cloth, 2 leather, 3 mail, 4 plate, 6 shield, 7-9 relics. The
-- heaviest kind comes at level 40.
local CAN = {
	MAGE = { weapons = { 7, 10, 15, 19 }, armor = { 1 } },
	WARLOCK = { weapons = { 7, 10, 15, 19 }, armor = { 1 } },
	PRIEST = { weapons = { 4, 10, 15, 19 }, armor = { 1 } },
	DRUID = { weapons = { 4, 5, 10, 13, 15 }, armor = { 1, 2, 8 } },
	ROGUE = { weapons = { 2, 3, 4, 7, 13, 15, 16, 18 }, armor = { 1, 2 } },
	HUNTER = { weapons = { 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 }, armor = { 1, 2 }, at40 = 3 },
	SHAMAN = { weapons = { 0, 1, 4, 5, 10, 13, 15 }, armor = { 1, 2, 6, 9 }, at40 = 3 },
	WARRIOR = { weapons = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 }, armor = { 1, 2, 3, 6 }, at40 = 4 },
	PALADIN = { weapons = { 0, 1, 4, 5, 6, 7, 8 }, armor = { 1, 2, 3, 6, 7 }, at40 = 4 },
}
local function has(list, x)
	for _, v in ipairs(list) do if v == x then return true end end
	return false
end

-- Can this character equip it? (armor kind 0, "miscellaneous", covers rings,
-- necks, trinkets and off-hand items; cloaks are cloth.)
function Up:Wearable(info)
	if not info or not SLOTS[info.equipLoc] then return false end
	local can = CAN[ME.class or "MAGE"]
	if not can then return info.classID == 2 or info.classID == 4 end
	if info.classID == 2 then return has(can.weapons, info.subclassID) end
	if info.classID == 4 then
		return info.subclassID == 0 or has(can.armor, info.subclassID)
			or (can.at40 == info.subclassID and (UnitLevel("player") or 1) >= 40)
	end
	return false
end

-- Whether there is an opinion on gear at all: a mage's own scores, or Pawn.
function Up:CanJudge()
	return ME.isMage ~= false or (db().pawn ~= false and type(rawget(_G, "PawnIsItemAnUpgrade")) == "function")
end

function Up:Score(link, info)
	if not (C_Item and C_Item.GetItemStats) then return 0 end
	local ok, stats = pcall(C_Item.GetItemStats, link)
	if not ok or type(stats) ~= "table" then return 0 end
	local w = weights()
	local mySchool = SCHOOL[ME.spec or ""]
	local score = 0
	for key, amount in pairs(stats) do
		local s = STAT[key]
		if s and type(amount) == "number" then
			if s == "dps" then
				if info and info.classID == 2 and info.subclassID == 19 then score = score + amount * WAND_DPS end
			elseif s == "frost" or s == "fire" or s == "arcane" then
				score = score + amount * (w.sp or 1) * (s == mySchool and 1 or OFF_SCHOOL)
			else
				score = score + amount * (w[s] or 0)
			end
		end
	end
	return score
end

local function equippedScore(slot)
	local link = G("GetInventoryItemLink") and GetInventoryItemLink("player", slot)
	if not link then return 0, nil end
	return Up:Score(link, Value:Info(link)), link
end

-- How much better an item is than what you wear.
-- Returns nil (not gear for you, or no opinion), or a table:
--   gain (score points), percent, replaces (link or nil), level (required
--   level when above yours), score.
-- Answers are kept per item until your gear, level, spec or price addons
-- change (or two minutes pass): Pawn's upgrade check is slow, and the bag
-- scan asks about every piece of gear you carry.
local compareCache, compareGen = {}, 1
local COMPARE_TTL = 120
function Up.Forget() compareGen = compareGen + 1 end
for _, ev in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED" }) do
	ME:On(ev, Up.Forget)
end
ME:Listen("SPEC_CHANGED", Up.Forget)
ME:Listen("PROVIDERS_CHANGED", Up.Forget)

-- Pawn gives no answer for trinkets, nor for a staff while you hold a
-- one-hander (or the other way round), and its mage weights count a wand's
-- damage as nothing. A "no" from it means nothing there.
local function holdsTwoHander()
	local link = G("GetInventoryItemLink") and GetInventoryItemLink("player", 16)
	local i = link and Value:Info(link)
	return i ~= nil and i.equipLoc == "INVTYPE_2HWEAPON"
end
local function pawnCannotSay(loc)
	if loc == "INVTYPE_TRINKET" or loc == "INVTYPE_RANGEDRIGHT" or loc == "INVTYPE_RANGED" then return true end
	if loc == "INVTYPE_2HWEAPON" then return not holdsTwoHander() end
	if loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONMAINHAND" or loc == "INVTYPE_HOLDABLE" then return holdsTwoHander() end
	return false
end

local compareNow
function Up:Compare(link)
	if type(link) ~= "string" then return (compareNow(self, link)) end
	local e = compareCache[link]
	local t = GetTime()
	local pawn = type(rawget(_G, "PawnIsItemAnUpgrade")) == "function"
	if e and e.gen == compareGen and e.pawn == pawn and t - e.at < COMPARE_TTL then return e.c or nil end
	local c, keep = compareNow(self, link)
	if keep then
		e = e or {}
		e.c, e.gen, e.at, e.pawn = c or false, compareGen, t, pawn
		compareCache[link] = e
	end
	return c
end

-- Returns the comparison, and whether it may be kept (the item's data and
-- Pawn's answer were both there).
compareNow = function(self, link)
	local info = Value:Info(link)
	if not info then return nil, false end
	if not self:Wearable(info) then return nil, true end
	if ME.isMage == false then
		-- Pawn's word or none.
		if not self:CanJudge() or not ME.Providers then return nil, true end
		local loc = info.equipLoc
		if loc == "INVTYPE_TRINKET" then return nil, true end
		local pct, scale, existing = ME.Providers:Pawn(link)
		if pct == nil then return nil, false end
		if pct == false then
			-- No answer either for a two-hander against a pair, or the reverse.
			if ((loc == "INVTYPE_2HWEAPON") ~= holdsTwoHander()) and SLOTS[loc][1] >= 16 and SLOTS[loc][1] <= 17 then return nil, true end
			return { gain = 0, percent = 0, pawn = false, info = info, score = 0 }, true
		end
		return { gain = pct, percent = pct, pawn = pct, pawnScale = scale, replaces = existing, score = pct, info = info,
			level = (info.minLevel or 0) > (UnitLevel("player") or 1) and info.minLevel or nil }, true
	end
	local score = self:Score(link, info)
	if score <= 0 then return nil, true end
	local slots = SLOTS[info.equipLoc]
	local worst, replaces
	for _, slot in ipairs(slots) do
		local s, l = equippedScore(slot)
		if worst == nil or s < worst then worst, replaces = s, l end
	end
	-- A two-hander replaces main hand and off-hand together; a one-hander
	-- is compared with the main hand alone. An off-hand piece cannot be worn
	-- beside a staff: the staff would have to go.
	if info.equipLoc == "INVTYPE_2HWEAPON" then
		worst = worst + (equippedScore(17))
	elseif info.equipLoc == "INVTYPE_HOLDABLE" and holdsTwoHander() then
		worst, replaces = equippedScore(16)
	end
	if replaces and replaces == link then return nil, true end
	local gain = score - worst
	local level = (info.minLevel or 0) > (UnitLevel("player") or 1) and info.minLevel or nil
	local c = { gain = gain, percent = worst > 0 and (gain / worst * 100) or 100, replaces = replaces, level = level,
		score = score, info = info }
	-- With Pawn installed and a scale set up, its answer is used instead.
	local keep = true
	if db().pawn ~= false and ME.Providers then
		local pct, scale, existing = ME.Providers:Pawn(link)
		if pct == false then
			if not pawnCannotSay(info.equipLoc) then c.pawn = false end
		elseif type(pct) == "number" then
			c.pawn, c.pawnScale = pct, scale
			c.percent = pct
			if existing then c.replaces = existing end
		elseif type(rawget(_G, "PawnGetItemData")) == "function" then
			keep = false -- Pawn is there but had no answer yet: ask again next time
		end
	end
	return c, keep
end

-- A real upgrade: better by a margin, so near-ties do not nag.
function Up:IsUpgrade(c)
	if c == nil then return false end
	if c.pawn == false then return false end
	if c.pawn then return c.percent >= (db().margin or 5) or not c.replaces end
	return c.gain > 0 and (c.percent >= (db().margin or 5) or not c.replaces)
end

local function describe(c)
	local s = c.replaces and ("+%d%% over %s"):format(math.floor(c.percent + 0.5), c.replaces) or "empty slot"
	if c.pawn then s = s .. (" (Pawn: %s)"):format(c.pawnScale or "scale") end
	if c.level then s = s .. ("  (needs level %d)"):format(c.level) end
	return s
end

local function alert(link, c, title)
	local r, g, b = 0.3, 1, 0.4
	ME.Alerts:Show("upgrade" .. link, c.info.icon, title or "UPGRADE", ("%s  %s"):format(c.info.name, describe(c)), r, g, b,
		(G("SOUNDKIT") or {}).IG_QUEST_LIST_COMPLETE or 878)
	ME:Print(("Upgrade: %s  %s"):format(link, describe(c)))
	if ME.SessionLog then pcall(ME.SessionLog, "UPGRADE", ("%s %s"):format(c.info.name, describe(c))) end
end

-- Quest reward choices: name the best upgrade, or the best to sell.
local function questChoices()
	local d = db()
	if not d.enabled or not d.quest then return end
	local n = G("GetNumQuestChoices") and GetNumQuestChoices() or 0
	if n < 2 then return end
	local bestUp, bestUpLink, bestSell, bestSellLink
	for i = 1, n do
		local link = GetQuestItemLink("choice", i)
		if link then
			local c = Up:Compare(link)
			if Up:IsUpgrade(c) and (not bestUp or c.gain > bestUp.gain) then bestUp, bestUpLink = c, link end
			local best = Value:Best(link)
			if best > 0 and (not bestSell or best > bestSell) then bestSell, bestSellLink = best, link end
		end
	end
	if bestUp then
		alert(bestUpLink, bestUp, "PICK THIS REWARD")
	elseif bestSellLink then
		ME:Print((Up:CanJudge() and "No upgrade among the rewards. Worth the most: %s (%s)." or "Worth the most: %s (%s). (Pawn would also tell you which is an upgrade.)"):format(bestSellLink, Value.Money(bestSell)))
	end
	return bestUpLink or bestSellLink
end
Up.QuestChoices = questChoices

-- Tooltip line on gear: upgrade size, or how far behind it is.
local function tooltip(tip, data)
	local d = db()
	if not d.enabled or not d.tooltip then return end
	if tip ~= GameTooltip and tip ~= G("ItemRefTooltip") then return end
	-- The item on the tooltip: from the tooltip's data, else the older calls.
	local link
	if type(data) == "table" then
		local h, id = data.hyperlink, data.id
		if type(h) == "string" and not ME.issecret(h) then link = h
		elseif type(id) == "number" and not ME.issecret(id) then link = "item:" .. id end
	end
	local util = G("TooltipUtil")
	if not link and util and util.GetDisplayedItem then
		local ok, _, l = pcall(util.GetDisplayedItem, tip)
		if ok then link = l end
	end
	if not link and tip.GetItem then
		local ok, _, l = pcall(tip.GetItem, tip)
		if ok then link = l end
	end
	if type(link) ~= "string" or ME.issecret(link) then return end
	local c = Up:Compare(link)
	if not c then return end
	-- Pawn writes its own upgrade line on item tooltips: no second one.
	if c.pawn ~= nil then return end
	if Up:IsUpgrade(c) then
		tip:AddLine(("|cff4dff66%s upgrade: %s|r"):format(ME.className or "Mage", describe(c)))
	elseif c.replaces then
		tip:AddLine(("|cff999999%s score: %d%% vs equipped|r"):format(ME.className or "Mage", math.floor(c.percent + 0.5)))
	end
end

function Up:OnLogin()
	ME:Listen("LOOTED_ITEM", function(link)
		local d = db()
		if not d.enabled or not d.loot then return end
		local c = Up:Compare(link)
		if Up:IsUpgrade(c) then alert(link, c) end
	end)
	ME:On("QUEST_COMPLETE", function() ME.After(0.3, questChoices) end)
	local proc = G("TooltipDataProcessor")
	local kind = G("Enum") and Enum.TooltipDataType and Enum.TooltipDataType.Item
	if proc and proc.AddTooltipPostCall and kind then
		pcall(proc.AddTooltipPostCall, kind, ME.Timed("tooltip: item (Upgrades)", function(tip, data) pcall(tooltip, tip, data) end))
	end
end
