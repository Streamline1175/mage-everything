-- ClassEverything: the gathering overlay, a live map of the ground round you
-- drawn over the game world (as action games draw theirs), for herb runs.
--
-- Centred on you, turning with you (or north up), see-through and
-- click-through, it shows:
--   * the loop you follow, each leg as walked (round cliffs where the
--     ground is known), the leg ahead bright with chevrons flowing along
--     the way you should go;
--   * the stops as their herbs' icons, the next one large and pulsing with
--     its name and distance; when it is off the overlay, a pointer at the
--     rim with the yards to go;
--   * every known herb spot near you, dimmed while it regrows after you
--     picked it (with the minutes left), so you can see which spots may be
--     up again;
--   * the ring inside which a stop counts as passed, elite camps and mobs
--     well above you (red), and the drops and stuck places you hit (X);
--   * a header: the next stop, yards and time, loop, herbs picked, gold
--     and gold per hour, time to your gold goal and free bag slots.
-- It shows while you follow a herb route, or all the time as a gathering
-- radar (/ce overlay). It zooms to keep the next stop in view.
local ME = ClassEverything
local Overlay = ME:NewModule("Overlay")
local FX = ME.FX

local function G(name) return rawget(_G, name) end
local function db() return ME.db.overlay end
local Live -- ME.LiveNodes, set at login
local function rdb() return ME.db.routes end
local MEDIA = "Interface\\AddOns\\ClassEverything\\Media\\"

local f, canvas
local acc, zoom = 0, nil -- frame time saved up; the zoom shown (eased)
local grabbing, moving = false, false -- Alt held over it; being dragged
local pools, used = {}, {}
local spotsCache = { map = nil, at = 0, list = {} }

---------------------------------------------------------------------------
-- Pools: lines and textures are reused frame to frame
---------------------------------------------------------------------------
local LAYERS = {
	disc = { "BACKGROUND", 0 }, ring = { "BORDER", 0 }, danger = { "BORDER", 1 },
	shade = { "ARTWORK", 0 }, route = { "ARTWORK", 1 }, ahead = { "ARTWORK", 3 },
	mark = { "ARTWORK", 2 }, dot = { "ARTWORK", 4 }, chev = { "OVERLAY", 0 },
	halo = { "OVERLAY", 1 }, icon = { "OVERLAY", 2 }, me = { "OVERLAY", 4 },
}
local function take(kind, line)
	used[kind] = (used[kind] or 0) + 1
	pools[kind] = pools[kind] or {}
	local o = pools[kind][used[kind]]
	if not o then
		local L = LAYERS[kind] or { "ARTWORK", 0 }
		o = line and canvas:CreateLine(nil, L[1], nil, L[2]) or canvas:CreateTexture(nil, L[1], nil, L[2])
		pools[kind][used[kind]] = o
	end
	o:Show()
	return o
end
local texts = {}
local function text(size)
	used.text = (used.text or 0) + 1
	local t = texts[used.text]
	if not t then
		t = canvas:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		texts[used.text] = t
	end
	FX.Font(t, size or 10, "OUTLINE")
	t:SetTextColor(1, 1, 1)
	t:Show()
	return t
end
local function begin() for k in pairs(used) do used[k] = 0 end end
local function finish()
	for k, list in pairs(pools) do for i = (used[k] or 0) + 1, #list do list[i]:Hide() end end
	for i = (used.text or 0) + 1, #texts do texts[i]:Hide() end
end

---------------------------------------------------------------------------
-- Herb spots near you, and which you picked lately (regrowing)
---------------------------------------------------------------------------
local function picked(map)
	ME.root.picked = ME.root.picked or {}
	ME.root.picked[map] = ME.root.picked[map] or {}
	return ME.root.picked[map]
end
local function spotKey(n) return ("%.4f:%.4f"):format(n.x, n.y) end
-- The overlay is drawn 30 times a second: a loop's keys and its legs'
-- points are made once and kept while the stop and the leg stay the same.
local WEAK = { __mode = "k" }
local stopKeys, legPolys = setmetatable({}, WEAK), setmetatable({}, WEAK)
local function stopKey(s)
	local k = stopKeys[s]
	if not (k and k[2] == s.x and k[3] == s.y) then
		k = { spotKey(s), s.x, s.y }
		stopKeys[s] = k
	end
	return k[1]
end
local function legPoints(route, legs, i)
	local all = legPolys[route]
	if not all then all = {} legPolys[route] = all end
	local e, leg, from, to = all[i], legs and legs[i], route[i], route[i % #route + 1]
	if not (e and e.from == from and e.to == to and e.leg == leg and e.pts == (leg and leg.pts)) then
		e = { from = from, to = to, leg = leg, pts = leg and leg.pts, poly = ME.Routes.LegPoly(route, legs, i) }
		all[i] = e
	end
	return e.poly
end

local function spots(map)
	local now = GetTime()
	local c, kind = spotsCache, ME.Routes:Mode()
	if c.map ~= map or c.kind ~= kind or now - c.at > 5 then
		c.at = now
		-- The kinds the routes gather (herbs, ore or both; ore only with Mining).
		local nodes, stamp = ME.HerbMap:GatherNodes(map, ME.Routes:Kinds())
		local skill = ME.Routes:SkillSum() -- the dots' colours go by it
		-- Worked out again only when the zone's spots or your skill changed.
		if c.map ~= map or c.kind ~= kind or c.stamp ~= stamp or c.skill ~= skill then
			local list, info = {}, {}
			for _, n in ipairs(nodes) do
				local best, bc = n.id, 0
				for id, k in pairs(n.ids or {}) do if k > bc then best, bc = id, k end end
				if best then
					local i = info[best]
					if not i then
						local _, _, icon, r, g, b = ME.Gather.NodeInfo(best)
						i = { icon, r or 0.7, g or 0.7, b or 0.7 }
						info[best] = i
					end
					list[#list + 1] = { x = n.x, y = n.y, id = best, icon = i[1], r = i[2], g = i[3], b = i[4], key = spotKey(n) }
				end
			end
			c.map, c.kind, c.stamp, c.skill, c.list = map, kind, stamp, skill, list
		end
	end
	return c.list
end

-- A pick: the spot you stand at starts regrowing.
local function onPick(id)
	if not ME.Gather.KindOf(id) then return end
	local map, x, y = ME.HerbMap.Here()
	if not map then return end
	local w, h = ME.HerbMap.MapSize(map)
	local best, bd
	for _, s in ipairs(spots(map)) do
		local d = math.sqrt(((s.x - x) * w) ^ 2 + ((s.y - y) * h) ^ 2)
		if d < 30 and (not bd or d < bd) then best, bd = s, d end
	end
	local p = picked(map)
	p[best and best.key or spotKey({ x = x, y = y })] = time()
	-- Old picks go.
	local cutoff = time() - 3600
	for k, t in pairs(p) do if t < cutoff then p[k] = nil end end
end

-- Seconds until a picked spot has likely grown back (0: may be up).
-- Found empty by the live detection counts the same as picked.
local function regrowLeft(map, key)
	local L = ME.LiveNodes
	local e = L and L:EmptyLeft(map, key) or 0
	local t = ME.root.picked and ME.root.picked[map] and ME.root.picked[map][key]
	if not t then return e end
	-- The zone's learned regrowth (LiveNodes), else the setting.
	local regrow = L and L.Regrow and L:Regrow(map) or (tonumber(rdb().respawnMinutes) or 5) * 60
	return math.max(e, t + regrow - time())
end
Overlay.RegrowLeft = regrowLeft

---------------------------------------------------------------------------
-- The frame
---------------------------------------------------------------------------
local function build()
	f = CreateFrame("Frame", "ClassEverythingGatherOverlay", UIParent)
	f:SetFrameStrata("LOW")
	f:EnableMouse(false) -- clicks go through to the world
	ME:MakeMovable(f, "overlay", "Gathering overlay", "CENTER", 0, 10)
	-- Hold Alt over it: drag to move, wheel to zoom, right-click to put it back.
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) if grabbing then moving = true self:StartMoving() end end)
	f:SetScript("OnDragStop", function(self)
		if not moving then return end
		moving = false
		ME.SavePosition(self)
	end)
	f:SetScript("OnMouseUp", function(self, which)
		if which == "RightButton" and grabbing then Overlay:ResetPosition() end
	end)
	f:SetScript("OnMouseWheel", function(_, delta) if grabbing then Overlay:Zoom(-delta * 30, true) end end)
	f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(f.hint, 11, "OUTLINE")
	f.hint:SetPoint("BOTTOM", f, "TOP", 0, 4)
	f.hint:SetText("|cff69ccf0Alt:|r drag to move  -  wheel to zoom  -  right-click to put it back")
	f.hint:Hide()
	canvas = CreateFrame("Frame", nil, f)
	f.canvas = canvas
	canvas:SetAllPoints()
	f.head = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	FX.Font(f.head, 13, "OUTLINE")
	f.head:SetPoint("TOP", f, "BOTTOM", 0, -4)
	f.head:SetJustifyH("CENTER")
	f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(f.sub, 11, "OUTLINE")
	f.sub:SetPoint("TOP", f.head, "BOTTOM", 0, -3)
	f.sub:SetJustifyH("CENTER")
	f.sub:SetTextColor(0.85, 0.85, 0.85)
	-- Smaller / Bigger loop, in the top corners (outside the round map).
	-- Only these two small buttons take clicks; the rest stays click-through.
	local function sizeButton(label, bigger, point, x)
		local b = FX.Button(f, label, 26, 22, { size = 16 })
		b.text:SetJustifyH("CENTER")
		b:SetPoint(point, f, point, x, -2)
		b:SetAlpha(0.75)
		b:SetScript("OnClick", function() ME.Call("overlay resize", ME.Routes.Resize, ME.Routes, bigger) end)
		b:SetScript("OnEnter", function(self)
			self:SetAlpha(1)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(bigger and "Bigger loop" or "Smaller loop")
			GameTooltip:AddLine(bigger and "About a third longer: adds the known spots worth the most for the walking they add (never ones in danger or stops you left out)."
				or "About a quarter shorter: drops the stops worth the least for the walking they cost.", 1, 1, 1, true)
			GameTooltip:AddLine("You keep following; the loop is saved for this zone (Forget in the routes window brings the automatic one back).", 0.7, 0.7, 0.7, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function(self) self:SetAlpha(0.75) GameTooltip:Hide() end)
		b:Hide()
		return b
	end
	f.smaller = sizeButton("-", false, "TOPLEFT", 2)
	f.bigger = sizeButton("+", true, "TOPRIGHT", -2)
	-- Save (keep this loop for the zone) and Stats, in the bottom corners.
	local function cornerButton(label, point, x, onClick, title, tip)
		local b = FX.Button(f, label, 48, 20)
		b.text:SetJustifyH("CENTER")
		b:SetPoint(point, f, point, x, 2)
		b:SetAlpha(0.75)
		b:SetScript("OnClick", onClick)
		b:SetScript("OnEnter", function(self)
			self:SetAlpha(1)
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
			GameTooltip:AddLine(type(title) == "function" and title() or title)
			GameTooltip:AddLine(type(tip) == "function" and tip() or tip, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function(self) self:SetAlpha(0.75) GameTooltip:Hide() end)
		b:Hide()
		return b
	end
	f.save = cornerButton("Save", "BOTTOMLEFT", 2, function() ME.Call("overlay save", ME.Routes.SaveLoop, ME.Routes) Overlay:SyncButtons(true) end,
		function() return ME.Routes:FollowedSaved() and "Saved loop" or "Save loop" end,
		function() return ME.Routes:FollowedSaved() and "This loop is your saved loop for the zone: it stays as it is and opens first next time. Forget in the routes window brings the automatic one back."
			or "Keeps the loop you follow for this zone, as it is: it no longer changes with prices or settings, and opens first next time (also after a reload)." end)
	f.stats = cornerButton("Stats", "BOTTOMRIGHT", -2, function() if ME.RouteStats then ME.RouteStats:Toggle() end end,
		"Route stats", "The run live: the loop you are on, loop times, the herbs you pick and what they bring, and (More) every number kept.")
	zoom = db().yards or 220
	f:SetScript("OnUpdate", ME.Timed("Overlay update", function(self, elapsed)
		-- Alt over the overlay makes it grabbable; otherwise clicks go through.
		local grab = moving or (G("IsAltKeyDown") and IsAltKeyDown() and G("MouseIsOver") and MouseIsOver(self)) and true or false
		if grab ~= grabbing then
			grabbing = grab
			self:EnableMouse(grab)
			if self.EnableMouseWheel then self:EnableMouseWheel(grab) end
			self.hint:SetShown(grab)
		end
		acc = acc + (elapsed or 0)
		if acc < 1 / 30 then return end
		local dt = acc
		acc = 0
		ME.Call("overlay draw", Overlay.Draw, Overlay, dt)
	end))
end

-- The Save button reads "Saved" (green) while the loop you follow is your
-- saved loop for the zone.
local savedWas
function Overlay:SyncButtons(force)
	if not (f and f.save) then return end
	local saved = ME.Routes:FollowedSaved() and true or false
	if saved == savedWas and not force then return end
	savedWas = saved
	f.save.text:SetText(saved and "|cff59ff73Saved|r" or "Save")
end

-- Hidden by hand (/ce overlay) until the next route starts.
local suppressed, wasFollowing = false, false
local function wanted()
	local d = db()
	local following = ME.Routes:Following()
	if following and not wasFollowing then suppressed = false end
	wasFollowing = following
	if suppressed or not d.enabled then return false end
	if not ME.HerbMap.Here() then return false end -- a dungeon, or a cave without a map
	if d.hideCombat and ME.Plain(UnitAffectingCombat("player")) then return false end
	if following then return true end
	return d.always and true or false
end

local shownWas = false
function Overlay:Refresh()
	local on = wanted()
	if on then
		if not f then build() end
		local d = db()
		f:SetSize(d.size or 260, d.size or 260)
		f:SetScale(d.scale or 1)
		f:SetAlpha(d.alpha or 0.9)
		f:Show()
	elseif f then
		f:Hide()
	end
	-- The route arrow and bar make way for it (and come back).
	if on ~= shownWas then
		shownWas = on
		ME.Routes:RefreshHUD()
	end
end

function Overlay:Shown() return f ~= nil and f:IsShown() end

-- /ce overlay: shows it (as a gathering radar when not on a route), or hides it.
function Overlay:Toggle()
	local d = db()
	if self:Shown() then
		d.always, suppressed = false, true
		ME:Print("Gathering overlay hidden (/ce overlay brings it back; it comes back by itself on your next herb route).")
	else
		d.always, d.enabled, suppressed = true, true, false
		ME:Print("Gathering overlay on: herb spots round you, live. /ce overlay hides it; zoom with /ce overlay + and -.")
	end
	self:Refresh()
end

function Overlay:Zoom(delta, quiet)
	local d = db()
	-- From auto zoom: start from what is shown now.
	local from = (d.autoZoom ~= false and zoom) or d.yards or 220
	d.yards = math.floor(math.max(80, math.min(600, from + delta)) + 0.5)
	d.autoZoom = false
	if not quiet then ME:Print(("Gathering overlay: %d yd across the middle to the edge (auto zoom off)."):format(d.yards)) end
end

-- Back to its first place (above the middle of the screen).
function Overlay:ResetPosition()
	ME.db.pos.overlay = nil
	if f then ME:RestorePosition(f, "overlay", "CENTER", 0, 10) end
	ME:Print("Gathering overlay moved back to the middle.")
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local function bagsFree() return ME.Focus.BagsFree() end
Overlay.BagsFree = bagsFree

local function clock(T)
	if T < 60 then return ("%d s"):format(T + 0.5) end
	return ("%d min"):format(T / 60 + 0.5)
end

function Overlay:Draw(dt)
	if not (f and f:IsShown()) then return end
	local map, x, y = ME.HerbMap.Here()
	if not map then f:Hide() return end
	local d = db()
	local clean = d.style ~= 2 -- 1: clean (default), 2: detailed
	local R_ = ME.Routes
	local follow = R_.FollowState()
	if follow and follow.map ~= map then follow = nil end
	local sizing = follow ~= nil and d.sizeButtons ~= false
	if f.bigger:IsShown() ~= sizing then
		f.bigger:SetShown(sizing) f.smaller:SetShown(sizing) f.save:SetShown(sizing) f.stats:SetShown(sizing)
	end
	if sizing then Overlay:SyncButtons() end
	local w, h = ME.HerbMap.MapSize(map)
	local size = d.size or 260
	local half = size / 2
	local square = d.shape == "square"
	local R = half * (square and 0.98 or 0.97)
	local facing = G("GetPlayerFacing") and ME.Plain(GetPlayerFacing())
	local rot = d.rotate ~= false and facing or nil
	local cf, sf = 1, 0
	if rot then cf, sf = math.cos(rot), math.sin(rot) end
	-- Zoom: the next stop kept in view (auto), within 120-450 yd.
	local want = d.yards or 220
	if d.autoZoom ~= false and follow and follow.dist then
		if clean then
			want = math.max(100, math.min(300, follow.dist * 1.15 + 25))
		else
			want = math.max(120, math.min(450, follow.dist * 1.25 + 30))
		end
	end
	-- A herb up in front of you: zoom in on it.
	local up = d.autoZoom ~= false and Live and Live:Chase(map)
	if up then
		local cd = math.sqrt(((up.x - x) * w) ^ 2 + ((up.y - y) * h) ^ 2)
		want = math.max(50, math.min(120, cd * 2.5 + 20))
	end
	zoom = (zoom or want) + (want - (zoom or want)) * math.min(1, (dt or 0.03) * 2.5)
	local yards = zoom
	local k = R / yards
	local function proj(q)
		local e, n = (q.x - x) * w, -(q.y - y) * h
		return (e * cf + n * sf) * k, (-e * sf + n * cf) * k
	end
	local function inView(px, py, pad)
		pad = pad or 0
		if square then return math.abs(px) <= R - pad and math.abs(py) <= R - pad end
		return px * px + py * py <= (R - pad) * (R - pad)
	end
	local clip = R_.ClipSegment
	local function line(kind, ax, ay, bx, by, thick, r, g, b, a)
		local x1, y1, x2, y2 = clip(ax, ay, bx, by, R, square)
		if not x1 then return end
		local l = take(kind, true)
		l:SetThickness(thick)
		l:SetColorTexture(r, g, b, a)
		l:SetStartPoint("CENTER", canvas, x1, y1)
		l:SetEndPoint("CENTER", canvas, x2, y2)
	end
	local function tex(kind, file, sz, px, py, r, g, b, a, rotation)
		local t = take(kind)
		t:SetTexture(file)
		t:SetSize(sz, sz)
		t:ClearAllPoints()
		t:SetPoint("CENTER", canvas, "CENTER", px, py)
		t:SetVertexColor(r or 1, g or 1, b or 1, a or 1)
		t:SetRotation(rotation or 0)
		return t
	end
	local function circle(kind, radius, thick, r, g, b, a, dashed)
		local n = 56
		for i = 0, n - 1 do
			if not dashed or i % 2 == 0 then
				local a1, a2 = i / n * 2 * math.pi, (i + 1) / n * 2 * math.pi
				line(kind, math.cos(a1) * radius, math.sin(a1) * radius, math.cos(a2) * radius, math.sin(a2) * radius, thick, r, g, b, a)
			end
		end
	end
	begin()
	-- Backdrop: a faint disc and rim, so lines read on bright ground.
	if d.backdrop ~= false then
		tex("disc", MEDIA .. "ArrowDisc", size, 0, 0, 0, 0, 0, d.backdropAlpha or 0.22)
	end
	-- A thin rim.
	circle("ring", R - 1, 1, 0.75, 0.9, 1, 0.3)
	-- Compass letters at the rim.
	for _, c in ipairs(clean and { { "N", 0, 1 } } or { { "N", 0, 1 }, { "E", 1, 0 }, { "S", 0, -1 }, { "W", -1, 0 } }) do
		local e, n = c[2], c[3]
		local px, py = (e * cf + n * sf) * (R - 12), (-e * sf + n * cf) * (R - 12)
		local t = text(c[1] == "N" and 12 or 10)
		t:SetText(c[1])
		if c[1] == "N" then t:SetTextColor(1, 0.82, 0.3) else t:SetTextColor(0.75, 0.8, 0.9) end
		t:ClearAllPoints()
		t:SetPoint("CENTER", canvas, "CENTER", px, py)
	end
	-- The ring inside which a stop counts as passed.
	local reach = R_.Reach()
	if reach * k < R - 4 then circle("ring", reach * k, 1, 0.55, 1, 0.65, clean and 0.18 or 0.35, true) end
	-- Danger: elite camps and mobs well above you; drops and stuck places.
	local plan = R_.plan
	local z = plan and plan.z
	-- Each danger area is a thin ring with a faint hatch, both drawn with
	-- lines, which are cut off at the overlay's edge (a filled texture
	-- cannot be, and spilled past it).
	local da = math.max(0, math.min(1, tonumber(d.dangerAlpha) or 0.35))
	if d.danger ~= false and da > 0 and z and z.map == map and z.grid then
		local n, cap = 0, clean and 24 or 60
		for _, th in ipairs(z.grid.threats) do
			if th.t >= z.level + 4 and n < cap then
				local px, py = proj(th)
				local rr = th.r * k
				if inView(px, py, -rr) then
					n = n + 1
					local r, g, b = 1, th.elite and 0.15 or 0.45, 0.1
					local segs = math.max(16, math.min(40, math.floor(rr / 3)))
					local la = math.min(0.9, 0.2 + da * 0.8)
					for i = 0, segs - 1 do
						local a1, a2 = i / segs * 2 * math.pi, (i + 1) / segs * 2 * math.pi
						line("mark", px + math.cos(a1) * rr, py + math.sin(a1) * rr, px + math.cos(a2) * rr, py + math.sin(a2) * rr, 1.5, r, g, b, la)
					end
					if da > 0.01 then
						local step = math.max(6, rr / 12)
						local yy = -rr + step / 2
						while yy < rr do
							local half = math.sqrt(rr * rr - yy * yy)
							line("danger", px - half, py + yy, px + half, py + yy, 2, r, g, b, 0.45 * da)
							yy = yy + step
						end
					end
				end
			end
		end
	end
	local gnd = ME.root.ground and ME.root.ground[map]
	if d.danger ~= false and gnd then
		for kind, list in pairs({ drop = gnd.drops, stuck = gnd.stuck }) do
			for _, m in ipairs(list) do
				local px, py = proj(m)
				-- Clean: only the ones close to you, small.
				local near = not clean or (px * px + py * py) <= (70 * k) ^ 2
				if near and inView(px, py, 6) then
					local r, g, b = 1, 0.25, 0.2
					if kind == "stuck" then r, g, b = 1, 0.6, 0.15 end
					local m_, th, a = 5, 2, 0.9
					if clean then m_, th, a = 3, 1.5, 0.65 end
					line("mark", px - m_, py - m_, px + m_, py + m_, th, r, g, b, a)
					line("mark", px - m_, py + m_, px + m_, py - m_, th, r, g, b, a)
				end
			end
		end
	end
	-- The loop as walked. Clean: the next few stops' legs clear, the rest
	-- of the loop a faint thread.
	-- Only a loop on the map you are on (one in another zone would be drawn
	-- at the wrong place).
	local route, legs, rmap = R_:ShownLegs()
	if rmap ~= map then route, legs = nil, nil end
	local A = math.max(1, d.aheadStops or 3)
	local function stepsAhead(i)
		if not (follow and route) then return 0 end
		return (i - follow.idx) % #route
	end
	if route and #route >= 2 then
		local n = #route
		local nextIdx = follow and follow.idx
		for i = 1, n do
			local poly = legPoints(route, legs, i)
			local into = nextIdx and i % n + 1 == nextIdx
			if not into then
				local faint = clean and follow and stepsAhead(i) >= A - 1
				for j = 1, #poly - 1 do
					local ax, ay = proj(poly[j])
					local bx, by = proj(poly[j + 1])
					if faint then
						line("route", ax, ay, bx, by, 1, 1, 0.82, 0.25, 0.14)
					else
						line("shade", ax, ay, bx, by, 4, 0, 0, 0, 0.3)
						line("route", ax, ay, bx, by, 2, 1, 0.82, 0.25, 0.6)
					end
				end
			end
		end
	end
	-- The way ahead: you -> corners -> next stop, bright, with chevrons.
	local nextStop
	if follow then
		nextStop = follow.route[follow.idx]
		local chain = { { 0, 0 } }
		local pts = R_.CurPts()
		if pts then for j = follow.wp or 1, #pts do chain[#chain + 1] = { proj(pts[j]) } end end
		chain[#chain + 1] = { proj(nextStop) }
		local total = 0
		for j = 1, #chain - 1 do
			local a, b = chain[j], chain[j + 1]
			line("shade", a[1], a[2], b[1], b[2], 6, 0, 0, 0, 0.35)
			line("ahead", a[1], a[2], b[1], b[2], 3, 0.45, 1, 0.6, 0.9)
		end
		if d.chevrons ~= false then
			local GAP = 30
			local phase = (GetTime() * 40) % GAP
			local s0 = 14 -- clear of your own marker
			for j = 1, #chain - 1 do
				local a, b = chain[j], chain[j + 1]
				local dx, dy = b[1] - a[1], b[2] - a[2]
				local len = math.sqrt(dx * dx + dy * dy)
				if len > 0 then
					local ang = math.atan2(-dx, dy)
					local s = (GAP - (total - phase) % GAP) % GAP
					while s < len do
						local px, py = a[1] + dx * s / len, a[2] + dy * s / len
						if total + s > s0 and inView(px, py, 6) and (px - chain[#chain][1]) ^ 2 + (py - chain[#chain][2]) ^ 2 > 14 * 14 then
							tex("chev", MEDIA .. "ArrowFill", 11, px, py, 0.6, 1, 0.7, 0.95, ang)
						end
						s = s + GAP
					end
				end
				total = total + len
			end
		end
	end
	-- Herb spots near you (dimmed while they regrow).
	local onRoute = {}
	for _, s in ipairs(route or {}) do onRoute[stopKey(s)] = true end
	if d.spots ~= false then
		local shown = 0
		for _, s in ipairs(spots(map)) do
			-- Clean, on a route: only spots found up (the radar shows them all).
			local skip = clean and follow and not (Live and Live:UpAgo(map, s.key))
			if not onRoute[s.key] and shown < 250 and not skip then
				local px, py = proj(s)
				if inView(px, py, 4) then
					shown = shown + 1
					local left = regrowLeft(map, s.key)
					if Live and Live:UpAgo(map, s.key) then
						tex("halo", MEDIA .. "ArrowRing", 16, px, py, 0.4, 1, 0.5, 0.9)
						left = -1
					end
					local dot = take("dot")
					dot:SetTexture(MEDIA .. "ArrowDisc")
					dot:SetSize(left > 0 and 5 or 7, left > 0 and 5 or 7)
					dot:ClearAllPoints()
					dot:SetPoint("CENTER", canvas, "CENTER", px, py)
					dot:SetRotation(0)
					if left > 0 then dot:SetVertexColor(0.5, 0.5, 0.5, 0.55)
					elseif left < 0 then dot:SetVertexColor(0.45, 1, 0.55, 1)
					else dot:SetVertexColor(s.r, s.g, s.b, 0.75) end
				end
			end
		end
	end
	-- Stops: their herbs' icons; the next one large, pulsing, named.
	local chasing = Live and Live:Chase(map)
	if route then
		local pulse = 0.5 + 0.5 * math.sin(GetTime() * 4)
		for i, s in ipairs(route) do
			if not s.via then
				local px, py = proj(s)
				local isNext = s == nextStop
				if inView(px, py, isNext and 14 or 8) then
					local left = regrowLeft(map, stopKey(s))
					local upAgo = Live and Live:UpAgo(map, stopKey(s))
					if upAgo then left = 0 end
					-- Clean: stops beyond the next few are small dots.
					local far = clean and follow and not isNext and not upAgo and stepsAhead(i) >= A
					if far then
						local dot = take("dot")
						dot:SetTexture(MEDIA .. "ArrowDisc")
						dot:SetSize(left > 0 and 4 or 6, left > 0 and 4 or 6)
						dot:ClearAllPoints()
						dot:SetPoint("CENTER", canvas, "CENTER", px, py)
						dot:SetRotation(0)
						if left > 0 then dot:SetVertexColor(0.5, 0.5, 0.5, 0.4) else dot:SetVertexColor(1, 0.82, 0.25, 0.45) end
					else
					local sz = isNext and 24 or (clean and 14 or 15)
					local icon = tex("icon", R_.StopIcon(s), sz, px, py, 1, 1, 1, left > 0 and 0.45 or 1)
					icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
					icon:SetDesaturated(left > 0)
					local hr, hg, hb = 1, 0.82, 0.25
					if isNext then hr, hg, hb = 0.45, 1, 0.6 end
					if upAgo then hr, hg, hb = 0.3, 1, 0.4 end
					tex("halo", MEDIA .. "ArrowRing", sz + (isNext and (8 + pulse * 6) or 6), px, py, hr, hg, hb, isNext and (0.55 + 0.4 * pulse) or (clean and not upAgo and 0.35 or 0.7))
					if isNext and d.labels ~= false then
						local t = text(11)
						t:SetText(("%s  |cffffffff%d yd|r"):format(R_.StopName(s), (follow.dist or 0) + 0.5))
						t:SetTextColor(0.55, 1, 0.65)
						t:ClearAllPoints()
						-- Inside the map, and above its icon near the bottom (the
						-- buttons are in the corners there).
						local room = math.max(0, R - (tonumber(ME.Plain(t:GetStringWidth())) or 0) / 2)
						local lx = math.max(-room, math.min(room, px))
						if py - sz / 2 - 20 < 26 - R then t:SetPoint("BOTTOM", canvas, "CENTER", lx, py + sz / 2 + 6)
						else t:SetPoint("TOP", canvas, "CENTER", lx, py - sz / 2 - 6) end
					elseif upAgo and d.labels ~= false and not (chasing and chasing.key == stopKey(s)) then
						local t = text(10)
						t:SetText("UP")
						t:SetTextColor(0.4, 1, 0.5)
						t:ClearAllPoints()
						t:SetPoint("TOP", canvas, "CENTER", px, py - sz / 2 - 2)
					elseif left > 0 and d.labels ~= false then
						local t = text(9)
						t:SetText(("%dm"):format(math.ceil(left / 60)))
						t:SetTextColor(0.8, 0.8, 0.8)
						t:ClearAllPoints()
						t:SetPoint("TOP", canvas, "CENTER", px, py - sz / 2 - 2)
					end
					end
				elseif isNext then
					-- Off the overlay: a pointer at the rim, with the yards.
					local far = square and math.max(math.abs(px), math.abs(py)) or math.sqrt(px * px + py * py)
					local ex, ey = px * (R - 26) / far, py * (R - 26) / far
					tex("chev", MEDIA .. "ArrowFill", 20, ex, ey, 0.45, 1, 0.6, 1, math.atan2(-px, py))
					local t = text(11)
					t:SetText(("%d yd"):format((follow.dist or 0) + 0.5))
					t:SetTextColor(0.55, 1, 0.65)
					t:ClearAllPoints()
					t:SetPoint("CENTER", canvas, "CENTER", ex * 0.8, ey * 0.8)
				end
			end
		end
	end
	-- A herb the game marks in front of you: up, go and pick it.
	local c = Live and Live:Chase(map)
	if c then
		local px, py = proj(c)
		local pulse = 0.5 + 0.5 * math.sin(GetTime() * 6)
		line("shade", 0, 0, px, py, 7, 0, 0, 0, 0.4)
		line("ahead", 0, 0, px, py, 4, 0.3, 1, 0.4, 1)
		if inView(px, py, 10) then
			tex("halo", MEDIA .. "ArrowRing", 30 + pulse * 12, px, py, 0.3, 1, 0.4, 0.6 + 0.4 * pulse)
			local _, _, icon = ME.Gather.NodeInfo(c.id or 0)
			if icon then
				local t = tex("icon", icon, 22, px, py, 1, 1, 1, 1)
				t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
				t:SetDesaturated(false)
			end
			if d.labels ~= false then
				local t = text(12)
				t:SetText("UP  " .. tostring(c.name))
				t:SetTextColor(0.4, 1, 0.5)
				t:ClearAllPoints()
				t:SetPoint("BOTTOM", canvas, "CENTER", px, py + 18)
			end
		end
	end
	-- You.
	tex("me", MEDIA .. "ArrowShadow", 24, 0, 0, 0, 0, 0, 0.7, rot and 0 or (facing or 0))
	tex("me", MEDIA .. "ArrowFill", 20, 0, 0, 1, 1, 1, 1, rot and 0 or (facing or 0))
	finish()
	self:Header(follow, map, yards)
end

-- The lines over the overlay: the next stop, and how the run is going.
function Overlay:Header(follow, map, yards)
	local d = db()
	if d.header == false then f.head:SetText("") f.sub:SetText("") return end
	local money = ME.Value.Money
	local free = bagsFree()
	local bags = free and ("  -  |cff%s%d bag slots|r"):format(free <= 3 and "ff5050" or "bbbbbb", free) or ""
	if follow then
		local s = follow.route[follow.idx]
		local speed = ME.Routes:Speed()
		local c = Live and Live:Chase(map)
		if c then
			local _, x, y = ME.HerbMap.Here()
			local w, h = ME.HerbMap.MapSize(map)
			f.head:SetText(("|cff59ff73UP:|r %s  -  %d yd  -  go and pick it"):format(tostring(c.name), math.sqrt(((c.x - x) * w) ^ 2 + ((c.y - y) * h) ^ 2) + 0.5))
		else
			f.head:SetText(("|cff73ff80Next:|r %s  -  %d yd  -  %s"):format(ME.Routes.StopName(s), (follow.dist or 0) + 0.5, clock((follow.dist or 0) / speed)))
		end
		local mins = math.max(1 / 60, ME.Routes.RunSeconds(follow) / 60)
		local rate = follow.earned / mins * 60
		local goal = (tonumber(rdb().goldGoal) or 0) * 10000
		local eta = ""
		if goal > 0 and rate > 0 then
			local have = (G("GetMoney") and tonumber(ME.Plain(GetMoney()))) or 0
			if have < goal then eta = ("  -  goal in %s"):format(clock((goal - have) / rate * 3600)) else eta = "  -  |cff73ff80goal reached|r" end
		end
		local seen = ""
		if Live and Live:On() and Live:Proven() then
			local st = Live:Status()
			seen = ("  -  |cff73ff80%d up|r / %d empty"):format(st.herbs, st.empties)
		end
		if d.style ~= 2 then
			-- Clean: the essentials; bag slots only when they run low.
			local low = free and free <= 5 and ("  -  |cffff5050%d bag slots|r"):format(free) or ""
			if eta:find("goal reached") then eta = "" end
			f.sub:SetText(("%d/%d  -  %d picked%s  -  %s/h%s%s"):format(follow.idx, #follow.route, follow.found, seen, money(rate), eta, low))
		else
			f.sub:SetText(("Stop %d/%d  -  loop %d  -  %d picked%s  -  %s (%s/h)%s%s"):format(follow.idx, #follow.route, follow.loops + 1, follow.found, seen,
				money(follow.earned), money(rate), eta, bags))
		end
	else
		local w, h = ME.HerbMap.MapSize(map)
		local _, x, y = ME.HerbMap.Here()
		local near, up = 0, 0
		for _, s in ipairs(spots(map)) do
			if math.sqrt(((s.x - x) * w) ^ 2 + ((s.y - y) * h) ^ 2) <= yards then
				near = near + 1
				if regrowLeft(map, s.key) == 0 then up = up + 1 end
			end
		end
		f.head:SetText("|cff73ff80Gathering radar|r")
		f.sub:SetText(("%d %s spots within %d yd (%d not gathered lately)%s"):format(near, ME.Routes.Noun(), yards + 0.5, up, bags))
	end
end

function Overlay:ApplySettings() self:Refresh() end

function Overlay:OnLogin()
	Live = ME.LiveNodes
	-- 1.34.0: smaller by default (340 -> 260 px); a size you picked stays.
	local d = db()
	if not d.sizeMoved then
		if d.size == 340 then d.size = 260 end
		d.sizeMoved = true
	end
	ME:Listen("HERB_LOOTED", onPick)
	ME:Listen("ORE_LOOTED", onPick)
	ME:Listen("PROFESSIONS_CHANGED", function() spotsCache.at = -1e9 end)
	ME.NewTicker(0.5, function() ME.Call("overlay refresh", Overlay.Refresh, Overlay) end)
	ME:On("PLAYER_REGEN_DISABLED", function() Overlay:Refresh() end)
	ME:On("PLAYER_REGEN_ENABLED", function() Overlay:Refresh() end)
end
