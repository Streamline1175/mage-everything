-- ClassEverything: helping your group as a mage.
--
--   * Out of combat, the reminder row gains a button per party member who
--     lacks Arcane Intellect or carries a curse you can remove (click casts
--     on them).
--   * A small decurse bar, in a group once you know Remove Curse: one row
--     per member. Debuffs you can remove show next to the name (drawn by
--     the game, so they appear in combat too); clicking the row casts
--     Remove Curse on that member.
--   * A banner when someone in your group or a whisper asks for water,
--     food or a portal.
local ME = ClassEverything
local Group = ME:NewModule("Group")
local FX = ME.FX

local function db() return ME.db.group end
local function G(name) return rawget(_G, name) end


---------------------------------------------------------------------------
-- Reading party auras (out of combat; hidden values count as "unknown")
---------------------------------------------------------------------------
-- true / false, or nil when the game hides the auras.
local function hasAura(unit, filter, test)
	if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return nil end
	for i = 1, 40 do
		local aura = ME.Try(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
		if type(aura) ~= "table" then return false end
		local name, dispel = aura.name, aura.dispelName
		if ME.issecret(name) or ME.issecret(dispel) then return nil end
		if test(name, dispel) then return true end
	end
	return false
end

local function spellName(key)
	local id = ME.Spell(key)
	return id and C_Spell and C_Spell.GetSpellName and ME.Plain(ME.Try(C_Spell.GetSpellName, id)) or nil
end

local function reachable(unit)
	return ME.Bool(UnitExists(unit)) and ME.Bool(UnitIsConnected(unit)) and not ME.Bool(UnitIsDeadOrGhost(unit))
		and ME.Bool(UnitIsVisible(unit))
end

local function shortName(unit)
	local n = ME.Plain((UnitName(unit))) or unit
	return #n > 8 and n:sub(1, 8) or n
end

-- Adds party reminders to the reminder row's list.
function Group:Reminders(list)
	local d = db()
	if not d.enabled or not ME.Bool(IsInGroup()) then return end
	local intKey = d.intellect and ME.FirstKnown("ArcaneIntellect")
	local ai, ab = spellName("ArcaneIntellect"), spellName("ArcaneBrilliance") or "Arcane Brilliance"
	local canDecurse = d.curse and ME.Known("RemoveCurse")
	-- In a raid everyone is checked, but only a few buttons show at once
	-- (curses first); the next ones appear as you go.
	local curses, intellect = {}, {}
	for _, unit in ipairs(ME.GroupUnits()) do
		if reachable(unit) then
			if canDecurse and hasAura(unit, "HARMFUL", function(_, dispel) return dispel == "Curse" end) then
				curses[#curses + 1] = { key = "RemoveCurse", label = shortName(unit), unit = unit,
					tip = { ("%s is cursed."):format(ME.Plain((UnitName(unit))) or unit), "Click to cast Remove Curse on them." } }
			end
			-- Intellect only helps mana users, unless "everyone" is ticked.
			local wants = d.intellectAll or ME.Plain(ME.Try(UnitPowerType, unit)) == 0
			if intKey and ai and wants and hasAura(unit, "HELPFUL", function(name) return name == ai or name == ab end) == false then
				intellect[#intellect + 1] = { key = intKey, label = shortName(unit), unit = unit,
					tip = { ("%s has no Arcane Intellect."):format(ME.Plain((UnitName(unit))) or unit), "Click to cast it on them." } }
			end
		end
	end
	local room = Group.MAX_BUTTONS
	for _, set in ipairs({ curses, intellect }) do
		for _, entry in ipairs(set) do
			if room <= 0 then return end
			list[#list + 1] = entry
			room = room - 1
		end
	end
end
Group.MAX_BUTTONS = 6

---------------------------------------------------------------------------
-- Decurse bar
---------------------------------------------------------------------------
local bar, rows = nil, {}

local function initAura(button)
	button:SetSize(16, 16)
	if button.SetMouseClickEnabled then pcall(button.SetMouseClickEnabled, button, false) end
	local bg = button:CreateTexture(nil, "BACKGROUND")
	bg:SetPoint("TOPLEFT", -1, 1)
	bg:SetPoint("BOTTOMRIGHT", 1, -1)
	bg:SetColorTexture(0.7, 0.2, 1, 1)
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints()
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button:SetIcon(icon)
end

local function names()
	for _, row in ipairs(rows) do
		local n = ME.Plain((UnitName(row.unit)))
		row.name:SetText(n or "")
		local _, class = UnitClass(row.unit)
		local col = class and G("RAID_CLASS_COLORS") and RAID_CLASS_COLORS[ME.Plain(class) or ""]
		if col then row.name:SetTextColor(col.r, col.g, col.b) else row.name:SetTextColor(0.8, 0.8, 0.8) end
	end
end

-- Built once, out of combat (its buttons cast spells, so they are secure).
local function buildBar()
	if bar or InCombatLockdown() then return end
	local spell = ME.Known("RemoveCurse") and ME.SpellLabel("RemoveCurse") or nil
	if not spell then return end
	bar = CreateFrame("Frame", "ClassEverythingDecurse", UIParent)
	bar:SetSize(120, 5 * 19)
	ME:MakeMovable(bar, "decurse", "Decurse bar", "LEFT", 20, -80)
	for i, unit in ipairs({ "player", "party1", "party2", "party3", "party4" }) do
		local b = CreateFrame("Button", "ClassEverythingDecurse" .. i, bar, "SecureActionButtonTemplate")
		b:SetSize(120, 18)
		b:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, -(i - 1) * 19)
		ME.SecureClicks(b)
		b:SetAttribute("type", "spell")
		b:SetAttribute("spell", spell)
		b:SetAttribute("unit", unit)
		b.unit = unit
		local bg = b:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0.05, 0.03, 0.09, 0.45)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(0.7, 0.3, 1, 0.25)
		b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.name:SetPoint("LEFT", 4, 0)
		b.name:SetWidth(64)
		b.name:SetJustifyH("LEFT")
		b.name:SetWordWrap(false)
		-- Debuffs you can remove: the game fills this in, in combat too.
		local ok, c = pcall(CreateFrame, "AuraContainer", nil, b, "CustomAuraContainerTemplate")
		if ok and c then
			local ok2 = pcall(function()
				c:AddAuraGroup("removable", "HARMFUL|RAID", {
					maxFrameCount = 3, initializeFrame = initAura,
					layout = { elementWidth = 16, elementHeight = 16, elementSpacing = 2 },
				})
				c:SetPoint("LEFT", b, "LEFT", 70, 0)
				c:SetUnit(unit)
			end)
			b.container = ok2 and c or false
		end
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine("Remove Curse", 0.8, 0.5, 1)
			GameTooltip:AddLine("Click to cast it on " .. (ME.Plain((UnitName(self.unit))) or self.unit) .. ".", 1, 1, 1)
			GameTooltip:AddLine("Icons are debuffs you can remove.", 0.6, 0.6, 0.6)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		-- Shown only in a group; the game switches rows as members come and go.
		local driver = G("RegisterStateDriver")
		if driver then
			driver(b, "visibility", unit == "player" and "[group] show; hide" or ("[@" .. unit .. ",exists] show; hide"))
		end
		rows[i] = b
	end
	names()
end

function Group:UpdateBar()
	if InCombatLockdown() then ME:AfterCombat(function() Group:UpdateBar() end) return end
	local d = db()
	local want = d.enabled and d.decurseBar and ME.Known("RemoveCurse")
	if want and not bar then buildBar() end
	if bar then
		bar:SetShown(want and true or false)
		bar:SetScale(d.barScale or 1)
		local spell = ME.Known("RemoveCurse") and ME.SpellLabel("RemoveCurse") or nil
		for _, row in ipairs(rows) do row:SetAttribute("spell", spell) end
		names()
	end
end

---------------------------------------------------------------------------
-- Requests in chat
---------------------------------------------------------------------------
local REQUESTS = {
	{ "water", "ConjureWater", { "%f[%a]water%f[%A]", "%f[%a]drinks?%f[%A]" } },
	{ "food", "ConjureFood", { "%f[%a]food%f[%A]", "%f[%a]bread%f[%A]" } },
	{ "a portal", "Blink", { "%f[%a]portal%f[%A]", "%f[%a]port%f[%A]", "%f[%a]tele%a*%f[%A]" } },
}
local asked = {}

-- What a message asks a mage for: "water", "food", "a portal", or nil.
function Group.Request(text)
	if type(text) ~= "string" or ME.issecret(text) then return nil end
	local lower = text:lower()
	for _, r in ipairs(REQUESTS) do
		for _, p in ipairs(r[3]) do
			if lower:find(p) then return r[1], r[2] end
		end
	end
	return nil
end

local function onChat(text, sender, _, _, _, _, _, _, _, _, _, guid)
	local d = db()
	if not d.enabled or not d.requests then return end
	local what, key = Group.Request(text)
	if not what then return end
	if ME.FromMe(sender, guid) then return end
	sender = ME.Plain(sender) or "Someone"
	local short = sender:match("^[^-]+") or sender
	local now = GetTime()
	if asked[short .. what] and now - asked[short .. what] < 60 then return end
	asked[short .. what] = now
	local icon = what == "a portal" and "Interface\\Icons\\Spell_Arcane_PortalOrgrimmar" or ME.SpellIcon(key)
	local hint = what == "a portal" and "/ce portals opens the menu" or ("conjure, then trade")
	ME.Alerts:Show("ask" .. short .. what, icon, (short .. " asks for " .. what):upper(), hint, 0.41, 0.8, 0.94,
		(G("SOUNDKIT") or {}).TELL_MESSAGE or 3081)
end

function Group:ApplySettings()
	self:UpdateBar()
end

function Group:OnLogin()
	local pending
	local function refresh()
		if pending then return end
		pending = true
		ME.After(0.5, function()
			pending = false
			if bar then names() end
			if ME.Reminders and ME.Reminders.Update then ME.Reminders:Update() end
		end)
	end
	ME:On("GROUP_ROSTER_UPDATE", function() refresh(); Group:UpdateBar() end)
	ME:On("UNIT_AURA", function(unit) if unit and unit:find("^party") then refresh() end end)
	ME:Listen("SPELLS_UPDATED", function() Group:UpdateBar() end)
	for _, e in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_WHISPER" }) do
		ME:On(e, onChat)
	end
	ME.After(2, function() Group:UpdateBar() end)
end
