-- ClassEverything: demo mode.
-- Plays sample content through every section (suggestions, reaction, alerts,
-- cooldowns, proc banners, XP gains, reminders, portal menu) and shows the
-- drag handles, so the layout can be arranged without being in a fight.
-- /ce demo toggles it; it ends by itself when combat starts.
local ME = ClassEverything
local Demo = ME:NewModule("Demo")
local FX = ME.FX

ME.demo = false

-- Scripted situations the HUD cycles through.
local STEPS = {
	{ situation = "OPENER", panic = "IceBarrier",
		queue = { { key = "Frostbolt", reason = "Open at max range" }, { key = "IceLance" }, { key = "FrostNova" } } },
	{ situation = "SHATTER", panic = "IceBlock",
		queue = { { key = "IceLance", reason = "Frozen - shatter", glow = true }, { key = "Frostbolt" }, { key = "ConeOfCold" } },
		reaction = { key = "FrostNova", reason = "Root, then step back" } },
	{ situation = "PROC", panic = "IceBlock",
		queue = { { key = "Pyroblast", reason = "Heating Up x3", glow = true }, { key = "FireBlast" }, { key = "Scorch" } },
		reaction = { key = "Counterspell", reason = "Interrupt!", glow = true } },
	{ situation = "PROC", panic = "ManaShield",
		queue = { { key = "ArcaneMissiles", reason = "Missile Barrage", glow = true }, { key = "ArcaneBlast" }, { key = "ArcaneWrath" } } },
	{ situation = "AOE x4", panic = "FrostNova",
		queue = { { key = "ConeOfCold", reason = "AoE - cone" }, { key = "Blizzard" }, { key = "ArcaneExplosion" } },
		reaction = { key = "IceBarrier", reason = "Shield" } },
	{ situation = "OOM", panic = "Blink",
		queue = { { key = "Shoot", reason = "Out of mana - wand" }, { key = "Frostbolt" } },
		reaction = { key = "Evocation", reason = "Out of mana" } },
}
local STEP_SECONDS = 2.6

local BANNERS = {
	{ "MissileBarrage", "MISSILE BARRAGE", "Arcane Missiles - free and fast", "ARCANE", "ArcaneMissiles" },
	{ "HeatingUp", "HEATING UP x3", "Pyroblast - 1.5s cast", "FIRE", "Pyroblast" },
	{ "FingersOfFrost", "FINGERS OF FROST", "Frostbolt, then Ice Lance", "FROST", "IceLance" },
	{ "Clearcasting", "CLEARCASTING", "Next damage spell is free", "ARCANE", "Clearcasting" },
	{ "Frozen", "FROZEN", "Shatter window", "FROST", "FrostNova" },
}

local started = 0
local panel, ticker, bannerIndex
local wasLocked = true

-- The HUD asks for this instead of the real rotation while the demo runs.
-- Another class: its own buttons, taken in turn.
local function classResult()
	local row, known = ME.COOLDOWN_ROW or {}, {}
	for _, key in ipairs(row) do if ME.Known(key) then known[#known + 1] = key end end
	if #known < 3 then known = row end
	if #known == 0 then return nil end
	local at = math.floor((GetTime() - started) / STEP_SECONDS)
	local q = {}
	for i = 1, 3 do q[i] = { key = known[(at + i - 1) % #known + 1], reason = i == 1 and "Sample suggestion" or "", glow = i == 1 and at % 2 == 0 } end
	local kit = ME.Fight and ME.Fight.kit or {}
	return { queue = q, panic = known[1], situation = "DEMO", oom = false, combo = kit.combo and at % 6 or nil,
		badge = kit.badge and { key = known[1], at = 0.6, label = "Badge" } or nil,
		reaction = kit.interrupts and ME.Known(kit.interrupts[1]) and { key = kit.interrupts[1], reason = "Interrupt!", glow = true } or nil }
end

function Demo:HUDResult()
	if not ME.isMage then return classResult() end
	local i = math.floor((GetTime() - started) / STEP_SECONDS) % #STEPS + 1
	local s = STEPS[i]
	return { queue = s.queue, reaction = s.reaction, panic = s.panic, situation = s.situation, oom = false }
end

local function buildPanel()
	panel = CreateFrame("Frame", "ClassEverythingDemoPanel", UIParent)
	panel:SetSize(430, 64)
	panel:SetPoint("TOP", 0, -90)
	panel:SetFrameStrata("DIALOG")
	panel:SetMovable(true)
	panel:EnableMouse(true)
	panel:RegisterForDrag("LeftButton")
	panel:SetScript("OnDragStart", panel.StartMoving)
	panel:SetScript("OnDragStop", panel.StopMovingOrSizing)
	FX.Glass(panel, 0.41, 0.8, 0.94, { tint = 64 })
	local logo = panel:CreateTexture(nil, "ARTWORK")
	logo:SetSize(48, 48)
	logo:SetPoint("LEFT", 8, 0)
	logo:SetTexture(ME.LOGO)
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", logo, "TOPRIGHT", 10, -2)
	title:SetText("Demo mode")
	local body = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	body:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	body:SetWidth(250)
	body:SetJustifyH("LEFT")
	body:SetText("Everything is playing sample content. Drag the blue boxes to arrange the sections.")
	local exit = FX.Button(panel, "Exit demo", 96, 24, { size = 12 })
	exit:SetPoint("RIGHT", -10, 0)
	exit:SetScript("OnClick", function() Demo:Stop() end)
	panel:Hide()
end

-- What other classes see of it: the banners every class can get.
local COMMON = {
	{ "Level", "LEVEL UP", "A new level", nil, "Interface\\Icons\\Spell_Holy_MagicalSentry" },
	{ "Rare", "RARE MOB", "Someone worth a look nearby", nil, "Interface\\Icons\\INV_Misc_Head_Dragon_01" },
	{ "Upgrade", "UPGRADE", "+12% over what you wear", nil, "Interface\\Icons\\INV_Misc_Bag_08" },
}

function Demo:Start()
	if ME.demo then return end
	if InCombatLockdown() then
		ME:Print("Demo mode can't start in combat.")
		return
	end
	if not panel then buildPanel() end
	if ME.hiddenAll and ME.Tools then ME.Tools:SetHidden(false) end
	ME.demo = true
	started = GetTime()
	bannerIndex = 0
	panel:Show()
	-- Remember whether the frames were unlocked, to leave them that way after.
	wasLocked = ME.db.locked ~= false
	ME:SetLocked(false, true)
	ME:Fire("DEMO", true)

	-- Sample proc banners, one after another.
	ticker = ME.NewTicker(2.2, function()
		if not ME.demo or not ME.Alerts then return end
		local set = ME.isMage and BANNERS or COMMON
		bannerIndex = bannerIndex % #set + 1
		local b = set[bannerIndex]
		local t = b[4] and FX.themes[b[4]] or FX.Theme()
		local sound = (bannerIndex == 1) and ((SOUNDKIT and SOUNDKIT.UI_70_ARTIFACT_FORGE_TRAIT_GOLD_TRAIT) or 54125) or nil
		ME.Alerts:Show("demo" .. b[1], b[4] and ME.SpellIcon(b[5]) or b[5], b[2], b[3], t.r, t.g, t.b, sound)
	end)
	ME:Print("Demo mode on. /ce demo (or the Exit button) to stop.")
end

function Demo:Stop(fromCombat)
	if not ME.demo then return end
	ME.demo = false
	if ticker then ticker:Cancel() ticker = nil end
	if panel then panel:Hide() end
	ME:SetLocked(wasLocked, true)
	ME:Fire("DEMO", false, fromCombat)
	ME:Print("Demo mode off. Positions saved." .. (wasLocked and "" or " The frames stay unlocked (/ce lock)."))
end

function Demo:Toggle()
	if ME.demo then self:Stop() else self:Start() end
end

function Demo:OnLogin()
	-- Fires just before combat lockdown, so secure frames can still be reset.
	ME:On("PLAYER_REGEN_DISABLED", function()
		if ME.demo then Demo:Stop(true) end
	end)
end
