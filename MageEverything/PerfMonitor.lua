-- MageEverything: live performance monitor (/mage perf).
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
local _, ME = ...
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
	return ok and num(v) or nil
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
		if type(name) == "string" and ME.Try(loaded, name) then names[#names + 1] = name end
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
	frame = CreateFrame("Frame", "MageEverythingPerf", UIParent)
	frame:SetSize(W, 480)
	frame:SetFrameStrata("HIGH")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	ME:MakeMovable(frame, "perf", "Performance", "TOPRIGHT", -260, -180)
	if UISpecialFrames then table.insert(UISpecialFrames, "MageEverythingPerf") end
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

	frame.ownHead = heading(frame, "Mage Everything", y)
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
	local over50, over100 = metric("CountTimeOver50Ms"), metric("CountTimeOver100Ms")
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
			if name == "MageEverything" then r.name:SetTextColor(0.41, 0.8, 0.94) else r.name:SetTextColor(0.9, 0.9, 0.9) end
			r.vals:SetFormattedText("%.2f   %6.1f   %5d   %5d", v, addonMetric(P, name, peak) or 0,
				addonMetric(P, name, over50) or 0, addonMetric(P, name, over100) or 0)
			r.name:Show(); r.vals:Show()
		else
			r.name:Hide(); r.vals:Hide()
		end
	end

	-- This add-on.
	local perf = ME.perf
	local mine = P and addonMetric(P, "MageEverything", recent)
	if mine then
		frame.ownTotal:SetFormattedText("now %.2f ms   peak %.1f ms   >50ms %d   >100ms %d", mine,
			addonMetric(P, "MageEverything", peak) or 0, addonMetric(P, "MageEverything", over50) or 0,
			addonMetric(P, "MageEverything", over100) or 0)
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
		if kb then
			total = total + kb
			list[#list + 1] = { name = name, kb = kb }
		end
	end
	table.sort(list, function(a, b) return a.kb > b.kb end)
	local parts = {}
	for i = 1, math.min(6, #list) do
		local e = list[i]
		local mark = e.name == "MageEverything" and "|cff69ccf0%s|r %.1f MB" or "%s %.1f MB"
		parts[#parts + 1] = mark:format(e.name, e.kb / 1024)
	end
	local mineKB
	for i, e in ipairs(list) do if e.name == "MageEverything" and i > 6 then mineKB = e.kb end end
	local line = ("Memory (%.1f MB in all): %s%s. |cff888888Measuring paused the game %d ms.|r"):format(total / 1024,
		table.concat(parts, ", "), mineKB and ("; Mage Everything %.1f MB"):format(mineKB / 1024) or "", took)
	if frame then frame.memResult:SetText(line) end
	PM.lastMemory = { total = total, list = list, took = took, at = GetTime() }
	if ME.SessionLog then pcall(ME.SessionLog, "MEMORY", line) end
	return list, took
end

---------------------------------------------------------------------------
-- Text for /mage perf, /mage diag and the session log
---------------------------------------------------------------------------
-- The add-ons with the highest peak, with their slow-frame counts.
function PM.ProfilerLine(limit)
	local P = profiler()
	if not P then return "game add-on profiler: not available on this client" end
	if #names == 0 then rebuildNames() end
	local peak, over50, over100 = metric("PeakTime"), metric("CountTimeOver50Ms"), metric("CountTimeOver100Ms")
	pickGen = pickGen + 1
	local parts = {}
	for _ = 1, limit or 5 do
		local idx, v = nextTop(P, peak)
		if not idx or v <= 0 then break end
		local name = names[idx]
		parts[#parts + 1] = ("%s %.0f ms (over 50 ms %dx, over 100 ms %dx)"):format(name, v,
			addonMetric(P, name, over50) or 0, addonMetric(P, name, over100) or 0)
	end
	return "add-ons by slowest frame (game profiler): " .. (#parts > 0 and table.concat(parts, ", ") or "nothing measured yet")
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

function PM:OnLogin()
	-- /mage perf, /mage diag and the session snapshot get the profiler line too.
	local base = ME.PerfReport
	function ME.PerfReport(limit)
		local lines = base(limit)
		lines[#lines + 1] = PM.ProfilerLine(limit)
		return lines
	end
	ME:On("ADDON_LOADED", function() if PM:Shown() then rebuildNames() else for i = #names, 1, -1 do names[i] = nil end end end)
	-- Who froze the game this session, written as the session ends.
	ME:On("PLAYER_LOGOUT", function()
		if not ME.SessionLog then return end
		pcall(ME.SessionLog, "PERF", PM.ProfilerLine(6))
		for _, line in ipairs(ME.PerfReport(6)) do pcall(ME.SessionLog, "PERF", line) end
	end)
end
