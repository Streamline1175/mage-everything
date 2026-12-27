-- ClassEverything: what the loot numbers mean.
--
-- Built on the session (Loot.lua), the mob records (Farm.lua) and the
-- ledger (Ledger.lua). Shown in the loot window's Insights tab, the gold
-- bar's tooltip, and (optionally) the bar's second line.
--   * Cash you would really get: auction value after the cut and deposit,
--     weighted by how often listings sell (Value:Sellable). Slow sellers
--     are counted apart.
--   * Net per hour: loot less what farming cost (repairs, vendor buys such
--     as water and food, flights) since the session began.
--   * Where the hour goes: fighting, drinking (and Evocation), looting,
--     looking for the next mob, flying, dead. With advice for a mage.
--   * Luck: what the mobs you killed usually drop (from your own history
--     before this session) against what they dropped now, and the rate
--     that is normal for this farm.
--   * Laps: compare spots within a session (a new lap starts on each zone
--     change, or by hand).
--   * Value by source: mobs, herbs, mining, skinning, fishing, chests,
--     containers, quests.
--   * Records: best hour, best session, best per zone, and this session
--     against your average.
--   * A note when the pace drops well below the session's (someone else
--     farming the spot?), with your next best farm.
--   * What to farm: your best mobs that still give XP, when a mob turns
--     grey, and other mobs that drop your most valuable items (Questie,
--     Dungeon Quest Atlas).
local _, ME = ...
local I = ME:NewModule("Insights")
local Value = ME.Value

local function db() return ME.db.loot end
local function G(name) return rawget(_G, name) end
local function S() return ME.Loot.session end
local function money(v) return Value.Money(v, ME.db.loot.coinIcons ~= false) end
local function zone() return (G("GetZoneText") and GetZoneText()) or "?" end
-- Level 60: no XP to look after, only gold.
local function atCap() return ME.XPBar and ME.XPBar.AtCap and ME.XPBar.AtCap() or false end

---------------------------------------------------------------------------
-- Costs while farming
---------------------------------------------------------------------------
local COSTS = { Repairs = true, ["Vendor purchases"] = true, Flights = true }

function I:Costs(s)
	s = s or S()
	local total = 0
	for _, v in pairs(s.costs or {}) do total = total + v end
	return total
end

function I:Net(s)
	s = s or S()
	return s.coin + s.items - self:Costs(s)
end

local function perHour(v, elapsed)
	if not elapsed or elapsed < 120 then return nil end
	return v / elapsed * 3600
end

---------------------------------------------------------------------------
-- Where the loot came from
---------------------------------------------------------------------------
-- Spells that open loot of their own kind. Picking a herb is a cast of
-- "Herbalism" in this game (other clients call it "Herb Gathering").
local GATHER = {
	["Herbalism"] = "Herbs", ["Herb Gathering"] = "Herbs", ["Mining"] = "Mining", ["Skinning"] = "Skinning", ["Fishing"] = "Fishing",
	["Opening"] = "Chests and objects", ["Pick Lock"] = "Chests and objects", ["Disenchant"] = "Disenchanting",
}
-- The same by the game's own names, whatever its language.
local MEALS
local function localNames()
	for _, id in ipairs({ 430, 433, 1249906, 1248377 }) do
		local name = ME.Spells.SpellName(id)
		if name and not tContains(MEALS, name) then MEALS[#MEALS + 1] = name end
	end
	for id, kind in pairs({ [2366] = "Herbs", [2575] = "Mining", [8613] = "Skinning", [7620] = "Fishing", [3365] = "Chests and objects",
		[1804] = "Chests and objects", [13262] = "Disenchanting" }) do
		local name = ME.Spells.SpellName(id)
		if name then GATHER[name] = kind end
	end
end
local lastGather, lastGatherAt = nil, 0
local lootOpen, lootSource, lootClosedAt = false, nil, 0

local function onCast(unit, _, spellID)
	if unit ~= "player" or ME.issecret(spellID) then return end
	local name = ME.Spells.SpellName(spellID)
	if name and GATHER[name] then lastGather, lastGatherAt = GATHER[name], GetTime() end
end

local function onLootOpened()
	lootOpen = true
	local src = G("GetLootSourceInfo")
	local guid = src and ME.Plain(ME.Try(src, 1))
	local corpse = type(guid) == "string" and (guid:find("^Creature") or guid:find("^Vehicle"))
	if lastGather and GetTime() - lastGatherAt < 5 and (not corpse or lastGather == "Skinning") then
		lootSource = lastGather
		return
	end
	if type(guid) ~= "string" then lootSource = "Mobs"
	elseif guid:find("^GameObject") then lootSource = "Chests and objects"
	elseif guid:find("^Item") then lootSource = "Containers"
	else lootSource = "Mobs" end
end

-- Source of a pickup happening now.
function I:SourceNow()
	if lootOpen or GetTime() - lootClosedAt < 2 then return lootSource or "Mobs" end
	-- Looted faster than the window reported itself.
	if lastGather and GetTime() - lastGatherAt < 3 then return lastGather end
	local ctx = ME.Ledger and ME.Ledger.Context and ME.Ledger.Context()
	if ctx == "quest" then return "Quests" end
	return "Other"
end

---------------------------------------------------------------------------
-- Where the hour goes
---------------------------------------------------------------------------
I.ACTIVITIES = {
	{ "fight", "Fighting" }, { "drink", "Drinking, eating, Evocation" }, { "loot", "Looting" },
	{ "search", "On the way to the next one" }, { "travel", "Flying" }, { "dead", "Dead" },
}
I.ACTIVITY_COLOR = {
	fight = { 1, 0.45, 0.35 }, drink = { 0.4, 0.7, 1 }, loot = { 0.95, 0.78, 0.36 },
	search = { 0.65, 0.65, 0.72 }, travel = { 0.55, 0.9, 0.6 }, dead = { 0.6, 0.4, 0.8 },
}
-- The buffs of eating and drinking. Most cooked food here is "Nutritious"
-- (well fed and 5% more XP from kills); localNames() adds the client's own
-- names for them.
MEALS = { "Drink", "Food", "Nutritious Drink", "Nutritious Food", "Refreshment", "Food & Drink" }

local function drinking()
	if ME.state and ME.state.channeling == "Evocation" then return true end
	local UA = G("C_UnitAuras")
	if not (UA and UA.GetAuraDataBySpellName) then return false end
	for _, name in ipairs(MEALS) do
		if type(ME.Plain(ME.Try(UA.GetAuraDataBySpellName, "player", name, "HELPFUL"))) == "table" then return true end
	end
	return false
end

local function activity()
	if lootOpen then return "loot" end
	if ME.Bool(ME.Try(UnitIsDeadOrGhost, "player")) then return "dead" end
	if G("UnitOnTaxi") and ME.Bool(ME.Try(UnitOnTaxi, "player")) then return "travel" end
	if ME.Bool(UnitAffectingCombat("player")) then return "fight" end
	if drinking() then return "drink" end
	return "search"
end

local snapshot
local function tickTime()
	local s = S()
	if not s.lapStart then s.lapStart = snapshot(s) end
	if ME.Loot:Paused() or time() - (s.lastAct or 0) > 300 then return end
	local a = activity()
	s.time[a] = (s.time[a] or 0) + 1
end

-- { key, label, seconds, share } sorted by share, and the total seconds.
function I:TimeSplit(s)
	s = s or S()
	local total = 0
	for _, v in pairs(s.time or {}) do total = total + v end
	local out = {}
	if total <= 0 then return out, 0 end
	for _, a in ipairs(I.ACTIVITIES) do
		local v = s.time[a[1]] or 0
		if v > 0 then out[#out + 1] = { key = a[1], label = a[2], seconds = v, share = v / total } end
	end
	table.sort(out, function(x, y) return x.share > y.share end)
	return out, total
end

-- One piece of advice from the time split (nil when nothing stands out).
function I:TimeAdvice(s)
	s = s or S()
	local split, total = self:TimeSplit(s)
	if total < 600 then return nil end
	local share = {}
	for _, e in ipairs(split) do share[e.key] = e.share end
	if (share.drink or 0) >= 0.2 and not ME.isMage then
		return ("Eating and drinking take %d%% of your time: easier mobs, or better food and water, would pay more."):format(share.drink * 100 + 0.5)
	elseif (share.drink or 0) >= 0.2 then
		return ("Drinking takes %d%% of your time: pull two at once with Frost Nova, use a mana gem in the fight, and Evocation between pulls."):format(share.drink * 100 + 0.5)
	end
	-- (A herb or ore run is mostly riding; there is no camp to change.)
	local by = s.bySource or {}
	local gathering = (by.Herbs or 0) + (by.Mining or 0) > (by.Mobs or 0)
	if (share.search or 0) >= 0.35 and not gathering then
		return ("%d%% of the time goes on finding the next mob: the camp is thin or contested; a denser one would pay more."):format(share.search * 100 + 0.5)
	end
	if (share.loot or 0) >= 0.1 then
		return ("Looting takes %d%% of your time: Auto Loot (and fast loot) would give some of it back."):format(share.loot * 100 + 0.5)
	end
	if (share.dead or 0) >= 0.08 then
		return ("%d%% of the time you were dead: smaller pulls would pay more here."):format(share.dead * 100 + 0.5)
	end
	return nil
end

---------------------------------------------------------------------------
-- Luck: this session's loot against what these mobs usually drop
---------------------------------------------------------------------------
-- Returns { expected, actual, luck (actual / expected), kills, typical
-- (per hour at normal luck), driver = the best drop if it made a big
-- share } or nil when there is not enough history yet.
function I:Luck(s)
	s = s or S()
	local F = ME.Farm
	local expected, actual, kills = 0, 0, 0
	for name, k in pairs(s.mobKills or {}) do
		local st, m = F:Stats(name)
		if st and not st.object then
			local mine = s.mobValue[name] or 0
			local histKills = st.kills - k
			local histValue = st.total - mine
			-- Only mobs with enough kills from before this session.
			if histKills >= 10 and histValue >= 0 then
				expected = expected + k * histValue / histKills
				actual = actual + mine
				kills = kills + k
			end
		end
	end
	if kills < 5 or expected <= 0 then return nil end
	local r = { expected = expected, actual = actual, luck = actual / expected, kills = kills }
	local elapsed = ME.Loot:Elapsed()
	if elapsed >= 300 and s.kills > 0 then
		-- Per hour at normal luck: the usual value of these kills, plus
		-- what did not come from them, at this pace.
		local other = math.max(0, s.coin + s.items - actual)
		r.typical = (expected / kills * s.kills + other) / elapsed * 3600
	end
	local top = s.drops and s.drops[1]
	local total = s.coin + s.items
	if top and total > 0 and top.value / total >= 0.3 then r.driver = top end
	return r
end

function I:LuckText(s)
	local r = self:Luck(s)
	if not r then return nil end
	local pct = r.luck * 100 + 0.5
	local text = ("%d%% of normal"):format(pct)
	if r.driver and r.luck > 1.15 then
		text = text .. (", mostly %s"):format(r.driver.link)
	elseif r.luck < 0.85 then
		text = text .. ", a dry spell"
	end
	return text, r
end

---------------------------------------------------------------------------
-- Laps
---------------------------------------------------------------------------
function snapshot(s)
	return { elapsed = ME.Loot:Elapsed(), value = s.coin + s.items, kills = s.kills, sellable = s.sellable or 0,
		costs = I:Costs(s), at = time(), name = zone() }
end

local function delta(a, b)
	local d = { name = a.name, at = a.at, elapsed = b.elapsed - a.elapsed, value = b.value - a.value, kills = b.kills - a.kills,
		sellable = b.sellable - a.sellable, costs = b.costs - a.costs, mixed = a.mixed }
	d.perHour = perHour(d.value, d.elapsed)
	d.netPerHour = perHour(d.value - d.costs, d.elapsed)
	return d
end

function I:CurrentLap(s)
	s = s or S()
	local start = s.lapStart or { elapsed = 0, value = 0, kills = 0, sellable = 0, costs = 0, at = s.started or time(), name = zone() }
	return delta(start, snapshot(s))
end

-- Closes the current lap and starts a new one here.
function I:Lap(label, quiet)
	local s = S()
	local lap = self:CurrentLap(s)
	lap.label = label
	-- A lap closed by a zone change counts only if it brought something in:
	-- a flight over four zones is not four laps.
	if lap.value > 0 or (lap.elapsed >= 60 and not quiet) then
		table.insert(s.laps, lap)
		while #s.laps > 12 do table.remove(s.laps, 1) end
		self:ZoneRecord(lap)
		if not quiet then
			ME:Print(("Lap %d (%s): %s in %s%s. New lap started."):format(#s.laps, lap.label or lap.name, money(lap.value),
				ME.Dungeon.Clock(lap.elapsed), lap.perHour and (", %s/h"):format(money(lap.perHour)) or ""))
		end
	end
	s.lapStart = snapshot(s)
	ME.Loot:Refresh()
end

---------------------------------------------------------------------------
-- Records (saved per character)
---------------------------------------------------------------------------
local BEST_FROM = 1200 -- a best session is one of 20 minutes or longer
local function records()
	ME.root.lootRecords = ME.root.lootRecords or {}
	local key = ME.charKey or "?"
	local r = ME.root.lootRecords[key] or {}
	ME.root.lootRecords[key] = r
	r.zones, r.sessions = r.zones or {}, r.sessions or {}
	-- Versions before 1.44 let a session of ten minutes be the best one.
	if r.bestSession and (r.bestSession.secs or 0) < BEST_FROM then
		r.bestSession = nil
		for _, e in ipairs(r.sessions) do
			if (e.secs or 0) >= BEST_FROM and (not r.bestSession or e.perHour > r.bestSession.perHour) then
				r.bestSession = { perHour = e.perHour, secs = e.secs, at = e.at, zone = e.zone }
			end
		end
	end
	return r
end
I.Records = records

-- Seconds a saved (or finished) session ran, standing idle at its end left
-- out as Loot:Elapsed leaves it out while it runs.
local function sessionLength(s)
	local stop = s.pausedAt or s.seen or time()
	local idle = (s.idle or 0) + math.max(0, stop - (s.lastAct or stop) - 300)
	return math.max(0, (s.active or 0) + math.max(0, stop - (s.resumed or stop)) - idle - (s.pausedTotal or 0))
end

-- A session is over: keep its rate (10 minutes or longer).
function I:Archive(s)
	if type(s) ~= "table" or s.archived then return end
	s.archived = true
	local secs = sessionLength(s)
	local value = (s.coin or 0) + (s.items or 0)
	if secs < 600 or value <= 0 then return end
	local r = records()
	table.insert(r.sessions, { at = s.seen or time(), secs = secs, value = value, perHour = value / secs * 3600,
		net = (value - self:Costs(s)) / secs * 3600, zone = s.zone })
	while #r.sessions > 40 do table.remove(r.sessions, 1) end
	if secs >= BEST_FROM and (not r.bestSession or value / secs * 3600 > r.bestSession.perHour) then
		r.bestSession = { perHour = value / secs * 3600, secs = secs, at = s.seen or time(), zone = s.zone }
	end
end

-- Average gold per hour of your saved sessions.
function I:AverageSession()
	local r = records()
	local sum, n = 0, 0
	for _, e in ipairs(r.sessions) do sum, n = sum + e.perHour, n + 1 end
	return n > 0 and sum / n or nil, n
end

function I:ZoneRecord(lap)
	-- (mixed: one lap over several zones says nothing about one of them.)
	if not lap or not lap.perHour or lap.elapsed < 900 or not lap.name or lap.mixed then return end
	local r = records()
	local z = r.zones[lap.name]
	if not z or lap.perHour > z.perHour then
		r.zones[lap.name] = { perHour = lap.perHour, secs = lap.elapsed, at = time() }
		return true
	end
end

local function celebrate(title, text)
	ME.Alerts:Show("record" .. title, "Interface\\Icons\\INV_Misc_Trophy_Argent", title, text, 1, 0.82, 0.2,
		(G("SOUNDKIT") or {}).UI_EPICLOOT_TOAST or 31578)
	ME:Print(title .. ": " .. text)
end

local function checkRecords()
	local s, L = S(), ME.Loot
	if L:Paused() then return end
	local r = records()
	s.zone = zone()
	local elapsed = L:Elapsed()
	-- Best hour: the last 60 minutes of loot.
	if elapsed >= 3600 then
		local cutoff, sum = time() - 3600, 0
		for _, e in ipairs(s.events or {}) do if e[1] >= cutoff then sum = sum + e[2] end end
		if sum > 0 and (not r.bestHour or sum > r.bestHour.value) then
			local had = r.bestHour
			r.bestHour = { value = sum, at = time(), zone = s.zone }
			if had and time() - (s.hourRecordAt or 0) > 600 then
				s.hourRecordAt = time()
				celebrate("New record: best hour", ("%s in the last hour (was %s)"):format(money(sum), money(had.value)))
			end
		end
	end
	-- Best session (20 minutes or longer), told once per session.
	if elapsed >= BEST_FROM then
		local rate = L:PerHour()
		if not r.bestSession or rate > r.bestSession.perHour then
			local had = r.bestSession
			r.bestSession = { perHour = rate, secs = elapsed, at = time(), zone = s.zone }
			if had and not s.sessionRecordTold then
				s.sessionRecordTold = true
				celebrate("New record: best session", ("%s per hour (was %s)"):format(money(rate), money(had.perHour)))
			end
		end
	end
	-- Best per zone, from the lap in progress.
	I:ZoneRecord(I:CurrentLap(s))
end

---------------------------------------------------------------------------
-- What to farm
---------------------------------------------------------------------------
-- Highest mob level that gives no XP at a player level (the game's rule).
function I.GreyLevel(level)
	if level <= 5 then return 0 end
	if level <= 39 then return level - 5 - math.floor(level / 10) end
	if level <= 59 then return level - 1 - math.floor(level / 5) end
	return level - 12  -- 48 at 60
end

-- The player level at which a mob of this level turns grey.
function I.GreyAt(mobLevel)
	for lvl = 1, 80 do
		if I.GreyLevel(lvl) >= mobLevel then return lvl end
	end
	return nil
end

local function playerLevel() return ME.Plain(UnitLevel("player")) or 1 end

-- Your mobs ranked by gold per hour, each with xp = true while it still
-- gives XP and greyAt = the level it turns grey.
function I:Ranked(minKills)
	local list = ME.Farm:Ranking(nil, minKills or 8, "gold")
	local me, cap = playerLevel(), atCap()
	local _, data = nil, ME.Farm.Data()
	for _, st in ipairs(list) do
		local m = data.mobs[st.name]
		st.level = m and m.lvl
		if cap then
			st.xp = false
		elseif st.level then
			st.xp = st.level > I.GreyLevel(me)
			st.greyAt = I.GreyAt(st.level)
		else
			st.xp = st.xpPerKill ~= nil and st.xpPerKill > 0
		end
	end
	return list
end

-- Other mobs (not farmed by you) that drop your most valuable items.
local altCache, altAt = nil, 0
function I:Alternatives()
	if altCache and GetTime() - altAt < 120 then return altCache end
	local out = {}
	local P = ME.Providers
	if not P then return out end
	local data = ME.Farm.Data()
	local seenIDs, items = {}, {}
	for _, st in ipairs(self:Ranked(5)) do
		local m = data.mobs[st.name]
		for id, it in pairs(m and m.items or {}) do
			if not seenIDs[id] and it.d >= 2 then
				seenIDs[id] = true
				local each = Value:BestByID(id)
				if each and each > 0 then items[#items + 1] = { id = id, value = each, from = st.name } end
			end
		end
		if #items > 60 then break end
	end
	table.sort(items, function(a, b) return a.value > b.value end)
	for i = 1, math.min(4, #items) do
		local it = items[i]
		local others = {}
		for _, d in ipairs(P:Drops(it.id, 6) or {}) do
			if d.name and not data.mobs[d.name] then others[#others + 1] = d end
			if #others >= 3 then break end
		end
		if #others > 0 then out[#out + 1] = { id = it.id, value = it.value, from = it.from, others = others } end
	end
	altCache, altAt = out, GetTime()
	return out
end

-- A note about the mob you are farming now: grey already, or soon.
function I:GreyNote()
	local last = ME.Farm.last
	if not last or atCap() then return nil end
	local m = ME.Farm.Data().mobs[last.name]
	if not (m and m.lvl) then return nil end
	local me = playerLevel()
	if m.lvl <= I.GreyLevel(me) then
		return ("%s (level %d) gives no XP any more."):format(last.name, m.lvl)
	end
	local at = I.GreyAt(m.lvl)
	if at and at - me <= 1 then
		return ("%s (level %d) turns grey at your level %d."):format(last.name, m.lvl, at)
	end
	return nil
end

---------------------------------------------------------------------------
-- The pace has dropped
---------------------------------------------------------------------------
local function checkPace()
	if not db().slowNudge then return end
	local s, L = S(), ME.Loot
	if L:Paused() or time() - (s.lastAct or 0) > 120 then return end
	local elapsed = L:Elapsed()
	if elapsed < 1800 then return end
	local rate, pace = L:PerHour(), L:Pace(900)
	if not pace or rate <= 0 or pace >= rate * 0.6 then return end
	if time() - (s.nudgeAt or 0) < 900 then return end
	s.nudgeAt = time()
	local next
	local here, cap = zone(), atCap()
	for _, st in ipairs(I:Ranked(10)) do
		if st.zone ~= here and (st.xp or cap) and st.perHour then next = st break end
	end
	local text = ("Down %d%% in the last 15 minutes (%s/h against %s/h). Someone else farming here?"):format(
		(1 - pace / rate) * 100 + 0.5, money(pace), money(rate))
	if next then text = text .. (" Your next best: %s in %s, %s/h."):format(next.name, next.zone or "?", money(next.perHour)) end
	ME.Alerts:Show("pace", "Interface\\Icons\\INV_Misc_PocketWatch_01", "Pace dropping", text, 1, 0.6, 0.3)
	ME:Print(text)
end

-- Records and the pace note (once a minute).
function I.Check()
	checkRecords()
	checkPace()
end

---------------------------------------------------------------------------
-- The bar's second line
---------------------------------------------------------------------------
I.BAR_LINES = { "Last kill (or the dungeon run)", "Net per hour and luck", "Likely cash and slow sellers",
	"Where the hour goes", "Current lap", "Custom (/ce loot text ...)" }

-- Text for a template with {tokens}; see /ce loot text.
function I:Format(template)
	local s, L = S(), ME.Loot
	local elapsed = L:Elapsed()
	local lap = self:CurrentLap(s)
	local luck = self:Luck(s)
	local split = self:TimeSplit(s)
	local share = {}
	for _, e in ipairs(split) do share[e.key] = e.share end
	local tokens = {
		total = money(s.coin + s.items),
		rate = perHour(s.coin + s.items, elapsed) and money(perHour(s.coin + s.items, elapsed)) or "-",
		net = perHour(self:Net(s), elapsed) and money(perHour(self:Net(s), elapsed)) or "-",
		cash = money(s.sellable or 0),
		slow = money(s.slow or 0),
		costs = money(self:Costs(s)),
		pace = L:Pace(900) and money(L:Pace(900)) or "-",
		kills = tostring(s.kills),
		killsph = perHour(s.kills, elapsed) and ("%d"):format(perHour(s.kills, elapsed) + 0.5) or "-",
		luck = luck and ("%d%%"):format(luck.luck * 100 + 0.5) or "-",
		typical = luck and luck.typical and money(luck.typical) or "-",
		time = ME.Dungeon.Clock(elapsed),
		fight = ("%d%%"):format((share.fight or 0) * 100 + 0.5),
		drink = ("%d%%"):format((share.drink or 0) * 100 + 0.5),
		search = ("%d%%"):format((share.search or 0) * 100 + 0.5),
		lap = lap.perHour and money(lap.perHour) or "-",
		lapname = lap.name or "",
		last = (ME.Farm and ME.Farm:LastLine()) or "",
	}
	return (template:gsub("{(%w+)}", function(k) return tokens[k] or ("{" .. k .. "}") end))
end

I.TOKENS = "{total} {rate} {net} {cash} {slow} {costs} {pace} {kills} {killsph} {luck} {typical} {time} {fight} {drink} {search} {lap} {lapname} {last}"

-- nil keeps the standard line (last kill / dungeon run).
function I:BarLine()
	local d = db()
	local n = d.barLine or 1
	if n == 1 then return nil end
	if n == 2 then return self:Format("net |cffffffff{net}|r/h   luck |cffffffff{luck}|r") end
	if n == 3 then return self:Format("cash |cffffffff{cash}|r   slow sellers |cffff9966{slow}|r") end
	if n == 4 then return self:Format("fight {fight}  drink {drink}  search {search}") end
	if n == 5 then return self:Format("lap: {lapname}  |cffffffff{lap}|r/h") end
	local t = d.barText
	if type(t) ~= "string" or t == "" then return nil end
	return self:Format(t)
end

---------------------------------------------------------------------------
-- Gold bar tooltip
---------------------------------------------------------------------------
function I:Tooltip(tip)
	local s, L = S(), ME.Loot
	local elapsed = L:Elapsed()
	local costs = self:Costs(s)
	if costs > 0 then
		local net = perHour(self:Net(s), elapsed)
		tip:AddDoubleLine("Net per hour (after " .. money(costs) .. " costs)", net and money(net) or "-", 1, 1, 1, 1, 1, 1)
	end
	if (s.sellable or 0) > 0 then
		tip:AddDoubleLine("Likely cash from this loot", money(s.sellable), 1, 1, 1, 1, 1, 1)
	end
	if (s.slow or 0) > 0 then tip:AddDoubleLine("  of which slow sellers (AH value)", money(s.slow), 0.8, 0.6, 0.5, 0.8, 0.6, 0.5) end
	local luck, r = self:LuckText(s)
	if luck then
		tip:AddDoubleLine("Luck", luck, 1, 1, 1, 1, 1, 1)
		if r.typical then tip:AddDoubleLine("  normal for this farm", money(r.typical) .. "/h", 0.7, 0.7, 0.7, 0.7, 0.7, 0.7) end
	end
	local avg = self:AverageSession()
	if avg and elapsed >= 600 then
		local rate = L:PerHour()
		tip:AddDoubleLine("Against your average session", ("%d%%"):format(rate / avg * 100 + 0.5), 1, 1, 1,
			rate >= avg and 0.4 or 1, rate >= avg and 1 or 0.5, 0.4)
	end
	local split = self:TimeSplit(s)
	if #split > 0 then
		local parts = {}
		for i = 1, math.min(3, #split) do parts[#parts + 1] = ("%s %d%%"):format(split[i].key, split[i].share * 100 + 0.5) end
		tip:AddDoubleLine("Time", table.concat(parts, ", "), 1, 1, 1, 0.8, 0.8, 0.8)
	end
	local grey = self:GreyNote()
	if grey then tip:AddLine(grey, 1, 0.6, 0.3) end
	-- Ready for the trip home?
	local X = ME.Extras
	local hs = X and X.HearthText and X:HearthText()
	if hs then tip:AddDoubleLine("Hearthstone", hs, 1, 1, 1, 0.8, 0.8, 0.8) end
	local sup = X and X.SuppliesText and X:SuppliesText()
	if sup then tip:AddDoubleLine("Supplies", sup, 1, 1, 1, 0.8, 0.8, 0.8) end
	local repair = X and X.RepairText and X:RepairText()
	if repair then tip:AddDoubleLine("Gear", repair, 1, 1, 1, 0.8, 0.8, 0.8) end
end

---------------------------------------------------------------------------
-- Stat tiles over the Insights tab
---------------------------------------------------------------------------
function I:Tiles()
	local s, L = S(), ME.Loot
	local UI = ME.FX.UI
	local elapsed = L:Elapsed()
	local gross = s.coin + s.items
	local net = perHour(self:Net(s), elapsed)
	local costs = self:Costs(s)
	local cash = s.sellable or 0
	local luck = self:Luck(s)
	local avg = self:AverageSession()
	local rate = L:PerHour()
	local vsAvg = avg and elapsed >= 600 and rate / avg or nil
	local lc = luck and (luck.luck >= 1.15 and UI.good or (luck.luck < 0.85 and UI.bad or UI.gold)) or UI.dim
	local ac = vsAvg and (vsAvg >= 1 and UI.good or UI.bad) or UI.gold
	return {
		{ "Net per hour", net and money(net) or "-", costs > 0 and ("-" .. money(costs) .. " costs") or nil, unpack(UI.gold) },
		{ "Likely cash", money(cash), gross > 0 and ("%d%% of value"):format(cash / gross * 100 + 0.5) or nil, 0.55, 0.75, 1 },
		{ "Luck", luck and ("%d%%"):format(luck.luck * 100 + 0.5) or "-", luck and luck.typical and ("normal " .. money(luck.typical) .. "/h") or "needs history", lc[1], lc[2], lc[3] },
		{ "Vs your average", vsAvg and ("%d%%"):format(vsAvg * 100 + 0.5) or "-", avg and (money(avg) .. "/h avg") or "no sessions yet", ac[1], ac[2], ac[3] },
	}
end

---------------------------------------------------------------------------
-- Insights tab (rows for the loot window)
---------------------------------------------------------------------------
function I:Rows(out, ICON)
	local s, L = S(), ME.Loot
	local elapsed = L:Elapsed()
	local function head(text, right) out[#out + 1] = { " " }; out[#out + 1] = { text, right or "", 1, 0.82, 0, head = true } end
	local function row(left, right, r, g, b, icon) out[#out + 1] = { left, right or "", r, g, b, icon = icon } end
	local LAY = ME.LootWindow and ME.LootWindow.LAY or {}
	local function table2(left, a, b, layout, extra)
		local t = extra or {}
		t[1], t[2], t.cols, t.layout = left, "", { a, b }, layout
		out[#out + 1] = t
	end

	out[#out + 1] = { L:Paused() and "Session paused (right-click the gold bar to resume)" or "This session", ME.Dungeon.Clock(elapsed), 1, 0.82, 0, head = true }
	local gross = s.coin + s.items
	row("Looted (best value of each item)", money(gross))
	row("  likely cash: after the auction cut and deposit, and how often each sells", money(s.sellable or 0))
	if (s.slow or 0) > 0 then row("  slow sellers (under 10% of listings sell), at auction value", money(s.slow), 1, 0.6, 0.4) end
	local costs = self:Costs(s)
	for cat, v in pairs(s.costs or {}) do if v > 0 then row("  spent: " .. cat:lower(), "-" .. money(v), 1, 0.5, 0.4) end end
	if elapsed >= 120 then
		row("Per hour", money(gross / elapsed * 3600), 1, 0.82, 0)
		if costs > 0 then row("Net per hour (after costs)", money((gross - costs) / elapsed * 3600), 1, 0.82, 0) end
		row("Likely cash per hour", money((s.sellable or 0) / elapsed * 3600))
	end

	-- Where the hour goes
	local split, total = self:TimeSplit(s)
	if total > 0 then
		out[#out + 1] = { " " }
		table2("Where the time goes", "share", ME.Dungeon.Clock(total), LAY.clock, { head = true })
		for _, e in ipairs(split) do
			local c = I.ACTIVITY_COLOR[e.key] or { 0.6, 0.6, 0.6 }
			table2("  " .. e.label, ("%d%%"):format(e.share * 100 + 0.5), ME.Dungeon.Clock(e.seconds), LAY.clock, { bar = e.share, barColor = c })
		end
		local advice = self:TimeAdvice(s)
		if advice then row("  " .. advice, "", 0.6, 1, 0.6) end
	end

	-- Luck
	local _, r = self:LuckText(s)
	head("Luck", r and ("%d%% of normal"):format(r.luck * 100 + 0.5) or "")
	if r then
		row(("  %d kills of mobs you know: usually worth %s, this time %s"):format(r.kills, money(r.expected), money(r.actual)), "")
		if r.typical then row("  normal rate for this farm", money(r.typical) .. "/h") end
		if r.driver and r.luck > 1.15 then
			row(("  most of the luck is one drop: %s"):format(r.driver.link), money(r.driver.value), 0.6, 1, 0.6)
		elseif r.luck < 0.85 then
			row("  below normal: a dry spell, or the valuable drops have not come yet", "", 1, 0.7, 0.4)
		end
	else
		row("  needs 10 or more kills of these mobs from before this session", "", 0.6, 0.6, 0.6)
	end

	-- Value by source
	local sources = {}
	for k, v in pairs(s.bySource or {}) do if v > 0 then sources[#sources + 1] = { k, v } end end
	if #sources > 0 then
		table.sort(sources, function(a, b) return a[2] > b[2] end)
		out[#out + 1] = { " " }
		table2("Where the value came from", "share", "value", LAY.share, { head = true })
		for _, e in ipairs(sources) do
			table2("  " .. e[1], ("|cff888888%d%%|r"):format(gross > 0 and e[2] / gross * 100 + 0.5 or 0), money(e[2]), LAY.share,
				{ bar = gross > 0 and e[2] / gross or 0, barColor = { 0.95, 0.78, 0.36 } })
		end
	end

	-- Laps
	local cur = self:CurrentLap(s)
	out[#out + 1] = { " " }
	table2("Laps  |cff888888right-click the gold bar: Start a new lap|r", "per hour", "value", LAY.laps, { head = true })
	local bestLap = cur.perHour or 0
	for _, lap in ipairs(s.laps or {}) do bestLap = math.max(bestLap, lap.perHour or 0) end
	local function lapBar(lap) return bestLap > 0 and lap.perHour and lap.perHour / bestLap or nil end
	for i, lap in ipairs(s.laps or {}) do
		table2(("  %d. %s  |cff888888%s, %d kills|r"):format(i, lap.label or lap.name or "?", ME.Dungeon.Clock(lap.elapsed), lap.kills),
			lap.perHour and money(lap.perHour) or "-", money(lap.value), LAY.laps, { bar = lapBar(lap), barColor = { 0.55, 0.75, 1 } })
	end
	table2(("  now: %s  |cff888888%s, %d kills|r"):format(cur.name or "?", ME.Dungeon.Clock(cur.elapsed), cur.kills),
		cur.perHour and money(cur.perHour) or "-", money(cur.value), LAY.laps, { [3] = 0.6, [4] = 1, [5] = 0.6, bar = lapBar(cur), barColor = { 0.42, 0.88, 0.58 } })

	-- Records
	local rec = records()
	head("Records")
	if rec.bestHour then table2("  Best hour", ("|cff888888%s|r"):format(rec.bestHour.zone or ""), money(rec.bestHour.value), LAY.note) end
	if rec.bestSession then table2("  Best session (20 minutes or more)", ("|cff888888%s|r"):format(rec.bestSession.zone or ""), money(rec.bestSession.perHour) .. "/h", LAY.note) end
	local avg, n = self:AverageSession()
	if avg then
		row(("  Average of your last %d sessions"):format(n), money(avg) .. "/h")
		if elapsed >= 600 then
			local rate = L:PerHour()
			row("  This session against your average", ("%d%%"):format(rate / avg * 100 + 0.5), rate >= avg and 0.4 or 1, rate >= avg and 1 or 0.6, 0.4)
		end
	end
	local zones = {}
	for name, z in pairs(rec.zones) do zones[#zones + 1] = { name, z } end
	table.sort(zones, function(a, b) return a[2].perHour > b[2].perHour end)
	for i = 1, math.min(5, #zones) do row("  Best lap in " .. zones[i][1], money(zones[i][2].perHour) .. "/h") end
	if not rec.bestHour and not rec.bestSession and not avg and #zones == 0 then
		row("  Records fill in as you play (a best session from 20 minutes, a best lap from 15)", "", 0.6, 0.6, 0.6)
	end

	-- What to farm
	head("What to farm", "level " .. playerLevel())
	local grey = self:GreyNote()
	if grey then row("  " .. grey, "", 1, 0.6, 0.3, ICON.warn) end
	local ranked = self:Ranked(8)
	local shown, cap = 0, atCap()
	for _, st in ipairs(ranked) do
		if (st.xp or cap) and st.perHour then
			shown = shown + 1
			local when = st.greyAt and ("  |cff888888grey at %d|r"):format(st.greyAt) or ""
			out[#out + 1] = { ("  %s  |cff888888%s|r%s"):format(st.name, st.zone or "?", when), money(st.perHour) .. "/h", mob = st.name, icon = ICON.mob }
			if shown >= 5 then break end
		end
	end
	if shown == 0 then row(cap and "  Your mobs show here after 8 kills each" or "  Your mobs that still give XP show here after 8 kills each", "", 0.6, 0.6, 0.6) end
	local best
	for _, st in ipairs(ranked) do if st.perHour then best = st break end end
	if best and not best.xp and not cap then
		out[#out + 1] = { ("  Best for gold alone: %s (no XP)  |cff888888%s|r"):format(best.name, best.zone or "?"), money(best.perHour) .. "/h", mob = best.name }
	end
	local alts = self:Alternatives()
	if #alts > 0 then
		row("  Other mobs that drop your most valuable items (Questie / Dungeon Quest Atlas)", "", 0.8, 0.8, 0.8)
		for _, a in ipairs(alts) do
			local names = {}
			for _, o in ipairs(a.others) do
				local chance = tonumber(o.chance)
				names[#names + 1] = o.name .. (o.where and (" (" .. tostring(o.where) .. ")") or "") .. (chance and (" %d%%"):format(chance + 0.5) or "")
			end
			local info = G("GetItemInfo")
			local name, itemLink = nil, nil
			if info then name, itemLink = ME.Try(info, a.id) end
			name, itemLink = ME.Plain(name), ME.Plain(itemLink)
			out[#out + 1] = { ("    %s  from %s"):format(type(itemLink) == "string" and itemLink or (type(name) == "string" and name or ("item " .. a.id)),
				table.concat(names, ", ")), money(a.value), link = type(itemLink) == "string" and itemLink or ("item:" .. a.id) }
		end
	end
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------
function I:OnLogin()
	localNames()
	ME:On("UNIT_SPELLCAST_SUCCEEDED", onCast)
	ME:On("UNIT_SPELLCAST_START", onCast)
	ME:On("UNIT_SPELLCAST_CHANNEL_START", onCast)
	ME:On("UNIT_SPELLCAST_CHANNEL_STOP", onCast)
	ME:On("LOOT_READY", onLootOpened)
	ME:On("LOOT_OPENED", onLootOpened)
	-- One gathering cast is one loot window: the next one is something else.
	ME:On("LOOT_CLOSED", function() lootOpen, lootClosedAt, lastGather = false, GetTime(), nil end)
	-- Costs of farming, from the ledger.
	ME:Listen("LEDGER_UPDATED", function(category, d)
		if COSTS[category] and type(d) == "number" and d < 0 then
			local s = S()
			s.costs[category] = (s.costs[category] or 0) - d
		end
	end)
	-- A new lap on each zone change. A lap that has only just begun is not
	-- closed (you pass through, or fly over): it moves to the new zone.
	ME:On("ZONE_CHANGED_NEW_AREA", function()
		local s, here = S(), zone()
		if not s.lapStart then s.lapStart = snapshot(s) return end
		if s.lapStart.name == here then return end
		if not db().lapOnZone then s.lapStart.mixed = true
		elseif I:CurrentLap(s).elapsed >= 120 then I:Lap(nil, true)
		else s.lapStart.name = here end
	end)
	ME.NewTicker(1, tickTime)
	ME.NewTicker(60, function() pcall(I.Check) end)
end
