-- MageEverything: out-of-combat reminders you can click to fix.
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

local function itemCount(id)
	local n = C_Item and C_Item.GetItemCount and ME.Try(C_Item.GetItemCount, id)
	return ME.Plain(n, 0) or 0
end

-- Conjured water, one item per Conjure Water rank (Forever 1.60.1 data).
local WATER = { 5350, 2288, 2136, 3772, 8077, 8078, 8079, 231778 }

-- Conjure Water / Food spell IDs by rank: rank n makes WATER[n] / FOOD[n].
local WATER_RANKS = { 5504, 5505, 5506, 6127, 10138, 10139, 10140 }
local FOOD_RANKS = { 587, 597, 990, 6129, 10144, 10145, 28612 }

-- Highest rank of a conjure spell the player knows (nil: unknown variant).
local function rankOf(key, ranks)
	local id = ME.Spell(key)
	if not id then return nil end
	for i, r in ipairs(ranks) do
		if r == id then return i end
	end
end

-- Conjured stock: total, how many are of the rank you make now, how many
-- are older ranks, and that rank.
local function stock(items, key, ranks)
	local rank = rankOf(key, ranks)
	local total, cur, old = 0, 0, 0
	for i, id in ipairs(items) do
		local n = itemCount(id)
		total = total + n
		if rank and i == rank then cur = cur + n elseif rank and i < rank then old = old + n end
	end
	return total, cur, old, rank
end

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

-- A curse on the player (auras are readable out of combat).
local function cursed()
	if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return false end
	for i = 1, 40 do
		local aura = ME.Try(C_UnitAuras.GetAuraDataByIndex, "player", i, "HARMFUL")
		if type(aura) ~= "table" then break end
		if ME.Plain(aura.dispelName) == "Curse" then return true end
	end
	return false
end

-- When the player last left combat, revived or logged in.
local lastHurtAt = 0

-- Someone in the group asked for water or food (or ran low on mana): carry
-- more for a while. Only raises the stock the reminder asks for.
local wantedUntil, wantedWhy = 0, nil
local WANTED_FOR = 120

local inDungeon = ME.InDungeon

-- A party member who uses mana and is low on it (out of combat only; the
-- values can be hidden, and then nobody counts as low).
local function partyLowOnMana()
	if not ME.Bool(IsInGroup and IsInGroup()) then return nil end
	for _, unit in ipairs(ME.GroupUnits()) do
		if ME.Bool(UnitExists(unit)) and not ME.Bool(UnitIsDeadOrGhost(unit)) and ME.Plain((UnitPowerType(unit))) == 0 then
			local cur, max = ME.Plain(UnitPower(unit, 0)), ME.Plain(UnitPowerMax(unit, 0))
			if type(cur) == "number" and type(max) == "number" and max > 0 and cur / max < 0.3 then
				return ME.Plain((UnitName(unit))) or "A party member"
			end
		end
	end
end

-- How much more to carry than usual, and why (nil: the normal amount).
local function groupNeed(db)
	if db.groupStock == false then return 1 end
	if inDungeon() then return 2, "You are in a dungeon: the reminder asks for twice the usual." end
	if GetTime() < wantedUntil and wantedWhy then return 2, wantedWhy end
	local name = partyLowOnMana()
	if name then return 2, name .. " is low on mana and may ask for water." end
	return 1
end

-- Conjure reminder for water or food: low stock, or stock of an old rank.
local function conjureReminder(list, db, key, items, ranks, label, noun, low, why)
	if not ME.Known(key) then return end
	local total, cur, old, rank = stock(items, key, ranks)
	if total < low then
		local tip = { ("You carry %d %s. This shows when you have fewer than %d."):format(total, noun, low) }
		if why then tip[#tip + 1] = why end
		tip[#tip + 1] = "Click to conjure."
		list[#list + 1] = { key = key, label = total > 0 and ("%s (%d)"):format(label, total) or label, tip = tip }
	elseif db.oldRank ~= false and rank and old > 0 and cur < low then
		list[#list + 1] = { key = key, label = "New " .. noun, tip = {
			("Your %s is from an older rank. %s (Rank %d) makes better %s: conjure fresh, the old ones can go."):format(
				noun, ME.SpellLabel(key), rank, noun),
			"Click to conjure." } }
	end
end

-- An enemy you are about to fight: a living hostile target.
local function aboutToFight()
	return ME.Bool(UnitExists("target")) and ME.Bool(UnitCanAttack("player", "target"))
		and not ME.Bool(UnitIsDead("target"))
end

-- Tooltip of the trainer reminder, built when it is pointed at.
local function trainerTip()
	local missing = ME.Training:Missing()
	local tip = { "Available at the mage trainer:" }
	for i = 1, math.min(#missing, 12) do
		tip[#tip + 1] = (missing[i].isNew and "|cff55ff55New:|r " or "") .. ME.Training:Describe(missing[i])
	end
	if #missing > 12 then tip[#tip + 1] = ("...and %d more"):format(#missing - 12) end
	-- Spells from books are not counted: the trainer cannot clear them.
	for _, b in ipairs(ME.Training.Books and ME.Training:Books() or {}) do
		tip[#tip + 1] = "|cff888888Not at the trainer:|r " .. ME.Training:DescribeBook(b)
	end
	-- What it costs, from What's Training? when installed.
	local wt = ME.Providers and ME.Providers:Training()
	if wt then
		local gold = GetMoney() or 0
		if wt.nowCost > 0 then
			tip[#tip + 1] = ("Cost now: %s (you have %s)%s"):format(ME.Value.Money(wt.nowCost), ME.Value.Money(gold),
				gold < wt.nowCost and "  |cffff6655short|r" or "")
		end
		if #wt.next > 0 then
			tip[#tip + 1] = ("Next level: %d more, %s"):format(#wt.next, ME.Value.Money(wt.nextCost))
		end
	end
	return tip
end
Rem.TrainerTip = trainerTip

-- Each part of the check is timed on its own (/mage perf names the slow one).
local clock = rawget(_G, "debugprofilestop")
local function lap(label, t0)
	if not t0 then return nil end
	local t = clock()
	ME.PerfNote(label, t - t0)
	return t
end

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
		for _, s in ipairs({ { "ArcaneIntellect", "Intellect" }, { "IceArmor", "Armor" }, { "ConjureWater", "Water" },
			{ "ConjureManaRuby", "Mana gem" }, { "ConjureFood", "Eat" }, { "Polymorph", "Trainer (3)", "Interface\\Icons\\INV_Misc_Book_09" } }) do
			list[#list + 1] = { key = s[1], label = s[2], icon = s[3], info = true }
		end
		return list
	end

	local t0 = clock and clock()
	if db.curse and ME.Known("RemoveCurse") and cursed() then
		list[#list + 1] = { key = "RemoveCurse", label = "Curse", unit = "player" }
	end
	if db.intellect and ME.HasBuff("ArcaneIntellect") == false and ME.HasBuff("ArcaneBrilliance") == false then
		local key = ME.FirstKnown("ArcaneIntellect")
		if key then list[#list + 1] = { key = key, label = "Intellect", unit = "player" } end
	end
	if db.armor and ME.HasBuff("IceArmor") == false and ME.HasBuff("FrostArmor") == false
		and ME.HasBuff("MageArmor") == false then
		local key = ME.FirstKnown("IceArmor", "FrostArmor", "MageArmor")
		if key then list[#list + 1] = { key = key, label = "Armor" } end
	end

	t0 = lap("reminders: buffs", t0)
	-- Party members without Intellect or with a curse.
	if ME.Group then ME.Group:Reminders(list) end
	t0 = lap("reminders: group", t0)

	local water, food = bestItem(WATER), bestItem(FOOD)
	local gemsMissing = 0
	if db.conjure then
		-- Low stock, not only none: more in a dungeon or when the group needs it.
		local more, why = groupNeed(db)
		conjureReminder(list, db, "ConjureWater", WATER, WATER_RANKS, "Water", "water",
			(tonumber(db.waterLow) or 10) * more, why)
		conjureReminder(list, db, "ConjureFood", FOOD, FOOD_RANKS, "Food", "food",
			(tonumber(db.foodLow) or 10) * more, why)
	end
	t0 = lap("reminders: conjure", t0)
	if db.gem then
		if db.gemAll ~= false then
			-- One of each gem can be carried: remind for every known one missing.
			local missing = ME.Gems:List().missing
			for _, g in ipairs(missing) do
				list[#list + 1] = { key = g.key, label = #missing == 1 and "Mana gem" or g.name,
					tip = { ("You have no Mana %s. You can carry one of each gem you know."):format(g.name),
						("It gives %d-%d mana in a fight and costs %d to conjure: do it before you drink."):format(g.least, g.most, g.cost),
						"Click to conjure." } }
			end
			gemsMissing = #missing
		else
			local l = ME.Gems:List()
			if l.known[1] and #l.carried == 0 then list[#list + 1] = { key = l.known[1].key, label = "Mana gem" } end
		end
	end

	t0 = lap("reminders: gems", t0)
	if db.wand and (UnitLevel("player") or 1) >= 5 and not ME.HasWand() then
		list[#list + 1] = { key = "Shoot", label = "No wand", info = true, icon = "Interface\\Icons\\INV_Wand_01",
			tip = { "No wand equipped.", "A wand finishes low enemies for free and keeps you fighting when out of mana." } }
	end

	-- Enemy counting (for AoE suggestions) relies on enemy nameplates.
	if db.nameplates and ME.EnemyNameplatesOff() then
		list[#list + 1] = { key = "ArcaneExplosion", label = "Nameplates", info = true,
			tip = { "Enemy nameplates are turned off.", "The addon counts enemies by their nameplates, so AoE suggestions "
				.. "will not appear. Turn them on in the game's Nameplates options (default key: V)." } }
	end

	-- Reagents for spells you know that have run out.
	if ME.db.reagents.warn and ME.Reagents then
		local low = ME.Reagents:Low()
		if #low > 0 then
			local tip = { "Out of reagents:" }
			for _, item in ipairs(low) do
				tip[#tip + 1] = ("%s: %d  |cff888888(%s)|r"):format(item.name, item.have, item.reagent.use)
			end
			tip[#tip + 1] = "Sold by reagent vendors."
			list[#list + 1] = { key = "SlowFall", label = "Reagents", info = true,
				icon = "Interface\\Icons\\INV_Misc_Rune_06", tip = tip }
		end
	end

	t0 = lap("reminders: wand, plates, reagents", t0)
	if db.trainer and ME.Training then
		local missing = ME.Training:Missing()
		if #missing > 0 then
			-- The tooltip (with What's Training?'s costs, which take it a
			-- while to work out) is only built when you point at the button.
			list[#list + 1] = { key = "Polymorph", label = ("Trainer (%d)"):format(#missing), info = true,
				icon = "Interface\\Icons\\INV_Misc_Book_09", tipFn = trainerTip }
		end
	end
	t0 = lap("reminders: trainer", t0)
	-- A talent point waiting, and XP buffs you own but are not using.
	if ME.TalentGuide then ME.TalentGuide:Reminder(list) end
	t0 = lap("reminders: talents", t0)
	if ME.XPBuffs then ME.XPBuffs:Reminders(list) end
	t0 = lap("reminders: XP buffs", t0)
	-- Drink / eat buttons go last so the row does not shift. This client
	-- hides health and mana from addons even out of combat, so the buttons
	-- are always in the row and the game fades them in only when you are low.
	local mounted = ME.Bool(IsMounted())
	-- Evocation instead of drinking: ready, low on mana, nothing to fight.
	-- (Reminders are only built out of combat; checked again to be sure.)
	if db.evocate ~= false and not mounted and ME.Known("Evocation") and not InCombatLockdown()
		and not ME.Bool(UnitAffectingCombat("player")) and not aboutToFight() and ME.Ready("Evocation") then
		local low = ME.ManaBelow(db.drinkAt)
		local tip = { "Evocation is ready: channel it instead of drinking.", "It saves your water and is back before you run low again.",
			"Click to cast." }
		if low == true then
			list[#list + 1] = { key = "Evocation", label = "Evocate", tip = tip }
		elseif low == nil then
			list[#list + 1] = { key = "Evocation", label = "Evocate", need = "mana", tip = tip }
		end
	end
	if db.drink and water and not mounted then
		local low = ME.ManaBelow(db.drinkAt)
		if low == true then
			-- Proven low from spell costs: a normal, fully visible button.
			list[#list + 1] = { key = "ConjureWater", label = "Drink", item = water, tip = { "Click to drink.",
				gemsMissing > 0 and "Conjure your missing mana gems first: this drink pays for them." or nil } }
		elseif low == nil then
			-- Cannot be worked out: fall back to the fade-in button.
			list[#list + 1] = { key = "ConjureWater", label = "Drink", item = water, need = "mana",
				tip = { "Click to drink.", gemsMissing > 0 and "Conjure your missing mana gems first: this drink pays for them." or nil } }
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
	b = CreateFrame("Button", "MageEverythingReminder" .. i, root, "SecureActionButtonTemplate")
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
	root = CreateFrame("Frame", "MageEverythingReminders", UIParent)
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
		local evo = ME.Known("Evocation") and ME.Ready("Evocation") or false
		local can = db.cannibalize and ME.Known("Cannibalize") and ME.Ready("Cannibalize") or false
		local low = db.drink and ME.ManaBelow(db.drinkAt)
		local sig = (evo and 1 or 0) + (can and 2 or 0) + (low == true and 4 or low == nil and 8 or 0)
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

	-- A party member asking for water or food raises the stock asked for.
	local function onChat(text, sender, _, _, _, _, _, _, _, _, _, guid)
		local db = ME.db.reminders
		if not (db.enabled and db.conjure and db.groupStock ~= false and ME.Group and ME.Group.Request) then return end
		local what = ME.Group.Request(text)
		if what ~= "water" and what ~= "food" then return end
		if ME.FromMe(sender, guid) then return end
		local who = ME.Plain(sender) or "Someone"
		who = who:match("^[^-]+") or who
		wantedUntil, wantedWhy = GetTime() + WANTED_FOR, ("%s asked for %s."):format(who, what)
		queue()
	end
	for _, e in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_WHISPER" }) do
		ME:On(e, onChat)
	end

	-- Entering a dungeon short of water or food: one line in chat.
	local promptedFor
	local function dungeonPrompt()
		local db = ME.db.reminders
		if not inDungeon() then promptedFor = nil return end
		if not (db.enabled and db.conjure and db.groupStock ~= false) or InCombatLockdown() then return end
		local name = ME.Plain((GetInstanceInfo())) or "the dungeon"
		if promptedFor == name then return end
		promptedFor = name
		local short = {}
		if ME.Known("ConjureWater") then
			local n, want = stock(WATER, "ConjureWater", WATER_RANKS), (tonumber(db.waterLow) or 10) * 2
			if n < want then short[#short + 1] = ("%d water"):format(n) end
		end
		if ME.Known("ConjureFood") then
			local n, want = stock(FOOD, "ConjureFood", FOOD_RANKS), (tonumber(db.foodLow) or 10) * 2
			if n < want then short[#short + 1] = ("%d food"):format(n) end
		end
		if #short > 0 then
			ME:Print(("You enter %s with only %s: conjure some more before the first pull, the group will ask too."):format(
				name, table.concat(short, " and ")))
		end
	end
	local function soon() ME.After(2, function() ME.Call("dungeonPrompt", dungeonPrompt) end) end
	ME:On("PLAYER_ENTERING_WORLD", soon)
	ME:On("ZONE_CHANGED_NEW_AREA", soon)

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
