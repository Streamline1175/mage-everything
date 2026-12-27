-- ClassEverything: where your gold really comes from and goes.
--
--   * Ledger. Every change in your gold is filed under what you were doing
--     when it happened: looting, a quest, a vendor (sales, purchases,
--     repairs), the mailbox (auction income arrives there), the auction
--     house (deposits and purchases), a trainer, a flight, a trade. Kept
--     per day for about two months, per character.
--   * Realised sales: vendor sales plus gold taken from mail, to set
--     against the estimated value of what you looted.
--   * Zones: value, XP, kills and time in each zone, for gold and XP per
--     hour by zone.
--   * Net worth: gold plus the value of bags and bank for each of your
--     characters (the bank is counted when you open it).
--   * Export: a copyable text with days, ledger, mobs, zones and runs.
local _, ME = ...
local Ledger = ME:NewModule("Ledger")
local Value = ME.Value

local function G(name) return rawget(_G, name) end

Ledger.CATEGORIES = { "Loot", "Quests", "Vendor sales", "Vendor purchases", "Repairs", "Mail and auctions", "Auction house",
	"Training", "Flights", "Trade", "Other" }

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
local function dayKey(offset)
	local d = G("date")
	return d and d("%Y-%m-%d", time() - (offset or 0) * 86400) or "today"
end

local function book()
	ME.root.ledger = ME.root.ledger or {}
	local key = ME.charKey or "?"
	ME.root.ledger[key] = ME.root.ledger[key] or {}
	return ME.root.ledger[key]
end

local function entry(category)
	local b = book()
	local k = dayKey()
	if not b[k] then
		b[k] = {}
		local keys = {}
		for name in pairs(b) do keys[#keys + 1] = name end
		table.sort(keys)
		for i = 1, #keys - 60 do b[keys[i]] = nil end
	end
	b[k][category] = b[k][category] or { i = 0, o = 0 }
	return b[k][category]
end

---------------------------------------------------------------------------
-- What you are doing when gold changes
---------------------------------------------------------------------------
local context, contextUntil  -- a window is open; or it just closed
local lootAt, repairedAt = 0, 0
local last                   -- gold at the last change

local function open(name) context, contextUntil = name, nil end
local function close(name)
	-- The gold change can arrive a moment after the window closes.
	if context == name then contextUntil = GetTime() + 2 end
end

local function current()
	if context and contextUntil and GetTime() > contextUntil then context, contextUntil = nil, nil end
	return context
end
-- The window you are at ("vendor", "mail", "auction", "trade", "quest",
-- "trainer", "taxi"), or nil. Loot uses it to skip purchases and mail.
function Ledger.Context() return current() end

local function file(delta)
	local c = current()
	local category
	if c == "vendor" then
		if delta > 0 then category = "Vendor sales"
		elseif GetTime() - repairedAt < 2 then category = "Repairs"
		else category = "Vendor purchases" end
	elseif c == "mail" then category = "Mail and auctions"
	elseif c == "auction" then category = "Auction house"
	elseif c == "trainer" then category = "Training"
	elseif c == "taxi" then category = "Flights"
	elseif c == "quest" then category = "Quests"
	elseif c == "trade" then category = "Trade"
	elseif delta > 0 and GetTime() - lootAt < 2 then category = "Loot"
	else category = "Other" end
	local e = entry(category)
	if delta > 0 then e.i = e.i + delta else e.o = e.o - delta end
	ME:Fire("LEDGER_UPDATED", category, delta)
end
Ledger.File = file

local function onMoney()
	local now = GetMoney() or 0
	if last and now ~= last then file(now - last) end
	last = now
	Ledger:Snapshot()
end

-- Totals over the last `days` days (1 = today):
--   list of { category, income, spent }, total income, total spent.
function Ledger:Totals(days)
	local b = book()
	local sums = {}
	for d = 0, (days or 1) - 1 do
		for cat, e in pairs(b[dayKey(d)] or {}) do
			sums[cat] = sums[cat] or { i = 0, o = 0 }
			sums[cat].i, sums[cat].o = sums[cat].i + e.i, sums[cat].o + e.o
		end
	end
	local out, income, spent = {}, 0, 0
	for _, cat in ipairs(Ledger.CATEGORIES) do
		local e = sums[cat]
		if e and (e.i > 0 or e.o > 0) then
			out[#out + 1] = { category = cat, income = e.i, spent = e.o }
			income, spent = income + e.i, spent + e.o
		end
	end
	return out, income, spent
end

-- Gold actually received for things you sold: vendor, and from the mailbox.
function Ledger:Sold(days)
	local list = self:Totals(days)
	local vendor, mail = 0, 0
	for _, e in ipairs(list) do
		if e.category == "Vendor sales" then vendor = e.income end
		if e.category == "Mail and auctions" then mail = e.income end
	end
	return vendor, mail
end

---------------------------------------------------------------------------
-- Zones
---------------------------------------------------------------------------
-- Kept twice: all time, and split by your level in bands of five levels
-- ("31-35"), so the zones you farmed long ago at a low level do not crowd
-- the ranking for the level you are now.
local BAND = 5
function Ledger.Band(level)
	local b = math.floor(((tonumber(level) or 1) - 1) / BAND)
	return b * BAND + 1, b * BAND + BAND
end
local function bandKey(level)
	local lo, hi = Ledger.Band(level)
	return lo .. "-" .. hi
end

-- The current zone's all-time record and its record for your level band.
local function zone()
	local name = G("GetZoneText") and GetZoneText()
	if not name or name == "" then return nil end
	local d = ME.Farm.Data()
	d.zones = d.zones or {}
	d.zones[name] = d.zones[name] or { v = 0, x = 0, k = 0, s = 0 }
	d.zoneBands = d.zoneBands or {}
	local key = bandKey(ME.Plain(UnitLevel("player")) or 1)
	d.zoneBands[key] = d.zoneBands[key] or {}
	d.zoneBands[key][name] = d.zoneBands[key][name] or { v = 0, x = 0, k = 0, s = 0 }
	return d.zones[name], d.zoneBands[key][name]
end
local function addZone(field, amount)
	local all, band = zone()
	if all then all[field] = all[field] + amount end
	if band then band[field] = band[field] + amount end
end

-- Zones with at least five minutes in them, best gold per hour first:
--   { name, value, xp, kills, seconds, perHour, xpPerHour }.
-- With a level, only the time spent at that level band counts.
function Ledger:Zones(level)
	local out = {}
	local d = ME.Farm.Data()
	local src = d.zones or {}
	if level then src = (d.zoneBands or {})[bandKey(level)] or {} end
	for name, z in pairs(src) do
		if z.s >= 300 then
			out[#out + 1] = { name = name, value = z.v, xp = z.x, kills = z.k, seconds = z.s, perHour = z.v / z.s * 3600, xpPerHour = z.x / z.s * 3600 }
		end
	end
	table.sort(out, function(a, b) return a.perHour > b.perHour end)
	return out
end

-- "31-35" for a level.
Ledger.BandKey = bandKey

---------------------------------------------------------------------------
-- Net worth per character
---------------------------------------------------------------------------
local bagsAt = 0

-- The bank's containers. In Forever: the 48 slots everyone has and up to
-- eight bank bags, nine containers with numbers of their own (6-14). Other
-- clients: the main bank (-1) and the bank bags after your own bags (from
-- 5 in classic, from 6 where a reagent bag comes first).
function Ledger.BankContainers()
	local tabs = G("Enum") and Enum.BagIndex
	if tabs and tonumber(tabs.CharacterBankTab_1) then
		local list = {}
		for i = 1, 9 do list[#list + 1] = tonumber(tabs["CharacterBankTab_" .. i]) end
		return list
	end
	local main = tonumber(G("BANK_CONTAINER")) or -1
	local bags = tonumber(G("NUM_BAG_SLOTS")) or 4
	local reagent = tonumber(G("NUM_REAGENTBAG_SLOTS")) or 0
	local bank = tonumber(G("NUM_BANKBAGSLOTS")) or 6
	local idx = G("Enum") and Enum.BagIndex
	local first = idx and tonumber(idx.BankBag_1) or (bags + reagent + 1)
	local list = { main }
	for i = first, first + bank - 1 do list[#list + 1] = i end
	return list
end

function Ledger:Snapshot(withBags, withBank)
	ME.root.worth = ME.root.worth or {}
	local key = ME.charKey or "?"
	local w = ME.root.worth[key] or {}
	ME.root.worth[key] = w
	-- Both parts of the name: two of your characters can share the first.
	w.name = ME.MailOut and ME.MailOut.MyFull() and (ME.MailOut.MyFull():gsub("%-", " ")) or key
	w.class = select(2, UnitClass("player"))
	w.gold = GetMoney() or 0
	w.when = time()
	if withBags and ME.Bags then w.bags = ME.Bags:Worth() end
	if withBank and ME.Bags then w.bank = ME.Bags:Worth(Ledger.BankContainers()) end
	-- One point a day for the net worth chart (about four months).
	w.hist = w.hist or {}
	local k = dayKey()
	if not w.hist[k] then
		local keys = {}
		for name in pairs(w.hist) do keys[#keys + 1] = name end
		table.sort(keys)
		for i = 1, #keys - 119 do w.hist[keys[i]] = nil end
	end
	w.hist[k] = { w.gold, w.gold + (w.bags or 0) + (w.bank or 0) }
	return w
end

-- The last n days, oldest first: { key, ago, income, spent, cats = { [category] = { i, o } } }.
function Ledger:Days(n)
	local b = book()
	local out = {}
	for d = (n or 30) - 1, 0, -1 do
		local k = dayKey(d)
		local e = { key = k, ago = d, income = 0, spent = 0, cats = b[k] or {} }
		for _, c in pairs(e.cats) do e.income, e.spent = e.income + (c.i or 0), e.spent + (c.o or 0) end
		out[#out + 1] = e
	end
	return out
end
Ledger.DayKey = dayKey

-- Net worth a day: { [day key] = { gold, total } } for this character, and
-- the account total per day (characters carried forward from their last point).
function Ledger:WorthHistory()
	local mine = (ME.root.worth or {})[ME.charKey or "?"]
	local keys, seen = {}, {}
	for _, w in pairs(ME.root.worth or {}) do
		for k in pairs(w.hist or {}) do if not seen[k] then seen[k] = true keys[#keys + 1] = k end end
	end
	table.sort(keys)
	local account, last = {}, {}
	for _, k in ipairs(keys) do
		local sum = 0
		for key, w in pairs(ME.root.worth or {}) do
			local p = w.hist and w.hist[k]
			if p then last[key] = p[2] end
			sum = sum + (last[key] or 0)
		end
		account[k] = sum
	end
	return mine and mine.hist or {}, account, keys
end

-- Every character seen on this account: { name, class, gold, bags, bank, total, me }.
function Ledger:Characters()
	local out, grand = {}, 0
	for key, w in pairs(ME.root.worth or {}) do
		local total = (w.gold or 0) + (w.bags or 0) + (w.bank or 0)
		out[#out + 1] = { name = w.name or key, class = w.class, gold = w.gold or 0, bags = w.bags or 0, bank = w.bank, total = total,
			me = key == ME.charKey }
		grand = grand + total
	end
	table.sort(out, function(a, b) return a.total > b.total end)
	return out, grand
end

---------------------------------------------------------------------------
-- Export
---------------------------------------------------------------------------
local function g(copper) return ("%.4f"):format((copper or 0) / 10000) end

function Ledger:Export()
	local lines = { "Class Everything export (" .. tostring(ME.charKey) .. "), amounts in gold", "" }
	local function add(...) lines[#lines + 1] = table.concat({ ... }, ",") end
	add("DAYS", "day", "loot value", "kills", "seconds played")
	for _, d in ipairs(ME.Loot:Days()) do add("day", d.label, g(d.v), d.k, math.floor(d.s)) end
	lines[#lines + 1] = ""
	add("LEDGER", "day", "category", "income", "spent")
	local b = book()
	local keys = {}
	for name in pairs(b) do keys[#keys + 1] = name end
	table.sort(keys, function(x, y) return x > y end)
	for _, k in ipairs(keys) do
		for _, cat in ipairs(Ledger.CATEGORIES) do
			local e = b[k][cat]
			if e then add("ledger", k, cat, g(e.i), g(e.o)) end
		end
	end
	lines[#lines + 1] = ""
	add("MOBS", "name", "zone", "kills", "looted", "empty", "coin", "item value", "per kill", "seconds per kill", "gold per hour fighting", "xp per kill")
	for _, s in ipairs(ME.Farm:Ranking(nil, 1)) do
		add("mob", '"' .. s.name .. '"', '"' .. tostring(s.zone or "") .. '"', s.kills, s.looted, s.empty, g(s.coin), g(s.items), g(s.perKill),
			s.secPerKill and ("%.1f"):format(s.secPerKill) or "", s.perHour and g(s.perHour) or "", s.xpPerKill and ("%.0f"):format(s.xpPerKill) or "")
	end
	lines[#lines + 1] = ""
	add("ZONES", "name", "value", "xp", "kills", "seconds", "gold per hour", "xp per hour")
	for _, z in ipairs(self:Zones()) do
		add("zone", '"' .. z.name .. '"', g(z.value), z.xp, z.kills, math.floor(z.seconds), g(z.perHour), ("%.0f"):format(z.xpPerHour))
	end
	lines[#lines + 1] = ""
	add("RUNS", "dungeon", "seconds", "mine", "party", "xp", "bosses", "kills", "deaths", "repair")
	for _, r in ipairs(ME.Farm.Data().runs or {}) do
		add("run", '"' .. r.name .. '"', r.dur, g(r.mine), g(r.party), r.xp or 0, r.bosses or 0, r.kills or 0, r.deaths or 0, g(r.repair))
	end
	lines[#lines + 1] = ""
	add("CHARACTERS", "name", "gold", "bags", "bank", "total")
	for _, c in ipairs((self:Characters())) do add("character", c.name, g(c.gold), g(c.bags), g(c.bank), g(c.total)) end
	return table.concat(lines, "\n")
end

function Ledger:OnLogin()
	last = GetMoney() or 0
	ME:On("PLAYER_MONEY", onMoney)
	ME:On("CHAT_MSG_MONEY", function() lootAt = GetTime() end)
	ME:Listen("REPAIRED", function() repairedAt = GetTime() end)
	for name, events in pairs({
		vendor = { "MERCHANT_SHOW", "MERCHANT_CLOSED" }, mail = { "MAIL_SHOW", "MAIL_CLOSED" },
		auction = { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }, trainer = { "TRAINER_SHOW", "TRAINER_CLOSED" },
		taxi = { "TAXIMAP_OPENED", "TAXIMAP_CLOSED" }, trade = { "TRADE_SHOW", "TRADE_CLOSED" },
	}) do
		ME:On(events[1], function() open(name) end)
		ME:On(events[2], function() close(name) end)
	end
	-- A quest's gold arrives as it is handed in.
	ME:On("QUEST_TURNED_IN", function()
		if not context or contextUntil then context, contextUntil = "quest", GetTime() + 2 end
	end)

	-- Zones: value, XP, kills and time.
	ME:Listen("LOOT_VALUE", function(value) addZone("v", tonumber(value) or 0) end)
	ME:Listen("FARM_KILL", function() addZone("k", 1) end)
	ME:Listen("XP_FEED", function(amount) addZone("x", tonumber(amount) or 0) end)
	local lastElapsed
	ME.NewTicker(20, function()
		local e = ME.Loot:Elapsed()
		local delta = e - (lastElapsed or e)
		lastElapsed = e
		if delta > 0 and delta < 60 then addZone("s", delta) end
	end)

	-- Net worth: the bags now and then; bags and bank together while the
	-- bank is open, so what you move is not counted twice or not at all.
	local bankOpen, waiting = false, false
	local function count()
		waiting = false
		bagsAt = GetTime()
		Ledger:Snapshot(true, bankOpen)
	end
	ME:Listen("BAGS_CHANGED", function()
		if waiting and not bankOpen then return end
		local gap = (bankOpen and 0.25 or 10) - (GetTime() - bagsAt)
		if bankOpen and gap <= 0 then count() return end
		if waiting then return end
		waiting = true
		ME.After(math.max(bankOpen and 0.05 or 1, gap), function() if waiting then count() end end)
	end)
	ME:On("BANKFRAME_OPENED", function()
		bankOpen = true
		-- The bank's contents arrive with a short delay.
		ME.After(0.5, function() if bankOpen then count() end end)
	end)
	ME:On("BANKFRAME_CLOSED", function()
		if not bankOpen then return end
		-- Something moved a moment ago and was not counted yet: the bank can
		-- still be read here. (If not, it reads as empty: keep what we had.)
		if waiting then
			local w = Ledger:Snapshot(true)
			local bank = ME.Bags and ME.Bags:Worth(Ledger.BankContainers()) or 0
			if bank > 0 then w.bank = bank end
		end
		bankOpen = false
		count()
	end)
	ME.After(5, function() Ledger:Snapshot(true) end)
end
