-- MageEverything: what each mob is worth.
--
-- Builds on the loot pricing (Loot.lua / Value.lua):
--   * Last kill: what the mob you just looted dropped, and what that was
--     worth, against its average.
--   * Per mob (saved per character): kills, corpses looted and found empty,
--     coin, item value, XP, each item's drop rate from your own loots, and
--     how long a kill takes you. From those: value per kill, gold and XP
--     per hour of fighting, and a ranking of the mobs you have farmed.
--   * Pulls: how many mobs you fight at once and which pull size pays best.
--   * Left on the ground: kills that had loot for you that you never opened.
--   * Dry streaks, with the odds of a streak that long at your drop rate.
--   * Bags: when they will be full at the rate you are filling them.
-- The combat log is not available to addons. Kills come from three things
-- the game does send, merged so one death counts once:
--   * PARTY_KILL (you or your party killed it; carries the corpse's GUID),
--   * the "X dies, you gain experience" line,
--   * a corpse you loot that neither of those announced.
-- Loot is tied to a corpse through the loot window, which names the corpse
-- each slot came from (the same GUID PARTY_KILL gave). In dungeons the game
-- hides those GUIDs, so kills are still counted but not named.
local _, ME = ...
local Farm = ME:NewModule("Farm")
local Value = ME.Value

local function db() return ME.db.loot end
local function G(name) return rawget(_G, name) end

local MAX_MOBS = 400        -- saved per character; the least recent go first
local RECENT = 25
local MERGE = 1.5           -- seconds within which two kill signals are one kill
local OBJECTS = "Herbs, ore and chests"

Farm.last = nil             -- the corpse looted last (see newCorpse)
Farm.recent = {}            -- newest first
Farm.pulls = {}             -- this session's fights, newest first

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
local function data()
	local root = ME.root
	root.farm = root.farm or {}
	local key = ME.charKey or "?"
	root.farm[key] = root.farm[key] or { mobs = {} }
	return root.farm[key]
end
Farm.Data = data

local function session() return ME.Loot.session end

-- k kills, l corpses looted, e corpses found empty, c coin, v item value,
-- x XP over xk kills, t seconds of fighting over tk timed kills,
-- items[id] = { n total, d drops, at = corpses opened at the last drop }
local function mob(name)
	local mobs = data().mobs
	local m = mobs[name]
	if not m then
		m = { k = 0, l = 0, e = 0, c = 0, v = 0, x = 0, xk = 0, t = 0, tk = 0, items = {} }
		mobs[name] = m
	end
	m.e, m.x, m.xk = m.e or 0, m.x or 0, m.xk or 0
	m.seen = time()
	m.zone = (G("GetZoneText") and GetZoneText()) or m.zone
	return m
end

local function prune()
	local mobs = data().mobs
	local n = 0
	for _ in pairs(mobs) do n = n + 1 end
	if n <= MAX_MOBS then return end
	local list = {}
	for name, m in pairs(mobs) do list[#list + 1] = { name, m.seen or 0 } end
	table.sort(list, function(a, b) return a[2] < b[2] end)
	for i = 1, n - MAX_MOBS do mobs[list[i][1]] = nil end
end

-- Numbers worked out for one mob.
function Farm:Stats(name)
	local m = data().mobs[name]
	if not m then return nil end
	local kills = math.max(m.k, m.l + (m.e or 0))
	local total = m.c + m.v
	local s = { name = name, kills = kills, looted = m.l, empty = m.e or 0, total = total, coin = m.c, items = m.v, zone = m.zone,
		perKill = kills > 0 and total / kills or 0, object = m.obj }
	if (m.xk or 0) > 0 then s.xpPerKill = m.x / m.xk end
	if m.tk > 0 then
		s.secPerKill = m.t / m.tk
		-- Per hour if you did nothing but fight this mob.
		if s.secPerKill > 0 then
			s.perHour = s.perKill / s.secPerKill * 3600
			if s.xpPerKill then s.xpPerHour = s.xpPerKill / s.secPerKill * 3600 end
		end
	end
	return s, m
end

-- Mobs sorted by gold per hour of fighting ("gold", the default), XP per
-- hour ("xp") or value per kill ("kill"). zone limits the list to one
-- zone; minKills leaves out thin data.
function Farm:Ranking(zone, minKills, by)
	local out = {}
	for name, m in pairs(data().mobs) do
		if not m.obj and (not zone or m.zone == zone) and math.max(m.k, m.l) >= (minKills or 3) then
			out[#out + 1] = (self:Stats(name))
		end
	end
	local key = by == "xp" and "xpPerHour" or (by == "kill" and "perKill" or "perHour")
	table.sort(out, function(a, b)
		local x, y = a[key] or -1, b[key] or -1
		if x ~= y then return x > y end
		return a.perKill > b.perKill
	end)
	return out
end

-- Drop table of one mob from your own loots:
--   { id, rate (0-1), margin (95% +/-), avg, n, dry (corpses since the
--     last one), odds (chance of a dry run that long at this rate) }
function Farm:Drops(name)
	local m = data().mobs[name]
	local out = {}
	local opened = m and (m.l + (m.e or 0)) or 0
	if opened == 0 then return out end
	for id, it in pairs(m.items) do
		local rate = math.min(1, it.d / opened)
		local dry = opened - (it.at or opened)
		out[#out + 1] = { id = id, rate = rate, margin = 1.96 * math.sqrt(rate * (1 - rate) / opened), avg = it.n / math.max(1, it.d),
			n = it.n, dry = dry, odds = (dry > 0 and rate < 1) and (1 - rate) ^ dry or nil }
	end
	table.sort(out, function(a, b) return a.rate > b.rate end)
	return out
end

-- Which mobs dropped an item for you: { name, rate, drops, opened }.
function Farm:Sources(id)
	local out = {}
	for name, m in pairs(data().mobs) do
		local it = m.items[id]
		local opened = m.l + (m.e or 0)
		if it and opened > 0 and not m.obj then
			out[#out + 1] = { name = name, rate = math.min(1, it.d / opened), drops = it.d, opened = opened }
		end
	end
	table.sort(out, function(a, b) return a.rate > b.rate end)
	return out
end

---------------------------------------------------------------------------
-- Who is who: corpse GUID -> mob name
---------------------------------------------------------------------------
local names, nameCount, levels = {}, 0, {}
local function remember(unit)
	local guid = ME.Plain(ME.Try(UnitGUID, unit))
	local name = guid and ME.Plain((UnitName(unit)))
	if not name then return end
	local lvl = ME.Plain(ME.Try(UnitLevel, unit))
	if type(lvl) == "number" and lvl > 0 then levels[guid] = lvl end
	if names[guid] then return end
	if nameCount > 400 then names, nameCount, levels = {}, 0, {} end
	names[guid] = name
	nameCount = nameCount + 1
end

local function seenName(guid)
	if not guid then return nil end
	if names[guid] then return names[guid] end
	for _, unit in ipairs({ "target", "mouseover", "softinteract" }) do
		if ME.Plain(ME.Try(UnitGUID, unit)) == guid then
			local n = ME.Plain((UnitName(unit)))
			if n then names[guid] = n return n end
		end
	end
	return nil
end

local function isCreature(guid)
	return type(guid) == "string" and (guid:find("^Creature") ~= nil or guid:find("^Vehicle") ~= nil)
end

local function fallbackName(guid)
	if type(guid) == "string" and guid ~= "?" and not isCreature(guid) then return OBJECTS end
	local id = type(guid) == "string" and guid:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)")
	return id and ("Mob #" .. id) or "Unknown"
end

---------------------------------------------------------------------------
-- Kills: PARTY_KILL and the XP line, merged
---------------------------------------------------------------------------
local kills = {}       -- guid -> { at, name, pull, lootable, opened, empty }
local recent = {}      -- kill signals of the last moments: { at, name, guid, pk, xp, counted, pull }
local pull             -- the fight in progress

local function count(e)
	if e.counted then return end
	e.counted = true
	local ses = session()
	local paused = ME.Loot:Paused()
	if not paused then
		ses.kills, ses.sinceGreen = ses.kills + 1, ses.sinceGreen + 1
		if e.name then ses.mobKills[e.name] = (ses.mobKills[e.name] or 0) + 1 end
	end
	ME.Loot:Activity()
	ME.Loot:CountKill()
	if pull then
		pull.kills = pull.kills + 1
		e.pull = pull
		if e.name then pull.names[#pull.names + 1] = e.name end
	end
	if e.name then
		local m = mob(e.name)
		m.k = m.k + 1
		-- Its level (for "still gives XP" in the farm suggestions).
		local lvl = e.guid and levels[e.guid]
		if lvl then m.lvl = lvl end
		prune()
	end
	if e.guid and kills[e.guid] then kills[e.guid].pull, kills[e.guid].name = e.pull, e.name end
	ME:Fire("FARM_KILL", e.name)
end

local function addXP(e, amount)
	if not e.name or not amount then return end
	local m = mob(e.name)
	m.x, m.xk = m.x + amount, m.xk + 1
	if e.pull then e.pull.xp = e.pull.xp + amount end
end

-- After a kill: does the corpse have loot for you? If it never does, it
-- was an empty kill (which still counts towards drop rates).
local function lootCheck(guid)
	local k = kills[guid]
	if not k or k.opened then return end
	local can = G("CanLootUnit")
	if not can then return end
	local ok, hasLoot = pcall(can, guid)
	if not ok then return end
	hasLoot = ME.Plain(hasLoot)
	if hasLoot == true then
		if not k.lootable then
			Farm.seen.lootable = Farm.seen.lootable + 1
			k.lootable = true
			ME:Fire("FARM_UPDATED")
		end
	elseif hasLoot == false and not k.lootable and k.name and not k.empty then
		k.empty = true
		Farm.seen.empty = Farm.seen.empty + 1
		local m = mob(k.name)
		m.e = m.e + 1
	end
end

-- Corpses with loot for you that are still waiting (killed in the last
-- three minutes and not opened).
function Farm:Unlooted()
	local n, now = 0, GetTime()
	for _, k in pairs(kills) do
		if k.lootable and not k.opened and now - k.at < 180 then n = n + 1 end
	end
	return n
end

-- Corpses that had loot for you and were never opened: left on the ground.
local function sweep()
	local now = GetTime()
	local ses = session()
	for guid, k in pairs(kills) do
		if now - k.at > 180 then
			if k.lootable and not k.opened then
				ses.left = (ses.left or 0) + 1
				local s = k.name and Farm:Stats(k.name)
				ses.leftValue = (ses.leftValue or 0) + ((s and s.looted > 0) and (s.total / s.looted) or 0)
			end
			kills[guid] = nil
		end
	end
end
Farm.Sweep = sweep

-- What the kill sources have delivered this login (for /mage diag).
Farm.seen = { pk = 0, pkHidden = 0, xp = 0, merged = 0, lootable = 0, empty = 0 }

-- One kill signal: kind is "pk" (PARTY_KILL) or "xp" (the XP line).
local function signal(kind, name, guid, amount)
	local now = GetTime()
	Farm.seen[kind] = Farm.seen[kind] + 1
	if kind == "pk" and not guid then Farm.seen.pkHidden = Farm.seen.pkHidden + 1 end
	for i = #recent, 1, -1 do
		local e = recent[i]
		if now - e.at > MERGE then
			table.remove(recent, i)
		elseif not e[kind] and (e.name == name or not e.name or not name) then
			-- The same death, seen the other way.
			Farm.seen.merged = Farm.seen.merged + 1
			e[kind] = true
			e.name = e.name or name
			e.guid = e.guid or guid
			if e.guid and e.name then names[e.guid] = names[e.guid] or e.name end
			if guid and not kills[guid] then
				kills[guid] = { at = now, name = e.name, pull = e.pull }
				ME.After(MERGE + 0.2, function() lootCheck(guid) end)
			end
			count(e)
			if kind == "xp" then addXP(e, amount) end
			return e
		end
	end
	local e = { at = now, name = name, guid = guid, [kind] = true }
	recent[#recent + 1] = e
	if guid then
		kills[guid] = { at = now, name = name }
		ME.After(MERGE + 0.2, function() lootCheck(guid) end)
	end
	if name then
		count(e)
		if kind == "xp" then addXP(e, amount) end
	else
		-- No name yet: the XP line may bring it. Count it when the wait is over.
		ME.After(MERGE + 0.1, function()
			if not e.counted then
				if e.guid and isCreature(e.guid) then e.name = fallbackName(e.guid) end
				count(e)
			end
		end)
	end
	return e
end

local function onPartyKill(_, target)
	if not db().enabled then return end
	local guid = ME.Plain(target)
	if type(guid) ~= "string" then
		-- Dungeons hide who died: a kill without a name.
		signal("pk", nil, nil)
		return
	end
	if not isCreature(guid) then return end -- players and pets are not farm kills
	signal("pk", seenName(guid), guid)
end

---------------------------------------------------------------------------
-- Pulls: one fight, however many mobs
---------------------------------------------------------------------------
local function pullOver(p, ended)
	p.dur = ended - p.start
	session().combat = (session().combat or 0) + p.dur
	ME:Fire("FARM_PULL", p)
	if p.kills == 0 then return end
	table.insert(Farm.pulls, 1, p)
	for i = #Farm.pulls, 301, -1 do Farm.pulls[i] = nil end
	-- A kill's time is the fight's length shared between what died in it.
	local share = p.dur / p.kills
	if share <= 300 then
		for _, name in ipairs(p.names) do
			local m = mob(name)
			m.t, m.tk = m.t + share, m.tk + 1
		end
	end
	ME:Fire("FARM_UPDATED")
end

-- This session's pulls grouped by how many mobs died in them:
--   { label, pulls, kills, seconds, value, xp, deaths, perHour, xpPerHour }
function Farm:PullSizes()
	local buckets = { { label = "1 mob", max = 1 }, { label = "2 mobs", max = 2 }, { label = "3-4 mobs", max = 4 }, { label = "5+ mobs", max = 999 } }
	for _, b in ipairs(buckets) do b.pulls, b.kills, b.seconds, b.value, b.xp, b.deaths = 0, 0, 0, 0, 0, 0 end
	for _, p in ipairs(self.pulls) do
		for _, b in ipairs(buckets) do
			if p.kills <= b.max then
				b.pulls, b.kills, b.seconds = b.pulls + 1, b.kills + p.kills, b.seconds + p.dur
				b.value, b.xp, b.deaths = b.value + p.value, b.xp + p.xp, b.deaths + (p.died and 1 or 0)
				break
			end
		end
	end
	local out = {}
	for _, b in ipairs(buckets) do
		if b.pulls > 0 then
			if b.seconds > 0 then
				b.perHour, b.xpPerHour = b.value / b.seconds * 3600, b.xp / b.seconds * 3600
			end
			out[#out + 1] = b
		end
	end
	return out
end

---------------------------------------------------------------------------
-- The loot window: which corpse each slot came from
---------------------------------------------------------------------------
local pending = {}     -- slot -> { coin, link, qty, guids = { guid = qty } }
local corpses = {}     -- guid -> corpse record (this session)
local snapAt = 0

-- What a loot window with a hidden owner can still come from a mob by.
local FROM_MOBS = { Mobs = true, Skinning = true, Other = true }
local function newCorpse(guid)
	local c = corpses[guid]
	if c then return c end
	local k = kills[guid]
	local name = seenName(guid) or (k and k.name)
	-- Hidden, but you were just picking, mining, fishing or opening it.
	if guid == "?" and ME.Insights and not FROM_MOBS[ME.Insights:SourceNow()] then name = OBJECTS end
	-- Not seen by name: the mob you last got XP for, if that was just now.
	if not name and (isCreature(guid) or guid == "?") then
		for i = #recent, 1, -1 do
			if recent[i].name and GetTime() - recent[i].at < 30 then name = recent[i].name break end
		end
	end
	name = name or fallbackName(guid)
	c = { guid = guid, name = name, at = GetTime(), coin = 0, value = 0, items = {} }
	corpses[guid] = c
	table.insert(Farm.recent, 1, c)
	for i = #Farm.recent, RECENT + 1, -1 do
		corpses[Farm.recent[i].guid] = nil
		Farm.recent[i] = nil
	end
	local m = mob(name)
	-- A herb, a vein or a chest is not a mob, whatever it is called.
	if isCreature(guid) then m.obj = nil elseif guid ~= "?" or name == OBJECTS then m.obj = true end
	m.l = m.l + 1
	if k then
		k.opened = true
		if k.empty then m.e = math.max(0, m.e - 1) end -- it had something after all
	elseif isCreature(guid) and not m.obj and m.k < m.l + m.e then
		-- A corpse nothing announced (a kill left to you, or a death the
		-- game did not report): it is a kill all the same.
		m.k = m.l + m.e
	end
	return c
end

local function snapshot()
	if not db().enabled or GetTime() - snapAt < 0.05 then return end
	snapAt = GetTime()
	wipe(pending)
	local n = (G("GetNumLootItems") and G("GetLootSlotInfo")) and GetNumLootItems() or 0
	local source = G("GetLootSourceInfo")
	local MONEY = (G("Enum") and Enum.LootSlotType and Enum.LootSlotType.Money) or 2
	for slot = 1, n do
		local kind = G("GetLootSlotType") and ME.Plain(GetLootSlotType(slot))
		local _, text, qty = GetLootSlotInfo(slot)
		local p = { qty = ME.Plain(qty) or 1, guids = {} }
		if kind == MONEY then
			p.coin = ME.Loot.ParseMoney(ME.Plain(text))
		else
			p.link = ME.Plain(G("GetLootSlotLink") and GetLootSlotLink(slot))
		end
		if source then
			local r = { pcall(source, slot) }
			if r[1] then
				for i = 2, #r, 2 do
					local guid, q = ME.Plain(r[i]), ME.Plain(r[i + 1])
					if type(guid) == "string" then p.guids[guid] = (p.guids[guid] or 0) + (q or 1) end
				end
			end
		end
		if p.coin or p.link then pending[slot] = p end
	end
end

-- A slot was taken: credit the corpse(s) it came from.
local function credit(slot)
	local p = pending[slot]
	if not p then return end
	pending[slot] = nil
	-- For the loot totals when the game hides the loot message's text.
	ME:Fire("LOOT_SLOT_TAKEN", p.link, p.qty, p.coin)
	-- (The game gives a pile of coin the quantity 0.)
	local guids = p.guids
	if next(guids) == nil then guids = { ["?"] = math.max(1, p.qty or 1) } end
	local info = p.link and Value:Info(p.link)
	local each = p.link and (Value:Best(p.link, info)) or 0
	local id = p.link and tonumber(p.link:match("item:(%d+)"))
	local totalQty = 0
	for _, q in pairs(guids) do totalQty = totalQty + q end
	if totalQty <= 0 then
		for guid in pairs(guids) do guids[guid], totalQty = 1, totalQty + 1 end
	end
	for guid, q in pairs(guids) do
		local c = newCorpse(guid)
		local m = mob(c.name)
		local k = kills[guid]
		local value
		if p.coin then
			value = p.coin * q / math.max(1, totalQty)
			c.coin = c.coin + value
			m.c = m.c + value
		else
			value = each * q
			c.value = c.value + value
			c.items[#c.items + 1] = { link = p.link, qty = q, value = value, quality = info and info.quality or 1 }
			m.v = m.v + value
			if id then
				local it = m.items[id] or { n = 0, d = 0 }
				it.n, it.d, it.at = it.n + q, it.d + 1, m.l + (m.e or 0)
				m.items[id] = it
			end
			if info and info.quality >= 2 then session().sinceGreen = 0 end
		end
		if k and k.pull then k.pull.value = k.pull.value + value end
		if not ME.Loot:Paused() then
			local ses = session()
			ses.mobValue[c.name] = (ses.mobValue[c.name] or 0) + value
		end
		Farm.last = c
	end
	ME:Fire("FARM_UPDATED")
end

---------------------------------------------------------------------------
-- Bags: when they will be full
---------------------------------------------------------------------------
local bagSamples = {} -- { at, free }, oldest first

local function bagSample()
	local free = ME.Chores and ME.Chores.FreeSlots and ME.Chores.FreeSlots()
	if not free then return end
	local now = GetTime()
	bagSamples[#bagSamples + 1] = { at = now, free = free }
	while bagSamples[1] and now - bagSamples[1].at > 900 do table.remove(bagSamples, 1) end
end
Farm.BagSample = bagSample

-- Minutes until the bags are full at the rate of the last 15 minutes, and
-- the free slots now. The minutes are nil when the bags are not filling.
function Farm:BagsFullIn()
	local first, last = bagSamples[1], bagSamples[#bagSamples]
	if not first or first == last then return nil, last and last.free end
	local minutes = (last.at - first.at) / 60
	local used = first.free - last.free
	if minutes < 2 or used <= 0 then return nil, last.free end
	return last.free / (used / minutes), last.free
end

---------------------------------------------------------------------------
-- Text for the gold bar and reports
---------------------------------------------------------------------------
-- "Defias Thug  9s 40c  (avg 7s 10c over 23)"
function Farm:LastLine()
	local c = self.last
	if not c then return nil end
	local s = self:Stats(c.name)
	local text = ("%s  |cffffffff%s|r"):format(c.name == OBJECTS and "Gathered" or c.name, Value.Money(c.coin + c.value))
	if s and s.kills >= 2 then
		text = text .. ("  |cff999999avg %s over %d|r"):format(Value.Money(s.perKill), s.kills)
	end
	return text
end

-- A verdict on a mob against everything you have farmed this character.
function Farm:Verdict(name)
	local s = self:Stats(name)
	if not s or s.kills < 5 or not s.perHour then return nil end
	local all = self:Ranking(nil, 5)
	if #all < 3 then return nil end
	local rank
	for i, o in ipairs(all) do if o.name == name then rank = i break end end
	if not rank then return nil end
	local third = math.max(1, math.floor(#all / 3))
	if rank <= third then return "good farm", 0.3, 1, 0.4 end
	if rank > #all - third then return "poor farm", 1, 0.4, 0.3 end
	return "average", 1, 0.85, 0.3
end

function Farm:Describe()
	local n = 0
	for _ in pairs(data().mobs) do n = n + 1 end
	local z = Farm.seen
	return ("%d mobs tracked; this login: kill events %d (%d with the mob hidden), XP kill lines %d, matched pairs %d, corpses with loot %d, empty %d; corpse check %s, loot sources %s")
		:format(n, z.pk, z.pkHidden, z.xp, z.merged, z.lootable, z.empty, G("CanLootUnit") and "available" or "missing",
			G("GetLootSourceInfo") and "available" or "missing")
end

-- Forgets this character's mob data; returns an undo.
function Farm:Reset()
	local d = data()
	local mobs, last, corpseList, pulls = d.mobs, Farm.last, Farm.recent, Farm.pulls
	d.mobs = {}
	Farm.last, Farm.recent, Farm.pulls = nil, {}, {}
	wipe(corpses)
	wipe(kills)
	wipe(recent)
	ME:Fire("FARM_UPDATED")
	return function()
		d.mobs, Farm.last, Farm.recent, Farm.pulls = mobs, last, corpseList, pulls
		ME:Fire("FARM_UPDATED")
	end
end

---------------------------------------------------------------------------
-- Tooltips: a mob's worth on its tooltip, an item's sources on its own
---------------------------------------------------------------------------
local function unitTip(tip)
	if not db().enabled or not db().tooltips or tip ~= GameTooltip then return end
	local name = ME.Plain((UnitName("mouseover")))
	local s = name and data().mobs[name] and Farm:Stats(name)
	if not s or s.kills < 1 or s.object then return end
	local line = ("%d kills, %s each"):format(s.kills, Value.Money(s.perKill))
	if s.perHour then line = line .. (", %s/h fighting"):format(Value.Money(s.perHour)) end
	local verdict, r, g, b = Farm:Verdict(name)
	tip:AddDoubleLine("|cff69ccf0Farm|r " .. line, verdict or "", 0.85, 0.85, 0.85, r or 1, g or 1, b or 1)
end

local function itemTip(tip, tipData)
	if not db().enabled or not db().tooltips then return end
	if tip ~= GameTooltip and tip ~= G("ItemRefTooltip") then return end
	local id = type(tipData) == "table" and ME.Plain(tipData.id)
	if type(id) ~= "number" then return end
	for _, line in ipairs(ME.Bags and ME.Bags:TipLines(id) or {}) do tip:AddLine("|cff69ccf0" .. line .. "|r") end
	local src = Farm:Sources(id)
	for i = 1, math.min(3, #src) do
		local s = src[i]
		tip:AddDoubleLine((i == 1 and "|cff69ccf0Dropped for you by|r " or "    ") .. s.name,
			("%d%%  (%d of %d)"):format(s.rate * 100 + 0.5, s.drops, s.opened), 0.85, 0.85, 0.85, 0.85, 0.85, 0.85)
	end
	-- Not dropped for you yet: where it drops and who sells it, from
	-- Questie's database and Dungeon Quest Atlas (when installed).
	if #src == 0 and ME.Providers and db().sourceTips ~= false then
		local drops = ME.Providers:Drops(id, 2)
		for i, d in ipairs(drops) do
			tip:AddDoubleLine((i == 1 and "|cff69ccf0Drops from|r " or "    ") .. d.name,
				(d.chance and ("%d%%  "):format(d.chance + 0.5) or "") .. (d.where or ""), 0.85, 0.85, 0.85, 0.7, 0.7, 0.7)
		end
		local vendors = ME.Providers:Vendors(id, 1)
		if vendors[1] then
			tip:AddDoubleLine("|cff69ccf0Sold by|r " .. vendors[1].name, vendors[1].where or "", 0.85, 0.85, 0.85, 0.7, 0.7, 0.7)
		end
	end
end

function Farm:OnLogin()
	-- Herbs and veins that versions before 1.44 filed as mobs: looted, but
	-- never killed, fought or worth XP.
	for name, m in pairs(data().mobs) do
		if not m.obj and name ~= "Unknown" and (m.l or 0) > 0 and (m.k or 0) == 0 and (m.xk or 0) == 0 and (m.tk or 0) == 0 then m.obj = true end
	end
	-- Snapshot first (this module loads before Chores, whose faster
	-- auto-loot empties the window on the same event).
	ME:On("LOOT_READY", snapshot)
	ME:On("LOOT_OPENED", snapshot)
	ME:On("LOOT_SLOT_CLEARED", credit)
	ME:On("LOOT_CLOSED", function()
		wipe(pending)
		-- A corpse whose identity the game hides: the next one is another.
		corpses["?"] = nil
	end)
	ME:On("PLAYER_TARGET_CHANGED", function() remember("target") end)
	ME:On("UPDATE_MOUSEOVER_UNIT", function() remember("mouseover") end)
	ME:On("NAME_PLATE_UNIT_ADDED", remember)
	ME:On("PARTY_KILL", onPartyKill)
	ME:Listen("XP_FEED", function(amount, kind, label)
		if kind == "kill" and type(label) == "string" and db().enabled then signal("xp", label, nil, tonumber(amount)) end
	end)
	ME:Listen("COMBAT", function(on)
		if on then
			pull = { start = GetTime(), kills = 0, value = 0, xp = 0, names = {} }
		elseif pull then
			-- Kill signals can trail the end of the fight by a moment.
			local p, ended = pull, GetTime()
			ME.After(MERGE + 0.3, function()
				if pull == p then pull = nil end
				pullOver(p, ended)
			end)
		end
	end)
	ME:On("PLAYER_DEAD", function() if pull then pull.died = true end end)
	ME:On("BAG_UPDATE_DELAYED", bagSample)
	ME.NewTicker(30, sweep)
	ME.After(3, bagSample)
	local proc = G("TooltipDataProcessor")
	local kinds = G("Enum") and Enum.TooltipDataType
	if proc and proc.AddTooltipPostCall and kinds then
		if kinds.Unit then pcall(proc.AddTooltipPostCall, kinds.Unit, ME.Timed("tooltip: unit (Farm)", function(tip) pcall(unitTip, tip) end)) end
		if kinds.Item then pcall(proc.AddTooltipPostCall, kinds.Item, ME.Timed("tooltip: item (Farm)", function(tip, d) pcall(itemTip, tip, d) end)) end
	end
end
