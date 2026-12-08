-- MageEverything: WeakAuras-style proc banners.
-- An icon and label pop in above the character, shimmer, float and fade.
local _, ME = ...
local Alerts = ME:NewModule("Alerts")
local FX = ME.FX

local root
local pool, active = {}, {}
-- Banner text wraps at this width, so long notes (pace, records) stay readable.
local TEXT_W = 320
local GAP = 6

local function soundKit(name, fallbackID)
	return (SOUNDKIT and SOUNDKIT[name]) or fallbackID
end

local function create()
	local f = CreateFrame("Frame", nil, root)
	f:SetSize(260, 44)
	f.meHeight = 44

	local icon = FX.Icon(f, 40)
	icon:SetPoint("TOPLEFT", 0, 0)
	icon.cd:Hide()
	icon.border = FX.Border(icon, 2, 1, 1, 1, 1)
	f.icon = icon

	local glow = f:CreateTexture(nil, "BACKGROUND")
	glow:SetTexture("Interface\\Cooldown\\star4")
	glow:SetBlendMode("ADD")
	glow:SetSize(120, 120)
	glow:SetPoint("CENTER", icon, "CENTER")
	f.glow = glow
	local spin = glow:CreateAnimationGroup()
	spin:SetLooping("REPEAT")
	local rot = spin:CreateAnimation("Rotation")
	rot:SetDegrees(360); rot:SetDuration(4)
	f.spin = spin

	local text = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	text:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, 3)
	text:SetWidth(TEXT_W)
	text:SetJustifyH("LEFT")
	text:SetWordWrap(true)
	text:SetMaxLines(2)
	f.text = text
	local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	sub:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -1)
	sub:SetWidth(TEXT_W)
	sub:SetJustifyH("LEFT")
	sub:SetWordWrap(true)
	sub:SetMaxLines(5)
	f.sub = sub

	-- Pop in, hold, float up and fade out.
	local ag = f:CreateAnimationGroup()
	local s = ag:CreateAnimation("Scale")
	s:SetScaleFrom(1.7, 1.7); s:SetScaleTo(1, 1); s:SetOrigin("CENTER", 0, 0)
	s:SetDuration(0.18); s:SetSmoothing("OUT"); s:SetOrder(1)
	local a1 = ag:CreateAnimation("Alpha")
	a1:SetFromAlpha(0); a1:SetToAlpha(1); a1:SetDuration(0.12); a1:SetOrder(1)
	local hold = ag:CreateAnimation("Alpha")
	hold:SetFromAlpha(1); hold:SetToAlpha(1); hold:SetDuration(1.6); hold:SetOrder(2)
	f.hold = hold
	local up = ag:CreateAnimation("Translation")
	up:SetOffset(0, 36); up:SetDuration(0.6); up:SetSmoothing("IN"); up:SetOrder(3)
	local a2 = ag:CreateAnimation("Alpha")
	a2:SetFromAlpha(1); a2:SetToAlpha(0); a2:SetDuration(0.6); a2:SetOrder(3)
	ag:SetScript("OnFinished", function()
		f:Hide()
		f.spin:Stop()
		for i, x in ipairs(active) do
			if x == f then table.remove(active, i) break end
		end
		pool[#pool + 1] = f
		Alerts:Restack()
	end)
	f.anim = ag
	return f
end

-- Stacked downwards from the anchor (away from the reminders above it),
-- oldest on top; each banner as tall as its wrapped text.
function Alerts:Restack()
	local y = 0
	for _, f in ipairs(active) do
		f:ClearAllPoints()
		f:SetPoint("TOP", root, "TOP", 0, -y)
		y = y + f.meHeight + GAP
	end
end

-- Show a banner. `id` de-duplicates: a banner already on screen is restarted.
function Alerts:Show(id, icon, title, subtitle, r, g, b, sound)
	if not root or not ME.db.alerts.enabled then return end
	local f
	for _, x in ipairs(active) do
		if x.id == id then f = x break end
	end
	if not f then
		-- At most three at once, so the stack never climbs into the
		-- reminders above it: the oldest makes way.
		while #active >= 3 do
			local old = table.remove(active, 1)
			old.anim:Stop()
			old.spin:Stop()
			old:Hide()
			pool[#pool + 1] = old
		end
		f = table.remove(pool) or create()
		active[#active + 1] = f
	end
	f.id = id
	f.icon.tex:SetTexture(icon)
	f.icon.border:SetColor(r, g, b, 1)
	f.glow:SetVertexColor(r, g, b, 0.9)
	f.text:SetText(title)
	f.text:SetTextColor(r, g, b)
	f.sub:SetText(subtitle or "")
	f:SetWidth(50 + TEXT_W)
	self:Restack()
	-- Height from the wrapped text; long notes stay up a little longer.
	local th = ME.Plain(f.text:GetStringHeight(), 22) or 22
	local sh = (subtitle and subtitle ~= "") and (ME.Plain(f.sub:GetStringHeight(), 14) or 14) or 0
	f.meHeight = math.max(44, math.ceil(th + sh + 6))
	local function width(fs)
		local get = fs.GetUnboundedStringWidth or fs.GetStringWidth
		return ME.Plain(get(fs), TEXT_W) or TEXT_W
	end
	local tw = math.min(TEXT_W, math.max(width(f.text), (subtitle and subtitle ~= "") and width(f.sub) or 0))
	f:SetSize(50 + math.ceil(tw), f.meHeight)
	local len = type(subtitle) == "string" and not ME.issecret(subtitle) and #subtitle or 0
	f.hold:SetDuration(math.min(6, 1.6 + math.max(0, len - 40) / 25))
	f:Show()
	f.anim:Stop()
	f.anim:Play()
	f.spin:Play()
	self:Restack()
	if sound and ME.db.alerts.sound then
		pcall(PlaySound, sound, "Master")
	end
end

local PROC_TEXT = {
	MissileBarrage = { "MISSILE BARRAGE", "Arcane Missiles - free and fast", "ARCANE", "ArcaneMissiles" },
	Clearcasting   = { "CLEARCASTING", "Next damage spell is free", "ARCANE", "Clearcasting" },
	FingersOfFrost = { "FINGERS OF FROST", "Frostbolt, then Ice Lance", "FROST", "IceLance" },
	HeatingUp      = { "HEATING UP x3", "Pyroblast - 1.5s cast", "FIRE", "Pyroblast" },
}

local function themeColor(school)
	local t = FX.themes[school] or FX.Theme()
	return t.r, t.g, t.b
end

function Alerts:ApplySettings()
	if root then root:SetScale(ME.db.alerts.scale or 1) end
end

function Alerts:OnLogin()
	root = CreateFrame("Frame", "MageEverythingAlerts", UIParent)
	root:SetSize(260, 50)
	ME:MakeMovable(root, "alerts", "Proc alerts", "CENTER", 0, 150)
	self:ApplySettings()

	local procSound = soundKit("UI_70_ARTIFACT_FORGE_TRAIT_GOLD_TRAIT", 54125)

	-- Procs detected by the state tracker (auras, mana cost, cast time).
	ME:Listen("PROC", function(name, on)
		local p = PROC_TEXT[name]
		if not on or not p then return end
		local r, g, b = themeColor(p[3])
		Alerts:Show("proc" .. name, ME.SpellIcon(p[4]), p[1], p[2], r, g, b, procSound)
	end)

	-- Effects inferred from the player's own casts.
	ME:Listen("MEM_PROC", function(name)
		if name == "Frozen" then
			if ME.Known("IceLance") or ME.spec == "FROST" then
				local r, g, b = themeColor("FROST")
				Alerts:Show("frozen", ME.SpellIcon("FrostNova"), "FROZEN", "Shatter window", r, g, b)
			end
		elseif name == "ArcaneBlast4" then
			local r, g, b = themeColor("ARCANE")
			Alerts:Show("ab4", ME.SpellIcon("ArcaneBlast"), "ARCANE BLAST x4", "Full power - watch your mana", r, g, b)
		end
	end)

	-- Polymorph about to run out (timer from your own cast). These banners
	-- belong to the sheep timer: off with it.
	local function sheepOn() return ME.db.hud.sheepTimer ~= false end
	local sheepWarned = true
	ME:Listen("SHEEP", function() sheepWarned = false end)
	ME:Listen("SHEEP_ENDED", function() sheepWarned = true end)
	ME:Listen("SHEEP_BROKE", function(why)
		sheepWarned = true
		if not sheepOn() then return end
		Alerts:Show("sheep", ME.SpellIcon("Polymorph"), "SHEEP BROKE", why or "", 1, 0.25, 0.25,
			(SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959)
	end)
	C_Timer.NewTicker(0.5, function()
		if sheepWarned then return end
		local left = ME.SheepRemaining()
		if left <= 0 then
			sheepWarned = true
		elseif left < 5 and ME.state.inCombat then
			sheepWarned = true
			if not sheepOn() then return end
			Alerts:Show("sheep", ME.SpellIcon("Polymorph"), "SHEEP ENDING", "Polymorph again", 0.95, 0.55, 0.95)
		end
	end)

	ME:On("PLAYER_LEVEL_UP", function(level)
		local t = FX.Theme()
		Alerts:Show("levelup", t.icon, "LEVEL " .. tostring(level), t.name .. " Mage", 1, 0.82, 0.1)
	end)

	ME:Listen("NEW_SPELL", function(key)
		local t = FX.Theme()
		Alerts:Show("new" .. key, ME.SpellIcon(key), "NEW SPELL", ME.SpellLabel(key), t.r, t.g, t.b)
	end)
end
