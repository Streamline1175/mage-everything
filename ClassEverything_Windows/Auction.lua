-- ClassEverything: the auction pile, with the numbers behind it.
--
-- Everything the Bags tab marks Auction, merged per item, with:
--   * every price TSM knows (realm market, lowest buyout, historical,
--     region market, historical and average sale), Auctionator's and aux's
--     price and age, your own price and a fresh auction house scan;
--   * the price to post at: your price, a fresh scan, else 1c under the
--     cheapest listing while that is at least 80% of market, else market;
--   * the deposit (exact at the auction house, otherwise Forever's rule:
--     5% of the vendor price per 2 hours, at least 1s per auction) and the
--     5% cut;
--   * TSM's region sale rate and sales a day, the listings a sale takes on
--     average (1 / sale rate), the deposits lost on the way, the expected
--     net, the profit over the vendor and the sale rate it breaks even at;
--   * a price history: one point a day for each item, taken whenever the
--     pile is looked at (TSM only knows today's numbers).
-- The window draws it: the whole pile (where the money goes, demand
-- against profit, sell-through) and each item (price ladder, how the
-- profit holds up if it sells less often, price history, stats for nerds).
local ME = ClassEverything
local Auction = ME:NewModule("Auction")
local FX, Value, Charts = ME.FX, ME.Value, ME.Charts

local function db() return ME.db.loot end
local function G(name) return rawget(_G, name) end
local function money(v) return Value.Money(v, false) end

Auction.CUT = 0.05
Auction.HOURS = { 2, 8, 24 }
local DURATION = { [2] = 1, [8] = 2, [24] = 3 } -- the auction house's duration index
Auction.UNDERCUT_FLOOR = 0.8 -- post under the cheapest listing only while it is this share of market or more
Auction.FAST, Auction.SLOW = 0.3, 0.1
local HISTORY_DAYS, HISTORY_ITEMS = 90, 400

Auction.atAH = ME.atAH and true or false

function Auction.Hours()
	local h = tonumber(db().ahHours) or 24
	return DURATION[h] and h or 24
end

---------------------------------------------------------------------------
-- Deposit
---------------------------------------------------------------------------
-- Forever's rule (measured): 5% of the vendor price per 2 hours, rounded
-- down, at least 1s per auction. A stackable item goes up as one auction
-- of the whole count; anything else is one auction each.
function Auction.Deposit(vendor, count, hours, stack)
	vendor, count, hours = vendor or 0, count or 1, hours or Auction.Hours()
	local blocks = math.floor(hours / 2)
	if (stack or 1) > 1 then
		return math.max(math.floor(vendor * count * 0.05) * blocks, 100)
	end
	return count * math.max(math.floor(vendor * 0.05) * blocks, 100)
end

-- The game's own figure while the auction house is open, else nil.
local function exactDeposit(e, hours)
	local A = G("C_AuctionHouse")
	if not (Auction.atAH and A) then return nil end
	local d = DURATION[hours]
	if (e.stack or 1) > 1 and A.CalculateCommodityDeposit then
		local v = ME.Plain((ME.Try(A.CalculateCommodityDeposit, e.id, d, e.count)))
		if type(v) == "number" then return v end
	end
	local IL = G("ItemLocation")
	local s = e.stacks[1]
	if A.CalculateItemDeposit and IL and IL.CreateFromBagAndSlot and s then
		local loc = ME.Try(IL.CreateFromBagAndSlot, IL, s.bag, s.slot)
		local v = loc and ME.Plain((ME.Try(A.CalculateItemDeposit, loc, d, 1)))
		if type(v) == "number" then return v * ((e.stack or 1) > 1 and 1 or e.count) end
	end
	return nil
end

---------------------------------------------------------------------------
-- Price history (one point a day per item)
---------------------------------------------------------------------------
local function today() return math.floor((ME.Plain(time()) or 0) / 86400) end
Auction.Today = today

local function history()
	ME.root.ahHistory = ME.root.ahHistory or {}
	return ME.root.ahHistory
end

local function record(e)
	if not (e.p.market or e.p.minb or e.post) then return end
	local h = history()
	local list = h[e.id] or {}
	h[e.id] = list
	local d = today()
	local last = list[#list]
	local point = { d = d, m = e.p.market, b = e.p.minb, s = e.perDay, r = e.rate and math.floor(e.rate * 1000 + 0.5) / 1000 or nil }
	if last and last.d == d then list[#list] = point else list[#list + 1] = point end
	while #list > HISTORY_DAYS do table.remove(list, 1) end
end

-- Forget the items not seen for the longest once there are too many.
local function trimHistory()
	local h = history()
	local ids = {}
	for id, list in pairs(h) do ids[#ids + 1] = { id, list[#list] and list[#list].d or 0 } end
	if #ids <= HISTORY_ITEMS then return end
	table.sort(ids, function(a, b) return a[2] < b[2] end)
	for i = 1, #ids - HISTORY_ITEMS do h[ids[i][1]] = nil end
end

function Auction.History(id) return history()[id] or {} end

---------------------------------------------------------------------------
-- One item's numbers
---------------------------------------------------------------------------
local SOURCES = {
	{ "market", "dbmarket" }, { "minb", "dbminbuyout" }, { "hist", "dbhistorical" }, { "recent", "dbrecent" },
	{ "regMarket", "dbregionmarketavg" }, { "regHist", "dbregionhistorical" }, { "regSale", "dbregionsaleavg" },
}

local function prices(link, id)
	local p = {}
	for _, s in ipairs(SOURCES) do
		local v, similar = Value.TSM(link, s[2])
		p[s[1]] = v
		if v and similar then p.similar = true end
	end
	local r = Value.TSM(link, "dbregionsalerate*1000")
	if r then p.rate = math.min(1, math.max(0, r / 1000)) end
	local d = Value.TSM(link, "dbregionsoldperday*100")
	if d then p.perDay = d / 100 end
	local a = G("Auctionator")
	local v1 = type(a) == "table" and type(a.API) == "table" and a.API.v1
	if type(v1) == "table" then
		if v1.GetAuctionPriceByItemLink then p.auc = ME.Plain((ME.Try(v1.GetAuctionPriceByItemLink, "ClassEverything", link))) end
		if v1.GetAuctionAgeByItemLink then p.aucAge = ME.Plain((ME.Try(v1.GetAuctionAgeByItemLink, "ClassEverything", link))) end
	end
	if ME.Providers and ME.Providers.AuxPrice then p.aux, p.auxAge = ME.Providers:AuxPrice(link) end
	p.mine = db().prices and db().prices[id]
	if ME.HerbPrices then p.scan, p.scanLow = ME.HerbPrices:Worth(id) end
	return p
end

-- The price to post at, and why.
local function postPrice(p)
	if p.mine then return p.mine, "your price" end
	if p.scan and p.scanLow then
		return p.scan, ("your scan's cheapest listing is %d%% under market: post at market"):format((1 - p.scanLow / p.scan) * 100 + 0.5)
	end
	if p.scan then return p.scan, "a fresh auction house scan" end
	if p.market and p.minb then
		if p.minb >= p.market * Auction.UNDERCUT_FLOOR then
			return math.max(1, p.minb - 1), "1c under the cheapest listing"
		end
		return p.market, ("the cheapest listing is %d%% under market: post at market"):format((1 - p.minb / p.market) * 100 + 0.5)
	end
	if p.market then return p.market, "TSM market value" end
	if p.minb then return math.max(1, p.minb - 1), "1c under the cheapest listing" end
	if p.auc then return p.auc, "Auctionator's price" end
	if p.aux then return p.aux, "aux's price" end
	return nil
end

-- Fills in an entry's money: post, gross, cut, deposit, expected listings,
-- deposits lost, net, profit over vendor, break-even sale rate.
function Auction.Work(e, hours)
	hours = hours or Auction.Hours()
	local p = e.p
	e.rate, e.perDay = p.rate, p.perDay
	e.post, e.rule = postPrice(p)
	e.post = e.post or 0
	e.gross = e.post * e.count
	e.cut = e.gross * Auction.CUT
	e.deps = {}
	for _, h in ipairs(Auction.HOURS) do e.deps[h] = Auction.Deposit(e.vendor, e.count, h, e.stack) end
	local exact = exactDeposit(e, hours)
	e.dep, e.depExact = exact or e.deps[hours], exact ~= nil
	e.first = e.gross - e.cut -- the deposit comes back on a sale
	e.vendorTotal = e.vendor * e.count
	local r = e.rate and math.max(0.01, e.rate) or nil
	e.listings = r and 1 / r or 1
	e.relists = Auction.Relists()
	local net, chance, lost = Auction.Expect(e, r)
	e.net, e.sellChance, e.lost = net, chance, lost
	e.profit = e.net - e.vendorTotal
	e.breakEven = Auction.BreakEven(e)
	e.worth = e.profit > 0
	return e
end

-- Relisting: up to this many listings, then what is left goes to a vendor
-- (0: until it sells).
Auction.RELISTS = { 3, 5, 10, 0 }
function Auction.Relists()
	local n = tonumber(db().ahRelists)
	if n == nil then return 5 end
	return n
end

-- Expected net for a stack at sale rate r, listing up to K times and
-- vending it if it never sells: the chance it sells within K listings,
-- and the deposits lost on the listings that do not sell. With no sale
-- rate known the first listing is taken to sell.
--   failed listings expected = (1 - r) + (1 - r)^2 + ... + (1 - r)^K
function Auction.Expect(e, r, K)
	K = K or e.relists or Auction.Relists()
	if not r then return e.first, 1, 0 end
	r = math.max(0.01, math.min(1, r))
	local q = 1 - r
	if K <= 0 then
		-- Until it sells: (1 / r - 1) failed listings on average.
		return e.first - (1 / r - 1) * e.dep, 1, (1 / r - 1) * e.dep
	end
	local fails, qk = 0, 1
	for _ = 1, K do qk = qk * q fails = fails + qk end
	local chance = 1 - qk
	local lost = fails * e.dep
	return e.first * chance + e.vendorTotal * qk - lost, chance, lost
end

-- Net per stack at a given sale rate (for the sensitivity chart).
function Auction.NetAt(e, rate)
	return (Auction.Expect(e, math.max(0.01, rate)))
end

-- The sale rate where auctioning and vending come out level (nil when the
-- auction house never beats the vendor, even if every listing sells).
function Auction.BreakEven(e)
	if Auction.NetAt(e, 1) <= e.vendorTotal then return nil end
	if Auction.NetAt(e, 0.01) >= e.vendorTotal then return 0.01 end
	local lo, hi = 0.01, 1
	for _ = 1, 40 do
		local mid = (lo + hi) / 2
		if Auction.NetAt(e, mid) >= e.vendorTotal then hi = mid else lo = mid end
	end
	return hi
end

---------------------------------------------------------------------------
-- The pile
---------------------------------------------------------------------------
-- { items = { entry, ... } (by expected net), unknown = { ... } (no price),
--   gross, cut, dep, lost, net, vendor, profit, count, hours }
function Auction:Pile()
	local hours = Auction.Hours()
	local by, unknown, order = {}, {}, {}
	for _, it in ipairs(ME.Bags:Scan()) do
		if it.verdict == "Auction" or it.verdict == "No price" then
			local key = it.id
			local e = by[key]
			if not e then
				e = { id = it.id, link = it.link, name = it.info.name, icon = it.info.icon, quality = it.info.quality,
					vendor = it.vendor or 0, stack = it.info.stack or 1, count = 0, stacks = {}, why = it.why, verdict = it.verdict }
				by[key] = e
				order[#order + 1] = e
			end
			e.count = e.count + it.count
			e.stacks[#e.stacks + 1] = { bag = it.bag, slot = it.slot, count = it.count }
		end
	end
	local pile = { items = {}, unknown = unknown, gross = 0, cut = 0, dep = 0, lost = 0, net = 0, vendor = 0, profit = 0, count = 0, hours = hours }
	for _, e in ipairs(order) do
		if e.verdict == "No price" then
			unknown[#unknown + 1] = e
		else
			e.p = prices(e.link, e.id)
			Auction.Work(e, hours)
			record(e)
			local items = pile.items
			items[#items + 1] = e
			pile.gross, pile.cut, pile.dep, pile.lost = pile.gross + e.gross, pile.cut + e.cut * (e.sellChance or 1), pile.dep + e.dep, pile.lost + e.lost
			pile.net, pile.vendor, pile.profit, pile.count = pile.net + e.net, pile.vendor + e.vendorTotal, pile.profit + e.profit, pile.count + e.count
		end
	end
	trimHistory()
	table.sort(pile.items, function(a, b) return a.net > b.net end)
	table.sort(unknown, function(a, b) return a.vendor * a.count > b.vendor * b.count end)
	Auction.last = pile
	return pile
end

-- Colour for a sale rate: green fast, gold steady, red slow, grey unknown.
function Auction.RateColor(rate)
	if not rate then return 0.6, 0.62, 0.68 end
	if rate >= Auction.FAST then return 0.42, 0.88, 0.58 end
	if rate >= Auction.SLOW then return 0.95, 0.78, 0.36 end
	return 1, 0.45, 0.4
end

local function pct(v) return v and ("%d%%"):format(v * 100 + 0.5) or "-" end
local function perDayText(v)
	if not v then return "-" end
	return v >= 10 and ("%d"):format(v + 0.5) or ("%.1f"):format(v)
end
Auction.Pct, Auction.PerDayText = pct, perDayText

-- Tooltip lines for an entry (rows, scatter dots).
function Auction.Tip(e)
	return function(tt)
		if e.link then pcall(tt.SetHyperlink, tt, e.link) else tt:AddLine(e.name or "?") end
		tt:AddLine(" ")
		tt:AddDoubleLine("Post at", money(e.post) .. " each", 1, 1, 1, 1, 0.82, 0)
		tt:AddDoubleLine("Sale rate / sold a day", ("%s / %s"):format(pct(e.rate), perDayText(e.perDay)), 1, 1, 1, Auction.RateColor(e.rate))
		tt:AddDoubleLine(("Deposit (%d h)"):format(Auction.Hours()), money(e.dep), 1, 1, 1, 1, 1, 1)
		tt:AddDoubleLine("Expected net", money(e.net), 1, 1, 1, 1, 0.82, 0)
		tt:AddDoubleLine("Over vendor", money(e.profit), 1, 1, 1, e.profit >= 0 and 0.42 or 1, e.profit >= 0 and 0.88 or 0.45, e.profit >= 0 and 0.58 or 0.4)
		tt:AddLine("Click for the full breakdown.", 0.6, 0.6, 0.6)
	end
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local W, H = 640, 600
local win, canvas
local view = { item = nil } -- nil: the whole pile; else an item ID

local function heading(text, x, y)
	canvas:Text(x, y, text, 11, FX.UI.gold[1], FX.UI.gold[2], FX.UI.gold[3])
end

local function drawPile(pile)
	local x0, w = 14, W - 28
	for i, t in ipairs(win.tiles) do t:Show() end
	local tiles = win.tiles
	tiles[1].label:SetText("TO AUCTION")
	tiles[1]:Set(money(pile.gross), ("%d items"):format(pile.count), unpack(FX.UI.gold))
	tiles[2].label:SetText("EXPECTED NET")
	tiles[2]:Set(money(pile.net), "after costs", 0.55, 0.75, 1)
	tiles[3].label:SetText(("DEPOSITS (%d H)"):format(pile.hours))
	tiles[3]:Set(money(pile.dep), "back on a sale", 0.7, 0.6, 1)
	local good = pile.profit >= 0
	tiles[4].label:SetText("OVER VENDOR")
	tiles[4]:Set((good and "+" or "") .. money(pile.profit), nil,
		good and FX.UI.good[1] or FX.UI.bad[1], good and FX.UI.good[2] or FX.UI.bad[2], good and FX.UI.good[3] or FX.UI.bad[3])
	if #pile.items == 0 then
		canvas:Text(W / 2, 200, "Nothing in your bags is worth auctioning right now.", 12, nil, nil, nil, "CENTER")
		canvas:Text(W / 2, 220, #Value:Sources() == 0 and "Install TradeSkillMaster for auction prices." or "Items the Bags tab marks Auction show here.", 10, nil, nil, nil, "CENTER")
		return
	end
	-- Where the money goes.
	local y = Charts.Stack(canvas, x0, 128, w, 22, {
		{ "Vendor value", pile.vendor, 0.55, 0.57, 0.62, tip = { "Vendor value", "What a vendor pays for the same items.", { "Amount", money(pile.vendor) } } },
		{ "Profit over vendor", math.max(0, pile.profit), 0.42, 0.88, 0.58, tip = { "Profit over vendor", "What the auction house adds, expected.", { "Amount", money(pile.profit) } } },
		{ "Deposits lost relisting", pile.lost, 1, 0.62, 0.25, tip = { "Deposits lost relisting", "Each listing that does not sell keeps its deposit. On average a sale takes 1 / sale rate listings; you relist up to the number on the Relist button, then sell the rest to a vendor.", { "Amount", money(pile.lost) } } },
		{ "Auction house cut", pile.cut, 1, 0.45, 0.4, tip = { "Auction house cut", "5% of every sale, times the chance it sells.", { "Amount", money(pile.cut) } } },
	}, { title = "Where the money goes (expected)", fmt = Charts.ShortMoney })
	-- Demand against profit.
	local pts = {}
	local maxDay = 1
	for _, e in ipairs(pile.items) do
		local r, g, b = Auction.RateColor(e.rate)
		pts[#pts + 1] = { math.max(0.1, e.perDay or 0.1), e.profit, r, g, b, icon = e.icon, tip = Auction.Tip(e), onClick = function() Auction:Show(e.id) end }
		maxDay = math.max(maxDay, e.perDay or 0)
	end
	y = Charts.Scatter(canvas, x0, y + 26, w, 170, pts, { title = "Demand and profit: each item in the pile",
		logX = true, xmin = 0.1, xmax = math.max(100, maxDay), fmt = Charts.ShortMoney, xfmt = function(v) return v >= 1 and ("%d/day"):format(v) or ("%.1f"):format(v) end,
		xlabel = "sold a day on an average auction house (TSM)", ylabel = "profit over vendor",
		quadrants = { "slow, worth it", "fast and worth it", "not worth the deposit", "fast, little in it" }, xsplit = 5, ysplit = 0 })
	-- Sell-through.
	local groups = { { "Fast (30%+ sell)", 0, 0, Auction.RateColor(0.5) }, { "Steady (10-30%)", 0, 0, Auction.RateColor(0.2) },
		{ "Slow (under 10%)", 0, 0, Auction.RateColor(0.01) }, { "Sale rate unknown", 0, 0, Auction.RateColor(nil) } }
	for _, e in ipairs(pile.items) do
		local gi = not e.rate and 4 or (e.rate >= Auction.FAST and 1 or (e.rate >= Auction.SLOW and 2 or 3))
		groups[gi][2], groups[gi][3] = groups[gi][2] + math.max(0, e.net), groups[gi][3] + 1
	end
	local rows = {}
	for _, gr in ipairs(groups) do
		rows[#rows + 1] = { label = gr[1], value = gr[2], text = ("%s  |cff888888%d item%s|r"):format(money(gr[2]), gr[3], gr[3] == 1 and "" or "s"),
			r = gr[4], g = gr[5], b = gr[6], tip = { gr[1], { "Expected net", money(gr[2]) }, { "Items", tostring(gr[3]) } } }
	end
	Charts.HBars(canvas, x0, y + 24, w, 17, rows, { title = "Sell-through: expected net by how often it sells", labelWidth = 130, textWidth = 140 })
end

local function nerdRows(x, y, w, rows)
	for i, r in ipairs(rows) do
		local ry = y + (i - 1) * 13
		canvas:Text(x, ry, r[1], 10)
		canvas:Text(x + w, ry, r[2] or "-", 10, r[3] or FX.UI.text[1], r[4] or FX.UI.text[2], r[5] or FX.UI.text[3], "RIGHT")
		if r.tip then canvas:Hit(x, ry - 1, w, 13, r.tip) end
	end
	return y + #rows * 13
end

local function drawItem(e)
	for _, t in ipairs(win.tiles) do t:Hide() end
	local x0, w = 14, W - 28
	local p = e.p
	canvas:Icon(x0, 48, 28, e.icon or 134400)
	canvas:Text(x0 + 36, 48, ("%s%s"):format(e.count > 1 and (e.count .. "x ") or "", e.link or e.name or "?"), 13, FX.UI.text[1], FX.UI.text[2], FX.UI.text[3], "LEFT", w - 40)
	local rr, rg, rb = Auction.RateColor(e.rate)
	canvas:Text(x0 + 36, 66, ("Post at %s each: %s.%s"):format(money(e.post), e.rule or "no price", p.similar and " Prices are the plain item's (TSM has not seen this variant)." or ""),
		10, nil, nil, nil, "LEFT", w - 40)
	canvas:Hit(x0, 46, 32, 32, Auction.Tip(e))
	-- Price ladder.
	local G1, B1 = FX.UI.gold, { 0.55, 0.75, 1 }
	Charts.Ladder(canvas, x0 + 10, 108, w - 20, 124, {
		{ "Vendor", e.vendor > 0 and e.vendor or nil, 0.6, 0.62, 0.68 },
		{ "Lowest", p.minb, B1[1], B1[2], B1[3] },
		{ "Market", p.market, 1, 1, 1 },
		{ "Historical", p.hist, 0.75, 0.75, 0.8 },
		{ "Region", p.regMarket, 0.7, 0.6, 1 },
		{ "Region sold", p.regSale, 0.42, 0.88, 0.58 },
		{ "Post at", e.post > 0 and e.post or nil, G1[1], G1[2], G1[3], strong = true },
	}, { title = "Price ladder (one item)", fmt = Charts.ShortMoney })
	-- If it sells less often.
	local pts = {}
	for i = 1, 20 do
		local r = i * 0.05
		pts[#pts + 1] = { r, Auction.NetAt(e, r) }
	end
	local floor = math.max(Auction.NetAt(e, 0.05), -math.max(e.first, e.vendorTotal, 1))
	local v = {}
	if e.rate then v[#v + 1] = { math.max(0.05, e.rate), G1[1], G1[2], G1[3], "now " .. pct(e.rate) } end
	if e.breakEven and e.breakEven >= 0.05 and e.breakEven <= 1 then v[#v + 1] = { e.breakEven, 1, 0.45, 0.4, "break-even " .. pct(e.breakEven), row = #v } end
	local half = (w - 20) / 2
	Charts.Line(canvas, x0, 256, half, 96, { { points = pts, r = 0.55, g = 0.75, b = 1, fill = true } }, {
		title = "Expected net if it sells less often", xmin = 0.05, xmax = 1, ymin = math.min(0, floor), fmt = Charts.ShortMoney,
		xticks = { 0.05, 0.25, 0.5, 0.75, 1 }, xfmt = function(x) return ("%d%%"):format(x * 100 + 0.5) end,
		hlines = { { e.vendorTotal, 0.6, 0.62, 0.68, "vendor " .. Charts.ShortMoney(e.vendorTotal) } }, vlines = v,
		tips = function(i, pt) return { ("Sale rate %d%%"):format(pt[1] * 100 + 0.5), { "Listings a sale takes", ("%.1f"):format(1 / pt[1]) }, { "Expected net", money(pt[2]) }, { "Vendor", money(e.vendorTotal) } } end })
	-- Price history.
	local hist = Auction.History(e.id)
	local now = today()
	local m, b = {}, {}
	for _, pt in ipairs(hist) do
		if pt.m then m[#m + 1] = { pt.d - now, pt.m } end
		if pt.b then b[#b + 1] = { pt.d - now, pt.b } end
	end
	local span = hist[1] and math.max(7, now - hist[1].d) or 7
	Charts.Line(canvas, x0 + half + 20, 256, half, 96, (#m + #b) > 2 and {
		{ points = m, r = 1, g = 1, b = 1, label = "market", dots = true },
		{ points = b, r = B1[1], g = B1[2], b = B1[3], label = "lowest", dots = true },
	} or {}, { title = "Price history (a point a day)", xmin = -span, xmax = 0, fmt = Charts.ShortMoney,
		xticks = { -span, -math.floor(span / 2), 0 }, xfmt = function(d) return d == 0 and "today" or ("%dd"):format(d) end,
		empty = "Builds up by itself: one point a day whenever you look at this item.",
		tips = function(i, pt) return { pt[1] == 0 and "Today" or ("%d days ago"):format(-pt[1]), { "Market", money(pt[2]) } } end })
	-- Stats for nerds.
	local y = 392
	heading("Prices", x0, y)
	heading("Selling this stack", x0 + half + 20, y)
	local function age(a) return a and a > 0 and (" |cff888888%d day%s old|r"):format(a, a == 1 and "" or "s") or "" end
	local function vs(a, bb) if not (a and bb and bb > 0) then return "-" end local d = a / bb - 1 return ("%s%d%%"):format(d >= 0 and "+" or "", d * 100 + (d >= 0 and 0.5 or -0.5)) end
	nerdRows(x0, y + 18, half, {
		{ "Realm market value", p.market and money(p.market), tip = { "dbmarket", "TSM's market value on your realm: a weighted average of recent listings." } },
		{ "Lowest buyout", p.minb and money(p.minb), tip = { "dbminbuyout", "The cheapest listing in TSM's last scan." } },
		{ "Realm historical", p.hist and money(p.hist), tip = { "dbhistorical", "TSM's market value over the last 60 days." } },
		{ "Region market average", p.regMarket and money(p.regMarket), tip = { "dbregionmarketavg", "The average of the market values across the region's realms." } },
		{ "Region historical", p.regHist and money(p.regHist) },
		{ "Region average sale", p.regSale and money(p.regSale), tip = { "dbregionsaleavg", "What it actually sold for, on average, across the region." } },
		{ "Auctionator", p.auc and (money(p.auc) .. age(p.aucAge)) },
		{ "auxForever", p.aux and (money(p.aux) .. age(p.auxAge)) },
		{ "Your price / fresh scan", (p.mine and money(p.mine)) or (p.scan and money(p.scanLow or p.scan)) },
		{ "Cheapest vs market", vs(p.minb, p.market), tip = { "Undercut gap", "How far the cheapest listing sits from market value. Far below: someone is dumping; hold or post at market." } },
		{ "Market vs historical", vs(p.market, p.hist), tip = { "Trend", "Above historical: the price is up on the last 60 days." } },
		{ "Realm vs region", vs(p.market, p.regMarket), tip = { "Your realm against the region", "Well above: your realm pays more than most." } },
	})
	local good = e.profit >= 0
	nerdRows(x0 + half + 20, y + 18, half, {
		{ "Sale rate (region)", pct(e.rate), rr, rg, rb, tip = { "dbregionsalerate", "The share of listings that sell, across the region." } },
		{ "Sold a day (average AH)", perDayText(e.perDay), tip = { "dbregionsoldperday", "How many an average auction house in your region sells a day. Yours may sell more or fewer." } },
		{ "Deposit 2 h / 8 h / 24 h", ("%s / %s / %s"):format(Charts.ShortMoney(e.deps[2]), Charts.ShortMoney(e.deps[8]), Charts.ShortMoney(e.deps[24])),
			tip = { "Deposit", "5% of the vendor price per 2 hours, at least 1s an auction (measured on Forever). It comes back when the auction sells." } },
		{ ("Deposit now (%d h)"):format(Auction.Hours()), money(e.dep) .. (e.depExact and " |cff888888exact|r" or "") },
		{ "Auction house cut (5%)", money(e.cut) },
		{ "Net if it sells first time", money(e.first) },
		{ "Listings a sale takes", e.rate and ("%.1f"):format(e.listings) or "-", tip = { "Expected listings", "On average 1 / sale rate: at 25% a sale takes 4 listings." } },
		{ e.relists > 0 and ("Sells within %d listings"):format(e.relists) or "Sells (relisting until it does)", pct(e.sellChance),
			tip = { "Chance it sells", "1 - (1 - sale rate) ^ listings. What does not sell by then goes to a vendor (the Relist button sets how many listings)." } },
		{ "Deposits lost on the way", money(e.lost) },
		{ "Expected net", money(e.net), FX.UI.gold[1], FX.UI.gold[2], FX.UI.gold[3] },
		{ "Over vendor", (good and "+" or "") .. money(e.profit), good and FX.UI.good[1] or FX.UI.bad[1], good and FX.UI.good[2] or FX.UI.bad[2], good and FX.UI.good[3] or FX.UI.bad[3] },
		{ "Break-even sale rate", e.breakEven and pct(e.breakEven) or "never beats vendor", tip = { "Break-even sale rate", "Below this share of listings selling, the deposits lost cost more than the auction house adds over the vendor." } },
	})
end

local function current()
	local pile = Auction:Pile()
	if view.item then
		for i, e in ipairs(pile.items) do if e.id == view.item then return pile, e, i end end
		view.item = nil
	end
	return pile
end

function Auction:Refresh()
	if not win or not win:IsShown() then return end
	canvas:Reset()
	local pile, e, idx = current()
	win.hours.text:SetText(("Listing: %d h"):format(pile.hours))
	local k = Auction.Relists()
	win.relist.text:SetText(k > 0 and ("Relist: up to %dx"):format(k) or "Relist: until sold")
	win.back:SetShown(e ~= nil)
	win.prev:SetShown(e ~= nil)
	win.next:SetShown(e ~= nil)
	if e then
		win.w.title:SetText("Auction: " .. (e.name or "item"))
		win.w.subtitle:SetText(("Item %d of %d in the auction pile"):format(idx, #pile.items))
		win.prev:SetEnabled(idx > 1)
		win.next:SetEnabled(idx < #pile.items)
		drawItem(e)
	else
		win.w.title:SetText("Auction pile")
		win.w.subtitle:SetText(("%d item%s to auction%s"):format(#pile.items, #pile.items == 1 and "" or "s",
			Auction.atAH and " - at the auction house: exact deposits" or ""))
		drawPile(pile)
	end
end

local function build()
	win = CreateFrame("Frame", "ClassEverythingAuction", UIParent)
	win:SetSize(W, H)
	win:SetFrameStrata("HIGH")
	win:SetClampedToScreen(true)
	ME:MakeMovable(win, "auction", "Auction", "CENTER", 120, 0)
	if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingAuction") end
	win.w = FX.Window(win, { title = "Auction pile", subtitle = true, icon = "Interface\\Icons\\INV_Misc_Coin_17", header = 40, accent = { 0.95, 0.78, 0.36 } })
	canvas = Charts.Canvas(win)
	canvas.frame:SetAllPoints()
	win.tiles = {}
	local tw = math.floor((W - 28 - 3 * 8) / 4)
	for i = 1, 4 do
		local t = FX.Tile(win, tw, 50, "")
		t:SetPoint("TOPLEFT", 14 + (i - 1) * (tw + 8), -48)
		win.tiles[i] = t
	end
	local foot = win:CreateTexture(nil, "BORDER")
	foot:SetPoint("BOTTOMLEFT", 0, 36)
	foot:SetPoint("BOTTOMRIGHT", 0, 36)
	foot:SetHeight(1)
	foot:SetColorTexture(1, 1, 1, 0.06)
	local function button(text, width, onClick)
		local b = FX.Button(win, text, width, 22)
		b:SetSelected(false)
		b:SetScript("OnClick", onClick)
		return b
	end
	win.hours = button("", 110, function()
		local h = Auction.Hours()
		db().ahHours = h == 24 and 2 or (h == 2 and 8 or 24)
		Auction:Refresh()
		if ME.LootWindow then ME.LootWindow:Refresh() end
	end)
	win.hours:SetPoint("BOTTOMRIGHT", -10, 7)
	win.relist = button("", 120, function()
		local cur, R = Auction.Relists(), Auction.RELISTS
		local nxt = R[1]
		for i, n in ipairs(R) do if n == cur then nxt = R[i % #R + 1] end end
		db().ahRelists = nxt
		Auction:Refresh()
		if ME.LootWindow then ME.LootWindow:Refresh() end
	end)
	win.relist:SetPoint("RIGHT", win.hours, "LEFT", -6, 0)
	win.back = button("Whole pile", 100, function() view.item = nil Auction:Refresh() end)
	win.back:SetPoint("BOTTOMLEFT", 10, 7)
	local function step(d)
		local pile, _, idx = current()
		local e = idx and pile.items[idx + d]
		if e then view.item = e.id Auction:Refresh() end
	end
	win.prev = button("< Previous", 90, function() step(-1) end)
	win.prev:SetPoint("LEFT", win.back, "RIGHT", 6, 0)
	win.next = button("Next >", 90, function() step(1) end)
	win.next:SetPoint("LEFT", win.prev, "RIGHT", 6, 0)
	win:HookScript("OnShow", function() Auction:Refresh() end)
	win:Hide()
end

-- Opens the window on the whole pile, or on one item (an item ID).
function Auction:Show(id)
	if not win then build() end
	view.item = id
	if win:IsShown() then self:Refresh() FX.Front(win) else win:Show() end
end

function Auction:Toggle()
	if win and win:IsShown() then win:Hide() else self:Show() end
end

function Auction:Shown() return win ~= nil and win:IsShown() end

function Auction:OnLogin()
	ME:On("AUCTION_HOUSE_SHOW", function() Auction.atAH = true Auction:Refresh() end)
	ME:On("AUCTION_HOUSE_CLOSED", function() Auction.atAH = false Auction:Refresh() end)
	ME:Listen("BAGS_CHANGED", function() if Auction:Shown() then Auction:Refresh() end end)
	ME:Listen("FARM_UPDATED", function() if Auction:Shown() then Auction:Refresh() end end)
end
