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
	finishCurve = curve({ { 0, 1 }, { at, 0 }, { 1, 0 } }, true)
end

---------------------------------------------------------------------------
-- Construction
---------------------------------------------------------------------------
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

	-- Debuffs you applied.
	o.auras = {}
	for i = 1, 5 do
		local a = smallIcon(o, 16)
		a:SetPoint("BOTTOMLEFT", o.name, "TOPLEFT", -10 + (i - 1) * 18, 3)
		a:Hide()
		o.auras[i] = a
	end

	-- Mage states, to the right of the bar.
	o.state = o:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	o.state:SetPoint("LEFT", o, "RIGHT", 4, 0)
	o.state:SetShadowOffset(1, -1)
	o.sheep = smallIcon(o, 18)
	o.sheep:SetPoint("BOTTOM", o.name, "TOP", 0, 22)
	o.sheep.tex:SetTexture(ME.SpellIcon("Polymorph"))
	o.sheep.time = o.sheep:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	o.sheep.time:SetPoint("LEFT", o.sheep, "RIGHT", 3, 0)
	o.sheep:Hide()
	return o
end

---------------------------------------------------------------------------
-- Updates
---------------------------------------------------------------------------
local function setHealth(o, unit)
	if not (UnitHealthPercent and zeroToOne) then return end
	pcall(function()
		o.health:SetValue(UnitHealthPercent(unit, true, zeroToOne))
		o.pct:SetFormattedText("%d%%", UnitHealthPercent(unit, true, toHundred))
		if finishCurve and db().finish then o.finish:SetAlpha(UnitHealthPercent(unit, true, finishCurve) * 0.45) else o.finish:SetAlpha(0) end
	end)
end

local function setLook(o, unit)
	local isTarget = ME.Bool(UnitIsUnit(unit, "target"))
	local threat = ME.Plain(ME.Try(UnitThreatSituation, "player", unit))
	local onYou = threat ~= nil and threat >= 2
	local t = FX.Theme()
	if ME.Bool(UnitIsTapDenied(unit)) then
		o.health:SetStatusBarColor(0.5, 0.5, 0.5)
	elseif onYou then
		o.health:SetStatusBarColor(0.9, 0.18, 0.12)
	else
		local reaction = ME.Plain(ME.Try(UnitReaction, unit, "player"))
		if reaction == 4 then o.health:SetStatusBarColor(0.9, 0.75, 0.15) else o.health:SetStatusBarColor(0.72, 0.12, 0.1) end
	end
	if onYou then
		o.border:SetColor(1, 0.15, 0.1, 1)
	elseif isTarget then
		o.border:SetColor(t.r, t.g, t.b, 1)
	else
		o.border:SetColor(0, 0, 0, 1)
	end
	if isTarget then
		o.glow:SetVertexColor(t.r, t.g, t.b)
		o.glow:Show()
		if not o.glow.pulse:IsPlaying() then o.glow.pulse:Play() end
		o:SetScale((db().scale or 1) * 1.12)
		o:SetFrameLevel(o.base + 20)
	else
		o.glow.pulse:Stop()
		o.glow:Hide()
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
	-- The name may be hidden from addons: it is handed to the text as is.
	local ok = pcall(function() o.name:SetFormattedText("%s%s", o.levelText, UnitName(unit)) end)
	if not ok then o.name:SetText(o.levelText) end
	o.name:SetShown(db().names)
	local pType = ME.Plain(ME.Try(UnitPowerType, unit))
	o.caster:SetShown(pType == 0)
end

local function setAuras(o, unit)
	local n = 0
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
	o.cast.shine.Play()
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
		parts[#parts + 1] = ("|cff66ddffLOCKED %d|r"):format(math.ceil(S.lockUntil - GetTime()))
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

local function hideDefault(plate, hide)
	local uf = rawget(plate, "UnitFrame")
	if type(uf) == "table" and uf.SetAlpha then pcall(uf.SetAlpha, uf, hide and 0 or 1) end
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
	C_Timer.After(1, function() Plates:RefreshAll() end)
end
