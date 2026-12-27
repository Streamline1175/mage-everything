-- ClassEverything: route stats, a live panel for herb runs ("stats for nerds").
--
-- Opens by itself when a herb route starts (an option), from the overlay's
-- Stats button, the routes window, /ce routes stats or a key binding.
--   * Compact: the loop you are on and its time, last and best loop, herbs,
--     gold and gold per hour, and the live pick list (each herb picked this
--     loop and this run, what it is worth, its share).
--   * More: every number the run keeps: loop times (last, best, average,
--     spread), herbs and picks an hour, how often a stop had a herb up,
--     stops passed and skipped while regrowing, stops counted from above,
--     picks off the route, walks worked out again, yards walked and speed,
--     skill gained, free bag slots, a table of the last loops, and all
--     runs saved for the zone.
-- After a route stops it shows that run until the next one starts.
local ME = ClassEverything
local RS = ME:NewModule("RouteStats")
local FX = ME.FX

local function G(name) return rawget(_G, name) end
local function rdb() return ME.db.routes end
local W = 330
local ACCENT = { 0.35, 0.8, 0.45 }
local frame

local function money(c) return ME.Value.Money(math.floor(c or 0)) end
local function mmss(t)
	if not t then return "-" end
	t = math.max(0, t)
	if t >= 3600 then return ("%d:%02d:%02d"):format(t / 3600, (t % 3600) / 60, t % 60) end
	return ("%d:%02d"):format(t / 60, t % 60)
end
local function pct(a, b) if not b or b <= 0 then return "-" end return ("%d%%"):format(a / b * 100 + 0.5) end
local function perH(x, secs) if secs < 60 then return "-" end return x / secs * 3600 end
local function num(x)
	if type(x) ~= "number" then return tostring(x or "-") end
	if x >= 100 then return ("%d"):format(x + 0.5) end
	return ("%.1f"):format(x)
end
local function herbInfo(id)
	local name, _, icon = ME.Gather.NodeInfo(id)
	if not name then
		local n = C_Item and C_Item.GetItemNameByID and ME.Plain((ME.Try(C_Item.GetItemNameByID, id)))
		if type(n) == "string" and n ~= "" then name = n end
	end
	return name or ("item " .. tostring(id)), icon or ME.Gather.ItemIcon(id)
end

---------------------------------------------------------------------------
-- Layout: font strings and icons reused on every refresh
---------------------------------------------------------------------------
local y, nText, nIcon, nBar
local function text(size)
	nText = nText + 1
	local t = frame.texts[nText]
	if not t then
		t = frame.body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		t:SetWordWrap(false)
		frame.texts[nText] = t
	end
	FX.Font(t, size or 11)
	t:ClearAllPoints()
	t:SetTextColor(1, 1, 1)
	t:SetJustifyH("LEFT")
	t:Show()
	return t
end
local function icon(tex)
	nIcon = nIcon + 1
	local i = frame.icons[nIcon]
	if not i then
		i = frame.body:CreateTexture(nil, "ARTWORK")
		i:SetSize(14, 14)
		i:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		frame.icons[nIcon] = i
	end
	i:ClearAllPoints()
	i:SetTexture(tex)
	i:Show()
	return i
end
local function bar(x, w, frac, r, g, b)
	nBar = nBar + 1
	local t = frame.bars[nBar]
	if not t then
		t = frame.body:CreateTexture(nil, "BACKGROUND", nil, 1)
		frame.bars[nBar] = t
	end
	t:ClearAllPoints()
	t:SetPoint("TOPLEFT", frame.body, "TOPLEFT", x, y + 1)
	t:SetSize(math.max(1, w * math.min(1, math.max(0, frac))), 14)
	t:SetColorTexture(r, g, b, 0.18)
	t:Show()
end
local function head(label)
	y = y - 6
	local t = text(10)
	t:SetPoint("TOPLEFT", frame.body, "TOPLEFT", 0, y)
	t:SetWidth(W - 24)
	t:SetTextColor(0.5, 0.85, 0.55)
	t:SetText(label)
	y = y - 14
end
-- Two label / value pairs on a line.
local function pairsLine(a, av, b, bv)
	local half = (W - 24) / 2
	for k, spec in ipairs({ { a, av, 0 }, { b, bv, half + 6 } }) do
		if spec[1] then
			local l = text(11)
			l:SetPoint("TOPLEFT", frame.body, "TOPLEFT", spec[3], y)
			l:SetWidth(78)
			l:SetTextColor(0.62, 0.62, 0.62)
			l:SetText(spec[1])
			local v = text(11)
			v:SetPoint("TOPLEFT", frame.body, "TOPLEFT", spec[3] + 80, y)
			v:SetWidth(half - 86)
			v:SetText(tostring(spec[2] or "-"))
		end
	end
	y = y - 15
end
-- A table row: { text, width, justify, r, g, b } cells.
local function row(cells, size)
	local x = 0
	for _, c in ipairs(cells) do
		if c.icon then
			local i = icon(c.icon)
			i:SetPoint("TOPLEFT", frame.body, "TOPLEFT", x, y + 1)
		else
			local t = text(size or 11)
			t:SetPoint("TOPLEFT", frame.body, "TOPLEFT", x, y)
			t:SetWidth(c[2])
			t:SetJustifyH(c[3] or "LEFT")
			if c[4] then t:SetTextColor(c[4], c[5], c[6]) end
			t:SetText(tostring(c[1] or ""))
		end
		x = x + (c.w or c[2])
	end
	y = y - 16
end
local function note(msg)
	local t = text(10)
	t:SetPoint("TOPLEFT", frame.body, "TOPLEFT", 0, y)
	t:SetWidth(W - 24)
	t:SetWordWrap(true)
	t:SetTextColor(0.65, 0.65, 0.65)
	t:SetText(msg)
	y = y - math.max(12, t:GetStringHeight() or 12) - 3
end

---------------------------------------------------------------------------
-- The numbers
---------------------------------------------------------------------------
-- Loop times: last, best, average and spread (seconds).
local function lapTimes(laps)
	local n, sum, best, worst = #laps, 0, nil, nil
	for _, l in ipairs(laps) do
		sum = sum + l.dur
		if not best or l.dur < best then best = l.dur end
		if not worst or l.dur > worst then worst = l.dur end
	end
	if n == 0 then return nil end
	local avg = sum / n
	local var = 0
	for _, l in ipairs(laps) do var = var + (l.dur - avg) ^ 2 end
	return laps[n].dur, best, avg, math.sqrt(var / n), worst
end

function RS:Refresh()
	if not (frame and frame:IsShown()) then return end
	local R = ME.Routes
	local run, live = R:RunStats()
	nText, nIcon, nBar, y = 0, 0, 0, 0
	local full = rdb().statsFull == true
	frame.more.text:SetText(full and "Less" or "More")
	local zone = run and R.ZoneName and R.ZoneName(run.map) or ""
	if not run then
		frame.w.subtitle:SetText("No gathering run yet")
		note("Start a route (/ce routes) and this fills in as you go: the loop you are on, loop times, what you gather and what it brings.")
	else
		local now = live and GetTime() or (run.ended or GetTime())
		local secs = math.max(1, R.RunSeconds(run)) -- without the time away
		local laps = run.laps or {}
		local lap = run.lap or {}
		local lapNow = live and math.max(0, now - (lap.t0 or now) - (lap.away or 0)) or nil
		local last, best, avg, spread, worst = lapTimes(laps)
		frame.w.subtitle:SetText(("%s%s  -  %s"):format(live and "|cff59ff73LIVE|r  " or "Last run  ", tostring(zone or ""), mmss(secs)))
		-- The loop you are on.
		head(live and ("LOOP %d  -  stop %d of %d"):format(#laps + 1, run.idx or 0, #(run.route or {})) or ("%d LOOP%s DONE"):format(#laps, #laps == 1 and "" or "S"))
		pairsLine("This loop", lapNow and mmss(lapNow) or "-", "Loops done", #laps)
		pairsLine("Last loop", mmss(last), "Best loop", best and ("|cffffd100%s|r"):format(mmss(best)) or "-")
		local gph = perH(run.earned or 0, secs)
		local ore = run.mode == "ore"
		pairsLine(ore and "Ore" or (run.mode == "both" and "Gathered" or "Herbs"), ("%d (%d picks)"):format(run.qty or 0, run.found or 0), "Gold", money(run.earned))
		pairsLine("Gold / hour", type(gph) == "number" and money(gph) or "-", "Loop gold", money(lap.gold))
		-- The pick list.
		head("PICK LIST")
		local list, total = {}, 0
		for id, n in pairs(run.herbs or {}) do
			local price = (R.Price and R:Price(id)) or 0
			list[#list + 1] = { id = id, n = n, lapN = (lap.herbs or {})[id] or 0, gold = price * n }
			total = total + price * n
		end
		table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.id < b.id end)
		if #list == 0 then
			note("Nothing picked yet this run.")
		else
			row({ { "", 18 }, { ore and "Item" or "Herb", 120, "LEFT", 0.6, 0.6, 0.6 }, { "Loop", 40, "RIGHT", 0.6, 0.6, 0.6 }, { "Run", 40, "RIGHT", 0.6, 0.6, 0.6 }, { "Worth", 88, "RIGHT", 0.6, 0.6, 0.6 } }, 10)
			for _, h in ipairs(list) do
				local name, tex = herbInfo(h.id)
				bar(18, W - 42, total > 0 and h.gold / total or 0, ACCENT[1], ACCENT[2], ACCENT[3])
				row({ { icon = tex, w = 18 }, { name, 120 }, { h.lapN > 0 and ("+" .. h.lapN) or "-", 40, "RIGHT", 0.45, 1, 0.55 }, { h.n, 40, "RIGHT" },
					{ money(h.gold), 88, "RIGHT", 1, 0.82, 0.25 } })
			end
		end
		if full then
			-- Everything else the run keeps.
			head("THIS RUN")
			local passed = run.passed or 0
			pairsLine(ore and "Ore / hour" or "Herbs / hour", num(perH(run.qty or 0, secs)), "Picks / hour", num(perH(run.found or 0, secs)))
			local atStop = 0
			for _, l in ipairs(laps) do atStop = atStop + (l.atStop or 0) end
			atStop = atStop + (lap.atStop or 0)
			pairsLine("Stops passed", passed, ore and "Vein up" or "Herb up", pct(atStop, passed))
			pairsLine("Regrowing", ("%d skipped"):format(run.skipped or 0), "From above", run.overlooked or 0)
			local L = ME.Layer
			local cur = L and L:Current()
			pairsLine("Layer", cur and L.Label(cur) or "unknown", "Layer changes", run.layers or 0)
			pairsLine("Off route", ("%d picks"):format(run.offRoute or 0), "Re-routed", run.rerouted or 0)
			local walked = run.walked or 0
			pairsLine("Walked", ("%.2f km"):format(walked / 1094), "Speed", ("%.1f yd/s"):format(walked / secs))
			local est = run.est or 0
			local vs = (type(gph) == "number" and est > 0) and pct(gph, est) or "-"
			pairsLine("Estimate", est > 0 and (money(est) .. "/h") or "-", "Actual vs est", vs)
			local gained = live and ((R:SkillSum(run.mode) or run.skill0 or 0) - (run.skill0 or 0)) or (run.gained or 0)
			local bags = ME.Overlay and ME.Overlay.BagsFree and ME.Overlay.BagsFree()
			pairsLine("Skill gained", gained > 0 and ("+" .. gained) or "0", "Bags free", bags or "-")
			if last then
				pairsLine("Average loop", mmss(avg), "Spread", ("+/- %s"):format(mmss(spread)))
				pairsLine("Slowest loop", mmss(worst), "Gold / loop", money((run.earned or 0) / math.max(1, #laps + ((lap.picks or 0) > 0 and 1 or 0))))
			end
			-- The loops, newest first.
			head("LOOPS")
			row({ { "#", 26, "LEFT", 0.6, 0.6, 0.6 }, { "Time", 52, "RIGHT", 0.6, 0.6, 0.6 }, { "Herbs", 46, "RIGHT", 0.6, 0.6, 0.6 }, { "Picks", 44, "RIGHT", 0.6, 0.6, 0.6 },
				{ "Up", 40, "RIGHT", 0.6, 0.6, 0.6 }, { "Gold", 98, "RIGHT", 0.6, 0.6, 0.6 } }, 10)
			if live then
				row({ { "now", 26, "LEFT", 0.45, 1, 0.55 }, { mmss(lapNow), 52, "RIGHT", 0.45, 1, 0.55 }, { lap.qty or 0, 46, "RIGHT" }, { lap.picks or 0, 44, "RIGHT" },
					{ pct(lap.atStop or 0, lap.passed or 0), 40, "RIGHT" }, { money(lap.gold), 98, "RIGHT", 1, 0.82, 0.25 } })
			end
			if #laps == 0 then note("No loop finished yet: one is done once you have gone on from every stop in it.") end
			local shown = 0
			for i = #laps, 1, -1 do
				local l = laps[i]
				local isBest = l.dur == best
				local c = isBest and { 1, 0.82, 0.25 } or { 1, 1, 1 }
				row({ { i .. (l.edited and "*" or ""), 26, "LEFT", 0.75, 0.75, 0.75 }, { mmss(l.dur), 52, "RIGHT", c[1], c[2], c[3] }, { l.qty, 46, "RIGHT" }, { l.picks, 44, "RIGHT" },
					{ pct(l.atStop or 0, l.passed or 0), 40, "RIGHT" }, { money(l.gold), 98, "RIGHT", 1, 0.82, 0.25 } })
				shown = shown + 1
				if shown >= 8 then break end
			end
			if #laps > 8 then note(("...and %d older loops (best in gold; * the loop was changed on the way)."):format(#laps - 8)) end
			-- Every run saved for this zone.
			local t = R:Totals(run.map, run.mode)
			if t.runs > 0 then
				head("ALL RUNS HERE")
				pairsLine("Runs", t.runs, "Loops", t.loops)
				pairsLine("Herbs", t.herbs, "Time", mmss(t.min * 60))
				pairsLine("Gold", money(t.gold), "Avg gold/h", t.min >= 1 and money(t.gold / t.min * 60) or "-")
				pairsLine("Best gold/h", t.bestGph > 0 and money(t.bestGph) or "-", "Best loop", mmss(t.bestLap))
				if t.walked > 0 then pairsLine("Walked", ("%.1f km"):format(t.walked / 1094), nil, nil) end
			end
			-- Picks per 10 stops by hour of the day (FarmHours.lua).
			local FH = ME.FarmHours
			local z = FH and FH:Zone(run.map, run.mode or "herb")
			if z then
				head("BY HOUR OF DAY (YOUR CLOCK)")
				local nowS = z.now
				pairsLine("Best hours", z.best and FH.Span(z.best.from, z.best.to) or "not yet", "Per 10 stops", z.best and ("%.1f"):format(z.best.rate) or "-")
				pairsLine("Now", FH.HourName(z.hour), "Per 10 stops", FH.Rate(nowS) and (("%.1f"):format(FH.Rate(nowS)) .. (FH.Reliable(nowS) and "" or "?")) or "-")
				pairsLine("Usual", z.avg and ("%.1f picks"):format(z.avg) or "-", "Hours known", ("%d of 24"):format(z.reliable))
				-- A bar per hour, the best hours in green, this hour marked.
				local hi = 0
				for hr = 0, 23 do hi = math.max(hi, FH.Rate(z.hours[hr]) or 0) end
				local slot, H = (W - 24) / 24, 30
				y = y - 4
				for hr = 0, 23 do
					local s = z.hours[hr]
					local r = FH.Rate(s) or 0
					local inBest = z.best and (hr - z.best.from) % 24 < (z.best.to - z.best.from) % 24
					local c = hr == z.hour and { 1, 0.82, 0.25 } or (inBest and ACCENT or { 0.55, 0.75, 1 })
					local bh = hi > 0 and math.max(1, r / hi * H) or 1
					bar(0, 1, 1, 0, 0, 0)
					local t = frame.bars[nBar]
					t:ClearAllPoints()
					t:SetPoint("TOPLEFT", frame.body, "TOPLEFT", (hr + 0.15) * slot, y - (H - bh))
					t:SetSize(slot * 0.7, bh)
					t:SetColorTexture(c[1], c[2], c[3], FH.Reliable(s) and 0.85 or 0.3)
				end
				y = y - H - 2
				for _, hr in ipairs({ 0, 6, 12, 18 }) do
					local l = text(9)
					l:SetPoint("TOPLEFT", frame.body, "TOPLEFT", hr * slot, y)
					l:SetWidth(slot * 6 - 2)
					l:SetTextColor(0.6, 0.6, 0.6)
					l:SetText(FH.HourShort(hr))
				end
				y = y - 13
			end
			-- What the pick log has taught the routes here (PickLog.lua).
			local PL = ME.PickLog
			if PL then
				local sm = PL:Summary(run.map, (R:Active(run.map)))
				head("FROM YOUR PICK LOG")
				pairsLine("Logged", ("%d picks"):format(PL:Count()), "Time of day", PL.BandName(sm.band - 1))
				pairsLine("Rated now", ("%d spots"):format(sm.spots), "Less / more", ("%d / %d"):format(sm.lower, sm.higher))
				pairsLine("Legs timed", sm.legs, "Real time", sm.ratio and ("%d%% of est."):format(sm.ratio * 100 + 0.5) or "-")
			end
		end
	end
	for i = nText + 1, #frame.texts do frame.texts[i]:Hide() end
	for i = nIcon + 1, #frame.icons do frame.icons[i]:Hide() end
	for i = nBar + 1, #frame.bars do frame.bars[i]:Hide() end
	frame:SetHeight(-y + 58)
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local function build()
	frame = CreateFrame("Frame", "ClassEverythingRouteStats", UIParent)
	frame:SetSize(W, 200)
	frame:SetFrameStrata("MEDIUM")
	frame:SetClampedToScreen(true)
	ME:MakeMovable(frame, "routestats", "Route stats", "RIGHT", -40, -30)
	-- A live panel kept up while farming: Escape leaves it (close it with its X, or it stays for the run).
	frame.w = FX.Window(frame, { title = "Route stats", subtitle = true, icon = "Interface\\Icons\\INV_Misc_Note_05", header = 40, accent = ACCENT })
	frame.body = CreateFrame("Frame", nil, frame)
	frame.body:SetPoint("TOPLEFT", 12, -48)
	frame.body:SetPoint("BOTTOMRIGHT", -12, 10)
	frame.texts, frame.icons, frame.bars = {}, {}, {}
	frame.more = FX.Button(frame, "More", 52, 18)
	frame.more:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -34, -12)
	frame.more:SetScript("OnClick", function()
		rdb().statsFull = not rdb().statsFull
		RS:Refresh()
	end)
	frame.more:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("More / less")
		GameTooltip:AddLine("More: every number the run keeps (stats for nerds), a table of the loops and all runs here. Less: the loop, gold and the pick list.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	frame.more:SetScript("OnLeave", function() GameTooltip:Hide() end)
	local acc = 0
	frame:SetScript("OnUpdate", ME.Timed("RouteStats update", function(_, elapsed)
		acc = acc + (elapsed or 0)
		if acc < 0.5 then return end
		acc = 0
		ME.Call("route stats", RS.Refresh, RS)
	end))
	frame:Hide()
end

function RS:Show()
	if not frame then build() end
	frame:Show()
	self:Refresh()
end
function RS:Hide() if frame then frame:Hide() end end
function RS:Shown() return frame ~= nil and frame:IsShown() end
function RS:Toggle() if self:Shown() then self:Hide() else self:Show() end end

function RS:OnLogin()
	ME:Listen("ROUTE_STARTED", function() if rdb().statsAuto ~= false then RS:Show() else RS:Refresh() end end)
	ME:Listen("ROUTE_LAP", function() RS:Refresh() end)
	ME:Listen("ROUTE_STOPPED", function() RS:Refresh() end)
end
