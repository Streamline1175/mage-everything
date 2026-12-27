-- ClassEverything: self-contained visual effects (no library dependencies).
local _, ME = ...
local FX = {}
ME.FX = FX

local WHITE = "Interface\\Buttons\\WHITE8x8"
FX.WHITE = WHITE
FX.BAR = "Interface\\TargetingFrame\\UI-StatusBar"
FX.SPARK = "Interface\\CastingBar\\UI-CastingBar-Spark"

-- Spec themes: colour pairs used across the HUD and XP bar.
FX.themes = {
	ARCANE = { name = "Arcane", r = 0.72, g = 0.45, b = 1.00, r2 = 0.42, g2 = 0.22, b2 = 0.95, icon = "Interface\\Icons\\Spell_Holy_MagicalSentry" },
	FIRE   = { name = "Fire",   r = 1.00, g = 0.55, b = 0.10, r2 = 0.85, g2 = 0.15, b2 = 0.05, icon = "Interface\\Icons\\Spell_Fire_FireBolt02" },
	FROST  = { name = "Frost",  r = 0.45, g = 0.85, b = 1.00, r2 = 0.15, g2 = 0.45, b2 = 0.95, icon = "Interface\\Icons\\Spell_Frost_FrostBolt02" },
	NONE   = { name = "Apprentice", r = 0.41, g = 0.80, b = 0.94, r2 = 0.25, g2 = 0.50, b2 = 0.80, icon = "Interface\\Icons\\INV_Staff_13" },
}
local CLASS_ICON = {
	WARRIOR = "Interface\\Icons\\ClassIcon_Warrior", PALADIN = "Interface\\Icons\\ClassIcon_Paladin", HUNTER = "Interface\\Icons\\ClassIcon_Hunter",
	ROGUE = "Interface\\Icons\\ClassIcon_Rogue", PRIEST = "Interface\\Icons\\ClassIcon_Priest", SHAMAN = "Interface\\Icons\\ClassIcon_Shaman",
	WARLOCK = "Interface\\Icons\\ClassIcon_Warlock", DRUID = "Interface\\Icons\\ClassIcon_Druid",
}

-- Every other class: its own colour and icon, whatever the talents.
function FX.ClassTheme()
	if ME.isMage ~= false or not ME.class then return end
	local all = rawget(_G, "RAID_CLASS_COLORS")
	local c = type(all) == "table" and all[ME.class] or { r = 0.41, g = 0.8, b = 0.94 }
	local class = ME.class:sub(1, 1) .. ME.class:sub(2):lower()
	FX.themes.NONE = { name = ME.className or class, r = c.r, g = c.g, b = c.b, r2 = c.r * 0.55, g2 = c.g * 0.55, b2 = c.b * 0.55,
		icon = CLASS_ICON[ME.class] or FX.themes.NONE.icon }
end

-- The add-on's name, "Class" in your own class colour.
function FX.Title()
	local c = FX.themes.NONE
	return ("|cff%02x%02x%02xClass|r Everything"):format(math.floor(c.r * 255 + 0.5), math.floor(c.g * 255 + 0.5), math.floor(c.b * 255 + 0.5))
end

function FX.Theme()
	return FX.themes[ME.spec or "NONE"] or FX.themes.NONE
end

-- Atlases differ between clients; only use one when the client really has it.
function FX.HasAtlas(name)
	if not (C_Texture and C_Texture.GetAtlasInfo) then return false end
	local ok, info = pcall(C_Texture.GetAtlasInfo, name)
	return ok and info ~= nil
end

function FX.SetAtlasOr(tex, atlas, fallbackTexture)
	if atlas and FX.HasAtlas(atlas) then
		tex:SetAtlas(atlas)
		return true
	end
	if fallbackTexture then tex:SetTexture(fallbackTexture) end
	return false
end

-- 1px border made of four textures. Returns a table with :SetColor.
function FX.Border(parent, size, r, g, b, a)
	size = size or 1
	local t = {}
	for i = 1, 4 do
		local tex = parent:CreateTexture(nil, "OVERLAY")
		tex:SetColorTexture(r or 0, g or 0, b or 0, a or 1)
		t[i] = tex
	end
	t[1]:SetPoint("TOPLEFT", -size, size);    t[1]:SetPoint("TOPRIGHT", size, size);     t[1]:SetHeight(size)
	t[2]:SetPoint("BOTTOMLEFT", -size, -size); t[2]:SetPoint("BOTTOMRIGHT", size, -size); t[2]:SetHeight(size)
	t[3]:SetPoint("TOPLEFT", -size, size);    t[3]:SetPoint("BOTTOMLEFT", -size, -size); t[3]:SetWidth(size)
	t[4]:SetPoint("TOPRIGHT", size, size);    t[4]:SetPoint("BOTTOMRIGHT", size, -size); t[4]:SetWidth(size)
	function t:SetColor(cr, cg, cb, ca)
		for i = 1, 4 do self[i]:SetColorTexture(cr, cg, cb, ca or 1) end
	end
	return t
end

-- Looping alpha pulse on a region. Returns the animation group.
function FX.Pulse(region, from, to, duration)
	local ag = region:CreateAnimationGroup()
	ag:SetLooping("BOUNCE")
	local a = ag:CreateAnimation("Alpha")
	a:SetFromAlpha(from or 1)
	a:SetToAlpha(to or 0.3)
	a:SetDuration(duration or 0.6)
	a:SetSmoothing("IN_OUT")
	return ag
end

-- One-shot "pop": scale down from large while fading in.
function FX.Pop(frame, scale, duration)
	local ag = frame:CreateAnimationGroup()
	local s = ag:CreateAnimation("Scale")
	s:SetScaleFrom(scale or 1.5, scale or 1.5)
	s:SetScaleTo(1, 1)
	s:SetOrigin("CENTER", 0, 0)
	s:SetDuration(duration or 0.18)
	s:SetSmoothing("OUT")
	return ag
end

-- One-shot horizontal shake.
function FX.Shake(frame)
	local ag = frame:CreateAnimationGroup()
	for i, dx in ipairs({ -6, 12, -10, 8, -4 }) do
		local t = ag:CreateAnimation("Translation")
		t:SetOffset(dx, 0)
		t:SetDuration(0.04)
		t:SetOrder(i)
	end
	return ag
end

-- Slowly rotating additive ring behind an icon.
function FX.Ring(parent, size, seconds)
	local ring = parent:CreateTexture(nil, "BACKGROUND")
	ring:SetSize(size, size)
	ring:SetPoint("CENTER")
	ring:SetBlendMode("ADD")
	if not FX.SetAtlasOr(ring, "UF-Arcane-MagicCirc", nil) then
		if not FX.SetAtlasOr(ring, "Artifacts-MageArcane-BG-rune", nil) then
			ring:SetTexture("Interface\\Cooldown\\star4")
		end
	end
	local ag = ring:CreateAnimationGroup()
	ag:SetLooping("REPEAT")
	local r = ag:CreateAnimation("Rotation")
	r:SetDegrees(-360)
	r:SetDuration(seconds or 12)
	ag:Play()
	ring.spin = ag
	return ring
end

-- Shine that sweeps across a bar, clipped to the bar by a mask.
function FX.Shine(bar)
	local shine = bar:CreateTexture(nil, "OVERLAY")
	shine:SetTexture(WHITE)
	shine:SetGradient("HORIZONTAL", CreateColor(1, 1, 1, 0), CreateColor(1, 1, 1, 0.55))
	shine:SetBlendMode("ADD")
	shine:SetPoint("TOP", bar, "TOP")
	shine:SetPoint("BOTTOM", bar, "BOTTOM")
	shine:SetWidth(60)
	shine:SetPoint("LEFT", bar, "LEFT", -60, 0)
	shine:SetAlpha(0)
	if bar.CreateMaskTexture then
		local m = bar:CreateMaskTexture()
		m:SetAllPoints(bar)
		m:SetTexture(WHITE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		shine:AddMaskTexture(m)
	end
	local ag = shine:CreateAnimationGroup()
	local fadeIn = ag:CreateAnimation("Alpha")
	fadeIn:SetFromAlpha(0); fadeIn:SetToAlpha(1); fadeIn:SetDuration(0.05); fadeIn:SetOrder(1)
	local tr = ag:CreateAnimation("Translation")
	tr:SetDuration(0.7); tr:SetSmoothing("IN_OUT"); tr:SetOrder(1)
	local fadeOut = ag:CreateAnimation("Alpha")
	fadeOut:SetFromAlpha(1); fadeOut:SetToAlpha(0); fadeOut:SetDuration(0.1); fadeOut:SetOrder(2)
	shine.Play = function()
		tr:SetOffset(bar:GetWidth() + 60, 0)
		ag:Stop()
		ag:Play()
	end
	return shine
end

-- Proc glow around an icon frame. Uses Blizzard's flipbook when the client
-- has it, otherwise a pulsing additive border. Returns a frame with
-- :Start(r,g,b) / :Stop().
function FX.Glow(parent)
	local f = CreateFrame("Frame", nil, parent)
	local w, h = parent:GetSize()
	f:SetPoint("TOPLEFT", -w * 0.2, h * 0.2)
	f:SetPoint("BOTTOMRIGHT", w * 0.2, -h * 0.2)
	f:SetFrameLevel(parent:GetFrameLevel() + 5)
	f:Hide()

	local tex = f:CreateTexture(nil, "OVERLAY")
	local ag
	if FX.HasAtlas("UI-HUD-ActionBar-Proc-Loop-Flipbook") then
		tex:SetAtlas("UI-HUD-ActionBar-Proc-Loop-Flipbook")
		tex:SetAllPoints()
		ag = tex:CreateAnimationGroup()
		ag:SetLooping("REPEAT")
		local fb = ag:CreateAnimation("FlipBook")
		fb:SetDuration(1)
		fb:SetFlipBookRows(6)
		fb:SetFlipBookColumns(5)
		fb:SetFlipBookFrames(30)
		fb:SetFlipBookFrameWidth(0)
		fb:SetFlipBookFrameHeight(0)
	else
		tex:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
		tex:SetBlendMode("ADD")
		tex:SetPoint("TOPLEFT", -w * 0.25, h * 0.25)
		tex:SetPoint("BOTTOMRIGHT", w * 0.25, -h * 0.25)
		ag = FX.Pulse(tex, 1, 0.25, 0.45)
	end

	function f:Start(r, g, b)
		if r then
			tex:SetDesaturated(true)
			tex:SetVertexColor(r, g, b)
		else
			tex:SetDesaturated(false)
			tex:SetVertexColor(1, 1, 1)
		end
		if not self:IsShown() then
			self:Show()
			ag:Play()
		end
	end
	function f:Stop()
		if self:IsShown() then
			ag:Stop()
			self:Hide()
		end
	end
	return f
end

-- Standard square icon: texture, dark border, cooldown swipe, optional text.
function FX.Icon(parent, size)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(size, size)

	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetPoint("TOPLEFT", -1, 1)
	bg:SetPoint("BOTTOMRIGHT", 1, -1)
	bg:SetColorTexture(0, 0, 0, 0.9)
	f.bg = bg

	local tex = f:CreateTexture(nil, "ARTWORK")
	tex:SetAllPoints()
	tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	f.tex = tex

	local cd = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
	cd:SetAllPoints()
	cd:SetDrawEdge(false)
	if cd.SetSwipeColor then cd:SetSwipeColor(0, 0, 0, 0.7) end
	f.cd = cd

	-- Text lives on its own frame so it draws above the cooldown swipe.
	local top = CreateFrame("Frame", nil, f)
	top:SetAllPoints()
	top:SetFrameLevel(cd:GetFrameLevel() + 2)
	f.top = top
	return f
end

-- Feed a spell's cooldown to an icon's swipe without touching the numbers.
-- Duration objects are the only cooldown input addons may use in combat.
function FX.SetSpellCooldown(icon, spellID, ignoreGCD)
	local cd = icon.cd
	if not spellID then
		icon.cdSpell = nil
		pcall(cd.Clear, cd)
		return
	end
	-- The swipe runs on its own once set, so it only needs setting again
	-- when the spell changes or the game reports a cooldown change.
	local gen = ME.CooldownGen and ME.CooldownGen()
	ignoreGCD = ignoreGCD and true or false
	if gen and icon.cdSpell == spellID and icon.cdGen == gen and icon.cdGCD == ignoreGCD then return end
	icon.cdSpell, icon.cdGen, icon.cdGCD = spellID, gen, ignoreGCD
	if C_Spell.GetSpellCooldownDuration and cd.SetCooldownFromDurationObject then
		local ok, d = pcall(C_Spell.GetSpellCooldownDuration, spellID, ignoreGCD and true or false)
		if ok and d then
			if pcall(cd.SetCooldownFromDurationObject, cd, d, true) then return end
		end
	end
	-- Fallback for when the numbers are readable (out of combat).
	local ok, info
	if ME.SpellCooldown then ok, info = true, ME.SpellCooldown(spellID)
	else ok, info = pcall(C_Spell.GetSpellCooldown, spellID) end
	if ok and info and not ME.issecret(info.startTime) and not ME.issecret(info.duration) then
		if info.duration and info.duration > 0 then
			pcall(cd.SetCooldown, cd, info.startTime, info.duration)
		else
			pcall(cd.Clear, cd)
		end
	end
end

---------------------------------------------------------------------------
-- Modern card look (gold-per-hour bar, bags-full helper)
---------------------------------------------------------------------------
-- A cleaner font when one is available: Polestar ships Inter (OFL) and,
-- when Polestar is installed, its file can be used by path. Otherwise the
-- game's own font. Returns true when the nicer font was applied.
local INTER = "Interface\\AddOns\\Polestar\\Media\\Fonts\\Inter-SemiBold.ttf"
function FX.Font(fs, size, flags)
	local A = rawget(_G, "C_AddOns")
	local isLoaded = (A and A.IsAddOnLoaded) or rawget(_G, "IsAddOnLoaded")
	local loaded = isLoaded and ME.Try(isLoaded, "Polestar")
	if loaded and fs:SetFont(INTER, size, flags or "") then return true end
	local base = rawget(_G, "STANDARD_TEXT_FONT") or "Fonts\\FRIZQT__.TTF"
	fs:SetFont(base, size, flags or "")
	return false
end

-- How tall a text is, its line spacing counted once more, in case the
-- client leaves it out.
function FX.TextHeight(fs)
	local spacing = fs.GetSpacing and fs:GetSpacing() or 0
	local lines = spacing > 0 and fs.GetNumLines and fs:GetNumLines() or 1
	return (fs:GetStringHeight() or 0) + math.max(0, lines - 1) * spacing
end

-- Shrinks a font string's text until it fits maxHeight: from normalSize
-- down 1 px at a time to minSize (never below; about 10 px stays readable),
-- same face and flags. Set its width first. Returns the size used and
-- whether the text fits. A text that fits at normalSize gets it back.
function FX.FitText(fs, maxHeight, normalSize, minSize)
	local face, size, flags = fs:GetFont()
	normalSize = math.floor(normalSize or size or 12)
	minSize = math.floor(math.min(normalSize, minSize or 10))
	if not face then return normalSize, true end
	for s = normalSize, minSize, -1 do
		fs:SetFont(face, s, flags or "")
		if FX.TextHeight(fs) <= maxHeight then return s, true end
	end
	return minSize, false
end
ME.FitText = FX.FitText

local function grad(tex, orient, r1, g1, b1, a1, r2, g2, b2, a2)
	tex:SetTexture(WHITE)
	if tex.SetGradient and CreateColor then
		pcall(tex.SetGradient, tex, orient, CreateColor(r1, g1, b1, a1), CreateColor(r2, g2, b2, a2))
	else
		tex:SetColorTexture(r1, g1, b1, a1)
	end
	return tex
end
FX.Gradient = grad

-- Dark glass card with an accent stripe on the left, a soft accent glow
-- from that side, a light rim along the top edge and a faint sheen on the
-- upper half. Returns a table with :SetAccent(r, g, b).
function FX.Card(f, r, g, b)
	local c = {}
	c.bg = grad(f:CreateTexture(nil, "BACKGROUND", nil, -8), "VERTICAL", 0.025, 0.03, 0.06, 0.95, 0.075, 0.085, 0.14, 0.95)
	c.bg:SetAllPoints()
	c.glow = f:CreateTexture(nil, "BACKGROUND", nil, -7)
	c.glow:SetPoint("TOPLEFT")
	c.glow:SetPoint("BOTTOMLEFT")
	c.glow:SetWidth(120)
	c.stripe = f:CreateTexture(nil, "BORDER")
	c.stripe:SetPoint("TOPLEFT")
	c.stripe:SetPoint("BOTTOMLEFT")
	c.stripe:SetWidth(3)
	c.sheen = grad(f:CreateTexture(nil, "BORDER", nil, 1), "VERTICAL", 1, 1, 1, 0, 1, 1, 1, 0.05)
	c.sheen:SetPoint("TOPLEFT")
	c.sheen:SetPoint("TOPRIGHT")
	c.sheen:SetPoint("BOTTOM", f, "CENTER")
	-- Rim: two halves of a 1 px line, brightest in the middle.
	c.rimL = f:CreateTexture(nil, "OVERLAY", nil, 2)
	c.rimL:SetPoint("TOPLEFT")
	c.rimL:SetPoint("TOPRIGHT", f, "TOP")
	c.rimL:SetHeight(1)
	c.rimR = f:CreateTexture(nil, "OVERLAY", nil, 2)
	c.rimR:SetPoint("TOPLEFT", f, "TOP")
	c.rimR:SetPoint("TOPRIGHT")
	c.rimR:SetHeight(1)
	c.border = FX.Border(f, 1, 0, 0, 0, 0.9)
	function c:SetAccent(ar, ag, ab)
		self.stripe:SetColorTexture(ar, ag, ab, 1)
		grad(self.glow, "HORIZONTAL", ar, ag, ab, 0.2, ar, ag, ab, 0)
		local lr, lg, lb = ar + (1 - ar) * 0.4, ag + (1 - ag) * 0.4, ab + (1 - ab) * 0.4
		grad(self.rimL, "HORIZONTAL", lr, lg, lb, 0, lr, lg, lb, 0.85)
		grad(self.rimR, "HORIZONTAL", lr, lg, lb, 0.85, lr, lg, lb, 0)
		self.border:SetColor(ar * 0.45, ag * 0.45, ab * 0.45, 0.9)
	end
	c:SetAccent(r or 0.9, g or 0.73, b or 0.4)
	return c
end

-- Round icon (masked to a circle where the client has masks) with a thin
-- accent ring. Returns the icon texture; .ring is the ring.
function FX.RoundIcon(parent, size)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(size, size)
	local ring = holder:CreateTexture(nil, "BACKGROUND")
	ring:SetPoint("TOPLEFT", -2, 2)
	ring:SetPoint("BOTTOMRIGHT", 2, -2)
	local tex = holder:CreateTexture(nil, "ARTWORK")
	tex:SetAllPoints()
	tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	local masked = false
	if holder.CreateMaskTexture then
		local ok = pcall(function()
			local m = holder:CreateMaskTexture()
			m:SetAllPoints(tex)
			m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
			tex:AddMaskTexture(m)
			local m2 = holder:CreateMaskTexture()
			m2:SetAllPoints(ring)
			m2:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
			ring:AddMaskTexture(m2)
		end)
		masked = ok
	end
	ring:SetColorTexture(0.9, 0.73, 0.4, masked and 1 or 0.9)
	tex.ring, tex.holder = ring, holder
	return tex
end

-- Short ease-out tween of a number: fn(value) is called each frame until
-- the target is reached (a total "rolling up" to its new value).
local tweens, driver = {}, nil
local function easeOut(t) return 1 - (1 - t) ^ 4 end
function FX.Tween(key, from, to, duration, fn)
	if not driver then
		driver = CreateFrame("Frame")
		driver:Hide()
		driver:SetScript("OnUpdate", ME.Timed("FX update", function(self)
			local now, any = GetTime(), false
			for k, tw in pairs(tweens) do
				local t = math.min(1, (now - tw.start) / tw.dur)
				pcall(tw.fn, tw.from + (tw.to - tw.from) * easeOut(t))
				if t >= 1 then tweens[k] = nil else any = true end
			end
			if not any then self:Hide() end
		end))
	end
	if from == to or (duration or 0) <= 0 then tweens[key] = nil fn(to) return end
	tweens[key] = { from = from, to = to, start = GetTime(), dur = duration, fn = fn }
	driver:Show()
end

-- Entrance like a toast: fades in while sliding down a few pixels into
-- place. (A translation always starts from the frame's own spot, so it
-- jumps up instantly first, then glides back down.)
function FX.SlideIn(frame, dy)
	dy = dy or 10
	if type(frame.meSlideUp) ~= "table" then
		local ag = frame:CreateAnimationGroup()
		local up = ag:CreateAnimation("Translation")
		up:SetDuration(0); up:SetOrder(1)
		local down = ag:CreateAnimation("Translation")
		down:SetDuration(0.18); down:SetSmoothing("OUT"); down:SetOrder(2)
		local a = ag:CreateAnimation("Alpha")
		a:SetFromAlpha(0); a:SetToAlpha(1); a:SetDuration(0.18); a:SetSmoothing("OUT"); a:SetOrder(2)
		frame.meSlide, frame.meSlideUp, frame.meSlideDown = ag, up, down
	end
	frame.meSlideUp:SetOffset(0, dy)
	frame.meSlideDown:SetOffset(0, -dy)
	frame.meSlide:Stop()
	frame.meSlide:Play()
end

-- Two quick blinks, then steady (a success flash on a border or glow).
function FX.Blink(region)
	local ag = region:CreateAnimationGroup()
	local seq = { { 1, 0.15, 0.12 }, { 0.15, 1, 0.12 }, { 1, 0.15, 0.12 }, { 0.15, 1, 0.12 } }
	for i, s in ipairs(seq) do
		local a = ag:CreateAnimation("Alpha")
		a:SetFromAlpha(s[1]); a:SetToAlpha(s[2]); a:SetDuration(s[3]); a:SetOrder(i)
	end
	return ag
end

---------------------------------------------------------------------------
-- Modern UI kit: windows, buttons, tabs, menus and rows share one look.
-- Dark glass with a soft shadow, a header with a thin accent line, flat
-- controls that fade on hover, and quick entrance animations.
---------------------------------------------------------------------------
FX.UI = {
	text = { 0.93, 0.94, 0.97 }, dim = { 0.58, 0.61, 0.68 }, faint = { 0.4, 0.42, 0.48 },
	gold = { 0.95, 0.78, 0.36 }, good = { 0.42, 0.88, 0.58 }, bad = { 1, 0.45, 0.4 },
}

-- Accent colour: the spec theme unless a colour is given.
local function accent(r, g, b)
	if r then return r, g, b end
	local t = FX.Theme()
	return t.r, t.g, t.b
end
FX.Accent = accent

-- Soft drop shadow: 1px rings fading outwards around the frame.
function FX.Shadow(f, size, strength)
	size, strength = size or 7, strength or 0.35
	for i = 1, size do
		local a = strength * (1 - (i - 1) / size) ^ 2
		local t = {}
		for k = 1, 4 do
			t[k] = f:CreateTexture(nil, "BACKGROUND", nil, -8)
			t[k]:SetColorTexture(0, 0, 0, a)
		end
		t[1]:SetPoint("TOPLEFT", -i, i);      t[1]:SetPoint("TOPRIGHT", i, i);       t[1]:SetHeight(1)
		t[2]:SetPoint("BOTTOMLEFT", -i, -i);  t[2]:SetPoint("BOTTOMRIGHT", i, -i);   t[2]:SetHeight(1)
		t[3]:SetPoint("TOPLEFT", -i, i - 1);  t[3]:SetPoint("BOTTOMLEFT", -i, -i + 1); t[3]:SetWidth(1)
		t[4]:SetPoint("TOPRIGHT", i, i - 1);  t[4]:SetPoint("BOTTOMRIGHT", i, -i + 1); t[4]:SetWidth(1)
	end
end

-- Fade in and settle from a touch smaller (windows and menus on show).
function FX.Appear(f, fromScale)
	if type(f.meAppear) ~= "table" then
		local ag = f:CreateAnimationGroup()
		local a = ag:CreateAnimation("Alpha")
		a:SetFromAlpha(0); a:SetToAlpha(1); a:SetDuration(0.14); a:SetSmoothing("OUT")
		local ok, s = pcall(ag.CreateAnimation, ag, "Scale")
		if ok and s and s.SetScaleFrom then
			pcall(function()
				s:SetScaleFrom(fromScale or 0.97, fromScale or 0.97); s:SetScaleTo(1, 1)
				s:SetOrigin("CENTER", 0, 0); s:SetDuration(0.14); s:SetSmoothing("OUT")
			end)
		end
		f.meAppear = ag
	end
	f.meAppear:Stop()
	f.meAppear:Play()
end

-- Glass panel: background gradient, faint top sheen, border and shadow.
-- Returns a table with :SetAccent(r, g, b).
function FX.Glass(f, r, g, b, opts)
	opts = opts or {}
	local p = {}
	p.bg = grad(f:CreateTexture(nil, "BACKGROUND", nil, -6), "VERTICAL", 0.028, 0.032, 0.055, opts.alpha or 0.96, 0.07, 0.078, 0.12, opts.alpha or 0.96)
	p.bg:SetAllPoints()
	p.tint = f:CreateTexture(nil, "BACKGROUND", nil, -5)
	p.tint:SetPoint("TOPLEFT")
	p.tint:SetPoint("TOPRIGHT")
	p.tint:SetHeight(opts.tint or 90)
	p.border = FX.Border(f, 1, 0, 0, 0, 1)
	p.inner = {}
	-- Inner 1px highlight along the top, for a lit edge.
	p.edge = f:CreateTexture(nil, "BORDER", nil, 2)
	p.edge:SetPoint("TOPLEFT", 1, -1)
	p.edge:SetPoint("TOPRIGHT", -1, -1)
	p.edge:SetHeight(1)
	if opts.shadow ~= false then FX.Shadow(f, opts.shadowSize) end
	function p:SetAccent(ar, ag, ab)
		ar, ag, ab = accent(ar, ag, ab)
		self.r, self.g, self.b = ar, ag, ab
		grad(self.tint, "VERTICAL", ar, ag, ab, 0, ar, ag, ab, 0.09)
		self.border:SetColor(ar * 0.3 + 0.04, ag * 0.3 + 0.04, ab * 0.3 + 0.05, 1)
		grad(self.edge, "HORIZONTAL", 1, 1, 1, 0.02, 1, 1, 1, 0.1)
	end
	p:SetAccent(r, g, b)
	return p
end

-- Flat close button: a thin X that turns red on hover.
function FX.CloseButton(parent)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(22, 22)
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAllPoints()
	b.bg:SetColorTexture(1, 0.3, 0.3, 0)
	local lines = {}
	local rotated = true
	for i, deg in ipairs({ 45, -45 }) do
		local l = b:CreateTexture(nil, "ARTWORK")
		l:SetSize(12, 1.5)
		l:SetPoint("CENTER")
		l:SetColorTexture(0.75, 0.77, 0.82, 1)
		if not (l.SetRotation and pcall(l.SetRotation, l, math.rad(deg))) then rotated = false end
		lines[i] = l
	end
	if not rotated then
		for _, l in ipairs(lines) do l:Hide() end
		local x = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		x:SetPoint("CENTER")
		x:SetText("x")
		lines = { x }
	end
	local function tint(r, g, bb)
		for _, l in ipairs(lines) do
			if l.SetColorTexture then l:SetColorTexture(r, g, bb, 1) else l:SetTextColor(r, g, bb) end
		end
	end
	b:SetScript("OnEnter", function(self) self.bg:SetColorTexture(0.85, 0.2, 0.2, 0.75); tint(1, 1, 1) end)
	b:SetScript("OnLeave", function(self) self.bg:SetColorTexture(1, 0.3, 0.3, 0); tint(0.75, 0.77, 0.82) end)
	b:SetScript("OnClick", function() parent:Hide() end)
	return b
end

-- A full window look on frame f.
--   opts.title, opts.icon, opts.subtitle, opts.accent = { r, g, b },
--   opts.header (height, default 30), opts.close (default true),
--   opts.noAppear (skip the entrance animation).
-- Returns a table: .title, .subtitle, .icon, .close, .header, :SetAccent.
function FX.Window(f, opts)
	opts = opts or {}
	local a = opts.accent or {}
	local w = FX.Glass(f, a[1], a[2], a[3], { tint = (opts.header or 30) + 40 })
	local hh = opts.header or 30
	w.header = f:CreateTexture(nil, "BACKGROUND", nil, -4)
	w.header:SetPoint("TOPLEFT")
	w.header:SetPoint("TOPRIGHT")
	w.header:SetHeight(hh)
	grad(w.header, "VERTICAL", 0, 0, 0, 0.18, 1, 1, 1, 0.035)
	w.divider = f:CreateTexture(nil, "BORDER")
	w.divider:SetPoint("TOPLEFT", 0, -hh)
	w.divider:SetPoint("TOPRIGHT", 0, -hh)
	w.divider:SetHeight(1)
	w.divider:SetColorTexture(1, 1, 1, 0.06)
	-- Accent line along the top, fading out at both ends.
	w.lineL = f:CreateTexture(nil, "OVERLAY", nil, 3)
	w.lineL:SetPoint("TOPLEFT")
	w.lineL:SetPoint("TOPRIGHT", f, "TOP")
	w.lineL:SetHeight(2)
	w.lineR = f:CreateTexture(nil, "OVERLAY", nil, 3)
	w.lineR:SetPoint("TOPLEFT", f, "TOP")
	w.lineR:SetPoint("TOPRIGHT")
	w.lineR:SetHeight(2)
	local x = 10
	if opts.icon then
		w.icon = FX.RoundIcon(f, 18)
		w.icon.holder:SetPoint("LEFT", f, "TOPLEFT", 11, -hh / 2)
		w.icon:SetTexture(opts.icon)
		x = 36
	end
	w.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	FX.Font(w.title, 13)
	w.title:SetPoint("LEFT", f, "TOPLEFT", x, -hh / 2 + (opts.subtitle and 6 or 0))
	w.title:SetTextColor(unpack(FX.UI.text))
	w.title:SetShadowOffset(1, -1)
	w.title:SetShadowColor(0, 0, 0, 0.8)
	w.title:SetText(opts.title or "")
	if opts.subtitle then
		w.subtitle = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		FX.Font(w.subtitle, 10)
		w.subtitle:SetPoint("TOPLEFT", w.title, "BOTTOMLEFT", 0, -2)
		w.subtitle:SetTextColor(unpack(FX.UI.dim))
		w.subtitle:SetText(opts.subtitle == true and "" or opts.subtitle)
	end
	if opts.close ~= false then
		w.close = FX.CloseButton(f)
		w.close:SetPoint("RIGHT", f, "TOPRIGHT", -5, -hh / 2)
	end
	local base = w.SetAccent
	function w:SetAccent(ar, ag, ab)
		base(self, ar, ag, ab)
		ar, ag, ab = self.r, self.g, self.b
		grad(self.lineL, "HORIZONTAL", ar, ag, ab, 0, ar, ag, ab, 1)
		grad(self.lineR, "HORIZONTAL", ar, ag, ab, 1, ar, ag, ab, 0)
		if self.icon then self.icon.ring:SetColorTexture(ar, ag, ab, 1) end
	end
	w:SetAccent(a[1], a[2], a[3])
	if not opts.noAppear and f.HookScript then
		f:HookScript("OnShow", function(self) FX.Appear(self) end)
	end
	if opts.drag ~= false then FX.Movable(f) end
	f.meWindow = w
	return w
end

-- A window: drag it anywhere on its body (where nothing else takes the
-- mouse), and it comes in front of other windows when it opens or is
-- clicked, children and all (so no other window's text or tabs show
-- through it). Windows that drag their own way keep it. The spot is kept
-- under the window's /ce unlock key.
function FX.Movable(f)
	if not (f and f.SetMovable) then return end
	f:EnableMouse(true)
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	if f.SetToplevel then f:SetToplevel(true) end
	if not f:GetScript("OnDragStart") then
		f:RegisterForDrag("LeftButton")
		f:SetScript("OnDragStart", function(self) self:StartMoving() end)
		f:SetScript("OnDragStop", function(self)
			self:StopMovingOrSizing()
			local key = self.meKey
			if key and ME.db and ME.db.pos then
				local p, _, rp, x, y = self:GetPoint(1)
				if p then ME.db.pos[key] = { p, rp, x, y } end
			end
		end)
	end
	if f.HookScript and f.Raise then f:HookScript("OnShow", function(self) self:Raise() end) end
end

-- Brings an open window in front of the others (opening one that is
-- already open from another window, say).
function FX.Front(f)
	if f and f.Raise and f.IsShown and f:IsShown() then f:Raise() end
end

-- Flat button. Keeps the fields older code uses: .bg, .border, .text,
-- :SetSelected(on). opts.tab draws a tab (underline when selected),
-- opts.icon adds a small icon, opts.accent = { r, g, b }.
function FX.Button(parent, text, width, height, opts)
	opts = opts or {}
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width, height or 20)
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAllPoints()
	b.fill = b:CreateTexture(nil, "BACKGROUND", nil, 1)
	b.fill:SetAllPoints()
	b.fill:SetAlpha(0)
	b.border = FX.Border(b, 1, 1, 1, 1, 0.08)
	b.under = b:CreateTexture(nil, "OVERLAY")
	b.under:SetPoint("BOTTOMLEFT", 6, 0)
	b.under:SetPoint("BOTTOMRIGHT", -6, 0)
	b.under:SetHeight(2)
	b.under:Hide()
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(b.text, opts.size or 11)
	if opts.icon then
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(14, 14)
		b.icon:SetPoint("LEFT", 6, 0)
		b.icon:SetTexture(opts.icon)
		b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		b.text:SetPoint("LEFT", b.icon, "RIGHT", 4, 0)
		b.text:SetPoint("RIGHT", -3, 0)
		b.text:SetJustifyH("LEFT")
	else
		b.text:SetPoint("LEFT", 6, 0)
		b.text:SetPoint("RIGHT", -6, 0)
	end
	b.text:SetWordWrap(false)
	b.text:SetText(text or "")
	local tab = opts.tab
	local iconTex = opts.icon and b.icon or nil
	local hover, selected = false, false
	local function paint(self)
		local ar, ag, ab = accent(opts.accent and opts.accent[1], opts.accent and opts.accent[2], opts.accent and opts.accent[3])
		if tab then
			self.bg:SetColorTexture(1, 1, 1, hover and 0.06 or 0.02)
			self.border:SetColor(1, 1, 1, 0)
			grad(self.fill, "VERTICAL", ar, ag, ab, 0.22, ar, ag, ab, 0.02)
			self.under:SetColorTexture(ar, ag, ab, 1)
			self.under:SetShown(selected)
		else
			self.bg:SetColorTexture(1, 1, 1, hover and 0.1 or 0.045)
			grad(self.fill, "VERTICAL", ar * 0.6, ag * 0.6, ab * 0.6, 0.85, ar * 0.85, ag * 0.85, ab * 0.85, 0.85)
			if selected then self.border:SetColor(ar, ag, ab, 0.9)
			else self.border:SetColor(hover and ar or 1, hover and ag or 1, hover and ab or 1, hover and 0.55 or 0.08) end
		end
		self.fill:SetAlpha(selected and 1 or 0)
		local c = (selected or hover) and FX.UI.text or FX.UI.dim
		self.text:SetTextColor(c[1], c[2], c[3])
		if iconTex then iconTex:SetDesaturated(not (selected or hover) and tab or false) end
	end
	-- Text and enabled state work as on the game's own buttons.
	function b:SetText(t) self.text:SetText(t) end
	function b:GetText() return self.text:GetText() end
	local nativeEnabled, nativeEnable, nativeDisable = b.SetEnabled, b.Enable, b.Disable
	function b:SetEnabled(on)
		if nativeEnabled then nativeEnabled(self, on) end
		self:SetAlpha(on and 1 or 0.4)
	end
	function b:Enable() if nativeEnable then nativeEnable(self) end self:SetAlpha(1) end
	function b:Disable() if nativeDisable then nativeDisable(self) end self:SetAlpha(0.4) end
	function b:SetSelected(on) selected = on and true or false; paint(self) end
	function b:IsSelected() return selected end
	function b:Repaint() paint(self) end
	b:HookScript("OnEnter", function(self) hover = true; paint(self) end)
	b:HookScript("OnLeave", function(self) hover = false; paint(self) end)
	local function nudge(self, dy) self.text:SetPoint("LEFT", iconTex or self, iconTex and "RIGHT" or "LEFT", iconTex and 4 or 6, dy) end
	b:HookScript("OnMouseDown", function(self) nudge(self, -1) end)
	b:HookScript("OnMouseUp", function(self) nudge(self, 0) end)
	paint(b)
	return b
end

-- Highlight for a list or menu row: an accent wash from the left and a
-- 2px bar at the edge (shown by the game on hover).
function FX.RowHighlight(row, r, g, b)
	r, g, b = accent(r, g, b)
	local hl = row:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	grad(hl, "HORIZONTAL", r, g, b, 0.2, r, g, b, 0.02)
	local bar = row:CreateTexture(nil, "HIGHLIGHT", nil, 1)
	bar:SetPoint("TOPLEFT")
	bar:SetPoint("BOTTOMLEFT")
	bar:SetWidth(2)
	bar:SetColorTexture(r, g, b, 1)
	return hl, bar
end

-- A small popup menu frame (right-click menus, pick-lists).
function FX.Menu(f, r, g, b)
	local p = FX.Glass(f, r, g, b, { tint = 40, shadowSize = 6 })
	if f.HookScript then f:HookScript("OnShow", function(self) FX.Appear(self, 0.95) end) end
	return p
end

-- Thin progress meter (behind a row, or on its own). Returns the holder
-- with :SetValue(0-1) and :SetColor(r, g, b).
function FX.Meter(parent, width, height)
	local m = CreateFrame("Frame", nil, parent)
	m:SetSize(width, height or 4)
	m.track = m:CreateTexture(nil, "BACKGROUND")
	m.track:SetAllPoints()
	m.track:SetColorTexture(1, 1, 1, 0.06)
	m.fill = m:CreateTexture(nil, "ARTWORK")
	m.fill:SetPoint("TOPLEFT")
	m.fill:SetPoint("BOTTOMLEFT")
	m.fill:SetWidth(1)
	function m:SetColor(cr, cg, cb)
		grad(self.fill, "HORIZONTAL", cr * 0.7, cg * 0.7, cb * 0.7, 1, cr, cg, cb, 1)
	end
	function m:SetValue(v)
		v = math.max(0, math.min(1, v or 0))
		local w = self:GetWidth() or width
		if type(w) ~= "number" or w <= 0 then w = width end
		self.fill:SetWidth(math.max(1, w * v))
		self.fill:SetShown(v > 0)
	end
	m:SetColor(accent())
	return m
end

-- Section heading: accent text and a fading rule after it.
function FX.Heading(parent, text, r, g, b)
	r, g, b = accent(r, g, b)
	local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	FX.Font(fs, 12)
	fs:SetText(text)
	fs:SetTextColor(r, g, b)
	local line = parent:CreateTexture(nil, "ARTWORK")
	line:SetPoint("LEFT", fs, "RIGHT", 8, 0)
	line:SetPoint("RIGHT", parent, "RIGHT", -4, 0)
	line:SetHeight(1)
	grad(line, "HORIZONTAL", r, g, b, 0.45, r, g, b, 0)
	fs.line = line
	return fs
end

-- Stat tile: a label over a big number, with an optional small note.
-- Returns the tile with :Set(value, note, r, g, b).
function FX.Tile(parent, width, height, label)
	local t = CreateFrame("Frame", nil, parent)
	t:SetSize(width, height or 46)
	t.bg = grad(t:CreateTexture(nil, "BACKGROUND"), "VERTICAL", 1, 1, 1, 0.02, 1, 1, 1, 0.055)
	t.bg:SetAllPoints()
	t.border = FX.Border(t, 1, 1, 1, 1, 0.07)
	t.bar = t:CreateTexture(nil, "BORDER")
	t.bar:SetPoint("TOPLEFT")
	t.bar:SetPoint("TOPRIGHT")
	t.bar:SetHeight(2)
	t.label = t:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	FX.Font(t.label, 9)
	t.label:SetPoint("TOPLEFT", 8, -7)
	t.label:SetText((label or ""):upper())
	t.label:SetTextColor(unpack(FX.UI.dim))
	t.value = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
	FX.Font(t.value, 15)
	t.value:SetPoint("TOPLEFT", t.label, "BOTTOMLEFT", 0, -3)
	t.value:SetJustifyH("LEFT")
	t.value:SetWordWrap(false)
	-- The note sits at the right of the value's line (not the label's, where
	-- a long label and note would run into each other) and gives way to
	-- the value: it is cut short rather than drawn over it.
	t.note = t:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	FX.Font(t.note, 9)
	t.note:SetPoint("TOPRIGHT", -7, -24)
	t.note:SetJustifyH("RIGHT")
	t.note:SetWordWrap(false)
	function t:Set(value, note, r, g, b)
		local inner = (self:GetWidth() or 0) - 14
		self.value:SetWidth(0)
		self.value:SetText(value or "-")
		local vw = math.min(inner, (self.value:GetStringWidth() or 0) + 2)
		self.value:SetWidth(math.max(1, vw))
		self.note:SetWidth(0)
		self.note:SetText(note or "")
		local room = inner - vw - 8
		if note and note ~= "" and (self.note:GetStringWidth() or 0) > room then self.note:SetWidth(math.max(1, room)) end
		r, g, b = accent(r, g, b)
		grad(self.bar, "HORIZONTAL", r, g, b, 0.9, r, g, b, 0.1)
		self.note:SetTextColor(r, g, b)
	end
	t:Set("-")
	return t
end
