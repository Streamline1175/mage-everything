-- ClassEverything: live performance monitor (/ce perf).
--
-- A small panel, off by default, that shows while it is open:
--   * frame rate, frame time and how much of it is add-on code,
--   * a 30 second graph of the slowest frame in each half second (freezes
--     stand out in red) and of total add-on memory (garbage collection
--     shows as a saw tooth),
--   * the busiest add-ons from the game's own add-on profiler
--     (C_AddOnProfiler: always on, so reading it costs nothing), with how
--     often each one took over 50 / 100 ms in a single frame,
--   * this add-on's own slowest parts and the last game freeze, from the
--     timings in Core.lua.
--
-- It updates twice a second and only while open, and reuses everything
-- it draws. Per-add-on memory is measured only on a click: the game has to
-- walk every add-on's memory to answer, which is itself a short hitch.
-- The busiest add-ons by peak time are also written to the session log at
-- logout, so a log says who froze the game even if the panel was closed.
local ME = ClassEverything
local PM = ME:NewModule("PerfMonitor")
local FX = ME.FX

local function G(name) return rawget(_G, name) end

local W, PAD = 330, 12
local BARS, BAR_W = 60, 4          -- 60 half-second buckets = 30 seconds
local ADDON_ROWS, OWN_ROWS = 5, 3
local STEP = 0.5

-- The profiler's metrics (the game's enum when it has one).
local METRIC_FALLBACK = { SessionAverageTime = 0, RecentAverageTime = 1, EncounterAverageTime = 2, LastTime = 3, PeakTime = 4,
	CountTimeOver1Ms = 5, CountTimeOver5Ms = 6, CountTimeOver10Ms = 7, CountTimeOver50Ms = 8, CountTimeOver100Ms = 9,
	CountTimeOver500Ms = 10, CountTimeOver1000Ms = 11 }
local function metric(name)
	local e = G("Enum") and Enum.AddOnProfilerMetric
	local v = type(e) == "table" and e[name]
	if v == nil then v = METRIC_FALLBACK[name] end
	return v
end

local function profiler()
	local P = G("C_AddOnProfiler")
	if type(P) ~= "table" or type(P.GetAddOnMetric) ~= "function" then return nil end
	if type(P.IsEnabled) == "function" then
		local ok, on = pcall(P.IsEnabled)
		if ok and on == false then return nil end
	end
	return P
end
PM.Profiler = profiler

local function num(v)
	if type(v) ~= "number" or ME.issecret(v) then return nil end
	return v
end

local function addonMetric(P, name, m)
	local ok, v = pcall(P.GetAddOnMetric, name, m)
	v = ok and num(v) or nil
	if name ~= "ClassEverything" then return v end
	-- This add-on is several folders to the game: shown as one.
	for part in pairs(ME.PARTS) do
		if ME:HasPart(part) then
			local got, x = pcall(P.GetAddOnMetric, name .. "_" .. part, m)
			x = got and num(x) or nil
			if x then v = m == metric("PeakTime") and math.max(v or 0, x) or (v or 0) + x end
		end
	end
	return v
end

---------------------------------------------------------------------------
-- Loaded add-ons
---------------------------------------------------------------------------
local names = {} -- loaded add-on folder names, rebuilt on open and when one loads
local function addonAPI(fn)
	local C = G("C_AddOns")
	return (type(C) == "table" and C[fn]) or G(fn)
end
local function rebuildNames()
	for i = #names, 1, -1 do names[i] = nil end
	local count, info, loaded = addonAPI("GetNumAddOns"), addonAPI("GetAddOnInfo"), addonAPI("IsAddOnLoaded")
	if not (count and info and loaded) then return end
	local n = ME.Try(count) or 0
	for i = 1, n do
		local name = ME.Try(info, i)
		if type(name) == "string" and not name:find("^ClassEverything_") and ME.Try(loaded, name) then names[#names + 1] = name end
	end
end
PM.Names = names

---------------------------------------------------------------------------
-- Samples (only while the panel is open)
---------------------------------------------------------------------------
local frameMs, memMB = {}, {} -- ring buffers, BARS long
local head = 0                 -- index of the newest sample
for i = 1, BARS do frameMs[i], memMB[i] = 0, 0 end
local bucketMax, bucketAt = 0, 0
local lastMem, lastMemAt

local function luaMemoryKB()
	local cg = G("collectgarbage")
	if not cg then return nil end
	local ok, kb = pcall(cg, "count")
	return ok and num(kb) or nil
end

---------------------------------------------------------------------------
-- The panel
---------------------------------------------------------------------------
local frame
local rows, own = {}, {}
PM.rows, PM.own = rows, own -- for the simulator

local function text(parent, size, r, g, b, justify)
	local t = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(t, size or 11)
	t:SetTextColor(r or 0.9, g or 0.9, b or 0.9)
	t:SetJustifyH(justify or "LEFT")
	t:SetWordWrap(false)
	return t
end

local function heading(parent, label, y)
	local h = text(parent, 11, 1, 0.82, 0.3)
	h:SetPoint("TOPLEFT", PAD, y)
	h:SetText(label)
	return h
end

local function graph(parent, y, height)
	local g = CreateFrame("Frame", nil, parent)
	g:SetPoint("TOPLEFT", PAD, y)
	g:SetSize(BARS * (BAR_W + 1), height)
	g.bg = g:CreateTexture(nil, "BACKGROUND")
	g.bg:SetAllPoints()
	g.bg:SetColorTexture(0, 0, 0, 0.35)
	g.bars = {}
	for i = 1, BARS do
		local t = g:CreateTexture(nil, "ARTWORK")
		t:SetPoint("BOTTOMLEFT", (i - 1) * (BAR_W + 1), 0)
		t:SetSize(BAR_W, 1)
		t:SetColorTexture(0.4, 0.8, 1, 0.8)
		g.bars[i] = t
	end
	return g
end

local function tooltip(widget, title, body)
	widget:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(title)
		GameTooltip:AddLine(body, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function build()
	frame = CreateFrame("Frame", "ClassEverythingPerf", UIParent)
	frame:SetSize(W, 480)
	frame:SetFrameStrata("HIGH")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	ME:MakeMovable(frame, "perf", "Performance", "TOPRIGHT", -260, -180)
	if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingPerf") end
	frame.w = FX.Window(frame, { title = "Performance", subtitle = "Live, twice a second while open",
		icon = "Interface\\Icons\\INV_Misc_PocketWatch_01", header = 40 })

	local y = -50
	frame.fps = text(frame, 12, 1, 1, 1)
	frame.fps:SetPoint("TOPLEFT", PAD, y)
	frame.fps:SetPoint("RIGHT", -PAD, 0)
	y = y - 18
	frame.frameGraph = graph(frame, y, 40)
	tooltip(frame.frameGraph, "Slowest frame, every half second",
		"The last 30 seconds. Tall bars are frames that took long to draw: orange over 50 ms, red over 150 ms (a freeze you can feel). The scale tops out at 200 ms.")
	y = y - 44
	frame.memText = text(frame, 10, 0.75, 0.75, 0.8)
	frame.memText:SetPoint("TOPLEFT", PAD, y)
	frame.memText:SetPoint("RIGHT", -PAD, 0)
	y = y - 14
	frame.memGraph = graph(frame, y, 22)
	tooltip(frame.memGraph, "Add-on memory",
		"All add-ons together, last 30 seconds. A climb followed by a drop is the game collecting garbage; a steep climb means some add-on makes a lot of it.")
	y = y - 32

	frame.addonHead = heading(frame, "Busiest add-ons", y)
	frame.colHead = text(frame, 9, 0.6, 0.6, 0.65, "RIGHT")
	frame.colHead:SetPoint("TOPRIGHT", -PAD, y - 1)
	frame.colHead:SetText("now     peak   >50ms  >100ms")
	y = y - 16
	for i = 1, ADDON_ROWS do
		local r = {}
		r.name = text(frame, 11)
		r.name:SetPoint("TOPLEFT", PAD, y)
		r.name:SetWidth(130)
		r.vals = text(frame, 11, 0.9, 0.9, 0.9, "RIGHT")
		r.vals:SetPoint("TOPRIGHT", -PAD, y)
		r.vals:SetWidth(W - 2 * PAD - 130)
		rows[i] = r
		y = y - 15
	end
	frame.noProfiler = text(frame, 10, 0.75, 0.75, 0.8)
	frame.noProfiler:SetPoint("TOPLEFT", rows[1].name, "TOPLEFT")
	frame.noProfiler:SetPoint("RIGHT", -PAD, 0)
	frame.noProfiler:SetWordWrap(true)
	frame.noProfiler:SetText("The game's add-on profiler is not available on this client, so other add-ons cannot be timed. Frame rate, freezes, memory and this add-on's own timings still work.")
	frame.noProfiler:Hide()
	y = y - 8

	frame.ownHead = heading(frame, "Class Everything", y)
	y = y - 16
	frame.ownTotal = text(frame, 11)
	frame.ownTotal:SetPoint("TOPLEFT", PAD, y)
	frame.ownTotal:SetPoint("RIGHT", -PAD, 0)
	y = y - 15
	for i = 1, OWN_ROWS do
		local r = {}
		r.name = text(frame, 10, 0.85, 0.85, 0.85)
		r.name:SetPoint("TOPLEFT", PAD + 8, y)
		r.name:SetWidth(172)
		r.vals = text(frame, 10, 0.85, 0.85, 0.85, "RIGHT")
		r.vals:SetPoint("TOPRIGHT", -PAD, y)
		r.vals:SetWidth(W - 2 * PAD - 180)
		own[i] = r
		y = y - 14
	end
	frame.freeze = text(frame, 10, 0.75, 0.75, 0.8)
	frame.freeze:SetPoint("TOPLEFT", PAD, y - 2)
	frame.freeze:SetPoint("RIGHT", -PAD, 0)
	frame.freeze:SetWordWrap(true)
	y = y - 30

	frame.memResult = text(frame, 10, 0.8, 0.8, 0.85)
	frame.memResult:SetPoint("TOPLEFT", frame.freeze, "BOTTOMLEFT", 0, -6)
	frame.memResult:SetPoint("RIGHT", -PAD, 0)
	frame.memResult:SetWordWrap(true)
	frame.memResult:SetText("|cff888888Per add-on memory: press Measure memory.|r")

	frame.measure = FX.Button(frame, "Measure memory", 120, 20)
	frame.measure:SetPoint("BOTTOMLEFT", PAD, 10)
	frame.measure:SetScript("OnClick", function() PM:MeasureMemory() end)
	tooltip(frame.measure, "Measure memory per add-on",
		"Asks the game how much memory each add-on holds. The game walks through every add-on's memory to answer, so the game pauses for a moment (shown after the result). Only done when you press this.")
	frame.reset = FX.Button(frame, "Reset", 60, 20)
	frame.reset:SetPoint("LEFT", frame.measure, "RIGHT", 6, 0)
	frame.reset:SetScript("OnClick", function()
		ME.PerfReset()
		PM:Update()
	end)
	tooltip(frame.reset, "Reset", "Clears this add-on's timings and freeze counts (the game's profiler keeps its own).")
	frame.copy = FX.Button(frame, "Copy report", 96, 20)
	frame.copy:SetPoint("LEFT", frame.reset, "RIGHT", 6, 0)
	frame.copy:SetScript("OnClick", function() PM:ShowReport() end)
	tooltip(frame.copy, "Copy report",
		"Opens the full performance report in a copy window (Ctrl+A, Ctrl+C) to paste anywhere: every add-on's times, the last 30 freezes, this add-on's parts and how big each part of its saved data is. It measures memory too, which pauses the game for a moment. A report is also saved at every logout.")

	local acc = 0
	frame:SetScript("OnUpdate", function(_, elapsed)
		-- The slowest frame in each half second, so a freeze is never averaged away.
		local ms = (elapsed or 0) * 1000
		if ms > bucketMax then bucketMax = ms end
		acc = acc + (elapsed or 0)
		if acc < STEP then return end
		acc = 0
		ME.Call("performance panel", PM.Sample, PM)
	end)
	frame:SetScript("OnShow", function() rebuildNames() end)
	frame:Hide()
end

---------------------------------------------------------------------------
-- Updating (allocation-free: values go straight to SetFormattedText)
---------------------------------------------------------------------------
local picked, pickGen = {}, 0
-- Index into names of the add-on with the highest value of metric m not
-- picked yet this round, and that value.
local function nextTop(P, m)
	local best, bestV = nil, -1
	for i = 1, #names do
		if picked[i] ~= pickGen then
			local v = addonMetric(P, names[i], m)
			if v and v > bestV then best, bestV = i, v end
		end
	end
	if best then picked[best] = pickGen end
	return best, bestV
end

local ownPicked = {}
local function nextOwn()
	local bestLabel, bestP
	for label, p in pairs(ME.perf.places) do
		if not ownPicked[label] and type(p) == "table" and p.max and (not bestP or p.max > bestP.max) then bestLabel, bestP = label, p end
	end
	if bestLabel then ownPicked[bestLabel] = true end
	return bestLabel, bestP
end

local function barColor(t, ms)
	if ms >= 150 then t:SetColorTexture(1, 0.25, 0.2, 0.95)
	elseif ms >= 50 then t:SetColorTexture(1, 0.65, 0.2, 0.9)
	else t:SetColorTexture(0.4, 0.8, 1, 0.75) end
end

function PM:Sample()
	head = head % BARS + 1
	frameMs[head] = bucketMax
	bucketMax = 0
	local kb = luaMemoryKB()
	memMB[head] = kb and kb / 1024 or 0
	local t = GetTime()
	if kb and lastMem and t > lastMemAt then PM.memRate = (memMB[head] - lastMem) / (t - lastMemAt) end
	lastMem, lastMemAt = kb and memMB[head], t
	self:Update()
end

function PM:Update()
	if not (frame and frame:IsShown()) then return end
	local P = profiler()
	-- Frame rate and the share that is add-on code.
	local fps = num(ME.Try(G("GetFramerate"))) or 0
	local frameTime = fps > 0 and 1000 / fps or 0
	local overall = P and num(ME.Try(P.GetOverallMetric, metric("RecentAverageTime")))
	local app = P and num(ME.Try(P.GetApplicationMetric, metric("RecentAverageTime")))
	if app and app > 0 then frameTime = app end
	if overall then
		frame.fps:SetFormattedText("%d fps   frame %.1f ms   add-ons %.2f ms (%d%%)", fps + 0.5, frameTime, overall,
			frameTime > 0 and overall / frameTime * 100 + 0.5 or 0)
	else
		frame.fps:SetFormattedText("%d fps   frame %.1f ms", fps + 0.5, frameTime)
	end

	-- Graphs, oldest on the left.
	local fbars, mbars = frame.frameGraph.bars, frame.memGraph.bars
	local lo, hi = math.huge, 0
	for i = 1, BARS do
		local v = memMB[i]
		if v > 0 then
			if v < lo then lo = v end
			if v > hi then hi = v end
		end
	end
	if hi - lo < 1 then lo = hi - 1 end
	for k = 1, BARS do
		local i = (head + k - 1) % BARS + 1
		local ms = frameMs[i]
		local fb = fbars[k]
		fb:SetHeight(math.max(1, math.min(40, ms / 200 * 40)))
		barColor(fb, ms)
		local mv = memMB[i]
		mbars[k]:SetHeight(mv > 0 and math.max(1, (mv - lo) / (hi - lo) * 22) or 1)
	end
	local nowMB = head > 0 and memMB[head] or 0
	local t = GetTime()
	if nowMB > 0 then
		frame.memText:SetFormattedText("Add-on memory %.1f MB   (%+.2f MB/s)", nowMB, PM.memRate or 0)
	elseif head > 0 then
		frame.memText:SetText("Add-on memory: not readable on this client")
	else
		frame.memText:SetText("Add-on memory: measuring...")
	end

	-- Busiest add-ons right now.
	local recent, peak = metric("RecentAverageTime"), metric("PeakTime")
	frame.noProfiler:SetShown(P == nil)
	frame.colHead:SetShown(P ~= nil)
	pickGen = pickGen + 1
	for i = 1, ADDON_ROWS do
		local r = rows[i]
		local idx, v
		if P then idx, v = nextTop(P, recent) end
		if idx then
			local name = names[idx]
			r.name:SetText(name)
			if name == "ClassEverything" then r.name:SetTextColor(0.41, 0.8, 0.94) else r.name:SetTextColor(0.9, 0.9, 0.9) end
			r.vals:SetFormattedText("%.2f   %6.1f   %5d   %5d", v, addonMetric(P, name, peak) or 0,
				PM.SinceLogin(P, name, "CountTimeOver50Ms"), PM.SinceLogin(P, name, "CountTimeOver100Ms"))
			r.name:Show(); r.vals:Show()
		else
			r.name:Hide(); r.vals:Hide()
		end
	end

	-- This add-on.
	local perf = ME.perf
	local mine = P and addonMetric(P, "ClassEverything", recent)
	if mine then
		frame.ownTotal:SetFormattedText("now %.2f ms   peak %.1f ms   >50ms %d   >100ms %d", mine,
			addonMetric(P, "ClassEverything", peak) or 0, PM.SinceLogin(P, "ClassEverything", "CountTimeOver50Ms"),
			PM.SinceLogin(P, "ClassEverything", "CountTimeOver100Ms"))
	else
		frame.ownTotal:SetFormattedText("%.2f ms a second   calls over %d ms: %d", perf.used / math.max(1, t - (perf.since or 0)),
			perf.SPIKE_MS, perf.spikes)
	end
	for k in pairs(ownPicked) do ownPicked[k] = nil end
	for i = 1, OWN_ROWS do
		local r = own[i]
		local label, p = nextOwn()
		if label then
			r.name:SetText(#label > 26 and label:sub(1, 25) .. "..." or label)
			r.vals:SetFormattedText("worst %.0f ms, %d runs", p.max, p.n)
			if p.max >= perf.SPIKE_MS then r.vals:SetTextColor(1, 0.45, 0.35) else r.vals:SetTextColor(0.85, 0.85, 0.85) end
			r.name:Show(); r.vals:Show()
		else
			r.name:Hide(); r.vals:Hide()
		end
	end
	local lf = perf.lastFreeze
	if lf and lf.ms then
		frame.freeze:SetFormattedText("Freezes over %d ms: %d, %d of them mostly this add-on. Last: %d ms, %ds ago; this add-on ran %d ms of it%s%s%s",
			perf.HITCH_MS, perf.hitches, perf.oursHitches, lf.ms, t - lf.at, lf.ours, lf.label and ", most in " or "", lf.label or "",
			lf.label and (" (%d ms)"):format(lf.labelMs or 0) or "")
	else
		frame.freeze:SetFormattedText("Freezes over %d ms: none so far.", perf.HITCH_MS)
	end
end

---------------------------------------------------------------------------
-- Memory per add-on (on a click only)
---------------------------------------------------------------------------
function PM:MeasureMemory()
	local update, get = addonAPI("UpdateAddOnMemoryUsage"), addonAPI("GetAddOnMemoryUsage")
	if not (update and get) then
		if frame then frame.memResult:SetText("Per add-on memory is not available on this client.") end
		return nil
	end
	if #names == 0 then rebuildNames() end
	local clock = G("debugprofilestop")
	local t0 = clock and clock()
	pcall(update)
	local took = (t0 and clock() - t0) or 0
	local list, total = {}, 0
	for _, name in ipairs(names) do
		local kb = num(ME.Try(get, name))
		if name == "ClassEverything" then
			for part in pairs(ME.PARTS) do
				if ME:HasPart(part) then kb = (kb or 0) + (num(ME.Try(get, name .. "_" .. part)) or 0) end
			end
		end
		if kb then
			total = total + kb
			list[#list + 1] = { name = name, kb = kb }
		end
	end
	table.sort(list, function(a, b) return a.kb > b.kb end)
	local parts = {}
	for i = 1, math.min(6, #list) do
		local e = list[i]
		local mark = e.name == "ClassEverything" and "|cff69ccf0%s|r %.1f MB" or "%s %.1f MB"
		parts[#parts + 1] = mark:format(e.name, e.kb / 1024)
	end
	local mineKB
	for i, e in ipairs(list) do if e.name == "ClassEverything" and i > 6 then mineKB = e.kb end end
	local line = ("Memory (%.1f MB in all): %s%s. |cff888888Measuring paused the game %d ms.|r"):format(total / 1024,
		table.concat(parts, ", "), mineKB and ("; Class Everything %.1f MB"):format(mineKB / 1024) or "", took)
	if frame then frame.memResult:SetText(line) end
	PM.lastMemory = { total = total, list = list, took = took, at = GetTime() }
	if ME.SessionLog then pcall(ME.SessionLog, "MEMORY", line) end
	return list, took
end

---------------------------------------------------------------------------
-- Text for /ce perf, /ce diag and the session log
---------------------------------------------------------------------------
-- The add-ons with the most slow frames since login.
function PM.ProfilerLine(limit)
	local P = profiler()
	if not P then return "game add-on profiler: not available on this client" end
	if #names == 0 then rebuildNames() end
	local rows = {}
	for _, name in ipairs(names) do
		local n50, n100 = PM.SinceLogin(P, name, "CountTimeOver50Ms"), PM.SinceLogin(P, name, "CountTimeOver100Ms")
		if n50 > 0 then rows[#rows + 1] = { name = name, n50 = n50, n100 = n100 } end
	end
	table.sort(rows, function(a, b) if a.n100 ~= b.n100 then return a.n100 > b.n100 end return a.n50 > b.n50 end)
	local parts = {}
	for i = 1, math.min(limit or 5, #rows) do
		parts[#parts + 1] = ("%s (over 50 ms %dx, over 100 ms %dx)"):format(rows[i].name, rows[i].n50, rows[i].n100)
	end
	return "add-ons with slow frames since login (game profiler): " .. (#parts > 0 and table.concat(parts, ", ") or "none")
end

---------------------------------------------------------------------------
-- The full report (Copy report, /ce perf copy, saved at logout)
---------------------------------------------------------------------------
-- Rough size of a table in bytes, with what it holds (each table and
-- string once). Lua cannot tell exact sizes; this counts what the slots
-- and strings take, which is close enough to rank the parts.
local function sizeOf(v, seen)
	local tv = type(v)
	if tv == "string" then
		if seen[v] then return 0 end
		seen[v] = true
		return 25 + #v
	elseif tv ~= "table" or seen[v] then
		return 0
	end
	-- (a table returns its size and how many values it holds in all)
	seen[v] = true
	local n, bytes = #v, 56
	local slots, entries = 0, 0
	for k, x in pairs(v) do
		slots = slots + 1
		local b, inner = sizeOf(x, seen)
		bytes = bytes + sizeOf(k, seen) + b
		entries = entries + (inner or 1) -- values, counted down to the last level
	end
	return bytes + n * 16 + math.max(0, slots - n) * 40, entries
end
PM.SizeOf = sizeOf

-- { { key, bytes, entries } } for the add-on's saved data, biggest first;
-- a part over a fifth of the total is broken down one level further.
function PM.SavedSizes()
	local root = ME.root
	if type(root) ~= "table" then return {}, 0 end
	local seen, list, total = {}, {}, 0
	for k, v in pairs(root) do
		local bytes, entries = sizeOf(v, seen)
		total = total + bytes
		list[#list + 1] = { key = tostring(k), bytes = bytes, entries = entries or 0, value = v }
	end
	table.sort(list, function(a, b) return a.bytes > b.bytes end)
	local out = {}
	for _, e in ipairs(list) do
		out[#out + 1] = e
		if type(e.value) == "table" and e.bytes > total / 5 and e.bytes > 50000 then
			local subs, seen2 = {}, {}
			for k, v in pairs(e.value) do
				local b, n = sizeOf(v, seen2)
				subs[#subs + 1] = { key = e.key .. "." .. tostring(k), bytes = b, entries = n or 0, sub = true }
			end
			table.sort(subs, function(a, b) return a.bytes > b.bytes end)
			for i = 1, math.min(8, #subs) do out[#out + 1] = subs[i] end
		end
		e.value = nil
	end
	return out, total
end

function PM.FullReport(measure)
	local L = {}
	local function add(fmt, ...) L[#L + 1] = select("#", ...) > 0 and fmt:format(...) or fmt end
	local perf = ME.perf
	local t = GetTime()
	local _, _, _, build = GetBuildInfo()
	add("Class Everything %s performance report, %s, client %s, level %d, %s", ME.version, date and date("%Y-%m-%d %H:%M") or "?",
		tostring(build), UnitLevel("player") or 0, tostring(GetZoneText and GetZoneText() or "?"))
	add("timed for %d min (since login or Reset)", (t - (perf.since or t)) / 60)
	local fps = num(ME.Try(G("GetFramerate"))) or 0
	local kb = luaMemoryKB()
	add("now: %d fps; Lua memory of all add-ons %.1f MB", fps + 0.5, (kb or 0) / 1024)
	local P = profiler()
	local up = math.max(1, t - (perf.since or 0))
	local list = {}
	for label, p in pairs(perf.places) do list[#list + 1] = { label = label, p = p } end

	-- What to fix first: the parts of this add-on that make slow frames.
	add("")
	add("== Most likely causes in Class Everything ==")
	if P then
		add("game profiler, Class Everything since login: %d frames over 50 ms, %d over 100 ms; now %.2f ms a frame",
			PM.SinceLogin(P, "ClassEverything", "CountTimeOver50Ms"), PM.SinceLogin(P, "ClassEverything", "CountTimeOver100Ms"),
			addonMetric(P, "ClassEverything", metric("RecentAverageTime")) or 0)
		add("  (since the game was started, reloads included: %d over 50 ms, worst %.0f ms)",
			addonMetric(P, "ClassEverything", metric("CountTimeOver50Ms")) or 0, addonMetric(P, "ClassEverything", metric("PeakTime")) or 0)
	end
	table.sort(list, function(a, b)
		if a.p.over50 ~= b.p.over50 then return (a.p.over50 or 0) > (b.p.over50 or 0) end
		if a.p.over16 ~= b.p.over16 then return (a.p.over16 or 0) > (b.p.over16 or 0) end
		return a.p.total > b.p.total
	end)
	local runs50 = 0
	for _, e in ipairs(list) do runs50 = runs50 + (e.p.over50 or 0) end
	add("timed parts of this add-on: %d runs over 50 ms in all (nested parts count inside their caller too)", runs50)
	add("%-38s %6s %6s %7s %7s %8s %8s %6s", "part (by runs over 50 ms)", ">50ms", ">16ms", "worst", "avg", "total", "garbage", "in")
	add("%-38s %6s %6s %7s %7s %8s %8s %6s", "", "", "", "ms", "ms", "ms", "KB/min", "freeze")
	local shown = 0
	for _, e in ipairs(list) do
		local p = e.p
		if shown >= 15 or ((p.over16 or 0) == 0 and p.total / up < 0.05) then break end
		shown = shown + 1
		add("%-38s %6d %6d %7.1f %7.2f %8.0f %8.1f %6d", e.label:sub(1, 38), p.over50 or 0, p.over16 or 0, p.max,
			p.total / math.max(1, p.n), p.total, (p.kb or 0) / up * 60, p.freezes or 0)
	end
	if shown == 0 then add("no part of this add-on has taken over 16 ms yet") end
	if perf.measuresGarbage then
		add("")
		add("-- most garbage made (KB a minute; the game pauses to clean it up) --")
		table.sort(list, function(a, b) return (a.p.kb or 0) > (b.p.kb or 0) end)
		for i = 1, math.min(10, #list) do
			if (list[i].p.kb or 0) <= 0 then break end
			add("%-40s %8.1f KB/min  (%d runs)", list[i].label:sub(1, 40), list[i].p.kb / up * 60, list[i].p.n)
		end
	end
	if P then
		if #names == 0 then rebuildNames() end
		add("")
		add("== Every add-on (game profiler, ms; frame counts since this login) ==")
		add("%-26s %8s %8s %6s %6s %6s %6s", "add-on", "recent", "peak*", ">50", ">100", ">500", ">1000")
		local rows = {}
		for _, name in ipairs(names) do
			rows[#rows + 1] = { name = name, n50 = PM.SinceLogin(P, name, "CountTimeOver50Ms"),
				n100 = PM.SinceLogin(P, name, "CountTimeOver100Ms"), peak = addonMetric(P, name, metric("PeakTime")) or 0 }
		end
		table.sort(rows, function(a, b)
			if a.n100 ~= b.n100 then return a.n100 > b.n100 end
			if a.n50 ~= b.n50 then return a.n50 > b.n50 end
			return a.peak > b.peak
		end)
		for _, r in ipairs(rows) do
			local n = r.name
			add("%-26s %8.2f %8.1f %6d %6d %6d %6d", n:sub(1, 26), addonMetric(P, n, metric("RecentAverageTime")) or 0, r.peak,
				r.n50, r.n100, PM.SinceLogin(P, n, "CountTimeOver500Ms"), PM.SinceLogin(P, n, "CountTimeOver1000Ms"))
		end
		add("* peak: the slowest frame since the game was started (the game does not reset it on a reload)")
	else
		add("game add-on profiler: not available on this client")
	end
	if measure then PM:MeasureMemory() end
	local m = PM.lastMemory
	if m then
		add("")
		add("== Memory per add-on (measured %d s ago, took %d ms) ==", t - m.at, m.took)
		for i = 1, math.min(15, #m.list) do add("%-26s %8.1f MB", m.list[i].name:sub(1, 26), m.list[i].kb / 1024) end
	end
	add("")
	add("== Class Everything ==")
	for _, line in ipairs(ME.PerfReport(25)) do add(line) end
	add("")
	add("-- slowest parts (worst single run, runs, total ms, average ms) --")
	table.sort(list, function(a, b) return a.p.max > b.p.max end)
	for i = 1, math.min(30, #list) do
		local e = list[i]
		add("%-40s %8.1f %7d %9.0f %7.2f", e.label:sub(1, 40), e.p.max, e.p.n, e.p.total, e.p.total / math.max(1, e.p.n))
	end
	add("")
	add("-- busiest parts (ms a second over the whole time) --")
	table.sort(list, function(a, b) return a.p.total > b.p.total end)
	for i = 1, math.min(20, #list) do add("%-40s %8.3f", list[i].label:sub(1, 40), list[i].p.total / up) end
	add("")
	-- Garbage collection: pauses that belong to no add-on's own code.
	add("-- garbage collection --")
	add("clean-ups seen (over 1 MB freed in one frame): %d, freeing %.0f MB in all; %d of the %d freezes had one",
		perf.cleanups or 0, (perf.cleanupFreed or 0) / 1024, perf.cleanupFreezes or 0, perf.hitches)
	local forced = {}
	for key, e in pairs(perf.forcedGC or {}) do forced[#forced + 1] = ("%s %dx"):format(key, e.n) end
	table.sort(forced)
	add("full collections asked for by add-ons: %s", #forced > 0 and table.concat(forced, ", ") or "none")
	add("")
	add("-- last %d game freezes over %d ms (time, length, this add-on's part, Lua memory change in that frame, its slowest call) --", #perf.freezes, perf.HITCH_MS)
	for i = #perf.freezes, 1, -1 do
		local f = perf.freezes[i]
		add("%s %5d ms  ours %4d ms  memory %+7.1f MB%s  %s%s%s", f.when, f.ms, f.ours, f.memMB or 0,
			(f.memMB or 0) <= -1 and " (cleanup)" or "", f.label and ("%s (%d ms)"):format(f.label, f.labelMs or 0) or "-",
			f.combat and "  [combat]" or "", f.forced and ("  forced by " .. f.forced) or "")
		if f.others then add("           add-ons in that frame (game profiler): %s", f.others) end
	end
	add("")
	add("-- saved data (approximate size) --")
	local sizes, total = PM.SavedSizes()
	add("all saved data: %.0f KB", total / 1024)
	for i = 1, math.min(30, #sizes) do
		local e = sizes[i]
		add("%s%-30s %8.0f KB %8d values", e.sub and "  " or "", e.key:sub(1, 30), e.bytes / 1024, e.entries)
	end
	return table.concat(L, "\n")
end

function PM:ShowReport()
	local text = PM.FullReport(true)
	if ME.Options and ME.Options.ShowCopy then ME.Options:ShowCopy(text) end
	return text
end

function PM:Show()
	if not frame then build() end
	frame:Show()
	if #names == 0 then rebuildNames() end
	self:Update()
end
function PM:Hide() if frame then frame:Hide() end end
function PM:Shown() return frame ~= nil and frame:IsShown() end
function PM:Toggle() if self:Shown() then self:Hide() else self:Show() end end

-- The game's profiler counts from when the game was started, through
-- reloads: its counts at login are kept (by the core, Packs.lua) so the
-- report can show this session alone.
local baseline = {}
local COUNT_METRICS = { "CountTimeOver50Ms", "CountTimeOver100Ms", "CountTimeOver500Ms", "CountTimeOver1000Ms" }
local function takeBaseline()
	local P = profiler()
	if not P then return end
	rebuildNames()
	if ME.perfAtLogin then
		baseline = ME.perfAtLogin.counts
		PM.baselineAt = ME.perfAtLogin.at
		return
	end
	for _, name in ipairs(names) do
		local b = baseline[name] or {}
		for _, m in ipairs(COUNT_METRICS) do b[m] = addonMetric(P, name, metric(m)) or 0 end
		baseline[name] = b
	end
	PM.baselineAt = GetTime()
end
local function sinceLogin(P, name, m)
	local v = addonMetric(P, name, metric(m)) or 0
	local b = baseline[name]
	return math.max(0, v - (b and b[m] or 0))
end
PM.SinceLogin = sinceLogin

-- On a freeze: the add-ons the game's profiler timed longest in the last
-- frame (its "last time"), so a freeze can be put on the add-on that ran.
function PM.OnFreeze(entry)
	local P = profiler()
	if not P then return end
	rebuildNames() -- freezes are rare; the list may have changed
	local m = metric("LastTime")
	local top = {}
	for _, name in ipairs(names) do
		local v = addonMetric(P, name, m)
		if v and v >= 16 then top[#top + 1] = { name = name, ms = v } end
	end
	table.sort(top, function(a, b) return a.ms > b.ms end)
	local parts = {}
	for i = 1, math.min(3, #top) do parts[#parts + 1] = ("%s %d ms"):format(top[i].name, top[i].ms) end
	entry.others = #parts > 0 and table.concat(parts, ", ") or "no add-on over 16 ms"
end

function PM:OnLogin()
	takeBaseline()
	ME.OnFreeze = PM.OnFreeze
	-- /ce perf, /ce diag and the session snapshot get the profiler line too.
	local base = ME.PerfReport
	function ME.PerfReport(limit)
		local lines = base(limit)
		lines[#lines + 1] = PM.ProfilerLine(limit)
		return lines
	end
	ME:On("ADDON_LOADED", function() if PM:Shown() then rebuildNames() else for i = #names, 1, -1 do names[i] = nil end end end)
	-- Who froze the game this session, written as the session ends.
	ME:On("PLAYER_LOGOUT", function()
		if ME.SessionLog then
			pcall(ME.SessionLog, "PERF", PM.ProfilerLine(6))
			for _, line in ipairs(ME.PerfReport(6)) do pcall(ME.SessionLog, "PERF", line) end
		end
		-- The full report, kept in the saved variables file until the next logout.
		local ok, text = pcall(PM.FullReport, true)
		if ok and ME.root then ME.root.perfReport = text end
	end)
end
