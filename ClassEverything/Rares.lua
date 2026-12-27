-- ClassEverything: rare mob alerts.
--
-- A banner and sound when a rare or rare-elite enemy shows up: from its
-- nameplate, your target or mouseover, and from the game's minimap
-- "vignettes" (the star icons) where the client has them. Each one is
-- announced once, then again only after the repeat time.
local _, ME = ...
local Rares = ME:NewModule("Rares")

local function db() return ME.db.rares end

local seen = {} -- name -> time last announced
local RARE = { rare = "RARE", rareelite = "RARE ELITE", worldboss = "WORLD BOSS" }

local function announce(key, title, name, detail, icon)
	local d = db()
	local now = GetTime()
	if seen[key] and now - seen[key] < (d.repeatAfter or 300) then return false end
	seen[key] = now
	local kit = rawget(_G, "SOUNDKIT") or {}
	ME.Alerts:Show("rare" .. key, icon or "Interface\\Icons\\INV_Misc_Head_Dragon_01", title, name .. (detail and ("  " .. detail) or ""),
		0.75, 0.75, 1, d.sound and (kit.RAID_WARNING or 8959) or nil)
	if d.chat then ME:Print(("%s: %s%s"):format(title, name, detail and (" " .. detail) or "")) end
	if ME.SessionLog then pcall(ME.SessionLog, "RARE", name .. (detail and (" " .. detail) or "")) end
	return true
end
Rares.Announce = announce

local function checkUnit(unit)
	if not db().enabled or not unit then return end
	if not ME.Bool(UnitExists(unit)) or ME.Bool(UnitIsDead(unit)) then return end
	local class = ME.Plain(UnitClassification(unit))
	local title = class and RARE[class]
	if not title then return end
	-- Rares that belong to players (pets) or are friendly are not finds.
	if ME.Bool(UnitIsPlayer(unit)) or not ME.Bool(UnitCanAttack("player", unit)) then return end
	local name = ME.Plain((UnitName(unit)))
	if not name then return end
	local level = ME.Plain(UnitLevel(unit))
	announce(name, title, name, (level and level > 0) and ("level " .. level) or nil)
end

local function checkVignette(guid)
	if not db().enabled or not db().vignettes then return end
	local V = rawget(_G, "C_VignetteInfo")
	if not (V and V.GetVignetteInfo and guid) then return end
	local info = ME.Try(V.GetVignetteInfo, guid)
	if type(info) ~= "table" then return end
	local name = ME.Plain(info.name)
	if not name or name == "" or ME.Bool(info.isDead) then return end
	announce("v:" .. name, "NEARBY", name, "(on the minimap)", "Interface\\Icons\\INV_Misc_Map_01")
end

function Rares:OnLogin()
	ME:On("NAME_PLATE_UNIT_ADDED", checkUnit)
	ME:On("PLAYER_TARGET_CHANGED", function() checkUnit("target") end)
	ME:On("UPDATE_MOUSEOVER_UNIT", function() checkUnit("mouseover") end)
	ME:On("VIGNETTE_MINIMAP_UPDATED", function(guid, onMinimap) if onMinimap ~= false then checkVignette(guid) end end)
	ME:On("VIGNETTES_UPDATED", function()
		local V = rawget(_G, "C_VignetteInfo")
		local list = V and V.GetVignettes and ME.Try(V.GetVignettes)
		if type(list) == "table" then for _, guid in ipairs(list) do checkVignette(guid) end end
	end)
end
