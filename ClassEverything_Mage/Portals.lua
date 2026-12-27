-- ClassEverything: teleport / portal menu.
-- Left-click a city to teleport, right-click to open a portal. Buttons are
-- secure (the click casts the spell), so the menu is only built, shown and
-- hidden out of combat.
local ME = ClassEverything
local Portals = ME:NewModule("Portals")
local FX = ME.FX

local root
local rows = {}
local RUNE_TP, RUNE_PORTAL = 17031, 17032 -- Rune of Teleportation, Rune of Portals
local ROW_W = 206
local TOP = 42 -- title and rune line

local function known(def)
	if not def then return nil end
	local id, name = ME.Spells.ResolveDef(def)
	return id, name
end

-- On unless turned off in the options (missing = on).
local function enabled()
	return not (ME.db and ME.db.portals and ME.db.portals.enabled == false)
end
Portals.Enabled = enabled

local function runes(id)
	local n = C_Item and C_Item.GetItemCount and ME.Try(C_Item.GetItemCount, id)
	return ME.Plain(n, 0) or 0
end
Portals.Runes = runes

-- Rune counts and the colours of each row's text (no secure changes, so
-- this may run whenever the bags change while the menu is open).
function Portals:Paint()
	if not root then return end
	local tp, po = runes(RUNE_TP), runes(RUNE_PORTAL)
	local function part(n, what)
		return ("%s%d|r %s"):format(n > 0 and "|cffffffff" or "|cffff5555", n, what)
	end
	root.runes:SetText("Runes: " .. part(tp, "teleport") .. ", " .. part(po, "portal"))
	for _, b in ipairs(rows) do
		if b:IsShown() then
			local canTp, canPo = b.tp and tp > 0, b.po and po > 0
			b.noTp, b.noPo = b.tp and tp == 0, b.po and po == 0
			-- Greyed out when nothing on the row can be cast for lack of runes.
			local usable = canTp or canPo
			b.icon:SetDesaturated(not usable)
			b.icon:SetAlpha(usable and 1 or 0.5)
			if usable then b.text:SetTextColor(1, 1, 1) else b.text:SetTextColor(0.5, 0.5, 0.5) end
			local tags = {}
			if b.tp then tags[#tags + 1] = (canTp and "|cffd8d8d8" or "|cff666666") .. "teleport|r" end
			if b.po then tags[#tags + 1] = (canPo and "|cffd8d8d8" or "|cff666666") .. "portal|r" end
			b.tags:SetText(table.concat(tags, " "))
		end
	end
end

function Portals:Rebuild()
	if not root or InCombatLockdown() then return end
	local n = 0
	for _, city in ipairs(ME.Spells.PORTALS) do
		local tpID, tpName = known(city.tp)
		local poID, poName = known(city.portal)
		if tpID or poID then
			n = n + 1
			local b = rows[n]
			if not b then
				b = CreateFrame("Button", "ClassEverythingPortal" .. n, root, "SecureActionButtonTemplate")
				b:SetSize(ROW_W, 26)
				ME.SecureClicks(b)
				b.icon = b:CreateTexture(nil, "ARTWORK")
				b.icon:SetSize(22, 22)
				b.icon:SetPoint("LEFT", 2, 0)
				b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
				b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
				b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
				b.tags = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				b.tags:SetPoint("RIGHT", -4, 0)
				local hl = b:CreateTexture(nil, "HIGHLIGHT")
				hl:SetAllPoints()
				hl:SetColorTexture(1, 1, 1, 0.12)
				b:SetScript("OnEnter", function(self)
					GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
					GameTooltip:AddLine(self.city)
					if not self.tp then
						GameTooltip:AddLine("Teleport not learned", 1, 1, 1)
					elseif self.noTp then
						GameTooltip:AddLine("Teleport: no Rune of Teleportation", 0.6, 0.6, 0.6)
					else
						GameTooltip:AddLine("Left-click: Teleport", 1, 1, 1)
					end
					if not self.po then
						GameTooltip:AddLine("Portal not learned", 1, 1, 1)
					elseif self.noPo then
						GameTooltip:AddLine("Portal: no Rune of Portals", 0.6, 0.6, 0.6)
					else
						GameTooltip:AddLine("Right-click: Portal", 1, 1, 1)
					end
					if self.noTp or self.noPo then
						GameTooltip:AddLine("Runes are sold by reagent vendors.", 0.6, 0.6, 0.6)
					end
					GameTooltip:Show()
				end)
				b:SetScript("OnLeave", function() GameTooltip:Hide() end)
				rows[n] = b
			end
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", root, "TOPLEFT", 6, -TOP - (n - 1) * 28)
			b.city, b.tp, b.po = city.city, tpID, poID
			b.text:SetText(city.city)
			local iconID = tpID or poID
			local tex = iconID and ME.Try(C_Spell.GetSpellTexture, iconID)
			b.icon:SetTexture(tex or "Interface\\Icons\\Spell_Arcane_PortalDalaran")
			-- The spells stay on the buttons even without runes: the game
			-- then says what is missing, and a stale count never blocks a cast.
			b:SetAttribute("type1", tpID and "spell" or nil)
			b:SetAttribute("spell1", tpID and (tpName or tpID))
			b:SetAttribute("type2", poID and "spell" or nil)
			b:SetAttribute("spell2", poID and (poName or poID))
			b:Show()
		end
	end
	for i = n + 1, #rows do rows[i]:Hide() end
	root.empty:SetShown(n == 0)
	root:SetHeight(math.max(76, TOP + 8 + n * 28))
	self:Paint()
end

-- Hides the menu now, or after combat (it holds secure buttons).
local function hide()
	if not root then return end
	ME:AfterCombat(function() root:Hide() end)
end

function Portals:Toggle()
	if not root then return end
	if not enabled() then
		ME:Print("The portal menu is turned off (Options > Reminders > Portal menu).")
		return
	end
	if InCombatLockdown() then
		ME:Print("The portal menu can't be opened in combat.")
		return
	end
	if root:IsShown() then
		root:Hide()
	else
		self:Rebuild()
		root:Show()
	end
end

function Portals:ApplySettings()
	if not enabled() and root and root:IsShown() then hide() end
end

function Portals:OnLogin()
	root = CreateFrame("Frame", "ClassEverythingPortals", UIParent)
	root:SetSize(ROW_W + 12, 76)
	root:SetFrameStrata("HIGH")
	ME:MakeMovable(root, "portals", "Portals", "CENTER", 320, 0)
	local bg = root:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.04, 0.05, 0.1, 0.92)
	FX.Border(root, 1, 0.41, 0.8, 0.94, 1)
	local title = root:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOP", 0, -7)
	title:SetText("Teleports & Portals")
	root.runes = root:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	root.runes:SetPoint("TOP", 0, -24)
	root.runes:SetTextColor(0.7, 0.7, 0.7)
	root.empty = root:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	root.empty:SetPoint("TOP", 0, -TOP - 4)
	root.empty:SetText("No teleports learned yet")
	root:Hide()

	-- Close automatically when combat starts (fires just before lockdown).
	ME:On("PLAYER_REGEN_DISABLED", function() root:Hide() end)
	ME:Listen("DEMO", function(on)
		if InCombatLockdown() then return end
		if on and enabled() then
			Portals:Rebuild()
			root:Show()
		else
			root:Hide()
		end
	end)
	ME:Listen("SPELLS_UPDATED", function()
		if root:IsShown() then Portals:Rebuild() end
	end)
	ME:On("BAG_UPDATE_DELAYED", function()
		if root:IsShown() then Portals:Paint() end
	end)
end
