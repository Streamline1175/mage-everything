-- MageEverything: dungeon runs and group loot.
--
--   * A run starts when you enter a dungeon or raid and ends ten minutes
--     after you leave it (running back in after a wipe continues it). It
--     records time, XP, kills, deaths, bosses, your coin and loot value,
--     and what every party member looted with its value.
--   * At the end: a summary banner and chat lines, compared with your
--     earlier runs of the same dungeon, and with your open-world gold per
--     hour. Runs are saved per character.
--   * Roll advice when a need / greed roll starts: Need if it is an upgrade
--     for you, otherwise what it is worth. It never rolls for you.
--   * Instance count for the last hour (lockout awareness).
local _, ME = ...
local Dungeon = ME:NewModule("Dungeon")
local Value = ME.Value

local function db() return ME.db.loot end
local function G(name) return rawget(_G, name) end

local GRACE = 600      -- seconds outside before a run is closed
local MAX_RUNS = 60

Dungeon.run = nil      -- the run in progress

local function saved()
	local d = ME.Farm.Data()
	d.runs = d.runs or {}
	d.entries = d.entries or {}
	return d
end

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
	local m = run.party[name]
	if not m then
		m = { value = 0, count = 0, items = {} }
		run.party[name] = m
	end
	return m
end

-- Totals of a run: seconds, my value, the whole party's item value.
function Dungeon:Totals(run)
	run = run or self.run
	if not run then return nil end
	local party = 0
	for _, m in pairs(run.party) do party = party + m.value end
	local dur = (run.ended or time()) - run.start - (run.away or 0)
	return math.max(1, dur), run.coin + run.mine, party
end

-- Earlier finished runs of the same dungeon: count, average seconds,
-- average value of yours.
function Dungeon:History(name)
	local n, secs, value, xp = 0, 0, 0, 0
	for _, r in ipairs(saved().runs) do
		if r.name == name then
			n, secs, value, xp = n + 1, secs + r.dur, value + r.mine, xp + (r.xp or 0)
		end
	end
	if n == 0 then return 0 end
	return n, secs / n, value / n, xp / n
end

local function clock(seconds)
	seconds = math.floor(seconds + 0.5)
	if seconds >= 3600 then return ("%dh %02dm"):format(seconds / 3600, seconds % 3600 / 60) end
	return ("%dm %02ds"):format(seconds / 60, seconds % 60)
end
Dungeon.Clock = clock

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
	lines[#lines + 1] = ("That is %s per hour"):format(Value.Money(mine / dur * 3600))
		.. (ME.Loot and (" (open world this session: %s per hour)"):format(Value.Money(ME.Loot:PerHour())) or "")
	local n, avgSecs, avgValue = self:History(run.name)
	if n > 0 then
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
	run.ended = run.leftAt and run.leftTime or time()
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
	Dungeon.lastRun = run
	ME:Fire("FARM_UPDATED")
end
Dungeon.Finish = finish

local function begin(name, map, kind)
	local run = { name = name, map = map, kind = kind, start = time(), xp = 0, coin = 0, mine = 0, kills = 0, deaths = 0,
		bosses = {}, party = {}, away = 0 }
	Dungeon.run = run
	saved().active = run
	-- Lockout awareness: when each new instance was entered.
	local entries = saved().entries
	table.insert(entries, 1, { name = name, t = time() })
	for i = #entries, 31, -1 do entries[i] = nil end
	local n = Dungeon:EnteredLastHour()
	ME:Print(("Run started: %s. Instances entered in the last hour: %d."):format(name, n))
	ME:Fire("FARM_UPDATED")
end

function Dungeon:EnteredLastHour()
	local n, now = 0, time()
	for _, e in ipairs(saved().entries) do
		if now - e.t < 3600 then n = n + 1 end
	end
	return n
end

local function check()
	if not db().enabled or not db().runs then return end
	local name, map, kind = instance()
	local run = Dungeon.run
	if name then
		if run and run.map == map then
			-- Back inside (a corpse run, a reload): carry on.
			if run.leftAt then
				run.away = run.away + (time() - run.leftTime)
				run.leftAt, run.leftTime = nil, nil
			end
			return
		end
		if run then finish() end
		begin(name, map, kind)
	elseif run and not run.leftAt then
		run.leftAt, run.leftTime = GetTime(), time()
	end
end

---------------------------------------------------------------------------
-- What happens during a run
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

local function addLoot(who, link, qty, tries)
	local run = Dungeon.run
	if not run then return end
	local info = Value:Info(link)
	if not info and (tries or 0) < 3 then
		C_Timer.After(0.7, function() addLoot(who, link, qty, (tries or 0) + 1) end)
		return
	end
	local value = (info and (Value:Best(link, info)) or 0) * qty
	local m = member(run, who)
	m.value, m.count = m.value + value, m.count + qty
	-- Keep what matters: green or better, or anything of real value.
	if (info and info.quality >= 2) or value >= 5000 then
		m.items[#m.items + 1] = { link = link, qty = qty, value = value }
	end
	ME:Fire("FARM_UPDATED")
end

---------------------------------------------------------------------------
-- Roll advice
---------------------------------------------------------------------------
-- What to do with an item up for a roll: a short verdict and the reason.
function Dungeon:RollAdvice(link)
	local info = Value:Info(link)
	if not info then return nil end
	local c = ME.Upgrades and ME.Upgrades:Compare(link)
	local best, auction, vendor, source, dis = Value:Best(link, info)
	if c and ME.Upgrades:IsUpgrade(c) then
		local how = c.replaces and ("+%d%% over %s"):format(math.floor(c.percent + 0.5), c.replaces) or "empty slot"
		return "NEED", "Upgrade for you: " .. how, 0.3, 1, 0.4
	end
	if auction and info.bind ~= 1 then
		return "GREED", ("Not an upgrade. Sells for %s (%s)"):format(Value.Money(auction), source), 1, 0.82, 0.2
	end
	if dis then return "GREED", "Not an upgrade. Disenchants for " .. Value.Money(dis), 1, 0.82, 0.2 end
	if ME.Upgrades and ME.Upgrades:Wearable(info) then
		return "GREED", "Not an upgrade. Vendor " .. Value.Money(vendor), 0.8, 0.8, 0.8
	end
	return "GREED", ("Not gear for a mage. Vendor %s"):format(Value.Money(vendor)), 0.8, 0.8, 0.8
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
end

---------------------------------------------------------------------------
-- Party report
---------------------------------------------------------------------------
-- Party members by loot value, highest first: { name, value, count, items }.
function Dungeon:Shares(run)
	run = run or self.run or self.lastRun
	local out = {}
	if not run then return out end
	for name, m in pairs(run.party) do out[#out + 1] = { name = name, value = m.value, count = m.count, items = m.items } end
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
			if not pcall(send, "[Mage Everything] " .. l, channel) then ME:Print(l) end
		else
			ME:Print(l)
		end
	end
end

function Dungeon:OnLogin()
	-- A run in progress survives a reload.
	local active = saved().active
	if type(active) == "table" and time() - (active.leftTime or active.start) < 4 * 3600 then
		Dungeon.run = active
		active.party, active.bosses = active.party or {}, active.bosses or {}
	else
		saved().active = nil
	end
	ME:On("PLAYER_ENTERING_WORLD", function() C_Timer.After(1, check) end)
	ME:On("ZONE_CHANGED_NEW_AREA", function() C_Timer.After(1, check) end)
	C_Timer.NewTicker(15, function()
		local run = Dungeon.run
		if run and run.leftAt and time() - run.leftTime > GRACE then finish() end
	end)
	ME:Listen("LOOTED_ITEM", function(link, qty, info, total)
		local run = Dungeon.run
		if not run then return end
		run.mine = run.mine + total
		local m = member(run, "You")
		m.value, m.count = m.value + total, m.count + qty
		if info.quality >= 2 or total >= 5000 then m.items[#m.items + 1] = { link = link, qty = qty, value = total } end
	end)
	ME:On("CHAT_MSG_LOOT", function(text)
		if not Dungeon.run or ME.Loot.ParseItem(text) then return end -- your own loot comes through LOOTED_ITEM
		local who, link, qty = Dungeon.ParseOther(text)
		if who then addLoot(who, link, qty) end
	end)
	ME:On("CHAT_MSG_MONEY", function(text)
		if Dungeon.run then Dungeon.run.coin = Dungeon.run.coin + ME.Loot.ParseMoney(text) end
	end)
	ME:Listen("XP_FEED", function(amount, kind)
		local run = Dungeon.run
		if not run then return end
		run.xp = run.xp + (tonumber(amount) or 0)
		if kind == "kill" then run.kills = run.kills + 1 end
	end)
	ME:On("PLAYER_DEAD", function() if Dungeon.run then Dungeon.run.deaths = Dungeon.run.deaths + 1 end end)
	local function boss(_, name)
		local run = Dungeon.run
		name = ME.Plain(name)
		if not run or not name then return end
		for _, b in ipairs(run.bosses) do if b == name then return end end
		run.bosses[#run.bosses + 1] = name
	end
	ME:On("BOSS_KILL", boss)
	ME:On("ENCOUNTER_END", function(id, name, _, _, success)
		if ME.Plain(success) == 1 then boss(id, name) end
	end)
	ME:On("START_LOOT_ROLL", onRoll)
	C_Timer.After(2, check)
end
