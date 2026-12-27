-- ClassEverything: live herb prices from the auction house.
--
-- TSM's prices come from its desktop app, which downloads them while the
-- game runs, but the game hands an addon new saved data only at login or
-- /reload: no addon can make TSM fetch, or read the new file, sooner.
-- So when the auction house is open, a small panel beside it scans every
-- herb in one go (herbs are commodities: one search lists them all with
-- their lowest price and how many are up) and herb routes, Where to farm
-- and the overlay use those prices while they are fresh (routes.scanHours,
-- 12 by default), ahead of TSM's. The panel also has a button to reload the
-- interface, which loads the newest TSM data the app has fetched.
local ME = ClassEverything
local Prices = ME:NewModule("HerbPrices")
local FX = ME.FX

local function G(name) return rawget(_G, name) end
-- Scans are kept per realm and side: each has an auction house of its own.
local realmKey
local function scans()
	local all = ME.root.herbScan
	if type(all) ~= "table" then all = {} ME.root.herbScan = all end
	local key = realmKey
	if not key then
		local realm = (G("GetNormalizedRealmName") and ME.Plain((ME.Try(GetNormalizedRealmName)))) or (G("GetRealmName") and ME.Plain((ME.Try(GetRealmName))))
		local side = ME.Plain((UnitFactionGroup("player")))
		key = ("%s-%s"):format(realm or "?", side or "?")
		if realm and side then realmKey = key end
	end
	-- Scans from before 1.44 had no realm: they are this one's (and stale by tomorrow).
	if type(next(all)) == "number" then
		local old = {}
		for id, s in pairs(all) do if type(id) == "number" then old[id] = s end end
		for id in pairs(old) do all[id] = nil end
		all[key] = all[key] or old
	end
	all[key] = all[key] or {}
	return all[key]
end
local function maxAge() return (tonumber(ME.db.routes.scanHours) or 12) * 3600 end

-- The scanned price of an item (lowest unit price), its quantity up and
-- age in seconds, while fresh; nil otherwise.
function Prices:Get(id)
	local s = scans()[id]
	if not s then return nil end
	local age = time() - (s.t or 0)
	if age > maxAge() then return nil end
	return s.min, s.qty, age
end

-- The price to count with: the scan's lowest, unless that looks like one
-- cheap listing. A scan only shows the cheapest one, not how many are that
-- cheap, so a price well under TSM's market value stands only if TSM's own
-- last look was as low (then the price did fall); else the market value
-- counts. Returns the price, and the scan's when it was passed over.
Prices.DUMPED = 0.8 -- "well under": this share of the market value (as Auction.UNDERCUT_FLOOR)
function Prices:Worth(id)
	local min = self:Get(id)
	if not min then return nil end
	local V = ME.Value
	local market = V.TSM(id, "dbmarket")
	if market and min < market * Prices.DUMPED then
		local before = V.TSM(id, "dbminbuyout")
		if not before or before >= market * Prices.DUMPED then return market, min end
	end
	return min
end

-- When the newest scan was made (seconds ago), or nil.
function Prices:Age()
	local newest
	for _, s in pairs(scans()) do if not newest or s.t > newest then newest = s.t end end
	return newest and (time() - newest) or nil
end

local function ageText(sec)
	if not sec then return "never" end
	if sec < 90 then return "just now" end
	if sec < 3600 then return ("%d min ago"):format(sec / 60 + 0.5) end
	if sec < 86400 then return ("%.1f h ago"):format(sec / 3600) end
	return ("%d days ago"):format(sec / 86400 + 0.5)
end
Prices.AgeText = ageText

---------------------------------------------------------------------------
-- The scan
---------------------------------------------------------------------------
local pending -- { ids = { [id] = true }, at = time }
local panel

function Prices:Scan()
	local AH = G("C_AuctionHouse")
	if not (AH and AH.SearchForItemKeys and AH.MakeItemKey) then
		ME:Print("This client has no auction house search for addons.")
		return false
	end
	local keys, ids = {}, {}
	-- Herbs, and ore, stones and gems once Mining is learned.
	local scan = ME.Herbs.ItemIDs()
	-- (Also once you have opened the ore price table, Market.lua.)
	local ore = ME.Gather.Learned("ore") or ME.root.marketOre == true
	if ore then for _, id in ipairs(ME.Mining.ItemIDs()) do scan[#scan + 1] = id end end
	-- Bars too, for smelt or sell (Smelt.lua).
	if ore and ME.Smelt then
		local have = {}
		for _, id in ipairs(scan) do have[id] = true end
		for _, id in ipairs(ME.Smelt.ItemIDs()) do if not have[id] then scan[#scan + 1] = id end end
	end
	for _, id in ipairs(scan) do
		local ok, key = pcall(AH.MakeItemKey, id, 0, 0, 0)
		if ok and key then keys[#keys + 1] = key ids[id] = true end
	end
	local Enum_ = G("Enum")
	local order = Enum_ and Enum_.AuctionHouseSortOrder and Enum_.AuctionHouseSortOrder.Price or 0
	pending = { ids = ids, at = GetTime(), got = 0 }
	local ok, err = pcall(AH.SearchForItemKeys, keys, { { sortOrder = order, reverseSort = false } })
	if not ok then
		pending = nil
		ME:Print("Herb price scan failed: " .. tostring(err))
		return false
	end
	self:RefreshPanel("Scanning...")
	-- No answer (the auction house was busy with another search): say so and
	-- let the button be pressed again.
	local mine = pending
	ME.After(Prices.TIMEOUT, function()
		if pending ~= mine then return end
		if mine.got > 0 then return Prices.Finish() end
		pending = nil
		Prices:RefreshPanel()
		ME:Print("The auction house did not answer the herb price scan. Try again in a moment.")
	end)
	return true
end
Prices.TIMEOUT = 20 -- seconds a scan may take

local function readResults()
	if not pending then return end
	local AH = G("C_AuctionHouse")
	local ok, list = pcall(AH.GetBrowseResults)
	if not ok or type(list) ~= "table" then return end
	local now, got = time(), 0
	local S = scans()
	for _, r in ipairs(list) do
		local key = r.itemKey
		local id = key and ME.Plain(key.itemID)
		local min = ME.Plain(r.minPrice)
		if id and pending.ids[id] and type(min) == "number" and min > 0 then
			S[id] = { min = min, qty = ME.Plain(r.totalQuantity) or 0, t = now }
			got = got + 1
		end
	end
	pending.got = math.max(pending.got, got)
end

local function finishScan()
	if not pending then return end
	readResults()
	local got = pending.got
	pending = nil
	-- What the herbs you can pick bring now.
	local list = {}
	local ids = ME.Herbs.ItemIDs()
	if ME.Gather.Learned("ore") then for _, id in ipairs(ME.Mining.ItemIDs()) do ids[#ids + 1] = id end end
	for _, id in ipairs(ids) do
		local min = Prices:Get(id)
		local name, req = ME.Gather.NodeInfo(id)
		local skill = ME.Gather.Skill(ME.Gather.KindOf(id)) or 0
		if min and name and (req or 0) <= skill + 50 then list[#list + 1] = { name = name, min = min } end
	end
	table.sort(list, function(a, b) return a.min > b.min end)
	local top = {}
	for i = 1, math.min(4, #list) do top[#top + 1] = ("%s %s"):format(list[i].name, ME.Value.Money(list[i].min)) end
	ME:Print(("Herb prices scanned: %d herbs on the auction house.%s"):format(got, #top > 0 and (" " .. table.concat(top, ", ") .. ".") or ""))
	Prices:RefreshPanel()
	-- Routes and Where to farm count with the new prices.
	local R = ME.Routes
	if R.plan and R.plan.map and not R:Following() then R:Plan(R.plan.map) end
	ME:Fire("HERB_PRICES_UPDATED")
end
Prices.Finish = finishScan

---------------------------------------------------------------------------
-- The panel beside the auction house
---------------------------------------------------------------------------
local function buildPanel()
	panel = CreateFrame("Frame", "ClassEverythingHerbPrices", UIParent)
	panel:SetSize(230, 96)
	FX.Glass(panel, 0.35, 0.8, 0.45, { tint = 40 })
	panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	FX.Font(panel.title, 12)
	panel.title:SetPoint("TOPLEFT", 10, -8)
	panel.title:SetText("Herb prices")
	panel.title:SetTextColor(0.5, 1, 0.55)
	panel.info = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(panel.info, 10)
	panel.info:SetPoint("TOPLEFT", 10, -26)
	panel.info:SetPoint("RIGHT", -10, 0)
	panel.info:SetJustifyH("LEFT")
	panel.scan = FX.Button(panel, "Scan herb prices", 120, 22)
	panel.scan:SetPoint("BOTTOMLEFT", 8, 8)
	panel.scan:SetScript("OnClick", function() Prices:Scan() end)
	panel.reload = FX.Button(panel, "Reload (TSM)", 90, 22)
	panel.reload:SetPoint("BOTTOMRIGHT", -8, 8)
	panel.reload:SetScript("OnClick", function() if G("ReloadUI") then ReloadUI() end end)
	panel.reload:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Reload the interface")
		GameTooltip:AddLine("Loads the newest prices the TSM desktop app has downloaded. The game hands new TSM data to addons only at login or a reload.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	panel.reload:HookScript("OnLeave", function() GameTooltip:Hide() end)
	panel.tables = FX.Button(panel, "Price tables", 84, 18)
	panel.tables:SetPoint("TOPRIGHT", -8, -6)
	panel.tables:SetScript("OnClick", function() if ME.Market then ME.Market:Show() end end)
end

function Prices:RefreshPanel(status)
	if not panel then return end
	local age = self:Age()
	local old = not age or age > maxAge()
	local tsm = type(G("TSM_API")) == "table" and "TSM loaded" or "no TSM"
	panel.info:SetText(status or ("Last scan: %s%s\n%s; fresh scans are used for %d h."):format(ageText(age), old and " |cffff9933(scan for live prices)|r" or "", tsm, maxAge() / 3600))
	if panel.scan.SetEnabled then panel.scan:SetEnabled(pending == nil) end
end

local function onShow()
	if ME.db.routes.ahPanel == false then return end
	if not panel then buildPanel() end
	local ah = G("AuctionHouseFrame") or G("AuctionFrame")
	panel:ClearAllPoints()
	if type(ah) == "table" and ah.GetRight then
		panel:SetPoint("TOPLEFT", ah, "TOPRIGHT", 6, -30)
	else
		panel:SetPoint("TOP", UIParent, "TOP", 0, -120)
	end
	Prices:RefreshPanel()
	panel:Show()
end

function Prices:OnLogin()
	ME:On("AUCTION_HOUSE_SHOW", onShow)
	ME:On("AUCTION_HOUSE_CLOSED", function() if panel then panel:Hide() end pending = nil end)
	ME:On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function()
		if not pending then return end
		readResults()
		-- More may still come: wait a moment for the rest.
		local mine = pending
		ME.After(1, function() if pending == mine then finishScan() end end)
	end)
	ME:On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", function() readResults() end)
end
