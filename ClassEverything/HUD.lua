-- ClassEverything: the next-spell HUD.
--
--     [badge]    [low health]    [wand]      status badges, each in its own column
--                 SITUATION
--   [reaction]    [ MAIN ]    [next][next]
--        Spell - why it is suggested            one line, full width
--        Reaction spell: why                    one line, full width
--              health and mana / rage / energy bars, combo points
local ME = ClassEverything
local HUD = ME:NewModule("HUD")
local FX = ME.FX
local S = ME.state

---------------------------------------------------------------------------
-- Keybind lookup: which key casts a given spell?
---------------------------------------------------------------------------
local BARS = {
	{ 1, "ACTIONBUTTON" }, { 61, "MULTIACTIONBAR1BUTTON" }, { 49, "MULTIACTIONBAR2BUTTON" },
	{ 25, "MULTIACTIONBAR3BUTTON" }, { 37, "MULTIACTIONBAR4BUTTON" }, { 145, "MULTIACTIONBAR5BUTTON" },
	{ 157, "MULTIACTIONBAR6BUTTON" }, { 169, "MULTIACTIONBAR7BUTTON" },
}
local binds = {}
local exact = {}   -- the same by spell ID, for a spell wanted at one rank
local onBar = {}   -- spell IDs on a button you can press or click

local function shortKey(k)
	k = k:gsub("SHIFT%-", "S"):gsub("CTRL%-", "C"):gsub("ALT%-", "A")
	k = k:gsub("MOUSEWHEELUP", "WU"):gsub("MOUSEWHEELDOWN", "WD"):gsub("BUTTON", "M")
	k = k:gsub("NUMPAD", "N"):gsub("SPACE", "Spc")
	return k
end

-- The spell ID an action slot really casts. Since the late-November client
-- builds GetActionInfo can name a spell's first rank (Ice Armor read as
-- Frost Armor rank 1); the action's tooltip still carries the real spell.
-- Building that tooltip makes a big table, and the action bars are scanned
-- every time any slot changes (item counts included), so the answer is
-- kept per slot until that slot changes or you learn a spell.
local realCache, realKind, realID, realAt, realSure = {}, {}, {}, {}, {}
local REAL_TTL = 120
-- The spell, then what GetActionInfo said; the fourth value is false when
-- the tooltip did not answer, so the rank is only GetActionInfo's word.
function ME.ActionSpellID(slot, fresh)
	local kind, id = ME.Try(GetActionInfo, slot)
	if kind ~= "spell" or not id then return nil, kind, id end
	local t = GetTime()
	if not fresh and realCache[slot] and realKind[slot] == kind and realID[slot] == id and t - realAt[slot] < REAL_TTL then
		return realCache[slot], kind, id, realSure[slot]
	end
	local real = id
	local TI = rawget(_G, "C_TooltipInfo")
	local get = TI and TI.GetAction
	local tip = get and ME.Try(get, slot)
	local tid = type(tip) == "table" and ME.Plain(tip.id)
	local sure = not get
	if type(tid) == "number" and tid > 0 then real, sure = tid, true end
	realCache[slot], realKind[slot], realID[slot], realAt[slot], realSure[slot] = real, kind, id, t, sure
	return real, kind, id, sure
end
function ME.ForgetActionSlots(slot)
	if type(slot) == "number" and slot > 0 then realCache[slot] = nil else wipe(realCache) end
end
ME:On("ACTIONBAR_SLOT_CHANGED", function(slot) ME.ForgetActionSlots(slot) end)
ME:Listen("SPELLS_UPDATED", function() ME.ForgetActionSlots() end)

-- The spell a macro on an action slot casts (its rank included), or nil.
-- Newer clients name the macro's spell in GetActionInfo, not the macro.
function ME.MacroSpellID(slot, id)
	local spell = id and rawget(_G, "GetMacroSpell") and ME.Plain((ME.Try(GetMacroSpell, id)))
	if type(spell) == "number" then return spell end
	local _, sid, sub = ME.Try(GetActionInfo, slot)
	sid = sub == "spell" and ME.Plain(sid)
	return type(sid) == "number" and sid or nil
end

-- The spell (or "item:<id>") an action slot casts, by name.
local function slotName(slot)
	local real, kind, id = ME.ActionSpellID(slot)
	local name
	if kind == "spell" and id then
		name = ME.Spells.SpellName(real or id)
	elseif kind == "macro" and id then
		local spellID = ME.MacroSpellID(slot, id)
		name = spellID and ME.Spells.SpellName(spellID)
	end
	if kind == "item" and id then name = "item:" .. id end
	return name, kind
end
ME.ActionBars, ME.ActionName, ME.ShortKey = BARS, slotName, shortKey

-- The main bar shows other slots in a stance, a form or stealth. First what
-- it shows now, then the other bars, then what it shows in the others (so a
-- spell that needs another stance has its key as well).
local function barsNow()
	local C = rawget(_G, "C_ActionBar")
	local n = ME.Plain((ME.Try(type(C) == "table" and C.GetBonusBarOffset or rawget(_G, "GetBonusBarOffset"))))
	local now = type(n) == "number" and n >= 1 and n <= 4 and 61 + 12 * n or 1
	local pages = ME.BARS and ME.BARS.pages
	if now == 1 and not pages then return BARS end
	local out, more = { { now, BARS[1][2] } }, {}
	for i = 2, #BARS do out[i] = BARS[i] end
	for _, p in pairs(pages or {}) do if p.first ~= now then more[#more + 1] = p.first end end
	table.sort(more)
	for _, first in ipairs(more) do out[#out + 1] = { first, BARS[1][2] } end
	return out
end

local function rebuildBinds()
	wipe(binds) wipe(exact) wipe(onBar)
	local low, gems = {}, nil
	for _, bar in ipairs(barsNow()) do
		local shown = not ME.BarSize or ME.BarSize(bar[1]) > 0
		for i = 1, 12 do
			local slot = bar[1] + i - 1
			local name = slotName(slot)
			local key = name and GetBindingKey(bar[2] .. i)
			local id, kind, raw, sure = ME.ActionSpellID(slot)
			if kind == "macro" then
				id, sure = ME.MacroSpellID(slot, raw), true
				-- One key for every mana gem.
				local k = not gems and ME.Gems and ME.Gems.OnSlot(slot) and GetBindingKey(bar[2] .. i)
				if k then gems = shortKey(k) end
			end
			if id and sure and (key or shown) then onBar[id] = true end
			if key then
				key = shortKey(key)
				if id and sure and not exact[id] then exact[id] = key end
				-- A button on a lower rank only counts when no button has
				-- the newest one.
				local best = id and ME.Spells.BookID(name)
				if best and best ~= id then low[name] = low[name] or key
				elseif not binds[name] then binds[name] = key end
			end
		end
	end
	for name, key in pairs(low) do binds[name] = binds[name] or key end
	if gems then
		for _, g in ipairs(ME.GEMS) do
			local item = "item:" .. g.item
			binds[item] = binds[item] or gems
		end
	end
end

function ME.Keybind(key)
	if ME.ItemID(key) then return binds[key] end
	local def = ME.Spells.DEFS[key]
	if def and def.rank then return exact[ME.Spell(key) or 0] end
	return binds[ME.SpellLabel(key)]
end

-- Is this spell, at the rank the add-on means, on a button you can use?
function ME.OnBars(key)
	local id = ME.Spell(key)
	return id ~= nil and onBar[id] == true
end

---------------------------------------------------------------------------
-- Construction
---------------------------------------------------------------------------
local root, main, queue, react, panicFrame, bars, lowMana, wand, ward, badge, pips
local healthCurve, manaCurve, wandCurve

local function makeSlot(parent, size)
	local icon = FX.Icon(parent, size)
	icon.border = FX.Border(icon, 1, 0, 0, 0, 1)
	icon.glow = FX.Glow(icon)
	icon.pop = FX.Pop(icon, 1.45, 0.16)
	local kb = icon.top:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
	kb:SetPoint("TOPRIGHT", -1, -2)
	kb:SetTextColor(1, 1, 1)
	icon.keybind = kb
	return icon
end

local function stepCurve(threshold)
	if not (C_CurveUtil and C_CurveUtil.CreateCurve) then return nil end
	local c = C_CurveUtil.CreateCurve()
	if Enum.LuaCurveType and c.SetType then c:SetType(Enum.LuaCurveType.Step) end
	c:AddPoint(0, 1)
	c:AddPoint(threshold, 0)
	c:AddPoint(1, 0)
	return c
end

-- 1 from `threshold` up, 0 under it.
local function riseCurve(threshold)
	if not (C_CurveUtil and C_CurveUtil.CreateCurve) then return nil end
	local c = C_CurveUtil.CreateCurve()
	if Enum.LuaCurveType and c.SetType then c:SetType(Enum.LuaCurveType.Step) end
	c:AddPoint(0, 0)
	c:AddPoint(threshold, 1)
	c:AddPoint(1, 1)
	return c
end
-- The curve for a badge, made once per threshold.
local badgeCurves = {}
local function badgeCurve(at, below)
	local key = below and -at or at
	if badgeCurves[key] == nil then badgeCurves[key] = (below and stepCurve or riseCurve)(at) or false end
	return badgeCurves[key] or nil
end

function HUD:BuildCurves()
	healthCurve = stepCurve(ME.db.panic.health)
	manaCurve = stepCurve(ME.db.panic.mana)
	wandCurve = stepCurve(ME.db.hud.wandFinishAt or 0.2)
end

local function build()
	root = CreateFrame("Frame", "ClassEverythingHUD", UIParent)
	root:SetSize(320, 196)
	ME:MakeMovable(root, "hud", ME.isMage and "Mage HUD" or "Next-spell HUD", "CENTER", 0, -150)

	-- Main suggestion
	main = makeSlot(root, 60)
	main:SetPoint("TOP", root, "TOP", 0, -80)

	local sit = root:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	sit:SetPoint("BOTTOM", main, "TOP", 0, 3)
	main.situation = sit

	local reason = root:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	reason:SetPoint("TOP", main, "BOTTOM", 0, -6)
	reason:SetWidth(316)
	reason:SetWordWrap(false)
	reason:SetJustifyH("CENTER")
	main.reason = reason

	-- Next two
	queue = {}
	for i = 1, 2 do
		local q = makeSlot(root, 34)
		-- Clear of the 90 px ring around the main icon.
		q:SetPoint("LEFT", i == 1 and main or queue[i - 1], "RIGHT", i == 1 and 16 or 4, 0)
		q:SetAlpha(0.8)
		queue[i] = q
	end

	-- Reaction (interrupt / root / shield / evocation)
	react = makeSlot(root, 42)
	react:SetPoint("RIGHT", main, "LEFT", -16, 0)
	local rl = root:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	-- The reaction's text gets its own full-width line under the reason, so
	-- it can never run into the icons or the reason text.
	rl:SetPoint("TOP", main, "BOTTOM", 0, -21)
	rl:SetWidth(316)
	rl:SetWordWrap(false)
	rl:SetJustifyH("CENTER")
	rl:SetTextColor(1, 0.82, 0.2)
	react.label = rl
	react.shake = FX.Shake(react)
	react:Hide()

	-- (The Polymorph timer is its own clickable button: SheepButton.lua.)

	-- Magic ward badge: which of Dampen / Amplify Magic suits this target.
	ward = CreateFrame("Frame", nil, root)
	ward:SetSize(40, 40)
	ward:SetPoint("TOP", root, "TOP", -84, -15)
	ward.icon = makeSlot(ward, 34)
	ward.icon:SetPoint("CENTER")
	ward.icon.cd:Hide()
	ward.label = ward:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	ward.label:SetPoint("BOTTOM", ward.icon, "TOP", 0, 2)
	ward.check = ward.icon.top:CreateTexture(nil, "OVERLAY")
	ward.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
	ward.check:SetSize(22, 22)
	ward.check:SetPoint("BOTTOMRIGHT", 4, -4)
	ward.pulse = FX.Pulse(ward.icon, 1, 0.4, 0.5)
	ward:Hide()

	-- The same spot for the other classes: what to do with spare rage, or
	-- when mana runs low. The game draws it from the amount, which stays
	-- hidden: the badge is there or not, the add-on never learns which.
	if not ME.isMage then
		badge = CreateFrame("Frame", nil, root)
		badge:SetSize(40, 40)
		badge:SetPoint("TOP", root, "TOP", -84, -15)
		badge:SetAlpha(0)
		badge.icon = makeSlot(badge, 34)
		badge.icon:SetPoint("CENTER")
		badge.icon.cd:Hide()
		badge.icon.border:SetColor(0.9, 0.8, 0.3, 1)
		badge.label = badge:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		badge.label:SetPoint("BOTTOM", badge.icon, "TOP", 0, 2)
	end

	-- Wand finisher: fades in when the target is nearly dead (shown by a
	-- health curve, like the low-health alert), to save mana on the kill.
	wand = CreateFrame("Frame", nil, root)
	wand:SetSize(40, 40)
	wand:SetPoint("TOP", root, "TOP", 84, -15)
	wand:SetAlpha(0)
	wand.icon = makeSlot(wand, 34)
	wand.icon:SetPoint("CENTER")
	wand.icon.cd:Hide()
	wand.icon.tex:SetTexture(ME.SpellIcon("Shoot"))
	wand.icon.border:SetColor(0.9, 0.8, 0.3, 1)
	local wl = wand:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	wl:SetPoint("BOTTOM", wand.icon, "TOP", 0, 2)
	wl:SetText("Wand finish")

	-- Low-health alert. Its visibility is an alpha value computed by the
	-- client from a health curve, so it works while health itself is hidden.
	panicFrame = CreateFrame("Frame", nil, root)
	panicFrame:SetSize(40, 40)
	panicFrame:SetPoint("TOP", root, "TOP", 0, -15)
	panicFrame:SetAlpha(0)
	local pi = makeSlot(panicFrame, 34)
	pi:SetPoint("CENTER")
	pi.border:SetColor(1, 0.1, 0.1, 1)
	local pg = panicFrame:CreateTexture(nil, "BACKGROUND")
	pg:SetPoint("TOPLEFT", -5, 5)
	pg:SetPoint("BOTTOMRIGHT", 5, -5)
	pg:SetColorTexture(1, 0, 0, 0.35)
	FX.Pulse(pg, 1, 0.2, 0.35):Play()
	local pt = panicFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	pt:SetPoint("BOTTOM", panicFrame, "TOP", 0, 3)
	pt:SetText("|cffff3030LOW HEALTH|r")
	panicFrame.icon = pi

	-- Health / mana bars (status bars accept hidden values directly).
	bars = CreateFrame("Frame", nil, root)
	bars:SetSize(150, 11)
	bars:SetPoint("TOP", main, "BOTTOM", 0, -38)
	local function bar(r, g, b, y)
		local sb = CreateFrame("StatusBar", nil, bars)
		sb:SetSize(150, 4)
		sb:SetPoint("TOP", 0, y)
		sb:SetStatusBarTexture(FX.BAR)
		sb:SetStatusBarColor(r, g, b)
		local bg = sb:CreateTexture(nil, "BACKGROUND")
		bg:SetPoint("TOPLEFT", -1, 1)
		bg:SetPoint("BOTTOMRIGHT", 1, -1)
		bg:SetColorTexture(0, 0, 0, 0.75)
		return sb
	end
	bars.health = bar(0.2, 0.85, 0.3, 0)
	bars.mana = bar(0.25, 0.5, 1, -6)

	lowMana = root:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	lowMana:SetPoint("TOP", bars, "BOTTOM", 0, -2)
	lowMana:SetText("|cff66aaffLOW MANA|r")
	lowMana:SetAlpha(0)

	-- Combo points.
	pips = CreateFrame("Frame", nil, root)
	pips:SetSize(5 * 18 - 4, 6)
	pips:SetPoint("TOP", bars, "BOTTOM", 0, -3)
	for i = 1, 5 do
		local p = CreateFrame("Frame", nil, pips)
		p:SetSize(14, 5)
		p:SetPoint("LEFT", (i - 1) * 18, 0)
		local bg = p:CreateTexture(nil, "BACKGROUND")
		bg:SetPoint("TOPLEFT", -1, 1)
		bg:SetPoint("BOTTOMRIGHT", 1, -1)
		bg:SetColorTexture(0, 0, 0, 0.75)
		p.fill = p:CreateTexture(nil, "ARTWORK")
		p.fill:SetAllPoints()
		pips[i] = p
	end
	pips:Hide()

	HUD:ApplyTheme()
	HUD:ApplySettings()
end

function HUD:ApplyTheme()
	if not root then return end
	local t = FX.Theme()
	main.border:SetColor(t.r, t.g, t.b, 1)
	main.situation:SetTextColor(t.r, t.g, t.b)
	if main.ring then main.ring:SetVertexColor(t.r, t.g, t.b) end
end

function HUD:ApplySettings()
	if not root then return end
	local db = ME.db.hud
	root:SetScale(db.scale or 1)
	bars:SetShown(db.showBars)
	main.reason:SetShown(db.showReason)
	HUD:BuildCurves()
	-- The turning rune is made the first time it is wanted.
	if db.showRing and not main.ring then
		main.ring = FX.Ring(main, 90, 14)
		main.ring:SetAlpha(0.4)
		HUD:ApplyTheme()
	end
	if main.ring then main.ring:SetShown(db.showRing) end
	root:SetShown(db.enabled)
end

---------------------------------------------------------------------------
-- Rendering
---------------------------------------------------------------------------
local cdDirty = true

local function setSlot(slot, entry, isMain)
	if not entry then
		if slot.key then
			slot.key = nil
			slot.glow:Stop()
		end
		slot:Hide()
		return
	end
	local changed = slot.key ~= entry.key
	if changed then
		slot.key = entry.key
		slot.tex:SetTexture(ME.SpellIcon(entry.key))
		if ME.db.hud.showKeybind then
			slot.keybind:SetText(ME.Keybind(entry.key) or "")
		else
			slot.keybind:SetText("")
		end
		if isMain and slot:IsShown() then
			slot.pop:Stop()
			slot.pop:Play()
		end
	end
	if changed or cdDirty then
		FX.SetSpellCooldown(slot, ME.Spell(entry.key), false)
	end
	if entry.glow then slot.glow:Start() else slot.glow:Stop() end
	-- Not yet: waiting for energy or rage.
	local wait = entry.wait and true or false
	if slot.wait ~= wait then
		slot.wait = wait
		slot.tex:SetDesaturated(wait)
	end
	local inRange = ME.InRange(entry.key)
	if inRange == false then
		slot.tex:SetVertexColor(1, 0.3, 0.3)
	else
		slot.tex:SetVertexColor(1, 1, 1)
	end
	slot:Show()
end

-- Named functions for the pcalls below: an inline function() would be a
-- new closure on every render.
local function updateBars()
	bars.health:SetMinMaxValues(0, UnitHealthMax("player"))
	bars.health:SetValue(UnitHealth("player"))
	bars.mana:SetMinMaxValues(0, UnitPowerMax("player", bars.power or 0))
	bars.mana:SetValue(UnitPower("player", bars.power or 0))
end

-- frame:SetAlpha(fn(...)), for the client's curve-evaluated percentages.
local function curveAlpha(frame, fn, ...)
	frame:SetAlpha(fn(...))
end

-- SetText only when the text changed (saves the layout work and the string).
local function setText(fs, text)
	if fs.meText ~= text then
		fs.meText = text
		fs:SetText(text)
	end
end

-- What you spend: mana, rage or energy (a druid's changes with the form).
local POWER = { [0] = { 0.25, 0.5, 1 }, [1] = { 0.85, 0.15, 0.15 }, [3] = { 1, 0.9, 0.25 } }
local function watchPower()
	local p = ME.Plain((ME.Try(UnitPowerType, "player"))) or 0
	if not POWER[p] then p = 0 end
	if bars.power == p then return end
	bars.power = p
	bars.mana:SetStatusBarColor(unpack(POWER[p]))
end

local function updateVitals()
	watchPower()
	if ME.db.hud.showBars then
		pcall(updateBars)
	end

	local p = ME.db.panic
	if ME.demo then
		panicFrame:SetAlpha(1)
		lowMana:SetAlpha(bars.power == 0 and 1 or 0)
		wand:SetAlpha((ME.isMage or ME.HasWand()) and 1 or 0)
		return
	end

	-- Wand finisher badge.
	local showWand = ME.db.hud.wandFinish and S.inCombat and S.hasTarget and not S.channeling
		and ME.Known("Shoot") and ME.HasWand()
	if not showWand then
		wand:SetAlpha(0)
	else
		local ok = false
		if wandCurve and UnitHealthPercent then
			ok = pcall(curveAlpha, wand, UnitHealthPercent, "target", true, wandCurve)
		end
		if not ok then
			local hp, max = ME.Plain(UnitHealth("target")), ME.Plain(UnitHealthMax("target"))
			wand:SetAlpha((hp and max and max > 0 and hp / max <= (ME.db.hud.wandFinishAt or 0.2)) and 1 or 0)
		end
	end
	if not p.enabled or not S.inCombat then
		panicFrame:SetAlpha(0)
		lowMana:SetAlpha(0)
		return
	end
	-- Curve path: the client evaluates the threshold and hands back an alpha.
	local done = false
	if healthCurve and UnitHealthPercent then
		done = pcall(curveAlpha, panicFrame, UnitHealthPercent, "player", true, healthCurve)
	end
	if not done then
		local hp, max = ME.Plain(UnitHealth("player")), ME.Plain(UnitHealthMax("player"))
		panicFrame:SetAlpha((hp and max and max > 0 and hp / max <= p.health) and 1 or 0)
	end
	if bars.power ~= 0 then
		lowMana:SetAlpha(0)
		return
	end
	done = false
	if manaCurve and UnitPowerPercent then
		local mana = Enum.PowerType and Enum.PowerType.Mana or 0
		done = pcall(curveAlpha, lowMana, UnitPowerPercent, "player", mana, false, manaCurve)
	end
	if not done then
		local mp, max = ME.Plain(UnitPower("player", 0)), ME.Plain(UnitPowerMax("player", 0))
		lowMana:SetAlpha((mp and max and max > 0 and mp / max <= p.mana) and 1 or 0)
	end
end

local function drawPips(n)
	if not n or not ME.db.hud.combo then
		if pips:IsShown() then pips:Hide() end
		return
	end
	pips:Show()
	if pips.n == n then return end
	pips.n = n
	for i = 1, 5 do
		if i > n then pips[i].fill:SetColorTexture(0.25, 0.25, 0.25, 0.6)
		elseif n >= 5 then pips[i].fill:SetColorTexture(1, 0.3, 0.15, 1)
		else pips[i].fill:SetColorTexture(1, 0.82, 0.2, 1) end
	end
end

local function drawBadge(b)
	if not badge then return end
	if not (b and ME.db.hud.badge and b.key and ME.Known(b.key)) then badge:SetAlpha(0) return end
	if badge.key ~= b.key then
		badge.key = b.key
		badge.icon.tex:SetTexture(ME.SpellIcon(b.key))
		badge.icon.keybind:SetText(ME.Keybind(b.key) or "")
	end
	setText(badge.label, b.label or "")
	if ME.demo then badge:SetAlpha(1) return end
	local kind = b.below and 0 or 1
	local curve = badgeCurve(b.at, b.below)
	if curve and UnitPowerPercent and pcall(curveAlpha, badge, UnitPowerPercent, "player", kind, false, curve) then return end
	local v, max = ME.Plain((ME.Try(UnitPower, "player", kind))), ME.Plain((ME.Try(UnitPowerMax, "player", kind)))
	local share = v and max and max > 0 and v / max
	badge:SetAlpha(share and (b.below and share < b.at or not b.below and share >= b.at) and 1 or 0)
end

local function render()
	local db = ME.db.hud
	if ME.Bool(UnitIsDeadOrGhost("player")) or ME.Bool(UnitOnTaxi("player")) then
		root:SetAlpha(0)
		return
	end

	local demo = ME.demo
	local r = demo and ME.Demo:HUDResult() or ME.Rotation and ME.Rotation:Build()
	if not r then root:SetAlpha(0) return end
	-- Remembered for the session log ("did you follow the suggestion?").
	ME.suggested = (not demo and r.queue[1] and (r.force or S.hasTarget or not db.onlyWithTarget)) and r.queue[1].key or nil
	ME.suggestedReaction = (not demo and r.reaction) and r.reaction.key or nil
	local q = r.queue
	local show = #q > 0 and (demo or r.force or S.hasTarget or not db.onlyWithTarget)
	root:SetAlpha((S.inCombat or demo) and 1 or db.alphaOOC)

	setSlot(main, show and q[1] or nil, true)
	for i = 1, 2 do
		setSlot(queue[i], (show and db.showQueue) and q[i + 1] or nil)
	end
	if main.ring then main.ring:SetShown(show and db.showRing) end

	if show then
		setText(main.situation, r.situation or "")
		if db.showReason then
			-- Joined only when the suggestion changes.
			local k, why = q[1].key, q[1].reason or ""
			if main.reasonKey ~= k or main.reasonWhy ~= why then
				main.reasonKey, main.reasonWhy = k, why
				setText(main.reason, ME.SpellLabel(k) .. " - " .. why)
			end
		else
			main.reasonKey = nil
			setText(main.reason, "")
		end
	else
		main.reasonKey = nil
		setText(main.situation, "")
		setText(main.reason, "")
	end

	-- Reaction slot
	local re = r.reaction
	if re then
		local was = react.key
		setSlot(react, re)
		local why = re.reason or ""
		if was ~= re.key or react.labelWhy ~= why then
			react.labelWhy = why
			setText(react.label, ME.SpellLabel(re.key) .. ": " .. why)
		end
		if was ~= re.key then
			react.shake:Stop()
			react.shake:Play()
		end
	else
		setSlot(react, nil)
		react.labelWhy = nil
		setText(react.label, "")
	end

	-- Low-health alert icon (visibility handled in updateVitals)
	local pk = r.panic
	if pk and panicFrame.icon.key ~= pk then
		panicFrame.icon.key = pk
		panicFrame.icon.tex:SetTexture(ME.SpellIcon(pk))
		panicFrame.icon.keybind:SetText(ME.Keybind(pk) or "")
	end

	-- Magic ward badge
	local wst = (ME.db.reaction.magicWard and ME.MagicWardState and not ME.demo) and ME.MagicWardState() or nil
	if ME.demo and ME.isMage then wst = { want = "DampenMagic", reason = "Caster" } end
	if wst then
		local key = wst.want or "DampenMagic"
		local look = (not wst.want and 1) or (wst.unknown and 2) or (wst.have == wst.want and 3) or 4
		local repaint = ward.key ~= key or ward.look ~= look
		if ward.key ~= key then
			ward.key = key
			ward.icon.tex:SetTexture(ME.SpellIcon(key))
			ward.icon.keybind:SetText(ME.Keybind(key) or "")
		end
		ward.look = look
		local short = (key == "DampenMagic") and "Dampen" or "Amplify"
		if not repaint then
			-- Unchanged since the last render.
		elseif not wst.want then
			-- Neither helps: say so, quietly.
			ward.icon.tex:SetDesaturated(true)
			ward:SetAlpha(0.45)
			ward.check:Hide()
			ward.pulse:Stop()
			ward.label:SetText("|cff999999No ward|r")
			ward.icon.border:SetColor(0.3, 0.3, 0.3, 1)
		elseif wst.unknown then
			-- The game hides this buff and you have not cast it this session.
			ward.icon.tex:SetDesaturated(false)
			ward:SetAlpha(0.7)
			ward.check:Hide()
			ward.pulse:Stop()
			ward.label:SetText("|cffbbbbbb" .. short .. "?|r")
			ward.icon.border:SetColor(0.5, 0.5, 0.5, 1)
		elseif wst.have == wst.want then
			ward.icon.tex:SetDesaturated(false)
			ward:SetAlpha(0.8)
			ward.check:Show()
			ward.pulse:Stop()
			ward.label:SetText("|cff59ff73" .. short .. "|r")
			ward.icon.border:SetColor(0.3, 0.9, 0.4, 1)
		else
			ward.icon.tex:SetDesaturated(false)
			ward:SetAlpha(1)
			ward.check:Hide()
			if not ward.pulse:IsPlaying() then ward.pulse:Play() end
			ward.label:SetText("|cffffd100" .. short .. "!|r")
			ward.icon.border:SetColor(1, 0.82, 0.2, 1)
		end
		ward.reason = wst.reason
		ward:Show()
	elseif ward:IsShown() then
		ward.pulse:Stop()
		ward.look = nil
		ward:Hide()
	end

	drawBadge(r.badge)
	drawPips(r.combo)

	if wand.icon.kb ~= true then
		setText(wand.icon.keybind, ME.Keybind("Shoot") or "")
	end

	updateVitals()
	cdDirty = false
end

function HUD:OnLogin()
	build()
	rebuildBinds()

	local elapsed = 0
	root:SetScript("OnUpdate", ME.Timed("HUD update", function(_, dt)
		elapsed = elapsed + dt
		if elapsed < 0.1 then return end
		elapsed = 0
		local ok, err = pcall(render)
		if not ok then ME:Error("HUD", err) end
	end))

	local bindPending
	local function readKeys(wait)
		if bindPending then return end
		bindPending = true
		ME.After(wait, function()
			bindPending = false
			rebuildBinds()
			main.key, queue[1].key, queue[2].key, react.key, panicFrame.icon.key = nil, nil, nil, nil, nil
			main.reasonKey, ward.key = nil, nil
			if badge then badge.key = nil end
		end)
	end
	local function queueBinds() readKeys(0.5) end
	-- A stance, a form or stealth: other buttons on the main bar.
	ME:On("UPDATE_BONUS_ACTIONBAR", function() readKeys(0.1) end)
	ME:On("UPDATE_BINDINGS", queueBinds)
	ME:On("ACTIONBAR_SLOT_CHANGED", queueBinds)
	ME:On("PLAYER_ENTERING_WORLD", queueBinds)
	ME:Listen("SPELLS_UPDATED", queueBinds)

	ME:On("SPELL_UPDATE_COOLDOWN", function() cdDirty = true end)
	ME:Listen("SPEC_CHANGED", function() HUD:ApplyTheme() end)
end
