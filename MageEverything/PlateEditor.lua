-- MageEverything: quick nameplate editor.
-- /mage plates opens a small panel next to sample plates. Every click
-- applies at once to the samples and to the real plates; no menus.
local _, ME = ...
local Editor = ME:NewModule("PlateEditor")
local FX = ME.FX

local PRESETS = {
	{ "Arcane glow", { style = 1, texture = 1, marker = 3, width = 128, height = 11, scale = 1.0, fontScale = 1.0, healthText = true } },
	{ "Clean flat",  { style = 2, texture = 3, marker = 1, width = 120, height = 10, scale = 1.0, fontScale = 1.0, healthText = true } },
	{ "Minimal",     { style = 3, texture = 3, marker = 2, width = 100, height = 8,  scale = 0.95, fontScale = 0.9, healthText = false } },
	{ "Big & bold",  { style = 1, texture = 2, marker = 3, width = 170, height = 16, scale = 1.1, fontScale = 1.2, healthText = true } },
}

local TOGGLES = {
	{ "threat", "Threat colours" }, { "fade", "Fade others" }, { "names", "Names" }, { "debuffs", "Debuffs" },
	{ "healthText", "Health text" }, { "castbar", "Enemy casts" }, { "gameCastbar", "Cast progress" }, { "finish", "Wand edge" },
	{ "targetBorder", "Target border" }, { "targetBigger", "Bigger target" },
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

local function button(parent, text, width, onClick)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width, 20)
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAllPoints()
	b.bg:SetColorTexture(0.12, 0.12, 0.18, 0.95)
	b.border = FX.Border(b, 1, 0.3, 0.3, 0.4, 1)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.text:SetPoint("CENTER")
	b.text:SetText(text)
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.1)
	b:SetScript("OnClick", onClick)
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

-- Layout: everything is placed top to bottom at a running offset, and the
-- panel is sized to fit at the end, so nothing can overlap.
local PAD, INNER, GAP = 12, 272, 20
local cursor = 0
local colX = 0 -- left edge of the column being laid out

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
	local width = math.floor((INNER - (perRow - 1) * 4) / perRow)
	local rows = math.ceil(#items / perRow)
	local top = cursor
	for i, item in ipairs(items) do
		local col, r = (i - 1) % perRow, math.floor((i - 1) / perRow)
		local b = make(item, i, width)
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD + colX + col * (width + 4), -(top + r * 24))
	end
	cursor = top + rows * 24 + 2
end

local function choiceRow(key, names, perRow)
	groups[key] = {}
	buttonRow(names, perRow, function(name, i, width)
		local text = type(name) == "table" and name[1] or (name:match("^([^%(]+)") or name):gsub("%s+$", "")
		local b = button(panel, text, width, function()
			db()[key] = i
			apply()
		end)
		b.value = i
		groups[key][i] = b
		return b
	end)
end

-- A plain slider bound to db().key.
local function slider(key, text, min, max, step, fmt)
	local holder = CreateFrame("Frame", nil, panel)
	holder:SetSize(INNER, 22)
	place(holder, 0, 22, 4)
	local name = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	name:SetPoint("LEFT", 0, 0)
	name:SetWidth(70)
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

local function build()
	panel = CreateFrame("Frame", "MageEverythingPlateEditor", UIParent)
	panel:SetWidth(INNER * 2 + GAP + PAD * 2)
	panel:SetFrameStrata("DIALOG")
	panel:SetClampedToScreen(true)
	panel:EnableMouse(true)
	panel:SetMovable(true)
	panel:RegisterForDrag("LeftButton")
	panel:SetScript("OnDragStart", panel.StartMoving)
	panel:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local p, _, rp, x, y = self:GetPoint(1)
		if p then ME.db.pos.plateeditor = { p, rp, x, y } end
	end)
	ME:RestorePosition(panel, "plateeditor", "RIGHT", -40, 0)
	if UISpecialFrames then table.insert(UISpecialFrames, "MageEverythingPlateEditor") end
	local bg = panel:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.035, 0.04, 0.085, 0.96)
	FX.Border(panel, 1, 0.41, 0.8, 0.94, 1)
	local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 2, 2)
	close:SetScript("OnClick", function() Editor:Close() end)

	cursor = 10
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	place(title, 0, 14, 2)
	title:SetText("Nameplates")
	local hint = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	place(hint, 0, 12, 4)
	hint:SetText("Changes apply instantly. Drag this panel to move it.")

	heading("Quick looks")
	buttonRow(PRESETS, 2, function(p, _, width)
		return button(panel, p[1], width, function()
			for k, v in pairs(p[2]) do db()[k] = v end
			apply()
		end)
	end)
	heading("Style")
	choiceRow("style", ME.Plates.STYLES, 3)
	heading("Bar texture")
	choiceRow("texture", ME.Plates.TEXTURES, 4)
	heading("Target marker")
	choiceRow("marker", { "Glow", "Arrows", "Both", "None" }, 4)
	heading("Health text")
	choiceRow("healthMode", ME.Plates.HEALTH_MODES, 4)
	local top, leftEnd = 10 + 14 + 2 + 12 + 4, nil
	-- Right column.
	leftEnd = cursor
	colX, cursor = INNER + GAP, top
	heading("Enemy colour (Custom picks any colour)")
	Editor.ColorRow("hostileColor")
	heading("Neutral colour")
	Editor.ColorRow("neutralColor")
	heading("Size")
	slider("width", "Width", 70, 220, 2, "%d")
	slider("height", "Height", 5, 24, 1, "%d")
	slider("scale", "Scale", 0.6, 2, 0.05, "%.2f")
	slider("fontScale", "Text size", 0.6, 1.6, 0.05, "%.2f")
	heading("Show")
	buttonRow(TOGGLES, 2, function(t, _, width)
		local b = button(panel, t[2], width, function()
			db()[t[1]] = not db()[t[1]]
			apply()
		end)
		toggles[t[1]] = b
		return b
	end)

	-- Footer under the taller column, across both.
	colX = 0
	cursor = math.max(cursor, leftEnd) + 8
	local w = math.floor((INNER - 4) / 2)
	local off = button(panel, "Plates on / off", w, function()
		db().enabled = not db().enabled
		apply()
	end)
	off:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -cursor)
	panel.onoff = off
	local done = button(panel, "Done", w, function() Editor:Close() end)
	done:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, -cursor)
	cursor = cursor + 20 + PAD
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
			b = button(panel, "Custom", 272 - x, function() pickColor(key) end)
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
	for key, b in pairs(toggles) do b:SetSelected(db()[key] and true or false) end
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
end

function Editor:Open()
	if not panel then build() end
	ME.Plates:Test(true)
	panel:Show()
	self:Refresh()
end

function Editor:Close()
	if panel then panel:Hide() end
	ME.Plates:Test(false)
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
