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

-- Durability points missing over all your gear.
local function missingPoints()
	local get = G("GetInventoryItemDurability")
	if not get then return nil end
	local missing = 0
	for slot = 1, 18 do
		local cur, max = ME.Try(get, slot)
		cur, max = ME.Plain(cur), ME.Plain(max)
		if cur and max and max > cur then missing = missing + (max - cur) end
	end
	return missing
end

-- The repair cost is only known at a repair vendor; elsewhere it is worked
-- out from what a point of durability cost there last time.
local function repairRates()
	ME.root.repairRate = ME.root.repairRate or {}
	return ME.root.repairRate
end
local function learnRepairRate()
	if not (G("GetRepairAllCost") and G("CanMerchantRepair") and ME.Bool(CanMerchantRepair())) then return end
	local cost = tonumber(ME.Plain((GetRepairAllCost())))
	local missing = missingPoints()
	if cost and cost > 0 and missing and missing > 0 then repairRates()[ME.charKey or "?"] = cost / missing end
end
-- copper, exact (at a repair vendor now) or nil when it cannot be told.
function X:RepairCost()
	if G("GetRepairAllCost") and G("CanMerchantRepair") and ME.Bool(CanMerchantRepair()) then
		local cost = tonumber(ME.Plain((GetRepairAllCost())))
		if cost then return cost, true end
	end
	local rate = repairRates()[ME.charKey or "?"]
	local missing = missingPoints()
	if rate and missing then return math.floor(missing * rate + 0.5), false end
	return nil
end
-- "repair about 1g 20s (you have enough)" or nil.
function X:RepairText()
	local cost, exact = self:RepairCost()
	if not cost or cost <= 0 then return nil end
	local have = GetMoney() or 0
	return ("repair %s%s (%s)"):format(exact and "" or "about ", Value.Money(cost),
		have >= cost and "you have enough" or ("you have only " .. Value.Money(have)))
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
			local text = ("your worst item is at %d%%"):format(worst * 100 + 0.5)
			local cost = X:RepairText()
			if cost then text = text .. ", " .. cost end
			ME.Alerts:Show("durability", "Interface\\Icons\\Trade_BlackSmithing", worst <= 0 and "GEAR BROKEN" or "REPAIR SOON",
				text, 1, 0.4, 0.2)
		end
	else
		warnedAt = nil
	end
end

---------------------------------------------------------------------------
-- Supplies: mana potions, healing potions and bandages
---------------------------------------------------------------------------
-- How many you carry, and a quiet chat note out of combat when one runs
-- low. Only for kinds you have carried at least that many of before, so
-- nobody who never uses bandages is told to buy them.
X.SUPPLIES = {
	{ key = "mana", one = "mana potion", many = "mana potions",
		ids = { 2455, 3385, 3827, 6149, 13443, 13444, 18841, 17351, 17352 } },
	{ key = "heal", one = "healing potion", many = "healing potions",
		ids = { 118, 858, 929, 1710, 3928, 13446, 4596, 18839, 17348, 17349 } },
	{ key = "bandage", one = "bandage", many = "bandages",
		ids = { 1251, 2581, 3530, 3531, 6450, 6451, 8544, 8545, 14529, 14530, 19066, 19067, 19068, 20065, 20066, 20067 } },
}

local function count(id)
	local C = G("C_Item")
	local f = (C and C.GetItemCount) or G("GetItemCount")
	return tonumber(ME.Plain((ME.Try(f, id)))) or 0
end

-- { { key, label, n } } in the order of X.SUPPLIES.
function X:Supplies()
	local out = {}
	for _, s in ipairs(X.SUPPLIES) do
		local n = 0
		for _, id in ipairs(s.ids) do n = n + count(id) end
		out[#out + 1] = { key = s.key, label = n == 1 and s.one or s.many, n = n, one = s.one, many = s.many }
	end
	return out
end

function X:SuppliesText()
	local parts = {}
	for _, s in ipairs(self:Supplies()) do
		if s.n > 0 then parts[#parts + 1] = ("%d %s"):format(s.n, s.label) end
	end
	return #parts > 0 and table.concat(parts, ", ") or nil
end

local lowTold = {}
local function suppliesCheck()
	if db().supplies == false or InCombatLockdown() then return end
	local at = tonumber(db().suppliesAt) or 2
	ME.root.supplies = ME.root.supplies or {}
	local key = ME.charKey or "?"
	ME.root.supplies[key] = ME.root.supplies[key] or {}
	local most = ME.root.supplies[key]
	local low = {}
	for _, s in ipairs(X:Supplies()) do
		most[s.key] = math.max(most[s.key] or 0, s.n)
		if s.n < at and (most[s.key] or 0) >= at then
			if not lowTold[s.key] then
				lowTold[s.key] = true
				low[#low + 1] = s.n == 0 and ("no " .. s.many) or ("%d %s"):format(s.n, s.label)
			end
		elseif s.n >= at then
			lowTold[s.key] = nil
		end
	end
	if #low > 0 then ME:Print(("Running low: %s left."):format(table.concat(low, ", "))) end
end
X.SuppliesCheck = suppliesCheck

---------------------------------------------------------------------------
-- Hearthstone: where it takes you and when it is ready
---------------------------------------------------------------------------
local HEARTHSTONE = 6948
-- seconds left (0 when ready) and the inn it is set to; nil without one.
function X:Hearth()
	if count(HEARTHSTONE) <= 0 then return nil end
	local C = G("C_Container")
	local f = (C and C.GetItemCooldown) or G("GetItemCooldown")
	local start, duration = ME.Try(f, HEARTHSTONE)
	start, duration = tonumber(ME.Plain(start)) or 0, tonumber(ME.Plain(duration)) or 0
	local left = 0
	if start > 0 and duration > 1.5 then left = math.max(0, start + duration - GetTime()) end
	local bind = G("GetBindLocation") and ME.Plain((ME.Try(GetBindLocation)))
	return left, bind
end

-- "ready (Southshore)" or "12m (Southshore)".
function X:HearthText()
	local left, bind = self:Hearth()
	if not left then return nil end
	return (left > 0 and ME.Duration(left) or "ready") .. (bind and bind ~= "" and (" (" .. bind .. ")") or "")
end

-- A note when it comes off cooldown after a long time out in the world
-- (more than 45 minutes away from an inn or a city).
local hearthWas, awaySince
local function hearthCheck()
	if db().hearthNote == false then return end
	local resting = ME.Bool(G("IsResting") and IsResting())
	if resting then awaySince = nil elseif not awaySince then awaySince = GetTime() end
	local left, bind = X:Hearth()
	if not left then return end
	if hearthWas and hearthWas > 0 and left == 0 and awaySince and GetTime() - awaySince > 2700 and not InCombatLockdown() then
		ME:Print(("Your hearthstone is ready%s."):format(bind and bind ~= "" and (" (to " .. bind .. ")") or ""))
	end
	hearthWas = left
end
X.HearthCheck = hearthCheck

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

-- The cheapest stack you would not miss: junk or old gear first; with
-- none, the lowest-value stack that would only be sold anyway (vendor,
-- auction or disenchant, green at most). Never quest items, goals, ignored
-- items, upgrades or things you use; an item never seen at auction only
-- when it is white or grey and sells to a vendor.
local SELLABLE = { Vendor = true, ["Old gear"] = true, Auction = true, Disenchant = true }
function X:Cheapest()
	if not ME.Bags then return nil end
	local junk, any, plain
	for _, it in ipairs(ME.Bags:Scan()) do
		local q = it.info.quality or 1
		if (it.verdict == "Vendor" or it.verdict == "Old gear") and q <= 1 then
			local worth = it.vendor * it.count
			if not junk or worth < junk.worth then junk = it junk.worth = worth end
		elseif SELLABLE[it.verdict] and q <= 2 then
			local worth = it.value or 0
			if not any or worth < any.worth then any = it any.worth = worth end
		elseif it.verdict == "No price" and q <= 1 and it.vendor > 0 then
			-- No auction data (no TSM/Auctionator): plain goods by vendor price.
			local worth = it.vendor * it.count
			if not plain or worth < plain.worth then plain = it plain.worth = worth end
		end
	end
	if junk then junk.junk = true end
	return junk or any or plain
end

-- Destroying: DeleteCursorItem works only from a press (a click or a key
-- binding), as the game's own delete dialog uses it, so "Destroy it" (or
-- the "Bags full: destroy" binding) picks the item up and destroys it in
-- that press, as Polestar's bag button does. If the game refuses (it once
-- blocked this), the item is already on the cursor: you click the ground
-- and the game asks to confirm, and from then on the helper goes that way.
-- Once the item is gone, what did not fit is looted. Closing the loot,
-- combat, Esc or 20 seconds put an item on the cursor back.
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
	helper.card = FX.Card(helper, 1, 0.55, 0.2)
	helper.iconFrame = CreateFrame("Frame", nil, helper)
	helper.iconFrame:SetSize(ICON, ICON)
	helper.iconFrame:SetPoint("TOPLEFT", PAD + 3, -PAD)
	helper.icon = helper.iconFrame:CreateTexture(nil, "ARTWORK")
	helper.icon:SetAllPoints()
	helper.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	helper.glow = FX.Glow(helper.iconFrame)
	helper.check = helper.iconFrame:CreateTexture(nil, "OVERLAY")
	helper.check:SetSize(ICON * 0.8, ICON * 0.8)
	helper.check:SetPoint("CENTER")
	helper.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
	helper.check:Hide()
	helper.checkPop = FX.Pop(helper.iconFrame, 0.55, 0.2)
	helper.blink = FX.Blink(helper.card.stripe)
	helper.title = helper:CreateFontString(nil, "OVERLAY")
	FX.Font(helper.title, 13, "OUTLINE")
	helper.title:SetTextColor(1, 0.75, 0.4)
	helper.title:SetPoint("TOPLEFT", helper.iconFrame, "TOPRIGHT", 10, 0)
	helper.title:SetPoint("RIGHT", -PAD, 0)
	helper.title:SetJustifyH("LEFT")
	helper.title:SetText("Bags full")
	helper.text = helper:CreateFontString(nil, "OVERLAY")
	FX.Font(helper.text, 11)
	helper.text:SetTextColor(0.88, 0.88, 0.92)
	helper.text:SetPoint("TOPLEFT", helper.title, "BOTTOMLEFT", 0, -4)
	helper.text:SetWidth(W - PAD * 2 - ICON - 13)
	helper.text:SetJustifyH("LEFT")
	helper.text:SetJustifyV("TOP")
	if helper.text.SetWordWrap then helper.text:SetWordWrap(true) end
	local BW, GAP = 140, 10
	local function button(text, x, onClick)
		local b = CreateFrame("Button", nil, helper)
		b:SetSize(BW, 22)
		b:SetPoint("BOTTOMLEFT", x, PAD)
		local bbg = FX.Gradient(b:CreateTexture(nil, "BACKGROUND"), "VERTICAL", 0.09, 0.09, 0.14, 0.95, 0.17, 0.17, 0.25, 0.95)
		bbg:SetAllPoints()
		FX.Border(b, 1, 0.55, 0.42, 0.28, 1)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(1, 1, 1, 0.1)
		b.text = b:CreateFontString(nil, "OVERLAY")
		FX.Font(b.text, 11)
		b.text:SetPoint("CENTER")
		b.text:SetText(text)
		b:SetScript("OnClick", onClick)
		return b
	end
	local left = (W - BW * 2 - GAP) / 2
	helper.destroy = button("Destroy it", left, function() X.Destroy() end)
	helper.close = button("Not now", left + BW + GAP, function()
		if waitingFor and G("ClearCursor") then ClearCursor() end
		waitingFor = nil
		helper:Hide()
	end)
	-- Puts the item on your cursor (only if the same item is still in its slot).
	function X.PickUp()
		local it = helper.item
		local C = G("C_Container")
		if not it or InCombatLockdown() or not (C and C.PickupContainerItem) then helper:Hide() return end
		-- Only if the same item is still in that slot.
		local now = ME.Try(C.GetContainerItemInfo, it.bag, it.slot)
		if type(now) ~= "table" or now.hyperlink ~= it.link then helper:Hide() return end
		if G("ClearCursor") then ClearCursor() end
		pcall(C.PickupContainerItem, it.bag, it.slot)
		if not (G("GetCursorInfo") and GetCursorInfo()) then
			-- The game would not hand it over: point at it in the bags instead.
			X.GlowSlot(it.bag, it.slot)
			helper.title:SetText("Drag it out of your bags")
			helper.text:SetText(("%s is glowing in your bags. Drag it onto the ground and confirm to destroy it."):format(it.link))
			helper.destroy:Hide()
			X.FitHelper()
			waitingFor = { bag = it.bag, slot = it.slot, link = it.link, at = GetTime() }
			return
		end
		X.Ground(it)
	end
	-- The item is on the cursor: you click the ground and confirm.
	function X.Ground(it)
		local w = { bag = it.bag, slot = it.slot, link = it.link, at = GetTime() }
		waitingFor = w
		helper.title:SetText("Click the ground to destroy it")
		helper.text:SetText(("%s%s is on your cursor%s. Click anywhere in the world and confirm; what did not fit is then looted.\n|cff888888Right-click, Esc or closing the loot puts it back.|r"):format(
			it.count > 1 and (it.count .. "x ") or "", it.link, it.junk and "" or (" (no junk left: the cheapest thing you would sell, " .. Value.Money(it.worth) .. ")")))
		helper.destroy:Hide()
		helper.close.text:SetText("Put it back")
		X.FitHelper()
		-- Not taken up within 20 seconds: back into the bag.
		C_Timer.After(20, function()
			if waitingFor == w and G("GetCursorInfo") and GetCursorInfo() then
				ClearCursor()
				waitingFor = nil
				helper:Hide()
			end
		end)
	end
	-- One press: pick it up and destroy it (only from a click or the binding).
	function X.Destroy()
		local it = helper.item
		local C = G("C_Container")
		if not (it and helper:IsShown()) or InCombatLockdown() or not (C and C.PickupContainerItem) then return end
		if db().bagsFullBlocked or not G("DeleteCursorItem") then X.PickUp() return end
		local now = ME.Try(C.GetContainerItemInfo, it.bag, it.slot)
		if type(now) ~= "table" or now.hyperlink ~= it.link then helper:Hide() return end
		local function onCursor() return (G("CursorHasItem") and CursorHasItem()) or (G("GetCursorInfo") and GetCursorInfo()) end
		if onCursor() then ClearCursor() end
		C.PickupContainerItem(it.bag, it.slot)
		if not onCursor() then X.PickUp() return end
		waitingFor = { bag = it.bag, slot = it.slot, link = it.link, at = GetTime() }
		DeleteCursorItem()
		if onCursor() then
			-- The game would not let the add-on destroy it: click the ground instead.
			db().bagsFullBlocked = true
			X.Ground(it)
		end
	end
	-- Loot closed or combat started while it is on the cursor: put it back.
	local function putBack()
		if not waitingFor then return end
		if G("GetCursorInfo") and GetCursorInfo() and G("ClearCursor") then ClearCursor() end
		waitingFor = nil
		helper:Hide()
	end
	ME:On("LOOT_CLOSED", function() C_Timer.After(0.5, function() if waitingFor and not (G("StaticPopup_Visible") and StaticPopup_Visible("DELETE_ITEM")) then putBack() end end) end)
	ME:On("PLAYER_REGEN_DISABLED", putBack)
	helper:SetScript("OnHide", function()
		waitingFor = nil
		helper.glow:Stop()
		X.GlowSlot(nil)
	end)
	-- The item left its slot (destroyed after the game's confirm): loot the rest.
	ME:On("BAG_UPDATE_DELAYED", function()
		local w = waitingFor
		if not w then return end
		local C = G("C_Container")
		local info = C and ME.Try(C.GetContainerItemInfo, w.bag, w.slot)
		local cursor = G("GetCursorInfo") and GetCursorInfo()
		if type(info) ~= "table" and not cursor then
			waitingFor = nil
			X.GlowSlot(nil)
			ME:Print(("Destroyed %s to make room."):format(w.link))
			C_Timer.After(0.2, lootRest)
			-- Success: green accent, a tick that pops in, then fade away.
			helper.glow:Stop()
			helper.card:SetAccent(0.42, 0.85, 0.6)
			helper.title:SetText("Bag slot freed")
			helper.title:SetTextColor(0.5, 1, 0.65)
			helper.text:SetText("Looting what did not fit.")
			helper.icon:SetDesaturated(true)
			helper.check:Show()
			helper.checkPop:Play()
			helper.blink:Play()
			helper.destroy:Hide()
			helper.close:Hide()
			X.FitHelper()
			C_Timer.After(1.6, function() if not waitingFor then helper:Hide() end end)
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
	helper.icon:SetDesaturated(false)
	helper.check:Hide()
	helper.card:SetAccent(1, 0.55, 0.2)
	helper.title:SetTextColor(1, 0.75, 0.4)
	helper.close:Show()
	helper.title:SetText("Bags full")
	helper.text:SetText(("Make room by destroying %s%s?\n|cff888888%s|r"):format(
		it.count > 1 and (it.count .. "x ") or "", it.link,
		it.junk and ("Worth %s at a vendor, the cheapest junk you carry."):format(Value.Money(it.worth))
			or ("No junk left: the cheapest thing you would sell (%s)."):format(Value.Money(it.worth))))
	helper.destroy:Show()
	helper.close.text:SetText("Not now")
	X.FitHelper()
	helper:Show()
	FX.SlideIn(helper, 12)
	helper.glow:Start(1, 0.6, 0.25)
	helper.destroy.text:SetText(db().bagsFullBlocked and "Pick it up" or "Destroy it")
end

-- Glows the item's slot in the game's own bag windows (bag, slot), or
-- clears it (nil). Other bag addons draw their own buttons; there the
-- window's text names the item instead.
local slotGlow
function X.GlowSlot(bag, slot)
	if slotGlow then slotGlow:Stop() slotGlow:Hide() end
	if not bag then return end
	local button
	for i = 1, 13 do
		local f = G("ContainerFrame" .. i)
		if f and f.IsShown and f:IsShown() and f.GetID and f:GetID() == bag then
			for j = 1, 40 do
				local b = G(f:GetName() .. "Item" .. j)
				if b and b.GetID and b:GetID() == slot then button = b break end
			end
		end
		if button then break end
	end
	if not button then return end
	if not slotGlow then
		-- Built on a slot-sized frame: the glow sizes its art from its parent.
		local size = CreateFrame("Frame")
		size:SetSize(37, 37)
		slotGlow = FX.Glow(size)
	end
	slotGlow:SetParent(button)
	slotGlow:ClearAllPoints()
	slotGlow:SetPoint("TOPLEFT", button, "TOPLEFT", -8, 8)
	slotGlow:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 8, -8)
	slotGlow:SetFrameLevel(button:GetFrameLevel() + 5)
	slotGlow:Start(1, 0.6, 0.25)
end

X.StartFlight, X.EndFlight, X.Routes = startFlight, endFlight, routes

function X:ApplySettings()
	self:ApplyErrorFilter()
end

function X:Describe()
	local parts = {}
	local function state(key, label, feature)
		local other = ME.Providers:Yield(feature)
		parts[#parts + 1] = ("%s %s"):format(label, other and ("(" .. other .. " does it)") or (db()[key] and "on" or "off"))
	end
	state("hideErrors", "error filter", "hideErrors")
	state("gossip", "skip chatter", "gossip")
	state("flightTimer", "flight timer", "flight")
	state("durability", "durability", "durability")
	state("bagsFull", "bags-full helper", "bagsFull")
	parts[#parts + 1] = "supplies " .. (X:SuppliesText() or "none")
	local hs = X:HearthText()
	if hs then parts[#parts + 1] = "hearthstone " .. hs end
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
	ME:On("MERCHANT_SHOW", learnRepairRate)
	-- Supplies: a moment after the bags settle, and after a fight.
	local supplyPending
	local function laterSupplies()
		if supplyPending then return end
		supplyPending = true
		C_Timer.After(2, function() supplyPending = false ME.Call("Extras supplies", suppliesCheck) end)
	end
	ME:On("BAG_UPDATE_DELAYED", laterSupplies)
	ME:On("PLAYER_REGEN_ENABLED", laterSupplies)
	C_Timer.After(10, laterSupplies)
	C_Timer.NewTicker(30, function() ME.Call("Extras hearthstone", hearthCheck) end)
	C_Timer.After(3, function() X:ApplyErrorFilter() end)
end
