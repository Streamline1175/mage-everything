-- ClassEverything: clickable Polymorph timer.
--
-- A secure button (clicking it casts, so it can re-sheep in combat):
--   * counts down from your Polymorph cast,
--   * turns red and says "Re-sheep" when the sheep breaks,
--   * left-click / its keybind: Polymorph your focus if it is a live enemy,
--     otherwise your previous target (the usual "sheep, then tab to the
--     other mob" case), then switch back.
-- A second keybind, "Polymorph target and remember it", sets the target as
-- focus (and marks it with a moon) before casting, which makes re-sheeping
-- exact. Both are under Key Bindings > AddOns > Class Everything.
-- With "Polymorph always sets focus" on (the default), the keys bound to
-- Polymorph on your action bars are routed through that second button while
-- no fight is on, so every sheep you cast by key becomes your focus.
local ME = ClassEverything local ADDON = ME.name
local Sheep = ME:NewModule("SheepButton")
local FX = ME.FX
local S = ME.state

BINDING_HEADER_MAGEEVERYTHING = "Class Everything"
_G["BINDING_NAME_CLICK MageEverythingSheep:LeftButton"] = "Re-sheep (focus, or previous target)"
_G["BINDING_NAME_CLICK MageEverythingSheepFocus:LeftButton"] = "Polymorph target and remember it"

local SIZE = 38
local button, remember, routed
local brokeUntil = 0

local function polyName()
	return ME.SpellLabel("Polymorph")
end

-- Macros are secure attributes, so they are written only out of combat.
local function writeMacros()
	if InCombatLockdown() or not button then return end
	local p = polyName()
	button:SetAttribute("useOnKeyDown", false)
	remember:SetAttribute("useOnKeyDown", false)
	-- Re-sheep: the focus if it is a live enemy; otherwise the previous
	-- target, which then becomes the focus, so the next re-sheep is exact.
	button:SetAttribute("type", "macro")
	button:SetAttribute("macrotext", table.concat({
		"/cast [@focus,harm,nodead] " .. p,
		"/stopmacro [@focus,harm,nodead]",
		"/targetlasttarget",
		"/focus [harm,nodead]",
		"/cast [harm,nodead] " .. p,
		"/targetlasttarget",
	}, "\n"))
	local lines = { "/focus [@target,harm,nodead]" }
	if ME.db.hud.markSheep then lines[#lines + 1] = "/tm 5" end
	lines[#lines + 1] = "/cast " .. p
	remember:SetAttribute("type", "macro")
	remember:SetAttribute("macrotext", table.concat(lines, "\n"))
end

-- Polymorph always sets focus: the keys that cast Polymorph from an action
-- bar are pointed at the remember button (override bindings, which only
-- change out of combat; they stay in place through a fight). Clicking the
-- action button with the mouse still casts it plainly.
local function routeKeys()
	if InCombatLockdown() or not routed then return end
	local keys = {}
	if ME.db.hud.sheepFocus and ME.Known("Polymorph") and ME.ActionBars then
		local want = polyName()
		local page = ME.Plain(ME.Try(rawget(_G, "GetActionBarPage"))) or 1
		for _, bar in ipairs(ME.ActionBars) do
			for i = 1, 12 do
				local slot = bar[1] + i - 1
				if bar[2] == "ACTIONBUTTON" then slot = (page - 1) * 12 + i end
				local name, kind = ME.ActionName(slot)
				-- Spells only: a macro of the player's own may do more than cast.
				if kind == "spell" and name == want then
					for _, key in ipairs({ GetBindingKey(bar[2] .. i) }) do keys[#keys + 1] = key end
				end
			end
		end
	end
	table.sort(keys)
	-- Changing override bindings fires UPDATE_BINDINGS, which queues this
	-- again: only touch them when the set of keys changed.
	local sig = table.concat(keys, " ")
	if sig == Sheep.routedSig then return end
	Sheep.routedSig, Sheep.routedKeys = sig, keys
	ClearOverrideBindings(routed)
	for _, key in ipairs(keys) do
		SetOverrideBindingClick(routed, false, key, "MageEverythingSheepFocus", "LeftButton")
	end
end

local function bindingText(name)
	local key = GetBindingKey(name)
	if not key then return nil end
	key = key:gsub("SHIFT%-", "S"):gsub("CTRL%-", "C"):gsub("ALT%-", "A")
	return key
end

local function build()
	button = CreateFrame("Button", "MageEverythingSheep", UIParent, "SecureActionButtonTemplate")
	button:SetSize(SIZE, SIZE)
	ME.SecureClicks(button)
	ME:MakeMovable(button, "sheep", "Sheep", "CENTER", -230, -150)
	-- Just left of the HUD, level with the main icon, until dragged elsewhere.
	ME:Dock(button, "RIGHT", function() return rawget(_G, "ClassEverythingHUD") end, "TOPLEFT", -6, -110)

	local bg = button:CreateTexture(nil, "BACKGROUND")
	bg:SetPoint("TOPLEFT", -1, 1)
	bg:SetPoint("BOTTOMRIGHT", 1, -1)
	bg:SetColorTexture(0, 0, 0, 0.9)
	button.tex = button:CreateTexture(nil, "ARTWORK")
	button.tex:SetAllPoints()
	button.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	button.border = FX.Border(button, 1, 0.9, 0.5, 0.9, 1)
	button.cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
	button.cd:SetAllPoints()
	button.cd:SetDrawEdge(false)
	button.cd:SetHideCountdownNumbers(true)
	local top = CreateFrame("Frame", nil, button)
	top:SetAllPoints()
	top:SetFrameLevel(button.cd:GetFrameLevel() + 2)
	button.time = top:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	button.time:SetPoint("CENTER")
	button.time:SetTextColor(1, 1, 1)
	button.key = top:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
	button.key:SetPoint("TOPRIGHT", -1, -2)
	button.label = top:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	button.label:SetPoint("BOTTOM", button, "TOP", 0, 3)
	button.pulse = FX.Pulse(button, 1, 0.35, 0.35)
	local hl = button:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.15)

	-- Note which way the click is about to cast, so the timer can follow it.
	button:HookScript("PreClick", function(_, _, down)
		if down then return end
		ME.resheepClickAt = GetTime()
		local focusOK = ME.Bool(UnitExists("focus")) and ME.Bool(UnitCanAttack("player", "focus"))
			and not ME.Bool(UnitIsDead("focus"))
		ME.resheepMode = focusOK and "focus" or "last"
	end)
	button:SetScript("OnEnter", function(self)
		if self:GetAlpha() < 0.05 then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Polymorph")
		GameTooltip:AddLine("Click: re-sheep your focus, or your previous target (which then becomes your focus).", 1, 1, 1, true)
		if ME.db.hud.sheepFocus then
			GameTooltip:AddLine("Polymorph cast by key sets your focus, so this re-sheeps the right mob.", 0.7, 0.7, 0.7, true)
		else
			GameTooltip:AddLine("For an exact re-sheep, sheep with the 'Polymorph target and remember it' keybind (Key Bindings > AddOns).", 0.7, 0.7, 0.7, true)
		end
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)
	button:SetAlpha(0)
	button:Hide()

	-- Keybind-only button: sets focus (and a moon marker), then sheeps.
	remember = CreateFrame("Button", "MageEverythingSheepFocus", UIParent, "SecureActionButtonTemplate")
	remember:SetSize(1, 1)
	remember:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT", 10, -10) -- off screen
	ME.SecureClicks(remember)
	remember:Show()
	routed = CreateFrame("Frame", "ClassEverythingSheepKeys", UIParent)
end

-- Visual state, updated a few times a second (only alpha and children
-- change in combat; showing or hiding a secure button is not allowed then).
local function render()
	if not button then return end
	local db = ME.db.hud
	local left = ME.demo and 23 or ME.SheepRemaining()
	local broke = (not ME.demo) and GetTime() < brokeUntil and S.enemies >= 1
	if not db.sheepTimer or not ME.Known("Polymorph") then
		button:SetAlpha(0)
		return
	end
	if left > 0 then
		button:SetAlpha(1)
		button.time:SetText(("%d"):format(math.ceil(left)))
		button.label:SetText("Sheep")
		if left < 6 then
			button.border:SetColor(1, 0.15, 0.15, 1)
			if not button.pulse:IsPlaying() then button.pulse:Play() end
		else
			button.border:SetColor(0.9, 0.5, 0.9, 1)
			button.pulse:Stop()
		end
	elseif broke then
		button:SetAlpha(1)
		button.time:SetText("!")
		button.label:SetText("|cffff4040Re-sheep|r")
		button.border:SetColor(1, 0.15, 0.15, 1)
		if not button.pulse:IsPlaying() then button.pulse:Play() end
	else
		button.pulse:Stop()
		button:SetAlpha(0)
	end
	button.key:SetText(bindingText("CLICK MageEverythingSheep:LeftButton") or "")
end

function Sheep:OnLogin()
	build()
	button.tex:SetTexture(ME.SpellIcon("Polymorph"))
	writeMacros()

	-- Out of combat the button exists only while a sheep is up; at the start
	-- of a fight it is shown (still invisible) so it can be used during it.
	local function syncShown()
		if InCombatLockdown() then return end
		local want = ME.Known("Polymorph") and ME.db.hud.sheepTimer
			and (ME.SheepRemaining() > 0 or ME.demo or not ME.db.locked)
		button:SetShown(want and true or false)
	end
	ME:On("PLAYER_REGEN_DISABLED", function()
		if ME.Known("Polymorph") and ME.db.hud.sheepTimer then button:Show() end
	end)
	local pendingRoute
	local function queueRoute()
		if pendingRoute then return end
		pendingRoute = true
		ME.After(0.5, function()
			pendingRoute = false
			routeKeys()
		end)
	end
	ME:On("PLAYER_REGEN_ENABLED", function()
		brokeUntil = 0
		writeMacros()
		syncShown()
		routeKeys()
	end)
	ME:On("ACTIONBAR_SLOT_CHANGED", queueRoute)
	ME:On("ACTIONBAR_PAGE_CHANGED", queueRoute)
	ME:On("UPDATE_BINDINGS", queueRoute)
	ME:Listen("SPELLS_UPDATED", function()
		button.tex:SetTexture(ME.SpellIcon("Polymorph"))
		writeMacros()
		syncShown()
		queueRoute()
	end)
	ME:Listen("LOCK_CHANGED", syncShown)
	ME:Listen("DEMO", syncShown)
	ME:Listen("SHEEP", function(duration)
		brokeUntil = 0
		pcall(button.cd.SetCooldown, button.cd, GetTime(), duration)
		syncShown()
	end)
	ME:Listen("SHEEP_BROKE", function()
		brokeUntil = GetTime() + 12
		pcall(button.cd.Clear, button.cd)
	end)
	ME:Listen("SHEEP_ENDED", function()
		brokeUntil = 0
		pcall(button.cd.Clear, button.cd)
		syncShown()
	end)
	ME.NewTicker(0.2, function()
		local ok, err = pcall(render)
		if not ok then ME:Error("sheep", err) end
	end)
	syncShown()
	routeKeys()
end

function Sheep:ApplySettings()
	writeMacros()
	routeKeys()
end

---------------------------------------------------------------------------
-- Clickable Counterspell: interrupts your focus if it is a live enemy,
-- otherwise your target, without changing targets. Built like the sheep
-- button: a secure button whose attributes, position and shown state only
-- change out of combat; in a fight only its alpha and children change.
-- It lights up when your target or focus casts something Counterspell can
-- stop. Off with "Counterspell button" (hud.csButton).
---------------------------------------------------------------------------
local Kick = ME:NewModule("CounterspellButton")
_G["BINDING_NAME_CLICK MageEverythingCounterspell:LeftButton"] = "Counterspell (focus, or target)"

local kick

local function kickOn()
	return ME.db.hud.csButton ~= false and ME.Known("Counterspell")
end

local function writeKickMacro()
	if InCombatLockdown() or not kick then return end
	local cs = ME.SpellLabel("Counterspell")
	kick:SetAttribute("useOnKeyDown", false)
	kick:SetAttribute("type", "macro")
	kick:SetAttribute("macrotext", table.concat({
		"/cast [@focus,harm,nodead] " .. cs,
		"/stopmacro [@focus,harm,nodead]",
		"/cast [harm,nodead] " .. cs,
	}, "\n"))
end

local function buildKick()
	kick = CreateFrame("Button", "MageEverythingCounterspell", UIParent, "SecureActionButtonTemplate")
	kick:SetSize(SIZE, SIZE)
	ME.SecureClicks(kick)
	ME:MakeMovable(kick, "counterspell", "Counterspell", "CENTER", -276, -150)
	-- Left of the sheep button, level with the main icon, until dragged.
	ME:Dock(kick, "RIGHT", function() return rawget(_G, "ClassEverythingHUD") end, "TOPLEFT", -50, -110)
	local bg = kick:CreateTexture(nil, "BACKGROUND")
	bg:SetPoint("TOPLEFT", -1, 1)
	bg:SetPoint("BOTTOMRIGHT", 1, -1)
	bg:SetColorTexture(0, 0, 0, 0.9)
	kick.tex = kick:CreateTexture(nil, "ARTWORK")
	kick.tex:SetAllPoints()
	kick.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	kick.border = FX.Border(kick, 1, 0.4, 0.6, 1, 1)
	kick.cd = CreateFrame("Cooldown", nil, kick, "CooldownFrameTemplate")
	kick.cd:SetAllPoints()
	kick.cd:SetDrawEdge(false)
	local top = CreateFrame("Frame", nil, kick)
	top:SetAllPoints()
	top:SetFrameLevel(kick.cd:GetFrameLevel() + 2)
	kick.key = top:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
	kick.key:SetPoint("TOPRIGHT", -1, -2)
	kick.label = top:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	kick.label:SetPoint("BOTTOM", kick, "TOP", 0, 3)
	kick.pulse = FX.Pulse(kick, 0.4, 0.7, 1)
	local hl = kick:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.15)
	kick:SetScript("OnEnter", function(self)
		if self:GetAlpha() < 0.05 then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(ME.SpellLabel("Counterspell"))
		GameTooltip:AddLine("Click: interrupt your focus if it is an enemy, otherwise your target. Your target stays the same.", 1, 1, 1, true)
		GameTooltip:AddLine("Lights up when your target or focus casts something you can interrupt.", 0.7, 0.7, 0.7, true)
		GameTooltip:Show()
	end)
	kick:SetScript("OnLeave", function() GameTooltip:Hide() end)
	kick:SetAlpha(0)
	kick:Hide()
end

-- Who a click would interrupt, and is that unit casting something stoppable?
local function kickWanted()
	local focusOK = ME.Bool(UnitExists("focus")) and ME.Bool(UnitCanAttack("player", "focus"))
		and not ME.Bool(UnitIsDead("focus"))
	if focusOK then return ME.Kickable("focus"), "focus" end
	return S.hasTarget and ME.Kickable("target"), "target"
end

local function renderKick()
	if not kick then return end
	if not kickOn() then kick:SetAlpha(0) return end
	if ME.demo or not S.inCombat then
		-- Shown out of combat only while frames are unlocked or in the demo.
		kick:SetAlpha(kick:IsShown() and 1 or 0)
		kick.label:SetText("Kick")
		kick.pulse:Stop()
	else
		local want, who = kickWanted()
		if want then
			kick:SetAlpha(1)
			kick.label:SetText("|cff66ccffKick " .. who .. "|r")
			kick.border:SetColor(0.4, 0.8, 1, 1)
			if not kick.pulse:IsPlaying() then kick.pulse:Play() end
		else
			-- Faint while idle: still visible, so no clickable spot is hidden.
			kick:SetAlpha(0.3)
			kick.label:SetText("")
			kick.border:SetColor(0.3, 0.3, 0.3, 1)
			kick.pulse:Stop()
		end
	end
	FX.SetSpellCooldown(kick, ME.Spell("Counterspell"), true)
	kick.key:SetText(bindingText("CLICK MageEverythingCounterspell:LeftButton") or "")
end

local function syncKickShown()
	if InCombatLockdown() or not kick then return end
	local want = kickOn() and (ME.demo or not ME.db.locked)
	kick:SetShown(want and true or false)
end

function Kick:OnLogin()
	buildKick()
	kick.tex:SetTexture(ME.SpellIcon("Counterspell"))
	writeKickMacro()
	ME:On("PLAYER_REGEN_DISABLED", function()
		-- The last moment a secure button may be shown before the fight.
		if kickOn() then kick:Show() end
	end)
	ME:On("PLAYER_REGEN_ENABLED", function()
		writeKickMacro()
		syncKickShown()
	end)
	ME:Listen("SPELLS_UPDATED", function()
		kick.tex:SetTexture(ME.SpellIcon("Counterspell"))
		writeKickMacro()
		syncKickShown()
	end)
	ME:Listen("LOCK_CHANGED", syncKickShown)
	ME:Listen("DEMO", syncKickShown)
	ME.NewTicker(0.2, function() ME.Call("counterspell button", renderKick) end)
	syncKickShown()
end

function Kick:ApplySettings()
	writeKickMacro()
	syncKickShown()
end
