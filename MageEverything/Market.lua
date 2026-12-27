-- MageEverything: herb prices and ore prices, two price tables.
--
-- /mage prices opens both (herbs left, ore right); /mage prices herbs or
-- /mage prices ore opens one. Each is a table of everything that kind of
-- gathering gives (herbs and their scarce finds; ore, bars, stones and
-- gems) with:
--   Price each   the lowest price on your last auction scan while it is
--                fresh (HerbPrices.lua), else TSM, else Auctionator, else
--                the vendor price
--   vs usual     that price against TSM's historical price (up: a good
--                day to sell; down: maybe hold)
--   Sold/day     how many an average auction house in your region sells a
--                day (TSM)
--   On AH        how many were up at your last scan
--   Stack        a full stack at that price
--   Bags         how many you carry
--   As of        where the price is from and how old it is
-- Click a column to sort; hover a row for every source's price, what you
-- get after the auction cut and what a pick brings. The window's subtitle
-- says what the prices are as of. With the auction house open, Scan now
-- reads live prices (one search for all of them).
local _, ME = ...
local Market = ME:NewModule("Market")
local FX = ME.FX

local function G(name) return rawget(_G, name) end
local W, ROW_H, VISIBLE = 640, 22, 14
local LIST_Y = -150
local KINDS = {
	herb = { title = "Herb prices", frame = "MageEverythingMarketHerb", key = "marketherb", icon = "Interface\\Icons\\INV_Misc_Flower_02", accent = { 0.35, 0.8, 0.45 },
		other = "ore", otherLabel = "Ore prices", x = -330 },
	ore = { title = "Ore prices", frame = "MageEverythingMarketOre", key = "marketore", icon = "Interface\\Icons\\INV_Ore_Copper_01", accent = { 0.95, 0.6, 0.3 },
		other = "herb", otherLabel = "Herb prices", x = 330 },
}
-- Columns: key, label, left x (name) or right edge, width.
local COLS = {
	{ key = "name", label = "Item", x = 26, w = 150 },
	{ key = "price", label = "Price each", right = 266, w = 84 },
	{ key = "change", label = "vs usual", right = 324, w = 54 },
	{ key = "perDay", label = "Sold/day", right = 382, w = 54 },
	{ key = "up", label = "On AH", right = 438, w = 52 },
	{ key = "stack", label = "Stack", right = 518, w = 76 },
	{ key = "have", label = "Bags", right = 558, w = 36 },
	{ key = "age", label = "As of", right = 620, w = 58 },
}

local panels = {} -- kind -> { frame, rows, list, offset }

local function state(kind)
	ME.db.market = ME.db.market or {}
	local s = ME.db.market[kind]
	if not s then
		s = { sort = "price", desc = true, mine = false }
		ME.db.market[kind] = s
	end
	return s
end

-- "12g 40s", "3s 05c", "40c", with the letters in coin colours.
local function coins(c)
	if not c then return "-" end
	c = math.floor(c + 0.5)
	local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
	local GL, SL, CL = "|cffffd100g|r", "|cffc7c7cfs|r", "|cffeda55fc|r"
	if g >= 100 then return ("%d%s"):format(g, GL) end
	if g > 0 then return ("%d%s %02d%s"):format(g, GL, s, SL) end
	if s > 0 then return ("%d%s %02d%s"):format(s, SL, k, CL) end
	return ("%d%s"):format(k, CL)
end
Market.Coins = coins

local function shortAge(sec)
	if not sec then return "-" end
	if sec < 90 then return "now" end
	if sec < 3600 then return ("%d min"):format(sec / 60 + 0.5) end
	if sec < 86400 then return ("%.0f h"):format(sec / 3600) end
	return ("%d d"):format(sec / 86400 + 0.5)
end

local function bagCount(id)
	local C = G("C_Item")
	local f = (C and C.GetItemCount) or G("GetItemCount")
	return f and ME.Plain((ME.Try(f, id))) or 0
end

---------------------------------------------------------------------------
-- What each panel lists
---------------------------------------------------------------------------
-- { { title, ids }, ... }
function Market.Sections(kind)
	if kind == "ore" then
		local ores, bars, extras, seen = {}, {}, {}, {}
		for _, o in ipairs(ME.Mining.Ores()) do ores[#ores + 1] = o[1] seen[o[1]] = true end
		for _, r in ipairs(ME.Smelt and ME.Smelt.RECIPES or {}) do
			if not seen[r[3]] then bars[#bars + 1] = r[3] seen[r[3]] = true end
		end
		for _, id in ipairs(ME.Mining.ItemIDs()) do
			if not seen[id] then extras[#extras + 1] = id seen[id] = true end
		end
		return { { "Ore", ores }, { "Bars", bars }, { "Stones and gems", extras } }
	end
	local nodes, extras = {}, {}
	for _, id in ipairs(ME.Herbs.ItemIDs()) do
		if ME.Gather.KindOf(id) == "herb" then nodes[#nodes + 1] = id else extras[#extras + 1] = id end
	end
	return { { "Herbs", nodes }, { "Scarce finds and endgame herbs", extras } }
end

-- Everything known about one item's price.
function Market.Entry(id)
	local V = ME.Value
	local info = V:Info(id)
	local name, req, icon, r, g, b = ME.Gather.NodeInfo(id)
	if not name then
		local C = G("C_Item")
		name = info and info.name or (C and C.GetItemNameByID and ME.Plain((ME.Try(C.GetItemNameByID, id))))
		if type(name) ~= "string" or name == "" then name = "item " .. id end
		req = nil
	end
	icon = (info and info.icon) or icon or ME.Gather.ItemIcon(id)
	local e = { id = id, name = name, req = req, icon = icon, r = r, g = g, b = b, kind = ME.Gather.KindOf(id) }
	local scanMin, scanQty, scanAge = ME.HerbPrices:Get(id)
	local market, source, regionOnly = V:MarketByID(id)
	local auction = scanMin or market -- the live price; what routes count with is below
	e.vendor = info and info.vendor or 0
	e.stackSize = info and info.stack or 20
	e.scan, e.up, e.scanAge = scanMin, scanMin and scanQty or nil, scanAge
	e.tsmMin, e.tsmMarket = V.TSM(id, "dbminbuyout"), V.TSM(id, "dbmarket")
	e.usual = V.TSM(id, "dbhistorical") or V.TSM(id, "dbregionmarketavg")
	e.region = V.TSM(id, "dbregionmarketavg")
	-- Only the region's average is known: its usual is the region's too.
	if regionOnly then e.usual, e.regionOnly = V.TSM(id, "dbregionhistorical"), true end
	e.auction = auction
	e.source = source or (e.vendor > 0 and "vendor") or nil
	e.mine = V.Mine(id)
	e.counted = e.mine or market -- your own price, or the market's when the cheapest listing is far under it
	e.dumped = scanMin ~= nil and market ~= nil and market > scanMin
	e.price = auction or (e.vendor > 0 and e.vendor) or nil
	if auction and e.usual and e.usual > 0 then e.change = (auction - e.usual) / e.usual end
	local trust = auction and V:Trust("item:" .. id) or nil
	e.perDay, e.rate, e.days = trust and trust.perDay, trust and trust.rate, trust and trust.age
	e.cash = ME.Routes and (ME.Routes:Price(id)) or e.price
	e.net = e.counted and math.max(e.vendor, e.counted * (1 - V.AH_CUT)) or e.price
	e.stack = e.price and e.price * e.stackSize or nil
	e.have = bagCount(id)
	-- Sorting "as of": a scan's age in seconds, then TSM, then older sources.
	e.age = e.source == "scan" and (scanAge or 0) or (e.source == "TSM" and 1e6 or ((e.source == "Auctionator" or e.source == "auxForever") and 2e6 + (e.days or 0) or (e.source and 3e6 or nil)))
	local skill = e.kind and ME.Gather.Skill(e.kind)
	e.canGather = e.kind == nil or (skill ~= nil and (req or 0) <= skill)
	return e
end

local function asOf(e)
	if e.source == "scan" then return shortAge(e.scanAge), 0.45, 1, 0.55 end
	if e.source == "TSM" then return e.regionOnly and "region" or "TSM", 0.55, 0.75, 1 end
	if e.source == "auxForever" then return e.days and e.days >= 1 and ("aux %dd"):format(e.days) or "aux", 0.55, 0.75, 1 end
	if e.source == "Auctionator" then return e.days and e.days >= 1 and ("Auct %dd"):format(e.days) or "Auct", 0.55, 0.75, 1 end
	if e.source == "vendor" then return "vendor", 0.6, 0.6, 0.6 end
	return "-", 0.6, 0.6, 0.6
end

-- The rows of a panel: headings and entries, sorted inside each section.
function Market:Build(kind)
	local s = state(kind)
	local list, all = {}, {}
	for _, sec in ipairs(Market.Sections(kind)) do
		local rows = {}
		for _, id in ipairs(sec[2]) do
			local e = Market.Entry(id)
			if not s.mine or e.canGather then rows[#rows + 1] = e all[#all + 1] = e end
		end
		local key, desc = s.sort or "price", s.desc ~= false
		table.sort(rows, function(a, b)
			local x, y = a[key], b[key]
			if x == nil and y == nil then return a.name < b.name end
			if x == nil then return false end
			if y == nil then return true end
			if x == y then return a.name < b.name end
			if desc then return x > y end
			return x < y
		end)
		if #rows > 0 then
			local top = 0
			for _, e in ipairs(rows) do top = math.max(top, e.price or 0) end
			list[#list + 1] = { head = sec[1], n = #rows }
			for _, e in ipairs(rows) do e.share = top > 0 and (e.price or 0) / top or 0 list[#list + 1] = e end
		end
	end
	return list, all
end

---------------------------------------------------------------------------
-- The panel
---------------------------------------------------------------------------
local function ahOpen()
	-- TSM's window stands in for the game's own, which it hides.
	if ME.Auction and ME.Auction.atAH then return true end
	local f = G("AuctionHouseFrame") or G("AuctionFrame")
	return type(f) == "table" and f.IsShown and f:IsShown() or false
end

local function rowTip(row)
	local e = row.e
	if not e then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. e.id)
	if not ok or (GameTooltip.NumLines and GameTooltip:NumLines() == 0) then GameTooltip:SetText(e.name, 1, 1, 1) end
	GameTooltip:AddLine(" ")
	local function line(l, v, r, g, b) GameTooltip:AddDoubleLine(l, v, 0.75, 0.75, 0.75, r or 1, g or 1, b or 1) end
	if e.scan then line(("Your scan, %s"):format(ME.HerbPrices.AgeText(e.scanAge)), ("%s  (%d on the AH)"):format(coins(e.scan), e.up or 0), 0.45, 1, 0.55) end
	if e.tsmMin then line("TSM lowest buyout", coins(e.tsmMin)) end
	if e.tsmMarket then line("TSM market price", coins(e.tsmMarket)) end
	if e.usual then line(e.regionOnly and "TSM usual (region)" or "TSM usual (historical)", coins(e.usual)) end
	if e.region and e.region ~= e.usual then line("TSM region average", coins(e.region)) end
	if (e.source == "Auctionator" or e.source == "auxForever") and e.auction then line(e.source, coins(e.auction)) end
	if e.vendor > 0 then line("Vendor", coins(e.vendor), 0.7, 0.7, 0.7) end
	if e.perDay then line("Sold a day (average AH)", e.perDay >= 10 and ("%d"):format(e.perDay + 0.5) or ("%.1f"):format(e.perDay)) end
	if e.rate then line("Listings that sell", ("%d%%"):format(e.rate * 100 + 0.5), e.rate < ME.Value.SLOW and 1 or 1, e.rate < ME.Value.SLOW and 0.6 or 1, e.rate < ME.Value.SLOW and 0.3 or 1) end
	if e.mine then line("Your own price (routes and values use it)", coins(e.mine), 0.45, 1, 0.55)
	elseif e.dumped then line("Counted at the market price", coins(e.counted), 1, 0.7, 0.3) end
	if e.auction then line("You get, after the cut", coins(e.net), 1, 0.82, 0.25) end
	if e.auction and e.rate and e.cash and e.cash < e.net * 0.995 then line("Likely, as not every listing sells", coins(e.cash), 1, 0.82, 0.25) end
	if e.kind and ME.Routes and ME.Routes.Yield then
		local y = ME.Routes:Yield(e.id)
		if y and e.cash then
			local extra = (e.kind == "ore" and ME.Mining or ME.Herbs).ExtraValue(e.id, function(i) return (ME.Routes:Price(i)) end)
			line((extra >= 1 and "A pick (about %.1f, and finds)" or "A pick (about %.1f)"):format(y), coins(e.cash * y + extra), 1, 0.82, 0.25)
		end
	end
	if e.dumped then
		GameTooltip:AddLine("The cheapest listing is far under TSM's market price and was not at TSM's last look: likely a few sold off cheap. Routes and values count the market price.", 1, 0.7, 0.3, true)
	end
	if e.req then line("Skill needed", tostring(e.req), e.r or 1, e.g or 1, e.b or 1) end
	if e.have > 0 then line(("In your bags: %d"):format(e.have), coins((e.net or 0) * e.have), 1, 0.82, 0.25) end
	GameTooltip:Show()
end

Market.RowTip = rowTip

local function makeRow(p, i)
	local r = CreateFrame("Button", nil, p.frame)
	r:SetSize(W - 20, ROW_H)
	r:SetPoint("TOPLEFT", 10, LIST_Y - (i - 1) * ROW_H)
	FX.RowHighlight(r, unpack(KINDS[p.kind].accent))
	r.stripe = r:CreateTexture(nil, "BACKGROUND")
	r.stripe:SetAllPoints()
	r.stripe:SetColorTexture(1, 1, 1, 0.025)
	-- The price as a bar behind the row: the section's dearest is full width.
	r.bar = r:CreateTexture(nil, "BACKGROUND", nil, 1)
	r.bar:SetPoint("TOPLEFT", 24, -2)
	r.bar:SetHeight(ROW_H - 4)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(18, 18)
	r.icon:SetPoint("LEFT", 2, 0)
	r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	r.cells = {}
	for _, c in ipairs(COLS) do
		local t = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		FX.Font(t, 11)
		t:SetWordWrap(false)
		t:SetWidth(c.w)
		if c.x then
			t:SetPoint("LEFT", c.x, 0)
			t:SetJustifyH("LEFT")
		else
			t:SetPoint("RIGHT", r, "LEFT", c.right, 0)
			t:SetJustifyH("RIGHT")
		end
		r.cells[c.key] = t
	end
	r.head = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	FX.Font(r.head, 11)
	r.head:SetPoint("LEFT", 2, -2)
	r.head:SetJustifyH("LEFT")
	r.headLine = r:CreateTexture(nil, "ARTWORK")
	r.headLine:SetPoint("BOTTOMLEFT", 0, 1)
	r.headLine:SetPoint("BOTTOMRIGHT", 0, 1)
	r.headLine:SetHeight(1)
	r:SetScript("OnEnter", rowTip)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	r:SetScript("OnClick", function(self)
		-- Shift-click: the item's link into chat.
		local e = self.e
		if not (e and G("IsShiftKeyDown") and IsShiftKeyDown()) then return end
		local info = ME.Value:Info(e.id)
		local C = G("C_Item")
		local _, link = ME.Try((C and C.GetItemInfo) or G("GetItemInfo"), e.id)
		link = ME.Plain(link)
		if info and type(link) == "string" and G("ChatEdit_InsertLink") then ME.Try(ChatEdit_InsertLink, link) end
	end)
	p.rows[i] = r
	return r
end

local function fillRow(p, r, item, odd)
	local a = KINDS[p.kind].accent
	r.e = nil
	if item.head then
		r.icon:Hide()
		r.bar:Hide()
		r.stripe:Hide()
		for _, t in pairs(r.cells) do t:SetText("") end
		r.head:SetText(("|cffffd100%s|r  |cff888888%d|r"):format(item.head, item.n))
		r.head:Show()
		r.headLine:SetColorTexture(a[1], a[2], a[3], 0.35)
		r.headLine:Show()
		return
	end
	local e = item
	r.e = e
	r.head:Hide()
	r.headLine:Hide()
	r.stripe:SetShown(odd)
	r.icon:SetTexture(e.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
	r.icon:SetDesaturated(not e.canGather)
	r.icon:Show()
	local barW = math.max(1, (W - 20 - 24) * math.min(1, e.share or 0))
	r.bar:SetWidth(barW)
	r.bar:SetColorTexture(a[1], a[2], a[3], e.source == "vendor" and 0.05 or 0.13)
	r.bar:SetShown((e.share or 0) > 0)
	local c = r.cells
	local req = e.req and ("  |cff%02x%02x%02x%d|r"):format((e.r or 0.6) * 255, (e.g or 0.6) * 255, (e.b or 0.6) * 255, e.req) or ""
	c.name:SetText(e.name .. req)
	c.name:SetTextColor(e.canGather and 1 or 0.6, e.canGather and 1 or 0.6, e.canGather and 1 or 0.6)
	c.price:SetText(e.price and coins(e.price) or "-")
	c.price:SetAlpha(e.source == "vendor" and 0.6 or 1)
	c.price:SetTextColor(1, e.dumped and 0.7 or 1, e.dumped and 0.3 or 1)
	if e.change then
		local up = e.change >= 0
		c.change:SetText(("%s%d%%"):format(up and "+" or "-", math.abs(e.change) * 100 + 0.5))
		if math.abs(e.change) < 0.05 then c.change:SetTextColor(0.75, 0.75, 0.75)
		elseif up then c.change:SetTextColor(0.35, 1, 0.45)
		else c.change:SetTextColor(1, 0.45, 0.4) end
	else
		c.change:SetText("-")
		c.change:SetTextColor(0.5, 0.5, 0.5)
	end
	if e.perDay then
		c.perDay:SetText(e.perDay >= 10 and ("%d"):format(e.perDay + 0.5) or ("%.1f"):format(e.perDay))
		local slow = e.rate and e.rate < ME.Value.SLOW
		c.perDay:SetTextColor(1, slow and 0.6 or 1, slow and 0.3 or 1)
	else
		c.perDay:SetText("-")
		c.perDay:SetTextColor(0.5, 0.5, 0.5)
	end
	c.up:SetText(e.up and ME.Comma(e.up) or "-")
	c.up:SetTextColor(e.up and 1 or 0.5, e.up and 1 or 0.5, e.up and 1 or 0.5)
	c.stack:SetText(e.stack and coins(e.stack) or "-")
	c.stack:SetAlpha(e.source == "vendor" and 0.6 or 0.9)
	c.have:SetText(e.have > 0 and tostring(e.have) or "")
	local text, ar, ag, ab = asOf(e)
	c.age:SetText(text)
	c.age:SetTextColor(ar, ag, ab)
end

local function build(kind)
	local K = KINDS[kind]
	local p = { kind = kind, rows = {}, list = {}, offset = 0 }
	panels[kind] = p
	local f = CreateFrame("Frame", K.frame, UIParent)
	p.frame = f
	f:SetSize(W, -LIST_Y + VISIBLE * ROW_H + 46)
	f:SetFrameStrata("HIGH")
	f:SetClampedToScreen(true)
	ME:MakeMovable(f, K.key, K.title, "CENTER", K.x, 20)
	if UISpecialFrames then table.insert(UISpecialFrames, K.frame) end
	f.w = FX.Window(f, { title = K.title, subtitle = true, icon = K.icon, header = 40, accent = K.accent })
	-- Tiles.
	local tw = math.floor((W - 20 - 16) / 3)
	p.tiles = {}
	for i, label in ipairs({ "Top price", "Up most against its usual", "In your bags" }) do
		local t = FX.Tile(f, tw, 46, label)
		t:SetPoint("TOPLEFT", 10 + (i - 1) * (tw + 8), -48)
		p.tiles[i] = t
	end
	-- Buttons.
	p.scan = FX.Button(f, "Scan now", 86, 20)
	p.scan:SetPoint("TOPLEFT", 10, -101)
	p.scan:SetScript("OnClick", function()
		if not ahOpen() then
			ME:Print("Open the auction house, then Scan now reads live prices (one search for every herb, ore and bar).")
			return
		end
		ME.HerbPrices:Scan()
	end)
	p.scan:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Scan live prices")
		GameTooltip:AddLine("With the auction house open: one search lists every herb, ore and bar with its lowest price and how many are up. Those prices are used here, by routes and by Where to farm while fresh.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	p.scan:HookScript("OnLeave", function() GameTooltip:Hide() end)
	p.mine = FX.Button(f, "", 150, 20)
	p.mine:SetPoint("LEFT", p.scan, "RIGHT", 6, 0)
	p.mine:SetScript("OnClick", function()
		local s = state(kind)
		s.mine = not s.mine
		p.offset = 0
		Market:Refresh(kind)
	end)
	p.otherBtn = FX.Button(f, K.otherLabel, 96, 20)
	p.otherBtn:SetPoint("LEFT", p.mine, "RIGHT", 6, 0)
	p.otherBtn:SetScript("OnClick", function() Market:Show(K.other) end)
	p.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	FX.Font(p.hint, 10)
	p.hint:SetPoint("RIGHT", f, "TOPRIGHT", -12, -111)
	p.hint:SetJustifyH("RIGHT")
	p.hint:SetText("Click a column to sort; mouse wheel to scroll")
	-- Column headings.
	p.heads = {}
	for _, c in ipairs(COLS) do
		local b = CreateFrame("Button", nil, f)
		b:SetSize(c.w, 18)
		if c.x then b:SetPoint("TOPLEFT", 10 + c.x, LIST_Y + 20) else b:SetPoint("TOPRIGHT", f, "TOPLEFT", 10 + c.right, LIST_Y + 20) end
		b.text = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		FX.Font(b.text, 10)
		b.text:SetWordWrap(false)
		b.text:SetWidth(c.w)
		b.text:SetPoint(c.x and "LEFT" or "RIGHT")
		b.text:SetJustifyH(c.x and "LEFT" or "RIGHT")
		b:SetScript("OnClick", function()
			local s = state(kind)
			if s.sort == c.key then s.desc = not s.desc else s.sort, s.desc = c.key, c.key ~= "name" and c.key ~= "age" end
			p.offset = 0
			Market:Refresh(kind)
		end)
		p.heads[c.key] = b
	end
	local rule = f:CreateTexture(nil, "ARTWORK")
	rule:SetPoint("TOPLEFT", 10, LIST_Y + 1)
	rule:SetPoint("TOPRIGHT", -10, LIST_Y + 1)
	rule:SetHeight(1)
	rule:SetColorTexture(1, 1, 1, 0.1)
	for i = 1, VISIBLE do makeRow(p, i) end
	-- Scrolling: a list longer than the rows moves with the wheel.
	p.thumb = f:CreateTexture(nil, "OVERLAY")
	p.thumb:SetWidth(3)
	p.thumb:SetColorTexture(K.accent[1], K.accent[2], K.accent[3], 0.6)
	f:EnableMouseWheel(true)
	f:SetScript("OnMouseWheel", function(_, delta)
		local max = math.max(0, #p.list - VISIBLE)
		p.offset = math.max(0, math.min(max, p.offset - delta * 3))
		Market:Draw(kind)
	end)
	p.empty = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(p.empty, 11)
	p.empty:SetPoint("TOPLEFT", 14, LIST_Y - 10)
	p.empty:SetPoint("RIGHT", -14, 0)
	p.empty:SetJustifyH("LEFT")
	p.empty:SetWordWrap(true)
	p.foot = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	FX.Font(p.foot, 10)
	p.foot:SetPoint("BOTTOMLEFT", 12, 9)
	p.foot:SetPoint("RIGHT", -12, 0)
	p.foot:SetJustifyH("LEFT")
	p.foot:SetWordWrap(true)
	f:HookScript("OnShow", function() Market:Refresh(kind) end)
	f:Hide()
	return p
end

-- "Prices as of ..." for the subtitle.
local function asOfLine(all)
	local scanned, newest, tsm, auc = 0, nil, 0, 0
	for _, e in ipairs(all) do
		if e.source == "scan" then
			scanned = scanned + 1
			if not newest or e.scanAge < newest then newest = e.scanAge end
		elseif e.source == "TSM" then tsm = tsm + 1
		elseif e.source == "Auctionator" or e.source == "auxForever" then auc = auc + 1 end
	end
	local parts = {}
	if scanned > 0 then parts[#parts + 1] = ("|cff73ff8cyour auction scan %s|r (%d item%s)"):format(ME.HerbPrices.AgeText(newest), scanned, scanned == 1 and "" or "s") end
	if tsm > 0 then
		local A = ME.TSMAge
		local age, due
		if A then age, due = A:Age() end
		if due then parts[#parts + 1] = ("|cffffd100TSM loaded %s ago, newer probably on your PC: /reload|r (%d)"):format(A.Hours(age), tsm)
		elseif age then parts[#parts + 1] = ("TSM first seen %s ago, as of your last login or reload (%d)"):format(A.Hours(age), tsm)
		else parts[#parts + 1] = ("TSM as of your last login or reload (%d)"):format(tsm) end
	end
	if auc > 0 then parts[#parts + 1] = ("Auctionator's or aux's last scan (%d)"):format(auc) end
	if #parts == 0 then return "No auction prices yet: scan at the auction house, or install TSM or Auctionator. Vendor prices shown." end
	return "Prices as of: " .. table.concat(parts, "; ")
end

-- Draws the rows from the list at the scroll offset.
function Market:Draw(kind)
	local p = panels[kind]
	if not (p and p.frame:IsShown()) then return end
	local n = #p.list
	p.offset = math.max(0, math.min(math.max(0, n - VISIBLE), p.offset))
	local odd = false
	for i = 1, VISIBLE do
		local r, item = p.rows[i], p.list[p.offset + i]
		if item then
			if item.head then odd = false else odd = not odd end
			fillRow(p, r, item, odd)
			r:Show()
		else
			r:Hide()
		end
	end
	if n > VISIBLE then
		local track = VISIBLE * ROW_H
		local h = math.max(16, track * VISIBLE / n)
		p.thumb:ClearAllPoints()
		p.thumb:SetPoint("TOPRIGHT", p.frame, "TOPRIGHT", -4, LIST_Y - (track - h) * p.offset / (n - VISIBLE))
		p.thumb:SetHeight(h)
		p.thumb:Show()
	else
		p.thumb:Hide()
	end
end

function Market:Refresh(kind)
	local p = panels[kind]
	if not (p and p.frame:IsShown()) then return end
	local s = state(kind)
	local list, all = self:Build(kind)
	p.list = list
	p.frame.w.subtitle:SetText(asOfLine(all))
	-- Tiles.
	local top, riser, have, worth = nil, nil, 0, 0
	for _, e in ipairs(all) do
		if e.auction and (not top or e.auction > top.auction) then top = e end
		if e.change and (not riser or e.change > riser.change) then riser = e end
		if e.have > 0 then have, worth = have + e.have, worth + (e.net or 0) * e.have end
	end
	local a = KINDS[kind].accent
	p.tiles[1]:Set(top and coins(top.auction) or "-", top and top.name or "no auction prices", 1, 0.82, 0.25)
	if riser and riser.change > 0 then
		p.tiles[2]:Set(("+%d%%"):format(riser.change * 100 + 0.5), riser.name, 0.35, 1, 0.45)
	elseif riser then
		p.tiles[2]:Set(("%d%%"):format(riser.change * 100 - 0.5), riser.name .. " (all are down)", 1, 0.45, 0.4)
	else
		p.tiles[2]:Set("-", "needs TSM's usual prices", 0.6, 0.6, 0.6)
	end
	p.tiles[3]:Set(have > 0 and coins(worth) or "-", have > 0 and ("%d to sell, after the cut"):format(have) or "none of these", a[1], a[2], a[3])
	-- Headings: the sorted one in gold with its direction.
	for _, c in ipairs(COLS) do
		local b = p.heads[c.key]
		if s.sort == c.key then
			b.text:SetText(c.label .. (s.desc and " v" or " ^"))
			b.text:SetTextColor(1, 0.82, 0.25)
		else
			b.text:SetText(c.label)
			b.text:SetTextColor(0.62, 0.62, 0.62)
		end
	end
	p.mine:SetText(s.mine and "Showing: what I can gather" or "Showing: everything")
	if p.mine.text then p.mine.text:SetText(s.mine and "Showing: what I can gather" or "Showing: everything") end
	local learned = ME.Gather.Learned(kind)
	p.empty:SetShown(#list == 0)
	p.empty:SetText(s.mine and "Nothing here you can gather yet. Click 'Showing' to list everything." or "Nothing to list.")
	p.foot:SetText(("Price each: the lowest on your auction scan while fresh (%d h), else TSM, else Auctionator, else the vendor's. vs usual: against TSM's historical price (green: dearer than usual).%s"):format(
		(tonumber(ME.db.routes.scanHours) or 12), learned and "" or (kind == "ore" and " Mining is not learned on this character." or " Herbalism is not learned on this character.")))
	self:Draw(kind)
end

function Market:Show(kind)
	if kind ~= "herb" and kind ~= "ore" then
		self:Show("herb")
		self:Show("ore")
		return
	end
	-- Ore prices looked at: auction scans cover ore and bars from now on.
	if kind == "ore" then ME.root.marketOre = true end
	local p = panels[kind] or build(kind)
	if p.frame:IsShown() then self:Refresh(kind) FX.Front(p.frame) else p.frame:Show() end
end
function Market:Hide(kind) local p = panels[kind] if p then p.frame:Hide() end end
function Market:Shown(kind) local p = panels[kind] return p ~= nil and p.frame:IsShown() end
function Market:Toggle(kind)
	if kind ~= "herb" and kind ~= "ore" then
		if self:Shown("herb") and self:Shown("ore") then self:Hide("herb") self:Hide("ore") else self:Show() end
		return
	end
	if self:Shown(kind) then self:Hide(kind) else self:Show(kind) end
end

local queued
local function later()
	if queued then return end
	queued = true
	ME.After(0.3, function()
		queued = false
		for kind in pairs(panels) do Market:Refresh(kind) end
	end)
end

function Market:OnLogin()
	ME:Listen("HERB_PRICES_UPDATED", later)
	ME:Listen("PROVIDERS_CHANGED", later)
	ME:On("BAG_UPDATE_DELAYED", function() if Market:Shown("herb") or Market:Shown("ore") then later() end end)
	ME:On("GET_ITEM_INFO_RECEIVED", function() if Market:Shown("herb") or Market:Shown("ore") then later() end end)
	-- Ages tick on while a panel is open.
	ME.NewTicker(30, function() if Market:Shown("herb") or Market:Shown("ore") then later() end end)
end
