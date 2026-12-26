-- MageEverything: Ice Barrier / Mana Shield left until it breaks.
--
-- An icon beside the HUD while your shield is up: how much damage it can
-- still take (number and percent), a fill that drains as it is hit, and
-- the seconds left on it.
--
-- The game keeps the amount secret (UnitGetTotalAbsorbs): the add-on may
-- show it but not read it. So the number goes straight into the text, the
-- fill is a status bar given the secret value, and the percent comes from
-- a step curve the game evaluates. The shield's full size is read from the
-- spell's own description when you cast it (it already includes your
-- spell power), else the rank's base value.
local _, ME = ...
local Shield = ME:NewModule("Shield")
local FX = ME.FX
local Plain, Bool, Try = ME.Plain, ME.Bool, ME.Try

local SIZE = 38
local DURATION = 60
-- Base absorb per rank at level 60, as of the December 2026 hotfixes (used
-- when the description gives no number).
local BASE = {
	[11426] = 537, [13031] = 673, [13032] = 762, [13033] = 819,               -- Ice Barrier
	[1463] = 144, [8494] = 252, [8495] = 360, [10191] = 468, [10192] = 518, [10193] = 570, -- Mana Shield
}
local COLOR = { IceBarrier = { 0.45, 0.8, 1 }, ManaShield = { 0.75, 0.55, 1 } }

local root, body
local shields = {} -- key -> { at = cast time, max = full absorb }
local curveMax, pctCurve, alphaCurve

-- The full absorb of the rank just cast, from its description.
function Shield.FullSize(spellID)
	local text = C_Spell and C_Spell.GetSpellDescription and Plain(Try(C_Spell.GetSpellDescription, spellID))
	if type(text) == "string" then
		local n = text:match("[Aa]bsorb%a*%s+(%d[%d,]*)") or text:match("(%d[%d,]*)%s+damage")
		n = n and tonumber((n:gsub(",", "")))
		if n and n > 0 then return n end
	end
	return BASE[spellID]
end

local function now() return GetTime() end
-- The cast event can come before the buff is on you: for this long after
-- a cast, "no buff" is not taken to mean the shield is gone.
local GRACE = 3

-- Shields still up, as far as can be told: within their minute, and not
-- seen gone (auras are readable out of combat).
local function active()
	local list, total = {}, 0
	for key, s in pairs(shields) do
		local left = s.at + DURATION - now()
		local has = ME.HasBuff(key)
		if left <= 0 or (has == false and now() - s.at > GRACE) then
			shields[key] = nil
		else
			list[#list + 1] = key
			total = total + (s.max or 0)
		end
	end
	table.sort(list, function(a, b) return shields[a].at > shields[b].at end)
	return list, total
end

-- Percent of the full shield, as a whole number, worked out by the game.
local function curveFor(max)
	if curveMax == max and pctCurve then return pctCurve end
	if not (C_CurveUtil and C_CurveUtil.CreateCurve) then return nil end
	local c = C_CurveUtil.CreateCurve()
	if Enum and Enum.LuaCurveType and c.SetType then c:SetType(Enum.LuaCurveType.Step) end
	-- Each step a hair below its exact value, so an amount right on it
	-- (a full shield) counts as that percent whichever way the game rounds.
	c:AddPoint(0, 0)
	for i = 1, 100 do c:AddPoint(max * i / 100 - 0.01, i) end
	curveMax, pctCurve = max, c
	return c
end

local function short(v)
	if AbbreviateNumbers then
		local ok, s = pcall(AbbreviateNumbers, v)
		if ok and (ME.issecret(s) or s ~= nil) then return s end
	end
	return v
end

local adopt
local function render()
	if not root then return end
	if adopt then adopt() end
	if root.off then root:Hide() return end -- switched off: a cast does not bring it back
	local list, max = active()
	local demo = ME.demo or not ME.db.locked
	if #list == 0 and not demo then
		root:Hide()
		return
	end
	root:Show()
	local key = list[1] or "IceBarrier"
	local c = COLOR[key] or COLOR.IceBarrier
	body.tex:SetTexture(ME.SpellIcon(key))
	body.fill:SetStatusBarColor(c[1], c[2], c[3], 0.55)
	local amount = demo and #list == 0 and 612 or Try(UnitGetTotalAbsorbs, "player")
	if demo and #list == 0 then max = 818 end
	max = math.max(1, max or 1)
	body.fill:SetMinMaxValues(0, max)
	if amount ~= nil then
		body.fill:SetValue(amount)
		body.value:SetFormattedText("%s", short(amount))
		local curve = curveFor(max)
		local pct = curve and Try(curve.Evaluate, curve, amount)
		if pct ~= nil then body.pct:SetFormattedText("%d%%", pct) else body.pct:SetText("") end
		-- A spent shield fades out (in combat the aura itself is hidden, so
		-- the game's own number decides, through a curve).
		if not alphaCurve and C_CurveUtil and C_CurveUtil.CreateCurve then
			alphaCurve = C_CurveUtil.CreateCurve()
			if Enum and Enum.LuaCurveType and alphaCurve.SetType then alphaCurve:SetType(Enum.LuaCurveType.Step) end
			alphaCurve:AddPoint(0, 0)
			alphaCurve:AddPoint(1, 1)
		end
		local a = alphaCurve and Try(alphaCurve.Evaluate, alphaCurve, amount)
		if a ~= nil and not demo then pcall(root.SetAlpha, root, a) else root:SetAlpha(1) end
	else
		body.value:SetText("?")
		body.pct:SetText("")
	end
	local s = shields[key]
	local left = s and (s.at + DURATION - now()) or (demo and 42 or 0)
	body.time:SetText(left > 0 and ("%ds"):format(left + 0.5) or "")
end
Shield.Render = render
function Shield.Body() return body end

-- Your own cast: start following it.
local function onCast(spellID, key)
	shields[key] = { at = now(), max = Shield.FullSize(spellID) or (shields[key] and shields[key].max) or 1 }
	render()
end

-- A shield already up (after a reload): its time left from the aura,
-- readable out of combat.
function adopt()
	for _, key in ipairs({ "IceBarrier", "ManaShield" }) do
		local has, aura = ME.HasBuff(key)
		if has == true and not shields[key] then
			local id = type(aura) == "table" and Plain(aura.spellId) or ME.Spell(key)
			local exp = type(aura) == "table" and Plain(aura.expirationTime) or nil
			local at = (exp and exp > now()) and (exp - DURATION) or now()
			shields[key] = { at = at, max = id and Shield.FullSize(id) or 1 }
		end
	end
end

function Shield:ApplySettings()
	if not root then return end
	root:SetScale(ME.db.hud.scale or 1)
	if ME.db.hud.enabled == false or ME.db.hud.shieldIcon == false then root:Hide() root.off = true else root.off = nil render() end
end

function Shield:OnLogin()
	root = CreateFrame("Frame", "MageEverythingShield", UIParent)
	root:SetSize(SIZE, SIZE + 14)
	-- Right of the HUD, level with the Polymorph button on its left: the
	-- left side already holds Polymorph and Counterspell.
	ME:MakeMovable(root, "shield", "Ice Barrier left", "CENTER", 200, -150)
	ME:Dock(root, "TOPLEFT", function() return rawget(_G, "MageEverythingHUD") end, "TOPRIGHT", 6, -91)
	body = FX.Icon(root, SIZE)
	body:SetPoint("TOP")
	body.border = FX.Border(body, 1, 0, 0, 0, 1)
	local fill = CreateFrame("StatusBar", nil, body)
	fill:SetAllPoints(body.tex)
	fill:SetOrientation("VERTICAL")
	fill:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
	fill:SetFrameLevel(body:GetFrameLevel() + 1)
	body.fill = fill
	local top = CreateFrame("Frame", nil, body)
	top:SetAllPoints()
	top:SetFrameLevel(fill:GetFrameLevel() + 1)
	body.value = top:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	FX.Font(body.value, 12, "OUTLINE")
	body.value:SetPoint("CENTER", 0, -1)
	body.time = top:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	FX.Font(body.time, 9, "OUTLINE")
	body.time:SetPoint("TOPRIGHT", -1, -2)
	body.time:SetTextColor(0.85, 0.85, 0.85)
	body.pct = root:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(body.pct, 11, "OUTLINE")
	body.pct:SetPoint("TOP", body, "BOTTOM", 0, -2)
	root:Hide()

	ME:On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
		if unit ~= "player" or ME.issecret(spellID) then return end
		local key = ME.KeyForSpell(spellID)
		if key == "IceBarrier" or key == "ManaShield" then onCast(spellID, key) end
	end)
	local function update() if not root.off then render() end end
	ME:On("UNIT_ABSORB_AMOUNT_CHANGED", function(unit) if unit == "player" then update() end end)
	-- Read the buffs afresh (the shared buff answer may still be from just
	-- before the shield went on).
	ME:On("UNIT_AURA", function(unit) if unit == "player" then ME.ForgetBuffs() update() end end)
	ME:On("PLAYER_REGEN_ENABLED", update)
	ME:Listen("DEMO", update)
	ME:Listen("LOCK_CHANGED", update)
	-- Seconds left: ticks only while the icon shows.
	local acc = 0
	root:SetScript("OnUpdate", function(_, dt)
		acc = acc + dt
		if acc < 0.25 then return end
		acc = 0
		update()
	end)
	ME.After(2, function() adopt() update() end)
	self:ApplySettings()
end
