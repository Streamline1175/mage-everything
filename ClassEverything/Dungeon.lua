-- ClassEverything: dungeon runs and group loot.
--
--   * Runs. A run starts when you enter a dungeon or raid. Leaving and
--     coming back (a corpse run) continues it; a reset is noticed from the
--     instance's id (read from your own spell casts) or the game's "has
--     been reset" line, and starts a new run. It records time, time spent
--     fighting, XP, kills, deaths, bosses with split times, your coin and
--     loot value, and everything each party member got with its value.
--   * Rolls. Every need / greed roll is read from the game's loot history:
--     who chose what, the numbers, the winner, and which boss it came from.
--     Each member's loot is split into "needed" (kept as an upgrade) and
--     "cash" (greed and plain pickups), for a fair picture of who got what.
--   * Roll advice when a roll starts: Need if it is an upgrade for you,
--     otherwise what it is worth, and a nudge if someone else needs it. It
--     never rolls for you.
--   * Boss loot, learned from your own runs (no shipped database): what
--     each boss has dropped and how often, and which bosses still ahead
--     can drop an upgrade for you.
--   * The instance limit: instances entered in the last hour, counted from
--     when you left each one, and when the next slot frees.
--   * Mage services: water and food handed out per player, portals, tips.
--   * At the end: a summary banner and chat lines, compared with your
--     earlier runs of the same dungeon and with your open-world rate; the
--     repair bill at the next vendor is taken off for a net figure.
local _, ME = ...
local Dungeon = ME:NewModule("Dungeon")
local Value = ME.Value

local function db() return ME.db.loot end
local function G(name) return rawget(_G, name) end

local GRACE = 600      -- seconds outside before a run is closed
local MAX_RUNS = 60
local YOU = "You"

Dungeon.run = nil      -- the run in progress
Dungeon.lastRun = nil
Dungeon.services = { given = {}, portals = 0, tips = 0 } -- outside runs, this session

local function saved()
	local d = ME.Farm.Data()
	d.runs = d.runs or {}
	d.entries = d.entries or {}
	d.dungeons = d.dungeons or {}
	return d
end

local function clock(seconds)
	seconds = math.floor(seconds + 0.5)
	if seconds >= 3600 then return ("%dh %02dm"):format(seconds / 3600, seconds % 3600 / 60) end
	return ("%dm %02ds"):format(seconds / 60, seconds % 60)
end
Dungeon.Clock = clock

-- Players are matched by name without spaces, realm or case (names here
-- can be two words, and chat and the loot history write them differently).
local function keyOf(name)
	return (tostring(name):gsub("%-.*$", ""):gsub("%s+", ""):lower())
end

---------------------------------------------------------------------------
-- The instance limit
---------------------------------------------------------------------------
-- Instances counted against the hourly limit, and seconds until a slot
-- frees (nil when under the limit). An instance counts for an hour from
-- when you last left it.
function Dungeon:HourCount()
	local now, n, oldest = time(), 0, nil
	for _, e in ipairs(saved().entries) do
		local t = e.left or now
		if now - t < 3600 then
			n = n + 1
			if not oldest or t < oldest then oldest = t end
		end
	end
	local limit = db().hourLimit or 5
	local wait = (limit > 0 and n >= limit and oldest) and math.max(0, oldest + 3600 - now) or nil
	return n, wait
end
Dungeon.EnteredLastHour = Dungeon.HourCount

local lately = {} -- pickups of the last moments, to count each once

---------------------------------------------------------------------------
-- Run lifecycle
---------------------------------------------------------------------------
local function instance()
	if not G("IsInInstance") then return nil end
	local inside, kind = IsInInstance()
	inside, kind = ME.Bool(inside), ME.Plain(kind)
	if not inside or (kind ~= "party" and kind ~= "raid") then return nil end
	local name, _, _, _, _, _, _, map = GetInstanceInfo()
	return ME.Plain(name) or "Dungeon", ME.Plain(map) or 0, kind
end

local function member(run, name)
	local key = name == YOU and YOU or keyOf(name)
	local m = run.party[key]
	if not m then
		m = { name = name, value = 0, need = 0, count = 0, items = {}, chat = {}, hist = {} }
		run.party[key] = m
	end
	return m
end

local function dungeonData(name)
	local all = saved().dungeons
	all[name] = all[name] or { bosses = {}, order = {} }
	return all[name]
end

local function bossData(dungeon, boss)
	local d = dungeonData(dungeon)
	if not d.bosses[boss] then
		d.bosses[boss] = { kills = 0, split = 0, splitN = 0, items = {} }
		d.order[#d.order + 1] = boss
	end
	return d.bosses[boss]
end

-- Seconds of a run (time away between leaving and coming back left out),
-- my value, the whole party's item value.
function Dungeon:Totals(run)
	run = run or self.run
	if not run then return nil end
	local party = run.mine
	for key, m in pairs(run.party) do
		if key ~= YOU then party = party + m.value end
	end
	local dur = (run.ended or run.leftTime or time()) - run.start - (run.away or 0)
	return math.max(1, dur), run.coin + run.mine, party
end

-- Every saved run, newest first: { name, when, dur, mine, party, xp, bosses, kills, deaths }.
function Dungeon:Runs() return saved().runs end

-- Earlier finished runs of the same dungeon: count, average seconds,
-- average value of yours.
function Dungeon:History(name)
	local n, secs, value = 0, 0, 0
	for _, r in ipairs(saved().runs) do
		if r.name == name then n, secs, value = n + 1, secs + r.dur, value + r.mine end
	end
	if n == 0 then return 0 end
	return n, secs / n, value / n
end

-- Lines describing a run (for chat, the window and the party report).
function Dungeon:Summary(run, short)
	run = run or self.run
	if not run then return {} end
	local dur, mine, party = self:Totals(run)
	local lines = {}
	lines[#lines + 1] = ("%s: %s, %d boss%s, %d kills, %d death%s"):format(run.name, clock(dur), #run.bosses, #run.bosses == 1 and "" or "es",
		run.kills, run.deaths, run.deaths == 1 and "" or "s")
	lines[#lines + 1] = ("Loot: party %s, mine %s (coin %s + items %s), XP %d"):format(Value.Money(party), Value.Money(mine),
		Value.Money(run.coin), Value.Money(run.mine), run.xp)
	if short then return lines end
	local rate = ("That is %s and %d XP per hour"):format(Value.Money(mine / dur * 3600), run.xp / dur * 3600)
	if ME.Loot then rate = rate .. (" (this session overall: %s per hour)"):format(Value.Money(ME.Loot:PerHour())) end
	lines[#lines + 1] = rate
	if (run.combat or 0) > 0 then
		lines[#lines + 1] = ("Fighting %d%% of the time"):format(math.min(100, run.combat / dur * 100 + 0.5))
	end
	if run.repair then
		lines[#lines + 1] = ("Repair bill %s: net %s"):format(Value.Money(run.repair), Value.Money(mine - run.repair))
	end
	local n, avgSecs, avgValue = self:History(run.name)
	if run.saved then n = n - 1 end -- its own entry is not "earlier"
	if n > 0 and not run.saved then
		local dt, dv = dur - avgSecs, mine - avgValue
		lines[#lines + 1] = ("Against your %d earlier run%s: %s %s, %s %s"):format(n, n == 1 and "" or "s",
			clock(math.abs(dt)), dt <= 0 and "faster" or "slower", Value.Money(math.abs(dv)), dv >= 0 and "more" or "less")
	end
	return lines
end

local function finish()
	local run = Dungeon.run
	if not run then return end
	Dungeon.run = nil
	saved().active = nil
	run.ended = run.ended or run.leftTime or time()
	local dur, mine, party = Dungeon:Totals(run)
	-- A quick look inside is not a run.
	if dur < 120 and run.kills == 0 and #run.bosses == 0 then return end
	local lines = Dungeon:Summary(run)
	for _, l in ipairs(lines) do ME:Print(l) end
	ME.Alerts:Show("run", "Interface\\Icons\\INV_Misc_Key_03", (run.name .. "  " .. clock(dur)):upper(),
		("mine %s  -  party %s  -  %d XP"):format(Value.Money(mine), Value.Money(party), run.xp), 1, 0.82, 0.2,
		(G("SOUNDKIT") or {}).IG_QUEST_LIST_COMPLETE or 878)
	if ME.SessionLog then for _, l in ipairs(lines) do pcall(ME.SessionLog, "RUN", l) end end
	local runs = saved().runs
	table.insert(runs, 1, { name = run.name, when = run.start, dur = dur, mine = mine, party = party, xp = run.xp,
		bosses = #run.bosses, kills = run.kills, deaths = run.deaths })
	for i = #runs, MAX_RUNS + 1, -1 do runs[i] = nil end
	run.saved = true
	Dungeon.lastRun = run
	ME:Fire("FARM_UPDATED")
end
Dungeon.Finish = finish

local function begin(name, map, kind, startAt)
	wipe(lately)
	local run = { name = name, map = map, kind = kind, start = startAt or time(), xp = 0, coin = 0, mine = 0, kills = 0, deaths = 0,
		combat = 0, bosses = {}, party = {}, drops = {}, away = 0, services = { given = {}, portals = 0, tips = 0 } }
	Dungeon.run = run
	saved().active = run
	-- Dungeons count against the hourly limit (raids do not).
	if kind == "party" then
		local entries = saved().entries
		table.insert(entries, 1, { name = name, entered = run.start })
		for i = #entries, 31, -1 do entries[i] = nil end
		run.entry = entries[1]
	end
	local n, wait = Dungeon:HourCount()
	local limit = db().hourLimit or 5
	ME:Print(("Run started: %s. Instances this hour: %d%s."):format(name, n, limit > 0 and (" of " .. limit) or ""))
	if limit > 0 and n >= limit - 1 then
		ME.Alerts:Show("limit", "Interface\\Icons\\INV_Misc_PocketWatch_01", ("%d OF %d INSTANCES THIS HOUR"):format(n, limit),
			wait and ("next slot frees in " .. clock(wait)) or "one more and you wait for a slot", 1, 0.6, 0.2)
	end
	-- Dungeon quests (Dungeon Quest Atlas, when installed).
	local quests, counts
	if ME.Providers then quests, counts = ME.Providers:DungeonQuests(name) end
	if quests and #quests > 0 then
		local open = (counts.AVAILABLE or 0)
		local carry = (counts.IN_LOG or 0) + (counts.READY or 0)
		ME:Print(("Quests here: %d in your log, %d you could have picked up first%s."):format(carry, open,
			(counts.BLOCKED or 0) > 0 and (", %d not available yet"):format(counts.BLOCKED) or ""))
	end
	-- Upgrades seen here before.
	local wanted = Dungeon:Wanted(name)
	if #wanted > 0 then
		local parts = {}
		for i = 1, math.min(4, #wanted) do
			parts[#parts + 1] = ("%s from %s (%d of %d kills)"):format(wanted[i].link, wanted[i].boss, wanted[i].seen, wanted[i].kills)
		end
		ME:Print("Upgrades you have seen drop here: " .. table.concat(parts, ", "))
	end
	ME:Fire("FARM_UPDATED")
	return run
end

local function leave(run)
	run.leftTime = time()
	if run.entry then run.entry.left = run.leftTime end
end

local function check()
	if not db().enabled or not db().runs then return end
	local name, map, kind = instance()
	local run = Dungeon.run
	if name then
		if run and run.map == map then
			-- Back inside (a corpse run, a reload): carry on, unless the
			-- instance turns out to be a fresh copy (see learnZone).
			if run.leftTime then
				run.away = run.away + (time() - run.leftTime)
				run.lastLeft, run.reentered, run.leftTime = run.leftTime, time(), nil
				if run.entry then run.entry.left = nil end
			end
			return
		end
		if run then finish() end
		begin(name, map, kind)
	elseif run and not run.leftTime then
		leave(run)
	end
end

-- The instance's own id, from one of your spell casts made inside. A
-- different id on the same map means it was reset: a new run.
local function learnZone(castGUID)
	local run = Dungeon.run
	if not run or run.leftTime then return end
	local zone = type(castGUID) == "string" and castGUID:match("^Cast%-%d+%-%d+%-%d+%-(%d+)%-")
	if not zone then return end
	if not run.zone then
		run.zone = zone
	elseif zone ~= run.zone and run.reentered then
		local name, map, kind, reentered = run.name, run.map, run.kind, run.reentered
		run.away = run.away - (reentered - run.lastLeft)
		run.ended = run.lastLeft
		if run.entry then run.entry.left = run.lastLeft end
		finish()
		begin(name, map, kind, reentered).zone = zone
	end
	run = Dungeon.run
	if run then run.reentered = nil end
end

function Dungeon:NewRun()
	if self.run then finish() end
	local name, map, kind = instance()
	if name then begin(name, map, kind) else ME:Print("Not in a dungeon: the next one you enter starts a new run.") end
end

function Dungeon:Undo()
	local runs = saved().runs
	if #runs == 0 then ME:Print("No saved run to remove.") return end
	local r = table.remove(runs, 1)
	ME:Print(("Removed the last saved run (%s, %s)."):format(r.name, clock(r.dur)))
	ME:Fire("FARM_UPDATED")
end

---------------------------------------------------------------------------
-- Loot during a run
---------------------------------------------------------------------------
local function toPattern(fmt)
	if type(fmt) ~= "string" then return nil end
	local p = fmt:gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1")
	p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
	return "^" .. p .. "$"
end

local otherPatterns
-- player, link, quantity from "Bob receives loot: [Item]x2."
function Dungeon.ParseOther(text)
	if type(text) ~= "string" or ME.issecret(text) then return nil end
	if not otherPatterns then
		otherPatterns = {}
		for _, g in ipairs({ "LOOT_ITEM_MULTIPLE", "LOOT_ITEM_PUSHED_MULTIPLE", "LOOT_ITEM", "LOOT_ITEM_PUSHED" }) do
			local p = toPattern(G(g))
			if p then otherPatterns[#otherPatterns + 1] = p end
		end
		if #otherPatterns == 0 then
			otherPatterns = { "^(.+) receives loot: (.+)x(%d+)%.$", "^(.+) receives loot: (.+)%.$" }
		end
	end
	for _, p in ipairs(otherPatterns) do
		local who, link, qty = text:match(p)
		if who and link and link:find("item:") then return who, link, tonumber(qty) or 1 end
	end
	return nil
end

-- Adds an item to a member. roll = { state, roll } when it was won on a
-- roll (state 0 / 1 are Need).
local function addLoot(who, link, qty, roll, tries)
	local run = Dungeon.run
	if not run then return end
	local info = Value:Info(link)
	if not info and (tries or 0) < 3 then
		ME.After(0.7, function() addLoot(who, link, qty, roll, (tries or 0) + 1) end)
		return
	end
	local value = (info and (Value:Best(link, info)) or 0) * qty
	local m = member(run, who)
	local needed = roll and (roll.state == 0 or roll.state == 1)
	if who ~= YOU then
		m.value, m.count = m.value + value, m.count + qty
	end
	if needed then m.need = m.need + value end
	-- Your own roll win: the item is (or will be) listed by the pickup itself.
	if who == YOU and roll then
		for i = #m.items, 1, -1 do
			local it = m.items[i]
			if it.link == link and not it.state then
				it.state, it.roll, it.boss = roll.state, roll.roll, roll.boss
				ME:Fire("FARM_UPDATED")
				return
			end
		end
		m.wonRolls = m.wonRolls or {}
		m.wonRolls[link] = roll
		return
	end
	-- Keep what matters: green or better, anything of real value, any roll.
	if roll or (who ~= YOU and ((info and info.quality >= 2) or value >= 5000)) then
		m.items[#m.items + 1] = { link = link, qty = qty, value = value, state = roll and roll.state, roll = roll and roll.roll, boss = roll and roll.boss }
	end
	ME:Fire("FARM_UPDATED")
end

-- A pickup seen in chat (or the boss-loot event): once per item, even when
-- the loot history reports the same one.
local function pickup(who, link, qty)
	local run = Dungeon.run
	if not run then return end
	local id = keyOf(who) .. link
	local now = GetTime()
	if lately[id] and now - lately[id] < 3 then return end
	lately[id] = now
	local m = member(run, who)
	if (m.hist[link] or 0) > 0 then
		m.hist[link] = m.hist[link] - 1 -- already added from the roll
		return
	end
	m.chat[link] = (m.chat[link] or 0) + 1
	addLoot(who, link, qty)
end

---------------------------------------------------------------------------
-- Rolls, from the game's loot history
---------------------------------------------------------------------------
local STATE = { [0] = "Need", [1] = "Need", [2] = "Transmog", [3] = "Greed", [4] = "-", [5] = "Pass" }
Dungeon.STATE = STATE

local function learnDrop(run, boss, link)
	local id = tonumber(link:match("item:(%d+)"))
	if not boss or not id then return end
	local b = bossData(run.name, boss)
	b.items[id] = (b.items[id] or 0) + 1
end

local function readDrop(encounterID, info)
	local run = Dungeon.run
	if not run or type(info) ~= "table" then return end
	local link, key = ME.Plain(info.itemHyperlink), ME.Plain(info.lootListKey)
	if not link or not key then run.rescan = true return end -- hidden for now: read again after the fight
	local id = tostring(encounterID) .. ":" .. tostring(key)
	local d = run.drops[id]
	if not d then
		d = { link = link, at = time(), rolls = {} }
		run.drops[id] = d
		local LH = G("C_LootHistory")
		local enc = LH and LH.GetInfoForEncounter and ME.Try(LH.GetInfoForEncounter, encounterID)
		d.boss = type(enc) == "table" and ME.Plain(enc.encounterName) or nil
		learnDrop(run, d.boss, link)
		local wid = tonumber(link:match("item:(%d+)"))
		if wid and db().wish[wid] then
			local winfo = Value:Info(link)
			ME.Alerts:Show("wishdrop" .. id, winfo and winfo.icon, "WISHLIST ITEM DROPPED", (winfo and winfo.name or "item") .. (d.boss and ("  from " .. d.boss) or ""),
				1, 0.5, 1, (G("SOUNDKIT") or {}).RAID_WARNING or 8959)
		end
	end
	d.rolls = {}
	local needBy
	for _, r in ipairs(info.rollInfos or {}) do
		local name, state = ME.Plain(r.playerName), ME.Plain(r.state)
		if name and state then
			local mine = ME.Bool(r.isSelf)
			local class = ME.Plain(r.playerClass)
			d.rolls[#d.rolls + 1] = { name = mine and YOU or name, state = state, roll = ME.Plain(r.roll), class = class }
			if class then member(run, mine and YOU or name).class = class end
			if not mine and (state == 0 or state == 1) then needBy = needBy or name end
		end
	end
	local w = info.winner
	if type(w) == "table" and not d.winner then
		local name, state = ME.Plain(w.playerName), ME.Plain(w.state)
		if name then
			local mine = ME.Bool(w.isSelf)
			d.winner, d.state, d.roll = mine and YOU or name, state, ME.Plain(w.roll)
			local roll = { state = state, roll = d.roll, boss = d.boss }
			if mine then
				addLoot(YOU, link, 1, roll) -- value already counted when it reached your bags
			else
				local m = member(run, name)
				if (m.chat[link] or 0) > 0 then
					-- Chat reported it first: add the roll to that entry.
					m.chat[link] = m.chat[link] - 1
					for i = #m.items, 1, -1 do
						local it = m.items[i]
						if it.link == link and not it.state then
							it.state, it.roll, it.boss = state, d.roll, d.boss
							if state == 0 or state == 1 then m.need = m.need + it.value end
							break
						end
					end
				else
					m.hist[link] = (m.hist[link] or 0) + 1
					addLoot(name, link, 1, roll)
				end
			end
		end
	end
	-- Someone needs it and you have not chosen yet: worth knowing.
	if needBy and not d.told and ME.Plain(info.playerRollState) == 4 and not d.winner and db().rollAdvice then
		d.told = true
		local verdict = Dungeon:RollAdvice(link)
		ME:Print(("%s chose Need on %s%s."):format(needBy, link, verdict == "NEED" and " (an upgrade for you too)" or ""))
	end
	ME:Fire("FARM_UPDATED")
end

-- Roll tracking needs the loot history (C_LootHistory and its
-- LOOT_HISTORY_UPDATE_DROP event), which a classic client may not have:
-- the event is registered through a pcall (ME:On), and every entry point
-- here returns early without it, so runs, loot and bosses still work and
-- only the roll list stays empty (/ce diag says "loot history API missing").
local function onDrop(encounterID, key)
	local LH = G("C_LootHistory")
	if not Dungeon.run or not (LH and LH.GetSortedInfoForDrop) then return end
	readDrop(encounterID, ME.Try(LH.GetSortedInfoForDrop, encounterID, key))
end

-- Reads the whole loot history again (after a fight, when hidden values
-- have become readable).
function Dungeon:Rescan()
	local LH = G("C_LootHistory")
	local run = self.run
	if not run or not (LH and LH.GetAllEncounterInfos and LH.GetSortedDropsForEncounter) then return end
	run.rescan = nil
	for _, enc in ipairs(ME.Try(LH.GetAllEncounterInfos) or {}) do
		local id = ME.Plain(enc.encounterID)
		if id then
			for _, drop in ipairs(ME.Try(LH.GetSortedDropsForEncounter, id) or {}) do readDrop(id, drop) end
		end
	end
end

-- Rolled drops of a run, newest first.
function Dungeon:Drops(run)
	run = run or self.run or self.lastRun
	local out = {}
	if not run then return out end
	for _, d in pairs(run.drops or {}) do out[#out + 1] = d end
	table.sort(out, function(a, b) return a.at > b.at end)
	return out
end

---------------------------------------------------------------------------
-- Bosses: split times and loot learned from your own runs
---------------------------------------------------------------------------
local function bossKilled(name)
	local run = Dungeon.run
	name = ME.Plain(name)
	if not run or not name then return end
	for _, b in ipairs(run.bosses) do if b.name == name then return end end
	local at = Dungeon:Totals(run)
	run.bosses[#run.bosses + 1] = { name = name, at = at }
	local b = bossData(run.name, name)
	local line = ("%s down at %s"):format(name, clock(at))
	if b.splitN > 0 then
		local avg = b.split / b.splitN
		line = line .. (" (your average %s: %s %s)"):format(clock(avg), clock(math.abs(at - avg)), at <= avg and "ahead" or "behind")
	end
	b.kills, b.split, b.splitN = b.kills + 1, b.split + at, b.splitN + 1
	ME:Print(line)
end

-- Upgrades for you that bosses of a dungeon have dropped before, bosses
-- already killed this run left out: { boss, link, id, seen, kills, percent }.
function Dungeon:Wanted(name)
	local out = {}
	local d = saved().dungeons[name]
	if not d or not ME.Upgrades then return out end
	local dead = {}
	if self.run and self.run.name == name then
		for _, b in ipairs(self.run.bosses) do dead[b.name] = true end
	end
	for _, boss in ipairs(d.order) do
		local b = d.bosses[boss]
		if b and not dead[boss] then
			for id, seen in pairs(b.items) do
				local link = "item:" .. id
				local c = ME.Upgrades:Compare(link)
				if ME.Upgrades:IsUpgrade(c) then
					out[#out + 1] = { boss = boss, id = id, link = (c.info and c.info.name) or link, seen = seen, kills = math.max(b.kills, seen),
						percent = c.percent }
				end
			end
		end
	end
	table.sort(out, function(a, b) return a.percent > b.percent end)
	return out
end

---------------------------------------------------------------------------
-- Roll advice
---------------------------------------------------------------------------
-- What to do with an item up for a roll: a short verdict and the reason.
function Dungeon:RollAdvice(link)
	local info = Value:Info(link)
	if not info then return nil end
	local c = ME.Upgrades and ME.Upgrades:Compare(link)
	local _, auction, vendor, source, dis = Value:Best(link, info)
	local id = tonumber(link:match("item:(%d+)"))
	if id and db().wish and db().wish[id] then return "NEED", "On your wishlist", 1, 0.5, 1 end
	if c and ME.Upgrades:IsUpgrade(c) then
		local how = c.replaces and ("+%d%% over %s"):format(math.floor(c.percent + 0.5), c.replaces) or "empty slot"
		return "NEED", "Upgrade for you: " .. how, 0.3, 1, 0.4
	end
	if ME.isMage == false and not c and ME.Upgrades and ME.Upgrades:Wearable(info) then
		-- No opinion on gear for this class without Pawn's word: say so, and
		-- never a verdict that auto-greed could act on.
		return "LOOK", ("You can wear it; compare it yourself%s. "):format(ME.Upgrades:CanJudge() and "" or " (the Pawn add-on would do it)") .. (auction and info.bind ~= 1
			and ("Sells for %s (%s)"):format(Value.Money(auction), source) or ("Vendor %s"):format(Value.Money(vendor))), 1, 1, 1
	end
	if auction and info.bind ~= 1 then
		return "GREED", ("Not an upgrade. Sells for %s (%s)"):format(Value.Money(auction), source), 1, 0.82, 0.2
	end
	if dis then return "GREED", "Not an upgrade. Disenchants for " .. Value.Money(dis), 1, 0.82, 0.2 end
	if ME.Upgrades and ME.Upgrades:Wearable(info) then
		return "GREED", "Not an upgrade. Vendor " .. Value.Money(vendor), 0.8, 0.8, 0.8
	end
	return "GREED", ("Not gear for %s. Vendor %s"):format(ME.AClass(), Value.Money(vendor)), 0.8, 0.8, 0.8
end

local function onRoll(rollID)
	if not db().enabled or not db().rollAdvice then return end
	local link = G("GetLootRollItemLink") and ME.Plain(ME.Try(GetLootRollItemLink, rollID))
	if not link then return end
	local verdict, why, r, g, b = Dungeon:RollAdvice(link)
	if not verdict then return end
	local info = Value:Info(link)
	ME.Alerts:Show("roll" .. tostring(rollID), info and info.icon, verdict .. ":  " .. (info and info.name or "item"), why, r, g, b,
		verdict == "NEED" and ((G("SOUNDKIT") or {}).RAID_WARNING or 8959) or nil)
	ME:Print(("Roll advice for %s: %s. %s"):format(link, verdict, why))
	-- Optional rule (off by default): Greed by itself on lesser items that
	-- are neither an upgrade nor on the wishlist. Need is always yours to
	-- choose. Holding Shift as the roll appears skips it.
	local d = db()
	if d.autoGreed and verdict == "GREED" and info and info.quality <= (d.autoGreedMax or 2)
		and not (rawget(_G, "IsShiftKeyDown") and IsShiftKeyDown()) and G("RollOnLoot") then
		local canGreed = true
		if G("GetLootRollItemInfo") then
			local r = { pcall(GetLootRollItemInfo, rollID) }
			if r[1] and r[8] ~= nil then canGreed = ME.Bool(r[8], true) end
		end
		if canGreed then
			Dungeon.autoRolled = Dungeon.autoRolled or {}
			Dungeon.autoRolled[rollID] = true
			pcall(RollOnLoot, rollID, 2)
			ME:Print(("Rolled Greed on %s for you (your auto-greed rule)."):format(link))
		end
	end
end

---------------------------------------------------------------------------
-- Mage services: water and food handed out, portals, tips
---------------------------------------------------------------------------
local trade -- { who, items = count of food / drink, tip } while a trade is open

local function ledger() return (Dungeon.run and Dungeon.run.services) or Dungeon.services end

local function tradeSnapshot()
	if not trade or not G("GetTradePlayerItemLink") then return end
	local n = 0
	for slot = 1, 6 do
		local link = ME.Plain(GetTradePlayerItemLink(slot))
		if link then
			local _, _, qty = GetTradePlayerItemInfo(slot)
			local info = Value:Info(link)
			-- Consumables you hand over: conjured water and food.
			if info and info.classID == 0 then n = n + (ME.Plain(qty) or 1) end
		end
	end
	trade.items = n
	trade.tip = G("GetTargetTradeMoney") and ME.Plain(GetTargetTradeMoney()) or 0
end

local function tradeDone()
	if not trade then return end
	local l = ledger()
	if (trade.items or 0) > 0 then l.given[trade.who] = (l.given[trade.who] or 0) + trade.items end
	if (trade.tip or 0) > 0 then l.tips = l.tips + trade.tip end
	trade = nil
	ME:Fire("FARM_UPDATED")
end

-- Party members who use mana and have had nothing from you this run.
function Dungeon:Thirsty()
	local out = {}
	local l = ledger()
	if not ME.Bool(IsInGroup()) then return out end
	for _, unit in ipairs(ME.GroupUnits()) do
		if ME.Bool(UnitExists(unit)) and ME.Plain(ME.Try(UnitPowerType, unit)) == 0 then
			local name = ME.Plain((UnitName(unit)))
			if name and not l.given[name] then out[#out + 1] = name end
		end
	end
	return out
end

function Dungeon:Services() return ledger() end

---------------------------------------------------------------------------
-- Party report
---------------------------------------------------------------------------
-- Party members by loot value, highest first:
--   { name, value, need (kept as upgrades), cash (the rest), count, items }
function Dungeon:Shares(run)
	run = run or self.run or self.lastRun
	local out = {}
	if not run then return out end
	for key, m in pairs(run.party) do
		local value = key == YOU and run.mine or m.value
		local count = m.count
		if key == YOU then count = run.mineCount or 0 end
		local class = m.class
		if key == YOU then class = select(2, UnitClass("player")) end
		if not class then
			-- Not rolled on anything yet: find them in the party by name.
			for _, unit in ipairs(ME.GroupUnits()) do
				local n = ME.Plain(G("GetUnitName") and GetUnitName(unit, true) or UnitName(unit))
				if n and keyOf(n) == key then class = ME.Plain(select(2, UnitClass(unit))) break end
			end
			m.class = class
		end
		out[#out + 1] = { name = m.name, class = ME.Plain(class), value = value, need = m.need, cash = math.max(0, value - m.need), count = count,
			items = m.items }
	end
	table.sort(out, function(a, b) return a.value > b.value end)
	return out
end

-- Sends the run summary to the party (call from a click).
function Dungeon:Report()
	local run = self.run or self.lastRun
	if not run then ME:Print("No dungeon run to report yet.") return end
	local chat = G("C_ChatInfo")
	local send = (chat and chat.SendChatMessage) or G("SendChatMessage")
	local channel = ME.Bool(G("IsInRaid") and IsInRaid()) and "RAID" or (ME.Bool(IsInGroup()) and "PARTY" or nil)
	local lines = self:Summary(run, true)
	local shares = self:Shares(run)
	if #shares > 0 then
		local parts = {}
		for i = 1, math.min(5, #shares) do parts[#parts + 1] = ("%s %s"):format(shares[i].name, Value.Money(shares[i].value)) end
		lines[#lines + 1] = "Loot value by player: " .. table.concat(parts, ", ")
	end
	for _, l in ipairs(lines) do
		if channel and send then
			if not pcall(send, "[Class Everything] " .. l, channel) then ME:Print(l) end
		else
			ME:Print(l)
		end
	end
end

-- The repair cost on arriving at a vendor, noted before anything (our
-- auto-repair, another addon) can repair: registered as the file loads, so
-- it runs ahead of the handlers modules add at login.
local repairCost
ME:On("MERCHANT_SHOW", function()
	local cost = repairCost and repairCost()
	Dungeon.visit = cost and { cost = cost, money = GetMoney() or 0, out = 0, booked = 0 } or nil
end)

function Dungeon:OnLogin()
	-- A run in progress survives a reload.
	local active = saved().active
	if type(active) == "table" and time() - (active.leftTime or active.start) < 4 * 3600 then
		Dungeon.run = active
		active.party, active.bosses, active.drops = active.party or {}, active.bosses or {}, active.drops or {}
		active.services = active.services or { given = {}, portals = 0, tips = 0 }
		for _, m in pairs(active.party) do m.chat, m.hist, m.need = m.chat or {}, m.hist or {}, m.need or 0 end
	else
		saved().active = nil
	end
	-- Saved data comes back as separate copies: find the run's own line in the
	-- hour's list again, so that leaving marks that one. A line still open
	-- that is not the run in progress counts from when you went in.
	local run = Dungeon.run
	if run then run.entry = nil end
	for _, e in ipairs(saved().entries) do
		if run and not run.entry and e.entered == run.start then
			run.entry, e.left = e, run.leftTime
		elseif not e.left then e.left = e.entered end
	end
	ME:On("PLAYER_ENTERING_WORLD", function() ME.After(1, check) end)
	ME:On("ZONE_CHANGED_NEW_AREA", function() ME.After(1, check) end)
	ME.NewTicker(15, function()
		local run = Dungeon.run
		if run and run.leftTime and time() - run.leftTime > GRACE then finish() end
	end)
	ME:On("UNIT_SPELLCAST_SUCCEEDED", function(unit, castGUID)
		if unit == "player" and Dungeon.run then learnZone(ME.Plain(castGUID)) end
	end)
	-- "<Dungeon> has been reset." while you stand outside ends the run.
	ME:On("CHAT_MSG_SYSTEM", function(text)
		local run = Dungeon.run
		local fmt = G("INSTANCE_RESET_SUCCESS")
		if not run or not run.leftTime or type(text) ~= "string" or ME.issecret(text) or type(fmt) ~= "string" then return end
		local p = toPattern(fmt)
		if p and text:match(p) then finish() end
	end)

	ME:Listen("LOOTED_ITEM", function(link, qty, info, total)
		local run = Dungeon.run
		if not run then return end
		run.mine = run.mine + total
		run.mineCount = (run.mineCount or 0) + qty
		local m = member(run, YOU)
		local roll = m.wonRolls and m.wonRolls[link]
		if roll then m.wonRolls[link] = nil end
		if roll or info.quality >= 2 or total >= 5000 then
			m.items[#m.items + 1] = { link = link, qty = qty, value = total, state = roll and roll.state, roll = roll and roll.roll, boss = roll and roll.boss }
		end
	end)
	ME:On("CHAT_MSG_LOOT", function(text)
		if not Dungeon.run or ME.Loot.ParseItem(text) then return end -- your own loot comes through LOOTED_ITEM
		local who, link, qty = Dungeon.ParseOther(text)
		if who then pickup(who, link, qty) end
	end)
	ME:On("ENCOUNTER_LOOT_RECEIVED", function(_, _, link, qty, who)
		link, who = ME.Plain(link), ME.Plain(who)
		if not Dungeon.run or not link or not who then return end
		if ME.FromMe(who) then return end
		pickup(who, link, ME.Plain(qty) or 1)
	end)
	ME:On("LOOT_HISTORY_UPDATE_DROP", onDrop)
	ME:On("PLAYER_REGEN_ENABLED", function()
		if Dungeon.run and Dungeon.run.rescan then ME.After(1, function() Dungeon:Rescan() end) end
	end)
	ME:On("CHAT_MSG_MONEY", function(text)
		if Dungeon.run then Dungeon.run.coin = Dungeon.run.coin + ME.Loot.ParseMoney(text) end
	end)
	ME:Listen("XP_FEED", function(amount)
		if Dungeon.run then Dungeon.run.xp = Dungeon.run.xp + (tonumber(amount) or 0) end
	end)
	ME:Listen("FARM_KILL", function() if Dungeon.run then Dungeon.run.kills = Dungeon.run.kills + 1 end end)
	ME:Listen("FARM_PULL", function(p) if Dungeon.run then Dungeon.run.combat = (Dungeon.run.combat or 0) + p.dur end end)
	ME:On("PLAYER_DEAD", function() if Dungeon.run then Dungeon.run.deaths = Dungeon.run.deaths + 1 end end)
	ME:On("BOSS_KILL", function(_, name) bossKilled(name) end)
	-- Deadly Boss Mods knows the exact moment a boss dies (and its name).
	ME:Listen("BOSS_KILLED", function(name) if name then bossKilled(name) end end)
	ME:On("ENCOUNTER_END", function(_, name, _, _, success)
		if ME.Plain(success) == 1 then bossKilled(name) end
	end)
	ME:On("START_LOOT_ROLL", onRoll)
	-- A bind-on-pickup item asks "are you sure": answer for our own Greed only.
	ME:On("CONFIRM_LOOT_ROLL", function(rollID, rollType)
		if Dungeon.autoRolled and Dungeon.autoRolled[rollID] and ME.Plain(rollType) == 2 and G("ConfirmLootRoll") then
			pcall(ConfirmLootRoll, rollID, rollType)
			if G("StaticPopup_Hide") then pcall(StaticPopup_Hide, "CONFIRM_LOOT_ROLL") end
		end
	end)
	-- Targeting a boss that can drop something on your wishlist.
	local told = {}
	ME:On("PLAYER_TARGET_CHANGED", function()
		local run = Dungeon.run
		local name = run and ME.Plain((UnitName("target")))
		local d = run and saved().dungeons[run.name]
		local b = d and name and d.bosses[name]
		if not b or told[name .. run.start] then return end
		local parts = {}
		for id in pairs(b.items) do
			if db().wish[id] then
				local info = Value:Info(id)
				parts[#parts + 1] = info and info.name or ("item " .. id)
			end
		end
		if #parts > 0 then
			told[name .. run.start] = true
			ME.Alerts:Show("wishboss", "Interface\\Icons\\INV_Misc_Head_Dragon_01", name:upper(), "can drop: " .. table.concat(parts, ", "), 1, 0.5, 1)
		end
	end)

	-- Services.
	ME:On("TRADE_SHOW", function()
		if not db().services or not ME.isMage then return end
		trade = { who = ME.Plain((UnitName("NPC"))) or "Someone", items = 0, tip = 0 }
	end)
	ME:On("TRADE_ACCEPT_UPDATE", tradeSnapshot)
	ME:On("TRADE_PLAYER_ITEM_CHANGED", tradeSnapshot)
	ME:On("TRADE_MONEY_CHANGED", tradeSnapshot)
	ME:On("TRADE_REQUEST_CANCEL", function() trade = nil end)
	ME:On("UI_INFO_MESSAGE", function(_, text)
		if trade and ME.Plain(text) == G("ERR_TRADE_COMPLETE") then tradeDone() end
	end)
	ME:On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
		if unit ~= "player" or not db().services or not ME.isMage then return end
		local name = C_Spell and C_Spell.GetSpellName and ME.Plain(ME.Try(C_Spell.GetSpellName, ME.Plain(spellID)))
		if type(name) == "string" and name:find("^Portal") then
			local l = ledger()
			l.portals = l.portals + 1
		end
	end)

	-- The repair bill after a run, for a net figure. Only what you really
	-- paid counts: opening a repair vendor without repairing records
	-- nothing. At a vendor the repair cost is noted on arrival; each time
	-- your durability changes there, the drop in that cost (and in your
	-- gold) is what was paid, whoever pressed the button (you, auto-repair
	-- or another addon).
	repairCost = function()
		if not (G("GetRepairAllCost") and ME.Bool(G("CanMerchantRepair") and CanMerchantRepair())) then return nil end
		return tonumber(ME.Plain((GetRepairAllCost())))
	end
	local function repair(spent)
		local run = Dungeon.lastRun
		if not run or not spent or spent <= 0 or time() - (run.ended or 0) > 3600 then return end
		run.repair = (run.repair or 0) + spent
		local r = saved().runs[1]
		if r and r.when == run.start then r.repair = run.repair end
		local _, mine = Dungeon:Totals(run)
		ME:Print(("Repair bill after %s: %s. Net for the run: %s."):format(run.name, Value.Money(run.repair), Value.Money(mine - run.repair)))
	end
	local function checkRepaired()
		local v = Dungeon.visit
		if not v then return end
		local cost = repairCost()
		if not cost then return end
		-- The repair cost went down and gold went out (sales do not count
		-- against it): the smaller of the two is what the repair took.
		local spent = math.min(math.max(0, v.cost - cost), v.out)
		if spent > v.booked then
			repair(spent - v.booked)
			v.booked = spent
		end
	end
	Dungeon.CheckRepaired = checkRepaired
	ME:On("MERCHANT_CLOSED", function() checkRepaired() Dungeon.visit = nil end)
	ME:On("UPDATE_INVENTORY_DURABILITY", function() ME.After(0.3, function() ME.Call("Dungeon repair", checkRepaired) end) end)
	ME:On("PLAYER_MONEY", function()
		local v = Dungeon.visit
		if not v then return end
		local now = GetMoney() or 0
		if now < v.money then v.out = v.out + (v.money - now) end
		v.money = now
		ME.After(0.3, function() ME.Call("Dungeon repair", checkRepaired) end)
	end)
	ME.After(2, check)
end
