-- ClassEverything: out-of-combat reminders you can click to fix.
-- Each reminder is a secure button, so clicking it casts the spell. Secure
-- buttons may only be changed out of combat, so the row is rebuilt only then
-- and hidden the moment combat starts.
local _, ME = ...
local Rem = ME:NewModule("Reminders")
local FX = ME.FX

local root
local buttons = {}
local SIZE = 38
local GAP = 8 -- between reminder slots

-- (Conjured food and drink: made by a mage, used by anyone who has some.)
local function itemCount(id)
	local n = C_Item and C_Item.GetItemCount and ME.Try(C_Item.GetItemCount, id)
	return ME.Plain(n, 0) or 0
end

-- Conjured water, one item per Conjure Water rank (Forever 1.60.1 data).
local WATER = { 5350, 2288, 2136, 3772, 8077, 8078, 8079, 231778 }

local function manaFraction()
	local cur, max = ME.Plain(UnitPower("player", 0)), ME.Plain(UnitPowerMax("player", 0))
	if cur and max and max > 0 then return cur / max end
end

-- Returns a list of { key, label, unit, clickable }.
-- Conjured food, one item per Conjure Food rank.
local FOOD = { 5349, 1113, 1114, 1487, 8075, 8076, 22895 }

-- Highest-rank item from a list that is in the bags.
local function bestItem(ids)
	for i = #ids, 1, -1 do
		if itemCount(ids[i]) > 0 then return ids[i] end
	end
end

local function healthFraction()
	local cur, max = ME.Plain(UnitHealth("player")), ME.Plain(UnitHealthMax("player"))
	if cur and max and max > 0 then return cur / max end
end

-- When the player last left combat, revived or logged in.
local lastHurtAt = 0

-- Each part of the check is timed on its own (/ce perf names the slow one).
local clock = rawget(_G, "debugprofilestop")
local function lap(label, t0)
	if not t0 then return nil end
	local t = clock()
	ME.PerfNote(label, t - t0)
	return t
end

-- What the class part adds (Mage: MageReminders.lua), each called with the
-- list and the settings: first(list, db, lap) at the start of the row,
-- second(list, db, lap) after the wand, last(list, db, mounted) before drink
-- and eat. first may return a line for the Drink tooltip. samples: demo row.
-- ready() is a number that changes when the row has to be built again.
Rem.class = {}

-- Classes that shoot a wand.
local WANDS = { MAGE = true, PRIEST = true, WARLOCK = true }

-- Returns a list of reminders. Each has: key (spell key for the icon),
-- label, and one of: nothing (click casts the spell), item = id (click uses
-- the item), info = true (not clickable; with click = a button of the game's,
-- a click presses that one). `tip` adds tooltip lines, `title` heads them.
local function evaluate()
	local db = ME.db.reminders
	local list = {}
	if not db.enabled then return list end
	if ME.demo then
		-- Samples only: marked as info so clicking them does nothing.
		for _, s in ipairs(Rem.class.samples or { { "Shoot", "Drink", "Interface\\Icons\\INV_Drink_07" }, { "Shoot", "Eat", "Interface\\Icons\\INV_Misc_Food_11" },
			{ "Shoot", "XP food", "Interface\\Icons\\INV_Misc_Food_15" } }) do
			list[#list + 1] = { key = s[1], label = s[2], icon = s[3], info = true }
		end
		return list
	end

	local class = Rem.class
	local t0 = clock and clock()
	local drinkNote
	if class.first then drinkNote, t0 = class.first(list, db, lap, t0) end
	local water, food = bestItem(WATER), bestItem(FOOD)
	if db.wand and WANDS[ME.class] and (UnitLevel("player") or 1) >= 5 and not ME.HasWand() then
		list[#list + 1] = { key = "Shoot", label = "No wand", info = true, icon = "Interface\\Icons\\INV_Wand_01",
			tip = { "No wand equipped.", "A wand finishes low enemies for free and keeps you fighting when out of mana." } }
	end

	if class.second then t0 = class.second(list, db, lap, t0) end
	-- A talent point waiting, and XP buffs you own but are not using.
	if ME.TalentGuide then ME.TalentGuide:Reminder(list) end
	t0 = lap("reminders: talents", t0)
	if ME.XPBuffs then ME.XPBuffs:Reminders(list) end
	t0 = lap("reminders: XP buffs", t0)
	-- Drink / eat buttons go last so the row does not shift. This client
	-- hides health and mana from addons even out of combat, so the buttons
	-- are always in the row and the game fades them in only when you are low.
	local mounted = ME.Bool(IsMounted())
	if class.last then class.last(list, db, mounted) end
	if db.drink and water and not mounted and (ME.Plain(UnitPowerMax("player", 0)) or 1) > 0 then
		local low = ME.ManaBelow(db.drinkAt)
		if low == true then
			-- Proven low from spell costs: a normal, fully visible button.
			list[#list + 1] = { key = "ConjureWater", label = "Drink", item = water, tip = { "Click to drink.",
				drinkNote } }
		elseif low == nil then
			-- Cannot be worked out: fall back to the fade-in button.
			list[#list + 1] = { key = "ConjureWater", label = "Drink", item = water, need = "mana",
				tip = { "Click to drink.", drinkNote } }
		end
	end
	t0 = lap("reminders: drink", t0)
	-- Healing buttons. Health is hidden from addons, so these can only be
	-- faded in by the game, and an invisible button still takes clicks. To
	-- keep that from mattering they exist only for a short while after a
	-- fight (or after reviving / logging in) and are removed entirely after.
	local healing = (GetTime() - lastHurtAt) < (db.healWindow or 30)
	-- Undead: Cannibalize is a free heal when a corpse is nearby.
	-- It needs a humanoid or undead corpse within 5 yards: shown only while
	-- you target such a corpse in range (or one whose type the game hides).
	local corpse = db.cannibalize and not mounted and ME.Known("Cannibalize") and ME.CannibalizeCorpse()
	if healing and corpse ~= false and corpse ~= nil and ME.Ready("Cannibalize") then
		list[#list + 1] = { key = "Cannibalize", label = "Cannibalize", need = "health",
			tip = { "Click to Cannibalize your targeted corpse." } }
	elseif healing and corpse == nil and db.cannibalize and ME.Known("Cannibalize") and ME.Ready("Cannibalize")
		and ME.Bool(UnitIsDead("target")) then
		list[#list + 1] = { key = "Cannibalize", label = "Cannibalize?", need = "health",
			tip = { "Click to Cannibalize.", "The game hides this corpse's type: it only works on humanoids and undead." } }
	end
	if healing and db.eat and food and not mounted then
		list[#list + 1] = { key = "ConjureFood", label = "Eat", item = food, need = "health",
			tip = { "Click to eat." } }
	end
	lap("reminders: eat", t0)
	return list
end

-- Threshold curves: 1 below the threshold, 0 above it.
local curves = {}
local function needCurve(threshold)
	if not (C_CurveUtil and C_CurveUtil.CreateCurve) then return nil end
	local c = curves[threshold]
	if not c then
		c = C_CurveUtil.CreateCurve()
		if Enum.LuaCurveType and c.SetType then c:SetType(Enum.LuaCurveType.Step) end
		c:AddPoint(0, 1)
		c:AddPoint(threshold, 0)
		c:AddPoint(1, 0)
		curves[threshold] = c
	end
	return c
end

-- Shows a drink / eat button only when mana or health is low. The value
-- itself is hidden from addons, so the game sets the button's opacity from
-- a threshold curve: fully visible below the threshold, invisible above it.
-- Sets a region's opacity from the hidden health or mana value: fully
-- visible below the threshold, invisible above it.
local function applyNeed(region, need)
	local db = ME.db.reminders
	local done = false
	if need == "mana" and UnitPowerPercent then
		local curve = needCurve(db.drinkAt)
		local mana = Enum.PowerType and Enum.PowerType.Mana or 0
		if curve then done = pcall(function() region:SetAlpha(UnitPowerPercent("player", mana, false, curve)) end) end
	elseif need == "health" and UnitHealthPercent then
		local curve = needCurve(db.eatAt)
		if curve then done = pcall(function() region:SetAlpha(UnitHealthPercent("player", true, curve)) end) end
	end
	if not done then
		-- Clients where the values are readable.
		local f = (need == "mana") and manaFraction() or healthFraction()
		local limit = (need == "mana") and db.drinkAt or db.eatAt
		region:SetAlpha((f and f < limit) and 1 or 0)
	end
end

local function updateNeed(b) applyNeed(b, b.need) end

-- Tooltip for the fade-in buttons. It is a private frame so that it can be
-- faded by the same curve as its button: when the button is invisible, so
-- is its tooltip.
local needTip
local function showNeedTip(b)
	if not needTip then
		needTip = CreateFrame("Frame", nil, UIParent)
		needTip:SetFrameStrata("TOOLTIP")
		local bg = needTip:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0.03, 0.03, 0.08, 0.95)
		FX.Border(needTip, 1, 0.5, 0.5, 0.6, 1)
		needTip.title = needTip:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		needTip.title:SetPoint("TOPLEFT", 8, -7)
		needTip.body = needTip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		needTip.body:SetPoint("TOPLEFT", needTip.title, "BOTTOMLEFT", 0, -4)
		needTip.body:SetJustifyH("LEFT")
		needTip.body:SetWidth(210)
	end
	needTip.title:SetText(b.title or "")
	needTip.body:SetText(table.concat((b.tipFn and b.tipFn()) or b.tipLines or {}, "\n"))
	needTip:SetSize(226, 26 + (ME.Plain(needTip.body:GetStringHeight(), 14) or 14))
	needTip:ClearAllPoints()
	needTip:SetPoint("BOTTOM", b, "TOP", 0, 6)
	needTip.owner = b
	applyNeed(needTip, b.need)
	needTip:Show()
end

local function acquire(i)
	local b = buttons[i]
	if b then return b end
	b = CreateFrame("Button", "ClassEverythingReminder" .. i, root, "SecureActionButtonTemplate")
	b:SetSize(SIZE, SIZE)
	ME.SecureClicks(b)
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetPoint("TOPLEFT", -2, 2)
	bg:SetPoint("BOTTOMRIGHT", 2, -2)
	bg:SetColorTexture(1, 0.82, 0.1, 0.9)
	b.bg = bg
	b.pulse = FX.Pulse(bg, 1, 0.25, 0.7)
	b.tex = b:CreateTexture(nil, "ARTWORK")
	b.tex:SetAllPoints()
	b.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	b.label:SetPoint("TOP", b, "BOTTOM", 0, -2)
	b:SetScript("OnEnter", function(self)
		if self.need and not ME.demo then
			showNeedTip(self)
			return
		end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(self.title or "")
		if ME.demo then
			GameTooltip:AddLine("Sample reminder (demo mode).", 1, 1, 1)
		elseif self.tipFn or self.tipLines then
			for _, line in ipairs((self.tipFn and self.tipFn()) or self.tipLines) do GameTooltip:AddLine(line, 1, 1, 1, true) end
		else
			GameTooltip:AddLine("Click to cast.", 1, 1, 1)
		end
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function()
		GameTooltip:Hide()
		if needTip then needTip:Hide() end
	end)
	b:Hide()
	buttons[i] = b
	return b
end

function Rem:Update()
	if not root or InCombatLockdown() then return end
	local resting = ME.Bool(UnitIsDeadOrGhost("player")) or ME.Bool(UnitOnTaxi("player"))
	local list = resting and {} or evaluate()
	-- Each reminder gets a slot as wide as its icon or its caption, whichever
	-- is wider, so long captions ("Cannibalize", "Reagents") never run together.
	local x = 0
	for i, item in ipairs(list) do
		local b = acquire(i)
		b.info = item.info
		b.tipLines, b.tipFn = item.tip, item.tipFn
		b.title = item.title or item.item and item.label or (item.info and item.label or ME.SpellLabel(item.key))
		b.tex:SetTexture(item.icon or (item.item and ME.SpellIcon("item:" .. item.item)) or ME.SpellIcon(item.key))
		b.label:SetText(item.label)
		local slot = math.max(SIZE, math.ceil(ME.Plain(b.label:GetStringWidth()) or 0) + 4)
		b:ClearAllPoints()
		b:SetPoint("LEFT", root, "LEFT", x + (slot - SIZE) / 2, 0)
		x = x + slot + GAP
		-- Secure attributes: exactly one action (spell, item or none).
		b:SetAttribute("useOnKeyDown", false)
		b:SetAttribute("spell", nil)
		b:SetAttribute("item", nil)
		b:SetAttribute("unit", nil)
		b:SetAttribute("clickbutton", nil)
		if item.click then
			b:SetAttribute("type", "click")
			b:SetAttribute("clickbutton", item.click)
		elseif item.info then
			b:SetAttribute("type", nil)
		elseif item.item then
			b:SetAttribute("type", "item")
			b:SetAttribute("item", "item:" .. item.item)
		else
			b:SetAttribute("type", "spell")
			-- By name, as Polestar's working buttons do: the highest rank.
			b:SetAttribute("spell", ME.SpellLabel(item.key))
			b:SetAttribute("unit", item.unit)
		end
		b:Show()
		b.need = item.need
		if item.need then
			b.pulse:Stop()
			if item.need == "mana" then b.bg:SetColorTexture(0.3, 0.6, 1, 1) else b.bg:SetColorTexture(0.3, 0.9, 0.4, 1) end
			b.bg:SetAlpha(1)
			updateNeed(b)
		else
			b:SetAlpha(1)
			b.bg:SetColorTexture(1, 0.82, 0.1, 0.9)
			b.bg:SetAlpha(1)
			if not b.pulse:IsPlaying() then b.pulse:Play() end
		end
	end
	if needTip then needTip:Hide() end
	for i = #list + 1, #buttons do
		buttons[i]:Hide()
		buttons[i].pulse:Stop()
	end
	root:SetWidth(math.max(SIZE, x - GAP))
end

function Rem:OnLogin()
	root = CreateFrame("Frame", "ClassEverythingReminders", UIParent)
	root:SetSize(SIZE, SIZE)
	ME:MakeMovable(root, "reminders", "Reminders", "CENTER", 0, 230)

	local pending
	local function queue()
		if pending then return end
		pending = true
		ME.After(0.4, function()
			pending = false
			Rem:Update()
		end)
	end
	Rem.Queue = queue
	function Rem.LastHurt() return lastHurtAt end

	-- Hide before combat lockdown begins (this event fires just before it).
	ME:On("PLAYER_REGEN_DISABLED", function()
		for _, b in ipairs(buttons) do b:Hide() end
	end)
	-- The healing buttons last a short while after a fight: one more
	-- refresh when that time is up takes them away.
	local function healingOver()
		if GetTime() - lastHurtAt >= (ME.db.reminders.healWindow or 30) then queue() end
	end
	local function hurt()
		lastHurtAt = GetTime()
		queue()
		ME.After((ME.db.reminders.healWindow or 30) + 0.5, healingOver)
	end
	lastHurtAt = GetTime()
	ME.After((ME.db.reminders.healWindow or 30) + 0.5, healingOver)
	-- Flight paths start and end.
	ME:On("PLAYER_CONTROL_LOST", queue)
	ME:On("PLAYER_CONTROL_GAINED", queue)
	ME:On("PLAYER_REGEN_ENABLED", hurt)
	ME:On("PLAYER_UNGHOST", hurt)
	ME:On("PLAYER_ALIVE", hurt)
	ME:On("UNIT_AURA", function(unit) if unit == "player" then queue() end end)
	ME:On("BAG_UPDATE_DELAYED", queue)
	ME:On("PLAYER_ENTERING_WORLD", queue)
	ME:On("PLAYER_ALIVE", queue)
	ME:On("PLAYER_UNGHOST", queue)
	ME:Listen("SPELLS_UPDATED", queue)
	ME:Listen("DEMO", function(on, fromCombat)
		if fromCombat then
			for _, b in ipairs(buttons) do b:Hide() end
		else
			Rem:Update()
		end
	end)
	ME:On("PLAYER_EQUIPMENT_CHANGED", queue)
	ME:On("PLAYER_TARGET_CHANGED", queue)
	-- These two fire several times a second while you cast. Of what they
	-- tell, the row only shows whether Evocation (or Cannibalize) is ready
	-- and whether you are low on mana, so it refreshes only when one of
	-- those changes.
	local lastSig
	local function spellsChanged()
		if InCombatLockdown() then lastSig = nil return end
		local db = ME.db.reminders
		local evo = Rem.class.ready and Rem.class.ready() or 0
		local can = db.cannibalize and ME.Known("Cannibalize") and ME.Ready("Cannibalize") or false
		local low = db.drink and ME.ManaBelow(db.drinkAt)
		local sig = evo * 16 + (can and 2 or 0) + (low == true and 4 or low == nil and 8 or 0)
		if sig ~= lastSig then
			lastSig = sig
			queue()
		end
	end
	ME:On("SPELL_UPDATE_COOLDOWN", spellsChanged)
	ME:On("SPELL_UPDATE_USABLE", spellsChanged) -- mana crossing a spell's cost
	ME:On("CVAR_UPDATE", queue)
	ME:On("PLAYER_LEVEL_UP", queue)
	ME:On("GROUP_ROSTER_UPDATE", queue)

	-- Everything else in the row changes with an event; only the range to a
	-- corpse you could Cannibalize changes as you move, so the row is
	-- checked every second only while such a corpse is targeted.
	ME.NewTicker(1, function()
		local db = ME.db.reminders
		if db.cannibalize and ME.Known("Cannibalize") and ME.Bool(UnitIsDead("target")) then queue() end
	end)
	-- Keep the drink / eat glow in step with health and mana.
	ME.NewTicker(0.5, function()
		if InCombatLockdown() then return end
		for _, b in ipairs(buttons) do
			if b.need and b:IsShown() then updateNeed(b) end
		end
		if needTip and needTip:IsShown() and needTip.owner then
			applyNeed(needTip, needTip.owner.need)
		end
	end)
	queue()
end
