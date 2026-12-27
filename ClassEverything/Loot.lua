-- ClassEverything: loot value alerts and session gold.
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
local function G_(name) return rawget(_G, name) end

-- active: seconds played before the last reload; resumed: when this stretch
-- began; seen: last update (all wall-clock times, so a /reload or a quick
-- relog carries the session on instead of losing it).
-- Fields added over time; filled in on sessions saved by older versions.
--   sellable  likely cash from this session's loot (see Value:Sellable)
--   slow      auction value of drops that rarely sell
--   bySource  value per source (Mobs, Herbs, Skinning, Fishing, ...)
--   time      seconds by activity (fight, drink, loot, search, travel, dead)
--   costs     gold spent while farming, by ledger category
--   mobKills / mobValue   this session's kills and loot per mob (for luck)
--   laps, lapStart        laps (see Insights)
--   pausedAt, pausedTotal manual pause
local function ensure(s)
	s.sellable, s.slow = s.sellable or 0, s.slow or 0
	s.bySource, s.time, s.costs = s.bySource or {}, s.time or {}, s.costs or {}
	s.mobKills, s.mobValue, s.laps = s.mobKills or {}, s.mobValue or {}, s.laps or {}
	s.pausedTotal = s.pausedTotal or 0
	return s
end
Loot.Ensure = ensure

local function fresh()
	return ensure({ active = 0, resumed = time(), seen = time(), lastAct = time(), idle = 0, coin = 0, items = 0, count = 0, kills = 0,
		sinceGreen = 0, drops = {}, events = {}, started = time() })
end
Loot.session = fresh()
local RESUME_WITHIN = 900 -- seconds away after which a new session starts

local IDLE = 300 -- seconds without a kill or loot after which the clock stops

-- Seconds of play in this session. Standing around (banking, a break) for
-- more than five minutes does not count, so it cannot drag the rate down.
-- A manual pause (Loot:SetPaused) stops the clock as well; loot picked up
-- while paused is shown in the feed but kept out of the session.
function Loot:Elapsed()
	local s = self.session
	local now = s.pausedAt or time()
	local idleNow = math.max(0, now - (s.lastAct or now) - IDLE)
	return math.max(0, s.active + math.max(0, now - s.resumed) - (s.idle or 0) - idleNow - (s.pausedTotal or 0))
end

function Loot:Paused() return self.session.pausedAt ~= nil end

function Loot:SetPaused(on)
	local s = self.session
	if on and not s.pausedAt then
		self:Activity() -- books the time you stood idle before the clock stops
		s.pausedAt = time()
		ME:Print("Loot session paused: the clock is stopped and pickups are left out until you resume.")
	elseif not on and s.pausedAt then
		s.pausedTotal = (s.pausedTotal or 0) + (time() - s.pausedAt)
		s.pausedAt = nil
		s.lastAct = time() -- the pause is not idle time as well
		ME:Print("Loot session resumed.")
	end
	ME:Fire("LOOT_PAUSE", on and true or false)
	self:Refresh()
end

-- Something happened (a kill, loot, coin): the clock runs. Not while it is
-- paused: that time is left out as the pause already.
function Loot:Activity()
	local s = self.session
	if s.pausedAt then return end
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
	-- { when, value, the session clock then }; what comes within ten seconds
	-- goes in one entry (a pile of corpses is dozens of lines).
	local ev, now, clock = s.events, time(), Loot:Elapsed()
	local newest = ev[#ev]
	if newest and newest[3] and now - newest[1] < 10 then
		newest[2] = newest[2] + value
	else
		ev[#ev + 1] = { now, value, clock }
	end
	-- The last hour of play. A break does not push loot out of it.
	while ev[1] and ((ev[1][3] and clock - ev[1][3] or now - ev[1][1]) > 3600 or #ev > 600) do table.remove(ev, 1) end
end

-- Value per hour over the last `window` seconds of play (900 = the last
-- 15 minutes), on the session's clock: after a break it carries on where
-- it was. nil until there is a minute of data.
function Loot:Pace(window)
	local s = self.session
	local clock, now = self:Elapsed(), time()
	local span = math.min(window, clock)
	if span < 60 then return nil end
	local sum = 0
	for _, e in ipairs(s.events or {}) do
		if (e[3] and clock - e[3] or now - e[1]) <= window then sum = sum + e[2] end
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
	if ME.Insights then ME.Insights:Archive(self.session) end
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
	-- "You receive item:" (pushed) is also what vendor purchases, mail and
	-- trades print; it is told apart so those are not counted as loot.
	for _, g in ipairs({ "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "LOOT_ITEM_SELF", "LOOT_ITEM_PUSHED_SELF" }) do
		local p = toPattern(rawget(_G, g))
		if p then itemPatterns[#itemPatterns + 1] = { p, g:find("PUSHED") ~= nil } end
	end
	if #itemPatterns == 0 then
		itemPatterns = { { "^You receive loot: (.+)x(%d+)%.$", false }, { "^You receive loot: (.+)%.$", false },
			{ "^You receive item: (.+)x(%d+)%.$", true }, { "^You receive item: (.+)%.$", true } }
	end
	-- "%d Gold" style pieces of a money message, per coin.
	moneyPatterns = {}
	for _, m in ipairs({ { "GOLD_AMOUNT", 10000, "(%d+) Gold" }, { "SILVER_AMOUNT", 100, "(%d+) Silver" }, { "COPPER_AMOUNT", 1, "(%d+) Copper" } }) do
		local fmt = rawget(_G, m[1])
		local p = type(fmt) == "string" and fmt:gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1"):gsub("%%d", "(%%d+)") or m[3]
		moneyPatterns[#moneyPatterns + 1] = { p, m[2] }
	end
end

-- link, quantity, pushed from a "you receive" message, or nil. pushed:
-- "You receive item:" rather than "You receive loot:".
function Loot.ParseItem(text)
	if type(text) ~= "string" or ME.issecret(text) then return nil end
	if not itemPatterns then buildPatterns() end
	for _, p in ipairs(itemPatterns) do
		local link, qty = text:match(p[1])
		if link and link:find("item:") then return link, tonumber(qty) or 1, p[2] end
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
	if Loot:Paused() then
		Loot:Feed(info.icon, ("%s%s |cff888888paused|r"):format(qty > 1 and (qty .. "x ") or "", link), best * qty)
		return
	end
	local have, want
	if id and ME.Bags then have, want = ME.Bags:Looted(id, qty) end
	local wished = id and db().wish and db().wish[id]
	local total = best * qty
	s.items = s.items + total
	s.count = s.count + qty
	addEvent(total)
	-- Likely cash, slow sellers, and where it came from.
	local trust = auction and Value:Trust(link) or nil
	local cash, rate = Value:Sellable(auction, vendor, trust)
	s.sellable = s.sellable + math.min(total, cash * qty)
	if rate and rate < Value.SLOW and auction and auction > vendor then s.slow = s.slow + auction * qty end
	local src = ME.Insights and ME.Insights:SourceNow() or "Other"
	s.bySource[src] = (s.bySource[src] or 0) + total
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
		local note = Value.TrustText(trust)
		if auction then parts[#parts + 1] = ("AH %s (%s%s)"):format(Value.Money(auction * qty), source, note and (", " .. note) or "")
		elseif unpriced then parts[#parts + 1] = "no auction price yet, check the AH" end
		if dis then parts[#parts + 1] = "disenchant " .. Value.Money(dis * qty) end
		if vendor > 0 then parts[#parts + 1] = "vendor " .. Value.Money(vendor * qty) end
		if #parts == 0 then parts[1] = (QUALITY_NAME[info.quality] or "Item") .. (info.bind == 1 and ", soulbound" or "") end
		local kit = rawget(_G, "SOUNDKIT") or {}
		local sound = big and (kit.UI_EPICLOOT_TOAST or 31578) or (kit.LOOT_WINDOW_COIN_SOUND or 120)
		ME.Alerts:Show("loot" .. link, info.icon, title, table.concat(parts, "  -  "), r, g, b, sound)
		Loot:Celebrate(r, g, b)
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
		if (tries or 0) < 4 then ME.After(0.5, function() price(link, qty, (tries or 0) + 1) end) end
		return
	end
	local best, auction, vendor, source, dis = Value:Best(link, info)
	record(link, qty, info, best, auction, vendor, source, dis)
end

-- Windows where "You receive item" means you bought, took from the mail
-- or traded for it: not loot.
local NOT_LOOT = { vendor = true, mail = true, auction = true, trade = true }
-- Such an item (pushed: the message said "receive item")? Herbs and ore use
-- it too: what comes out of the mail was not picked at the mailbox.
function Loot.Handed(pushed)
	local ctx = pushed and ME.Ledger and ME.Ledger.Context and ME.Ledger.Context()
	return ctx and NOT_LOOT[ctx] or false
end

local function addCoin(coin)
	if Loot:Paused() then
		if coin > 0 then Loot:Feed("Interface\\Icons\\INV_Misc_Coin_02", "Coin |cff888888paused|r", coin, true) end
		return
	end
	local s = Loot.session
	s.coin = s.coin + coin
	s.sellable = s.sellable + coin
	local src = ME.Insights and ME.Insights:SourceNow() or "Other"
	s.bySource[src] = (s.bySource[src] or 0) + coin
	addEvent(coin)
	if coin > 0 then Loot:Feed("Interface\\Icons\\INV_Misc_Coin_02", "Coin", coin, true) end
	Loot:Refresh()
end

-- In combat and in instances the game can hide the text of loot and coin
-- messages. Your own loot is then taken from the loot window instead (the
-- slots Farm credits as you take them). Each slot is matched to one
-- message, hidden or readable, so nothing is counted twice:
--   readable message + slot: the message counts, the slot is dropped;
--   hidden message + slot: the slot counts.
local MATCH_FOR = 3 -- seconds a message and its slot may be apart
local slotsSeen, plainSeen, hiddenSeen = {}, {}, {}
local function purge(list)
	local now = GetTime()
	for i = #list, 1, -1 do if now - list[i].at > MATCH_FOR then table.remove(list, i) end end
end
local function takeMatch(list, kind, id)
	purge(list)
	for i, e in ipairs(list) do
		if e.kind == kind and (kind == "coin" or not id or not e.id or e.id == id) then return table.remove(list, i) end
	end
	return nil
end
local function itemID(link) return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil end

local function creditSlot(e)
	if e.kind == "coin" then
		-- The loot window shows the whole pile; in a group you get a share.
		local n = ME.Plain(G_("IsInGroup") and IsInGroup() and G_("GetNumGroupMembers") and GetNumGroupMembers()) or 0
		addCoin(math.floor((e.coin or 0) / math.max(1, n) + 0.5))
	elseif e.link then
		price(e.link, e.qty or 1)
	end
end

local function onSlotTaken(link, qty, coin)
	if not db().enabled then return end
	local kind = coin and "coin" or "item"
	local id = itemID(link)
	if takeMatch(plainSeen, kind, id) then return end -- its message counted it
	local e = { kind = kind, id = id, link = link, qty = qty, coin = coin, at = GetTime() }
	if takeMatch(hiddenSeen, kind) then creditSlot(e) return end
	slotsSeen[#slotsSeen + 1] = e
end
Loot.OnSlotTaken = onSlotTaken

-- A message whose text is hidden: the matching slot counts instead.
local function onHidden(kind)
	local e = takeMatch(slotsSeen, kind)
	if e then creditSlot(e) else hiddenSeen[#hiddenSeen + 1] = { kind = kind, at = GetTime() } end
end

local function onLoot(text)
	if not db().enabled then return end
	if ME.issecret(text) then onHidden("item") return end
	local link, qty, pushed = Loot.ParseItem(text)
	if not link then return end
	if Loot.Handed(pushed) then return end
	local id = itemID(link)
	if not takeMatch(slotsSeen, "item", id) then plainSeen[#plainSeen + 1] = { kind = "item", id = id, at = GetTime() } end
	price(link, qty)
end

local function onMoney(text)
	if not db().enabled then return end
	if ME.issecret(text) then onHidden("coin") return end
	local coin = Loot.ParseMoney(text)
	if coin > 0 and not takeMatch(slotsSeen, "coin") then plainSeen[#plainSeen + 1] = { kind = "coin", at = GetTime() } end
	addCoin(coin)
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
	bar = CreateFrame("Button", "ClassEverythingLoot", UIParent)
	bar:SetSize(250, 60)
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
		else ME:Open("LootWindow", "Toggle") end
	end)
	-- Card: dark glass, gold accent stripe and rim.
	bar.card = FX.Card(bar, 0.9, 0.73, 0.4)
	-- Round icon of your last drop.
	bar.icon = FX.RoundIcon(bar, 26)
	bar.icon.holder:SetPoint("TOPLEFT", 11, -7)
	bar.icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
	bar.icon.pop = FX.Pop(bar.icon.holder, 1.35, 0.22)
	-- Big total, rolling up as it grows.
	bar.text = bar:CreateFontString(nil, "OVERLAY")
	FX.Font(bar.text, 15, "OUTLINE")
	bar.text:SetPoint("TOPLEFT", bar.icon.holder, "TOPRIGHT", 8, 1)
	bar.text:SetPoint("RIGHT", bar, "RIGHT", -96, 0)
	bar.text:SetJustifyH("LEFT")
	bar.text:SetWordWrap(false)
	bar.text:SetTextColor(1, 1, 1)
	-- Per hour, top right.
	bar.rate = bar:CreateFontString(nil, "OVERLAY")
	FX.Font(bar.rate, 12, "OUTLINE")
	bar.rate:SetPoint("TOPRIGHT", -8, -7)
	bar.rate:SetJustifyH("RIGHT")
	bar.rate:SetTextColor(1, 0.82, 0.3)
	-- Trend against your session average (last 15 minutes).
	bar.trend = bar:CreateFontString(nil, "OVERLAY")
	FX.Font(bar.trend, 10)
	bar.trend:SetPoint("TOPRIGHT", bar.rate, "BOTTOMRIGHT", 0, -3)
	bar.trendArrow = bar:CreateTexture(nil, "OVERLAY")
	bar.trendArrow:SetSize(12, 12)
	bar.trendArrow:SetPoint("RIGHT", bar.trend, "LEFT", -1, 0)
	-- Corpses with loot you have not opened (shown in place of the trend).
	bar.warn = bar:CreateFontString(nil, "OVERLAY")
	FX.Font(bar.warn, 10, "OUTLINE")
	bar.warn:SetPoint("TOPRIGHT", bar.rate, "BOTTOMRIGHT", 0, -3)
	bar.warn:SetTextColor(1, 0.55, 0.2)
	bar.warn.pulse = FX.Pulse(bar.warn, 1, 0.35, 0.6)
	-- Second line: the last kill, or the dungeon run in progress.
	bar.sub = bar:CreateFontString(nil, "OVERLAY")
	FX.Font(bar.sub, 10)
	bar.sub:SetPoint("TOPLEFT", bar.text, "BOTTOMLEFT", 0, -3)
	bar.sub:SetPoint("RIGHT", bar, "RIGHT", -70, 0)
	bar.sub:SetJustifyH("LEFT")
	bar.sub:SetWordWrap(false)
	bar.sub:SetTextColor(0.75, 0.75, 0.8)
	-- Sparkline: value looted in each of the last 30 minutes.
	bar.spark = {}
	local SPARK_N = Loot.SPARK_N
	local sw = (bar:GetWidth() - 22) / SPARK_N
	for i = 1, SPARK_N do
		local t = bar:CreateTexture(nil, "ARTWORK")
		t:SetPoint("BOTTOMLEFT", 11 + (i - 1) * sw, 6)
		t:SetSize(math.max(1, sw - 1), 1)
		bar.spark[i] = t
	end
	-- Goal progress along the bottom edge.
	bar.goalTrack = bar:CreateTexture(nil, "ARTWORK")
	bar.goalTrack:SetPoint("BOTTOMLEFT", 3, 1)
	bar.goalTrack:SetPoint("BOTTOMRIGHT", -1, 1)
	bar.goalTrack:SetHeight(2)
	bar.goalTrack:SetColorTexture(1, 1, 1, 0.08)
	bar.goalFill = bar:CreateTexture(nil, "ARTWORK", nil, 1)
	bar.goalFill:SetPoint("BOTTOMLEFT", bar.goalTrack, "BOTTOMLEFT")
	bar.goalFill:SetHeight(2)
	bar.goalFill:SetWidth(1)
	bar.goalFill:SetColorTexture(0.42, 0.85, 0.6, 1)
	-- A big drop: a shine across the card and the icon pops.
	bar.shine = FX.Shine(bar)
	bar:SetScript("OnEnter", function(self)
		local s = Loot.session
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("Loot this session", 1, 0.82, 0)
		GameTooltip:AddDoubleLine("Coin looted", Value.Money(s.coin, true), 1, 1, 1, 1, 1, 1)
		GameTooltip:AddDoubleLine(("Items (%d)"):format(s.count), Value.Money(s.items, true), 1, 1, 1, 1, 1, 1)
		GameTooltip:AddDoubleLine("Per hour (session)", Value.Money(Loot:PerHour(), true), 1, 1, 1, 1, 1, 1)
		local pace = Loot:Pace(900)
		if pace then GameTooltip:AddDoubleLine("Per hour (last 15 min)", Value.Money(pace, true), 1, 1, 1, 1, 1, 1) end
		if ME.Insights then ME.Insights:Tooltip(GameTooltip) end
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
		if Loot:Paused() then GameTooltip:AddLine("Paused: right-click to resume.", 0.7, 0.7, 1) end
		GameTooltip:AddLine("Drag to move. Click: loot window. Right-click: menu. Shift-click: print the list.", 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	bar:SetScript("OnLeave", function() GameTooltip:Hide() end)
	bar:Hide()
end

function Loot.Bar() return bar end

-- Value looted per minute over the last SPARK_N minutes, oldest first.
Loot.SPARK_N = 30
function Loot:Buckets()
	local n, out = self.SPARK_N, {}
	for i = 1, n do out[i] = 0 end
	local now = time()
	for _, e in ipairs(self.session.events or {}) do
		local age = math.floor((now - e[1]) / 60)
		if age >= 0 and age < n then out[n - age] = out[n - age] + e[2] end
	end
	return out
end

function Loot:DrawSpark()
	if not bar or not bar.spark then return end
	local b = ME.demo and { 2, 0, 5, 3, 8, 1, 0, 4, 6, 9, 3, 2, 7, 12, 5, 0, 3, 6, 4, 8, 10, 2, 5, 7, 3, 9, 14, 6, 4, 11 } or self:Buckets()
	local top = 0
	for i = 1, #b do top = math.max(top, b[i]) end
	for i, t in ipairs(bar.spark) do
		local v = b[i] or 0
		local h = top > 0 and math.max(1, v / top * 12) or 1
		t:SetHeight(h)
		if v <= 0 then
			t:SetColorTexture(1, 1, 1, 0.07)
		elseif i == #bar.spark then
			t:SetColorTexture(1, 0.9, 0.55, 0.95) -- this minute
		else
			t:SetColorTexture(0.9, 0.73, 0.4, 0.35 + 0.45 * (v / top))
		end
	end
end

function Loot:DrawGoal(total)
	if not bar or not bar.goalFill then return end
	local goal = (db().goal or 0) * 10000
	if goal <= 0 and not ME.demo then
		bar.goalTrack:Hide()
		bar.goalFill:Hide()
		if self:Paused() then bar.card:SetAccent(0.55, 0.55, 0.62) else bar.card:SetAccent(0.9, 0.73, 0.4) end
		return
	end
	if ME.demo then goal = 300000 end
	local frac = math.min(1, total / goal)
	local width = math.max(1, (bar:GetWidth() - 4) * frac)
	bar.goalTrack:Show()
	bar.goalFill:Show()
	FX.Tween("lootGoal", bar.goalFill:GetWidth() or 1, width, 0.3, function(v) bar.goalFill:SetWidth(math.max(1, v)) end)
	if frac >= 1 then bar.card:SetAccent(0.42, 0.85, 0.6) else bar.card:SetAccent(0.9, 0.73, 0.4) end
end

-- A big drop: shine across the bar, the icon pops, and its ring takes the
-- item's quality colour for a moment.
function Loot:Celebrate(r, g, b)
	if not bar or not bar:IsShown() then return end
	if bar.shine and bar.shine.Play then bar.shine.Play() end
	if bar.icon.pop then bar.icon.pop:Stop() bar.icon.pop:Play() end
	bar.icon.ring:SetColorTexture(r or 1, g or 0.82, b or 0.3, 1)
	ME.After(3, function() if bar then bar.icon.ring:SetColorTexture(0.9, 0.73, 0.4, 1) end end)
end

function Loot:Refresh()
	self.session.seen = time()
	if not bar then return end
	local d = db()
	if not (d.enabled and d.bar) and not ME.demo then bar:Hide() return end
	local s = self.session
	local total, perHour, pace
	if ME.demo then
		total, perHour, pace = 124000, 180500, 214000
		bar.sub:SetText("Defias Thug  |cffffffff9s 40c|r  |cff999999avg 7s 10c|r")
	else
		total = s.coin + s.items
		perHour = self:Elapsed() >= 120 and self:PerHour() or nil
		pace = perHour and self:Pace(900)
		local run = ME.Dungeon and ME.Dungeon.run
		local custom = ME.Insights and ME.Insights:BarLine()
		if custom then
			bar.sub:SetText(custom)
		elseif run then
			local dur, mine = ME.Dungeon:Totals(run)
			bar.sub:SetText(("%s %s  |cffffffffmine %s|r"):format(run.name, ME.Dungeon.Clock(dur), Value.Money(mine)))
		else
			bar.sub:SetText((ME.Farm and ME.Farm:LastLine()) or "|cff888888No kill looted yet|r")
		end
	end
	-- Numbers roll up to their new value.
	FX.Tween("lootTotal", bar.shownTotal or total, total, 0.6, function(v)
		bar.text:SetText(Value.Money(math.floor(v + 0.5)))
	end)
	bar.shownTotal = total
	if perHour then
		FX.Tween("lootRate", bar.shownRate or perHour, perHour, 0.6, function(v)
			bar.rate:SetText(Value.Money(math.floor(v + 0.5)) .. "|cffbbbbbb/h|r")
		end)
		bar.shownRate = perHour
	else
		bar.rate:SetText("|cff888888warming up|r")
		bar.shownRate = nil
	end
	if not ME.demo and self:Paused() then
		bar.rate:SetText("|cff9999aapaused|r")
		bar.shownRate = nil
	end
	-- Trend: the last 15 minutes against the session average.
	local trend = (pace and perHour and perHour > 0) and (pace / perHour - 1) or nil
	if trend and math.abs(trend) >= 0.05 then
		local up = trend > 0
		bar.trend:SetText(("%s%d%%"):format(up and "+" or "", math.floor(trend * 100 + (up and 0.5 or -0.5))))
		bar.trend:SetTextColor(up and 0.42 or 0.96, up and 0.85 or 0.45, up and 0.6 or 0.45)
		bar.trendArrow:SetTexture(up and "Interface\\Buttons\\Arrow-Up-Up" or "Interface\\Buttons\\Arrow-Down-Up")
		bar.trendArrow:SetVertexColor(up and 0.42 or 0.96, up and 0.85 or 0.45, up and 0.6 or 0.45)
		bar.trendArrow:Show()
	else
		bar.trend:SetText(trend and "|cff999999steady|r" or "")
		bar.trendArrow:Hide()
	end
	self:DrawSpark()
	self:DrawGoal(total)
	local unlooted = (not ME.demo and ME.Farm and ME.Farm.Unlooted) and ME.Farm:Unlooted() or 0
	if unlooted > 0 then
		bar.warn:SetText(("%d unlooted"):format(unlooted))
		bar.trend:SetText("")
		bar.trendArrow:Hide()
		if not bar.warn.pulse:IsPlaying() then bar.warn.pulse:Play() end
	else
		bar.warn:SetText("")
		bar.warn.pulse:Stop()
	end
	self:FitSubLine()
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
-- Loot feed: the last pickups above the bar, each with its icon and value.
-- With loot.feedKeep (default) the last 10 items stay listed (newest at
-- the bottom, older ones dimmer) and are kept per character across a
-- reload or relog; coin lines fade after a few seconds. Otherwise every
-- line fades after a few seconds, as before.
---------------------------------------------------------------------------
local feed, feedLines = nil, {}
local FEED_LINES, FEED_TIME, KEEP = 10, 9, 10

local function keeping() return db().feedKeep ~= false end
local function recentStore()
	ME.root.lootRecent = ME.root.lootRecent or {}
	local key = ME.charKey or "?"
	ME.root.lootRecent[key] = ME.root.lootRecent[key] or {}
	return ME.root.lootRecent[key]
end
-- The kept items, saved (without the feed's own timing).
local function saveRecent()
	local list = {}
	for _, e in ipairs(feedLines) do
		if e.keep and #list < KEEP then list[#list + 1] = { icon = e.icon, text = e.text, value = e.value, t = e.t } end
	end
	ME.root.lootRecent = ME.root.lootRecent or {}
	ME.root.lootRecent[ME.charKey or "?"] = list
end

-- A frame's edges in screen pixels, whatever its scale.
local function edges(f)
	local s, l, r, t, b = f:GetEffectiveScale() or 1, f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
	if not (l and r and t and b) then return nil end
	return l * s, r * s, t * s, b * s
end
-- Parts of ours that stay on screen and would cover the feed's lines (the
-- herb tracker starts out right above the loot bar).
local NEIGHBOURS = { "herbmini", "xpfeed", "routebar" }
local function covered(l, r, t, b)
	local top = false -- the highest edge of what is in the way
	for _, key in ipairs(NEIGHBOURS) do
		local o = ME.movableByKey[key]
		if o and o:IsVisible() then
			local ol, oR, ot, ob = edges(o)
			if ol and ol < r and oR > l and ob < t and ot > b then top = math.max(top or ot, ot) end
		end
	end
	return top
end

-- Above the bar, or below it when there is no room above or another part
-- of ours is there (or as chosen: loot.feedSide 1 auto, 2 above, 3 below).
-- The newest line is next to the bar.
local feedBelow, feedGap
local function placeFeed(n)
	local side = db().feedSide or 1
	-- (past the top 10 prices, which hang from the bar as well)
	local under, over = 0, 0
	if ME.TopPrices then under, over = ME.TopPrices:Space() end
	local below = side == 3
	if side == 1 then
		local l, _, t, b = edges(bar)
		if l then
			local s = bar:GetEffectiveScale() or 1
			local tall, wide = (n * 16 + 12) * s, 260 * s
			local top = (UIParent:GetTop() or 768) * (UIParent:GetEffectiveScale() or 1)
			t, b = t + over * s, b - under * s
			local roomAbove, roomBelow = top - t >= tall, b >= tall
			local inWay = covered(l, l + wide, t + tall, t)
			below = (not roomAbove and (roomBelow or under == 0)) or (roomBelow and inWay and not covered(l, l + wide, b, b - tall))
			-- Something on both sides: above, past what is there.
			if not below and inWay and top - inWay >= tall and not covered(l, l + wide, inWay + tall, inWay) then over = over + (inWay - t) / s end
		end
	end
	local gap = 4 + (below and under or over)
	if below == feedBelow and gap == feedGap then return end
	feedBelow, feedGap = below, gap
	feed:ClearAllPoints()
	if below then feed:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -gap) else feed:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, gap) end
	for i, fs in ipairs(feed.lines) do
		fs:ClearAllPoints()
		if below then fs:SetPoint("TOPLEFT", feed, "TOPLEFT", 2, -(i - 1) * 16) else fs:SetPoint("BOTTOMLEFT", feed, "BOTTOMLEFT", 2, (i - 1) * 16) end
	end
end

-- Switched on, and not left to another add-on.
local function feedOn() return db().feed and not ME.Providers:Yield("lootFeed") end

local function feedDraw()
	if not feed then return end
	if not feedOn() then
		for i = 1, FEED_LINES do feed.lines[i]:Hide() end
		feed:Hide()
		return
	end
	pcall(placeFeed, keeping() and KEEP or 6)
	local now = GetTime()
	local keep = keeping()
	local shown = 0
	for _, e in ipairs(feedLines) do
		if shown >= FEED_LINES then break end
		local age = now - e.at
		local live = age < FEED_TIME
		if live or (keep and e.keep) then
			shown = shown + 1
			local fs = feed.lines[shown]
			fs:SetText(("|T%s:14:14:0:0:64:64:5:59:5:59|t %s  |cffffd100%s|r"):format(tostring(e.icon), e.text, Value.Money(e.value)))
			local a = 1
			if keep and e.keep then
				a = shown <= 3 and 1 or math.max(0.45, 1 - (shown - 3) * 0.08)
			elseif age > FEED_TIME - 2 then
				a = (FEED_TIME - age) / 2
			end
			fs:SetAlpha(a)
			fs:Show()
		end
	end
	for i = shown + 1, FEED_LINES do feed.lines[i]:Hide() end
	feed:SetShown(shown > 0)
end
function Loot:ClearRecent()
	for i = #feedLines, 1, -1 do if feedLines[i].keep then table.remove(feedLines, i) end end
	saveRecent()
	feedDraw()
end

-- The second line (last kill, dungeon run) reaches the right edge, less
-- the room the trend or unlooted note beside it takes, so it is only cut
-- short when it really does not fit. If it still does not fit, the trend
-- makes way (it is in the tooltip too), then the line steps down a size.
local function textW(fs)
	local get = fs.GetUnboundedStringWidth or fs.GetStringWidth
	return ME.Plain(get(fs), 0) or 0
end
local function hasText(fs)
	local t = fs:GetText()
	return t ~= nil and not ME.issecret(t) and t ~= ""
end
function Loot:FitSubLine()
	if not bar then return end
	FX.Font(bar.sub, 10)
	local beside = 0
	if hasText(bar.warn) then beside = textW(bar.warn)
	elseif hasText(bar.trend) then beside = textW(bar.trend) + (bar.trendArrow:IsShown() and 13 or 0) end
	local left = 45 -- where the line starts (after the icon)
	local avail = (bar:GetWidth() or 250) - left - 8 - (beside > 0 and beside + 6 or 0)
	local need = textW(bar.sub)
	if need > avail and not hasText(bar.warn) and hasText(bar.trend) then
		bar.trend:SetText("")
		bar.trendArrow:Hide()
		beside, avail = 0, (bar:GetWidth() or 250) - left - 8
	end
	if need > avail then FX.Font(bar.sub, 9) end
	bar.sub:SetPoint("RIGHT", bar, "RIGHT", -(8 + (beside > 0 and beside + 6 or 0)), 0)
end

-- merge: add to the newest line when it is the same kind (coin).
local function ensureFeed()
	if feed or not bar then return end
	do
		feed = CreateFrame("Frame", nil, bar)
		feed:SetSize(260, FEED_LINES * 16)
		feed:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 4)
		feed.lines = {}
		for i = 1, FEED_LINES do
			local fs = feed:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			fs:SetPoint("BOTTOMLEFT", feed, "BOTTOMLEFT", 2, (i - 1) * 16)
			fs:SetShadowOffset(1, -1)
			fs:SetJustifyH("LEFT")
			fs:SetWordWrap(false)
			feed.lines[i] = fs
		end
		ME.NewTicker(0.5, feedDraw)
	end
end

-- After its option changed: shown again with the items kept, or gone.
local function feedApply()
	if feedOn() and #feedLines > 0 then ensureFeed() end
	feedDraw()
end

function Loot:Feed(icon, text, value, merge)
	if not bar or not feedOn() then return end
	ensureFeed()
	local newest = feedLines[1]
	if merge and newest and newest.merge and GetTime() - newest.at < 6 then
		newest.value, newest.at = newest.value + value, GetTime()
	else
		table.insert(feedLines, 1, { icon = icon or "Interface\\Icons\\INV_Misc_QuestionMark", text = text, value = value, at = GetTime(), merge = merge,
			keep = not merge, t = time() })
		-- Coin lines go once faded; items up to KEEP stay.
		local kept = 0
		for i = 1, #feedLines do
			local e = feedLines[i]
			if e and e.keep then kept = kept + 1 end
			if e and ((e.keep and kept > KEEP) or (not e.keep and GetTime() - e.at > FEED_TIME)) then feedLines[i] = false end
		end
		for i = #feedLines, 1, -1 do if not feedLines[i] then table.remove(feedLines, i) end end
		while #feedLines > KEEP + FEED_LINES do table.remove(feedLines) end
		if not merge then saveRecent() end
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
		{ function() return Loot:Paused() and "Resume the session" or "Pause the session (mailbox, vendor, AFK)" end,
			function() Loot:SetPaused(not Loot:Paused()) end },
		{ "Start a new lap here", function() ME.Insights:Lap() end },
		{ "Insights: luck, time, records, what to farm", function() ME:Open("LootWindow", "Toggle", 9) end },
		{ "Open the loot window", function() ME:Open("LootWindow", "Toggle", 1) end },
		{ "Mobs: what is worth farming", function() ME:Open("LootWindow", "Toggle", 3) end },
		{ "Report the dungeon run to the party", function() ME.Dungeon:Report() end },
		{ "Print the best drops to chat", function() Loot:Print() end },
		{ function() return "Loot feed: " .. (db().feed and "on" or "off") end, function() db().feed = not db().feed feedApply() end },
		{ function() return "Keep the last 10 items listed: " .. (keeping() and "on" or "off") end, function() db().feedKeep = not keeping() feedDraw() end },
		{ function() return "Top 10 prices below the bar: " .. (ME.TopPrices and ME.TopPrices:On() and "on" or "off") end, function()
			if ME.TopPrices then ME.TopPrices:Toggle() else db().top = true ME:LoadPart("Gathering") end
		end },
		{ "Clear the recent loot list", function() Loot:ClearRecent() end },
		{ function() return "Alerts for valuable drops: " .. (db().alerts and "on" or "off") end, function() db().alerts = not db().alerts end },
		{ "Start a new session", function() Loot:NewSession() end },
	}
	if not menu then
		menu = CreateFrame("Frame", "ClassEverythingLootMenu", UIParent)
		menu:SetFrameStrata("DIALOG")
		menu:EnableMouse(true)
		FX.Menu(menu, 0.95, 0.78, 0.36)
		menu.buttons = {}
		if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingLootMenu") end
	end
	for i, item in ipairs(items) do
		local b = menu.buttons[i]
		if not b then
			b = CreateFrame("Button", nil, menu)
			b:SetSize(244, 21)
			b:SetPoint("TOPLEFT", 5, -6 - (i - 1) * 21 - (i > 3 and 6 or 0) - (i > 7 and 6 or 0))
			b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			FX.Font(b.text, 11)
			b.text:SetPoint("LEFT", 9, 0)
			b.text:SetTextColor(unpack(FX.UI.text))
			FX.RowHighlight(b, 0.95, 0.78, 0.36)
			menu.buttons[i] = b
			-- Thin separators between the groups of entries.
			if i == 4 or i == 8 then
				local sep = menu:CreateTexture(nil, "ARTWORK")
				sep:SetPoint("TOPLEFT", b, "TOPLEFT", 4, 3)
				sep:SetPoint("TOPRIGHT", b, "TOPRIGHT", -4, 3)
				sep:SetHeight(1)
				sep:SetColorTexture(1, 1, 1, 0.07)
			end
		end
		b.text:SetText(type(item[1]) == "function" and item[1]() or item[1])
		b:SetScript("OnClick", function()
			menu:Hide()
			item[2]()
			Loot:Refresh()
		end)
	end
	menu:SetSize(254, #items * 21 + 12 + 12)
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

-- Carries a saved session on (after a reload or a short break); false
-- when it is too old to carry on.
function Loot.Resume(old)
	if not (type(old) == "table" and old.seen and time() - old.seen < RESUME_WITHIN and type(old.drops) == "table") then return false end
	ensure(old)
	local wasPaused = old.pausedAt ~= nil
	-- Paused through the reload: the time up to the reload stays paused.
	if old.pausedAt then
		old.pausedTotal = old.pausedTotal + math.max(0, old.seen - old.pausedAt)
		old.pausedAt = time()
	end
	old.active = (old.active or 0) + math.max(0, old.seen - (old.resumed or old.seen))
	-- Standing idle before the reload is idle time too: lastAct is reset
	-- below, so whatever had built up past the idle limit is booked now.
	-- (A pause already stops the clock, so it is not counted twice.)
	if not wasPaused then old.idle = (old.idle or 0) + math.max(0, old.seen - (old.lastAct or old.seen) - IDLE) end
	old.resumed, old.seen, old.lastAct = time(), time(), time()
	old.kills, old.sinceGreen, old.events = old.kills or 0, old.sinceGreen or 0, old.events or {}
	Loot.session = old
	return true
end

function Loot:ApplySettings()
	self:Refresh()
	if bar then feedApply() end
end

function Loot:OnLogin()
	-- Carry on the session from before a reload or a short break.
	ME.root.lootSession = ME.root.lootSession or {}
	local key = ME.charKey or "?"
	local old = ME.root.lootSession[key]
	if not Loot.Resume(old) then
		-- The session from last time is over: keep its rate for your records.
		if type(old) == "table" and ME.Insights then ME.Insights:Archive(ensure(old)) end
		self.session = fresh()
	end
	ME.root.lootSession[key] = self.session
	build()
	-- The last items looted, as they were before the reload or relog.
	local recent = recentStore()
	if #recent > 0 then
		for i, e in ipairs(recent) do
			if i > KEEP then break end
			feedLines[#feedLines + 1] = { icon = e.icon, text = e.text, value = e.value or 0, at = -1000, keep = true, t = e.t }
		end
		if feedOn() then ensureFeed() ME.After(0, feedDraw) end
	end
	ME:On("CHAT_MSG_LOOT", onLoot)
	ME:On("CHAT_MSG_MONEY", onMoney)
	ME:Listen("LOOT_SLOT_TAKEN", onSlotTaken)
	ME:Listen("DEMO", function() Loot:Refresh() end)
	ME:Listen("FARM_UPDATED", function() Loot:Refresh() end)
	ME.NewTicker(30, function() Loot:Refresh() end)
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
	for _, bag in ipairs(ME.BagIDs()) do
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
