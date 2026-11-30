-- MageEverything: custom enemy nameplates for a mage.
--
-- Drawn on top of the game's enemy nameplates (which are hidden underneath
-- while this is on), and parented to them so they follow, scale and fade
-- with each mob. Each plate shows:
--   * health bar and percentage, name, level, elite / rare marker,
--   * a red border while the mob is attacking you, a glow on your target,
--   * a gold edge when the mob is in wand-finish range,
--   * the spell it is casting, with KICK when Counterspell can interrupt it,
--   * your debuffs on it (icons and stacks; timers out of combat),
--   * mage states the addon tracks: Polymorph countdown on the sheep, FROZEN
--     after Frost Nova, Winter's Chill and Fire Vulnerability stacks,
--   * a blue mark on enemies that use mana (casters: Counterspell, Dampen).
-- In combat the game hides exact health, auras and cast timers from addons;
-- those values are handed straight to the bars and text, which is allowed.
-- Enemy cast timers cannot be shown at all, so the cast bar shows what is
-- being cast and whether you can interrupt it, not how far along it is.
-- Nameplates the game locks away from addons (some instances) stay default.
local _, ME = ...
local Plates = ME:NewModule("Plates")
local FX = ME.FX
local S = ME.state

local W, H = 128, 11
local overlays = {}                    -- unit token -> overlay
local byPlate = setmetatable({}, { __mode = "k" }) -- plate frame -> overlay (our table, not Blizzard's)
local pool = {}
local gameCastBar -- set below, next to hideDefault
local zeroToOne, toHundred, finishCurve

local function db() return ME.db.plates end

local function curve(points, step)
	if not (C_CurveUtil and C_CurveUtil.CreateCurve) then return nil end
	local c = C_CurveUtil.CreateCurve()
	if c.SetType and Enum.LuaCurveType then c:SetType(step and Enum.LuaCurveType.Step or Enum.LuaCurveType.Linear) end
	for _, p in ipairs(points) do c:AddPoint(p[1], p[2]) end
	return c
end

local function buildCurves()
	zeroToOne = (CurveConstants and CurveConstants.ZeroToOne) or curve({ { 0, 0 }, { 1, 1 } })
	toHundred = (CurveConstants and CurveConstants.ScaleTo100) or curve({ { 0, 0 }, { 1, 100 } })
	local at = ME.db.hud.wandFinishAt or 0.2
	-- Its output is the edge's alpha (0.45 below the threshold, 0 above): no
	-- arithmetic on the hidden health value is needed or allowed.
	finishCurve = curve({ { 0, 0.45 }, { at, 0 }, { 1, 0 } }, true)
end

---------------------------------------------------------------------------
-- Construction
---------------------------------------------------------------------------
-- Each aura button the container creates gets an icon, a timer swipe with
-- numbers, and a stack count. The game drives them; this only builds them.
local function initAuraButton(button)
	button:SetSize(18, 18)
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
			sortMethod = AuraContainerSortMethod and AuraContainerSortMethod.Expiration or 0,
			sortDirection = AuraContainerSortDirection and AuraContainerSortDirection.Normal or 0,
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

local function create()
	local o = CreateFrame("Frame")
	o:SetSize(W, H)

	-- Target glow behind everything.
	o.glow = o:CreateTexture(nil, "BACKGROUND", nil, -2)
	o.glow:SetTexture(FX.WHITE)
	o.glow:SetPoint("TOPLEFT", -5, 5)
	o.glow:SetPoint("BOTTOMRIGHT", 5, -5)
	o.glow:SetBlendMode("ADD")
	o.glow.pulse = FX.Pulse(o.glow, 0.5, 0.15, 0.9)

	o.health = CreateFrame("StatusBar", nil, o)
	o.health:SetAllPoints()
	o.health:SetStatusBarTexture("Interface\\RaidFrame\\Raid-Bar-Hp-Fill")
	o.health:SetMinMaxValues(0, 1)
	local bg = o.health:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.08, 0.02, 0.02, 0.85)
	o.border = FX.Border(o.health, 1, 0, 0, 0, 1)
	o.sheen = o.health:CreateTexture(nil, "ARTWORK", nil, 1)
	o.sheen:SetTexture(FX.WHITE)
	o.sheen:SetPoint("TOPLEFT")
	o.sheen:SetPoint("TOPRIGHT")
	o.sheen:SetHeight(H * 0.45)
	o.sheen:SetGradient("VERTICAL", CreateColor(1, 1, 1, 0), CreateColor(1, 1, 1, 0.18))

	o.pct = o.health:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	o.pct:SetPoint("RIGHT", -3, 0)
	o.pct:SetScale(0.9)

	-- Wand-finish edge (alpha from a health curve).
	o.finish = o.health:CreateTexture(nil, "OVERLAY")
	o.finish:SetTexture(FX.WHITE)
	o.finish:SetPoint("TOPLEFT", -2, 2)
	o.finish:SetPoint("BOTTOMRIGHT", 2, -2)
	o.finish:SetBlendMode("ADD")
	o.finish:SetVertexColor(1, 0.8, 0.2)
	o.finish:SetAlpha(0)

	-- Target arrows either side (bounce in and out).
	o.arrows = {}
	for i, side in ipairs({ "LEFT", "RIGHT" }) do
		local a = o:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
		a:SetText(side == "LEFT" and ">" or "<")
		a:SetPoint(side == "LEFT" and "RIGHT" or "LEFT", o, side, side == "LEFT" and -4 or 4, 0)
		local ag = a:CreateAnimationGroup()
		ag:SetLooping("BOUNCE")
		local tr = ag:CreateAnimation("Translation")
		tr:SetOffset(side == "LEFT" and 4 or -4, 0)
		tr:SetDuration(0.45)
		tr:SetSmoothing("IN_OUT")
		a.bounce = ag
		a:Hide()
		o.arrows[i] = a
	end

	-- Mouseover highlight.
	o.hover = o.health:CreateTexture(nil, "OVERLAY", nil, 3)
	o.hover:SetTexture(FX.WHITE)
	o.hover:SetAllPoints()
	o.hover:SetBlendMode("ADD")
	o.hover:SetVertexColor(1, 1, 1, 0.18)
	o.hover:Hide()

	-- Elite / rare dragon.
	o.elite = o:CreateTexture(nil, "OVERLAY")
	o.elite:SetSize(20, 20)
	o.elite:SetPoint("LEFT", o, "RIGHT", -4, 1)
	o.elite:Hide()

	-- Frozen overlay.
	o.frost = o.health:CreateTexture(nil, "OVERLAY", nil, 2)
	o.frost:SetTexture(FX.WHITE)
	o.frost:SetAllPoints()
	o.frost:SetBlendMode("ADD")
	o.frost:SetVertexColor(0.4, 0.8, 1)
	o.frost:Hide()

	o.name = o:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	o.name:SetPoint("BOTTOMLEFT", o, "TOPLEFT", 10, 2)
	o.name:SetPoint("RIGHT", o, "RIGHT", -2, 0)
	o.name:SetJustifyH("LEFT")
	o.name:SetWordWrap(false)
	o.name:SetShadowOffset(1, -1)

	o.caster = o:CreateTexture(nil, "OVERLAY")
	o.caster:SetTexture(FX.WHITE)
	o.caster:SetSize(6, 6)
	o.caster:SetPoint("BOTTOMLEFT", o, "TOPLEFT", 2, 5)
	o.caster:SetVertexColor(0.35, 0.6, 1)
	o.caster:SetRotation(math.rad(45))

	-- Cast bar (no timer: the game hides enemy cast progress).
	o.cast = CreateFrame("Frame", nil, o)
	o.cast:SetSize(W, 9)
	o.cast:SetPoint("TOP", o, "BOTTOM", 0, -3)
	o.cast.bar = CreateFrame("StatusBar", nil, o.cast)
	o.cast.bar:SetAllPoints()
	o.cast.bar:SetStatusBarTexture("Interface\\RaidFrame\\Raid-Bar-Hp-Fill")
	o.cast.bar:SetMinMaxValues(0, 1)
	o.cast.bar:SetValue(1)
	local cbg = o.cast.bar:CreateTexture(nil, "BACKGROUND")
	cbg:SetAllPoints()
	cbg:SetColorTexture(0, 0, 0, 0.8)
	FX.Border(o.cast.bar, 1, 0, 0, 0, 1)
	o.cast.shine = FX.Shine(o.cast.bar)
	o.cast.icon = o.cast:CreateTexture(nil, "ARTWORK")
	o.cast.icon:SetSize(12, 12)
	o.cast.icon:SetPoint("RIGHT", o.cast, "LEFT", -2, 0)
	o.cast.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	o.cast.text = o.cast.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	o.cast.text:SetPoint("LEFT", 3, 0)
	o.cast.text:SetPoint("RIGHT", -3, 0)
	o.cast.text:SetJustifyH("LEFT")
	o.cast.text:SetWordWrap(false)
	o.cast.text:SetScale(0.85)
	o.cast.shield = o.cast:CreateTexture(nil, "OVERLAY")
	o.cast.shield:SetTexture("Interface\\CastingBar\\UI-CastingBar-Small-Shield")
	o.cast.shield:SetSize(20, 20)
	o.cast.shield:SetPoint("CENTER", o.cast.icon, "CENTER", 0, 0)
	o.cast.shield:SetAlpha(0)
	o.cast.kick = o.cast:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	o.cast.kick:SetPoint("LEFT", o.cast, "RIGHT", 4, 0)
	o.cast.kick:SetText("|cff66ddffKICK|r")
	o.cast.kick.pulse = FX.Pulse(o.cast.kick, 1, 0.3, 0.3)
	o.cast:Hide()

	-- Debuffs you applied: a Blizzard custom aura container, which the game
	-- fills itself (icons, stacks and timers, in combat too).
	o.container = Plates.MakeContainer(o) or false
	-- Fallback icons (used if the container is unavailable, and in test mode).
	o.auras = {}
	if o.container then
		o.container:SetPoint("BOTTOMLEFT", o.name, "TOPLEFT", -10, 3)
	end
	for i = 1, 5 do
		local a = smallIcon(o, 16)
		a:SetPoint("BOTTOMLEFT", o.name, "TOPLEFT", -10 + (i - 1) * 18, 3)
		a:Hide()
		o.auras[i] = a
	end

	-- Mage states, to the right of the bar.
	o.state = o:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	o.state:SetPoint("LEFT", o, "RIGHT", 16, 0)
	o.state:SetShadowOffset(1, -1)
	o.sheep = smallIcon(o, 18)
	o.sheep:SetPoint("BOTTOM", o.name, "TOP", 0, 22)
	o.sheep.tex:SetTexture(ME.SpellIcon("Polymorph"))
	o.sheep.time = o.sheep:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	o.sheep.time:SetPoint("LEFT", o.sheep, "RIGHT", 3, 0)
	o.sheep:Hide()
	Plates.Restyle(o)
	return o
end

---------------------------------------------------------------------------
-- Styles
---------------------------------------------------------------------------
Plates.TEXTURES = {
	{ "Smooth",  "Interface\\RaidFrame\\Raid-Bar-Hp-Fill" },
	{ "Classic", "Interface\\TargetingFrame\\UI-StatusBar" },
	{ "Flat",    "Interface\\Buttons\\WHITE8x8" },
	{ "Striped", "Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar" },
}
Plates.STYLES = { "Mage (spec-coloured, glowing)", "Clean (flat colours)", "Minimal (thin, no frills)" }
Plates.MARKERS = { "Glow", "Arrows", "Glow and arrows", "None" }

-- Target marker setting: 1 glow, 2 arrows, 3 both, 4 none.
local function wantGlow(marker) return marker == 1 or marker == 3 end
local function wantArrows(marker) return marker == 2 or marker == 3 end

-- Applies size, texture and style settings to one plate.
function Plates.Restyle(o)
	local d = db()
	local style = d.style or 1
	local w, h = d.width or 128, d.height or 11
	if style == 3 then h = math.max(4, math.floor(h * 0.6)) end
	o:SetSize(w, h)
	o.cast:SetSize(w, math.max(6, math.floor(h * 0.8)))
	local tex = (Plates.TEXTURES[d.texture or 1] or Plates.TEXTURES[1])[2]
	o.health:SetStatusBarTexture(tex)
	o.cast.bar:SetStatusBarTexture(tex)
	o.sheen:SetHeight(h * 0.45)
	o.sheen:SetShown(style == 1)
	o.border:SetColor(0, 0, 0, style == 3 and 0 or 1)
	o.pct:SetShown(d.healthText ~= false and style ~= 3)
	local fs = d.fontScale or 1
	o.name:SetScale(fs)
	o.pct:SetScale(0.9 * fs)
	-- Mage style: the health fill gets a gradient towards the spec colour.
	o.styled = style
end

---------------------------------------------------------------------------
-- Updates
---------------------------------------------------------------------------
Plates.HEALTH_MODES = { "Percent", "Value", "Value + %", "Cur / Max" }

-- Health text. Values may be hidden from addons: they go straight to the
-- text, shortened by the game's own AbbreviateNumbers (which accepts them).
local function short(v)
	if AbbreviateNumbers then
		local ok, s = pcall(AbbreviateNumbers, v)
		if ok and s then return s end
	end
	return v
end

local function setHealthText(o, cur, max, pct)
	local mode = db().healthMode or 3
	if mode == 1 then o.pct:SetFormattedText("%d%%", pct)
	elseif mode == 2 then o.pct:SetFormattedText("%s", short(cur))
	elseif mode == 4 then o.pct:SetFormattedText("%s / %s", short(cur), short(max))
	else o.pct:SetFormattedText("%s  %d%%", short(cur), pct) end
end

local function setHealth(o, unit)
	if not (UnitHealthPercent and zeroToOne) then return end
	pcall(function() o.health:SetValue(UnitHealthPercent(unit, true, zeroToOne)) end)
	if not pcall(function()
		setHealthText(o, UnitHealth(unit), UnitHealthMax(unit), UnitHealthPercent(unit, true, toHundred))
	end) then
		pcall(function() o.pct:SetFormattedText("%d%%", UnitHealthPercent(unit, true, toHundred)) end)
	end
	if finishCurve and db().finish then
		pcall(function() o.finish:SetAlpha(UnitHealthPercent(unit, true, finishCurve)) end)
	else
		o.finish:SetAlpha(0)
	end
end

local function setLook(o, unit)
	local isTarget = ME.Bool(UnitIsUnit(unit, "target"))
	local threat = ME.Plain(ME.Try(UnitThreatSituation, "player", unit))
	local onYou = threat ~= nil and threat >= 2
	local t = FX.Theme()
	-- Threat colours (as a damage dealer): 3 it is attacking you, 2 about to,
	-- 1 you are close to pulling it.
	local THREAT = { [1] = { 1, 0.85, 0.2 }, [2] = { 1, 0.5, 0.1 }, [3] = { 0.95, 0.15, 0.1 } }
	if ME.Bool(UnitIsTapDenied(unit)) then
		o.health:SetStatusBarColor(0.5, 0.5, 0.5)
	elseif db().threat and threat and THREAT[threat] and ME.Bool(UnitAffectingCombat(unit)) then
		local c = THREAT[threat]
		o.health:SetStatusBarColor(c[1], c[2], c[3])
	else
		local reaction = ME.Plain(ME.Try(UnitReaction, unit, "player"))
		local c = (reaction == 4) and db().neutralColor or db().hostileColor
		o.health:SetStatusBarColor(c[1], c[2], c[3])
	end
	if o.styled == 1 then
		-- Spec-coloured sheen on top of the threat / reaction colour.
		o.sheen:SetGradient("VERTICAL", CreateColor(t.r, t.g, t.b, 0), CreateColor(t.r, t.g, t.b, isTarget and 0.35 or 0.18))
	end
	local borderAlpha = o.styled == 3 and 0 or 1
	if onYou then
		o.border:SetColor(1, 0.15, 0.1, 1)
	elseif isTarget and db().targetBorder then
		o.border:SetColor(t.r, t.g, t.b, 1)
	else
		o.border:SetColor(0, 0, 0, borderAlpha)
	end
	-- Target marker: glow, arrows or both.
	local marker = db().marker or 1
	local arrows = isTarget and wantArrows(marker)
	for _, a in ipairs(o.arrows) do
		a:SetShown(arrows)
		a:SetTextColor(t.r, t.g, t.b)
		if arrows then if not a.bounce:IsPlaying() then a.bounce:Play() end else a.bounce:Stop() end
	end
	local mouse = ME.Bool(UnitIsUnit(unit, "mouseover"))
	o.hover:SetShown(mouse and not isTarget)
	-- Fade other plates while you have a target.
	local fade = db().fade and S.hasTarget and not isTarget and not onYou
	o:SetAlpha(fade and 0.6 or 1)
	if isTarget and wantGlow(db().marker or 1) then
		o.glow:SetVertexColor(t.r, t.g, t.b)
		o.glow:Show()
		if not o.glow.pulse:IsPlaying() then o.glow.pulse:Play() end
	else
		o.glow.pulse:Stop()
		o.glow:Hide()
	end
	if isTarget then
		o:SetScale((db().scale or 1) * (db().targetBigger and 1.12 or 1))
		o:SetFrameLevel(o.base + 20)
	else
		o:SetScale(db().scale or 1)
		o:SetFrameLevel(o.base)
	end
	o.isTarget = isTarget
end

local function setName(o, unit)
	local level = ME.Plain(UnitLevel(unit))
	local class = ME.Plain(UnitClassification(unit), "normal")
	local tag = ({ elite = "+", rareelite = " R+", rare = " R", worldboss = " Boss" })[class] or ""
	local lvl = (level and level > 0) and tostring(level) or "??"
	local c = level and level > 0 and ME.Try(GetQuestDifficultyColor, level)
	local hex = (c and c.r) and ("%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255) or "ffffff"
	o.levelText = ("|cff%s%s%s|r "):format(hex, lvl, tag)
	if class == "elite" or class == "worldboss" or class == "rareelite" or class == "rare" then
		local atlas = (class == "rare" or class == "rareelite") and "nameplates-icon-elite-silver" or "nameplates-icon-elite-gold"
		o.elite:SetShown(FX.SetAtlasOr(o.elite, atlas, nil))
	else
		o.elite:Hide()
	end
	-- The name may be hidden from addons: it is handed to the text as is.
	local ok = pcall(function() o.name:SetFormattedText("%s%s", o.levelText, UnitName(unit)) end)
	if not ok then o.name:SetText(o.levelText) end
	o.name:SetShown(db().names)
	local pType = ME.Plain(ME.Try(UnitPowerType, unit))
	o.caster:SetShown(pType == 0)
end

local function setAuras(o, unit)
	local n = 0
	if o.container then
		-- The game keeps the container up to date by itself.
		for i = 1, #o.auras do o.auras[i]:Hide() end
		return
	end
	if db().debuffs and C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
		for i = 1, 5 do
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

local function castStart(o, unit, channel)
	if not db().castbar then return end
	local game = db().gameCastbar and db().replace and gameCastBar(o.plate)
	-- With the game's cast bar showing, ours only adds KICK / Counterspell's cooldown.
	o.cast.bar:SetShown(not game)
	o.cast.icon:SetShown(not game)
	o.cast.shield:SetShown(not game)
	o.cast.kick:ClearAllPoints()
	if game then
		o.cast.kick:SetPoint("LEFT", game, "RIGHT", 6, 0)
	else
		o.cast.kick:SetPoint("LEFT", o.cast, "RIGHT", 4, 0)
	end
	local info = { (channel and UnitChannelInfo or UnitCastingInfo)(unit) }
	local name, _, texture, _, _, _, _, notInterruptible = info[1], info[2], info[3], info[4], info[5], info[6], info[7], info[8]
	if channel then notInterruptible = info[7] end
	pcall(o.cast.text.SetText, o.cast.text, name or "")
	pcall(o.cast.icon.SetTexture, o.cast.icon, texture)
	-- Interruptible: yellow bar and KICK (Counterspell ready) or the seconds
	-- until it is; not interruptible: grey bar and a shield.
	o.cast.notInt = notInterruptible
	local kickReady = ME.Known("Counterspell")
	local ok = false
	if C_CurveUtil and C_CurveUtil.EvaluateColorFromBoolean and notInterruptible ~= nil then
		ok = pcall(function()
			local c = C_CurveUtil.EvaluateColorFromBoolean(notInterruptible, CreateColor(0.55, 0.55, 0.55, 1), CreateColor(1, 0.75, 0.15, 1))
			o.cast.bar:SetStatusBarColor(c:GetRGBA())
			o.cast.shield:SetAlphaFromBoolean(notInterruptible, 1, 0)
		end)
	end
	if not ok then
		local blocked = ME.Bool(notInterruptible)
		o.cast.bar:SetStatusBarColor(blocked and 0.55 or 1, blocked and 0.55 or 0.75, blocked and 0.55 or 0.15)
		o.cast.shield:SetAlpha(blocked and 1 or 0)
	end
	Plates.UpdateKick(o)
	o.cast:Show()
	if not game then o.cast.shine.Play() end
	o.casting = true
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

local function castStop(o)
	o.casting = false
	o.cast.kick.pulse:Stop()
	o.cast:Hide()
end

-- States the addon tracks itself (not readable from the game in combat).
local function setStates(o, unit)
	local parts = {}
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
	if o.casting then Plates.UpdateKick(o) end
	o.frost:SetShown(o.isTarget and ME.Proc("Frozen"))
	if o.frost:IsShown() then o.frost:SetAlpha(0.35) end
	o.state:SetText(table.concat(parts, " "))
	-- Polymorph countdown on the sheep.
	local left = ME.SheepRemaining()
	if left > 0 and S.sheepUnit == unit then
		o.sheep.time:SetText(("|cffe28cff%d|r"):format(math.ceil(left)))
		o.sheep:Show()
	else
		o.sheep:Hide()
	end
end

-- Blizzard's own plate is kept invisible underneath ours. Its code sets the
-- alpha again on updates, so a hook puts it back to 0 straight away.
local hiddenUF = setmetatable({}, { __mode = "k" })
local hooked = setmetatable({}, { __mode = "k" })
local function hideDefault(plate, hide)
	local uf = rawget(plate, "UnitFrame")
	if type(uf) ~= "table" or not uf.SetAlpha then return end
	hiddenUF[uf] = hide or nil
	if hide and not hooked[uf] then
		hooked[uf] = true
		hooksecurefunc(uf, "SetAlpha", function(self, a)
			if hiddenUF[self] and not ME.issecret(a) and a ~= 0 then self:SetAlpha(0) end
		end)
		uf:HookScript("OnShow", function(self) if hiddenUF[self] then self:SetAlpha(0) end end)
	end
	pcall(uf.SetAlpha, uf, hide and 0 or 1)
	-- Blizzard's cast bar shows real cast progress (addons cannot), so it is
	-- let through the hidden plate when that option is on.
	local container = rawget(uf, "CastBarsContainer")
	if type(container) == "table" and container.SetIgnoreParentAlpha then
		pcall(container.SetIgnoreParentAlpha, container, hide and db().gameCastbar and true or false)
	end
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
	if not db().enabled then return false end
	if ME.Bool(ME.Try(UnitIsGameObject, unit)) then return false end
	return ME.Bool(UnitCanAttack("player", unit)) and not ME.Bool(UnitIsDead(unit))
end

local function release(unit)
	local o = overlays[unit]
	if not o then return end
	overlays[unit] = nil
	if o.plate then
		hideDefault(o.plate, false)
		byPlate[o.plate] = nil
	end
	castStop(o)
	if o.container then pcall(o.container.SetUnit, o.container, "none") end
	o:Hide()
	o:SetParent(nil)
	o:ClearAllPoints()
	o.plate, o.unit = nil, nil
	pool[#pool + 1] = o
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
	o.base = (plate:GetFrameLevel() or 1) + 10
	o:SetFrameLevel(o.base)
	o.plate, o.unit = plate, unit
	overlays[unit] = o
	if o.container then
		pcall(o.container.SetUnit, o.container, unit)
		o.container:SetShown(db().debuffs)
	end
	byPlate[plate] = o
	if db().replace then hideDefault(plate, true) end
	setName(o, unit)
	setHealth(o, unit)
	setLook(o, unit)
	setAuras(o, unit)
	setStates(o, unit)
	-- "Is it casting?" without testing a hidden value: hidden counts as yes.
	local function has(v) return ME.issecret(v) or v ~= nil end
	if has(UnitCastingInfo(unit)) then castStart(o, unit, false)
	elseif has(UnitChannelInfo(unit)) then castStart(o, unit, true)
	else castStop(o) end
	o:Show()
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
	buildCurves()
	for _, o in ipairs(pool) do Plates.Restyle(o) end
	for _, o in pairs(overlays) do Plates.Restyle(o) end
	if self.testing then self:Test(true) end
	self:RefreshAll()
end

function Plates:OnLogin()
	buildCurves()
	ME:On("NAME_PLATE_UNIT_ADDED", function(unit) attach(unit) end)
	ME:On("NAME_PLATE_UNIT_REMOVED", function(unit) release(unit) end)
	ME:On("UNIT_HEALTH", function(unit) local o = overlays[unit]; if o then setHealth(o, unit) end end)
	ME:On("UNIT_MAXHEALTH", function(unit) local o = overlays[unit]; if o then setHealth(o, unit) end end)
	ME:On("UNIT_AURA", function(unit) local o = overlays[unit]; if o then setAuras(o, unit) end end)
	ME:On("UNIT_NAME_UPDATE", function(unit) local o = overlays[unit]; if o then setName(o, unit) end end)
	ME:On("UNIT_FLAGS", function(unit)
		local o = overlays[unit]
		if o and not wanted(unit) then release(unit) elseif not o and unit and unit:find("^nameplate") then attach(unit) end
	end)
	local function cast(channel) return function(unit) local o = overlays[unit]; if o then castStart(o, unit, channel) end end end
	ME:On("UNIT_SPELLCAST_START", cast(false))
	ME:On("UNIT_SPELLCAST_CHANNEL_START", cast(true))
	local function stop(unit) local o = overlays[unit]; if o then castStop(o) end end
	for _, e in ipairs({ "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED",
		"UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_CHANNEL_STOP" }) do
		ME:On(e, stop)
	end
	local function looks()
		for unit, o in pairs(overlays) do setLook(o, unit); setStates(o, unit) end
	end
	ME:On("PLAYER_TARGET_CHANGED", looks)
	ME:On("UPDATE_MOUSEOVER_UNIT", looks)
	ME:On("UNIT_THREAT_SITUATION_UPDATE", looks)
	ME:On("UNIT_THREAT_LIST_UPDATE", looks)
	-- Tracked states, threat and the default plate staying hidden.
	C_Timer.NewTicker(0.2, function()
		for unit, o in pairs(overlays) do
			if ME.Bool(UnitIsDead(unit)) then
				release(unit)
			else
				setLook(o, unit)
				setStates(o, unit)
				if db().replace and o.plate then hideDefault(o.plate, true) end
			end
		end
	end)
	ME:Listen("DEMO", function(on) Plates:Test(on) end)
	-- Build a few plates up front, so none have to be made mid-fight.
	for _ = 1, 8 do pool[#pool + 1] = create() end
	C_Timer.After(1, function() Plates:RefreshAll() end)
end

---------------------------------------------------------------------------
-- Test mode: sample plates on screen, to see the setup without a fight.
-- /mage plates toggles it; it also shows during /mage demo.
---------------------------------------------------------------------------
local SAMPLES = {
	{ name = "Defias Pathstalker", level = 24, elite = true, health = 0.62, target = true, threat = 1,
		cast = { "Frostbolt", "Interface\\Icons\\Spell_Frost_FrostBolt02", false },
		states = "|cff7fd4ffFROZEN|r |cff9fe0ffChill 3|r |cff9fe0ffFingers 2|r",
		debuffs = { { "Interface\\Icons\\Spell_Frost_FrostBolt02", 7, 9 }, { "Interface\\Icons\\Spell_Frost_FrostNova", 5, 8 },
			{ "Interface\\Icons\\Spell_Frost_ChillingBlast", 12, 15, 3 } } },
	{ name = "Defias Thug", level = 23, health = 0.38, threat = 3,
		cast = { "Shield Bash", "Interface\\Icons\\Ability_Warrior_ShieldBash", true },
		debuffs = { { "Interface\\Icons\\Spell_Frost_Glacier", 4, 8 } } },
	{ name = "Defias Conjurer", level = 25, health = 1, caster = true, sheep = 23, threat = 0,
		states = "|cff66ddffLOCKED 6|r" },
	{ name = "Riverpaw Mongrel", level = 22, health = 0.12, threat = 2, finish = true },
}

local function fillSample(o, s, i)
	o.health:SetValue(s.health)
	local max = s.maxHealth or 1840
	setHealthText(o, math.floor(max * s.health), max, s.health * 100)
	o.name:SetText(("|cffffd100%d%s|r %s"):format(s.level, s.elite and "+" or "", s.name))
	o.caster:SetShown(s.caster and true or false)
	o.elite:SetShown(s.elite and FX.SetAtlasOr(o.elite, "nameplates-icon-elite-gold", nil) or false)
	local THREAT = { [1] = { 1, 0.85, 0.2 }, [2] = { 1, 0.5, 0.1 }, [3] = { 0.95, 0.15, 0.1 } }
	local c = (db().threat and THREAT[s.threat]) or db().hostileColor
	o.health:SetStatusBarColor(c[1], c[2], c[3])
	local t = FX.Theme()
	local tb = s.target and db().targetBorder
	o.border:SetColor((s.threat or 0) >= 3 and 1 or (tb and t.r or 0), (s.threat or 0) >= 3 and 0.15 or (tb and t.g or 0),
		(s.threat or 0) >= 3 and 0.1 or (tb and t.b or 0), o.styled == 3 and not tb and 0 or 1)
	local marker = db().marker or 1
	o.glow:SetShown(s.target and wantGlow(marker))
	if s.target and wantGlow(marker) then o.glow:SetVertexColor(t.r, t.g, t.b); o.glow.pulse:Play() end
	for _, a in ipairs(o.arrows) do
		a:SetShown(s.target and wantArrows(marker))
		a:SetTextColor(t.r, t.g, t.b)
		if s.target and wantArrows(marker) then a.bounce:Play() else a.bounce:Stop() end
	end
	if o.styled == 1 then
		o.sheen:SetGradient("VERTICAL", CreateColor(t.r, t.g, t.b, 0), CreateColor(t.r, t.g, t.b, s.target and 0.35 or 0.18))
	end
	o.finish:SetAlpha(s.finish and db().finish and 0.45 or 0)
	o.frost:SetShown(s.states and s.states:find("FROZEN") and true or false)
	o.frost:SetAlpha(0.35)
	o.state:SetText(s.states or "")
	if s.cast and db().castbar then
		o.cast.text:SetText(s.cast[1])
		o.cast.icon:SetTexture(s.cast[2])
		local blocked = s.cast[3]
		o.cast.bar:SetStatusBarColor(blocked and 0.55 or 1, blocked and 0.55 or 0.75, blocked and 0.55 or 0.15)
		o.cast.shield:SetAlpha(blocked and 1 or 0)
		o.cast.kick:SetText(blocked and "" or "|cff66ddffKICK|r")
		o.cast.kick:SetAlpha(1)
		o.cast.kick.pulse:Play()
		o.cast.bar:Show(); o.cast.icon:Show(); o.cast.shield:Show()
		o.cast.kick:ClearAllPoints()
		o.cast.kick:SetPoint("LEFT", o.cast, "RIGHT", 4, 0)
		o.cast:Show()
		-- Sample progress, so the preview shows a cast filling up.
		o.cast.bar.demoStart = GetTime() - i * 0.4
		o.cast.bar:SetScript("OnUpdate", function(bar)
			bar:SetValue(((GetTime() - bar.demoStart) % 2.5) / 2.5)
		end)
	else
		o.cast:Hide()
	end
	if o.container then o.container:Hide() end
	for k, a in ipairs(o.auras) do
		local d = db().debuffs and s.debuffs and s.debuffs[k]
		if d then
			a.tex:SetTexture(d[1])
			pcall(a.cd.SetCooldown, a.cd, GetTime() - (d[3] - d[2]), d[3])
			a.count:SetText(d[4] or "")
			a:Show()
		else
			a:Hide()
		end
	end
	if s.sheep then
		o.sheep.time:SetText(("|cffe28cff%d|r"):format(s.sheep))
		o.sheep:Show()
	else
		o.sheep:Hide()
	end
	o.name:SetShown(db().names)
	o:SetScale((db().scale or 1) * ((s.target and db().targetBigger) and 1.12 or 1))
end

function Plates:Test(on)
	if on == nil then on = not self.testing end
	self.testing = on
	if not on then
		for _, o in ipairs(self.demoPlates or {}) do
			o.cast.bar:SetScript("OnUpdate", nil)
			o.cast.bar:SetValue(1)
			o:Hide()
		end
		return
	end
	if not self.demoPlates then
		self.demoPlates = {}
		self.demoAnchor = CreateFrame("Frame", "MageEverythingPlateTest", UIParent)
		self.demoAnchor:SetSize(420, 220)
		ME:MakeMovable(self.demoAnchor, "platetest", "Nameplate test", "TOP", 0, -120)
		for i = 1, #SAMPLES do
			local o = create()
			o:SetParent(self.demoAnchor)
			o.base = 10
			o:SetFrameLevel(10)
			self.demoPlates[i] = o
		end
	end
	for i, o in ipairs(self.demoPlates) do
		Plates.Restyle(o)
		o:ClearAllPoints()
		local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
		o:SetPoint("TOP", self.demoAnchor, "TOP", col == 0 and -110 or 110, -50 - row * 100)
		fillSample(o, SAMPLES[i], i)
		o:Show()
	end
	self.demoAnchor:Show()
end
