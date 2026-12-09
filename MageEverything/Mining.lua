-- MageEverything: Mining data, and what herbs and ore have in common.
--
-- Everything here stays quiet until Mining is learned on the character:
-- ore pins, mining routes and mining trainers only show once it is.
--
-- Node skill levels are the client's own (its Lock table, Forever 1.60.1):
-- Copper 1, Tin and Incendicite 65, Silver and Lesser Bloodstone 75, Iron
-- 125, Indurium 150, Gold 155, Mithril 175, Truesilver and Dark Iron 230,
-- Thorium 245 (Small; a Rich Thorium Vein needs 275). The skill-up colours
-- follow the same steps as Forever's herbs (yellow 25 above the need,
-- green 65, grey 100). Icons are each ore's icon in the client's item data.
--
-- Stones and gems come along with ore: which ones, and how often, is
-- learned from your own loot (a node's whole loot arrives together), and
-- adds to what a node is worth once a vein has been mined 5 times.
local _, ME = ...
local Mining = ME:NewModule("Mining")

local MINING = { [186] = true, [2946] = true } -- skill line, and Forever's child line

-- { ore item, name, orange (required), yellow, green, grey, where, icon, node names }
local ORES = {
	{ 2770,  "Copper Ore",            1,   25,  65,  100, "Copper Vein: starting zones, levels 1-20", 134566, { "Copper Vein", "Poor Copper Vein" } },
	{ 2771,  "Tin Ore",               65,  90,  130, 165, "Tin Vein: levels 10-35", 134579, { "Tin Vein" } },
	{ 3340,  "Incendicite Ore",       65,  90,  130, 165, "Incendicite Mineral Vein: Wetlands, Thelgen Rock", 134577, { "Incendicite Mineral Vein" } },
	{ 2775,  "Silver Ore",            75,  100, 140, 175, "Silver Vein (scarce): with Tin and Iron", 135242, { "Silver Vein", "Ooze Covered Silver Vein" } },
	{ 4278,  "Lesser Bloodstone Ore", 75,  100, 140, 175, "Lesser Bloodstone Deposit: Arathi Highlands", 134577, { "Lesser Bloodstone Deposit" } },
	{ 2772,  "Iron Ore",              125, 150, 190, 225, "Iron Deposit: levels 30-45", 134572, { "Iron Deposit" } },
	{ 5833,  "Indurium Ore",          150, 175, 215, 250, "Indurium Mineral Vein: Uldaman", 134575, { "Indurium Mineral Vein" } },
	{ 2776,  "Gold Ore",              155, 180, 220, 255, "Gold Vein (scarce): with Iron and Mithril", 134571, { "Gold Vein", "Ooze Covered Gold Vein" } },
	{ 3858,  "Mithril Ore",           175, 200, 240, 275, "Mithril Deposit: levels 40-55", 134576, { "Mithril Deposit", "Ooze Covered Mithril Deposit" } },
	{ 7911,  "Truesilver Ore",        230, 255, 295, 330, "Truesilver Deposit (scarce): with Mithril and Thorium", 134580, { "Truesilver Deposit", "Ooze Covered Truesilver Deposit" } },
	{ 11370, "Dark Iron Ore",         230, 255, 295, 330, "Dark Iron Deposit: Searing Gorge, Burning Steppes, Blackrock", 134575, { "Dark Iron Deposit" } },
	{ 10620, "Thorium Ore",           245, 270, 310, 345, "Small Thorium Vein (Rich: skill 275): levels 48-60", 134578,
		{ "Small Thorium Vein", "Rich Thorium Vein", "Ooze Covered Thorium Vein", "Ooze Covered Rich Thorium Vein" } },
}

-- Stones and gems that come out of veins (for counting, prices and value).
local EXTRAS = {
	{ 2835, "Rough Stone", 135232 }, { 2836, "Coarse Stone", 135235 }, { 2838, "Heavy Stone", 135238 },
	{ 7912, "Solid Stone", 135236 }, { 12365, "Dense Stone", 134461 },
	{ 774, "Malachite", 134106 }, { 818, "Tigerseye", 134118 }, { 1210, "Shadowgem", 134074 }, { 1206, "Moss Agate", 134105 },
	{ 1705, "Lesser Moonstone", 134087 }, { 1529, "Jade", 134134 }, { 3864, "Citrine", 134117 }, { 7909, "Aquamarine", 134088 },
	{ 7910, "Star Ruby", 134129 }, { 12361, "Blue Sapphire", 134132 }, { 12799, "Large Opal", 134116 },
	{ 12800, "Azerothian Diamond", 134094 }, { 12364, "Huge Emerald", 134104 }, { 12363, "Arcane Crystal", 134135 },
	{ 11754, "Black Diamond", 134071 }, { 11382, "Blood of the Mountain", 134086 }, { 7067, "Elemental Earth", 134572 },
}

-- GatherMate2's mining numbers (its Constants.lua) -> the ore they give.
local GM_ORE = {
	[201] = 2770, [202] = 2771, [203] = 2772, [204] = 2775, [205] = 2776, [206] = 3858, [207] = 3858,
	[208] = 7911, [209] = 2775, [210] = 2776, [211] = 7911, [212] = 10620, [213] = 10620, [214] = 10620,
	[215] = 10620, [217] = 11370, [218] = 4278, [219] = 3340, [220] = 5833,
}
Mining.GM_ORE = GM_ORE

-- Training ranks: the cap you have -> what to learn next (as for herbs).
local RANKS = {
	[75]  = { "Journeyman", 50, 10, 150 },
	[150] = { "Expert", 125, 20, 225 },
	[225] = { "Artisan", 200, 35, 300 },
}
Mining.RANKS = RANKS

local COLOR = {
	orange = { 1, 0.5, 0.25 }, yellow = { 1, 0.9, 0.2 }, green = { 0.25, 0.85, 0.3 },
	grey = { 0.55, 0.55, 0.55 }, locked = { 0.45, 0.45, 0.6 },
}

local BY_ID, BY_NAME, EXTRA = {}, {}, {}
for _, o in ipairs(ORES) do
	BY_ID[o[1]] = o
	BY_NAME[o[2]] = o[1]
	for _, n in ipairs(o[9]) do BY_NAME[n] = o[1] end
end
for _, e in ipairs(EXTRAS) do EXTRA[e[1]] = e end

---------------------------------------------------------------------------
-- Skill
---------------------------------------------------------------------------
local skillCache = { at = nil }
local function readSkill()
	if GetProfessions and GetProfessionInfo then
		local list = { GetProfessions() }
		for i = 1, 2 do
			local idx = list[i]
			if idx then
				local _, _, rank, maxRank, _, _, skillLine = GetProfessionInfo(idx)
				if MINING[ME.Plain(skillLine)] then return ME.Plain(rank, 0), ME.Plain(maxRank, 0) end
			end
		end
	end
	if GetNumSkillLines and GetSkillLineInfo then
		for i = 1, GetNumSkillLines() do
			local name, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(i)
			if not isHeader and name == "Mining" then return rank, maxRank end
		end
	end
	return nil
end

-- Mining skill: rank, cap (nil when not learned). Kept for a second.
function Mining:Skill()
	local now = GetTime()
	local c = skillCache
	if c.at and now - c.at < 1 and now >= c.at then return c.rank, c.max end
	c.rank, c.max = readSkill()
	c.at = now
	return c.rank, c.max
end
function Mining.ForgetSkill() skillCache.at = nil end
function Mining:Learned() return self:Skill() ~= nil end

---------------------------------------------------------------------------
-- Nodes
---------------------------------------------------------------------------
local function colorFor(o, skill)
	if not skill or skill < o[3] then return "locked" end
	if skill >= o[6] then return "grey" end
	if skill >= o[5] then return "green" end
	if skill >= o[4] then return "yellow" end
	return "orange"
end

local function itemName(id, fallback)
	local n = C_Item and C_Item.GetItemNameByID and ME.Try(C_Item.GetItemNameByID, id)
	n = ME.Plain(n)
	return (type(n) == "string" and n ~= "") and n or fallback
end

Mining.GENERIC_ICON = 136248 -- Trade_Mining
local QUESTION = 134400
local function itemIcon(id)
	local t = C_Item and C_Item.GetItemIconByID and ME.Plain((ME.Try(C_Item.GetItemIconByID, id)))
	if (type(t) == "number" and t > 0 and t ~= QUESTION) or (type(t) == "string" and t ~= "" and not t:lower():find("questionmark", 1, true)) then return t end
	local o = BY_ID[id] or EXTRA[id]
	return (o and (BY_ID[id] and o[8] or o[3])) or Mining.GENERIC_ICON
end
Mining.ItemIcon = itemIcon

-- An ore's name, required skill, icon and skill-up colour now (nil for
-- items that are not a vein's ore).
function Mining.NodeInfo(id)
	local o = BY_ID[id]
	if not o then return nil end
	local col = COLOR[colorFor(o, (Mining:Skill()))] or COLOR.locked
	return itemName(o[1], o[2]), o[3], itemIcon(o[1]), col[1], col[2], col[3]
end

-- Skill points a pick of this vein likely brings (as Herbs.PointsPerPick).
function Mining.PointsPerPick(id, skill)
	if skill == nil then skill = Mining:Skill() end
	local o = BY_ID[id]
	if not o then return 0, nil end
	local col = colorFor(o, skill)
	if col == "locked" or col == "grey" then return 0, col end
	if col == "orange" then return 1, col end
	return math.max(0, math.min(1, (o[6] - skill) / (o[6] - o[4]))), col
end

-- The ore of a vein by its name (or the ore's own name).
function Mining.NodeByName(name)
	if type(name) ~= "string" then return nil end
	if BY_NAME[name] then return BY_NAME[name] end
	for _, o in ipairs(ORES) do
		if itemName(o[1], o[2]) == name then return o[1] end
	end
	return nil
end

function Mining.IsExtra(id) return EXTRA[id] ~= nil end
function Mining.Ores() return ORES end
function Mining.NextRank(cap) return RANKS[cap] end

-- Every mining item (ores, then stones and gems), for price scans.
function Mining.ItemIDs()
	local out = {}
	for _, o in ipairs(ORES) do out[#out + 1] = o[1] end
	for _, e in ipairs(EXTRAS) do out[#out + 1] = e[1] end
	return out
end

---------------------------------------------------------------------------
-- Loot: ore (ORE_LOOTED), and what came with it (ORE_EXTRA)
---------------------------------------------------------------------------
local function extraStats()
	ME.root.oreExtras = ME.root.oreExtras or {}
	return ME.root.oreExtras
end

-- Copper a vein of this ore brings in stones and gems per pick, from your
-- own loot (after 5 picks), priced by price(id). 0 before.
function Mining.ExtraValue(id, price)
	local s = extraStats()[id]
	if not (s and (s.picks or 0) >= 5) then return 0 end
	local v = 0
	for eid, qty in pairs(s.got or {}) do v = v + (price(eid) or 0) * qty / s.picks end
	return v
end

local function toPattern(fmt)
	if type(fmt) ~= "string" then return nil end
	local p = fmt:gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1")
	p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
	return "^" .. p .. "$"
end
local patterns
local function lootPatterns()
	if patterns then return patterns end
	patterns = {}
	for _, g in ipairs({ "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "LOOT_ITEM_SELF", "LOOT_ITEM_PUSHED_SELF" }) do
		local p = toPattern(_G[g])
		if p then patterns[#patterns + 1] = p end
	end
	if #patterns == 0 then patterns = { "^You receive loot: (.+)x(%d+)%.$", "^You receive loot: (.+)%.$" } end
	return patterns
end

-- One node's loot comes in one burst: the ore names the vein; the stones
-- and gems in the same burst are counted against it.
local burst
local function flush()
	local b = burst
	burst = nil
	if not (b and b.ore) then return end
	local st = extraStats()
	local s = st[b.ore] or { picks = 0, got = {} }
	st[b.ore] = s
	s.picks = s.picks + 1
	for id, q in pairs(b.extras) do s.got[id] = (s.got[id] or 0) + q end
end

local function counts()
	ME.root.ores = ME.root.ores or {}
	local key = ME.charKey or "?"
	ME.root.ores[key] = ME.root.ores[key] or {}
	return ME.root.ores[key]
end
Mining.Counts = counts

local function onLoot(text)
	if type(text) ~= "string" or ME.issecret(text) then return end
	for _, p in ipairs(lootPatterns()) do
		local link, qty = text:match(p)
		if link then
			local id = tonumber(link:match("item:(%d+)"))
			qty = tonumber(qty) or 1
			if id and (BY_ID[id] or EXTRA[id]) then
				local c = counts()
				c[id] = (c[id] or 0) + qty
				local now = GetTime()
				if burst and now - burst.at > 1.5 then flush() end
				if not burst then
					burst = { at = now, extras = {} }
					C_Timer.After(1.6, function() if burst and GetTime() - burst.at >= 1.5 then flush() end end)
				end
				if BY_ID[id] then
					burst.ore = burst.ore or id
					ME:Fire("ORE_LOOTED", id, qty)
				else
					burst.extras[id] = (burst.extras[id] or 0) + qty
					ME:Fire("ORE_EXTRA", id, qty)
				end
			end
			return
		end
	end
end
Mining.OnLoot = onLoot

function Mining:OnLogin()
	ME:On("CHAT_MSG_LOOT", onLoot)
	local last = self:Skill()
	local function skillChanged()
		Mining.ForgetSkill()
		local now = Mining:Skill()
		if (now ~= nil) ~= (last ~= nil) then ME:Fire("PROFESSIONS_CHANGED") end
		if now and last and now > last and ME.db.alerts.herbs ~= false and ME.Alerts then
			for _, o in ipairs(ORES) do
				if o[3] > last and o[3] <= now and o[3] > 1 then
					ME.Alerts:Show("ore" .. o[1], itemIcon(o[1]), "NEW ORE", ("You can now mine %s"):format(o[9][1]), 0.85, 0.75, 0.55)
				end
			end
		end
		last = now
	end
	ME:On("SKILL_LINES_CHANGED", skillChanged)
	ME:On("CHAT_MSG_SKILL", skillChanged)
end

---------------------------------------------------------------------------
-- Herbs and ore together (routes, pins and the overlay ask here)
---------------------------------------------------------------------------
local Gather = {}
ME.Gather = Gather

-- "herb", "ore" or nil for an item.
function Gather.KindOf(id)
	if BY_ID[id] then return "ore" end
	if ME.Herbs.NodeInfo(id) then return "herb" end
	return nil
end

-- Whether the profession behind a kind is learned.
function Gather.Learned(kind)
	if kind == "ore" then return Mining:Skill() ~= nil end
	return ME.Herbs:Skill() ~= nil
end

function Gather.Skill(kind)
	if kind == "ore" then return (Mining:Skill()) end
	return (ME.Herbs:Skill())
end

function Gather.NodeInfo(id)
	if BY_ID[id] then return Mining.NodeInfo(id) end
	return ME.Herbs.NodeInfo(id)
end

function Gather.ItemIcon(id)
	if BY_ID[id] or EXTRA[id] then return itemIcon(id) end
	return ME.Herbs.ItemIcon(id)
end

-- The icon for a kind when nothing better is known.
function Gather.GenericIcon(kind)
	return kind == "ore" and Mining.GENERIC_ICON or ME.Herbs.GENERIC_ICON
end

function Gather.PointsPerPick(id, skill)
	if BY_ID[id] then return Mining.PointsPerPick(id, skill) end
	return ME.Herbs.PointsPerPick(id, skill)
end

-- Whether an item is something gathered from a node or along with one.
function Gather.Tracked(id) return Gather.KindOf(id) ~= nil or EXTRA[id] ~= nil end
