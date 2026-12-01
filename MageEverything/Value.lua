-- MageEverything: what an item is worth.
--
-- Prices come from whichever auction addon is installed; this addon keeps
-- no price data of its own:
--   1. TradeSkillMaster (TSM_API.GetCustomPriceValue),
--   2. Auctionator (Auctionator.API.v1.GetAuctionPriceByItemLink),
--   3. otherwise only the vendor price, which the game itself knows.
-- All amounts are in copper.
local _, ME = ...
local Value = ME:NewModule("Value")

local function G(name) return rawget(_G, name) end

-- TSM price sources tried in order: your realm's market value, the lowest
-- buyout seen, then the region average.
local TSM_SOURCES = { "dbmarket", "dbminbuyout", "dbregionmarketavg" }

Value.lastSource = nil -- which addon answered last ("TSM", "Auctionator")

local function tsmPrice(link)
	local api = G("TSM_API")
	if type(api) ~= "table" or not api.GetCustomPriceValue then return nil end
	local ok, itemString = pcall(api.ToItemString, link)
	if not ok or not itemString then return nil end
	for _, source in ipairs(TSM_SOURCES) do
		local ok2, v = pcall(api.GetCustomPriceValue, source, itemString)
		if ok2 and type(v) == "number" and v > 0 then return v end
	end
	return nil
end

local function auctionatorPrice(link)
	local a = G("Auctionator")
	local api = type(a) == "table" and type(a.API) == "table" and a.API.v1
	if type(api) ~= "table" or not api.GetAuctionPriceByItemLink then return nil end
	local ok, v = pcall(api.GetAuctionPriceByItemLink, "MageEverything", link)
	if ok and type(v) == "number" and v > 0 then return v end
	return nil
end

-- Which price addons are loaded.
function Value:Sources()
	local list = {}
	if type(G("TSM_API")) == "table" then list[#list + 1] = "TSM" end
	local a = G("Auctionator")
	if type(a) == "table" and type(a.API) == "table" then list[#list + 1] = "Auctionator" end
	return list
end

-- Item facts the game knows: name, quality, vendor price, bind type, icon.
-- nil until the client has the item's data.
function Value:Info(link)
	if not (C_Item and C_Item.GetItemInfo) then return nil end
	local ok, name, _, quality, _, minLevel, _, _, _, equipLoc, icon, sell, classID, subclassID, bind = pcall(C_Item.GetItemInfo, link)
	if not ok or not name then return nil end
	return { name = name, quality = quality or 1, minLevel = minLevel or 0, equipLoc = equipLoc or "", icon = icon,
		vendor = sell or 0, classID = classID, subclassID = subclassID, bind = bind or 0 }
end

-- Auction price of one item, and which addon gave it. Soulbound-on-pickup
-- and quest items cannot be sold there.
function Value:Auction(link, info)
	info = info or self:Info(link)
	if info and (info.bind == 1 or info.bind == 4) then return nil end
	local v = tsmPrice(link)
	if v then Value.lastSource = "TSM" return v, "TSM" end
	v = auctionatorPrice(link)
	if v then Value.lastSource = "Auctionator" return v, "Auctionator" end
	return nil
end

-- Best price of one item: auction (if any and higher) or vendor.
-- Returns best, auction, vendor, source.
function Value:Best(link, info)
	info = info or self:Info(link)
	local vendor = info and info.vendor or 0
	local auction, source = self:Auction(link, info)
	return math.max(auction or 0, vendor), auction, vendor, source
end

-- Best price of one item by its ID (auction if any and higher, or vendor).
function Value:BestByID(id)
	local auction
	local api = G("TSM_API")
	if type(api) == "table" and api.GetCustomPriceValue then
		for _, source in ipairs(TSM_SOURCES) do
			local ok, v = pcall(api.GetCustomPriceValue, source, "i:" .. id)
			if ok and type(v) == "number" and v > 0 then auction = v break end
		end
	end
	if not auction then
		local a = G("Auctionator")
		local v1 = type(a) == "table" and type(a.API) == "table" and a.API.v1
		if type(v1) == "table" and v1.GetAuctionPriceByItemID then
			local ok, v = pcall(v1.GetAuctionPriceByItemID, "MageEverything", id)
			if ok and type(v) == "number" and v > 0 then auction = v end
		end
	end
	local info = self:Info(id)
	return math.max(auction or 0, info and info.vendor or 0), auction
end

-- "12g 40s" style text without coin icons, or with them when asked.
function Value.Money(copper, icons)
	copper = math.floor((copper or 0) + 0.5)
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
