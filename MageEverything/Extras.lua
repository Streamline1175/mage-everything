-- MageEverything: more small conveniences. Each one leaves the job to
-- OneForAll or Leatrix Plus when that addon's own version is switched on.
--   * Error filter (off by default): hides the red "Spell is not ready
--     yet" / "Not enough mana" spam; bag-full, money and quest-log
--     messages still show.
--   * Skip NPC chatter (off by default): at a vendor, banker, trainer,
--     flight master or innkeeper with nothing else to say, opens the
--     service at once. Shift talks normally.
--   * Flight timer: times each flight route and, the next time, shows a
--     countdown bar while you fly.
--   * Durability warning: a banner when your worst item drops below 20%.
--   * Bags-full helper: when loot will not fit, offers to destroy your
--     cheapest junk item (named, with its value) and loot again. Nothing
--     is destroyed without your click.
local _, ME = ...
local X = ME:NewModule("Extras")
local FX = ME.FX
local Value = ME.Value

local function db() return ME.db.chores end
local function G(name) return rawget(_G, name) end
local function held() return G("IsShiftKeyDown") and IsShiftKeyDown() end
local function yield(f) return ME.Providers and ME.Providers:Yield(f) end

---------------------------------------------------------------------------
-- Error filter
---------------------------------------------------------------------------
local KEEP -- messages still shown (built once the game's strings exist)
local function keep(msg)
	if not KEEP then
		KEEP = {}
		for _, k in ipairs({ "ERR_INV_FULL", "ERR_BAG_FULL", "ERR_LOOT_NO_SPACE", "ERR_QUEST_LOG_FULL", "ERR_ITEM_MAX_COUNT",
			"ERR_NOT_ENOUGH_MONEY", "ERR_INVENTORY_FULL" }) do
			local v = G(k)
			if type(v) == "string" then KEEP[v] = true end
		end
		KEEP["Inventory is full."] = true
	end
	return KEEP[msg]
end

local filtering, hooked = false, false
function X:ApplyErrorFilter()
	local f = G("UIErrorsFrame")
	if type(f) ~= "table" or not f.UnregisterEvent then return end
	local want = db().hideErrors and not yield("hideErrors")
	if want and not hooked then
		hooked = true
		-- Something registering the event again (the game, another addon) is undone while on.
		hooksecurefunc(f, "RegisterEvent", function(self, e)
			if e == "UI_ERROR_MESSAGE" and filtering and not X.restoring then self:UnregisterEvent(e) end
		end)
	end
	if want ~= filtering then
		filtering = want
		if want then
			f:UnregisterEvent("UI_ERROR_MESSAGE")
		else
			X.restoring = true
			f:RegisterEvent("UI_ERROR_MESSAGE")
			X.restoring = false
		end
	end
end

local function onError(a, b)
	local msg = type(a) == "string" and a or b
	if type(msg) ~= "string" or ME.issecret(msg) then return end
	if filtering and keep(msg) then
		local f = G("UIErrorsFrame")
		if f and f.AddMessage then f:AddMessage(msg, 1, 0.1, 0.1) end
	end
	X:BagsFull(msg)
end

---------------------------------------------------------------------------
-- Skip NPC chatter at service NPCs
---------------------------------------------------------------------------
local SERVICES = { vendor = true, banker = true, trainer = true, taxi = true, binder = true }
local SERVICE_ICON = { [132060] = "vendor", [132050] = "banker", [132058] = "trainer", [132057] = "taxi", [132052] = "binder" }

function X.Service()
	if not db().gossip or held() or yield("gossip") then return end
	local C = G("C_GossipInfo")
	if not (C and C.GetOptions and C.SelectOption) then return end
	if #(ME.Try(C.GetAvailableQuests) or {}) > 0 or #(ME.Try(C.GetActiveQuests) or {}) > 0 then return end
	local opts = ME.Try(C.GetOptions) or {}
	if #opts ~= 1 then return end -- more to say than one service: yours to read
	local o = opts[1]
	local kind = SERVICE_ICON[o.icon] or (type(o.type) == "string" and o.type)
	if kind and SERVICES[kind] and o.gossipOptionID then pcall(C.SelectOption, o.gossipOptionID) end
end

---------------------------------------------------------------------------
-- Flight timer
---------------------------------------------------------------------------
local flight -- { route, from, to, start, expected }
local bar

local function routes()
	ME.root.flights = ME.root.flights or {}
	return ME.root.flights
end

local function taxiName(i)
	local n = G("TaxiNodeName") and ME.Try(TaxiNodeName, i)
	return ME.Plain(n)
end

local currentNode
local function onTaxiMap()
	currentNode = nil
	local n = G("NumTaxiNodes") and ME.Try(NumTaxiNodes) or 0
	for i = 1, n do
		if G("TaxiNodeGetType") and ME.Try(TaxiNodeGetType, i) == "CURRENT" then currentNode = taxiName(i) end
	end
end

local function buildBar()
	bar = CreateFrame("StatusBar", "MageEverythingFlight", UIParent)
	bar:SetSize(220, 16)
	bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	bar:SetStatusBarColor(0.41, 0.8, 0.94)
	ME:MakeMovable(bar, "flight", "Flight timer", "TOP", 0, -140)
	local bg = bar:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0, 0, 0, 0.6)
	FX.Border(bar, 1, 0, 0, 0, 1)
	bar.icon = bar:CreateTexture(nil, "ARTWORK")
	bar.icon:SetSize(16, 16)
	bar.icon:SetPoint("RIGHT", bar, "LEFT", -3, 0)
	bar.icon:SetTexture("Interface\\Icons\\Ability_Mount_Wyvern_01")
	bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bar.text:SetPoint("CENTER")
	bar:Hide()
end

local function tick()
	if not flight or not bar then return end
	local gone = GetTime() - flight.start
	if flight.expected then
		bar:SetMinMaxValues(0, flight.expected)
		bar:SetValue(math.min(gone, flight.expected))
		local left = math.max(0, flight.expected - gone)
		bar.text:SetText(("%s  %d:%02d"):format(flight.to or "Flight", left / 60, left % 60))
	else
		bar:SetMinMaxValues(0, 1)
		bar:SetValue(1)
		bar.text:SetText(("%s  timing this route  %d:%02d"):format(flight.to or "Flight", gone / 60, gone % 60))
	end
end

local function startFlight(index)
	if not db().flightTimer or yield("flight") then return end
	local to = taxiName(index)
	if not to then return end
	local route = (currentNode or "?") .. " > " .. to
	flight = { route = route, to = to:match("^([^,]+)") or to, start = GetTime(), expected = routes()[route] }
	if not bar then buildBar() end
	bar:Show()
	tick()
end

local function endFlight()
	if not flight then return end
	local dur = GetTime() - flight.start
	-- A real flight (not an aborted take-off): remember it, smoothed.
	if dur > 10 then
		local r = routes()
		r[flight.route] = r[flight.route] and (r[flight.route] * 0.5 + dur * 0.5) or dur
	end
	flight = nil
	if bar then bar:Hide() end
end

---------------------------------------------------------------------------
-- Durability
---------------------------------------------------------------------------
local warnedAt
function X:Durability()
	local worst
	local get = G("GetInventoryItemDurability")
	if not get then return nil end
	for slot = 1, 18 do
		local cur, max = ME.Try(get, slot)
		cur, max = ME.Plain(cur), ME.Plain(max)
		if cur and max and max > 0 then
			local f = cur / max
			if not worst or f < worst then worst = f end
		end
	end
	return worst
end

local function durabilityCheck()
	if not db().durability or yield("durability") then return end
	local worst = X:Durability()
	if not worst then return end
	local at = db().durabilityAt or 0.2
	if worst < at then
		-- Once per drop below the line (again at half of it).
		local step = worst < at / 2 and 2 or 1
		if warnedAt ~= step then
			warnedAt = step
			ME.Alerts:Show("durability", "Interface\\Icons\\Trade_BlackSmithing", worst <= 0 and "GEAR BROKEN" or "REPAIR SOON",
				("your worst item is at %d%%"):format(worst * 100 + 0.5), 1, 0.4, 0.2)
		end
	else
		warnedAt = nil
	end
end

---------------------------------------------------------------------------
-- Bags-full helper
---------------------------------------------------------------------------
local helper
local INV_FULL = {}
local function isFull(msg)
	if not next(INV_FULL) then
		for _, k in ipairs({ "ERR_INV_FULL", "ERR_LOOT_NO_SPACE", "ERR_INVENTORY_FULL" }) do
			local v = G(k)
			if type(v) == "string" then INV_FULL[v] = true end
		end
		INV_FULL["Inventory is full."] = true
	end
	return INV_FULL[msg]
end

-- The cheapest stack you would not miss: junk or old gear, never quest
-- items, goals, ignored items or anything worth selling at auction.
function X:Cheapest()
	if not ME.Bags then return nil end
	local best
	for _, it in ipairs(ME.Bags:Scan()) do
		if (it.verdict == "Vendor" or it.verdict == "Old gear") and it.info.quality <= 1 then
			local worth = it.vendor * it.count
			if not best or worth < best.worth then
				best = it
				best.worth = worth
			end
		end
	end
	return best
end

-- Addons are not allowed to destroy items (the game blocks it), so the
-- helper picks the item up and you click the ground: the game then asks to
-- confirm the destroy itself. Once the item is gone, what did not fit is
-- looted.
local W, PAD, ICON = 330, 10, 32
local waitingFor -- the item picked up for destroying, until it is gone

local function lootRest()
	local n = G("GetNumLootItems") and GetNumLootItems() or 0
	for i = n, 1, -1 do pcall(LootSlot, i) end
end

local function buildHelper()
	helper = CreateFrame("Frame", "MageEverythingBagsFull", UIParent)
	helper:SetSize(W, 90)
	helper:SetPoint("TOP", 0, -200)
	helper:SetFrameStrata("DIALOG")
	helper:SetClampedToScreen(true)
	helper:EnableMouse(true)
	helper:SetMovable(true)
	helper:RegisterForDrag("LeftButton")
	helper:SetScript("OnDragStart", helper.StartMoving)
	helper:SetScript("OnDragStop", helper.StopMovingOrSizing)
	local bg = helper:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.035, 0.04, 0.085, 0.97)
	FX.Border(helper, 1, 1, 0.5, 0.2, 1)
	helper.icon = helper:CreateTexture(nil, "ARTWORK")
	helper.icon:SetSize(ICON, ICON)
	helper.icon:SetPoint("TOPLEFT", PAD, -PAD)
	helper.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	helper.title = helper:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	helper.title:SetPoint("TOPLEFT", helper.icon, "TOPRIGHT", 8, 0)
	helper.title:SetPoint("RIGHT", -PAD, 0)
	helper.title:SetJustifyH("LEFT")
	helper.title:SetText("Bags full")
	helper.text = helper:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	helper.text:SetPoint("TOPLEFT", helper.title, "BOTTOMLEFT", 0, -4)
	helper.text:SetWidth(W - PAD * 2 - ICON - 8)
	helper.text:SetJustifyH("LEFT")
	helper.text:SetJustifyV("TOP")
	if helper.text.SetWordWrap then helper.text:SetWordWrap(true) end
	local BW, GAP = 140, 10
	local function button(text, x, onClick)
		local b = CreateFrame("Button", nil, helper)
		b:SetSize(BW, 22)
		b:SetPoint("BOTTOMLEFT", x, PAD)
		local bbg = b:CreateTexture(nil, "BACKGROUND")
		bbg:SetAllPoints()
		bbg:SetColorTexture(0.12, 0.12, 0.18, 0.95)
		FX.Border(b, 1, 0.5, 0.4, 0.3, 1)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(1, 1, 1, 0.1)
		b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.text:SetPoint("CENTER")
		b.text:SetText(text)
		b:SetScript("OnClick", onClick)
		return b
	end
	local left = (W - BW * 2 - GAP) / 2
	helper.destroy = button("Pick it up", left, function()
		local it = helper.item
		local C = G("C_Container")
		if not it or InCombatLockdown() or not (C and C.PickupContainerItem) then helper:Hide() return end
		-- Only if the same item is still in that slot.
		local now = ME.Try(C.GetContainerItemInfo, it.bag, it.slot)
		if type(now) ~= "table" or now.hyperlink ~= it.link then helper:Hide() return end
		if G("ClearCursor") then ClearCursor() end
		pcall(C.PickupContainerItem, it.bag, it.slot)
		waitingFor = { bag = it.bag, slot = it.slot, link = it.link, at = GetTime() }
		helper.title:SetText("Now click the ground")
		helper.text:SetText(("%s is on your cursor. Click anywhere in the world and confirm to destroy it; what did not fit is then looted.\n|cff888888Right-click or Esc puts it back.|r"):format(it.link))
		helper.destroy:Hide()
		helper.close.text:SetText("Put it back")
		X.FitHelper()
	end)
	helper.close = button("Not now", left + BW + GAP, function()
		if waitingFor and G("ClearCursor") then ClearCursor() end
		waitingFor = nil
		helper:Hide()
	end)
	helper:SetScript("OnHide", function() waitingFor = nil end)
	-- The item left its slot (destroyed after the game's confirm): loot the rest.
	ME:On("BAG_UPDATE_DELAYED", function()
		local w = waitingFor
		if not w then return end
		local C = G("C_Container")
		local info = C and ME.Try(C.GetContainerItemInfo, w.bag, w.slot)
		local cursor = G("GetCursorInfo") and GetCursorInfo()
		if type(info) ~= "table" and not cursor then
			waitingFor = nil
			helper:Hide()
			ME:Print(("Destroyed %s to make room."):format(w.link))
			C_Timer.After(0.2, lootRest)
		end
	end)
	-- Dropped back in the bags (or the cursor cleared): nothing to do.
	ME:On("CURSOR_CHANGED", function()
		local w = waitingFor
		if not w or GetTime() - w.at < 0.3 then return end
		local cursor = G("GetCursorInfo") and GetCursorInfo()
		if not cursor then
			C_Timer.After(0.3, function()
				local C = G("C_Container")
				local info = C and ME.Try(C.GetContainerItemInfo, w.bag, w.slot)
				if waitingFor == w and type(info) == "table" then waitingFor = nil helper:Hide() end
			end)
		end
	end)
	helper:Hide()
end

-- Height follows the text, so long item names never run into the buttons.
function X.FitHelper()
	if not helper then return end
	local th = tonumber(ME.Plain(ME.Try(helper.title.GetStringHeight, helper.title))) or 14
	local bh = tonumber(ME.Plain(ME.Try(helper.text.GetStringHeight, helper.text))) or 28
	local body = math.max(ICON, th + 4 + bh)
	helper:SetHeight(PAD + body + 10 + 22 + PAD)
end

local offeredAt = 0
function X:BagsFull(msg)
	if not isFull(msg) or not db().bagsFull or yield("bagsFull") then return end
	if waitingFor then return end
	local lootOpen = G("GetNumLootItems") and (GetNumLootItems() or 0) > 0
	if not lootOpen or GetTime() - offeredAt < 3 or InCombatLockdown() then return end
	local it = self:Cheapest()
	if not it then return end
	offeredAt = GetTime()
	if not helper then buildHelper() end
	helper.item = it
	helper.icon:SetTexture(it.info.icon)
	helper.title:SetText("Bags full")
	helper.text:SetText(("Make room by destroying %s%s?\n|cff888888Worth %s at a vendor, the cheapest thing you carry.|r"):format(
		it.count > 1 and (it.count .. "x ") or "", it.link, Value.Money(it.worth)))
	helper.destroy:Show()
	helper.close.text:SetText("Not now")
	X.FitHelper()
	helper:Show()
end

X.StartFlight, X.EndFlight, X.Routes = startFlight, endFlight, routes

function X:ApplySettings()
	self:ApplyErrorFilter()
end

function X:Describe()
	local parts = {}
	local function state(key, label, feature)
		local other = ME.Providers:Other(feature)
		parts[#parts + 1] = ("%s %s"):format(label, other and ("(" .. other .. " does it)") or (db()[key] and "on" or "off"))
	end
	state("hideErrors", "error filter", "hideErrors")
	state("gossip", "skip chatter", "gossip")
	state("flightTimer", "flight timer", "flight")
	state("durability", "durability", "durability")
	state("bagsFull", "bags-full helper", "bagsFull")
	return table.concat(parts, ", ")
end

function X:OnLogin()
	if ME.Chores then ME.Chores.Service = X.Service end
	ME:On("UI_ERROR_MESSAGE", onError)
	ME:On("TAXIMAP_OPENED", onTaxiMap)
	if G("TakeTaxiNode") then hooksecurefunc("TakeTaxiNode", startFlight) end
	ME:On("PLAYER_CONTROL_GAINED", function() C_Timer.After(0.5, function()
		if flight and not ME.Bool(UnitOnTaxi("player")) then endFlight() end
	end) end)
	C_Timer.NewTicker(1, function()
		if flight then
			if not ME.Bool(UnitOnTaxi("player")) and GetTime() - flight.start > 5 then endFlight() else tick() end
		end
	end)
	ME:On("UPDATE_INVENTORY_DURABILITY", durabilityCheck)
	C_Timer.After(8, durabilityCheck)
	C_Timer.After(3, function() X:ApplyErrorFilter() end)
end
