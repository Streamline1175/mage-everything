-- Class Everything simulator: the game's widget system, in Lua.
--
-- Frames, textures, font strings, animations and the special widget types
-- (buttons, status bars, sliders, edit boxes, scroll frames, cooldowns,
-- tooltips) behave like the client's: anchors and sizes resolve the same
-- way, strata / levels / layers decide draw order, scale and alpha carry
-- down to children, and mouse input goes to the topmost frame that takes it.
-- Every frame is drawn into a flat command list that the browser paints.
--
-- The client's own API documentation (data/apidocs.json, Forever
-- 1.60.1.70938) decides which methods exist and which accept secret values:
-- a method the client has but this simulator does not is a logged no-op; a
-- method the client does not have is nil, as in the game.
local UI = {}
SIMUI = UI
UI.W, UI.H = 1600, 900

local DOCS = SIMDOCS or { objects = {}, api = {} }
local ST = setmetatable({}, { __mode = "k" }) -- widget -> internal state
UI.state = ST
local frames = {}      -- every frame, in creation order
local seq = 0
local rawtype = type

---------------------------------------------------------------------------
-- Secret values (see world.lua for when the client makes them)
---------------------------------------------------------------------------
local SECRET = {}
UI.SECRET_MT = SECRET
local function issecret(v) return rawtype(v) == "table" and getmetatable(v) == SECRET end
UI.issecret = issecret
local function reveal(v) if issecret(v) then return rawget(v, "v") end return v end
UI.reveal = reveal
function UI.Secret(v)
	if v == nil or issecret(v) then return v end
	return setmetatable({ v = v }, SECRET)
end
local function secretError(what)
	UI.Violation("secret", "attempt to " .. what .. " a secret value")
	error("attempt to " .. what .. " a secret value", 3)
end
SECRET.__add = function() secretError("perform arithmetic on") end
SECRET.__sub = SECRET.__add
SECRET.__mul = SECRET.__add
SECRET.__div = SECRET.__add
SECRET.__mod = SECRET.__add
SECRET.__pow = SECRET.__add
SECRET.__unm = SECRET.__add
SECRET.__lt = function() secretError("compare") end
SECRET.__le = SECRET.__lt
SECRET.__len = function() secretError("get the length of") end
SECRET.__index = function(t, k) if k == "v" then return nil end secretError("index") end
SECRET.__newindex = function() secretError("modify") end
SECRET.__call = function() secretError("call") end
-- Joining text keeps it secret (the client allows this).
SECRET.__concat = function(a, b) return UI.Secret(tostring(reveal(a)) .. tostring(reveal(b))) end
SECRET.__tostring = function(t) return tostring(rawget(t, "v")) end

---------------------------------------------------------------------------
-- Findings: things the checks panel lists
---------------------------------------------------------------------------
UI.findings = {}
local seenFinding = {}
function UI.Violation(kind, text, detail)
	local key = kind .. "|" .. text
	local f = seenFinding[key]
	if f then f.count = f.count + 1 return end
	f = { kind = kind, text = text, detail = detail, count = 1, at = SIMWORLD and SIMWORLD.now or 0 }
	seenFinding[key] = f
	UI.findings[#UI.findings + 1] = f
end
local gapSeen = {}
function UI.ResetFindingKeys()
	for k in pairs(seenFinding) do seenFinding[k] = nil end
	for k in pairs(gapSeen) do gapSeen[k] = nil end
end
function UI.Gap(what)
	if gapSeen[what] then return end
	gapSeen[what] = true
	UI.Violation("gap", "not simulated (no-op): " .. what)
end

---------------------------------------------------------------------------
-- Classes
---------------------------------------------------------------------------
local classes = {}
local function docsFor(names)
	local out = {}
	for _, n in ipairs(names) do
		for m, d in pairs(DOCS.objects[n] or {}) do out[m] = d end
	end
	return out
end

-- A method call: secret arguments only where the client allows them.
local function guard(cls, name, fn, doc)
	if not doc or doc.sa == "AllowedWhenTainted" then return fn end
	return function(self, ...)
		for i = 1, select("#", ...) do
			if issecret((select(i, ...))) then
				UI.Violation("secret", ("%s:%s() was given a secret value (the client refuses this)"):format(cls, name))
				error(("%s:%s(): secret values are not allowed"):format(cls, name), 2)
			end
		end
		return fn(self, ...)
	end
end

local function class(name, parent, docNames, methods)
	local c = { name = name, parent = parent and classes[parent], docs = docsFor(docNames or {}), methods = {} }
	if c.parent then
		for k, v in pairs(c.parent.docs) do if c.docs[k] == nil then c.docs[k] = v end end
	end
	classes[name] = c
	local mt = { __index = function(obj, key)
		local cl = c
		while cl do
			local m = cl.methods[key]
			if m then return m end
			cl = cl.parent
		end
		if rawtype(key) == "string" and c.docs[key] then
			-- The client has this method; the simulator does not model it.
			local stub = function() UI.Gap(name .. ":" .. key) end
			c.methods[key] = stub
			return stub
		end
		return nil
	end }
	c.mt = mt
	for k, fn in pairs(methods or {}) do c.methods[k] = guard(name, k, fn, c.docs[k]) end
	return c
end
UI.class = class
local function define(name, methods)
	local c = classes[name]
	for k, fn in pairs(methods) do c.methods[k] = guard(name, k, fn, c.docs[k]) end
end
UI.define = define

local function new(cls, st)
	local obj = setmetatable({}, classes[cls].mt)
	seq = seq + 1
	st.seq, st.class, st.obj = seq, cls, obj
	ST[obj] = st
	return obj
end
UI.new = new

---------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------
local POINTS = {
	TOPLEFT = { 0, 1 }, TOP = { 0.5, 1 }, TOPRIGHT = { 1, 1 },
	LEFT = { 0, 0.5 }, CENTER = { 0.5, 0.5 }, RIGHT = { 1, 0.5 },
	BOTTOMLEFT = { 0, 0 }, BOTTOM = { 0.5, 0 }, BOTTOMRIGHT = { 1, 0 },
}
UI.POINTS = POINTS
local STRATA = { WORLD = 0, BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
local LAYERS = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4, HIGHLIGHT = 5 }

local frameNo = 0          -- bumps every layout pass
local regVersion = 0       -- bumps when any region changes frame, layer or sublevel
local rects = {}           -- st -> { l, b, r, t } for this pass (nil = unresolved)
local resolving = {}

local function owner(st) return st.frame and ST[st.frame] or st end -- a region's frame

-- Effective scale: own scale times every parent's.
-- While drawing nothing changes, so the walks up the parent chain are
-- remembered for the length of one draw (outside a draw they are not, as
-- scripts may change scale or alpha and read it back at once).
local drawCache
local function escale(st)
	if drawCache then
		local c = drawCache.scale[st]
		if c then return c end
		local s = (st.scale or 1) * (st.animScale or 1)
		if not st.ignoreParentScale then
			-- chain(p) = p.scale * chain(p's parent), stopping after ignoreParentScale.
			local p = st.parent and ST[st.parent]
			if p then
				local chain = drawCache.chain
				local function ch(q)
					local v = chain[q]
					if v then return v end
					v = q.scale or 1
					if not q.ignoreParentScale then local pp = q.parent and ST[q.parent] if pp then v = v * ch(pp) end end
					chain[q] = v
					return v
				end
				s = s * ch(p)
			end
		end
		drawCache.scale[st] = s
		return s
	end
	local s = (st.scale or 1) * (st.animScale or 1)
	local p = st.parent and ST[st.parent]
	if st.ignoreParentScale then return s end
	while p do
		s = s * (p.scale or 1)
		if p.ignoreParentScale then break end
		p = p.parent and ST[p.parent]
	end
	return s
end
UI.escale = escale

local measure -- set by the host: (font, size, text) -> width
local lineCount -- (font, size, text, width) -> lines
-- What the client draws: colour codes, hyperlink markup and escapes removed,
-- textures (|T...|t) replaced by a square of about the font size.
function UI.PlainText(t)
	t = tostring(t)
	if not t:find("|", 1, true) then return t end
	return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|T.-|t", "\226\150\160"):gsub("|A.-|a", "\226\150\160"):gsub("||", "|"))
end
function UI.SetMeasure(m, l)
	measure = m and function(font, size, text) return m(font, size, UI.PlainText(text)) end
	lineCount = l and function(font, size, text, w) return l(font, size, UI.PlainText(text), w) end
end

local function textSize(st)
	local text = reveal(st.text)
	if text == nil or text == "" then return 0, 0 end
	local size = (st.fontSize or 12) * (st.textScale or 1)
	return measure and measure(st.font or "F", size, tostring(text)) or #tostring(text) * size * 0.5, size
end

function UI.measureText(st) local w = textSize(st) return w * escale(st) end
function UI.lineHeightNeeded(st, boxw)
	local text = reveal(st.text)
	if not text or text == "" then return 0 end
	local e = escale(st)
	local size = (st.fontSize or 12) * (st.textScale or 1)
	local lines = lineCount and lineCount(st.font or "F", size, tostring(text), boxw / e) or 1
	if st.maxLines and st.maxLines > 0 then lines = math.min(lines, st.maxLines) end
	return (lines * size * 1.15 + (lines - 1) * (st.spacing or 0)) * e
end

local resolve
local function anchorPos(st, p)
	local rel = p[2]
	local rr
	if rel == nil then
		rr = { 0, 0, UI.W, UI.H }
	else
		local rs = ST[rel]
		if not rs then return nil end
		rr = resolve(rs)
		if not rr then return nil end
	end
	local f = POINTS[p[3]] or POINTS.CENTER
	local e = escale(st)
	local x = rr[1] + (rr[3] - rr[1]) * f[1] + (p[4] or 0) * e
	local y = rr[2] + (rr[4] - rr[2]) * f[2] + (p[5] or 0) * e
	return x, y
end

-- Status bar fill: the bar texture covers the value's share of its frame,
-- like the client (so anything anchored to the fill follows it).
local function barRect(st)
	local bs = ST[st.frame]
	local fr = bs and resolve(bs)
	if not fr then return nil end
	local lo, hi = bs.min or 0, bs.max or 1
	local v = bs.value or 0
	if bs.timer then
		local el = (SIMWORLD.now - bs.timer.start) / math.max(0.001, bs.timer.dur)
		v = bs.timer.dir == 1 and 1 - el or el
		lo, hi = 0, 1
	end
	local frac = hi > lo and math.max(0, math.min(1, (v - lo) / (hi - lo))) or 0
	if bs.orient == "VERTICAL" and bs.reverse then return { fr[1], fr[4] - (fr[4] - fr[2]) * frac, fr[3], fr[4] }
	elseif bs.orient == "VERTICAL" then return { fr[1], fr[2], fr[3], fr[2] + (fr[4] - fr[2]) * frac }
	elseif bs.reverse then return { fr[3] - (fr[3] - fr[1]) * frac, fr[2], fr[3], fr[4] } end
	return { fr[1], fr[2], fr[1] + (fr[3] - fr[1]) * frac, fr[4] }
end

resolve = function(st)
	local cached = rects[st]
	if cached ~= nil then return cached or nil end
	if st.isBar and st.frame and ST[st.frame] and ST[st.frame].bar == st.obj then
		local r = barRect(st)
		rects[st] = r or false
		return r
	end
	if resolving[st] then
		UI.Violation("layout", "anchor loop: " .. UI.Name(st.obj))
		return nil
	end
	resolving[st] = true
	local e = escale(st)
	local w, h = (st.w or 0) * e, (st.h or 0) * e
	local isText = st.kind == "FontString"
	local l, r, b, t, cx, cy
	for _, p in ipairs(st.points or {}) do
		local x, y = anchorPos(st, p)
		if x then
			local f = POINTS[p[1]] or POINTS.CENTER
			if f[1] == 0 then l = x elseif f[1] == 1 then r = x else cx = x end
			if f[2] == 0 then b = y elseif f[2] == 1 then t = y else cy = y end
		end
	end
	if isText and (st.w or 0) == 0 then
		local tw, th = textSize(st)
		if not (l and r) then w = tw * e end
	end
	if not (l and r) and (w == 0 or not w) and st.autoW then w = st.autoW * e end
	if l and r then
		-- both edges
	elseif l then r = l + w
	elseif r then l = r - w
	elseif cx then l, r = cx - w / 2, cx + w / 2 end
	if isText and (st.h or 0) == 0 and l and r then
		local text = reveal(st.text)
		local size = (st.fontSize or 12) * (st.textScale or 1)
		local lines = 1
		if text and text ~= "" and st.wrap ~= false and lineCount then lines = lineCount(st.font or "F", size, tostring(text), (r - l) / e) end
		if st.maxLines and st.maxLines > 0 then lines = math.min(lines, st.maxLines) end
		if not (b and t) then h = (text and text ~= "") and (lines * size * 1.15 + (lines - 1) * (st.spacing or 0)) * e or 0 end
	end
	if b and t then
	elseif b then t = b + h
	elseif t then b = t - h
	elseif cy then b, t = cy - h / 2, cy + h / 2 end
	local rect = false
	if l and r and b and t then
		local dx, dy = st.animX or 0, st.animY or 0
		local o = st.parent and ST[st.parent]
		if drawCache and o then
			local function off(q)
				local v = drawCache.anim[q]
				if v then return v[1], v[2] end
				local x, y = q.animX or 0, q.animY or 0
				local pp = q.parent and ST[q.parent]
				if pp then local a, b = off(pp) x, y = x + a, y + b end
				drawCache.anim[q] = { x, y }
				return x, y
			end
			local a, b = off(o)
			dx, dy = dx + a, dy + b
		else
			while o do
				dx, dy = dx + (o.animX or 0), dy + (o.animY or 0)
				o = o.parent and ST[o.parent]
			end
		end
		rect = { l + dx * e, b + dy * e, r + dx * e, t + dy * e }
	end
	resolving[st] = nil
	rects[st] = rect
	return rect or nil
end
UI.resolve = resolve
-- A region whose place or size comes from a secret value (a status bar's fill,
-- or anything anchored to one): what it says about its size is secret too.
local function anchoringSecret(st, seen)
	seen = seen or {}
	if not st or seen[st] then return false end
	seen[st] = true
	local bs = st.isBar and st.frame and ST[st.frame]
	if bs and bs.bar == st.obj then return bs.valueSecret or bs.minMaxSecret or anchoringSecret(bs, seen) end
	for _, p in ipairs(st.points or {}) do
		if rawtype(p[2]) == "table" and anchoringSecret(ST[p[2]], seen) then return true end
	end
	return false
end
local function sized(self, ...)
	if not anchoringSecret(ST[self]) then return ... end
	local t = { ... }
	for i = 1, #t do t[i] = UI.Secret(t[i]) end
	return unpack(t)
end
function UI.NewPass() frameNo = frameNo + 1; rects = {}; resolving = {} end
function UI.Rect(obj) local st = ST[obj] return st and resolve(st) end

local function visible(st)
	if drawCache then
		local v = drawCache.vis[st]
		if v ~= nil then return v end
		if st.kind ~= "Frame" then v = st.shown and (st.frame and visible(ST[st.frame]) or false)
		else v = st.shown and (not st.parent or not ST[st.parent] or visible(ST[st.parent])) or false end
		drawCache.vis[st] = v
		return v
	end
	local s = st
	if st.kind ~= "Frame" and not st.shown then return false end
	s = st.kind == "Frame" and st or (st.frame and ST[st.frame])
	while s do
		if not s.shown then return false end
		s = s.parent and ST[s.parent]
	end
	return true
end
UI.visible = visible

function UI.Name(obj)
	local st = ST[obj]
	if not st then return tostring(obj) end
	if st.name then return st.name end
	local p = st.frame or st.parent
	local pn = p and ST[p] and (ST[p].name or ST[p].class) or "?"
	return (st.debugName or st.class) .. "<" .. pn .. ">" .. (st.site and (" (" .. st.site:gsub("^ClassEverything[_%a]*/", "") .. ")") or "")
end

---------------------------------------------------------------------------
-- Base methods (every widget)
---------------------------------------------------------------------------
local function S(obj) return ST[obj] end

class("Object", nil, { "SimpleObjectAPI", "SimpleFrameScriptObjectAPI" }, {
	GetName = function(self) return S(self).name end,
	GetDebugName = function(self) return UI.Name(self) end,
	GetObjectType = function(self) return S(self).class end,
	IsObjectType = function(self, t)
		local c = classes[S(self).class]
		while c do if c.name == t then return true end c = c.parent end
		return false
	end,
	GetParent = function(self) local st = S(self) return st.parent or st.frame end,
	IsForbidden = function() return false end,
	IsProtected = function(self) return S(self).protected or false, S(self).protected or false end,
	SetForbidden = function() end,
})

local function setPoint(self, point, rel, relPoint, x, y)
	local st = S(self)
	if rawtype(rel) == "number" then rel, relPoint, x, y = nil, nil, rel, relPoint end
	if rawtype(rel) == "string" then rel = rawget(_G, rel) end
	if rel == nil and rawtype(relPoint) == "number" then x, y, relPoint = relPoint, x, nil end
	point = rawtype(point) == "string" and point:upper() or "CENTER"
	if not POINTS[point] then error("SetPoint: unknown point " .. tostring(point), 2) end
	relPoint = rawtype(relPoint) == "string" and relPoint:upper() or point
	if rel == nil then rel = (st.kind == "Frame" and st.parent) or st.frame or UIParent end
	if rel == self then error("SetPoint: cannot anchor to itself", 2) end
	-- A protected frame may not be moved in combat, nor anchored to an
	-- insecure frame (that would protect the insecure one).
	if st.protected and SIMWORLD and SIMWORLD.inLockdown() then
		UI.Violation("protected", "SetPoint on protected frame " .. UI.Name(self) .. " in combat (blocked)")
		return
	end
	st.points = st.points or {}
	for i, p in ipairs(st.points) do
		if p[1] == point then table.remove(st.points, i) break end
	end
	table.insert(st.points, { point, rel, relPoint, reveal(x) or 0, reveal(y) or 0 })
end

class("ScriptRegion", "Object", { "SimpleScriptRegionAPI", "SimpleScriptRegionResizingAPI", "SimpleRegionAPI", "SimpleAnimatableObjectAPI" }, {
	SetPoint = setPoint,
	ClearAllPoints = function(self)
		local st = S(self)
		if st.protected and SIMWORLD and SIMWORLD.inLockdown() then UI.Violation("protected", "ClearAllPoints on protected " .. UI.Name(self) .. " in combat (blocked)") return end
		st.points = {}
	end,
	ClearPoint = function(self, point)
		local st = S(self)
		for i, p in ipairs(st.points or {}) do if p[1] == point then table.remove(st.points, i) return end end
	end,
	SetAllPoints = function(self, rel)
		local st = S(self)
		if rel == nil or rel == true then rel = (st.kind == "Frame" and st.parent) or st.frame or UIParent end
		st.points = {}
		setPoint(self, "TOPLEFT", rel, "TOPLEFT", 0, 0)
		setPoint(self, "BOTTOMRIGHT", rel, "BOTTOMRIGHT", 0, 0)
	end,
	GetNumPoints = function(self) return #(S(self).points or {}) end,
	GetPoint = function(self, i)
		local p = (S(self).points or {})[i or 1]
		if not p then return nil end
		return p[1], p[2], p[3], p[4], p[5]
	end,
	GetPointByName = function(self, name)
		for _, p in ipairs(S(self).points or {}) do if p[1] == name then return p[1], p[2], p[3], p[4], p[5] end end
	end,
	AdjustPointsOffset = function(self, dx, dy)
		for _, p in ipairs(S(self).points or {}) do p[4], p[5] = p[4] + dx, p[5] + dy end
	end,
	SetSize = function(self, w, h) local st = S(self); st.w, st.h = reveal(w) or 0, reveal(h or w) or 0 end,
	SetWidth = function(self, w) S(self).w = reveal(w) or 0 end,
	SetHeight = function(self, h) S(self).h = reveal(h) or 0 end,
	GetSize = function(self) local w, h = self:GetWidth(), self:GetHeight() return w, h end,
	GetWidth = function(self)
		local st = S(self)
		local r = resolve(st)
		if r then return sized(self, (r[3] - r[1]) / escale(st)) end
		if st.kind == "FontString" and (st.w or 0) == 0 then return (textSize(st)) end
		return st.w or 0
	end,
	GetHeight = function(self)
		local st = S(self)
		local r = resolve(st)
		if r then return sized(self, (r[4] - r[2]) / escale(st)) end
		return st.h or 0
	end,
	GetLeft = function(self) local r = resolve(S(self)) return sized(self, r and r[1] / escale(S(self))) end,
	GetRight = function(self) local r = resolve(S(self)) return sized(self, r and r[3] / escale(S(self))) end,
	GetBottom = function(self) local r = resolve(S(self)) return sized(self, r and r[2] / escale(S(self))) end,
	GetTop = function(self) local r = resolve(S(self)) return sized(self, r and r[4] / escale(S(self))) end,
	GetCenter = function(self)
		local st = S(self) local r = resolve(st)
		if not r then return nil end
		local e = escale(st)
		return sized(self, (r[1] + r[3]) / 2 / e, (r[2] + r[4]) / 2 / e)
	end,
	GetRect = function(self)
		local st = S(self) local r = resolve(st)
		if not r then return nil end
		local e = escale(st)
		return sized(self, r[1] / e, r[2] / e, (r[3] - r[1]) / e, (r[4] - r[2]) / e)
	end,
	GetScaledRect = function(self)
		local r = resolve(S(self))
		if not r then return nil end
		return r[1], r[2], r[3] - r[1], r[4] - r[2]
	end,
	IsRectValid = function(self) return resolve(S(self)) ~= nil end,
	IsAnchoringRestricted = function() return false end,
	Show = function(self) UI.SetShown(self, true) end,
	Hide = function(self) UI.SetShown(self, false) end,
	SetShown = function(self, v) UI.SetShown(self, reveal(v) and true or false) end,
	IsShown = function(self) return S(self).shown and true or false end,
	IsVisible = function(self) return visible(S(self)) end,
	SetAlpha = function(self, a) S(self).alpha = math.max(0, math.min(1, reveal(a) or 1)) end,
	-- Takes a secret boolean: the client picks the alpha without showing it to Lua.
	SetAlphaFromBoolean = function(self, v, a, b)
		local r = reveal(v)
		S(self).alpha = math.max(0, math.min(1, (r and (reveal(a) or 1) or (reveal(b) or 0))))
	end,
	GetAlpha = function(self) return S(self).alpha or 1 end,
	GetEffectiveAlpha = function(self) return UI.EffAlpha(S(self)) end,
	SetIgnoreParentAlpha = function(self, v) S(self).ignoreParentAlpha = v and true or false end,
	IsIgnoringParentAlpha = function(self) return S(self).ignoreParentAlpha or false end,
	SetIgnoreParentScale = function(self, v) S(self).ignoreParentScale = v and true or false end,
	SetScale = function(self, s)
		s = reveal(s) or 1
		if s <= 0 then error("SetScale: scale must be above 0", 2) end
		S(self).scale = s
	end,
	GetScale = function(self) return S(self).scale or 1 end,
	GetEffectiveScale = function(self) return escale(S(self)) end,
	IsMouseOver = function(self, t, b, l, r)
		local rr = resolve(S(self))
		if not rr or not UI.mouseX then return false end
		return UI.mouseX >= rr[1] - (l or 0) and UI.mouseX <= rr[3] + (r or 0) and UI.mouseY >= rr[2] - (b or 0) and UI.mouseY <= rr[4] + (t or 0)
	end,
	IsMouseMotionFocus = function(self) return UI.hover == self end,
	CreateAnimationGroup = function(self, name, template) return UI.NewAnimGroup(self, name) end,
	GetAnimationGroups = function(self) return unpack(S(self).groups or {}) end,
	StopAnimating = function(self) for _, g in ipairs(S(self).groups or {}) do g:Stop() end end,
	SetParentKey = function(self, k) S(self).parentKey = k end,
	GetParentKey = function(self) return S(self).parentKey end,
	SetPassThroughButtons = function() end,
	CanChangeProtectedState = function() return not (SIMWORLD and SIMWORLD.inLockdown()) end,
	SetCollapsesLayout = function() end,
	SetMouseClickEnabled = function(self, v) S(self).mouse = v and true or false end,
	SetMouseMotionEnabled = function(self, v) S(self).motion = v and true or false end,
	EnableMouse = function(self, v) local st = S(self); st.mouse = v and true or false; st.motion = st.mouse end,
	IsMouseEnabled = function(self) return S(self).mouse or false end,
	IsMouseClickEnabled = function(self) return S(self).mouse or false end,
	IsMouseMotionEnabled = function(self) return S(self).motion or S(self).mouse or false end,
	IsDragging = function() return false end,
})

local effAlpha
function UI.EffAlpha(st)
	if drawCache then
		local c = drawCache.alpha[st]
		if c then return c end
		local a = (st.alpha or 1) * (st.animAlpha or 1)
		if not st.ignoreParentAlpha then
			local p = st.kind == "Frame" and st.parent or st.frame
			local ps = p and ST[p]
			if ps then a = a * UI.EffAlpha(ps) end
		end
		drawCache.alpha[st] = a
		return a
	end
	return effAlpha(st)
end
effAlpha = function(st)
	local a = (st.alpha or 1) * (st.animAlpha or 1)
	if st.ignoreParentAlpha then return a end
	local p = st.kind == "Frame" and st.parent or st.frame
	while p do
		local ps = ST[p]
		a = a * (ps.alpha or 1) * (ps.animAlpha or 1)
		if ps.ignoreParentAlpha then break end
		p = ps.parent
	end
	return a
end

---------------------------------------------------------------------------
-- Regions: textures, font strings, masks
---------------------------------------------------------------------------
local function newRegion(frame, cls, kind, layer, sub)
	local fs = S(frame)
	local st = { kind = kind, frame = frame, shown = true, layer = (layer and LAYERS[layer]) and layer or (kind == "FontString" and "OVERLAY" or "ARTWORK"), sub = sub or 0 }
	local obj = new(cls, st)
	fs.regions = fs.regions or {}
	fs.regions[#fs.regions + 1] = obj
	regVersion = regVersion + 1
	return obj
end
UI.newRegion = newRegion

class("Region", "ScriptRegion", {}, {
	GetDrawLayer = function(self) local st = S(self) return st.layer, st.sub end,
	SetDrawLayer = function(self, layer, sub) local st = S(self); st.layer = LAYERS[layer] and layer or st.layer; st.sub = sub or st.sub; regVersion = regVersion + 1 end,
	SetVertexColor = function(self, r, g, b, a) local st = S(self); st.vr, st.vg, st.vb, st.va = reveal(r) or 1, reveal(g) or 1, reveal(b) or 1, reveal(a) or 1 end,
	SetVertexColorFromBoolean = function(self, v, ct, cf)
		local c = reveal(v) and ct or cf
		if c and c.GetRGBA then self:SetVertexColor(c:GetRGBA()) elseif SIMRAWTYPE(c) == "table" then self:SetVertexColor(c.r or 1, c.g or 1, c.b or 1, c.a or 1) end
	end,
	GetVertexColor = function(self) local st = S(self) return st.vr or 1, st.vg or 1, st.vb or 1, st.va or 1 end,
	SetParent = function(self, p) local st = S(self); if p and ST[p] then UI.MoveRegion(self, p) end end,
})
function UI.MoveRegion(region, frame)
	local st = S(region)
	local old = st.frame and S(st.frame)
	if old then for i, r in ipairs(old.regions or {}) do if r == region then table.remove(old.regions, i) break end end end
	st.frame = frame
	local fs = S(frame)
	fs.regions = fs.regions or {}
	fs.regions[#fs.regions + 1] = region
	regVersion = regVersion + 1
end

local function setTexture(self, tex)
	local st = S(self)
	st.color, st.grad, st.atlas = nil, nil, nil
	if tex == nil or tex == "" then st.file = nil return true end
	st.file = rawtype(tex) == "number" and ("fileID:" .. tex) or tostring(tex)
	return true
end
class("TextureBase", "Region", { "SimpleTextureBaseAPI" }, {
	SetTexture = function(self, tex, wrapH, wrapV, filter)
		if rawtype(tex) == "table" then return false end
		return setTexture(self, tex)
	end,
	GetTexture = function(self) local st = S(self) return st.file or (st.color and "color") end,
	GetTextureFilePath = function(self) return S(self).file end,
	GetTextureFileID = function(self) local f = S(self).file return f and tonumber(f:match("^fileID:(%d+)")) end,
	SetColorTexture = function(self, r, g, b, a)
		local st = S(self)
		st.file, st.grad, st.atlas = nil, nil, nil
		st.color = { reveal(r) or 1, reveal(g) or 1, reveal(b) or 1, reveal(a) or 1 }
	end,
	SetGradient = function(self, orient, c1, c2)
		local st = S(self)
		if rawtype(c1) ~= "table" or rawtype(c2) ~= "table" then error("SetGradient: expected colour objects", 2) end
		st.grad = { orient == "HORIZONTAL" and "H" or "V", c1.r or c1[1] or 1, c1.g or c1[2] or 1, c1.b or c1[3] or 1, c1.a or c1[4] or 1,
			c2.r or c2[1] or 1, c2.g or c2[2] or 1, c2.b or c2[3] or 1, c2.a or c2[4] or 1 }
	end,
	SetTexCoord = function(self, a, b, c, d, e, f, g, h)
		local st = S(self)
		if e then st.coords = { a, g, b, d } else st.coords = { a or 0, b or 1, c or 0, d or 1 } end
	end,
	GetTexCoord = function(self) local c = S(self).coords or { 0, 1, 0, 1 } return c[1], c[3], c[1], c[4], c[2], c[3], c[2], c[4] end,
	SetBlendMode = function(self, m) S(self).blend = m end,
	GetBlendMode = function(self) return S(self).blend or "BLEND" end,
	SetDesaturated = function(self, v) S(self).desat = v and true or false end,
	IsDesaturated = function(self) return S(self).desat or false end,
	SetDesaturation = function(self, v) S(self).desat = (reveal(v) or 0) > 0.5 end,
	SetRotation = function(self, rad) S(self).rot = reveal(rad) or 0 end,
	GetRotation = function(self) return S(self).rot or 0 end,
	SetAtlas = function(self, atlas, useSize)
		local st = S(self)
		local info = SIMWORLD and SIMWORLD.atlas(atlas)
		if not info then UI.Violation("atlas", "SetAtlas: atlas not in this client: " .. tostring(atlas)) return false end
		st.file, st.color, st.grad = nil, nil, nil
		st.atlas = atlas
		if useSize then st.w, st.h = info.w or st.w, info.h or st.h end
		return true
	end,
	GetAtlas = function(self) return S(self).atlas end,
	SetHorizTile = function() end, SetVertTile = function() end,
	SetSnapToPixelGrid = function() end, SetTexelSnappingBias = function() end,
	AddMaskTexture = function(self, m) local st = S(self); st.masks = st.masks or {}; st.masks[#st.masks + 1] = m end,
	RemoveMaskTexture = function(self, m) local st = S(self); for i, x in ipairs(st.masks or {}) do if x == m then table.remove(st.masks, i) break end end end,
	GetNumMaskTextures = function(self) return #(S(self).masks or {}) end,
	SetMask = function(self, path) S(self).maskFile = path end,
})
class("Texture", "TextureBase", { "SimpleTextureAPI" }, {})
class("MaskTexture", "TextureBase", { "SimpleMaskTextureAPI" }, {})
class("Line", "TextureBase", { "SimpleLineAPI" }, {
	SetStartPoint = function(self, p, rel, x, y) S(self).lineA = { p, rel, x or 0, y or 0 } end,
	SetEndPoint = function(self, p, rel, x, y) S(self).lineB = { p, rel, x or 0, y or 0 } end,
	GetStartPoint = function(self) local a = S(self).lineA if a then return a[1], a[2], a[3], a[4] end end,
	GetEndPoint = function(self) local b = S(self).lineB if b then return b[1], b[2], b[3], b[4] end end,
	SetThickness = function(self, t) S(self).thick = t end,
})

-- Fonts
local FONT_OBJECTS = {}
local function fontObject(name, size, file, flags, r, g, b)
	local o = new("Font", { kind = "Font", font = file or "F", fontSize = size, flags = flags or "", r = r or 1, g = g or 1, b = b or 1, name = name })
	FONT_OBJECTS[name] = o
	if name then rawset(_G, name, o) end
	return o
end
class("Font", "Object", { "SimpleFontAPI" }, {
	SetFont = function(self, file, size, flags) local st = S(self); st.font, st.fontSize, st.flags = file, size, flags; return true end,
	GetFont = function(self) local st = S(self) return st.font, st.fontSize, st.flags end,
	SetTextColor = function(self, r, g, b) local st = S(self); st.r, st.g, st.b = r, g, b end,
	GetTextColor = function(self) local st = S(self) return st.r, st.g, st.b, 1 end,
	SetFontObject = function(self, o) local s, os = S(self), S(o); if os then s.font, s.fontSize, s.flags = os.font, os.fontSize, os.flags end end,
	SetShadowOffset = function() end, SetShadowColor = function() end, SetJustifyH = function() end, SetJustifyV = function() end,
	SetSpacing = function() end,
	CopyFontObject = function(self, o) self:SetFontObject(o) end,
})
UI.fontObject = fontObject
function UI.CreateFont(name) return fontObject(name, 12, "F") end

local function applyFontObject(st, o)
	local os = rawtype(o) == "string" and S(rawget(_G, o) or {}) or S(o)
	if not os then return end
	st.font, st.fontSize, st.flags = os.font, os.fontSize, os.flags
	if not st.colorSet then st.tr, st.tg, st.tb = os.r, os.g, os.b end
	st.fontObject = o
end
UI.applyFontObject = applyFontObject

class("FontString", "Region", { "SimpleFontStringAPI" }, {
	SetText = function(self, t)
		local st = S(self)
		if t ~= nil and not issecret(t) then t = tostring(t) end
		st.text = t
	end,
	GetText = function(self) return S(self).text end,
	SetFormattedText = function(self, f, ...) S(self).text = string.format(f, ...) end,
	SetFont = function(self, file, size, flags)
		local st = S(self)
		if rawtype(size) ~= "number" or size <= 0 then error("SetFont: bad size", 2) end
		st.font, st.fontSize, st.flags = file, size, flags or ""
		return true
	end,
	GetFont = function(self) local st = S(self) return st.font, st.fontSize, st.flags end,
	SetFontObject = function(self, o) applyFontObject(S(self), o) end,
	GetFontObject = function(self) return S(self).fontObject end,
	SetTextColor = function(self, r, g, b, a) local st = S(self); st.tr, st.tg, st.tb, st.ta, st.colorSet = reveal(r) or 1, reveal(g) or 1, reveal(b) or 1, reveal(a) or 1, true end,
	GetTextColor = function(self) local st = S(self) return st.tr or 1, st.tg or 1, st.tb or 1, st.ta or 1 end,
	SetJustifyH = function(self, j) S(self).jh = j end,
	GetJustifyH = function(self) return S(self).jh or "CENTER" end,
	SetJustifyV = function(self, j) S(self).jv = j end,
	GetJustifyV = function(self) return S(self).jv or "MIDDLE" end,
	SetWordWrap = function(self, v) S(self).wrap = v and true or false end,
	CanWordWrap = function(self) return S(self).wrap ~= false end,
	SetNonSpaceWrap = function() end,
	SetIndentedWordWrap = function() end,
	SetMaxLines = function(self, n) S(self).maxLines = n end,
	GetMaxLines = function(self) return S(self).maxLines or 0 end,
	SetSpacing = function(self, s) S(self).spacing = s end,
	GetSpacing = function(self) return S(self).spacing or 0 end,
	SetShadowOffset = function(self, x, y) S(self).shadow = { x or 0, y or 0 } end,
	GetShadowOffset = function(self) local s = S(self).shadow or { 0, 0 } return s[1], s[2] end,
	SetShadowColor = function(self, r, g, b, a) S(self).shadowColor = { r, g, b, a } end,
	SetTextScale = function(self, s) S(self).textScale = s end,
	GetTextScale = function(self) return S(self).textScale or 1 end,
	SetTextHeight = function(self, h) S(self).fontSize = h end,
	GetStringWidth = function(self) return (textSize(S(self))) end,
	GetUnboundedStringWidth = function(self) return (textSize(S(self))) end,
	GetStringHeight = function(self)
		local st = S(self)
		local r = resolve(st)
		local size = (st.fontSize or 12) * (st.textScale or 1)
		local text = reveal(st.text)
		if not text or text == "" then return 0 end
		local lines = 1
		local width = r and (r[3] - r[1]) / escale(st) or ((st.w or 0) > 0 and st.w or nil)
		if width and lineCount and st.wrap ~= false then lines = lineCount(st.font or "F", size, tostring(text), width) end
		if st.maxLines and st.maxLines > 0 then lines = math.min(lines, st.maxLines) end
		return lines * size * 1.15
	end,
	GetNumLines = function(self)
		local st = S(self) local r = resolve(st)
		local text = reveal(st.text)
		if not text or text == "" then return 0 end
		if not r or not lineCount then return 1 end
		return lineCount(st.font or "F", (st.fontSize or 12), tostring(text), (r[3] - r[1]) / escale(st))
	end,
	IsTruncated = function(self)
		local st = S(self) local r = resolve(st)
		if not r then return false end
		local w = textSize(st)
		return st.wrap == false and w * escale(st) > (r[3] - r[1]) + 0.5
	end,
	SetAlphaGradient = function() end,
})

---------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------
local FRAME_LEVEL_DEFAULT = 0
local function defaultParentLevel(parent)
	local ps = parent and S(parent)
	return ps and (ps.level or 0) + 1 or FRAME_LEVEL_DEFAULT
end

function UI.SetShown(self, on)
	local st = S(self)
	if st.shown == on then return end
	if st.protected and SIMWORLD and SIMWORLD.inLockdown() then
		UI.Violation("protected", (on and "Show" or "Hide") .. " on protected " .. UI.Name(self) .. " in combat (blocked)")
		return
	end
	local was = st.kind == "Frame" and visible(st)
	st.shown = on
	if st.kind == "Frame" then
		local now = visible(st)
		if now ~= was then UI.Propagate(self, now) end
	end
end

-- OnShow / OnHide reach every descendant whose visibility changed.
function UI.Propagate(frame, now)
	local st = S(frame)
	if not st.shown and now then return end
	if now then UI.Fire(frame, "OnShow") else UI.Fire(frame, "OnHide") end
	for _, c in ipairs(st.children or {}) do
		if S(c).shown then UI.Propagate(c, now) end
	end
end

local scriptErrors = 0
function UI.Call(fn, ...)
	local n, args = select("#", ...), { ... }
	local ok, err = xpcall(function() return fn(unpack(args, 1, n)) end, function(e) return debug.traceback(e, 2) end)
	if not ok then
		scriptErrors = scriptErrors + 1
		UI.Violation("error", tostring(err):match("^[^\n]*"), err)
		if SIMHOST and SIMHOST.error then SIMHOST.error(err) end
	end
	return ok, err
end

function UI.Fire(frame, script, ...)
	local st = S(frame)
	local h = st.scripts and st.scripts[script]
	if h then UI.Call(h, frame, ...) end
	local hooks = st.hooks and st.hooks[script]
	if hooks then for _, f in ipairs(hooks) do UI.Call(f, frame, ...) end end
end
function UI.HasHandler(frame, script)
	local st = S(frame)
	return (st.scripts and st.scripts[script]) or (st.hooks and st.hooks[script] and #st.hooks[script] > 0)
end

local events = {}   -- event -> { frame = true, ... } (ordered list below)
local eventOrder = {} -- event -> list of frames
UI.eventOrder = eventOrder
local allEvents = setmetatable({}, { __mode = "k" })
local function register(self, e, units)
	if rawtype(e) ~= "string" then error("RegisterEvent: event name must be a string", 3) end
	if not DOCS.events[e] and not (SIMWORLD and SIMWORLD.extraEvents[e]) then
		UI.Violation("event", "RegisterEvent: no such event in this client: " .. e)
		error("Attempt to register unknown event \"" .. e .. "\"", 3)
	end
	local st = S(self)
	st.events = st.events or {}
	if not st.events[e] then
		eventOrder[e] = eventOrder[e] or {}
		table.insert(eventOrder[e], self)
	end
	st.events[e] = units or true
	return true
end

function UI.Dispatch(event, ...)
	local list = eventOrder[event]
	if list then
		local copy = { unpack(list) }
		for _, f in ipairs(copy) do
			local st = S(f)
			local reg = st.events and st.events[event]
			if reg then
				local pass = true
				if rawtype(reg) == "table" then pass = reg[(...)] or false end
				if pass then UI.Fire(f, "OnEvent", event, ...) end
			end
		end
	end
	for f in pairs(allEvents) do UI.Fire(f, "OnEvent", event, ...) end
end

local SCRIPTS = { OnEvent = 1, OnUpdate = 1, OnShow = 1, OnHide = 1, OnEnter = 1, OnLeave = 1, OnClick = 1, PreClick = 1, PostClick = 1,
	OnMouseDown = 1, OnMouseUp = 1, OnMouseWheel = 1, OnDragStart = 1, OnDragStop = 1, OnReceiveDrag = 1, OnValueChanged = 1, OnMinMaxChanged = 1,
	OnTextChanged = 1, OnEnterPressed = 1, OnEscapePressed = 1, OnTabPressed = 1, OnEditFocusGained = 1, OnEditFocusLost = 1, OnChar = 1,
	OnKeyDown = 1, OnKeyUp = 1, OnSizeChanged = 1, OnLoad = 1, OnCooldownDone = 1, OnTooltipCleared = 1, OnVerticalScroll = 1,
	OnScrollRangeChanged = 1, OnAttributeChanged = 1, OnDoubleClick = 1, OnTooltipSetItem = 1, OnTooltipSetUnit = 1, OnTooltipSetSpell = 1,
	OnHyperlinkClick = 1, OnHyperlinkEnter = 1, OnHyperlinkLeave = 1, OnMouseMotionEnter = 1 }

class("Frame", "ScriptRegion", { "SimpleFrameAPI" }, {
	CreateTexture = function(self, name, layer, template, sub)
		local t = newRegion(self, "Texture", "Texture", layer, sub)
		if name then S(t).name = name; rawset(_G, name, t) end
		return t
	end,
	CreateMaskTexture = function(self, name, layer)
		local t = newRegion(self, "MaskTexture", "MaskTexture", layer)
		S(t).isMask = true
		return t
	end,
	CreateLine = function(self, name, layer) return newRegion(self, "Line", "Line", layer) end,
	CreateFontString = function(self, name, layer, inherits)
		local f = newRegion(self, "FontString", "FontString", layer or "OVERLAY")
		local st = S(f)
		st.font, st.fontSize, st.flags = "F", 12, ""
		if inherits then applyFontObject(st, inherits) end
		if name then st.name = name; rawset(_G, name, f) end
		return f
	end,
	SetScript = function(self, name, fn)
		if not SCRIPTS[name] then
			UI.Violation("script", ("%s:SetScript(\"%s\"): no such script handler"):format(S(self).class, tostring(name)))
			error(("%s doesn't have a \"%s\" script"):format(S(self).class, tostring(name)), 2)
		end
		local st = S(self)
		st.scripts = st.scripts or {}
		st.scripts[name] = fn
	end,
	GetScript = function(self, name) local st = S(self) return st.scripts and st.scripts[name] end,
	HasScript = function(self, name) return SCRIPTS[name] ~= nil end,
	HookScript = function(self, name, fn)
		local st = S(self)
		st.hooks = st.hooks or {}
		st.hooks[name] = st.hooks[name] or {}
		table.insert(st.hooks[name], fn)
	end,
	RegisterEvent = function(self, e) return register(self, e) end,
	RegisterUnitEvent = function(self, e, ...)
		local units = {}
		for i = 1, select("#", ...) do local u = select(i, ...) if u then units[u] = true end end
		return register(self, e, units)
	end,
	UnregisterEvent = function(self, e)
		local st = S(self)
		if st.events then st.events[e] = nil end
		for i, f in ipairs(eventOrder[e] or {}) do if f == self then table.remove(eventOrder[e], i) break end end
	end,
	UnregisterAllEvents = function(self)
		local st = S(self)
		for e in pairs(st.events or {}) do self:UnregisterEvent(e) end
		allEvents[self] = nil
	end,
	RegisterAllEvents = function(self) allEvents[self] = true end,
	IsEventRegistered = function(self, e) local st = S(self) return st.events and st.events[e] and true or false end,
	SetFrameStrata = function(self, s) if STRATA[s] then S(self).strata = s end end,
	GetFrameStrata = function(self)
		local st = S(self)
		while st do if st.strata then return st.strata end st = st.parent and S(st.parent) end
		return "MEDIUM"
	end,
	SetFrameLevel = function(self, l) S(self).level = math.max(0, reveal(l) or 0) end,
	GetFrameLevel = function(self) return S(self).level or 0 end,
	SetFixedFrameStrata = function() end, SetFixedFrameLevel = function() end,
	SetToplevel = function(self, v) S(self).toplevel = v end,
	-- As in the game: the frame goes above every other frame of its strata,
	-- and its children move up with it (they stay above their parent).
	Raise = function(self)
		local st = S(self)
		UI.raiseSeq = (UI.raiseSeq or 0) + 1
		st.raised = UI.raiseSeq
		local strata = self:GetFrameStrata()
		local mine = {}
		local function mark(o) mine[o] = true for _, c in ipairs(S(o).children or {}) do mark(c) end end
		mark(self)
		local top = 0
		for _, f in ipairs(frames) do
			if not mine[f] and f:GetFrameStrata() == strata then top = math.max(top, S(f).level or 0) end
		end
		local delta = top + 1 - (st.level or 0)
		if delta > 0 then for o in pairs(mine) do local so = S(o) so.level = (so.level or 0) + delta end end
	end,
	Lower = function(self) S(self).raised = -1 end,
	EnableMouseWheel = function(self, v) S(self).wheel = v and true or false end,
	IsMouseWheelEnabled = function(self) return S(self).wheel or false end,
	EnableKeyboard = function(self, v) S(self).keyboard = v and true or false end,
	SetPropagateKeyboardInput = function() end,
	SetMovable = function(self, v) S(self).movable = v and true or false end,
	IsMovable = function(self) return S(self).movable or false end,
	SetResizable = function(self, v) S(self).resizable = v end,
	SetResizeBounds = function() end,
	StartMoving = function(self)
		local st = S(self)
		if not st.movable then error("StartMoving: frame is not movable", 2) end
		UI.moving = self
		local r = resolve(st)
		if r then UI.moveOffset = { UI.mouseX - r[1], UI.mouseY - r[4] } end
	end,
	StartSizing = function() end,
	StopMovingOrSizing = function(self) if UI.moving == self then UI.moving = nil end end,
	RegisterForDrag = function(self, ...) S(self).drag = { ... } end,
	SetClampedToScreen = function(self, v) S(self).clamped = v and true or false end,
	IsClampedToScreen = function(self) return S(self).clamped or false end,
	SetClampRectInsets = function() end,
	SetUserPlaced = function(self, v) S(self).userPlaced = v end,
	IsUserPlaced = function(self) return S(self).userPlaced or false end,
	SetDontSavePosition = function() end,
	SetID = function(self, id) S(self).id = id end,
	GetID = function(self) return S(self).id or 0 end,
	SetAttribute = function(self, k, v)
		local st = S(self)
		st.attr = st.attr or {}
		if st.protected and SIMWORLD and SIMWORLD.inLockdown() then UI.Violation("protected", "SetAttribute on protected " .. UI.Name(self) .. " in combat (blocked)") return end
		st.attr[k] = v
		UI.Fire(self, "OnAttributeChanged", k, v)
	end,
	GetAttribute = function(self, k) local st = S(self) return st.attr and st.attr[k] end,
	GetChildren = function(self) return unpack(S(self).children or {}) end,
	GetNumChildren = function(self) return #(S(self).children or {}) end,
	GetRegions = function(self) return unpack(S(self).regions or {}) end,
	GetNumRegions = function(self) return #(S(self).regions or {}) end,
	SetHitRectInsets = function(self, l, r, t, b) S(self).hit = { l or 0, r or 0, t or 0, b or 0 } end,
	GetHitRectInsets = function(self) local h = S(self).hit or { 0, 0, 0, 0 } return h[1], h[2], h[3], h[4] end,
	SetClipsChildren = function(self, v) S(self).clips = v and true or false end,
	DoesClipChildren = function(self) return S(self).clips or false end,
	SetFlattensRenderLayers = function() end,
	SetFrameBuffer = function() end,
	SetParent = function(self, p)
		local st = S(self)
		if p ~= nil and not ST[p] then error("SetParent: not a frame", 2) end
		if st.protected and SIMWORLD and SIMWORLD.inLockdown() then UI.Violation("protected", "SetParent on protected " .. UI.Name(self) .. " in combat (blocked)") return end
		local was = visible(st)
		local old = st.parent and S(st.parent)
		if old then for i, c in ipairs(old.children or {}) do if c == self then table.remove(old.children, i) break end end end
		st.parent = p
		if p then
			local ps = S(p)
			ps.children = ps.children or {}
			ps.children[#ps.children + 1] = self
			if not st.levelSet then st.level = (ps.level or 0) + 1 end
		end
		local now = visible(st)
		if was ~= now then UI.Propagate(self, now) end
	end,
	GetEffectiveScale = function(self) return escale(S(self)) end,
	IsProtected = function(self) return S(self).protected or false, S(self).protected or false end,
	CanChangeAttribute = function() return not (SIMWORLD and SIMWORLD.inLockdown()) end,
	SetHyperlinksEnabled = function() end,
	GetBoundsRect = function(self) return self:GetRect() end,
	SetDrawLayerEnabled = function() end,
	IsKeyboardEnabled = function(self) return S(self).keyboard or false end,
	ExecuteAttribute = function() end,
	SetFrameRef = function() end,
	SetIsFrameBuffer = function() end,
	DisableDrawLayer = function() end, EnableDrawLayer = function() end,
	SetAlphaFromBoolean = function(self, b, t, f) S(self).alpha = reveal(b) and (t or 1) or (f or 0) end,
})

local function newFrame(cls, kind, name, parent, template)
	if parent ~= nil and not ST[parent] then error("CreateFrame: parent is not a frame", 3) end
	parent = parent or nil
	local st = { kind = "Frame", shown = true, parent = parent, name = name }
	local obj = new(cls, st)
	st.level = defaultParentLevel(parent)
	if parent then
		local ps = S(parent)
		ps.children = ps.children or {}
		ps.children[#ps.children + 1] = obj
	end
	frames[#frames + 1] = obj
	if name then rawset(_G, name, obj) end
	return obj
end
UI.newFrame = newFrame
UI.frames = frames

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------
local function buttonTex(self, key, tex, layer)
	local st = S(self)
	local t = st[key]
	if tex == nil then if t then t:Hide() end return end
	if rawtype(tex) == "table" and ST[tex] then
		t = tex
		UI.MoveRegion(t, self)
	else
		t = t or newRegion(self, "Texture", "Texture", layer)
		t:SetTexture(tex)
	end
	S(t).layer = layer
	regVersion = regVersion + 1
	if (S(t).points or {})[1] == nil then t:SetAllPoints(self) end
	t:Show()
	st[key] = t
	return t
end
class("Button", "Frame", { "SimpleButtonAPI" }, {
	SetText = function(self, t)
		local st = S(self)
		if not st.fontString then
			st.fontString = self:CreateFontString(nil, "OVERLAY", st.normalFont or "GameFontNormal")
			st.fontString:SetPoint("CENTER")
		end
		st.fontString:SetText(t)
	end,
	GetText = function(self) local fs = S(self).fontString return fs and fs:GetText() end,
	GetFontString = function(self) return S(self).fontString end,
	SetFontString = function(self, fs) S(self).fontString = fs end,
	SetFormattedText = function(self, f, ...) self:SetText(string.format(f, ...)) end,
	SetNormalFontObject = function(self, o) local st = S(self); st.normalFont = o; if st.fontString then st.fontString:SetFontObject(o) end end,
	SetHighlightFontObject = function() end, SetDisabledFontObject = function() end,
	GetTextWidth = function(self) local fs = S(self).fontString return fs and fs:GetStringWidth() or 0 end,
	SetNormalTexture = function(self, t) return buttonTex(self, "normalTex", t, "ARTWORK") end,
	SetPushedTexture = function(self, t) local x = buttonTex(self, "pushedTex", t, "ARTWORK") if x then x:Hide() end return x end,
	SetHighlightTexture = function(self, t, mode) local x = buttonTex(self, "highlightTex", t, "HIGHLIGHT") if x and mode then x:SetBlendMode(mode) end return x end,
	SetDisabledTexture = function(self, t) local x = buttonTex(self, "disabledTex", t, "ARTWORK") if x then x:Hide() end return x end,
	GetNormalTexture = function(self) return S(self).normalTex end,
	GetPushedTexture = function(self) return S(self).pushedTex end,
	GetHighlightTexture = function(self) return S(self).highlightTex end,
	GetDisabledTexture = function(self) return S(self).disabledTex end,
	SetPushedTextOffset = function() end,
	SetEnabled = function(self, v) S(self).disabled = not v end,
	Enable = function(self) S(self).disabled = false end,
	Disable = function(self) S(self).disabled = true end,
	IsEnabled = function(self) return not S(self).disabled end,
	RegisterForClicks = function(self, ...) local st = S(self); st.clicks = {}; for i = 1, select("#", ...) do st.clicks[select(i, ...)] = true end end,
	RegisterForMouse = function() end,
	Click = function(self, button) UI.Click(self, button or "LeftButton") end,
	LockHighlight = function(self) S(self).lockHL = true end,
	UnlockHighlight = function(self) S(self).lockHL = false end,
	SetButtonState = function(self, s) S(self).btnState = s end,
	GetButtonState = function(self) return S(self).btnState or "NORMAL" end,
	SetMotionScriptsWhileDisabled = function() end,
	SetHighlightLocked = function(self, v) S(self).lockHL = v end,
	ClearNormalTexture = function(self) local t = S(self).normalTex if t then t:Hide() end end,
	ClearHighlightTexture = function(self) local t = S(self).highlightTex if t then t:Hide() end end,
	ClearPushedTexture = function() end, ClearDisabledTexture = function() end,
	SetHighlightAtlas = function(self, a) local t = buttonTex(self, "highlightTex", "", "HIGHLIGHT") t:SetAtlas(a) end,
	SetNormalAtlas = function(self, a) local t = buttonTex(self, "normalTex", "", "ARTWORK") t:SetAtlas(a) end,
	SetPushedAtlas = function() end,
})
class("CheckButton", "Button", { "SimpleCheckboxAPI" }, {
	SetChecked = function(self, v) local st = S(self); st.checked = v and true or false; if st.checkedTex then st.checkedTex:SetShown(st.checked) end end,
	GetChecked = function(self) return S(self).checked or false end,
	SetCheckedTexture = function(self, t) local x = buttonTex(self, "checkedTex", t, "ARTWORK"); if x then x:SetShown(S(self).checked or false) end return x end,
	GetCheckedTexture = function(self) return S(self).checkedTex end,
	SetDisabledCheckedTexture = function() end,
})

---------------------------------------------------------------------------
-- Status bars, sliders
---------------------------------------------------------------------------
class("StatusBar", "Frame", { "SimpleStatusBarAPI" }, {
	SetStatusBarTexture = function(self, tex)
		local st = S(self)
		if rawtype(tex) == "table" and ST[tex] then st.bar = tex; UI.MoveRegion(tex, self)
		else
			st.bar = st.bar or newRegion(self, "Texture", "Texture", "ARTWORK")
			st.bar:SetTexture(tex)
		end
		S(st.bar).isBar = true
		return true
	end,
	GetStatusBarTexture = function(self)
		local st = S(self)
		if not st.bar then st.bar = newRegion(self, "Texture", "Texture", "ARTWORK"); S(st.bar).isBar = true end
		return st.bar
	end,
	SetStatusBarColor = function(self, r, g, b, a) local t = self:GetStatusBarTexture() t:SetVertexColor(r, g, b, a) end,
	GetStatusBarColor = function(self) return self:GetStatusBarTexture():GetVertexColor() end,
	SetMinMaxValues = function(self, a, b)
		local st = S(self)
		st.min, st.max = reveal(a) or 0, reveal(b) or 1
		if st.minMaxSecret == nil then st.minMaxSecret = issecret(a) or issecret(b) end
		UI.Fire(self, "OnMinMaxChanged", a, b)
	end,
	GetMinMaxValues = function(self) local st = S(self) return st.min or 0, st.max or 1 end,
	SetValue = function(self, v, interp)
		local st = S(self)
		st.value = reveal(v) or 0
		st.valueSecret = issecret(v)
		st.timer = nil
		UI.Fire(self, "OnValueChanged", v)
	end,
	GetValue = function(self)
		local st = S(self)
		if st.valueSecret then return UI.Secret(st.value) end
		return st.value or 0
	end,
	SetOrientation = function(self, o) S(self).orient = o end,
	GetOrientation = function(self) return S(self).orient or "HORIZONTAL" end,
	SetReverseFill = function(self, v) S(self).reverse = v and true or false end,
	GetReverseFill = function(self) return S(self).reverse or false end,
	SetFillStyle = function(self, s) S(self).fillStyle = s end,
	SetRotatesTexture = function() end,
	SetStatusBarDesaturated = function() end,
	SetTimerDuration = function(self, dur, interp, dir)
		local st = S(self)
		local d = SIMWORLD and SIMWORLD.durationInfo(dur)
		if not d then error("SetTimerDuration: expected a duration object", 2) end
		st.timer = { start = d.start, dur = d.dur, dir = dir }
		st.min, st.max = 0, 1
	end,
	ClearTimerDuration = function(self) S(self).timer = nil end,
	SetToTargetValue = function() end,
})
class("Slider", "Frame", { "SimpleSliderAPI" }, {
	SetOrientation = function(self, o) S(self).orient = o end,
	GetOrientation = function(self) return S(self).orient or "HORIZONTAL" end,
	SetMinMaxValues = function(self, a, b)
		local st = S(self)
		st.min, st.max = a or 0, b or 1
		if st.value then st.value = math.max(st.min, math.min(st.max, st.value)) end
	end,
	GetMinMaxValues = function(self) local st = S(self) return st.min or 0, st.max or 1 end,
	SetValue = function(self, v, byUser)
		local st = S(self)
		v = math.max(st.min or 0, math.min(st.max or 1, reveal(v) or 0))
		if st.step and st.obey and st.step > 0 then v = (st.min or 0) + math.floor((v - (st.min or 0)) / st.step + 0.5) * st.step end
		local changed = st.value ~= v
		st.value = v
		if changed then UI.Fire(self, "OnValueChanged", v, byUser and true or false) end
	end,
	GetValue = function(self) return S(self).value or S(self).min or 0 end,
	SetValueStep = function(self, s) S(self).step = s end,
	GetValueStep = function(self) return S(self).step or 0 end,
	SetObeyStepOnDrag = function(self, v) S(self).obey = v end,
	SetStepsPerPage = function() end,
	SetThumbTexture = function(self, t)
		local st = S(self)
		if rawtype(t) == "table" and ST[t] then st.thumb = t; UI.MoveRegion(t, self)
		else st.thumb = st.thumb or newRegion(self, "Texture", "Texture", "OVERLAY"); st.thumb:SetTexture(t) end
		return st.thumb
	end,
	GetThumbTexture = function(self) return S(self).thumb end,
	SetEnabled = function(self, v) S(self).disabled = not v end,
	Enable = function(self) S(self).disabled = false end,
	Disable = function(self) S(self).disabled = true end,
	IsEnabled = function(self) return not S(self).disabled end,
})

---------------------------------------------------------------------------
-- Edit boxes, scroll frames
---------------------------------------------------------------------------
class("EditBox", "Frame", { "SimpleEditBoxAPI" }, {
	SetText = function(self, t)
		local st = S(self)
		t = tostring(reveal(t) or "")
		if st.maxLetters and st.maxLetters > 0 then t = t:sub(1, st.maxLetters) end
		st.text = t
		st.cursor = #t
		UI.Fire(self, "OnTextChanged", false)
	end,
	GetText = function(self) return S(self).text or "" end,
	GetNumber = function(self) return tonumber(S(self).text or "") or 0 end,
	SetNumber = function(self, n) self:SetText(tostring(n)) end,
	Insert = function(self, t)
		local st = S(self)
		st.text = (st.text or "") .. tostring(t)
		st.cursor = #st.text
		UI.Fire(self, "OnTextChanged", false)
	end,
	SetFontObject = function(self, o) applyFontObject(S(self), o) end,
	GetFontObject = function(self) return S(self).fontObject end,
	SetFont = function(self, f, s, fl) local st = S(self); st.font, st.fontSize, st.flags = f, s, fl; return true end,
	GetFont = function(self) local st = S(self) return st.font, st.fontSize, st.flags end,
	SetTextColor = function(self, r, g, b) local st = S(self); st.tr, st.tg, st.tb = r, g, b end,
	SetAutoFocus = function(self, v) S(self).autoFocus = v end,
	SetFocus = function(self) UI.SetFocus(self) end,
	ClearFocus = function(self) if UI.focus == self then UI.SetFocus(nil) end end,
	HasFocus = function(self) return UI.focus == self end,
	HighlightText = function(self) S(self).highlight = true end,
	SetMultiLine = function(self, v) S(self).multi = v end,
	IsMultiLine = function(self) return S(self).multi or false end,
	SetMaxLetters = function(self, n) S(self).maxLetters = n end,
	GetMaxLetters = function(self) return S(self).maxLetters or 0 end,
	SetNumeric = function(self, v) S(self).numeric = v end,
	SetTextInsets = function(self, l, r, t, b) S(self).insets = { l or 0, r or 0, t or 0, b or 0 } end,
	SetCursorPosition = function(self, p) S(self).cursor = p end,
	GetCursorPosition = function(self) return S(self).cursor or 0 end,
	SetJustifyH = function(self, j) S(self).jh = j end,
	SetJustifyV = function(self, j) S(self).jv = j end,
	SetCountInvisibleLetters = function() end,
	SetBlinkSpeed = function() end, SetHistoryLines = function() end, AddHistoryLine = function() end,
	SetEnabled = function(self, v) S(self).disabled = not v end,
	Enable = function(self) S(self).disabled = false end,
	Disable = function(self) S(self).disabled = true end,
	IsEnabled = function(self) return not S(self).disabled end,
	SetSpacing = function() end,
	SetShadowOffset = function() end,
})
function UI.SetFocus(box)
	local old = UI.focus
	if old == box then return end
	UI.focus = box
	if old then UI.Fire(old, "OnEditFocusLost") end
	if box then UI.Fire(box, "OnEditFocusGained") end
end

class("ScrollFrame", "Frame", { "SimpleScrollFrameAPI" }, {
	SetScrollChild = function(self, child)
		local st = S(self)
		st.child = child
		local cs = S(child)
		if cs.parent ~= self then child:SetParent(self) end
		cs.points = {}
		setPoint(child, "TOPLEFT", self, "TOPLEFT", 0, 0)
		st.clips = true
	end,
	GetScrollChild = function(self) return S(self).child end,
	SetVerticalScroll = function(self, v)
		local st = S(self)
		st.vscroll = math.max(0, math.min(reveal(v) or 0, self:GetVerticalScrollRange()))
		local c = st.child
		if c then local cs = S(c); cs.points = {}; setPoint(c, "TOPLEFT", self, "TOPLEFT", -(st.hscroll or 0), st.vscroll) end
		UI.Fire(self, "OnVerticalScroll", st.vscroll)
	end,
	GetVerticalScroll = function(self) return S(self).vscroll or 0 end,
	SetHorizontalScroll = function(self, v) S(self).hscroll = v end,
	GetHorizontalScroll = function(self) return S(self).hscroll or 0 end,
	GetVerticalScrollRange = function(self)
		local st = S(self)
		if not st.child then return 0 end
		return math.max(0, (S(st.child).h or 0) - self:GetHeight())
	end,
	GetHorizontalScrollRange = function() return 0 end,
	UpdateScrollChildRect = function() end,
})

---------------------------------------------------------------------------
-- Cooldowns
---------------------------------------------------------------------------
class("Cooldown", "Frame", { "FrameAPICooldown" }, {
	SetCooldown = function(self, start, dur, modRate)
		local st = S(self)
		start, dur = reveal(start), reveal(dur)
		if rawtype(start) ~= "number" or rawtype(dur) ~= "number" then error("SetCooldown: numbers expected", 2) end
		if dur <= 0 then st.cd = nil return end
		st.cd = { start = start, dur = dur }
	end,
	SetCooldownDuration = function(self, dur) S(self).cd = { start = SIMWORLD.now, dur = reveal(dur) or 0 } end,
	SetCooldownFromDurationObject = function(self, d, clearIfZero)
		local info = SIMWORLD and SIMWORLD.durationInfo(d)
		if not info then error("SetCooldownFromDurationObject: expected a duration object", 2) end
		if info.dur <= 0 then S(self).cd = nil else S(self).cd = { start = info.start, dur = info.dur } end
	end,
	Clear = function(self) S(self).cd = nil end,
	GetCooldownTimes = function(self) local c = S(self).cd if not c then return 0, 0 end return c.start * 1000, c.dur * 1000 end,
	GetCooldownDuration = function(self) local c = S(self).cd return c and c.dur * 1000 or 0 end,
	SetDrawEdge = function() end, SetDrawSwipe = function(self, v) S(self).noSwipe = not v end, SetDrawBling = function() end,
	SetSwipeColor = function(self, r, g, b, a) S(self).swipe = { r, g, b, a } end,
	SetSwipeTexture = function() end, SetEdgeTexture = function() end, SetBlingTexture = function() end,
	SetReverse = function(self, v) S(self).reverseCd = v end,
	SetHideCountdownNumbers = function(self, v) S(self).hideNumbers = v end,
	SetCountdownFont = function() end, SetUseCircularEdge = function() end,
	Pause = function() end, Resume = function() end, IsPaused = function() return false end,
	SetCooldownUNIX = function() end,
	SetMinimumCountdownDuration = function() end,
	SetCountdownAbbrevThreshold = function() end,
})

---------------------------------------------------------------------------
-- Animations
---------------------------------------------------------------------------
local playing = {}
UI.playing = playing
class("AnimationGroup", "Object", { "SimpleAnimGroupAPI" }, {
	CreateAnimation = function(self, kind, name, template)
		local st = S(self)
		kind = kind or "Animation"
		local known = { Alpha = 1, Translation = 1, Scale = 1, Rotation = 1, Animation = 1, Path = 1, LineScale = 1, LineTranslation = 1,
			VertexColor = 1, TextureCoordTranslation = 1, FlipBook = 1 }
		if not known[kind] then error("CreateAnimation: unknown type " .. tostring(kind), 2) end
		local cls = classes["Anim" .. kind] and ("Anim" .. kind) or "Anim"
		local a = new(cls, { kind = "Anim", type = kind, group = self, dur = 0, order = 1, delay = 0, endDelay = 0, target = st.target })
		st.anims[#st.anims + 1] = a
		return a
	end,
	Play = function(self, reverse)
		local st = S(self)
		st.playing, st.t, st.reverse = true, 0, reverse
		playing[self] = true
		UI.Fire(self, "OnPlay")
	end,
	Restart = function(self) self:Stop() self:Play() end,
	Stop = function(self)
		local st = S(self)
		if not st.playing then return end
		st.playing = false
		playing[self] = nil
		UI.ApplyAnim(self, nil)
		UI.Fire(self, "OnStop")
	end,
	Finish = function(self)
		local st = S(self)
		if st.playing then UI.FinishAnim(self) end
	end,
	Pause = function(self) S(self).paused = true end,
	IsPlaying = function(self) return S(self).playing or false end,
	IsPaused = function(self) return S(self).paused or false end,
	IsDone = function(self) return not S(self).playing end,
	SetLooping = function(self, l) S(self).looping = l end,
	GetLooping = function(self) return S(self).looping or "NONE" end,
	SetToFinalAlpha = function(self, v) S(self).finalAlpha = v end,
	GetAnimations = function(self) return unpack(S(self).anims) end,
	SetScript = function(self, name, fn) local st = S(self); st.scripts = st.scripts or {}; st.scripts[name] = fn end,
	GetScript = function(self, name) local st = S(self) return st.scripts and st.scripts[name] end,
	HookScript = function(self, name, fn) local st = S(self); st.hooks = st.hooks or {}; st.hooks[name] = st.hooks[name] or {}; table.insert(st.hooks[name], fn) end,
	GetParent = function(self) return S(self).target end,
	SetPlaying = function(self, v) if v then self:Play() else self:Stop() end end,
	GetDuration = function(self) return UI.GroupDuration(S(self)) end,
	GetProgress = function(self) local st = S(self) local d = UI.GroupDuration(st) return d > 0 and math.min(1, (st.t or 0) / d) or 0 end,
	GetElapsed = function(self) return S(self).t or 0 end,
	SetAnimationSpeedMultiplier = function() end,
})
function UI.NewAnimGroup(target, name)
	local ts = S(target)
	local g = new("AnimationGroup", { kind = "AnimGroup", target = target, anims = {}, name = name })
	ts.groups = ts.groups or {}
	ts.groups[#ts.groups + 1] = g
	return g
end

class("Anim", "Object", { "SimpleAnimAPI" }, {
	SetDuration = function(self, d) S(self).dur = math.max(0, d or 0) end,
	GetDuration = function(self) return S(self).dur end,
	SetOrder = function(self, o) S(self).order = o or 1 end,
	GetOrder = function(self) return S(self).order end,
	SetStartDelay = function(self, d) S(self).delay = d or 0 end,
	SetEndDelay = function(self, d) S(self).endDelay = d or 0 end,
	SetSmoothing = function(self, s) S(self).smooth = s end,
	SetSmoothProgress = function() end,
	SetTarget = function(self, t) S(self).target = t end,
	SetTargetKey = function() end, SetChildKey = function() end,
	SetTargetName = function(self, n) S(self).target = rawget(_G, n) end,
	GetTarget = function(self) return S(self).target end,
	SetScript = function(self, name, fn) local st = S(self); st.scripts = st.scripts or {}; st.scripts[name] = fn end,
	GetScript = function(self, name) local st = S(self) return st.scripts and st.scripts[name] end,
	GetParent = function(self) return S(self).group end,
	GetRegionParent = function(self) return S(self).target end,
	Play = function(self) S(S(self).group).obj:Play() end,
	Stop = function(self) S(S(self).group).obj:Stop() end,
	IsPlaying = function(self) return S(S(self).group).playing or false end,
	GetProgress = function(self) return S(self).progress or 0 end,
	GetSmoothProgress = function(self) return S(self).progress or 0 end,
})
class("AnimAlpha", "Anim", { "SimpleAnimAlphaAPI" }, {
	SetFromAlpha = function(self, a) S(self).from = a end,
	SetToAlpha = function(self, a) S(self).to = a end,
	GetFromAlpha = function(self) return S(self).from or 0 end,
	GetToAlpha = function(self) return S(self).to or 0 end,
	SetChange = function(self, c) S(self).change = c end,
})
class("AnimTranslation", "Anim", { "SimpleAnimTranslationAPI" }, {
	SetOffset = function(self, x, y) local st = S(self); st.dx, st.dy = x or 0, y or 0 end,
	GetOffset = function(self) local st = S(self) return st.dx or 0, st.dy or 0 end,
})
class("AnimScale", "Anim", { "SimpleAnimScaleAPI" }, {
	SetScale = function(self, x, y) local st = S(self); st.fromX, st.fromY, st.toX, st.toY = 1, 1, x, y end,
	SetScaleFrom = function(self, x, y) local st = S(self); st.fromX, st.fromY = x, y end,
	SetScaleTo = function(self, x, y) local st = S(self); st.toX, st.toY = x, y end,
	SetFromScale = function(self, x, y) local st = S(self); st.fromX, st.fromY = x, y end,
	SetToScale = function(self, x, y) local st = S(self); st.toX, st.toY = x, y end,
	SetOrigin = function(self, p, x, y) S(self).origin = { p, x or 0, y or 0 } end,
})
class("AnimRotation", "Anim", { "SimpleAnimRotationAPI" }, {
	SetDegrees = function(self, d) S(self).deg = d end,
	GetDegrees = function(self) return S(self).deg or 0 end,
	SetRadians = function(self, r) S(self).deg = math.deg(r) end,
	SetOrigin = function(self, p, x, y) S(self).origin = { p, x or 0, y or 0 } end,
})
class("AnimVertexColor", "Anim", { "SimpleAnimVertexColorAPI" }, {
	SetStartColor = function() end, SetEndColor = function() end,
})
class("AnimPath", "Anim", { "SimpleAnimPathAPI" }, { CreateControlPoint = function() return new("Object", {}) end, SetCurveType = function() end })
class("AnimTextureCoordTranslation", "Anim", { "SimpleAnimTextureCoordTranslationAPI" }, { SetOffset = function() end })
class("AnimFlipBook", "Anim", { "SimpleAnimFlipBookAPI" }, {
	SetFlipBookRows = function() end, SetFlipBookColumns = function() end, SetFlipBookFrames = function() end,
	SetFlipBookFrameWidth = function() end, SetFlipBookFrameHeight = function() end,
})

local function smooth(p, s)
	if s == "IN" then return p * p end
	if s == "OUT" then return 1 - (1 - p) * (1 - p) end
	if s == "IN_OUT" then return p < 0.5 and 2 * p * p or 1 - (-2 * p + 2) ^ 2 / 2 end
	return p
end
function UI.GroupDuration(st)
	local orders = {}
	for _, a in ipairs(st.anims) do
		local as = S(a)
		local d = as.delay + as.dur + as.endDelay
		orders[as.order] = math.max(orders[as.order] or 0, d)
	end
	local total = 0
	for _, d in pairs(orders) do total = total + d end
	return total
end

-- Applies a group's effect at time t (nil clears it).
function UI.ApplyAnim(g, t)
	local gs = S(g)
	local effects = {}
	if t then
		-- Start time of each order.
		local orders, keys = {}, {}
		for _, a in ipairs(gs.anims) do
			local as = S(a)
			if not orders[as.order] then orders[as.order] = 0; keys[#keys + 1] = as.order end
			orders[as.order] = math.max(orders[as.order], as.delay + as.dur + as.endDelay)
		end
		table.sort(keys)
		local startOf, acc = {}, 0
		for _, k in ipairs(keys) do startOf[k] = acc; acc = acc + orders[k] end
		for _, a in ipairs(gs.anims) do
			local as = S(a)
			local local_t = t - startOf[as.order] - as.delay
			local p
			if local_t < 0 then p = nil elseif as.dur <= 0 then p = 1 else p = math.min(1, local_t / as.dur) end
			-- Effects of earlier orders persist; later ones not yet started
			-- still apply their starting value for alpha (like the client).
			local target = as.target or gs.target
			local ts = S(target)
			if ts then
				local e = effects[target] or { alpha = nil, x = 0, y = 0, scale = 1, rot = 0 }
				effects[target] = e
				local sp = p and smooth(p, as.smooth) or 0
				as.progress = p or 0
				if as.type == "Alpha" then
					local from = as.from or 1
					local to = as.to or (as.change and from + as.change) or 1
					if p or startOf[as.order] <= t then e.alpha = from + (to - from) * sp
					elseif e.alpha == nil and as.order == keys[1] then e.alpha = from end
				elseif as.type == "Translation" and p then
					e.x, e.y = e.x + (as.dx or 0) * sp, e.y + (as.dy or 0) * sp
				elseif as.type == "Scale" and p then
					local fx = as.fromX or 1
					local tx = as.toX or 1
					e.scale = e.scale * (fx + (tx - fx) * sp)
				elseif as.type == "Rotation" and p then
					e.rot = e.rot + math.rad(as.deg or 0) * sp
				end
			end
		end
	end
	-- Write onto the targets.
	local touched = gs.touched or {}
	for target in pairs(touched) do
		local ts = S(target)
		if ts and not effects[target] then ts.animAlpha, ts.animX, ts.animY, ts.animScale, ts.animRot = nil, nil, nil, nil, nil end
	end
	gs.touched = {}
	for target, e in pairs(effects) do
		local ts = S(target)
		ts.animAlpha = e.alpha
		ts.animX, ts.animY = e.x ~= 0 and e.x or nil, e.y ~= 0 and e.y or nil
		ts.animScale = e.scale ~= 1 and e.scale or nil
		ts.animRot = e.rot ~= 0 and e.rot or nil
		gs.touched[target] = true
	end
end

function UI.FinishAnim(g)
	local gs = S(g)
	local finalAlpha
	if gs.finalAlpha then
		for _, a in ipairs(gs.anims) do local as = S(a) if as.type == "Alpha" then finalAlpha = as.to end end
	end
	gs.playing = false
	playing[g] = nil
	UI.ApplyAnim(g, nil)
	if finalAlpha then g:GetParent():SetAlpha(finalAlpha) end
	UI.Fire(g, "OnFinished", false)
	for _, a in ipairs(gs.anims) do UI.Fire(a, "OnFinished", false) end
end

function UI.TickAnims(dt)
	for g in pairs(playing) do
		local gs = S(g)
		if gs.playing and not gs.paused then
			gs.t = (gs.t or 0) + dt
			local d = UI.GroupDuration(gs)
			if gs.t >= d then
				if gs.looping == "REPEAT" then gs.t = d > 0 and gs.t % d or 0; UI.Fire(g, "OnLoop", "FORWARD")
				elseif gs.looping == "BOUNCE" then gs.t = d > 0 and gs.t % d or 0; gs.bounce = not gs.bounce; UI.Fire(g, "OnLoop", gs.bounce and "REVERSE" or "FORWARD")
				else UI.FinishAnim(g) end
			end
			if gs.playing then UI.ApplyAnim(g, gs.bounce and (d - gs.t) or gs.t) end
		end
	end
end

-- Generic Fire for objects that keep scripts in their state (groups, anims).
local fire0 = UI.Fire
function UI.Fire(obj, script, ...) return fire0(obj, script, ...) end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local US, RS = "\31", "\30"
-- Hot path (every field of every draw record): plain arithmetic, no format.
local floor, tostr = math.floor, tostring
-- Integers only (short, exact strings): pixels in tenths, colours,
-- alpha and texture coords in thousandths; the page scales them back.
-- math.tointeger (Lua 5.3, where present) makes them true integers, which format
-- fast; plain Lua 5.1 formats whole floats fast anyway.
local toint = rawget(math, "tointeger") or function(v) return v end
local function num(v) return "" .. (toint(floor(v * 10 + 0.5)) or 0) end
local function col(v)
	if v == nil or v == 1 then return "1000" elseif v == 0 then return "0" end
	return "" .. (toint(floor(v * 1000 + 0.5)) or 0)
end

-- The game draws frames by strata, then level, then creation order.
local function strataOf(st)
	if drawCache then
		local v = drawCache.strata[st]
		if v then return v end
		v = st.strata or (st.parent and ST[st.parent] and strataOf(ST[st.parent])) or "MEDIUM"
		drawCache.strata[st] = v
		return v
	end
	local s = st
	while s do if s.strata then return s.strata end s = s.parent and ST[s.parent] end
	return "MEDIUM"
end
local function sortKey(st)
	local strata = strataOf(st)
	return (STRATA[strata or "MEDIUM"] or 3), (st.level or 0), (st.raised or 0), st.seq
end
UI.sortKey = sortKey

local function clipOf(st)
	local c
	local p = st.parent and ST[st.parent]
	while p do
		if p.clips then
			local r = resolve(p)
			if r then
				if c then c = { math.max(c[1], r[1]), math.max(c[2], r[2]), math.min(c[3], r[3]), math.min(c[4], r[4]) }
				else c = { r[1], r[2], r[3], r[4] } end
			end
		end
		p = p.parent and ST[p.parent]
	end
	return c
end
UI.clipOf = clipOf

local drawn = {} -- region st -> drawn rect, for the checks
UI.drawn = drawn

function UI.VisibleFrames()
	local list = {}
	for _, f in ipairs(frames) do
		local st = ST[f]
		if visible(st) then list[#list + 1] = st end
	end
	-- One number per frame (strata, level, raise, creation order), computed once.
	local key = {}
	for _, st in ipairs(list) do
		local a1, a2, a3, a4 = sortKey(st)
		key[st] = ((a1 * 100000 + math.min(a2, 99999)) * 1000 + math.min(a3, 999)) * 1e7 + a4
	end
	table.sort(list, function(a, b) return key[a] < key[b] end)
	return list
end

local function textureCmd(out, st, r, a, clip)
	local H = UI.H
	local x, y, w, h = r[1], H - r[4], r[3] - r[1], r[4] - r[2]
	if w <= 0.01 or h <= 0.01 then return end
	local fields = { "T", num(x), num(y), num(w), num(h), col(a) }
	local vr, vg, vb, va = st.vr or 1, st.vg or 1, st.vb or 1, st.va or 1
	local circle = 0
	for _, m in ipairs(st.masks or {}) do
		local ms = ST[m]
		if ms and ms.file and ms.file:lower():find("portrait") or (ms and ms.file and ms.file:lower():find("circle")) then circle = 1 end
	end
	if st.grad then
		-- A gradient colours a plain colour texture as well as a file.
		local g, c = st.grad, st.color or { 1, 1, 1, 1 }
		vr, vg, vb, va = vr * c[1], vg * c[2], vb * c[3], va * c[4]
		fields[#fields + 1] = "g"
		fields[#fields + 1] = table.concat({ g[1] == "H" and "HORIZONTAL" or "VERTICAL", col(g[2] * vr), col(g[3] * vg), col(g[4] * vb), col(g[5] * va), col(g[6] * vr), col(g[7] * vg), col(g[8] * vb), col(g[9] * va) }, ",")
	elseif st.color then
		fields[#fields + 1] = "c"
		local c = st.color
		fields[#fields + 1] = table.concat({ col(c[1] * vr), col(c[2] * vg), col(c[3] * vb), col(c[4] * va) }, ",")
	elseif st.file or st.atlas then
		fields[#fields + 1] = "f"
		local c = st.coords or { 0, 1, 0, 1 }
		fields[#fields + 1] = table.concat({ (st.atlas and ("atlas:" .. st.atlas) or st.file):gsub("[\30\31,]", "_"), col(c[1]), col(c[2]), col(c[3]), col(c[4]),
			col(vr), col(vg), col(vb), col(va), st.blend or "BLEND", st.desat and 1 or 0, col((st.rot or 0) + (st.animRot or 0)) }, ",")
	else
		return
	end
	fields[#fields + 1] = tostring(circle)
	fields[#fields + 1] = clip and table.concat({ num(clip[1]), num(H - clip[4]), num(clip[3] - clip[1]), num(clip[4] - clip[2]) }, ",") or ""
	out[#out + 1] = table.concat(fields, US)
end

local function textCmd(out, st, r, a, clip)
	local text = reveal(st.text)
	if text == nil or text == "" then return end
	local H = UI.H
	local e = escale(st)
	local size = (st.fontSize or 12) * (st.textScale or 1) * e
	local sh = st.shadow or (st.fontObject and { 1, -1 }) or nil
	local flags = st.flags or ""
	out[#out + 1] = table.concat({ "S", num(r[1]), num(H - r[4]), num(r[3] - r[1]), num(r[4] - r[2]), col(a),
		(tostr(text):gsub("[\30\31]", "")), st.font or "F", num(size), flags,
		col(st.tr or 1), col(st.tg or 0.82), col(st.tb or 0), st.jh or "CENTER", st.jv or "MIDDLE", st.wrap == false and 0 or 1,
		sh and (num(sh[1] * e) .. "," .. num(-sh[2] * e)) or "", st.maxLines or 0,
		clip and table.concat({ num(clip[1]), num(H - clip[4]), num(clip[3] - clip[1]), num(clip[4] - clip[2]) }, ",") or "" }, US)
end

-- A Line region: two anchor points (each on a region, with an offset) and a
-- thickness, drawn with its colour texture.
local function linePoint(rs, pt)
	if not pt then return nil end
	local rel = pt[2]
	local rst = rel and (rawtype(rel) == "string" and ST[rawget(_G, rel)] or ST[rel]) or (rs.parent and ST[rs.parent])
	local r = rst and resolve(rst)
	if not r then return nil end
	local p = (pt[1] or "CENTER"):upper()
	local x = p:find("LEFT") and r[1] or p:find("RIGHT") and r[3] or (r[1] + r[3]) / 2
	local y = p:find("TOP") and r[4] or p:find("BOTTOM") and r[2] or (r[2] + r[4]) / 2
	local e = escale(rs)
	return x + (pt[3] or 0) * e, y + (pt[4] or 0) * e
end
local function lineCmd(out, rs, a, clip)
	local x1, y1 = linePoint(rs, rs.lineA)
	local x2, y2 = linePoint(rs, rs.lineB)
	if not x1 or not x2 then return nil end
	local c = rs.color or { 1, 1, 1, 1 }
	local H = UI.H
	out[#out + 1] = table.concat({ "L", num(x1), num(H - y1), num(x2), num(H - y2), num((rs.thick or 2) * escale(rs)), col(a),
		table.concat({ col(c[1] * (rs.vr or 1)), col(c[2] * (rs.vg or 1)), col(c[3] * (rs.vb or 1)), col(c[4] * (rs.va or 1)) }, ","),
		clip and table.concat({ num(clip[1]), num(H - clip[4]), num(clip[3] - clip[1]), num(clip[4] - clip[2]) }, ",") or "" }, US)
	return { math.min(x1, x2), math.min(y1, y2), math.max(x1, x2), math.max(y1, y2) }
end

local LAYER_ORDER = { "BACKGROUND", "BORDER", "ARTWORK", "OVERLAY", "HIGHLIGHT" }
function UI.Draw()
	UI.NewPass()
	drawCache = { scale = {}, chain = {}, alpha = {}, anim = {}, vis = {}, strata = {} }
	local ok, res = pcall(UI.DrawInner)
	drawCache = nil
	if not ok then error(res, 0) end
	return res
end
function UI.DrawInner()
	for k in pairs(drawn) do drawn[k] = nil end
	local out = {}
	local H = UI.H
	for _, fst in ipairs(UI.VisibleFrames()) do
		local fr = resolve(fst)
		local fa = UI.EffAlpha(fst)
		local clip = clipOf(fst)
		if fr and fa > 0.003 then
			-- Regions by layer, sublevel, creation order (sorted once, kept
			-- until a region changes frame or layer).
			if fst.regOrderV ~= regVersion then
				local order = {}
				for _, r in ipairs(fst.regions or {}) do order[#order + 1] = ST[r] end
				table.sort(order, function(a, b)
					local la, lb = LAYERS[a.layer] or 3, LAYERS[b.layer] or 3
					if la ~= lb then return la < lb end
					if (a.sub or 0) ~= (b.sub or 0) then return (a.sub or 0) < (b.sub or 0) end
					return a.seq < b.seq
				end)
				fst.regOrder, fst.regOrderV = order, regVersion
			end
			local regs = {}
			for _, rs in ipairs(fst.regOrder) do
				if rs.shown and not rs.isMask and (rs.alpha or 1) * (rs.animAlpha or 1) > 0.003 then regs[#regs + 1] = rs end
			end
			local hover = UI.hover == fst.obj or fst.lockHL
			for _, rs in ipairs(regs) do
				if rs.kind == "Line" then
					local a = UI.EffAlpha(rs)
					if a > 0.003 then lineCmd(out, rs, a, clip) end
				elseif rs.layer ~= "HIGHLIGHT" or hover then
					local rr = resolve(rs)
					if rr then
						local a = UI.EffAlpha(rs)
						if a > 0.003 then
							if rs.kind == "FontString" then textCmd(out, rs, rr, a, clip) else textureCmd(out, rs, rr, a, clip) end
							drawn[rs] = rr
						end
					end
				end
			end
			-- Cooldown swipe and numbers.
			if fst.class == "Cooldown" and fst.cd then
				local p = (SIMWORLD.now - fst.cd.start) / fst.cd.dur
				if p >= 1 then
					fst.cd = nil
					UI.Fire(fst.obj, "OnCooldownDone")
				elseif p >= 0 then
					local sw = fst.swipe or { 0, 0, 0, 0.7 }
					out[#out + 1] = table.concat({ "D", num(fr[1]), num(H - fr[4]), num(fr[3] - fr[1]), num(fr[4] - fr[2]), col(fa), "" .. floor(p * 10000 + 0.5),
						fst.reverseCd and 1 or 0, table.concat({ col(sw[1]), col(sw[2]), col(sw[3]), col(sw[4]) }, ","),
						fst.hideNumbers and "" or tostring(math.ceil(fst.cd.dur - (SIMWORLD.now - fst.cd.start))), fst.noSwipe and 1 or 0 }, US)
				end
			end
			-- Edit box text and caret.
			if fst.class == "EditBox" then
				local ins = fst.insets or { 0, 0, 0, 0 }
				local text = fst.text or ""
				local focused = UI.focus == fst.obj
				out[#out + 1] = table.concat({ "E", num(fr[1] + ins[1]), num(H - fr[4]), num(fr[3] - fr[1] - ins[1] - ins[2]), num(fr[4] - fr[2]), col(fa),
					(text:gsub("[\30\31]", "")), fst.font or "F", num((fst.fontSize or 12) * escale(fst)), col(fst.tr or 1), col(fst.tg or 1), col(fst.tb or 1),
					focused and 1 or 0, fst.multi and 1 or 0 }, US)
			end
		end
	end
	return table.concat(out, RS)
end

---------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------
local function hitTest(x, y, want)
	local list = UI.VisibleFrames()
	for i = #list, 1, -1 do
		local st = list[i]
		local ok
		if want == "wheel" then ok = st.wheel else ok = st.mouse or st.motion end
		if ok then
			local r = resolve(st)
			local clip = clipOf(st)
			if r then
				local h = st.hit or { 0, 0, 0, 0 }
				local e = escale(st)
				local l, rr, b, t = r[1] + h[1] * e, r[3] - h[2] * e, r[2] + h[4] * e, r[4] - h[3] * e
				if clip then l, rr, b, t = math.max(l, clip[1]), math.min(rr, clip[3]), math.max(b, clip[2]), math.min(t, clip[4]) end
				if x >= l and x <= rr and y >= b and y <= t and UI.EffAlpha(st) > 0.01 then return st.obj end
			end
		end
	end
end
UI.hitTest = hitTest

-- x, y in UI units with origin top-left (as the browser sends them).
function UI.MouseMove(x, y)
	UI.NewPass()
	UI.mouseX, UI.mouseY = x, UI.H - y
	if UI.moving then
		local f = UI.moving
		local st = S(f)
		local e = escale(st)
		local o = UI.moveOffset or { 0, 0 }
		local left, top = (UI.mouseX - o[1]) / e, (UI.mouseY - o[2]) / e
		st.points = { { "TOPLEFT", UIParent, "BOTTOMLEFT", left, top } }
		st.userPlaced = true
		return
	end
	if UI.down and UI.downFrame and not UI.dragging then
		local dx, dy = UI.mouseX - UI.down[1], UI.mouseY - UI.down[2]
		local ds = S(UI.downFrame)
		if dx * dx + dy * dy > 16 and ds.drag then
			for _, b in ipairs(ds.drag) do
				if b == UI.down[3] or b == "LeftButton" and UI.down[3] == "LeftButton" then
					UI.dragging = UI.downFrame
					UI.Fire(UI.downFrame, "OnDragStart", UI.down[3])
					break
				end
			end
		end
	end
	if UI.slider then UI.SlideTo(UI.slider) end
	local f = hitTest(UI.mouseX, UI.mouseY)
	if f ~= UI.hover then
		local old = UI.hover
		UI.hover = f
		if old then UI.Fire(old, "OnLeave", false) end
		if f then UI.Fire(f, "OnEnter", false) end
	end
end

function UI.SlideTo(sl)
	local st = S(sl)
	local r = resolve(st)
	if not r then return end
	local frac
	if st.orient == "VERTICAL" then frac = 1 - (UI.mouseY - r[2]) / math.max(1, r[4] - r[2])
	else frac = (UI.mouseX - r[1]) / math.max(1, r[3] - r[1]) end
	frac = math.max(0, math.min(1, frac))
	sl:SetValue((st.min or 0) + ((st.max or 1) - (st.min or 0)) * frac, true)
end

function UI.MouseDown(button)
	UI.NewPass()
	local f = hitTest(UI.mouseX or 0, UI.mouseY or 0)
	UI.down = { UI.mouseX, UI.mouseY, button }
	UI.downFrame = f
	if UI.focus and f ~= UI.focus then UI.SetFocus(nil) end
	if not f then return end
	-- A click brings its top-level window to the front (SetToplevel).
	local p = f
	while p do
		local ps = S(p)
		if ps.toplevel then p:Raise() break end
		p = ps.parent
	end
	local st = S(f)
	if st.class == "EditBox" and not st.disabled then UI.SetFocus(f) end
	if st.class == "Slider" and not st.disabled then UI.slider = f; UI.SlideTo(f) end
	if st.class == "Button" or st.class == "CheckButton" then st.pushed = true end
	UI.Fire(f, "OnMouseDown", button)
	local clicks = st.clicks
	if (st.class == "Button" or st.class == "CheckButton") and clicks and (clicks[button .. "Down"] or clicks.AnyDown) then UI.Click(f, button, true) end
end

function UI.MouseUp(button)
	UI.NewPass()
	local f = UI.downFrame
	UI.slider = nil
	if UI.dragging then
		local d = UI.dragging
		UI.dragging = nil
		UI.Fire(d, "OnDragStop")
		if UI.moving == d then UI.moving = nil end
	end
	if f then
		local st = S(f)
		st.pushed = false
		UI.Fire(f, "OnMouseUp", button)
		local over = hitTest(UI.mouseX or 0, UI.mouseY or 0) == f
		if over and (st.class == "Button" or st.class == "CheckButton") then
			local clicks = st.clicks or { LeftButtonUp = true }
			if clicks[button .. "Up"] or clicks.AnyUp then UI.Click(f, button, false) end
		end
	end
	UI.down, UI.downFrame = nil, nil
end

function UI.Click(f, button, down)
	local st = S(f)
	if st.disabled then return end
	if st.class == "CheckButton" then st.checked = not st.checked; if st.checkedTex then st.checkedTex:SetShown(st.checked) end end
	UI.Fire(f, "PreClick", button, down)
	-- SecureActionButton_OnClick acts on one edge only: the press when
	-- useOnKeyDown (nil: the ActionButtonUseKeyDown CVar) says so, else the
	-- release. A button not registered for that edge never acts.
	if st.protected and SIMWORLD then
		local kd = st.attr and st.attr.useOnKeyDown
		if kd == nil then kd = SIMWORLD.cvars.ActionButtonUseKeyDown == "1" end
		if (down and true or false) == (kd and true or false) then SIMWORLD.secureClick(f, button) end
	end
	UI.Fire(f, "OnClick", button, down)
	UI.Fire(f, "PostClick", button, down)
end

function UI.Wheel(delta)
	UI.NewPass()
	local f = hitTest(UI.mouseX or 0, UI.mouseY or 0, "wheel")
	if f then UI.Fire(f, "OnMouseWheel", delta) end
end

function UI.Key(key, char)
	local box = UI.focus
	if box then
		local st = S(box)
		if key == "ENTER" and not st.multi then UI.Fire(box, "OnEnterPressed") return true end
		if key == "ESCAPE" then UI.Fire(box, "OnEscapePressed") return true end
		if key == "TAB" then UI.Fire(box, "OnTabPressed") return true end
		if key == "BACKSPACE" then
			st.text = (st.text or ""):sub(1, -2)
			UI.Fire(box, "OnTextChanged", true)
			return true
		end
		if char and char ~= "" then
			if st.numeric and not char:match("%d") then return true end
			if st.maxLetters and st.maxLetters > 0 and #(st.text or "") >= st.maxLetters then return true end
			st.text = (st.text or "") .. char
			UI.Fire(box, "OnChar", char)
			UI.Fire(box, "OnTextChanged", true)
			return true
		end
		return true
	end
	if key == "ESCAPE" then
		-- Closes the most recently opened special frame, as the game does.
		for i = #UISpecialFrames, 1, -1 do
			local f = rawget(_G, UISpecialFrames[i])
			if f and f:IsShown() then f:Hide() return true end
		end
	end
	return false
end

---------------------------------------------------------------------------
-- Per-frame update
---------------------------------------------------------------------------
function UI.Update(dt)
	UI.NewPass()
	UI.TickAnims(dt)
	for _, f in ipairs({ unpack(frames) }) do
		local st = ST[f]
		if st.scripts and st.scripts.OnUpdate or (st.hooks and st.hooks.OnUpdate) then
			if visible(st) then UI.Fire(f, "OnUpdate", dt) end
		end
	end
end

return UI
