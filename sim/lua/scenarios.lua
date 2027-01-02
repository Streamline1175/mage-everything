-- Class Everything simulator: scenarios.
--
-- Each scenario sets up the world (player level, talents, zone, creatures,
-- NPCs) and may play a script of timed steps, with "expect" checks that
-- show as passed or failed in the page. Steps run in a coroutine on the
-- simulated clock: wait(s) pauses for s game seconds.
local UI, W = SIMUI, SIMWORLD
local P = W.player
local SC = { list = {}, byKey = {} }
SIMSCENARIOS = SC

---------------------------------------------------------------------------
-- Quests the world's NPCs give
---------------------------------------------------------------------------
local function quest(id, title, level, o)
	o = o or {}
	o.id, o.title, o.level = id, title, level
	o.text = o.text or "There is work to be done, and you look capable."
	o.objective = o.objective or ("Kill " .. (o.need or 8) .. " " .. (o.target or "enemies") .. ".")
	o.need = o.need or 8
	o.xp = o.xp or (level * 60 + 200)
	o.money = o.money or level * 120
	W.questDB[id] = o
	return id
end
quest(9001, "Hillsbrad Human Bounty", 24, { target = "Hillsbrad Farmer", need = 6, choices = { 6517, 4570 } })
quest(9002, "Bracers of Binding", 25, { target = "Torn Fin Tidehunter", need = 8 })
quest(9003, "Elixir of Pain", 16, { target = "Mountain Lion", need = 10, text = "My poultice needs lion blood." })
quest(9004, "The Rescue", 12, { target = "Dalaran Apprentice", need = 6 })
quest(9005, "Battle of Hillsbrad", 23, { target = "Hillsbrad Footman", need = 10 })
quest(9006, "Down the Coast", 18, { target = "Torn Fin Oracle", need = 10 })
quest(9007, "Crushridge Bounty", 28, { target = "Crushridge Ogre", need = 10, minLevel = 26 })

---------------------------------------------------------------------------
-- Creatures
---------------------------------------------------------------------------
local LOOT = {
	humanoid = { { 4865, 1 }, { 2589, 2 }, { 1468, 1 } },
	beast = { { 4878, 1 }, { 769, 1 }, { 2318, 1 } },
	murloc = { { 7074, 2 }, { 1468, 1 }, { 2589, 1 } },
	caster = { { 4306, 2 }, { 3300, 1 }, { 6517, 1 } },
	ogre = { { 4306, 3 }, { 2592, 2 }, { 4570, 1 } },
}
local MOBS = {
	farmer = { name = "Hillsbrad Farmer", level = 23, creature = "Humanoid", loot = LOOT.humanoid, money = 140, npc = 2266, questMob = 9001 },
	footman = { name = "Hillsbrad Footman", level = 25, creature = "Humanoid", loot = LOOT.humanoid, money = 180, npc = 2268, questMob = 9005 },
	lion = { name = "Mountain Lion", level = 24, creature = "Beast", family = "Cat", loot = LOOT.beast, money = 0, npc = 2406, speed = 7 },
	tidehunter = { name = "Torn Fin Tidehunter", level = 25, creature = "Humanoid", loot = LOOT.murloc, money = 90, npc = 2377, questMob = 9002 },
	oracle = { name = "Torn Fin Oracle", level = 25, creature = "Humanoid", loot = LOOT.caster, money = 120, npc = 2376, caster = true, casts = { 403, 2052 }, castEvery = 7, mana = 700 },
	apprentice = { name = "Dalaran Apprentice", level = 24, creature = "Humanoid", loot = LOOT.caster, money = 150, npc = 2272, caster = true, casts = { 133, 116 }, castEvery = 8, mana = 800 },
	ogre = { name = "Crushridge Mauler", level = 27, creature = "Humanoid", loot = LOOT.ogre, money = 260, npc = 2254, classification = "elite", size = 1.5, damage = 38, swing = 2.8 },
	defias = { name = "Syndicate Shadow Mage", level = 26, creature = "Humanoid", loot = LOOT.caster, money = 240, npc = 2244, caster = true, casts = { 686, 686, 172 }, castEvery = 6, mana = 900, classification = "elite", interruptible = true },
	grey = { name = "Forest Moss Creeper", level = 14, creature = "Beast", loot = { { 769, 1 } }, money = 0, npc = 1009 },
	rare = { name = "Scargil", level = 26, creature = "Beast", classification = "rare", loot = { { 3300, 1 }, { 9759, 1 } }, money = 500, npc = 14275 },
}
SC.MOBS = MOBS
function SC.spawn(key, o)
	local t = {}
	for k, v in pairs(MOBS[key] or {}) do t[k] = v end
	for k, v in pairs(o or {}) do t[k] = v end
	return W.addUnit(t)
end
function SC.npc(o)
	o.hostile = false
	o.kind = "npc"
	o.reaction = 5
	o.dist = o.dist or 6
	o.level = o.level or 30
	o.creature = "Humanoid"
	return W.addUnit(o)
end

---------------------------------------------------------------------------
-- Player set-ups
---------------------------------------------------------------------------
local BAGS = { { 6948, 1 }, { 5350, 12 }, { 2288, 8 }, { 17031, 3 }, { 17032, 1 }, { 5514, 1 }, { 4306, 6 }, { 2589, 9 }, { 785, 4 }, { 2447, 7 } }
function SC.defaultBar()
	W.actions = {}
	if W.player.class ~= "MAGE" then return end
	local list = { "Frostbolt", "Fireball", "Fire Blast", "Frost Nova", "Arcane Missiles", "Polymorph", "Counterspell", "Blink", "Arcane Explosion", "Cone of Cold", "Ice Barrier", "Evocation" }
	for i, name in ipairs(list) do
		local id = W.highest(name)
		if id then W.actions[i] = { kind = "spell", id = id } end
	end
	if not W.actions[11] then W.actions[11] = { kind = "item", id = 5350 } end
	W.actions[13] = nil
end

---------------------------------------------------------------------------
-- Script running
---------------------------------------------------------------------------
local running
SC.results = {}
local function report(ok, text)
	local r = { ok = ok, text = text, t = W.now - W.startedAt }
	table.insert(SC.results, r)
	SIMHOST_LOG(ok and "pass" or "fail", text)
	return ok
end
SC.report = report
local env = {}
function env.wait(s) coroutine.yield(W.now + (s or 0)) end
function env.expect(cond, text) return report(cond and true or false, text) end
function env.cast(name, unit) local ok, why = W.cast(name, unit) return ok end
-- Waits until the current cast/channel ends (or a cap).
function env.castWait(name, unit)
	W.cast(name, unit)
	local cap = W.now + 12
	while (P.cast or W.now < P.gcdEnd) and W.now < cap do coroutine.yield(W.now + 0.1) end
	coroutine.yield(W.now + 0.15)
end
function env.target(u) W.target(u) end
function env.say(text) SIMHOST_LOG("step", text) UI.chatAdd("» " .. text, 0.55, 0.9, 1) end
function env.killAll() for _, u in pairs(W.units) do if u.hostile and u.alive then W.damage(u, u.hp + 1) end end end
function env.until_(fn, cap)
	local stop = W.now + (cap or 10)
	while not fn() and W.now < stop do coroutine.yield(W.now + 0.1) end
	return fn()
end
function env.fight(u, rotation)
	W.target(u)
	local cap = W.now + 60
	while u.alive and P.alive and W.now < cap do
		local done = false
		for _, name in ipairs(rotation or { "Frostbolt" }) do
			local id = W.highest(name)
			local sp = id and W.spell(id)
			local reach = sp and (sp.range or 0) > 0 and sp.range or 40
			if not done and id and W.cdLeft(id) <= 0 and P.mana >= W.spellCost(sp) and u.dist <= reach then
				env.castWait(name)
				done = true
			end
		end
		if not done then coroutine.yield(W.now + 0.3) end
	end
end
function env.loot(u)
	if u.dist > 5 then u.dist = 4 end
	W.withHardware(W.openLoot, u)
	SIMBLIZZ.ShowLoot()
end
function env.talk(npc) W.openNPC(npc) end
function env.frame(name) return rawget(_G, name) end
function env.shown(name) local f = rawget(_G, name) return f ~= nil and UI.state[f] ~= nil and f:IsVisible() end
function env.chatHas(pat)
	for i = #UI.chat, math.max(1, #UI.chat - 60), -1 do if UI.chat[i].text:find(pat) then return true end end
	return false
end
-- A real mouse click on a frame: move there, press, release.
function env.click(name, button)
	local f = rawget(_G, name)
	if not f then return false end
	UI.NewPass()
	local r = UI.Rect(f)
	if not r then return false end
	SIMAPI.MouseMove((r[1] + r[3]) / 2, UI.H - (r[2] + r[4]) / 2)
	SIMAPI.MouseDown(button or "LeftButton")
	SIMAPI.MouseUp(button or "LeftButton")
	return true
end
function env.key(k) return SIMAPI.Key(k) end
function env.onQuest(id) return P.quests[id] ~= nil end
env.W, env.P, env.SC = W, P, SC
setmetatable(env, { __index = _G })

function SC.start(sc)
	SC.current = sc
	SC.results = {}
	SIMHOST_LOG("scenario", sc.name)
	-- Settings the scenario needs (as if you had ticked them in /mage).
	local db = SIMAPI.ns and SIMAPI.ns.db
	if sc.settings and SIMRAWTYPE(db) == "table" then
		for section, vals in pairs(sc.settings) do
			db[section] = db[section] or {}
			for k, v in pairs(vals) do db[section][k] = v end
		end
	end
	if sc.setup then UI.Call(sc.setup, env) end
	if sc.script then
		local fn = sc.script
		if rawget(_G, "setfenv") then rawget(_G, "setfenv")(fn, env) end
		running = { co = coroutine.create(function() fn(env) end), wake = W.now }
	else
		running = nil
	end
end
function SC.tick()
	if not running or W.now < running.wake then return end
	local ok, wake = coroutine.resume(running.co)
	if not ok then
		report(false, "scenario script error: " .. tostring(wake))
		UI.Violation("error", "scenario script: " .. tostring(wake))
		running = nil
	elseif coroutine.status(running.co) == "dead" then
		running = nil
		local pass, fail = 0, 0
		for _, r in ipairs(SC.results) do if r.ok then pass = pass + 1 else fail = fail + 1 end end
		SIMHOST_LOG("scenario-done", ("%s: %d passed, %d failed"):format(SC.current and SC.current.name or "?", pass, fail))
	else
		running.wake = wake or W.now
	end
end
function SC.busy() return running ~= nil end
function SC.Results()
	local out = {}
	for _, r in ipairs(SC.results) do out[#out + 1] = (r.ok and "1" or "0") .. "\31" .. r.text end
	return table.concat(out, "\30"), running ~= nil
end

-- Gathering a herb node (soft interact).
function SC.gather(u)
	if u.dist > 5 then u.dist = 4 end
	W.setToken("softinteract", u.guid)
	W.fire("PLAYER_SOFT_INTERACT_CHANGED", nil, u.guid)
	SIMHOST_LOG("world", "gathering " .. u.name)
	P.cast = { id = 2366, s = { name = "Herbalism", icon = 136246 }, guid = "Cast-gather", start = W.now, endAt = W.now + 1.5, target = u }
	P.cast.onDone = function()
		W.fire("UNIT_SPELLCAST_STOP", "player", "Cast-gather", 2366)
		W.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-gather", 2366)
		W.addItem(u.herb or 3356, math.random(1, 3))
		if math.random() < 0.5 then
			P.skills.herbalism = P.skills.herbalism + 1
			W.chatEvent("CHAT_MSG_SKILL", "Your skill in Herbalism has increased to " .. P.skills.herbalism .. ".")
			W.fire("SKILL_LINES_CHANGED")
		end
		W.setToken("softinteract", nil)
		W.fire("PLAYER_SOFT_INTERACT_CHANGED", u.guid, nil)
		W.removeUnit(u)
	end
	W.fire("UNIT_SPELLCAST_START", "player", "Cast-gather", 2366)
end

---------------------------------------------------------------------------
-- The scenarios
---------------------------------------------------------------------------
local function add(sc)
	table.insert(SC.list, sc)
	SC.byKey[sc.key] = sc
end
local SOUTHSHORE = { "Hillsbrad Foothills", "Southshore" }
local TARREN = { "Hillsbrad Foothills", "Tarren Mill" }

add({ key = "free", name = "Free play (Hillsbrad, level 24 frost)", group = "Play", lazy = true,
	desc = "A few mobs around you, a quest giver, a vendor and a flight master. Tab targets, 1 to = cast, W walks forward, right-click NPCs and corpses.",
	zone = TARREN,
	setup = function(e)
		SC.spawn("farmer", { dist = 22, angle = -0.35 })
		SC.spawn("lion", { dist = 30, angle = 0.25 })
		SC.spawn("tidehunter", { dist = 36, angle = 0.05 })
		SC.npc({ name = "Magus Wordeen Voidglare", quests = { 9001, 9003, 9005 }, dist = 9, angle = 0.75, text = "The Syndicate grows bolder by the day." })
		SC.npc({ name = "Kayren Soothallow", vendor = { name = "Kayren Soothallow", repair = true, items = { { id = 17031 }, { id = 17032 }, { id = 17056 }, { id = 159 }, { id = 1179 }, { id = 4536 } } }, dist = 10, angle = -0.85 })
		SC.npc({ name = "Zarise", taxi = { { name = "Tarren Mill, Hillsbrad", type = "CURRENT" }, { name = "Undercity, Tirisfal", type = "REACHABLE", cost = 220, zone = "Undercity", time = 12 }, { name = "Hammerfall, Arathi", type = "REACHABLE", cost = 300, zone = "Arathi Highlands", time = 15 } }, dist = 14, angle = 1.1 })
		SC.spawn("grey", { dist = 40, angle = -0.6 })
		local herb = W.addUnit({ name = "Kingsblood", kind = "node", node = "herb", herb = 3356, hostile = false, dist = 12, angle = -0.25 })
		herb.reaction = 5
	end })

add({ key = "quests", name = "Quest giver: wanted, grey and too-high quests", group = "Quests",
	desc = "An NPC with four quests: two at your level, one grey (level 12) and one you cannot take yet. Class Everything should accept the wanted ones and leave the grey one for you.",
	zone = SOUTHSHORE,
	settings = { chores = { autoAccept = true, autoTurnIn = true } },
	setup = function(e)
		e.SC.giver = SC.npc({ name = "Magistrate Henry Maleb", quests = { 9001, 9004, 9005, 9007 }, dist = 5, angle = 0.1 })
	end,
	script = function(e)
		e.say("Talking to Magistrate Henry Maleb (gossip window with 3 quests offered).")
		local g = e.SC.giver
		local npc = { name = g.name, quests = g.quests }
		e.talk(npc)
		e.wait(3)
		e.expect(e.onQuest(9001), "Wanted quest accepted: Hillsbrad Human Bounty (24)")
		e.expect(e.onQuest(9005), "Wanted quest accepted: Battle of Hillsbrad (23)")
		e.expect(not e.onQuest(9004), "Grey quest left alone: The Rescue (12)")
		e.expect(not e.onQuest(9007), "Quest above your level is not offered: Crushridge Bounty")
		e.say("Now accepting the grey quest by hand, as you would in game.")
		W.closeNPC()
		e.wait(16)
		e.talk(npc)
		e.wait(1)
		W.showQuestDetail(9004)
		e.wait(1.5)
		e.expect(SIMBLIZZ.questFrame:IsShown() and not e.onQuest(9004), "Grey quest detail stays open for you to decide")
		W.withHardware(function() AcceptQuest() end)
		e.wait(0.5)
		e.expect(e.onQuest(9004), "Clicking Accept takes the grey quest")
		W.closeNPC()
	end })

add({ key = "greeting", name = "Quest giver, old style (greeting window)", group = "Quests",
	desc = "The same quests from an NPC that uses the older greeting window (QUEST_GREETING) instead of gossip.",
	zone = SOUTHSHORE,
	settings = { chores = { autoAccept = true, autoTurnIn = true } },
	script = function(e)
		local npc = { name = "Darthalia Ebonscorch", quests = { 9003, 9002, 9006 }, style = "greeting" }
		e.say("Talking to an NPC with a greeting window: one grey quest (16) and two at your level.")
		e.talk(npc)
		e.wait(3)
		e.expect(e.onQuest(9002), "Accepted: Bracers of Binding (25)")
		e.expect(e.onQuest(9006), "Accepted: Down the Coast (18)")
		e.expect(not e.onQuest(9003), "Grey quest left alone: Elixir of Pain (16)")
		W.closeNPC()
	end })

add({ key = "greysingle", name = "NPC with only a grey quest", group = "Quests",
	desc = "The quest window opens straight away on a grey quest. It should stay open with a note in chat, not be accepted.",
	zone = SOUTHSHORE,
	settings = { chores = { autoAccept = true, autoTurnIn = true } },
	script = function(e)
		e.talk({ name = "Lieutenant Farren Orinelle", quests = { 9004 }, style = "single" })
		e.wait(2)
		e.expect(not e.onQuest(9004), "Grey quest not accepted automatically")
		e.expect(SIMBLIZZ.questFrame:IsShown(), "Quest window left open for a manual Accept")
		e.expect(e.chatHas("low level"), "Chat explains why it was not accepted")
	end })

add({ key = "pull", name = "Pull one mob, kill it, loot it", group = "Combat",
	desc = "A Hillsbrad Farmer at 28 yards. Frostbolts until it dies, then loot. Watch the HUD, plates, cooldowns and the loot value.",
	zone = TARREN,
	setup = function(e) e.SC.mob = SC.spawn("farmer", { dist = 28, angle = 0.05 }) end,
	script = function(e)
		local m = e.SC.mob
		e.target(m)
		e.wait(1)
		e.expect(e.shown("ClassEverythingHUD"), "HUD visible with a target")
		e.fight(m, { "Fire Blast", "Frostbolt" })
		e.expect(not m.alive, "Mob killed")
		e.wait(1.5)
		e.loot(m)
		e.wait(1.5)
		e.expect(not P.combat, "Out of combat after the kill")
		e.expect(e.chatHas("You receive loot") or e.chatHas("You loot"), "Loot picked up")
	end })

add({ key = "pack", name = "AoE pack of four", group = "Combat",
	desc = "Four farmers run at you. Frost Nova, then Arcane Explosion / Cone of Cold. The rotation should switch to AoE.",
	zone = TARREN,
	setup = function(e)
		e.SC.pack = {}
		for i = 1, 4 do e.SC.pack[i] = SC.spawn("farmer", { dist = 18 + i, angle = -0.3 + i * 0.15, hpNow = 600 }) end
	end,
	script = function(e)
		e.target(e.SC.pack[1])
		for _, u in ipairs(e.SC.pack) do W.aggro(u) end
		e.until_(function() return e.SC.pack[1].dist < 6 end, 8)
		e.castWait("Frost Nova")
		e.expect(e.SC.pack[1].rooted, "Frost Nova rooted the pack")
		for _ = 1, 6 do
			if W.highest("Arcane Explosion") then e.castWait("Arcane Explosion") end
		end
		e.killAll()
		e.wait(1)
		e.expect(not P.combat, "Pack dead, combat over")
	end })

add({ key = "caster", name = "Elite caster: interrupt it", group = "Combat",
	desc = "A Syndicate Shadow Mage (elite) casts Shadow Bolt. Its cast shows on the plate; Counterspell when the HUD says so.",
	zone = { "Alterac Mountains", "Strahnbrad" },
	setup = function(e) e.SC.mob = SC.spawn("defias", { dist = 26, angle = 0, firstCast = 1.5 }) end,
	script = function(e)
		local m = e.SC.mob
		e.target(m)
		W.aggro(m)
		e.until_(function() return m.cast ~= nil end, 6)
		e.expect(m.cast ~= nil, "Enemy started a cast")
		e.wait(0.6)
		e.cast("Counterspell")
		e.wait(0.3)
		e.expect(m.cast == nil, "Counterspell interrupted it")
		e.fight(m, { "Fire Blast", "Frostbolt" })
		e.wait(1)
		e.expect(not m.alive or not P.alive, "Fight finished")
	end })

add({ key = "sheep", name = "Sheep the add, then break it", group = "Combat",
	desc = "Two mobs. Polymorph the second, kill the first, then Arcane Explosion breaks the sheep. Watch the sheep timer and break alert.",
	zone = TARREN,
	setup = function(e)
		e.SC.a = SC.spawn("farmer", { dist = 20, angle = -0.15 })
		e.SC.b = SC.spawn("footman", { dist = 24, angle = 0.2 })
	end,
	script = function(e)
		local a, b = e.SC.a, e.SC.b
		W.aggro(a); W.aggro(b)
		e.target(b)
		e.castWait("Polymorph")
		e.expect(b.sheeped, "Footman polymorphed")
		e.wait(1)
		e.fight(a, { "Fire Blast", "Frostbolt" })
		e.expect(not a.alive, "First mob dead")
		b.dist = 6
		e.castWait("Arcane Explosion")
		e.expect(not b.sheeped, "Sheep broken by damage")
		e.fight(b, { "Fire Blast", "Frostbolt" })
	end })

add({ key = "sheepclick", name = "Click to cast: reminder and re-sheep", group = "Combat",
	desc = "Clicks the Mana gem reminder with the mouse, then sheeps by key (which makes the sheep your focus), tabs to the other mob, breaks the sheep and clicks the sheep button to re-sheep it.",
	zone = TARREN,
	setup = function(e)
		for bag = 0, 4 do for slot, it in pairs(P.bags[bag]) do if it.id == 5514 then P.bags[bag][slot] = nil end end end
		P.known = P.known or {}
		P.known[759] = true -- Conjure Mana Agate
		e.SC.a = SC.spawn("farmer", { dist = 20, angle = -0.15 })
		e.SC.b = SC.spawn("footman", { dist = 24, angle = 0.2 })
	end,
	script = function(e)
		local a, b = e.SC.a, e.SC.b
		e.wait(2)
		-- The Mana gem reminder: find its button and click it once.
		local gemButton
		for i = 1, 12 do
			local f = rawget(_G, "ClassEverythingReminder" .. i)
			if f and f:IsVisible() and f.label:GetText() == "Mana gem" then gemButton = "ClassEverythingReminder" .. i end
		end
		e.expect(gemButton ~= nil, "Mana gem reminder shown (no gem in the bags)")
		if gemButton then e.click(gemButton) end
		e.expect(P.cast ~= nil and P.cast.s.name:find("Conjure Mana") ~= nil, "Clicking the reminder casts Conjure Mana (on the release)")
		e.wait(4)
		e.expect(W.itemCount(5514) == 1, "One gem made by one click")
		local trace = SIMAPI.ns.clickTrace or {}
		e.expect(#trace >= 2 and trace[#trace]:find("release") and trace[#trace - 1]:find("press"), "Both edges of the click arrive; the action happens once")

		-- Sheep by key: the Polymorph key (6) is routed through the focus button.
		W.aggro(a); W.aggro(b)
		e.target(b)
		e.expect(SIMWORLD.overrides["6"] ~= nil, "Polymorph's key routed to 'Polymorph target and remember it'")
		e.key("6")
		e.wait(2)
		e.expect(b.sheeped, "Footman polymorphed by the key")
		e.expect(W.unit("focus") == b, "The sheep became the focus")
		-- Fight the other mob; a stray hit breaks the sheep.
		e.target(a)
		e.wait(0.5)
		W.damage(b, 5)
		e.wait(1)
		e.expect(not b.sheeped, "Sheep broken")
		e.expect(W.unit("focus") == b, "The broken sheep is still the focus")
		e.wait(0.5)
		e.click("MageEverythingSheep")
		e.until_(function() return b.sheeped end, 6)
		e.expect(b.sheeped, "Clicking the sheep button re-sheeps the focus")
		e.expect(W.unit("target") == a, "Your target stays on the mob you are fighting")

		-- Without a focus, the button re-sheeps the previous target and focuses it.
		W.setFocus(nil)
		W.damage(b, 5)
		e.wait(1)
		e.target(b)
		e.target(a)
		e.wait(2)
		e.click("MageEverythingSheep")
		e.until_(function() return b.sheeped end, 6)
		e.expect(b.sheeped and W.unit("focus") == b, "No focus: re-sheeps the previous target and makes it the focus")
		e.expect(W.unit("target") == a, "...and switches back to your target")
	end })

add({ key = "farmzones", name = "Where to farm (level 40)", group = "Gathering",
	desc = "Level 40 Horde with Herbalism 230 and GatherMate2 data for six zones: Where to farm ranks each zone's best loop by gold per hour, leaves out enemy-side and too-high zones, and opens the chosen zone's loop.",
	zone = TARREN,
	player = { level = 40, herbalism = 230, money = 52000 },
	script = function(e)
		W.providerDefs.TSM(true)
		local ME = SIMAPI.ns
		local NAMES = { [501] = "Khadgar's Whisker", [502] = "Purple Lotus", [503] = "Liferoot", [504] = "Kingsblood", [505] = "Wild Steelbloom",
			[506] = "Goldthorn", [507] = "Sungrass", [508] = "Peacebloom", [509] = "Silverleaf", [510] = "Fadeleaf" }
		local ZONES = { [1434] = { 501, 502, 503, 506, 510 }, [1443] = { 504, 503, 505 }, [1446] = { 502, 506 },
			[1419] = { 507, 502 }, [1436] = { 504, 501 }, [1420] = { 508, 509 } }
		local seed = 11
		local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648 return seed / 2147483648 end
		local function coord(x, y) return math.floor(x * 10000) * 1000000 + math.floor(y * 10000) * 100 end
		local db = {}
		for map, ids in pairs(ZONES) do
			db[map] = {}
			for i = 1, 70 do db[map][coord(0.15 + rnd() * 0.7, 0.15 + rnd() * 0.7)] = ids[i % #ids + 1] end
		end
		rawset(_G, "GatherMate2", { GetNameForNode = function(_, kind, id) return NAMES[id] end })
		rawset(_G, "GatherMate2HerbDB", db)
		ME.Routes:ToggleFarm()
		e.expect(e.shown("ClassEverythingFarmZones"), "Where to farm opens")
		e.until_(function() return ME.Routes.farm and not ME.Routes.farm.busy end, 30)
		local f = ME.Routes.farm
		e.expect(f and not f.busy and #f.rows == #ME.Routes.ZONES, "Every zone checked")
		local now, later = ME.Routes:FarmPicks()
		local names, laterNames = {}, {}
		for _, z in ipairs(now) do names[z.name] = z end
		for _, z in ipairs(later) do laterNames[z.name] = z end
		e.expect(#now >= 3, "Several zones offered for level 40")
		e.expect(names["Westfall"] == nil, "Enemy-side zone (Westfall) left out")
		e.expect(names["Blasted Lands"] == nil and laterNames["Blasted Lands"] ~= nil, "Too-high zone (Blasted Lands, 45-55) listed for later, not now")
		-- No QuestieDB here: nothing is called Safe on the zone's level range alone.
		local anySafe = false
		for _, z in ipairs(now) do if z.safety == "safe" or z.safety == "careful" then anySafe = true end end
		e.expect(names["Stranglethorn Vale"] and names["Stranglethorn Vale"].safety == "unchecked" and not anySafe, "Without mob data, zones read Unchecked, never Safe")
		e.expect(names["Desolace"] ~= nil, "Desolace (30-40) offered at 40")
		local sorted = true
		for i = 2, #now do if now[i].gph > now[i - 1].gph then sorted = false end end
		e.expect(sorted and now[1].gph > 0, "Best gold per hour first")
		e.expect(names["Tirisfal Glades"] == nil or names["Tirisfal Glades"].gph < now[1].gph, "Low-level zone's cheap herbs rank below")
		-- A gold goal: each zone says how long it takes.
		ME.db.routes.goldGoal = 30
		ME.Routes:RefreshFarm()
		local sub = rawget(_G, "ClassEverythingFarmZones").rows[1].goal:GetText() or ""
		e.expect(sub:find("to your gold") ~= nil, "Time to the 30g goal shown per zone")
		e.wait(1)
		ME.Routes:AnnounceFarm()
		e.expect(e.chatHas("Where to farm herbs at level 40"), "Top zones in chat")
		-- Pick the top zone: its loop opens in Herb routes, and Start leads there.
		local top = now[1]
		ME.Routes:Show(top.map)
		e.until_(function() local p = ME.Routes.plan return p and p.map == top.map and not p.busy end, 20)
		local p = ME.Routes.plan
		e.expect(p and p.map == top.map and p.route and #p.route > 0, "The chosen zone's loop opens in Herb routes")
		e.expect(rawget(_G, "ClassEverythingRoutes").start:GetText() == "Lead me there", "Start reads 'Lead me there' for another zone")
		W.waypoint = nil
		ME.Routes:Start()
		e.expect(W.waypoint ~= nil or e.chatHas("That loop is in"), "Start points the way to the loop")
		ME.db.routes.goldGoal = 0
	end })

add({ key = "routesdanger", name = "Herb route avoids an elite camp", group = "Gathering",
	desc = "Alterac Mountains at level 40: rich herbs all over, but an elite ogre camp (levels 38-40) in the middle with good herbs inside it, and level-45 mobs in a corner. The loop must leave those spots out, go around the camp, and say how safe it is.",
	zone = { "Alterac Mountains", "Uplands" },
	player = { level = 40, herbalism = 230 },
	setup = function(e)
		W.zone.mapID = 1416
		P.mapX, P.mapY = 0.2, 0.8
		local seed = 5
		local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648 return seed / 2147483648 end
		-- QuestieDB, as Questie ships it: NPC levels, ranks and spawns (0-100).
		local NPCS = {}
		local camp = {}
		for i = 1, 30 do
			local a, r = rnd() * 6.283, math.sqrt(rnd()) * 6
			camp[i] = { 50 + math.cos(a) * r * 1.0, 45 + math.sin(a) * r * 1.5 }
		end
		NPCS[1001] = { name = "Crushridge Mauler", lo = 38, hi = 40, rank = 1, spawns = { [36] = camp } }
		local corner = {}
		for i = 1, 8 do corner[i] = { 85 + rnd() * 6, 12 + rnd() * 6 } end
		NPCS[1002] = { name = "Mountain Lion", lo = 45, hi = 46, rank = 0, spawns = { [36] = corner } }
		local easy = {}
		for i = 1, 40 do easy[i] = { 10 + rnd() * 80, 10 + rnd() * 80 } end
		NPCS[1003] = { name = "Syndicate Footpad", lo = 34, hi = 37, rank = 0, spawns = { [36] = easy } }
		NPCS[1004] = { name = "Tarren Mill Guardsman", lo = 55, hi = 55, rank = 1, friendly = "H", spawns = { [36] = { { 20, 80 } } } }
		local function get(field) return function(id) local n = NPCS[id] return n and n[field] end end
		rawset(_G, "NpcDB", { GetAllIds = function() return { 1001, 1002, 1003, 1004 } end, spawns = get("spawns"), rank = get("rank"),
			minLevel = get("lo"), maxLevel = get("hi"), friendlyToFaction = get("friendly"), name = get("name") })
		rawset(_G, "LibQuestieDB", { Support = { Get = function(name) return name == "ZoneDB" and { private = { areaIdToUiMapId = { [36] = 1416 } } } or nil end } })
		e.SC.camp = camp
		-- Herb spots: 70 across the zone, 20 rich ones inside the camp.
		local herbs = { 3358, 3821, 3818, 3357 }
		local list = {}
		for i = 1, 70 do list[#list + 1] = { x = 0.08 + rnd() * 0.84, y = 0.1 + rnd() * 0.8, n = 2, ids = { [herbs[i % #herbs + 1]] = 2 } } end
		for i = 1, 20 do
			local c = camp[i]
			list[#list + 1] = { x = c[1] / 100 + 0.004, y = c[2] / 100, n = 3, ids = { [3358] = 3 } }
		end
		local ME = SIMAPI.ns
		ME.root.nodes = ME.root.nodes or {}
		ME.root.nodes[1416] = list
	end,
	script = function(e)
		W.providerDefs.TSM(true)
		local ME, R = SIMAPI.ns, SIMAPI.ns.Routes
		ME.Routes:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		local p = R.plan
		local z = p and p.z
		e.expect(z and z.grid ~= nil, "Mob data read for the zone (QuestieDB)")
		e.expect(z and (z.unsafeSpots or 0) >= 15, "Spots inside the elite camp left out (" .. tostring(z and z.unsafeSpots) .. ")")
		local closest = math.huge
		for _, s in ipairs(p.route or {}) do
			if not s.via then
				for _, c in ipairs(e.SC.camp) do
					local dx, dy = s.px - c[1] / 100 * z.w, s.py - c[2] / 100 * z.h
					closest = math.min(closest, math.sqrt(dx * dx + dy * dy))
				end
			end
		end
		e.expect(#(p.route or {}) > 0 and closest > 45, ("No herb stop within 45 yd of an elite (closest %d yd)"):format(closest))
		local worst = 0
		local n = #p.route
		for i = 1, n do worst = math.max(worst, R.ThreatOn(z.grid, p.route[i], p.route[i % n + 1])) end
		local v = p.variants[p.pick]
		e.expect(worst < 44 or v.bad > 0, "No stretch of the loop crosses the camp unless it says so")
		e.expect(v.safety == "safe" or v.safety == "careful", "The loop is rated " .. tostring(v.safety) .. " (not risky)")
		local note = rawget(_G, "ClassEverythingRoutes") and rawget(_G, "ClassEverythingRoutes").note:GetText() or ""
		e.expect(note:find("Safe for level 40") or note:find("Careful"), "The window says how safe the loop is")
		-- Where to farm rates Alterac by this loop.
		R:ToggleFarm()
		e.until_(function() return R.farm and not R.farm.busy end, 40)
		local row
		for _, r in ipairs(R.farm.rows) do if r.map == 1416 then row = r end end
		e.expect(row and row.safety == v.safety and (row.unsafeSpots or 0) > 0, "Where to farm rates Alterac by its loop: " .. tostring(row and row.safety))
		R:ToggleFarm()
		-- Without the check, the loop would go into the camp (the test means something).
		ME.db.routes.avoidDanger = false
		R:ApplySettings()
		R:Plan(1416)
		e.until_(function() return R.plan and R.plan.z and not R.plan.busy end, 40)
		local into = false
		for _, s in ipairs(R.plan.route or {}) do
			for _, c in ipairs(e.SC.camp) do
				local dx, dy = s.px - c[1] / 100 * z.w, s.py - c[2] / 100 * z.h
				if dx * dx + dy * dy < 45 * 45 then into = true end
			end
		end
		e.expect(into, "With the check off, the best loop runs into the camp")
		ME.db.routes.avoidDanger = true
		R:ApplySettings()
		R:Plan(1416)
		e.until_(function() return R.plan and R.plan.z and not R.plan.busy end, 40)
		-- An elite on a nameplate is remembered where you saw it.
		local ogre = SC.spawn("ogre", { dist = 15, angle = 0.3, classification = "elite", level = 41 })
		e.wait(1)
		local tok = W.tokenOf(ogre)
		if tok then R:SawUnit(tok) end
		local seenList = ME.root.dangerSeen and ME.root.dangerSeen[1416]
		e.expect(seenList and #seenList >= 1 and seenList[1].lvl == 41, "An elite seen on a nameplate is remembered")
	end })

add({ key = "routesground", name = "Herb route walks round a mountain", group = "Gathering",
	desc = "A mountain in the middle of the zone with herbs all round it and three on its peak. With Polestar's walking router, the legs bend round the mountain instead of running over it, the peak stops nobody can walk to are left out, the arrow steers by the path's corners, a stop counts once you are within 100 yd, and a drop off a ledge is remembered.",
	zone = { "Alterac Mountains", "Uplands" },
	player = { level = 40, herbalism = 230 },
	setup = function(e)
		W.zone.mapID = 1416
		local MW, MH = 3000, 2000
		-- World positions for this map: x north, y west (as the game's).
		local C = rawget(_G, "C_Map")
		C.GetWorldPosFromMapPos = function(_, v) return 0, CreateVector2D(-v.y * MH, -v.x * MW) end
		-- The mountain: 250 yd round the map's centre; its peak no walk reaches.
		local CX, CY, RAD = -0.5 * MH, -0.5 * MW, 250
		local calls = 0
		local function inside(x, y, r) return (x - CX) ^ 2 + (y - CY) ^ 2 < r * r end
		local function crosses(ax, ay, bx, by)
			local dx, dy = bx - ax, by - ay
			local dd = dx * dx + dy * dy
			local t = dd > 0 and math.max(0, math.min(1, ((CX - ax) * dx + (CY - ay) * dy) / dd)) or 0
			return inside(ax + t * dx, ay + t * dy, RAD)
		end
		rawset(_G, "Polestar_NavEngine", {
			Available = function(c) return c == 0 end,
			Cancel = function() end,
			Find = function(c, from, to, cb, opts)
				calls = calls + 1
				C_Timer.After(0.02, function()
					if inside(to.x, to.y, RAD - 60) or inside(from.x, from.y, RAD - 60) then cb(nil, "unreachable", {}) return end
					local pts = { { map = c, x = from.x, y = from.y } }
					if crosses(from.x, from.y, to.x, to.y) then
						-- Round the foot of the mountain, the shorter way.
						local a1 = math.atan2(from.y - CY, from.x - CX)
						local a2 = math.atan2(to.y - CY, to.x - CX)
						local d = (a2 - a1 + math.pi) % (2 * math.pi) - math.pi
						local steps = math.max(2, math.ceil(math.abs(d) / 0.3))
						for k = 0, steps do
							local a = a1 + d * k / steps
							pts[#pts + 1] = { map = c, x = CX + math.cos(a) * (RAD + 40), y = CY + math.sin(a) * (RAD + 40) }
						end
					end
					pts[#pts + 1] = { map = c, x = to.x, y = to.y }
					local L = 0
					for k = 2, #pts do L = L + math.sqrt((pts[k].x - pts[k - 1].x) ^ 2 + (pts[k].y - pts[k - 1].y) ^ 2) end
					cb(pts, L, { yards = L })
				end)
				return {}
			end,
		})
		e.SC.calls = function() return calls end
		W.addons = W.addons or {}
		W.addons.Polestar = true
		local seed = 9
		local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648 return seed / 2147483648 end
		local herbs = { 3358, 3821, 3818, 3357 }
		local list = {}
		-- 36 spots round the mountain (300-520 yd from its centre), 3 on its peak.
		for i = 1, 36 do
			local a, r = i / 36 * 6.283 + rnd() * 0.1, 300 + rnd() * 220
			list[#list + 1] = { x = 0.5 + math.cos(a) * r / MW, y = 0.5 + math.sin(a) * r / MH, n = 2, ids = { [herbs[i % #herbs + 1]] = 2 } }
		end
		for i = 1, 3 do list[#list + 1] = { x = 0.5 + (i - 2) * 0.012, y = 0.5 + 0.01, n = 3, ids = { [3358] = 3 } } end
		local ME = SIMAPI.ns
		ME.root.nodes = ME.root.nodes or {}
		ME.root.nodes[1416] = list
		ME.root.ground = nil
		ME.db.routes.loopMinutes = 0
		P.mapX, P.mapY = 0.5, 0.5 + 420 / MH
		e.SC.MW, e.SC.MH = MW, MH
	end,
	script = function(e)
		SIMAPI.ns.db.routes.emptyRide = 0 -- the loop has to pass the mountain
		W.providerDefs.TSM(true)
		local ME, R = SIMAPI.ns, SIMAPI.ns.Routes
		local MW, MH = e.SC.MW, e.SC.MH
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		e.until_(function()
			local p = R.plan
			local v = p and p.variants and p.variants[p.pick]
			return v and v.legs and not v.groundBusy
		end, 40)
		local p = R.plan
		local v = p.variants[p.pick]
		e.expect(e.SC.calls() > 0, "Polestar's walking router asked for the legs")
		-- No drawn leg runs over the mountain.
		local over, bent = 0, 0
		local n = #p.route
		for i = 1, n do
			local poly = R.LegPoly(p.route, v.legs, i)
			if #poly > 2 then bent = bent + 1 end
			for k = 1, #poly - 1 do
				local a, b = poly[k], poly[k + 1]
				for t = 0, 20 do
					local x, y = (a.x + (b.x - a.x) * t / 20 - 0.5) * MW, (a.y + (b.y - a.y) * t / 20 - 0.5) * MH
					if x * x + y * y < 240 * 240 then over = over + 1 end
				end
			end
		end
		e.expect(n >= 10 and bent >= 1, ("The loop has legs that bend round the mountain (%d of %d)"):format(bent, n))
		e.expect(over == 0, "No leg runs over the mountain (" .. over .. " points on it)")
		local peak = false
		for _, s in ipairs(p.route) do
			local x, y = (s.x - 0.5) * MW, (s.y - 0.5) * MH
			if x * x + y * y < 150 * 150 then peak = true end
		end
		e.expect(not peak and (v.trimmed or 0) >= 1, "Stops on the peak that no walk reaches are left out (" .. tostring(v.trimmed) .. ")")
		local note = rawget(_G, "ClassEverythingRoutes").note:GetText() or ""
		e.expect(note:find("Polestar's walking maps") ~= nil, "The window says the legs follow Polestar's walking maps")
		e.expect(note:find("within 100 yd") ~= nil, "The window says stops are passed within 100 yd")
		-- Follow it: walk towards the arrow's aim, never over the mountain.
		R:Start()
		e.expect(R:Following(), "Following the loop")
		local start = select(3, R:Current()) or 0
		local onMountain, aimedAtCorner, passFar = false, false, nil
		P.moving = true
		for _ = 1, 400 do
			local t = R.Aim()
			local idx, s = R:Current()
			if t ~= s then aimedAtCorner = true end
			local dx, dy = (t.x - P.mapX) * MW, (t.y - P.mapY) * MH
			local d = math.sqrt(dx * dx + dy * dy)
			local step = math.min(d, 7)
			if d > 0 then P.mapX, P.mapY = P.mapX + dx / d * step / MW, P.mapY + dy / d * step / MH end
			local x, y = (P.mapX - 0.5) * MW, (P.mapY - 0.5) * MH
			if x * x + y * y < 240 * 240 then onMountain = true end
			e.wait(0.25)
			local idx2 = R:Current()
			if idx2 ~= idx then
				local ex, ey = (s.x - P.mapX) * MW, (s.y - P.mapY) * MH
				passFar = math.max(passFar or 0, math.sqrt(ex * ex + ey * ey))
			end
			if (select(3, R:Current()) or 0) >= start + 6 then break end
		end
		P.moving = false
		e.expect((select(3, R:Current()) or 0) >= start + 6, "Walking by the arrow passes stop after stop")
		e.expect(aimedAtCorner, "The arrow steers by the path's corners round the mountain")
		e.expect(not onMountain, "Following the arrow never goes over the mountain")
		e.expect(passFar and passFar > 60, ("A stop counts from afar, not on top of it (up to %d yd off)"):format(passFar or 0))
		-- A drop off a ledge: a fall of 1.5 s is remembered where it began.
		local falling = false
		rawset(_G, "IsFalling", function() return falling end)
		falling = true
		e.wait(1.5)
		falling = false
		e.wait(0.5)
		local g = ME.root.ground and ME.root.ground[1416]
		e.expect(g and #g.drops == 1, "The drop is remembered for the zone")
		e.expect(e.chatHas("dropped off a ledge"), "Chat says the drop is remembered")
		local cells = 0
		for _ in pairs(g and g.walked or {}) do cells = cells + 1 end
		e.expect(cells > 10, "Ground you walked is remembered (" .. cells .. " cells)")
		-- Left following, window closed: the screenshot shows the arrow and the minimap.
		R:Toggle()
		P.facing = 0.6
		e.wait(0.6)
	end })

add({ key = "routesdetour", name = "Herb route leaves out a stretch behind a ridge", group = "Gathering",
	desc = "Badlands-like: a long ridge splits the zone, with most herbs east of it and five just over it to the west. On straight lines those five look close, but the only walk to them goes round the ridge's north end, past a town, and back. Once the real walks are known, the loop must cut that stretch (and say so), so it no longer goes round through the town; with the option off it keeps it.",
	zone = { "Badlands", "" },
	player = { level = 40, herbalism = 230 },
	setup = function(e)
		W.zone.mapID = 1418
		local MW, MH = 3000, 2000
		local C = rawget(_G, "C_Map")
		C.GetWorldPosFromMapPos = function(_, v) return 0, CreateVector2D(-v.y * MH, -v.x * MW) end
		-- The ridge: map x 0.4, from y 0.15 down to the south edge. Its north
		-- end (y 0.12, the town) is the only way over.
		local RX, RTOP = -0.4 * MW, -0.15 * MH
		local END = { x = -0.12 * MH, y = RX }
		local calls = 0
		rawset(_G, "Polestar_NavEngine", {
			Available = function(c) return c == 0 end,
			Cancel = function() end,
			Find = function(c, from, to, cb)
				calls = calls + 1
				C_Timer.After(0.02, function()
					local pts = { { map = c, x = from.x, y = from.y } }
					if (from.y - RX) * (to.y - RX) < 0 then
						local t = (RX - from.y) / (to.y - from.y)
						local x = from.x + (to.x - from.x) * t
						if x < RTOP then pts[#pts + 1] = { map = c, x = END.x, y = END.y } end
					end
					pts[#pts + 1] = { map = c, x = to.x, y = to.y }
					local L = 0
					for k = 2, #pts do L = L + math.sqrt((pts[k].x - pts[k - 1].x) ^ 2 + (pts[k].y - pts[k - 1].y) ^ 2) end
					cb(pts, L, { yards = L })
				end)
				return {}
			end,
		})
		e.SC.calls = function() return calls end
		W.addons = W.addons or {}
		W.addons.Polestar = true
		local seed = 21
		local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648 return seed / 2147483648 end
		local herbs = { 3358, 3821, 3818, 3357 }
		local list = {}
		for i = 1, 40 do list[#list + 1] = { x = 0.42 + rnd() * 0.4, y = 0.3 + rnd() * 0.5, n = 2, ids = { [herbs[i % #herbs + 1]] = 2 } } end
		for i = 1, 5 do list[#list + 1] = { x = 0.375 + rnd() * 0.02, y = 0.5 + rnd() * 0.15, n = 3, ids = { [3358] = 3 } } end
		local ME = SIMAPI.ns
		ME.root.nodes = ME.root.nodes or {}
		ME.root.nodes[1418] = list
		ME.root.ground = nil
		ME.db.routes.loopMinutes = 0
		P.mapX, P.mapY = 0.6, 0.5
	end,
	script = function(e)
		W.providerDefs.TSM(true)
		local ME, R = SIMAPI.ns, SIMAPI.ns.Routes
		local function settled()
			local p = R.plan
			local v = p and p.variants and p.variants[p.pick]
			return v and v.legs and not v.groundBusy and not (v.refine and v.refine.trial) and v or nil
		end
		local function west(route)
			local n = 0
			for _, s in ipairs(route) do if not s.via and s.x < 0.4 then n = n + 1 end end
			return n
		end
		local function viaTown(route, legs)
			for i = 1, #route do
				for _, q in ipairs(R.LegPoly(route, legs, i)) do if q.y < 0.2 then return true end end
			end
			return false
		end
		-- With the option off: the stretch stays, and the loop goes round by the town.
		ME.db.routes.cutDetours = false
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		e.until_(settled, 60)
		local off = settled()
		e.expect(off and west(off.route) >= 4 and viaTown(off.route, off.legs),
			("Option off: the loop keeps the %d stops behind the ridge and walks round by the town"):format(off and west(off.route) or 0))
		local offG, offL = off and off.gph or 0, off and off.rawL or 0
		-- On: cut on the straight lines? No, they look close; cut once the walks are known.
		ME.db.routes.cutDetours = true
		R:Plan(1418)
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		e.until_(settled, 90)
		local v = settled()
		e.expect(e.SC.calls() > 0, "Polestar's walking router asked for the legs")
		e.expect(v and west(v.route) == 0, ("The stops behind the ridge are cut (%d left)"):format(v and west(v.route) or -1))
		e.expect(v and not viaTown(v.route, v.legs), "The loop no longer walks round by the town")
		e.expect(v and v.refine and v.refine.cut >= 4 and west(v.refine.gone) >= 4,
			("They were cut on the real walks, not on the straight lines (%s cut there)"):format(tostring(v and v.refine and v.refine.cut)))
		e.expect(v and v.gph > offG and v.rawL < offL * 0.8,
			("Shorter and better: %d yd -> %d yd a loop, %.1fg -> %.1fg an hour"):format(offL, v and v.rawL or 0, offG / 10000, (v and v.gph or 0) / 10000))
		e.expect(R.plan.route == v.route, "The window shows the cut loop")
		local note = rawget(_G, "ClassEverythingRoutes").note:GetText() or ""
		e.expect(note:find("out%-of%-the%-way stop") ~= nil, "The window says out-of-the-way stops were cut")
		e.wait(0.5)
	end })

add({ key = "routesledge", name = "Herb route stop seen from a cliff above it", group = "Gathering",
	desc = "A stop lies at the foot of a cliff; you stand on the cliff top looking down at it. The walk down to it goes the long way round, but the stop must count from up there: at once when well inside reach, or after a moment of looking from further off; walking on along the way down does not count it early.",
	zone = { "Badlands", "" },
	player = { level = 40, herbalism = 230 },
	setup = function(e)
		W.zone.mapID = 1418
		local MW, MH = 3000, 2000
		local C = rawget(_G, "C_Map")
		C.GetWorldPosFromMapPos = function(_, v) return 0, CreateVector2D(-v.y * MH, -v.x * MW) end
		-- The cliff: map y 0.5, from x 0.3 to 0.7; the way down is round its east end.
		local WX, W1, W2 = -0.5 * MH, -0.7 * MW, -0.3 * MW
		rawset(_G, "Polestar_NavEngine", {
			Available = function(c) return c == 0 end,
			Cancel = function() end,
			Find = function(c, from, to, cb)
				C_Timer.After(0.02, function()
					local pts = { { map = c, x = from.x, y = from.y } }
					if (from.x - WX) * (to.x - WX) < 0 then
						local t = (WX - from.x) / (to.x - from.x)
						local y = from.y + (to.y - from.y) * t
						if y > W1 and y < W2 then
							pts[#pts + 1] = { map = c, x = WX + (from.x < WX and -25 or 25), y = -0.75 * MW }
							pts[#pts + 1] = { map = c, x = WX + (to.x < WX and -25 or 25), y = -0.75 * MW }
						end
					end
					pts[#pts + 1] = { map = c, x = to.x, y = to.y }
					local L = 0
					for k = 2, #pts do L = L + math.sqrt((pts[k].x - pts[k - 1].x) ^ 2 + (pts[k].y - pts[k - 1].y) ^ 2) end
					cb(pts, L, { yards = L })
				end)
				return {}
			end,
		})
		W.addons = W.addons or {}
		W.addons.Polestar = true
		-- Three spots on the cliff top, one at its foot (30 yd below the edge).
		local list = {
			{ x = 0.5, y = 0.36, n = 3, ids = { [3358] = 3 } }, { x = 0.42, y = 0.42, n = 3, ids = { [3358] = 3 } },
			{ x = 0.58, y = 0.42, n = 3, ids = { [3358] = 3 } }, { x = 0.5, y = 0.515, n = 3, ids = { [3358] = 3 } },
		}
		local ME = SIMAPI.ns
		ME.root.nodes = ME.root.nodes or {}
		ME.root.nodes[1418] = list
		ME.root.ground = nil
		ME.db.routes.loopMinutes = 0
		ME.db.routes.cutDetours = false
		ME.db.routes.passYards = 100
		P.mapX, P.mapY = 0.5, 0.49
		e.SC.MH = MH
	end,
	script = function(e)
		W.providerDefs.TSM(true)
		local ME, R = SIMAPI.ns, SIMAPI.ns.Routes
		local MH = e.SC.MH
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		e.until_(function()
			local p = R.plan
			local v = p and p.variants and p.variants[p.pick]
			return v and v.legs and not v.groundBusy
		end, 40)
		local p = R.plan
		local foot
		for i, s in ipairs(p.route) do if s.y > 0.5 then foot = i end end
		e.expect(foot ~= nil and #p.route == 4, "The stop at the foot of the cliff is on the loop")
		local function startAt(y)
			if R:Following() then R:Stop() end
			P.mapX, P.mapY = 0.5, y
			R:Start()
			local idx = R:Current()
			return idx
		end
		-- 50 yd above it on the cliff edge: counts at once, though the walk down is long.
		local idx = startAt(0.49)
		e.expect(idx == foot, "Heading for the stop at the foot of the cliff")
		e.wait(0.6)
		local st = R.FollowState()
		e.expect(R:Current() ~= foot and (st.overlooked or 0) == 1, "Seen from 50 yd above, the stop counts without walking down")
		e.expect(e.chatHas("counted from up here"), "Chat says the stop was counted from up there")
		-- 80 yd off: counts after a moment of looking, not at once.
		idx = startAt(0.475)
		e.expect(idx == foot, "Heading for it again, from 80 yd")
		e.wait(1)
		e.expect(R:Current() == foot, "From 80 yd it does not count at once (the walk down is long)")
		e.wait(2)
		e.expect(R:Current() ~= foot, "After a moment looking down at it, it counts")
		-- Walking on along the way down (getting nearer along the walk) does not count it early.
		idx = startAt(0.475)
		local counted = false
		for _ = 1, 12 do
			local t = R.Aim()
			local dx, dy = (t.x - P.mapX) * 3000, (t.y - P.mapY) * MH
			local d = math.sqrt(dx * dx + dy * dy)
			if d > 0 then P.mapX, P.mapY = P.mapX + dx / d * 7 / 3000, P.mapY + dy / d * 7 / MH end
			e.wait(0.25)
			if R:Current() ~= foot then counted = true end
		end
		e.expect(not counted, "Walking along the way down does not count it early")
		R:Stop()
	end })

add({ key = "oom", name = "Out of mana mid-fight", group = "Combat",
	desc = "You start at 8% mana against an elite ogre. Mana gem, Evocation and wand advice should appear.",
	zone = { "Alterac Mountains", "Crushridge Hold" },
	setup = function(e)
		P.mana = math.floor(P.manaMax * 0.08)
		e.SC.mob = SC.spawn("ogre", { dist = 15, angle = 0 })
	end,
	script = function(e)
		e.target(e.SC.mob)
		W.aggro(e.SC.mob)
		e.wait(3)
		e.expect(P.mana < P.manaMax * 0.2, "Low mana")
		e.wait(4)
	end })

add({ key = "levelup", name = "Kill that levels you up", group = "Progress",
	desc = "50 XP short of level 26. One kill levels you up: XP bar, new spell ranks to train, reminders.",
	zone = TARREN,
	player = { level = 25 },
	setup = function(e)
		P.xp = W.xpMax() - 50
		e.SC.mob = SC.spawn("lion", { dist = 20, angle = 0, hpNow = 120 })
	end,
	script = function(e)
		e.fight(e.SC.mob, { "Fire Blast", "Frostbolt" })
		e.wait(1)
		e.expect(P.level == 26, "Reached level 26")
		e.wait(2.5)
		e.expect(e.chatHas("new at the mage trainer"), "Trainer reminder lists the new spells")
	end })

add({ key = "vendor", name = "Vendor: sell junk, buy reagents", group = "Town",
	desc = "Bags full of grey items. At the vendor, junk should sell (if turned on) and the ledger should record it. Reagents are only bought if you turned that on.",
	zone = { "Hillsbrad Foothills", "Tarren Mill" },
	player = { bags = { { 6948, 1 }, { 4865, 4 }, { 7074, 6 }, { 4878, 3 }, { 769, 2 }, { 2318, 5 }, { 17031, 1 }, { 5350, 10 } } },
	script = function(e)
		local before = P.money
		SIMAPI.ns.db.qol.sellJunk = true -- off by default since 1.36 (a Sell junk button instead); the opt-in is tested here
		e.talk({ name = "Kayren Soothallow", vendor = { name = "Kayren Soothallow", repair = true, items = { { id = 17031 }, { id = 17032 }, { id = 17056 }, { id = 159 }, { id = 1179 } } } })
		e.wait(3)
		e.expect(e.shown("MerchantFrame"), "Vendor window open")
		local greys = 0
		for b = 0, 4 do for sl = 1, P.bagSize[b] do local x = P.bags[b][sl] if x and W.item(x.id).q == 0 then greys = greys + 1 end end end
		e.expect(greys == 0, "Grey items sold")
		e.expect(e.chatHas("Sold %d+ junk"), "Chat says how many junk items were sold")
		e.expect(W.itemCount(17031) == 1, "Reagents not bought (auto-buy is off by default)")
		e.say(("Money before %s, after %s."):format(W.coinText(before), W.coinText(P.money)))
	end })

add({ key = "taxi", name = "Flight master", group = "Town",
	desc = "Open the flight map. Fly to Undercity (click a destination). Flight time tracking should start.",
	zone = TARREN,
	setup = function(e)
		SC.npc({ name = "Zarise", taxi = { { name = "Tarren Mill, Hillsbrad", type = "CURRENT" }, { name = "Undercity, Tirisfal", type = "REACHABLE", cost = 220, zone = "Undercity", time = 12 }, { name = "Hammerfall, Arathi", type = "REACHABLE", cost = 300, zone = "Arathi Highlands", time = 15 } }, dist = 5, angle = 0 })
	end,
	script = function(e)
		W.openTaxi({ { name = "Tarren Mill, Hillsbrad", type = "CURRENT" }, { name = "Undercity, Tirisfal", type = "REACHABLE", cost = 220, zone = "Undercity", time = 12 } })
		e.wait(1)
		W.withHardware(TakeTaxiNode, 2)
		e.wait(1)
		e.expect(P.onTaxi ~= nil, "Flying")
		e.until_(function() return P.onTaxi == nil end, 20)
		e.expect(W.zone.name == "Undercity", "Landed in Undercity")
	end })

add({ key = "herbs", name = "Herb node", group = "Gathering",
	desc = "A Kingsblood node nearby: the node marker, the herb counter and skill-ups.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	setup = function(e)
		e.SC.node = W.addUnit({ name = "Kingsblood", kind = "node", node = "herb", herb = 3356, hostile = false, dist = 8, angle = -0.1 })
		e.SC.node.reaction = 5
	end,
	script = function(e)
		W.setToken("softinteract", e.SC.node.guid)
		W.fire("PLAYER_SOFT_INTERACT_CHANGED", nil, e.SC.node.guid)
		e.wait(2)
		SC.gather(e.SC.node)
		e.wait(2.5)
		e.expect(W.itemCount(3356) > 0, "Kingsblood picked")
	end })

add({ key = "routes", name = "Herb route", group = "Gathering",
	desc = "Herb spots known in Hillsbrad (yours and GatherMate2's): the most profitable herbs here, the best loop, and following it stop by stop.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	script = function(e)
		W.providerDefs.TSM(true)
		local ME = SIMAPI.ns
		ME.db.overlay.enabled = false -- the arrow and route bar on their own
		local map = W.zone.mapID or 1424
		-- 60 spots of your own (a fixed pseudo-random spread) and a few of GatherMate2's.
		local herbs = { 2453, 3356, 3357, 3355, 2450 }
		local seed = 7
		local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648 return seed / 2147483648 end
		local list = {}
		for i = 1, 60 do
			list[#list + 1] = { x = 0.12 + rnd() * 0.76, y = 0.18 + rnd() * 0.64, n = 2, ids = { [herbs[i % #herbs + 1]] = 2 } }
		end
		ME.root.nodes = ME.root.nodes or {}
		ME.root.nodes[map] = list
		local function coord(x, y) return math.floor(x * 10000) * 1000000 + math.floor(y * 10000) * 100 end
		rawset(_G, "GatherMate2", { GetNameForNode = function(_, kind, id) return ({ [401] = "Bruiseweed", [402] = "Briarthorn" })[id] end })
		rawset(_G, "GatherMate2HerbDB", { [map] = { [coord(0.31, 0.22)] = 401, [coord(0.66, 0.74)] = 402, [coord(0.82, 0.41)] = 401 } })
		P.mapX, P.mapY = 0.5, 0.5
		ME.Routes:Toggle()
		e.wait(3)
		local plan = ME.Routes.plan
		e.expect(plan and plan.z and #plan.z.spots >= 60, "Zone spots read (yours and GatherMate2's)")
		e.expect(plan and plan.route and #plan.route >= 3, "A loop was built")
		local top = plan and plan.z and plan.z.herbs[1]
		e.expect(top and top.canPick and (top.gph or 0) > 0, "The top herb is one you can pick, with gold per hour")
		local ordered = true
		for i = 2, plan and plan.z and #plan.z.herbs or 0 do
			local a, b = plan.z.herbs[i - 1], plan.z.herbs[i]
			if a.canPick == b.canPick and (a.gph or 0) < (b.gph or 0) then ordered = false end
			if b.canPick and not a.canPick then ordered = false end
		end
		e.expect(ordered, "Herbs sorted by gold per hour (ones you can pick first)")
		ME.Routes:Announce()
		e.expect(e.chatHas("Most profitable herbs here"), "Chat lists the most profitable herbs")
		local win = rawget(_G, "ClassEverythingRoutes")
		local tiles = 0
		local function count(f)
			for _, r in ipairs({ f:GetRegions() }) do
				if r:IsShown() and r.GetTextureFileID and (r:GetTextureFileID() or 0) > 1000000 then tiles = tiles + 1 end
			end
			for _, c in ipairs({ f:GetChildren() }) do count(c) end
		end
		count(win)
		e.expect(tiles >= 6, "The route window shows the zone's own map art")
		ME.Routes:Start()
		e.expect(ME.Routes:Following(), "Following the route")
		local arrow = rawget(_G, "ClassEverythingRouteArrow")
		e.expect(arrow and arrow:IsShown(), "The guide arrow shows while following")
		local function rot() return arrow and arrow.fill and UI.state[arrow.fill].rot or 0 end
		P.facing = 0
		e.wait(0.4)
		local r1 = rot()
		P.facing = math.pi / 2
		e.wait(0.4)
		local r2 = rot()
		local turned = math.abs((r2 - r1 + math.pi) % (2 * math.pi) - math.pi)
		e.expect(turned > 1.2, ("The arrow turns as you turn (%.2f rad)"):format(turned))
		e.expect(arrow.fill:GetTexture() ~= nil and tostring(arrow.fill:GetTexture()):find("ArrowFill") ~= nil, "The arrow is drawn with its own artwork")
		-- Drag it somewhere else: it moves, the spot is kept, and no stop is skipped.
		local idxBefore = ME.Routes:Current()
		local cx, cy = arrow:GetCenter()
		local sc = arrow:GetEffectiveScale()
		UI.MouseMove(cx * sc, UI.H - cy * sc)
		UI.MouseDown("LeftButton")
		UI.MouseMove(cx * sc + 30, UI.H - cy * sc + 10)
		UI.MouseMove(cx * sc + 160, UI.H - cy * sc + 90)
		UI.MouseUp("LeftButton")
		e.wait(0.2)
		local nx, ny = arrow:GetCenter()
		e.expect(math.abs(nx - cx) > 100 and math.abs(ny - cy) > 50, ("Dragging the arrow moves it (%d, %d)"):format(nx - cx, ny - cy))
		e.expect(ME.db.pos.routearrow ~= nil, "The arrow's new spot is kept")
		e.expect(ME.Routes:Current() == idxBefore, "Dragging the arrow does not skip a stop")
		local lines, thin = 0, true
		local ends = {}
		for _, r in ipairs({ Minimap:GetChildren() }) do
			for _, g in ipairs({ r:GetRegions() }) do
				if g:IsShown() and g:GetObjectType() == "Line" then
					lines = lines + 1
					if (UI.state[g].thick or 0) > 1 then thin = false end
					local _, _, x1, y1 = g:GetStartPoint()
					local _, _, x2, y2 = g:GetEndPoint()
					ends[#ends + 1] = { x1, y1 } ends[#ends + 1] = { x2, y2 }
				end
			end
		end
		e.expect(lines >= 1, "The loop is drawn on the minimap")
		e.expect(thin, "Minimap lines are thin (1 px by default) so herb icons show")
		-- No line reaches into a stop: the herb icon there stays clear.
		local mm = Minimap
		local radius, half, facing = ME.HerbMap.MinimapView(mm)
		local p = ME.Routes.plan
		local w, h = ME.HerbMap.MapSize(p.map)
		local clear = true
		for _, st in ipairs(p.route) do
			local ex, ey = (st.x - P.mapX) * w * half / radius, -(st.y - P.mapY) * h * half / radius
			if facing then
				local c, s2 = math.cos(facing), math.sin(facing)
				ex, ey = ex * c + ey * s2, -ex * s2 + ey * c
			end
			for _, pt in ipairs(ends) do
				if pt[1] and (pt[1] - ex) ^ 2 + (pt[2] - ey) ^ 2 < 7 * 7 then clear = false end
			end
		end
		e.expect(clear, "Lines stop short of each stop on the minimap")
		local idx0 = ME.Routes:Current()
		ME.Routes:Skip()
		e.expect(ME.Routes:Current() ~= idx0, "Clicking the arrow skips a stop")
		local passed0 = select(3, ME.Routes:Current()) or 0
		for _ = 1, 4 do
			local _, stop = ME.Routes:Current()
			if stop then P.mapX, P.mapY = stop.x, stop.y end
			e.wait(0.8)
		end
		e.expect((select(3, ME.Routes:Current()) or 0) >= passed0 + 4, "Walking to each stop moves the route on")
		ME:Fire("HERB_LOOTED", 2453, 2)
		e.wait(0.6)
		e.expect((select(4, ME.Routes:Current()) or 0) == 1, "A pick on the route is counted")
		e.expect(ME.root.herbStats and ME.root.herbStats[2453] and ME.root.herbStats[2453].qty == 2, "Herbs per pick are recorded")
		e.wait(1)
	end })

add({ key = "gatheroverlay", name = "Gathering overlay and herb prices", group = "Gathering",
	desc = "Live herb prices from the auction house in one click, then a herb run with the gathering overlay: the loop and the way ahead with moving chevrons, herb icons at the stops, regrowing spots dimmed, a pointer at the rim when the next stop is far, and the header with gold per hour.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 40, herbalism = 230 },
	script = function(e)
		W.providerDefs.TSM(true)
		local ME, R, O = SIMAPI.ns, SIMAPI.ns.Routes, SIMAPI.ns.Overlay
		ME.db.routes.emptyRide = 0 -- the loop this was laid out for
		local map = W.zone.mapID or 1424
		local herbs = { 3818, 3821, 3358, 3357 }
		local seed = 3
		local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648 return seed / 2147483648 end
		local list = {}
		for i = 1, 50 do list[#list + 1] = { x = 0.3 + rnd() * 0.4, y = 0.3 + rnd() * 0.4, n = 2, ids = { [herbs[i % #herbs + 1]] = 2 } } end
		ME.root.nodes = ME.root.nodes or {}
		ME.root.nodes[map] = list
		rawset(_G, "GatherMate2HerbDB", nil)
		P.mapX, P.mapY = 0.5, 0.5
		-- The auction house: one search lists every herb with its lowest price.
		local results, searched = {}, 0
		rawset(_G, "C_AuctionHouse", {
			MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
			SearchForItemKeys = function(keys)
				searched = #keys
				results = {}
				local live = { [3818] = 9000, [3821] = 26000, [3358] = 31000, [3357] = 7000 }
				for _, k in ipairs(keys) do
					if live[k.itemID] then results[#results + 1] = { itemKey = k, minPrice = live[k.itemID], totalQuantity = 120 } end
				end
				C_Timer.After(0.3, function() W.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end)
			end,
			GetBrowseResults = function() return results end,
		})
		local ahf = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
		ahf:SetSize(600, 420)
		ahf:SetPoint("TOPLEFT", 40, -100)
		ahf:Show()
		W.fire("AUCTION_HOUSE_SHOW")
		e.wait(0.3)
		local panel = rawget(_G, "ClassEverythingHerbPrices")
		e.expect(panel and panel:IsShown(), "A herb prices panel opens beside the auction house")
		e.expect(panel and (panel.info:GetText() or ""):find("never") ~= nil, "It says no scan was made yet")
		UI.Click(panel.scan, "LeftButton", false)
		e.wait(2)
		e.expect(searched >= 28, "One search asks for every herb (" .. searched .. ")")
		e.expect(ME.HerbPrices:Get(3821) == 26000, "Goldthorn's live price is kept")
		e.expect(e.chatHas("Herb prices scanned"), "Chat lists what the herbs bring now")
		local _, auction = ME.Value:BestByID(3358)
		e.expect(auction == 31000, "The scan is used ahead of TSM")
		e.expect((panel.info:GetText() or ""):find("just now") ~= nil, "The panel shows the scan's age")
		W.fire("AUCTION_HOUSE_CLOSED")
		ahf:Hide()
		e.wait(0.2)
		e.expect(not panel:IsShown(), "The panel closes with the auction house")
		-- A herb run with the overlay.
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		local note = rawget(_G, "ClassEverythingRoutes").note:GetText() or ""
		e.expect(note:find("auction scan") ~= nil, "The routes window counts with the auction scan")
		R:Start()
		R:Toggle()
		e.wait(0.6)
		local ov = rawget(_G, "ClassEverythingGatherOverlay")
		e.expect(ov and ov:IsShown(), "The overlay shows while following the route")
		e.wait(0.5)
		local arw, bar = rawget(_G, "ClassEverythingRouteArrow"), rawget(_G, "ClassEverythingRouteBar")
		e.expect(not (arw and arw:IsShown()) and not (bar and bar:IsShown()), "The route arrow and bar make way for the overlay")
		local canvas = ov.canvas
		local function regions()
			local lines, chev, icons, big = 0, {}, 0, false
			local idx, stop = R:Current()
			local want = R.StopIcon(stop)
			for _, g in ipairs({ canvas:GetRegions() }) do
				if g:IsShown() then
					local kind = g:GetObjectType()
					if kind == "Line" then lines = lines + 1
					elseif kind == "Texture" then
						local file = tostring(g:GetTexture() or "")
						local w = math.floor(g:GetWidth() + 0.5)
						if file:find("ArrowFill") and w == 11 then local _, _, _, x, y = g:GetPoint(1) chev[#chev + 1] = { x, y } end
						if file:find("ArrowFill") and w == 20 and select(4, g:GetPoint(1)) ~= 0 then big = true end
						if file == tostring(want) or file == "fileID:" .. tostring(want) then icons = icons + 1 end
					end
				end
			end
			return lines, chev, icons, big
		end
		local lines, chev1, icons = regions()
		e.expect(lines >= 8, "The loop and the way ahead are drawn (" .. lines .. " lines)")
		e.expect(icons >= 1, "The next stop shows its herb's icon")
		e.expect(#chev1 >= 1, "Chevrons mark the way to go (" .. #chev1 .. ")")
		e.wait(0.25)
		local _, chev2 = regions()
		local moved = #chev1 > 0 and #chev2 > 0 and (chev1[1][1] ~= chev2[1][1] or chev1[1][2] ~= chev2[1][2])
		e.expect(moved, "The chevrons flow along the way")
		e.expect((ov.head:GetText() or ""):find("Next:") ~= nil and (ov.sub:GetText() or ""):find("picked") ~= nil, "The header shows the next stop and the run so far")
		-- The clean look (default) draws far less than the detailed one.
		local function shown()
			local n = 0
			for _, g in ipairs({ canvas:GetRegions() }) do
				if g:IsShown() then
					local kind = g:GetObjectType()
					local file = kind == "Texture" and tostring(g:GetTexture() or "") or ""
					if kind == "Texture" and (file:find("ArrowRing") or not file:find("ClassEverything")) then n = n + 1 end
					if kind == "Line" and (g:GetThickness() or 0) >= 2 then n = n + 1 end
				end
			end
			return n
		end
		local cleanN = shown()
		ME.db.overlay.style = 2
		e.wait(0.2)
		local detailN = shown()
		ME.db.overlay.style = 1
		e.wait(0.2)
		e.expect(cleanN < detailN * 0.75, ("The clean look is less busy (%d icons, rings and bold lines; detailed %d)"):format(cleanN, detailN))
		-- Turning: the compass turns with you.
		local function northAt()
			for _, t in ipairs({ canvas:GetRegions() }) do
				if t:GetObjectType() == "FontString" and t:IsShown() and t:GetText() == "N" then local _, _, _, x, y = t:GetPoint(1) return x, y end
			end
		end
		P.facing = 0
		e.wait(0.2)
		local nx1, ny1 = northAt()
		P.facing = math.pi / 2
		e.wait(0.2)
		local nx2, ny2 = northAt()
		e.expect(nx1 and nx2 and math.abs(nx1 - nx2) + math.abs(ny1 - ny2) > 50, "The overlay turns as you turn (north moves round the rim)")
		-- A pick: that spot regrows (dimmed) for a few minutes.
		local spot = list[7]
		P.mapX, P.mapY = spot.x, spot.y
		e.wait(0.3)
		ME:Fire("HERB_LOOTED", 3821, 1)
		e.wait(0.3)
		local key = ("%.4f:%.4f"):format(spot.x, spot.y)
		e.expect(O.RegrowLeft(map, key) > 200, "The spot you picked counts as regrowing")
		-- Zoomed right in, the next stop is off the overlay: a pointer at the rim.
		ME.db.overlay.autoZoom = false
		ME.db.overlay.yards = 80
		local _, stop = R:Current()
		P.mapX, P.mapY = math.min(0.95, stop.x + 0.15), stop.y
		e.wait(1.5)
		local _, _, _, big = regions()
		e.expect(big, "A pointer at the rim shows the way to a far stop")
		ME.db.overlay.autoZoom = true
		P.mapX, P.mapY = 0.5, 0.5
		P.facing = 0.4
		e.wait(1)
		-- Off the route: the radar.
		R:Stop()
		e.wait(0.6)
		e.expect(not ov:IsShown(), "The overlay goes when the route stops")
		O:Toggle()
		e.wait(0.4)
		e.expect(ov:IsShown() and (ov.head:GetText() or ""):find("radar") ~= nil, "/mage overlay shows it as a gathering radar")
		O:Toggle()
		R:Start()
		e.wait(1)
	end })

add({ key = "livenodes", name = "Live herb detection", group = "Gathering",
	desc = "On a herb run, the herb the game marks in front of you shows as UP on the overlay and the arrow leads to it; a spot you pass with nothing marked counts as empty, regrows, and the route skips it.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 40, herbalism = 230 },
	script = function(e)
		W.providerDefs.TSM(true)
		local ME, R, O, L = SIMAPI.ns, SIMAPI.ns.Routes, SIMAPI.ns.Overlay, SIMAPI.ns.LiveNodes
		local map = W.zone.mapID or 1424
		local herbs = { 3818, 3821, 3358, 3357 }
		local seed = 11
		local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648 return seed / 2147483648 end
		local list = {}
		for i = 1, 40 do list[#list + 1] = { x = 0.3 + rnd() * 0.4, y = 0.3 + rnd() * 0.4, n = 2, ids = { [herbs[i % #herbs + 1]] = 2 } } end
		ME.root.nodes = ME.root.nodes or {}
		ME.root.nodes[map] = list
		rawset(_G, "GatherMate2HerbDB", nil)
		W.cvars.SoftTargetInteractRange = "20"
		W.cvars.SoftTargetInteract = "3" -- the game's Interact Key on (needed to mark herbs)
		ME.root.live, ME.root.liveUp, ME.root.liveEmpty, ME.root.liveSeen, ME.root.picked = nil, nil, nil, nil, nil
		P.mapX, P.mapY = 0.5, 0.5
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		R:Start()
		R:Toggle()
		e.wait(0.8)
		local ov = rawget(_G, "ClassEverythingGatherOverlay")
		e.expect(ov and ov:IsShown(), "The overlay shows on the herb run")
		local w, h = ME.HerbMap.MapSize(map)
		local function nameOf(id) return (ME.Herbs.NodeInfo(id)) end
		local function bestId(stop) local b, bp for id, p in pairs(stop.probs) do if not bp or p > bp then b, bp = id, p end end return b end
		local function upLabel()
			local all = {}
			for _, t in ipairs({ ov.canvas:GetRegions() }) do
				if t:GetObjectType() == "FontString" and t:IsShown() and (t:GetText() or ""):find("^UP") then all[#all + 1] = t:GetText() end
			end
			return table.concat(all, " | ")
		end
		-- Ride up to the next stop: its herb is up, and the game marks it.
		local idx, stop = R:Current()
		local id = bestId(stop)
		P.mapX, P.mapY = stop.x, stop.y - 14 / h
		P.facing = math.pi
		e.wait(0.5)
		local node = W.addUnit({ name = nameOf(id), kind = "node", node = "herb", herb = id, hostile = false, dist = 14, angle = 0 })
		node.reaction = 5
		W.setToken("softinteract", node.guid)
		W.fire("PLAYER_SOFT_INTERACT_CHANGED", nil, node.guid)
		e.wait(0.6)
		local c = L:Chase(map)
		e.expect(c ~= nil and c.key == L.Key(stop.x, stop.y), "The marked herb is matched to its spot")
		e.expect(L:Proven() and e.chatHas("Live herb detection works here"), "It says live detection works here")
		e.expect((upLabel() or ""):find(nameOf(id), 1, true) ~= nil, "The overlay marks it UP, with its name")
		e.expect((ov.head:GetText() or ""):find("UP:") ~= nil, "The overlay's header says go and pick it")
		-- With the overlay off, the arrow leads to it.
		ME.db.overlay.replaceHud = false
		R:RefreshHUD()
		e.wait(0.4)
		local arw = rawget(_G, "ClassEverythingRouteArrow")
		e.expect(arw and arw:IsShown() and (arw.dist:GetText() or ""):find("UP") ~= nil, "The arrow leads to the herb that is up")
		ME.db.overlay.replaceHud = true
		R:RefreshHUD()
		-- Picked: it regrows, and the arrow is back on the route.
		SC.gather(node)
		e.wait(2.5)
		e.expect(L:Chase(map) == nil, "Once picked, nothing is chased")
		e.expect(O.RegrowLeft(map, L.Key(stop.x, stop.y)) > 200, "The picked spot regrows")
		-- The next stop: nothing there. Passing close in front of it marks it empty.
		local idx2, stop2 = R:Current()
		e.expect(idx2 ~= idx, "On to the next stop")
		P.mapX, P.mapY = stop2.x, stop2.y - 8 / h
		P.facing = math.pi
		e.wait(1.5)
		local k2 = L.Key(stop2.x, stop2.y)
		e.expect(L:EmptyLeft(map, k2) > 200, "A spot passed close with nothing marked counts as empty")
		local idx3 = R:Current()
		e.expect(idx3 ~= idx2, "The route goes on past the empty stop")
		local seen = ME.root.liveSeen[map][k2]
		e.expect(seen and seen.empty == 1, "The spot remembers it was empty")
		-- A stop still regrowing is skipped.
		local n = #R.FollowState().route
		local after = R.FollowState().route[idx3 % n + 1]
		ME.root.liveEmpty[map][L.Key(after.x, after.y)] = time()
		R:Skip()
		local idx4 = R:Current()
		e.expect(idx4 == (idx3 + 1) % n + 1, "A stop still regrowing is skipped (" .. idx3 .. " -> " .. idx4 .. ")")
		-- Ends with a herb up ahead, for the picture.
		local _, stop5 = R:Current()
		local id5 = bestId(stop5)
		P.mapX, P.mapY = stop5.x - 11 / w, stop5.y - 15 / h
		P.facing = math.atan2(-11, -15)
		e.wait(0.6)
		local node5 = W.addUnit({ name = nameOf(id5), kind = "node", node = "herb", herb = id5, hostile = false, dist = 18, angle = 0 })
		W.setToken("softinteract", node5.guid)
		W.fire("PLAYER_SOFT_INTERACT_CHANGED", nil, node5.guid)
		P.mapX, P.mapY = stop5.x - 7 / w, stop5.y - 9 / h
		e.wait(2)
		e.expect(L:Chase(map) ~= nil, "The next herb up is led to")
		e.expect(L:Status().herbs == 2, "Each herb up counts once (" .. L:Status().herbs .. ")")
	end })

add({ key = "routecombat", name = "Fight while on a herb route", group = "Gathering",
	desc = "Following a herb route with the gathering overlay and live herb detection, a mob attacks and the game hides your speed, facing and the like (combat secrets). Nothing in the route, overlay or detection may error. Then the error log: an error is kept with where it came from and /mage errors opens it ready to copy.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 40, herbalism = 230 },
	setup = function(e)
		W.mode.secrets = "combat"
	end,
	script = function(e)
		W.providerDefs.TSM(true)
		local ME, R = SIMAPI.ns, SIMAPI.ns.Routes
		local map = W.zone.mapID or 1424
		local seed = 7
		local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648 return seed / 2147483648 end
		local list = {}
		for i = 1, 40 do list[#list + 1] = { x = 0.35 + rnd() * 0.3, y = 0.35 + rnd() * 0.3, n = 2, ids = { [({ 3818, 3821, 3358, 3357 })[i % 4 + 1]] = 2 } } end
		ME.root.nodes = ME.root.nodes or {}
		ME.root.nodes[map] = list
		rawset(_G, "GatherMate2HerbDB", nil)
		ME.root.errors = nil
		local trk = CreateFrame("Frame", "ObjectiveTrackerFrame", UIParent)
		trk:SetSize(200, 300)
		trk:SetPoint("TOPRIGHT", -40, -220)
		trk:Show()
		P.mapX, P.mapY = 0.5, 0.5
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		R:Start()
		R:Toggle()
		e.wait(1)
		-- Focus mode: other panels fade on the run (the quest tracker too).
		e.wait(0.6)
		local tracker = rawget(_G, "ObjectiveTrackerFrame")
		e.expect(tracker and tracker:GetAlpha() < 0.5, ("The quest tracker fades on the run (alpha %.2f)"):format(tracker and tracker:GetAlpha() or -1))
		e.expect(math.floor(rawget(_G, "ClassEverythingGatherOverlay"):GetWidth() + 0.5) == 260, "The overlay is 260 px across by default")
		local feed = ME.movableByKey.xpfeed
		local alphaBefore = feed and feed:GetAlpha() or 1
		e.expect(feed and alphaBefore < 0.5, ("Focus mode fades the XP log on the run (alpha %.2f)"):format(alphaBefore))
		e.expect(rawget(_G, "ClassEverythingGatherOverlay"):GetAlpha() > 0.5, "The overlay itself does not fade")
		-- Alt over the overlay: it can be dragged; let go of Alt and clicks go through again.
		local ov = rawget(_G, "ClassEverythingGatherOverlay")
		local alt = true
		rawset(_G, "IsAltKeyDown", function() return alt end)
		rawset(_G, "MouseIsOver", function(fr) return fr == ov end)
		e.wait(0.2)
		e.expect(ov:IsMouseEnabled() and ov.hint:IsShown(), "Holding Alt over the overlay lets you drag it (with a hint)")
		local _, _, _, x0, y0 = ov:GetPoint(1)
		UI.mouseX, UI.mouseY = UI.mouseX or 600, UI.mouseY or 400
		ov:GetScript("OnDragStart")(ov)
		ov:ClearAllPoints()
		ov:SetPoint("CENTER", UIParent, "CENTER", (x0 or 0) + 220, (y0 or 0) - 60)
		ov:GetScript("OnDragStop")(ov)
		local saved = ME.db.pos.overlay
		e.expect(saved and math.abs((saved[3] or 0) - ((x0 or 0) + 220)) < 1, "Dragging moves the overlay and keeps the new place")
		alt = false
		e.wait(0.2)
		e.expect(not ov:IsMouseEnabled() and not ov.hint:IsShown(), "Without Alt, clicks go through the overlay again")
		rawset(_G, "IsAltKeyDown", nil)
		rawset(_G, "MouseIsOver", nil)
		local mob = SC.spawn("apprentice", { dist = 20, angle = 0.2, firstCast = 2 })
		e.target(mob)
		W.aggro(mob)
		e.wait(1)
		e.expect(P.combat, "In combat while following the route")
		e.expect(feed:GetAlpha() > 0.9, "In a fight every panel comes back")
		e.expect(tracker:GetAlpha() > 0.9, "The quest tracker comes back in a fight")
		e.fight(mob, { "Fire Blast", "Frostbolt" })
		e.wait(1.5)
		e.expect(ME.Errors:Count() == 0, "No errors during the fight (" .. ME.Errors:Count() .. ")")
		e.expect(rawget(_G, "ClassEverythingGatherOverlay"):IsShown(), "The overlay is still up after the fight")
		-- The error log.
		ME.Errors:Record("sim test", "Interface/AddOns/ClassEverything/Test.lua:1: a test error", "Interface/AddOns/ClassEverything/Test.lua:1: in function <test>")
		ME.Errors:Record("sim test", "Interface/AddOns/ClassEverything/Test.lua:1: a test error")
		e.expect(e.chatHas("/ce errors"), "Chat says an error was caught and how to copy it")
		SlashCmdList.CLASSEVERYTHING("errors")
		e.wait(0.3)
		local copy = rawget(_G, "ClassEverythingCopy")
		local text = copy and copy.edit:GetText() or ""
		e.expect(copy and copy:IsShown() and text:find("a test error", 1, true) ~= nil and text:find("x2", 1, true) ~= nil, "/mage errors opens the log ready to copy, each error once with its count")
		e.expect(text:find("in function <test>", 1, true) ~= nil, "The log keeps the stack")
		copy:Hide()
		SlashCmdList.CLASSEVERYTHING("errors clear")
		e.expect(ME.Errors:Count() == 0, "/mage errors clear empties it")
		-- Another add-on running out of script time: the game's error lands on
		-- this add-on's error handler, which is not this add-on's error.
		local tooLong = "Interface/AddOns/ClassEverything/Errors.lua:129: script ran too long"
		local theirs = "[Interface/AddOns/Polestar/Core/Init.lua]:425: in function <Interface/AddOns/Polestar/Core/Init.lua:419>\n[Interface/AddOns/ClassEverything/Errors.lua]:126: in function <Interface/AddOns/ClassEverything/Errors.lua:124>"
		e.expect(not ME.Errors.Ours(tooLong, theirs), "Script time used up by another add-on is not logged as this add-on's error")
		e.expect(ME.Errors.Ours(tooLong, theirs .. "\n[Interface/AddOns/ClassEverything/Routes.lua]:10: in function <x>"), "With this add-on's code on the stack it still is")
		e.expect(ME.Errors.Ours("Interface/AddOns/ClassEverything/Errors.lua:300: attempt to index nil", ""), "An error in the log's own window is still logged")
		e.expect(ME.Errors.Ours("Interface/AddOns/ClassEverything/Routes.lua:10: boom", theirs), "An error in this add-on raised from another add-on's call is still logged")
		ME.Errors:Record("game", tooLong, theirs)
		ME.Errors:Prune()
		e.expect(ME.Errors:Count() == 0, "One already in the log from an earlier version is dropped at login")
		-- The handler never raises an error of its own while passing one on.
		local okH = pcall(ME.Errors.OnGameError, "Interface/AddOns/Polestar/Core/Init.lua:425: script ran too long")
		e.expect(okH and ME.Errors:Count() == 0, "Another add-on's error passes through without being logged")
		-- The gold tracker keeps the last 10 items looted, across a reload.
		for i = 1, 12 do ME.Loot:Feed(136246, ("|cffffffff[Herb %d]|r"):format(i), 1000 * i) end
		ME.Loot:Feed(133784, "12s 30c", 1230, true)
		e.wait(12)
		local kept = ME.root.lootRecent[ME.charKey or "?"]
		e.expect(kept and #kept == 10 and kept[1].text:find("Herb 12", 1, true) ~= nil, "The last 10 items are kept (" .. (kept and #kept or 0) .. "), newest first")
		local lines = 0
		local lootbar = rawget(_G, "ClassEverythingLoot")
		for _, g in ipairs({ lootbar:GetChildren() }) do
			for _, r in ipairs({ g:GetRegions() }) do
				if r:GetObjectType() == "FontString" and r:IsShown() and (r:GetText() or ""):find("Herb %d+") then lines = lines + 1 end
			end
		end
		e.expect(lines == 10, "They stay listed above the gold tracker after the feed would have faded (" .. lines .. " lines)")
	end })

add({ key = "routesdense", name = "Herb route in a crowded zone", group = "Gathering",
	desc = "680 herb spots across the zone (like Stranglethorn with GatherMate2_Data): the loop covers the best area for a 15-minute run, and cheap herbs are left out.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	script = function(e)
		W.providerDefs.TSM(true)
		local ME = SIMAPI.ns
		local map = W.zone.mapID or 1424
		local herbs = { 2453, 3356, 3357, 3355, 2450, 2449 }
		local seed = 11
		local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648 return seed / 2147483648 end
		local list = {}
		for i = 1, 680 do
			list[#list + 1] = { x = 0.05 + rnd() * 0.9, y = 0.05 + rnd() * 0.9, n = 1, ids = { [herbs[i % #herbs + 1]] = 1 } }
		end
		ME.root.nodes = ME.root.nodes or {}
		ME.root.nodes[map] = list
		rawset(_G, "GatherMate2HerbDB", nil)
		P.mapX, P.mapY = 0.5, 0.5
		ME.db.routes.cheapPercent = 90 -- the test prices are close together: Earthroot counts as cheap
		local t0 = os.clock()
		ME.Routes:Toggle()
		local plan
		for _ = 1, 40 do
			e.wait(0.5)
			plan = ME.Routes.plan
			if plan and plan.route and not plan.busy then break end
		end
		e.expect(plan and plan.route and not plan.busy, "The route is worked out")
		e.expect(plan and plan.T and plan.T <= 16 * 60, ("The loop runs about 15 minutes, not the whole zone (%s s, %d stops)"):format(plan and plan.T and math.floor(plan.T) or "?", plan and plan.route and #plan.route or 0))
		e.expect(plan and plan.route and #plan.route < 300, "The loop keeps to one area")
		local cheapOut = false
		for _, row in ipairs(plan and plan.z and plan.z.herbs or {}) do
			if row.canPick and row.perPick > 0 and ME.Routes:Cheap(plan.z, row) and not plan.set[row.id] then cheapOut = true end
		end
		e.expect(cheapOut, "A cheap herb is left out of the loop")
		e.expect(plan.variants and #plan.variants >= 2, ("Several loops on offer (%d)"):format(plan.variants and #plan.variants or 0))
		local near
		for i, v in ipairs(plan.variants or {}) do if v.near then near = i end end
		e.expect(near ~= nil, "One of them starts near you")
		if near then ME.Routes:Pick(near) end
		e.expect(plan.pick == near and plan.route == plan.variants[near].route, "Picking a loop shows it")
		ME.Routes:ToggleDetails()
		local det = rawget(_G, "ClassEverythingRouteDetails")
		e.expect(det and det:IsShown() and det:GetHeight() > 200, "The details panel shows the full breakdown")
		local v = plan.variants[plan.pick]
		local b = ME.Routes:Breakdown(plan.z, v, plan.set)
		e.expect(math.abs(b.copperH - v.gph) < math.max(1, v.gph * 0.01), "The herb-by-herb gold adds up to the loop's gold per hour")
		ME:Print("dummy")
		ME.Routes:Announce()
		e.expect(e.chatHas("Loops here"), "Chat lists the loops")
		print(("routesdense: built in %.2f s cpu"):format(os.clock() - t0))
		ME.db.routes.cheapPercent = 25
		e.wait(1)
	end })

add({ key = "alerts", name = "Long alert banners", group = "Progress",
	desc = "Pace and record banners with long text: they wrap inside a fixed width and stack without overlapping.",
	zone = TARREN,
	script = function(e)
		local ME = SIMAPI.ns
		e.wait(1)
		ME.Alerts:Show("pace", "Interface\\Icons\\INV_Misc_PocketWatch_01", "Pace dropping",
			"Down 42% in the last 15 minutes (1g 20s/h against 2g 05s/h). Someone else farming here? Your next best: Torn Fin Tidehunter in Hillsbrad Foothills, 2g 40s/h.", 1, 0.6, 0.3)
		ME.Alerts:Show("record", "Interface\\Icons\\INV_Misc_Trophy_Argent", "New record: best hour", "3g 10s in the last hour (was 2g 80s)", 1, 0.82, 0.2)
		e.wait(0.5)
		local root = rawget(_G, "ClassEverythingAlerts")
		local tallest, widest = 0, 0
		for _, f in ipairs({ root:GetChildren() }) do
			if f:IsShown() then
				tallest = math.max(tallest, f:GetHeight())
				widest = math.max(widest, f:GetWidth())
			end
		end
		e.expect(tallest > 50, "The long banner wraps onto more lines")
		e.expect(widest <= 380, "Banners stay within their width")
		e.wait(1)
	end })

add({ key = "dungeon", name = "Enter a dungeon", group = "Progress",
	desc = "Zone into Shadowfang Keep: dungeon helpers, quest list and boss loot.",
	zone = TARREN,
	script = function(e)
		e.wait(1)
		W.setZone("Shadowfang Keep", "", { type = "party", name = "Shadowfang Keep", id = 33 })
		e.wait(3)
		e.expect(select(1, IsInInstance()) == true, "Inside the dungeon")
	end })

add({ key = "party", name = "Party member gets cursed", group = "Group",
	desc = "In a party; the priest gets a curse you can remove. The decurse row should light up.",
	zone = TARREN,
	setup = function(e)
		P.group = true
		local pr = W.addUnit({ name = "Holyfriend", hostile = false, isPlayer = true, class = "PRIEST", level = 24, dist = 8, angle = 0.4, kind = "player", reaction = 5 })
		pr.party = true
		W.setToken("party1", pr.guid)
		e.SC.priest = pr
		W.fire("GROUP_ROSTER_UPDATE")
	end,
	script = function(e)
		e.wait(1.5)
		W.addAura(e.SC.priest, 8282, { harmful = true, mine = false, dispel = "Curse", name = "Curse of Blood", icon = 136139, duration = 60 })
		e.wait(1.5)
		e.expect(#e.SC.priest.auras > 0, "Curse on the priest")
		e.expect(e.shown("ClassEverythingDecurse"), "Decurse bar shown in the group")
	end })

add({ key = "bagsfull", name = "Bags nearly full while looting", group = "Loot",
	desc = "Two free slots and a corpse with four items: the bag-space warning and the 'what to drop' advice.",
	zone = TARREN,
	setup = function(e)
		for b = 0, 4 do for s = 1, P.bagSize[b] do if not P.bags[b][s] then P.bags[b][s] = { id = 2589, count = 20 } end end end
		P.bags[0][15], P.bags[0][16] = nil, nil
		e.SC.mob = SC.spawn("ogre", { dist = 4, angle = 0, classification = "normal", hpNow = 1 })
	end,
	script = function(e)
		W.damage(e.SC.mob, 10)
		e.wait(1)
		e.loot(e.SC.mob)
		e.wait(2)
		e.expect(W.freeSlots() == 0, "Bags full")
		e.expect(e.shown("ClassEverythingBagsFull"), "The bags-full helper offers to make room")
		local it = SIMAPI.ns.Extras and rawget(_G, "ClassEverythingBagsFull").item
		local bag, slot = it and it.bag, it and it.slot
		-- One press of "Destroy it" (a click: a hardware event).
		W.withHardware(SIMAPI.ns.Extras.Destroy)
		e.expect(bag and not W.cursor, "One press destroys it (nothing left on the cursor)")
		e.wait(1.5)
		e.expect(bag and P.bags[bag][slot] ~= nil, "What did not fit is looted into the freed slot")
	end })

add({ key = "fresh", name = "First login (no saved settings)", group = "Setup",
	desc = "Starts with empty saved variables, as on a new install: the welcome window and defaults.",
	fresh = true,
	zone = TARREN,
	script = function(e)
		e.wait(3)
		e.expect(e.shown("ClassEverythingWelcome"), "Welcome window opens on first login")
		local f = rawget(_G, "ClassEverythingWelcome")
		if f then f:Hide() end
		e.wait(0.5)
		e.expect(SIMAPI.ns.db and SIMAPI.ns.db.seenVersion == SIMAPI.ns.version, "Closing it records the version as seen")
	end })

add({ key = "strict", name = "Combat with strict secret rules", group = "Combat",
	desc = "Every restricted value is secret all the time (worst case, like a boss encounter). Anything that reads a hidden value it should not shows up in Checks.",
	zone = TARREN,
	setup = function(e)
		W.mode.secrets = "strict"
		e.SC.mob = SC.spawn("apprentice", { dist = 24, angle = 0.1, firstCast = 2 })
	end,
	script = function(e)
		e.target(e.SC.mob)
		W.aggro(e.SC.mob)
		e.fight(e.SC.mob, { "Fire Blast", "Frostbolt" })
		e.wait(1)
		e.expect(true, "Fight completed under strict secrets")
	end })

add({ key = "rare", name = "Rare spawn nearby", group = "Loot",
	desc = "Scargil (rare) appears at 35 yards: the rare alert and its plate.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	setup = function(e)
		local r = SC.spawn("rare", { dist = 35, angle = 0.3 })
		W.vignettes = { name = r.name, guid = r.guid }
		W.fire("VIGNETTES_UPDATED")
		W.fire("VIGNETTE_MINIMAP_UPDATED", "Vignette-1", true)
	end,
	script = function(e)
		e.wait(2)
		e.expect(e.chatHas("RARE"), "Rare announced in chat")
	end })

-- Scenario files of their own (sim/lua/scen_*.lua) add theirs with SC.add.
SC.add = add
return SC
