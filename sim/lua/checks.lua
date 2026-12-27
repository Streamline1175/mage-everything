-- Class Everything simulator: automatic checks on what is on screen.
--
-- Runs over every visible frame the addon made (frames created from
-- ClassEverything/*.lua, and their children) and reports:
--   text-cut      single-line text wider than its box (the game cuts it off with "...")
--   text-spill    text drawn outside its frame (and nothing clips it)
--   text-overlap  two texts in the same frame on top of each other
--   offscreen     a window partly off the screen
--   covers        an addon window covering the action bar, unit frames or minimap
--   no-size       a shown frame with regions but no size or position
--   tiny-text     text smaller than 8 px on screen
-- Plus everything recorded while running: Lua errors, secret-value misuse,
-- blocked protected calls, missing APIs, unknown events.
local UI, W = SIMUI, SIMWORLD
local ST = UI.state
local C = {}
SIMCHECKS = C

local function ownedByAddon(st)
	local s = st
	while s do
		if s.owner then return true end
		local p = s.parent or s.frame
		s = p and ST[p]
	end
	return false
end
local function overlap(a, b)
	local w = math.min(a[3], b[3]) - math.max(a[1], b[1])
	local h = math.min(a[4], b[4]) - math.max(a[2], b[2])
	if w <= 0 or h <= 0 then return 0 end
	return w * h
end
-- A caption placed outside its frame on purpose (e.g. TOP of the text on
-- the BOTTOM of the icon) is not a spill.
local OPP = { TOP = "BOTTOM", BOTTOM = "TOP", LEFT = "RIGHT", RIGHT = "LEFT" }
local function outsideLabel(rs)
	for _, p in ipairs(rs.points or {}) do
		local a, b = p[1] or "", p[3] or ""
		for side, opp in pairs(OPP) do
			if a:find(side) and b:find(opp) then return true end
		end
	end
	return false
end
local function area(r) return math.max(0, r[3] - r[1]) * math.max(0, r[4] - r[2]) end
local function topWindow(st)
	local s = st
	while s.parent and s.parent ~= UIParent and ST[s.parent] and ST[s.parent].parent do s = ST[s.parent] end
	return s
end
local function rectStr(r) return string.format("%d,%d,%d,%d", r[1], UI.H - r[4], r[3] - r[1], r[4] - r[2]) end
local function textOf(st) local t = UI.reveal(st.text) return t and (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|H.-|h", ""):gsub("|h", "")) end

-- Returns a list of { sev, kind, text, frame, rect }.
function C.Run()
	UI.Draw() -- fresh layout and the list of what was drawn
	local out = {}
	local seen = {}
	local function add(sev, kind, text, name, r)
		local key = kind .. "|" .. text
		if seen[key] then return end
		seen[key] = true
		out[#out + 1] = { sev = sev, kind = kind, text = text, frame = name, rect = r and rectStr(r) or "" }
	end
	local frames = UI.VisibleFrames()
	local CORE = { "MainMenuBar", "PlayerFrame", "TargetFrame", "Minimap" }
	local core = {}
	for _, n in ipairs(CORE) do
		local f = rawget(_G, n)
		local r = f and ST[f] and f:IsVisible() and UI.resolve(ST[f])
		if r then core[#core + 1] = { n, r } end
	end
	local windows = {}
	local allTexts = {}
	for _, st in ipairs(frames) do
		if ownedByAddon(st) and UI.EffAlpha(st) > 0.05 then
			local name = UI.Name(st.obj)
			local fr = UI.resolve(st)
			local clip = UI.clipOf(st)
			local hasRegions = false
			for _, reg in ipairs(st.regions or {}) do if ST[reg].shown then hasRegions = true break end end
			if not fr then
				local p = st.parent and ST[st.parent]
					local underUI, q = false, st
					while q do if q.obj == UIParent then underUI = true break end q = q.parent and ST[q.parent] end
					-- only the outermost unplaced frame under UIParent (pooled frames are not on screen)
					if hasRegions and underUI and (not p or UI.resolve(p)) then add("warn", "no-size", name .. " is shown but has no size or position (its anchors do not resolve)", name, nil) end
			else
				-- Top-level windows: on screen, not covering the core UI.
				if st.parent == UIParent then
					windows[#windows + 1] = { name, fr, st }
					local off = math.max(0, -fr[1]) + math.max(0, fr[3] - UI.W) + math.max(0, -fr[2]) + math.max(0, fr[4] - UI.H)
					if off > 4 and area(fr) > 16 then add("warn", "offscreen", name .. " is partly off the screen", name, fr) end
					if area(fr) > 400 then
						for _, c in ipairs(core) do
							local o = overlap(fr, c[2])
							if o > 0.25 * math.min(area(fr), area(c[2])) and o > 300 then
								add("info", "covers", name .. " covers the " .. c[1] .. " (default position)", name, fr)
							end
						end
					end
				end
				-- Texts.
				local texts = {}
				for _, reg in ipairs(st.regions or {}) do
					local rs = ST[reg]
					local rr = UI.drawn[rs]
					if rs.kind == "FontString" and rr and rs.shown then
						local t = textOf(rs)
						if t and t:match("%S") then
							texts[#texts + 1] = { rs, rr, t }
							local size = (rs.fontSize or 12) * UI.escale(rs)
							if size < 7.5 then add("warn", "tiny-text", ("'%s' is %.1f px high on screen (hard to read)"):format(t:sub(1, 40), size), name, rr) end
							-- Cut off: single line, fixed width, text longer.
							if (rs.w or 0) > 0 or (rs.points and #rs.points >= 2) then
								local tw = UI.measureText and UI.measureText(rs) or 0
								local boxw = rr[3] - rr[1]
								local single = rs.wrap == false or rs.maxLines == 1
								if single and tw > boxw + 1.5 then
									add("warn", "text-cut", ("'%s' is cut off: needs %d px, has %d px"):format(t:sub(1, 48), tw, boxw), name, rr)
								elseif not single and UI.lineHeightNeeded then
									local need = UI.lineHeightNeeded(rs, boxw)
									local boxh = rr[4] - rr[2]
									if (rs.h or 0) > 0 and need > boxh + 2 then
										add("warn", "text-cut", ("'%s' needs %d px of height, has %d px"):format(t:sub(1, 48), need, boxh), name, rr)
									end
								end
							end
							-- Spill outside its frame (unless something clips it).
							local tw = UI.measureText and UI.measureText(rs) or (rr[3] - rr[1])
							local jh = rs.jh or "CENTER"
							local l, r = rr[1], rr[3]
							if (rs.wrap == false) and tw > (rr[3] - rr[1]) then
								-- the game cuts it at the box: no spill beyond the box
							elseif (rs.w or 0) == 0 and not (rs.points and #rs.points >= 2) then
								if jh == "LEFT" then r = l + tw elseif jh == "RIGHT" then l = r - tw end
							end
							local tr = { l, rr[2], r, rr[4] }
							local box = clip and { math.max(fr[1], clip[1]), math.max(fr[2], clip[2]), math.min(fr[3], clip[3]), math.min(fr[4], clip[4]) } or fr
							local out1 = math.max(0, box[1] - tr[1]) + math.max(0, tr[3] - box[3])
							local out2 = math.max(0, box[2] - tr[2]) + math.max(0, tr[4] - box[4])
							if (out1 > 6 or out2 > 6) and not clip and not outsideLabel(rs) and area(fr) > 200 and (st.w or 0) > 30 then
								add("info", "text-spill", ("'%s' reaches %d px outside %s"):format(t:sub(1, 40), math.max(out1, out2), name), name, tr)
							end
						end
					end
				end
				for _, x in ipairs(texts) do allTexts[#allTexts + 1] = { x[1], x[2], x[3], st, topWindow(st) } end
				for i = 1, #texts do
					for j = i + 1, #texts do
						local a, b = texts[i], texts[j]
						local o = overlap(a[2], b[2])
						local small = math.min(area(a[2]), area(b[2]))
						if o > 0.3 * small and o > 30 then
							add("warn", "text-overlap", ("'%s' overlaps '%s' in %s"):format(a[3]:sub(1, 30), b[3]:sub(1, 30), name), name, a[2])
						end
					end
				end
			end
		end
	end
	-- Texts of sibling frames in the same window running into each other
	-- (captions under a row of buttons, for example).
	for i = 1, #allTexts do
		for j = i + 1, #allTexts do
			local a, b = allTexts[i], allTexts[j]
			if a[4] ~= b[4] and a[5] == b[5] then
				-- Measure what is actually drawn, not the box.
				local function inkRect(x)
					local rs, rr = x[1], x[2]
					local tw = math.min(rr[3] - rr[1], UI.measureText(rs))
					local jh = rs.jh or "CENTER"
					local l = jh == "LEFT" and rr[1] or jh == "RIGHT" and rr[3] - tw or (rr[1] + rr[3]) / 2 - tw / 2
					if (rs.w or 0) == 0 and not (rs.points and #rs.points >= 2) then
						tw = UI.measureText(rs)
						l = jh == "LEFT" and rr[1] or jh == "RIGHT" and rr[3] - tw or (rr[1] + rr[3]) / 2 - tw / 2
					end
					return { l, rr[2], l + tw, rr[4] }
				end
				local ra, rb = inkRect(a), inkRect(b)
				local o = overlap(ra, rb)
				if o > 0.15 * math.min(area(ra), area(rb)) and o > 12 then
					add("warn", "text-overlap", ("'%s' runs into '%s' (%s)"):format(a[3]:sub(1, 30), b[3]:sub(1, 30), UI.Name(a[5].obj)), UI.Name(a[5].obj), { math.min(ra[1], rb[1]), math.min(ra[2], rb[2]), math.max(ra[3], rb[3]), math.max(ra[4], rb[4]) })
				end
			end
		end
	end
	-- Two addon windows on top of each other by default.
	for i = 1, #windows do
		for j = i + 1, #windows do
			local a, b = windows[i], windows[j]
			local o = overlap(a[2], b[2])
			if o > 0.4 * math.min(area(a[2]), area(b[2])) and o > 600 and a[3].strata == b[3].strata then
				add("info", "covers", a[1] .. " and " .. b[1] .. " overlap", a[1], a[2])
			end
		end
	end
	-- Everything recorded while running.
	for _, f in ipairs(UI.findings) do
		local sev = ({ error = "error", secret = "warn", protected = "error", gap = "info", global = "warn", event = "error", script = "error", template = "error", frame = "error", atlas = "warn", layout = "warn" })[f.kind] or "info"
		out[#out + 1] = { sev = sev, kind = f.kind, text = f.text .. (f.count > 1 and (" (x" .. f.count .. ")") or ""), frame = "", rect = "", detail = f.detail }
	end
	return out
end

function C.Text()
	local list = C.Run()
	local order = { error = 1, warn = 2, info = 3 }
	table.sort(list, function(a, b) if order[a.sev] ~= order[b.sev] then return order[a.sev] < order[b.sev] end return a.kind < b.kind end)
	local rows = {}
	for _, x in ipairs(list) do rows[#rows + 1] = table.concat({ x.sev, x.kind, x.text, x.frame or "", x.rect or "", (x.detail or ""):gsub("[\30\31]", "") }, "\31") end
	return table.concat(rows, "\30")
end

return C
