-- MageEverything: action buttons still on an old spell rank.
--
-- After you train a new rank, buttons on your action bars keep the rank
-- they had. Out of combat (after training, learning a spell, or logging
-- in) the bars are checked; if any button casts a lower rank than you
-- know, a small window lists them with "Update all". Nothing changes until
-- you click it. A button you keep on a low rank on purpose (a cheap rank-1
-- Frostbolt to slow, say) can be marked "Keep" and is never offered again.
--
-- Other addons do the same job. So two popups never ask about the same
-- buttons, the setting has three choices:
--   Auto     (default) checks only when no other rank checker is active:
--            OneForAll's low-rank check, Nova Spell Rank Checker
--   Always   checks even then
--   Off
local _, ME = ...
local LR = ME:NewModule("LowRank")
local FX = ME.FX

local function db() return ME.db.lowrank end
local function G(name) return rawget(_G, name) end

LR.MODES = { "Auto", "Always", "Off" }

-- Action slots on the standard bars (1-120); with the gamepad layout on,
-- its bars use slots up to 180.
local function slots()
	local get = (G("C_CVar") and C_CVar.GetCVar) or G("GetCVar")
	return (get and ME.Try(get, "GamePadEnable") == "1") and 180 or 120
end

---------------------------------------------------------------------------
-- Other rank checkers
---------------------------------------------------------------------------
local OTHERS = { "NovaSpellRankChecker", "SpellRankChecker", "RankWatch", "LowRankWarning" }

function LR:Competitor()
	local ofa = G("OneForAll")
	local qol = type(ofa) == "table" and type(ofa.QoL) == "table" and ofa.QoL
	if qol and type(qol.Get) == "function" then
		local ok, on = pcall(qol.Get, "lowRank")
		if ok and on then return "OneForAll" end
	end
	for _, name in ipairs(OTHERS) do
		if ME.Providers and ME.Providers.Loaded(name) then return name end
	end
	return nil
end

function LR:Active()
	local mode = db().mode or 1
	if mode == 3 then return false end
	if mode == 1 and self:Competitor() then return false end
	return true
end

function LR:Describe()
	local other = self:Competitor()
	if (db().mode or 1) == 1 and other then return ("Auto: off, %s checks ranks"):format(other) end
	return LR.MODES[db().mode or 1] .. (self:Active() and ": on" or ": off")
end

---------------------------------------------------------------------------
-- Scanning
---------------------------------------------------------------------------
-- The spell on an action slot. Since the late-November client builds
-- GetActionInfo can report a spell's first rank; the action tooltip still
-- carries the real one.
local function actionSpell(slot)
	local kind, id = ME.Try(GetActionInfo, slot)
	if kind ~= "spell" or not id then return nil end
	local TI = G("C_TooltipInfo")
	local tip = TI and TI.GetAction and ME.Try(TI.GetAction, slot)
	local real = type(tip) == "table" and ME.Plain(tip.id)
	if type(real) == "number" and real > 0 then id = real end
	return id
end

local function rankOf(id)
	local sub = G("C_Spell") and C_Spell.GetSpellSubtext and ME.Plain(ME.Try(C_Spell.GetSpellSubtext, id))
	return type(sub) == "string" and tonumber(sub:match("(%d+)")) or nil
end

-- Buttons on a lower rank than you know: { slot, name, old, new, oldRank, newRank }.
function LR:Scan()
	local out = {}
	local keep = db().keep
	for slot = 1, slots() do
		local id = actionSpell(slot)
		if id and not keep[id] then
			local name = ME.Spells.SpellName(id)
			local best = name and ME.Spells.BookID(name)
			if best and best ~= id and not keep[name] then
				local oldR, newR = rankOf(id), rankOf(best)
				-- Only a real step up (both ranks known and the new one higher).
				if oldR and newR and newR > oldR then
					out[#out + 1] = { slot = slot, name = name, old = id, new = best, oldRank = oldR, newRank = newR }
				end
			end
		end
	end
	return out
end

-- Swaps the listed buttons to the new rank (out of combat only).
function LR:Update(list)
	if InCombatLockdown() then ME:Print("Spell ranks can be updated after combat.") return 0 end
	local pickup = (G("C_Spell") and C_Spell.PickupSpell) or G("PickupSpell")
	if not (pickup and G("PlaceAction")) then return 0 end
	local n = 0
	for _, e in ipairs(list or self:Scan()) do
		if actionSpell(e.slot) == e.old and pcall(pickup, e.new) then
			pcall(PlaceAction, e.slot)
			if G("ClearCursor") then ClearCursor() end
			n = n + 1
		end
	end
	if n > 0 then ME:Print(("Updated %d action button%s to your newest rank."):format(n, n == 1 and "" or "s")) end
	return n
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local win
local ROWS = 8

local function build()
	win = CreateFrame("Frame", "MageEverythingLowRank", UIParent)
	win:SetSize(330, 70 + ROWS * 20)
	win:SetPoint("CENTER", 0, 120)
	win:SetFrameStrata("DIALOG")
	win:SetClampedToScreen(true)
	win:EnableMouse(true)
	win:SetMovable(true)
	win:RegisterForDrag("LeftButton")
	win:SetScript("OnDragStart", win.StartMoving)
	win:SetScript("OnDragStop", win.StopMovingOrSizing)
	if UISpecialFrames then table.insert(UISpecialFrames, "MageEverythingLowRank") end
	local bg = win:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.035, 0.04, 0.085, 0.97)
	FX.Border(win, 1, 0.41, 0.8, 0.94, 1)
	local icon = win:CreateTexture(nil, "ARTWORK")
	icon:SetSize(16, 16)
	icon:SetPoint("TOPLEFT", 8, -7)
	icon:SetTexture(ME.ICON or "Interface\\Icons\\INV_Misc_Book_09")
	win.title = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	win.title:SetPoint("LEFT", icon, "RIGHT", 6, 0)
	win.rows = {}
	for i = 1, ROWS do
		local r = CreateFrame("Frame", nil, win)
		r:SetSize(314, 18)
		r:SetPoint("TOPLEFT", 8, -28 - (i - 1) * 20)
		r.icon = r:CreateTexture(nil, "ARTWORK")
		r.icon:SetSize(16, 16)
		r.icon:SetPoint("LEFT")
		r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
		r.keep = CreateFrame("Button", nil, r)
		r.keep:SetSize(44, 16)
		r.keep:SetPoint("RIGHT")
		r.keep.bg = r.keep:CreateTexture(nil, "BACKGROUND")
		r.keep.bg:SetAllPoints()
		r.keep.bg:SetColorTexture(0.15, 0.15, 0.22, 1)
		r.keep.text = r.keep:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		r.keep.text:SetPoint("CENTER")
		r.keep.text:SetText("Keep")
		r.keep:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText("Keep this rank", 1, 1, 1)
			GameTooltip:AddLine("Never offer to change buttons with this rank again.", nil, nil, nil, true)
			GameTooltip:Show()
		end)
		r.keep:SetScript("OnLeave", function() GameTooltip:Hide() end)
		win.rows[i] = r
	end
	local function button(text, x, onClick)
		local b = CreateFrame("Button", nil, win)
		b:SetSize(100, 22)
		b:SetPoint("BOTTOMLEFT", x, 8)
		local bbg = b:CreateTexture(nil, "BACKGROUND")
		bbg:SetAllPoints()
		bbg:SetColorTexture(0.12, 0.12, 0.18, 0.95)
		FX.Border(b, 1, 0.41, 0.8, 0.94, 1)
		local t = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		t:SetPoint("CENTER")
		t:SetText(text)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(1, 1, 1, 0.1)
		b:SetScript("OnClick", onClick)
		return b
	end
	button("Update all", 8, function()
		LR:Update(win.list)
		win:Hide()
	end)
	button("Not now", 114, function()
		-- Not asked again about these same buttons until something changes.
		LR.snoozed = LR.Signature(win.list)
		win:Hide()
	end)
	win:Hide()
end

function LR:Show(list)
	if not win then build() end
	win.list = list
	win.title:SetText(("%d button%s on an old rank"):format(#list, #list == 1 and "" or "s"))
	for i, r in ipairs(win.rows) do
		local e = list[i]
		if e then
			r.icon:SetTexture(ME.Try(C_Spell.GetSpellTexture, e.new) or "Interface\\Icons\\INV_Misc_QuestionMark")
			r.text:SetText(("%s  |cffff8866rank %d|r -> |cff4dff66rank %d|r"):format(e.name, e.oldRank, e.newRank))
			r.keep:SetScript("OnClick", function()
				db().keep[e.old] = true
				local rest = {}
				for _, x in ipairs(win.list) do if x.old ~= e.old then rest[#rest + 1] = x end end
				if #rest > 0 then LR:Show(rest) else win:Hide() end
			end)
			r:Show()
		else
			r:Hide()
		end
	end
	if #list > ROWS then win.title:SetText(win.title:GetText() .. (" (showing %d)"):format(ROWS)) end
	win:Show()
end

function LR.Signature(list)
	local parts = {}
	for _, e in ipairs(list) do parts[#parts + 1] = e.slot .. ":" .. e.old .. ">" .. e.new end
	return table.concat(parts, ",")
end

-- Checks now (out of combat), and offers the update when needed.
-- quiet: an automatic check (stays silent when all is fine, and does not
-- ask again about buttons you said "Not now" to).
function LR:Check(quiet)
	if InCombatLockdown() then return end
	if quiet and not self:Active() then return end
	local list = self:Scan()
	if #list > 0 then
		if quiet and LR.Signature(list) == LR.snoozed then return end
		self:Show(list)
	elseif not quiet then
		ME:Print("Every action button is on your newest rank.")
	end
end

local pending
local function soon(delay)
	if pending then return end
	pending = true
	C_Timer.After(delay or 4, function()
		pending = false
		if InCombatLockdown() then ME:AfterCombat(function() LR:Check(true) end) else LR:Check(true) end
	end)
end

function LR:OnLogin()
	local d = db()
	d.keep = d.keep or {}
	ME:Listen("SPELLS_UPDATED", function() soon(4) end)
	ME:On("TRAINER_CLOSED", function() soon(1) end)
	ME:On("PLAYER_LEVEL_UP", function() soon(6) end)
	C_Timer.After(10, function() soon(0.1) end)
end
