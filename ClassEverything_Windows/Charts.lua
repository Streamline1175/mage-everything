-- ClassEverything: small charts drawn with plain textures, lines and text,
-- shared by the Auction and Stats windows.
--
--   local c = ME.Charts.Canvas(parent)   -- a frame that holds charts
--   c:Reset()                            -- hide everything drawn so far
--   Charts.Bars(c, x, y, w, h, data, opts)    vertical bars (two-sided too)
--   Charts.HBars(c, x, y, w, rowH, data, opts) horizontal bars with labels
--   Charts.Line(c, x, y, w, h, series, opts)   line chart, several series
--   Charts.Stack(c, x, y, w, h, parts, opts)   one bar split into parts
--   Charts.Scatter(c, x, y, w, h, points, opts) dots (or icons) on two axes
--   Charts.Ladder(c, x, y, w, h, marks, opts)  values marked on one axis
--
-- Coordinates are pixels from the canvas's top left, y downwards. Every
-- mark can carry tip = { "title", "line", ... } or a function(GameTooltip)
-- for a tooltip on hover, and onClick.
local ME = ClassEverything
local Charts = ME:NewModule("Charts")
local FX = ME.FX

local log10 = math.log10 or function(v) return math.log(v) / math.log(10) end
local GRID = { 1, 1, 1, 0.06 }
local AXIS = { 1, 1, 1, 0.16 }

---------------------------------------------------------------------------
-- Canvas: pools of textures, lines, text and hover boxes
---------------------------------------------------------------------------
local Canvas = {}
Canvas.__index = Canvas

local function take(self, kind, make)
	local pool = self.pools[kind]
	if not pool then pool = {} self.pools[kind] = pool end
	local n = (self.used[kind] or 0) + 1
	self.used[kind] = n
	local o = pool[n]
	if not o then
		o = make()
		pool[n] = o
	end
	o:Show()
	return o
end

function Canvas:Reset()
	for kind, pool in pairs(self.pools) do
		for _, o in ipairs(pool) do
			o:Hide()
			if kind == "hit" then o.tip, o.onClick = nil, nil end
		end
		self.used[kind] = 0
	end
end

-- A filled box.
function Canvas:Box(x, y, w, h, r, g, b, a, layer)
	local t = take(self, "tex" .. (layer or ""), function() return self.frame:CreateTexture(nil, layer or "ARTWORK") end)
	t:ClearAllPoints()
	t:SetPoint("TOPLEFT", self.frame, "TOPLEFT", x, -y)
	t:SetSize(math.max(1, w), math.max(1, h))
	t:SetTexCoord(0, 1, 0, 1)
	t:SetColorTexture(r or 1, g or 1, b or 1, a or 1)
	return t
end

-- A box with a soft vertical fade (brighter at the top).
function Canvas:Bar(x, y, w, h, r, g, b, a)
	local t = self:Box(x, y, w, h, r, g, b, a)
	if FX.Gradient then FX.Gradient(t, "VERTICAL", r * 0.7, g * 0.7, b * 0.7, a or 1, r, g, b, a or 1) end
	return t
end

function Canvas:Icon(x, y, size, icon)
	local t = take(self, "icon", function() return self.frame:CreateTexture(nil, "OVERLAY") end)
	t:ClearAllPoints()
	t:SetPoint("TOPLEFT", self.frame, "TOPLEFT", x, -y)
	t:SetSize(size, size)
	t:SetTexture(icon)
	t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	return t
end

function Canvas:Line(x1, y1, x2, y2, r, g, b, a, thick)
	local l = take(self, "line", function() return self.frame:CreateLine(nil, "OVERLAY") end)
	l:SetThickness(thick or 1.5)
	l:SetColorTexture(r or 1, g or 1, b or 1, a or 1)
	l:SetStartPoint("TOPLEFT", self.frame, x1, -y1)
	l:SetEndPoint("TOPLEFT", self.frame, x2, -y2)
	return l
end

-- Text; justify "LEFT" (x is the left edge), "RIGHT" (x is the right
-- edge) or "CENTER" (x is the middle). y is the top of the text.
function Canvas:Text(x, y, text, size, r, g, b, justify, width)
	local fs = take(self, "text", function()
		local f = self.frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		f:SetWordWrap(false)
		return f
	end)
	FX.Font(fs, size or 10)
	fs:ClearAllPoints()
	justify = justify or "LEFT"
	fs:SetJustifyH(justify)
	fs:SetWidth(width or 0)
	local point = justify == "RIGHT" and "TOPRIGHT" or (justify == "CENTER" and "TOP" or "TOPLEFT")
	fs:SetPoint(point, self.frame, "TOPLEFT", x, -y)
	fs:SetText(text or "")
	fs:SetTextColor(r or FX.UI.dim[1], g or FX.UI.dim[2], b or FX.UI.dim[3])
	return fs
end

-- Wrapped text centred on x (empty-state messages).
function Canvas:Para(x, y, text, size, width)
	local fs = take(self, "para", function()
		local f = self.frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		f:SetWordWrap(true)
		f:SetJustifyH("CENTER")
		return f
	end)
	FX.Font(fs, size or 10)
	fs:ClearAllPoints()
	fs:SetWidth(width)
	fs:SetPoint("TOP", self.frame, "TOPLEFT", x, -y)
	fs:SetText(text or "")
	fs:SetTextColor(FX.UI.dim[1], FX.UI.dim[2], FX.UI.dim[3])
	return fs
end

-- An invisible box that shows a tooltip on hover and takes clicks.
local function showTip(self)
	local tip = self.tip
	if not tip then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	if type(tip) == "function" then
		tip(GameTooltip)
	else
		for i, line in ipairs(tip) do
			if type(line) == "table" then
				GameTooltip:AddDoubleLine(line[1], line[2], 1, 1, 1, line[3] or 1, line[4] or 1, line[5] or 1)
			elseif i == 1 then
				GameTooltip:AddLine(line, 1, 0.82, 0)
			else
				GameTooltip:AddLine(line, 0.85, 0.85, 0.85, true)
			end
		end
	end
	GameTooltip:Show()
end

function Canvas:Hit(x, y, w, h, tip, onClick)
	if not tip and not onClick then return nil end
	local b = take(self, "hit", function()
		local f = CreateFrame("Button", nil, self.frame)
		f:SetScript("OnEnter", showTip)
		f:SetScript("OnLeave", function() GameTooltip:Hide() end)
		f:SetScript("OnClick", function(s) if s.onClick then s.onClick() end end)
		return f
	end)
	b:ClearAllPoints()
	b:SetPoint("TOPLEFT", self.frame, "TOPLEFT", x, -y)
	b:SetSize(math.max(4, w), math.max(4, h))
	b:SetFrameLevel(self.frame:GetFrameLevel() + 5)
	b.tip, b.onClick = tip, onClick
	return b
end

function Charts.Canvas(parent)
	local f = CreateFrame("Frame", nil, parent)
	return setmetatable({ frame = f, pools = { tex = {}, texBACKGROUND = {}, texBORDER = {}, icon = {}, line = {}, text = {}, hit = {} }, used = {} }, Canvas)
end

---------------------------------------------------------------------------
-- Scales
---------------------------------------------------------------------------
-- A round step for about n ticks over a range: 1, 2, 2.5 or 5 times a power of ten.
local function niceStep(range, n)
	if range <= 0 then return 1 end
	local raw = range / (n or 4)
	local p = 10 ^ math.floor(log10(raw))
	local m = raw / p
	local s = m <= 1 and 1 or (m <= 2 and 2 or (m <= 2.5 and 2.5 or (m <= 5 and 5 or 10)))
	return s * p
end
Charts.NiceStep = niceStep

local function niceMax(v, n)
	if v <= 0 then return 1 end
	local s = niceStep(v, n)
	return math.ceil(v / s - 1e-9) * s
end
Charts.NiceMax = niceMax

-- "12g", "450s", "1.2k g" style short labels.
function Charts.ShortMoney(c)
	c = c or 0
	local neg = c < 0
	c = math.abs(c)
	local s
	if c >= 1e8 then s = ("%dk g"):format(c / 1e7 + 0.5)
	elseif c >= 1e7 then s = ("%.1fk g"):format(c / 1e7):gsub("%.0k", "k")
	elseif c >= 1e6 then s = ("%.0fg"):format(c / 1e4)
	elseif c >= 1e4 then s = ("%.1fg"):format(c / 1e4):gsub("%.0g", "g")
	elseif c >= 100 then s = ("%ds"):format(c / 100 + 0.5)
	else s = ("%dc"):format(c + 0.5) end
	return (neg and "-" or "") .. s
end

function Charts.Short(v)
	v = v or 0
	local a = math.abs(v)
	if a >= 1e6 then return ("%.1fm"):format(v / 1e6) end
	if a >= 1e4 then return ("%.0fk"):format(v / 1e3) end
	if a >= 1e3 then return ("%.1fk"):format(v / 1e3) end
	if a >= 10 or v == math.floor(v) then return ("%d"):format(v + (v >= 0 and 0.5 or -0.5)) end
	return ("%.1f"):format(v)
end

-- Gridlines and labels along y for [lo, hi] over a box.
local function yGrid(c, x, y, w, h, lo, hi, fmt, ticks)
	local step = niceStep(hi - lo, ticks or 4)
	local v = math.ceil(lo / step - 1e-9) * step
	while v <= hi + 1e-9 do
		local py = y + h - (v - lo) / (hi - lo) * h
		if math.abs(v) < step * 1e-6 then v = 0 end -- no "-0.0"
		local col = v == 0 and AXIS or GRID
		c:Box(x, py, w, 1, col[1], col[2], col[3], col[4], "BORDER")
		c:Text(x - 4, py - 5, fmt(v), 9, nil, nil, nil, "RIGHT")
		v = v + step
	end
end

local function title(c, x, y, opts)
	if opts and opts.title then
		c:Text(x, y - 16, opts.title, 11, FX.UI.gold[1], FX.UI.gold[2], FX.UI.gold[3])
	end
end

---------------------------------------------------------------------------
-- Vertical bars. data = { { label =, value =, r, g, b, tip =, onClick =,
-- parts = { { value, r, g, b }, ... } (stacked) }, ... }; negative values
-- go below the zero line. opts: title, fmt (axis labels), labelEvery,
-- marks = { { value, r, g, b, label } } (dots over bars: opts.dots[i]).
---------------------------------------------------------------------------
function Charts.Bars(c, x, y, w, h, data, opts)
	opts = opts or {}
	title(c, x, y, opts)
	local fmt = opts.fmt or Charts.Short
	local hi, lo = 0, 0
	for _, d in ipairs(data) do
		local v = d.value or 0
		if d.parts then v = 0 for _, p in ipairs(d.parts) do v = v + math.max(0, p[1]) end end
		hi, lo = math.max(hi, v), math.min(lo, d.low or v)
		if d.dot then hi, lo = math.max(hi, d.dot), math.min(lo, d.dot) end
	end
	if hi == 0 and lo == 0 then hi = 1 end
	hi = niceMax(hi, 4)
	if lo < 0 then lo = -niceMax(-lo, 3) end
	local left = opts.axisWidth or 34
	local px, pw = x + left, w - left
	yGrid(c, px, y, pw, h, lo, hi, fmt, opts.ticks)
	local n = math.max(1, #data)
	local slot = pw / n
	local bw = math.max(1, math.min(slot * 0.72, opts.maxBar or 28))
	local function yOf(v) return y + h - (v - lo) / (hi - lo) * h end
	local zero = yOf(0)
	local every = opts.labelEvery or math.max(1, math.ceil(n / math.max(1, math.floor(pw / 34))))
	for i, d in ipairs(data) do
		local cx = px + (i - 0.5) * slot
		local bx = cx - bw / 2
		local r, g, b = d.r or FX.UI.gold[1], d.g or FX.UI.gold[2], d.b or FX.UI.gold[3]
		if d.parts then
			local top = 0
			for _, p in ipairs(d.parts) do
				local v = math.max(0, p[1])
				if v > 0 then
					local y1, y2 = yOf(top + v), yOf(top)
					c:Bar(bx, y1, bw, y2 - y1, p[2], p[3], p[4], 0.9)
					top = top + v
				end
			end
		else
			local v = d.value or 0
			if v >= 0 then
				local y1 = yOf(v)
				if zero - y1 >= 0.5 then c:Bar(bx, y1, bw, zero - y1, r, g, b, d.a or 0.9) end
			else
				local y2 = yOf(v)
				c:Bar(bx, zero, bw, y2 - zero, r, g, b, d.a or 0.9)
			end
			if d.low then
				local y2 = yOf(d.low)
				c:Bar(bx, zero, bw, y2 - zero, d.lr or 1, d.lg or 0.45, d.lb or 0.4, 0.85)
			end
		end
		if d.dot then
			local dy = yOf(d.dot)
			c:Box(cx - 2.5, dy - 2.5, 5, 5, 1, 1, 1, 0.95, "OVERLAY")
		end
		if d.label and (i - 1) % every == 0 then
			c:Text(cx, y + h + 3, d.label, 9, nil, nil, nil, "CENTER")
		end
		c:Hit(px + (i - 1) * slot, y, slot, h, d.tip, d.onClick)
	end
	if opts.average then
		local ay = yOf(opts.average)
		c:Box(px, ay, pw, 1, 1, 1, 1, 0.35, "OVERLAY")
		-- The label goes on the title line, right-aligned, so it never sits on the bars.
		c:Box(px + pw - 14, y - 12, 10, 1, 1, 1, 1, 0.6, "OVERLAY")
		c:Text(px + pw - 18, y - 16, opts.averageLabel or ("avg " .. fmt(opts.average)), 9, 0.85, 0.85, 0.85, "RIGHT")
	end
	return y + h + 16
end

---------------------------------------------------------------------------
-- Horizontal bars: one row each, label on the left, value text on the
-- right. data = { { label, value, text, r, g, b, icon, tip, onClick,
-- mark = value (a thin marker, e.g. a best time) }, ... }. opts: title,
-- labelWidth, max.
---------------------------------------------------------------------------
function Charts.HBars(c, x, y, w, rowH, data, opts)
	opts = opts or {}
	title(c, x, y, opts)
	local lw = opts.labelWidth or 130
	local tw = opts.textWidth or 90
	local max = opts.max or 0
	for _, d in ipairs(data) do max = math.max(max, d.value or 0, d.mark or 0) end
	if max <= 0 then max = 1 end
	local bx, bwMax = x + lw + 6, w - lw - tw - 12
	for i, d in ipairs(data) do
		local ry = y + (i - 1) * rowH
		local lx = x
		if d.icon then
			c:Icon(x, ry + (rowH - 14) / 2, 14, d.icon)
			lx = x + 18
		end
		c:Text(lx, ry + (rowH - 10) / 2 - 1, d.label or "", 10, FX.UI.text[1], FX.UI.text[2], FX.UI.text[3], "LEFT", lw - (lx - x))
		c:Box(bx, ry + 3, bwMax, rowH - 6, 1, 1, 1, 0.035, "BORDER")
		local bw = bwMax * math.max(0, d.value or 0) / max
		if bw >= 0.5 then
			c:Bar(bx, ry + 3, bw, rowH - 6, d.r or FX.UI.gold[1], d.g or FX.UI.gold[2], d.b or FX.UI.gold[3], 0.85)
		end
		if d.mark then
			local mx = bx + bwMax * d.mark / max
			c:Box(mx - 1, ry + 1, 2, rowH - 2, 1, 1, 1, 0.9, "OVERLAY")
		end
		c:Text(x + w, ry + (rowH - 10) / 2 - 1, d.text or Charts.Short(d.value), 10, FX.UI.text[1], FX.UI.text[2], FX.UI.text[3], "RIGHT", tw)
		c:Hit(x, ry, w, rowH, d.tip, d.onClick)
	end
	return y + #data * rowH
end

---------------------------------------------------------------------------
-- Line chart. series = { { points = { { x, y }, ... }, r, g, b, label,
-- dots = true, fill = true }, ... }. opts: title, xmin, xmax, ymin, ymax,
-- fmt (y labels), xfmt (x labels), xticks = { values }, hlines = { { value,
-- r, g, b, label } }, vlines = { { x, r, g, b, label } }, tips (a tip per
-- point of the first series: function(i, point)).
---------------------------------------------------------------------------
local FILL_STEP = 4 -- pixels per slice of a line chart's fill
function Charts.Line(c, x, y, w, h, series, opts)
	opts = opts or {}
	title(c, x, y, opts)
	local fmt = opts.fmt or Charts.Short
	local xmin, xmax, ymin, ymax
	local any = false
	for _, s in ipairs(series) do
		for _, p in ipairs(s.points) do
			any = true
			xmin, xmax = math.min(xmin or p[1], p[1]), math.max(xmax or p[1], p[1])
			ymin, ymax = math.min(ymin or p[2], p[2]), math.max(ymax or p[2], p[2])
		end
	end
	xmin, xmax = opts.xmin or xmin or 0, opts.xmax or xmax or 1
	for _, l in ipairs(opts.hlines or {}) do
		if not opts.ymax then ymax = math.max(ymax or l[1], l[1]) end
		if not opts.ymin then ymin = math.min(ymin or l[1], l[1]) end
	end
	ymin = opts.ymin or math.min(0, ymin or 0)
	ymax = opts.ymax or niceMax(ymax or 1, 4)
	if ymax <= ymin then ymax = ymin + 1 end
	if xmax <= xmin then xmax = xmin + 1 end
	local left = opts.axisWidth or 34
	local px, pw = x + left, w - left
	yGrid(c, px, y, pw, h, ymin, ymax, fmt, opts.ticks)
	local function X(v) return px + (v - xmin) / (xmax - xmin) * pw end
	local function Y(v) return y + h - (math.max(ymin, math.min(ymax, v)) - ymin) / (ymax - ymin) * h end
	c:Box(px, y, 1, h, AXIS[1], AXIS[2], AXIS[3], AXIS[4], "BORDER")
	local xf = opts.xfmt or Charts.Short
	for _, v in ipairs(opts.xticks or {}) do
		c:Text(X(v), y + h + 3, xf(v), 9, nil, nil, nil, "CENTER")
	end
	for _, l in ipairs(opts.hlines or {}) do
		local ly = Y(l[1])
		c:Box(px, ly, pw, 1, l[2] or 1, l[3] or 1, l[4] or 1, 0.6, "OVERLAY")
		if l[5] then c:Text(px + pw - 2, ly - 11, l[5], 9, l[2], l[3], l[4], "RIGHT") end
	end
	for _, l in ipairs(opts.vlines or {}) do
		local lx = X(l[1])
		c:Box(lx, y, 1, h, l[2] or 1, l[3] or 1, l[4] or 1, 0.6, "OVERLAY")
		if l[5] then c:Text(lx + 3, y + 1 + (l.row or 0) * 11, l[5], 9, l[2], l[3], l[4], "LEFT") end
	end
	for si, s in ipairs(series) do
		local r, g, b = s.r or FX.UI.gold[1], s.g or FX.UI.gold[2], s.b or FX.UI.gold[3]
		local prev
		-- The area under the line: thin slices that follow each segment
		-- (so the fill matches the line and stays inside the chart).
		if s.fill and #s.points > 1 then
			local base = Y(math.max(ymin, 0))
			for i = 2, #s.points do
				local ax, ay = X(s.points[i - 1][1]), Y(s.points[i - 1][2])
				local bx, by = X(s.points[i][1]), Y(s.points[i][2])
				local span = bx - ax
				if span > 0 then
					local n = math.max(1, math.ceil(span / FILL_STEP))
					local sw = span / n
					for k = 0, n - 1 do
						local sy = ay + (by - ay) * (k + 0.5) / n
						if base - sy > 0.5 then c:Box(ax + k * sw, sy, sw + 0.3, base - sy, r, g, b, 0.12, "BORDER") end
					end
				end
			end
		end
		for i, p in ipairs(s.points) do
			local qx, qy = X(p[1]), Y(p[2])
			if prev then c:Line(prev[1], prev[2], qx, qy, r, g, b, 1, s.thick or 2) end
			if s.dots or #s.points == 1 then c:Box(qx - 2, qy - 2, 4, 4, r, g, b, 1, "OVERLAY") end
			if si == 1 and opts.tips then
				local slotW = math.max(6, pw / math.max(1, #s.points))
				c:Hit(qx - slotW / 2, y, slotW, h, opts.tips(i, p))
			end
			prev = { qx, qy }
		end
	end
	-- Legend under the chart.
	local lx = px
	if opts.legend ~= false and #series > 1 then
		for _, s in ipairs(series) do
			if s.label then
				c:Box(lx, y + h + (opts.xticks and 16 or 4) + 3, 10, 3, s.r or 1, s.g or 1, s.b or 1, 1)
				local fs = c:Text(lx + 14, y + h + (opts.xticks and 16 or 4), s.label, 9)
				lx = lx + 24 + (fs:GetStringWidth() or 40)
			end
		end
	end
	if not any and opts.empty then
		c:Para(px + pw / 2, y + h / 2 - 12, opts.empty, 10, pw - 20)
	end
	return y + h + ((opts.xticks and 16 or 4)) + (#series > 1 and 14 or 0)
end

---------------------------------------------------------------------------
-- One bar split into parts, with a legend under it. parts = { { label,
-- value, r, g, b, tip }, ... }. opts: title, fmt.
---------------------------------------------------------------------------
function Charts.Stack(c, x, y, w, h, parts, opts)
	opts = opts or {}
	title(c, x, y, opts)
	local fmt = opts.fmt or Charts.Short
	local total = 0
	for _, p in ipairs(parts) do total = total + math.max(0, p[2] or 0) end
	c:Box(x, y, w, h, 1, 1, 1, 0.04, "BORDER")
	local cx = x
	for _, p in ipairs(parts) do
		local v = math.max(0, p[2] or 0)
		if v > 0 and total > 0 then
			local pw = w * v / total
			c:Bar(cx, y, pw, h, p[3], p[4], p[5], 0.9)
			if pw > 34 then c:Text(cx + pw / 2, y + h / 2 - 5, ("%d%%"):format(v / total * 100 + 0.5), 10, 1, 1, 1, "CENTER") end
			c:Hit(cx, y, pw, h, p.tip or { p[1], { "Amount", fmt(v) }, { "Share", ("%d%%"):format(v / total * 100 + 0.5) } })
			cx = cx + pw
		end
	end
	-- Legend: label and amount, flowing on one or two lines.
	local lx, ly = x, y + h + 5
	for _, p in ipairs(parts) do
		local text = ("%s %s"):format(p[1], fmt(p[2] or 0))
		local fs = c:Text(lx + 11, ly + 1, text, 9, FX.UI.text[1], FX.UI.text[2], FX.UI.text[3])
		local tw = (fs:GetStringWidth() or 60) + 11
		-- Wrap before an entry that would run past the edge.
		if lx > x and lx + tw > x + w then
			lx, ly = x, ly + 13
			fs:ClearAllPoints()
			fs:SetPoint("TOPLEFT", c.frame, "TOPLEFT", lx + 11, -(ly + 1))
		end
		c:Box(lx, ly + 3, 8, 8, p[3], p[4], p[5], 1)
		lx = lx + tw + 11
	end
	return ly + 14
end

---------------------------------------------------------------------------
-- Scatter. points = { { x, y, r, g, b, icon, tip, onClick, size }, ... }.
-- opts: title, logX, xmin, xmax, ymin, ymax, fmt, xfmt, xticks,
-- quadrants = { topLeft, topRight, bottomLeft, bottomRight } labels,
-- xsplit, ysplit (where the quadrants divide).
---------------------------------------------------------------------------
function Charts.Scatter(c, x, y, w, h, points, opts)
	opts = opts or {}
	title(c, x, y, opts)
	local fmt = opts.fmt or Charts.Short
	local function tx(v) return opts.logX and log10(math.max(v, 1e-3)) or v end
	local xmin, xmax, ymin, ymax = opts.xmin and tx(opts.xmin), opts.xmax and tx(opts.xmax), opts.ymin, opts.ymax
	for _, p in ipairs(points) do
		local px = tx(p[1])
		if not opts.xmin then xmin = xmin and math.min(xmin, px) or px end
		if not opts.xmax then xmax = xmax and math.max(xmax, px) or px end
		if not opts.ymin then ymin = ymin and math.min(ymin, p[2]) or p[2] end
		if not opts.ymax then ymax = ymax and math.max(ymax, p[2]) or p[2] end
	end
	xmin, xmax = xmin or 0, xmax or 1
	if opts.logX then xmin, xmax = math.floor(xmin), math.ceil(xmax) end
	if xmax <= xmin then xmax = xmin + 1 end
	ymin = math.min(0, ymin or 0)
	ymax = niceMax(math.max(ymax or 1, ymin + 1), 4)
	local left = opts.axisWidth or 34
	local px0, pw = x + left, w - left
	yGrid(c, px0, y, pw, h, ymin, ymax, fmt)
	local function X(v) return px0 + (tx(v) - xmin) / (xmax - xmin) * pw end
	local function Y(v) return y + h - (v - ymin) / (ymax - ymin) * h end
	c:Box(px0, y, 1, h, AXIS[1], AXIS[2], AXIS[3], AXIS[4], "BORDER")
	-- x ticks: powers of ten on a log axis.
	local xf = opts.xfmt or Charts.Short
	if opts.logX then
		for e = xmin, xmax do
			local v = 10 ^ e
			local lx = X(v)
			c:Box(lx, y, 1, h, GRID[1], GRID[2], GRID[3], GRID[4], "BORDER")
			c:Text(lx, y + h + 3, xf(v), 9, nil, nil, nil, "CENTER")
		end
	else
		for _, v in ipairs(opts.xticks or {}) do c:Text(X(v), y + h + 3, xf(v), 9, nil, nil, nil, "CENTER") end
	end
	-- Quadrants.
	if opts.quadrants then
		local sx = opts.xsplit and X(opts.xsplit) or (px0 + pw / 2)
		local sy = opts.ysplit and Y(opts.ysplit) or (y + h / 2)
		c:Box(sx, y, 1, h, 1, 1, 1, 0.12, "BORDER")
		c:Box(px0, sy, pw, 1, 1, 1, 1, 0.12, "BORDER")
		local q = opts.quadrants
		local f = FX.UI.faint
		if q[1] then c:Text(px0 + 4, y + 3, q[1], 9, f[1], f[2], f[3]) end
		if q[2] then c:Text(px0 + pw - 4, y + 3, q[2], 9, 0.42, 0.88, 0.58, "RIGHT") end
		if q[3] then c:Text(px0 + 4, y + h - 13, q[3], 9, 1, 0.45, 0.4) end
		if q[4] then c:Text(px0 + pw - 4, y + h - 13, q[4], 9, f[1], f[2], f[3], "RIGHT") end
	end
	for _, p in ipairs(points) do
		local qx, qy = X(p[1]), Y(p[2])
		local s = p.size or (p.icon and 16 or 6)
		if p.icon then
			c:Box(qx - s / 2 - 1, qy - s / 2 - 1, s + 2, s + 2, p[3] or 1, p[4] or 1, p[5] or 1, 1, "OVERLAY")
			c:Icon(qx - s / 2, qy - s / 2, s, p.icon)
		else
			c:Box(qx - s / 2, qy - s / 2, s, s, p[3] or 1, p[4] or 1, p[5] or 1, 0.9, "OVERLAY")
		end
		c:Hit(qx - s / 2 - 2, qy - s / 2 - 2, s + 4, s + 4, p.tip, p.onClick)
	end
	if #points == 0 and opts.empty then
		c:Para(px0 + pw / 2, y + h / 2 - 12, opts.empty, 10, pw - 20)
	end
	if opts.xlabel then c:Text(px0 + pw, y + h + 15, opts.xlabel, 9, nil, nil, nil, "RIGHT") end
	-- The y axis is named on the title line, at the right.
	if opts.ylabel then c:Text(x + w, y - 14, "up: " .. opts.ylabel, 9, nil, nil, nil, "RIGHT") end
	return y + h + (opts.xlabel and 28 or 16)
end

---------------------------------------------------------------------------
-- Ladder: values marked along one axis, labels alternating above and
-- below. marks = { { label, value, r, g, b, strong = true }, ... }.
---------------------------------------------------------------------------
function Charts.Ladder(c, x, y, w, h, marks, opts)
	opts = opts or {}
	title(c, x, y, opts)
	local fmt = opts.fmt or Charts.Short
	local max = 0
	for _, m in ipairs(marks) do if m[2] then max = math.max(max, m[2]) end end
	max = niceMax(max * 1.05, 5)
	local mid = y + h / 2
	c:Box(x, mid - 1, w, 2, 1, 1, 1, 0.12, "BORDER")
	local step = niceStep(max, 5)
	local v = 0
	while v <= max + 1e-9 do
		local tx = x + v / max * w
		c:Box(tx, mid - 3, 1, 6, 1, 1, 1, 0.2, "BORDER")
		v = v + step
	end
	c:Text(x, mid + 4, fmt(0), 8, nil, nil, nil, "LEFT")
	c:Text(x + w, mid + 4, fmt(max), 8, nil, nil, nil, "RIGHT")
	local sorted = {}
	for _, m in ipairs(marks) do if m[2] then sorted[#sorted + 1] = m end end
	table.sort(sorted, function(a, b) return a[2] < b[2] end)
	-- Labels go into four lanes (above, below, further above, further
	-- below), each into the first lane where it does not touch the last.
	local LANES = { -36, 16, -60, 40 }
	local laneEnd = { -1e9, -1e9, -1e9, -1e9 }
	for _, m in ipairs(sorted) do
		local mx = x + m[2] / max * w
		local r, g, b = m[3] or 1, m[4] or 1, m[5] or 1
		local half = math.max(#m[1], #fmt(m[2])) * 2.9 + 4
		local lane = 1
		for i = 1, 4 do if mx - half > laneEnd[i] + 4 then lane = i break end if i == 4 then lane = 1 end end
		laneEnd[lane] = mx + half
		local off = LANES[lane]
		local tall = m.strong and 14 or 9
		c:Box(mx - (m.strong and 1.5 or 1), mid - tall, m.strong and 3 or 2, tall * 2, r, g, b, 1, "OVERLAY")
		if math.abs(off) > 20 then
			-- A thin leader line to a far lane.
			local y1, y2 = off < 0 and (mid + off + 20) or (mid + tall), off < 0 and (mid - tall) or (mid + off)
			c:Box(mx - 0.5, math.min(y1, y2), 1, math.abs(y2 - y1), r, g, b, 0.4, "BORDER")
		end
		local ly = mid + off
		c:Text(mx, ly, m[1], 9, r, g, b, "CENTER")
		c:Text(mx, ly + 10, fmt(m[2]), 9, FX.UI.text[1], FX.UI.text[2], FX.UI.text[3], "CENTER")
		c:Hit(mx - 6, mid - 30, 12, 60, m.tip or { m[1], { "Price", ME.Value.Money(m[2]) } })
	end
	return y + h
end
