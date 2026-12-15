-- MageEverything: graphs of what the add-on already keeps (/mage stats).
--
-- Pages:
--   Gold       gold in and out each day (30 days), net worth over time,
--              where it came from and went
--   XP         time each level took, XP an hour by level, where XP comes
--              from, XP in the last 12 hours
--   Loot       this session minute by minute, loot value a day, value by source
--   Mobs       best mobs for gold and for XP an hour, gold against XP
--   Dungeons   time per dungeon (average and best), gold an hour per run
--   Gathering  gold an hour per route run, what you have gathered
-- Every bar, dot and point has a tooltip with the numbers behind it.
local _, ME = ...
local Stats = ME:NewModule("Stats")
local FX, Value, Charts = ME.FX, ME.Value, ME.Charts

local function money(v) return Value.Money(v, false) end
local GOLD, GOOD, BAD, BLUE, VIOLET = FX.UI.gold, FX.UI.good, FX.UI.bad, { 0.55, 0.75, 1 }, { 0.7, 0.6, 1 }
local W, H = 700, 566
local X0, CW = 14, 700 - 28
local HALF = (CW - 20) / 2

local win, canvas
local PAGES = { "gold", "xp", "loot", "mobs", "dungeons", "gathering" }
local LABELS = { gold = "Gold", xp = "XP", loot = "Loot", mobs = "Mobs", dungeons = "Dungeons", gathering = "Gathering" }
local ICONS = { gold = "Interface\\Icons\\INV_Misc_Coin_17", xp = "Interface\\Icons\\Spell_Holy_MagicalSentry", loot = "Interface\\Icons\\INV_Misc_Coin_01",
	mobs = "Interface\\Icons\\INV_Misc_Head_Dragon_01", dungeons = "Interface\\Icons\\INV_Misc_Key_03", gathering = "Interface\\Icons\\INV_Misc_Flower_02" }
Stats.page = "gold"

local function clock(s) return ME.Dungeon.Clock(s or 0) end
local function hours(s)
	s = s or 0
	if s >= 3600 then return ("%dh %02dm"):format(s / 3600, s % 3600 / 60) end
	return ("%dm"):format(s / 60 + 0.5)
end
local function dayLabel(key)
	local m, d = tostring(key):match("%d+%-(%d+)%-(%d+)")
	return d and (tonumber(d) .. "/" .. tonumber(m)) or tostring(key)
end
local function empty(y, text)
	canvas:Text(W / 2, y, text, 11, nil, nil, nil, "CENTER", CW - 40)
end

local pages = {}

---------------------------------------------------------------------------
-- Gold
---------------------------------------------------------------------------
pages.gold = function()
	local L = ME.Ledger
	local days = L:Days(30)
	local income, spent, bestDay, bestNet = 0, 0, nil, nil
	local bars = {}
	for _, d in ipairs(days) do
		income, spent = income + d.income, spent + d.spent
		local net = d.income - d.spent
		if (d.income > 0 or d.spent > 0) and (not bestNet or net > bestNet) then bestDay, bestNet = d, net end
		local cats = {}
		for name, c in pairs(d.cats) do cats[#cats + 1] = { name, (c.i or 0) - (c.o or 0) } end
		table.sort(cats, function(a, b) return math.abs(a[2]) > math.abs(b[2]) end)
		local tip = { d.ago == 0 and "Today" or (d.ago == 1 and "Yesterday" or d.key),
			{ "In", money(d.income), GOOD[1], GOOD[2], GOOD[3] }, { "Out", money(d.spent), BAD[1], BAD[2], BAD[3] }, { "Net", money(net) } }
		for i = 1, math.min(4, #cats) do tip[#tip + 1] = { "  " .. cats[i][1], money(cats[i][2]), 0.8, 0.8, 0.8 } end
		bars[#bars + 1] = { label = dayLabel(d.key), value = d.income, r = GOOD[1], g = GOOD[2], b = GOOD[3], low = d.spent > 0 and -d.spent or nil,
			dot = (d.income > 0 or d.spent > 0) and net or nil, tip = tip }
	end
	local net = income - spent
	local tiles = {
		{ "Net, 30 days", (net >= 0 and "+" or "") .. money(net), nil, unpack(net >= 0 and GOOD or BAD) },
		{ "In, 30 days", money(income), ("%s a day"):format(Charts.ShortMoney(income / 30)), unpack(GOOD) },
		{ "Out, 30 days", money(spent), ("%s a day"):format(Charts.ShortMoney(spent / 30)), unpack(BAD) },
		{ "Best day", bestDay and money(bestNet) or "-", bestDay and dayLabel(bestDay.key) or nil, unpack(GOLD) },
	}
	Charts.Bars(canvas, X0, 154, CW, 120, bars, { title = "Gold in and out each day (dot: net)", fmt = Charts.ShortMoney, labelEvery = 5 })
	-- Net worth.
	local mine, account, keys = L:WorthHistory()
	local total, gold, acc, xt = {}, {}, {}, {}
	local chars = 0
	for _ in pairs(ME.root.worth or {}) do chars = chars + 1 end
	for i, k in ipairs(keys) do
		local p = mine[k]
		if p then total[#total + 1] = { i, p[2] } gold[#gold + 1] = { i, p[1] } end
		if chars > 1 then acc[#acc + 1] = { i, account[k] or 0 } end
	end
	if #keys > 0 then xt = { 1, #keys } end
	local series = {}
	if #total > 0 then
		series[#series + 1] = { points = total, r = GOLD[1], g = GOLD[2], b = GOLD[3], label = "worth", dots = #total < 15 }
		series[#series + 1] = { points = gold, r = 1, g = 1, b = 1, label = "gold" }
	end
	if #acc > 0 then series[#series + 1] = { points = acc, r = VIOLET[1], g = VIOLET[2], b = VIOLET[3], label = "all characters" } end
	Charts.Line(canvas, X0, 316, HALF, 132, #total > 1 and series or {}, { title = "Net worth over time", fmt = Charts.ShortMoney, xmin = 1, xmax = math.max(2, #keys),
		xticks = xt, xfmt = function(i) return keys[i] and dayLabel(keys[i]) or "" end,
		empty = "One point a day: gold, bags and bank (open the bank now and then). Come back tomorrow.",
		tips = function(i, pt) local k = keys[pt[1]] local p = mine[k] or {} return { k or "?", { "Worth", money(p[2]) }, { "Gold", money(p[1]) }, chars > 1 and { "All characters", money(account[k]) } or nil } end })
	-- Categories.
	local list = L:Totals(30)
	local rows = {}
	table.sort(list, function(a, b) return math.max(a.income, a.spent) > math.max(b.income, b.spent) end)
	for _, e in ipairs(list) do
		if #rows >= 8 then break end
		if e.income > 0 then rows[#rows + 1] = { label = e.category, value = e.income, text = "+" .. Charts.ShortMoney(e.income), r = GOOD[1], g = GOOD[2], b = GOOD[3],
			tip = { e.category, { "In, 30 days", money(e.income) }, { "Out, 30 days", money(e.spent) } } } end
		if e.spent > 0 and #rows < 8 then rows[#rows + 1] = { label = e.category, value = e.spent, text = "-" .. Charts.ShortMoney(e.spent), r = BAD[1], g = BAD[2], b = BAD[3],
			tip = { e.category, { "In, 30 days", money(e.income) }, { "Out, 30 days", money(e.spent) } } } end
	end
	if #rows == 0 then canvas:Text(X0 + HALF + 20, 330, "No gold has changed hands yet.", 10) end
	Charts.HBars(canvas, X0 + HALF + 20, 316, HALF, 15, rows, { title = "Where it came from and went (30 days)", labelWidth = 110, textWidth = 50 })
	return tiles
end

---------------------------------------------------------------------------
-- XP
---------------------------------------------------------------------------
local KIND = { kill = { "Kills", 1, 0.45, 0.4 }, quest = { "Quests", 0.95, 0.78, 0.36 }, explore = { "Discovery", 0.55, 0.75, 1 },
	gather = { "Gathering", 0.42, 0.88, 0.58 }, other = { "Other", 0.6, 0.62, 0.68 } }

pages.xp = function()
	local F = ME.XPFeed
	local levels = F and F:Levels() or {}
	table.sort(levels, function(a, b) return a.level < b.level end)
	local lv = ME.Plain(UnitLevel("player")) or 1
	local cur = F and F:Level(lv)
	local xp, max = ME.Plain(UnitXP("player")) or 0, ME.Plain(UnitXPMax("player")) or 1
	local toGo = cur and cur.perHour and cur.perHour > 0 and (max - xp) / cur.perHour * 3600 or nil
	local tiles = {
		{ "XP an hour", cur and cur.perHour and Charts.Short(cur.perHour) or "-", ("level %d"):format(lv), unpack(VIOLET) },
		{ "This level so far", cur and hours(cur.seconds) or "-", ("%d%%"):format(max > 0 and xp / max * 100 or 0), unpack(BLUE) },
		{ "Time to level", toGo and hours(toGo) or "-", "at this pace", unpack(GOLD) },
		{ "Levels recorded", tostring(#levels), nil, unpack(GOOD) },
	}
	-- Time per level, coloured by pace against your median.
	local rates = {}
	for _, r in ipairs(levels) do if r.perHour then rates[#rates + 1] = r.perHour end end
	table.sort(rates)
	local median = rates[math.max(1, math.floor(#rates / 2 + 0.5))]
	local bars = {}
	local first = math.max(1, #levels - 29)
	for i = first, #levels do
		local r = levels[i]
		local c = (not median or not r.perHour) and { 0.6, 0.62, 0.68 } or (r.perHour >= median * 1.1 and GOOD or (r.perHour <= median * 0.9 and BAD or GOLD))
		bars[#bars + 1] = { label = tostring(r.level), value = r.seconds / 3600, r = c[1], g = c[2], b = c[3], a = r.finished and 0.9 or 0.5,
			tip = { ("Level %d%s"):format(r.level, r.finished and "" or " (so far)"), { "Time", hours(r.seconds) }, { "XP an hour", r.perHour and Charts.Short(r.perHour) or "-" },
				{ "Kills", tostring(r.kills) }, { "Quests", tostring(r.quests) }, { "Deaths", tostring(r.deaths) }, r.partial and "Only part of this level was seen." or nil } }
	end
	if #bars == 0 then empty(200, "Each level is recorded from now on: time, XP an hour, kills, quests and deaths.") end
	Charts.Bars(canvas, X0, 154, CW, 124, bars, { title = "Time each level took (green: faster than your usual pace)", fmt = function(v) return ("%.1fh"):format(v) end })
	-- XP an hour by level.
	local pts = {}
	for _, r in ipairs(levels) do if r.perHour then pts[#pts + 1] = { r.level, r.perHour } end end
	-- A label for every level when there are few, else about six.
	local ticks
	if pts[1] then
		ticks = {}
		local span = pts[#pts][1] - pts[1][1]
		local every = math.max(1, math.ceil(span / 6))
		for lv = pts[1][1], pts[#pts][1], every do ticks[#ticks + 1] = lv end
		if ticks[#ticks] ~= pts[#pts][1] then
			if pts[#pts][1] - ticks[#ticks] < every / 2 then ticks[#ticks] = nil end
			ticks[#ticks + 1] = pts[#pts][1]
		end
	end
	Charts.Line(canvas, X0, 324, HALF, 140, #pts > 0 and { { points = pts, r = VIOLET[1], g = VIOLET[2], b = VIOLET[3], dots = true, fill = true } } or {}, {
		title = "XP an hour by level", xmin = pts[1] and pts[1][1] or 1, xmax = pts[#pts] and math.max(pts[#pts][1], pts[1][1] + 1) or 2,
		xticks = ticks, empty = "Needs a level with a minute or more of play.",
		tips = function(i, pt) return { ("Level %d"):format(pt[1]), { "XP an hour", Charts.Short(pt[2]) } } end })
	-- Where XP comes from (everything kept: recent gains and older levels' totals).
	local by = { kill = 0, quest = 0, explore = 0, gather = 0, other = 0 }
	local entries = F and F:Entries() or {}
	for _, e in ipairs(entries) do local k = by[e.kind] and e.kind or "other" by[k] = by[k] + (e.amount or 0) end
	for _, t in pairs(F and F:Summary() or {}) do
		for k in pairs(by) do by[k] = by[k] + (t[k] or 0) end
	end
	local parts = {}
	for _, k in ipairs({ "kill", "quest", "explore", "gather", "other" }) do
		local d = KIND[k]
		if by[k] > 0 then parts[#parts + 1] = { d[1], by[k], d[2], d[3], d[4] } end
	end
	local y = 324
	if #parts > 0 then
		y = Charts.Stack(canvas, X0 + HALF + 20, y, HALF, 18, parts, { title = "Where your XP comes from" })
	else
		canvas:Text(X0 + HALF + 20, y - 16, "Where your XP comes from", 11, GOLD[1], GOLD[2], GOLD[3])
		canvas:Text(X0 + HALF + 20, y, "No XP gained yet.", 10)
		y = y + 20
	end
	-- XP in the last 12 hours, by hour.
	local now = ME.Plain(time()) or 0
	local buckets = {}
	for i = 1, 12 do buckets[i] = 0 end
	for _, e in ipairs(entries) do
		local age = e.when and math.floor((now - e.when) / 3600)
		if age and age >= 0 and age < 12 then buckets[12 - age] = buckets[12 - age] + (e.amount or 0) end
	end
	local hb = {}
	for i, v in ipairs(buckets) do
		hb[i] = { label = i == 12 and "now" or ((i - 12) .. "h"), value = v, r = VIOLET[1], g = VIOLET[2], b = VIOLET[3],
			tip = { i == 12 and "This hour" or ("%d hours ago"):format(12 - i), { "XP", Charts.Short(v) } } }
	end
	Charts.Bars(canvas, X0 + HALF + 20, y + 30, HALF, math.max(64, 464 - (y + 30)), hb, { title = "XP in the last 12 hours", labelEvery = 3 })
	return tiles
end

---------------------------------------------------------------------------
-- Loot
---------------------------------------------------------------------------
pages.loot = function()
	local L = ME.Loot
	local s = L.session
	local elapsed = L:Elapsed()
	local days = L:Days()
	local best, bestLabel = 0, nil
	for _, d in ipairs(days) do if d.v > best then best, bestLabel = d.v, d.label end end
	local tiles = {
		{ "This session", money(s.coin + s.items), clock(elapsed), unpack(GOLD) },
		{ "Per hour", elapsed < 120 and "warming up" or money(L:PerHour()), nil, unpack(BLUE) },
		{ "Best day", best > 0 and money(best) or "-", bestLabel, unpack(GOOD) },
		{ "Days farmed", tostring(#days), "kept 60 days", unpack(VIOLET) },
	}
	-- The last hour, minute by minute.
	local now = ME.Plain(time()) or 0
	local per = {}
	for i = 1, 60 do per[i] = 0 end
	for _, e in ipairs(s.events or {}) do
		local age = math.floor((now - e[1]) / 60)
		if age >= 0 and age < 60 then per[60 - age] = per[60 - age] + e[2] end
	end
	local bars, run = {}, 0
	for i, v in ipairs(per) do
		run = run + v
		bars[i] = { label = i == 60 and "now" or ((i - 60) .. "m"), value = v, r = i == 60 and 1 or GOLD[1], g = i == 60 and 0.9 or GOLD[2], b = i == 60 and 0.55 or GOLD[3],
			tip = { i == 60 and "This minute" or ("%d minutes ago"):format(60 - i), { "Looted", money(v) }, { "Running total (hour)", money(run) } } }
	end
	local avg = elapsed >= 120 and L:PerHour() / 60 or nil
	Charts.Bars(canvas, X0, 154, CW, 110, bars, { title = "The last hour, minute by minute", fmt = Charts.ShortMoney, labelEvery = 10, average = avg,
		averageLabel = avg and ("session average " .. Charts.ShortMoney(avg) .. "/min") or nil })
	-- Loot value a day.
	local db = {}
	for i = math.min(30, #days), 1, -1 do
		local d = days[i]
		db[#db + 1] = { label = d.label == "Today" and "today" or dayLabel(d.label), value = d.v, r = BLUE[1], g = BLUE[2], b = BLUE[3],
			tip = { d.label, { "Looted", money(d.v) }, { "Kills", tostring(d.k or 0) }, (d.s or 0) > 0 and { "Time", hours(d.s) } or nil,
				(d.s or 0) >= 600 and { "Per hour", money(d.v / d.s * 3600) } or nil } }
	end
	if #db == 0 then canvas:Text(X0, 330, "No loot recorded yet.", 10) end
	Charts.Bars(canvas, X0, 316, HALF, 140, db, { title = "Loot value a day", fmt = Charts.ShortMoney, labelEvery = math.max(1, math.ceil(#db / 6)) })
	-- Value by source.
	local rows = {}
	local gross = 0
	for _, v in pairs(s.bySource or {}) do gross = gross + v end
	for k, v in pairs(s.bySource or {}) do
		if v > 0 then rows[#rows + 1] = { label = k, value = v, text = ("%s  |cff888888%d%%|r"):format(Charts.ShortMoney(v), v / gross * 100 + 0.5), tip = { k, { "This session", money(v) } } } end
	end
	table.sort(rows, function(a, b) return a.value > b.value end)
	if #rows == 0 then canvas:Text(X0 + HALF + 20, 330, "Nothing looted this session.", 10) end
	Charts.HBars(canvas, X0 + HALF + 20, 316, HALF, 16, rows, { title = "Where the value came from (session)", labelWidth = 110, textWidth = 70 })
	return tiles
end

---------------------------------------------------------------------------
-- Mobs
---------------------------------------------------------------------------
pages.mobs = function()
	local F = ME.Farm
	local byGold = F:Ranking(nil, 3, "gold")
	local byXP = F:Ranking(nil, 3, "xp")
	local kills = 0
	for _, m in ipairs(byGold) do kills = kills + m.kills end
	local function mobTip(m)
		return { m.name, { "Kills", tostring(m.kills) }, { "Per kill", money(m.perKill) }, { "Gold an hour of fighting", m.perHour and money(m.perHour) or "-" },
			{ "XP an hour", m.xpPerHour and Charts.Short(m.xpPerHour) or "-" }, { "Time per kill", m.secPerKill and ("%.0f s"):format(m.secPerKill) or "-" }, m.zone and ("Zone: " .. m.zone) or nil }
	end
	local tiles = {
		{ "Mobs tracked", tostring(#byGold), "3+ kills", unpack(BLUE) },
		{ "Best for gold", byGold[1] and byGold[1].perHour and money(byGold[1].perHour) .. "/h" or "-", byGold[1] and byGold[1].name, unpack(GOLD) },
		{ "Best for XP", byXP[1] and byXP[1].xpPerHour and Charts.Short(byXP[1].xpPerHour) .. "/h" or "-", byXP[1] and byXP[1].name, unpack(VIOLET) },
		{ "Kills counted", tostring(kills), nil, unpack(GOOD) },
	}
	if #byGold == 0 then
		empty(220, "Kill a few mobs (3 or more of a kind) and they are ranked here.")
		return tiles
	end
	local function rows(list, key, fmt, c)
		local out = {}
		for i = 1, math.min(9, #list) do
			local m = list[i]
			if m[key] then out[#out + 1] = { label = m.name, value = m[key], text = fmt(m[key]), r = c[1], g = c[2], b = c[3], tip = mobTip(m) } end
		end
		return out
	end
	Charts.HBars(canvas, X0, 154, HALF, 15, rows(byGold, "perHour", function(v) return Charts.ShortMoney(v) .. "/h" end, GOLD), { title = "Gold an hour of fighting", labelWidth = 120, textWidth = 60 })
	Charts.HBars(canvas, X0 + HALF + 20, 154, HALF, 15, rows(byXP, "xpPerHour", function(v) return Charts.Short(v) .. "/h" end, VIOLET), { title = "XP an hour of fighting", labelWidth = 120, textWidth = 60 })
	local pts = {}
	for _, m in ipairs(byGold) do
		if m.perHour and m.xpPerHour then pts[#pts + 1] = { m.xpPerHour, m.perHour, GOLD[1], GOLD[2], GOLD[3], tip = mobTip(m) } end
	end
	Charts.Scatter(canvas, X0, 324, CW, 150, pts, { title = "Gold against XP (each mob; top right is best at both)", fmt = Charts.ShortMoney,
		xlabel = "XP an hour", ylabel = "gold an hour", xticks = {}, empty = "Needs mobs with both XP and gold recorded." })
	return tiles
end

---------------------------------------------------------------------------
-- Dungeons
---------------------------------------------------------------------------
pages.dungeons = function()
	local runs = ME.Dungeon:Runs() or {}
	local by, order = {}, {}
	local secs, bestGph = 0, 0
	for _, r in ipairs(runs) do
		local d = by[r.name]
		if not d then d = { name = r.name, n = 0, secs = 0, best = nil, value = 0 } by[r.name] = d order[#order + 1] = d end
		d.n, d.secs, d.value = d.n + 1, d.secs + r.dur, d.value + (r.mine or 0)
		d.best = math.min(d.best or r.dur, r.dur)
		secs = secs + r.dur
		if r.dur >= 300 then bestGph = math.max(bestGph, (r.mine or 0) / r.dur * 3600) end
	end
	local tiles = {
		{ "Runs", tostring(#runs), ("%d dungeons"):format(#order), unpack(BLUE) },
		{ "Time inside", hours(secs), nil, unpack(VIOLET) },
		{ "Average run", #runs > 0 and clock(secs / #runs) or "-", nil, unpack(GOLD) },
		{ "Best gold an hour", bestGph > 0 and money(bestGph) or "-", nil, unpack(GOOD) },
	}
	if #runs == 0 then
		empty(220, "Finished dungeon runs show here: time, value and how each run compares.")
		return tiles
	end
	table.sort(order, function(a, b) return a.n > b.n end)
	local rows = {}
	for i = 1, math.min(9, #order) do
		local d = order[i]
		local avg = d.secs / d.n
		rows[#rows + 1] = { label = d.name, value = avg, mark = d.best, text = ("%s  |cff888888best %s, %dx|r"):format(clock(avg), clock(d.best), d.n), r = BLUE[1], g = BLUE[2], b = BLUE[3],
			tip = { d.name, { "Runs", tostring(d.n) }, { "Average", clock(avg) }, { "Best", clock(d.best) }, { "Value a run (yours)", money(d.value / d.n) } } }
	end
	local below = Charts.HBars(canvas, X0, 154, CW, 16, rows, { title = "Time per dungeon (bar: average, line: best)", labelWidth = 160, textWidth = 150 })
	local ly = math.max(below + 44, 250)
	local pts, list = {}, {}
	for i = math.min(30, #runs), 1, -1 do list[#list + 1] = runs[i] end
	for i, r in ipairs(list) do pts[#pts + 1] = { i, (r.mine or 0) / math.max(60, r.dur) * 3600 } end
	Charts.Line(canvas, X0, ly, CW, math.max(120, 470 - ly), { { points = pts, r = GOLD[1], g = GOLD[2], b = GOLD[3], dots = true, fill = true } }, {
		title = "Gold an hour, run by run (oldest to newest)", fmt = Charts.ShortMoney, xmin = 1, xmax = math.max(2, #pts),
		tips = function(i, pt) local r = list[i] return { r.name, { "Time", clock(r.dur) }, { "Yours", money(r.mine) }, { "Party", money(r.party) },
			{ "Gold an hour", money(pt[2]) }, { "XP", tostring(r.xp or 0) }, { "Deaths", tostring(r.deaths or 0) } } end })
	return tiles
end

---------------------------------------------------------------------------
-- Gathering
---------------------------------------------------------------------------
pages.gathering = function()
	local h = ME.Routes and ME.Routes.History and ME.Routes.History() or {}
	local total, best = 0, 0
	local series = { herb = {}, ore = {}, both = {} }
	for i, r in ipairs(h) do
		total = total + (r.gold or 0)
		local gph = (r.min or 0) >= 3 and (r.gold or 0) / r.min * 60 or nil
		if gph and not r.skill then
			best = math.max(best, gph)
			local k = series[r.kind or "herb"] and (r.kind or "herb") or "herb"
			local list = series[k]
			list[#list + 1] = { i, gph }
		end
	end
	local counts = {}
	if ME.Herbs and ME.Herbs.Counts then for id, c in pairs(ME.Herbs.Counts()) do counts[id] = (counts[id] or 0) + c end end
	if ME.Mining and ME.Mining.Counts then for id, c in pairs(ME.Mining.Counts()) do counts[id] = (counts[id] or 0) + c end end
	local rows, worth = {}, 0
	for id, c in pairs(counts) do
		local each = Value:BestByID(id)
		worth = worth + each * c
		local info = Value:Info(id)
		rows[#rows + 1] = { label = info and info.name or ("item " .. id), value = c, icon = info and info.icon, text = ("%d  |cff888888%s|r"):format(c, Charts.ShortMoney(each * c)),
			r = GOOD[1], g = GOOD[2], b = GOOD[3], tip = { info and info.name or ("item " .. id), { "Gathered", tostring(c) }, { "Worth now", money(each * c) } } }
	end
	table.sort(rows, function(a, b) return a.value > b.value end)
	for i = #rows, 10, -1 do rows[i] = nil end
	local tiles = {
		{ "Route runs", tostring(#h), "kept 50", unpack(BLUE) },
		{ "Gold from runs", money(total), nil, unpack(GOLD) },
		{ "Best gold an hour", best > 0 and money(best) or "-", nil, unpack(GOOD) },
		{ "Gathered, worth now", money(worth), nil, unpack(VIOLET) },
	}
	local lines = {}
	local colors = { herb = GOOD, ore = { 0.85, 0.72, 0.45 }, both = BLUE }
	local names = { herb = "herbs", ore = "ore", both = "herbs + ore" }
	for _, k in ipairs({ "herb", "ore", "both" }) do
		if #series[k] > 0 then lines[#lines + 1] = { points = series[k], r = colors[k][1], g = colors[k][2], b = colors[k][3], dots = true, label = names[k] } end
	end
	Charts.Line(canvas, X0, 154, CW, 84, lines, { title = "Gold an hour, route run by route run", fmt = Charts.ShortMoney, xmin = 1, xmax = math.max(2, #h),
		empty = "Follow a gathering route (/mage routes) and each run shows here.",
		tips = function(i, pt) local r = h[pt[1]] or {} return { "Run " .. pt[1], { "Minutes", tostring(r.min or 0) }, { "Picks", tostring(r.herbs or 0) },
			{ "Gold", money(r.gold) }, { "Gold an hour", money(pt[2]) }, r.est and { "Expected", money(r.est) } or nil } end })
	Stats.HoursChart(X0, 284, CW, 66)
	if #rows == 0 then canvas:Text(X0, 406, "Nothing gathered yet on this character.", 10) end
	Charts.HBars(canvas, X0, 400, CW, 15, rows, { title = "What you have gathered (this character)", labelWidth = 170, textWidth = 90 })
	return tiles
end

-- Picks a loop by hour of the day (FarmHours.lua), for the zone you farm.
function Stats.HoursChart(x, y, w, h)
	local FH = ME.FarmHours
	local map, kind = FH and FH:Pick()
	local z = map and FH:Zone(map, kind)
	local per = FH and FH.Per(kind) or "picks"
	local data = {}
	for hr = 0, 23 do
		local s = z and z.hours[hr]
		local r = s and FH.Rate(s)
		local ok = FH and FH.Reliable(s)
		local inBest = z and z.best and (hr - z.best.from) % 24 < (z.best.to - z.best.from) % 24
		local c = inBest and GOOD or BLUE
		data[#data + 1] = { label = FH and FH.HourShort(hr) or tostring(hr), value = r or 0, r = c[1], g = c[2], b = c[3], a = ok and 0.9 or 0.3,
			tip = s and r and { FH.HourName(hr) .. (inBest and " (your best)" or ""),
				{ per:gsub("^%l", string.upper) .. " a loop", ("%.1f"):format(r) },
				{ "Gold an hour", money(math.floor((s.g or 0) / math.max(60, s.sec or 0) * 3600)) },
				{ "Picks an hour", ("%.0f"):format((s.f or 0) / math.max(60, s.sec or 0) * 3600) },
				{ "Farmed", ("%d min, %.1f loops"):format((s.sec or 0) / 60 + 0.5, s.l or 0) },
				not ok and { "Note", "little farmed at this hour yet" } or nil } or nil }
	end
	local title = z and ("%s a loop by hour of day: %s%s"):format(per:gsub("^%l", string.upper), FH.ZoneName(map),
		z.best and (", best " .. FH.Span(z.best.from, z.best.to)) or "") or "Picks a loop by hour of day"
	if not z then
		canvas:Text(x, y - 16, title, 11, GOLD[1], GOLD[2], GOLD[3])
		canvas:Text(x, y + 4, "Follow a herb or ore route and each hour you farm is filed by the hour of the day (your clock).", 10, 0.7, 0.7, 0.7)
		return
	end
	Charts.Bars(canvas, x, y, w, h, data, { title = title, labelEvery = 3, maxBar = 18, fmt = function(v) return v == math.floor(v) and ("%d"):format(v) or ("%.1f"):format(v) end,
		average = z.avg, averageLabel = z.avg and ("usual %.1f"):format(z.avg) or nil })
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
function Stats:Refresh()
	if not win or not win:IsShown() then return end
	canvas:Reset()
	for i, p in ipairs(PAGES) do win.tabs[i]:SetSelected(p == Stats.page) end
	local ok, tiles = pcall(pages[Stats.page])
	if not ok then
		ME.Call("stats page", function() error(tiles, 0) end)
		tiles = nil
	end
	for i, t in ipairs(win.tiles) do
		local d = tiles and tiles[i]
		if d then
			t.label:SetText((d[1] or ""):upper())
			t:Set(d[2], d[3], d[4], d[5], d[6])
			t:Show()
		else
			t:Hide()
		end
	end
	win.w.subtitle:SetText("Hover any bar, dot or point for the numbers behind it")
end

function Stats:Show(page)
	if not win then
		win = CreateFrame("Frame", "MageEverythingStats", UIParent)
		win:SetSize(W, H)
		win:SetFrameStrata("HIGH")
		win:SetClampedToScreen(true)
		ME:MakeMovable(win, "stats", "Stats", "CENTER", 0, 20)
		if UISpecialFrames then table.insert(UISpecialFrames, "MageEverythingStats") end
		win.w = FX.Window(win, { title = "Stats", subtitle = true, icon = "Interface\\Icons\\INV_Misc_Spyglass_03", header = 40, accent = { 0.55, 0.75, 1 } })
		canvas = Charts.Canvas(win)
		canvas.frame:SetAllPoints()
		win.tabs = {}
		local tw = math.floor((CW - (#PAGES - 1) * 4) / #PAGES)
		for i, p in ipairs(PAGES) do
			local b = FX.Button(win, LABELS[p], tw, 24, { tab = true, icon = ICONS[p] })
			b:SetPoint("TOPLEFT", X0 + (i - 1) * (tw + 4), -46)
			b:SetScript("OnClick", function() Stats.page = p Stats:Refresh() end)
			win.tabs[i] = b
		end
		win.tiles = {}
		local tlw = math.floor((CW - 3 * 8) / 4)
		for i = 1, 4 do
			local t = FX.Tile(win, tlw, 46, "")
			t:SetPoint("TOPLEFT", X0 + (i - 1) * (tlw + 8), -78)
			win.tiles[i] = t
		end
		win:HookScript("OnShow", function() Stats:Refresh() end)
		win:Hide()
	end
	if page and pages[page] then Stats.page = page end
	if win:IsShown() then self:Refresh() FX.Front(win) else win:Show() end
end

function Stats:Toggle(page)
	if win and win:IsShown() and (not page or page == Stats.page) then win:Hide() else self:Show(page) end
end

function Stats:Shown() return win ~= nil and win:IsShown() end

function Stats:OnLogin()
	ME:Listen("LOOTED_ITEM", function() if Stats:Shown() and Stats.page == "loot" then Stats:Refresh() end end)
	ME:Listen("LEDGER_UPDATED", function() if Stats:Shown() and Stats.page == "gold" then Stats:Refresh() end end)
end
