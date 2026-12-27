-- ClassEverything: the ten dearest herbs (or ores), always in view.
--
-- A slim list that hangs from the gold bar (Loot.lua), so it moves, scales
-- and hides with it. The small tab on the bar's lower edge opens and closes
-- it; so do /ce top, the bar's right-click menu and the options. It shows
-- the same prices as the price tables (Market.lua): your auction scan while
-- fresh, else TSM, else Auctionator, and how each stands against its usual.
-- Items with only a vendor price are left out.
local ME = ClassEverything
local Top = ME:NewModule("TopPrices")
local FX = ME.FX

local ROWS, ROW_H, HEAD_H, TAB_H = 10, 16, 20, 11
local KINDS = {
	herb = { title = "Herbs", other = "ore", accent = { 0.35, 0.8, 0.45 } },
	ore = { title = "Ore and gems", other = "herb", accent = { 0.95, 0.6, 0.3 } },
}
local bar, tab, panel
local above = false

local function db() return ME.db.loot end
local function kind() return db().topKind == 2 and "ore" or "herb" end
function Top:On() return db().top ~= false end

-- The list: the dearest first, only what has an auction price.
function Top.List(k, mine)
	local list = {}
	for _, sec in ipairs(ME.Market.Sections(k)) do
		for _, id in ipairs(sec[2]) do
			local e = ME.Market.Entry(id)
			if e.auction and (not mine or e.canGather) then list[#list + 1] = e end
		end
	end
	table.sort(list, function(a, b)
		if a.auction ~= b.auction then return a.auction > b.auction end
		return a.name < b.name
	end)
	for i = #list, ROWS + 1, -1 do list[i] = nil end
	return list
end

-- Room the list takes next to the bar: below it, above it (the loot feed
-- starts past it).
function Top:Space()
	if not tab or not tab:IsShown() then return 0, 0 end
	local h = panel and panel:IsShown() and panel:GetHeight() + 2 or 0
	if above then return TAB_H, h end
	return TAB_H + h, 0
end

local function place()
	local s = bar:GetEffectiveScale() or 1
	local b, t = bar:GetBottom(), bar:GetTop()
	local screen = (UIParent:GetTop() or 768) * (UIParent:GetEffectiveScale() or 1)
	local tall = (panel:GetHeight() + TAB_H + 2) * s
	-- Below, unless only above has the room.
	above = b ~= nil and t ~= nil and b * s < tall and screen - t * s >= tall
	panel:ClearAllPoints()
	if above then panel:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 2)
	else panel:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -TAB_H) end
end

local function drawTab()
	local on = Top:On()
	local a = KINDS[kind()].accent
	tab.arrow:SetTexture(on and "Interface\\Buttons\\Arrow-Up-Up" or "Interface\\Buttons\\Arrow-Down-Up")
	tab.arrow:SetVertexColor(a[1], a[2], a[3])
	tab.edge:SetColorTexture(a[1], a[2], a[3], 0.8)
end

local function text(parent, size, justify)
	local t = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(t, size)
	t:SetWordWrap(false)
	t:SetJustifyH(justify)
	return t
end

local function build()
	panel = CreateFrame("Frame", "ClassEverythingTopPrices", bar)
	panel:SetSize(bar:GetWidth(), HEAD_H + ROWS * ROW_H + 5)
	panel.card = FX.Card(panel, 0.35, 0.8, 0.45)
	-- Heading: click for the full table, right-click for herbs / ore.
	local h = CreateFrame("Button", nil, panel)
	h:SetPoint("TOPLEFT", 3, 0)
	h:SetPoint("TOPRIGHT")
	h:SetHeight(HEAD_H)
	h:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	h.title = text(h, 11, "LEFT")
	h.title:SetPoint("LEFT", 7, 0)
	h.asOf = text(h, 10, "RIGHT")
	h.asOf:SetPoint("RIGHT", -8, 0)
	h.asOf:SetTextColor(0.6, 0.6, 0.65)
	h:SetScript("OnClick", function(_, button)
		if button == "RightButton" then Top:SetKind(KINDS[kind()].other) else ME.Market:Toggle(kind()) end
	end)
	h:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(("Top %d: %s"):format(ROWS, KINDS[kind()].title:lower()), 1, 0.82, 0)
		GameTooltip:AddLine("Price each: your last auction scan while it is fresh, else TSM, else Auctionator. The percentage is against the usual price.", 1, 1, 1, true)
		GameTooltip:AddLine(("Click: the full price table. Right-click: %s. The tab under the gold bar closes this list."):format(KINDS[KINDS[kind()].other].title:lower()), 0.6, 0.6, 0.6, true)
		GameTooltip:Show()
	end)
	h:SetScript("OnLeave", function() GameTooltip:Hide() end)
	panel.head = h
	panel.rows = {}
	for i = 1, ROWS do
		local r = CreateFrame("Button", nil, panel)
		r:SetSize(panel:GetWidth() - 4, ROW_H)
		r:SetPoint("TOPLEFT", 3, -HEAD_H - (i - 1) * ROW_H)
		FX.RowHighlight(r, 0.9, 0.73, 0.4)
		r.icon = r:CreateTexture(nil, "ARTWORK")
		r.icon:SetSize(13, 13)
		r.icon:SetPoint("LEFT", 7, 0)
		r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		r.change = text(r, 10, "RIGHT")
		r.change:SetPoint("RIGHT", -7, 0)
		r.change:SetWidth(34)
		r.price = text(r, 11, "RIGHT")
		r.price:SetPoint("RIGHT", r.change, "LEFT", -2, 0)
		r.price:SetWidth(54)
		r.name = text(r, 11, "LEFT")
		r.name:SetPoint("LEFT", r.icon, "RIGHT", 5, 0)
		r.name:SetPoint("RIGHT", r.price, "LEFT", -4, 0)
		r:SetScript("OnEnter", function(self) ME.Market.RowTip(self) end)
		r:SetScript("OnLeave", function() GameTooltip:Hide() end)
		r:SetScript("OnClick", function() ME.Market:Toggle(kind()) end)
		panel.rows[i] = r
	end
	panel.empty = text(panel, 11, "LEFT")
	panel.empty:SetWordWrap(true)
	panel.empty:SetPoint("TOPLEFT", 10, -HEAD_H - 3)
	panel.empty:SetPoint("RIGHT", -8, 0)
	panel.empty:SetTextColor(0.75, 0.75, 0.8)
end

function Top:Refresh()
	if not bar then return end
	drawTab()
	if not self:On() then
		if panel then panel:Hide() end
		return
	end
	if not panel then build() end
	local k = kind()
	local list = Top.List(k, db().topMine)
	panel.card:SetAccent(unpack(KINDS[k].accent))
	panel.head.title:SetText(("|cffffd100Top %d|r  %s"):format(ROWS, KINDS[k].title))
	-- How old the newest of these prices is.
	local scan, other
	for _, e in ipairs(list) do
		if e.source == "scan" then scan = math.min(scan or e.scanAge, e.scanAge) else other = other or e.source end
	end
	panel.head.asOf:SetText(scan and ("scan " .. ME.HerbPrices.AgeText(scan)) or other or "")
	for i, r in ipairs(panel.rows) do
		local e = list[i]
		r.e = e
		r:SetShown(e ~= nil)
		if e then
			r.icon:SetTexture(e.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
			-- A long name steps down a size before it is cut short.
			for size = 11, 9, -1 do
				FX.Font(r.name, size)
				r.name:SetText(e.name)
				if (ME.Plain(r.name:GetStringWidth()) or 0) <= panel:GetWidth() - 4 - 25 - 34 - 7 - 54 - 6 then break end
			end
			local lit = e.canGather and 1 or 0.62
			r.name:SetTextColor(lit, lit, lit)
			r.price:SetText(ME.Market.Coins(e.auction))
			r.price:SetTextColor(1, e.dumped and 0.7 or 1, e.dumped and 0.3 or 1)
			local c = e.change
			r.change:SetText(c and ("%s%d%%"):format(math.abs(c) < 0.005 and "" or c > 0 and "+" or "-", math.min(999, math.abs(c) * 100 + 0.5)) or "")
			if not c or math.abs(c) < 0.05 then r.change:SetTextColor(0.65, 0.65, 0.65)
			elseif c > 0 then r.change:SetTextColor(0.35, 1, 0.45)
			else r.change:SetTextColor(1, 0.45, 0.4) end
		end
	end
	panel.empty:SetShown(#list == 0)
	panel.empty:SetText(#list == 0 and (db().topMine and "No auction price for anything you can gather yet." or "No auction prices yet: scan at the auction house, or load TSM's.") or "")
	panel:SetHeight(HEAD_H + (#list == 0 and 32 or #list * ROW_H) + 5)
	place()
	panel:Show()
end

function Top:Set(on)
	db().top = on and true or false
	self:Refresh()
end
function Top:Toggle() self:Set(not self:On()) end
function Top:SetKind(k)
	if not KINDS[k] then return end
	db().topKind = k == "ore" and 2 or 1
	if k == "ore" then ME.root.marketOre = true end -- auction scans cover ore from now on
	self:Set(true)
end
function Top:ApplySettings() self:Refresh() end

-- /ce top [on | off | herbs | ore]
function Top:Command(arg)
	if arg == "on" or arg == "off" then self:Set(arg == "on")
	elseif arg == "herbs" or arg == "herb" then self:SetKind("herb")
	elseif arg == "ore" then self:SetKind("ore")
	else self:Toggle() end
	if not bar:IsVisible() then
		ME:Print("The top 10 hangs below the gold bar, which is hidden now: switch 'Loot: session gold bar' on in /ce options.")
	elseif not self:On() then
		ME:Print("Top 10 prices off. /ce top, or the small tab under the gold bar, brings them back.")
	end
end

-- Changes are gathered up; nothing is worked out while it is closed, hidden
-- or in a fight (it catches up right after).
local queued, stale
local function later()
	if queued or not Top:On() then return end
	queued = true
	ME.After(0.5, function()
		queued = false
		if InCombatLockdown() then stale = true
		elseif bar:IsVisible() then Top:Refresh() end
	end)
end

function Top:OnLogin()
	bar = ME.Loot.Bar()
	if not bar then return end
	tab = CreateFrame("Button", "ClassEverythingTopPricesTab", bar)
	tab:SetSize(40, TAB_H)
	tab:SetPoint("TOP", bar, "BOTTOM", 0, 0)
	tab.bg = tab:CreateTexture(nil, "BACKGROUND")
	tab.bg:SetAllPoints()
	tab.bg:SetColorTexture(0.05, 0.06, 0.1, 0.95)
	tab.edge = tab:CreateTexture(nil, "BORDER")
	tab.edge:SetPoint("BOTTOMLEFT")
	tab.edge:SetPoint("BOTTOMRIGHT")
	tab.edge:SetHeight(1)
	tab.arrow = tab:CreateTexture(nil, "ARTWORK")
	tab.arrow:SetSize(12, 12)
	tab.arrow:SetPoint("CENTER")
	FX.RowHighlight(tab, 0.9, 0.73, 0.4)
	tab:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	tab:SetScript("OnClick", function(_, button)
		GameTooltip:Hide()
		if button == "RightButton" then Top:SetKind(KINDS[kind()].other) else Top:Toggle() end
	end)
	tab:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(Top:On() and "Close the top 10 prices" or "Show the top 10 prices", 1, 0.82, 0)
		GameTooltip:AddLine(("Right-click: %s. Also /ce top."):format(KINDS[KINDS[kind()].other].title:lower()), 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	tab:SetScript("OnLeave", function() GameTooltip:Hide() end)
	bar:HookScript("OnShow", later)
	bar:HookScript("OnDragStop", function() if panel and panel:IsShown() then place() end end)
	ME:Listen("HERB_PRICES_UPDATED", later)
	ME:Listen("PROVIDERS_CHANGED", later)
	ME:On("PLAYER_REGEN_ENABLED", function() if stale then stale = nil later() end end)
	ME:On("GET_ITEM_INFO_RECEIVED", function() if panel and panel:IsVisible() then later() end end)
	ME.NewTicker(60, later)
	drawTab()
	-- Other add-ons' prices are in once the login rush is over.
	ME.After(3, later)
end
