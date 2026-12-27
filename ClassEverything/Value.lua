-- ClassEverything: what an item is worth.
--
-- Prices come from your own (set on an item), a fresh auction house scan
-- (herbs and ore, HerbPrices.lua), then whichever auction addon is there:
--   1. TradeSkillMaster (TSM_API.GetCustomPriceValue),
--   2. Auctionator (Auctionator.API.v1.GetAuctionPriceByItemLink),
--   3. auxForever,
--   4. otherwise only the vendor price, which the game itself knows.
-- All amounts are in copper.
local _, ME = ...
local Value = ME:NewModule("Value")

local function G(name) return rawget(_G, name) end

-- TSM price sources tried in order: your realm's market value, the lowest
-- buyout seen, then the region average.
local TSM_SOURCES = { "dbmarket", "dbminbuyout", "dbregionmarketavg" }

Value.lastSource = nil -- which addon answered last ("TSM", "Auctionator")

-- TSM's name for an item: "i:1234", or "i:1234:567" for one variant of a
-- random-suffix item ("of the Eagle"). base is the plain item without it.
local function tsmStrings(link)
	local api = G("TSM_API")
	if type(api) ~= "table" or not api.GetCustomPriceValue then return nil end
	local ok, itemString = pcall(api.ToItemString, link)
	if not ok or type(itemString) ~= "string" then return nil end
	local base = itemString:match("^(i:%d+):")
	return api, itemString, base
end

local function tsmValue(api, sources, itemString)
	for _, source in ipairs(sources) do
		local ok, v = pcall(api.GetCustomPriceValue, source, itemString)
		if ok and type(v) == "number" and v > 0 then return v end
	end
	return nil
end

-- Price, and true when it is the plain item's price standing in for a
-- variant TSM has not seen on the auction house.
local function tsmPrice(link)
	local api, itemString, base = tsmStrings(link)
	if not api then return nil end
	local v = tsmValue(api, TSM_SOURCES, itemString)
	if v then return v, false end
	if base then
		v = tsmValue(api, TSM_SOURCES, base)
		if v then return v, true end
	end
	return nil
end

-- One TSM price source for an item (a link or an item ID), falling back to
-- the plain item for a random-suffix variant. Returns value, similar.
function Value.TSM(link, source)
	if type(link) == "number" then link = "item:" .. link end
	local api, itemString, base = tsmStrings(link)
	if not api and type(link) == "string" and G("TSM_API") then
		local id = link:match("item:(%d+)")
		if id then api, itemString = G("TSM_API"), "i:" .. id end
	end
	if not api then return nil end
	local v = tsmValue(api, { source }, itemString)
	if v then return v, false end
	if base then
		v = tsmValue(api, { source }, base)
		if v then return v, true end
	end
	return nil
end

local function auctionatorPrice(link)
	local a = G("Auctionator")
	local api = type(a) == "table" and type(a.API) == "table" and a.API.v1
	if type(api) ~= "table" or not api.GetAuctionPriceByItemLink then return nil end
	local ok, v = pcall(api.GetAuctionPriceByItemLink, "ClassEverything", link)
	if ok and type(v) == "number" and v > 0 then return v end
	return nil
end

-- Which price addons are loaded.
function Value:Sources()
	local list = {}
	if type(G("TSM_API")) == "table" then list[#list + 1] = "TSM" end
	local a = G("Auctionator")
	if type(a) == "table" and type(a.API) == "table" then list[#list + 1] = "Auctionator" end
	if type(G("AuxForeverAPI")) == "table" then list[#list + 1] = "auxForever" end
	return list
end

-- Item facts the game knows: name, quality, vendor price, bind type, icon.
-- nil until the client has the item's data.
function Value:Info(link)
	if not (C_Item and C_Item.GetItemInfo) then return nil end
	local ok, name, _, quality, _, minLevel, _, _, stack, equipLoc, icon, sell, classID, subclassID, bind = pcall(C_Item.GetItemInfo, link)
	if not ok or not name then return nil end
	return { name = name, quality = quality or 1, minLevel = minLevel or 0, equipLoc = equipLoc or "", icon = icon,
		vendor = sell or 0, classID = classID, subclassID = subclassID, bind = bind or 0, stack = tonumber(stack) or 1 }
end

-- Prices from the auction addons, kept per item for a few minutes: one
-- answer can take several TSM lookups, and the bag scan, net worth and loot
-- windows ask about the same items over and over. Your own prices and a
-- fresh herb scan are still read every time.
local PRICE_TTL = 300
local priceCache, priceGen = {}, 1
function Value.ForgetPrices() priceGen = priceGen + 1; priceCache = {} end
ME:Listen("PROVIDERS_CHANGED", Value.ForgetPrices)
ME:On("AUCTION_HOUSE_CLOSED", Value.ForgetPrices)

local function priceEntry(link)
	if type(link) ~= "string" then return nil end
	local e = priceCache[link]
	local t = GetTime()
	-- The answer also depends on which price addons are there.
	local tsm, auc, aux = G("TSM_API"), G("Auctionator"), G("AuxForeverAPI")
	if e and e.gen == priceGen and t - e.at < PRICE_TTL and e.tsm == tsm and e.auc == auc and e.aux == aux then return e end
	e = { gen = priceGen, at = t, tsm = tsm, auc = auc, aux = aux }
	priceCache[link] = e
	return e
end

local function addonAuction(link)
	local v, similar = tsmPrice(link)
	if v then return v, similar and "TSM, similar item" or "TSM", "TSM" end
	v = auctionatorPrice(link)
	if v then return v, "Auctionator", "Auctionator" end
	local age
	if ME.Providers then v, age = ME.Providers:AuxPrice(link) end
	if v then
		return v, (age and age > 0) and ("aux, %d day%s old"):format(age, age == 1 and "" or "s") or "aux", "auxForever"
	end
	return nil
end

-- Auction price of one item, and which addon gave it. Soulbound-on-pickup
-- and quest items cannot be sold there.
function Value:Auction(link, info)
	info = info or self:Info(link)
	if info and (info.bind == 1 or info.bind == 4) then return nil end
	-- Your own price for the item wins over any addon's.
	local id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or (type(link) == "number" and link)
	local mine = id and ME.db and ME.db.loot and ME.db.loot.prices and ME.db.loot.prices[id]
	if mine then return mine, "your price" end
	-- A fresh auction house scan (herbs, HerbPrices.lua) is the latest price there is.
	if id and ME.HerbPrices then
		local scanned, low = ME.HerbPrices:Worth(id)
		if scanned then Value.lastSource = "scan" return scanned, low and "TSM market; the cheapest listing is far under it" or "auction scan" end
	end
	local e = priceEntry(link)
	if e and e.auctionDone then
		if e.who then Value.lastSource = e.who end
		return e.auction, e.source
	end
	local v, source, who = addonAuction(link)
	if who then Value.lastSource = who end
	if e then
		e.auctionDone, e.auction, e.source, e.who = true, v, source, who
		-- No price yet may mean the addon is still loading it: ask again soon.
		if not v then e.at = GetTime() - PRICE_TTL + 30 end
	end
	return v, source
end

-- What the materials from disenchanting are worth: green to epic gear
-- only. TSM's "destroy" value, or Auctionator's disenchant price.
function Value:Disenchant(link, info)
	info = info or self:Info(link)
	if not info or info.equipLoc == "" or info.quality < 2 or info.quality > 4 then return nil end
	local e = priceEntry(link)
	if e and e.disDone then return e.dis end
	local v = Value.DisenchantNow(link)
	if e then e.disDone, e.dis = true, v end
	return v
end

function Value.DisenchantNow(link)
	local api, itemString, base = tsmStrings(link)
	if api then
		local v = tsmValue(api, { "destroy" }, itemString) or (base and tsmValue(api, { "destroy" }, base))
		if v then return v end
	end
	local a = G("Auctionator")
	local v1 = type(a) == "table" and type(a.API) == "table" and a.API.v1
	if type(v1) == "table" and v1.GetDisenchantPriceByItemLink then
		local ok, v = pcall(v1.GetDisenchantPriceByItemLink, "ClassEverything", link)
		if ok and type(v) == "number" and v > 0 then return v end
	end
	return nil
end

-- Best price of one item: the highest of auction, disenchant and vendor.
-- Returns best, auction, vendor, source, disenchant.
function Value:Best(link, info)
	info = info or self:Info(link)
	local vendor = info and info.vendor or 0
	local auction, source = self:Auction(link, info)
	local dis = self:Disenchant(link, info)
	return math.max(auction or 0, vendor, dis or 0), auction, vendor, source, dis
end

---------------------------------------------------------------------------
-- How far to trust a price, and what you would really get for it
---------------------------------------------------------------------------
-- { rate = share of listings that sell (0-1, TSM region sale rate),
--   perDay = sold a day on an average auction house of the region (TSM), age = days since the
--   price was seen (Auctionator or aux) }. Any field may be missing.
function Value:Trust(link)
	local t = {}
	local api, itemString, base = tsmStrings(link)
	if api then
		local r = tsmValue(api, { "dbregionsalerate*1000" }, itemString) or (base and tsmValue(api, { "dbregionsalerate*1000" }, base))
		if r then t.rate = math.min(1, r / 1000) end
		local d = tsmValue(api, { "dbregionsoldperday*100" }, itemString) or (base and tsmValue(api, { "dbregionsoldperday*100" }, base))
		if d then t.perDay = d / 100 end
	end
	local a = G("Auctionator")
	local v1 = type(a) == "table" and type(a.API) == "table" and a.API.v1
	if type(v1) == "table" and v1.GetAuctionAgeByItemLink then
		local ok, age = pcall(v1.GetAuctionAgeByItemLink, "ClassEverything", link)
		if ok and type(age) == "number" then t.age = age end
	end
	if not t.age and ME.Providers and ME.Providers.AuxPrice then
		local _, age = ME.Providers:AuxPrice(link)
		if type(age) == "number" then t.age = age end
	end
	return t
end

-- Below this share of listings selling, an item is a slow seller.
Value.SLOW = 0.1
-- The auction house keeps 5% of a sale; the deposit is taken as about 15%
-- of the vendor price (a mid-length listing). Both are estimates.
Value.AH_CUT, Value.DEPOSIT = 0.05, 0.15

-- What one item is likely to bring in as cash: the auction price after the
-- cut and deposit, weighted by how often such listings sell (an unsold
-- item is taken to end up at a vendor). Vendor price when the auction
-- house would not pay more. Returns cash, sale rate (or nil).
function Value:Sellable(auction, vendor, trust)
	vendor = vendor or 0
	if not auction then return vendor, nil end
	local net = auction * (1 - Value.AH_CUT) - vendor * Value.DEPOSIT
	if net <= vendor then return vendor, trust and trust.rate end
	local rate = trust and trust.rate
	if rate then return rate * net + (1 - rate) * vendor, rate end
	return net, nil
end

-- "TSM, sells 3.2/day, 4 days old" style note on a price (nil if nothing to add).
function Value.TrustText(t)
	if not t then return nil end
	local parts = {}
	if t.rate and t.rate < Value.SLOW then parts[#parts + 1] = ("slow seller (%d%% sell)"):format(t.rate * 100 + 0.5)
	elseif t.perDay then parts[#parts + 1] = ("sells %s/day"):format(t.perDay >= 10 and ("%d"):format(t.perDay + 0.5) or ("%.1f"):format(t.perDay)) end
	if t.age and t.age >= 3 then parts[#parts + 1] = ("price %d days old"):format(t.age) end
	return #parts > 0 and table.concat(parts, ", ") or nil
end

-- What an item goes for on the auction house, by its ID: a fresh scan, TSM,
-- Auctionator, aux. Returns the price, who says so ("scan", "TSM",
-- "Auctionator", "auxForever") and whether it is TSM's region average only.
function Value:MarketByID(id)
	local scan = ME.HerbPrices and ME.HerbPrices:Worth(id)
	if scan then return scan, "scan" end
	local api = G("TSM_API")
	if type(api) == "table" and api.GetCustomPriceValue then
		for _, source in ipairs(TSM_SOURCES) do
			local ok, v = pcall(api.GetCustomPriceValue, source, "i:" .. id)
			if ok and type(v) == "number" and v > 0 then return v, "TSM", source == "dbregionmarketavg" end
		end
	end
	local a = G("Auctionator")
	local v1 = type(a) == "table" and type(a.API) == "table" and a.API.v1
	if type(v1) == "table" and v1.GetAuctionPriceByItemID then
		local ok, v = pcall(v1.GetAuctionPriceByItemID, "ClassEverything", id)
		if ok and type(v) == "number" and v > 0 then return v, "Auctionator" end
	end
	local v = ME.Providers and ME.Providers:AuxPrice("item:" .. id)
	if v then return v, "auxForever" end
	return nil
end

-- The price you set for an item yourself, or nil.
function Value.Mine(id)
	local prices = ME.db and ME.db.loot and ME.db.loot.prices
	return prices and prices[id] or nil
end

-- Best price of one item by its ID (auction if any and higher, or vendor),
-- and its auction price: your own if you set one.
function Value:BestByID(id)
	local auction = Value.Mine(id) or (self:MarketByID(id)) or nil
	local info = self:Info(id)
	return math.max(auction or 0, info and info.vendor or 0), auction
end

-- "12g 40s" style text without coin icons, or with them when asked.
function Value.Money(copper, icons)
	copper = math.floor((copper or 0) + 0.5)
	-- A loss: the sign goes in front and the rest is the size of it
	-- (the coin maths below only works on amounts of zero or more).
	if copper < 0 then return "-" .. Value.Money(-copper, icons) end
	if icons and C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString then
		local s = ME.Try(C_CurrencyInfo.GetCoinTextureString, copper)
		if s then return s end
	end
	local g, s, c = math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100
	if g > 0 then return ("%dg %02ds"):format(g, s) end
	if s > 0 then return ("%ds %02dc"):format(s, c) end
	return ("%dc"):format(c)
end

function Value:Describe()
	local list = self:Sources()
	if #list == 0 then return "no auction addon found (vendor prices only); install TSM or Auctionator for auction values" end
	return "auction prices from " .. table.concat(list, ", then ") .. (Value.lastSource and (" (last answer: " .. Value.lastSource .. ")") or " (no price asked yet)")
end
