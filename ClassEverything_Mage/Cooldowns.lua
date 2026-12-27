-- ClassEverything: cooldown row for the mage toolkit.
-- Swipes are driven by duration objects (allowed in combat); the "ready"
-- flash uses the never-secret isActive flag.
local ME = ClassEverything
local CDs = ME:NewModule("Cooldowns")
local FX = ME.FX

local TRACKED = {
	"FrostNova", "FireBlast", "IceLance", "ConeOfCold", "BlastWave", "ArcaneWrath",
	"Counterspell", "Blink", "IceBarrier", "IceBlock", "ColdSnap",
	"Combustion", "ArcanePower", "PresenceOfMind", "Evocation",
	ME.ALLGEMS, -- the mana gems: their shared cooldown and how many you carry
}

local root
local icons = {}
local SIZE, GAP = 28, 3

local function acquire(i)
	local icon = icons[i]
	if icon then return icon end
	icon = FX.Icon(root, SIZE)
	icon.border = FX.Border(icon, 1, 0, 0, 0, 1)
	icon.pop = FX.Pop(icon, 1.6, 0.25)
	local flash = icon.top:CreateTexture(nil, "OVERLAY")
	flash:SetAllPoints()
	flash:SetColorTexture(1, 1, 1, 1)
	flash:SetBlendMode("ADD")
	flash:SetAlpha(0)
	local ag = flash:CreateAnimationGroup()
	local a = ag:CreateAnimation("Alpha")
	a:SetFromAlpha(0.8); a:SetToAlpha(0); a:SetDuration(0.45)
	icon.flash = ag
	icons[i] = icon
	return icon
end

function CDs:Layout()
	if not root then return end
	local n = 0
	local seenShared = false
	for _, key in ipairs(TRACKED) do
		local gems = key == ME.ALLGEMS
		local show = ME.Known(key) or ME.demo or (gems and #ME.Gems:List().known > 0)
		-- Fire Blast and Ice Lance share one cooldown: show a single icon.
		if show and (key == "FireBlast" or key == "IceLance") then
			if seenShared then show = false end
			seenShared = seenShared or show
		end
		if show then
			n = n + 1
			local icon = acquire(n)
			icon.key = key
			icon.wasActive = nil
			icon.tex:SetTexture(ME.SpellIcon(key))
			if gems and not icon.num then
				icon.num = icon.top:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
				icon.num:SetPoint("BOTTOMRIGHT", -1, 1)
			end
			if icon.num then icon.num:SetText(gems and ME.demo and "3" or "") end
			if gems then pcall(icon.cd.Clear, icon.cd) icon.cdSpell = nil end
			icon:ClearAllPoints()
			icon:SetPoint("LEFT", root, "LEFT", (n - 1) * (SIZE + GAP), 0)
			icon:Show()
		end
	end
	for i = n + 1, #icons do icons[i]:Hide() end
	root:SetWidth(math.max(SIZE, n * (SIZE + GAP) - GAP))
	root.count = n
	self:Update()
end

-- The mana gems: the next one to use, how many you carry, and the cooldown
-- they share (the game shows an item's cooldown in a fight too). Returns
-- whether they are of no use now, and whether that is for want of a gem.
local function gemIcon(icon)
	local start, dur = ME.Gems:Cooldown()
	local n, best = 0, nil
	for _, g in ipairs(ME.GEMS) do
		if ME.Gems.Count(g.item) > 0 then n, best = n + 1, best or g.item end
	end
	icon.tex:SetTexture(ME.SpellIcon(best and "item:" .. best or ME.ALLGEMS))
	icon.num:SetText(n)
	icon.num:SetTextColor(1, n > 0 and 1 or 0.4, n > 0 and 1 or 0.35)
	if start ~= icon.gemStart then
		icon.gemStart = start
		if start then pcall(icon.cd.SetCooldown, icon.cd, start, dur) else pcall(icon.cd.Clear, icon.cd) end
	end
	return start ~= nil or n == 0, n == 0
end

function CDs:Update()
	if not root or not root:IsShown() or ME.demo then return end
	local theme = FX.Theme()
	for i = 1, root.count or 0 do
		local icon = icons[i]
		local gems = icon.key == ME.ALLGEMS
		local id = not gems and ME.Spell(icon.key)
		if id or gems then
			local active, none = false, false
			if gems then active, none = gemIcon(icon)
			else
				FX.SetSpellCooldown(icon, id, true)
				local cd = ME.SpellCooldown(id)
				if cd then
					local a = cd.isActive
					if a ~= nil and not ME.issecret(a) then
						active = a and not ME.Bool(cd.isOnGCD)
					else
						local d = ME.Plain(cd.duration)
						active = d ~= nil and d > 1.6
					end
				end
			end
			icon.tex:SetDesaturated(active)
			icon:SetAlpha(none and 0.5 or active and 0.75 or 1)
			if icon.wasActive and not active then
				-- Came off cooldown: flash and pop.
				icon.border:SetColor(theme.r, theme.g, theme.b, 1)
				icon.pop:Stop(); icon.pop:Play()
				icon.flash:Stop(); icon.flash:Play()
			elseif active then
				icon.border:SetColor(0, 0, 0, 1)
			end
			icon.wasActive = active
		end
	end
end

function CDs:ApplySettings()
	if not root then return end
	root:SetScale(ME.db.cooldowns.scale or 1)
	root:SetShown(ME.db.cooldowns.enabled)
end

function CDs:OnLogin()
	root = CreateFrame("Frame", "ClassEverythingCooldowns", UIParent)
	root:SetSize(SIZE, SIZE)
	ME:MakeMovable(root, "cooldowns", "Cooldowns", "CENTER", 0, -262)
	ME:Dock(root, "TOP", function() return rawget(_G, "ClassEverythingHUD") end, "BOTTOM", 0, -12)
	self:ApplySettings()
	self:Layout()

	ME:Listen("SPELLS_UPDATED", function() CDs:Layout() end)
	-- Demo: every icon, with staggered sample cooldowns on every other one.
	ME:Listen("DEMO", function(on)
		CDs:Layout()
		if not on then return end
		for i = 1, root.count or 0 do
			local icon = icons[i]
			local running = (i % 2 == 0)
			icon.tex:SetDesaturated(running)
			icon:SetAlpha(running and 0.75 or 1)
			if running then
				pcall(icon.cd.SetCooldown, icon.cd, GetTime() - i, 20 + i * 4)
			else
				pcall(icon.cd.Clear, icon.cd)
				icon.pop:Stop(); icon.pop:Play()
				icon.flash:Stop(); icon.flash:Play()
			end
		end
	end)
	ME:On("SPELL_UPDATE_COOLDOWN", function() CDs:Update() end)
	ME:On("SPELL_UPDATE_USABLE", function() CDs:Update() end)
	-- Catch cooldowns ending between events.
	ME.NewTicker(0.25, function() CDs:Update() end)
end
