-- ClassEverything: the loot window (/ce loot, or click the gold bar).
-- Tabs: Session, Last kills, Mobs, Dungeon, Party, History. Each tab is a
-- list of rows (icon and text left, value right). The mouse wheel scrolls;
-- hovering a row with an item or a mob shows its tooltip; clicking a mob
-- opens its drop table in place; Shift-click an item to link it in chat,
-- Ctrl-click to try it on.
local ME = ClassEverything
local Win = ME:NewModule("LootWindow")
local FX = ME.FX
local Value = ME.Value

local ROWS, ROW_H, W = 20, 18, 820
local TOP = 74   -- the list starts below the header and the tabs
local MAX_COLS, COL_GAP = 6, 10  -- table columns a row can have, and the space between them
local TABS = {
	{ "Session", "Interface\\Icons\\INV_Misc_Coin_01" },
	{ "Last kills", "Interface\\Icons\\Ability_Rogue_FeignDeath" },
	{ "Mobs", "Interface\\Icons\\INV_Misc_Head_Dragon_01" },
	{ "Dungeon", "Interface\\Icons\\INV_Misc_Key_03" },
	{ "Party", "Interface\\Icons\\INV_Misc_GroupLooking" },
	{ "History", "Interface\\Icons\\INV_Misc_Book_09" },
	{ "Bags", "Interface\\Icons\\INV_Misc_Bag_08" },
	{ "Gold", "Interface\\Icons\\INV_Misc_Coin_17" },
	{ "Insights", "Interface\\Icons\\INV_Misc_Spyglass_03" },
	{ "Auction", "Interface\\Icons\\INV_Misc_Coin_17" },
}
local ICON = {
	coin = "Interface\\Icons\\INV_Misc_Coin_02",
	mob = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull",
	object = "Interface\\Icons\\INV_Misc_Flower_02",
	boss = "Interface\\Icons\\INV_Misc_Head_Dragon_01",
	bag = "Interface\\Icons\\INV_Misc_Bag_08",
	clock = "Interface\\Icons\\INV_Misc_PocketWatch_01",
	xp = "Interface\\Icons\\Spell_Holy_MagicalSentry",
	warn = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew",
	water = "Interface\\Icons\\INV_Drink_07",
	goal = "Interface\\Icons\\INV_Misc_Coin_17",
}
-- Need / Greed / Pass, as the game's own roll buttons.
local ROLL_ICON = {
	[0] = "Interface\\Buttons\\UI-GroupLoot-Dice-Up", [1] = "Interface\\Buttons\\UI-GroupLoot-Dice-Up",
	[3] = "Interface\\Buttons\\UI-GroupLoot-Coin-Up", [5] = "Interface\\Buttons\\UI-GroupLoot-Pass-Up",
}
local function rollIcon(state)
	return ROLL_ICON[state] and ("|T%s:14:14|t "):format(ROLL_ICON[state]) or ""
end
local expanded = {}  -- mob name -> its drop table is open
local period = 1     -- Gold tab: 1 today, 2 seven days, 3 everything saved
local PERIODS = { { 1, "today" }, { 7, "last 7 days" }, { 60, "last 60 days" } }
local VERDICT_COLOR = { Equip = { 0.3, 1, 0.4 }, Auction = { 1, 0.82, 0 }, Disenchant = { 0.7, 0.5, 1 }, Vendor = { 0.8, 0.8, 0.8 },
	["Old gear"] = { 0.7, 0.7, 0.7 }, ["No price"] = { 1, 0.6, 0.3 }, Keep = { 0.55, 0.55, 0.55 } }
local VERDICT_NOTE = { Equip = "upgrades waiting in your bags", Auction = "worth listing", Disenchant = "worth more as materials",
	Vendor = "the vendor pile", ["Old gear"] = "soulbound gear you do not wear", ["No price"] = "sellable, but never seen on the auction house",
	Keep = "things you use, quest items, your ignore list" }

local frame, rows, tabButtons = nil, {}, {}
local current, offset, list = 1, 0, {}
local zoneOnly = true
local sortBy = 1

local function money(v) return Value.Money(v, ME.db.loot.coinIcons ~= false) end

-- Class-coloured player name.
local function classed(name, class)
	local t = rawget(_G, "RAID_CLASS_COLORS")
	local c = class and type(t) == "table" and t[class]
	if not c then return name end
	return ("|cff%02x%02x%02x%s|r"):format(c.r * 255, c.g * 255, c.b * 255, name)
end

local function zone() return (rawget(_G, "GetZoneText") and GetZoneText()) or nil end

---------------------------------------------------------------------------
-- What each tab lists. A row: { left, right, r, g, b, link =, mob =, indent = }
---------------------------------------------------------------------------
local build = {}
-- Column layouts (see draw): widths from left to right, the last column
-- ends at the row's right edge; negative = left-justified.
local M = 96 -- a money column
local LAY = {
	drops = { M, -150 },              -- value, where it came from
	goal = { 70, 140 },               -- have / want, time to go
	pulls = { M, 70 },                -- gold / h, XP / h
	kill = { M, 130 },                -- value, average
	mobs = { M, 44, M },              -- per kill, seconds, gold or XP an hour
	mobDrops = { 130, 44, 44, 44 },   -- luck note, chance, +-, how many
	runs = { 60, M, 60 },             -- time, mine, XP
	party = { M, 40 },                -- value, share
	days = { M, M, 50 },              -- value, per hour, kills
	zones = { M, 60, 50 },            -- per hour, XP / h, kills
	bags = { 170, M },                -- note, value
	gold = { M, M },                  -- in, out
	worth = { M, M, M, M },           -- gold, bags, bank, total
	auction = { M, 60, 50, M, M },    -- post at, sold/day, sells, deposit, net
	share = { 44, M },                -- share, value
	clock = { 44, 60 },               -- share, time
	laps = { M, M },                  -- per hour, value
	note = { 150, M },                -- note, value
}
Win.LAY = LAY

-- A mob's drop table as rows under it.
local function dropRows(out, name)
	local drops = ME.Farm:Drops(name)
	if #drops == 0 then out[#out + 1] = { "        nothing looted from it yet", "", 0.6, 0.6, 0.6 } end
	if #drops > 0 then out[#out + 1] = { "        drops", "", 0.6, 0.6, 0.6, cols = { "", "chance", "+-", "each" }, layout = LAY.mobDrops } end
	for i = 1, math.min(12, #drops) do
		local d = drops[i]
		local info = Value:Info(d.id)
		local luck = ""
		if d.odds and d.dry >= 5 and d.rate < 0.5 then
			luck = ("|cffff9a4dnone in %d (%d%% luck)|r"):format(d.dry, d.odds * 100 + 0.5)
		end
		out[#out + 1] = { "        " .. (info and info.name or ("item " .. d.id)), "", 0.9, 0.9, 0.9,
			cols = { luck, ("%d%%"):format(d.rate * 100 + 0.5), ("|cff888888%d|r"):format(d.margin * 100 + 0.5), ("x%.1f"):format(d.avg) }, layout = LAY.mobDrops,
			link = "item:" .. d.id, icon = info and info.icon }
	end
end
-- Stat tiles above the list on some tabs: each returns
-- { { label, value, note, r, g, b }, ... } (up to four).
local tiles = {}
local TILE_H = 50

build[1] = function(out)
	local L, F = ME.Loot, ME.Farm
	local s = L.session
	local elapsed = L:Elapsed()
	out[#out + 1] = { "Coin looted", money(s.coin), icon = ICON.coin }
	out[#out + 1] = { ("Items looted (%d)"):format(s.count), money(s.items) }
	out[#out + 1] = { "Total", money(s.coin + s.items), 1, 0.82, 0 }
	out[#out + 1] = { "Per hour (session)", elapsed < 120 and "warming up" or money(L:PerHour()), 1, 0.82, 0 }
	local pace = L:Pace(900)
	if pace then out[#out + 1] = { "Per hour (last 15 minutes)", money(pace), 1, 0.82, 0 } end
	local goal = L:GoalLine()
	if goal then out[#out + 1] = { goal, "", 0.6, 1, 0.6, icon = ICON.goal } end
	out[#out + 1] = { "Session length (breaks over 5 minutes not counted)", ME.Dungeon.Clock(elapsed), icon = ICON.clock }
	if (s.combat or 0) > 0 and elapsed > 0 then
		local share = math.min(1, s.combat / elapsed)
		out[#out + 1] = { "Time spent fighting", ("%d%%"):format(share * 100 + 0.5) }
		if share > 0 then out[#out + 1] = { "Per hour while fighting", money((s.coin + s.items) / s.combat * 3600) } end
	end
	out[#out + 1] = { "Kills", tostring(s.kills), icon = ICON.mob }
	if s.kills > 0 then
		-- Without what you picked, mined or fished: that came from no kill.
		local by = s.bySource or {}
		local fromKills = next(by) and (by.Mobs or 0) + (by.Skinning or 0) or s.coin + s.items
		out[#out + 1] = { "Value per kill", money(fromKills / s.kills) }
		out[#out + 1] = { "Kills since a green or better dropped", tostring(s.sinceGreen) }
	end
	if (s.left or 0) > 0 then
		out[#out + 1] = { ("Left on the ground: %d corpse%s with loot never opened"):format(s.left, s.left == 1 and "" or "s"),
			"about " .. money(s.leftValue or 0), 1, 0.5, 0.3, icon = ICON.warn }
	end
	local minutes, free = F:BagsFullIn()
	if free then
		local r, g, b = 1, 1, 1
		if free <= 2 or (minutes and minutes < 5) then r, g, b = 1, 0.4, 0.3 end
		out[#out + 1] = { "Free bag slots", minutes and ("%d  (full in about %d min)"):format(free, minutes + 0.5) or tostring(free), r, g, b, icon = ICON.bag }
	end
	local goals = ME.Bags:Goals()
	if #goals > 0 then
		out[#out + 1] = { " " }
		out[#out + 1] = { "Goals  |cff888888Alt-click an item anywhere to set one|r", "", 1, 0.82, 0, head = true, cols = { "have", "" }, layout = LAY.goal }
		for _, gl in ipairs(goals) do
			local note = ""
			if gl.have >= gl.want then note = "|cff4dff66done|r"
			elseif gl.minutes then note = ("|cff888888about %s to go|r"):format(ME.Dungeon.Clock(gl.minutes * 60)) end
			out[#out + 1] = { ("  %s%s%s"):format(gl.name, gl.source and ("  |cff888888" .. gl.source .. "|r") or "",
				gl.elsewhere and ("  |cff69ccf0" .. gl.elsewhere .. "|r") or ""), "", cols = { ("%d / %d"):format(gl.have, gl.want), note }, layout = LAY.goal,
				link = "item:" .. gl.id, icon = gl.icon, id = gl.id }
		end
	end
	local sizes = F:PullSizes()
	if #sizes > 0 then
		out[#out + 1] = { " " }
		out[#out + 1] = { "Pulls by size  |cff888888per hour of fighting|r", "", 1, 0.82, 0, head = true, cols = { "gold / h", "XP / h" }, layout = LAY.pulls }
		local best
		for _, b in ipairs(sizes) do if b.pulls >= 3 and b.perHour and (not best or b.perHour > best.perHour) then best = b end end
		for _, b in ipairs(sizes) do
			local cols = { b.perHour and money(b.perHour) or "-", b.xpPerHour and ("%dk"):format(b.xpPerHour / 1000 + 0.5) or "-" }
			local left = ("  %s: %d pull%s, %ds each%s"):format(b.label, b.pulls, b.pulls == 1 and "" or "s", b.seconds / b.pulls + 0.5,
				b.deaths > 0 and (", %d death%s"):format(b.deaths, b.deaths == 1 and "" or "s") or "")
			if b == best and #sizes > 1 then out[#out + 1] = { left .. "  |cff4dff66pays best|r", "", 0.6, 1, 0.6, cols = cols, layout = LAY.pulls }
			else out[#out + 1] = { left, "", cols = cols, layout = LAY.pulls } end
		end
	end
	out[#out + 1] = { " " }
	out[#out + 1] = { "Best drops", "", 1, 0.82, 0, cols = #s.drops > 0 and { "value", "from" } or nil, layout = LAY.drops }
	if #s.drops == 0 then out[#out + 1] = { "  nothing yet", "", 0.6, 0.6, 0.6 } end
	for _, d in ipairs(s.drops) do
		out[#out + 1] = { ("  %s%s"):format(d.qty > 1 and (d.qty .. "x ") or "", d.link), "", cols = { money(d.value), ("|cff888888%s|r"):format(d.source or "") },
			layout = LAY.drops, link = d.link }
	end
	out[#out + 1] = { " " }
	out[#out + 1] = { Value:Describe(), "", 0.6, 0.6, 0.6 }
end

build[2] = function(out)
	local F = ME.Farm
	if #F.recent == 0 then out[#out + 1] = { "Loot a kill and it shows here: what it dropped and what that is worth.", "", 0.6, 0.6, 0.6 } end
	for _, c in ipairs(F.recent) do
		local st = F:Stats(c.name)
		local avg = (st and st.kills >= 2) and ("|cff888888avg %s|r"):format(money(st.perKill)) or ""
		out[#out + 1] = { c.name, "", 1, 0.82, 0, cols = { money(c.coin + c.value), avg }, layout = LAY.kill, mob = c.name, icon = st and st.object and ICON.object or ICON.mob }
		if c.coin > 0 then out[#out + 1] = { "    coin", "", 0.8, 0.8, 0.8, cols = { money(c.coin) }, layout = LAY.kill, icon = ICON.coin } end
		for _, it in ipairs(c.items) do
			out[#out + 1] = { ("    %s%s"):format(it.qty > 1 and (it.qty .. "x ") or "", it.link), "", cols = { money(it.value) }, layout = LAY.kill, link = it.link }
		end
	end
end

local SORTS = { { "gold", "gold per hour of fighting" }, { "xp", "XP per hour of fighting" }, { "kill", "value per kill" } }

build[3] = function(out)
	local F = ME.Farm
	local z = zoneOnly and zone() or nil
	local sort = SORTS[sortBy]
	local ranking = F:Ranking(z, 1, sort[1])
	out[#out + 1] = { (z and ("Mobs in " .. z) or "All mobs") .. ", best " .. sort[2] .. " first. Click one for its drops.", "", 0.6, 0.6, 0.6 }
	if #ranking == 0 then out[#out + 1] = { "No kills recorded" .. (z and " in this zone" or "") .. " yet.", "", 0.6, 0.6, 0.6 }
	else out[#out + 1] = { "Mob", "", 1, 0.82, 0, cols = { "per kill", "time", sort[1] == "xp" and "XP / h" or "gold / h" }, layout = LAY.mobs } end
	for i, s in ipairs(ranking) do
		local rate = "-"
		if sort[1] == "xp" then
			if s.xpPerHour then rate = ("|cffb48cff%.1fk|r"):format(s.xpPerHour / 1000) end
		elseif s.perHour then
			rate = "|cffffd100" .. money(s.perHour) .. "|r"
		end
		local _, r, g, b = F:Verdict(s.name)
		out[#out + 1] = { ("%d. %s  |cff888888x%d|r %s"):format(i, s.name, s.kills, expanded[s.name] and "|cff888888[-]|r" or "|cff888888[+]|r"),
			"", r or 1, g or 1, b or 1, cols = { money(s.perKill), s.secPerKill and ("%ds"):format(s.secPerKill + 0.5) or "-", rate }, layout = LAY.mobs,
			mob = s.name, icon = ICON.mob, expand = true, head = false }
		if expanded[s.name] then dropRows(out, s.name) end
	end
end

build[4] = function(out)
	local D = ME.Dungeon
	local run = D.run or D.lastRun
	if run then
		out[#out + 1] = { D.run and "Run in progress" or "Last run", "", 1, 0.82, 0 }
		for _, l in ipairs(D:Summary(run)) do out[#out + 1] = { "  " .. l, "" } end
		for _, b in ipairs(run.bosses) do
			out[#out + 1] = { "    " .. b.name, "at " .. D.Clock(b.at), 0.8, 0.8, 0.8, icon = ICON.boss }
		end
	else
		out[#out + 1] = { "Enter a dungeon and the run is tracked here: time, XP, bosses, your loot and the party's.", "", 0.6, 0.6, 0.6 }
	end
	-- Quests and bosses of the dungeon you are in (Dungeon Quest Atlas).
	if run and ME.Providers then
		local quests = ME.Providers:DungeonQuests(run.name)
		if quests and #quests > 0 then
			out[#out + 1] = { " " }
			out[#out + 1] = { "Quests for this dungeon", "Dungeon Quest Atlas", 1, 0.82, 0 }
			local COLOR = { AVAILABLE = { 1, 0.82, 0 }, IN_LOG = { 0.6, 0.8, 1 }, READY = { 0.3, 1, 0.4 }, COMPLETED = { 0.5, 0.5, 0.5 }, BLOCKED = { 1, 0.45, 0.35 } }
			local LABEL = { AVAILABLE = "not picked up", IN_LOG = "in your log", READY = "ready to hand in", COMPLETED = "done", BLOCKED = "not available yet" }
			for _, q in ipairs(quests) do
				local c = COLOR[q.status] or { 1, 1, 1 }
				out[#out + 1] = { "  " .. tostring(q.title), (LABEL[q.status] or tostring(q.status)) .. (q.reason and (" (" .. q.reason .. ")") or ""), c[1], c[2], c[3] }
			end
		end
		local bosses = ME.Providers:DungeonBosses(run.name)
		if bosses and #bosses > 0 then
			local dead = {}
			for _, b in ipairs(run.bosses) do dead[b.name] = true end
			local parts = {}
			for _, b in ipairs(bosses) do parts[#parts + 1] = (dead[b.name] and "|cff666666" or "") .. b.name .. (dead[b.name] and "|r" or "") end
			out[#out + 1] = { "  Bosses: " .. table.concat(parts, ", "), "", 0.85, 0.85, 0.85, icon = ICON.boss }
		end
	end
	local n, wait = D:HourCount()
	local limit = ME.db.loot.hourLimit or 5
	out[#out + 1] = { ("Instances this hour: %d%s"):format(n, limit > 0 and (" of " .. limit) or ""),
		wait and ("next slot frees in " .. D.Clock(wait)) or "", wait and 1 or 0.8, wait and 0.5 or 0.8, wait and 0.3 or 0.8, icon = ICON.clock }
	if run then
		local wanted = D:Wanted(run.name)
		if #wanted > 0 then
			out[#out + 1] = { " " }
			out[#out + 1] = { "Upgrades still ahead (from drops you have seen here)", "right-click: wishlist", 1, 0.82, 0 }
			for i = 1, math.min(8, #wanted) do
				local w = wanted[i]
				out[#out + 1] = { ("  %s: %s  |cff4dff66+%d%%|r%s"):format(w.boss, w.link, w.percent + 0.5, ME.db.loot.wish[w.id] and "  |cffff80ffwishlist|r" or ""),
					("seen %d in %d kill%s"):format(w.seen, w.kills, w.kills == 1 and "" or "s"), link = "item:" .. w.id, id = w.id, wish = true }
			end
		end
	end
	out[#out + 1] = { " " }
	out[#out + 1] = { "Earlier runs", "", 1, 0.82, 0, cols = { "time", "mine", "XP" }, layout = LAY.runs }
	local runs = ME.Farm.Data().runs or {}
	if #runs == 0 then out[#out + 1] = { "  none yet", "", 0.6, 0.6, 0.6 } end
	for _, r in ipairs(runs) do
		out[#out + 1] = { ("  %s  |cff888888%s|r"):format(r.name, rawget(_G, "date") and date("%d %b", r.when) or ""),
			"", cols = { D.Clock(r.dur), money(r.mine - (r.repair or 0)), tostring(r.xp or 0) }, layout = LAY.runs }
	end
end

build[5] = function(out)
	local D = ME.Dungeon
	local run = D.run or D.lastRun
	local shares = D:Shares()
	if #shares == 0 then
		out[#out + 1] = { "In a dungeon, everything each party member gets is listed here with its value and roll.", "", 0.6, 0.6, 0.6 }
	else
		local total = 0
		for _, s in ipairs(shares) do total = total + s.value end
		out[#out + 1] = { "Loot value by player (" .. (run.name or "run") .. ")", "", 1, 0.82, 0, cols = { money(total), "share" }, layout = LAY.party }
		out[#out + 1] = { "  needed = won on Need (kept as an upgrade); cash = everything else", "", 0.6, 0.6, 0.6 }
		for _, s in ipairs(shares) do
			local pct = total > 0 and ("|cff888888%d%%|r"):format(s.value / total * 100 + 0.5) or ""
			out[#out + 1] = { ("%s  |cff888888%d items, needed %s, cash %s|r"):format(classed(s.name, s.class), s.count, money(s.need), money(s.cash)),
				"", 0.41, 0.8, 0.94, cols = { money(s.value), pct }, layout = LAY.party, atlas = s.class and ("classicon-" .. s.class:lower()) or nil }
			for _, it in ipairs(s.items) do
				local how = it.state and ("  %s|cff888888%s%s|r"):format(rollIcon(it.state), D.STATE[it.state] or "", it.roll and (" " .. it.roll) or "") or ""
				out[#out + 1] = { ("    %s%s%s"):format(it.qty > 1 and (it.qty .. "x ") or "", it.link, how), "", cols = { money(it.value), "" }, layout = LAY.party, link = it.link }
			end
		end
		-- An even split of the cash, against what each actually got.
		if #shares > 1 then
			local cash = 0
			for _, s in ipairs(shares) do cash = cash + s.cash end
			local even = cash / #shares
			out[#out + 1] = { " " }
			out[#out + 1] = { "Cash against an even split of " .. money(even) .. " each", "", 1, 0.82, 0 }
			for _, s in ipairs(shares) do
				local diff = s.cash - even
				out[#out + 1] = { "  " .. s.name, "", diff >= 0 and 0.5 or 1, diff >= 0 and 1 or 0.6, 0.5, cols = { (diff >= 0 and "+" or "-") .. money(math.abs(diff)), "" }, layout = LAY.party }
			end
		end
	end
	local drops = D:Drops()
	if #drops > 0 then
		out[#out + 1] = { " " }
		out[#out + 1] = { "Rolls", "", 1, 0.82, 0 }
		for _, d in ipairs(drops) do
			out[#out + 1] = { ("  %s%s"):format(d.link, d.boss and ("  |cff888888" .. d.boss .. "|r") or ""),
				d.winner and (d.winner .. " won") or "rolling", link = d.link }
			local parts = {}
			for _, r in ipairs(d.rolls) do
				if r.state ~= 4 then
					parts[#parts + 1] = ("%s%s %s"):format(rollIcon(r.state), classed(r.name, r.class), r.roll and tostring(r.roll) or (D.STATE[r.state] or "?"))
				end
			end
			if #parts > 0 then out[#out + 1] = { "      " .. table.concat(parts, ", "), "", 0.7, 0.7, 0.7 } end
		end
	end
	-- Mage services.
	local sv = ME.isMage and D:Services() or { given = {}, portals = 0, tips = 0 }
	local givenTo = {}
	for name, n in pairs(sv.given) do givenTo[#givenTo + 1] = ("%s %d"):format(name, n) end
	local thirsty = ME.isMage and D:Thirsty() or {}
	if #givenTo > 0 or sv.portals > 0 or sv.tips > 0 or #thirsty > 0 then
		out[#out + 1] = { " " }
		out[#out + 1] = { "Mage services", "", 1, 0.82, 0 }
		if #givenTo > 0 then out[#out + 1] = { "  Water and food handed out: " .. table.concat(givenTo, ", "), "", icon = ICON.water } end
		if #thirsty > 0 then
			local shown = {}
			for i = 1, math.min(8, #thirsty) do shown[i] = thirsty[i] end
			local more = #thirsty > 8 and (" and %d more"):format(#thirsty - 8) or ""
			out[#out + 1] = { "  Mana users with nothing from you yet: " .. table.concat(shown, ", ") .. more, "", 1, 0.7, 0.3 }
		end
		if sv.portals > 0 then out[#out + 1] = { "  Portals cast", tostring(sv.portals) } end
		if sv.tips > 0 then out[#out + 1] = { "  Tips received", money(sv.tips) } end
	end
end

build[6] = function(out)
	local L = ME.Loot
	local days = L:Days()
	out[#out + 1] = { "Day", "", 1, 0.82, 0, cols = { "value", "per hour", "kills" }, layout = LAY.days }
	if #days == 0 then out[#out + 1] = { "  Your daily totals build up here as you play.", "", 0.6, 0.6, 0.6 } end
	local wv, wk, ws = 0, 0, 0
	for i, d in ipairs(days) do
		if i <= 7 then wv, wk, ws = wv + d.v, wk + d.k, ws + d.s end
		out[#out + 1] = { "  " .. d.label, "", i == 1 and 1 or 0.85, i == 1 and 1 or 0.85, i == 1 and 1 or 0.85,
			cols = { money(d.v), d.s >= 300 and money(d.v / d.s * 3600) or "-", tostring(d.k) }, layout = LAY.days, icon = ICON.clock }
	end
	if #days > 1 then
		out[#out + 1] = { " " }
		out[#out + 1] = { "Last 7 days played", "", 1, 0.82, 0, head = false, cols = { money(wv), ws >= 300 and money(wv / ws * 3600) or "-", tostring(wk) }, layout = LAY.days, icon = ICON.coin }
	end
	-- What the loot actually turned into.
	local vendor, mail = ME.Ledger:Sold(7)
	if vendor > 0 or mail > 0 then
		out[#out + 1] = { " " }
		out[#out + 1] = { "Sold in the last 7 days (real gold received)", money(vendor + mail), 1, 0.82, 0 }
		out[#out + 1] = { "  At vendors", money(vendor), icon = ICON.coin }
		out[#out + 1] = { "  From the mailbox (auction sales)", money(mail), icon = ICON.coin }
		out[#out + 1] = { "  Against loot valued at", money(wv), 0.7, 0.7, 0.7 }
	end
	-- Gold sent by the auction house, from the mailbox.
	local ah = ME.Mailbox and ME.Mailbox.Sales and ME.Mailbox:Sales(7)
	if ah and ah.count > 0 then
		out[#out + 1] = { " " }
		out[#out + 1] = { ("Auction sales from the mailbox, last 7 days (%d)"):format(ah.count), money(ah.total), 1, 0.82, 0 }
		for i, e in ipairs(ah.items) do
			if i > 6 then break end
			out[#out + 1] = { ("  %s%s"):format(e.n > 1 and (e.n .. "x ") or "", e.name), money(e.total), icon = ICON.coin }
		end
	end
	-- Zones at your level first (in bands of five levels), so old low-level
	-- zones do not top the list; then all your time.
	local function zoneRows(title, zones)
		out[#out + 1] = { " " }
		out[#out + 1] = { title, "", 1, 0.82, 0, cols = { "per hour", "XP / h", "kills" }, layout = LAY.zones }
		for i, z in ipairs(zones) do
			out[#out + 1] = { ("  %d. %s  |cff888888%s|r"):format(i, z.name, ME.Dungeon.Clock(z.seconds)),
				"", i == 1 and 0.6 or 1, 1, i == 1 and 0.6 or 1, cols = { money(z.perHour), ("%.1fk"):format(z.xpPerHour / 1000), tostring(z.kills) }, layout = LAY.zones }
		end
	end
	local level = ME.Plain(UnitLevel("player")) or 1
	local near = ME.Ledger:Zones(level)
	if #near > 0 then zoneRows(("Zones at your level (%s)"):format(ME.Ledger.BandKey(level)), near) end
	local zones = ME.Ledger:Zones()
	if #zones > 0 then zoneRows("Zones, all levels (this character)", zones) end
end
build[7] = function(out)
	local B = ME.Bags
	local groups, total = B:Groups()
	out[#out + 1] = { "Everything in your bags", money(total), 1, 0.82, 0, icon = ICON.bag }
	out[#out + 1] = { "Right-click an item to ignore it; Alt-click to set a goal; /ce price [item] 2g sets your own price.", "", 0.6, 0.6, 0.6 }
	if #groups == 0 then out[#out + 1] = { "  Nothing to show.", "", 0.6, 0.6, 0.6 } end
	for _, g in ipairs(groups) do
		local c = VERDICT_COLOR[g.verdict] or { 1, 1, 1 }
		out[#out + 1] = { " " }
		out[#out + 1] = { ("%s  |cff888888%s|r"):format(g.verdict, VERDICT_NOTE[g.verdict] or ""), "", c[1], c[2], c[3], cols = { "", money(g.total) }, layout = LAY.bags }
		if g.verdict == "Auction" then
			out[#out + 1] = { "    |cff888888The Auction tab has the full breakdown: post price, deposit, sales a day, charts.|r", "" }
		end
		for _, it in ipairs(g.items) do
			local note = ""
			if g.verdict == "Auction" and it.vendor > 0 then note = ("|cff888888vendor %s|r"):format(money(it.vendor * it.count))
			elseif it.why then note = ("|cff888888%s|r"):format(it.why) end
			out[#out + 1] = { ("    %s%s"):format(it.count > 1 and (it.count .. "x ") or "", it.link), "", cols = { note, money(it.value) }, layout = LAY.bags, link = it.link, id = it.id }
		end
	end
end

-- The auction pile: what to post, and what it should bring in.
build[10] = function(out)
	local A = ME.Auction
	local pile = A:Pile()
	local h = pile.hours
	local AH = { "post at", "sold/day", "sells", "deposit", "expected net" }
	out[#out + 1] = { ("To auction (%d h listings)"):format(h), "", 1, 0.82, 0, cols = AH, layout = LAY.auction, icon = ICON.coin }
	if #pile.items == 0 then
		out[#out + 1] = { #Value:Sources() == 0 and "  No auction addon: install TradeSkillMaster for auction prices." or "  Nothing in your bags is worth auctioning right now.", "", 0.6, 0.6, 0.6 }
	end
	local best = 0
	for _, e in ipairs(pile.items) do best = math.max(best, e.net) end
	local losers = {}
	for _, e in ipairs(pile.items) do
		if e.worth then
			local r, g, b = A.RateColor(e.rate)
			out[#out + 1] = { ("  %s%s"):format(e.count > 1 and (e.count .. "x ") or "", e.link), "",
				cols = { money(e.post), A.PerDayText(e.perDay), ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, A.Pct(e.rate)), money(e.dep), money(e.net) },
				layout = LAY.auction, link = e.link, id = e.id, auction = true, bar = best > 0 and math.max(0, e.net) / best or 0, barColor = { r, g, b } }
		else
			losers[#losers + 1] = e
		end
	end
	if #losers > 0 then
		out[#out + 1] = { " " }
		out[#out + 1] = { "Not worth it once deposits are counted (sells too rarely)", "", 1, 0.82, 0, cols = AH, layout = LAY.auction }
		for _, e in ipairs(losers) do
			local r, g, b = A.RateColor(e.rate)
			out[#out + 1] = { ("  %s%s  |cff888888vendor %s|r"):format(e.count > 1 and (e.count .. "x ") or "", e.link, money(e.vendorTotal)), "",
				cols = { money(e.post), A.PerDayText(e.perDay), ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, A.Pct(e.rate)), money(e.dep), ("|cffff6655%s|r"):format(money(e.net)) },
				layout = LAY.auction, link = e.link, id = e.id, auction = true }
		end
	end
	if #pile.unknown > 0 then
		out[#out + 1] = { " " }
		out[#out + 1] = { "No auction price yet (never seen on the auction house)", "", 1, 0.82, 0, cols = { "", "", "", "", "vendor" }, layout = LAY.auction }
		for _, e in ipairs(pile.unknown) do
			out[#out + 1] = { ("  %s%s"):format(e.count > 1 and (e.count .. "x ") or "", e.link), "", cols = { "", "", "", "", money(e.vendor * e.count) }, layout = LAY.auction, link = e.link, id = e.id }
		end
	end
	out[#out + 1] = { " " }
	out[#out + 1] = { "Click an item for its breakdown and charts (stats for nerds); Charts shows the whole pile.", "", 0.6, 0.6, 0.6 }
end
tiles[10] = function()
	local pile = ME.Auction.last or ME.Auction:Pile()
	local UI = FX.UI
	local good = pile.profit >= 0
	return {
		{ "To auction", money(pile.gross), ("%d items"):format(pile.count), unpack(UI.gold) },
		{ "Expected net", money(pile.net), "after costs", 0.55, 0.75, 1 },
		{ ("Deposits (%d h)"):format(pile.hours), money(pile.dep), "back on a sale", 0.7, 0.6, 1 },
		{ "Over vendor", (good and "+" or "") .. money(pile.profit), nil, unpack(good and UI.good or UI.bad) },
	}
end

build[9] = function(out)
	ME.Insights:Rows(out, ICON)
end
tiles[9] = function() return ME.Insights:Tiles() end
tiles[1] = function()
	local L = ME.Loot
	local s = L.session
	local rate, pace = L:PerHour(), L:Pace(900)
	local up = pace and rate > 0 and pace >= rate
	local UI = FX.UI
	local trend = pace and rate > 0 and ("%s%d%%"):format(up and "+" or "", (pace / rate - 1) * 100 + (up and 0.5 or -0.5)) or nil
	local tc = trend and (up and UI.good or UI.bad) or UI.gold
	return {
		{ "Looted", money(s.coin + s.items), s.count and (s.count .. " items") or nil, unpack(UI.gold) },
		{ "Per hour", money(rate), trend and (trend .. " last 15m") or nil, tc[1], tc[2], tc[3] },
		{ "Kills", tostring(s.kills or 0), nil, 0.55, 0.75, 1 },
		{ "Session", ME.Dungeon.Clock(L:Elapsed()), L:Paused() and "paused" or nil, 0.7, 0.6, 1 },
	}
end

build[8] = function(out)
	local Lg = ME.Ledger
	local p = PERIODS[period]
	local list, income, spent = Lg:Totals(p[1])
	out[#out + 1] = { "Gold in and out, " .. p[2], "", 1, 0.82, 0, cols = { "in", "out" }, layout = LAY.gold, icon = ICON.coin }
	if #list == 0 then out[#out + 1] = { "  No gold has changed hands yet.", "", 0.6, 0.6, 0.6 } end
	for _, e in ipairs(list) do
		out[#out + 1] = { "  " .. e.category, "", cols = { e.income > 0 and ("|cff4dff66" .. money(e.income) .. "|r") or "-",
			e.spent > 0 and ("|cffff6655" .. money(e.spent) .. "|r") or "-" }, layout = LAY.gold }
	end
	if #list > 0 then
		local net = income - spent
		local text = (net >= 0 and "|cff4dff66+" or "|cffff6655-") .. money(math.abs(net)) .. "|r"
		out[#out + 1] = { "  Net", "", 1, 0.82, 0, cols = { net >= 0 and text or "", net < 0 and text or "" }, layout = LAY.gold }
	end
	out[#out + 1] = { " " }
	local chars, grand = Lg:Characters()
	out[#out + 1] = { "Net worth", "", 1, 0.82, 0, cols = { "gold", "bags", "bank", "total" }, layout = LAY.worth }
	for _, c in ipairs(chars) do
		out[#out + 1] = { "  " .. classed(c.name, c.class) .. (c.me and "  |cff888888(this character)|r" or ""),
			"", cols = { money(c.gold), money(c.bags), c.bank and money(c.bank) or "|cff888888open bank|r", money(c.total) }, layout = LAY.worth,
			atlas = c.class and ("classicon-" .. tostring(c.class):lower()) or nil }
	end
	if #chars > 1 then out[#out + 1] = { "  All characters", "", 1, 0.82, 0, cols = { "", "", "", money(grand) }, layout = LAY.worth } end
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
	GameTooltip:AddDoubleLine("Kills / looted / empty", ("%d / %d / %d"):format(st.kills, m.l, m.e or 0), 1, 1, 1, 1, 1, 1)
	GameTooltip:AddDoubleLine("Coin / items", ("%s / %s"):format(money(st.coin), money(st.items)), 1, 1, 1, 1, 1, 1)
	GameTooltip:AddDoubleLine("Per kill", money(st.perKill), 1, 1, 1, 1, 1, 1)
	if st.secPerKill then GameTooltip:AddDoubleLine("Time per kill", ("%.0f s"):format(st.secPerKill), 1, 1, 1, 1, 1, 1) end
	if st.perHour then GameTooltip:AddDoubleLine("Gold per hour of fighting", money(st.perHour), 1, 1, 1, 1, 0.82, 0) end
	if st.xpPerKill then
		GameTooltip:AddDoubleLine("XP per kill" .. (st.xpPerHour and " / per hour of fighting" or ""),
			st.xpPerHour and ("%d / %.1fk"):format(st.xpPerKill + 0.5, st.xpPerHour / 1000) or ("%d"):format(st.xpPerKill + 0.5), 1, 1, 1, 0.7, 0.55, 1)
	end
	local verdict, r, g, b = F:Verdict(name)
	if verdict then GameTooltip:AddDoubleLine("Against your other mobs", verdict, 1, 1, 1, r, g, b) end
	local drops = F:Drops(name)
	if #drops > 0 then
		GameTooltip:AddLine("Drops (from your own loots)", 1, 0.82, 0)
		for i = 1, math.min(12, #drops) do
			local d = drops[i]
			local info = Value:Info(d.id)
			GameTooltip:AddDoubleLine("  " .. (info and info.name or ("item " .. d.id)),
				("%d%% |cff888888+-%d|r  x%.1f"):format(d.rate * 100 + 0.5, d.margin * 100 + 0.5, d.avg), 1, 1, 1, 0.8, 0.8, 0.8)
			-- A long wait for something that is not a sure drop: how unlucky is it?
			if d.odds and d.dry >= 5 and d.rate < 0.5 then
				GameTooltip:AddDoubleLine("", ("none in the last %d (a run that long: %d%% of the time)"):format(d.dry, d.odds * 100 + 0.5), 1, 1, 1, 1, 0.6, 0.3)
			end
		end
	end
	GameTooltip:Show()
end

local function tabButton(parent, text, width, icon)
	return FX.Button(parent, text, width, icon and 24 or 22, { tab = icon ~= nil, icon = icon })
end


local visible = ROWS
local GOLD = { 1, 0.82, 0 }
local function isHead(item)
	if item.head ~= nil then return item.head end
	local text = item[1] or ""
	return text ~= "" and not text:find("^ ") and item[3] == GOLD[1] and item[4] == GOLD[2] and item[5] == GOLD[3]
end

local function draw()
	local max = math.max(0, #list - visible)
	offset = math.max(0, math.min(max, offset))
	for i = 1, ROWS do
		local row, item = rows[i], i <= visible and list[i + offset] or nil
		row.item = item
		if item then
			-- Leading spaces indent the row; an icon sits before the text.
			local text = item[1] or ""
			local spaces = #(text:match("^ *"))
			local indent = spaces * 4
			local icon = item.icon
			if not icon and not item.atlas and item.link then
				local info = Value:Info(item.link)
				icon = info and info.icon
			end
			row.icon:ClearAllPoints()
			row.icon:SetPoint("LEFT", row, "LEFT", indent, 0)
			if item.atlas and FX.HasAtlas(item.atlas) then
				row.icon:SetTexCoord(0, 1, 0, 1)
				row.icon:SetAtlas(item.atlas)
				row.icon:Show()
			elseif icon then
				row.icon:SetTexture(icon)
				if type(icon) == "string" and icon:find("Interface\\Icons") or type(icon) == "number" then row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
				else row.icon:SetTexCoord(0, 1, 0, 1) end
				row.icon:Show()
			else
				row.icon:Hide()
			end
			-- Columns: item.cols with item.layout (widths, right to left
			-- placed; a negative width is a left-justified column), so a
			-- header and the rows under it line up whatever the text width.
			local head = isHead(item)
			local leftOf = row.right
			local cols, layout = item.cols, item.layout
			if cols and layout then
				row.right:SetText("")
				local x = 0
				for k = MAX_COLS, 1, -1 do
					local cell, w = row.cells[k], layout[k]
					if w and k <= #layout then
						local aw = math.abs(w)
						cell:ClearAllPoints()
						cell:SetPoint("RIGHT", row, "RIGHT", -x, 0)
						cell:SetWidth(aw)
						cell:SetJustifyH(w < 0 and "LEFT" or "RIGHT")
						cell:SetText(cols[k] or "")
						cell:SetTextColor(unpack(head and FX.UI.dim or FX.UI.text))
						cell:Show()
						x = x + aw + COL_GAP
						leftOf = cell
					else
						cell:Hide()
					end
				end
			else
				for k = 1, MAX_COLS do row.cells[k]:Hide() end
				row.right:SetText(item[2] or "")
			end
			row.left:ClearAllPoints()
			row.left:SetPoint("LEFT", row, "LEFT", indent + (row.icon:IsShown() and 17 or 0), 0)
			row.left:SetPoint("RIGHT", leftOf, "LEFT", -6, 0)
			row.left:SetText(text:sub(spaces + 1))
			FX.Font(row.left, head and 12 or 11)
			if head then
				local ar, ag, ab = 0.95, 0.78, 0.36
				row.left:SetTextColor(ar, ag, ab)
				row.right:SetTextColor(unpack(FX.UI.dim))
				row.rule:ClearAllPoints()
				row.rule:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", indent, 1)
				row.rule:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 1)
				FX.Gradient(row.rule, "HORIZONTAL", ar, ag, ab, 0.5, ar, ag, ab, 0)
				row.rule:Show()
			else
				row.left:SetTextColor(item[3] or FX.UI.text[1], item[4] or FX.UI.text[2], item[5] or FX.UI.text[3])
				row.right:SetTextColor(unpack(FX.UI.text))
				row.rule:Hide()
			end
			row.stripe:SetShown(not head and (i + offset) % 2 == 0)
			-- Data bar behind the row (share of a whole).
			if type(item.bar) == "number" and item.bar > 0 then
				local w = (W - 20 - indent) * math.min(1, item.bar)
				local br, bg, bb = FX.Accent(item.barColor and item.barColor[1], item.barColor and item.barColor[2], item.barColor and item.barColor[3])
				row.meter:ClearAllPoints()
				row.meter:SetPoint("TOPLEFT", row, "TOPLEFT", indent, -2)
				row.meter:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", indent, 2)
				row.meter:SetWidth(math.max(2, w))
				FX.Gradient(row.meter, "HORIZONTAL", br, bg, bb, 0.38, br, bg, bb, 0.12)
				row.meter:Show()
			else
				row.meter:Hide()
			end
			row:Show()
		else
			row:Hide()
		end
	end
	frame.more:SetText(max > 0 and ("%d-%d of %d  (mouse wheel)"):format(offset + 1, math.min(#list, offset + visible), #list) or "")
end

function Win:Refresh()
	if not frame or not frame:IsShown() then return end
	list = {}
	build[current](list)
	for i, b in ipairs(tabButtons) do b:SetSelected(i == current) end
	-- Stat tiles take the place of the first rows.
	local t = tiles[current] and tiles[current]() or nil
	local hidden = 0
	if t and #t > 0 then
		hidden = math.ceil((TILE_H + 8) / ROW_H)
		local n = #t
		local tw = math.floor((W - 20 - (n - 1) * 8) / n)
		for i, tile in ipairs(frame.tiles) do
			local d = t[i]
			if d and i <= n then
				tile:SetWidth(tw)
				tile:ClearAllPoints()
				tile:SetPoint("TOPLEFT", frame, "TOPLEFT", 10 + (i - 1) * (tw + 8), -TOP)
				tile.label:SetText((d[1] or ""):upper())
				tile:Set(d[2], d[3], d[4], d[5], d[6])
				tile:Show()
			else
				tile:Hide()
			end
		end
	else
		for _, tile in ipairs(frame.tiles) do tile:Hide() end
	end
	visible = ROWS - hidden
	for i = 1, ROWS do
		rows[i]:ClearAllPoints()
		rows[i]:SetPoint("TOPLEFT", 10, -TOP - hidden * ROW_H - (i - 1) * ROW_H)
	end
	frame.zoneBtn:SetShown(current == 3)
	frame.zoneBtn.text:SetText(zoneOnly and "Showing: this zone" or "Showing: everywhere")
	frame.sortBtn:SetShown(current == 3)
	frame.sortBtn.text:SetText("Sort: " .. ({ "gold / h", "XP / h", "per kill" })[sortBy])
	frame.resetBtn:SetShown(current == 3)
	frame.reportBtn:SetShown(current == 4 or current == 5)
	frame.sellBtn:SetShown(current == 7)
	frame.sellBtn.text:SetText(ME.Bags:AtVendor() and "Sell the vendor pile" or "Vendor pile: open a vendor")
	frame.periodBtn:SetShown(current == 8)
	frame.periodBtn.text:SetText("Showing: " .. PERIODS[period][2])
	frame.exportBtn:SetShown(current == 6 or current == 8)
	frame.chartsBtn:SetShown(current == 10)
	frame.hoursBtn:SetShown(current == 10)
	frame.hoursBtn.text:SetText(("Listing: %d h"):format(ME.Auction.Hours()))
	frame.relistBtn:SetShown(current == 10)
	local k = ME.Auction.Relists()
	frame.relistBtn.text:SetText(k > 0 and ("Relist: up to %dx"):format(k) or "Relist: until sold")
	frame.graphsBtn:SetShown(current ~= 10 and current ~= 7 and ME.Stats ~= nil)
	draw()
end

function Win:Select(i)
	current, offset = i, 0
	self:Refresh()
end

local function create()
	frame = CreateFrame("Frame", "ClassEverythingLootWindow", UIParent)
	frame:SetSize(W, TOP + ROWS * ROW_H + 38)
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
	if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingLootWindow") end
	frame.chrome = FX.Window(frame, { title = "Loot and gold", icon = "Interface\\Icons\\INV_Misc_Coin_01", header = 36,
		subtitle = "Item rows: Shift-click links, Ctrl-click tries on, Alt-click sets a goal, right-click ignores",
		accent = { 0.95, 0.78, 0.36 } })

	local tw = math.floor((W - 20 - (#TABS - 1) * 4) / #TABS)
	for i, tab in ipairs(TABS) do
		local b = tabButton(frame, tab[1], tw, tab[2])
		b:SetPoint("TOPLEFT", 10 + (i - 1) * (tw + 4), -42)
		b:SetScript("OnClick", function() Win:Select(i) end)
		tabButtons[i] = b
	end

	frame.tiles = {}
	for i = 1, 4 do
		local tile = FX.Tile(frame, 150, TILE_H, "")
		tile:Hide()
		frame.tiles[i] = tile
	end

	for i = 1, ROWS do
		local row = CreateFrame("Button", nil, frame)
		row:SetSize(W - 20, ROW_H)
		row:SetPoint("TOPLEFT", 10, -TOP - (i - 1) * ROW_H)
		row.stripe = row:CreateTexture(nil, "BACKGROUND")
		row.stripe:SetAllPoints()
		row.stripe:SetColorTexture(1, 1, 1, 0.022)
		row.meter = row:CreateTexture(nil, "BACKGROUND", nil, 1)
		row.meter:Hide()
		row.rule = row:CreateTexture(nil, "BORDER")
		row.rule:SetHeight(1)
		row.rule:Hide()
		row.right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.right:SetPoint("RIGHT")
		row.right:SetJustifyH("RIGHT")
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(14, 14)
		row.icon:Hide()
		row.cells = {}
		for k = 1, MAX_COLS do
			local cell = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			cell:SetWordWrap(false)
			FX.Font(cell, 11)
			cell:Hide()
			row.cells[k] = cell
		end
		row.left = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.left:SetPoint("LEFT")
		row.left:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
		row.left:SetJustifyH("LEFT")
		row.left:SetWordWrap(false)
		FX.RowHighlight(row, 0.95, 0.78, 0.36)
		FX.Font(row.right, 11)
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
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", function(self, which)
			local item = self.item
			if not item then return end
			local id = item.id or (item.link and ME.Bags.ItemID(item.link))
			if id and which == "RightButton" then
				if item.wish then
					ME.db.loot.wish[id] = (not ME.db.loot.wish[id]) or nil
				else
					ME.Bags:ToggleIgnore(id)
				end
				Win:Refresh()
				return
			elseif id and IsAltKeyDown and IsAltKeyDown() then
				ME.Bags:CycleGoal(id)
				Win:Refresh()
				return
			end
			local plain = not ((IsShiftKeyDown and IsShiftKeyDown()) or (IsControlKeyDown and IsControlKeyDown()))
			if item.auction and id and plain then
				ME.Auction:Show(id)
			elseif item.link and item.link:find("|H") then
				if IsShiftKeyDown and IsShiftKeyDown() then
					local insert = rawget(_G, "ChatEdit_InsertLink") or (rawget(_G, "ChatFrameUtil") and ChatFrameUtil.InsertLink)
					if insert then pcall(insert, item.link) end
				elseif IsControlKeyDown and IsControlKeyDown() and rawget(_G, "DressUpItemLink") then
					pcall(DressUpItemLink, item.link)
				end
			elseif item.mob and item.expand then
				expanded[item.mob] = not expanded[item.mob] or nil
				Win:Refresh()
			end
		end)
		rows[i] = row
	end
	frame:EnableMouseWheel(true)
	frame:SetScript("OnMouseWheel", function(_, delta)
		offset = offset - delta * 3
		draw()
	end)

	frame.more = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	FX.Font(frame.more, 10)
	frame.more:SetTextColor(unpack(FX.UI.faint))
	frame.more:SetPoint("BOTTOMLEFT", 12, 13)
	local foot = frame:CreateTexture(nil, "BORDER")
	foot:SetPoint("BOTTOMLEFT", 0, 36)
	foot:SetPoint("BOTTOMRIGHT", 0, 36)
	foot:SetHeight(1)
	foot:SetColorTexture(1, 1, 1, 0.06)
	local function footer(text, width, onClick)
		local b = FX.Button(frame, text, width, 22)
		b:SetSelected(false)
		b:SetScript("OnClick", onClick)
		return b
	end
	frame.reportBtn = footer("Report to party", 110, function() ME.Dungeon:Report() end)
	frame.reportBtn:SetPoint("BOTTOMRIGHT", -10, 7)
	frame.resetBtn = footer("Forget mob data", 110, function()
		ME.Confirm("Forget what every mob dropped for this character? Drop chances and gold per hour start over.", function() return ME.Farm:Reset() end,
			{ yes = "Forget", what = "forgetting the mob data", done = "Mob data forgotten." })
	end)
	frame.resetBtn:SetPoint("BOTTOMRIGHT", -10, 7)
	frame.zoneBtn = footer("", 130, function()
		zoneOnly = not zoneOnly
		offset = 0
		Win:Refresh()
	end)
	frame.zoneBtn:SetPoint("RIGHT", frame.resetBtn, "LEFT", -6, 0)
	frame.sortBtn = footer("", 96, function()
		sortBy = sortBy % 3 + 1
		offset = 0
		Win:Refresh()
	end)
	frame.sortBtn:SetPoint("RIGHT", frame.zoneBtn, "LEFT", -6, 0)
	frame.sellBtn = footer("", 190, function()
		ME.Bags:SellPile()
		ME.After(0.5, function() Win:Refresh() end)
	end)
	frame.sellBtn:SetPoint("BOTTOMRIGHT", -10, 7)
	frame.exportBtn = footer("Export", 80, function() ME.Options:ShowCopy(ME.Ledger:Export()) end)
	frame.exportBtn:SetPoint("BOTTOMRIGHT", -10, 7)
	frame.periodBtn = footer("", 150, function()
		period = period % #PERIODS + 1
		Win:Refresh()
	end)
	frame.periodBtn:SetPoint("RIGHT", frame.exportBtn, "LEFT", -6, 0)
	frame.chartsBtn = footer("Charts", 80, function() ME.Auction:Show() end)
	frame.chartsBtn:SetPoint("BOTTOMRIGHT", -10, 7)
	frame.hoursBtn = footer("", 110, function()
		local h = ME.Auction.Hours()
		ME.db.loot.ahHours = h == 24 and 2 or (h == 2 and 8 or 24)
		Win:Refresh()
		ME.Auction:Refresh()
	end)
	frame.hoursBtn:SetPoint("RIGHT", frame.chartsBtn, "LEFT", -6, 0)
	frame.relistBtn = footer("", 130, function()
		local cur, R = ME.Auction.Relists(), ME.Auction.RELISTS
		local nxt = R[1]
		for i, n in ipairs(R) do if n == cur then nxt = R[i % #R + 1] end end
		ME.db.loot.ahRelists = nxt
		Win:Refresh()
		ME.Auction:Refresh()
	end)
	frame.relistBtn:SetPoint("RIGHT", frame.hoursBtn, "LEFT", -6, 0)
	-- Graphs of the tab you are on (the Stats window).
	local GRAPHS = { [1] = "loot", [2] = "loot", [3] = "mobs", [4] = "dungeons", [5] = "dungeons", [6] = "loot", [8] = "gold", [9] = "loot" }
	frame.graphsBtn = footer("Graphs", 70, function() if ME.Stats then ME.Stats:Show(GRAPHS[current]) end end)
	frame.graphsBtn:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 230, 7)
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
