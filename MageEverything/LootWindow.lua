-- MageEverything: the loot window (/mage loot, or click the gold bar).
-- Tabs: Session, Last kills, Mobs, Dungeon, Party. Each tab is a list of
-- rows (text left, value right); the mouse wheel scrolls; hovering a row
-- with an item or a mob shows its tooltip.
local _, ME = ...
local Win = ME:NewModule("LootWindow")
local FX = ME.FX
local Value = ME.Value

local ROWS, ROW_H, W = 18, 16, 460
local TABS = { "Session", "Last kills", "Mobs", "Dungeon", "Party" }

local frame, rows, tabButtons = nil, {}, {}
local current, offset, list = 1, 0, {}
local zoneOnly = true

local function money(v) return Value.Money(v) end
local function zone() return (rawget(_G, "GetZoneText") and GetZoneText()) or nil end

---------------------------------------------------------------------------
-- What each tab lists. A row: { left, right, r, g, b, link =, mob =, indent = }
---------------------------------------------------------------------------
local build = {}

build[1] = function(out)
	local L, F = ME.Loot, ME.Farm
	local s = L.session
	out[#out + 1] = { "Coin looted", money(s.coin) }
	out[#out + 1] = { ("Items looted (%d)"):format(s.count), money(s.items) }
	out[#out + 1] = { "Total", money(s.coin + s.items), 1, 0.82, 0 }
	out[#out + 1] = { "Per hour", money(L:PerHour()), 1, 0.82, 0 }
	out[#out + 1] = { "Session length", ME.Dungeon.Clock(L:Elapsed()) }
	out[#out + 1] = { "Kills this session", tostring(s.kills) }
	if s.kills > 0 then
		out[#out + 1] = { "Value per kill", money((s.coin + s.items) / s.kills) }
		out[#out + 1] = { "Kills since a green or better dropped", tostring(s.sinceGreen) }
	end
	local free = ME.Chores and ME.Chores.FreeSlots and ME.Chores.FreeSlots()
	if free then out[#out + 1] = { "Free bag slots", tostring(free), free <= 2 and 1 or 1, free <= 2 and 0.4 or 1, free <= 2 and 0.3 or 1 } end
	out[#out + 1] = { " " }
	out[#out + 1] = { "Best drops", "", 1, 0.82, 0 }
	if #s.drops == 0 then out[#out + 1] = { "  nothing yet", "", 0.6, 0.6, 0.6 } end
	for _, d in ipairs(s.drops) do
		out[#out + 1] = { ("  %s%s"):format(d.qty > 1 and (d.qty .. "x ") or "", d.link), ("%s  |cff888888%s|r"):format(money(d.value), d.source), link = d.link }
	end
	out[#out + 1] = { " " }
	out[#out + 1] = { Value:Describe(), "", 0.6, 0.6, 0.6 }
end

build[2] = function(out)
	local F = ME.Farm
	if #F.recent == 0 then out[#out + 1] = { "Loot a kill and it shows here: what it dropped and what that is worth.", "", 0.6, 0.6, 0.6 } end
	for _, c in ipairs(F.recent) do
		local st = F:Stats(c.name)
		local avg = (st and st.kills >= 2) and ("  |cff888888avg %s|r"):format(money(st.perKill)) or ""
		out[#out + 1] = { c.name, money(c.coin + c.value) .. avg, 1, 0.82, 0, mob = c.name }
		if c.coin > 0 then out[#out + 1] = { "    coin", money(c.coin), 0.8, 0.8, 0.8 } end
		for _, it in ipairs(c.items) do
			out[#out + 1] = { ("    %s%s"):format(it.qty > 1 and (it.qty .. "x ") or "", it.link), money(it.value), link = it.link }
		end
	end
end

build[3] = function(out)
	local F = ME.Farm
	local z = zoneOnly and zone() or nil
	local ranking = F:Ranking(z, 1)
	out[#out + 1] = { z and ("Mobs in " .. z .. ", best gold per hour of fighting first") or "All mobs, best gold per hour of fighting first", "", 0.6, 0.6, 0.6 }
	if #ranking == 0 then out[#out + 1] = { "No kills recorded" .. (z and " in this zone" or "") .. " yet.", "", 0.6, 0.6, 0.6 } end
	for i, s in ipairs(ranking) do
		local right = money(s.perKill) .. " / kill"
		if s.secPerKill then right = right .. ("  %ds"):format(s.secPerKill + 0.5) end
		if s.perHour then right = right .. "  |cffffd100" .. money(s.perHour) .. " / h|r" end
		local _, r, g, b = F:Verdict(s.name)
		out[#out + 1] = { ("%d. %s  |cff888888x%d|r"):format(i, s.name, s.kills), right, r or 1, g or 1, b or 1, mob = s.name }
	end
end

build[4] = function(out)
	local D = ME.Dungeon
	local run = D.run or D.lastRun
	if run then
		out[#out + 1] = { D.run and "Run in progress" or "Last run", "", 1, 0.82, 0 }
		for _, l in ipairs(D:Summary(run)) do out[#out + 1] = { "  " .. l, "" } end
		if #run.bosses > 0 then out[#out + 1] = { "  Bosses: " .. table.concat(run.bosses, ", "), "", 0.8, 0.8, 0.8 } end
	else
		out[#out + 1] = { "Enter a dungeon and the run is tracked here: time, XP, bosses, your loot and the party's.", "", 0.6, 0.6, 0.6 }
	end
	out[#out + 1] = { ("Instances entered in the last hour: %d"):format(D:EnteredLastHour()), "", 0.8, 0.8, 0.8 }
	out[#out + 1] = { " " }
	out[#out + 1] = { "Earlier runs", "time    mine    XP", 1, 0.82, 0 }
	local runs = ME.Farm.Data().runs or {}
	if #runs == 0 then out[#out + 1] = { "  none yet", "", 0.6, 0.6, 0.6 } end
	for _, r in ipairs(runs) do
		out[#out + 1] = { ("  %s  |cff888888%s|r"):format(r.name, rawget(_G, "date") and date("%d %b", r.when) or ""),
			("%s    %s    %d"):format(D.Clock(r.dur), money(r.mine), r.xp or 0) }
	end
end

build[5] = function(out)
	local D = ME.Dungeon
	local shares = D:Shares()
	if #shares == 0 then
		out[#out + 1] = { "In a dungeon, everything each party member loots is listed here with its value.", "", 0.6, 0.6, 0.6 }
		return
	end
	local total = 0
	for _, s in ipairs(shares) do total = total + s.value end
	out[#out + 1] = { "Loot value by player (" .. ((D.run or D.lastRun).name or "run") .. ")", money(total), 1, 0.82, 0 }
	for _, s in ipairs(shares) do
		local pct = total > 0 and (" |cff888888%d%%|r"):format(s.value / total * 100 + 0.5) or ""
		out[#out + 1] = { ("%s  |cff888888%d items|r"):format(s.name, s.count), money(s.value) .. pct, 0.41, 0.8, 0.94 }
		for _, it in ipairs(s.items) do
			out[#out + 1] = { ("    %s%s"):format(it.qty > 1 and (it.qty .. "x ") or "", it.link), money(it.value), link = it.link }
		end
	end
end

---------------------------------------------------------------------------
-- The frame
---------------------------------------------------------------------------
local function mobTip(self, name)
	local F = ME.Farm
	local st, m = F:Stats(name)
	if not st then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine(name, 1, 0.82, 0)
	GameTooltip:AddDoubleLine("Kills / looted", ("%d / %d"):format(m.k, m.l), 1, 1, 1, 1, 1, 1)
	GameTooltip:AddDoubleLine("Coin / items", ("%s / %s"):format(money(st.coin), money(st.items)), 1, 1, 1, 1, 1, 1)
	GameTooltip:AddDoubleLine("Per kill", money(st.perKill), 1, 1, 1, 1, 1, 1)
	if st.secPerKill then GameTooltip:AddDoubleLine("Time per kill", ("%.0f s"):format(st.secPerKill), 1, 1, 1, 1, 1, 1) end
	if st.perHour then GameTooltip:AddDoubleLine("Gold per hour of fighting", money(st.perHour), 1, 1, 1, 1, 0.82, 0) end
	local verdict, r, g, b = F:Verdict(name)
	if verdict then GameTooltip:AddDoubleLine("Against your other mobs", verdict, 1, 1, 1, r, g, b) end
	local drops = F:Drops(name)
	if #drops > 0 then
		GameTooltip:AddLine("Drops (from your own loots)", 1, 0.82, 0)
		for i = 1, math.min(12, #drops) do
			local d = drops[i]
			local info = Value:Info(d.id)
			GameTooltip:AddDoubleLine("  " .. (info and info.name or ("item " .. d.id)), ("%d%%  x%.1f"):format(d.rate * 100 + 0.5, d.avg), 1, 1, 1, 0.8, 0.8, 0.8)
		end
	end
	GameTooltip:Show()
end

local function tabButton(parent, text, width)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width, 20)
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAllPoints()
	b.border = FX.Border(b, 1, 0.3, 0.3, 0.4, 1)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	b.text:SetPoint("CENTER")
	b.text:SetText(text)
	function b:SetSelected(on)
		local t = FX.Theme()
		if on then
			self.bg:SetColorTexture(t.r * 0.35, t.g * 0.35, t.b * 0.35, 0.95)
			self.border:SetColor(t.r, t.g, t.b, 1)
		else
			self.bg:SetColorTexture(0.12, 0.12, 0.18, 0.95)
			self.border:SetColor(0.3, 0.3, 0.4, 1)
		end
	end
	return b
end

local function draw()
	local max = math.max(0, #list - ROWS)
	offset = math.max(0, math.min(max, offset))
	for i = 1, ROWS do
		local row, item = rows[i], list[i + offset]
		row.item = item
		if item then
			row.left:SetText(item[1] or "")
			row.right:SetText(item[2] or "")
			row.left:SetTextColor(item[3] or 1, item[4] or 1, item[5] or 1)
			row:Show()
		else
			row:Hide()
		end
	end
	frame.more:SetText(max > 0 and ("%d-%d of %d  (mouse wheel)"):format(offset + 1, math.min(#list, offset + ROWS), #list) or "")
end

function Win:Refresh()
	if not frame or not frame:IsShown() then return end
	list = {}
	build[current](list)
	for i, b in ipairs(tabButtons) do b:SetSelected(i == current) end
	frame.zoneBtn:SetShown(current == 3)
	frame.zoneBtn.text:SetText(zoneOnly and "Showing: this zone" or "Showing: everywhere")
	frame.resetBtn:SetShown(current == 3)
	frame.reportBtn:SetShown(current == 4 or current == 5)
	draw()
end

function Win:Select(i)
	current, offset = i, 0
	self:Refresh()
end

local function create()
	frame = CreateFrame("Frame", "MageEverythingLootWindow", UIParent)
	frame:SetSize(W, 86 + ROWS * ROW_H)
	frame:SetFrameStrata("HIGH")
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local p, _, rp, x, y = self:GetPoint(1)
		if p then ME.db.pos.lootwindow = { p, rp, x, y } end
	end)
	ME:RestorePosition(frame, "lootwindow", "CENTER", 260, 40)
	if UISpecialFrames then table.insert(UISpecialFrames, "MageEverythingLootWindow") end
	local bg = frame:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.035, 0.04, 0.085, 0.96)
	FX.Border(frame, 1, 0.75, 0.6, 0.2, 1)
	local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 10, -8)
	title:SetText("Loot and gold")
	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 2, 2)

	local tw = math.floor((W - 20 - (#TABS - 1) * 4) / #TABS)
	for i, name in ipairs(TABS) do
		local b = tabButton(frame, name, tw)
		b:SetPoint("TOPLEFT", 10 + (i - 1) * (tw + 4), -28)
		b:SetScript("OnClick", function() Win:Select(i) end)
		tabButtons[i] = b
	end

	for i = 1, ROWS do
		local row = CreateFrame("Button", nil, frame)
		row:SetSize(W - 20, ROW_H)
		row:SetPoint("TOPLEFT", 10, -54 - (i - 1) * ROW_H)
		row.left = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.left:SetPoint("LEFT")
		row.left:SetPoint("RIGHT", row, "RIGHT", -150, 0)
		row.left:SetJustifyH("LEFT")
		row.left:SetWordWrap(false)
		row.right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.right:SetPoint("RIGHT")
		row.right:SetJustifyH("RIGHT")
		local hl = row:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(1, 1, 1, 0.06)
		row:SetScript("OnEnter", function(self)
			local item = self.item
			if not item then return end
			if item.link then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				pcall(GameTooltip.SetHyperlink, GameTooltip, item.link)
				GameTooltip:Show()
			elseif item.mob then
				mobTip(self, item.mob)
			end
		end)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		rows[i] = row
	end
	frame:EnableMouseWheel(true)
	frame:SetScript("OnMouseWheel", function(_, delta)
		offset = offset - delta * 3
		draw()
	end)

	frame.more = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	frame.more:SetPoint("BOTTOMLEFT", 10, 9)
	local function footer(text, width, onClick)
		local b = tabButton(frame, text, width)
		b:SetSelected(false)
		b:SetScript("OnClick", onClick)
		return b
	end
	frame.reportBtn = footer("Report to party", 110, function() ME.Dungeon:Report() end)
	frame.reportBtn:SetPoint("BOTTOMRIGHT", -10, 6)
	frame.resetBtn = footer("Forget mob data", 110, function()
		ME.Farm:Reset()
		ME:Print("Mob loot data for this character cleared.")
	end)
	frame.resetBtn:SetPoint("BOTTOMRIGHT", -10, 6)
	frame.zoneBtn = footer("", 130, function()
		zoneOnly = not zoneOnly
		offset = 0
		Win:Refresh()
	end)
	frame.zoneBtn:SetPoint("RIGHT", frame.resetBtn, "LEFT", -6, 0)
	frame:Hide()
end

function Win:Toggle(tab)
	if not frame then create() end
	if frame:IsShown() and not tab then frame:Hide() return end
	frame:Show()
	self:Select(tab or current)
end

function Win:OnLogin()
	ME:Listen("FARM_UPDATED", function() Win:Refresh() end)
	ME:Listen("LOOTED_ITEM", function() Win:Refresh() end)
end
