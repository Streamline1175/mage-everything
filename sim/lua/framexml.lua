-- Class Everything simulator: the parts of Blizzard's FrameXML the addon
-- touches. That covers CreateFrame and its templates, fonts, GameTooltip,
-- timers, hooks, chat output and the aura containers the client fills in
-- itself.
local UI = SIMUI
local ST = UI.state
local rawtype = type

---------------------------------------------------------------------------
-- Fonts (sizes and colours as in the client's Fonts.xml)
---------------------------------------------------------------------------
local FRIZ, ARIALN, NUM = "Fonts\\FRIZQT__.TTF", "Fonts\\ARIALN.TTF", "Fonts\\ARIALN.TTF"
STANDARD_TEXT_FONT = FRIZ
local fonts = {
	{ "GameFontNormal", 12, FRIZ, "", 1, 0.82, 0 },
	{ "GameFontHighlight", 12, FRIZ, "", 1, 1, 1 },
	{ "GameFontDisable", 12, FRIZ, "", 0.5, 0.5, 0.5 },
	{ "GameFontNormalSmall", 10, FRIZ, "", 1, 0.82, 0 },
	{ "GameFontHighlightSmall", 10, FRIZ, "", 1, 1, 1 },
	{ "GameFontDisableSmall", 10, FRIZ, "", 0.5, 0.5, 0.5 },
	{ "GameFontNormalLarge", 16, FRIZ, "", 1, 0.82, 0 },
	{ "GameFontHighlightLarge", 16, FRIZ, "", 1, 1, 1 },
	{ "GameFontNormalHuge", 20, FRIZ, "", 1, 0.82, 0 },
	{ "GameFontNormalMed3", 14, FRIZ, "", 1, 0.82, 0 },
	{ "GameFontRed", 12, FRIZ, "", 1, 0.1, 0.1 },
	{ "GameFontGreen", 12, FRIZ, "", 0.1, 1, 0.1 },
	{ "NumberFontNormal", 14, NUM, "OUTLINE", 1, 1, 1 },
	{ "NumberFontNormalSmall", 12, NUM, "OUTLINE", 1, 1, 1 },
	{ "NumberFontNormalSmallGray", 12, NUM, "OUTLINE", 0.6, 0.6, 0.6 },
	{ "NumberFontNormalLarge", 16, NUM, "OUTLINE", 1, 1, 1 },
	{ "ChatFontNormal", 14, ARIALN, "", 1, 1, 1 },
	{ "SystemFont_Shadow_Med1", 12, FRIZ, "", 1, 1, 1 },
	{ "GameTooltipHeaderText", 14, FRIZ, "", 1, 1, 1 },
	{ "GameTooltipText", 12, FRIZ, "", 1, 1, 1 },
	{ "GameTooltipTextSmall", 10, FRIZ, "", 1, 1, 1 },
}
for _, f in ipairs(fonts) do UI.fontObject(f[1], f[2], f[3], f[4], f[5], f[6], f[7]) end
function CreateFont(name) return UI.CreateFont(name) end

---------------------------------------------------------------------------
-- CreateFrame and templates
---------------------------------------------------------------------------
local TYPES = { Frame = "Frame", Button = "Button", CheckButton = "CheckButton", StatusBar = "StatusBar", Slider = "Slider",
	EditBox = "EditBox", ScrollFrame = "ScrollFrame", Cooldown = "Cooldown", GameTooltip = "GameTooltip", AuraContainer = "AuraContainer",
	Model = "Frame", PlayerModel = "Frame", MessageFrame = "Frame", ScrollingMessageFrame = "Frame", SimpleHTML = "Frame", ColorSelect = "Frame",
	DressUpModel = "Frame", MovieFrame = "Frame", Minimap = "Frame" }
local templates = {}
UI.templates = templates

local function applyTemplates(f, list, kind)
	if not list or list == "" then return end
	for t in tostring(list):gmatch("[^,%s]+") do
		local fn = templates[t]
		if fn then fn(f, kind)
		else
			UI.Violation("template", "CreateFrame: template not in this client: " .. t)
			error("CreateFrame: Couldn't find inherited node \"" .. t .. "\"", 3)
		end
	end
end

function CreateFrame(kind, name, parent, template, id)
	local cls = TYPES[kind]
	if not cls then
		UI.Violation("frame", "CreateFrame: unknown frame type " .. tostring(kind))
		error("CreateFrame: Unknown frame type '" .. tostring(kind) .. "'", 2)
	end
	if kind == "AuraContainer" and template ~= "CustomAuraContainerTemplate" then
		error("CreateFrame: AuraContainer needs CustomAuraContainerTemplate", 2)
	end
	local f = UI.newFrame(cls, kind, name, parent, template)
	local st = ST[f]
	-- Who made it: the addon's own frames are the ones the checks look at.
	local info = debug.getinfo(2, "Sl")
	local src = info and info.source or ""
	if src:find("^@ClassEverything[_%a]*/") then st.owner = src:sub(2) .. ":" .. (info.currentline or 0); st.site = st.owner
	elseif parent and ST[parent] and ST[parent].owner then st.owner = ST[parent].owner end
	if cls == "Button" or cls == "CheckButton" then st.clicks = { LeftButtonUp = true } end
	if cls == "Slider" then st.min, st.max, st.value = 0, 0, 0 end
	if cls == "EditBox" then st.font, st.fontSize, st.mouse, st.motion, st.autoFocus, st.text = FRIZ, 12, true, true, true, "" end
	if cls == "Button" or cls == "CheckButton" or cls == "Slider" then st.mouse, st.motion = true, true end
	if cls == "Cooldown" then st.cdFrame = true end
	if id then st.id = id end
	applyTemplates(f, template, kind)
	if st.scripts and st.scripts.OnLoad then UI.Call(st.scripts.OnLoad, f) end
	return f
end

templates.SecureActionButtonTemplate = function(f)
	ST[f].protected = true
	ST[f].clicks = { LeftButtonUp = true }
end
templates.SecureHandlerStateTemplate = function(f) ST[f].protected = true end
templates.SecureUnitButtonTemplate = function(f) ST[f].protected = true end
templates.CooldownFrameTemplate = function(f) end
templates.CustomAuraContainerTemplate = function(f) end
templates.BackdropTemplate = function(f)
	-- BackdropTemplateMixin, simplified: a background fill plus four edges.
	f.SetBackdrop = function(self, b)
		local st = ST[self]
		st.backdrop = b
		if not b then for _, t in ipairs(st.bd or {}) do t:Hide() end return end
		if not st.bd then
			st.bd = {}
			for i = 1, 5 do st.bd[i] = self:CreateTexture(nil, "BACKGROUND", nil, -8) end
		end
		local e = b.edgeSize or 1
		local bg, t, bt, l, r = unpack(st.bd)
		local ins = b.insets or {}
		bg:ClearAllPoints(); bg:SetPoint("TOPLEFT", ins.left or 0, -(ins.top or 0)); bg:SetPoint("BOTTOMRIGHT", -(ins.right or 0), ins.bottom or 0)
		bg:SetTexture(b.bgFile)
		t:ClearAllPoints(); t:SetPoint("TOPLEFT"); t:SetPoint("TOPRIGHT"); t:SetHeight(e)
		bt:ClearAllPoints(); bt:SetPoint("BOTTOMLEFT"); bt:SetPoint("BOTTOMRIGHT"); bt:SetHeight(e)
		l:ClearAllPoints(); l:SetPoint("TOPLEFT"); l:SetPoint("BOTTOMLEFT"); l:SetWidth(e)
		r:ClearAllPoints(); r:SetPoint("TOPRIGHT"); r:SetPoint("BOTTOMRIGHT"); r:SetWidth(e)
		for i = 2, 5 do st.bd[i]:SetColorTexture(1, 1, 1, b.edgeFile and 1 or 0) end
		for _, x in ipairs(st.bd) do x:Show() end
	end
	f.SetBackdropColor = function(self, r, g, b, a) local bd = ST[self].bd if bd then bd[1]:SetVertexColor(r, g, b, a) end end
	f.SetBackdropBorderColor = function(self, r, g, b, a) local bd = ST[self].bd if bd then for i = 2, 5 do bd[i]:SetVertexColor(r, g, b, a) end end end
	f.ApplyBackdrop = function() end
end

-- The red Blizzard panel button.
templates.UIPanelButtonTemplate = function(f)
	f:SetNormalTexture("Interface\\Buttons\\UI-Panel-Button-Up")
	ST[f].normalTex:SetTexCoord(0, 0.625, 0, 0.6875)
	f:SetHighlightTexture("Interface\\Buttons\\UI-Panel-Button-Highlight", "ADD")
	ST[f].highlightTex:SetTexCoord(0, 0.625, 0, 0.6875)
	f:SetNormalFontObject("GameFontNormal")
end
templates.UIPanelCloseButton = function(f)
	f:SetSize(32, 32)
	f:SetNormalTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Up")
	f:SetHighlightTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Highlight", "ADD")
	f:SetScript("OnClick", function(self) local p = self:GetParent() if p then p:Hide() end end)
end
templates.UICheckButtonTemplate = function(f)
	f:SetSize(26, 26)
	f:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
	f:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight", "ADD")
	f:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
	f.Text = f:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	f.Text:SetPoint("LEFT", f, "RIGHT", 0, 1)
end
templates.InputBoxTemplate = function(f)
	local l = f:CreateTexture(nil, "BACKGROUND")
	l:SetColorTexture(0, 0, 0, 0.5); l:SetPoint("TOPLEFT", -5, 0); l:SetPoint("BOTTOMRIGHT", 0, 0)
	f:SetFontObject("ChatFontNormal")
end

-- UIPanelScrollFrameTemplate: a scroll bar just outside the right edge,
-- with up/down buttons, and mouse wheel scrolling.
templates.UIPanelScrollFrameTemplate = function(f)
	local st = ST[f]
	local name = st.name
	local bar = CreateFrame("Slider", name and (name .. "ScrollBar"), f)
	bar:SetPoint("TOPLEFT", f, "TOPRIGHT", 6, -16)
	bar:SetPoint("BOTTOMLEFT", f, "BOTTOMRIGHT", 6, 16)
	bar:SetWidth(16)
	bar:SetValueStep(1)
	local track = bar:CreateTexture(nil, "BACKGROUND")
	track:SetAllPoints()
	track:SetColorTexture(0, 0, 0, 0.35)
	local thumb = bar:CreateTexture(nil, "OVERLAY")
	thumb:SetTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
	thumb:SetSize(18, 24)
	thumb:SetTexCoord(0.2, 0.8, 0.125, 0.875)
	bar:SetThumbTexture(thumb)
	ST[bar].orient = "VERTICAL"
	bar:SetScript("OnValueChanged", function(self, v) f:SetVerticalScroll(v) end)
	local function arrow(dir)
		local b = CreateFrame("Button", name and (name .. "ScrollBar" .. (dir < 0 and "ScrollUpButton" or "ScrollDownButton")), bar)
		b:SetSize(18, 16)
		if dir < 0 then b:SetPoint("BOTTOM", bar, "TOP", 0, 0) else b:SetPoint("TOP", bar, "BOTTOM", 0, 0) end
		b:SetNormalTexture(dir < 0 and "Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-Up" or "Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")
		ST[b].normalTex:SetTexCoord(0.2, 0.8, 0.25, 0.75)
		b:SetHighlightTexture(dir < 0 and "Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-Highlight" or "Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Highlight", "ADD")
		b:SetScript("OnClick", function() bar:SetValue(bar:GetValue() + dir * 20) end)
		return b
	end
	f.ScrollBar = bar
	bar.ScrollUpButton = arrow(-1)
	bar.ScrollDownButton = arrow(1)
	f:EnableMouseWheel(true)
	f:SetScript("OnMouseWheel", function(self, delta) bar:SetValue(bar:GetValue() - delta * 20) end)
	st.isPanelScroll = true
	st.scrollBar = bar
end

-- Keeps template scroll bars in step with their child's height.
function UI.SyncScrollBars()
	for _, f in ipairs(UI.frames) do
		local st = ST[f]
		if st.isPanelScroll then
			local range = f:GetVerticalScrollRange()
			local bar = st.scrollBar
			local bs = ST[bar]
			bs.min, bs.max = 0, range
			if (bs.value or 0) > range then bar:SetValue(range) end
			if range <= 0 then bar:Hide() else bar:Show() end
		end
	end
end

---------------------------------------------------------------------------
-- GameTooltip
---------------------------------------------------------------------------
UI.class("GameTooltip", "Frame", { "SimpleFrameAPI" }, {})
local tipPostCalls = {}
local function newTooltip(name)
	local tip = UI.newFrame("GameTooltip", "GameTooltip", name, UIParent)
	local st = ST[tip]
	st.strata = "TOOLTIP"
	st.shown = false
	st.isTooltip = true
	st.lines = {}
	local bg = tip:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.03, 0.03, 0.06, 0.92)
	st.border = {}
	for i = 1, 4 do
		local e = tip:CreateTexture(nil, "BORDER")
		e:SetColorTexture(0.55, 0.55, 0.6, 0.9)
		st.border[i] = e
	end
	st.border[1]:SetPoint("TOPLEFT"); st.border[1]:SetPoint("TOPRIGHT"); st.border[1]:SetHeight(1)
	st.border[2]:SetPoint("BOTTOMLEFT"); st.border[2]:SetPoint("BOTTOMRIGHT"); st.border[2]:SetHeight(1)
	st.border[3]:SetPoint("TOPLEFT"); st.border[3]:SetPoint("BOTTOMLEFT"); st.border[3]:SetWidth(1)
	st.border[4]:SetPoint("TOPRIGHT"); st.border[4]:SetPoint("BOTTOMRIGHT"); st.border[4]:SetWidth(1)
	return tip
end

local function tipLine(tip, i)
	local st = ST[tip]
	local L = st.lines[i]
	if not L then
		local name = st.name
		L = {
			left = tip:CreateFontString(name and (name .. "TextLeft" .. i), "ARTWORK", i == 1 and "GameTooltipHeaderText" or "GameTooltipText"),
			right = tip:CreateFontString(name and (name .. "TextRight" .. i), "ARTWORK", i == 1 and "GameTooltipHeaderText" or "GameTooltipText"),
		}
		ST[L.left].jh, ST[L.right].jh = "LEFT", "RIGHT"
		st.lines[i] = L
	end
	return L
end

local function layoutTooltip(tip)
	local st = ST[tip]
	local pad, gap = 10, 2
	local width, y = 0, -pad
	local wrapW = 0
	for i = 1, st.numLines do
		local L = st.lines[i]
		local lw = L.left:GetStringWidth()
		local rw = L.right:IsShown() and (L.right:GetStringWidth() + 20) or 0
		if L.wrap then wrapW = math.max(wrapW, 0) end
		width = math.max(width, lw + rw)
	end
	width = math.min(math.max(width, st.minWidth or 0), 320)
	for i = 1, st.numLines do
		local L = st.lines[i]
		L.left:ClearAllPoints()
		L.left:SetPoint("TOPLEFT", tip, "TOPLEFT", pad, y)
		if L.wrap then L.left:SetWidth(width) ; ST[L.left].wrap = true else L.left:SetWidth(0); ST[L.left].wrap = false end
		L.right:ClearAllPoints()
		L.right:SetPoint("TOPRIGHT", tip, "TOPRIGHT", -pad, y)
		local h = L.left:GetStringHeight()
		if L.left:GetText() == nil or L.left:GetText() == "" then h = (ST[L.left].fontSize or 12) * 1.15 end
		y = y - h - gap
	end
	tip:SetSize(width + pad * 2, -y + pad - gap)
end

local function placeTooltip(tip)
	local st = ST[tip]
	local owner, anchor = st.owner, st.anchor or "ANCHOR_NONE"
	if anchor == "ANCHOR_NONE" and (st.points or {})[1] then return end
	tip:ClearAllPoints()
	if anchor == "ANCHOR_CURSOR" or not owner then
		tip:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", (UI.mouseX or 800) + 12, (UI.mouseY or 450) + 12)
	elseif anchor == "ANCHOR_RIGHT" then tip:SetPoint("BOTTOMLEFT", owner, "TOPRIGHT", st.ax or 0, st.ay or 0)
	elseif anchor == "ANCHOR_LEFT" then tip:SetPoint("BOTTOMRIGHT", owner, "TOPLEFT", st.ax or 0, st.ay or 0)
	elseif anchor == "ANCHOR_TOP" then tip:SetPoint("BOTTOM", owner, "TOP", st.ax or 0, st.ay or 0)
	elseif anchor == "ANCHOR_BOTTOM" then tip:SetPoint("TOP", owner, "BOTTOM", st.ax or 0, st.ay or 0)
	elseif anchor == "ANCHOR_TOPLEFT" then tip:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", st.ax or 0, st.ay or 0)
	elseif anchor == "ANCHOR_TOPRIGHT" then tip:SetPoint("BOTTOMRIGHT", owner, "TOPRIGHT", st.ax or 0, st.ay or 0)
	elseif anchor == "ANCHOR_BOTTOMLEFT" then tip:SetPoint("TOPRIGHT", owner, "BOTTOMLEFT", st.ax or 0, st.ay or 0)
	elseif anchor == "ANCHOR_BOTTOMRIGHT" then tip:SetPoint("TOPLEFT", owner, "BOTTOMRIGHT", st.ax or 0, st.ay or 0)
	else tip:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -100, 120) end
	-- The client keeps tooltips on screen.
	UI.NewPass()
	local r = UI.Rect(tip)
	if r then
		local dx, dy = 0, 0
		if r[3] > UI.W then dx = UI.W - r[3] elseif r[1] < 0 then dx = -r[1] end
		if r[4] > UI.H then dy = UI.H - r[4] elseif r[2] < 0 then dy = -r[2] end
		if dx ~= 0 or dy ~= 0 then tip:AdjustPointsOffset(dx, dy) end
	end
end

local function runPostCalls(tip, kind, data)
	for _, fn in ipairs(tipPostCalls[kind] or {}) do UI.Call(fn, tip, data) end
	for _, fn in ipairs(tipPostCalls.ALL or {}) do UI.Call(fn, tip, data) end
end

UI.define("GameTooltip", {
	SetOwner = function(self, owner, anchor, x, y)
		local st = ST[self]
		self:ClearLines()
		st.owner, st.anchor, st.ax, st.ay = owner, anchor or "ANCHOR_LEFT", x, y
		st.points = {}
		st.data = nil
	end,
	GetOwner = function(self) return ST[self].owner end,
	IsOwned = function(self, f) return ST[self].owner == f end,
	SetAnchorType = function(self, a, x, y) local st = ST[self]; st.anchor, st.ax, st.ay = a, x, y end,
	GetAnchorType = function(self) return ST[self].anchor end,
	ClearLines = function(self)
		local st = ST[self]
		for _, L in ipairs(st.lines) do L.left:SetText(nil); L.left:Hide(); L.right:SetText(nil); L.right:Hide() end
		st.numLines = 0
		st.data = nil
		UI.Fire(self, "OnTooltipCleared")
	end,
	AddLine = function(self, text, r, g, b, wrap)
		local st = ST[self]
		st.numLines = (st.numLines or 0) + 1
		local L = tipLine(self, st.numLines)
		L.left:SetText(text)
		local i = st.numLines
		L.left:SetTextColor(r or (i == 1 and 1 or 1), g or (i == 1 and 1 or 0.82), b or (i == 1 and 1 or 0))
		L.left:Show()
		L.right:Hide()
		L.wrap = wrap and true or false
		if ST[self].shown then layoutTooltip(self) end
	end,
	AddDoubleLine = function(self, lt, rt, lr, lg, lb, rr, rg, rb)
		local st = ST[self]
		st.numLines = (st.numLines or 0) + 1
		local L = tipLine(self, st.numLines)
		L.left:SetText(lt); L.left:SetTextColor(lr or 1, lg or 0.82, lb or 0); L.left:Show()
		L.right:SetText(rt); L.right:SetTextColor(rr or 1, rg or 0.82, rb or 0); L.right:Show()
		L.wrap = false
		if ST[self].shown then layoutTooltip(self) end
	end,
	SetText = function(self, text, r, g, b, a, wrap)
		self:ClearLines()
		self:AddLine(text, r or 1, g or 1, b or 1, wrap)
		self:Show()
	end,
	AddTexture = function() end,
	NumLines = function(self) return ST[self].numLines or 0 end,
	SetMinimumWidth = function(self, w) ST[self].minWidth = w end,
	SetPadding = function() end,
	FadeOut = function(self) self:Hide() end,
	Show = function(self)
		local st = ST[self]
		layoutTooltip(self)
		UI.SetShown(self, true)
		placeTooltip(self)
	end,
	SetItemByID = function(self, id)
		local item = SIMWORLD.item(id)
		if not item then return end
		self:ClearLines()
		local qc = ({ [0] = { 0.62, 0.62, 0.62 }, { 1, 1, 1 }, { 0.12, 1, 0 }, { 0, 0.44, 0.87 }, { 0.64, 0.21, 0.93 } })[item.q or 1] or { 1, 1, 1 }
		self:AddLine(item.name or ("Item " .. id), qc[1], qc[2], qc[3])
		if (item.sell or 0) > 0 then self:AddLine("Sell price: " .. item.sell .. "c", 1, 1, 1) end
		ST[self].data = { type = 0, id = id, hyperlink = item.link }
		runPostCalls(self, 0, ST[self].data)
		self:Show()
	end,
	SetHyperlink = function(self, link)
		local id = tonumber(tostring(link):match("item:(%d+)"))
		if id then return self:SetItemByID(id) end
		local sid = tonumber(tostring(link):match("spell:(%d+)"))
		if sid then return self:SetSpellByID(sid) end
	end,
	SetSpellByID = function(self, id)
		local sp = SIMWORLD.spell(id)
		self:ClearLines()
		self:AddLine(sp and sp.name or ("Spell " .. id), 1, 1, 1)
		if sp and sp.desc then self:AddLine(sp.desc, 1, 0.82, 0, true) end
		ST[self].data = { type = 1, id = id }
		runPostCalls(self, 1, ST[self].data)
		self:Show()
	end,
	SetUnit = function(self, unit)
		local u = SIMWORLD.unit(unit)
		self:ClearLines()
		if not u then return end
		self:AddLine(u.name, u.hostile and 1 or 0.2, u.hostile and 0.2 or 1, 0.2)
		self:AddLine("Level " .. (u.level or "??") .. " " .. (u.creature or ""), 1, 1, 1)
		ST[self].data = { type = 2, guid = u.guid }
		runPostCalls(self, 2, ST[self].data)
		self:Show()
	end,
	SetBagItem = function(self, bag, slot)
		local it = SIMWORLD.bagItem(bag, slot)
		if it then self:SetItemByID(it.id) end
	end,
	SetInventoryItem = function() end,
	SetLootItem = function(self, slot) local l = SIMWORLD.lootSlot(slot) if l and l.id then self:SetItemByID(l.id) end end,
	SetMerchantItem = function() end,
	SetQuestLogItem = function() end,
	GetItem = function(self) local d = ST[self].data if d and d.type == 0 then local it = SIMWORLD.item(d.id) return it.name, it.link, d.id end end,
	GetSpell = function(self) local d = ST[self].data if d and d.type == 1 then local sp = SIMWORLD.spell(d.id) return sp and sp.name, d.id end end,
	GetUnit = function(self) local d = ST[self].data if d and d.type == 2 then return nil, nil end end,
	GetTooltipData = function(self) return ST[self].data end,
	IsTooltipType = function() return true end,
	GetPrimaryTooltipData = function(self) return ST[self].data end,
})
-- Tooltip text lines are readable for the checks.
function UI.TooltipText(tip)
	local st = ST[tip]
	local out = {}
	for i = 1, st.numLines or 0 do
		local L = st.lines[i]
		local t = UI.reveal(L.left:GetText()) or ""
		if L.right:IsShown() then t = t .. "  |  " .. tostring(UI.reveal(L.right:GetText()) or "") end
		out[#out + 1] = t
	end
	return out
end

TooltipDataProcessor = {
	AddTooltipPostCall = function(kind, fn)
		if kind == "ALL" or kind == TooltipDataProcessor.AllTypes then kind = "ALL" end
		tipPostCalls[kind] = tipPostCalls[kind] or {}
		table.insert(tipPostCalls[kind], fn)
	end,
	AllTypes = "ALL",
}
TooltipUtil = {
	GetDisplayedItem = function(tip) local d = ST[tip] and ST[tip].data if d and d.type == 0 then local it = SIMWORLD.item(d.id) return it.name, it.link, d.id end end,
	GetDisplayedSpell = function(tip) local d = ST[tip] and ST[tip].data if d and d.type == 1 then local sp = SIMWORLD.spell(d.id) return sp and sp.name, d.id end end,
	GetDisplayedUnit = function(tip) return nil end,
}

---------------------------------------------------------------------------
-- Aura containers (CustomAuraContainerTemplate): the client fills them
-- from real auras, in combat too, without the addon seeing the values.
---------------------------------------------------------------------------
UI.class("AuraContainer", "Frame", { "SimpleFrameAPI" }, {})
local containers = {}
UI.auraContainers = containers
local function auraButton(c, opts)
	local b = CreateFrame("Button", nil, c)
	local bs = ST[b]
	bs.mouse = true
	bs.auraButton = true
	b:SetSize(opts.w or 20, opts.h or 20)
	b.SetIcon = function(self, t) bs.icon = t end
	b.SetDurationCooldown = function(self, cd) bs.cd = cd end
	b.SetApplicationCount = function(self, fs) bs.count = fs end
	b.SetDurationText = function(self, fs) bs.durText = fs end
	b.SetDurationBar = function(self, bar) bs.durBar = bar end
	b.SetSpellName = function(self, fs) bs.spellName = fs end
	b.SetCasterName = function() end
	b.AddDispelTypeTexture = function() end
	b.SetDispelTypeText = function() end
	b.SetApplicationBar = function() end
	b.AddPandemicRegion = function() end
	b.AddPandemicEnterAnimation = function() end
	b.AddPandemicActiveAnimation = function() end
	b.AddPandemicLeaveAnimation = function() end
	b.AddAuraAssignedAnimation = function(self, ag) bs.assignAnims = bs.assignAnims or {}; table.insert(bs.assignAnims, ag) end
	b.AddAuraShownAnimation = function(self, ag) bs.assignAnims = bs.assignAnims or {}; table.insert(bs.assignAnims, ag) end
	b.SetTooltipAnchorPoint = function() end
	b.SetHideTooltipInCombat = function() end
	b.SetCancelAuraButtons = function() end
	b:SetScript("OnEnter", function(self)
		if bs.aura then GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT"); GameTooltip:SetSpellByID(bs.aura.spellId) end
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	if opts.init then UI.Call(opts.init, b) end
	b:Hide()
	return b
end

local function validFilter(f)
	if rawtype(f) ~= "string" or f == "" then return false end
	for part in f:gmatch("[^|]+") do
		if not ({ HELPFUL = 1, HARMFUL = 1, PLAYER = 1, RAID = 1, CANCELABLE = 1, NOT_CANCELABLE = 1, INCLUDE_NAME_PLATE_ONLY = 1, MAW = 1, IMPORTANT = 1, CROWD_CONTROL = 1, BIG_DEFENSIVE = 1, EXTERNAL_DEFENSIVE = 1, RAID_IN_COMBAT = 1, RAID_PLAYER_DISPELLABLE = 1 })[part] then return false end
	end
	return true
end

UI.define("AuraContainer", {
	AddAuraGroup = function(self, key, filter, opts)
		local st = ST[self]
		assert(rawtype(key) == "string" and key ~= "", "groupKey must be a non-empty string.")
		assert(validFilter(filter), "invalid filter string")
		st.groups = st.groups or {}
		assert(not st.groups[key], "aura group '" .. key .. "' already exists with this key.")
		opts = opts or {}
		local lay = opts.layout or {}
		st.groups[key] = { filter = filter, max = opts.maxFrameCount or 10, init = opts.initializeFrame, frames = {}, enabled = true,
			w = lay.elementWidth or 20, h = lay.elementHeight or 20, gap = lay.elementSpacing or 2, sort = opts.sortMethod, order = #(st.groupOrder or {}) + 1 }
		st.groupOrder = st.groupOrder or {}
		table.insert(st.groupOrder, key)
		containers[self] = true
	end,
	HasAuraGroup = function(self, key) local st = ST[self] return st.groups and st.groups[key] ~= nil end,
	GetAuraGroupFrame = function(self, key, i) local g = ST[self].groups[key] return g and g.frames[i] end,
	GetAuraGroupFrameCount = function(self, key) local g = ST[self].groups[key] return g and #g.frames or 0 end,
	SetAuraGroupEnabled = function(self, key, v) local g = ST[self].groups[key] if g then g.enabled = v end end,
	IsAuraGroupEnabled = function(self, key) local g = ST[self].groups[key] return g and g.enabled end,
	SetAuraGroupFilterString = function(self, key, f) local g = ST[self].groups[key] if g then g.filter = f end end,
	SetAuraGroupMaxFrameCount = function(self, key, n) local g = ST[self].groups[key] if g then g.max = n end end,
	SetAuraGroupCandidateFilters = function(self, key, c) local g = ST[self].groups[key] if g then g.cand = c end end,
	SetAuraGroupSortMethod = function() end,
	SetAuraGroupLayout = function(self, key, lay) local g = ST[self].groups[key] if g and lay then g.w, g.h, g.gap = lay.elementWidth or g.w, lay.elementHeight or g.h, lay.elementSpacing or g.gap end end,
	AddAuraSlot = function(self, key, filter, opts)
		local st = ST[self]
		assert(rawtype(key) == "string" and key ~= "", "slotKey must be a non-empty string.")
		assert(validFilter(filter), "invalid filter string")
		st.slots = st.slots or {}
		assert(not st.slots[key], "aura slot '" .. key .. "' already exists with this key.")
		opts = opts or {}
		local b = auraButton(self, { init = opts.initializeFrame, w = 20, h = 20 })
		st.slots[key] = { filter = filter, cand = opts.candidateFilters, frame = b, enabled = true }
		containers[self] = true
		return b
	end,
	GetAuraSlotFrame = function(self, key) local s = ST[self].slots and ST[self].slots[key] return s and s.frame end,
	SetAuraSlotEnabled = function(self, key, v) local s = ST[self].slots[key] if s then s.enabled = v end end,
	IsAuraSlotEnabled = function(self, key) local s = ST[self].slots[key] return s and s.enabled end,
	SetAuraSlotFilterString = function(self, key, f) local s = ST[self].slots[key] if s then s.filter = f end end,
	SetAuraSlotCandidateFilters = function(self, key, c) local s = ST[self].slots[key] if s then s.cand = c end end,
	SetAuraSlotSortMethod = function() end,
	SetUnit = function(self, unit) ST[self].unit = unit; containers[self] = true end,
	GetUnit = function(self) return ST[self].unit end,
	SetEnabled = function(self, v) ST[self].auraDisabled = not v end,
	IsEnabled = function(self) return not ST[self].auraDisabled end,
	UpdateAllAuras = function() end,
	DenyTaintedAccessWhenAurasAreSecret = function(self) ST[self].denyTainted = true end,
	SetAuraProcessingPolicy = function() end,
	GetAuraProcessingPolicy = function() return 0 end,
	AddItemEnchantment = function() end,
})

local function matches(aura, filter, cand)
	local harmful = filter:find("HARMFUL") ~= nil
	if harmful ~= aura.harmful then return false end
	if filter:find("PLAYER") and not aura.mine then return false end
	if filter:find("RAID") and harmful and not aura.dispellable then return false end
	if cand and cand.includeSpellIDs and not cand.includeSpellIDs[aura.spellId] then return false end
	return true
end
local function showAura(b, aura, unit)
	local bs = ST[b]
	local new = bs.aura == nil or bs.aura.id ~= aura.id
	bs.aura = aura
	if bs.icon then bs.icon:SetTexture(aura.icon) end
	if bs.cd then
		if aura.duration and aura.duration > 0 then bs.cd:SetCooldown(aura.start, aura.duration) else bs.cd:Clear() end
	end
	if bs.count then bs.count:SetText((aura.stacks or 0) > 1 and tostring(aura.stacks) or "") end
	if bs.durText then
		local left = aura.duration and aura.duration > 0 and math.max(0, aura.start + aura.duration - SIMWORLD.now)
		bs.durText:SetText(left and (left >= 60 and string.format("%dm", math.ceil(left / 60)) or string.format("%d", math.ceil(left))) or "")
	end
	if bs.spellName then bs.spellName:SetText(aura.name) end
	b:Show()
	if new and bs.assignAnims then for _, ag in ipairs(bs.assignAnims) do ag:Play() end end
end
function UI.UpdateAuraContainers()
	for c in pairs(containers) do
		local st = ST[c]
		local unit = st.unit
		local auras = unit and not st.auraDisabled and SIMWORLD.aurasOf(unit) or {}
		for _, key in ipairs(st.groupOrder or {}) do
			local g = st.groups[key]
			local n = 0
			if g.enabled then
				for _, a in ipairs(auras) do
					if n >= g.max then break end
					if matches(a, g.filter, g.cand) then
						n = n + 1
						local b = g.frames[n]
						if not b then
							b = auraButton(c, { init = g.init, w = g.w, h = g.h })
							g.frames[n] = b
						end
						b:ClearAllPoints()
						b:SetSize(g.w, g.h)
						b:SetPoint("TOPLEFT", c, "TOPLEFT", (n - 1) * (g.w + g.gap), 0)
						showAura(b, a, unit)
					end
				end
			end
			for i = n + 1, #g.frames do ST[g.frames[i]].aura = nil; g.frames[i]:Hide() end
			if n > 0 then c:SetSize(n * (g.w + g.gap) - g.gap, g.h) end
		end
		for _, s in pairs(st.slots or {}) do
			local found
			if s.enabled then for _, a in ipairs(auras) do if matches(a, s.filter, s.cand) then found = a break end end end
			if found then showAura(s.frame, found, unit) else ST[s.frame].aura = nil; s.frame:Hide() end
		end
	end
end
AuraContainerSortMethod = { Default = 0, Expiration = 1, Name = 2, Index = 3 }
AuraContainerSortDirection = { Normal = 0, Reverse = 1 }

---------------------------------------------------------------------------
-- Root frames
---------------------------------------------------------------------------
UIParent = UI.newFrame("Frame", "Frame", "UIParent", nil)
ST[UIParent].points = { { "TOPLEFT", nil, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", nil, "BOTTOMRIGHT", 0, 0 } }
ST[UIParent].level = 0
WorldFrame = UI.newFrame("Frame", "Frame", "WorldFrame", nil)
ST[WorldFrame].points = ST[UIParent].points
ST[WorldFrame].strata = "WORLD"
GameTooltip = newTooltip("GameTooltip")
ItemRefTooltip = newTooltip("ItemRefTooltip")
UISpecialFrames = {}
SlashCmdList = SlashCmdList or {}

Minimap = CreateFrame("Frame", "Minimap", UIParent)
Minimap:SetSize(140, 140)
Minimap:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -18, -24)
do
	local m = Minimap:CreateTexture(nil, "BACKGROUND")
	m:SetAllPoints()
	m:SetTexture("sim:minimap")
	local mask = Minimap:CreateMaskTexture()
	mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
	m:AddMaskTexture(mask)
	local b = Minimap:CreateTexture(nil, "OVERLAY")
	b:SetPoint("TOPLEFT", -4, 4); b:SetPoint("BOTTOMRIGHT", 4, -4)
	b:SetTexture("sim:ring")
end
local minimapZoom = 0
function Minimap:GetZoom() return minimapZoom end
function Minimap:SetZoom(z) minimapZoom = z end
function Minimap:GetZoomLevels() return 6 end
MinimapCluster = Minimap

-- Floating red text in the top middle (game errors).
UIErrorsFrame = CreateFrame("Frame", "UIErrorsFrame", UIParent)
UIErrorsFrame:SetSize(512, 60)
UIErrorsFrame:SetPoint("TOP", 0, -122)
ST[UIErrorsFrame].strata = "DIALOG"
do
	local msgs = {}
	UIErrorsFrame.AddMessage = function(self, text, r, g, b)
		local fs = table.remove(msgs, 1) or self:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
		table.insert(msgs, fs)
		for i, m in ipairs(msgs) do m:ClearAllPoints(); m:SetPoint("TOP", self, "TOP", 0, -(#msgs - i) * 20) end
		fs:SetText(text); fs:SetTextColor(r or 1, g or 0.1, b or 0.1); fs:SetAlpha(1); fs:Show()
		ST[fs].fadeAt = SIMWORLD.now + 4
		SIMHOST_LOG("error-text", tostring(UI.reveal(text)))
	end
	UIErrorsFrame.Clear = function() for _, m in ipairs(msgs) do m:Hide() end end
	UIErrorsFrame:SetScript("OnUpdate", function()
		for _, m in ipairs(msgs) do
			local at = ST[m].fadeAt
			if at and m:IsShown() then
				local left = at - SIMWORLD.now
				if left <= 0 then m:Hide() elseif left < 1 then m:SetAlpha(left) end
			end
		end
	end)
end

-- Chat: lines go to the page's chat box (and the log).
local chatLines = {}
UI.chat = chatLines
function SIMHOST_LOG(kind, text)
	if SIMHOST and SIMHOST.log then SIMHOST.log(kind, text) end
end
local function chatAdd(text, r, g, b)
	text = tostring(UI.reveal(text))
	table.insert(chatLines, { t = SIMWORLD and SIMWORLD.now or 0, text = text, r = r or 1, g = g or 1, b = b or 1 })
	if #chatLines > 300 then table.remove(chatLines, 1) end
	SIMHOST_LOG("chat", text)
end
UI.chatAdd = chatAdd
DEFAULT_CHAT_FRAME = CreateFrame("Frame", "ChatFrame1", UIParent)
DEFAULT_CHAT_FRAME:SetSize(430, 180)
DEFAULT_CHAT_FRAME:SetPoint("BOTTOMLEFT", 32, 96)
DEFAULT_CHAT_FRAME.AddMessage = function(self, text, r, g, b) chatAdd(text, r, g, b) end
SELECTED_CHAT_FRAME = DEFAULT_CHAT_FRAME
function print(...)
	local t = {}
	for i = 1, select("#", ...) do t[#t + 1] = tostring(UI.reveal((select(i, ...)))) end
	chatAdd(table.concat(t, " "))
end
ChatFrameUtil = {
	DisplaySystemMessageInPrimary = function(text) chatAdd(text, 1, 1, 0) end,
	InsertLink = function(link) chatAdd("[linked] " .. tostring(link)) return true end,
	OpenChat = function() end,
}
function ChatEdit_InsertLink(link) chatAdd("[linked] " .. tostring(link)) return true end

---------------------------------------------------------------------------
-- Timers, hooks, utilities
---------------------------------------------------------------------------
local timers = {}
UI.timers = timers
local function addTimer(delay, fn, every, count)
	if rawtype(fn) ~= "function" then error("C_Timer: callback must be a function", 3) end
	local h = { at = SIMWORLD.now + math.max(0, delay or 0), fn = fn, every = every, left = count }
	h.Cancel = function(self) self.cancelled = true end
	h.IsCancelled = function(self) return self.cancelled or false end
	table.insert(timers, h)
	return h
end
C_Timer = {
	After = function(d, fn) addTimer(d, fn) end,
	NewTimer = function(d, fn) local h; h = addTimer(d, function() fn(h) end) return h end,
	NewTicker = function(d, fn, n) local h; h = addTimer(d, function() fn(h) end, math.max(0.01, d), n) return h end,
}
function UI.RunTimers()
	local now = SIMWORLD.now
	local due = {}
	for i = #timers, 1, -1 do
		local h = timers[i]
		if h.cancelled then table.remove(timers, i)
		elseif h.at <= now then
			due[#due + 1] = h
			if h.every and (not h.left or h.left > 1) then
				h.at = h.at + h.every
				if h.at <= now then h.at = now + h.every end
				if h.left then h.left = h.left - 1 end
			else
				table.remove(timers, i)
			end
		end
	end
	table.sort(due, function(a, b) return a.at < b.at end)
	for _, h in ipairs(due) do if not h.cancelled then UI.Call(h.fn) end end
end

function hooksecurefunc(tbl, name, fn)
	if rawtype(tbl) == "string" then tbl, name, fn = _G, tbl, name end
	local orig = tbl[name]
	if rawtype(orig) ~= "function" then error("hooksecurefunc(): " .. tostring(name) .. " is not a function", 2) end
	tbl[name] = function(...)
		local r = { orig(...) }
		UI.Call(fn, ...)
		return unpack(r)
	end
end

function wipe(t) for k in pairs(t) do t[k] = nil end return t end
table.wipe = wipe
function CopyTable(t, shallow)
	local c = {}
	for k, v in pairs(t) do c[k] = (rawtype(v) == "table" and not shallow) and CopyTable(v) or v end
	return c
end
function Mixin(o, ...) for i = 1, select("#", ...) do for k, v in pairs((select(i, ...))) do o[k] = v end end return o end
function CreateFromMixins(...) return Mixin({}, ...) end
local colorMT = { __index = {
	GetRGB = function(c) return c.r, c.g, c.b end,
	GetRGBA = function(c) return c.r, c.g, c.b, c.a end,
	WrapTextInColorCode = function(c, t) return ("|cff%02x%02x%02x%s|r"):format(c.r * 255, c.g * 255, c.b * 255, t) end,
	GenerateHexColor = function(c) return ("ff%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255) end,
	SetRGB = function(c, r, g, b) c.r, c.g, c.b = r, g, b end,
	SetRGBA = function(c, r, g, b, a) c.r, c.g, c.b, c.a = r, g, b, a end,
} }
function CreateColor(r, g, b, a) return setmetatable({ r = r or 1, g = g or 1, b = b or 1, a = a or 1 }, colorMT) end
function CreateVector2D(x, y) return { x = x, y = y, GetXY = function(v) return v.x, v.y end } end
function tContains(t, v) for _, x in ipairs(t) do if x == v then return true end end return false end
function strsplit(sep, s, n)
	local out = {}
	local pat = "([^" .. sep:gsub("%p", "%%%0") .. "]*)"
	for part in (s .. sep):gmatch(pat .. sep:gsub("%p", "%%%0")) do out[#out + 1] = part end
	return unpack(out)
end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function strjoin(sep, ...) return table.concat({ ... }, sep) end
strlower, strupper, strsub, strlen, strfind, strmatch, gsub, format = string.lower, string.upper, string.sub, string.len, string.find, string.match, string.gsub, string.format
tinsert, tremove, sort = table.insert, table.remove, table.sort
floor, ceil, abs, max, min, sqrt, random = math.floor, math.ceil, math.abs, math.max, math.min, math.sqrt, math.random
function GetCursorPosition() return UI.mouseX or 0, UI.mouseY or 0 end
function GetScreenWidth() return UI.W end
function GetScreenHeight() return UI.H end
function IsShiftKeyDown() return SIMHOST_KEYS.shift end
function IsControlKeyDown() return SIMHOST_KEYS.ctrl end
function IsAltKeyDown() return SIMHOST_KEYS.alt end
function IsModifierKeyDown() return SIMHOST_KEYS.shift or SIMHOST_KEYS.ctrl or SIMHOST_KEYS.alt end
SIMHOST_KEYS = { shift = false, ctrl = false, alt = false }
-- Defaults as in the game's Bindings file.
SIM_MODCLICK = { DRESSUP = "CTRL", SELFCAST = "ALT", FOCUSCAST = "NONE", MOUSEOVERCAST = "NONE" }
function GetModifiedClick(what) return SIM_MODCLICK[what] or "SHIFT" end
function SetModifiedClick(what, key)
	if SIMWORLD.player.combat or SIMWORLD.player.lockdown then SIMUI.Violation("protected", "SetModifiedClick in combat (blocked)") return end
	SIM_MODCLICK[what] = key
	SIMWORLD.bindSaved = false
end
function IsModifiedClick(what)
	local m = GetModifiedClick(what)
	return (m == "SHIFT" and SIMHOST_KEYS.shift) or (m == "CTRL" and SIMHOST_KEYS.ctrl) or (m == "ALT" and SIMHOST_KEYS.alt) or false
end
function PlaySound(id) SIMHOST_LOG("sound", tostring(id)) return true end
function PlaySoundFile(f) SIMHOST_LOG("sound", tostring(f)) return true end
SOUNDKIT = setmetatable({}, { __index = function(_, k) return k end })
function HideUIPanel(f) if f then f:Hide() end end
function ShowUIPanel(f) if f then f:Show() end end
function RegisterStateDriver(frame, state, cond)
	ST[frame].stateDriver = { state, cond }
	if SIMWORLD then SIMWORLD.evalDriver(frame) end
end
function UnregisterStateDriver(frame) ST[frame].stateDriver = nil end
function StaticPopup_Hide() end
function StaticPopup_Show() end
StaticPopupDialogs = {}
function DressUpItemLink(link) chatAdd("[dressing room] " .. tostring(link)) return true end
function SetRaidTargetIconTexture(tex, i)
	tex:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
	i = (i or 1) - 1
	local l, t = (i % 4) * 0.25, math.floor(i / 4) * 0.25
	tex:SetTexCoord(l, l + 0.25, t, t + 0.25)
end
function AbbreviateNumbers(v)
	if UI.issecret(v) then return UI.Secret(AbbreviateNumbers(UI.reveal(v))) end
	if rawtype(v) ~= "number" then return v end
	if v >= 1e6 then return ("%.1fM"):format(v / 1e6) end
	if v >= 1e3 then return ("%.1fK"):format(v / 1e3) end
	return tostring(math.floor(v))
end
AbbreviateLargeNumbers = AbbreviateNumbers
function BreakUpLargeNumbers(v) return tostring(v) end
RAID_CLASS_COLORS = {}
for k, c in pairs({ MAGE = { 0.25, 0.78, 0.92 }, PRIEST = { 1, 1, 1 }, WARRIOR = { 0.78, 0.61, 0.43 }, ROGUE = { 1, 0.96, 0.41 }, DRUID = { 1, 0.49, 0.04 },
	HUNTER = { 0.67, 0.83, 0.45 }, SHAMAN = { 0, 0.44, 0.87 }, WARLOCK = { 0.53, 0.53, 0.93 }, PALADIN = { 0.96, 0.55, 0.73 } }) do
	local cc = CreateColor(c[1], c[2], c[3])
	cc.colorStr = cc:GenerateHexColor()
	RAID_CLASS_COLORS[k] = cc
end
ITEM_QUALITY_COLORS = {}
for i, c in pairs({ [0] = { 0.62, 0.62, 0.62 }, { 1, 1, 1 }, { 0.12, 1, 0 }, { 0, 0.44, 0.87 }, { 0.64, 0.21, 0.93 }, { 1, 0.5, 0 } }) do
	local cc = CreateColor(c[1], c[2], c[3])
	cc.hex = "|c" .. cc:GenerateHexColor()
	ITEM_QUALITY_COLORS[i] = cc
end
C_ClassColor = { GetClassColor = function(c) return RAID_CLASS_COLORS[c] end }

-- Settings (the game's options window; the addon registers a canvas page)
local categories = {}
SettingsPanel = CreateFrame("Frame", "SettingsPanel", UIParent)
SettingsPanel:SetSize(920, 640)
SettingsPanel:SetPoint("CENTER")
SettingsPanel:Hide()
ST[SettingsPanel].strata = "HIGH"
do
	local bg = SettingsPanel:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(); bg:SetColorTexture(0.06, 0.06, 0.08, 0.96)
	local t = SettingsPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	t:SetPoint("TOP", 0, -10); t:SetText("Options")
	local close = CreateFrame("Button", nil, SettingsPanel, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 2, 2)
	table.insert(UISpecialFrames, "SettingsPanel")
end
local catMT = { __index = { GetID = function(c) return c.id end, GetName = function(c) return c.name end } }
Settings = {
	RegisterCanvasLayoutCategory = function(frame, name)
		local c = setmetatable({ frame = frame, name = name, id = #categories + 1 }, catMT)
		categories[#categories + 1] = c
		frame:SetParent(SettingsPanel)
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", SettingsPanel, "TOPLEFT", 200, -40)
		frame:SetPoint("BOTTOMRIGHT", SettingsPanel, "BOTTOMRIGHT", -20, 20)
		frame:Hide()
		return c
	end,
	RegisterVerticalLayoutCategory = function(name) local c = setmetatable({ name = name, id = #categories + 1 }, catMT); categories[#categories + 1] = c return c end,
	RegisterAddOnCategory = function() end,
	ACTION_BAR_CATEGORY_ID = "ActionBars",
	OpenToCategory = function(id)
		for _, c in ipairs(categories) do
			if c.frame then c.frame:SetShown(c.id == id or c == id) end
		end
		SettingsPanel:Show()
		return true
	end,
	VarType = { Boolean = "boolean", Number = "number", String = "string" },
}
EventRegistry = {
	cbs = {},
	RegisterCallback = function(self, ev, fn, owner) self.cbs[ev] = self.cbs[ev] or {}; table.insert(self.cbs[ev], { fn, owner }) end,
	UnregisterCallback = function(self, ev, owner) local l = self.cbs[ev] or {} for i = #l, 1, -1 do if l[i][2] == owner then table.remove(l, i) end end end,
	TriggerEvent = function(self, ev, ...) for _, c in ipairs(self.cbs[ev] or {}) do if c[2] then UI.Call(c[1], c[2], ...) else UI.Call(c[1], ...) end end end,
}

SIMRAWTYPE = rawtype
-- Secret values look like their real type to type(), as in the client.
local issecret, reveal = UI.issecret, UI.reveal
function type(v)
	if issecret(v) then return rawtype(rawget(v, "v")) end
	return rawtype(v)
end
function issecretvalue(v) return issecret(v) end
function issecrettable(t) return false end
function canaccessvalue(v) return not issecret(v) end
function canaccesstable() return true end
function scrubsecretvalues(...) local t = { ... } for i = 1, select("#", ...) do if issecret(t[i]) then t[i] = nil end end return unpack(t, 1, select("#", ...)) end
local tostring0 = tostring
function tostring(v) if issecret(v) then return UI.Secret(tostring0(reveal(v))) end return tostring0(v) end
local tonumber0 = tonumber
function tonumber(v, base) if issecret(v) then return UI.Secret(tonumber0(reveal(v), base)) end return tonumber0(v, base) end
local format0 = string.format
string.format = function(f, ...)
	local n = select("#", ...)
	local args, secret = { ... }, false
	for i = 1, n do if issecret(args[i]) then secret = true; args[i] = reveal(args[i]) end end
	local s = format0(f, unpack(args, 1, n))
	if secret then return UI.Secret(s) end
	return s
end
format = string.format
