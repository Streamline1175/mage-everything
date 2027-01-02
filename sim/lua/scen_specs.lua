-- Class Everything simulator: every spec of the other eight classes, played
-- by pressing exactly what the add-on suggests.
local SC = SIMSCENARIOS; local W, UI = SIMWORLD, SIMUI; local P = W.player; local add = SC.add
local C = W.classes
local TARREN = { "Hillsbrad Foothills", "Tarren Mill" }
local function ns() return SIMAPI.ns end

-- Presses the first suggestion (and the reaction) whenever it can be, for
-- `seconds`. Returns what happened.
local function play(e, seconds, o)
	o = o or {}
	local M = ns()
	math.randomseed(C.seed or 7) -- the same luck in every run
	local r = { fails = {}, nfail = 0, wn = 0, idle = 0, wait = 0, n = 0, up = {}, first = {}, said = {}, pressed = {} }
	local t1, from = W.now + seconds, W.now + (o.from or 0)
	while W.now < t1 do
		e.wait(0.1)
		if o.each then o.each(r) end
		local t = W.unit("target")
		if t and t.alive then
			r.n = r.n + 1
			if W.now >= from then r.wn = r.wn + 1 end
			for _, name in ipairs(W.now >= from and o.watch or {}) do if W.findAura(t, name) then r.up[name] = (r.up[name] or 0) + 1 end end
			local res = M.Rotation:Build()
			local q = res.queue[1]
			local react = res.reaction
			if q and q.clip and P.cast and P.cast.channel then W.stopCast("CLIPPED") end
			local free = not P.cast and W.now >= P.gcdEnd
			if react and not P.cast and M.Spell(react.key) then
				local s = W.spell(M.Spell(react.key))
				if free or (s.gcd or 0) == 0 then
					r.said[react.key] = (r.said[react.key] or 0) + 1
					local ok, why = W.cast(s.id)
					if not ok then r.nfail = r.nfail + 1 r.fails[react.key .. ": " .. tostring(why)] = true end
					free = false -- the next one with the next look at the display
				end
			end
			if free then
				if q and not q.wait then
					local ok, why = W.cast(M.Spell(q.key))
					if ok then r.pressed[q.key] = (r.pressed[q.key] or 0) + 1 end
					if not ok then r.nfail = r.nfail + 1 r.fails[q.key .. ": " .. tostring(why)] = true end
					if #r.first < 12 then r.first[#r.first + 1] = q.key end
				elseif not q then r.idle = r.idle + 1
				else r.wait = r.wait + 1 end
			end
		end
	end
	local f = {}
	for k in pairs(r.fails) do f[#f + 1] = k end
	r.failText = table.concat(f, ", ")
	r.idle, r.wait = r.n > 0 and r.idle / r.n or 1, r.wait / math.max(1, r.n)
	for k, v in pairs(r.up) do r.up[k] = v / math.max(1, r.wn) end
	return r
end
C.play = play
local function tally()
	local t = {}
	for n, k in pairs(C.count or {}) do t[#t + 1] = { n, k } end
	table.sort(t, function(a, b) return a[2] > b[2] end)
	for i, x in ipairs(t) do t[i] = x[1] .. " " .. x[2] end
	return table.concat(t, ", ")
end
local function calm()
	for _, u in pairs(W.units) do u.aggro = nil end
	W.leaveCombatIfDone()
end
local function party(e, list)
	P.group, P.party = true, {}
	for i, c in ipairs(list) do
		local u = W.addUnit({ name = c:sub(1, 1) .. c:sub(2):lower() .. "friend", hostile = false, isPlayer = true, class = c, level = P.level, dist = 8 + i, angle = 0.3 * i, kind = "player", reaction = 5, hp = 3000, hpMax = 3000 })
		u.party = true
		P.party[i] = u
		W.setToken("party" .. i, u.guid)
	end
	W.fire("GROUP_ROSTER_UPDATE")
end
SC.party = party

-- key, class, points, name; must = cast at least once, up = share of the fight a debuff is on,
-- lights = buttons the game lights up now and then, solo30 = the same tree at level 30.
local SPECS = {
	{ "arms", "WARRIOR", { 35, 16, 0 }, must = { "Rend", "Mortal Strike", "Slam", "Spearing Strike", "Overpower", "Battle Shout", "Execute", "Bloodrage" }, idle = 0.3, up = { Rend = 0.8 }, lights = { "Overpower" } },
	{ "fury", "WARRIOR", { 17, 34, 0 }, form = "Berserker Stance", must = { "Bloodthirst", "Whirlwind", "Battle Shout", "Execute", "Death Wish" }, idle = 0.5 },
	{ "protwar", "WARRIOR", { 10, 5, 36 }, form = "Defensive Stance", must = { "Sunder Armor", "Shield Slam", "Revenge", "Shield Block", "Thunder Clap", "Demoralizing Shout" }, up = { ["Sunder Armor"] = 0.85, ["Thunder Clap"] = 0.6 }, from = 35, lights = { "Revenge" } },
	{ "holypal", "PALADIN", { 35, 11, 5 }, must = { "Judgement", "Holy Shock" }, idle = 0.8 },
	{ "protpal", "PALADIN", { 5, 36, 10 }, must = { "Seal of Righteousness", "Judgement", "Holy Shield", "Hammer of the Righteous", "Consecration", "Hammer of Wrath" }, idle = 0.7 },
	{ "ret", "PALADIN", { 5, 11, 35 }, must = { "Seal of Righteousness", "Judgement", "Hammer of Wrath", "Consecration" }, idle = 0.8 },
	{ "bm", "HUNTER", { 35, 16, 0 }, dist = 25, must = { "Hunter's Mark", "Serpent Sting", "Aimed Shot" }, up = { ["Serpent Sting"] = 0.8, ["Hunter's Mark"] = 0.9 }, idle = 0.8 },
	{ "mm", "HUNTER", { 5, 41, 5 }, dist = 25, must = { "Hunter's Mark", "Serpent Sting", "Aimed Shot", "Arcane Shot", "Rapid Fire" }, up = { ["Serpent Sting"] = 0.8 }, idle = 0.8 },
	{ "surv", "HUNTER", { 5, 10, 36 }, must = { "Hunter's Mark", "Raptor Strike", "Mongoose Bite" }, lights = { "Mongoose Bite", "Counterattack" }, idle = 0.8 },
	{ "assa", "ROGUE", { 36, 10, 5 }, must = { "Slice and Dice", "Rupture", "Mutilate" }, up = { Rupture = 0.45 } },
	{ "combat", "ROGUE", { 10, 36, 5 }, must = { "Slice and Dice", "Sinister Strike", "Eviscerate", "Blade Flurry", "Adrenaline Rush" }, ranks = { [14165] = 3 } },
	{ "sub", "ROGUE", { 5, 10, 36 }, must = { "Slice and Dice", "Rupture", "Hemorrhage", "Ghostly Strike" }, up = { Rupture = 0.4 } },
	{ "disc", "PRIEST", { 36, 15, 0 }, dist = 20, must = { "Holy Fire", "Shadow Word: Pain", "Penance", "Smite" }, up = { ["Shadow Word: Pain"] = 0.8 } },
	{ "holypriest", "PRIEST", { 15, 36, 0 }, dist = 20, must = { "Holy Fire", "Shadow Word: Pain", "Smite" }, up = { ["Shadow Word: Pain"] = 0.8 } },
	{ "shadow", "PRIEST", { 10, 5, 36 }, dist = 20, form = "Shadowform", must = { "Shadow Word: Pain", "Devouring Plague", "Mind Blast", "Mind Flay" }, up = { ["Shadow Word: Pain"] = 0.85, ["Devouring Plague"] = 0.8 } },
	{ "ele", "SHAMAN", { 36, 10, 5 }, dist = 20, must = { "Flame Shock", "Lightning Bolt", "Searing Totem" }, up = { ["Flame Shock"] = 0.8 } },
	{ "enh", "SHAMAN", { 5, 36, 10 }, must = { "Stormstrike", "Earth Shock", "Searing Totem", "Lightning Bolt" }, idle = 0.8, procs = "Lightning Bolt", ranks = { [408498] = 5 } },
	{ "restosham", "SHAMAN", { 5, 10, 36 }, dist = 20, must = { "Flame Shock", "Lightning Bolt" }, up = { ["Flame Shock"] = 0.7 } },
	{ "affli", "WARLOCK", { 36, 5, 10 }, dist = 20, must = { "Corruption", "Bane of Agony", "Curse of the Elements", "Siphon Life", "Wrack", "Shadow Bolt" }, up = { Corruption = 0.85, ["Bane of Agony"] = 0.85 }, procs = "Shadow Bolt" },
	{ "demo", "WARLOCK", { 5, 36, 10 }, dist = 20, must = { "Corruption", "Immolate", "Bane of Agony", "Shadow Bolt" }, up = { Corruption = 0.75, Immolate = 0.65 } },
	{ "destro", "WARLOCK", { 5, 10, 36 }, dist = 20, must = { "Immolate", "Conflagrate", "Corruption" }, up = { Immolate = 0.7 } },
	{ "balance", "DRUID", { 36, 5, 10 }, dist = 20, form = "Moonkin Form", must = { "Moonfire", "Insect Swarm", "Starfire" }, up = { Moonfire = 0.8, ["Insect Swarm"] = 0.8 } },
	{ "cat", "DRUID", { 5, 41, 5 }, form = "Cat Form", must = { "Rake", "Rip", "Faerie Fire", "Shred" }, up = { Rip = 0.35, Rake = 0.7 }, others = true },
	{ "bear", "DRUID", { 5, 41, 5 }, form = "Dire Bear Form", must = { "Lacerate", "Primal Bite", "Faerie Fire" }, up = { Lacerate = 0.75 }, idle = 0.6 },
	{ "restodruid", "DRUID", { 5, 10, 36 }, dist = 20, must = { "Moonfire", "Starfire" }, up = { Moonfire = 0.7 } },
}
local function prepare(c)
	C.fresh()
	P.mana = P.manaMax
	P.enchant = { main = true, off = true }
	C.lights = c.lights
	if P.class == "ROGUE" then C.regen = 26 end -- with what its talents give back
	if P.wand then W.equipped[18] = W.equipped[18] or 5069 end
	if c.form then
		P.form = c.form
		if W.highest(c.form) then W.addAura(P, W.highest(c.form), { duration = 0 }) end
		W.fire("UPDATE_SHAPESHIFT_FORM")
	end
	if P.class == "HUNTER" or P.class == "WARLOCK" then C.pet(true) end
end
local function fight(e, c, seconds, hp)
	local u = SC.spawn("farmer", { dist = c.dist or 4, angle = 0.05, level = P.level, hp = hp, hpMax = hp, classification = "elite", damage = 1 })
	if c.dist then u.caster, u.damage = true, 1 end
	u.others = c.others
	e.SC.mob = u
	W.target(u)
	e.wait(0.4)
	if C.powerType() == 1 and P.form ~= "Battle Stance" then W.aggro(u) e.wait(3) end
	local watch = {}
	for n in pairs(c.up or {}) do watch[#watch + 1] = n end
	local each = c.procs and function() if math.random() < 0.008 then P.quick = P.quick or {} P.quick[c.procs] = 0 W.fire("UNIT_AURA", "player") end end
	local r = play(e, seconds, { watch = watch, each = each, from = c.from })
	return r, u
end
for _, c in ipairs(SPECS) do
	add({ key = "spec" .. c[1], name = ("Suggestions: %s"):format(c[1]), group = "Classes", lazy = true,
		desc = "A level 60 presses what the add-on suggests against one elite for a minute, then in its last fifth of health. Every press must be castable, the main spells must all come up, and what should stay on the enemy must stay on.",
		zone = TARREN,
		player = { class = c[2], level = 60, talents = c[3], herbalism = false, form = c.form, talentRanks = c.ranks },
		setup = function() prepare(c) end,
		script = function(e)
			local M = ns()
			e.wait(3)
			P.mana = P.manaMax
			local r, u = fight(e, c, 60, 1e6)
			e.expect(e.shown("ClassEverythingHUD"), "The HUD shows")
			local main = r.first
			-- The last fifth.
			u.hp = u.hpMax * 0.19
			if C.powerType() == 0 then P.mana = math.max(P.mana, P.manaMax * 0.5) end
			local r2 = play(e, 15)
			e.expect(true, ("Starts with %s. All: %s"):format(table.concat(main, " > "), tally()))
			e.expect(r.nfail + r2.nfail <= 2, ("Every suggestion could be pressed (%d not: %s %s)"):format(r.nfail + r2.nfail, r.failText, r2.failText))
			local none = {}
			for _, n in ipairs(c.must) do if not C.count[n] then none[#none + 1] = n end end
			e.expect(#none == 0, "Its main spells all come up" .. (#none > 0 and ", missing: " .. table.concat(none, ", ") or ""))
			for n, want in pairs(c.up or {}) do e.expect((r.up[n] or 0) >= want, ("%s is on it %d%% of the time"):format(n, (r.up[n] or 0) * 100)) end
			e.expect(r.idle <= (c.idle or 0.25), ("Nothing to press %d%% of the time (%d%% waiting for energy or rage)"):format(r.idle * 100, r.wait * 100))
			e.expect(M.Track.linked > 0 or not next(c.up or {}), "Own effects recognised: " .. M.Track:Describe())
			-- Two more join.
			local a = SC.spawn("farmer", { dist = c.dist or 4, angle = 0.3, level = 60, hp = 1e6, hpMax = 1e6, damage = 1 })
			local b = SC.spawn("farmer", { dist = c.dist or 4, angle = -0.3, level = 60, hp = 1e6, hpMax = 1e6, damage = 1 })
			W.aggro(a) W.aggro(b)
			u.hp = u.hpMax
			P.mana = P.manaMax
			local r3 = play(e, 15)
			e.expect(r3.nfail <= 1, ("With three enemies too (%d not: %s): %s"):format(r3.nfail, r3.failText, table.concat(r3.first, " > ")))
			calm()
			e.wait(1)
			e.expect(M.Errors:Count() == 0, "No error logged")
		end })
end

-- The same at low levels, where most of the list is not learned yet.
for _, c in ipairs({ { "WARRIOR", 4 }, { "PALADIN", 4 }, { "HUNTER", 25 }, { "ROGUE", 4 }, { "PRIEST", 20 }, { "SHAMAN", 20 }, { "WARLOCK", 20 }, { "DRUID", 4 } }) do
	for _, level in ipairs({ 6, 14, 26 }) do
		add({ key = "low" .. c[1]:lower() .. level, name = ("Suggestions at level %d: %s"):format(level, c[1]:lower()), group = "Classes", lazy = true,
			desc = "A few talent points and few spells: there is still always something to press, and it can be pressed.",
			zone = TARREN,
			player = { class = c[1], level = level, talents = { 0, math.max(0, level - 9), 0 }, herbalism = false },
			setup = function() C.fresh() P.enchant = {} P.missing = nil end,
			script = function(e)
				e.wait(3)
				local u = SC.spawn("farmer", { dist = c[2], angle = 0, level = level, hp = 5000, damage = 1 })
				u.caster = c[2] > 5
				W.target(u) e.wait(0.3)
				if C.powerType() == 1 then W.aggro(u) end
				local r = play(e, 25)
				e.expect(#r.first >= 4 and r.nfail <= 1, ("%s (%d not: %s). All: %s"):format(table.concat(r.first, " > "), r.nfail, r.failText, tally()))
				e.expect(r.idle <= 0.75, ("Nothing to press %d%% of the time"):format(r.idle * 100))
				calm() e.wait(1)
				e.expect(ns().Errors:Count() == 0, "No error logged")
			end })
	end
end

-- Interrupts, an immune enemy, a taunt.
add({ key = "fightkick", name = "Interrupts and an immune enemy", group = "Classes", lazy = true,
	desc = "A rogue against a caster: Kick is called while it casts and stops the cast. Then against an enemy that shrugs off Rupture: after two tries it is no longer suggested.",
	zone = TARREN,
	player = { class = "ROGUE", level = 60, talents = { 36, 10, 5 }, herbalism = false },
	setup = function() C.fresh() C.regen = 40 P.enchant = { main = true, off = true } end,
	script = function(e)
		e.wait(3)
		local u = SC.spawn("farmer", { dist = 4, angle = 0, level = 60, hp = 1e6, classification = "elite", casts = { 2054 }, castEvery = 6, firstCast = 3, damage = 1 })
		u.caster = true
		W.target(u) W.aggro(u)
		local r = play(e, 25)
		e.expect((C.kicked or 0) >= 1 and r.said.Kick, ("Kick stops its casts (%d)"):format(C.kicked or 0))
		W.stopCast() u.casts = nil u.cast = nil
		P.missing = "Rupture"
		W.removeAura(u, "Rupture")
		C.count.Rupture = 0
		play(e, 45)
		P.missing = nil
		e.expect(C.count.Rupture == 2, ("Rupture did not land twice, then it is left out (%d tries)"):format(C.count.Rupture))
		calm()
	end })
add({ key = "fighttank", name = "Tanking: it turns on someone else", group = "Classes", lazy = true,
	desc = "A warrior tank in a group: when the enemy is on somebody else, Taunt comes first.",
	zone = TARREN,
	player = { class = "WARRIOR", level = 60, talents = { 10, 5, 36 }, herbalism = false, form = "Defensive Stance" },
	setup = function(e) C.fresh() P.form = "Defensive Stance" party(e, { "PRIEST", "MAGE" }) end,
	script = function(e)
		local M = ns()
		e.wait(3)
		local u = SC.spawn("farmer", { dist = 4, angle = 0, level = 60, hp = 1e6, classification = "elite", damage = 1 })
		W.target(u) W.aggro(u)
		play(e, 6)
		u.threat = 0
		e.wait(0.5)
		local q = M.Rotation:Build().queue[1]
		e.expect(q and q.key == "Taunt", "Taunt first: " .. tostring(q and q.key))
		u.threat = 3
		e.wait(0.5)
		q = M.Rotation:Build().queue[1]
		e.expect(q and q.key ~= "Taunt", "Back on you: " .. tostring(q and q.key))
		P.group, P.party = nil, nil
		calm()
	end })

-- Healers in a group.
local HEALERS = {
	{ "holypal", "PALADIN", { 35, 11, 5 }, 0.8, "FlashOfLight", 0.4, "HolyLight" },
	{ "disc", "PRIEST", { 36, 15, 0 }, 0.85, "PowerWordShield", 0.6, "Penance", hot = "PowerWordShield", next = "Renew" },
	{ "holypriest", "PRIEST", { 15, 36, 0 }, 0.8, "Renew", 0.5, "GreaterHeal", hot = "Renew" },
	{ "restosham", "SHAMAN", { 5, 10, 36 }, 0.8, "Riptide", 0.5, "HealingWave", hot = "Riptide" },
	{ "restodruid", "DRUID", { 5, 10, 36 }, 0.8, "Rejuvenation", 0.6, "Regrowth", hot = "Rejuvenation" },
}
local function shownIcon(row)
	local out = {}
	for _, icon in ipairs(row.icons) do
		if icon:IsShown() and (UI.reveal(icon:GetAlpha()) or 0) > 0.5 then out[#out + 1] = icon.key end
	end
	return table.concat(out, "+")
end
for _, c in ipairs(HEALERS) do
	add({ key = "heal" .. c[1], name = "Heal suggestions: " .. c[1], group = "Classes", lazy = true,
		desc = "In a group with a healing build: a row for each member, and beside each name the heal that fits. The icon follows the health though the add-on cannot read it; a heal over time still running is not asked for again.",
		zone = TARREN,
		player = { class = c[2], level = 60, talents = c[3], herbalism = false },
		setup = function(e) C.fresh() P.enchant = { main = true } party(e, { "WARRIOR", "ROGUE", "MAGE" }) end,
		script = function(e)
			local M = ns()
			e.wait(3)
			P.mana = P.manaMax
			local tank = P.party[1]
			local u = SC.spawn("farmer", { dist = 20, angle = 0, level = 60, hp = 1e6, classification = "elite", damage = 1 })
			W.aggro(u)
			e.wait(0.6)
			local f = rawget(_G, "ClassEverythingHeals")
			e.expect(f and f:IsVisible(), "The rows show")
			local rows = M.Heals:Rows()
			e.expect(shownIcon(rows[2]) == "", "Nobody hurt, nothing suggested")
			tank.hp = tank.hpMax * c[4]
			e.wait(0.4)
			e.expect(shownIcon(rows[2]) == c[5], ("At %d%%: %s"):format(c[4] * 100, shownIcon(rows[2])))
			tank.hp = tank.hpMax * c[6]
			e.wait(0.4)
			e.expect(shownIcon(rows[2]) == c[7], ("At %d%%: %s"):format(c[6] * 100, shownIcon(rows[2])))
			tank.hp = tank.hpMax * 0.1
			e.wait(0.4)
			local low = shownIcon(rows[2])
			e.expect(low ~= "", "Nearly dead: " .. low)
			if c.hot then
				tank.hp = tank.hpMax * 0.8
				local ok, why = W.cast(M.Spell(c.hot), "party1")
				tank.hp = tank.hpMax * 0.8
				e.wait(0.5)
				local now = shownIcon(rows[2])
				e.expect(ok and now ~= c.hot, ("%s is running: now %s %s"):format(c.hot, now == "" and "nothing" or now, tostring(why or "")))
				e.expect(M.Fight.on("party1", c.hot) > 3, "Its time is known")
			end
			tank.hp = tank.hpMax * 0.5
			tank.alive = false
			e.wait(0.4)
			e.expect(shownIcon(rows[2]) == "", "Dead: nothing")
			tank.alive = true
			P.group = nil
			e.wait(0.4)
			e.expect(not f:IsVisible(), "Alone: the rows are gone")
			P.party = nil
			calm() e.wait(0.5)
			e.expect(M.Errors:Count() == 0, "No error logged")
		end })
end
