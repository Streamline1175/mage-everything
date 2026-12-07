-- MageEverything: where your gold really comes from and goes.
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
local function zone()
	local name = G("GetZoneText") and GetZoneText()
	if not name or name == "" then return nil end
	local d = ME.Farm.Data()
	d.zones = d.zones or {}
	d.zones[name] = d.zones[name] or { v = 0, x = 0, k = 0, s = 0 }
	return d.zones[name]
end

-- Zones with at least five minutes in them, best gold per hour first:
--   { name, value, xp, kills, seconds, perHour, xpPerHour }
function Ledger:Zones()
	local out = {}
	for name, z in pairs(ME.Farm.Data().zones or {}) do
		if z.s >= 300 then
			out[#out + 1] = { name = name, value = z.v, xp = z.x, kills = z.k, seconds = z.s, perHour = z.v / z.s * 3600, xpPerHour = z.x / z.s * 3600 }
		end
	end
	table.sort(out, function(a, b) return a.perHour > b.perHour end)
	return out
end

---------------------------------------------------------------------------
-- Net worth per character
---------------------------------------------------------------------------
local BANK = { 6, 7, 8, 9, 10, 11, 12, 13, 14 }
local bagsAt = 0

function Ledger:Snapshot(withBags, withBank)
	ME.root.worth = ME.root.worth or {}
	local key = ME.charKey or "?"
	local w = ME.root.worth[key] or {}
	ME.root.worth[key] = w
	w.name = ME.Plain((UnitName("player"))) or key
	w.class = select(2, UnitClass("player"))
	w.gold = GetMoney() or 0
	w.when = time()
	if withBags and ME.Bags then w.bags = ME.Bags:Worth() end
	if withBank and ME.Bags then w.bank = ME.Bags:Worth(BANK) end
	return w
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
	local lines = { "Mage Everything export (" .. tostring(ME.charKey) .. "), amounts in gold", "" }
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
	ME:Listen("LOOT_VALUE", function(value) local z = zone(); if z then z.v = z.v + value end end)
	ME:Listen("FARM_KILL", function() local z = zone(); if z then z.k = z.k + 1 end end)
	ME:Listen("XP_FEED", function(amount) local z = zone(); if z then z.x = z.x + (tonumber(amount) or 0) end end)
	local lastElapsed
	C_Timer.NewTicker(20, function()
		local e = ME.Loot:Elapsed()
		local delta = e - (lastElapsed or e)
		lastElapsed = e
		if delta > 0 and delta < 60 then
			local z = zone()
			if z then z.s = z.s + delta end
		end
	end)

	-- Net worth: bags now and then, the bank when it is open.
	ME:Listen("BAGS_CHANGED", function()
		if GetTime() - bagsAt < 10 then return end
		bagsAt = GetTime()
		C_Timer.After(1, function() Ledger:Snapshot(true) end)
	end)
	ME:On("BANKFRAME_OPENED", function() C_Timer.After(0.5, function() Ledger:Snapshot(true, true) end) end)
	ME:On("BANKFRAME_CLOSED", function() Ledger:Snapshot(true) end)
	C_Timer.After(5, function() Ledger:Snapshot(true) end)
end
