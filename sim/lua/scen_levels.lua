-- Class Everything simulator: every class and talent tree from level 1 to 60.
-- At each level the player knows what a trainer has taught by then and the
-- talents its leveling build has reached, no more; then it fights, by
-- pressing exactly what the add-on suggests.
local SC = SIMSCENARIOS; local W = SIMWORLD; local P = W.player; local add = SC.add
local C = W.classes
local function ns() return SIMAPI.ns end

-- The build of the talent guide that levels this tree.
local function buildFor(tree)
	local G = ns().TALENT_GUIDE
	local best, bestScore
	for _, b in ipairs(G.builds) do
		local pts = { 0, 0, 0 }
		for k = 1, #b[2], 2 do local t = G.talents[b[2][k]] pts[t[1]] = pts[t[1]] + b[2][k + 1] end
		local top = pts[1] >= pts[2] and pts[1] >= pts[3] and 1 or pts[2] >= pts[3] and 2 or 3
		if top == tree then
			local score = (b.lv and not b.upto and 2 or 0) + (b[1]:lower():find("level") and 1 or 0)
			if not best or score > bestScore then best, bestScore = b, score end
		end
	end
	return best
end

-- Level, talents and spells as they are then.
local function become(build, level)
	local T = ns().TALENT_GUIDE.talents
	P.level = level
	W.applyLevel()
	P.hp, P.mana = P.hpMax, P.manaMax
	P.talents, P.talentRanks, P.known = { 0, 0, 0 }, {}, {}
	local left = math.max(0, level - 9)
	for k = 1, #build[2], 2 do
		local n = math.min(left, build[2][k + 1])
		if n > 0 then
			local id = build[2][k]
			P.talentRanks[id] = (P.talentRanks[id] or 0) + n
			P.talents[T[id][1]] = P.talents[T[id][1]] + n
			left = left - n
		end
	end
	-- A spell a talent gives, and its higher ranks, need that talent.
	local has = {}
	for id, t in pairs(T) do has[t[6]] = has[t[6]] or (P.talentRanks[id] or 0) > 0 end
	for id, s in pairs(W.spells) do
		if has[s.name] ~= nil and (s.kind == "class" or P.class == "MAGE" and s.kind == nil) then
			P.known[id] = has[s.name] and ((s.rank or 1) <= 1 or (s.level or 0) <= level)
		end
	end
	W.fire("PLAYER_LEVEL_UP", level)
	W.fire("TRAIT_CONFIG_UPDATED", 77)
	W.fire("SPELLS_CHANGED")
end

local function clear(e)
	W.stopCast()
	for guid, u in pairs(W.units) do if not u.party and u ~= C.petUnit then u.aggro = nil W.units[guid] = nil end end
	W.target(nil)
	W.leaveCombatIfDone()
	P.cds, P.auras, P.combo, P.lit, P.gcdEnd = {}, {}, 0, {}, 0
	P.rage, P.energy, P.mana, P.hp = 0, 100, P.manaMax, P.hpMax
	if P.class == "DRUID" or P.class == "PRIEST" then P.form = nil end
	W.fire("UPDATE_SHAPESHIFT_FORM")
	W.fire("UNIT_AURA", "player")
end
local function fight(e, o, n, elite, seconds)
	C.count = {}
	for i = 1, n do
		local u = SC.spawn("farmer", { dist = o.dist or 4, angle = 0.1 * i, level = P.level, hp = 1e6, hpMax = 1e6, damage = 0.01, classification = elite and "elite" or nil })
		u.caster = (o.dist or 0) > 5
		if i == 1 then W.target(u) else W.aggro(u) end
	end
	e.wait(0.3)
	if C.powerType() == 1 then W.aggro(W.unit("target")) end
	local r = C.play(e, seconds)
	r.count = r.pressed
	clear(e)
	e.wait(0.2)
	return r
end

local function keysOf(t)
	local l = {}
	for n in pairs(t) do l[#l + 1] = n end
	table.sort(l)
	return table.concat(l, ", ")
end
-- The form a class fights in at that level, when it does not choose by itself.
local function stance(class, tree, level)
	if class == "WARRIOR" then P.form = tree == 3 and level >= 10 and "Defensive Stance" or "Battle Stance" W.fire("UPDATE_SHAPESHIFT_FORM") end
	if (class == "HUNTER" or class == "WARLOCK") and not C.petUnit then C.pet(true) end
end
-- The rank of every spell the add-on would suggest is the best you know.
local function staleRanks()
	local M, bad = ns(), {}
	for key, def in pairs(M.Spells.DEFS) do
		local id = not def.rank and M.Spell(key)
		local s = id and W.spell(id)
		if s and W.highest(s.name) and W.highest(s.name) ~= id then bad[key] = true end
	end
	return bad
end

-- o.dist: how far each tree stands from its enemy; o.from: the level from
-- which there is always something to press (a paladin without a seal, or a
-- hunter without a shot, just swings).
local CLASSES = {
	WARRIOR = { lights = { "Overpower", "Revenge" } }, PALADIN = {}, HUNTER = { dist = { 25, 25, 4 }, from = 4, lights = { "Mongoose Bite", "Counterattack" } },
	ROGUE = { lights = { "Riposte" } }, PRIEST = { dist = { 20, 20, 20 } }, SHAMAN = { dist = { 20, 4, 20 } }, WARLOCK = { dist = { 20, 20, 20 } },
	DRUID = { dist = { 20, 4, 20 } }, MAGE = { dist = { 20, 20, 20 } },
}
for class, o in pairs(CLASSES) do
	for tree = 1, 3 do
		add({ key = "levels" .. class:lower() .. tree, name = ("Level 1 to 60: %s, tree %d"):format(class:lower(), tree), group = "Levels", lazy = true,
			desc = "At level 1, 2, 4 and so on to 60 the character knows what a trainer has taught by then and the talents its leveling build has reached. At every step there is something to press, it is a spell that is known, in its best rank, and the game never refuses it.",
			zone = { "Hillsbrad Foothills", "Tarren Mill" },
			player = { class = class, level = 1, talents = { 0, 0, 0 }, herbalism = false },
			setup = function() C.fresh() P.enchant = { main = true, off = true } C.lights = o.lights end,
			script = function(e)
				local M = ns()
				e.wait(3)
				local build = buildFor(tree)
				local idle, stale, refused, pressed, n = {}, {}, {}, {}, 0
				for level = 0, 60, 2 do
					level = math.max(1, level)
					clear(e)
					become(build, level)
					stance(class, tree, level)
					e.wait(0.4)
					for key in pairs(staleRanks()) do stale[#stale + 1] = level .. " " .. key end
					local r = fight(e, { dist = o.dist and o.dist[tree] }, level % 3 == 0 and 3 or 1, level % 4 == 0, 1.2)
					if r.nfail > 0 then refused[#refused + 1] = level .. " " .. r.failText end
					if not (next(r.pressed) or next(r.said) or r.wait > 0) and level >= (o.from or 1) then idle[#idle + 1] = level end
					for k in pairs(r.pressed) do pressed[k] = true end
					n = n + 1
				end
				clear(e)
				e.expect(n == 31 and #idle == 0, ("%s: something to press at every level%s"):format(build[1], #idle > 0 and ", but not at " .. table.concat(idle, ", ") or ""))
				e.expect(#stale == 0, "Always the best rank known" .. (#stale > 0 and ", but not: " .. table.concat(stale, ", ") or ""))
				e.expect(#refused == 0, "Nothing the game refuses" .. (#refused > 0 and ", but: " .. table.concat(refused, "; ") or ""))
				e.expect(true, "Pressed on the way: " .. keysOf(pressed))
				e.expect(M.Errors:Count() == 0, "No error logged")
			end })
	end
end

-- What changes on the way: level, how many enemies, seconds; what has to be
-- pressed (+) and what must not be (-).
local STEPS = {
	WARRIOR = { { 2, 14, 3, 6, "+ThunderClap", name = "below Whirlwind the pack gets a Thunder Clap" }, { 2, 40, 3, 12, "+Whirlwind", "-ThunderClap", name = "then Whirlwind" }, { 1, 4, 1, 6, "+Rend", "+HeroicStrike", name = "level 4: Rend and Heroic Strike" } },
	SHAMAN = { { 2, 6, 1, 8, "+LightningBolt", "+EarthShock", name = "level 6: bolts between the shocks" }, { 2, 30, 1, 8, "+Stormstrike", "+EarthShock", name = "level 30: weapon and shocks" },
		{ 2, 30, 1, 8, "+LightningBolt", "-Stormstrike", dist = 18, name = "out of reach: lightning" } },
	HUNTER = { { 3, 20, 1, 5, "+ImmolationTrap", "+RaptorStrike", name = "level 20 up close: a trap as well" } },
	DRUID = { { 2, 12, 1, 8, "+BearForm", "+Maul", "-Swipe", name = "level 12: a bear, Maul on one enemy" }, { 2, 18, 3, 8, "+BearForm", "+Swipe", name = "level 18: Swipe on three" },
		{ 2, 20, 1, 12, "+CatForm", "+Claw", "-BearForm", name = "level 20: a cat from now on" }, { 2, 22, 1, 30, "+Rip", name = "level 22: Rip, before there is Ferocious Bite" },
		{ 2, 30, 1, 30, "+FerociousBite", name = "level 30: Ferocious Bite" }, { 1, 20, 1, 8, "+Wrath", name = "level 20 Balance: Wrath" }, { 1, 26, 1, 8, "+Starfire", "-Wrath", name = "level 26 Balance: Starfire" } },
	PALADIN = { { 1, 60, 1, 14, "+HolyShock", "+HolyShield", "+RighteousFury", cast = "RighteousFury", name = "the Holy Shock tank keeps Holy Shield" } },
	ROGUE = { { 3, 32, 1, 8, "+Hemorrhage", "-SinisterStrike", name = "level 32: Hemorrhage builds" }, { 3, 24, 1, 8, "+SinisterStrike", name = "level 24: Sinister Strike builds" } },
	WARLOCK = { { 1, 24, 1, 10, "+ShadowBolt", name = "level 24: Shadow Bolt" }, { 1, 34, 1, 12, "+DrainLife", "-ShadowBolt", name = "Soul Siphon: drains by itself" }, { 3, 34, 1, 20, "+Conflagrate", "+Immolate", name = "Conflagrate eats the last of Immolate" } },
	PRIEST = { { 3, 8, 1, 6, "+ShadowWordPain", "+Smite", name = "level 8: pain and Smite" }, { 3, 24, 1, 8, "+MindFlay", "-Smite", name = "level 24: Mind Flay" } },
	MAGE = { { 1, 8, 1, 8, "+Frostbolt", name = "level 8: Frostbolt" }, { 1, 26, 1, 16, "+ArcaneBlast", name = "level 26: Arcane Blast" } },
}
for class, steps in pairs(STEPS) do
	add({ key = "steps" .. class:lower(), name = "What changes on the way: " .. class:lower(), group = "Levels", lazy = true,
		desc = "The steps at which a new spell or talent changes what to press.",
		zone = { "Hillsbrad Foothills", "Tarren Mill" },
		player = { class = class, level = 1, talents = { 0, 0, 0 }, herbalism = false },
		setup = function() C.fresh() P.enchant = { main = true, off = true } end,
		script = function(e)
			local M = ns()
			e.wait(3)
			for _, s in ipairs(steps) do
				clear(e)
				become(buildFor(s[1]), s[2])
				stance(class, s[1], s[2])
				C.lights = nil
				e.wait(0.5)
				local o = CLASSES[class]
				if s.cast then W.cast(M.Spell(s.cast)) e.wait(1.6) end
				local r = fight(e, { dist = s.dist or o.dist and o.dist[s[1]] }, s[3], false, s[4])
				local ok = r.nfail == 0
				for i = 5, #s do
					local want, key = s[i]:match("^(.)(.+)$")
					if s.cast ~= key and (r.pressed[key] ~= nil) ~= (want == "+") then ok = false end
				end
				e.expect(ok, ("%s (pressed: %s)%s"):format(s.name, keysOf(r.pressed), r.nfail > 0 and " refused: " .. r.failText or ""))
			end
			clear(e)
			e.expect(M.Errors:Count() == 0, "No error logged")
		end })
end

-- An effect is taken to last as long as the rank you know says.
local LASTS = {
	{ "WARRIOR", "Rend", { [4] = 9, [12] = 12, [20] = 15, [30] = 18, [40] = 21, [60] = 21 } }, { "WARRIOR", "ThunderClap", { [6] = 10, [18] = 14, [28] = 18, [38] = 22, [48] = 26, [58] = 30 } },
	{ "WARLOCK", "Corruption", { [4] = 12, [14] = 15, [24] = 18, [60] = 18 } }, { "DRUID", "Moonfire", { [4] = 9, [10] = 12 } },
}
for _, c in ipairs(LASTS) do
	add({ key = "lasts" .. c[2]:lower(), name = "How long it lasts by rank: " .. c[2], group = "Levels", lazy = true,
		desc = "Low ranks run out sooner: the add-on counts with the rank you know, and agrees with the game at every rank.",
		zone = { "Hillsbrad Foothills", "Tarren Mill" },
		player = { class = c[1], level = 1, talents = { 0, 0, 0 }, herbalism = false },
		setup = function() C.fresh() end,
		script = function(e)
			local M, F = ns(), nil
			e.wait(3)
			F = M.Fight
			for level = 1, 60 do
				local want = c[3][level]
				if want then
					clear(e)
					P.level = level
					W.fire("PLAYER_LEVEL_UP", level) W.fire("SPELLS_CHANGED")
					e.wait(0.5)
					local game = (W.spell(M.Spell(c[2])).dur or 0)
					if game > 1000 then game = game / 1000 end
					local mine = F.lasts(F.kit.debuffs[c[2]], c[2])
					e.expect(mine == want and game == want, ("Level %d, rank %d: %s seconds (the game: %s)"):format(level, M.SpellRank(c[2]), tostring(mine), tostring(game)))
				end
			end
		end })
end

-- Healing before the healing tree is there: the group's healer gets the rows
-- at any level, with the spells of that level; the group's tank does not.
for _, class in ipairs({ "PALADIN", "PRIEST", "SHAMAN", "DRUID" }) do
	add({ key = "healer" .. class:lower(), name = "The group's healer at any level: " .. class:lower(), group = "Levels", lazy = true,
		desc = "With the healer role the heal rows show whatever the talents are, and at every level there is a heal for a scratch, a wound and an emergency. With the tank role they stay away.",
		zone = { "Hillsbrad Foothills", "Tarren Mill" },
		player = { class = class, level = 10, talents = { 0, 0, 0 }, herbalism = false },
		setup = function(e) C.fresh() P.enchant = { main = true } SC.party(e, { "WARRIOR", "ROGUE" }) end,
		script = function(e)
			local M, hurt = ns(), P.party[1]
			e.wait(3)
			for _, level in ipairs({ 6, 10, 14, 18, 20, 26, 30, 40, 60 }) do
				P.level, P.role = level, "HEALER"
				W.applyLevel()
				P.talents = class == "PRIEST" and { 0, 0, level - 9 > 0 and level - 9 or 0 } or class == "PALADIN" and { 0, 0, math.max(0, level - 9) } or { math.max(0, level - 9), 0, 0 }
				P.mana = P.manaMax
				W.fire("PLAYER_LEVEL_UP", level) W.fire("TRAIT_CONFIG_UPDATED", 77) W.fire("SPELLS_CHANGED")
				e.wait(0.6)
				local got = {}
				for i, hp in ipairs({ 0.8, 0.5, 0.1 }) do
					hurt.hp = hurt.hpMax * hp
					e.wait(0.3)
					local text = {}
					for _, icon in ipairs(M.Heals:Rows()[2] and M.Heals:Rows()[2].icons or {}) do
						if icon:IsShown() and (SIMUI.reveal(icon:GetAlpha()) or 0) > 0.5 then text[#text + 1] = icon.key end
					end
					got[i] = table.concat(text, "+")
				end
				e.expect(got[1] ~= "" and got[2] ~= "" and got[3] ~= "", ("Level %d: %s / %s / %s"):format(level, got[1], got[2], got[3]))
			end
			P.role = "TANK"
			e.wait(0.5)
			e.expect(not M.Fight.healing(), "As the tank: no healing")
			P.role, P.group, P.party = nil, nil, nil
			e.expect(M.Errors:Count() == 0, "No error logged")
		end })
end

-- The check for old ranks on the bars, for every class.
add({ key = "ranksall", name = "Old ranks on the bars, as a warrior", group = "Levels", lazy = true,
	desc = "After training, a button still on a lower rank is found and one click puts the best rank there. (For mages only until 2.3.0.)",
	zone = { "Hillsbrad Foothills", "Tarren Mill" },
	player = { class = "WARRIOR", level = 20, talents = { 5, 6, 0 }, herbalism = false },
	setup = function() C.fresh() end,
	script = function(e)
		local M = ns()
		e.wait(3)
		local old, slot = nil, 5
		for id, s in pairs(W.spells) do if s.name == "Rend" and s.rank == 1 then old = id end end
		W.actions[slot] = { kind = "spell", id = old }
		W.fire("ACTIONBAR_SLOT_CHANGED", slot)
		e.wait(0.5)
		local list = M.LowRank:Scan()
		local mine
		for _, x in ipairs(list) do if x.slot == slot then mine = x end end
		e.expect(mine and mine.newRank == 3, ("Rend rank 1 is found, rank 3 is known (%d found)"):format(#list))
		e.expect(M.LowRank:Update({ mine }) == 1, "One click")
		e.wait(0.3)
		e.expect(M.ActionSpellID(slot, true) == M.Spell("Rend"), "The button casts the best rank now")
		e.expect(M.Errors:Count() == 0, "No error logged")
	end })
