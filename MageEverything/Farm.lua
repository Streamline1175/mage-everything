-- MageEverything: what each mob is worth.
--
-- Builds on the loot pricing (Loot.lua / Value.lua):
--   * Last kill: what the mob you just looted dropped, and what that was
--     worth, against its average.
--   * Per mob (saved per character): kills, corpses looted, coin, item
--     value, each item's drop rate from your own kills, and how long a kill
--     takes you. From those: value per kill and gold per hour of fighting,
--     which ranks the best mobs to farm in a zone.
--   * Dry streaks: kills since the last green-or-better drop.
-- The combat log is not available to addons, so:
--   * a kill is counted from the game's "X dies, you gain experience" line
--     (so mobs that give no XP only count when looted),
--   * loot is tied to a mob through the loot window, which names the
--     corpse each slot came from,
--   * a kill's time is the fight's length shared between the mobs that
--     died in it.
local _, ME = ...
local Farm = ME:NewModule("Farm")
local Value = ME.Value

local function db() return ME.db.loot end
local function G(name) return rawget(_G, name) end

local MAX_MOBS = 400        -- saved per character; the least recent go first
local RECENT = 25

Farm.last = nil             -- the corpse looted last (see newCorpse)
Farm.recent = {}            -- newest first
-- Session counters (kills, kills since a green-or-better drop) live in
-- the loot session, so they survive a reload with it.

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

-- k kills (from XP lines), l corpses looted, c coin, v item value,
-- t seconds of fighting over tk timed kills, items[id] = { n total, d drops }
local function mob(name)
	local mobs = data().mobs
	local m = mobs[name]
	if not m then
		m = { k = 0, l = 0, c = 0, v = 0, t = 0, tk = 0, items = {} }
		mobs[name] = m
	end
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
	local kills = math.max(m.k, m.l)
	local total = m.c + m.v
	local s = { name = name, kills = kills, looted = m.l, total = total, coin = m.c, items = m.v, zone = m.zone,
		perKill = kills > 0 and total / kills or 0 }
	if m.tk > 0 then
		s.secPerKill = m.t / m.tk
		-- Gold per hour if you did nothing but fight this mob.
		if s.secPerKill > 0 then s.perHour = s.perKill / s.secPerKill * 3600 end
	end
	return s, m
end

-- Mobs sorted by gold per hour of fighting (then value per kill). zone
-- limits the list to one zone; minKills leaves out thin data.
function Farm:Ranking(zone, minKills)
	local out = {}
	for name, m in pairs(data().mobs) do
		if (not zone or m.zone == zone) and math.max(m.k, m.l) >= (minKills or 3) then
			out[#out + 1] = (self:Stats(name))
		end
	end
	table.sort(out, function(a, b)
		local x, y = a.perHour or -1, b.perHour or -1
		if x ~= y then return x > y end
		return a.perKill > b.perKill
	end)
	return out
end

-- Drop table of one mob from your own loots: { id, rate (0-1), avg, n }.
function Farm:Drops(name)
	local m = data().mobs[name]
	local out = {}
	if not m or m.l == 0 then return out end
	for id, it in pairs(m.items) do
		out[#out + 1] = { id = id, rate = it.d / m.l, avg = it.n / math.max(1, it.d), n = it.n }
	end
	table.sort(out, function(a, b) return a.rate > b.rate end)
	return out
end

---------------------------------------------------------------------------
-- Who is who: corpse GUID -> mob name
---------------------------------------------------------------------------
local names, nameCount = {}, 0
local function remember(unit)
	local guid = ME.Plain(ME.Try(UnitGUID, unit))
	local name = guid and ME.Plain(UnitName(unit))
	if not name or names[guid] then return end
	if nameCount > 400 then names, nameCount = {}, 0 end
	names[guid] = name
	nameCount = nameCount + 1
end

local lastKill -- { name, at } from the XP line
local function nameOf(guid)
	if guid then
		if names[guid] then return names[guid] end
		for _, unit in ipairs({ "target", "mouseover", "softinteract" }) do
			if ME.Plain(ME.Try(UnitGUID, unit)) == guid then
				local n = ME.Plain(UnitName(unit))
				if n then names[guid] = n return n end
			end
		end
	end
	-- Not seen by name: the mob you last got XP for, if that was just now.
	if lastKill and GetTime() - lastKill.at < 30 then return lastKill.name end
	local id = guid and guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)")
	return id and ("Mob #" .. id) or "Unknown"
end

---------------------------------------------------------------------------
-- The loot window: which corpse each slot came from
---------------------------------------------------------------------------
local pending = {}     -- slot -> { coin, link, qty, guids = { guid = qty } }
local corpses = {}     -- guid -> corpse record (this session)
local snapAt = 0

local function newCorpse(guid)
	local c = corpses[guid]
	if c then return c end
	local name = nameOf(guid)
	c = { guid = guid, name = name, at = GetTime(), coin = 0, value = 0, items = {} }
	corpses[guid] = c
	table.insert(Farm.recent, 1, c)
	for i = #Farm.recent, RECENT + 1, -1 do
		corpses[Farm.recent[i].guid] = nil
		Farm.recent[i] = nil
	end
	local m = mob(name)
	m.l = m.l + 1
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
	local guids, count = p.guids, 0
	for _ in pairs(guids) do count = count + 1 end
	if count == 0 then guids, count = { ["?"] = p.qty or 1 }, 1 end
	local info = p.link and Value:Info(p.link)
	local each = p.link and (Value:Best(p.link, info)) or 0
	local id = p.link and tonumber(p.link:match("item:(%d+)"))
	local totalQty = 0
	for _, q in pairs(guids) do totalQty = totalQty + q end
	for guid, q in pairs(guids) do
		local c = newCorpse(guid)
		local m = mob(c.name)
		if p.coin then
			local share = p.coin * q / math.max(1, totalQty)
			c.coin = c.coin + share
			m.c = m.c + share
		else
			local value = each * q
			c.value = c.value + value
			c.items[#c.items + 1] = { link = p.link, qty = q, value = value, quality = info and info.quality or 1 }
			m.v = m.v + value
			if id then
				local it = m.items[id] or { n = 0, d = 0 }
				it.n, it.d = it.n + q, it.d + 1
				m.items[id] = it
			end
			if info and info.quality >= 2 then ME.Loot.session.sinceGreen = 0 end
		end
		Farm.last = c
	end
	ME:Fire("FARM_UPDATED")
end

---------------------------------------------------------------------------
-- Kills and how long they take
---------------------------------------------------------------------------
local fightStart, fightKills

local function onKill(name)
	local m = mob(name)
	m.k = m.k + 1
	lastKill = { name = name, at = GetTime() }
	local ses = ME.Loot.session
	ses.kills, ses.sinceGreen = ses.kills + 1, ses.sinceGreen + 1
	if fightKills then fightKills[#fightKills + 1] = name end
	prune()
end

local function fightOver(start, kills, ended)
	if not start or not kills or #kills == 0 then return end
	local share = (ended - start) / #kills
	-- A fight left running (long kiting, a wipe) says little about one mob.
	if share > 300 then return end
	for _, name in ipairs(kills) do
		local m = mob(name)
		m.t, m.tk = m.t + share, m.tk + 1
	end
	ME:Fire("FARM_UPDATED")
end

---------------------------------------------------------------------------
-- Text for the gold bar and reports
---------------------------------------------------------------------------
-- "Defias Thug  9s 40c  (avg 7s 10c over 23)"
function Farm:LastLine()
	local c = self.last
	if not c then return nil end
	local s = self:Stats(c.name)
	local text = ("%s  |cffffffff%s|r"):format(c.name, Value.Money(c.coin + c.value))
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

function Farm:Reset()
	data().mobs = {}
	Farm.last, Farm.recent = nil, {}
	wipe(corpses)
	ME:Fire("FARM_UPDATED")
end

function Farm:OnLogin()
	-- Snapshot first (this module loads before Chores, whose faster
	-- auto-loot empties the window on the same event).
	ME:On("LOOT_READY", snapshot)
	ME:On("LOOT_OPENED", snapshot)
	ME:On("LOOT_SLOT_CLEARED", credit)
	ME:On("LOOT_CLOSED", function() wipe(pending) end)
	ME:On("PLAYER_TARGET_CHANGED", function() remember("target") end)
	ME:On("UPDATE_MOUSEOVER_UNIT", function() remember("mouseover") end)
	ME:On("NAME_PLATE_UNIT_ADDED", remember)
	ME:Listen("XP_FEED", function(_, kind, label)
		if kind == "kill" and type(label) == "string" and db().enabled then onKill(label) end
	end)
	ME:Listen("COMBAT", function(on)
		if on then
			fightStart, fightKills = GetTime(), {}
		else
			-- The XP line can trail the end of the fight by a moment.
			local start, kills, ended = fightStart, fightKills, GetTime()
			C_Timer.After(0.5, function() fightOver(start, kills, ended) end)
		end
	end)
end
