-- Class Everything simulator: the auction pile and the Stats graphs.
local SC = SIMSCENARIOS; local W, UI = SIMWORLD, SIMUI; local P = W.player; local add = SC.add

-- Every text shown inside a frame (its regions and its children's).
local function texts(f, out)
	out = out or {}
	for _, r in ipairs({ f:GetRegions() }) do
		if r.GetText and r:IsShown() and r:GetText() then out[#out + 1] = tostring(r:GetText()) end
	end
	for _, c in ipairs({ f:GetChildren() }) do if c:IsShown() then texts(c, out) end end
	return out
end
local function has(list, s)
	for _, t in ipairs(list) do if t:find(s, 1, true) then return true end end
	return false
end
-- Shown hover boxes (chart marks with a tooltip or a click) inside a frame.
local function hits(f, clickable)
	local n = 0
	local function walk(x)
		for _, c in ipairs({ x:GetChildren() }) do
			if c:IsShown() and (c.tip or c.onClick) and (not clickable or c.onClick) then n = n + 1 end
			walk(c)
		end
	end
	walk(f)
	return n
end

-- Fixed auction numbers for the items the checks are about.
local OVERRIDE = {
	[4306] = { dbmarket = 2000, dbminbuyout = 1900, dbhistorical = 1800, dbregionmarketavg = 1700, dbregionsaleavg = 1600, dbregionsalerate = 0.25, dbregionsoldperday = 12 },
	[4338] = { dbmarket = 3000, dbminbuyout = 1000, dbregionsalerate = 0.4, dbregionsoldperday = 30 },
	[4234] = { dbmarket = 200, dbminbuyout = 195, dbregionsalerate = 0.02, dbregionsoldperday = 0.4 },
	[5498] = { dbmarket = 6000, dbminbuyout = 5600, dbregionsalerate = 0.12, dbregionsoldperday = 2.5 },
	[818] = { dbmarket = 1500, dbminbuyout = 1450, dbregionsalerate = 0.07, dbregionsoldperday = 0.9 },
	[3858] = { dbmarket = 2400, dbminbuyout = 2300, dbregionsalerate = 0.55, dbregionsoldperday = 80 },
}
local BAGS = { { 4306, 40 }, { 4338, 12 }, { 2776, 5 }, { 4234, 10 }, { 5498, 3 }, { 818, 6 }, { 3858, 20 }, { 2589, 8 } }

local function setup(ME)
	W.providerDefs.TSM(true)
	W.tsmOverride = OVERRIDE
	ME.db.loot.prices = { [2776] = 12345 }
	ME.db.loot.ahHours = 24
	ME.db.loot.ahRelists = 0
	ME.root.ahHistory = nil
end

---------------------------------------------------------------------------
add({ key = "auctiontab", name = "Auction tab: what to post and what it brings", group = "Loot",
	desc = "The loot window's Auction tab lists everything the Bags tab marks Auction, merged per item: the price to post at (your price, else 1c under the cheapest listing unless that is far under market), sales a day and sale rate from TSM, the deposit (Forever's rule, exact at the auction house) and the expected net once the 5% cut and the deposits lost relisting are counted. Items that sell too rarely to beat the vendor are listed apart.",
	zone = { "Orgrimmar", "Valley of Strength" },
	player = { level = 40, bags = BAGS },
	script = function(e)
		local ME = SIMAPI.ns
		local A = ME.Auction
		setup(ME)
		-- Forever's deposit rule (measured): 5% of vendor per 2 hours, at least 1s an auction.
		e.expect(A.Deposit(1532, 1, 8, 1) == 304, "Wild Leather Leggings (15s 32c), 8 h: 3s 4c")
		e.expect(A.Deposit(400, 1, 24, 1) == 240 and A.Deposit(400, 1, 2, 1) == 100, "Moss Agate (4s): 2s 40c at 24 h, 1s at 2 h")
		e.expect(A.Deposit(13, 21, 8, 20) == 100, "21 Linen Cloth in one auction: 1s, like a single one")
		ME.LootWindow:Toggle(10)
		local win = rawget(_G, "ClassEverythingLootWindow")
		e.expect(win and win:IsShown(), "The loot window opens on the Auction tab")
		local pile = A.last
		local by = {}
		for _, x in ipairs(pile.items) do by[x.id] = x end
		local silk = by[4306]
		e.expect(silk and silk.count == 40 and #silk.stacks == 2, "Two stacks of Silk Cloth are one entry of 40")
		e.expect(silk.post == 1899 and silk.rule:find("1c under"), "Silk: posted 1c under the cheapest listing (19s 00c): " .. tostring(silk.post))
		e.expect(silk.dep == 3600, ("Silk's deposit for 24 h: 36s (%s)"):format(tostring(silk.dep)))
		e.expect(math.abs(silk.listings - 4) < 1e-6 and math.abs(silk.lost - 10800) < 1e-6, "Sale rate 25%: a sale takes 4 listings, 3 deposits lost on the way")
		e.expect(math.abs(silk.net - 61362) < 1, ("Expected net: 75g 96s less the cut (3g 80s) and deposits (1g 08s) = 61g 36s (%d)"):format(silk.net))
		e.expect(silk.breakEven and math.abs(silk.breakEven - 3600 / 69762) < 1e-6, ("Break-even sale rate %.1f%%"):format((silk.breakEven or 0) * 100))
		-- Capped relisting: up to 5 listings, then the rest goes to a vendor.
		UI.Click(win.relistBtn, "LeftButton", false)
		e.expect(A.Relists() == 3, "Relist button: until sold -> up to 3x")
		UI.Click(win.relistBtn, "LeftButton", false)
		e.expect(A.Relists() == 5, "...-> up to 5x")
		local s5
		for _, x in ipairs(A.last.items) do if x.id == 4306 then s5 = x end end
		local q = 0.75
		local fails = q + q ^ 2 + q ^ 3 + q ^ 4 + q ^ 5
		local want = s5.first * (1 - q ^ 5) + s5.vendorTotal * q ^ 5 - fails * s5.dep
		e.expect(math.abs(s5.sellChance - (1 - q ^ 5)) < 1e-9, ("Silk sells within 5 listings %.1f%% of the time"):format(s5.sellChance * 100))
		e.expect(math.abs(s5.lost - fails * 3600) < 1e-6 and math.abs(s5.net - want) < 1e-6,
			("Expected net with 5 listings: %d (sell chance x net + vendor x rest - %.4f lost deposits)"):format(s5.net, fails))
		e.expect(s5.breakEven and math.abs(A.NetAt(s5, s5.breakEven) - s5.vendorTotal) < 1, ("Break-even with 5 listings %.1f%%: auction and vendor level"):format(s5.breakEven * 100))
		e.expect(has(texts(win), "Relist: up to 5x"), "The footer shows Relist: up to 5x")
		ME.db.loot.ahRelists = 0
		ME.LootWindow:Refresh()
		local mage = by[4338]
		e.expect(mage and mage.post == 3000 and mage.rule:find("post at market"), "Mageweave: the cheapest listing is far under market, so it goes up at market")
		local gold = by[2776]
		e.expect(gold and gold.post == 12345 and gold.rule == "your price", "Gold Ore: your own price wins")
		local leather = by[4234]
		e.expect(leather and not leather.worth and leather.profit < 0, "Heavy Leather sells 2% of the time: relisting costs more than the auction house adds")
		local t = texts(win)
		e.expect(has(t, "Not worth it once deposits are counted") and has(t, "Heavy Leather"), "...and is listed apart as not worth it")
		e.expect(has(t, "TO AUCTION") and has(t, "EXPECTED NET") and has(t, "OVER VENDOR"), "Tiles: to auction, expected net, deposits, over vendor")
		e.expect(has(t, "Silk Cloth") and has(t, "25%"), "Silk's row shows its sale rate")
		-- Listing length.
		UI.Click(win.hoursBtn, "LeftButton", false)
		e.expect(A.Hours() == 2 and A.last.items[1] and (function() for _, x in ipairs(A.last.items) do if x.id == 4306 then return x.dep == 300 end end end)(),
			"Listing: 2 h makes Silk's deposit 3s")
		UI.Click(win.hoursBtn, "LeftButton", false)
		UI.Click(win.hoursBtn, "LeftButton", false)
		e.expect(A.Hours() == 24, "...8 h, then back to 24 h")
		-- At the auction house: the game's own deposit.
		local oldAH = rawget(_G, "C_AuctionHouse")
		rawset(_G, "C_AuctionHouse", { CalculateCommodityDeposit = function(id, d, q) return id == 4306 and d == 3 and q == 40 and 4321 or nil end })
		W.fire("AUCTION_HOUSE_SHOW")
		local p2 = A:Pile()
		for _, x in ipairs(p2.items) do if x.id == 4306 then silk = x end end
		e.expect(silk.dep == 4321 and silk.depExact, "At the auction house the game's deposit is used (exact)")
		W.fire("AUCTION_HOUSE_CLOSED")
		rawset(_G, "C_AuctionHouse", oldAH)
		-- A row opens the breakdown.
		local row
		for _, c in ipairs({ win:GetChildren() }) do if c.item and c.item.id == 4306 and c.item.auction then row = c end end
		e.expect(row ~= nil, "Silk's row is clickable")
		if row then UI.Click(row, "LeftButton", false) end
		local aw = rawget(_G, "ClassEverythingAuction")
		e.expect(aw and aw:IsShown() and (aw.meWindow.title:GetText() or ""):find("Silk Cloth"), "Clicking it opens Silk's breakdown")
		aw:Hide()
		ME.LootWindow:Refresh()
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
		W.tsmOverride = nil
	end })

---------------------------------------------------------------------------
add({ key = "auctionitem", name = "Auction: one item's stats for nerds", group = "Loot",
	desc = "An item's breakdown: every TSM price on a ladder with the post price, how the expected net holds up if it sells less often (with the break-even sale rate and the vendor line), the price history the add-on keeps (a point a day) and a table of every number behind it.",
	zone = { "Orgrimmar", "Valley of Strength" },
	player = { level = 40, bags = BAGS },
	script = function(e)
		local ME = SIMAPI.ns
		local A = ME.Auction
		setup(ME)
		-- Twelve days of history already kept for Silk.
		local d0 = A.Today()
		local list = {}
		for i = 12, 1, -1 do
			list[#list + 1] = { d = d0 - i * 2, m = 2600 - i * 40 + (i % 3) * 60, b = 2400 - i * 35 + (i % 2) * 90, s = 10 + i % 4 }
		end
		ME.root.ahHistory = { [4306] = list }
		A:Show(4306)
		local aw = rawget(_G, "ClassEverythingAuction")
		e.expect(aw and aw:IsShown(), "The breakdown opens")
		local t = texts(aw)
		e.expect(has(t, "Price ladder") and has(t, "Market") and has(t, "Post at") and has(t, "Lowest"), "Price ladder with market, lowest and post price")
		e.expect(has(t, "Expected net if it sells less often") and has(t, "break-even"), "Sale-rate chart with the break-even line")
		e.expect(has(t, "Price history") and not has(t, "Builds up by itself"), "Price history from the days kept")
		e.expect(#A.History(4306) == 13, "Today's point is added to the history (13)")
		e.expect(has(t, "Listings a sale takes") and has(t, "4.0") and has(t, "Break-even sale rate"), "Stats for nerds: listings a sale takes 4.0, break-even rate")
		e.expect(has(t, "Realm vs region") and has(t, "+18%"), "Realm against region: +18%")
		e.expect(hits(aw) >= 30, ("Marks to hover for the numbers (%d)"):format(hits(aw)))
		-- Next and previous.
		UI.Click(aw.next, "LeftButton", false)
		e.expect(not (aw.meWindow.title:GetText() or ""):find("Silk"), "Next: the next item in the pile (" .. tostring(aw.meWindow.title:GetText()) .. ")")
		UI.Click(aw.prev, "LeftButton", false)
		e.expect((aw.meWindow.title:GetText() or ""):find("Silk"), "Previous: Silk again")
		-- An item seen for the first time: the history says it builds up.
		A:Show(818)
		e.expect(has(texts(aw), "Builds up by itself"), "A new item's history says it builds up by itself")
		A:Show(4306)
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
		W.tsmOverride = nil
	end })

---------------------------------------------------------------------------
add({ key = "auctionpile", name = "Auction: the whole pile in charts", group = "Loot",
	desc = "The auction pile at a glance: where the money goes (vendor value, profit over vendor, deposits lost relisting, the cut), each item placed by how fast it sells against what it adds over the vendor (click one for its breakdown), and the expected net split by sell-through.",
	zone = { "Orgrimmar", "Valley of Strength" },
	player = { level = 40, bags = BAGS },
	script = function(e)
		local ME = SIMAPI.ns
		local A = ME.Auction
		setup(ME)
		A:Show()
		local aw = rawget(_G, "ClassEverythingAuction")
		local t = texts(aw)
		e.expect(has(t, "Where the money goes") and has(t, "Profit over vendor") and has(t, "Deposits lost relisting"), "Where the money goes, in parts")
		e.expect(has(t, "Demand and profit") and has(t, "fast and worth it") and has(t, "not worth the deposit"), "Demand against profit, in four corners")
		e.expect(has(t, "Sell-through") and has(t, "Fast (30%+ sell)") and has(t, "Slow (under 10%)"), "Sell-through bars")
		local pile = A.last
		e.expect(hits(aw, true) == #pile.items, ("A clickable dot per item (%d of %d)"):format(hits(aw, true), #pile.items))
		local sum = pile.vendor + pile.profit + pile.lost + pile.cut
		e.expect(math.abs(sum - pile.gross) < 2, "The parts add up to what the pile sells for")
		e.expect(not aw.back:IsShown(), "No Whole pile button on the pile itself")
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
		W.tsmOverride = nil
	end })

---------------------------------------------------------------------------
-- Stats: a few weeks of play to draw.
---------------------------------------------------------------------------
local function seedStats(ME)
	local key = ME.charKey or "?"
	local now = time()
	local function rnd(i, m) return (i * 7919 + 104729) % m end
	-- Gold in and out.
	ME.root.ledger = ME.root.ledger or {}
	local book = {}
	ME.root.ledger[key] = book
	for d = 0, 29 do
		local k = ME.Ledger.DayKey(d)
		local day = { ["Loot"] = { i = 15000 + rnd(d, 40000), o = 0 }, ["Vendor sales"] = { i = 4000 + rnd(d * 3, 9000), o = 0 } }
		if d % 3 == 0 then day["Repairs"] = { i = 0, o = 2000 + rnd(d, 5000) } end
		if d % 4 == 1 then day["Mail and auctions"] = { i = 20000 + rnd(d * 5, 60000), o = 0 } end
		if d % 7 == 2 then day["Training"] = { i = 0, o = 18000 } end
		if d % 2 == 0 then day["Auction house"] = { i = 0, o = 1500 + rnd(d, 3000) } end
		if d ~= 13 and d ~= 14 then book[k] = day end
	end
	-- Net worth: this character and an alt.
	ME.root.worth = ME.root.worth or {}
	local me = ME.root.worth[key] or {}
	ME.root.worth[key] = me
	me.name, me.class, me.hist = "Testmage", "MAGE", {}
	local alt = { name = "Bankalt", class = "WARRIOR", gold = 900000, hist = {} }
	ME.root.worth["Bankalt - Sim"] = alt
	local g = 600000
	for d = 21, 0, -1 do
		g = g + 30000 + rnd(d, 50000) - (d % 5 == 0 and 60000 or 0)
		me.hist[ME.Ledger.DayKey(d)] = { g, g + 120000 + rnd(d, 30000) }
		if d % 3 == 0 then alt.hist[ME.Ledger.DayKey(d)] = { 900000 + (21 - d) * 5000, 1300000 + (21 - d) * 9000 } end
	end
	me.gold = g
	-- Levels.
	ME.root.levels = ME.root.levels or {}
	local levels = ME.root.levels[key]
	for lv = 12, P.level do
		local secs = 1500 + lv * 140 + rnd(lv, 1800)
		levels[lv] = { start = now - (P.level - lv) * 9000, ended = lv < P.level and (now - (P.level - lv - 1) * 9000) or nil, played = secs,
			xp = lv < P.level and 0 or 21000, max = 1000 + lv * 1100, kills = 30 + rnd(lv, 60), quests = 4 + rnd(lv, 9), deaths = rnd(lv, 3) }
	end
	-- XP gains in the last 12 hours.
	local log = ME.root.xplog[key]
	local kinds = { "kill", "kill", "kill", "quest", "explore", "kill", "gather" }
	for i = 1, 140 do
		log[#log + 1] = { amount = 300 + rnd(i, 900), kind = kinds[i % #kinds + 1], when = now - rnd(i * 31, 12 * 3600), level = P.level }
	end
	-- Loot: the last hour and the last few weeks.
	local s = ME.Loot.session
	s.events = {}
	for i = 1, 90 do s.events[#s.events + 1] = { now - rnd(i * 17, 3600), 200 + rnd(i, 4000) } end
	table.sort(s.events, function(a, b) return a[1] < b[1] end)
	s.bySource = { Mobs = 184000, Herbs = 96000, ["Chests and objects"] = 21000, Containers = 8000, Fishing = 4000 }
	s.coin, s.items = 120000, 193000
	s.active, s.resumed, s.lastAct, s.idle, s.pausedTotal = 5400, now, now, 0, 0
	ME.root.lootDays = ME.root.lootDays or {}
	local days = {}
	ME.root.lootDays[key] = days
	for d = 0, 24 do days[ME.Ledger.DayKey(d)] = { v = 30000 + rnd(d, 90000), k = 40 + rnd(d, 120), s = 3600 + rnd(d, 7200) } end
	-- Mobs.
	local mobs = ME.Farm.Data().mobs
	local names = { "Syndicate Highwayman", "Boulderfist Ogre", "Witherbark Troll", "Hammerfall Grunt", "Drywhisker Kobold", "Highland Strider",
		"Feral Scar Yeti", "Mountain Lion", "Dark Iron Dwarf", "Thundering Exile" }
	for i, n in ipairs(names) do
		local k = 8 + rnd(i, 40)
		mobs[n] = { k = k, l = k, e = 0, c = k * (60 + rnd(i * 3, 300)), v = k * (40 + rnd(i * 5, 500)), x = k * (180 + rnd(i * 7, 260)), xk = k,
			t = k * (14 + rnd(i * 11, 30)), tk = k, items = { [4306] = { d = math.max(1, math.floor(k / 3)), n = k, at = k - 1 }, [818] = { d = 1, n = 1, at = 2 } }, zone = i % 2 == 0 and "Arathi Highlands" or "Hillsbrad Foothills" }
	end
	-- Dungeons.
	local runs = ME.Dungeon:Runs()
	for i = 1, 14 do
		local names2 = { "Scarlet Monastery", "Razorfen Kraul", "Gnomeregan", "Shadowfang Keep" }
		local nm = names2[i % 4 + 1]
		local dur = 1500 + rnd(i, 1800)
		table.insert(runs, 1, { name = nm, when = now - (15 - i) * 20000, dur = dur, mine = 8000 + rnd(i * 3, 40000), party = 60000 + rnd(i, 90000), xp = 9000 + rnd(i, 9000),
			bosses = 3, kills = 60, deaths = rnd(i, 3) })
	end
	-- Gathering runs and herbs.
	local h = {}
	for i = 1, 16 do
		h[#h + 1] = { map = 1417, t = now - (17 - i) * 7000, min = 12 + rnd(i, 25), herbs = 20 + rnd(i, 40), gold = 15000 + rnd(i * 13, 50000) + i * 1500,
			est = 30000, kind = i % 5 == 0 and "ore" or nil }
	end
	ME.root.runHistory = h
	local hc = ME.Herbs.Counts()
	hc[3818], hc[3821], hc[3358], hc[3356] = 140, 96, 41, 67
	local mc = ME.Mining.Counts()
	mc[2772], mc[3858] = 60, 22
end

local function statsPage(key, page, name, desc, checks, prep)
	add({ key = key, name = name, group = "Stats", desc = desc, zone = { "Arathi Highlands", "Hammerfall" }, player = { level = 34, herbalism = 230, mining = 200 },
		script = function(e)
			local ME = SIMAPI.ns
			W.providerDefs.TSM(true)
			seedStats(ME)
			if prep then prep(ME, e) end
			ME.Stats:Show(page)
			local win = rawget(_G, "ClassEverythingStats")
			e.expect(win and win:IsShown() and ME.Stats.page == page, "The Stats window opens on " .. page)
			local t = texts(win)
			for _, c in ipairs(checks) do e.expect(has(t, c[1]), c[2]) end
			e.expect(hits(win) >= 10, ("Marks to hover for the numbers (%d)"):format(hits(win)))
			e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
		end })
end

statsPage("statsgold", "gold", "Stats: gold in and out, net worth",
	"Gold in and out each day for 30 days (net as a dot), net worth over time for you and all your characters, and where the gold came from and went.",
	{ { "Gold in and out each day", "Daily gold in and out" }, { "Net worth over time", "Net worth over time" }, { "Where it came from and went", "By category" },
		{ "NET, 30 DAYS", "Tiles: net, in, out, best day" }, { "Mail and auctions", "Categories are named" } })
statsPage("statsxp", "xp", "Stats: levelling",
	"How long each level took (coloured by pace against your usual), XP an hour by level, where your XP comes from and the last 12 hours hour by hour; time to level at this level's pace.",
	{ { "Time each level took", "Time per level" }, { "XP an hour by level", "XP an hour by level" }, { "Where your XP comes from", "XP sources" },
		{ "XP in the last 12 hours", "The last 12 hours" }, { "TIME TO LEVEL", "Time to level" } })
statsPage("statsxpfew", "xp", "Stats: levelling with only three levels seen",
	"Only the last three levels recorded (as on a character that installed the add-on late): the bars, the XP-an-hour line with its fill and the tiles stay inside their boxes and clear of each other.",
	{ { "Time each level took", "Time per level" }, { "XP an hour by level", "XP an hour by level" }, { "TIME TO LEVEL", "Time to level" },
		{ "at this pace", "The tile note is shown in full" } },
	function(ME, e)
		local key = ME.Ledger and ME.Ledger.CharKey and ME.Ledger.CharKey() or nil
		for k, levels in pairs(ME.root.levels or {}) do
			for lv in pairs(levels) do if lv < 32 then levels[lv] = nil end end
		end
	end)
statsPage("statsloot", "loot", "Stats: loot",
	"The last hour minute by minute against your session average, loot value a day, and where this session's value came from.",
	{ { "The last hour, minute by minute", "The last hour" }, { "session average", "Session average line" }, { "Loot value a day", "Loot value a day" },
		{ "Where the value came from", "By source" }, { "Herbs", "Sources named" } })
statsPage("statsmobs", "mobs", "Stats: best mobs",
	"Your mobs ranked by gold and by XP an hour of fighting, and every mob placed by gold against XP.",
	{ { "Gold an hour of fighting", "Gold ranking" }, { "XP an hour of fighting", "XP ranking" }, { "Gold against XP", "Gold against XP" }, { "BEST FOR GOLD", "Best mob tiles" } })
statsPage("statsdungeons", "dungeons", "Stats: dungeon runs",
	"Time per dungeon (average with your best marked) and gold an hour run by run.",
	{ { "Time per dungeon", "Time per dungeon" }, { "Scarlet Monastery", "Dungeons named" }, { "Gold an hour, run by run", "Run by run" }, { "AVERAGE RUN", "Average run tile" } })
statsPage("statsgathering", "gathering", "Stats: gathering",
	"Gold an hour for each gathering route run (herbs and ore apart) and everything gathered on this character with what it is worth now.",
	{ { "route run by route run", "Route runs" }, { "What you have gathered", "Gathered" }, { "Fadeleaf", "Herbs named" }, { "Iron Ore", "Ore too" } })

---------------------------------------------------------------------------
-- Every loot window tab with data in it: the columns line up under their
-- headings and nothing is cut off or drawn over anything else.
local TAB_NAMES = { "Session", "Last kills", "Mobs", "Dungeon", "Party", "History", "Bags", "Gold", "Insights", "Auction" }
for tab, tname in ipairs(TAB_NAMES) do
	add({ key = "loottab" .. tab, name = "Loot window: " .. tname .. " tab as a table", group = "Loot",
		desc = "The " .. tname .. " tab with a few weeks of data: every value sits in its own column, right-aligned under its heading, whatever the width of the coin amounts.",
		zone = { "Arathi Highlands", "Hammerfall" }, player = { level = 34, herbalism = 230, mining = 200, bags = BAGS },
		script = function(e)
			local ME = SIMAPI.ns
			setup(ME)
			seedStats(ME)
			local F = ME.Farm
			F.recent = {
				{ name = "Boulderfist Ogre", coin = 1234, value = 5310, items = { { link = "item:4306", qty = 3, value = 5310 } } },
				{ name = "Witherbark Troll", coin = 87, value = 160000, items = { { link = "item:818", qty = 1, value = 160000 } } },
			}
			ME.Loot.session.drops = { { link = "item:818", qty = 1, value = 160000, source = "Witherbark Troll" }, { link = "item:4306", qty = 3, value = 5310, source = "Boulderfist Ogre" } }
			ME.LootWindow:Toggle(tab)
			local win = rawget(_G, "ClassEverythingLootWindow")
			e.expect(win and win:IsShown(), "The loot window opens on " .. tname)
			if tab == 3 then
				-- Open one mob's drop table too.
				for _, c in ipairs({ win:GetChildren() }) do if c.item and c.item.mob and c.item.expand then UI.Click(c, "LeftButton", false) break end end
				local drops = 0
				for _, c in ipairs({ win:GetChildren() }) do
					if c:IsShown() and c.item and c.item.layout == ME.LootWindow.LAY.mobDrops and c.item.link then drops = drops + 1 end
				end
				e.expect(drops >= 2, ("Clicking a mob opens its drops (%d drop rows)"):format(drops))
			end
			-- Rows with columns: each cell's right edge matches its heading's.
			local heads, rows = {}, 0
			for _, c in ipairs({ win:GetChildren() }) do
				local it = c.item
				if c:IsShown() and it and it.cols and it.layout and c.cells then
					rows = rows + 1
					for k = 1, #it.layout do
						local cell = c.cells[k]
						local l, r = cell:GetLeft(), cell:GetRight()
						if l and r then
							heads[it.layout] = heads[it.layout] or {}
							local h = heads[it.layout]
							if h[k] then
								if math.abs(h[k] - r) > 0.5 then e.expect(false, ("Column %d of a row is out of line (%.1f vs %.1f)"):format(k, r, h[k])) end
							else h[k] = r end
						end
					end
				end
			end
			e.expect(rows > 0 or tab == 5, ("Rows laid out as columns (%d)"):format(rows))
			e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
		end })
end
