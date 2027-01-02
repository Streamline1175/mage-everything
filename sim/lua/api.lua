-- Class Everything simulator: the game API the addon calls.
--
-- Each function reads the simulated world. After they are defined, every
-- one that the client documentation flags is wrapped so that it behaves
-- like the client's version: return values turn secret while the matching
-- restriction applies (struct fields marked NeverSecret stay readable), and
-- secret arguments are refused where the client refuses them.
local UI, W = SIMUI, SIMWORLD
local P = W.player
local ST = UI.state
local rawtype = SIMRAWTYPE or type
local DOCS = SIMDOCS or { api = {}, structs = {} }
local reveal, Secret, issecret = UI.reveal, UI.Secret, UI.issecret
local A = {} -- name -> function (dotted names for namespaces)
local function U(tok) return W.unit(tok) end
local function plain(v) return reveal(v) end

---------------------------------------------------------------------------
-- Global strings
---------------------------------------------------------------------------
local STRINGS = {
	LOOT_ITEM_SELF = "You receive loot: %s.", LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d.",
	LOOT_ITEM_PUSHED_SELF = "You receive item: %s.", LOOT_ITEM_PUSHED_SELF_MULTIPLE = "You receive item: %sx%d.",
	LOOT_ITEM = "%s receives loot: %s.", LOOT_ITEM_MULTIPLE = "%s receives loot: %sx%d.",
	LOOT_ITEM_PUSHED = "%s receives item: %s.", LOOT_ITEM_PUSHED_MULTIPLE = "%s receives item: %sx%d.",
	COMBATLOG_XPGAIN_FIRSTPERSON = "%s dies, you gain %d experience.", COMBATLOG_XPGAIN_FIRSTPERSON_UNNAMED = "You gain %d experience.",
	ERR_ZONE_EXPLORED_XP = "Discovered %s: %d experience gained", ERR_QUEST_REWARD_EXP_I = "Experience gained: %d.",
	ERR_INV_FULL = "Inventory is full.", ERR_BAG_FULL = "That bag is full.", ERR_LOOT_NO_SPACE = "You don't have enough room.",
	ERR_INVENTORY_FULL = "Inventory is full.", ERR_ITEM_MAX_COUNT = "You can't carry any more of those items.",
	ERR_QUEST_LOG_FULL = "Your quest log is full.", ERR_NOT_ENOUGH_MONEY = "You don't have enough money.",
	ERR_TRADE_COMPLETE = "Trade complete.", INSTANCE_RESET_SUCCESS = "%s has been reset.",
	GOLD_AMOUNT = "%d Gold", SILVER_AMOUNT = "%d Silver", COPPER_AMOUNT = "%d Copper",
	YOU_LOOT_MONEY = "You loot %s", LOOT_MONEY_SPLIT = "Your share of the loot is %s.",
	INVTYPE_2HWEAPON = "Two-Hand", INVTYPE_WEAPON = "One-Hand", INVTYPE_HEAD = "Head", INVTYPE_CHEST = "Chest",
	ACCEPT = "Accept", DECLINE = "Decline", CANCEL = "Cancel", OKAY = "Okay", CLOSE = "Close", YES = "Yes", NO = "No",
	BINDING_HEADER_MAGEEVERYTHING = nil,
}
for k, v in pairs(STRINGS) do rawset(_G, k, v) end

---------------------------------------------------------------------------
-- Enums and constants
---------------------------------------------------------------------------
Enum = {
	SpellBookSpellBank = { Player = 0, Pet = 1 },
	SpellBookItemType = { None = 0, Spell = 1, FutureSpell = 2, PetAction = 3, Flyout = 4 },
	PowerType = { Mana = 0, Rage = 1, Focus = 2, Energy = 3, HealthCost = -2 },
	LuaCurveType = { Linear = 0, Step = 1, Cosine = 2 },
	StatusBarInterpolation = { Immediate = 0, ExponentialEaseOut = 1 },
	StatusBarTimerDirection = { ElapsedTime = 0, RemainingTime = 1 },
	TooltipDataType = { Item = 0, Spell = 1, Unit = 2, Corpse = 3, Object = 4 },
	AddOnProfilerMetric = { SessionAverageTime = 0, RecentAverageTime = 1, EncounterAverageTime = 2, LastTime = 3, PeakTime = 4,
		CountTimeOver1Ms = 5, CountTimeOver5Ms = 6, CountTimeOver10Ms = 7, CountTimeOver50Ms = 8, CountTimeOver100Ms = 9,
		CountTimeOver500Ms = 10, CountTimeOver1000Ms = 11 },
	ItemQuality = { Poor = 0, Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5 },
	ItemClass = { Consumable = 0, Container = 1, Weapon = 2, Gem = 3, Armor = 4, Reagent = 5, Projectile = 6, Tradegoods = 7, Recipe = 9, Quest = 12, Key = 13, Miscellaneous = 15 },
	QuestFrequency = { Default = 0, Daily = 1, Weekly = 2 },
	BagIndex = { Accountbanktab = -3, Characterbanktab = -2, Keyring = -1, Backpack = 0, Bag_1 = 1, Bag_2 = 2, Bag_3 = 3, Bag_4 = 4, ReagentBag = 5,
		CharacterBankTab_1 = 6, CharacterBankTab_2 = 7, CharacterBankTab_3 = 8, CharacterBankTab_4 = 9, CharacterBankTab_5 = 10, CharacterBankTab_6 = 11,
		CharacterBankTab_7 = 12, CharacterBankTab_8 = 13, CharacterBankTab_9 = 14, AccountBankTab_1 = 15 },
	UIWidgetVisualizationType = {},
}
CurveConstants = { ScaleTo100 = 1, Reverse = 2 }
WOW_PROJECT_CAMELOT = 18
WOW_PROJECT_ID = 18
WOW_PROJECT_MAINLINE = 1
WOW_PROJECT_CLASSIC = 2
LE_EXPANSION_LEVEL_CURRENT = 0
MAX_PLAYER_LEVEL = 60

---------------------------------------------------------------------------
-- Time, build, realm
---------------------------------------------------------------------------
A.GetTime = function() return W.now end
A.time = function() return 1764800000 + math.floor(W.now - W.startedAt) end
A.GetServerTime = A.time
-- A real calendar (UTC) for any time: days since 1970 to year, month, day.
local function civil(t)
	local z = math.floor(t / 86400) + 719468
	local era = math.floor(z / 146097)
	local doe = z - era * 146097
	local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
	local y = yoe + era * 400
	local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
	local mp = math.floor((5 * doy + 2) / 153)
	local d = doy - math.floor((153 * mp + 2) / 5) + 1
	local m = mp < 10 and mp + 3 or mp - 9
	if m <= 2 then y = y + 1 end
	local wday = (math.floor(t / 86400) + 4) % 7 + 1 -- 1 = Sunday
	return y, m, d, wday
end
local DAYS = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
local MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" }
A.date = function(fmt, t)
	t = t or A.time()
	local secs = t % 86400
	local h, m, s = math.floor(secs / 3600), math.floor(secs / 60) % 60, secs % 60
	local Y, M, D, wd = civil(t)
	local yday
	do
		-- Day of the year: days since 1 January of Y.
		local function daysFrom(y, mo, d)
			y = mo <= 2 and y - 1 or y
			local era = math.floor(y / 400)
			local yoe = y - era * 400
			local doy = math.floor((153 * (mo > 2 and mo - 3 or mo + 9) + 2) / 5) + d - 1
			local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
			return era * 146097 + doe - 719468
		end
		yday = math.floor(t / 86400) - daysFrom(Y, 1, 1) + 1
	end
	if fmt == "*t" or fmt == "!*t" then return { year = Y, month = M, day = D, hour = h, min = m, sec = s, wday = wd, yday = yday, isdst = false } end
	fmt = fmt or "%c"
	local yy, mm, dd = ("%02d"):format(Y % 100), ("%02d"):format(M), ("%02d"):format(D)
	return (fmt:gsub("%%(%a)", { H = ("%02d"):format(h), M = ("%02d"):format(m), S = ("%02d"):format(s), Y = tostring(Y), m = mm, d = dd, y = yy,
		I = ("%02d"):format((h % 12 == 0) and 12 or h % 12), p = h < 12 and "AM" or "PM", c = ("%s/%s/%s %02d:%02d:%02d"):format(mm, dd, yy, h, m, s),
		x = ("%s/%s/%s"):format(mm, dd, yy), X = ("%02d:%02d:%02d"):format(h, m, s), A = DAYS[wd], a = DAYS[wd]:sub(1, 3), B = MONTHS[M], b = MONTHS[M]:sub(1, 3),
		j = ("%03d"):format(yday) }))
end
A.debugprofilestop = function() return W.now * 1000 end
A.GetFramerate = function() return 60 end
A.GetNetStats = function() return 0, 0, 42, 48 end
A.GetBuildInfo = function() return "1.60.1", "70938", "Nov 25 2026", 16001, "", "", 16001 end
A.GetLocale = function() return "enUS" end
A.GetRealmName = function() return P.realm end
A.GetNormalizedRealmName = function() return P.realm end
A.IsLoggedIn = function() return W.loggedIn or false end
A.InCombatLockdown = function() return P.lockdown == true end
A.IsTrialAccount = function() return false end

---------------------------------------------------------------------------
-- Units
---------------------------------------------------------------------------
A.UnitExists = function(t) local u = U(t) return u ~= nil and (u == P or not u.removed) end
A.UnitGUID = function(t) local u = U(t) return u and u.guid end
-- Your own second part: this game gives a surname there ("El", "Incendio").
A.UnitName = function(t) local u = U(t) if not u then return nil end return u.name, u == P and P.surname or nil end
A.GetUnitName = function(t, server) local u = U(t) return u and u.name end
A.UnitLevel = function(t) local u = U(t) if not u then return 0 end if u.classification == "worldboss" then return -1 end return u.level end
A.UnitEffectiveLevel = A.UnitLevel
local CLASS_ID = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, SHAMAN = 7, MAGE = 8, WARLOCK = 9, DRUID = 11 }
A.UnitClass = function(t) local u = U(t) if not u then return nil end if u == P then return P.className, P.class, CLASS_ID[P.class] end if u.class then return u.class:sub(1, 1) .. u.class:sub(2):lower(), u.class, 1 end return nil end
A.UnitClassBase = function(t) local _, c = A.UnitClass(t) return c end
A.UnitRace = function(t) local u = U(t) if u == P then return P.raceName, P.race, 5 end end
A.UnitFactionGroup = function(t) local u = U(t) if u == P or (u and u.isPlayer and not u.hostile) then return P.faction, P.faction end end
A.UnitSex = function() return 2 end
A.UnitHealth = function(t) local u = U(t) return u and math.floor(u.hp) or 0 end
A.UnitHealthMax = function(t) local u = U(t) return u and u.hpMax or 0 end
A.UnitHealthMissing = function(t) local u = U(t) return u and (u.hpMax - math.floor(u.hp)) or 0 end
A.UnitHealthPercent = function(t, pred, curve)
	local u = U(t)
	local v = u and u.hpMax > 0 and u.hp / u.hpMax or 0
	if curve and curve.Evaluate then v = curve:Evaluate(v) end
	return v
end
A.UnitPower = function(t, kind) local u = U(t) if not u then return 0 end return math.floor(u == P and P.mana or u.mana or 0) end
A.UnitPowerMax = function(t, kind) local u = U(t) if not u then return 0 end return u == P and P.manaMax or u.manaMax or 0 end
A.UnitPowerPercent = function(t, kind, unmod, curve)
	local u = U(t)
	if not u then return 0 end
	local mx = u == P and P.manaMax or u.manaMax or 0
	local v = mx > 0 and (u == P and P.mana or u.mana) / mx or 0
	if curve and curve.Evaluate then v = curve:Evaluate(v) end
	return v
end
A.UnitPowerType = function(t) local u = U(t) if not u then return 0, "MANA" end if u == P or (u.manaMax or 0) > 0 then return 0, "MANA" end return 1, "RAGE" end
A.UnitCanAttack = function(a, b) local x, y = U(a), U(b) return (x and y and ((x == P and y.hostile) or (y == P and x.hostile))) or false end
A.UnitCanAssist = function(a, b) local y = U(b) return y ~= nil and not y.hostile end
A.UnitIsEnemy = A.UnitCanAttack
A.UnitIsFriend = function(a, b) local y = U(b) return y ~= nil and not y.hostile end
A.UnitIsDead = function(t) local u = U(t) return u ~= nil and not u.alive end
A.UnitIsDeadOrGhost = A.UnitIsDead
A.UnitIsGhost = function() return false end
A.UnitIsUnit = function(a, b) local x, y = U(a), U(b) return x ~= nil and x == y end
A.UnitIsPlayer = function(t) local u = U(t) return u ~= nil and (u == P or u.isPlayer) end
A.UnitPlayerControlled = A.UnitIsPlayer
A.UnitIsConnected = function(t) return U(t) ~= nil end
A.UnitIsVisible = function(t) local u = U(t) return u ~= nil and (u == P or u.dist < 100) end
A.UnitIsTapDenied = function(t) local u = U(t) return u ~= nil and (u.tapDenied or u.others) or false end
A.UnitIsTrivial = function(t) local u = U(t) return u ~= nil and u ~= P and u.level <= W.greyLevel(P.level) end
A.UnitReaction = function(a, b) local y = U(b) or U(a) if not y then return nil end if y == P then return 5 end return y.reaction end
A.UnitClassification = function(t) local u = U(t) return u and (u.classification or "normal") or "normal" end
A.UnitCreatureType = function(t) local u = U(t) if not u or u == P then return nil end return u.creature, u.creatureID end
A.UnitCreatureFamily = function(t) local u = U(t) return u and u.family end
A.UnitAffectingCombat = function(t) local u = U(t) if u == P then return P.combat end return u ~= nil and u.aggro or false end
A.UnitThreatSituation = function(a, b)
	local x, y = U(a), U(b)
	-- nil: you are not on that enemy's threat list (`others`: someone else's).
	if x == P and y then return y.aggro and not y.others and (y.threat or 3) or nil end
	if x == P then for _, u in pairs(W.units) do if u.aggro and u.alive then return 3 end end return 0 end
	return nil
end
A.UnitDetailedThreatSituation = function(a, b) local y = U(b) if y and y.aggro then return true, 3, 100, 100, 1000 end return false, 0, 0, 0, 0 end
A.UnitCastingInfo = function(t)
	local u = U(t)
	local c = u and u.cast
	if not c or c.channel then return nil end
	return c.s.name, c.s.name, c.s.icon or 136243, c.start * 1000, c.endAt * 1000, false, c.guid, u ~= P and not u.interruptible, c.id, 1, (c.pushback or 0) * 1000
end
A.UnitChannelInfo = function(t)
	local u = U(t)
	local c = u and u.cast
	if not c or not c.channel then return nil end
	return c.s.name, c.s.name, c.s.icon or 136243, c.start * 1000, c.endAt * 1000, false, false, c.id, false, 0
end
A.UnitCastingDuration = function(t) local u = U(t) local c = u and u.cast if not c then return nil end return W.duration(c.start, c.endAt - c.start, W.restricted("cast") and u ~= P) end
A.UnitChannelDuration = A.UnitCastingDuration
A.UnitIsGameObject = function(t) local u = U(t) return u ~= nil and u.node ~= nil end
A.UnitIsInInteractRange = function(t) local u = U(t) return u ~= nil and u.dist <= 5 end
A.UnitOnTaxi = function(t) return t == "player" and P.onTaxi ~= nil end
A.UnitXP = function(t) return t == "player" and P.xp or 0 end
A.UnitXPMax = function(t) return t == "player" and W.xpMax() or 0 end
A.UnitInParty = function(t) local u = U(t) return u ~= nil and (u == P and P.group or u.party) or false end
A.UnitInRaid = function() return nil end
A.UnitIsGroupLeader = function(t) return t == "player" end
-- The player's world position follows the map position (yards); others sit
-- around the player, so distances between units are unchanged.
A.UnitPosition = function(t)
	local u = U(t)
	if not u then return nil end
	local oy, ox = -(P.mapY or 0.48) * 3000, -(P.mapX or 0.52) * 4000
	if u == P then return oy, ox, 0, 0 end
	return oy + u.dist * math.cos(u.angle), ox + u.dist * math.sin(u.angle), 0, 0
end
A.UnitDistanceSquared = function(t) local u = U(t) if not u then return nil, false end return u == P and 0 or u.dist * u.dist, true end
A.UnitShouldDisplaySpellTargetName = function(t) local u = U(t) return u ~= nil and u.cast ~= nil end
A.UnitSpellTargetName = function(t) local u = U(t) if u and u.cast then return P.name end end
A.UnitSpellTargetClass = function(t) local u = U(t) if u and u.cast then return "MAGE" end end
A.PlayerIsSpellTarget = function(t) local u = U(t) return u ~= nil and u.cast ~= nil end
A.UnitIsQuestBoss = function() return false end
A.UnitSelectionColor = function(t) local u = U(t) if u and u.hostile then return 1, 0, 0, 1 end return 0, 1, 0, 1 end
A.UnitGetIncomingHeals = function() return 0 end
-- (Mana Shield is not in the game's total.)
A.UnitGetTotalAbsorbs = function(t) local u = U(t) if u ~= P then return 0 end local a = W.findAura(P, "Ice Barrier") return a and a.absorb or 0 end
A["C_CombatText.GetCurrentEventInfo"] = function()
	local i = W.combatTextInfo or {}
	return i[1], i[2], i[3]
end
A["C_StringUtil.RoundToNearestString"] = function(v)
	local s = tostring(math.floor(reveal(v) + 0.5))
	return UI.issecret(v) and Secret(s) or s
end
-- The game's damage meter: absorbs of this fight by spell. W.meterAbsorbs: {}
-- where it counts them.
A["C_DamageMeter.IsDamageMeterAvailable"] = function() return true, "" end
A["C_DamageMeter.GetCombatSessionSourceFromType"] = function(session, kind)
	local list, sum = {}, 0
	local function s(v) return P.combat and W.mode.secrets ~= "off" and Secret(v) or v end
	for id, n in pairs(kind == 4 and W.meterAbsorbs or {}) do list[#list + 1] = { spellID = s(id), totalAmount = s(n) } sum = sum + n end
	return { combatSpells = list, maxAmount = s(sum), totalAmount = s(sum) }
end
A.UnitGetDetailedHealPrediction = function(t, healer, calc) return calc end
A.CreateUnitHealPredictionCalculator = function()
	local c = {}
	for _, m in ipairs({ "SetIncomingHealClampMode", "SetIncomingHealOverflowPercent", "SetMaximumHealthMode", "SetDamageAbsorbClampMode", "SetHealAbsorbClampMode", "SetHealAbsorbMode", "Reset" }) do c[m] = function() end end
	c.GetIncomingHeals = function() return 0, 0, 0, false end
	c.GetDamageAbsorbs = function() return Secret(A.UnitGetTotalAbsorbs("player")), false end
	c.GetHealAbsorbs = function() return 0, false end
	c.GetPredictedValues = function() return 0, 0 end
	return c
end
A.GetRaidTargetIndex = function(t) local u = U(t) return u and u.raid end
A.SetRaidTarget = function(t, i) local u = U(t) if u then u.raid = i ~= 0 and i or nil W.fire("RAID_TARGET_UPDATE") end end
-- Item and interact-distance checks in combat: on enemies only, and with
-- W.rangeBlocked (a stricter client) not even there.
local function rangeBlocked(what, t)
	local u = U(t)
	if not (P.combat and u) then return false end
	if W.rangeBlocked then W.fire("ADDON_ACTION_BLOCKED", "ClassEverything", what .. "()") return true end
	if not u.hostile then UI.Violation("protected", what .. " on a friend in combat (blocked)") return true end
	return false
end
A.CheckInteractDistance = function(t, i)
	local u = U(t)
	if not u then return false end
	if rangeBlocked("CheckInteractDistance", t) then return nil end
	local small = P.race == "Tauren" and 2 or P.race == "Scourge" and 1 or 0
	return u.dist <= (({ 28 - small, 8, 8 - small, 28 - small - (small == 2 and 1 or 0) })[i] or 10)
end
A.GetUnitSpeed = function(t) if t == "player" then local s = P.moving and 7 or 0 if P.onTaxi then s = 25 end return s, 7, 4.5, 4.7 end return 0, 7, 4.5, 4.7 end
A.GetPlayerFacing = function() return P.facing end
A.GetMinimapShape = function() return W.minimapShape or "ROUND" end
A.IsMounted = function() return P.mounted end
A.IsFlying = function() return P.onTaxi ~= nil end
A.IsSwimming = function() return false end
A.IsFalling = function() return false end
A.IsIndoors = function() return false end
A.IsOutdoors = function() return true end
A.IsResting = function() return W.zone.resting or false end
A.IsStealthed = function() return false end

-- Curves (UnitHealthPercent and friends evaluate them inside the client).
local curveMT = { __index = {
	SetType = function(c, t) c.type = t end,
	AddPoint = function(c, x, y) table.insert(c.points, { x, y }); table.sort(c.points, function(a, b) return a[1] < b[1] end) end,
	ClearPoints = function(c) c.points = {} end,
	Evaluate = function(c, x)
		if issecret(x) then
			UI.Violation("secret", "Curve:Evaluate() was given a secret value (the client refuses this from add-ons)")
			error("Evaluate(): secret values are not allowed", 2)
		end
		local p = c.points
		if #p == 0 then return x end
		if x <= p[1][1] then return p[1][2] end
		for i = 2, #p do
			if x <= p[i][1] then
				if c.type == 1 then return p[i - 1][2] end
				local a, b = p[i - 1], p[i]
				return a[2] + (b[2] - a[2]) * (x - a[1]) / (b[1] - a[1])
			end
		end
		return p[#p][2]
	end,
	GetPoints = function(c) return c.points end,
} }
A["C_CurveUtil.CreateCurve"] = function() return setmetatable({ points = {}, type = 0 }, curveMT) end
A["C_CurveUtil.CreateColorCurve"] = function()
	local c = setmetatable({ points = {}, type = 0 }, curveMT)
	c.Evaluate = function(self, x) x = reveal(x) local best = self.points[1] for _, p in ipairs(self.points) do if x >= p[1] then best = p end end return best and best[2] end
	return c
end

---------------------------------------------------------------------------
-- Secrets
---------------------------------------------------------------------------
A["C_Secrets.ShouldSpellAuraBeSecret"] = function() return W.restricted("aura") end
A["C_Secrets.ShouldAurasBeSecret"] = function() return W.restricted("aura") end
A["C_Secrets.ShouldCooldownsBeSecret"] = function() return W.restricted("cooldown") end
A["C_Secrets.ShouldUnitStatsBeSecret"] = function() return W.restricted("stats") end
A["C_Secrets.ShouldUnitPowerBeSecret"] = function() return W.restricted("power") end
A["C_Secrets.ShouldUnitSpellCastBeSecret"] = function() return W.restricted("cast") end
A["C_Secrets.ShouldUnitIdentityBeSecret"] = function() return W.restricted("identity") end
A["C_Secrets.ShouldSpellCooldownBeSecret"] = function() return W.restricted("cooldown") end
A["C_Secrets.ShouldUnitHealthMaxBeSecret"] = function() return W.restricted("stats") end
A["C_Secrets.HasSecretRestrictions"] = function() return W.restricted("any") end

---------------------------------------------------------------------------
-- Spells
---------------------------------------------------------------------------
local function S(x) return W.spell(reveal(x)) end
A["C_Spell.GetSpellName"] = function(id) local s = S(id) return s and s.name or W.gatheringName(reveal(id)) end
A["C_Spell.GetSpellTexture"] = function(id)
	local s = S(id)
	local c = not s and SIMCLASSES and SIMCLASSES[P.class]
	local t = c and (c.talents[reveal(id)] or c.talents[tostring(reveal(id))])
	local icon = s and (s.icon or 136243) or t and t[4]
	return icon, icon
end
A["C_Spell.GetSpellInfo"] = function(id)
	local s = S(id)
	if not s then return nil end
	return { name = s.name, iconID = s.icon or 136243, originalIconID = s.icon or 136243, castTime = math.floor(W.castTime(s) * 1000), minRange = 0, maxRange = (s.range or 0) < 50000 and (s.range or 0) or 0, spellID = s.id }
end
A["C_Spell.DoesSpellExist"] = function(id) return S(id) ~= nil end
A["C_Spell.GetSpellSubtext"] = function(id) local s = S(id) return s and s.rank and ("Rank " .. s.rank) or "" end
A["C_Spell.GetSpellLink"] = function(id) local s = S(id) return s and ("|cff71d5ff|Hspell:%d:0|h[%s]|h|r"):format(s.id, s.name) end
A["C_Spell.GetSpellDescription"] = function(id)
	local s = S(id)
	if not s then return nil end
	-- The shields say how much they absorb (the amount the sim world gives them).
	if s.name == "Ice Barrier" then return ("Instantly shields you with a barrier of ice, absorbing %d damage. Lasts 1 min. While the shield holds, spells will not be interrupted."):format(100 + P.level * 12) end
	if s.name == "Mana Shield" then return ("Absorbs %d damage, draining mana instead. Lasts 1 min."):format(100 + P.level * 12) end
	return s.desc or ""
end
A["C_Spell.GetSpellIDForSpellIdentifier"] = function(id) local s = S(id) return s and s.id end
A["C_Spell.GetOverrideSpell"] = function(id) local s = S(id) return s and s.id or reveal(id) end
A["C_Spell.IsSpellUsable"] = function(id)
	local s = S(id)
	if not s or not W.knows(s.id) then return false, false end
	if P.mana < W.spellCost(s) then return false, true end
	return true, false
end
A["C_Spell.GetSpellCooldown"] = function(id)
	local s = S(id)
	if not s then return nil end
	local left, start, dur = W.cdLeft(s.id)
	local onGCD = false
	if left <= 0 and (s.gcd or 0) > 0 and W.now < P.gcdEnd then start, dur, onGCD = P.gcdEnd - 1.5, 1.5, true end
	return { startTime = start or 0, duration = dur or 0, isEnabled = true, isActive = (dur or 0) > 0, modRate = 1, isOnGCD = onGCD }
end
A["C_Spell.GetSpellCooldownDuration"] = function(id)
	local s = S(id)
	if not s then return nil end
	local left, start, dur = W.cdLeft(s.id)
	if left <= 0 and (s.gcd or 0) > 0 and W.now < P.gcdEnd then start, dur = P.gcdEnd - 1.5, 1.5 end
	return W.duration(start or W.now, dur or 0, W.restricted("cooldown"))
end
A["C_Spell.GetSpellCharges"] = function() return nil end
A["C_Spell.IsSpellInRange"] = function(id, tok)
	local s = S(id)
	local u = U(tok or "target")
	if id == 6603 and u then return u.dist <= 5 end -- Auto Attack
	if not s or not u then return nil end
	if (s.range or 0) == 0 or (s.range or 0) >= 50000 then return nil end
	return W.inRange(s, u)
end
A["C_Spell.SpellHasRange"] = function(id) local s = S(id) return s ~= nil and (s.range or 0) > 0 and s.range < 50000 end
A["C_Spell.GetSpellPowerCost"] = function(id)
	local s = S(id)
	if not s then return nil end
	return { { type = 0, name = "MANA", cost = W.spellCost(s), minCost = W.spellCost(s), costPercent = s.costPct or 0, costPerSec = 0, requiredAuraID = 0, hasRequiredAura = false } }
end
A["C_Spell.IsCurrentSpell"] = function(id) local s = S(id) return s ~= nil and P.cast ~= nil and P.cast.s.name == s.name end
A["C_Spell.IsAutoRepeatSpell"] = function() return false end
A["C_Spell.IsSpellPassive"] = function() return false end
A["C_Spell.IsSpellHarmful"] = function(id) local s = S(id) return s ~= nil and not W.SELF_SPELLS[s.name] end
A["C_Spell.IsSpellHelpful"] = function(id) local s = S(id) return s ~= nil and W.SELF_SPELLS[s.name] ~= nil end
A["C_Spell.RequestLoadSpellData"] = function() end
A["C_Spell.IsSpellDataCached"] = function() return true end
A["C_Spell.GetSchoolString"] = function() return "Frost" end
A.IsPlayerSpell = function(id) return W.knows(tonumber(reveal(id))) end
A.IsSpellKnown = A.IsPlayerSpell
A.IsSpellKnownOrOverridesKnown = A.IsPlayerSpell
A.GetSpellBonusDamage = function() return P.level * 3 end
A.GetSpellCritChance = function() return 12 end

-- The spellbook: General, Arcane, Fire, Frost.
local function book()
	local lines = { { "General", {} }, { "Arcane", {} }, { "Fire", {} }, { "Frost", {} } }
	local idx = { [237] = 2, [8] = 3, [6] = 4 }
	for _, id in ipairs(W.knownList()) do
		local s = W.spells[id]
		local li = idx[s.line or 0] or 1
		table.insert(lines[li][2], id)
	end
	local flat, off = {}, 0
	for i, l in ipairs(lines) do
		l.offset = off
		for _, id in ipairs(l[2]) do flat[#flat + 1] = id end
		off = off + #l[2]
	end
	return lines, flat
end
A["C_SpellBook.GetNumSpellBookSkillLines"] = function() return 4 end
A["C_SpellBook.GetSpellBookSkillLineInfo"] = function(i)
	local lines = book()
	local l = lines[i]
	if not l then return nil end
	return { name = l[1], iconID = 135932, itemIndexOffset = l.offset, numSpellBookItems = #l[2], isGuild = false, shouldHide = false, specID = nil, offSpecID = nil }
end
A["C_SpellBook.GetSpellBookItemInfo"] = function(slot, bank)
	local _, flat = book()
	local id = flat[slot]
	if not id then return nil end
	local s = W.spells[id]
	return { actionID = id, spellID = id, itemType = Enum.SpellBookItemType.Spell, name = s.name, subName = s.rank and ("Rank " .. s.rank) or "", iconID = s.icon or 136243, isPassive = false, isOffSpec = false, skillLineIndex = 1 }
end
A["C_SpellBook.GetSpellBookItemName"] = function(slot) local i = A["C_SpellBook.GetSpellBookItemInfo"](slot) if i then return i.name, i.subName, i.spellID end end
A["C_SpellBook.GetSpellBookItemType"] = function(slot) local i = A["C_SpellBook.GetSpellBookItemInfo"](slot) if i then return i.itemType, i.actionID, i.spellID end end
A["C_SpellBook.GetSpellBookItemTexture"] = function(slot) local i = A["C_SpellBook.GetSpellBookItemInfo"](slot) return i and i.iconID end
A["C_SpellBook.IsSpellKnown"] = function(id) return W.knows(tonumber(reveal(id))) end
A["C_SpellBook.IsSpellInSpellBook"] = A["C_SpellBook.IsSpellKnown"]
A["C_SpellBook.FindSpellBookSlotForSpell"] = function(id)
	local _, flat = book()
	for i, x in ipairs(flat) do if x == id then return i, 0 end end
end
A["C_SpellBook.HasPetSpells"] = function() return nil end
A["C_SpellBook.GetNumSpellBookItems"] = function() local _, flat = book() return #flat end

-- Talents (C_Traits, as the Forever client exposes the classic trees).
A["C_SpecializationInfo.GetActiveSpecGroup"] = function() return 1 end
A["C_SpecializationInfo.GetCombatConfigIDForSpecGroup"] = function() return 77 end
A["C_ClassTalents.GetActiveConfigID"] = function() return 77 end
A["C_Traits.GetConfigInfo"] = function() return { ID = 77, type = 1, name = "Talents", treeIDs = { 900 } } end
local TREE_NAMES = { MAGE = { "Arcane", "Fire", "Frost" }, WARRIOR = { "Arms", "Fury", "Protection" }, PALADIN = { "Holy", "Protection", "Retribution" },
	HUNTER = { "Beast Mastery", "Marksmanship", "Survival" }, ROGUE = { "Assassination", "Combat", "Subtlety" }, PRIEST = { "Discipline", "Holy", "Shadow" },
	SHAMAN = { "Elemental", "Enhancement", "Restoration" }, WARLOCK = { "Affliction", "Demonology", "Destruction" }, DRUID = { "Balance", "Feral Combat", "Restoration" } }
A["C_Traits.GetGroupDisplayInfoByTreeID"] = function()
	local t = {}
	for i, n in ipairs(TREE_NAMES[P.class]) do t[i] = { groupID = i, orderIndex = i, displayName = n } end
	return t
end
A["C_Traits.GetGroupCurrencyInfo"] = function()
	local p = P.talents
	return { { traitNodeGroupID = 1, currencyInfos = { { spent = p[1] } } }, { traitNodeGroupID = 2, currencyInfos = { { spent = p[2] } } }, { traitNodeGroupID = 3, currencyInfos = { { spent = p[3] } } } }
end
-- The mage tree of the client (node -> talent's spell ID), there once a
-- scenario names its talents (player.talentRanks: spell ID -> ranks). Entry
-- and definition carry the node's number.
local TREE = { [105762] = 11426, [105763] = 11180, [105764] = 400647, [105765] = 11190, [105766] = 12472, [105767] = 1312002, [105768] = 11170, [105769] = 11958, [105770] = 16757, [105771] = 11185, [105772] = 11160, [105774] = 11071, [105775] = 11165, [105776] = 11175, [105777] = 11207, [105778] = 29438, [105779] = 11070, [105780] = 11189, [105781] = 11129, [105782] = 11124, [105783] = 11113, [105784] = 11115, [105785] = 29074, [105786] = 400624, [105787] = 11094, [105788] = 11095, [105789] = 11083, [105790] = 11366, [105791] = 11108, [105792] = 11103, [105793] = 11100, [105794] = 11119, [105795] = 11069, [105796] = 18459, [105797] = 11078, [105798] = 12042, [105799] = 15058, [105800] = 11232, [105801] = 12043, [105802] = 28574, [105803] = 18462, [105804] = 11255, [105805] = 11252, [105806] = 400574, [105807] = 11242, [105808] = 11247, [105809] = 400588, [105810] = 11213, [105811] = 29441, [105812] = 11210, [105813] = 11237, [105815] = 6057, [113627] = 1326079 }
W.TALENT_TREE = TREE
A["C_Traits.GetTreeNodes"] = function() local t = {} if P.talentRanks then for node in pairs(TREE) do t[#t + 1] = node end table.sort(t) end return t end
A["C_Traits.GetNodeInfo"] = function(_, node)
	if not (P.talentRanks and TREE[node]) then return nil end
	local n = P.talentRanks[TREE[node]] or 0
	return { ID = node, activeRank = n, currentRank = n, activeEntry = n > 0 and { entryID = node, rank = n } or nil, entryIDs = { node } }
end
A["C_Traits.GetEntryInfo"] = function(_, entry) return TREE[entry] and { definitionID = entry } end
A["C_Traits.GetDefinitionInfo"] = function(def) return TREE[def] and { spellID = TREE[def] } end
A["C_Traits.GetTreeCurrencyInfo"] = function() local p = P.talents return { { quantity = math.max(0, P.level - 9 - p[1] - p[2] - p[3]), spent = p[1] + p[2] + p[3], maxQuantity = 51 } } end
A.GetUnspentTalentPoints = function() local p = P.talents return math.max(0, P.level - 9 - p[1] - p[2] - p[3]) end

-- Action bars: slot -> spell; keys 1 .. =.
W.actions = {}
A.GetActionInfo = function(slot)
	local a = W.actions[reveal(slot)]
	if not a then return nil end
	if a.kind == "spell" then return "spell", a.id, "spell" end
	if a.kind == "item" then return "item", a.id end
	if a.kind == "macro" and a.macro then
		-- Named by the spell or item it shows now, not by its number.
		local kind, id = W.macroShows(a.macro)
		if kind then return "macro", id, kind end
		return "macro", W.macroIndex(a.macro), ""
	end
	if a.kind == "macro" then return "macro", a.id end
end
A.HasAction = function(slot) return W.actions[reveal(slot)] ~= nil end
A.GetActionTexture = function(slot) local a = W.actions[slot] if a and a.macro then return W.macroIcon(a.macro) end if a and a.kind == "spell" then local s = W.spells[a.id] return s and s.icon end if a and a.kind == "item" then local it = W.item(a.id) return it and it.icon end end
A.GetActionCooldown = function(slot) local a = W.actions[slot]
	if a and a.macro then
		local kind, id = W.macroShows(a.macro)
		if kind == "item" then local st, d = W.itemCooldown(id) return st, d, 1, 1 end
		if kind == "spell" then local _, st, d = W.cdLeft(id) return st or 0, d or 0, 1, 1 end
	end
	if a and a.kind == "spell" then local _, st, d = W.cdLeft(a.id) return st or 0, d or 0, 1, 1 end return 0, 0, 1, 1 end
A.IsUsableAction = function(slot) local a = W.actions[slot] if not a then return false, false end if a.kind == "spell" then return A["C_Spell.IsSpellUsable"](a.id) end return true, false end
A.IsActionInRange = function(slot, tok) local a = W.actions[slot] if a and a.kind == "spell" then return A["C_Spell.IsSpellInRange"](a.id, tok or "target") end end
A.GetActionText = function(slot) local a = W.actions[reveal(slot)] return a and a.macro and a.macro.name or nil end
A["C_ActionBar.GetActionText"] = A.GetActionText
A.GetActionCount = function(slot) local a = W.actions[slot] if a and a.kind == "item" then return W.itemCount(a.id) end return 0 end
A.IsCurrentAction = function(slot) local a = W.actions[slot] return a ~= nil and a.kind == "spell" and P.cast ~= nil and P.cast.id == a.id end
local BINDINGS = { ACTIONBUTTON1 = "1", ACTIONBUTTON2 = "2", ACTIONBUTTON3 = "3", ACTIONBUTTON4 = "4", ACTIONBUTTON5 = "5", ACTIONBUTTON6 = "6",
	ACTIONBUTTON7 = "7", ACTIONBUTTON8 = "8", ACTIONBUTTON9 = "9", ACTIONBUTTON10 = "0", ACTIONBUTTON11 = "-", ACTIONBUTTON12 = "=",
	MULTIACTIONBAR1BUTTON1 = "SHIFT-1", MULTIACTIONBAR1BUTTON2 = "SHIFT-2", MULTIACTIONBAR1BUTTON3 = "SHIFT-3", INTERACTTARGET = "F",
	TARGETNEARESTENEMY = "TAB" }
-- A command has one key (a string) or several in order (a list): the first
-- is the one its button shows. A key belongs to one command only.
W.bindings = BINDINGS
W.bindSaved = true -- false: changed since the last SaveBindings
local function keysOf(cmd) local v = BINDINGS[cmd] if rawtype(v) == "table" then return v end return { v } end
A.GetBindingKey = function(cmd) return unpack(keysOf(reveal(cmd))) end
A.GetBindingAction = function(key)
	for c in pairs(BINDINGS) do for _, k in ipairs(keysOf(c)) do if k == key then return c end end end
	return ""
end
A.GetBindingText = function(k) return k end
A.SetBinding = function(key, cmd)
	if P.combat or P.lockdown then
		UI.Violation("protected", "SetBinding in combat (blocked)")
		W.fire("ADDON_ACTION_BLOCKED", "ClassEverything", "SetBinding()")
		return false
	end
	if W.refuseKeys and W.refuseKeys[key] and cmd then return false end
	for c in pairs(BINDINGS) do
		local left = {}
		for _, k in ipairs(keysOf(c)) do if k ~= key then left[#left + 1] = k end end
		if #left < #keysOf(c) then BINDINGS[c] = #left > 1 and left or left[1] end
	end
	if cmd then
		local l = {}
		for _, k in ipairs(keysOf(cmd)) do l[#l + 1] = k end
		l[#l + 1] = key
		BINDINGS[cmd] = #l > 1 and l or l[1]
	end
	W.bindSaved = false
	W.fire("UPDATE_BINDINGS")
	return true
end
-- Readable names, as the game's own GetBindingName gives them.
local BAR_NAMES = { MULTIACTIONBAR1BUTTON = "Action Bar 2 Button ", MULTIACTIONBAR2BUTTON = "Action Bar 3 Button ", MULTIACTIONBAR3BUTTON = "Action Bar 4 Button ",
	MULTIACTIONBAR4BUTTON = "Action Bar 5 Button ", ACTIONBUTTON = "Action Button ", ACTIONPAGE = "Action Page ", BONUSACTIONBUTTON = "Pet Action Button " }
A.GetBindingName = function(cmd)
	local stem, n = tostring(cmd):match("^(.-)(%d+)$")
	if stem and BAR_NAMES[stem] then return BAR_NAMES[stem] .. n end
	return ({ MASTERVOLUMEUP = "Master Volume Up", MASTERVOLUMEDOWN = "Master Volume Down" })[cmd] or cmd
end
A.SetBindingClick = function(key, button) BINDINGS["CLICK " .. tostring(button) .. ":LeftButton"] = key; W.fire("UPDATE_BINDINGS") return true end
A.SaveBindings = function(set)
	if set ~= 1 and set ~= 2 then error("Usage: SaveBindings(1 or 2)") end
	W.bindSaved, W.savedSet = true, set
end
-- Override bindings: key -> button name, per owner; they win over BINDINGS.
W.overrides = {}
A.SetOverrideBindingClick = function(owner, prio, key, button, mouse)
	if P.combat then UI.Violation("protected", "SetOverrideBindingClick in combat (blocked)") return end
	W.overrides[key] = { owner = owner, button = button, mouse = mouse or "LeftButton" }
	W.fire("UPDATE_BINDINGS")
end
A.ClearOverrideBindings = function(owner)
	if P.combat then UI.Violation("protected", "ClearOverrideBindings in combat (blocked)") return end
	for k, o in pairs(W.overrides) do if o.owner == owner then W.overrides[k] = nil end end
	W.fire("UPDATE_BINDINGS")
end
A.GetActionBarPage = function() return W.page or 1 end
A["C_ActionBar.GetActionBarPage"] = A.GetActionBarPage
A.GetCurrentBindingSet = function() return W.bindSet or 1 end

-- Macros: up to 120 of the account (1-120), then 30 of the character
-- (121-150), each list in order of name. A button keeps hold of its macro
-- whatever number it has.
W.macros = { shared = {}, mine = {} }
local function macroAt(x)
	x = reveal(x)
	if rawtype(x) == "number" then
		if x > 120 then return W.macros.mine[x - 120] end
		return W.macros.shared[x]
	end
	for _, l in ipairs({ W.macros.mine, W.macros.shared }) do
		for _, m in ipairs(l) do if rawtype(x) == "string" and m.name:lower() == x:lower() then return m end end
	end
end
function W.macroIndex(m)
	for i, x in ipairs(W.macros.shared) do if x == m then return i end end
	for i, x in ipairs(W.macros.mine) do if x == m then return 120 + i end end
	return 0
end
function W.macroIcon(m)
	if m.icon and m.icon ~= 134400 then return m.icon end
	local kind, id = W.macroShows(m)
	if kind == "spell" then return W.spells[id].icon elseif kind == "item" then return W.item(id).icon end
	return 134400
end
local function macrosChanged(m)
	W.fire("UPDATE_MACROS")
	for slot, a in pairs(W.actions) do if a.macro == m then W.fire("ACTIONBAR_SLOT_CHANGED", slot) end end
end
local function macroBlocked(what)
	if not P.lockdown and not P.combat then return false end
	UI.Violation("protected", what .. " in combat (blocked)")
	W.fire("ADDON_ACTION_BLOCKED", "ClassEverything", what .. "()")
	return true
end
A.GetNumMacros = function() return #W.macros.shared, #W.macros.mine end
A.GetMacroInfo = function(x) local m = macroAt(x) if m then return m.name, W.macroIcon(m), m.body end end
A.GetMacroBody = function(x) local m = macroAt(x) return m and m.body end
A.GetMacroIndexByName = function(x) local m = macroAt(x) return m and W.macroIndex(m) or 0 end
A.GetMacroSpell = function(x) local m = macroAt(x) if m then local kind, id = W.macroShows(m) if kind == "spell" then return id end end end
A.CreateMacro = function(name, icon, body, mine)
	if macroBlocked("CreateMacro") then return end
	local l = mine and W.macros.mine or W.macros.shared
	if #l >= (mine and 30 or 120) then error("CreateMacro() failed: no more macros can be made") end
	local m = { name = name, icon = icon, body = tostring(body or ""):sub(1, 255) }
	l[#l + 1] = m
	table.sort(l, function(a, b) return a.name:lower() < b.name:lower() end)
	macrosChanged(m)
	return W.macroIndex(m)
end
A.EditMacro = function(x, name, icon, body)
	if macroBlocked("EditMacro") then return end
	local m = macroAt(x)
	if not m then error("EditMacro() invalid macro slot") end
	m.name, m.icon, m.body = name or m.name, icon or m.icon, body and tostring(body):sub(1, 255) or m.body
	macrosChanged(m)
	return W.macroIndex(m)
end
A.DeleteMacro = function(x)
	if macroBlocked("DeleteMacro") then return end
	local m = macroAt(x)
	for _, l in ipairs({ W.macros.mine, W.macros.shared }) do
		for i = #l, 1, -1 do if l[i] == m then table.remove(l, i) end end
	end
	W.fire("UPDATE_MACROS")
	for slot, a in pairs(W.actions) do if a.macro == m then W.actions[slot] = nil W.fire("ACTIONBAR_SLOT_CHANGED", slot) end end
end
A.PickupMacro = function(x)
	if macroBlocked("PickupMacro") then return end
	local m = macroAt(x)
	if m then W.cursor = { kind = "macro", id = W.macroIndex(m), macro = m } W.fire("CURSOR_CHANGED", false) end
end

-- Cursor and placing actions (protected in combat).
W.cursor = nil
A.GetCursorInfo = function() local c = W.cursor if c then return c.kind, c.id, nil, c.id end end
A.ClearCursor = function() W.cursor = nil; W.fire("CURSOR_CHANGED", false) end
A.CursorHasItem = function() return W.cursor ~= nil and W.cursor.kind == "item" end
A.PickupSpell = function(id) local s = S(id) if s then W.cursor = { kind = "spell", id = s.id }; W.fire("CURSOR_CHANGED", false) end end
A.PickupItem = function(id) W.cursor = { kind = "item", id = W.linkID(id) or tonumber(id) }; W.fire("CURSOR_CHANGED", false) end
A.PlaceAction = function(slot)
	if P.combat then UI.Violation("protected", "PlaceAction in combat (blocked: protected while in combat)") W.fire("ADDON_ACTION_BLOCKED", "ClassEverything", "PlaceAction()") return end
	local c = W.cursor
	if c then
		local old = W.actions[slot]
		W.actions[slot] = { kind = c.kind, id = c.id, macro = c.macro }
		W.cursor = old and { kind = old.kind, id = old.id, macro = old.macro } or nil
		W.fire("ACTIONBAR_SLOT_CHANGED", slot)
	end
end
A.PickupAction = function(slot)
	if P.combat then UI.Violation("protected", "PickupAction in combat (blocked)") return end
	local a = W.actions[slot]
	W.actions[slot] = nil
	W.cursor = a and { kind = a.kind, id = a.id, macro = a.macro } or nil
	W.fire("ACTIONBAR_SLOT_CHANGED", slot)
end

---------------------------------------------------------------------------
-- Auras
---------------------------------------------------------------------------
local function auraData(a, u)
	return {
		applications = (a.stacks or 1) > 1 and a.stacks or 0, auraInstanceID = a.id, canApplyAura = true, charges = 0, dispelName = a.dispelName,
		duration = a.duration, expirationTime = a.duration > 0 and (a.start + a.duration) or 0, icon = a.icon, isBossAura = false,
		isFromPlayerOrPlayerPet = a.mine, isHarmful = a.harmful, isHelpful = not a.harmful, isNameplateOnly = false, isRaid = false,
		isStealable = false, maxCharges = 0, name = a.name, nameplateShowAll = false, nameplateShowPersonal = a.mine,
		-- (The shields' amounts: not in Mana Shield's, whose spell lacks the flag.)
		points = a.absorb and a.name ~= "Mana Shield" and { W.restricted("aura") and Secret(a.absorb) or a.absorb } or {},
		sourceUnit = a.mine and "player" or nil, spellId = a.spellId, timeMod = 1,
	}
end
local function filterOK(a, filter)
	filter = filter or "HELPFUL"
	if filter:find("HARMFUL") then if not a.harmful then return false end elseif not filter:find("HELPFUL") then return true elseif a.harmful then return false end
	if filter:find("PLAYER") and not a.mine then return false end
	return true
end
A["C_UnitAuras.GetPlayerAuraBySpellID"] = function(id) for _, a in ipairs(P.auras) do if a.spellId == reveal(id) then return auraData(a, P) end end end
A["C_UnitAuras.GetAuraDataBySpellName"] = function(t, name, filter)
	local u = U(t)
	if not u then return nil end
	for _, a in ipairs(u.auras) do if a.name == reveal(name) and filterOK(a, filter) then return auraData(a, u) end end
end
A["C_UnitAuras.GetAuraDataByIndex"] = function(t, i, filter)
	local u = U(t)
	if not u then return nil end
	local n = 0
	for _, a in ipairs(u.auras) do
		if filterOK(a, filter) then n = n + 1 if n == i then return auraData(a, u) end end
	end
end
A["C_UnitAuras.GetBuffDataByIndex"] = function(t, i, f) return A["C_UnitAuras.GetAuraDataByIndex"](t, i, "HELPFUL" .. (f and ("|" .. f) or "")) end
A["C_UnitAuras.GetDebuffDataByIndex"] = function(t, i, f) return A["C_UnitAuras.GetAuraDataByIndex"](t, i, "HARMFUL" .. (f and ("|" .. f) or "")) end
A["C_UnitAuras.GetAuraDataByAuraInstanceID"] = function(t, id)
	local u = U(t)
	if not u then return nil end
	for _, a in ipairs(u.auras) do if a.id == reveal(id) then return auraData(a, u) end end
end
A["C_UnitAuras.GetAuraDuration"] = function(t, id)
	local u = U(t)
	if not u then return nil end
	for _, a in ipairs(u.auras) do if a.id == reveal(id) then return W.duration(a.start, a.duration, W.restricted("aura")) end end
end
A["C_UnitAuras.GetUnitAuraBySpellID"] = function(t, id)
	local u = U(t)
	if not u then return nil end
	for _, a in ipairs(u.auras) do if a.spellId == reveal(id) then return auraData(a, u) end end
end
A["C_UnitAuras.GetUnitAuraInstanceIDs"] = function(t, filter)
	local u = U(t)
	local out = {}
	for _, a in ipairs(u and u.auras or {}) do if filterOK(a, filter) then out[#out + 1] = a.id end end
	return out
end
A["C_UnitAuras.IsAuraFilteredOutByInstanceID"] = function(t, id, filter)
	local u = U(t)
	for _, a in ipairs(u and u.auras or {}) do if a.id == id then return not filterOK(a, filter) end end
	return true
end
A["C_UnitAuras.WantsAlteredForm"] = function() return false end
A.UnitAura = nil -- not in this client

---------------------------------------------------------------------------
-- Items and bags
---------------------------------------------------------------------------
local INVTYPE = { [0] = "", "INVTYPE_HEAD", "INVTYPE_NECK", "INVTYPE_SHOULDER", "INVTYPE_BODY", "INVTYPE_CHEST", "INVTYPE_WAIST", "INVTYPE_LEGS",
	"INVTYPE_FEET", "INVTYPE_WRIST", "INVTYPE_HAND", "INVTYPE_FINGER", "INVTYPE_TRINKET", "INVTYPE_WEAPON", "INVTYPE_SHIELD", "INVTYPE_RANGED",
	"INVTYPE_CLOAK", "INVTYPE_2HWEAPON", "INVTYPE_BAG", "INVTYPE_TABARD", "INVTYPE_ROBE", "INVTYPE_WEAPONMAINHAND", "INVTYPE_WEAPONOFFHAND",
	"INVTYPE_HOLDABLE", "INVTYPE_AMMO", "INVTYPE_THROWN", "INVTYPE_RANGEDRIGHT" }
local CLASSNAME = { [0] = "Consumable", "Container", "Weapon", "Gem", "Armor", "Reagent", "Projectile", "Trade Goods", nil, "Recipe", nil, "Quiver", "Quest", "Key", nil, "Miscellaneous" }
local function itemOf(x)
	x = reveal(x)
	if rawtype(x) == "number" then return W.item(x) end
	local id = W.linkID(x)
	if id then return W.item(id) end
	for iid, it in pairs(W.items) do if it.name == x then return W.item(iid) end end
end
A.GetItemInfo = function(x)
	local it = itemOf(x)
	if not it then return nil end
	return it.name, it.link, it.q, it.ilvl, it.req, CLASSNAME[it.class] or "Miscellaneous", "", it.stack, INVTYPE[it.inv] or "", it.icon, it.sell, it.class, it.sub, it.bind or (it.inv > 0 and 2 or 0), 0, nil, false
end
A["C_Item.GetItemInfo"] = A.GetItemInfo
A["C_Item.GetItemInfoInstant"] = function(x) local it = itemOf(x) if it then return it.id, CLASSNAME[it.class], "", INVTYPE[it.inv] or "", it.icon, it.class, it.sub end end
A.GetItemInfoInstant = A["C_Item.GetItemInfoInstant"]
A["C_Item.GetItemNameByID"] = function(id) local it = itemOf(id) return it and it.name end
A["C_Item.GetItemIconByID"] = function(id) local it = itemOf(id) return it and it.icon end
A["C_Item.GetItemQualityByID"] = function(id) local it = itemOf(id) return it and it.q end
A["C_Item.GetItemMaxStackSizeByID"] = function(id) local it = itemOf(id) return it and it.stack end
A["C_Item.GetItemLink"] = function(loc) return nil end
A["C_Item.GetItemCount"] = function(id) local it = itemOf(id) return it and W.itemCount(it.id) or 0 end
A.GetItemCount = A["C_Item.GetItemCount"]
A["C_Item.GetItemCooldown"] = function(id) local it = itemOf(id) local st, d = W.itemCooldown(it and it.id) return st, d, true end
local ITEM_RANGE = { [8149] = 5, [15826] = 5, [16308] = 5, [17117] = 5, [22259] = 5, [22432] = 5, [9606] = 10, [9618] = 10, [9619] = 10, [9620] = 10,
	[9621] = 10, [10699] = 10, [17626] = 10, [17689] = 10, [4559] = 15, [13289] = 25, [18904] = 35, [4945] = 40, [8348] = 40, [221316] = 45 }
A["C_Item.IsItemInRange"] = function(id, t)
	local u = U(t or "target")
	if not u or rangeBlocked("C_Item.IsItemInRange", t or "target") then return nil end
	return u.dist <= (ITEM_RANGE[id] or 30)
end
A["C_Item.DoesItemExistByID"] = function(id) return itemOf(id) ~= nil end
A["C_Item.IsItemDataCachedByID"] = function() return true end
A["C_Item.RequestLoadItemDataByID"] = function() end
A["C_Item.GetItemSpell"] = function() return nil end
A["C_Item.IsEquippableItem"] = function(x) local it = itemOf(x) return it ~= nil and it.inv > 0 end
A["C_Item.GetDetailedItemLevelInfo"] = function(x) local it = itemOf(x) return it and it.ilvl end
A["C_Item.GetItemClassInfo"] = function(c) return CLASSNAME[c] end
A.GetDetailedItemLevelInfo = A["C_Item.GetDetailedItemLevelInfo"]

A["C_Container.GetContainerNumSlots"] = function(b) return P.bagSize[b] or 0 end
A["C_Container.GetContainerNumFreeSlots"] = function(b)
	local n = 0
	for s = 1, P.bagSize[b] or 0 do if not P.bags[b][s] then n = n + 1 end end
	return n, P.bagFamily and P.bagFamily[b] or 0
end
A["C_Container.GetContainerItemInfo"] = function(b, s)
	local x = P.bags[b] and P.bags[b][s]
	if not x then return nil end
	local it = W.item(x.id)
	return { iconFileID = it.icon, stackCount = x.count, isLocked = false, quality = it.q, isReadable = false, hasLoot = false, hyperlink = it.link,
		isFiltered = false, hasNoValue = it.sell == 0, itemID = it.id, isBound = it.class == 12, itemName = it.name }
end
A["C_Container.GetContainerItemLink"] = function(b, s) local it = W.bagItem(b, s) return it and it.link end
A["C_Container.GetContainerItemID"] = function(b, s) local it = W.bagItem(b, s) return it and it.id end
A["C_Container.GetBagName"] = function(b) return b == 0 and "Backpack" or "Bag" end
A["C_Container.UseContainerItem"] = function(b, s)
	local x = P.bags[b] and P.bags[b][s]
	if not x then return end
	if W.merchant then
		local it = W.item(x.id)
		if it.sell > 0 then
			W.addMoney(it.sell * x.count)
			W.ledgerSale = (W.ledgerSale or 0) + it.sell * x.count
			P.bags[b][s] = nil
			W.fire("BAG_UPDATE", b); W.fire("BAG_UPDATE_DELAYED")
		end
		return
	end
	if P.combat then UI.Violation("protected", "C_Container.UseContainerItem in combat (blocked)") return end
	W.useItem(x.id)
end
A["C_Container.PickupContainerItem"] = function(b, s) local x = P.bags[b] and P.bags[b][s] if x then W.cursor = { kind = "item", id = x.id, bag = b, slot = s }; W.fire("CURSOR_CHANGED", false) end end
A["C_Container.SortBags"] = function() end
A["C_Container.GetSortBagsRightToLeft"] = function() return false end
A["C_Container.GetItemCooldown"] = function(id) local it = itemOf(id) local st, d = W.itemCooldown(it and it.id) return st, d, 1 end
A["C_Container.GetContainerItemCooldown"] = function() return 0, 0, 1 end
A.DeleteCursorItem = function()
	if not W.hardware then
		UI.Violation("protected", "DeleteCursorItem without a click (blocked: needs a hardware event)")
		W.fire("ADDON_ACTION_FORBIDDEN", "ClassEverything", "DeleteCursorItem()")
		return
	end
	local c = W.cursor
	if c and c.bag then
		local x = P.bags[c.bag][c.slot]
		local it = x and W.item(x.id)
		P.bags[c.bag][c.slot] = nil
		W.cursor = nil
		if it then UI.chatAdd("Destroyed " .. it.link, 1, 1, 0) end
		W.fire("BAG_UPDATE", c.bag); W.fire("BAG_UPDATE_DELAYED")
	end
end

-- Equipment.
W.equipped = { [16] = 2504, [18] = 5069 }
A.GetInventorySlotInfo = function(name)
	local map = { HeadSlot = 1, NeckSlot = 2, ShoulderSlot = 3, ChestSlot = 5, WaistSlot = 6, LegsSlot = 7, FeetSlot = 8, WristSlot = 9, HandsSlot = 10,
		Finger0Slot = 11, Finger1Slot = 12, Trinket0Slot = 13, Trinket1Slot = 14, BackSlot = 15, MainHandSlot = 16, SecondaryHandSlot = 17, RangedSlot = 18 }
	return map[name] or 0, 136516
end
A.GetInventoryItemID = function(t, slot) if slot == 18 and not P.wand then return nil end return W.equipped[slot] end
A.GetInventoryItemLink = function(t, slot) local id = A.GetInventoryItemID(t, slot) local it = id and W.item(id) return it and it.link end
A.GetInventoryItemTexture = function(t, slot) local id = A.GetInventoryItemID(t, slot) local it = id and W.item(id) return it and it.icon end
A.GetInventoryItemDurability = function(slot) if slot == 16 or slot == 5 or slot == 7 then return math.floor(P.durability * 65), 65 end return nil end
A.GetInventoryItemQuality = function() return 2 end
A.GetAverageItemLevel = function() return P.level, P.level end

-- Money.
A.GetMoney = function() return P.money end
A.GetCoinText = function(c) return W.coinText(c) end
A.GetCoinTextureString = function(c)
	local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
	local t = {}
	if g > 0 then t[#t + 1] = g .. "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t" end
	if s > 0 then t[#t + 1] = s .. "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t" end
	if cp > 0 or #t == 0 then t[#t + 1] = cp .. "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t" end
	return table.concat(t, " ")
end

---------------------------------------------------------------------------
-- Loot
---------------------------------------------------------------------------
A.GetNumLootItems = function() return W.loot and #W.loot.slots or 0 end
A.GetLootSlotType = function(i) local s = W.lootSlotInfo(i) if not s or s.taken then return 0 end return s.money and 2 or 1 end
A.GetLootSlotInfo = function(i)
	local s = W.lootSlotInfo(i)
	if not s or s.taken then return nil end
	if s.money then return "Interface\\Icons\\INV_Misc_Coin_01", W.coinText(s.money):gsub(", ", "\n"), 0, nil, 0, false, false, nil, true end
	local it = W.item(s.id)
	return it.icon, it.name, s.count, nil, it.q, false, it.class == 12, nil, true
end
A.GetLootSlotLink = function(i) local s = W.lootSlotInfo(i) if s and s.id and not s.taken then return W.item(s.id).link end end
A.GetLootSourceInfo = function(i) local s = W.lootSlotInfo(i) if s and not s.taken then return W.loot.unit.guid, s.money or s.count end end
A.LootSlot = function(i) if W.lootAsked then table.insert(W.lootAsked, i) else W.lootSlot(i) end end
A.LootSlotHasItem = function(i) local s = W.lootSlotInfo(i) return s ~= nil and s.id ~= nil and not s.taken end
A.CloseLoot = function() W.closeLoot() end
A.CanLootUnit = function(guid) local u = W.units[reveal(guid)] if not u then return false, false end return u.lootable, u.lootable end
A.ConfirmLootSlot = function(i) W.lootSlot(i) end
A.GetLootMethod = function() return "freeforall", nil, nil end
A["C_Loot.IsLegacyLootModeEnabled"] = function() return false end
A.RollOnLoot = function(id, kind) W.fire("CONFIRM_LOOT_ROLL", id, kind) end
A.ConfirmLootRoll = function() end
A.GetLootRollItemInfo = function(id) local r = W.rolls and W.rolls[id] if r then local it = W.item(r.id) return it.icon, it.name, 1, it.q, false, true, true, false end end
A.GetLootRollItemLink = function(id) local r = W.rolls and W.rolls[id] if r then return W.item(r.id).link end end
A["C_LootHistory.GetNumItems"] = function() return 0 end

---------------------------------------------------------------------------
-- Merchant
---------------------------------------------------------------------------
A.GetMerchantNumItems = function() return W.merchant and #W.merchant.items or 0 end
A.GetMerchantItemID = function(i) local m = W.merchant return m and m.items[i] and m.items[i].id end
A.GetMerchantItemLink = function(i) local id = A.GetMerchantItemID(i) return id and W.item(id).link end
A.GetMerchantItemMaxStack = function(i) local id = A.GetMerchantItemID(i) return id and W.item(id).stack or 1 end
A.GetMerchantItemInfo = function(i)
	local m = W.merchant
	local e = m and m.items[i]
	if not e then return nil end
	local it = W.item(e.id)
	return it.name, it.icon, e.price or it.buy, 1, e.stock or -1, true, true, 0
end
A["C_MerchantFrame.GetItemInfo"] = function(i)
	local name, tex, price, qty, avail = A.GetMerchantItemInfo(i)
	if not name then return nil end
	return { name = name, texture = tex, price = price, stackCount = qty, numAvailable = avail, isPurchasable = true, isUsable = true, hasExtendedCost = false, currencyID = nil, spellID = nil, isQuestStartItem = false }
end
A.BuyMerchantItem = function(i, qty)
	local m = W.merchant
	local e = m and m.items[i]
	if not e then return end
	qty = qty or 1
	local it = W.item(e.id)
	local price = (e.price or it.buy) * qty
	if P.money < price then W.fire("UI_ERROR_MESSAGE", 0, ERR_NOT_ENOUGH_MONEY) if UIErrorsFrame then UIErrorsFrame:AddMessage(ERR_NOT_ENOUGH_MONEY) end return end
	if W.addItem(e.id, qty, false, true) then W.addMoney(-price) end
end
A["C_MerchantFrame.GetNumJunkItems"] = function()
	local n = 0
	for b = 0, 4 do for s = 1, P.bagSize[b] do local x = P.bags[b][s] if x and W.item(x.id).q == 0 then n = n + 1 end end end
	return n
end
A["C_MerchantFrame.SellAllJunkItems"] = function()
	local total = 0
	for b = 0, 4 do for s = 1, P.bagSize[b] do
		local x = P.bags[b][s]
		if x and W.item(x.id).q == 0 then total = total + W.item(x.id).sell * x.count; P.bags[b][s] = nil end
	end end
	if total > 0 then W.addMoney(total) W.fire("BAG_UPDATE", 0) W.fire("BAG_UPDATE_DELAYED") end
end
A["C_MerchantFrame.IsSellAllJunkEnabled"] = function() return true end
A.CanMerchantRepair = function() return W.merchant ~= nil and W.merchant.repair or false end
A.GetRepairAllCost = function() local c = math.floor((1 - P.durability) * 20000) return c, c > 0 end
A.RepairAllItems = function() local c = A.GetRepairAllCost() if P.money >= c then W.addMoney(-c); P.durability = 1; W.fire("UPDATE_INVENTORY_DURABILITY") end end
A.CloseMerchant = function() W.closeMerchant() end
A.MerchantFrame_Update = nil

---------------------------------------------------------------------------
-- Quests and gossip
---------------------------------------------------------------------------
local function npcQuests(kind)
	local npc = W.npc
	local out = {}
	if not npc then return out end
	for _, qid in ipairs(npc.quests or {}) do
		local q = W.questDB[qid]
		local have = P.quests[qid]
		if kind == "available" and not have and not P.completed[qid] and (q.minLevel or 1) <= P.level then out[#out + 1] = q end
		if kind == "active" and have then out[#out + 1] = q end
	end
	return out
end
W.npcQuests = npcQuests
local function trivial(q) return q.level <= W.greyLevel(P.level) end
W.questTrivial = trivial
A["C_GossipInfo.GetAvailableQuests"] = function()
	local out = {}
	for _, q in ipairs(npcQuests("available")) do
		out[#out + 1] = { title = q.title, questLevel = q.level, isTrivial = trivial(q), frequency = 0, repeatable = false, isComplete = false, isLegendary = false, isIgnored = false, questID = q.id, isImportant = false, isMeta = false }
	end
	return out
end
A["C_GossipInfo.GetActiveQuests"] = function()
	local out = {}
	for _, q in ipairs(npcQuests("active")) do
		out[#out + 1] = { title = q.title, questLevel = q.level, isTrivial = trivial(q), frequency = 0, repeatable = false, isComplete = P.quests[q.id].complete or false, isLegendary = false, isIgnored = false, questID = q.id }
	end
	return out
end
A["C_GossipInfo.GetNumAvailableQuests"] = function() return #npcQuests("available") end
A["C_GossipInfo.GetNumActiveQuests"] = function() return #npcQuests("active") end
A["C_GossipInfo.GetOptions"] = function() local npc = W.npc return npc and npc.options or {} end
A["C_GossipInfo.GetText"] = function() local npc = W.npc return npc and npc.text or "" end
A["C_GossipInfo.SelectAvailableQuest"] = function(qid) W.showQuestDetail(qid) end
A["C_GossipInfo.SelectActiveQuest"] = function(qid) W.showQuestProgress(qid) end
A["C_GossipInfo.SelectOption"] = function(id) W.gossipOption(id) end
A["C_GossipInfo.CloseGossip"] = function() W.closeNPC() end
A.GetNumAvailableQuests = function() return #npcQuests("available") end
A.GetNumActiveQuests = function() return #npcQuests("active") end
A.GetAvailableTitle = function(i) local q = npcQuests("available")[i] return q and q.title end
A.GetAvailableLevel = function(i) local q = npcQuests("available")[i] return q and q.level end
A.GetAvailableQuestInfo = function(i) local q = npcQuests("available")[i] if q then return trivial(q), 0, false, false, q.id end end
A.GetActiveTitle = function(i) local q = npcQuests("active")[i] if q then return q.title, P.quests[q.id].complete or false end end
A.GetActiveLevel = function(i) local q = npcQuests("active")[i] return q and q.level end
A.GetActiveQuestID = function(i) local q = npcQuests("active")[i] return q and q.id end
A.SelectAvailableQuest = function(i) local q = npcQuests("available")[i] if q then W.showQuestDetail(q.id) end end
A.SelectActiveQuest = function(i) local q = npcQuests("active")[i] if q then W.showQuestProgress(q.id) end end
A.GetQuestID = function() return W.questShown and W.questShown.id or 0 end
A.GetTitleText = function() return W.questShown and W.questShown.title or "" end
A.GetQuestText = function() return W.questShown and W.questShown.text or "" end
A.GetObjectiveText = function() return W.questShown and W.questShown.objective or "" end
A.GetProgressText = function() return "Have you done what I asked?" end
A.GetRewardText = function() return "Well done, " .. P.name .. "." end
A.GetQuestLevel = nil
A.AcceptQuest = function() W.acceptQuest() end
A.DeclineQuest = function() W.closeQuest() end
A.CompleteQuest = function() W.questComplete() end
A.IsQuestCompletable = function() local q = W.questShown return q ~= nil and P.quests[q.id] ~= nil and P.quests[q.id].complete == true end
A.GetNumQuestChoices = function() local q = W.questShown return q and #(q.choices or {}) or 0 end
A.GetNumQuestRewards = function() local q = W.questShown return q and #(q.rewards or {}) or 0 end
A.GetQuestItemLink = function(kind, i) local q = W.questShown local list = q and (kind == "choice" and q.choices or q.rewards) local id = list and list[i] return id and W.item(id).link end
A.GetQuestItemInfo = function(kind, i) local q = W.questShown local list = q and (kind == "choice" and q.choices or q.rewards) local id = list and list[i] local it = id and W.item(id) if it then return it.name, it.icon, 1, it.q, true, it.id end end
A.GetQuestReward = function(choice) W.turnInQuest(choice) end
A.GetRewardMoney = function() local q = W.questShown return q and q.money or 0 end
A.GetRewardXP = function() local q = W.questShown return q and q.xp or 0 end
A.GetQuestLogRewardXP = function(qid) local q = W.questDB[qid or (W.questShown and W.questShown.id)] return q and q.xp or 0 end
A.QuestGetAutoAccept = function() return false end
A.GetQuestGreenRange = function() return math.max(0, P.level - W.greyLevel(P.level) - 1) end
A.GetQuestDifficultyColor = function(level)
	local d = level - P.level
	if d >= 5 then return { r = 1, g = 0.1, b = 0.1, font = "QuestDifficulty_Impossible" } end
	if d >= 3 then return { r = 1, g = 0.5, b = 0.25, font = "QuestDifficulty_VeryDifficult" } end
	if d >= -2 then return { r = 1, g = 1, b = 0, font = "QuestDifficulty_Difficult" } end
	if level > W.greyLevel(P.level) then return { r = 0.25, g = 0.75, b = 0.25, font = "QuestDifficulty_Standard" } end
	return { r = 0.5, g = 0.5, b = 0.5, font = "QuestDifficulty_Trivial" }
end
A.GetCreatureDifficultyColor = A.GetQuestDifficultyColor
local function logList()
	local out = {}
	for qid, st in pairs(P.quests) do out[#out + 1] = { q = W.questDB[qid], st = st } end
	table.sort(out, function(a, b) return a.q.id < b.q.id end)
	return out
end
A["C_QuestLog.GetNumQuestLogEntries"] = function() local n = #logList() return n, n end
A["C_QuestLog.GetInfo"] = function(i)
	local e = logList()[i]
	if not e then return nil end
	return { title = e.q.title, questLogIndex = i, questID = e.q.id, level = e.q.level, difficultyLevel = e.q.level, suggestedGroup = 0, frequency = 0,
		isHeader = false, isCollapsed = false, startEvent = false, isTask = false, isBounty = false, isStory = false, isScaling = false, isOnMap = true,
		hasLocalPOI = false, isHidden = false, isAutoComplete = false, overridesSortOrder = false, readyForTranslation = true, isComplete = e.st.complete and 1 or nil }
end
A["C_QuestLog.GetTitleForQuestID"] = function(id) local q = W.questDB[id] return q and q.title end
A["C_QuestLog.GetQuestIDForLogIndex"] = function(i) local e = logList()[i] return e and e.q.id end
A["C_QuestLog.GetLogIndexForQuestID"] = function(id) for i, e in ipairs(logList()) do if e.q.id == id then return i end end end
A["C_QuestLog.IsOnQuest"] = function(id) return P.quests[id] ~= nil end
A["C_QuestLog.IsQuestFlaggedCompleted"] = function(id) return P.completed[id] or false end
A["C_QuestLog.ReadyForTurnIn"] = function(id) return P.quests[id] ~= nil and P.quests[id].complete or false end
A["C_QuestLog.IsComplete"] = A["C_QuestLog.ReadyForTurnIn"]
A["C_QuestLog.IsQuestTrivial"] = function(id) local q = W.questDB[id] return q ~= nil and trivial(q) end
A["C_QuestLog.GetQuestDifficultyLevel"] = function(id) local q = W.questDB[id] return q and q.level end
A.GetQuestDifficultyLevel = nil
A["C_QuestLog.GetQuestObjectives"] = function(id)
	local st, q = P.quests[id], W.questDB[id]
	if not st then return {} end
	return { { text = ("%s slain: %d/%d"):format(q.target or "Enemy", st.have or 0, st.need or 1), type = "monster", finished = st.complete or false, numFulfilled = st.have or 0, numRequired = st.need or 1 } }
end
A["C_QuestLog.GetMaxNumQuestsCanAccept"] = function() return 20 end
A["C_QuestLog.GetSelectedQuest"] = function() return 0 end
A["C_QuestLog.GetQuestTagInfo"] = function() return nil end
A["C_QuestLog.GetQuestsOnMap"] = function() return {} end
A["C_QuestLog.UnitIsRelatedToActiveQuest"] = function(t) local u = U(t) return u ~= nil and u.quest ~= nil and P.quests[u.quest] ~= nil and not P.quests[u.quest].complete end
A["C_QuestLog.GetActiveThreatMaps"] = function() return {} end
A.GetNumQuestLogEntries = A["C_QuestLog.GetNumQuestLogEntries"]
A.GetQuestLogTitle = function(i) local e = logList()[i] if e then return e.q.title, e.q.level, nil, false, false, e.st.complete and 1 or nil, 0, e.q.id end end
A.GetQuestsCompleted = function() return P.completed end

---------------------------------------------------------------------------
-- Taxi
---------------------------------------------------------------------------
A.NumTaxiNodes = function() return W.taxi and #W.taxi or 0 end
A.TaxiNodeName = function(i) local n = W.taxi and W.taxi[i] return n and n.name or "" end
A.TaxiNodeGetType = function(i) local n = W.taxi and W.taxi[i] return n and n.type or "NONE" end
A.TaxiNodeCost = function(i) local n = W.taxi and W.taxi[i] return n and n.cost or 0 end
A.TaxiNodePosition = function(i) return 0.5, 0.5 end
A.TakeTaxiNode = function(i)
	if not W.hardware then
		UI.Violation("protected", "TakeTaxiNode without a click (blocked: needs a hardware event)")
		return
	end
	W.takeTaxi(i)
end
A.CloseTaxiMap = function() W.closeTaxi() end
A.GetNumRoutes = function() return 1 end

---------------------------------------------------------------------------
-- Professions and skills
---------------------------------------------------------------------------
A.GetProfessions = function()
	local a, b = P.skills.herbalism and 3 or nil, P.skills.mining and 5 or nil
	if not a then a, b = b, nil end
	return a, b, nil, nil, 4
end
A.GetProfessionInfo = function(i)
	if i == 3 and P.skills.herbalism then return "Herbalism", 136246, P.skills.herbalism, P.skills.herbalismCap or 150, 0, 0, 182, 0, 0, 0, "Journeyman Herbalism" end
	if i == 5 and P.skills.mining then return "Mining", 136248, P.skills.mining, P.skills.miningCap or 300, 0, 0, 186, 0, 0, 0, "Mining" end
	if i == 4 then return "Cooking", 133971, 60, 75, 0, 0, 185, 0, 0, 0, "Apprentice Cooking" end
end
local function skillLines()
	local out = {}
	if P.skills.herbalism then out[#out + 1] = { "Herbalism", P.skills.herbalism, P.skills.herbalismCap or 150 } end
	if P.skills.mining then out[#out + 1] = { "Mining", P.skills.mining, P.skills.miningCap or 300 } end
	out[#out + 1] = { "Cooking", 60, 75 }
	return out
end
A.GetNumSkillLines = function() return #skillLines() end
A.GetSkillLineInfo = function(i)
	local l = skillLines()[i]
	if l then return l[1], false, false, l[2], 0, 0, l[3], false, 1, 1, 0, nil, "" end
end

---------------------------------------------------------------------------
-- Zone, instance, group
---------------------------------------------------------------------------
A.GetZoneText = function() return W.zone.name end
A.GetRealZoneText = function() return W.zone.name end
A.GetSubZoneText = function() return W.zone.sub or "" end
A.GetMinimapZoneText = function() return (W.zone.sub and W.zone.sub ~= "") and W.zone.sub or W.zone.name end
A.IsInInstance = function() local i = W.zone.instance if i then return true, i.type end return false, "none" end
A.GetInstanceInfo = function()
	local i = W.zone.instance
	if not i then return W.zone.name, "none", 0, "", 0, 0, false, 0, 0 end
	return i.name or W.zone.name, i.type, 1, "Normal", 5, 0, false, i.id or 36, 5
end
A.IsInGroup = function() return P.group or false end
A.UnitGroupRolesAssigned = function(u) return u == "player" and P.role or "NONE" end
A.IsInRaid = function() return P.raid and true or false end
A.GetNumGroupMembers = function() return P.group and (P.raid and P.raidSize or (1 + #(P.party or {}))) or 0 end
A.GetNumSubgroupMembers = function() return P.group and #(P.party or {}) or 0 end
A.IsPartyLFG = function() return false end
A["C_PartyInfo.IsPartyFull"] = function() return false end
A.UnitIsGroupAssistant = function() return false end
A.SendChatMessage = function(text, kind, lang, target)
	UI.chatAdd(("[%s] %s: %s"):format(kind or "SAY", P.name, tostring(reveal(text))), 1, 1, 1)
	W.logf("chat-out", (kind or "SAY") .. ": " .. tostring(reveal(text)))
end
A["C_ChatInfo.SendChatMessage"] = A.SendChatMessage
A["C_ChatInfo.SendAddonMessage"] = function() return true end
A["C_ChatInfo.RegisterAddonMessagePrefix"] = function() return true end
A["C_ChatInfo.InChatMessagingLockdown"] = function() return false end
A.GetMaxPlayerLevel = function() return 60 end
A.GetXPExhaustion = function() return P.rested > 0 and P.rested or nil end
A.GetRestState = function() return P.rested > 0 and 1 or 2, P.rested > 0 and "Rested" or "Normal", 1 end
A.IsXPUserDisabled = function() return false end
A.GetTargetTradeMoney = function() return 0 end
A.GetPlayerTradeMoney = function() return 0 end
A.GetTradePlayerItemInfo = function() return nil end
A.GetTradePlayerItemLink = function() return nil end

-- Maps.
A["C_Map.GetBestMapForUnit"] = function() return W.zone.mapID or 1424 end
A["C_Map.GetPlayerMapPosition"] = function() W.mapReads = (W.mapReads or 0) + 1 return CreateVector2D(P.mapX or 0.52, P.mapY or 0.48) end
-- Zone map art: the client's own tiles (sim/data/mapart.json, from UiMapArt*).
A["C_Map.GetMapArtLayers"] = function(map)
	local a = SIMMAPART and SIMMAPART[map]
	if not a then return {} end
	return { { layerWidth = a.w, layerHeight = a.h, tileWidth = a.tw, tileHeight = a.th, minScale = 1, maxScale = 1, additionalZoomSteps = 0 } }
end
A["C_Map.GetMapArtLayerTextures"] = function(map, layer)
	local a = SIMMAPART and SIMMAPART[map]
	local out = {}
	for i, f in ipairs(a and a.tiles or {}) do out[i] = f end
	return out
end
-- Zone names and continents of the classic maps (1414 Kalimdor, 1415 the
-- Eastern Kingdoms); any other map is the zone you are in.
local MAPNAMES = { [1411] = "Durotar", [1412] = "Mulgore", [1413] = "The Barrens", [1416] = "Alterac Mountains", [1417] = "Arathi Highlands", [1418] = "Badlands", [1419] = "Blasted Lands", [1420] = "Tirisfal Glades", [1421] = "Silverpine Forest", [1422] = "Western Plaguelands", [1423] = "Eastern Plaguelands", [1424] = "Hillsbrad Foothills", [1425] = "The Hinterlands", [1426] = "Dun Morogh", [1427] = "Searing Gorge", [1428] = "Burning Steppes", [1429] = "Elwynn Forest", [1430] = "Deadwind Pass", [1431] = "Duskwood", [1432] = "Loch Modan", [1433] = "Redridge Mountains", [1434] = "Stranglethorn Vale", [1435] = "Swamp of Sorrows", [1436] = "Westfall", [1437] = "Wetlands", [1438] = "Teldrassil", [1439] = "Darkshore", [1440] = "Ashenvale", [1441] = "Thousand Needles", [1442] = "Stonetalon Mountains", [1443] = "Desolace", [1444] = "Feralas", [1445] = "Dustwallow Marsh", [1446] = "Tanaris", [1447] = "Azshara", [1448] = "Felwood", [1449] = "Un'Goro Crater", [1450] = "Moonglade", [1451] = "Silithus", [1452] = "Winterspring", [1453] = "Stormwind City", [1454] = "Orgrimmar", [1455] = "Ironforge", [1456] = "Thunder Bluff", [1457] = "Darnassus", [1458] = "Undercity" }
local KALIMDOR = {}
for _, id in ipairs({ 1411, 1412, 1413, 1438, 1439, 1440, 1441, 1442, 1443, 1444, 1445, 1446, 1447, 1448, 1449, 1450, 1451, 1452, 1454, 1456, 1457 }) do KALIMDOR[id] = true end
A["C_Map.GetMapInfo"] = function(id)
	if id == 1414 then return { mapID = 1414, name = "Kalimdor", mapType = 2, parentMapID = 947 } end
	if id == 1415 then return { mapID = 1415, name = "Eastern Kingdoms", mapType = 2, parentMapID = 947 } end
	if id == 947 then return { mapID = 947, name = "Azeroth", mapType = 1, parentMapID = 0 } end
	local name = (id == W.zone.mapID and W.zone.name) or MAPNAMES[id] or W.zone.name
	return { mapID = id, name = name, mapType = 3, parentMapID = KALIMDOR[id] and 1414 or 1415 }
end
-- Where each classic zone map lies in the world (UiMapAssignment of this
-- client): continent, world X min/Y min, world X max/Y max. Map x runs west
-- to east (world Y falling), map y north to south (world X falling).
local WORLDRECT = {
	[1411] = { 1, -1716.7, -7250.0, 1808.3, -1962.5 },
	[1412] = { 1, -3835.4, -3675.0, 266.7, 2479.2 },
	[1413] = { 1, -5143.8, -7510.4, 1612.5, 2622.9 },
	[1414] = { 1, -11733.3, -19733.2, 12799.9, 17066.6 },
	[1415] = { 0, -16000.0, -19199.9, 7466.6, 16000.0 },
	[1416] = { 0, -366.7, -2016.7, 1500.0, 783.3 },
	[1417] = { 0, -2533.3, -4466.7, -133.3, -866.7 },
	[1418] = { 0, -7547.9, -4566.7, -5889.6, -2079.2 },
	[1419] = { 0, -12800.0, -4591.7, -10566.7, -1241.7 },
	[1420] = { 0, 825.0, -1485.4, 3837.5, 3033.3 },
	[1421] = { 0, -1133.3, -750.0, 1666.7, 3450.0 },
	[1422] = { 0, 500.0, -3883.3, 3366.7, 416.7 },
	[1423] = { 0, 825.0, -6558.3, 3691.7, -2256.2 },
	[1424] = { 0, -1733.3, -2133.3, 400.0, 1066.7 },
	[1425] = { 0, -1100.0, -5425.0, 1466.7, -1575.0 },
	[1426] = { 0, -7160.4, -3122.9, -3877.1, 1802.1 },
	[1427] = { 0, -7587.5, -2554.2, -6100.0, -322.9 },
	[1428] = { 0, -8983.3, -3195.8, -7031.2, -266.7 },
	[1429] = { 0, -10254.2, -1935.4, -7939.6, 1535.4 },
	[1430] = { 0, -11533.3, -3333.3, -9866.7, -833.3 },
	[1431] = { 0, -11516.7, -1866.7, -9716.7, 833.3 },
	[1432] = { 0, -6327.1, -4752.1, -4487.5, -1993.7 },
	[1433] = { 0, -10022.9, -3852.1, -8575.0, -1681.2 },
	[1434] = { 0, -15422.9, -4160.4, -11168.8, 2220.8 },
	[1435] = { 0, -11150.0, -4516.7, -9620.8, -2222.9 },
	[1436] = { 0, -11733.3, -483.3, -9400.0, 3016.7 },
	[1437] = { 0, -4904.2, -4525.0, -2147.9, -389.6 },
	[1438] = { 1, 8437.5, -1277.1, 11831.2, 3814.6 },
	[1439] = { 1, 3966.7, -3608.3, 8333.3, 2941.7 },
	[1440] = { 1, 829.2, -4066.7, 4672.9, 1700.0 },
	[1441] = { 1, -6900.0, -4833.3, -3966.7, -433.3 },
	[1442] = { 1, -339.6, -1637.5, 2916.7, 3245.8 },
	[1443] = { 1, -2545.8, -262.5, 452.1, 4233.3 },
	[1444] = { 1, -7000.0, -1508.3, -2366.7, 5441.7 },
	[1445] = { 1, -5533.3, -6225.0, -2033.3, -975.0 },
	[1446] = { 1, -10475.0, -7118.7, -5875.0, -218.7 },
	[1447] = { 1, 1960.4, -8347.9, 5341.7, -3277.1 },
	[1448] = { 1, 3300.0, -4108.3, 7133.3, 1641.7 },
	[1449] = { 1, -8433.3, -3166.7, -5966.7, 533.3 },
	[1450] = { 1, 6952.1, -3689.6, 8491.7, -1381.2 },
	[1451] = { 1, -8281.2, -945.8, -5958.3, 2537.5 },
	[1452] = { 1, 3800.0, -7416.7, 8533.3, -316.7 },
	[1453] = { 0, -9154.2, -14.6, -7995.8, 1722.9 },
	[1454] = { 1, 1338.5, -5083.2, 2273.9, -3680.6 },
	[1455] = { 0, -5096.8, -1504.2, -4569.2, -713.6 },
	[1456] = { 1, -1545.8, -527.1, -850.0, 516.7 },
	[1457] = { 1, 9532.6, 1880.0, 10238.3, 2938.4 },
	[1458] = { 0, 1237.8, -86.2, 1877.9, 873.2 } }
A["C_Map.GetWorldPosFromMapPos"] = function(map, pos)
	local r = WORLDRECT[map]
	if not r or not pos then return nil end
	local u, v = pos:GetXY()
	return r[1], CreateVector2D(r[4] - v * (r[4] - r[2]), r[5] - u * (r[5] - r[3]))
end
A["C_Map.CanSetUserWaypointOnMap"] = function() return true end
A["C_Map.SetUserWaypoint"] = function(p) W.waypoint = p; W.logf("world", "map pin set") end
A["C_Map.ClearUserWaypoint"] = function() W.waypoint = nil end
A["C_Map.HasUserWaypoint"] = function() return W.waypoint ~= nil end
A["C_Map.GetUserWaypoint"] = function() return W.waypoint end
A["C_Map.GetAreaInfo"] = function(id) return W.zone.name end
A["C_SuperTrack.SetSuperTrackedUserWaypoint"] = function() end
UiMapPoint = { CreateFromCoordinates = function(map, x, y) return { uiMapID = map, position = CreateVector2D(x, y) } end, CreateFromVector2D = function(map, v) return { uiMapID = map, position = v } end }
A["C_VignetteInfo.GetVignettes"] = function() return W.vignettes and { 1 } or {} end
A["C_VignetteInfo.GetVignetteInfo"] = function(i) local v = W.vignettes return v and { name = v.name, vignetteGUID = "Vignette-1", objectGUID = v.guid, atlasName = "VignetteKill", isDead = false, onMinimap = true, type = 0 } end
A["C_VignetteInfo.GetVignettePosition"] = function() return CreateVector2D(0.5, 0.5) end
-- P.control = { kind = "FEAR", full = false }: what holds you. Everything but
-- its priority and display type is always hidden (client docs, 1.60.1).
A["C_LossOfControl.GetActiveLossOfControlDataCount"] = function() return P.control and 1 or 0 end
A["C_LossOfControl.GetActiveLossOfControlData"] = function(i)
	local c = i == 1 and P.control
	if not c then return nil end
	return { locType = Secret(c.kind), spellID = Secret(c.spell or 5782), displayText = Secret(c.kind), iconTexture = Secret(136183), startTime = Secret(W.now),
		timeRemaining = Secret(5), duration = Secret(8), lockoutSchool = Secret(0), priority = 1, displayType = 2, auraInstanceID = Secret(1) }
end
A.HasFullControl = function() return not (P.control and P.control.full == false) and not P.onTaxi end
A.IsPlayerMoving = function() return P.moving and true or false end

-- CVars.
W.cvars = { nameplateShowEnemies = "1", nameplateShowFriends = "0", nameplateStackingTypes = "", autoLootDefault = "1", SoftTargetInteract = "1",
	SoftTargetIconGameObject = "0", SoftTargetInteractRange = "10", SoftTargetEnemy = "1", scriptErrors = "1", nameplateMaxDistance = "41",
	nameplateShowAll = "1", ActionButtonUseKeyDown = "1", UnitNameEnemyGuardianName = "1", alwaysCompareItems = "0", showTargetOfTarget = "1", lootUnderMouse = "0",
	SoftTargetIconInteract = "0", SoftTargetLowPriorityIcons = "0", SoftTargetInteractArc = "0", autoSelfCast = "1" }
-- CVar names are not case-sensitive in the game.
local function cvarKey(n)
	n = tostring(n)
	if W.cvars[n] ~= nil then return n end
	local low = n:lower()
	for k in pairs(W.cvars) do if k:lower() == low then return k end end
	return n
end
A["C_CVar.GetCVar"] = function(n) return W.cvars[cvarKey(n)] end
A["C_CVar.GetCVarBool"] = function(n) return W.cvars[cvarKey(n)] == "1" end
W.cvarDefaults = {}
for k, v in pairs(W.cvars) do W.cvarDefaults[k] = v end
A["C_CVar.GetCVarDefault"] = function(n) local k = cvarKey(n) local d = W.cvarDefaults[k] if d == nil then d = W.cvars[k] end return d end
A["C_CVar.SetCVar"] = function(n, v)
	n = cvarKey(n)
	if P.combat and (n:find("^nameplate") or n == "SoftTargetEnemy") then UI.Violation("protected", "SetCVar(" .. n .. ") in combat (blocked)") return false end
	W.cvars[n] = tostring(v == true and "1" or v == false and "0" or v)
	W.fire("CVAR_UPDATE", n, W.cvars[n])
	if n:find("^nameplate") then W.updatePlates() end
	return true
end
-- Settings kept as a list of switches (index from 1). Stacking replaced the
-- old nameplateMotion, which this client does not have.
W.cvarBits = { nameplateStackingTypes = { [1] = false, [2] = false } }
A["C_CVar.GetCVarBitfield"] = function(n, i) local t = W.cvarBits[n] if t then return t[i] == true end end
A["C_CVar.SetCVarBitfield"] = function(n, i, v)
	if P.combat and n:find("^nameplate") then UI.Violation("protected", "SetCVarBitfield(" .. n .. ") in combat (blocked)") return false end
	local t = W.cvarBits[n]
	if not t then return false end
	t[i] = v and true or false
	W.fire("CVAR_UPDATE", n, "")
	return true
end
A["C_CVar.RegisterCVar"] = function(n, v) if W.cvars[n] == nil then W.cvars[n] = tostring(v) end end
A.GetCVar = A["C_CVar.GetCVar"]
A.SetCVar = A["C_CVar.SetCVar"]
A.GetCVarBool = A["C_CVar.GetCVarBool"]
A.SetUnitCursorTexture = function() return true end

-- Tooltip data (the client builds tooltip lines without a frame).
A["C_TooltipInfo.GetSpellByID"] = function(id)
	local s = S(id)
	if not s then return nil end
	return { type = 1, id = s.id, lines = { { leftText = s.name, type = 0 }, { leftText = s.rank and ("Rank " .. s.rank) or "", type = 0 } } }
end
A["C_TooltipInfo.GetAction"] = function(slot)
	local a = W.actions[slot]
	if not a or a.kind ~= "spell" then return nil end
	local s = W.spells[a.id]
	return { type = 1, id = a.id, lines = { { leftText = s.name, rightText = s.rank and ("Rank " .. s.rank) or nil, type = 0 } } }
end
A["C_TooltipInfo.GetItemByID"] = function(id) local it = itemOf(id) if it then return { type = 0, id = it.id, hyperlink = it.link, lines = { { leftText = it.name } } } end end
A["C_TooltipInfo.GetHyperlink"] = function(link) local it = itemOf(link) if it then return { type = 0, id = it.id, hyperlink = it.link, lines = { { leftText = it.name } } } end end
A["C_TooltipInfo.GetUnit"] = function(t) local u = U(t) if u then return { type = 2, guid = u.guid, lines = { { leftText = u.name }, { leftText = "Level " .. u.level } } } end end
A["C_TooltipInfo.GetBagItem"] = function(b, s) local it = W.bagItem(b, s) if it then return { type = 0, id = it.id, hyperlink = it.link, lines = { { leftText = it.name } } } end end

-- Textures and atlases (real atlas sizes from the client).
local ATLAS = SIMATLAS or {}
-- Atlas names are case-insensitive in the client. The ones the add-on names
-- in its code come with coords; any other is looked up in the client's full
-- list through the host (size only).
function W.atlas(name)
	if name == nil then return nil end
	local low = tostring(UI.reveal(name)):lower()
	local a = ATLAS[low]
	if a then return a end
	if SIMHOST_ATLAS then
		local w, h = SIMHOST_ATLAS(low)
		if w then a = { w = w, h = h, file = 0 }; ATLAS[low] = a; return a end
	end
	return nil
end
A["C_Texture.GetAtlasInfo"] = function(name)
	local a = ATLAS[name]
	if not a then return nil end
	return { width = a.w, height = a.h, rawSize = { x = a.w, y = a.h }, leftTexCoord = a.l or 0, rightTexCoord = a.r or 1, topTexCoord = a.t or 0, bottomTexCoord = a.b or 1, tilesHorizontally = false, tilesVertically = false, file = a.file, filename = nil }
end
A["C_Texture.GetFilenameFromFileDataID"] = function(id) return tostring(id) end

-- Nameplates.
A["C_NamePlate.GetNamePlateForUnit"] = function(tok) return W.plateFor(reveal(tok)) end
A["C_NamePlate.GetNamePlates"] = function()
	local out = {}
	for guid, i in pairs(W.plates) do out[#out + 1] = W.plateFrames[i] end
	return out
end
A["C_NamePlate.SetNamePlateEnemySize"] = function() end
A["C_NamePlate.SetNamePlateFriendlySize"] = function() end
A["C_NamePlate.GetNamePlateEnemySize"] = function() return 110, 45 end

-- Add-on management.
W.addons = { ClassEverything = true, Blizzard_Settings = true }
-- Installed but not loaded: { [folder] = "off" (turned off) | "demand" (loads when needed) }.
W.addonsInstalled = {}
-- What loading an add-on on demand does: { [folder] = function() run its files end }.
W.addonLoaders = {}
-- Titles for the add-on list (folder name otherwise).
W.addonTitles = { ClassEverything = "Class Everything" }
-- The AddOns list in a fixed order: Class Everything first, then by folder.
local function addonRows()
	local rows, seen = { "ClassEverything" }, { ClassEverything = true, Blizzard_Settings = true }
	local rest = {}
	for n, v in pairs(W.addons) do if v and not seen[n] then seen[n] = true rest[#rest + 1] = n end end
	for n in pairs(W.addonsInstalled or {}) do if not seen[n] then seen[n] = true rest[#rest + 1] = n end end
	table.sort(rest)
	for _, n in ipairs(rest) do rows[#rows + 1] = n end
	return rows
end
local function addonName(i)
	if type(i) == "number" then return addonRows()[i] end
	return i
end
A["C_AddOns.IsAddOnLoaded"] = function(i) local n = addonName(i) local v = n and W.addons[n] or false return v, v end
A["C_AddOns.GetAddOnMetadata"] = function(n, k) if type(n) == "string" and n:find("^ClassEverything") then return ({ Version = SIMADDON_VERSION or "dev", Title = "Class Everything" })[k] end end
A["C_AddOns.LoadAddOn"] = function(i)
	local n = addonName(i)
	if n and W.addons[n] then return true end
	local st = n and (W.addonsInstalled or {})[n]
	if st == "off" then return false, "DISABLED" end
	if st ~= "demand" then return false, "MISSING" end
	W.addonsInstalled[n], W.addons[n] = nil, true
	W.loadedParts = (W.loadedParts or "") .. " " .. n
	if W.addonLoaders[n] then W.addonLoaders[n]() end
	W.fire("ADDON_LOADED", n)
	return true
end
A["C_AddOns.GetNumAddOns"] = function() return #addonRows() end
A["C_AddOns.GetAddOnInfo"] = function(i)
	local n = addonName(i)
	if not n then return nil end
	local title = W.addonTitles[n] or n
	if W.addons[n] then return n, title, "", true, "INSECURE", false end
	local st = (W.addonsInstalled or {})[n]
	if st == "demand" then return n, title, "", true, "DEMAND_LOADED", false end
	if st == "off" then return n, title, "", false, "DISABLED", false end
	return n, nil, nil, false, "MISSING", false
end
A["C_AddOns.IsAddOnLoadOnDemand"] = function(i) local n = addonName(i) return n ~= nil and (W.addonsInstalled or {})[n] == "demand" end
A["C_AddOns.DoesAddOnExist"] = function(n) return W.addons[n] ~= nil end
A["C_AddOns.EnableAddOn"] = function(n) if (W.addonsInstalled or {})[n] == "off" then W.addonsInstalled[n] = "demand" end end
-- The game's add-on profiler: W.addonCPU[folder] = { recent, peak, over50, over100 } in ms / counts.
W.addonCPU = { ClassEverything = { recent = 0.12, peak = 8, over50 = 0, over100 = 0 } }
W.addonMemKB = { ClassEverything = 2400 }
W.profilerOn = true
local METRIC_FIELD = { [1] = "recent", [3] = "last", [4] = "peak", [8] = "over50", [9] = "over100" }
A["C_AddOnProfiler.IsEnabled"] = function() return W.profilerOn end
A["C_AddOnProfiler.GetAddOnMetric"] = function(name, m)
	local row = W.addonCPU[name]
	local f = METRIC_FIELD[m]
	return row and f and row[f] or 0
end
A["C_AddOnProfiler.GetOverallMetric"] = function(m)
	local f, sum = METRIC_FIELD[m], 0
	for _, row in pairs(W.addonCPU) do sum = sum + (f and row[f] or 0) end
	return sum
end
A["C_AddOnProfiler.GetApplicationMetric"] = function(m) if m == 1 then return 16.7 end return 0 end
A.UpdateAddOnMemoryUsage = function() W.memoryMeasured = (W.memoryMeasured or 0) + 1 end
A.GetAddOnMemoryUsage = function(name) return W.memoryMeasured and (W.addonMemKB[name] or 50) or 0 end
A.IsAddOnLoaded = A["C_AddOns.IsAddOnLoaded"]
A.LoadAddOn = A["C_AddOns.LoadAddOn"]
A.GetAddOnMetadata = A["C_AddOns.GetAddOnMetadata"]

A["C_CurrencyInfo.GetCurrencyInfo"] = function() return nil end
A["C_AssistedCombat.IsAvailable"] = function() return false, "Not available in the simulator" end
A["C_AssistedCombat.GetNextCastSpell"] = function() return nil end
A["C_StringUtil.TruncateWhenZero"] = function(v) return v end
A["C_UnitAuras.AddPrivateAuraAnchor"] = function() return nil end
A["C_PlayerInfo.GetPlayerMythicPlusRatingSummary"] = nil
A["C_PlayerInfo.IsPlayerNPERestricted"] = function() return false end
A["C_PlayerInfo.GUIDIsPlayer"] = function(g) return tostring(reveal(g)):find("^Player") ~= nil end
A.RepopMe = function() end
A.AcceptResurrect = function() end
A.ReloadUI = function() if SIMHOST and SIMHOST.reload then SIMHOST.reload() end end
A.Logout = function() end
A.Screenshot = function() end
A.FlashClientIcon = function() end
A.GetMouseFoci = function() return { UI.hover } end
A.GetMouseFocus = function() return UI.hover end
A.InCinematic = function() return false end
A.IsInCinematicScene = function() return false end
A.GetDefaultLanguage = function() return "Orcish", 1 end
A.CanInspect = function() return false end
A.SpellIsTargeting = function() return false end
A.SpellStopCasting = nil

---------------------------------------------------------------------------
-- Protected functions: the client blocks these for add-on code.
---------------------------------------------------------------------------
local PROTECTED = { "CastSpellByName", "CastSpellByID", "TargetUnit", "AttackTarget", "AssistUnit", "FocusUnit", "ClearTarget", "ClearFocus",
	"SpellStopCasting", "UseAction", "RunMacroText", "JumpOrAscendStart", "MoveForwardStart", "MoveForwardStop", "ToggleRun", "CancelUnitBuff",
	"TargetNearestEnemy", "InteractUnit", "UseInventoryItem", "PetAttack", "CameraOrSelectOrMoveStart", "TurnLeftStart", "Stuck", "CastPetAction",
	"UseItemByName", "SpellTargetUnit", "TargetLastTarget" }
for _, name in ipairs(PROTECTED) do
	A[name] = function()
		UI.Violation("protected", name .. "() called by add-on code (ADDON_ACTION_BLOCKED: protected function)")
		W.fire("ADDON_ACTION_BLOCKED", "ClassEverything", name .. "()")
	end
end

---------------------------------------------------------------------------
-- Third-party add-ons (stand-ins, switchable from the page)
---------------------------------------------------------------------------
W.providerDefs = {
	TSM = function(on)
		rawset(_G, "TSM_API", on and {
			-- Prices from the item's vendor price and quality; the other
			-- sources vary per item (a fixed hash), as on a real realm.
			-- "source*N" expressions are worked out as TSM does.
			GetCustomPriceValue = function(source, itemString)
				local id = tonumber(tostring(itemString):match("i:(%d+)"))
				local it = id and W.item(id)
				if not it then return nil end
				local src, mul = tostring(source):match("^(%w+)%*([%d%.]+)$")
				src, mul = src or source, tonumber(mul) or 1
				if src == "destroy" then return it.inv > 0 and it.q >= 2 and math.floor(it.sell * 1.4) or nil end
				local m = ({ [0] = 0, 2.2, 4, 9, 22 })[it.q] or 3
				if it.q == 0 then return nil end
				local market = math.floor(math.max(it.sell, 10) * m)
				local hsh = (id * 2654435761) % 1000 / 1000
				local f = W.tsmOverride and W.tsmOverride[id] and W.tsmOverride[id][src]
				if f then return math.floor(f * mul + 0.5) end
				local v
				if src == "dbmarket" then v = market
				elseif src == "dbminbuyout" then v = market * (0.75 + 0.3 * hsh)
				elseif src == "dbhistorical" then v = market * (0.9 + 0.2 * hsh)
				elseif src == "dbregionmarketavg" then v = market * (0.85 + 0.25 * ((hsh * 7) % 1))
				elseif src == "dbregionhistorical" then v = market * (0.9 + 0.15 * ((hsh * 3) % 1))
				elseif src == "dbregionsaleavg" then v = market * (0.8 + 0.2 * ((hsh * 5) % 1))
				elseif src == "dbregionsalerate" then v = 0.04 + 0.6 * ((hsh * 11) % 1)
				elseif src == "dbregionsoldperday" then v = 0.3 + 60 * ((hsh * 13) % 1) ^ 2
				elseif src == "dbrecent" then return nil
				else v = market end
				return math.floor(v * mul + 0.5)
			end,
			ToItemString = function(link) local id = W.linkID(link) return id and ("i:" .. id) end,
			IsUIVisible = function() return false end,
		} or nil)
		W.addons.TradeSkillMaster = on or nil
	end,
	Auctionator = function(on)
		rawset(_G, "Auctionator", on and { API = { v1 = {
			GetAuctionPriceByItemLink = function(caller, link) local it = itemOf(link) if it and it.q > 0 then return math.floor(math.max(it.sell, 10) * 3) end end,
			GetAuctionPriceByItemID = function(caller, id) local it = itemOf(id) if it and it.q > 0 then return math.floor(math.max(it.sell, 10) * 3) end end,
			GetDisenchantPriceByItemLink = function() return nil end,
			GetVendorPriceByItemLink = function(caller, link) local it = itemOf(link) return it and it.sell end,
		} } } or nil)
		W.addons.Auctionator = on or nil
	end,
	Pawn = function(on)
		rawset(_G, "PawnIsReady", on and function() return true end or nil)
		rawset(_G, "PawnGetItemData", on and function(link) return { Link = link } end or nil)
		-- Its rules (Pawn.lua, PawnIsItemAnUpgrade): nothing at all for trinkets,
		-- for a staff while a one-hander is worn or the other way round, and for
		-- wands (its mage weights leave their damage out). Else 8% here, or
		-- what a test sets in W.pawnSays.
		rawset(_G, "PawnIsItemAnUpgrade", on and function(item)
			local id = W.linkID(item.Link)
			local it = id and W.item(id)
			if not it or it.inv <= 0 then return nil end
			local main = W.equipped[16] and W.item(W.equipped[16])
			local staff = main and main.inv == 17
			if it.inv == 12 or it.inv == 26 or (it.inv == 17 and main and not staff) then return nil end
			if staff and (it.inv == 13 or it.inv == 21 or it.inv == 23) then return nil end
			local says = W.pawnSays and W.pawnSays[id]
			if says == false then return nil end
			if says or it.q >= 2 then return { { PercentUpgrade = says or 0.08 } } end
			return nil
		end or nil)
		W.addons.Pawn = on or nil
	end,
}
function W.setProvider(name, on) local f = W.providerDefs[name] if f then f(on) end end

---------------------------------------------------------------------------
-- Install: secret wrapping from the docs, then into _G.
---------------------------------------------------------------------------
local SECRET_KIND = {
	SecretReturns = "any", SecretWhenUnitStatsRestricted = "stats", SecretWhenUnitIdentityRestricted = "identity",
	SecretWhenUnitAuraRestricted = "aura", SecretWhenUnitSpellCastRestricted = "cast", SecretWhenCooldownsRestricted = "cooldown",
	SecretWhenUnitPowerRestricted = "power", SecretWhenInCombat = "combat", SecretInChatMessagingLockdown = "chat",
}
local function secretValue(v, never, structName)
	if v == nil or issecret(v) then return v end
	if rawtype(v) == "table" then
		if getmetatable(v) then return v end -- objects (durations, curves) keep their own rules
		local c = {}
		local keep = {}
		for _, k in ipairs(never or {}) do keep[k] = true end
		for k, x in pairs(v) do
			if keep[k] or rawtype(x) == "table" then c[k] = x else c[k] = Secret(x) end
		end
		return c
	end
	if rawtype(v) == "function" then return v end
	return Secret(v)
end
local function pack(...) return { n = select("#", ...), ... } end
UI.apiCalls = {}
local calls = UI.apiCalls
local function wrap(name, fn)
	local d = DOCS.api[name]
	local strict = d and (d.sa == "AllowedWhenUntainted" or d.sa == "NotAllowed")
	local kinds = {}
	for _, f in ipairs(d and d.f or {}) do if SECRET_KIND[f] then kinds[#kinds + 1] = SECRET_KIND[f] end end
	local structs = {}
	for i, r in ipairs(d and d.r or {}) do structs[i] = DOCS.structs and DOCS.structs[r[2]] end
	return function(...)
		calls[name] = (calls[name] or 0) + 1
		if strict then
			for i = 1, select("#", ...) do
				if issecret((select(i, ...))) then
					UI.Violation("secret", name .. "() was given a secret value (the client refuses secret arguments here)")
					error(name .. "(): secret values are not allowed for this argument", 2)
				end
			end
		end
		local r = pack(fn(...))
		local n = r.n
		if #kinds > 0 and r[1] ~= nil then
			local unit = (...)
			local secret = false
			for _, k in ipairs(kinds) do
				if W.restricted(k, unit) then
					-- The player's own unit is exempt from the identity rule.
					if not (k == "identity" and (unit == "player")) then secret = true end
				end
			end
			if secret then
				for i = 1, n do r[i] = secretValue(r[i], structs[i]) end
			end
		end
		return unpack(r, 1, n)
	end
end
function W.installAPI()
	for name, fn in pairs(A) do
		local ns, f = name:match("^(C_[%w_]+)%.(.+)$")
		if ns then
			local t = rawget(_G, ns)
			if not t then t = {} rawset(_G, ns, t) end
			t[f] = wrap(name, fn)
		else
			rawset(_G, name, wrap(name, fn))
		end
	end
end
W.API = A

-- Unknown globals: nil, as in the client, but noted for the checks.
local THIRD_PARTY = { TSM_API = 1, Auctionator = 1, AuxForeverAPI = 1, PawnGetItemData = 1, PawnIsItemAnUpgrade = 1, PawnIsReady = 1, Questie = 1,
	LibQuestieDB = 1, ItemDB = 1, NpcDB = 1, DungeonQuestAtlasAPI = 1, Syndicator = 1, OneForAll = 1, WT_API = 1, Polestar = 1, TomTom = 1, DBM = 1,
	MageEverything = 1, MageEverythingDB = 1, LeaPlusDB = 1, LeaPlusLC = 1, LibStub = 1, MinimalSliderWithSteppersMixin = 1, ClassEverythingDB = 1, ClassEverything = 1 }
UI.globalMisses = {}
function W.strictGlobals()
	setmetatable(_G, { __index = function(_, k)
		if rawtype(k) ~= "string" then return nil end
		if THIRD_PARTY[k] or k:match("^ClassEverything") or k:match("^BINDING_") or k:match("^SLASH_") then return nil end
		local info = debug.getinfo(2, "Sl")
		local where = info and info.short_src and (info.short_src:match("([^/\\]+)$") or "?") .. ":" .. (info.currentline or 0) or "?"
		if not where:find("%.lua") or where:find("^sim") then return nil end
		local key = k
		if not UI.globalMisses[key] then
			UI.globalMisses[key] = where
			if DOCS.api[k] then
				UI.Gap(k .. " (in the client, not simulated; seen at " .. where .. ")")
			elseif k:match("^[A-Z][A-Z0-9_]+$") then
				UI.Violation("global", "global string " .. k .. " is not defined in the simulator (read at " .. where .. ")")
			else
				UI.Violation("global", "global '" .. k .. "' does not exist in Forever 1.60.1 (read at " .. where .. ")")
			end
		end
		return nil
	end })
end
