-- Class Everything simulator: the game world.
--
-- One player (a mage), the creatures around them, and the systems the addon
-- reacts to: casting with real cast times / cooldowns / mana costs from the
-- Forever 1.60.1 client tables, the global cooldown, auras and procs, enemy
-- melee and casts, threat, deaths, loot, money, bags, XP and levels, vendors,
-- quest givers, flight masters and nameplates. Everything happens on a
-- clock (W.now) the page advances in real time or the test runner steps.
local UI = SIMUI
local ST = UI.state
local rawtype = SIMRAWTYPE or type
local DATA = SIMGAME or { spells = {}, items = {} }

local W = {
	now = 1000, startedAt = 1000, extraEvents = {}, units = {}, tokens = {}, plates = {}, hardware = false,
	mode = { secrets = "combat", speed = 1 },
	log = {},
}
SIMWORLD = W
UI.SECRETMODE = W.mode

local function log(kind, text)
	if SIMHOST and SIMHOST.log then SIMHOST.log(kind, text) end
end
W.logf = log

---------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------
local spells, byName = {}, {}
for id, s in pairs(DATA.spells) do
	id = tonumber(id)
	s.id = id
	spells[id] = s
	byName[s.name] = byName[s.name] or {}
	table.insert(byName[s.name], id)
end
-- Racials of the other Horde mages (three minutes and two).
for id, s in pairs({ [20554] = { name = "Berserking", icon = 135727, cd = 180000 }, [20572] = { name = "Blood Fury", icon = 135726, cd = 120000 } }) do
	if not spells[id] then
		s.id, s.kind = id, "racial"
		spells[id], byName[s.name] = s, { id }
	end
end
for _, ids in pairs(byName) do table.sort(ids, function(a, b) return (spells[a].rank or 0) < (spells[b].rank or 0) end) end
function W.spell(id)
	if rawtype(id) == "string" then
		local name, rank = id:match("^(.-)%(Rank (%d+)%)$")
		local ids = byName[name or id]
		if not ids then return nil end
		if rank then for _, i in ipairs(ids) do if spells[i].rank == tonumber(rank) then return spells[i] end end end
		-- The highest known rank, as the client does for a plain name.
		local best
		for _, i in ipairs(ids) do if W.knows(i) then best = spells[i] end end
		return best or spells[ids[1]]
	end
	return spells[tonumber(id) or -1]
end
W.spells, W.spellsByName = spells, byName
-- What the game calls the gathering casts (its SpellName table, 1.60.1).
local GATHERING = { [2366] = "Herbalism", [2368] = "Herbalism", [3570] = "Herbalism", [11993] = "Herbalism", [2575] = "Mining", [2576] = "Mining",
	[8613] = "Skinning", [7620] = "Fishing", [3365] = "Opening", [1804] = "Pick Lock", [13262] = "Disenchant" }
function W.gatheringName(id) return GATHERING[id] end

local items = {}
for id, it in pairs(DATA.items) do
	id = tonumber(id)
	it.id = id
	items[id] = it
end
local QCOLOR = { [0] = "ff9d9d9d", "ffffffff", "ff1eff00", "ff0070dd", "ffa335ee", "ffff8000" }
function W.item(id)
	id = tonumber(id)
	local it = items[id]
	if not it then
		if not id then return nil end
		-- Not in the sim's item list: a plain stand-in, so nothing breaks.
		UI.Gap("item " .. id .. " (not in the sim's item data)")
		it = { id = id, name = "Item " .. id, icon = 134400, q = 1, sell = 0, stack = 1 }
		items[id] = it
	end
	it.link = it.link or ("|c%s|Hitem:%d::::::::%d:::::|h[%s]|h|r"):format(QCOLOR[it.q] or "ffffffff", id, W.player and W.player.level or 1, it.name)
	return it
end
W.items = items
function W.linkID(link) return tonumber(tostring(UI.reveal(link) or ""):match("item:(%d+)")) end

---------------------------------------------------------------------------
-- The player
---------------------------------------------------------------------------
local XP_TABLE = { 400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400, 16000, 17700, 19400, 21300, 23200,
	25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400, 50800, 54500, 58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700,
	95800, 101000, 106300, 111800, 117500, 123200, 129100, 135100, 141200, 147500, 153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800 }
W.XP_TABLE = XP_TABLE

local P = {}
W.player = P
function W.resetPlayer(o)
	o = o or {}
	for k in pairs(P) do P[k] = nil end
	P.guid = "Player-1-0A1B2C3D"
	P.token = "player"
	P.name = o.name or "Testmage"
	P.realm = "Forever"
	P.class = o.class or "MAGE"
	P.className = P.class:sub(1, 1) .. P.class:sub(2):lower()
	P.race = o.race or "Scourge"
	P.raceName = o.raceName or "Undead"
	P.faction = o.faction or "Horde"
	P.level = o.level or 24
	P.xp = o.xp or 5000
	P.rested = o.rested or 3000
	P.money = o.money or 23456
	P.talents = o.talents or { 0, 0, 18 } -- arcane, fire, frost
	-- Single talents (spell ID -> ranks) as the talent API lists them; nil:
	-- the client does not answer and the add-on works from the points.
	P.talentRanks = o.talentRanks
	P.noProcs = false -- true: nothing procs by chance (the script adds auras)
	P.hostile = false
	P.isPlayer = true
	P.alive = true
	P.combat = false; P.lockdown = false
	P.moving = false
	P.mounted = false
	P.facing = 0
	P.x, P.y = 0, 0
	P.auras = {}
	P.cds = {}
	P.gcdEnd = 0
	P.cast = nil
	P.bags = { [0] = {}, {}, {}, {}, {} }
	P.bagSize = { [0] = 16, 10, 10, 10, 10 }
	P.quests = {}
	P.completed = {}
	-- Herbalism unless o.herbalism is false; Mining only when o.mining is given.
	P.skills = { herbalism = (o.herbalism ~= false) and (o.herbalism or 112) or nil, mining = o.mining, miningCap = o.miningCap }
	P.durability = 0.92
	P.wand = true
	W.applyLevel()
	P.hp, P.mana = P.hpMax, P.manaMax
	for _, b in ipairs(o.bags or {}) do W.addItem(b[1], b[2] or 1, true) end
end
function W.xpMax(l) return XP_TABLE[l or P.level] or 0 end
function W.applyLevel()
	P.hpMax = 50 + P.level * 22
	P.manaMax = 100 + P.level * 38
	if P.hp then P.hp = math.min(P.hp, P.hpMax) end
	if P.mana then P.mana = math.min(P.mana, P.manaMax) end
end

-- The spells the player knows: trainer spells up to their level (all
-- ranks, like the spellbook keeps), talents for their points, racials.
W.BLAST_BUFF = 1337226 -- the buff Arcane Blast shows (its effect is 400573)
-- { spell, points in the tree you need to have it, tree }. Forever's rows:
-- Arcane Blast opens at 10 points, Arcane Wrath and Heating Up at 15,
-- Presence of Mind at 20, Arcane Power at 30.
local TALENT_SPELLS = {
	{ 12043, 21, 1 }, { 12042, 31, 1 }, { 12536, 6, 1 }, { 400589, 6, 1 }, { 400574, 11, 1 }, { 1326079, 16, 1 },
	{ 11366, 11, 2 }, { 11113, 21, 2 }, { 11129, 31, 2 }, { 400625, 16, 2 }, { 401502, 1, 2 },
	{ 12472, 11, 3 }, { 11426, 21, 3 }, { 11958, 21, 3 }, { 400669, 16, 3 }, { 1312002, 1, 3 },
}
local RACIALS = { [20577] = "Scourge", [7744] = "Scourge", [20554] = "Troll", [20572] = "Orc" }
function W.knows(id)
	local s = spells[id]
	if not s then return false end
	if P.known and P.known[id] ~= nil then return P.known[id] end
	if P.class ~= "MAGE" and s.kind ~= "racial" then return false end
	if s.kind == "racial" then return RACIALS[id] == P.race end
	if s.kind == "talent" or s.kind == "buff" or s.kind == "proc" or s.kind == "enemy" or s.kind == "melee" then return false end
	for _, t in ipairs(TALENT_SPELLS) do
		if t[1] == id then return (P.talents[t[3]] or 0) >= t[2] end
		-- Higher ranks of a talent spell need the talent as well.
		if spells[t[1]] and spells[t[1]].name == s.name and (P.talents[t[3]] or 0) < t[2] then return false end
	end
	if id == 5019 then return P.wand end
	if s.line and s.level and s.level > 0 then return s.level <= P.level end
	return false
end
function W.knownList()
	local out = {}
	for id in pairs(spells) do if W.knows(id) then out[#out + 1] = id end end
	table.sort(out, function(a, b)
		local sa, sb = spells[a], spells[b]
		if (sa.line or 0) ~= (sb.line or 0) then return (sa.line or 0) < (sb.line or 0) end
		if sa.name ~= sb.name then return sa.name < sb.name end
		return (sa.rank or 0) < (sb.rank or 0)
	end)
	return out
end
function W.highest(name)
	local best
	for _, id in ipairs(byName[name] or {}) do if W.knows(id) then best = id end end
	return best
end

---------------------------------------------------------------------------
-- Units
---------------------------------------------------------------------------
local guidSeq = 0
-- The layer of the world you are on: the zone UID in every creature's ID
-- (Creature-0-<server>-<instance>-<zone UID>-<npc>-<spawn>), as the game
-- has it. Herbs and veins are game objects.
W.layer = 10
function W.addUnit(o)
	guidSeq = guidSeq + 1
	local u = {
		guid = o.guid or (((o.kind == "node") and "GameObject-0-4455-0-%d-%d-%08X" or "Creature-0-4455-0-%d-%d-%08X")):format(W.layer, o.npc or 1000 + guidSeq, guidSeq * 7919),
		name = o.name or "Mob", level = o.level or P.level, hpMax = o.hp or (40 + (o.level or P.level) * 30),
		manaMax = o.mana or 0, hostile = o.hostile ~= false, reaction = o.reaction or (o.hostile == false and 5 or 2),
		classification = o.classification or "normal", creature = o.creature or "Humanoid", creatureID = o.creatureID or 7,
		family = o.family, npc = o.npc or (1000 + guidSeq), dist = o.dist or 25, angle = o.angle or 0, alive = true,
		auras = {}, threat = 0, aggro = false, swing = o.swing or 2.0, damage = o.damage or (3 + (o.level or P.level) * 1.2),
		casts = o.casts, castEvery = o.castEvery or 9, nextCast = W.now + (o.firstCast or 4), speed = o.speed or 6,
		loot = o.loot, money = o.money, tapped = false, isPlayer = o.isPlayer or false, class = o.class, lootable = false,
		size = o.size or 1, color = o.color, kind = o.kind or "mob", gossip = o.gossip, vendor = o.vendor, quests = o.quests,
		taxi = o.taxi, caster = o.caster, elite = o.classification == "elite" or o.classification == "rareelite", aggroRange = o.aggroRange,
		quest = o.questMob, raid = nil, interruptible = o.interruptible ~= false, node = o.node, herb = o.herb,
	}
	u.hp = o.hpNow or u.hpMax
	u.mana = u.manaMax
	if u.classification == "elite" then u.hpMax = u.hpMax * 3; u.hp = u.hpMax; u.damage = u.damage * 2 end
	W.units[u.guid] = u
	return u
end
function W.removeUnit(u)
	if not u then return end
	W.units[u.guid] = nil
	for tok, g in pairs(W.tokens) do if g == u.guid then W.setToken(tok, nil) end end
	W.releasePlate(u)
end
function W.clearUnits(keepFriendly)
	for _, u in pairs(W.units) do if not (keepFriendly and not u.hostile) then W.removeUnit(u) end end
end

-- Tokens: player, target, focus, mouseover, softinteract, party1..4,
-- nameplateN, and "<token>target".
function W.setToken(tok, guid)
	local old = W.tokens[tok]
	if old == guid then return end
	W.tokens[tok] = guid
end
function W.unit(tok)
	if tok == nil then return nil end
	tok = tostring(UI.reveal(tok)):lower()
	if tok == "player" then return P end
	local base, rest = tok:match("^(.-)target$")
	if base and base ~= "" and tok ~= "target" then
		local u = W.unit(base)
		if not u then return nil end
		if u == P then return W.unit("target") end
		-- A sheep has no target; `others`: it fights someone else.
		if u.aggro and u.alive and not u.sheeped and not u.others then return P end
		return nil
	end
	if tok:match("^Creature") or tok:match("^Player%-") then return W.units[tok] or (tok == P.guid and P) end
	local g = W.tokens[tok]
	if not g then return nil end
	if g == P.guid then return P end
	return W.units[g]
end
function W.tokenOf(u)
	if u == P then return "player" end
	for tok, g in pairs(W.tokens) do if g == u.guid and tok:match("^nameplate") then return tok end end
	if W.tokens.target == u.guid then return "target" end
end

function W.target(u)
	local old = W.tokens.target
	if old and (not u or old ~= u.guid) then W.lastTarget = old end
	W.setToken("target", u and u.guid or nil)
	W.fire("PLAYER_TARGET_CHANGED")
	W.refreshPlateAlphas()
end
function W.setFocus(u) W.setToken("focus", u and u.guid or nil); W.fire("PLAYER_FOCUS_CHANGED") end
function W.setMouseover(u)
	if W.tokens.mouseover == (u and u.guid) then return end
	W.setToken("mouseover", u and u.guid or nil)
	if u then W.fire("UPDATE_MOUSEOVER_UNIT") end
end

---------------------------------------------------------------------------
-- Secret rules
---------------------------------------------------------------------------
-- secrets = "off": nothing is secret. "combat" (default): restricted while
-- the player is in combat, as on live realms in the open world. "strict":
-- restricted all the time (worst case, like an encounter).
function W.restricted(kind, unit)
	local m = W.mode.secrets
	if m == "off" then return false end
	if m == "strict" then return true end
	if kind == "chat" then return false end
	return P.combat or W.inEncounter or false
end
function W.inLockdown() return P.lockdown == true end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local DOCS = SIMDOCS or { events = {} }
local fireDepth = 0
local eventLog = {}
W.eventLog = eventLog
function W.fire(event, ...)
	if not DOCS.events[event] and not W.extraEvents[event] then
		log("sim", "event not in client docs: " .. event)
	end
	local n = select("#", ...)
	local args = { ... }
	-- Payloads the client marks secret are hidden for other units while
	-- restricted (the unit token itself stays readable).
	local de = DOCS.events[event]
	if de and de.s and W.restricted("event") then
		local unit = args[1]
		if unit ~= "player" then
			for i = 2, n do if args[i] ~= nil then args[i] = UI.Secret(args[i]) end end
		end
	end
	table.insert(eventLog, { t = W.now, e = event, a = args[1] })
	if #eventLog > 400 then table.remove(eventLog, 1) end
	fireDepth = fireDepth + 1
	UI.Dispatch(event, unpack(args, 1, n))
	fireDepth = fireDepth - 1
end
-- Fires an event for a creature on every token that points at it.
function W.fireUnit(event, u, ...)
	if u == P then W.fire(event, "player", ...) return end
	for tok, g in pairs(W.tokens) do
		if g == u.guid then W.fire(event, tok, ...) end
	end
end

---------------------------------------------------------------------------
-- Duration objects (the client's opaque timer values)
---------------------------------------------------------------------------
local durations = setmetatable({}, { __mode = "k" })
local durMT = { __index = {} }
local DM = durMT.__index
function DM:GetRemainingDuration() local d = durations[self] local v = math.max(0, d.start + d.dur - W.now) return d.secret and UI.Secret(v) or v end
function DM:GetElapsedDuration() local d = durations[self] local v = math.max(0, W.now - d.start) return d.secret and UI.Secret(v) or v end
function DM:GetTotalDuration() local d = durations[self] return d.secret and UI.Secret(d.dur) or d.dur end
function DM:GetStartTime() local d = durations[self] return d.secret and UI.Secret(d.start) or d.start end
function DM:GetEndTime() local d = durations[self] return d.secret and UI.Secret(d.start + d.dur) or d.start + d.dur end
function DM:IsZero() local d = durations[self] return d.dur <= 0 or W.now >= d.start + d.dur end
function DM:HasSecretValues() return durations[self].secret or false end
function DM:EvaluateRemainingPercent(curve) local d = durations[self] local v = d.dur > 0 and math.max(0, (d.start + d.dur - W.now) / d.dur) or 0 return UI.Secret(v) end
function DM:EvaluateElapsedPercent(curve) local d = durations[self] local v = d.dur > 0 and math.min(1, (W.now - d.start) / d.dur) or 0 return UI.Secret(v) end
function W.duration(start, dur, secret)
	local o = setmetatable({}, durMT)
	durations[o] = { start = start or W.now, dur = dur or 0, secret = secret }
	return o
end
function W.durationInfo(o) return durations[o] end
function C_DurationUtil_CreateDuration() return W.duration(W.now, 0) end

---------------------------------------------------------------------------
-- Auras
---------------------------------------------------------------------------
local auraSeq = 0
function W.addAura(u, spellId, o)
	o = o or {}
	local s = spells[spellId] or spellId == W.BLAST_BUFF and { name = "Arcane Blast", icon = spells[400574] and spells[400574].icon }
		or { name = o.name or ("Aura " .. spellId), icon = 136243 }
	for _, a in ipairs(u.auras) do
		-- One buff of a kind on you; on others, yours and theirs are apart.
		if a.spellId == spellId and (u == P or (a.mine or false) == (o.mine ~= false)) then
			a.start = W.now
			a.duration = o.duration or (s.dur and s.dur / 1000) or a.duration
			if o.stack then a.stacks = math.min((a.stacks or 1) + 1, o.maxStacks or 99) elseif o.stacks then a.stacks = o.stacks end
			W.fireUnit("UNIT_AURA", u, { isFullUpdate = false, updatedAuraInstanceIDs = { a.id } })
			return a
		end
	end
	auraSeq = auraSeq + 1
	local a = {
		id = auraSeq, spellId = spellId, name = o.name or s.name, icon = o.icon or s.icon or 136243,
		start = W.now, duration = o.duration or (s.dur and s.dur / 1000) or 0, stacks = o.stacks or 1,
		harmful = o.harmful or false, mine = o.mine ~= false, dispellable = o.dispel ~= nil, dispelName = o.dispel,
		source = o.source or "player", kind = o.kind,
	}
	if a.duration > 1e5 then a.duration = 0 end
	table.insert(u.auras, a)
	W.fireUnit("UNIT_AURA", u, { isFullUpdate = false, addedAuras = { a } })
	return a
end
function W.removeAura(u, spellIdOrAura)
	for i = #u.auras, 1, -1 do
		local a = u.auras[i]
		if a == spellIdOrAura or a.spellId == spellIdOrAura or a.name == spellIdOrAura then
			table.remove(u.auras, i)
			W.fireUnit("UNIT_AURA", u, { isFullUpdate = false, removedAuraInstanceIDs = { a.id } })
		end
	end
end
function W.findAura(u, idOrName)
	for _, a in ipairs(u.auras) do if a.spellId == idOrName or a.name == idOrName then return a end end
end
function W.aurasOf(tok)
	local u = rawtype(tok) == "table" and tok or W.unit(tok)
	return u and u.auras or {}
end
local function expireAuras(u)
	for i = #u.auras, 1, -1 do
		local a = u.auras[i]
		if a.duration > 0 and W.now >= a.start + a.duration then
			table.remove(u.auras, i)
			W.fireUnit("UNIT_AURA", u, { isFullUpdate = false, removedAuraInstanceIDs = { a.id } })
			if a.kind == "sheep" then u.sheeped = false; log("world", u.name .. " is no longer polymorphed") end
			if a.kind == "root" then u.rooted = false end
		end
	end
end

---------------------------------------------------------------------------
-- Combat
---------------------------------------------------------------------------
local function enterCombat()
	if P.combat then return end
	P.combat = true
	-- As in the client: handlers of PLAYER_REGEN_DISABLED still run before
	-- the lockdown starts (the last chance to show/hide secure frames).
	if W.meterAbsorbs then W.meterAbsorbs = {} end -- (a new fight for the damage meter)
	W.fire("PLAYER_REGEN_DISABLED")
	P.lockdown = true
	log("world", "entered combat")
end
local function leaveCombatIfDone()
	if not P.combat then return end
	for _, u in pairs(W.units) do if u.alive and u.aggro then return end end
	P.combat = false
	P.lockdown = false
	W.fire("PLAYER_REGEN_ENABLED")
	log("world", "left combat")
end
W.leaveCombatIfDone = leaveCombatIfDone

function W.aggro(u)
	if not u.alive or u.aggro or not u.hostile then return end
	u.aggro = true
	u.threat = 3
	u.swingAt = W.now + 1
	enterCombat()
	W.fireUnit("UNIT_THREAT_SITUATION_UPDATE", u)
	W.fire("UNIT_THREAT_LIST_UPDATE", W.tokenOf(u) or "target")
	W.fire("UNIT_FLAGS", W.tokenOf(u) or "target")
end

local function xpFor(u)
	local diff = u.level - P.level
	local base = P.level * 5 + 45
	if diff < 0 then
		local grey = W.greyLevel(P.level)
		if u.level <= grey then return 0 end
		base = base * (1 + diff / 10)
	else base = base * (1 + 0.05 * diff) end
	if u.elite then base = base * 2 end
	return math.floor(base)
end
function W.greyLevel(l)
	if l <= 5 then return 0 elseif l <= 39 then return l - 5 - math.floor(l / 10) elseif l <= 59 then return l - 1 - math.floor(l / 5) end
	return l - 12
end

function W.gainXP(n, reason)
	if P.level >= 60 or n <= 0 then return end
	-- Only kills use rested XP. The pool is the stretch of the bar filled at
	-- the double rate, so the bonus takes twice its size out of it.
	local bonus = reason and math.min(math.floor(P.rested / 2), n) or 0
	P.rested = P.rested - 2 * bonus
	P.xp = P.xp + n + bonus
	if reason then
		local msg = bonus > 0 and ("%s dies, you gain %d experience. (+%d exp Rested bonus)"):format(reason, n + bonus, bonus)
			or ("%s dies, you gain %d experience."):format(reason, n)
		W.chatEvent("CHAT_MSG_COMBAT_XP_GAIN", msg)
	else
		W.chatEvent("CHAT_MSG_COMBAT_XP_GAIN", ("You gain %d experience."):format(n))
	end
	while P.level < 60 and P.xp >= W.xpMax() do
		P.xp = P.xp - W.xpMax()
		P.level = P.level + 1
		W.applyLevel()
		P.hp, P.mana = P.hpMax, P.manaMax
		W.fire("PLAYER_LEVEL_UP", P.level, 20, 30, 1, 1, 1, 1, 1)
		W.fire("UNIT_LEVEL", "player")
		W.chatEvent("CHAT_MSG_SYSTEM", "Congratulations, you have reached level " .. P.level .. "!")
		W.fire("SPELLS_CHANGED")
		log("world", "level up: " .. P.level)
	end
	W.fire("PLAYER_XP_UPDATE", "player")
	W.fire("UPDATE_EXHAUSTION")
end

function W.kill(u, byPlayer)
	if not u.alive then return end
	u.alive, u.hp, u.aggro = false, 0, false
	u.cast = nil
	u.diedAt = W.now
	u.auras = {}
	u.lootable = byPlayer ~= false and (u.loot ~= nil or (u.money or 0) > 0)
	W.fireUnit("UNIT_HEALTH", u)
	W.fireUnit("UNIT_FLAGS", u)
	log("world", u.name .. " dies")
	if byPlayer ~= false and u.hostile then
		W.gainXP(xpFor(u), u.name)
		if u.quest then W.questKill(u.quest) end
	end
	leaveCombatIfDone()
end

function W.damage(u, amount, school, crit)
	if not u.alive then return end
	amount = math.floor(amount)
	u.hp = math.max(0, u.hp - amount)
	u.tapped = true
	if u.sheeped then W.removeAura(u, "Polymorph"); u.sheeped = false; log("world", u.name .. ": polymorph broke (damage)") end
	W.aggro(u)
	W.fireUnit("UNIT_HEALTH", u)
	W.combatText(u, amount, crit, school)
	if u.hp <= 0 then W.kill(u, true) end
end
function W.combatText(u, amount, crit, school)
	W.floaters = W.floaters or {}
	table.insert(W.floaters, { guid = u.guid, text = tostring(amount) .. (crit and "!" or ""), crit = crit, school = school, at = W.now })
end

function W.damagePlayer(amount, from)
	if not P.alive then return end
	if W.findAura(P, "Ice Block") then return end
	-- (Ice Barrier takes a blow first.)
	local barrier = W.findAura(P, "Ice Barrier") or W.findAura(P, "Mana Shield")
	if barrier and (barrier.absorb or 0) > 0 then
		local take = math.min(barrier.absorb, amount)
		barrier.absorb = barrier.absorb - take
		amount = amount - take
		-- The game's combat text (damage left, absorbed) and the hit number on
		-- the portrait. W.noAbsorbAmount: it does not say how much.
		W.combatTextInfo = { amount, not W.noAbsorbAmount and take or nil }
		if W.meterAbsorbs then W.meterAbsorbs[barrier.spellId] = (W.meterAbsorbs[barrier.spellId] or 0) + take end
		if not W.noCombatText then W.fire("COMBAT_TEXT_UPDATE", "ABSORB") end
		W.fire("UNIT_COMBAT", "player", "WOUND", "ABSORB", UI.Secret(amount), 1)
		if barrier.absorb <= 0 then W.removeAura(P, barrier) end
		W.fire("UNIT_ABSORB_AMOUNT_CHANGED", "player")
	end
	P.hp = math.max(0, P.hp - math.floor(amount))
	W.fire("UNIT_HEALTH", "player")
	if P.cast and not P.cast.channel and amount > 0 then
		P.cast.endAt = P.cast.endAt + 0.5
		P.cast.pushback = (P.cast.pushback or 0) + 0.5
		W.fire("UNIT_SPELLCAST_DELAYED", "player", P.cast.guid, P.cast.id)
	end
	if P.hp <= 0 then
		P.alive = false
		W.stopCast("INTERRUPTED")
		W.fire("PLAYER_DEAD")
		log("world", "you died")
		for _, u in pairs(W.units) do u.aggro = false end
		leaveCombatIfDone()
	end
end

---------------------------------------------------------------------------
-- Casting
---------------------------------------------------------------------------
local castSeq = 0
local SCHOOL = { [6] = "frost", [8] = "fire", [237] = "arcane" }
-- Base damage per rank-1 cast at level 1, scaled by spell level.
local DAMAGE = {
	Frostbolt = 18, Fireball = 16, ["Fire Blast"] = 27, ["Arcane Missiles"] = 26, Scorch = 30, Pyroblast = 60, ["Ice Lance"] = 14,
	["Arcane Explosion"] = 30, ["Cone of Cold"] = 40, Blizzard = 25, Flamestrike = 50, ["Frost Nova"] = 20, ["Blast Wave"] = 40,
	["Arcane Blast"] = 35, ["Arcane Wrath"] = 45, ["Frostfire Bolt"] = 34, Shoot = 15,
}
local AOE = { ["Arcane Explosion"] = 10, ["Frost Nova"] = 10, ["Cone of Cold"] = 10, ["Blast Wave"] = 10, Blizzard = 8, Flamestrike = 8 }
local CHANNEL = { ["Arcane Missiles"] = 5, Evocation = 4, Blizzard = 8 }
local SELF = { ["Arcane Intellect"] = 1, ["Frost Armor"] = 1, ["Ice Armor"] = 1, ["Mage Armor"] = 1, ["Ice Barrier"] = 1, ["Ice Block"] = 1,
	["Mana Shield"] = 1, ["Fire Ward"] = 1, ["Frost Ward"] = 1, Evocation = 1, ["Cold Snap"] = 1, ["Presence of Mind"] = 1, ["Arcane Power"] = 1,
	Combustion = 1, Blink = 1, ["Conjure Water"] = 1, ["Conjure Food"] = 1, ["Conjure Mana Agate"] = 1, ["Conjure Mana Jade"] = 1,
	["Conjure Mana Citrine"] = 1, ["Conjure Mana Ruby"] = 1, ["Slow Fall"] = 1, ["Dampen Magic"] = 1, ["Amplify Magic"] = 1, ["Arcane Brilliance"] = 1,
	Cannibalize = 1, ["Will of the Forsaken"] = 1, ["Arcane Explosion"] = 1, ["Frost Nova"] = 1, ["Cone of Cold"] = 1, ["Blast Wave"] = 1,
	["Teleport: Undercity"] = 1, ["Teleport: Orgrimmar"] = 1, ["Teleport: Thunder Bluff"] = 1, Study = 1, ["Comprehend Scroll"] = 1 }
W.SELF_SPELLS = SELF
W.AOE = AOE

function W.spellCost(s)
	if not s then return 0 end
	if W.findAura(P, "Clearcasting") and (s.cost or s.costPct) then return 0 end
	if s.name == "Arcane Missiles" and W.findAura(P, "Missile Barrage") then return 0 end
	local power = W.findAura(P, "Arcane Power") and 1.3 or 1
	-- Arcane Blast: a share of base mana, and +100% per stack.
	if s.name == "Arcane Blast" then
		local a = W.findAura(P, "Arcane Blast")
		return math.floor((s.cost or (P.manaMax * (s.costPct or 0) / 400)) * (1 + (a and a.stacks or 0)) * power)
	end
	return math.floor((s.cost or (s.costPct and P.manaMax * s.costPct / 100) or 0) * power)
end
function W.castTime(s)
	if not s or not s.cast then return 0 end
	if W.findAura(P, "Presence of Mind") then return 0 end
	local t = s.cast / 1000
	if s.name == "Pyroblast" then
		local hs = W.findAura(P, "Heating Up")
		t = t * (1 - 0.25 * math.min(3, hs and hs.stacks or 0))
	end
	if s.name == "Frostbolt" and W.findAura(P, "Fingers of Frost") then t = t * 0.6 end
	return t
end
function W.cdLeft(id)
	local c = P.cds[id]
	if not c then return 0, 0, 0 end
	local left = c.start + c.dur - W.now
	if left <= 0 then P.cds[id] = nil return 0, 0, 0 end
	return left, c.start, c.dur
end
-- Cooldowns are shared by every rank of a spell.
local function startCD(s, dur)
	for _, id in ipairs(byName[s.name] or { s.id }) do P.cds[id] = { start = W.now, dur = dur } end
end
local function failCast(s, reason)
	W.fire("UNIT_SPELLCAST_FAILED", "player", "Cast-0", s and s.id or 0)
	W.fire("UI_ERROR_MESSAGE", 0, reason)
	if UIErrorsFrame then UIErrorsFrame:AddMessage(reason, 1, 0.1, 0.1) end
	log("cast", "failed: " .. (s and s.name or "?") .. " (" .. reason .. ")")
	W.lastFail = reason
	return false, reason
end

function W.inRange(s, u)
	if not u or u == P then return true end
	local r = s.range or 5
	if r >= 50000 or r == 0 then return true end
	return u.dist <= r + 0.5
end

-- The player casts a spell (by ID, name, or "Name(Rank N)").
function W.cast(spell, unitTok)
	local s = W.spell(spell)
	if not s then return failCast(nil, "Unknown spell") end
	if not W.knows(s.id) then return failCast(s, "You don't know that spell") end
	if not P.alive then return failCast(s, "You are dead") end
	if P.onTaxi then return failCast(s, "You can't do that while in flight") end
	if P.cast then return failCast(s, "Another action is in progress") end
	if W.now < P.gcdEnd and (s.gcd or 0) > 0 then return failCast(s, "Spell is not ready yet.") end
	if W.cdLeft(s.id) > 0 then return failCast(s, "Spell is not ready yet.") end
	local cost = W.spellCost(s)
	if P.mana < cost then return failCast(s, "Not enough mana") end
	local target
	if not SELF[s.name] then
		target = unitTok and W.unit(unitTok) or W.unit("target")
		if not target then return failCast(s, "You have no target.") end
		if target ~= P and not target.alive then return failCast(s, "Invalid target") end
		if target ~= P and target.hostile == false and DAMAGE[s.name] then return failCast(s, "Invalid target") end
		if not W.inRange(s, target) then return failCast(s, "Out of range.") end
	end
	local ct = W.castTime(s)
	if ct > 0 and P.moving then return failCast(s, "Can't do that while moving") end
	castSeq = castSeq + 1
	local guid = ("Cast-3-4455-0-10-%d-%010X"):format(s.id, castSeq)
	if (s.gcd or 0) > 0 then P.gcdEnd = W.now + s.gcd / 1000 end
	W.fire("UNIT_SPELLCAST_SENT", "player", target and target.name or "", guid, s.id)
	local chan = CHANNEL[s.name]
	if chan then
		P.mana = P.mana - cost
		-- Missile Barrage: free, in half the time, and used up as it starts.
		local step = 1
		if s.name == "Arcane Missiles" and W.findAura(P, "Missile Barrage") then
			step, chan = 0.5, chan / 2
			W.removeAura(P, "Missile Barrage")
		end
		P.cast = { id = s.id, s = s, guid = guid, start = W.now, endAt = W.now + chan, channel = true, target = target, nextTick = W.now + step, step = step }
		W.fire("UNIT_SPELLCAST_CHANNEL_START", "player", guid, s.id)
		W.fire("UNIT_POWER_UPDATE", "player", "MANA")
		log("cast", "channel " .. s.name)
		return true
	end
	if ct > 0 then
		P.cast = { id = s.id, s = s, guid = guid, start = W.now, endAt = W.now + ct, target = target, cost = cost }
		W.fire("UNIT_SPELLCAST_START", "player", guid, s.id)
		log("cast", "start " .. s.name .. (s.rank and (" (Rank " .. s.rank .. ")") or "") .. (" %.1fs"):format(ct))
		return true
	end
	P.mana = P.mana - cost
	W.fire("UNIT_POWER_UPDATE", "player", "MANA")
	if W.findAura(P, "Presence of Mind") and s.cast then W.removeAura(P, "Presence of Mind") end
	W.finishCast(s, target, guid)
	return true
end

function W.stopCast(reason)
	local c = P.cast
	if not c then return end
	P.cast = nil
	if c.channel then W.fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", c.guid, c.id)
	else
		if reason == "INTERRUPTED" then W.fire("UNIT_SPELLCAST_INTERRUPTED", "player", c.guid, c.id) end
		W.fire("UNIT_SPELLCAST_STOP", "player", c.guid, c.id)
	end
	log("cast", "stopped " .. c.s.name .. " (" .. (reason or "stop") .. ")")
end

local function proc(id, chance, o)
	if spells[id] and not P.noProcs and math.random() < chance then
		W.addAura(P, id, o)
		W.fire("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", id)
		log("proc", spells[id].name)
		return true
	end
end

function W.finishCast(s, target, guid)
	local name = s.name
	W.fire("UNIT_SPELLCAST_SUCCEEDED", "player", guid, s.id)
	log("cast", "cast " .. name .. (target and target ~= P and (" on " .. target.name) or ""))
	if s.cd then startCD(s, s.cd / 1000) end
	W.fire("SPELL_UPDATE_COOLDOWN")
	W.fire("ACTIONBAR_UPDATE_COOLDOWN")
	-- Consumed procs.
	if DAMAGE[name] and W.findAura(P, "Clearcasting") and s.cost then W.removeAura(P, "Clearcasting") end
	if name == "Pyroblast" then W.removeAura(P, "Heating Up") end
	if name == "Ice Lance" then W.removeAura(P, "Fingers of Frost") end
	local mult = 1 + (s.level or 1) * 0.12
	local crit = math.random() < 0.12
	local dmg = DAMAGE[name] and DAMAGE[name] * mult * (crit and 1.5 or 1)
	if name == "Ice Lance" and target and (target.rooted or W.findAura(P, "Fingers of Frost")) then dmg = dmg * 3 end
	if AOE[name] then
		for _, u in pairs(W.units) do
			if u.alive and u.hostile and u.dist <= AOE[name] + 1 then
				if name == "Frost Nova" then
					u.rooted = true
					W.addAura(u, s.id, { harmful = true, duration = 8, kind = "root" })
				elseif name == "Cone of Cold" then
					W.addAura(u, s.id, { harmful = true, duration = 8, kind = "slow" })
				end
				W.damage(u, dmg * (0.85 + math.random() * 0.3), SCHOOL[s.line], crit)
			end
		end
	elseif dmg and target and target ~= P then
		W.damage(target, dmg * (0.85 + math.random() * 0.3), SCHOOL[s.line], crit)
		if name == "Frostbolt" and target.alive then W.addAura(target, s.id, { harmful = true, kind = "slow" }) end
		if name == "Fireball" and target.alive then W.addAura(target, s.id, { harmful = true, duration = 8, kind = "dot" }) end
	end
	-- Utility.
	if name == "Polymorph" or name == "Polymorph: Cow" then
		-- It stays on your threat list and in combat, as in the game.
		W.aggro(target)
		target.sheeped = true
		target.cast = nil
		W.addAura(target, s.id, { harmful = true, kind = "sheep" })
	elseif name == "Counterspell" then
		if target.cast and target.interruptible then
			local c = target.cast
			target.cast = nil
			W.fireUnit("UNIT_SPELLCAST_INTERRUPTED", target, c.guid, c.id)
			W.fireUnit("UNIT_SPELLCAST_STOP", target, c.guid, c.id)
		end
		W.aggro(target)
	elseif name == "Arcane Intellect" or name == "Arcane Brilliance" then W.addAura(P, s.id, { duration = 1800 })
	elseif name == "Frost Armor" or name == "Ice Armor" or name == "Mage Armor" then
		for _, n in ipairs({ "Frost Armor", "Ice Armor", "Mage Armor" }) do if n ~= name then W.removeAura(P, n) end end
		W.addAura(P, s.id, { duration = 1800 })
	elseif name == "Ice Barrier" or name == "Mana Shield" then
		local a = W.addAura(P, s.id, { duration = 60 })
		a.absorb = 100 + P.level * 12
		a.absorbMax = a.absorb
		W.fire("UNIT_ABSORB_AMOUNT_CHANGED", "player")
	elseif name == "Ice Block" then W.addAura(P, s.id, { duration = 10 })
	elseif name == "Fire Ward" or name == "Frost Ward" or name == "Dampen Magic" or name == "Amplify Magic" or name == "Slow Fall" then W.addAura(P, s.id)
	elseif name == "Presence of Mind" or name == "Arcane Power" or name == "Combustion" then W.addAura(P, s.id, { duration = name == "Arcane Power" and 15 or 0 })
	elseif name == "Cold Snap" then
		for id in pairs(P.cds) do if spells[id] and spells[id].line == 6 then P.cds[id] = nil end end
		W.fire("SPELL_UPDATE_COOLDOWN")
	elseif name == "Blink" then
		for _, u in pairs(W.units) do u.dist = u.dist + 20 end
		W.updatePlates()
	elseif name == "Evocation" then -- handled by the channel ticks
	elseif name:find("^Conjure") then
		local CONJ = { ["Conjure Water"] = { 5350, 2288, 2136, 3772, 8077, 8078, 8079 }, ["Conjure Food"] = { 5349, 1113, 1114, 1487, 8075, 8076 },
			["Conjure Mana Agate"] = { 5514 }, ["Conjure Mana Jade"] = { 5513 }, ["Conjure Mana Citrine"] = { 8007 }, ["Conjure Mana Ruby"] = { 8008 } }
		local list = CONJ[name] or {}
		local id = list[math.min(#list, s.rank or 1)]
		if id then W.addItem(id, name:find("Mana") and 1 or (s.rank and s.rank >= 3 and 20 or 10)) end
	elseif name == "Cannibalize" then W.addAura(P, s.id, { duration = 10 })
	end
	-- Procs (Forever talents).
	if DAMAGE[name] and P.talents[1] >= 6 and s.cost then proc(12536, 0.10) end
	if name == "Frostbolt" and P.talents[3] >= 16 then proc(400669, 0.15, { stacks = 2 }) end
	if P.talents[1] >= 6 then
		if name == "Arcane Blast" then proc(400589, 0.4)
		elseif name == "Frostbolt" or name == "Fireball" or name == "Frostfire Bolt" or name == "Arcane Wrath" then proc(400589, 0.2) end
	end
	-- Heating Up: Fire Blast always adds a stack, and a
	-- second one on a critical hit; Fireball and Scorch only on one.
	if P.talents[2] >= 16 then
		local up = { stack = true, maxStacks = 3, duration = 20 }
		if name == "Fire Blast" then W.addAura(P, 400625, up) if crit and not P.noProcs then W.addAura(P, 400625, up) end
		elseif (name == "Fireball" or name == "Scorch") and crit and not P.noProcs then W.addAura(P, 400625, up) end
	end
	-- Arcane Blast: four stacks at most, all gone 18 s after the first.
	if name == "Arcane Blast" then
		local a = W.findAura(P, W.BLAST_BUFF)
		if a then W.addAura(P, W.BLAST_BUFF, { stack = true, maxStacks = 4, duration = a.start + a.duration - W.now })
		else W.addAura(P, W.BLAST_BUFF, { duration = 18 }) end
	end
	W.fire("SPELL_UPDATE_USABLE")
	W.fire("UNIT_POWER_UPDATE", "player", "MANA")
	if W.findAura(P, "Presence of Mind") and s.cast and name ~= "Presence of Mind" then W.removeAura(P, "Presence of Mind") end
end

---------------------------------------------------------------------------
-- Bags, money, loot
---------------------------------------------------------------------------
function W.addItem(id, count, quiet, pushed)
	local it = W.item(id)
	if not it then return false end
	count = count or 1
	local left = count
	for b = 0, 4 do
		for s = 1, P.bagSize[b] do
			local slot = P.bags[b][s]
			if slot and slot.id == id and slot.count < it.stack then
				local add = math.min(left, it.stack - slot.count)
				slot.count = slot.count + add
				left = left - add
			end
			if left == 0 then break end
		end
		if left == 0 then break end
	end
	for b = 0, 4 do
		for s = 1, P.bagSize[b] do
			if left > 0 and not P.bags[b][s] then
				local add = math.min(left, it.stack)
				P.bags[b][s] = { id = id, count = add }
				left = left - add
			end
		end
	end
	if left > 0 then
		W.fire("UI_ERROR_MESSAGE", 0, "Inventory is full.")
		if UIErrorsFrame then UIErrorsFrame:AddMessage("Inventory is full.", 1, 0.1, 0.1) end
		return false
	end
	if not quiet then
		local fmt = pushed and (count > 1 and LOOT_ITEM_PUSHED_SELF_MULTIPLE or LOOT_ITEM_PUSHED_SELF) or (count > 1 and LOOT_ITEM_SELF_MULTIPLE or LOOT_ITEM_SELF)
		W.chatEvent("CHAT_MSG_LOOT", fmt:format(it.link, count))
	end
	W.fire("BAG_UPDATE", 0)
	W.fire("BAG_UPDATE_DELAYED")
	W.fire("ITEM_COUNT_CHANGED", id)
	return true
end
function W.itemCount(id)
	local n = 0
	for b = 0, 4 do for s = 1, P.bagSize[b] do local x = P.bags[b][s] if x and x.id == id then n = n + x.count end end end
	return n
end
function W.removeItem(id, count)
	count = count or 1
	for b = 4, 0, -1 do
		for s = P.bagSize[b], 1, -1 do
			local x = P.bags[b][s]
			if x and x.id == id and count > 0 then
				local take = math.min(count, x.count)
				x.count = x.count - take
				count = count - take
				if x.count == 0 then P.bags[b][s] = nil end
			end
		end
	end
	W.fire("BAG_UPDATE", 0)
	W.fire("BAG_UPDATE_DELAYED")
end
function W.bagItem(b, s) local x = P.bags[b] and P.bags[b][s] return x and W.item(x.id) end
function W.freeSlots()
	local n = 0
	for b = 0, 4 do for s = 1, P.bagSize[b] do if not P.bags[b][s] then n = n + 1 end end end
	return n
end

function W.coinText(c)
	local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
	local t = {}
	if g > 0 then t[#t + 1] = g .. " Gold" end
	if s > 0 then t[#t + 1] = s .. " Silver" end
	if cp > 0 or #t == 0 then t[#t + 1] = cp .. " Copper" end
	return table.concat(t, ", ")
end
function W.addMoney(c, why)
	P.money = math.max(0, P.money + c)
	if why == "loot" then W.chatEvent("CHAT_MSG_MONEY", "You loot " .. W.coinText(c)) end
	W.fire("PLAYER_MONEY")
end

W.loot = nil -- open loot window: { unit = u, slots = { {id=, count=} | {money=} } }
function W.openLoot(u)
	if not u or u.alive or not u.lootable then return false end
	local slots = {}
	if (u.money or 0) > 0 then slots[#slots + 1] = { money = u.money } end
	for _, l in ipairs(u.loot or {}) do slots[#slots + 1] = { id = l[1], count = l[2] or 1 } end
	W.loot = { unit = u, slots = slots }
	local auto = (C_CVar.GetCVar("autoLootDefault") == "1") ~= SIMHOST_KEYS.shift
	-- What an add-on takes on these events goes to the server first: the
	-- slots empty after both of them, as in the game.
	W.lootAsked = {}
	W.fire("LOOT_READY", auto)
	W.fire("LOOT_OPENED", auto, false)
	local asked = W.lootAsked
	W.lootAsked = nil
	for _, i in ipairs(asked) do W.lootSlot(i) end
	if auto then
		for i = 1, #slots do if W.loot and W.loot.slots[i] then W.lootSlot(i) end end
	end
	log("loot", "opened loot of " .. u.name .. " (" .. #slots .. " slots)")
	return true
end
function W.lootSlot(i)
	local L = W.loot
	if not L then return end
	local s = L.slots[i]
	if not s or s.taken then return end
	if s.money then
		s.taken = true
		W.addMoney(s.money, "loot")
	else
		if not W.addItem(s.id, s.count) then return end
		s.taken = true
	end
	W.fire("LOOT_SLOT_CLEARED", i)
	local left = 0
	for _, x in ipairs(L.slots) do if not x.taken then left = left + 1 end end
	if left == 0 then W.closeLoot() end
end
function W.closeLoot()
	local L = W.loot
	if not L then return end
	local all = true
	for _, x in ipairs(L.slots) do if not x.taken then all = false end end
	if all then L.unit.lootable = false end
	W.loot = nil
	W.fire("LOOT_CLOSED")
end
function W.lootSlotInfo(i) return W.loot and W.loot.slots[i] end
W.lootSlot_ = W.lootSlot

---------------------------------------------------------------------------
-- Quests
---------------------------------------------------------------------------
W.questDB = {}
function W.quest(id) return W.questDB[id] end
function W.questKill(qid)
	local q = P.quests[qid]
	if not q then return end
	q.have = math.min(q.need or 1, (q.have or 0) + 1)
	local qd = W.questDB[qid]
	W.chatEvent("CHAT_MSG_SYSTEM", ("%s slain: %d/%d"):format(qd and qd.target or "Enemy", q.have, q.need or 1))
	if q.have >= (q.need or 1) then q.complete = true end
	W.fire("QUEST_LOG_UPDATE")
	W.fire("UNIT_QUEST_LOG_CHANGED", "player")
end

---------------------------------------------------------------------------
-- Chat events
---------------------------------------------------------------------------
function W.chatEvent(event, text, sender, guid)
	W.fire(event, text, sender or "", "", "", sender or "", "", 0, 0, "", 0, 0, guid or "")
	local colors = { CHAT_MSG_LOOT = { 0, 0.67, 0 }, CHAT_MSG_MONEY = { 1, 1, 0 }, CHAT_MSG_COMBAT_XP_GAIN = { 0.44, 0.44, 1 },
		CHAT_MSG_SYSTEM = { 1, 1, 0 }, CHAT_MSG_SKILL = { 0.33, 0.33, 1 }, CHAT_MSG_PARTY = { 0.67, 0.67, 1 }, CHAT_MSG_WHISPER = { 1, 0.5, 1 } }
	local c = colors[event] or { 1, 1, 1 }
	UI.chatAdd((sender and sender ~= "" and ("[" .. sender .. "]: ") or "") .. text, c[1], c[2], c[3])
end

---------------------------------------------------------------------------
-- Nameplates and screen positions
---------------------------------------------------------------------------
-- Player stands at the bottom middle; the camera looks over their
-- shoulder. Creatures at (dist, angle) map to the screen like this.
function W.project(dist, angle)
	local z = dist * math.cos(angle)
	local lateral = dist * math.sin(angle)
	local f = 620 / (math.max(z, -8) + 14)
	local x = UI.W / 2 + lateral * f
	local y = 250 + 6200 / (math.max(z, -8) + 14) -- ground, from the top
	return x, y, f
end
local plateFrames = {}
local MAX_PLATE_DIST = 41
function W.platesShown() return C_CVar.GetCVar("nameplateShowEnemies") == "1" end
function W.updatePlates()
	-- Which units have a plate: alive, in range, hostile plates on.
	local want = {}
	for _, u in pairs(W.units) do
		local show = u.alive and u.dist <= MAX_PLATE_DIST and u.kind == "mob" and ((u.hostile and W.platesShown()) or (not u.hostile and C_CVar.GetCVar("nameplateShowFriends") == "1"))
		if u.node then show = false end
		if show then want[u.guid] = true end
	end
	for guid, idx in pairs(W.plates) do
		local u = W.units[guid]
		if not want[guid] or not u then W.releasePlate(u or { guid = guid }) end
	end
	local list = {}
	for guid in pairs(want) do if not W.plates[guid] then list[#list + 1] = W.units[guid] end end
	table.sort(list, function(a, b) return a.dist < b.dist end)
	for _, u in ipairs(list) do W.assignPlate(u) end
end
function W.assignPlate(u)
	local used = {}
	for _, i in pairs(W.plates) do used[i] = true end
	local i = 1
	while used[i] do i = i + 1 end
	W.plates[u.guid] = i
	local tok = "nameplate" .. i
	W.setToken(tok, u.guid)
	local plate = W.plateFrame(i)
	ST[plate].unit = tok
	plate:Show()
	W.takeUnitFrame(plate)
	W.syncPlate(plate, u)
	W.fire("NAME_PLATE_UNIT_ADDED", tok)
end
function W.releasePlate(u)
	local i = u and W.plates[u.guid]
	if not i then return end
	local tok = "nameplate" .. i
	if plateFrames[i] then W.returnUnitFrame(plateFrames[i]) end
	W.fire("NAME_PLATE_UNIT_REMOVED", tok)
	W.plates[u.guid] = nil
	W.setToken(tok, nil)
	local plate = plateFrames[i]
	if plate then plate:Hide() end
end
function W.plateFor(tok)
	local i = tonumber(tostring(tok):match("^nameplate(%d+)$"))
	if not i then
		local u = W.unit(tok)
		i = u and W.plates[u.guid]
	end
	if not i or not W.tokens["nameplate" .. i] then return nil end
	return plateFrames[i]
end
W.plateFrames = plateFrames
function W.refreshPlateAlphas()
	-- Blizzard's plate code re-applies alpha on target changes; the addon
	-- hooks this to keep its hidden plates hidden.
	for i, plate in pairs(plateFrames) do
		if plate:IsShown() and plate.UnitFrame then plate.UnitFrame:SetAlpha(1) end
	end
end

---------------------------------------------------------------------------
-- Ticking
---------------------------------------------------------------------------
local lastRegen = 0
function W.tickUnits(dt)
	-- Player cast progress.
	local c = P.cast
	if c then
		if c.channel then
			if W.now >= c.nextTick then
				c.nextTick = c.nextTick + (c.step or 1)
				if c.s.name == "Evocation" then P.mana = math.min(P.manaMax, P.mana + P.manaMax * 0.15); W.fire("UNIT_POWER_UPDATE", "player", "MANA")
				elseif c.s.name == "Arcane Missiles" and c.target and c.target.alive then W.damage(c.target, (DAMAGE["Arcane Missiles"] * (1 + (c.s.level or 1) * 0.12)) / 5, "arcane")
				elseif c.s.name == "Blizzard" then
					for _, u in pairs(W.units) do if u.alive and u.hostile and u.dist <= 10 then W.damage(u, 12 + (c.s.level or 1) * 2, "frost") end end
				end
			end
			if W.now >= c.endAt or (c.target and c.target ~= P and not c.target.alive and c.s.name == "Arcane Missiles") then
				P.cast = nil
				W.fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", c.guid, c.id)
				W.finishCast(c.s, c.target, c.guid)
			end
		elseif W.now >= c.endAt and c.onDone then
			P.cast = nil
			c.onDone()
		elseif W.now >= c.endAt then
			P.cast = nil
			if c.target and c.target ~= P and (not c.target.alive or not W.inRange(c.s, c.target)) then
				W.fire("UNIT_SPELLCAST_FAILED", "player", c.guid, c.id)
				W.fire("UNIT_SPELLCAST_STOP", "player", c.guid, c.id)
			else
				P.mana = math.max(0, P.mana - (c.cost or 0))
				W.fire("UNIT_SPELLCAST_STOP", "player", c.guid, c.id)
				W.finishCast(c.s, c.target, c.guid)
			end
		end
	end
	expireAuras(P)
	-- Creatures.
	for _, u in pairs(W.units) do
		expireAuras(u)
		if u.alive and u.hostile then
			if not u.aggro and u.aggroRange and P.alive and u.dist <= u.aggroRange and not u.sheeped then W.aggro(u) end
			if u.aggro and P.alive and not u.sheeped then
				-- Close in, then swing.
				local reach = u.caster and 28 or 4.5
				if u.dist > reach and not u.rooted and not u.cast then
					u.dist = math.max(reach, u.dist - u.speed * dt * (W.findAura(u, "Cone of Cold") and 0.5 or 1) * (W.findAura(u, "Frostbolt") and 0.6 or 1))
				end
				if u.dist <= reach + 0.5 and not u.cast and not u.caster then
					if W.now >= (u.swingAt or 0) then
						u.swingAt = W.now + u.swing
						W.damagePlayer(u.damage * (0.8 + math.random() * 0.4), u)
					end
				end
				-- Casters (and some melee) cast.
				if u.casts and not u.cast and W.now >= u.nextCast then
					local sid = u.casts[math.random(#u.casts)]
					local sp = spells[sid] or { name = "Shadow Bolt", cast = 2500, icon = 136197 }
					castSeq = castSeq + 1
					u.cast = { id = sid, s = sp, guid = ("Cast-3-4455-0-10-%d-%010X"):format(sid, castSeq), start = W.now, endAt = W.now + (sp.cast or 2500) / 1000 }
					u.nextCast = W.now + u.castEvery
					W.fireUnit("UNIT_SPELLCAST_START", u, u.cast.guid, sid)
					if not u.interruptible then W.fireUnit("UNIT_SPELLCAST_NOT_INTERRUPTIBLE", u) end
				end
				if u.cast and W.now >= u.cast.endAt then
					local cc = u.cast
					u.cast = nil
					W.fireUnit("UNIT_SPELLCAST_STOP", u, cc.guid, cc.id)
					W.fireUnit("UNIT_SPELLCAST_SUCCEEDED", u, cc.guid, cc.id)
					if cc.s.name ~= "Heal" and cc.s.name ~= "Lesser Heal" then W.damagePlayer(u.damage * 1.6, u)
					else u.hp = math.min(u.hpMax, u.hp + u.hpMax * 0.25); W.fireUnit("UNIT_HEALTH", u) end
				end
			end
		end
		-- Corpses fade after a while (or once looted).
		if not u.alive and u.diedAt and ((not u.lootable and W.now - u.diedAt > 8) or W.now - u.diedAt > 180) and u.kind == "mob" then
			W.removeUnit(u)
		end
	end
	-- Regen out of combat (and the drinking buff).
	if W.now - lastRegen >= 2 then
		lastRegen = W.now
		if P.alive then
			local drinking = W.findAura(P, "Drink")
			local inCombat = P.combat
			local mana = inCombat and P.level * 0.3 or P.level * 1.5
			if drinking then mana = mana + P.manaMax * 0.08 end
			local hp = inCombat and 0 or P.level * 1.2 + (W.findAura(P, "Food") and P.hpMax * 0.08 or 0)
			if W.findAura(P, "Cannibalize") then hp = hp + P.hpMax * 0.07 end
			if P.mana < P.manaMax then P.mana = math.min(P.manaMax, P.mana + mana); W.fire("UNIT_POWER_UPDATE", "player", "MANA") end
			if hp > 0 and P.hp < P.hpMax then P.hp = math.min(P.hpMax, P.hp + hp); W.fire("UNIT_HEALTH", "player") end
		end
	end
	if P.moving then
		for _, u in pairs(W.units) do
			-- Moving forward brings what is ahead closer.
			local z = u.dist * math.cos(u.angle) - 7 * dt * (P.movingDir or 1)
			local lat = u.dist * math.sin(u.angle)
			u.dist = math.max(1, math.sqrt(z * z + lat * lat))
			u.angle = math.atan2(lat, z)
		end
		if P.cast and not P.cast.channel then W.stopCast("INTERRUPTED") end
		if P.cast and P.cast.channel then W.stopCast("INTERRUPTED") end
	end
	if P.onTaxi and W.now >= P.onTaxi.arrive then
		local dest = P.onTaxi.dest
		P.onTaxi = nil
		W.fire("PLAYER_CONTROL_GAINED")
		W.setZone(dest)
		log("world", "landed in " .. dest)
	end
	W.updatePlates()
end

---------------------------------------------------------------------------
-- Zones
---------------------------------------------------------------------------
W.zone = { name = "Hillsbrad Foothills", sub = "Southshore", instance = nil, mapID = 1424 }
function W.setZone(name, sub, instance)
	W.zone.name = name
	W.zone.sub = sub or ""
	W.zone.instance = instance
	W.fire("ZONE_CHANGED_NEW_AREA")
	W.fire("ZONE_CHANGED")
	if instance then W.fire("PLAYER_ENTERING_WORLD", false, false) end
	log("world", "zone: " .. name .. (instance and (" (" .. instance.type .. ")") or ""))
end

---------------------------------------------------------------------------
-- The driver for RegisterStateDriver visibility.
---------------------------------------------------------------------------
function W.evalDriver(frame)
	local d = ST[frame].stateDriver
	if not d or d[1] ~= "visibility" then return end
	local function cond(c)
		if c == "group" then return P.group and true or false end
		if c == "combat" then return P.combat end
		if c == "nocombat" then return not P.combat end
		local tok = c:match("^@([%w]+),exists$")
		if tok then return W.unit(tok) ~= nil end
		return false
	end
	for clause in (d[2] .. ";"):gmatch("([^;]*);") do
		local conds, action = clause:match("^%s*(.-)%s*(%a+)%s*$")
		if action then
			local ok = true
			for c in (conds or ""):gmatch("%[([^%]]*)%]") do if not cond(c) then ok = false end end
			if ok then
				local st = ST[frame]
				local was = st.protected
				st.protected = false -- secure code may toggle it
				if action == "show" then frame:Show() else frame:Hide() end
				st.protected = was
				return
			end
		end
	end
end
function W.evalDrivers()
	for _, f in ipairs(UI.frames) do if ST[f].stateDriver then W.evalDriver(f) end end
end

-- A click on a secure action button casts what its attributes say.
function W.secureClick(f, button)
	local function attr(k)
		local st = ST[f]
		local a = st.attr or {}
		local mod = (SIMHOST_KEYS.shift and "shift-" or "") .. (SIMHOST_KEYS.ctrl and "ctrl-" or "") .. (SIMHOST_KEYS.alt and "alt-" or "")
		local b = button == "RightButton" and "2" or "1"
		return a[mod .. k .. b] or a[mod .. k] or a[k .. b] or a[k] or a["*" .. k .. b] or a["*" .. k]
	end
	local kind = attr("type")
	if kind == "spell" then
		local sp = attr("spell")
		log("click", "secure button casts " .. tostring(sp))
		W.cast(sp, attr("unit"))
	elseif kind == "macro" then
		local text = attr("macrotext") or ""
		log("click", "secure button macro: " .. text:gsub("\n", " / "))
		W.runMacro(text)
	elseif kind == "item" then
		local it = attr("item")
		log("click", "secure button uses item " .. tostring(it))
		W.useItem(it)
	elseif kind == "click" then
		log("click", "secure button clicks a button of the game")
		local b = attr("clickbutton")
		if b and b.Click then b:Click() end
	elseif kind == "target" then
		local u = W.unit(attr("unit"))
		if u then W.target(u) end
	elseif kind == "focus" then
		W.setFocus(W.unit(attr("unit")))
	elseif kind then
		log("click", "secure button type " .. tostring(kind))
	end
end
-- Macro conditions: [@unit,harm,nodead,exists,dead,combat,nocombat].
-- Returns whether the clause holds and the unit it names (nil: the
-- command's default).
local function macroCond(rest)
	local cond = rest:match("^%s*%[([^%]]*)%]")
	if not cond then return true, nil end
	local unit
	local ok = true
	for part in cond:gmatch("[^,]+") do
		part = part:gsub("^%s+", ""):gsub("%s+$", "")
		local at = part:match("^@(%w+)$") or part:match("^target=(%w+)$")
		if at then unit = at end
	end
	local u = W.unit(unit or "target")
	for part in cond:gmatch("[^,]+") do
		part = part:gsub("^%s+", ""):gsub("%s+$", "")
		if part == "harm" then ok = ok and u ~= nil and u ~= P and u.hostile ~= false
		elseif part == "help" then ok = ok and u ~= nil and (u == P or u.hostile == false)
		elseif part == "nodead" then ok = ok and u ~= nil and u.alive ~= false
		elseif part == "dead" then ok = ok and u ~= nil and u.alive == false
		elseif part == "exists" then ok = ok and u ~= nil
		elseif part == "combat" then ok = ok and P.combat == true
		elseif part == "nocombat" then ok = ok and not P.combat
		end
	end
	return ok, unit
end
-- What a macro shows on its button: what stands after #showtooltip, else the
-- spell or item of its first line that holds now.
function W.macroShows(m)
	local function what(x)
		local id = W.linkID(x)
		if id then return items[id] and "item", id end
		id = W.highest(x)
		if id then return "spell", id end
		for iid, it in pairs(items) do if it.name == x then return "item", iid end end
	end
	local named = m.body:match("^#showtooltip[ \t]+([^\n]+)")
	if named then return what(named) end
	if not m.body:find("^#show") then return nil end
	for line in (m.body .. "\n"):gmatch("([^\n]*)\n") do
		local cmd, rest = line:match("^/(%a+)%s*(.*)$")
		if (cmd == "cast" or cmd == "use") and macroCond(rest) then
			local kind, id = what((rest:gsub("%b[]", ""):gsub("^%s+", ""):gsub("%s+$", "")))
			if kind then return kind, id end
		end
	end
end
function W.runMacro(text)
	for line in (text .. "\n"):gmatch("([^\n]*)\n") do
		local cmd, rest = line:match("^/(%a+)%s*(.*)$")
		local holds, unit = macroCond(rest or "")
		local arg = (rest or ""):gsub("%b[]", ""):gsub("^%s+", ""):gsub("%s+$", "")
		if not cmd then
		elseif cmd == "stopmacro" then
			if holds then return end
		elseif not holds then
			-- condition failed: the line does nothing
		elseif cmd == "cast" or cmd == "use" then
			if cmd == "use" and not W.spell(arg) then W.useItem(arg) else
				local ok = W.cast(arg, unit)
				if ok then W.macroCast = { name = arg, unit = unit or "target", guid = W.tokens[unit or "target"] } end
			end
		elseif cmd == "target" then
			for _, u in pairs(W.units) do if u.name == arg then W.target(u) break end end
		elseif cmd == "targetlasttarget" then
			local u = W.lastTarget and W.units[W.lastTarget]
			if u then W.target(u) end
		elseif cmd == "focus" then
			W.setFocus(W.unit(unit or "target"))
		elseif cmd == "clearfocus" then
			W.setFocus(nil)
		elseif cmd == "tm" then
			local u = W.unit("target")
			if u then u.raidMark = tonumber(arg) end
		elseif cmd == "stopcasting" then W.stopCast("INTERRUPTED")
		end
	end
end
-- A key with an override binding clicks its button: the press, then the
-- release, each delivered only if the button is registered for it.
function W.pressOverride(key)
	local o = W.overrides and W.overrides[key]
	if not o then return false end
	local f = rawget(_G, o.button)
	if not f then return true end
	local st = UI.state[f]
	local clicks = st.clicks or {}
	W.withHardware(function()
		if clicks[o.mouse .. "Down"] or clicks.AnyDown then UI.Click(f, o.mouse, true) end
		if clicks[o.mouse .. "Up"] or clicks.AnyUp then UI.Click(f, o.mouse, false) end
	end)
	return true
end
-- Mana gems: what each gives, and the cooldown they share.
local GEM = { [5514] = { 375, 425 }, [5513] = { 550, 650 }, [8007] = { 775, 925 }, [8008] = { 1000, 1200 } }
W.itemCDs = {} -- other items: item -> { start, dur }
function W.itemCooldown(id)
	local c = GEM[id or 0] and W.gemCD or W.itemCDs[id or 0]
	if not c or c.start + c.dur <= W.now then return 0, 0 end
	return c.start, c.dur
end
function W.useItem(it)
	local id = tonumber(it) or W.linkID(it)
	if not id then for iid, x in pairs(items) do if x.name == it then id = iid end end end
	if not id or W.itemCount(id) == 0 then return false end
	local x = items[id]
	if x.name:find("Water") or x.name:find("Juice") or x.name:find("Milk") then
		if P.combat then return false end
		W.removeItem(id, 1)
		W.addAura(P, 430, { name = "Drink", icon = x.icon, duration = 24 })
	elseif GEM[id] then
		if select(2, W.itemCooldown(id)) > 0 then
			W.fire("UI_ERROR_MESSAGE", 0, "Item is not ready yet.")
			if UIErrorsFrame then UIErrorsFrame:AddMessage("Item is not ready yet.", 1, 0.1, 0.1) end
			return false
		end
		W.gemCD = { start = W.now, dur = 120 }
		P.mana = math.min(P.manaMax, P.mana + (GEM[id][1] + GEM[id][2]) / 2)
		log("cast", "used " .. x.name)
		W.removeItem(id, 1)
		W.fire("BAG_UPDATE_COOLDOWN")
		W.fire("UNIT_POWER_UPDATE", "player", "MANA")
	elseif x.name:find("Mana ") then
		W.removeItem(id, 1)
		P.mana = math.min(P.manaMax, P.mana + 300 + P.level * 10)
		W.fire("UNIT_POWER_UPDATE", "player", "MANA")
	elseif id == 211527 then -- Cozy Sleeping Bag: an hour's cooldown, the buff grows by the minute
		W.itemCDs[id] = { start = W.now, dur = 3600 }
		W.fire("BAG_UPDATE_COOLDOWN")
	elseif x.name:find("Hearthstone") then
		W.chatEvent("CHAT_MSG_SYSTEM", "You return home.")
		W.setZone("Undercity", "Trade Quarter")
	elseif x.name:find("Bread") or x.name:find("Muffin") or x.name:find("Cake") then
		W.removeItem(id, 1)
		W.addAura(P, 433, { name = "Food", icon = x.icon, duration = 24 })
	end
	return true
end

-- A click with the mouse is a hardware event (some functions need one).
function W.withHardware(fn, ...)
	W.hardware = true
	local ok, e = pcall(fn, ...)
	W.hardware = false
	if not ok then error(e, 0) end
end

return W
