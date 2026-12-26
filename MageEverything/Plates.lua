-- MageEverything: custom enemy nameplates for a mage.
--
-- Drawn on top of the game's enemy nameplates (which are hidden underneath
-- while this is on), and parented to them so they follow, scale and fade
-- with each mob. Thirty layouts (Plates.STYLES), modelled on the popular
-- nameplate addons, all built from the same parts:
--   * health bar with real health text, smooth drain and a damage trail,
--     absorb shields, colours by reaction / health / spec / dark,
--   * name, level, elite / rare marker, raid icon, caster mark,
--   * threat colours, target marker (glow, arrows, chevron, underline,
--     brackets, starburst), focus and mouseover highlights,
--   * the enemy's cast bar with real progress, a timer, its target,
--     a glow on important spells, a shield when it cannot be interrupted,
--     KICK when Counterspell is ready, and a red flash when interrupted,
--   * your debuffs on it (Blizzard's aura container: icons, stacks and
--     timers, in combat too),
--   * mage states the addon tracks: Polymorph countdown on the sheep, FROZEN,
--     Winter's Chill / Fire Vulnerability / Fingers of Frost, LOCKED.
-- In combat the game hides exact health, auras and cast details from addons;
-- those values are handed straight to bars and text, which is allowed, and
-- are never compared or calculated with.
-- Nameplates the game locks away from addons (some instances) stay default.
local _, ME = ...
local Plates = ME:NewModule("Plates")
local FX = ME.FX
local S = ME.state

local overlays = {}                    -- unit token -> overlay
local byPlate = setmetatable({}, { __mode = "k" }) -- plate frame -> overlay
local pool = {}
local gameCastBar -- set below, next to hideDefault
local zeroToOne, toHundred, finishCurve, gradientCurve
local castFormatter

local function db() return ME.db.plates end
local function G(name) return rawget(_G, name) end

local function enum(group, field, fallback)
	local e = G("Enum")
	local t = type(e) == "table" and e[group]
	local v = type(t) == "table" and t[field]
	if v == nil then return fallback end
	return v
end

local function curve(points, step)
	if not (C_CurveUtil and C_CurveUtil.CreateCurve) then return nil end
	local c = C_CurveUtil.CreateCurve()
	local E = G("Enum")
	if c.SetType and E and E.LuaCurveType then c:SetType(step and E.LuaCurveType.Step or E.LuaCurveType.Linear) end
	for _, p in ipairs(points) do c:AddPoint(p[1], p[2]) end
	return c
end

local function colorCurve(points)
	if not (C_CurveUtil and C_CurveUtil.CreateColorCurve) then return nil end
	local ok, c = pcall(function()
		local c = C_CurveUtil.CreateColorCurve()
		for _, p in ipairs(points) do c:AddPoint(p[1], CreateColor(p[2], p[3], p[4], 1)) end
		return c
	end)
	return ok and c or nil
end

-- Red at 0 health, yellow at half, green at full (plain-number version for
-- the sample plates).
local GRADIENT = { { 0, 0.85, 0.1, 0.1 }, { 0.5, 0.95, 0.8, 0.15 }, { 1, 0.2, 0.8, 0.25 } }
local function gradientRGB(f)
	local a, b = GRADIENT[1], GRADIENT[2]
	if f > 0.5 then a, b = GRADIENT[2], GRADIENT[3] end
	local t = (f - a[1]) / (b[1] - a[1])
	return a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t, a[4] + (b[4] - a[4]) * t
end

local function buildCurves()
	zeroToOne = (G("CurveConstants") and CurveConstants.ZeroToOne) or curve({ { 0, 0 }, { 1, 1 } })
	toHundred = (G("CurveConstants") and CurveConstants.ScaleTo100) or curve({ { 0, 0 }, { 1, 100 } })
	local at = ME.db.hud.wandFinishAt or 0.2
	-- Its output is the edge's alpha (0.45 below the threshold, 0 above): no
	-- arithmetic on the hidden health value is needed or allowed.
	finishCurve = curve({ { 0, 0.45 }, { at, 0 }, { 1, 0 } }, true)
	gradientCurve = gradientCurve or colorCurve(GRADIENT)
	local SU = G("C_StringUtil")
	if not castFormatter and SU and SU.CreateNumericRuleFormatter then
		local ok, f = pcall(function()
			local f = SU.CreateNumericRuleFormatter()
			f:SetBreakpoints({ { threshold = 0, step = 0.1, format = "%.1f" }, { threshold = 10, step = 1, format = "%d" } })
			return f
		end)
		castFormatter = ok and f or nil
	end
end

---------------------------------------------------------------------------
-- Look-up tables: textures, fonts, markers, modes and the styles
---------------------------------------------------------------------------
-- { label, file, atlas = optional atlas tried first, stripes = overlay }
Plates.TEXTURES = {
	{ "Smooth",    "Interface\\RaidFrame\\Raid-Bar-Hp-Fill" },
	{ "Classic",   "Interface\\TargetingFrame\\UI-StatusBar" },
	{ "Flat",      "Interface\\Buttons\\WHITE8x8" },
	{ "Lipped",    "Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar" },
	{ "Glow",      "Interface\\TargetingFrame\\UI-StatusBar-Glow" },
	{ "Cylinder",  "Interface\\TargetingFrame\\UI-TargetingFrame-BarFill" },
	{ "Highlight", "Interface\\TargetingFrame\\BarFill2" },
	{ "Modern",    "Interface\\RaidFrame\\Raid-Bar-Hp-Fill", atlas = "UI-HUD-CoolDownManager-Bar" },
	{ "Glossy",    "Interface\\TargetingFrame\\UI-StatusBar", atlas = "UI-HUD-UnitFrame-Target-PortraitOn-Bar-Health-Status" },
	{ "Tube",      "Interface\\TargetingFrame\\UI-TargetingFrame-BarFill", atlas = "common-stat-bar-white" },
	{ "Soft",      "Interface\\RaidFrame\\Raid-Bar-Hp-Fill", atlas = "UI-Frame-Bar-Fill-White" },
	{ "Cosmic",    "Interface\\TargetingFrame\\UI-StatusBar-Glow", atlas = "cosmic-bar-fill-white" },
	{ "Striped",   "Interface\\Buttons\\WHITE8x8", stripes = true },
}
local T = { smooth = 1, classic = 2, flat = 3, lipped = 4, glow = 5, cylinder = 6, highlight = 7, modern = 8,
	glossy = 9, tube = 10, soft = 11, cosmic = 12, striped = 13 }

Plates.FONTS = {
	{ "Style" },
	{ "Friz",     "Fonts\\FRIZQT__.TTF" },
	{ "Narrow",   "Fonts\\ARIALN.TTF" },
	{ "Morpheus", "Fonts\\MORPHEUS.ttf" },
	{ "Skurri",   "Fonts\\skurri.ttf" },
}
local FONT_KEY = { friz = 2, narrow = 3, morpheus = 4, skurri = 5 }

-- 1 glow, 2 arrows, 3 both, 4 none (kept at 4 so saved settings still mean
-- the same), then the newer ones.
Plates.MARKERS = { "Glow", "Arrows", "Glow + arrows", "None", "Chevron", "Underline", "Brackets", "Starburst" }
Plates.HEALTH_MODES = { "Percent", "Value", "Value + %", "Cur / Max", "Missing", "% + Value" }
Plates.COLOR_MODES = { "Reaction", "Gradient", "Spec", "Dark" }

-- Every style starts from BASE and changes what it needs.
--   w, h        default bar size (the size sliders start from these)
--   tex         TEXTURES index        bg     background colour
--   border      none | pixel | thick | double | bevel | shadow | soft | neon
--   fade        darkening towards the bottom of the bar (0 to 1)
--   gloss       white highlight on the top half (alpha)
--   sheen       spec-coloured highlight on the top half
--   name, level, hp   where each text goes: aboveLeft, aboveCenter,
--               aboveRight, belowLeft, belowCenter, belowRight, insideLeft,
--               insideCenter, insideRight, outsideRight, outsideLeft, none;
--               level can also be "prefix" (in front of the name)
--   straddle    the row above sits half over the bar (Kui-like)
--   font, size, outline   style font ("friz", "narrow", ...), size, flags
--   nameColor   gold | white | grey | reaction | spec | health
--   cast        below | attached | overlay (covers the health bar)
--   castH       cast bar height     icon   left | right | big | bigRight | none
--   aura        debuff icon size    spark  bright edge on the health fill
local BASE = {
	w = 128, h = 11, tex = T.smooth, bg = { 0.06, 0.02, 0.02, 0.85 }, border = "pixel", fade = 0, gloss = 0, sheen = false,
	name = "aboveLeft", level = "prefix", hp = "insideRight", straddle = false,
	font = "friz", size = 10, outline = "", nameColor = "white",
	cast = "below", castH = 9, icon = "left", aura = 18, spark = false,
}

local function style(name, desc, t)
	local s = { name, desc = desc }
	for k, v in pairs(BASE) do s[k] = v end
	for k, v in pairs(t) do s[k] = v end
	return s
end

Plates.STYLES = {
	style("Mage", "The original: spec-coloured sheen, gold name, glowing edge.",
		{ sheen = true, nameColor = "gold", spark = true }),
	style("Clean", "Flat colours, thin black border, nothing extra.",
		{ w = 120, h = 10, tex = T.flat }),
	style("Minimal", "Thin borderless bar with a soft shadow; health beside it.",
		{ w = 100, h = 6, tex = T.flat, border = "shadow", name = "aboveCenter", hp = "outsideRight", size = 9,
			cast = "attached", castH = 5, icon = "none", aura = 14 }),
	style("Plater", "Plater's default: flat bar with a light gloss, name under the bar.",
		{ w = 112, h = 12, tex = T.flat, gloss = 0.12, name = "belowCenter", hp = "insideCenter", size = 9, outline = "OUTLINE" }),
	style("Plater Round", "Plater's rounded tube with a soft shadow.",
		{ w = 112, h = 12, tex = T.tube, border = "soft", name = "aboveCenter", hp = "insideCenter", outline = "OUTLINE", spark = true }),
	style("Kui", "KuiNameplates: soft shadow, name sitting on the top edge, health on the right of it.",
		{ w = 110, h = 12, tex = T.smooth, border = "shadow", straddle = true, name = "aboveLeft", hp = "aboveRight",
			font = "narrow", size = 11, outline = "OUTLINE", cast = "attached", castH = 6, icon = "none" }),
	style("Name Tag", "Kui's name-only look: a large name over a thin underline.",
		{ w = 100, h = 3, tex = T.flat, border = "none", name = "aboveCenter", level = "none", hp = "belowCenter",
			size = 13, outline = "OUTLINE", nameColor = "reaction", castH = 6, icon = "none", aura = 16 }),
	style("ElvUI", "ElvUI: wide flat bar, name above left, level above right, big cast icon.",
		{ w = 150, h = 10, tex = T.flat, name = "aboveLeft", level = "aboveRight", hp = "insideCenter",
			font = "narrow", size = 11, outline = "OUTLINE", castH = 10, icon = "bigRight" }),
	style("ElvUI Bordered", "ElvUI with a thick border and the text inside the bar.",
		{ w = 150, h = 14, tex = T.smooth, border = "thick", name = "insideLeft", hp = "insideRight",
			font = "narrow", size = 11, outline = "OUTLINE", castH = 10 }),
	style("Threat Plates", "TidyPlates Threat Plates: classic bar, gold trim, level beside it.",
		{ w = 120, h = 10, tex = T.classic, border = "double", name = "aboveCenter", level = "outsideRight", hp = "insideCenter" }),
	style("Headline", "Threat Plates' headline view: just the name, coloured by health.",
		{ w = 90, h = 2, tex = T.flat, border = "none", name = "aboveCenter", level = "none", hp = "belowCenter",
			size = 14, outline = "OUTLINE", nameColor = "health", castH = 5, icon = "none", aura = 16 }),
	style("Rabbit", "Platynator Rabbit: bold border, fill fading to the bottom.",
		{ w = 125, h = 14, tex = T.flat, border = "thick", fade = 0.55, name = "aboveCenter", hp = "insideCenter", outline = "OUTLINE" }),
	style("Hedgehog", "Platynator Hedgehog: bevelled frame around a rounded fill.",
		{ w = 125, h = 12, tex = T.cylinder, border = "bevel", name = "aboveLeft" }),
	style("Squirrel", "Platynator Squirrel: soft tube with a gentle shadow.",
		{ w = 120, h = 12, tex = T.tube, border = "soft", name = "aboveCenter", size = 9 }),
	style("Blizzard Modern", "The game's current plates: tall bar with name and health inside.",
		{ w = 160, h = 16, tex = T.modern, border = "none", bg = { 0.04, 0.04, 0.05, 0.9 }, name = "insideLeft", hp = "insideRight",
			outline = "OUTLINE", castH = 10, spark = true }),
	style("Blizzard Thin", "The game's thin plates: slim bar, name above, health above right.",
		{ w = 150, h = 7, tex = T.modern, name = "aboveCenter", hp = "aboveRight", size = 9, outline = "OUTLINE", castH = 7 }),
	style("Classic", "Original 2004 look: glossy cylinder, gold trim, level on the side.",
		{ w = 140, h = 10, tex = T.cylinder, border = "double", name = "aboveCenter", level = "outsideRight", hp = "insideCenter",
			nameColor = "white" }),
	style("Neon", "Glowing tube in your spec colour.",
		{ w = 120, h = 8, tex = T.glow, border = "neon", name = "aboveCenter", hp = "outsideRight", font = "narrow", size = 11,
			outline = "THICKOUTLINE", nameColor = "spec", spark = true, cast = "attached", castH = 6, icon = "none" }),
	style("Quatre", "Chunky border with a big cast icon spanning both bars.",
		{ w = 130, h = 14, tex = T.smooth, border = "thick", outline = "OUTLINE", cast = "attached", castH = 10, icon = "big" }),
	style("Graphite", "Compact block with the text inside; casts cover the health bar.",
		{ w = 100, h = 16, tex = T.flat, bg = { 0.12, 0.12, 0.13, 0.95 }, name = "insideLeft", hp = "insideRight", size = 9,
			outline = "OUTLINE", cast = "overlay", icon = "none" }),
	style("Grey", "Quiet grey text below the bar: name left, level right.",
		{ w = 110, h = 10, tex = T.flat, name = "belowLeft", level = "belowRight", hp = "insideCenter", size = 9, nameColor = "grey" }),
	style("Slim", "A 4 pixel line with small text: least in the way.",
		{ w = 100, h = 4, tex = T.flat, name = "aboveCenter", level = "none", hp = "aboveRight", size = 9, outline = "OUTLINE",
			cast = "attached", castH = 4, icon = "none", aura = 14 }),
	style("Simple", "Tall bar with the name in the middle and health underneath.",
		{ w = 110, h = 18, tex = T.smooth, name = "insideCenter", level = "prefix", hp = "belowRight", size = 10, outline = "OUTLINE",
			cast = "below", castH = 9 }),
	style("Ornate", "Gold-trimmed gauge with fantasy lettering (Roth-like).",
		{ w = 130, h = 12, tex = T.lipped, border = "double", name = "aboveCenter", font = "morpheus", size = 12,
			hp = "insideCenter", nameColor = "gold" }),
	style("Alvara", "The cast takes the health bar's place while the enemy casts.",
		{ w = 130, h = 12, tex = T.smooth, name = "insideLeft", hp = "insideRight", size = 9, outline = "OUTLINE",
			cast = "overlay", icon = "left" }),
	style("Frost Glass", "Mage theme: glassy fill, neon edge, spec sheen.",
		{ w = 130, h = 11, tex = T.cosmic, border = "neon", sheen = true, name = "aboveCenter", nameColor = "spec",
			outline = "OUTLINE", spark = true }),
	style("Raid Frame", "Raid-frame look: dark backing, soft edge, name in the bar.",
		{ w = 120, h = 14, tex = T.smooth, border = "soft", bg = { 0.1, 0.1, 0.1, 0.9 }, name = "insideCenter", hp = "outsideRight",
			size = 9, outline = "OUTLINE" }),
	style("Glossy", "Unit-frame gloss with a thick outlined name.",
		{ w = 130, h = 12, tex = T.glossy, name = "aboveLeft", hp = "insideCenter", outline = "THICKOUTLINE" }),
	style("Big & Bold", "Large bar and text, easy to read at a glance.",
		{ w = 170, h = 18, tex = T.classic, border = "thick", name = "aboveCenter", hp = "insideCenter", size = 13,
			outline = "OUTLINE", castH = 12, aura = 22 }),
	style("Hazard", "Flat bar with diagonal stripes over the fill.",
		{ w = 120, h = 12, tex = T.striped, border = "thick", name = "aboveLeft", font = "narrow", size = 11, outline = "OUTLINE" }),
}

function Plates.Style()
	return Plates.STYLES[db().style or 1] or Plates.STYLES[1]
end

-- Picking a style sets the size sliders, texture and font to its defaults;
-- they can then be adjusted on top of it.
function Plates:ApplyStyleDefaults(force)
	local d = db()
	if not force and d.appliedStyle == d.style then return end
	local st = Plates.Style()
	d.width, d.height, d.texture = st.w, st.h, st.tex
	d.castHeight, d.auraSize, d.font = st.castH, st.aura, 1
	d.appliedStyle = d.style
end

---------------------------------------------------------------------------
-- Construction helpers
---------------------------------------------------------------------------
-- A rectangular outline of four textures that can be placed at any
-- distance and thickness around its parent.
local function makeRing(parent, layer, sub)
	local r = {}
	for i = 1, 4 do r[i] = parent:CreateTexture(nil, layer or "OVERLAY", nil, sub or 0) end
	function r:Place(out, thick)
		local a = self
		for i = 1, 4 do a[i]:ClearAllPoints() end
		a[1]:SetPoint("TOPLEFT", parent, "TOPLEFT", -out, out); a[1]:SetPoint("TOPRIGHT", parent, "TOPRIGHT", out, out); a[1]:SetHeight(thick)
		a[2]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", -out, -out); a[2]:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", out, -out); a[2]:SetHeight(thick)
		a[3]:SetPoint("TOPLEFT", parent, "TOPLEFT", -out, out - thick); a[3]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", -out, -out + thick); a[3]:SetWidth(thick)
		a[4]:SetPoint("TOPRIGHT", parent, "TOPRIGHT", out, out - thick); a[4]:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", out, -out + thick); a[4]:SetWidth(thick)
	end
	function r:SetColor(cr, cg, cb, ca)
		for i = 1, 4 do self[i]:SetColorTexture(cr, cg, cb, ca or 1) end
	end
	-- Bevel: light top and left, dark bottom and right.
	function r:SetBevel(light, dark)
		self[1]:SetColorTexture(light[1], light[2], light[3], 1); self[3]:SetColorTexture(light[1], light[2], light[3], 1)
		self[2]:SetColorTexture(dark[1], dark[2], dark[3], 1); self[4]:SetColorTexture(dark[1], dark[2], dark[3], 1)
	end
	function r:SetShown(on)
		for i = 1, 4 do self[i]:SetShown(on) end
	end
	r:Place(1, 1)
	return r
end

local function setFont(fs, fontIndex, size, outline)
	local f = Plates.FONTS[fontIndex] or Plates.FONTS[2]
	local ok, res = false, nil
	if f[2] then ok, res = pcall(fs.SetFont, fs, f[2], size, outline or "") end
	if not ok or res == false then fs:SetFontObject("GameFontNormalSmall") end
	if outline and outline ~= "" then fs:SetShadowOffset(0, 0) else fs:SetShadowOffset(1, -1) end
end

local function setBarTexture(bar, entry)
	if entry.atlas and FX.HasAtlas(entry.atlas) and pcall(bar.SetStatusBarTexture, bar, entry.atlas) then return end
	bar:SetStatusBarTexture(entry[2])
end

-- Plain or eased SetValue. Easing is drawn by the game, so it works with
-- hidden values too.
local function barValue(bar, v, smooth)
	if smooth then
		local ease = enum("StatusBarInterpolation", "ExponentialEaseOut", nil)
		if ease ~= nil and pcall(bar.SetValue, bar, v, ease) then return end
	end
	bar:SetValue(v)
end

-- Each aura button the container creates gets an icon, a timer swipe with
-- numbers, and a stack count. The game drives them; this only builds them.
local function initAuraButton(button)
	button:SetSize(18, 18)
	-- Clicks go through to the plate (targeting); hovering still shows the tooltip.
	if button.SetMouseClickEnabled then pcall(button.SetMouseClickEnabled, button, false) end
	local bg = button:CreateTexture(nil, "BACKGROUND")
	bg:SetPoint("TOPLEFT", -1, 1)
	bg:SetPoint("BOTTOMRIGHT", 1, -1)
	bg:SetColorTexture(0, 0, 0, 1)
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints()
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button:SetIcon(icon)
	local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
	cd:SetAllPoints()
	cd:SetDrawEdge(false)
	cd:SetReverse(true)
	if cd.SetCountdownFont then pcall(cd.SetCountdownFont, cd, "NumberFontNormalSmall") end
	button:SetDurationCooldown(cd)
	local count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	count:SetPoint("BOTTOMRIGHT", 3, -3)
	button:SetApplicationCount(count)
end

function Plates.MakeContainer(o)
	if not ME.db.plates.container then return nil end
	local ok, c = pcall(CreateFrame, "AuraContainer", nil, o, "CustomAuraContainerTemplate")
	if not ok or not c then return nil end
	local ok2 = pcall(function()
		c:AddAuraGroup("mine", "HARMFUL|PLAYER", {
			maxFrameCount = 6,
			initializeFrame = initAuraButton,
			sortMethod = G("AuraContainerSortMethod") and AuraContainerSortMethod.Expiration or 0,
			sortDirection = G("AuraContainerSortDirection") and AuraContainerSortDirection.Normal or 0,
			layout = { elementWidth = 18, elementHeight = 18, elementSpacing = 3 },
		})
	end)
	if not ok2 then return nil end
	return c
end

local function smallIcon(parent, size)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(size, size)
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetPoint("TOPLEFT", -1, 1)
	bg:SetPoint("BOTTOMRIGHT", 1, -1)
	bg:SetColorTexture(0, 0, 0, 1)
	f.tex = f:CreateTexture(nil, "ARTWORK")
	f.tex:SetAllPoints()
	f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	f.cd = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
	f.cd:SetAllPoints()
	f.cd:SetDrawEdge(false)
	f.cd:SetHideCountdownNumbers(true)
	f.count = f:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	f.count:SetPoint("BOTTOMRIGHT", 2, -2)
	return f
end

local function bounce(region, dx, dy, seconds)
	local ag = region:CreateAnimationGroup()
	ag:SetLooping("BOUNCE")
	local tr = ag:CreateAnimation("Translation")
	tr:SetOffset(dx, dy)
	tr:SetDuration(seconds or 0.45)
	tr:SetSmoothing("IN_OUT")
	return ag
end

---------------------------------------------------------------------------
-- Building one plate
---------------------------------------------------------------------------
local function create()
	local o = CreateFrame("Frame")
	o:SetSize(128, 11)
	-- Every field read before it is first set starts as false.
	o.base, o.plateBase, o.castToken = 10, 10, 0
	o.casting, o.castDur, o.flashUntil, o.channel, o.look, o.isTarget = false, false, false, false, false, false
	o.plate, o.unit, o.st = false, false, false
	o.trailValue, o.trailPending, o.trailSnap = false, false, false
	o.rangeState, o.questMark = false, false

	-- Target markers behind the bar.
	o.glow = o:CreateTexture(nil, "BACKGROUND", nil, -2)
	o.glow:SetTexture(FX.WHITE)
	o.glow:SetBlendMode("ADD")
	o.glow.pulse = FX.Pulse(o.glow, 0.5, 0.15, 0.9)
	o.glow:Hide()
	o.burst = o:CreateTexture(nil, "BACKGROUND", nil, -3)
	o.burst:SetTexture("Interface\\Cooldown\\star4")
	o.burst:SetBlendMode("ADD")
	o.burst:SetPoint("CENTER")
	do
		local ag = o.burst:CreateAnimationGroup()
		ag:SetLooping("REPEAT")
		local rot = ag:CreateAnimation("Rotation")
		rot:SetDegrees(-360)
		rot:SetDuration(8)
		o.burst.spin = ag
	end
	o.burst:Hide()

	-- Drop shadow and neon glow (style borders).
	o.shadow = o:CreateTexture(nil, "BACKGROUND", nil, -1)
	o.shadow:SetColorTexture(0, 0, 0, 0.45)
	o.shadow2 = o:CreateTexture(nil, "BACKGROUND", nil, -2)
	o.shadow2:SetColorTexture(0, 0, 0, 0.2)
	o.neon = o:CreateTexture(nil, "BACKGROUND", nil, -1)
	o.neon:SetTexture(FX.WHITE)
	o.neon:SetBlendMode("ADD")

	o.bg = o:CreateTexture(nil, "BACKGROUND")

	-- Damage trail: a lighter bar behind the health bar that drains slowly.
	o.trail = CreateFrame("StatusBar", nil, o)
	o.trail:SetMinMaxValues(0, 1)
	o.trail:SetValue(1)

	o.health = CreateFrame("StatusBar", nil, o)
	o.health:SetMinMaxValues(0, 1)
	o.health:SetValue(1)
	o.fill = o.health:GetStatusBarTexture()

	o.fadeTex = o.health:CreateTexture(nil, "ARTWORK", nil, 2)
	o.fadeTex:SetTexture(FX.WHITE)
	o.fadeTex:SetAllPoints()
	o.gloss = o.health:CreateTexture(nil, "ARTWORK", nil, 3)
	o.gloss:SetTexture(FX.WHITE)
	o.gloss:SetPoint("TOPLEFT")
	o.gloss:SetPoint("TOPRIGHT")
	o.sheen = o.health:CreateTexture(nil, "ARTWORK", nil, 4)
	o.sheen:SetTexture(FX.WHITE)
	o.sheen:SetPoint("TOPLEFT")
	o.sheen:SetPoint("TOPRIGHT")
	o.stripes = o.health:CreateTexture(nil, "ARTWORK", nil, 5)
	o.stripes:SetTexture("Interface\\RaidFrame\\Shield-Overlay", "REPEAT", "REPEAT")
	if o.stripes.SetHorizTile then o.stripes:SetHorizTile(true); o.stripes:SetVertTile(true) end
	o.stripes:SetAlpha(0.35)

	-- Borders: inner ring (also used for target / aggro / focus colours)
	-- and an outer ring for double and bevelled styles.
	o.ring = makeRing(o.health, "OVERLAY", 5)
	o.ring2 = makeRing(o.health, "OVERLAY", 4)

	-- Wand-finish edge (alpha from a health curve).
	o.finish = o.health:CreateTexture(nil, "OVERLAY", nil, 1)
	o.finish:SetTexture(FX.WHITE)
	o.finish:SetPoint("TOPLEFT", -2, 2)
	o.finish:SetPoint("BOTTOMRIGHT", 2, -2)
	o.finish:SetBlendMode("ADD")
	o.finish:SetVertexColor(1, 0.8, 0.2)
	o.finish:SetAlpha(0)

	-- Mouseover highlight and frozen tint.
	o.hover = o.health:CreateTexture(nil, "OVERLAY", nil, 3)
	o.hover:SetTexture(FX.WHITE)
	o.hover:SetAllPoints()
	o.hover:SetBlendMode("ADD")
	o.hover:SetVertexColor(1, 1, 1, 0.18)
	o.hover:Hide()
	o.frost = o.health:CreateTexture(nil, "OVERLAY", nil, 2)
	o.frost:SetTexture(FX.WHITE)
	o.frost:SetAllPoints()
	o.frost:SetBlendMode("ADD")
	o.frost:SetVertexColor(0.4, 0.8, 1)
	o.frost:Hide()

	-- Absorb shield: a bar starting at the end of the health fill, clipped
	-- to the health bar.
	o.clip = CreateFrame("Frame", nil, o)
	o.clip:SetAllPoints(o.health)
	if o.clip.SetClipsChildren then o.clip:SetClipsChildren(true) end
	o.absorb = CreateFrame("StatusBar", nil, o.clip)
	o.absorb:SetStatusBarTexture("Interface\\RaidFrame\\Shield-Fill")
	o.absorb:SetStatusBarColor(0.75, 0.9, 1, 0.75)
	o.absorb:SetMinMaxValues(0, 1)
	o.absorb:SetValue(0)
	o.absorb:Hide()

	-- Bright edge at the end of the fill.
	o.spark = o.clip:CreateTexture(nil, "OVERLAY")
	o.spark:SetTexture(FX.SPARK)
	o.spark:SetBlendMode("ADD")

	-- Text sits on its own frame above the bars.
	o.text = CreateFrame("Frame", nil, o)
	o.text:SetAllPoints()
	o.aboveRow = CreateFrame("Frame", nil, o)
	o.belowRow = CreateFrame("Frame", nil, o)
	o.name = o.text:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	o.name:SetWordWrap(false)
	o.level = o.text:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	o.pct = o.text:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	o.state = o.text:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	o.state:SetShadowOffset(1, -1)
	-- Distance band and the shortest-range spell you can cast from there.
	o.rangeIcon = o.text:CreateTexture(nil, "OVERLAY")
	o.rangeIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	o.range = o.text:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	o.rangeKey = false

	-- Target arrows and brackets either side, chevron above, underline below.
	o.arrows, o.brackets = {}, {}
	for i, side in ipairs({ "LEFT", "RIGHT" }) do
		local a = o.text:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
		a:SetText(side == "LEFT" and ">" or "<")
		a.bounce = bounce(a, side == "LEFT" and 4 or -4, 0)
		a:Hide()
		o.arrows[i] = a
		local b = o.text:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
		b:SetText(side == "LEFT" and "[" or "]")
		b:Hide()
		o.brackets[i] = b
	end
	o.chevron = o.text:CreateTexture(nil, "OVERLAY")
	o.chevron:SetSize(18, 18)
	if not FX.SetAtlasOr(o.chevron, "NPE_ArrowDown", nil) then
		o.chevron:SetTexture("Interface\\Buttons\\UI-MicroStream-Yellow")
	end
	o.chevron.bounce = bounce(o.chevron, 0, 5, 0.5)
	o.chevron:Hide()
	o.underline = o.text:CreateTexture(nil, "OVERLAY")
	o.underline:SetTexture(FX.WHITE)
	o.underline:SetHeight(2)
	o.underline.pulse = FX.Pulse(o.underline, 1, 0.45, 0.8)
	o.underline:Hide()

	-- Elite / rare dragon and raid icon.
	o.elite = o.text:CreateTexture(nil, "OVERLAY")
	o.elite:SetSize(20, 20)
	o.elite:Hide()
	o.raid = o.text:CreateTexture(nil, "OVERLAY")
	o.raid:SetSize(16, 16)
	o.raid:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
	o.raid:Hide()

	-- Cast bar.
	local c = CreateFrame("Frame", nil, o)
	o.cast = c
	c.bar = CreateFrame("StatusBar", nil, c)
	c.bar:SetAllPoints()
	c.bar:SetMinMaxValues(0, 1)
	c.bar:SetValue(1)
	c.bg = c.bar:CreateTexture(nil, "BACKGROUND")
	c.bg:SetAllPoints()
	c.bg:SetColorTexture(0, 0, 0, 0.8)
	c.ring = makeRing(c.bar, "OVERLAY", 5)
	c.ring:SetColor(0, 0, 0, 1)
	c.spark = c.bar:CreateTexture(nil, "OVERLAY", nil, 2)
	c.spark:SetTexture(FX.SPARK)
	c.spark:SetBlendMode("ADD")
	c.shine = FX.Shine(c.bar)
	-- Important spells: a pulsing glow (its frame takes the yes / no alpha,
	-- the texture inside does the pulsing).
	c.imp = CreateFrame("Frame", nil, c)
	c.imp:SetAllPoints()
	c.imp.tex = c.imp:CreateTexture(nil, "BACKGROUND")
	c.imp.tex:SetTexture(FX.WHITE)
	c.imp.tex:SetPoint("TOPLEFT", -4, 4)
	c.imp.tex:SetPoint("BOTTOMRIGHT", 4, -4)
	c.imp.tex:SetBlendMode("ADD")
	c.imp.tex:SetVertexColor(1, 0.3, 0.15)
	c.imp.pulse = FX.Pulse(c.imp.tex, 0.9, 0.25, 0.4)
	c.imp:SetAlpha(0)
	c.icon = c:CreateTexture(nil, "ARTWORK")
	c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	c.text = c.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	c.text:SetJustifyH("LEFT")
	c.text:SetWordWrap(false)
	c.time = c.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	c.time:SetPoint("RIGHT", -3, 0)
	c.time:SetJustifyH("RIGHT")
	c.target = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	c.target:SetPoint("TOP", c, "BOTTOM", 0, -1)
	c.onYou = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	c.onYou:SetPoint("TOP", c, "BOTTOM", 0, -1)
	c.onYou:SetText("|cffff4030>> YOU <<|r")
	c.onYou:SetAlpha(0)
	c.shield = c:CreateTexture(nil, "OVERLAY")
	c.shield:SetTexture("Interface\\CastingBar\\UI-CastingBar-Small-Shield")
	c.shield:SetAlpha(0)
	c.kick = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	c.kick:SetText("|cff66ddffKICK|r")
	c.kick.pulse = FX.Pulse(c.kick, 1, 0.3, 0.3)
	c.notInt, c.iconShown = false, true
	c:Hide()

	-- Debuffs you applied: a Blizzard custom aura container, which the game
	-- fills itself (icons, stacks and timers, in combat too).
	o.container = Plates.MakeContainer(o) or false
	-- Fallback icons (used if the container is unavailable, and in test mode).
	o.auras = {}
	for i = 1, 6 do
		o.auras[i] = smallIcon(o, 16)
		o.auras[i]:Hide()
	end

	-- Polymorph countdown above everything.
	o.sheep = smallIcon(o, 18)
	o.sheep.tex:SetTexture(ME.SpellIcon("Polymorph"))
	o.sheep.time = o.sheep:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	o.sheep.time:SetPoint("LEFT", o.sheep, "RIGHT", 3, 0)
	o.sheep:Hide()
	Plates.Restyle(o)
	return o
end

---------------------------------------------------------------------------
-- Layout: applies the style and the size / texture / font settings
---------------------------------------------------------------------------
local function setLevels(o, base)
	o.base = base
	o:SetFrameLevel(base)
	o.trail:SetFrameLevel(base + 1)
	o.health:SetFrameLevel(base + 2)
	o.clip:SetFrameLevel(base + 3)
	o.text:SetFrameLevel(base + 5)
	o.cast:SetFrameLevel(base + 6)
	o.cast.bar:SetFrameLevel(base + 6)
	o.cast.imp:SetFrameLevel(base + 5)
	if o.container then o.container:SetFrameLevel(base + 7) end
	for _, a in ipairs(o.auras) do a:SetFrameLevel(base + 7) end
	o.sheep:SetFrameLevel(base + 7)
end

-- Places a text at one of the named spots; returns false for "none".
local function anchorText(o, fs, pos)
	fs:ClearAllPoints()
	if not pos or pos == "none" or pos == "prefix" then return false end
	local row, side = pos:match("^(%l+)(%u%l+)$")
	if row == "outside" then
		if side == "Left" then
			fs:SetPoint("RIGHT", o.health, "LEFT", -4, 0)
			fs:SetJustifyH("RIGHT")
		else
			fs:SetPoint("LEFT", o.health, "RIGHT", 4, 0)
			fs:SetJustifyH("LEFT")
		end
		return true
	end
	local frame = (row == "above" and o.aboveRow) or (row == "below" and o.belowRow) or o.health
	local inset = row == "inside" and 3 or 0
	if side == "Left" then
		fs:SetPoint("LEFT", frame, "LEFT", inset, 0)
		fs:SetJustifyH("LEFT")
	elseif side == "Right" then
		fs:SetPoint("RIGHT", frame, "RIGHT", -inset, 0)
		fs:SetJustifyH("RIGHT")
	else
		fs:SetPoint("CENTER", frame, "CENTER", 0, 0)
		fs:SetJustifyH("CENTER")
	end
	return true
end

local function rowOf(pos) return pos and pos:match("^(%l+)") or "none" end

function Plates.Restyle(o)
	local d = db()
	local st = Plates.Style()
	o.st = st
	local w, h = d.width or st.w, d.height or st.h
	o:SetSize(w, h)
	o.health:ClearAllPoints()
	o.health:SetAllPoints(o)
	o.trail:ClearAllPoints()
	o.trail:SetAllPoints(o)
	o.bg:ClearAllPoints()
	o.bg:SetAllPoints(o)
	o.bg:SetColorTexture(st.bg[1], st.bg[2], st.bg[3], st.bg[4])

	-- Fill.
	local texEntry = Plates.TEXTURES[d.texture or st.tex] or Plates.TEXTURES[1]
	setBarTexture(o.health, texEntry)
	setBarTexture(o.trail, texEntry)
	setBarTexture(o.cast.bar, texEntry)
	o.fill = o.health:GetStatusBarTexture()
	o.trail:SetStatusBarColor(1, 0.92, 0.75, 0.55)
	o.stripes:ClearAllPoints()
	o.stripes:SetPoint("TOPLEFT", o.health, "TOPLEFT")
	o.stripes:SetPoint("BOTTOMRIGHT", o.fill, "BOTTOMRIGHT")
	o.stripes:SetShown(texEntry.stripes and true or false)
	o.fadeTex:SetShown(st.fade > 0)
	o.fadeTex:SetGradient("VERTICAL", CreateColor(0, 0, 0, st.fade), CreateColor(0, 0, 0, 0))
	o.gloss:SetHeight(math.max(1, h * 0.5))
	o.gloss:SetShown(st.gloss > 0)
	o.gloss:SetGradient("VERTICAL", CreateColor(1, 1, 1, 0), CreateColor(1, 1, 1, st.gloss))
	o.sheen:SetHeight(math.max(1, h * 0.45))
	o.sheen:SetShown(st.sheen)
	o.spark:ClearAllPoints()
	o.spark:SetPoint("CENTER", o.fill, "RIGHT", 0, 0)
	o.spark:SetSize(10, h * 2.2)
	o.spark:SetShown(d.spark and st.spark)
	o.absorb:ClearAllPoints()
	o.absorb:SetPoint("TOPLEFT", o.fill, "TOPRIGHT", 0, 0)
	o.absorb:SetPoint("BOTTOMLEFT", o.fill, "BOTTOMRIGHT", 0, 0)
	o.absorb:SetWidth(w)

	-- Border.
	local b = st.border
	o.ring:SetColor(0, 0, 0, 1)
	o.ring2:SetColor(0, 0, 0, 1)
	o.ring:Place(b == "thick" and 2 or 1, b == "thick" and 2 or 1)
	o.ring2:Place(2, 1)
	o.ringBase = (b == "none" or b == "shadow") and 0 or (b == "soft" and 0.6 or 1)
	o.ring2:SetShown(b == "double" or b == "bevel")
	if b == "double" then o.ring:SetColor(0.8, 0.62, 0.25, 1) end
	if b == "bevel" then o.ring:SetBevel({ 0.6, 0.6, 0.65 }, { 0, 0, 0 }) end
	o.ring:SetShown(o.ringBase > 0)
	local shadow = b == "shadow" or b == "soft"
	o.shadow:ClearAllPoints(); o.shadow:SetPoint("TOPLEFT", o, -2, 2); o.shadow:SetPoint("BOTTOMRIGHT", o, 2, -3)
	o.shadow2:ClearAllPoints(); o.shadow2:SetPoint("TOPLEFT", o, -4, 4); o.shadow2:SetPoint("BOTTOMRIGHT", o, 4, -5)
	o.shadow:SetShown(shadow)
	o.shadow2:SetShown(shadow)
	o.neon:ClearAllPoints(); o.neon:SetPoint("TOPLEFT", o, -3, 3); o.neon:SetPoint("BOTTOMRIGHT", o, 3, -3)
	o.neon:SetShown(b == "neon")

	-- Fonts.
	local fontIndex = (d.font and d.font > 1) and d.font or FONT_KEY[st.font] or 2
	local fs = st.size * (d.fontScale or 1)
	setFont(o.name, fontIndex, fs, st.outline)
	setFont(o.level, fontIndex, fs * 0.9, st.outline)
	setFont(o.pct, fontIndex, math.max(7, fs * 0.9), st.outline ~= "" and st.outline or "OUTLINE")
	setFont(o.state, fontIndex, math.max(8, fs * 0.95), "OUTLINE")
	setFont(o.range, fontIndex, math.max(8, fs * 0.95), "OUTLINE")
	setFont(o.cast.text, fontIndex, math.max(7, fs * 0.85), "OUTLINE")
	setFont(o.cast.time, fontIndex, math.max(7, fs * 0.85), "OUTLINE")
	setFont(o.cast.target, fontIndex, math.max(7, fs * 0.85), "OUTLINE")

	-- Text rows above and below the bar.
	local rowH = math.floor(fs + 3)
	o.aboveRow:ClearAllPoints()
	o.aboveRow:SetPoint("BOTTOMLEFT", o, "TOPLEFT", 0, st.straddle and -math.floor(rowH / 2) or 2)
	o.aboveRow:SetPoint("BOTTOMRIGHT", o, "TOPRIGHT", 0, st.straddle and -math.floor(rowH / 2) or 2)
	o.aboveRow:SetHeight(rowH)
	o.belowRow:ClearAllPoints()
	o.belowRow:SetPoint("TOPLEFT", o, "BOTTOMLEFT", 0, -2)
	o.belowRow:SetPoint("TOPRIGHT", o, "BOTTOMRIGHT", 0, -2)
	o.belowRow:SetHeight(rowH)
	local namePos = st.name
	local levelPos = st.level
	local hpPos = (d.healthText ~= false) and st.hp or "none"
	o.nameShown = anchorText(o, o.name, namePos)
	o.levelSeparate = anchorText(o, o.level, levelPos)
	o.level:SetShown(o.levelSeparate)
	o.pct:SetShown(anchorText(o, o.pct, hpPos))
	-- Name width: the bar, less room for a text sharing its row. A name
	-- alone on the row above or below may run past the bar's ends, like the
	-- game's own names, so long ones ("Syndicate Shadow Mage") show whole.
	local nameRow = rowOf(namePos)
	local shared = (rowOf(hpPos) == nameRow) or (o.levelSeparate and rowOf(levelPos) == nameRow)
	local nameW = math.max(30, w - (shared and 40 or 0) - (nameRow == "inside" and 6 or 0))
	if not shared and (nameRow == "above" or nameRow == "below") then nameW = w + 90 end
	o.name:SetWidth(nameW)
	local uses = function(row) return rowOf(namePos) == row or (o.levelSeparate and rowOf(levelPos) == row) or rowOf(hpPos) == row end
	o.top = uses("above") and o.aboveRow or o.health
	o.bottom = uses("below") and o.belowRow or o.health
	-- Right side: elite dragon, then the mage states.
	o.right = o.health
	if rowOf(hpPos) == "outside" and hpPos == "outsideRight" then o.right = o.pct end
	if o.levelSeparate and levelPos == "outsideRight" then o.right = o.level end
	o.elite:ClearAllPoints()
	o.elite:SetPoint("LEFT", o.right, "RIGHT", o.right == o.health and -4 or 0, 1)
	local iconSize = math.max(10, math.floor(fs + 3))
	o.rangeIcon:ClearAllPoints()
	o.rangeIcon:SetSize(iconSize, iconSize)
	o.rangeIcon:SetPoint("LEFT", o.right, "RIGHT", 18, 0)
	o.range:ClearAllPoints()
	o.range:SetPoint("LEFT", o.rangeIcon, "RIGHT", 2, 0)
	o.state:ClearAllPoints()
	o.state:SetPoint("LEFT", o.range, "RIGHT", 6, 0)

	-- Cast bar.
	local c = o.cast
	local ch = math.max(3, d.castHeight or st.castH)
	c:ClearAllPoints()
	if st.cast == "overlay" then
		c:SetAllPoints(o.health)
		ch = h
	else
		local gap = (st.cast == "attached" and o.bottom == o.health) and ((b == "thick") and 2 or (b == "none" and 0 or 1)) or 3
		c:SetPoint("TOPLEFT", o.bottom, "BOTTOMLEFT", 0, -gap)
		c:SetPoint("TOPRIGHT", o.bottom, "BOTTOMRIGHT", 0, -gap)
		c:SetHeight(ch)
	end
	c.ring:Place(b == "thick" and 2 or 1, b == "thick" and 2 or 1)
	c.ring:SetShown(b ~= "none" and b ~= "shadow")
	c.spark:SetSize(10, ch * 2.2)
	c.spark:ClearAllPoints()
	c.spark:SetPoint("CENTER", c.bar:GetStatusBarTexture(), "RIGHT", 0, 0)
	c.icon:ClearAllPoints()
	local icon = st.icon
	if icon == "big" or icon == "bigRight" then
		local size = (st.cast == "overlay") and h or (h + ch + 2)
		c.icon:SetSize(size, size)
		if icon == "big" then c.icon:SetPoint("TOPRIGHT", o.health, "TOPLEFT", -3, 0)
		else c.icon:SetPoint("TOPLEFT", o.health, "TOPRIGHT", 3, 0) end
	elseif icon == "right" then
		c.icon:SetSize(ch + 3, ch + 3)
		c.icon:SetPoint("LEFT", c, "RIGHT", 2, 0)
	else
		c.icon:SetSize(math.max(ch, 10) + 2, math.max(ch, 10) + 2)
		c.icon:SetPoint("RIGHT", c, "LEFT", -2, 0)
	end
	c.iconShown = icon ~= "none"
	c.shield:ClearAllPoints()
	c.shield:SetSize(20, 20)
	c.shield:SetPoint("CENTER", c.iconShown and c.icon or c, c.iconShown and "CENTER" or "LEFT", 0, 0)
	c.text:ClearAllPoints()
	c.text:SetPoint("LEFT", 3, 0)
	c.text:SetPoint("RIGHT", c.time, "LEFT", -2, 0)
	c.kick:ClearAllPoints()
	local kickAnchor = (icon == "right" or icon == "bigRight") and c.icon or c
	c.kick:SetPoint("LEFT", kickAnchor, "RIGHT", 4, 0)

	-- Debuffs and the sheep above the top row.
	local aura = d.auraSize or st.aura
	if o.container then
		o.container:ClearAllPoints()
		o.container:SetScale(aura / 18)
		o.container:SetPoint("BOTTOMLEFT", o.top, "TOPLEFT", 0, 3 * 18 / aura)
	end
	for i, a in ipairs(o.auras) do
		a:SetSize(aura - 2, aura - 2)
		a:ClearAllPoints()
		a:SetPoint("BOTTOMLEFT", o.top, "TOPLEFT", (i - 1) * (aura + 1), 4)
	end
	o.sheep:ClearAllPoints()
	o.sheep:SetPoint("BOTTOM", o.top, "TOP", 0, aura + 10)
	o.chevron:ClearAllPoints()
	o.chevron:SetPoint("BOTTOM", o.top, "TOP", 0, aura + 6)

	-- Markers.
	o.glow:ClearAllPoints(); o.glow:SetPoint("TOPLEFT", o, -5, 5); o.glow:SetPoint("BOTTOMRIGHT", o, 5, -5)
	o.burst:SetSize(w * 1.3, math.max(40, h * 5))
	for i, a in ipairs(o.arrows) do
		a:ClearAllPoints()
		if i == 1 then a:SetPoint("RIGHT", o, "LEFT", -4, 0) else a:SetPoint("LEFT", o, "RIGHT", 4, 0) end
	end
	for i, a in ipairs(o.brackets) do
		a:ClearAllPoints()
		if i == 1 then a:SetPoint("RIGHT", o, "LEFT", -2, 0) else a:SetPoint("LEFT", o, "RIGHT", 2, 0) end
	end
	setLevels(o, o.base)
end

---------------------------------------------------------------------------
-- Painting: shared by real plates and the sample plates
---------------------------------------------------------------------------
local THREAT = { [1] = { 1, 0.85, 0.2 }, [2] = { 1, 0.5, 0.1 }, [3] = { 0.95, 0.15, 0.1 } }

local function short(v)
	if AbbreviateNumbers then
		-- In combat s is a hidden (secret) string: testing it would error,
		-- so only the pcall's own result is checked.
		local ok, s = pcall(AbbreviateNumbers, v)
		if ok and (ME.issecret(s) or s ~= nil) then return s end
	end
	return v
end

local function setHealthText(o, cur, max, pct, missing)
	local mode = db().healthMode or 3
	if mode == 1 then o.pct:SetFormattedText("%d%%", pct)
	elseif mode == 2 then o.pct:SetFormattedText("%s", short(cur))
	elseif mode == 4 then o.pct:SetFormattedText("%s / %s", short(cur), short(max))
	elseif mode == 5 then o.pct:SetFormattedText("-%s", short(missing))
	elseif mode == 6 then o.pct:SetFormattedText("%d%%  %s", pct, short(cur))
	else o.pct:SetFormattedText("%s  %d%%", short(cur), pct) end
end

-- Base colour from reaction / threat / tapped, as plain numbers.
local function baseColor(L)
	local d = db()
	if L.tapped then return 0.5, 0.5, 0.5, "tapped" end
	if d.threat and L.combat and L.threat and THREAT[L.threat] then
		local c = THREAT[L.threat]
		return c[1], c[2], c[3], "threat"
	end
	local c = L.neutral and d.neutralColor or d.hostileColor
	return c[1], c[2], c[3], nil
end

-- Bar colour by the colour mode. L.unit (real plates) or L.health (samples)
-- feeds the gradient.
-- Named functions for pcall: an inline function() is a new closure per call.
local function curveBarColor(o, unit)
	o.health:SetStatusBarColor(UnitHealthPercent(unit, true, gradientCurve):GetRGB())
end
local function curveNameColor(o, unit)
	o.name:SetTextColor(UnitHealthPercent(unit, true, gradientCurve):GetRGB())
end

local function paintColor(o, L)
	local d = db()
	local st = o.st or Plates.Style()
	local r, g, b, why = baseColor(L)
	local mode = d.colorMode or 1
	o.bg:SetColorTexture(st.bg[1], st.bg[2], st.bg[3], st.bg[4])
	if mode == 4 and why ~= "tapped" then
		-- Dark: grey fill, the missing part shows the reaction / threat colour.
		o.health:SetStatusBarColor(0.17, 0.17, 0.19)
		o.bg:SetColorTexture(r * 0.85, g * 0.85, b * 0.85, 0.95)
	elseif mode == 2 and not why then
		if L.unit then
			if not (gradientCurve and pcall(curveBarColor, o, L.unit)) then
				o.health:SetStatusBarColor(r, g, b)
			end
		else
			o.health:SetStatusBarColor(gradientRGB(L.health or 1))
		end
	elseif mode == 3 and not why then
		local t = FX.Theme()
		o.health:SetStatusBarColor(t.r, t.g, t.b)
	else
		o.health:SetStatusBarColor(r, g, b)
	end
	-- Name colour.
	local nc = st.nameColor
	if nc == "gold" then o.name:SetTextColor(1, 0.82, 0)
	elseif nc == "grey" then o.name:SetTextColor(0.75, 0.75, 0.75)
	elseif nc == "reaction" then o.name:SetTextColor(r, g, b)
	elseif nc == "spec" then local t = FX.Theme(); o.name:SetTextColor(t.r, t.g, t.b)
	elseif nc == "health" then
		if L.unit then
			if not (gradientCurve and pcall(curveNameColor, o, L.unit)) then o.name:SetTextColor(1, 1, 1) end
		else
			o.name:SetTextColor(gradientRGB(L.health or 1))
		end
	else o.name:SetTextColor(1, 1, 1) end
end

local function wantGlow(m) return m == 1 or m == 3 end
local function wantArrows(m) return m == 2 or m == 3 end

-- Everything that depends on target / threat / focus / mouseover.
-- L = { target, threat, combat, focus, mouse, tapped, neutral, unit or health, faded }
local function paintLook(o, L)
	local d = db()
	local t = FX.Theme()
	paintColor(o, L)
	local onYou = L.threat ~= nil and L.threat >= 2
	if o.st.sheen then
		-- CreateColor makes two tables, so only when the colour changes.
		local a = L.target and 0.35 or 0.18
		if o.sheenR ~= t.r or o.sheenG ~= t.g or o.sheenB ~= t.b or o.sheenA ~= a or o.sheenSt ~= o.st then
			o.sheenR, o.sheenG, o.sheenB, o.sheenA, o.sheenSt = t.r, t.g, t.b, a, o.st
			o.sheen:SetGradient("VERTICAL", CreateColor(t.r, t.g, t.b, 0), CreateColor(t.r, t.g, t.b, a))
		end
	end
	o.neon:SetVertexColor(t.r, t.g, t.b, L.target and 0.55 or 0.3)
	-- Ring colour: aggro red, target in spec colour, focus purple, else style.
	local b = o.st.border
	if onYou and d.threat then
		o.ring:SetColor(1, 0.15, 0.1, 1); o.ring:SetShown(true)
	elseif L.target and d.targetBorder then
		o.ring:SetColor(t.r, t.g, t.b, 1); o.ring:SetShown(true)
	elseif L.focus and d.focus then
		o.ring:SetColor(0.78, 0.42, 1, 1); o.ring:SetShown(true)
	elseif b == "double" then
		o.ring:SetColor(0.8, 0.62, 0.25, 1); o.ring:SetShown(true)
	elseif b == "bevel" then
		o.ring:SetBevel({ 0.6, 0.6, 0.65 }, { 0, 0, 0 }); o.ring:SetShown(true)
	elseif b == "neon" then
		o.ring:SetColor(t.r, t.g, t.b, 1); o.ring:SetShown(true)
	else
		o.ring:SetColor(0, 0, 0, o.ringBase or 1); o.ring:SetShown((o.ringBase or 1) > 0)
	end
	-- Target marker.
	local m = d.marker or 1
	local isT = L.target and true or false
	o.glow:SetShown(isT and wantGlow(m))
	if isT and wantGlow(m) then
		o.glow:SetVertexColor(t.r, t.g, t.b)
		if not o.glow.pulse:IsPlaying() then o.glow.pulse:Play() end
	else
		o.glow.pulse:Stop()
	end
	for _, a in ipairs(o.arrows) do
		local on = isT and wantArrows(m)
		a:SetShown(on)
		a:SetTextColor(t.r, t.g, t.b)
		if on then if not a.bounce:IsPlaying() then a.bounce:Play() end else a.bounce:Stop() end
	end
	for _, a in ipairs(o.brackets) do
		a:SetShown(isT and m == 7)
		a:SetTextColor(t.r, t.g, t.b)
	end
	o.chevron:SetShown(isT and m == 5)
	if isT and m == 5 then if not o.chevron.bounce:IsPlaying() then o.chevron.bounce:Play() end else o.chevron.bounce:Stop() end
	o.underline:SetShown(isT and m == 6)
	if isT and m == 6 then
		local under = (o.st.cast ~= "overlay" and o.cast:IsShown()) and o.cast or o.bottom
		o.underline:ClearAllPoints()
		o.underline:SetPoint("TOPLEFT", under, "BOTTOMLEFT", 0, -3)
		o.underline:SetPoint("TOPRIGHT", under, "BOTTOMRIGHT", 0, -3)
	end
	o.underline:SetVertexColor(t.r, t.g, t.b)
	if isT and m == 6 then if not o.underline.pulse:IsPlaying() then o.underline.pulse:Play() end else o.underline.pulse:Stop() end
	o.burst:SetShown(isT and m == 8)
	o.burst:SetVertexColor(t.r, t.g, t.b, 0.55)
	if isT and m == 8 then if not o.burst.spin:IsPlaying() then o.burst.spin:Play() end else o.burst.spin:Stop() end
	-- Raid icon steps aside for the left arrow / bracket.
	o.raid:ClearAllPoints()
	local leftBusy = isT and (wantArrows(m) or m == 7)
	o.raid:SetPoint("RIGHT", o, "LEFT", leftBusy and -20 or -4, 0)
	o.hover:SetShown(d.mouseover ~= false and L.mouse and not isT)
	-- Others fade while you have a target.
	local fade = d.fade and L.faded and not isT and not onYou
	o:SetAlpha(fade and (d.fadeAlpha or 0.6) or 1)
	local scale = d.scale or 1
	if isT and d.targetBigger then scale = scale * 1.12 end
	o:SetScale(scale)
	setLevels(o, o.plateBase + (isT and 20 or 0))
	o.isTarget = isT
end

-- Cast colours: gold when Counterspell is ready (or not known), orange
-- while it recovers, green for channels; grey when it cannot be interrupted.
local function castColor(channel)
	if channel then return 0.35, 0.85, 0.4 end
	if ME.Known("Counterspell") and not ME.Ready("Counterspell") then return 0.9, 0.5, 0.2 end
	return 1, 0.75, 0.15
end

-- Shown only when the cast can be interrupted. The flag may be hidden from
-- addons, so it goes straight to the alpha (never read back or compared).
local function kickAlpha(o, a)
	local ni = o.cast.notInt
	if ME.issecret(ni) then
		if pcall(o.cast.kick.SetAlphaFromBoolean, o.cast.kick, ni, 0, a) then return end
		o.cast.kick:SetAlpha(a)
	else
		o.cast.kick:SetAlpha(ni and 0 or a)
	end
end

-- KICK when Counterspell is ready, "CS 12" while it recovers.
function Plates.UpdateKick(o)
	if not ME.Known("Counterspell") then o.cast.kick:SetText("") return end
	if ME.Ready("Counterspell") then
		o.cast.kick:SetText("|cff66ddffKICK|r")
		kickAlpha(o, 1)
		if not o.cast.kick.pulse:IsPlaying() then o.cast.kick.pulse:Play() end
	else
		local left = ME.RememberedLeft("CSCooldown")
		o.cast.kick:SetText(left > 0 and ("|cff888888CS %d|r"):format(math.ceil(left)) or "|cff888888CS|r")
		o.cast.kick.pulse:Stop()
		kickAlpha(o, 0.8)
	end
end

-- Interruptible or not: colour, shield. notInt may be hidden from addons.
-- Colour objects for the hidden-flag path, made once per colour (this
-- runs several times a second for every casting plate).
local castGrey
local function hiddenInterruptible(c, ni, r, g, b)
	castGrey = castGrey or CreateColor(0.55, 0.55, 0.55, 1)
	if not c.colObj or c.colR ~= r or c.colG ~= g or c.colB ~= b then
		c.colObj, c.colR, c.colG, c.colB = CreateColor(r, g, b, 1), r, g, b
	end
	local col = C_CurveUtil.EvaluateColorFromBoolean(ni, castGrey, c.colObj)
	c.bar:SetStatusBarColor(col:GetRGBA())
	c.shield:SetAlphaFromBoolean(ni, 1, 0)
end

local function paintInterruptible(o, channel)
	local c = o.cast
	local r, g, b = castColor(channel)
	local ni = c.notInt
	local ok = false
	if ME.issecret(ni) and C_CurveUtil and C_CurveUtil.EvaluateColorFromBoolean then
		ok = pcall(hiddenInterruptible, c, ni, r, g, b)
	end
	if not ok then
		local blocked = ME.Bool(ni)
		if blocked then c.bar:SetStatusBarColor(0.55, 0.55, 0.55) else c.bar:SetStatusBarColor(r, g, b) end
		c.shield:SetAlpha(blocked and 1 or 0)
	end
end

local function showCastParts(o, own)
	local c = o.cast
	local d = db()
	c.bar:SetShown(own)
	c.icon:SetShown(own and c.iconShown)
	c.shield:SetShown(own)
	c.spark:SetShown(own)
	c.time:SetShown(own and d.castTimer ~= false)
	c.imp:SetShown(own and d.importantCast ~= false)
	if own and d.importantCast ~= false then c.imp.pulse:Play() else c.imp.pulse:Stop() end
end

-- Range band: "20-25" in orange / yellow / green / red, with the icon of the
-- shortest-range spell you can cast at that distance. lo nil hides it.
local function paintRange(o, lo, hi, key, exact, estimate)
	if lo == nil then
		if o.rLo ~= false then
			o.rLo = false
			o.range:SetText("")
			o.rangeIcon:SetAlpha(0)
		end
		o.rangeKey = false
		return
	end
	-- Text and colour only when what they show changed.
	local ex = exact and math.floor(exact + 0.5) or nil
	local es = (not exact and estimate) and math.floor(estimate + 0.5) or nil
	local gen = ME.Range.gen
	if o.rLo ~= lo or o.rHi ~= hi or o.rEx ~= ex or o.rEs ~= es or o.rGen ~= gen then
		o.rLo, o.rHi, o.rEx, o.rEs, o.rGen = lo, hi, ex, es, gen
		local text, r, g, b = ME.Range:Format(lo, hi, exact, estimate)
		o.range:SetText(text)
		o.range:SetTextColor(r, g, b)
	end
	if key ~= o.rangeKey then
		o.rangeKey = key or false
		if key then o.rangeIcon:SetTexture(ME.SpellIcon(key)) end
	end
	o.rangeIcon:SetAlpha(key and 1 or 0)
end

---------------------------------------------------------------------------
-- Live updates
---------------------------------------------------------------------------
-- The trail waits a moment, then drains, so the chunk just lost shows.
local function trailTo(o, v)
	o.trailValue = v
	if o.trailSnap then
		o.trailSnap = false
		o.trail:SetValue(v)
		return
	end
	if o.trailPending then return end
	o.trailPending = true
	ME.After(0.45, function()
		o.trailPending = false
		if type(o.trailValue) ~= "boolean" then pcall(barValue, o.trail, o.trailValue, true) end
	end)
end

-- The pieces of setHealth / setAbsorb that may error, as named functions:
-- an inline function() would be new closures on every health event.
local function healthBar(o, unit, d)
	local v = UnitHealthPercent(unit, true, zeroToOne)
	barValue(o.health, v, d.smooth)
	if d.trail then trailTo(o, v) else o.trail:SetValue(0) end
end
local function healthText(o, unit, d)
	local missing = 0
	if d.healthMode == 5 and G("UnitHealthMissing") then missing = UnitHealthMissing(unit) end
	setHealthText(o, UnitHealth(unit), UnitHealthMax(unit), UnitHealthPercent(unit, true, toHundred), missing)
end
local function healthPct(o, unit)
	o.pct:SetFormattedText("%d%%", UnitHealthPercent(unit, true, toHundred))
end
local function finishAlpha(o, unit)
	o.finish:SetAlpha(UnitHealthPercent(unit, true, finishCurve))
end

local function setHealth(o, unit)
	if not (UnitHealthPercent and zeroToOne) then return end
	local d = db()
	pcall(healthBar, o, unit, d)
	if o.pct:IsShown() and not pcall(healthText, o, unit, d) then
		pcall(healthPct, o, unit)
	end
	if finishCurve and d.finish then
		pcall(finishAlpha, o, unit)
	else
		o.finish:SetAlpha(0)
	end
	-- Colours that follow health.
	if (d.colorMode == 2 or o.st.nameColor == "health") and o.look then paintColor(o, o.look) end
end

local healCalc
local function absorbBar(o, unit)
	if not healCalc then
		healCalc = CreateUnitHealPredictionCalculator()
		local mode = enum("UnitDamageAbsorbClampMode", "MaximumHealth", nil)
		if mode ~= nil then healCalc:SetDamageAbsorbClampMode(mode) end
	end
	UnitGetDetailedHealPrediction(unit, "player", healCalc)
	local amount = healCalc:GetDamageAbsorbs()
	o.absorb:SetMinMaxValues(0, UnitHealthMax(unit))
	o.absorb:SetValue(amount)
end

local function setAbsorb(o, unit)
	if not db().absorbs or not (G("CreateUnitHealPredictionCalculator") and G("UnitGetDetailedHealPrediction")) then
		o.absorb:Hide()
		return
	end
	local ok = pcall(absorbBar, o, unit)
	o.absorb:SetShown(ok)
end

local function setRaid(o, unit)
	if not db().raidIcon or not G("GetRaidTargetIndex") then o.raid:Hide() return end
	local ok = pcall(function()
		local i = GetRaidTargetIndex(unit)
		if type(i) == "nil" then o.raid:Hide() return end
		G("SetRaidTargetIconTexture")(o.raid, i)
		o.raid:Show()
	end)
	if not ok then o.raid:Hide() end
end

local function setRange(o, unit)
	local d = db()
	if not d.range or (d.rangeTargetOnly and not o.isTarget) then paintRange(o, nil) return end
	local exact = ME.Range:Exact(unit)
	local lo, hi = ME.Range:Get(unit)
	if not lo and exact then lo, hi = 0, nil end
	local estimate
	if lo and not exact and (d.rangeMode or 1) == 1 then
		o.rangeState = o.rangeState or {}
		estimate = ME.Range:Estimate(o.rangeState, lo, hi, GetTime(), unit)
	end
	paintRange(o, lo, hi, lo and ME.Range:Ability(hi or (exact and math.ceil(exact))), exact, estimate)
end

local function readLook(o, unit)
	local L = o.look or {}
	o.look = L
	L.unit = unit
	L.target = ME.Bool(UnitIsUnit(unit, "target"))
	L.threat = ME.Plain(ME.Try(UnitThreatSituation, "player", unit))
	L.combat = ME.Bool(UnitAffectingCombat(unit))
	L.focus = ME.Bool(ME.Try(UnitIsUnit, unit, "focus"))
	L.mouse = ME.Bool(UnitIsUnit(unit, "mouseover"))
	L.tapped = ME.Bool(UnitIsTapDenied(unit))
	L.neutral = ME.Plain(ME.Try(UnitReaction, unit, "player")) == 4
	L.faded = S.hasTarget
	return L
end

local function setLook(o, unit)
	paintLook(o, readLook(o, unit))
end

local function casterTag(isCaster)
	if not (isCaster and db().casterMark ~= false) then return "" end
	return "|TInterface\\Buttons\\WHITE8x8:6:6:0:0:8:8:0:8:0:8:90:150:255|t "
end

local function levelString(level, class)
	local tag = ({ elite = "+", rareelite = " R+", rare = " R", worldboss = " Boss" })[class] or ""
	local lvl = (level and level > 0) and tostring(level) or "??"
	local c
	if level and level > 0 then
		c = ME.Try(G("GetCreatureDifficultyColor") or G("GetQuestDifficultyColor") or function() end, level)
	end
	local hex = (type(c) == "table" and c.r) and ("%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255) or "ffffff"
	return ("|cff%s%s%s|r"):format(hex, lvl, tag)
end

local function setEliteIcon(o, class)
	if class == "elite" or class == "worldboss" or class == "rareelite" or class == "rare" then
		local atlas = (class == "rare" or class == "rareelite") and "nameplates-icon-elite-silver" or "nameplates-icon-elite-gold"
		o.elite:SetShown(FX.SetAtlasOr(o.elite, atlas, nil))
	else
		o.elite:Hide()
	end
end

local function setName(o, unit)
	local level = ME.Plain(UnitLevel(unit))
	local class = ME.Plain(UnitClassification(unit), "normal")
	local lv = levelString(level, class)
	setEliteIcon(o, class)
	local caster = ME.Plain(ME.Try(UnitPowerType, unit)) == 0
	local prefix = casterTag(caster) .. ((o.st.level == "prefix") and (lv .. " ") or "")
	o.level:SetText(lv)
	-- The name may be hidden from addons: it is handed to the text as is.
	local ok = pcall(function() o.name:SetFormattedText("%s%s", prefix, UnitName(unit)) end)
	if not ok then o.name:SetText(prefix) end
	o.name:SetShown(o.nameShown and db().names)
end

local function setAuras(o, unit)
	local n = 0
	if o.container then
		-- The game keeps the container up to date by itself.
		for i = 1, #o.auras do o.auras[i]:Hide() end
		return
	end
	if db().debuffs and C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
		for i = 1, #o.auras do
			local aura = ME.Try(C_UnitAuras.GetAuraDataByIndex, unit, i, "HARMFUL|PLAYER")
			if type(aura) ~= "table" then break end
			n = n + 1
			local a = o.auras[n]
			pcall(a.tex.SetTexture, a.tex, aura.icon)
			local stacks = ME.Plain(aura.applications)
			a.count:SetText((stacks and stacks > 1) and stacks or "")
			local dur, exp = ME.Plain(aura.duration), ME.Plain(aura.expirationTime)
			if dur and exp and dur > 0 then pcall(a.cd.SetCooldown, a.cd, exp - dur, dur) else pcall(a.cd.Clear, a.cd) end
			a:Show()
		end
	end
	for i = n + 1, #o.auras do o.auras[i]:Hide() end
end

-- Own cast bar with real progress (StatusBar:SetTimerDuration, which takes
-- the cast's duration object). If the client refuses it, the game's own
-- cast bar is shown through the hidden plate instead.
Plates.timerOK = nil   -- nil: untried, true: works, false: refused
Plates.timerFails = 0

local function useGameCast()
	local d = db()
	return d.useGameCast or Plates.timerOK == false or not G("UnitCastingDuration")
end

local function castTarget(o, unit)
	local c = o.cast
	c.target:SetText("")
	c.onYou:SetAlpha(0)
	if not db().castTarget then return end
	pcall(function()
		if G("PlayerIsSpellTarget") then c.onYou:SetAlphaFromBoolean(PlayerIsSpellTarget(unit), 1, 0) end
	end)
	pcall(function()
		if not (G("UnitShouldDisplaySpellTargetName") and UnitShouldDisplaySpellTargetName(unit)) then return end
		c.target:SetText(UnitSpellTargetName(unit))
		if G("PlayerIsSpellTarget") then c.target:SetAlphaFromBoolean(PlayerIsSpellTarget(unit), 0, 1) end
		local CC = G("C_ClassColor")
		local cls = G("UnitSpellTargetClass") and UnitSpellTargetClass(unit)
		local col = (type(cls) == "string" and not ME.issecret(cls) and CC) and CC.GetClassColor(cls) or nil
		if col then c.target:SetTextColor(col:GetRGB()) else c.target:SetTextColor(1, 1, 1) end
	end)
end

local function castStart(o, unit, channel)
	if not db().castbar then return end
	local c = o.cast
	o.castToken = o.castToken + 1
	o.flashUntil = false
	local game = useGameCast() and db().replace and gameCastBar(o.plate)
	local name, texture, notInt, spellID
	if channel then
		local r = { (UnitChannelInfo or function() end)(unit) }
		name, texture, notInt, spellID = r[1], r[3], r[7], r[8]
	else
		local r = { UnitCastingInfo(unit) }
		name, texture, notInt, spellID = r[1], r[3], r[8], r[9]
	end
	-- Hidden values may not be tested, only their type; type() is allowed.
	if type(notInt) == "nil" then notInt = false end
	if type(name) == "nil" then name = "" end
	o.channel = channel
	c.notInt = notInt
	pcall(c.text.SetText, c.text, name)
	pcall(c.icon.SetTexture, c.icon, texture)
	showCastParts(o, not game)
	c.kick:ClearAllPoints()
	if game then
		c.kick:SetPoint("LEFT", game, "RIGHT", 6, 0)
	else
		c.kick:SetPoint("LEFT", (o.st.icon == "right" or o.st.icon == "bigRight") and c.icon or c, "RIGHT", 4, 0)
	end
	-- Progress.
	o.castDur = false
	local timed = false
	if not game then
		local fn = G(channel and "UnitChannelDuration" or "UnitCastingDuration")
		local ok, dur = false, nil
		if fn then ok, dur = pcall(fn, unit) end
		if ok and dur then
			local dir = channel and enum("StatusBarTimerDirection", "RemainingTime", 1) or enum("StatusBarTimerDirection", "ElapsedTime", 0)
			local ok2, err = pcall(c.bar.SetTimerDuration, c.bar, dur, enum("StatusBarInterpolation", "Immediate", 0), dir)
			if ok2 then
				timed = true
				o.castDur = dur
				Plates.timerOK = true
				Plates.timerFails = 0
			else
				-- Three refusals in a row: the game's own bar takes over.
				Plates.timerFails = Plates.timerFails + 1
				Plates.timerError = tostring(err)
				if Plates.timerFails >= 3 then
					Plates.timerOK = false
					ME.After(0, function() Plates:RefreshAll() end)
				end
			end
		end
	end
	if not timed then
		c.bar:SetMinMaxValues(0, 1)
		c.bar:SetValue(1)
		c.time:SetText("")
	end
	paintInterruptible(o, channel)
	-- Important spells glow.
	c.imp:SetAlpha(0)
	if db().importantCast ~= false and C_Spell and C_Spell.IsSpellImportant then
		local ok, imp = pcall(C_Spell.IsSpellImportant, spellID)
		if ok and type(imp) ~= "nil" then
			if not pcall(c.imp.SetAlphaFromBoolean, c.imp, imp, 1, 0) then c.imp:SetAlpha(ME.Bool(imp) and 1 or 0) end
		end
	end
	castTarget(o, unit)
	Plates.UpdateKick(o)
	c:Show()
	if not game then c.shine.Play() end
	o.casting = true
end

-- how: nil (finished or stopped) or "interrupted" (red flash).
local function castStop(o, how)
	local c = o.cast
	o.casting = false
	o.castDur = false
	c.kick.pulse:Stop()
	c.imp.pulse:Stop()
	if how == "interrupted" and c:IsShown() and c.bar:IsShown() then
		o.flashUntil = GetTime() + 0.6
		c.bar:SetMinMaxValues(0, 1)
		c.bar:SetValue(1)
		c.bar:SetStatusBarColor(0.9, 0.12, 0.1)
		c.text:SetText("Interrupted")
		c.time:SetText("")
		c.kick:SetText("")
		c.imp:SetAlpha(0)
		c.shield:SetAlpha(0)
		c.target:SetText("")
		c.onYou:SetAlpha(0)
		local token = o.castToken
		ME.After(0.6, function()
			if o.castToken == token and not o.casting then c:Hide() end
		end)
		return
	end
	if o.flashUntil and GetTime() < o.flashUntil then return end
	c:Hide()
end

-- Cast timer text, a few times a second for plates that are casting; the
-- target's distance at the same rate.
local function castTimeText(o, dur)
	o.cast.time:SetText(dur:FormatRemainingDuration(castFormatter))
end
local function castTimeNumber(o, dur)
	o.cast.time:SetFormattedText("%.1f", dur:GetRemainingDuration())
end

local function castTimers()
	for unit, o in pairs(overlays) do
		if o.isTarget then setRange(o, unit) end
	end
	if db().castTimer == false then return end
	for _, o in pairs(overlays) do
		local dur = o.casting and o.castDur
		if dur then
			if not (castFormatter and pcall(castTimeText, o, dur)) then
				if not pcall(castTimeNumber, o, dur) then
					o.cast.time:SetText("")
				end
			end
		end
	end
end

-- States the addon tracks itself (not readable from the game in combat).
local parts = {} -- reused by setStates
local function setStates(o, unit)
	for i = #parts, 1, -1 do parts[i] = nil end
	if o.isTarget then
		if ME.Proc("Frozen") then parts[#parts + 1] = "|cff7fd4ffFROZEN|r" end
		local wc = ME.WintersChill()
		if wc > 0 and ME.TalentRank(11180, 0) > 0 then parts[#parts + 1] = ("|cff9fe0ffChill %d|r"):format(wc) end
		local sc = ME.ScorchStacks()
		if sc > 0 and ME.TalentRank(11095, 0) > 0 then parts[#parts + 1] = ("|cffff9a40Vuln %d|r"):format(sc) end
		if ME.Proc("FingersOfFrost") then
			local n = ME.FingersEstimate()
			parts[#parts + 1] = n > 0 and ("|cff9fe0ffFingers %d|r"):format(n) or "|cff9fe0ffFingers|r"
		end
	end
	-- Counterspell lockout on the enemy you interrupted.
	if S.lockUnit == unit and GetTime() < (S.lockUntil or 0) then
		-- Improved Counterspell also silences: 2 s per rank (4 s at 2/2).
		local silence = ME.TalentRank(11255, 0) * 2
		local since = GetTime() - (S.lockUntil - 10)
		if silence > 0 and since < silence then
			parts[#parts + 1] = ("|cffd59cffSILENCED %d|r"):format(math.ceil(silence - since))
		else
			parts[#parts + 1] = ("|cff66ddffLOCKED %d|r"):format(math.ceil(S.lockUntil - GetTime()))
		end
	end
	if o.casting then
		Plates.UpdateKick(o)
		if not (useGameCast() and gameCastBar(o.plate)) then paintInterruptible(o, o.channel) end
	end
	o.frost:SetShown(o.isTarget and ME.Proc("Frozen"))
	if o.frost:IsShown() then o.frost:SetAlpha(0.35) end
	local text = #parts == 0 and "" or (#parts == 1 and parts[1]) or table.concat(parts, " ")
	if o.stateText ~= text then
		o.stateText = text
		o.state:SetText(text)
	end
	-- Polymorph countdown on the sheep.
	local left = ME.SheepRemaining()
	if left > 0 and S.sheepUnit == unit then
		local secs = math.ceil(left)
		if o.sheepSecs ~= secs then
			o.sheepSecs = secs
			o.sheep.time:SetText(("|cffe28cff%d|r"):format(secs))
		end
		o.sheep:Show()
	else
		o.sheepSecs = nil
		o.sheep:Hide()
	end
end

-- Blizzard's own plate is kept invisible underneath ours. Its code sets the
-- alpha again on updates, so a hook puts it back to 0 straight away. Its
-- aura icons stay clickable even at alpha 0, so their frame is moved to a
-- hidden parent while ours is shown.
-- The game lends these frames to plates from a shared pool, and takes one
-- back before an add-on hears that its plate is gone. So the frame we hid is
-- kept on the overlay (o.uf) and always shown again: the next plate to get it
-- may be a friend's, which has no overlay of ours.
local hiddenUF = setmetatable({}, { __mode = "k" })
local hooked = setmetatable({}, { __mode = "k" })
local movedAuras = setmetatable({}, { __mode = "k" })
local auraHider
local function setHidden(uf, hide)
	hiddenUF[uf] = hide or nil
	if hide and not hooked[uf] then
		hooked[uf] = true
		hooksecurefunc(uf, "SetAlpha", function(self, a)
			if hiddenUF[self] and not ME.issecret(a) and a ~= 0 then self:SetAlpha(0) end
		end)
		uf:HookScript("OnShow", function(self) if hiddenUF[self] then self:SetAlpha(0) end end)
	end
	pcall(uf.SetAlpha, uf, hide and 0 or 1)
	local af = rawget(uf, "AurasFrame")
	if type(af) == "table" and af.SetParent then
		if hide and not movedAuras[uf] then
			auraHider = auraHider or CreateFrame("Frame")
			auraHider:Hide()
			local ok, parent = pcall(af.GetParent, af)
			if ok and parent and pcall(af.SetParent, af, auraHider) then movedAuras[uf] = parent end
		elseif not hide and movedAuras[uf] then
			pcall(af.SetParent, af, movedAuras[uf])
			movedAuras[uf] = nil
		end
	end
	-- The game's cast bar is let through the hidden plate when ours cannot
	-- show progress (or that option is on).
	local container = rawget(uf, "CastBarsContainer")
	if type(container) == "table" and container.SetIgnoreParentAlpha then
		pcall(container.SetIgnoreParentAlpha, container, (hide and db().castbar and useGameCast()) and true or false)
	end
end
local function hideDefault(o, hide)
	local uf = hide and o.plate and rawget(o.plate, "UnitFrame") or nil
	if type(uf) ~= "table" or not uf.SetAlpha then uf = nil end
	if o.uf and o.uf ~= uf then setHidden(o.uf, false) end
	o.uf = uf or false
	if uf then setHidden(uf, true) end
end

-- The game's cast bar of a plate, or nil.
gameCastBar = function(plate)
	local uf = plate and rawget(plate, "UnitFrame")
	local container = type(uf) == "table" and rawget(uf, "CastBarsContainer")
	local bar = type(container) == "table" and rawget(container, "castBar")
	return type(bar) == "table" and bar or nil
end

---------------------------------------------------------------------------
-- Plate lifecycle
---------------------------------------------------------------------------
local function wanted(unit)
	if not db().enabled or ME.hiddenAll then return false end
	if ME.Bool(ME.Try(UnitIsGameObject, unit)) then return false end
	return ME.Bool(UnitCanAttack("player", unit)) and not ME.Bool(UnitIsDead(unit))
end

local function release(unit)
	local o = overlays[unit]
	if not o then return end
	overlays[unit] = nil
	if ME.QuestMarks then ME.QuestMarks:Hide(o) end
	hideDefault(o, false)
	if o.plate then byPlate[o.plate] = nil end
	o.flashUntil = false
	castStop(o)
	if o.container then pcall(o.container.SetUnit, o.container, "none") end
	o:Hide()
	o:SetParent(nil)
	o:ClearAllPoints()
	o.plate, o.unit, o.look = false, false, false
	o.trailValue = false
	o.rangeState = false
	-- Forget what was last painted, so the next unit paints in full.
	o.stateText, o.sheepSecs, o.rLo, o.sheenSt = nil, nil, nil, nil
	pool[#pool + 1] = o
end

-- Fills a freshly attached overlay for unit.
local function paint(o, unit)
	setName(o, unit)
	setLook(o, unit)
	o.trailSnap = true
	setHealth(o, unit)
	setAbsorb(o, unit)
	setRaid(o, unit)
	setAuras(o, unit)
	setStates(o, unit)
	setRange(o, unit)
	if ME.QuestMarks then ME.QuestMarks:Paint(o, unit) end
	-- "Is it casting?" without testing a hidden value: hidden counts as yes.
	local function has(v) return ME.issecret(v) or v ~= nil end
	if has(UnitCastingInfo(unit)) then castStart(o, unit, false)
	elseif has((UnitChannelInfo or function() end)(unit)) then castStart(o, unit, true)
	else o.cast:Hide(); o.casting = false end
end

local function attach(unit)
	release(unit)
	if not wanted(unit) then return end
	local plate = C_NamePlate and ME.Try(C_NamePlate.GetNamePlateForUnit, unit)
	if not plate then return end -- locked away from addons: the default plate stays
	local o = table.remove(pool) or create()
	o:SetParent(plate)
	o:ClearAllPoints()
	o:SetPoint("CENTER", plate, "CENTER", 0, 0)
	o.plateBase = (plate:GetFrameLevel() or 1) + 10
	setLevels(o, o.plateBase)
	o.plate, o.unit = plate, unit
	overlays[unit] = o
	if o.container then
		pcall(o.container.SetUnit, o.container, unit)
		o.container:SetShown(db().debuffs)
	end
	byPlate[plate] = o
	if db().replace then hideDefault(o, true) end
	-- The default bars are hidden by now: whatever goes wrong while painting,
	-- the overlay is still shown (an error is logged, not an invisible plate).
	ME.Call("plate paint", paint, o, unit)
	o:Show()
end

-- Calls fn(overlay, unit) for every enemy plate shown now.
function Plates:Each(fn)
	for unit, o in pairs(overlays) do pcall(fn, o, unit) end
end

function Plates:RefreshAll()
	for unit in pairs(overlays) do release(unit) end
	if not db().enabled then return end
	for i = 1, 40 do
		local unit = "nameplate" .. i
		if ME.Bool(UnitExists(unit)) then attach(unit) end
	end
end

function Plates:ApplySettings()
	self:ApplyStyleDefaults()
	buildCurves()
	for _, o in ipairs(pool) do Plates.Restyle(o) end
	for _, o in pairs(overlays) do Plates.Restyle(o) end
	if self.testing then self:Test(true) end
	self:RefreshAll()
end

-- Plate stacking is a game setting: one switch each for enemies and friends
-- (older clients: nameplateMotion, 1 stacks, 0 overlaps).
local STACK = "nameplateStackingTypes"
local function stackBit()
	local t = (G("Enum") or {}).NamePlateStackType
	return type(t) == "table" and tonumber(t.Enemy) or 1
end
function Plates.Stacking()
	local CV = G("C_CVar")
	if not CV then return false end
	local v = ME.Plain((ME.Try(CV.GetCVarBitfield, STACK, stackBit())))
	if v == nil then return ME.Try(CV.GetCVar, "nameplateMotion") == "1" end
	return v == true
end

function Plates.SetStacking(on)
	if InCombatLockdown() then
		print("|cff69ccf0Mage Everything|r: plate stacking can be changed out of combat.")
		return
	end
	local CV = G("C_CVar")
	if not CV then return end
	if ME.Try(CV.GetCVarBitfield, STACK, stackBit()) ~= nil then
		pcall(CV.SetCVarBitfield, STACK, stackBit(), on and true or false)
	else pcall(CV.SetCVar, "nameplateMotion", on and "1" or "0") end
end

function Plates:OnLogin()
	local d = db()
	-- Keep the sizes chosen before styles carried their own defaults.
	if d.appliedStyle == nil then d.appliedStyle = d.style or 1 end
	buildCurves()
	ME:On("NAME_PLATE_UNIT_ADDED", function(unit) attach(unit) end)
	ME:On("NAME_PLATE_UNIT_REMOVED", function(unit) release(unit) end)
	local function health(unit) local o = overlays[unit]; if o then setHealth(o, unit); setAbsorb(o, unit) end end
	ME:On("UNIT_HEALTH", health)
	ME:On("UNIT_MAXHEALTH", health)
	ME:On("UNIT_ABSORB_AMOUNT_CHANGED", health)
	ME:On("UNIT_AURA", function(unit) local o = overlays[unit]; if o then setAuras(o, unit) end end)
	ME:On("UNIT_NAME_UPDATE", function(unit) local o = overlays[unit]; if o then setName(o, unit) end end)
	ME:On("UNIT_FLAGS", function(unit)
		local o = overlays[unit]
		if o and not wanted(unit) then release(unit) elseif not o and unit and unit:find("^nameplate") then attach(unit) end
	end)
	ME:On("RAID_TARGET_UPDATE", function() for unit, o in pairs(overlays) do setRaid(o, unit) end end)
	local function cast(channel) return function(unit) local o = overlays[unit]; if o then castStart(o, unit, channel) end end end
	ME:On("UNIT_SPELLCAST_START", cast(false))
	ME:On("UNIT_SPELLCAST_DELAYED", cast(false))
	ME:On("UNIT_SPELLCAST_CHANNEL_START", cast(true))
	ME:On("UNIT_SPELLCAST_CHANNEL_UPDATE", cast(true))
	local function recast(unit) local o = overlays[unit]; if o and o.casting then castStart(o, unit, o.channel) end end
	ME:On("UNIT_SPELLCAST_INTERRUPTIBLE", recast)
	ME:On("UNIT_SPELLCAST_NOT_INTERRUPTIBLE", recast)
	local function stop(unit) local o = overlays[unit]; if o then castStop(o) end end
	for _, e in ipairs({ "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_CHANNEL_STOP" }) do
		ME:On(e, stop)
	end
	ME:On("UNIT_SPELLCAST_INTERRUPTED", function(unit) local o = overlays[unit]; if o then castStop(o, "interrupted") end end)
	-- A channel reports "succeeded" as it begins, so only casts end here.
	ME:On("UNIT_SPELLCAST_SUCCEEDED", function(unit) local o = overlays[unit]; if o and not o.channel then castStop(o) end end)
	local function looks()
		for unit, o in pairs(overlays) do setLook(o, unit); setStates(o, unit) end
	end
	ME:On("PLAYER_TARGET_CHANGED", looks)
	ME:On("PLAYER_FOCUS_CHANGED", looks)
	ME:On("UPDATE_MOUSEOVER_UNIT", looks)
	-- Threat events come in bursts, one or more for each mob in a fight: only
	-- that mob's plate is painted, and your own (a mob turned on you) once.
	local all
	local function threat(unit)
		local o = unit and overlays[unit]
		if o then setLook(o, unit) setStates(o, unit) return end
		if unit ~= "player" or all then return end
		all = true
		ME.After(0, function() all = nil looks() end)
	end
	ME:On("UNIT_THREAT_SITUATION_UPDATE", threat)
	ME:On("UNIT_THREAT_LIST_UPDATE", threat)
	-- Tracked states, threat and the default plate staying hidden.
	ME.NewTicker(0.2, function()
		for unit, o in pairs(overlays) do
			if ME.Bool(UnitIsDead(unit)) then
				release(unit)
			else
				setLook(o, unit)
				setStates(o, unit)
				setRange(o, unit)
				if db().replace and o.plate then hideDefault(o, true) end
			end
		end
	end)
	ME.NewTicker(0.1, castTimers)
	-- Demo mode ending leaves the plate editor's samples alone while it is open.
	ME:Listen("DEMO", function(on)
		if not on and ME.PlateEditor and ME.PlateEditor:IsOpen() then return end
		Plates:Test(on)
	end)
	-- Build a few plates up front, so none have to be made mid-fight.
	for _ = 1, 8 do pool[#pool + 1] = create() end
	ME.After(1, function() Plates:RefreshAll() end)
end

-- For /mage diag and the session log.
function Plates:Describe()
	local st = Plates.Style()
	local timer = Plates.timerOK == true and "working" or (Plates.timerOK == false and ("refused, using the game's bar (" .. tostring(Plates.timerError) .. ")") or "not tried yet")
	return ("style %s, cast progress %s"):format(st[1], timer)
end

---------------------------------------------------------------------------
-- Test mode: sample plates on screen, to see the setup without a fight.
-- /mage plates toggles it with the editor; it also shows during /mage demo.
---------------------------------------------------------------------------
local SAMPLES = {
	{ name = "Defias Pathstalker", level = 24, elite = true, health = 0.62, trail = 0.74, target = true, threat = 1,
		cast = { "Frostbolt", "Interface\\Icons\\Spell_Frost_FrostBolt02", false, important = true, onYou = true },
		states = "|cff7fd4ffFROZEN|r |cff9fe0ffChill 3|r", raid = 8, range = { 25, 30, "Frostbolt" },
		debuffs = { { "Interface\\Icons\\Spell_Frost_FrostBolt02", 7, 9 }, { "Interface\\Icons\\Spell_Frost_FrostNova", 5, 8 },
			{ "Interface\\Icons\\Spell_Frost_ChillingBlast", 12, 15, 3 } } },
	{ name = "Defias Thug", level = 23, health = 0.38, threat = 3, absorb = 0.2, range = { 0, 5, "FrostNova" },
		cast = { "Shield Bash", "Interface\\Icons\\Ability_Warrior_ShieldBash", true, target = "Garrick" },
		debuffs = { { "Interface\\Icons\\Spell_Frost_Glacier", 4, 8 } } },
	{ name = "Defias Conjurer", level = 25, health = 1, caster = true, sheep = 23, threat = 0, focus = true, raid = 3,
		range = { 45 }, quest = { "kill", "3/10" },
		states = "|cff66ddffLOCKED 6|r" },
	{ name = "Riverpaw Mongrel", level = 22, health = 0.12, trail = 0.3, threat = 2, finish = true, neutral = true,
		range = { 10, 20, "FireBlast" },
		cast = { "Mend Pet", "Interface\\Icons\\Ability_Hunter_MendPet", false, channel = true } },
}

local function fillSample(o, s, i)
	local d = db()
	o.health:SetValue(s.health)
	o.trail:SetValue(d.trail and (s.trail or s.health) or 0)
	local max = s.maxHealth or 1840
	setHealthText(o, math.floor(max * s.health), max, s.health * 100, math.floor(max * (1 - s.health)))
	local lv = levelString(s.level, s.elite and "elite" or "normal")
	o.level:SetText(lv)
	o.name:SetText(casterTag(s.caster) .. ((o.st.level == "prefix") and (lv .. " ") or "") .. s.name)
	o.name:SetShown(o.nameShown and d.names)
	setEliteIcon(o, s.elite and "elite" or "normal")
	paintLook(o, { target = s.target, threat = s.threat, combat = true, focus = s.focus, neutral = s.neutral,
		health = s.health, faded = true })
	o:SetAlpha(1) -- samples never fade, so each style stays readable
	o.finish:SetAlpha(s.finish and d.finish and 0.45 or 0)
	o.frost:SetShown(s.states and s.states:find("FROZEN") and true or false)
	o.frost:SetAlpha(0.35)
	o.stateText = s.states or ""
	o.state:SetText(o.stateText)
	if ME.QuestMarks then
		if s.quest and ME.QuestMarks:Active() then
			ME.QuestMarks:PaintSample(o, s.quest[1], s.quest[2])
		else
			ME.QuestMarks:Hide(o)
		end
	end
	if d.range and s.range and not (d.rangeTargetOnly and not s.target) then
		local key = s.range[3]
		if key and not ME.Known(key) then key = nil end
		local est = (d.rangeMode or 1) == 1 and s.range[2] and (s.range[1] + s.range[2]) / 2 or nil
		paintRange(o, s.range[1], s.range[2], key, nil, est)
		if not key and s.range[3] then -- sample icon even before the spell is learned
			o.rangeIcon:SetTexture(ME.SpellIcon(s.range[3]) or "Interface\\Icons\\INV_Misc_QuestionMark")
			o.rangeIcon:SetAlpha(1)
			o.rangeKey = false
		end
	else
		paintRange(o, nil)
	end
	o.absorb:SetMinMaxValues(0, 1)
	o.absorb:SetValue(s.absorb or 0)
	o.absorb:SetShown(d.absorbs and s.absorb and true or false)
	if d.raidIcon and s.raid then
		if G("SetRaidTargetIconTexture") then SetRaidTargetIconTexture(o.raid, s.raid) end
		o.raid:Show()
	else
		o.raid:Hide()
	end
	local c = o.cast
	if s.cast and d.castbar then
		c.text:SetText(s.cast[1])
		c.icon:SetTexture(s.cast[2])
		c.notInt = s.cast[3]
		o.channel = s.cast.channel
		showCastParts(o, true)
		paintInterruptible(o, s.cast.channel)
		c.kick:SetText(s.cast[3] and "" or "|cff66ddffKICK|r")
		c.kick:SetAlpha(1)
		c.kick.pulse:Play()
		c.imp:SetAlpha((s.cast.important and d.importantCast ~= false) and 1 or 0)
		c.onYou:SetAlpha((d.castTarget and s.cast.onYou) and 1 or 0)
		c.target:SetText((d.castTarget and s.cast.target) or "")
		c.target:SetAlpha(1)
		c.target:SetTextColor(0.96, 0.55, 0.73)
		c:Show()
		-- Sample progress, so the preview shows a cast filling up.
		c.bar.demoStart = GetTime() - i * 0.4
		c.bar.demoChannel = s.cast.channel
		c.bar:SetScript("OnUpdate", function(bar)
			local p = ((GetTime() - bar.demoStart) % 2.5) / 2.5
			bar:SetValue(bar.demoChannel and (1 - p) or p)
			if c.time:IsShown() then c.time:SetFormattedText("%.1f", 2.5 * (1 - p)) end
		end)
	else
		c:Hide()
	end
	if o.container then o.container:Hide() end
	for k, a in ipairs(o.auras) do
		local db_ = d.debuffs and s.debuffs and s.debuffs[k]
		if db_ then
			a.tex:SetTexture(db_[1])
			pcall(a.cd.SetCooldown, a.cd, GetTime() - (db_[3] - db_[2]), db_[3])
			a.count:SetText(db_[4] or "")
			a:Show()
		else
			a:Hide()
		end
	end
	if s.sheep then
		o.sheepSecs = s.sheep
		o.sheep.time:SetText(("|cffe28cff%d|r"):format(s.sheep))
		o.sheep:Show()
	else
		o.sheep:Hide()
	end
end

-- anchorTo: the editor panel (samples sit in a row above it), or nil.
function Plates:Test(on, anchorTo)
	if on == nil then on = not self.testing end
	self.testing = on
	if anchorTo then self.testAnchorTo = anchorTo end
	if not on then
		self.testAnchorTo = nil
		for _, o in ipairs(self.demoPlates or {}) do
			o.cast.bar:SetScript("OnUpdate", nil)
			o.cast.bar:SetValue(1)
			o:Hide()
		end
		if self.demoAnchor then self.demoAnchor:Hide() end
		return
	end
	if not self.demoPlates then
		self.demoPlates = {}
		self.demoAnchor = CreateFrame("Frame", "MageEverythingPlateTest", UIParent)
		self.demoAnchor:SetSize(900, 150)
		self.demoAnchor:SetClampedToScreen(true)
		ME:MakeMovable(self.demoAnchor, "platetest2", "Nameplate test", "TOP", 0, -60)
		for i = 1, #SAMPLES do
			local o = create()
			o:SetParent(self.demoAnchor)
			o.plateBase = 10
			setLevels(o, 10)
			self.demoPlates[i] = o
		end
	end
	if self.testAnchorTo then
		self.demoAnchor:ClearAllPoints()
		self.demoAnchor:SetPoint("BOTTOM", self.testAnchorTo, "TOP", 0, 6)
	end
	for i, o in ipairs(self.demoPlates) do
		Plates.Restyle(o)
		o:ClearAllPoints()
		o:SetPoint("CENTER", self.demoAnchor, "CENTER", (i - 2.5) * 225, 0)
		fillSample(o, SAMPLES[i], i)
		o:Show()
	end
	self.demoAnchor:Show()
end
