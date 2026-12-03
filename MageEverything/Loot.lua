-- MageEverything: loot value alerts and session gold.
--
-- Every item you loot is priced (auction value from TSM or Auctionator when
-- installed, otherwise vendor value). A banner and sound go off for
--   * anything worth at least the threshold you set, and
--   * rare / epic / legendary items, whatever they are worth.
-- A small bar shows what the session's loot is worth and gold per hour;
-- hover it for the best drops. Starts over at each login.
local _, ME = ...
local Loot = ME:NewModule("Loot")
local FX = ME.FX
local Value = ME.Value

local function db() return ME.db.loot end

-- active: seconds played before the last reload; resumed: when this stretch
-- began; seen: last update (all wall-clock times, so a /reload or a quick
-- relog carries the session on instead of losing it).
local function fresh()
	return { active = 0, resumed = time(), seen = time(), lastAct = time(), idle = 0, coin = 0, items = 0, count = 0, kills = 0,
		sinceGreen = 0, drops = {}, events = {} }
end
Loot.session = fresh()
local RESUME_WITHIN = 900 -- seconds away after which a new session starts

local IDLE = 300 -- seconds without a kill or loot after which the clock stops

-- Seconds of play in this session. Standing around (banking, a break) for
-- more than five minutes does not count, so it cannot drag the rate down.
function Loot:Elapsed()
	local s = self.session
	local now = time()
	local idleNow = math.max(0, now - (s.lastAct or now) - IDLE)
	return math.max(0, s.active + math.max(0, now - s.resumed) - (s.idle or 0) - idleNow)
end

-- Something happened (a kill, loot, coin): the clock runs.
function Loot:Activity()
	local s = self.session
	local now = time()
	if s.lastAct and now - s.lastAct > IDLE then s.idle = (s.idle or 0) + (now - s.lastAct - IDLE) end
	s.lastAct = now
end

---------------------------------------------------------------------------
-- Daily totals (saved per character): value, kills and seconds played
---------------------------------------------------------------------------
local function dayKey(offset)
	local d = rawget(_G, "date")
	return d and d("%Y-%m-%d", time() - (offset or 0) * 86400) or "today"
end

local function today()
	ME.root.lootDays = ME.root.lootDays or {}
	local key = ME.charKey or "?"
	ME.root.lootDays[key] = ME.root.lootDays[key] or {}
	local days = ME.root.lootDays[key]
	local k = dayKey()
	if not days[k] then
		days[k] = { v = 0, k = 0, s = 0 }
		-- Keep about two months.
		local keys = {}
		for name in pairs(days) do keys[#keys + 1] = name end
		table.sort(keys)
		for i = 1, #keys - 60 do days[keys[i]] = nil end
	end
	return days[k], days
end

-- Days played, newest first: { label, v, k, s }.
function Loot:Days()
	local _, days = today()
	local keys = {}
	for name in pairs(days) do keys[#keys + 1] = name end
	table.sort(keys, function(a, b) return a > b end)
	local out = {}
	for i, name in ipairs(keys) do
		local d = days[name]
		local label = name == dayKey() and "Today" or (name == dayKey(1) and "Yesterday" or name)
		out[i] = { label = label, v = d.v, k = d.k, s = d.s }
	end
	return out
end

function Loot:CountKill()
	local d = today()
	d.k = d.k + 1
end

local function addEvent(value)
	local s = Loot.session
	Loot:Activity()
	if value <= 0 then return end
	local day = today()
	day.v = day.v + value
	ME:Fire("LOOT_VALUE", value)
	local ev = s.events
	ev[#ev + 1] = { time(), value }
	local cutoff = time() - 3600
	while ev[1] and (ev[1][1] < cutoff or #ev > 600) do table.remove(ev, 1) end
end

-- Value per hour over the last `window` seconds (900 = the last 15
-- minutes). nil until there is a minute of data.
function Loot:Pace(window)
	local s = self.session
	local span = math.min(window, self:Elapsed())
	if span < 60 then return nil end
	local cutoff, sum = time() - window, 0
	for _, e in ipairs(s.events or {}) do
		if e[1] >= cutoff then sum = sum + e[2] end
	end
	return sum / span * 3600
end

-- "Goal 50g: 12g to go, about 1h 10m at this pace" (nil without a goal).
function Loot:GoalLine()
	local goal = (db().goal or 0) * 10000
	if goal <= 0 then return nil end
	local have = GetMoney() or 0
	if have >= goal then return ("Goal %s reached"):format(Value.Money(goal)) end
	local pace = self:Pace(900) or self:PerHour()
	local text = ("Goal %s: %s to go"):format(Value.Money(goal), Value.Money(goal - have))
	if pace and pace > 0 then
		local minutes = (goal - have) / pace * 60
		text = text .. (minutes >= 60 and (", about %dh %02dm at this pace"):format(minutes / 60, minutes % 60)
			or (", about %d min at this pace"):format(minutes + 0.5))
	end
	return text
end

function Loot:NewSession()
	self.session = fresh()
	ME.root.lootSession = ME.root.lootSession or {}
	ME.root.lootSession[ME.charKey or "?"] = self.session
	ME:Fire("FARM_UPDATED")
end

---------------------------------------------------------------------------
-- Reading loot messages
---------------------------------------------------------------------------
local function toPattern(fmt)
	if type(fmt) ~= "string" then return nil end
	local p = fmt:gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1")
	p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
	return "^" .. p .. "$"
end

local itemPatterns, moneyPatterns
local function buildPatterns()
	itemPatterns = {}
	-- Multiple first, so "x5" is not swallowed by the single pattern.
	for _, g in ipairs({ "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "LOOT_ITEM_SELF", "LOOT_ITEM_PUSHED_SELF" }) do
		local p = toPattern(rawget(_G, g))
		if p then itemPatterns[#itemPatterns + 1] = p end
	end
	if #itemPatterns == 0 then itemPatterns = { "^You receive loot: (.+)x(%d+)%.$", "^You receive loot: (.+)%.$" } end
	-- "%d Gold" style pieces of a money message, per coin.
	moneyPatterns = {}
	for _, m in ipairs({ { "GOLD_AMOUNT", 10000, "(%d+) Gold" }, { "SILVER_AMOUNT", 100, "(%d+) Silver" }, { "COPPER_AMOUNT", 1, "(%d+) Copper" } }) do
		local fmt = rawget(_G, m[1])
		local p = type(fmt) == "string" and fmt:gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1"):gsub("%%d", "(%%d+)") or m[3]
		moneyPatterns[#moneyPatterns + 1] = { p, m[2] }
	end
end

-- link, quantity from a "you receive" message, or nil.
function Loot.ParseItem(text)
	if type(text) ~= "string" or ME.issecret(text) then return nil end
	if not itemPatterns then buildPatterns() end
	for _, p in ipairs(itemPatterns) do
		local link, qty = text:match(p)
		if link and link:find("item:") then return link, tonumber(qty) or 1 end
	end
	return nil
end

function Loot.ParseMoney(text)
	if type(text) ~= "string" or ME.issecret(text) then return 0 end
	if not moneyPatterns then buildPatterns() end
	local total = 0
	for _, m in ipairs(moneyPatterns) do
		local n = text:match(m[1])
		if n then total = total + tonumber(n) * m[2] end
	end
	return total
end

---------------------------------------------------------------------------
-- Pricing and alerts
---------------------------------------------------------------------------
local QUALITY_NAME = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary" }

local function qualityColor(q)
	local t = rawget(_G, "ITEM_QUALITY_COLORS")
	local c = type(t) == "table" and t[q]
	if c then return c.r, c.g, c.b end
	local fallback = { [0] = { 0.62, 0.62, 0.62 }, { 1, 1, 1 }, { 0.12, 1, 0 }, { 0, 0.44, 0.87 }, { 0.64, 0.21, 0.93 }, { 1, 0.5, 0 } }
	local f = fallback[q] or fallback[1]
	return f[1], f[2], f[3]
end
Loot.QualityColor = qualityColor

local function record(link, qty, info, best, auction, vendor, source, dis)
	local s = Loot.session
	local id = tonumber(link:match("item:(%d+)"))
	-- Ignored items stay out of the totals and raise no alert.
	if id and db().ignore and db().ignore[id] then
		Loot:Feed(info.icon, ("%s%s |cff888888ignored|r"):format(qty > 1 and (qty .. "x ") or "", link), 0)
		ME:Fire("LOOTED_ITEM", link, qty, info, 0)
		return
	end
	local have, want
	if id and ME.Bags then have, want = ME.Bags:Looted(id, qty) end
	local wished = id and db().wish and db().wish[id]
	local total = best * qty
	s.items = s.items + total
	s.count = s.count + qty
	addEvent(total)
	-- Where the best price comes from.
	local from = "vendor"
	if auction and auction >= best then from = source
	elseif dis and dis >= best then from = "disenchant" end
	-- Bind-on-equip gear: sellable, and worth a look even without a price.
	local boe = info.bind == 2 and info.equipLoc ~= "" and info.quality >= 2
	-- Keep the ten most valuable drops.
	s.drops[#s.drops + 1] = { link = link, qty = qty, value = total, quality = info.quality, source = from }
	table.sort(s.drops, function(a, b) return a.value > b.value end)
	for i = #s.drops, 11, -1 do s.drops[i] = nil end

	local d = db()
	local big = info.quality >= (d.qualityAt or 3)
	local worth = total >= (d.minValue or 1) * 10000
	-- BoE gear nobody has priced yet could be worth far more than vendor.
	-- Not items with no sell price at all: those are quest or event gear
	-- (a 0c bag from a quest chain, say), which cannot go on the AH.
	local unpriced = d.boe and boe and not auction and (vendor or 0) > 0
	if wished then
		ME.Alerts:Show("wish" .. link, info.icon, "WISHLIST ITEM!", info.name, 1, 0.5, 1, (rawget(_G, "SOUNDKIT") or {}).UI_EPICLOOT_TOAST or 31578)
		db().wish[id] = nil -- you have it now
	end
	if d.alerts and (big or worth or unpriced) then
		local r, g, b = qualityColor(info.quality)
		local title = (qty > 1 and (qty .. "x ") or "") .. info.name
		local parts = {}
		if boe then parts[#parts + 1] = "BoE" end
		if auction then parts[#parts + 1] = ("AH %s (%s)"):format(Value.Money(auction * qty), source)
		elseif unpriced then parts[#parts + 1] = "no auction price yet, check the AH" end
		if dis then parts[#parts + 1] = "disenchant " .. Value.Money(dis * qty) end
		if vendor > 0 then parts[#parts + 1] = "vendor " .. Value.Money(vendor * qty) end
		if #parts == 0 then parts[1] = (QUALITY_NAME[info.quality] or "Item") .. (info.bind == 1 and ", soulbound" or "") end
		local kit = rawget(_G, "SOUNDKIT") or {}
		local sound = big and (kit.UI_EPICLOOT_TOAST or 31578) or (kit.LOOT_WINDOW_COIN_SOUND or 120)
		ME.Alerts:Show("loot" .. link, info.icon, title, table.concat(parts, "  -  "), r, g, b, sound)
		if d.chat then
			ME:Print(("%s%s  %s"):format(qty > 1 and (qty .. "x ") or "", link, table.concat(parts, ", ")))
		end
	end
	if ME.SessionLog and (big or worth or unpriced) then
		pcall(ME.SessionLog, "LOOT", ("%dx %s worth %s (%s)%s"):format(qty, info.name, Value.Money(total), from, boe and ", BoE" or ""))
	end
	Loot.lastIcon = info.icon
	Loot:Feed(info.icon, ("%s%s%s"):format(qty > 1 and (qty .. "x ") or "", link, want and (" |cff4dff66%d/%d|r"):format(have, want) or ""), total)
	ME:Fire("LOOTED_ITEM", link, qty, info, total)
	Loot:Refresh()
end

-- Item data may not be loaded the instant it drops: try again shortly.
local function price(link, qty, tries)
	local info = Value:Info(link)
	if not info then
		if (tries or 0) < 4 then C_Timer.After(0.5, function() price(link, qty, (tries or 0) + 1) end) end
		return
	end
	local best, auction, vendor, source, dis = Value:Best(link, info)
	record(link, qty, info, best, auction, vendor, source, dis)
end

local function onLoot(text)
	if not db().enabled then return end
	local link, qty = Loot.ParseItem(text)
	if link then price(link, qty) end
end

local function onMoney(text)
	if not db().enabled then return end
	local coin = Loot.ParseMoney(text)
	Loot.session.coin = Loot.session.coin + coin
	addEvent(coin)
	if coin > 0 then Loot:Feed("Interface\\Icons\\INV_Misc_Coin_02", "Coin", coin, true) end
	Loot:Refresh()
end

-- Value per hour of everything looted this session (coin + items).
function Loot:PerHour()
	local s = self.session
	local hours = math.max(60, self:Elapsed()) / 3600
	return (s.coin + s.items) / hours
end

---------------------------------------------------------------------------
-- The gold bar
---------------------------------------------------------------------------
local bar

local function build()
	bar = CreateFrame("Button", "MageEverythingLoot", UIParent)
	bar:SetSize(230, 34)
	bar:SetClampedToScreen(true)
	ME:MakeMovable(bar, "lootbar", "Loot value", "TOPRIGHT", -220, -266)
	bar:RegisterForDrag("LeftButton")
	bar:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	bar:SetScript("OnDragStart", function(self) self:StartMoving() end)
	bar:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local p, _, rp, x, y = self:GetPoint(1)
		if p then ME.db.pos.lootbar = { p, rp, x, y } end
	end)
	bar:SetScript("OnClick", function(self, button)
		if button == "RightButton" then Loot:Menu(self)
		elseif IsShiftKeyDown and IsShiftKeyDown() then Loot:Print()
		elseif ME.LootWindow then ME.LootWindow:Toggle() end
	end)
	local bg = bar:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.06, 0.05, 0.01, 0.75)
	FX.Border(bar, 1, 0.75, 0.6, 0.2, 1)
	bar.icon = bar:CreateTexture(nil, "ARTWORK")
	bar.icon:SetSize(16, 16)
	bar.icon:SetPoint("TOPLEFT", 2, -2)
	bar.icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
	bar.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	bar.text:SetPoint("LEFT", bar.icon, "RIGHT", 5, 0)
	bar.text:SetPoint("RIGHT", -4, 0)
	bar.text:SetJustifyH("LEFT")
	bar.text:SetWordWrap(false)
	-- Corpses with loot you have not opened.
	bar.warn = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	bar.warn:SetPoint("TOPRIGHT", -4, -4)
	bar.warn:SetTextColor(1, 0.55, 0.2)
	bar.warn.pulse = FX.Pulse(bar.warn, 1, 0.35, 0.6)
	-- Second line: the last kill, or the dungeon run in progress.
	bar.sub = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	bar.sub:SetPoint("BOTTOMLEFT", 4, 3)
	bar.sub:SetPoint("RIGHT", -4, 0)
	bar.sub:SetJustifyH("LEFT")
	bar.sub:SetWordWrap(false)
	bar:SetScript("OnEnter", function(self)
		local s = Loot.session
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("Loot this session", 1, 0.82, 0)
		GameTooltip:AddDoubleLine("Coin looted", Value.Money(s.coin, true), 1, 1, 1, 1, 1, 1)
		GameTooltip:AddDoubleLine(("Items (%d)"):format(s.count), Value.Money(s.items, true), 1, 1, 1, 1, 1, 1)
		GameTooltip:AddDoubleLine("Per hour (session)", Value.Money(Loot:PerHour(), true), 1, 1, 1, 1, 1, 1)
		local pace = Loot:Pace(900)
		if pace then GameTooltip:AddDoubleLine("Per hour (last 15 min)", Value.Money(pace, true), 1, 1, 1, 1, 1, 1) end
		local goal = Loot:GoalLine()
		if goal then GameTooltip:AddLine(goal, 0.6, 1, 0.6) end
		if #s.drops > 0 then
			GameTooltip:AddLine("Best drops:", 1, 0.82, 0)
			for i = 1, math.min(8, #s.drops) do
				local dr = s.drops[i]
				GameTooltip:AddDoubleLine(("  %s%s"):format(dr.qty > 1 and (dr.qty .. "x ") or "", dr.link),
					("%s |cff888888%s|r"):format(Value.Money(dr.value), dr.source), 1, 1, 1, 1, 1, 1)
			end
		end
		local farm = ME.Farm
		if farm and farm.last then
			local c = farm.last
			GameTooltip:AddLine("Last kill: " .. c.name, 1, 0.82, 0)
			if c.coin > 0 then GameTooltip:AddDoubleLine("  Coin", Value.Money(c.coin), 1, 1, 1, 1, 1, 1) end
			for _, it in ipairs(c.items) do
				GameTooltip:AddDoubleLine(("  %s%s"):format(it.qty > 1 and (it.qty .. "x ") or "", it.link), Value.Money(it.value), 1, 1, 1, 1, 1, 1)
			end
			local st = farm:Stats(c.name)
			if st and st.kills >= 2 then
				GameTooltip:AddDoubleLine("  Average per kill", ("%s over %d"):format(Value.Money(st.perKill), st.kills), 0.7, 0.7, 0.7, 0.7, 0.7, 0.7)
			end
			local verdict, r, g, b = farm:Verdict(c.name)
			if verdict then GameTooltip:AddDoubleLine("  Against your other mobs", verdict, 0.7, 0.7, 0.7, r, g, b) end
		end
		GameTooltip:AddLine(Value:Describe(), 0.6, 0.6, 0.6, true)
		GameTooltip:AddLine("Drag to move. Click: loot window. Right-click: menu. Shift-click: print the list.", 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	bar:SetScript("OnLeave", function() GameTooltip:Hide() end)
	bar:Hide()
end

function Loot:Refresh()
	self.session.seen = time()
	if not bar then return end
	local d = db()
	if not (d.enabled and d.bar) and not ME.demo then bar:Hide() return end
	local s = self.session
	if ME.demo then
		bar.text:SetText("Loot |cffffffff12g 40s|r  -  |cffffd10018g 05s|r / h")
		bar.sub:SetText("Defias Thug  |cffffffff9s 40c|r  |cff999999avg 7s 10c over 23|r")
	else
		local rate = self:Elapsed() < 120 and "|cff888888warming up|r"
			or ("|cffffd100%s|r / h"):format(Value.Money(self:PerHour()))
		bar.text:SetText(("Loot |cffffffff%s|r  -  %s"):format(Value.Money(s.coin + s.items), rate))
		local run = ME.Dungeon and ME.Dungeon.run
		if run then
			local dur, mine = ME.Dungeon:Totals(run)
			bar.sub:SetText(("%s %s  |cffffffffmine %s|r"):format(run.name, ME.Dungeon.Clock(dur), Value.Money(mine)))
		else
			bar.sub:SetText((ME.Farm and ME.Farm:LastLine()) or "|cff888888No kill looted yet|r")
		end
	end
	bar.icon:SetTexture(self.lastIcon or "Interface\\Icons\\INV_Misc_Coin_01")
	local unlooted = (not ME.demo and ME.Farm and ME.Farm.Unlooted) and ME.Farm:Unlooted() or 0
	if unlooted > 0 then
		bar.warn:SetText(("%d unlooted"):format(unlooted))
		if not bar.warn.pulse:IsPlaying() then bar.warn.pulse:Play() end
	else
		bar.warn:SetText("")
		bar.warn.pulse:Stop()
	end
	bar:SetScale(d.barScale or 1)
	bar:Show()
	-- Seconds played today, for the daily totals.
	local elapsed = self:Elapsed()
	local delta = elapsed - (self.lastElapsed or elapsed)
	self.lastElapsed = elapsed
	if delta > 0 and delta < 120 then
		local day = today()
		day.s = day.s + delta
	end
end

---------------------------------------------------------------------------
-- Loot feed: the last few pickups above the bar, each with its icon and
-- value, fading after a few seconds.
---------------------------------------------------------------------------
local feed, feedLines = nil, {}
local FEED_LINES, FEED_TIME = 6, 9

local function feedDraw()
	if not feed then return end
	local now = GetTime()
	local any = false
	for i = 1, FEED_LINES do
		local e, fs = feedLines[i], feed.lines[i]
		if e and now - e.at < FEED_TIME then
			local age = now - e.at
			fs:SetText(("|T%s:14:14:0:0:64:64:5:59:5:59|t %s  |cffffd100%s|r"):format(tostring(e.icon), e.text, Value.Money(e.value)))
			fs:SetAlpha(age > FEED_TIME - 2 and (FEED_TIME - age) / 2 or 1)
			fs:Show()
			any = true
		else
			fs:Hide()
		end
	end
	feed:SetShown(any)
end

-- merge: add to the newest line when it is the same kind (coin).
function Loot:Feed(icon, text, value, merge)
	local d = db()
	if not d.feed or not bar or ME.Providers:Yield("lootFeed") then return end
	if not feed then
		feed = CreateFrame("Frame", nil, bar)
		feed:SetSize(260, FEED_LINES * 16)
		feed:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 4)
		feed.lines = {}
		for i = 1, FEED_LINES do
			local fs = feed:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			fs:SetPoint("BOTTOMLEFT", feed, "BOTTOMLEFT", 2, (i - 1) * 16)
			fs:SetShadowOffset(1, -1)
			fs:SetJustifyH("LEFT")
			feed.lines[i] = fs
		end
		C_Timer.NewTicker(0.5, feedDraw)
	end
	local newest = feedLines[1]
	if merge and newest and newest.merge and GetTime() - newest.at < 6 then
		newest.value, newest.at = newest.value + value, GetTime()
	else
		table.insert(feedLines, 1, { icon = icon or "Interface\\Icons\\INV_Misc_QuestionMark", text = text, value = value, at = GetTime(), merge = merge })
		feedLines[FEED_LINES + 1] = nil
	end
	feedDraw()
end

---------------------------------------------------------------------------
-- Right-click menu on the bar
---------------------------------------------------------------------------
local menu
function Loot:Menu(anchor)
	if menu and menu:IsShown() then menu:Hide() return end
	local items = {
		{ "Open the loot window", function() ME.LootWindow:Toggle(1) end },
		{ "Mobs: what is worth farming", function() ME.LootWindow:Toggle(3) end },
		{ "Report the dungeon run to the party", function() ME.Dungeon:Report() end },
		{ "Print the best drops to chat", function() Loot:Print() end },
		{ function() return "Loot feed: " .. (db().feed and "on" or "off") end, function() db().feed = not db().feed end },
		{ function() return "Alerts for valuable drops: " .. (db().alerts and "on" or "off") end, function() db().alerts = not db().alerts end },
		{ "Start a new session", function() Loot:NewSession() end },
	}
	if not menu then
		menu = CreateFrame("Frame", "MageEverythingLootMenu", UIParent)
		menu:SetFrameStrata("DIALOG")
		menu:EnableMouse(true)
		local bg = menu:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0.035, 0.04, 0.085, 0.97)
		FX.Border(menu, 1, 0.75, 0.6, 0.2, 1)
		menu.buttons = {}
		if UISpecialFrames then table.insert(UISpecialFrames, "MageEverythingLootMenu") end
	end
	for i, item in ipairs(items) do
		local b = menu.buttons[i]
		if not b then
			b = CreateFrame("Button", nil, menu)
			b:SetSize(230, 18)
			b:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 19)
			b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			b.text:SetPoint("LEFT", 4, 0)
			local hl = b:CreateTexture(nil, "HIGHLIGHT")
			hl:SetAllPoints()
			hl:SetColorTexture(1, 1, 1, 0.1)
			menu.buttons[i] = b
		end
		b.text:SetText(type(item[1]) == "function" and item[1]() or item[1])
		b:SetScript("OnClick", function()
			menu:Hide()
			item[2]()
			Loot:Refresh()
		end)
	end
	menu:SetSize(238, #items * 19 + 8)
	menu:ClearAllPoints()
	menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
	menu:Show()
end

function Loot:Print()
	local s = self.session
	ME:Print(("Loot this session: coin %s, %d items worth %s, %s per hour."):format(
		Value.Money(s.coin), s.count, Value.Money(s.items), Value.Money(self:PerHour())))
	for i, dr in ipairs(s.drops) do
		print(("  %d. %s%s  %s (%s)"):format(i, dr.qty > 1 and (dr.qty .. "x ") or "", dr.link, Value.Money(dr.value), dr.source))
	end
	print("  " .. Value:Describe())
end

function Loot:ApplySettings() self:Refresh() end

function Loot:OnLogin()
	-- Carry on the session from before a reload or a short break.
	ME.root.lootSession = ME.root.lootSession or {}
	local key = ME.charKey or "?"
	local old = ME.root.lootSession[key]
	if type(old) == "table" and old.seen and time() - old.seen < RESUME_WITHIN and type(old.drops) == "table" then
		old.active = (old.active or 0) + math.max(0, old.seen - (old.resumed or old.seen))
		old.resumed, old.seen, old.lastAct = time(), time(), time()
		old.kills, old.sinceGreen, old.idle, old.events = old.kills or 0, old.sinceGreen or 0, old.idle or 0, old.events or {}
		self.session = old
	else
		self.session = fresh()
	end
	ME.root.lootSession[key] = self.session
	build()
	ME:On("CHAT_MSG_LOOT", onLoot)
	ME:On("CHAT_MSG_MONEY", onMoney)
	ME:Listen("DEMO", function() Loot:Refresh() end)
	ME:Listen("FARM_UPDATED", function() Loot:Refresh() end)
	C_Timer.NewTicker(30, function() Loot:Refresh() end)
	self:Refresh()
end

---------------------------------------------------------------------------
-- Junk worth keeping: grey items an auction addon prices well above their
-- vendor value. Returns a list of { bag, slot, link, auction } to leave
-- out of "sell all junk".
---------------------------------------------------------------------------
function Loot:ValuableJunk()
	local keep = {}
	local C_Container = rawget(_G, "C_Container")
	if not (C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemInfo) then return keep end
	if #Value:Sources() == 0 then return keep end
	local floor = (db().minValue or 1) * 10000
	for bag = 0, 4 do
		local n = ME.Try(C_Container.GetContainerNumSlots, bag) or 0
		for slot = 1, n do
			local item = ME.Try(C_Container.GetContainerItemInfo, bag, slot)
			if type(item) == "table" and item.quality == 0 and item.hyperlink then
				local info = Value:Info(item.hyperlink)
				local auction = info and Value:Auction(item.hyperlink, info)
				if auction and auction * (item.stackCount or 1) >= floor and auction > (info.vendor or 0) * 3 then
					keep[#keep + 1] = { bag = bag, slot = slot, link = item.hyperlink, auction = auction * (item.stackCount or 1) }
				end
			end
		end
	end
	return keep
end
