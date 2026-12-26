-- MageEverything: small leveling conveniences at vendors.
local _, ME = ...
local QoL = ME:NewModule("QoL")

local function money(copper)
	if C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString then
		local s = ME.Try(C_CurrencyInfo.GetCoinTextureString, copper)
		if s then return s end
	end
	return ("%dg %ds %dc"):format(copper / 10000, (copper % 10000) / 100, copper % 100)
end

local function G(name) return rawget(_G, name) end

---------------------------------------------------------------------------
-- Buttons on the game's windows (the vendor, the mailbox)
---------------------------------------------------------------------------
-- A small button just below the window's bottom-right corner, outside it,
-- so it covers none of the game's buttons or those other addons put inside
-- the window. Buttons other addons are known to put near there are looked
-- for, and ours moves left past any it would touch. Built only when the
-- window exists (a replaced window without it: no button).
local function overlaps(a, b)
	if not (a and b and a.GetRect and b.GetRect and b.IsShown and b:IsShown()) then return false end
	local al, ab, aw, ah = a:GetRect()
	local bl, bb, bw, bh = b:GetRect()
	for _, v in ipairs({ al or 0, ab or 0, aw or 0, ah or 0, bl or 0, bb or 0, bw or 0, bh or 0 }) do
		if ME.issecret(v) then return false end
	end
	if not (al and ab and aw and ah and bl and bb and bw and bh) then return false end
	return al < bl + bw and bl < al + aw and ab < bb + bh and bb < ab + ah
end
QoL.Overlaps = overlaps

function QoL.WindowButton(name, parent, text, width, avoid)
	if type(parent) ~= "table" or not parent.GetObjectType then return nil end
	local holder = CreateFrame("Frame", name, parent)
	holder:SetSize(width or 100, 22)
	holder:SetFrameLevel((ME.Plain(parent:GetFrameLevel(), 1) or 1) + 5)
	local b = ME.FX.Button(holder, text, width or 100, 22)
	b:SetAllPoints()
	holder.button = b
	holder.avoid = avoid or {}
	function holder:Place()
		local x = -6
		self:ClearAllPoints()
		self:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", x, -3)
		for _ = 1, 4 do
			local hit
			for _, other in ipairs(self.avoid) do
				local f = G(other)
				if type(f) == "table" and f ~= self and overlaps(self, f) then hit = f break end
			end
			if not hit then break end
			x = x - (ME.Plain(hit:GetWidth(), 0) or 0) - 6
			self:ClearAllPoints()
			self:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", x, -3)
		end
	end
	return holder
end

---------------------------------------------------------------------------
-- Selling junk: a click on "Sell junk" at a vendor, or by itself when you
-- turn that on. Grey items an auction addon prices well are kept back.
-- Items are sold a few at a time and each slot is checked again just
-- before it is sold, so another addon selling at the same moment (or an
-- item moved meanwhile) never causes a wrong sale or an error.
---------------------------------------------------------------------------
local merchantOpen = false
local sale -- the sale in progress
local junkButton, junkTooltip

local function bagRange()
	return 0, (tonumber(G("NUM_BAG_SLOTS")) or 4) + (tonumber(G("NUM_REAGENTBAG_SLOTS")) or 0)
end

-- Grey items to sell { bag, slot, id, link, count, value } and those kept.
function QoL:Junk()
	local C = G("C_Container")
	local list, kept = {}, {}
	if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return list, kept end
	kept = (ME.db.loot.keepJunk and ME.Loot) and ME.Loot:ValuableJunk() or {}
	local skip = {}
	for _, k in ipairs(kept) do skip[k.bag * 100 + k.slot] = true end
	local first, last = bagRange()
	for bag = first, last do
		for slot = 1, (ME.Try(C.GetContainerNumSlots, bag) or 0) do
			local item = ME.Try(C.GetContainerItemInfo, bag, slot)
			if type(item) == "table" and item.quality == 0 and not item.hasNoValue and not skip[bag * 100 + slot] then
				local info = item.hyperlink and ME.Value:Info(item.hyperlink)
				local count = item.stackCount or 1
				list[#list + 1] = { bag = bag, slot = slot, id = item.itemID, link = item.hyperlink, count = count,
					value = (info and info.vendor or 0) * count }
			end
		end
	end
	return list, kept
end

-- At a vendor: the game said so, and its window (when there is one: a
-- replaced window may not be called MerchantFrame) is still open.
local function atMerchant()
	if not merchantOpen then return false end
	local m = G("MerchantFrame")
	if type(m) ~= "table" or not m.IsShown then return true end
	return m:IsShown() and true or false
end

local function finishSale()
	local s = sale
	if not s then return end
	if s.ticker then s.ticker:Cancel() end
	sale = nil
	if s.sold > 0 then
		local what = {}
		for i = 1, math.min(3, #s.links) do what[#what + 1] = s.links[i] end
		local more = #s.links > 3 and (" and %d more"):format(#s.links - 3) or ""
		ME:Print(("Sold %d junk item%s for %s: %s%s."):format(s.sold, s.sold == 1 and "" or "s", ME.Value.Money(s.value), table.concat(what, ", "), more))
		ME:Fire("JUNK_SOLD", s.sold, s.value)
	elseif s.manual then
		ME:Print(s.gone and "Nothing left to sell: the junk was already sold." or "No junk to sell.")
	end
	QoL:UpdateJunkButton()
end

-- One step of the sale: up to a few slots, each checked again first.
local PER_STEP = 8
local function saleStep()
	local s = sale
	if not s then return end
	local C = G("C_Container")
	if not atMerchant() or not (C and C.UseContainerItem) then finishSale() return end
	local done = 0
	while s.i <= #s.list and done < PER_STEP do
		local e = s.list[s.i]
		s.i = s.i + 1
		local item = ME.Try(C.GetContainerItemInfo, e.bag, e.slot)
		if type(item) == "table" and item.itemID == e.id and item.quality == 0 and not item.isLocked then
			if pcall(C.UseContainerItem, e.bag, e.slot) then
				s.sold = s.sold + 1
				s.value = s.value + e.value
				if e.link then s.links[#s.links + 1] = e.link end
				done = done + 1
			end
		else
			s.gone = true -- sold or moved by something else meanwhile
		end
	end
	if s.i > #s.list then finishSale() end
end

-- manual: from a click (says so when there is nothing to sell).
function QoL:SellJunk(manual)
	if sale then return end
	if not atMerchant() then
		if manual then ME:Print("Open a vendor first: junk is sold there.") end
		return
	end
	local C, M = G("C_Container"), G("C_MerchantFrame")
	local list, kept = self:Junk()
	for _, k in ipairs(kept) do
		ME:Print(("Kept %s: worth %s on the auction house."):format(k.link, ME.Value.Money(k.auction)))
	end
	if not (C and C.UseContainerItem) then
		-- No way to sell one slot at a time: the game's own "sell all junk"
		-- (only when nothing is to be kept back).
		if #kept == 0 and M and M.SellAllJunkItems then
			local before = GetMoney() or 0
			pcall(M.SellAllJunkItems)
			ME.After(1, function()
				local got = (GetMoney() or 0) - before
				if got > 0 then ME:Print(("Sold your junk for %s."):format(ME.Value.Money(got))) end
				QoL:UpdateJunkButton()
			end)
		end
		return
	end
	sale = { list = list, i = 1, sold = 0, value = 0, links = {}, manual = manual }
	saleStep()
	if sale then sale.ticker = ME.NewTicker(0.2, function() ME.Call("QoL sell junk", saleStep) end) end
end

function QoL:UpdateJunkButton()
	local b = junkButton
	if not b then return end
	local show = atMerchant() and ME.db.qol.sellJunkButton ~= false and not ME.Providers:Yield("sellJunk")
	b:SetShown(show)
	if not show then return end
	local list = self:Junk()
	b.button:SetText(#list > 0 and ("Sell junk (%d)"):format(#list) or "Sell junk")
	b.button:SetEnabled(#list > 0 and not sale)
	b:Place()
	if GameTooltip.IsOwned and GameTooltip:IsOwned(b.button) then junkTooltip(b.button) end
end

junkTooltip = function(owner)
	GameTooltip:SetOwner(owner, "ANCHOR_TOP")
	GameTooltip:AddLine("Sell junk")
	local list, kept = QoL:Junk()
	local total = 0
	for _, e in ipairs(list) do total = total + e.value end
	if #list > 0 then
		GameTooltip:AddLine(("Sells %d grey item%s for about %s."):format(#list, #list == 1 and "" or "s", ME.Value.Money(total)), 1, 1, 1, true)
	else
		GameTooltip:AddLine("No grey items to sell.", 0.7, 0.7, 0.7)
	end
	for i, k in ipairs(kept) do
		if i > 4 then break end
		GameTooltip:AddDoubleLine("Kept: " .. k.link, ME.Value.Money(k.auction) .. " on the AH", 1, 1, 1, 0.6, 0.9, 0.6)
	end
	if ME.db.qol.sellJunk then GameTooltip:AddLine("Junk is also sold by itself when you open a vendor (Options).", 0.6, 0.6, 0.6, true) end
	GameTooltip:Show()
end

local function ensureJunkButton()
	if junkButton then return junkButton end
	-- Moves left past the vendor tabs and Scrap's button if it would touch them.
	junkButton = QoL.WindowButton("MageEverythingSellJunk", G("MerchantFrame"), "Sell junk", 104,
		{ "MerchantFrameTab2", "MerchantFrameTab1", "ScrapMerchantButton", "ScrapButton" })
	if not junkButton then return nil end
	local b = junkButton.button
	b:SetScript("OnClick", function() QoL:SellJunk(true) end)
	b:HookScript("OnEnter", function(self) junkTooltip(self) end)
	b:HookScript("OnLeave", function() GameTooltip:Hide() end)
	junkButton:Hide()
	return junkButton
end

---------------------------------------------------------------------------
-- Repairing at a vendor (when turned on). The cost is read again right
-- before repairing: if another addon repaired first, there is nothing left
-- to pay and nothing happens.
---------------------------------------------------------------------------
local function autoRepair()
	if not ME.db.qol.autoRepair or ME.Providers:Yield("autoRepair") then return end
	if not (G("CanMerchantRepair") and ME.Bool(CanMerchantRepair()) and G("GetRepairAllCost") and G("RepairAllItems")) then return end
	local cost, canRepair = GetRepairAllCost()
	cost = ME.Plain(cost)
	if not (ME.Bool(canRepair) and type(cost) == "number" and cost > 0 and cost <= (GetMoney() or 0)) then return end
	ME.Providers:Note("autoRepair")
	if pcall(RepairAllItems) then
		ME:Fire("REPAIRED", cost)
		ME:Print("Repaired for " .. money(cost) .. ".")
	end
end

function QoL:OnLogin()
	ME:On("MERCHANT_SHOW", function()
		merchantOpen = true
		autoRepair()
		ensureJunkButton()
		if ME.db.qol.sellJunk and not ME.Providers:Yield("sellJunk") then
			ME.Providers:Note("sellJunk")
			QoL:SellJunk(false)
		end
		QoL:UpdateJunkButton()
		-- The window's position settles a moment after it opens.
		ME.After(0.1, function() ME.Call("QoL junk button", function() QoL:UpdateJunkButton() end) end)
	end)
	ME:On("MERCHANT_CLOSED", function()
		merchantOpen = false
		if sale then finishSale() end
		if junkButton then
			if GameTooltip.IsOwned and GameTooltip:IsOwned(junkButton.button) then GameTooltip:Hide() end
			junkButton:Hide()
		end
	end)
	ME:On("BAG_UPDATE_DELAYED", function() if merchantOpen and not sale then QoL:UpdateJunkButton() end end)
	ME:Listen("PROVIDERS_CHANGED", function() QoL:UpdateJunkButton() end)
end

---------------------------------------------------------------------------
-- Gathering node icons. Addons cannot add effects to herbs or ore in the
-- world, but the game's own "interact" system can float an icon over the
-- herb, ore or object in front of you. This switches that on (and the
-- Interact Key with it), and puts your previous settings back when off.
---------------------------------------------------------------------------
local NODE_CVARS = { "softTargetInteract", "SoftTargetIconGameObject", "SoftTargetIconInteract",
	"SoftTargetLowPriorityIcons", "SoftTargetInteractRange", "SoftTargetInteractArc" }

local function getCVar(name)
	local get = (C_CVar and C_CVar.GetCVar) or GetCVar
	return get and ME.Try(get, name)
end
local function setCVar(name, value)
	local set = (C_CVar and C_CVar.SetCVar) or SetCVar
	if set then pcall(set, name, tostring(value)) end
end

-- What we have set this session. The settings are set when the option is
-- turned on (or at login with it on, or when one of our own values in the
-- options changes), not again after every outside change: OneForAll, another
-- addon or the game's own options may change them too, and we do not fight
-- over them. An outside change is noted once for /mage diag.
local applied = {}      -- icons = true, range = n, arc = true
local ourSetAt = -10    -- GetTime() of our last change (its CVAR_UPDATE is ours)
local outside           -- the first setting something else changed since
local function setOurs(name, value)
	ourSetAt = GetTime()
	setCVar(name, value)
end

-- The interact system marks NPCs as well as nodes (the nearest one you
-- could talk to becomes your "soft" target: not shown on the target frame,
-- not cleared by Escape). So ours is on only where nodes are the point: out
-- in the world with Herbalism or Mining learned, not in a rest area (towns,
-- inns, flight masters) or an instance unless you follow a route. Elsewhere
-- your own settings are back. The all-around arc is for live herb detection
-- and is used only while you follow a route.
function QoL.NodeIconsWanted()
	local db = ME.db.qol
	if not db.nodeIcons then return false, "off" end
	if db.nodeIconsEverywhere then return true end
	local G = ME.Gather
	if G and G.Learned and not (G.Learned("herb") or G.Learned("ore")) then return false, "no Herbalism or Mining" end
	local inside, kind = IsInInstance()
	if ME.Bool(inside) and ME.Plain(kind) ~= "none" then return false, "in an instance" end
	local following = ME.Routes and ME.Routes.Following and ME.Routes:Following()
	if not following and ME.Bool(IsResting()) then return false, "in a rest area" end
	if ME.Bool(UnitOnTaxi("player")) then return false, "on a flight" end
	return true
end
local function arcWanted()
	return ME.db.routes.liveNodes ~= false and ME.Routes and ME.Routes.Following and ME.Routes:Following() and true or false
end

-- Your own values, saved when the option was first turned on. The game
-- keeps these settings for the whole account, so they are kept that way too:
-- a profile reset, or a character with another profile, still finds them.
-- (Up to 1.43.0 each profile had its own copy.)
local function savedCVars()
	local r = ME.root
	if r.savedNodeCVars == nil then
		local mine = ME.db.qol.savedNodeCVars
		if type(mine) ~= "table" then
			for _, p in pairs(r.profiles or {}) do
				local q = type(p) == "table" and p.qol
				if type(q) == "table" and type(q.savedNodeCVars) == "table" then mine = q.savedNodeCVars break end
			end
		end
		if type(mine) == "table" then r.savedNodeCVars = CopyTable(mine) end
	end
	ME.db.qol.savedNodeCVars = nil
	return r.savedNodeCVars
end
local function forgetSaved()
	ME.root.savedNodeCVars = nil
	for _, p in pairs(ME.root.profiles or {}) do
		if type(p) == "table" and type(p.qol) == "table" then p.qol.savedNodeCVars = nil end
	end
end
-- Older versions saved fewer settings: what is missing comes back as the
-- game's default (the current value may be ours from a past session).
local function fillSaved(saved)
	local def = (C_CVar and C_CVar.GetCVarDefault) or G("GetCVarDefault")
	for _, name in ipairs(NODE_CVARS) do
		if saved[name] == nil and def then saved[name] = ME.Try(def, name) end
	end
end

local function restoreSaved(saved)
	fillSaved(saved)
	for name, value in pairs(saved) do
		if value ~= nil then setOurs(name, value) end
	end
end

-- force: set everything again (/mage herbicons).
function QoL:ApplyNodeIcons(force)
	local db = ME.db.qol
	if InCombatLockdown() then
		ME:AfterCombat(function() QoL:ApplyNodeIcons(force) end)
		return
	end
	-- OneForAll's node glow chosen for this job: leave the settings to it.
	if db.nodeIcons and ME.Providers:Yield("nodeIcons") then return end
	if force then wipe(applied) outside = nil end
	local saved = savedCVars()
	local wanted, why = QoL.NodeIconsWanted()
	QoL.nodePaused = db.nodeIcons and not wanted and why or nil
	if db.nodeIcons and not wanted then
		-- Paused here: your own settings, until you are out gathering again.
		-- (Also at login: the game keeps our values from the last session.)
		if saved and QoL.nodeState ~= "paused" then restoreSaved(saved) end
		QoL.nodeState = "paused"
		wipe(applied)
	elseif db.nodeIcons then
		QoL.nodeState = "on"
		if not saved then
			saved = {}
			for _, name in ipairs(NODE_CVARS) do saved[name] = getCVar(name) end
			ME.root.savedNodeCVars = saved
		end
		if not applied.icons then
			local any = (Enum.SoftTargetEnableFlags and Enum.SoftTargetEnableFlags.Any) or 3
			setOurs("softTargetInteract", any)
			setOurs("SoftTargetIconGameObject", 1)
			setOurs("SoftTargetIconInteract", 1)
			setOurs("SoftTargetLowPriorityIcons", 1)
			applied.icons = true
		end
		local range = db.nodeRange or 20
		if applied.range ~= range then
			setOurs("SoftTargetInteractRange", range)
			applied.range = range
		end
		-- Live herb detection: herbs beside the path are marked too, not
		-- only straight ahead. Set when it is turned on; put back when off.
		local live = arcWanted()
		if live and not applied.arc then
			setOurs("SoftTargetInteractArc", 2)
			applied.arc = true
		elseif not live and (applied.arc or not applied.arcChecked) then
			-- Also once per session: our all-around arc may be left from before.
			fillSaved(saved)
			local was = saved.SoftTargetInteractArc
			if was ~= nil and tostring(getCVar("SoftTargetInteractArc")) ~= tostring(was) then setOurs("SoftTargetInteractArc", was) end
			applied.arc = nil
		end
		applied.arcChecked = true
	elseif saved then
		-- Switched off, or a profile without it: your own settings are back.
		restoreSaved(saved)
		forgetSaved()
		QoL.nodeState = nil
		wipe(applied)
	end
end

function QoL:ApplySettings()
	self:ApplyNodeIcons()
end

-- The current values, for /mage diag (and what changed them, if not us).
function QoL:NodeCVarReport()
	local parts = {}
	for _, name in ipairs(NODE_CVARS) do parts[#parts + 1] = name .. "=" .. tostring(getCVar(name)) end
	if outside then parts[#parts + 1] = ("(%s was changed by something else since; left as it is, /mage herbicons sets ours again)"):format(outside) end
	if QoL.nodePaused then parts[#parts + 1] = ("(ours paused: %s, your own settings are in use)"):format(QoL.nodePaused) end
	return table.concat(parts, " ")
end

local login = QoL.OnLogin
function QoL:OnLogin()
	login(self)
	if ME.db.qol.nodeIcons or savedCVars() then self:ApplyNodeIcons() end
	-- On and off as you come and go (rest areas, instances, flights, routes).
	local function again() if ME.db.qol.nodeIcons then QoL:ApplyNodeIcons() end end
	for _, ev in ipairs({ "PLAYER_UPDATE_RESTING", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_CONTROL_GAINED", "PLAYER_CONTROL_LOST", "SKILL_LINES_CHANGED" }) do
		ME:On(ev, again)
	end
	ME.NewTicker(2, function() ME.Call("node icons", again) end)
	local watched = {}
	for _, n in ipairs(NODE_CVARS) do watched[n:lower()] = n end
	ME:On("CVAR_UPDATE", function(name)
		if not ME.db.qol.nodeIcons or not applied.icons or type(name) ~= "string" or ME.issecret(name) then return end
		local n = watched[name:lower()]
		if n and not outside and GetTime() - ourSetAt > 1 then outside = n end
	end)
end
