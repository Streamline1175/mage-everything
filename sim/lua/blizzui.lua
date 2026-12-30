-- Class Everything simulator: the default game UI around the addon.
--
-- A plain version of Blizzard's frames, with real game textures where the
-- page has them: action bar (keys 1 to =), player and target frames, the
-- cast bar, the default enemy nameplates (with the UnitFrame, AurasFrame and
-- CastBarsContainer the addon reaches into), and the loot, vendor, gossip,
-- quest and flight master windows, so everything can also be done by hand.
local UI, W = SIMUI, SIMWORLD
local P = W.player
local ST = UI.state
local B = {}
SIMBLIZZ = B

local function panel(name, w, h, title)
	local f = CreateFrame("Frame", name, UIParent)
	f:SetSize(w, h)
	f:SetFrameStrata("HIGH")
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetTexture("Interface\\FrameGeneral\\UI-Background-Rock")
	bg:SetVertexColor(0.55, 0.55, 0.55, 1)
	local shade = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	shade:SetAllPoints()
	shade:SetColorTexture(0, 0, 0, 0.45)
	for i = 1, 4 do
		local e = f:CreateTexture(nil, "BORDER")
		e:SetColorTexture(0.58, 0.46, 0.22, 1)
		if i == 1 then e:SetPoint("TOPLEFT"); e:SetPoint("TOPRIGHT"); e:SetHeight(2)
		elseif i == 2 then e:SetPoint("BOTTOMLEFT"); e:SetPoint("BOTTOMRIGHT"); e:SetHeight(2)
		elseif i == 3 then e:SetPoint("TOPLEFT"); e:SetPoint("BOTTOMLEFT"); e:SetWidth(2)
		else e:SetPoint("TOPRIGHT"); e:SetPoint("BOTTOMRIGHT"); e:SetWidth(2) end
	end
	local t = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	t:SetPoint("TOP", 0, -8)
	t:SetText(title or "")
	f.TitleText = t
	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 4, 4)
	f.CloseButton = close
	f:EnableMouse(true)
	f:Hide()
	table.insert(UISpecialFrames, name)
	return f
end
local function button(parent, text, w, h)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w or 100, h or 22)
	b:SetText(text)
	return b
end

---------------------------------------------------------------------------
-- Action bar
---------------------------------------------------------------------------
local KEYS = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "=" }
B.KEYS = KEYS
local bar = CreateFrame("Frame", "MainMenuBar", UIParent)
bar:SetSize(12 * 42 + 8, 50)
bar:SetPoint("BOTTOM", 0, 30)
bar:SetFrameStrata("MEDIUM")
-- Blizzard's XP / reputation bar strip above the action bar.
local stbm = CreateFrame("Frame", "StatusTrackingBarManager", UIParent)
stbm:SetSize(12 * 42 + 8, 10)
stbm:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 8)
do
	local t = stbm:CreateTexture(nil, "BACKGROUND")
	t:SetAllPoints()
	t:SetColorTexture(0.35, 0.1, 0.55, 0.85)
end
do
	local bg = bar:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.05, 0.05, 0.06, 0.82)
	local top = bar:CreateTexture(nil, "BORDER")
	top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT"); top:SetHeight(1)
	top:SetColorTexture(0.6, 0.5, 0.3, 0.8)
end
B.buttons = {}
for i = 1, 12 do
	local b = CreateFrame("Button", "ActionButton" .. i, bar)
	b:SetSize(38, 38)
	b:SetPoint("LEFT", bar, "LEFT", 6 + (i - 1) * 42, 0)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetAllPoints()
	local slot = b:CreateTexture(nil, "BACKGROUND")
	slot:SetPoint("TOPLEFT", -2, 2); slot:SetPoint("BOTTOMRIGHT", 2, -2)
	slot:SetTexture("Interface\\Buttons\\UI-EmptySlot-Disabled")
	slot:SetTexCoord(0.2, 0.8, 0.2, 0.8)
	b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	b.hotkey = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
	b.hotkey:SetPoint("TOPRIGHT", -2, -3)
	b.hotkey:SetText(KEYS[i])
	b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
	b.cd:SetAllPoints()
	b.range = b:CreateTexture(nil, "OVERLAY")
	b.range:SetAllPoints()
	b.range:SetColorTexture(0.8, 0.1, 0.1, 0.35)
	b.range:Hide()
	-- A macro's name along the bottom.
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.text:SetPoint("BOTTOM", 0, 2)
	b.slot = i
	b:SetScript("OnClick", function(self) B.UseAction(B.first() + self.slot - 1) end)
	b:SetScript("OnEnter", function(self)
		local a = W.actions[B.first() + self.slot - 1]
		if not a then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		local kind, id = a.kind, a.id
		if a.macro then kind, id = W.macroShows(a.macro) end
		if kind == "spell" then GameTooltip:SetSpellByID(id) elseif kind == "item" then GameTooltip:SetItemByID(id) else GameTooltip:SetText(a.macro and a.macro.name or "Macro") end
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	B.buttons[i] = b
end
-- The first slot the main bar shows: another one in a stance, a form, stealth.
local shown
function B.first()
	local n = W.bonusBar and W.bonusBar() or 0
	if shown ~= nil and shown ~= n then shown = n W.fire("UPDATE_BONUS_ACTIONBAR") end
	shown = n
	return n > 0 and 61 + 12 * n or 1
end
function B.UseAction(slot)
	local a = W.actions[slot]
	if not a then return end
	if a.kind == "spell" then W.cast(a.id)
	elseif a.kind == "macro" then if a.macro then W.runMacro(a.macro.body) end
	else W.useItem(a.id) end
end
function B.RefreshBar()
	local first = B.first()
	for i, b in ipairs(B.buttons) do
		local a = W.actions[first + i - 1]
		if a then
			local s = a.kind == "spell" and W.spells[a.id]
			local it = a.kind == "item" and W.item(a.id)
			b.icon:SetTexture(a.macro and W.macroIcon(a.macro) or s and s.icon or it and it.icon)
			b.text:SetText(a.macro and a.macro.name or "")
			local usable, nomana = true, false
			if s then usable, nomana = C_Spell.IsSpellUsable(a.id) end
			usable, nomana = UI.reveal(usable), UI.reveal(nomana)
			if nomana then b.icon:SetVertexColor(0.3, 0.3, 0.8) elseif not usable then b.icon:SetVertexColor(0.4, 0.4, 0.4) else b.icon:SetVertexColor(1, 1, 1) end
			local left, st, dur = 0, 0, 0
			if s then left, st, dur = W.cdLeft(a.id) end
			if a.macro then
				st, dur = GetActionCooldown(i)
				st, dur = UI.reveal(st), UI.reveal(dur)
				left = dur > 0 and st + dur - W.now or 0
			end
			if left <= 0 and s and (s.gcd or 0) > 0 and W.now < P.gcdEnd then st, dur, left = P.gcdEnd - 1.5, 1.5, 1 end
			if left > 0 then
				local cs = ST[b.cd]
				if not cs.cd or cs.cd.start ~= st then b.cd:SetCooldown(st, dur) end
			else b.cd:Clear() end
			local tu = W.unit("target")
			b.range:SetShown(s and tu and tu ~= P and not W.SELF_SPELLS[s.name] and not W.inRange(s, tu) or false)
		else
			b.icon:SetTexture(nil)
			b.text:SetText("")
			b.cd:Clear()
			b.range:Hide()
		end
	end
end

---------------------------------------------------------------------------
-- Unit frames
---------------------------------------------------------------------------
local function unitFrame(name, tok, x, y)
	local f = CreateFrame("Button", name, UIParent)
	f:SetSize(232, 64)
	f:SetPoint("TOPLEFT", x, y)
	f:SetFrameStrata("LOW")
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetPoint("TOPLEFT", 58, -6); bg:SetPoint("BOTTOMRIGHT", -4, 8)
	bg:SetColorTexture(0, 0, 0, 0.55)
	f.portrait = f:CreateTexture(nil, "ARTWORK")
	f.portrait:SetSize(54, 54)
	f.portrait:SetPoint("LEFT", 2, 0)
	f.portrait:SetColorTexture(0.25, 0.25, 0.3, 1)
	local mask = f:CreateMaskTexture()
	mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
	f.portrait:AddMaskTexture(mask)
	f.ring = f:CreateTexture(nil, "OVERLAY")
	f.ring:SetSize(60, 60)
	f.ring:SetPoint("CENTER", f.portrait)
	f.ring:SetTexture("sim:ring")
	f.name = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	f.name:SetPoint("TOPLEFT", 64, -9)
	f.name:SetPoint("TOPRIGHT", -30, -9)
	f.name:SetJustifyH("LEFT")
	f.name:SetWordWrap(false)
	f.level = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	f.level:SetPoint("TOPRIGHT", -8, -9)
	f.hp = CreateFrame("StatusBar", nil, f)
	f.hp:SetPoint("TOPLEFT", 62, -24); f.hp:SetPoint("TOPRIGHT", -8, -24); f.hp:SetHeight(14)
	f.hp:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	f.hp:SetStatusBarColor(0.1, 0.85, 0.1)
	f.hpText = f.hp:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.hpText:SetPoint("CENTER")
	f.mp = CreateFrame("StatusBar", nil, f)
	f.mp:SetPoint("TOPLEFT", f.hp, "BOTTOMLEFT", 0, -2); f.mp:SetPoint("TOPRIGHT", f.hp, "BOTTOMRIGHT", 0, -2); f.mp:SetHeight(10)
	f.mp:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	f.mp:SetStatusBarColor(0.1, 0.35, 1)
	f.mpText = f.mp:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.mpText:SetPoint("CENTER")
	f.combat = f:CreateTexture(nil, "OVERLAY")
	f.combat:SetSize(18, 18)
	f.combat:SetPoint("BOTTOMLEFT", f.portrait, "BOTTOMLEFT", -2, -2)
	f.combat:SetTexture("Interface\\CharacterFrame\\UI-StateIcon")
	f.combat:SetTexCoord(0.5, 1, 0, 0.5)
	f.tok = tok
	f:SetScript("OnClick", function(self) local u = W.unit(self.tok) if u and u ~= P then W.target(u) end end)
	return f
end
local pf = unitFrame("PlayerFrame", "player", 24, -18)
local tf = unitFrame("TargetFrame", "target", 280, -18)
pf.portrait:SetTexture("Interface\\Icons\\Spell_Holy_MagicalSentry")
B.unitFrames = { pf, tf }
local function paintUnit(f)
	local u = W.unit(f.tok)
	if not u then f:Hide() return end
	f:Show()
	f.name:SetText(u.name)
	f.level:SetText(u.level and tostring(u.level) or "??")
	f.hp:SetMinMaxValues(0, u.hpMax)
	f.hp:SetValue(u.hp)
	f.hpText:SetText(math.floor(u.hp) .. " / " .. u.hpMax)
	local mx = u == P and P.manaMax or u.manaMax or 0
	if mx > 0 then
		f.mp:Show()
		f.mp:SetMinMaxValues(0, mx)
		f.mp:SetValue(u == P and P.mana or u.mana)
		f.mpText:SetText(math.floor(u == P and P.mana or u.mana) .. " / " .. mx)
	else f.mp:Hide() end
	if u ~= P then
		if not u.alive then f.hp:SetStatusBarColor(0.4, 0.4, 0.4) elseif u.hostile then f.hp:SetStatusBarColor(0.85, 0.1, 0.1) else f.hp:SetStatusBarColor(0.1, 0.85, 0.1) end
		f.portrait:SetColorTexture(u.hostile and 0.45 or 0.2, 0.2, u.hostile and 0.2 or 0.45, 1)
		local d = C_QuestLog and UI.reveal(GetQuestDifficultyColor(u.level))
		if d then f.level:SetTextColor(d.r, d.g, d.b) end
		f.combat:SetShown(u.aggro or false)
	else
		f.combat:SetShown(P.combat)
	end
end

---------------------------------------------------------------------------
-- Cast bar
---------------------------------------------------------------------------
local cb = CreateFrame("StatusBar", "PlayerCastingBarFrame", UIParent)
cb:SetSize(220, 14)
cb:SetPoint("BOTTOM", 0, 150)
cb:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
cb:SetStatusBarColor(1, 0.7, 0)
cb:SetFrameStrata("MEDIUM")
do
	local bg = cb:CreateTexture(nil, "BACKGROUND")
	bg:SetPoint("TOPLEFT", -2, 2); bg:SetPoint("BOTTOMRIGHT", 2, -2)
	bg:SetColorTexture(0, 0, 0, 0.7)
	cb.text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	cb.text:SetPoint("CENTER")
	cb.icon = cb:CreateTexture(nil, "ARTWORK")
	cb.icon:SetSize(18, 18)
	cb.icon:SetPoint("RIGHT", cb, "LEFT", -4, 0)
end
cb:Hide()
B.castBar = cb
local function paintCast()
	local c = P.cast
	if not c then cb:Hide() return end
	cb:Show()
	cb:SetMinMaxValues(0, c.endAt - c.start)
	local v = c.channel and (c.endAt - W.now) or (W.now - c.start)
	cb:SetValue(math.max(0, v))
	cb:SetStatusBarColor(c.channel and 0 or 1, c.channel and 1 or 0.7, 0)
	cb.text:SetText(c.s.name)
	cb.icon:SetTexture(c.s.icon)
end

---------------------------------------------------------------------------
-- Default nameplates
---------------------------------------------------------------------------
function W.plateFrame(i)
	local plate = W.plateFrames[i]
	if plate then return plate end
	plate = CreateFrame("Frame", "NamePlate" .. i, WorldFrame)
	plate:SetSize(110, 45)
	plate:SetFrameStrata("BACKGROUND")
	W.plateFrames[i] = plate
	return plate
end
-- As in the client (Blizzard_NamePlateBase.lua): a plate borrows its
-- UnitFrame from a shared pool when it appears, and has given it back before
-- add-ons hear that it is gone. Nothing resets the frame's alpha.
local ufPool, ufCount = {}, 0
function W.takeUnitFrame(plate)
	local uf = table.remove(ufPool)
	if not uf then
		ufCount = ufCount + 1
		uf = W.newUnitFrame(plate, ufCount)
	end
	uf:SetParent(plate)
	uf:SetAllPoints(plate)
	uf:Show()
	plate.UnitFrame = uf
end
function W.returnUnitFrame(plate)
	local uf = plate.UnitFrame
	if not uf then return end
	uf:Hide()
	uf:ClearAllPoints()
	plate.UnitFrame = nil
	ufPool[#ufPool + 1] = uf
end
function W.newUnitFrame(plate, i)
	local uf = CreateFrame("Button", "SimPlateUnitFrame" .. i, plate)
	uf:EnableMouse(true)
	uf.healthBar = CreateFrame("StatusBar", nil, uf)
	uf.healthBar:SetSize(110, 10)
	uf.healthBar:SetPoint("CENTER", 0, 0)
	uf.healthBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-TargetingFrame-BarFill")
	uf.healthBar:SetStatusBarColor(0.85, 0.1, 0.1)
	local hbg = uf.healthBar:CreateTexture(nil, "BACKGROUND")
	hbg:SetPoint("TOPLEFT", -1, 1); hbg:SetPoint("BOTTOMRIGHT", 1, -1)
	hbg:SetColorTexture(0, 0, 0, 0.8)
	uf.name = uf:CreateFontString(nil, "OVERLAY", "SystemFont_Shadow_Med1")
	uf.name:SetPoint("BOTTOM", uf.healthBar, "TOP", 0, 3)
	uf.selection = uf.healthBar:CreateTexture(nil, "OVERLAY")
	uf.selection:SetPoint("TOPLEFT", -2, 2); uf.selection:SetPoint("BOTTOMRIGHT", 2, -2)
	uf.selection:SetColorTexture(1, 1, 1, 0.25)
	uf.AurasFrame = CreateFrame("Frame", nil, uf)
	uf.AurasFrame:SetSize(110, 18)
	uf.AurasFrame:SetPoint("BOTTOM", uf.name, "TOP", 0, 2)
	uf.AurasFrame.icons = {}
	uf.CastBarsContainer = CreateFrame("Frame", nil, uf)
	uf.CastBarsContainer:SetSize(110, 10)
	uf.CastBarsContainer:SetPoint("TOP", uf.healthBar, "BOTTOM", 0, -3)
	local castBar = CreateFrame("StatusBar", nil, uf.CastBarsContainer)
	castBar:SetAllPoints()
	castBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	castBar:SetStatusBarColor(1, 0.7, 0)
	castBar.Text = castBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	castBar.Text:SetPoint("CENTER")
	castBar:Hide()
	uf.CastBarsContainer.castBar = castBar
	uf:SetScript("OnClick", function(self)
		local u = W.unit(ST[self:GetParent()].unit)
		if u then W.target(u) end
	end)
	return uf
end
function W.syncPlate(plate, u)
	local uf = plate.UnitFrame
	if not uf then return end
	local x, y, f = W.project(u.dist, u.angle)
	plate:ClearAllPoints()
	-- The plate sits above the creature's head.
	-- Offsets are in the plate's own (scaled) units, as in the client.
	local e = plate:GetEffectiveScale()
	if not e or e <= 0 then e = 1 end
	plate:SetPoint("CENTER", WorldFrame, "TOPLEFT", x / e, -(y - 2.2 * f * (u.size or 1) - 16) / e)
	plate:SetScale(math.max(0.7, math.min(1.15, f / 28)))
	uf.healthBar:SetMinMaxValues(0, u.hpMax)
	uf.healthBar:SetValue(u.hp)
	uf.name:SetText(u.name)
	local target = W.unit("target") == u
	uf.selection:SetShown(target)
	if u.hostile then
		uf.healthBar:SetStatusBarColor(u.tapDenied and 0.5 or 0.85, u.tapDenied and 0.5 or 0.1, u.tapDenied and 0.5 or 0.1)
		uf.name:SetTextColor(1, u.aggro and 0.2 or 0.3, 0.2)
	else
		uf.healthBar:SetStatusBarColor(0.1, 0.85, 0.1)
		uf.name:SetTextColor(0.2, 1, 0.2)
	end
	-- The plate frame is only nearer the camera when the creature is.
	ST[plate].level = math.floor(100 - u.dist)
	local cast = uf.CastBarsContainer.castBar
	if u.cast then
		cast:Show()
		cast:SetMinMaxValues(0, u.cast.endAt - u.cast.start)
		cast:SetValue(W.now - u.cast.start)
		cast.Text:SetText(u.cast.s.name)
		cast:SetStatusBarColor(u.interruptible and 1 or 0.6, u.interruptible and 0.7 or 0.6, u.interruptible and 0 or 0.6)
	else cast:Hide() end
	-- Debuff icons (Blizzard's own): mine only.
	local af = uf.AurasFrame
	local n = 0
	for _, a in ipairs(u.auras) do
		if a.harmful and a.mine then
			n = n + 1
			local ic = af.icons[n]
			if not ic then
				ic = af:CreateTexture(nil, "ARTWORK")
				ic:SetSize(16, 16)
				af.icons[n] = ic
			end
			ic:ClearAllPoints()
			ic:SetPoint("BOTTOMLEFT", af, "BOTTOMLEFT", (n - 1) * 18, 0)
			ic:SetTexture(a.icon)
			ic:Show()
		end
	end
	for i = n + 1, #af.icons do af.icons[i]:Hide() end
end

---------------------------------------------------------------------------
-- Loot window
---------------------------------------------------------------------------
local lf = panel("LootFrame", 200, 60, "Loot")
lf:SetPoint("TOPLEFT", 60, -220)
lf.rows = {}
lf:SetScript("OnHide", function() if W.loot then W.closeLoot() end end)
function B.ShowLoot()
	local L = W.loot
	if not L then lf:Hide() return end
	local n = 0
	for i, s in ipairs(L.slots) do
		if not s.taken then
			n = n + 1
			local r = lf.rows[n]
			if not r then
				r = CreateFrame("Button", nil, lf)
				r:SetSize(180, 36)
				r.icon = r:CreateTexture(nil, "ARTWORK")
				r.icon:SetSize(32, 32); r.icon:SetPoint("LEFT")
				r.text = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
				r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0); r.text:SetPoint("RIGHT"); r.text:SetJustifyH("LEFT")
				r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
				r:SetScript("OnClick", function(self) W.lootSlot(self.slotIndex) end)
				r:SetScript("OnEnter", function(self) local s2 = W.lootSlotInfo(self.slotIndex) if s2 and s2.id then GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetItemByID(s2.id) end end)
				r:SetScript("OnLeave", function() GameTooltip:Hide() end)
				lf.rows[n] = r
			end
			r.slotIndex = i
			r:SetPoint("TOPLEFT", lf, "TOPLEFT", 10, -26 - (n - 1) * 38)
			if s.money then
				r.icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
				r.text:SetText(W.coinText(s.money))
				r.text:SetTextColor(1, 1, 1)
			else
				local it = W.item(s.id)
				r.icon:SetTexture(it.icon)
				r.text:SetText(it.name .. (s.count > 1 and (" x" .. s.count) or ""))
				local c = ITEM_QUALITY_COLORS[it.q]
				r.text:SetTextColor(c.r, c.g, c.b)
			end
			r:Show()
		end
	end
	for i = n + 1, #lf.rows do lf.rows[i]:Hide() end
	if n == 0 then lf:Hide() return end
	lf:SetHeight(34 + n * 38)
	lf:Show()
end

---------------------------------------------------------------------------
-- Merchant
---------------------------------------------------------------------------
local mf = panel("MerchantFrame", 336, 420, "Merchant")
mf:SetPoint("TOPLEFT", 60, -120)
mf.rows = {}
mf:SetScript("OnHide", function() if W.merchant then W.closeMerchant() end end)
mf.junk = button(mf, "Sell junk", 100)
mf.junk:SetPoint("BOTTOMLEFT", 12, 12)
mf.junk:SetScript("OnClick", function() C_MerchantFrame.SellAllJunkItems() B.ShowMerchant() end)
mf.repair = button(mf, "Repair", 80)
mf.repair:SetPoint("LEFT", mf.junk, "RIGHT", 8, 0)
mf.repair:SetScript("OnClick", function() RepairAllItems() end)
function B.ShowMerchant()
	local m = W.merchant
	if not m then mf:Hide() return end
	mf.TitleText:SetText(m.name or "Merchant")
	for i, e in ipairs(m.items) do
		local r = mf.rows[i]
		if not r then
			r = CreateFrame("Button", nil, mf)
			r:SetSize(150, 40)
			r.icon = r:CreateTexture(nil, "ARTWORK")
			r.icon:SetSize(36, 36); r.icon:SetPoint("LEFT")
			r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			r.text:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 4, -2); r.text:SetPoint("RIGHT"); r.text:SetJustifyH("LEFT")
			r.price = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
			r.price:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 4, 2)
			r:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
			r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			r:SetScript("OnClick", function(self, btn) if btn == "RightButton" then BuyMerchantItem(self.index, 1) end end)
			r:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetItemByID(m.items[self.index].id) end)
			r:SetScript("OnLeave", function() GameTooltip:Hide() end)
			mf.rows[i] = r
		end
		local it = W.item(e.id)
		r.index = i
		r:SetPoint("TOPLEFT", mf, "TOPLEFT", 12 + ((i - 1) % 2) * 160, -34 - math.floor((i - 1) / 2) * 46)
		r.icon:SetTexture(it.icon)
		r.text:SetText(it.name)
		r.price:SetText(W.coinText(e.price or it.buy))
		r:Show()
	end
	for i = #m.items + 1, #mf.rows do mf.rows[i]:Hide() end
	mf.repair:SetShown(m.repair or false)
	mf:Show()
end
function W.openMerchant(m)
	W.merchant = m
	B.ShowMerchant()
	W.fire("MERCHANT_SHOW")
	W.logf("world", "vendor open: " .. (m.name or "?"))
end
function W.closeMerchant()
	if not W.merchant then return end
	W.merchant = nil
	mf:Hide()
	W.fire("MERCHANT_CLOSED")
end

---------------------------------------------------------------------------
-- Gossip and quests
---------------------------------------------------------------------------
local gf = panel("GossipFrame", 340, 380, "")
gf:SetPoint("TOPLEFT", 60, -120)
gf.text = gf:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
gf.text:SetPoint("TOPLEFT", 16, -34); gf.text:SetPoint("TOPRIGHT", -16, -34); gf.text:SetJustifyH("LEFT")
gf.rows = {}
gf:SetScript("OnHide", function() if W.npc and not W.questShown then W.closeNPC() end end)
local qf = panel("QuestFrame", 340, 420, "")
qf:SetPoint("TOPLEFT", 60, -120)
qf.body = qf:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
qf.body:SetPoint("TOPLEFT", 16, -40); qf.body:SetPoint("TOPRIGHT", -16, -40); qf.body:SetJustifyH("LEFT")
qf.accept = button(qf, ACCEPT, 100)
qf.accept:SetPoint("BOTTOMLEFT", 12, 12)
qf.decline = button(qf, DECLINE, 100)
qf.decline:SetPoint("BOTTOMRIGHT", -12, 12)
qf:SetScript("OnHide", function() if W.questShown then W.questShown = nil W.fire("QUEST_FINISHED") end end)
B.questFrame, B.gossipFrame = qf, gf

local function gossipRow(i)
	local r = gf.rows[i]
	if not r then
		r = CreateFrame("Button", nil, gf)
		r:SetSize(300, 18)
		r.icon = r:CreateTexture(nil, "ARTWORK")
		r.icon:SetSize(14, 14); r.icon:SetPoint("LEFT")
		r.text = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		r.text:SetPoint("LEFT", r.icon, "RIGHT", 4, 0); r.text:SetJustifyH("LEFT")
		r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		gf.rows[i] = r
	end
	return r
end
function B.ShowGossip()
	local npc = W.npc
	if not npc then gf:Hide() return end
	gf.TitleText:SetText(npc.name)
	gf.text:SetText(npc.text or "Greetings, " .. P.name .. ".")
	local n = 0
	local y = -34 - gf.text:GetStringHeight() - 14
	for _, q in ipairs(W.npcQuests("active")) do
		n = n + 1
		local r = gossipRow(n)
		r.icon:SetTexture(P.quests[q.id].complete and "Interface\\GossipFrame\\ActiveQuestIcon" or "Interface\\GossipFrame\\IncompleteQuestIcon")
		r.text:SetText(q.title .. " (" .. q.level .. ")")
		r.text:SetTextColor(0, 0, 0)
		r.text:SetTextColor(1, 0.82, 0)
		r:SetScript("OnClick", function() W.showQuestProgress(q.id) end)
		r:SetPoint("TOPLEFT", gf, "TOPLEFT", 16, y); y = y - 20
		r:Show()
	end
	for _, q in ipairs(W.npcQuests("available")) do
		n = n + 1
		local r = gossipRow(n)
		r.icon:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
		r.text:SetText(q.title .. " (" .. q.level .. ")")
		if W.questTrivial(q) then r.text:SetTextColor(0.6, 0.6, 0.6) else r.text:SetTextColor(1, 0.82, 0) end
		r:SetScript("OnClick", function() W.showQuestDetail(q.id) end)
		r:SetPoint("TOPLEFT", gf, "TOPLEFT", 16, y); y = y - 20
		r:Show()
	end
	for _, o in ipairs(npc.options or {}) do
		n = n + 1
		local r = gossipRow(n)
		r.icon:SetTexture("Interface\\GossipFrame\\GossipGossipIcon")
		r.text:SetText(o.name)
		r.text:SetTextColor(1, 1, 1)
		r:SetScript("OnClick", function() W.gossipOption(o.gossipOptionID) end)
		r:SetPoint("TOPLEFT", gf, "TOPLEFT", 16, y); y = y - 20
		r:Show()
	end
	for i = n + 1, #gf.rows do gf.rows[i]:Hide() end
	qf:Hide()
	gf:Show()
end
function W.openNPC(npc)
	W.npc = npc
	W.questShown = nil
	W.logf("world", "talking to " .. npc.name)
	if npc.vendor then W.openMerchant(npc.vendor) return end
	if npc.taxi then W.openTaxi(npc.taxi) return end
	if npc.style == "greeting" then
		B.ShowGossip()
		W.fire("QUEST_GREETING")
	elseif npc.style == "single" then
		local q = W.npcQuests("available")[1]
		if q then W.showQuestDetail(q.id) end
	else
		B.ShowGossip()
		W.fire("GOSSIP_SHOW", "")
	end
end
function W.closeNPC()
	local had = W.npc
	W.npc = nil
	W.questShown = nil
	gf:Hide()
	qf:Hide()
	if had then W.fire("GOSSIP_CLOSED"); W.fire("QUEST_FINISHED") end
end
function W.gossipOption(id)
	local npc = W.npc
	for _, o in ipairs(npc and npc.options or {}) do
		if o.gossipOptionID == id and o.run then o.run() end
	end
end
function W.showQuestDetail(qid)
	local q = W.questDB[qid]
	if not q then return end
	W.questShown = q
	gf:Hide()
	qf.TitleText:SetText(q.title)
	qf.body:SetText((q.text or "") .. "\n\nObjective: " .. (q.objective or "") .. "\n\nLevel " .. q.level .. (W.questTrivial(q) and "  (low level)" or ""))
	qf.accept:SetText(ACCEPT)
	qf.accept:SetScript("OnClick", function() AcceptQuest() end)
	qf.decline:SetScript("OnClick", function() DeclineQuest() end)
	qf.decline:Show()
	qf:Show()
	W.fire("QUEST_DETAIL", nil)
end
function W.acceptQuest()
	local q = W.questShown
	if not q then return end
	P.quests[q.id] = { have = 0, need = q.need or 1, complete = (q.need or 1) == 0 }
	W.chatEvent("CHAT_MSG_SYSTEM", "Quest accepted: " .. q.title)
	W.questShown = nil
	qf:Hide()
	W.fire("QUEST_ACCEPTED", q.id)
	W.fire("QUEST_LOG_UPDATE")
	W.logf("quest", "accepted " .. q.title .. " (level " .. q.level .. ")")
	W.fire("QUEST_FINISHED")
	-- Back to the NPC's list if they have more to say (as the client does).
	if W.npc and (#W.npcQuests("available") > 0) and W.npc.style ~= "single" then
		W.openNPC(W.npc)
	elseif W.npc then
		W.closeNPC()
	end
end
function W.closeQuest()
	W.questShown = nil
	qf:Hide()
	W.fire("QUEST_FINISHED")
	if W.npc then B.ShowGossip() end
end
function W.showQuestProgress(qid)
	local q = W.questDB[qid]
	W.questShown = q
	gf:Hide()
	qf.TitleText:SetText(q.title)
	qf.body:SetText("Have you done what I asked?")
	qf.accept:SetText("Continue")
	qf.accept:SetScript("OnClick", function() CompleteQuest() end)
	qf.decline:Hide()
	qf:Show()
	W.fire("QUEST_PROGRESS")
end
function W.questComplete()
	local q = W.questShown
	if not q or not (P.quests[q.id] and P.quests[q.id].complete) then return end
	qf.body:SetText("Well done. Choose your reward.")
	qf.accept:SetText("Complete Quest")
	qf.accept:SetScript("OnClick", function() GetQuestReward(1) end)
	W.fire("QUEST_COMPLETE")
end
function W.turnInQuest(choice)
	local q = W.questShown
	if not q or not P.quests[q.id] then return end
	P.quests[q.id] = nil
	P.completed[q.id] = true
	W.questShown = nil
	qf:Hide()
	W.chatEvent("CHAT_MSG_SYSTEM", q.title .. " completed.")
	if q.money then W.addMoney(q.money) W.chatEvent("CHAT_MSG_SYSTEM", "Received " .. W.coinText(q.money) .. ".") end
	if q.choices and q.choices[choice or 1] then W.addItem(q.choices[choice or 1], 1, false, true) end
	W.fire("QUEST_TURNED_IN", q.id, q.xp or 0, q.money or 0)
	if q.xp then W.chatEvent("CHAT_MSG_SYSTEM", ERR_QUEST_REWARD_EXP_I:format(q.xp)); W.gainXP(q.xp) end
	W.fire("QUEST_REMOVED", q.id)
	W.fire("QUEST_LOG_UPDATE")
	W.fire("QUEST_FINISHED")
	if W.npc then W.openNPC(W.npc) end
end

---------------------------------------------------------------------------
-- Flight master
---------------------------------------------------------------------------
local xf = panel("TaxiFrame", 300, 320, "Flight Master")
xf:SetPoint("TOPLEFT", 60, -120)
xf.rows = {}
xf:SetScript("OnHide", function() if W.taxi then W.closeTaxi() end end)
function W.openTaxi(nodes)
	W.taxi = nodes
	for i, n in ipairs(nodes) do
		local r = xf.rows[i] or button(xf, "", 260, 22)
		xf.rows[i] = r
		r:SetPoint("TOP", xf, "TOP", 0, -32 - (i - 1) * 26)
		r:SetText(n.name .. (n.type == "CURRENT" and "  (you are here)" or n.cost and ("  " .. W.coinText(n.cost)) or ""))
		r:SetEnabled(n.type == "REACHABLE")
		r:SetScript("OnClick", function() TakeTaxiNode(i) end)
		r:Show()
	end
	for i = #nodes + 1, #xf.rows do xf.rows[i]:Hide() end
	xf:Show()
	W.fire("TAXIMAP_OPENED", 1)
end
function W.closeTaxi()
	if not W.taxi then return end
	W.taxi = nil
	xf:Hide()
	W.fire("TAXIMAP_CLOSED")
end
function W.takeTaxi(i)
	local n = W.taxi and W.taxi[i]
	if not n or n.type ~= "REACHABLE" then return end
	if n.cost then W.addMoney(-n.cost) end
	W.closeTaxi()
	P.onTaxi = { dest = n.zone or n.name, arrive = W.now + (n.time or 20) }
	W.clearUnits()
	W.logf("world", "flying to " .. n.name)
	W.fire("PLAYER_CONTROL_LOST")
end

---------------------------------------------------------------------------
-- Per frame
---------------------------------------------------------------------------
function B.Update()
	B.RefreshBar()
	for _, f in ipairs(B.unitFrames) do paintUnit(f) end
	paintCast()
	for guid, i in pairs(W.plates) do
		local u = W.units[guid]
		if u then W.syncPlate(W.plateFrames[i], u) end
	end
	if W.loot then B.ShowLoot() elseif lf:IsShown() then lf:Hide() end
end
