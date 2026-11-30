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
	{ "healthText", "Health %" }, { "castbar", "Enemy casts" }, { "gameCastbar", "Cast progress" }, { "finish", "Wand edge" },
}

local panel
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

local function label(parent, text, anchor, y)
	local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y or -8)
	fs:SetText(text)
	return fs
end

-- A row of buttons choosing one value of db().key.
local function choiceRow(key, names, anchor, width)
	groups[key] = {}
	local prev
	for i, name in ipairs(names) do
		local short = type(name) == "table" and name[1] or (name:match("^(%S+)") or name)
		local b = button(panel, short, width, function()
			db()[key] = i
			apply()
		end)
		b.value = i
		if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4) end
		groups[key][i] = b
		prev = b
	end
	return groups[key][1]
end

-- A plain slider bound to db().key.
local function slider(key, text, min, max, step, fmt, anchor)
	local holder = CreateFrame("Frame", nil, panel)
	holder:SetSize(268, 26)
	holder:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
	local name = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	name:SetPoint("LEFT", 0, 0)
	name:SetWidth(76)
	name:SetJustifyH("LEFT")
	name:SetText(text)
	local s = CreateFrame("Slider", nil, holder)
	s:SetOrientation("HORIZONTAL")
	s:SetSize(150, 12)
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
	return holder
end

local function build()
	panel = CreateFrame("Frame", "MageEverythingPlateEditor", UIParent)
	panel:SetSize(296, 448)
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

	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 12, -10)
	title:SetText("Nameplates")
	local hint = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
	hint:SetText("Changes apply instantly. Drag this panel to move it.")
	local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 2, 2)
	close:SetScript("OnClick", function() Editor:Close() end)

	local l = label(panel, "Quick looks", hint, -10)
	local first
	local prev
	for i, p in ipairs(PRESETS) do
		local b = button(panel, p[1], 64, function()
			for k, v in pairs(p[2]) do db()[k] = v end
			apply()
		end)
		if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", l, "BOTTOMLEFT", 0, -4) end
		first = first or b
		prev = b
	end

	l = label(panel, "Style", first, -10)
	local row = choiceRow("style", ME.Plates.STYLES, l, 88)
	l = label(panel, "Bar texture", row, -10)
	row = choiceRow("texture", ME.Plates.TEXTURES, l, 64)
	l = label(panel, "Target marker", row, -10)
	row = choiceRow("marker", { "Glow", "Arrows", "Both" }, l, 88)

	l = label(panel, "Size", row, -10)
	local s = slider("width", "Width", 70, 220, 2, "%d", l)
	s = slider("height", "Height", 5, 24, 1, "%d", s)
	s = slider("scale", "Scale", 0.6, 2, 0.05, "%.2f", s)
	s = slider("fontScale", "Text size", 0.6, 1.6, 0.05, "%.2f", s)

	l = label(panel, "Show", s, -8)
	for i, t in ipairs(TOGGLES) do
		local b = button(panel, t[2], 134, function()
			db()[t[1]] = not db()[t[1]]
			apply()
		end)
		local col, r = (i - 1) % 2, math.floor((i - 1) / 2)
		b:SetPoint("TOPLEFT", l, "BOTTOMLEFT", col * 138, -4 - r * 24)
		toggles[t[1]] = b
	end

	local off = button(panel, "Plates on / off", 134, function()
		db().enabled = not db().enabled
		apply()
	end)
	off:SetPoint("BOTTOMLEFT", 12, 10)
	panel.onoff = off
	local done = button(panel, "Done", 134, function() Editor:Close() end)
	done:SetPoint("BOTTOMRIGHT", -12, 10)
	panel:Hide()
end

function Editor:Refresh()
	if not panel or not panel:IsShown() then return end
	for key, list in pairs(groups) do
		for _, b in ipairs(list) do b:SetSelected(db()[key] == b.value) end
	end
	for key, b in pairs(toggles) do b:SetSelected(db()[key] and true or false) end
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
