-- Class Everything, Mage: the banners for procs, a shatter window, four
-- Arcane Blasts and the sheep. The banners themselves: the core's Alerts.lua.
local ME = ClassEverything
local Alerts, FX = ME.Alerts, ME.FX
local Mage = ME:NewModule("MageAlerts")

local function soundKit(name, fallbackID)
	return (SOUNDKIT and SOUNDKIT[name]) or fallbackID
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

function Mage:OnLogin()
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
			Alerts:Show("ab4", ME.SpellIcon("ArcaneBlast"), "ARCANE BLAST x4", "Full power - cheaper spells now", r, g, b)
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
	ME.NewTicker(0.5, function()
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
end
