-- ClassEverything: quick nameplate editor.
-- /ce plates opens a panel with a row of sample plates above it. Every
-- click applies at once to the samples and to the real plates; no menus.
-- Top: the style grid (hover a style for what it is modelled on). Below it,
-- three columns: looks (texture, marker, health text, colour, font),
-- colours and sizes, and show / hide toggles.
local ME = ClassEverything
local Editor = ME:NewModule("PlateEditor")
local FX = ME.FX

local TOGGLES = {
	{ "threat", "Threat colours" }, { "fade", "Fade others" },
	{ "names", "Names" }, { "healthText", "Health text" },
	{ "debuffs", "Debuffs" }, { "castbar", "Enemy casts" },
	{ "castTimer", "Cast timer" }, { "castTarget", "Cast target" },
	{ "importantCast", "Important glow" }, { "finish", "Wand edge" },
	{ "targetBorder", "Target border" }, { "targetBigger", "Bigger target" },
	{ "focus", "Focus border" }, { "mouseover", "Mouseover" },
	{ "smooth", "Smooth health" }, { "trail", "Damage trail" },
	{ "spark", "Fill spark" }, { "absorbs", "Absorbs" },
	{ "raidIcon", "Raid icons" }, { "casterMark", "Caster mark" },
	{ "range", "Range" }, { "rangeTargetOnly", "Range: target only" },
}

local SWATCHES = {
	{ 0.72, 0.12, 0.10 }, { 0.55, 0.04, 0.12 }, { 0.95, 0.45, 0.10 }, { 0.62, 0.30, 0.95 },
	{ 0.25, 0.55, 1.00 }, { 0.20, 0.75, 0.35 }, { 0.55, 0.55, 0.60 },
}

local panel
local swatchButtons = {}
local groups = {}   -- key -> list of option buttons
local toggles = {}
local sliders = {}

local function db() return ME.db.plates end

local function apply()
	ME.Plates:ApplySettings()
	Editor:Refresh()
end

local function button(parent, text, width, onClick, tip)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width, 20)
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAllPoints()
	b.bg:SetColorTexture(0.12, 0.12, 0.18, 0.95)
	b.border = FX.Border(b, 1, 0.3, 0.3, 0.4, 1)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.text:SetPoint("LEFT", 3, 0)
	b.text:SetPoint("RIGHT", -3, 0)
	b.text:SetWordWrap(false)
	b.text:SetText(text)
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.1)
	b:SetScript("OnClick", onClick)
	if tip then
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(text, 1, 1, 1)
			GameTooltip:AddLine(tip, nil, nil, nil, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	end
	function b:SetSelected(on)
		local t = FX.Theme()
		if on then
			self.bg:SetColorTexture(t.r * 0.35, t.g * 0.35, t.b * 0.35, 0.95)
			self.border:SetColor(t.r, t.g, t.b, 1)
			self.text:SetTextColor(1, 1, 1)
		else
			self.bg:SetColorTexture(0.12, 0.12, 0.18, 0.95)
			self.border:SetColor(0.3, 0.3, 0.4, 1)
			self.text:SetTextColor(0.75, 0.75, 0.75)
		end
	end
	return b
end

-- Layout: everything is placed top to bottom at a running offset per
-- column, and the panel is sized to fit at the end, so nothing overlaps.
local PAD, COL, GAP = 12, 272, 16
local FULL = COL * 3 + GAP * 2
local cursor = 0
local colX = 0      -- left edge of the column being laid out
local width = COL   -- width of the column being laid out

local function place(frame, x, height, gap)
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD + colX + (x or 0), -cursor)
	if height then cursor = cursor + height + (gap or 6) end
end

local function heading(text)
	cursor = cursor + 6
	local fs = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	place(fs, 0, 12, 4)
	fs:SetText(text)
end

-- A row of equal buttons, wrapping onto new rows of `perRow`.
local function buttonRow(items, perRow, make)
	local bw = math.floor((width - (perRow - 1) * 4) / perRow)
	local rows = math.ceil(#items / perRow)
	local top = cursor
	for i, item in ipairs(items) do
		local col, r = (i - 1) % perRow, math.floor((i - 1) / perRow)
		local b = make(item, i, bw)
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD + colX + col * (bw + 4), -(top + r * 24))
	end
	cursor = top + rows * 24 + 2
end

local function label(item)
	if type(item) == "table" then return item[1] end
	return ((item:match("^([^%(]+)") or item):gsub("%s+$", ""))
end

local function choiceRow(key, names, perRow)
	groups[key] = {}
	buttonRow(names, perRow, function(name, i, bw)
		local b = button(panel, label(name), bw, function()
			db()[key] = i
			apply()
		end, type(name) == "table" and name.desc or nil)
		b.value = i
		groups[key][i] = b
		-- Previews: a strip of the bar texture, the font in its own face.
		if key == "texture" and type(name) == "table" then
			local strip = b:CreateTexture(nil, "ARTWORK")
			strip:SetPoint("BOTTOMLEFT", 2, 2)
			strip:SetPoint("BOTTOMRIGHT", -2, 2)
			strip:SetHeight(5)
			if not (name.atlas and FX.SetAtlasOr(strip, name.atlas, nil)) then strip:SetTexture(name[2]) end
			local c = db().hostileColor
			strip:SetVertexColor(c[1], c[2], c[3])
			b.text:ClearAllPoints()
			b.text:SetPoint("TOP", 0, -2)
		elseif key == "font" and type(name) == "table" and name[2] then
			pcall(b.text.SetFont, b.text, name[2], 11, "")
		end
		return b
	end)
end

-- A plain slider bound to db().key.
local function slider(key, text, min, max, step, fmt)
	local holder = CreateFrame("Frame", nil, panel)
	holder:SetSize(width, 22)
	place(holder, 0, 22, 4)
	local name = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	name:SetPoint("LEFT", 0, 0)
	name:SetWidth(76)
	name:SetJustifyH("LEFT")
	name:SetText(text)
	local s = CreateFrame("Slider", nil, holder)
	s:SetOrientation("HORIZONTAL")
	s:SetSize(150, 14)
	s:SetPoint("LEFT", name, "RIGHT", 4, 0)
	s:SetMinMaxValues(min, max)
	s:SetValueStep(step)
	s:SetObeyStepOnDrag(true)
	local track = s:CreateTexture(nil, "BACKGROUND")
	track:SetPoint("LEFT")
	track:SetPoint("RIGHT")
	track:SetHeight(4)
	track:SetColorTexture(0.25, 0.25, 0.32, 1)
	local thumb = s:CreateTexture(nil, "OVERLAY")
	thumb:SetSize(10, 16)
	thumb:SetColorTexture(0.85, 0.85, 0.95, 1)
	s:SetThumbTexture(thumb)
	local value = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	value:SetPoint("LEFT", s, "RIGHT", 8, 0)
	s:SetScript("OnValueChanged", function(self, v, byUser)
		v = math.floor(v / step + 0.5) * step
		value:SetText(fmt:format(v))
		if byUser and db()[key] ~= v then
			db()[key] = v
			ME.Plates:ApplySettings()
		end
	end)
	-- Mouse wheel nudges by one step.
	s:EnableMouseWheel(true)
	s:SetScript("OnMouseWheel", function(self, delta)
		local v = math.max(min, math.min(max, (db()[key] or min) + delta * step))
		db()[key] = v
		self:SetValue(v)
		ME.Plates:ApplySettings()
	end)
	sliders[key] = s
end

local function column(i, top)
	colX = (i - 1) * (COL + GAP)
	width = COL
	cursor = top
end

local function build()
	panel = CreateFrame("Frame", "ClassEverythingPlateEditor", UIParent)
	panel:SetWidth(FULL + PAD * 2)
	panel:SetFrameStrata("DIALOG")
	panel:SetClampedToScreen(true)
	panel:EnableMouse(true)
	panel:SetMovable(true)
	panel:RegisterForDrag("LeftButton")
	panel:SetScript("OnDragStart", panel.StartMoving)
	panel:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local p, _, rp, x, y = self:GetPoint(1)
		if p then ME.db.pos.plateeditor2 = { p, rp, x, y } end
	end)
	ME:RestorePosition(panel, "plateeditor2", "BOTTOM", 0, 24)
	if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingPlateEditor") end
	-- However it closes (Done, the X, Escape, a fight), the samples go too.
	panel:HookScript("OnHide", function() Editor:Closed() end)
	FX.Glass(panel, 0.41, 0.8, 0.94, { tint = 60 })
	panel:HookScript("OnShow", function(self) FX.Appear(self) end)
	local close = FX.CloseButton(panel)
	close:SetPoint("TOPRIGHT", -5, -5)
	close:SetScript("OnClick", function() Editor:Close() end)

	colX, width, cursor = 0, FULL, 10
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	FX.Font(title, 13)
	place(title, 0, 14, 2)
	title:SetText("Nameplates")
	local hint = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetWidth(FULL - 30)
	hint:SetJustifyH("LEFT")
	place(hint, 0, 24, 4)
	hint:SetText("Click to apply instantly. Hover a style to see what it is modelled on. A style sets size, texture and font; adjust from there. Drag to move.")

	heading(("Style (%d)"):format(#ME.Plates.STYLES))
	choiceRow("style", ME.Plates.STYLES, 8)
	local top = cursor + 4

	-- Column 1: looks.
	column(1, top)
	heading("Bar texture")
	choiceRow("texture", ME.Plates.TEXTURES, 5)
	heading("Target marker")
	choiceRow("marker", ME.Plates.MARKERS, 4)
	heading("Health text")
	choiceRow("healthMode", ME.Plates.HEALTH_MODES, 3)
	heading("Bar colour")
	choiceRow("colorMode", ME.Plates.COLOR_MODES, 4)
	heading("Font")
	choiceRow("font", ME.Plates.FONTS, 5)
	local end1 = cursor

	-- Column 2: colours and sizes.
	column(2, top)
	heading("Enemy colour (Custom picks any colour)")
	Editor.ColorRow("hostileColor")
	heading("Neutral colour")
	Editor.ColorRow("neutralColor")
	heading("Size")
	slider("width", "Width", 60, 240, 2, "%d")
	slider("height", "Height", 2, 30, 1, "%d")
	slider("scale", "Scale", 0.6, 2, 0.05, "%.2f")
	slider("fontScale", "Text size", 0.6, 1.6, 0.05, "%.2f")
	slider("castHeight", "Cast height", 3, 24, 1, "%d")
	slider("auraSize", "Debuff size", 10, 32, 1, "%d")
	slider("fadeAlpha", "Others' alpha", 0.2, 1, 0.05, "%.2f")
	heading("Distance shown as")
	choiceRow("rangeMode", { { "Estimate  ~23", desc = "A number that moves with the mob, worked out from when it crosses each range edge and how fast. Marked ~ because the game only tells addons the band." }, { "Band  20-25", desc = "The band the game confirms: farther than the first number, no farther than the second." } }, 2)
	local end2 = cursor

	-- Column 3: show / hide.
	column(3, top)
	heading("Show")
	buttonRow(TOGGLES, 2, function(t, _, bw)
		local b = button(panel, t[2], bw, function()
			db()[t[1]] = not db()[t[1]]
			apply()
		end)
		toggles[t[1]] = b
		return b
	end)
	heading("Game setting")
	buttonRow({ "stack" }, 1, function(_, _, bw)
		local b = button(panel, "Stack plates (no overlap)", bw, function()
			ME.Plates.SetStacking(not ME.Plates.Stacking())
			Editor:Refresh()
		end, "The game's own setting for enemies: stacked plates never overlap; overlapping ones stay over their mobs. Out of combat only.")
		panel.stack = b
		return b
	end)
	local end3 = cursor

	-- Footer across the panel.
	colX, width = 0, FULL
	cursor = math.max(end1, end2, end3) + 8
	buttonRow({ "onoff", "reset", "colours", "done" }, 4, function(kind, _, bw)
		local b
		if kind == "onoff" then
			b = button(panel, "Plates on / off", bw, function()
				db().enabled = not db().enabled
				apply()
			end)
			panel.onoff = b
		elseif kind == "reset" then
			b = button(panel, "Reset size, texture and font", bw, function() Editor:ResetStyle() end,
				"Back to the chosen style's own size, texture and font. Asks first; Undo puts yours back.")
		elseif kind == "colours" then
			b = button(panel, "Reset colours", bw, function() Editor:ResetColors() end,
				"Enemy and neutral colours back to the defaults. Asks first; Undo puts yours back.")
		else
			b = button(panel, "Done", bw, function() Editor:Close() end)
		end
		return b
	end)
	cursor = cursor + PAD - 2
	panel:SetHeight(cursor)
	panel:Hide()
end

-- Opens Blizzard's colour picker for db().key.
local function pickColor(key)
	local c = db()[key]
	local before = { c[1], c[2], c[3] }
	local function set(r, g, b)
		db()[key] = { r, g, b }
		ME.Plates:ApplySettings()
		Editor:Refresh()
	end
	ColorPickerFrame:SetupColorPickerAndShow({
		r = c[1], g = c[2], b = c[3], hasOpacity = false,
		swatchFunc = function() set(ColorPickerFrame:GetColorRGB()) end,
		cancelFunc = function() set(before[1], before[2], before[3]) end,
	})
end

-- A row of colour swatches plus Custom, bound to db().key = { r, g, b }.
function Editor.ColorRow(key)
	swatchButtons[key] = {}
	local items = {}
	for _, c in ipairs(SWATCHES) do items[#items + 1] = c end
	items[#items + 1] = "custom"
	local top = cursor
	local x = 0
	for _, item in ipairs(items) do
		local b
		if item == "custom" then
			b = button(panel, "Custom", width - x, function() pickColor(key) end)
		else
			b = button(panel, "", 26, function()
				db()[key] = { item[1], item[2], item[3] }
				apply()
			end)
			b.bg:SetColorTexture(item[1], item[2], item[3], 1)
			b.color = item
			local base = b.SetSelected
			function b:SetSelected(on)
				base(self, on)
				self.bg:SetColorTexture(item[1], item[2], item[3], 1)
			end
			swatchButtons[key][#swatchButtons[key] + 1] = b
		end
		b:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD + colX + x, -top)
		x = x + 30
	end
	cursor = top + 26
end

function Editor:Refresh()
	if not panel or not panel:IsShown() then return end
	for key, list in pairs(groups) do
		for _, b in ipairs(list) do b:SetSelected(db()[key] == b.value) end
	end
	for key, b in pairs(toggles) do b:SetSelected(db()[key] ~= false and db()[key] ~= nil) end
	for key, list in pairs(swatchButtons) do
		local cur = db()[key]
		for _, b in ipairs(list) do
			local c = b.color
			b:SetSelected(math.abs(c[1] - cur[1]) < 0.01 and math.abs(c[2] - cur[2]) < 0.01 and math.abs(c[3] - cur[3]) < 0.01)
		end
	end
	for key, s in pairs(sliders) do s:SetValue(db()[key] or 0) end
	panel.onoff:SetSelected(db().enabled)
	panel.onoff.text:SetText(db().enabled and "Plates: on" or "Plates: off")
	panel.stack:SetSelected(ME.Plates.Stacking())
end

function Editor:Open()
	if not panel then build() end
	panel:Show()
	ME.Plates:Test(true, panel)
	self:Refresh()
end

function Editor:IsOpen() return panel ~= nil and panel:IsShown() end

function Editor:Close()
	if panel then panel:Hide() end
	-- Hiding runs Closed (OnHide); called here too in case it was hidden already.
	self:Closed()
end

-- The panel was hidden by any route: put the sample plates away (back to
-- their own place while demo mode still plays).
function Editor:Closed()
	local P = ME.Plates
	if ME.demo then
		P.testAnchorTo = nil
		if P.demoAnchor then
			local d = P.demoAnchor.meDefault or { "TOP", 0, -60 }
			ME:RestorePosition(P.demoAnchor, "platetest2", d[1], d[2], d[3])
		end
		P:Test(true)
	else
		P:Test(false)
	end
end

local STYLE_KEYS = { "width", "height", "texture", "castHeight", "auraSize", "font", "appliedStyle" }

-- Keeps the listed settings so Undo can put them back.
local function snapshot(keys)
	local d, saved = db(), {}
	for _, k in ipairs(keys) do saved[k] = type(d[k]) == "table" and CopyTable(d[k]) or d[k] end
	return function()
		for _, k in ipairs(keys) do db()[k] = saved[k] end
		apply()
	end
end

function Editor:ResetStyle()
	ME.Confirm("Reset the plates' size, texture and font to the chosen style's own?", function()
		local undo = snapshot(STYLE_KEYS)
		ME.Plates:ApplyStyleDefaults(true)
		apply()
		return undo
	end, { yes = "Reset", what = "resetting the plate size, texture and font", done = "Size, texture and font are back to the style's." })
end

function Editor:ResetColors()
	ME.Confirm("Reset the enemy and neutral plate colours to the defaults?", function()
		local undo = snapshot({ "hostileColor", "neutralColor" })
		for _, k in ipairs({ "hostileColor", "neutralColor" }) do db()[k] = CopyTable(ME.defaults.plates[k]) end
		apply()
		return undo
	end, { yes = "Reset", what = "resetting the plate colours", done = "Plate colours are back to the defaults." })
end

function Editor:Toggle()
	if panel and panel:IsShown() then self:Close() else self:Open() end
end

function Editor:OnLogin()
	-- Opening a fight closes the editor and the sample plates.
	ME:On("PLAYER_REGEN_DISABLED", function()
		if panel and panel:IsShown() then Editor:Close() end
	end)
end
