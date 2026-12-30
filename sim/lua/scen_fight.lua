-- Class Everything simulator: fight scenarios (HUD reactions, sheep tracking,
-- interrupts, wards, mana). Each one proves a fix or a feature of the
-- combat helpers in State.lua / Rotation.lua / Range.lua / SheepButton.lua.
local SC = SIMSCENARIOS; local W, UI = SIMWORLD, SIMUI; local P = W.player; local add = SC.add
local TARREN = { "Hillsbrad Foothills", "Tarren Mill" }

local function ME() return SIMAPI.ns end
local function build() return ME().Rotation:Build() end
local function reactKey() local r = build().reaction return r and r.key end
local function reactReason() local r = build().reaction return r and r.reason or "" end
local function queueHas(key, reasonPat)
	for _, e in ipairs(build().queue) do
		if e.key == key and (not reasonPat or (e.reason or ""):find(reasonPat)) then return true end
	end
	return false
end
local function strict() return W.mode.secrets == "strict" end

-- An enemy starts a cast (or channel) that lasts `dur` seconds, as the
-- client reports it: start event (a channel also reports "succeeded").
local castSeq = 0
local function startCast(u, id, channel, dur)
	castSeq = castSeq + 1
	local sp = W.spell(id) or { name = "Mind Flay", cast = 3000, icon = 136208 }
	local guid = ("Cast-3-4455-0-10-%d-%010X"):format(id, 900000 + castSeq)
	u.cast = { id = id, s = sp, guid = guid, start = W.now, endAt = W.now + (dur or 8), channel = channel }
	if channel then
		W.fireUnit("UNIT_SPELLCAST_CHANNEL_START", u, guid, id)
		W.fireUnit("UNIT_SPELLCAST_SUCCEEDED", u, guid, id)
	else
		W.fireUnit("UNIT_SPELLCAST_START", u, guid, id)
		if u.interruptible == false then W.fireUnit("UNIT_SPELLCAST_NOT_INTERRUPTIBLE", u) end
	end
end
local function stopCast(u)
	local c = u.cast
	if not c then return end
	u.cast = nil
	if c.channel then W.fireUnit("UNIT_SPELLCAST_CHANNEL_STOP", u, c.guid, c.id)
	else W.fireUnit("UNIT_SPELLCAST_STOP", u, c.guid, c.id) end
end
local function noGems()
	for bag = 0, 4 do
		for slot, it in pairs(P.bags[bag]) do
			if it.id == 5514 or it.id == 5513 or it.id == 8007 or it.id == 8008 then P.bags[bag][slot] = nil end
		end
	end
end
-- Counts an add-on message from the start of the scenario.
local function counter(msg)
	local n = { v = 0 }
	ME():Listen(msg, function() n.v = n.v + 1 end)
	return n
end

add({ key = "fsheepend", name = "Sheep runs out, then you hit that mob", group = "Fight",
	desc = "Polymorph rank 1 (20 s) on the add and let it run out. The timer follows the rank cast, ends with it, and a Frostbolt on that mob later is not a 'sheep broke'.",
	zone = TARREN,
	setup = function(e)
		e.SC.a = SC.spawn("farmer", { dist = 20, angle = -0.15 })
		e.SC.b = SC.spawn("footman", { dist = 24, angle = 0.2 })
		e.SC.broke = counter("SHEEP_BROKE")
	end,
	script = function(e)
		local a, b = e.SC.a, e.SC.b
		W.aggro(a); W.aggro(b)
		a.rooted = true
		e.target(b)
		e.castWait(118) -- Polymorph, rank 1
		local left = ME().SheepRemaining()
		e.expect(b.sheeped and left > 17 and left <= 20, ("Rank 1 sheep timer lasts 20 s, not the top rank's 30 (%.1f s)"):format(left))
		e.target(a)
		e.wait(20.5)
		e.expect(ME().state.sheepDur == 0 and ME().SheepRemaining() == 0, "Sheep timer ended when it ran out")
		e.expect(ME().state.sheepUnit == nil, "Sheep no longer followed after it ran out")
		e.target(b)
		e.castWait("Frostbolt")
		e.wait(0.5)
		e.expect(e.SC.broke.v == 0, "Frostbolt on the old sheep: no 'sheep broke' alert")
		e.expect(ME().state.sheepBrokeAt == 0, "Sheep button not turned red")
	end })

-- The game re-creates the sheep's plate (and in combat hides enemies'
-- GUIDs); another mob's plate shows up in between.
local function recreatePlate(sheep, other)
	W.releasePlate(sheep)
	if W.plates[other.guid] then W.releasePlate(other) end
	W.assignPlate(other)
end
add({ key = "fsheeptab", name = "Sheep, a new plate appears, tab to the other mob", group = "Fight",
	desc = "Polymorph the target in combat, where the game hides enemies' GUIDs. Its plate is re-created as it turns into a sheep, and another mob's plate shows up first. That mob must not be taken for the sheep: tab to the other mobs and Frostbolt them with no 'sheep broke', then hit the real sheep and it is a break. Then the same with the target changed before the plate comes back, where nothing can tell the two apart: the timer runs on and no break is called.",
	zone = TARREN,
	setup = function(e)
		W.mode.secrets = "combat"
		e.SC.a = SC.spawn("footman", { dist = 18, angle = -0.15 })
		e.SC.b = SC.spawn("farmer", { dist = 20, angle = 0.2 })
		e.SC.c = SC.spawn("farmer", { dist = 26, angle = 0.45 })
		e.SC.broke = counter("SHEEP_BROKE")
	end,
	script = function(e)
		local a, b, c = e.SC.a, e.SC.b, e.SC.c
		local S = ME().state
		W.aggro(a); W.aggro(b)
		a.rooted, b.rooted, c.rooted = true, true, true
		e.wait(0.3)
		e.expect(ME().Plain(UnitGUID("nameplate1")) == nil, "In combat the game hides enemies' GUIDs (as on Forever)")
		e.target(a)
		e.castWait("Polymorph")
		e.expect(a.sheeped and ME().SheepRemaining() > 0, "Footman polymorphed")
		recreatePlate(a, c)
		e.wait(0.2)
		e.expect(S.sheepUnit and W.unit(S.sheepUnit) == a, "The sheep is followed on its new plate, not on the mob whose plate came first")
		e.target(b)
		e.castWait("Frostbolt")
		e.wait(0.5)
		e.target(c)
		e.castWait("Frostbolt")
		e.wait(0.5)
		e.expect(e.SC.broke.v == 0 and a.sheeped, "Frostbolts on the other two mobs: no 'sheep broke'")
		e.expect(ME().SheepRemaining() > 0, "...and the sheep timer runs on")
		e.target(a)
		e.castWait("Frostbolt")
		e.wait(0.5)
		e.expect(e.SC.broke.v == 1, "Frostbolt on the sheep itself: 'sheep broke'")
		-- Again, but tab away before the plate is re-created: no anchor left.
		e.target(a)
		e.castWait("Polymorph")
		e.target(b)
		recreatePlate(a, c)
		e.wait(0.2)
		e.castWait("Frostbolt")
		e.wait(0.5)
		e.target(c)
		e.castWait("Frostbolt")
		e.wait(0.5)
		e.expect(e.SC.broke.v == 1 and a.sheeped, "Two plates that could be the sheep: neither is called a break when hit")
		e.expect(ME().SheepRemaining() > 0, "...the timer keeps running")
		W.mode.secrets = "off"
	end })

add({ key = "fshield", name = "Ice Barrier left: number and fill", group = "Fight",
	desc = "Cast Ice Barrier: an icon beside the HUD shows the shield's full size (read from the spell's description) and 100%. A mob hits you in combat, where the game keeps the amount secret: the number and fill follow it without the add-on reading it. The shield breaks: the icon goes with it, still in combat.",
	zone = TARREN,
	player = { level = 50, talents = { 0, 0, 41 } },
	setup = function(e)
		W.mode.secrets = "combat"
		e.SC.a = SC.spawn("footman", { dist = 6, angle = 0 })
	end,
	script = function(e)
		local ME = ME()
		local f = rawget(_G, "ClassEverythingShield")
		local function txt(fs) return tostring(UI.reveal(fs:GetText()) or "") end
		e.expect(f and not f:IsShown(), "No shield, no icon")
		-- The game may announce the cast before the buff is on you.
		local id = W.highest("Ice Barrier")
		W.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-0-0-0-0-0000000001", id)
		e.wait(0.3)
		local early = W.addAura(P, id, { duration = 60 })
		early.absorb = 700
		W.fire("UNIT_ABSORB_AMOUNT_CHANGED", "player")
		e.wait(0.5)
		e.expect(f:IsShown() and tostring(UI.reveal(ME.Shield.Body().value:GetText())) == "700",
			"Cast announced before the buff landed: the icon still shows the new shield")
		W.removeAura(P, early)
		W.fire("UNIT_ABSORB_AMOUNT_CHANGED", "player")
		e.wait(4)
		e.expect(not f:IsShown(), "That shield gone (out of combat): the icon goes away")
		e.castWait("Ice Barrier")
		e.wait(0.4)
		local body = ME.Shield.Body()
		e.expect(f:IsShown(), "Ice Barrier cast: the icon shows")
		e.expect(ME.Shield.FullSize(W.highest("Ice Barrier")) == 700, "Full size read from the spell's description (700)")
		e.expect(txt(body.value) == "700" and txt(body.pct) == "100%", ("Full shield: %s, %s"):format(txt(body.value), txt(body.pct)))
		W.aggro(e.SC.a)
		e.wait(0.3)
		W.damagePlayer(350, e.SC.a)
		e.wait(0.4)
		e.expect(UI.issecret(UnitGetTotalAbsorbs("player")), "In combat the amount is secret")
		do
			local function box(fr) return fr and fr:IsShown() and fr:GetLeft() and { l = fr:GetLeft(), r = fr:GetRight(), t = fr:GetTop(), b = fr:GetBottom() } end
			local function hit(a, b2) return math.min(a.r, b2.r) - math.max(a.l, b2.l) > 1 and math.min(a.t, b2.t) - math.max(a.b, b2.b) > 1 end
			local me = box(f)
			e.expect(me ~= nil, "The shield icon has a place on screen")
			for _, name in ipairs({ "ClassEverythingHUD", "MageEverythingSheep", "MageEverythingCounterspell", "ClassEverythingCooldowns", "ClassEverythingProcs" }) do
				local o = box(rawget(_G, name))
				if me and o then e.expect(not hit(me, o), "The shield icon does not cover " .. name) end
			end
		end
		e.expect(txt(body.value) == "350" and txt(body.pct) == "", ("After a 350 hit: %s left, no percent made up (%s)"):format(txt(body.value), txt(body.pct)))
		e.expect(f:IsShown() and (UI.reveal(f:GetAlpha()) or 0) > 0.9, "Still up: fully shown")
		W.damagePlayer(500, e.SC.a)
		e.wait(0.4)
		e.expect(P.combat and not f:IsShown(), "Broken in the fight: no icon left saying 0")
		W.kill(e.SC.a)
		e.wait(2.5)
		e.expect(not f:IsShown(), "Out of combat with no shield: the icon is gone")
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
		W.mode.secrets = "off"
	end })

-- Mana Shield, which the game leaves out of its absorb total.
local function manaShield(key, name, desc, setup, script)
	add({ key = key, name = name, group = "Fight", desc = desc, zone = TARREN,
		player = { level = 51, talents = { 32, 11, 0 } },
		setup = function(e)
			W.mode.secrets = "combat"
			e.SC.a = SC.spawn("footman", { dist = 20, angle = 0, hp = 60000 })
			e.SC.a.rooted = true -- only the blows of the test
			if setup then setup() end
		end,
		script = function(e)
			local ns = ME()
			ns.root.manaShield = nil
			local f, body = rawget(_G, "ClassEverythingShield"), ns.Shield.Body()
			local function txt(fs) return tostring(UI.reveal(fs:GetText()) or "") end
			local function hit(n) W.damagePlayer(n, e.SC.a) e.wait(0.4) end
			script(e, ns, f, body, txt, hit)
			e.killAll()
			e.expect(ns.Errors:Count() == 0, "No errors (" .. ns.Errors:Count() .. ")")
			W.mode.secrets, W.noCombatText, W.noAbsorbAmount, W.meterAbsorbs = "off", nil, nil, nil
		end })
end

manaShield("fmanashield", "Mana Shield left: added up from the blows", "The game says nowhere what is left of Mana Shield (its total of absorbs says 0). Its combat text names what each blow took, as a secret number: hidden bars add those up, and the icon shows what is left, as with Ice Barrier. A new cast starts full, and a shield that breaks takes the icon with it.",
	nil, function(e, ns, f, body, txt, hit)
		local function shows(n) return txt(body.value) == tostring(n) end
		local function fill() return UI.reveal(body.fill:GetValue()) end
		e.castWait("Mana Shield")
		e.wait(0.4)
		e.expect(f:IsShown() and shows(712) and txt(body.pct) == "100%", ("Cast: its full size (%s, %s)"):format(txt(body.value), txt(body.pct)))
		e.expect(UI.reveal(UnitGetTotalAbsorbs("player")) == 0, "(the game's total says 0)")
		W.aggro(e.SC.a)
		e.wait(0.3)
		hit(200)
		e.expect(P.combat and shows(512) and txt(body.pct) == "of 712" and math.abs(fill() - 512) < 0.01, ("The very first blow: %s %s left, the fill at %d"):format(txt(body.value), txt(body.pct), fill()))
		e.expect(UI.issecret(body.value:GetText()), "The number is shown without the add-on knowing it")
		hit(37)
		for _ = 1, 5 do hit(11) end
		e.expect(shows(420), "Seven blows: " .. txt(body.value))
		-- Renewed in the fight.
		P.cds = {}
		e.castWait("Mana Shield")
		e.wait(0.6)
		e.expect(f:IsShown() and shows(712), "Cast again in the fight: full: " .. txt(body.value))
		hit(12)
		e.expect(shows(700), "And counts from there: " .. txt(body.value))
		W.kill(e.SC.a)
		e.until_(function() return not P.combat end, 8)
		e.wait(1.6)
		e.expect(shows(700), "After the fight: still " .. txt(body.value))
		local b = SC.spawn("footman", { dist = 20, angle = 0.2, hp = 60000 })
		W.aggro(b) b.rooted = true
		e.wait(0.3)
		hit(100)
		e.expect(P.combat and shows(600), "The same shield in the next fight: " .. txt(body.value))
		hit(600)
		e.expect(P.combat and not f:IsShown(), "Broken in the fight: the icon is gone")
		-- A new one, still in the fight (the buff is hidden: found by its number).
		P.cds = {}
		e.castWait("Mana Shield")
		e.wait(0.6)
		hit(12)
		e.expect(f:IsShown() and shows(700), "Put on in the fight: " .. txt(body.value))
		for _ = 1, 65 do W.damagePlayer(2, b) end
		e.wait(0.4)
		e.expect(txt(body.value) == "" and txt(body.pct) == "66 hits", "More blows than bars: the hits are counted (" .. txt(body.pct) .. ")")
		e.expect(ns.Shield:Describe():find("amounts missing") ~= nil, "/ce diag says so: " .. ns.Shield:Describe())
	end)

manaShield("fmanafixed", "Mana Shield left: from the damage meter, or only hits", "A client whose combat text names no amounts. First fight: the hits are counted. After it the game's damage meter can be read; when it counted Mana Shield, the next fights show what is left by it. Without that, hits it stays.",
	function() W.noAbsorbAmount = true W.meterAbsorbs = {} end, function(e, ns, f, body, txt, hit)
		local function fight(angle)
			local b = SC.spawn("footman", { dist = 20, angle = angle, hp = 60000 })
			W.aggro(b) b.rooted = true
			e.wait(0.3)
			return b
		end
		local function done(u) W.kill(u) e.until_(function() return not P.combat end, 8) e.wait(1.6) end
		e.castWait("Mana Shield")
		W.aggro(e.SC.a)
		e.wait(0.3)
		hit(100)
		hit(100)
		e.expect(txt(body.value) == "" and txt(body.pct) == "2 hits", ("First fight: two hits (%s, %s)"):format(txt(body.value), txt(body.pct)))
		done(e.SC.a)
		e.expect(ns.root.manaShield.meter == true and txt(body.value) == "512", "After it: the meter counted them: " .. txt(body.value))
		local b = fight(0.2)
		e.wait(0.2)
		hit(112)
		e.expect(P.combat and txt(body.value) == "400" and txt(body.pct) == "of 712", ("Next fight, same shield: %s %s"):format(txt(body.value), txt(body.pct)))
		P.cds = {}
		e.castWait("Mana Shield")
		e.wait(0.6)
		hit(50)
		e.expect(txt(body.value) == "662", "Cast again in the fight: " .. txt(body.value))
		done(b)
		-- Only the portrait tells of blows, and no meter.
		W.removeAura(P, "Mana Shield")
		e.wait(4)
		e.expect(not f:IsShown(), "Shield gone: icon gone")
		W.noCombatText, W.meterAbsorbs = true, nil
		P.cds = {}
		e.castWait("Mana Shield")
		e.wait(0.5)
		e.expect(txt(body.value) == "712", "A new one is full again: " .. txt(body.value))
		b = fight(0.4)
		hit(50)
		done(b)
		e.expect(ns.root.manaShield.meter == false, "The meter did not count it: not used any more")
		b = fight(0.6)
		hit(50)
		e.expect(txt(body.pct) == "2 hits" and txt(body.value) == "", "Only the hits, no number made up (" .. txt(body.pct) .. ")")
	end)


add({ key = "fchannel", name = "Interrupts: channels, new targets, heals, range", group = "Fight",
	desc = "A channelled cast keeps the Counterspell prompt; a target already casting when you click it gets one; an uninterruptible cast and one out of range get none; a heal on your focus comes before a plain bolt.",
	zone = TARREN,
	setup = function(e)
		e.SC.a = SC.spawn("defias", { dist = 24, angle = -0.1, casts = false })
		e.SC.b = SC.spawn("oracle", { dist = 26, angle = 0.2, casts = false })
		e.SC.c = SC.spawn("apprentice", { dist = 22, angle = 0.35, casts = false, interruptible = false })
	end,
	script = function(e)
		local a, b, c = e.SC.a, e.SC.b, e.SC.c
		for _, u in ipairs({ a, b, c }) do W.aggro(u) u.rooted = true end
		e.target(a)
		e.wait(0.5)
		startCast(a, 689, true, 8) -- a channel
		e.wait(0.4)
		e.expect(reactKey() == "Counterspell", "Channelled cast: Counterspell suggested after its 'succeeded' event")
		e.wait(2)
		e.expect(reactKey() == "Counterspell", "...and still suggested while the channel runs")
		stopCast(a)
		e.wait(0.4)
		e.expect(reactKey() ~= "Counterspell", "Channel over: prompt gone")

		e.target(b)
		e.wait(0.3)
		startCast(a, 686, false, 6) -- Shadow Bolt on the mob you are not targeting
		e.wait(0.3)
		e.target(a)
		e.wait(0.3)
		e.expect(reactKey() == "Counterspell", "New target already casting: Counterspell suggested")
		stopCast(a)

		e.target(c)
		e.wait(0.3)
		startCast(c, 133, false, 6)
		e.wait(0.4)
		e.expect(reactKey() ~= "Counterspell", "Cast that cannot be interrupted: no Counterspell")
		stopCast(c)

		a.dist = 38
		e.target(a)
		e.wait(0.3)
		startCast(a, 686, false, 6)
		e.wait(0.4)
		e.expect(reactKey() ~= "Counterspell", "Caster out of Counterspell range: no prompt")
		a.dist = 24
		e.wait(0.4)
		e.expect(reactKey() == "Counterspell", "Back in range: Counterspell suggested")

		W.setFocus(b)
		startCast(b, 2052, false, 6) -- Lesser Heal on the focus
		e.wait(0.4)
		local why = reactReason()
		e.expect(reactKey() == "Counterspell" and why:find("heal") and why:find("FOCUS"), "A heal on the focus comes before your target's bolt (" .. why .. ")")
		stopCast(a); stopCast(b)
		e.killAll()
	end })

add({ key = "fkick", name = "Counterspell button", group = "Fight",
	desc = "The clickable Counterspell button lights up when your focus casts and interrupts it on a click, without changing your target.",
	zone = TARREN,
	setup = function(e)
		e.SC.a = SC.spawn("farmer", { dist = 20, angle = -0.15 })
		e.SC.b = SC.spawn("defias", { dist = 25, angle = 0.2, casts = false })
	end,
	script = function(e)
		local a, b = e.SC.a, e.SC.b
		e.wait(1)
		local f = e.frame("MageEverythingCounterspell")
		e.expect(f ~= nil and not f:IsShown(), "Counterspell button exists, hidden out of combat")
		W.setFocus(b)
		e.target(a)
		W.aggro(a); W.aggro(b)
		a.rooted, b.rooted = true, true
		e.wait(0.5)
		e.expect(f and f:IsShown() and f:GetAlpha() < 0.5, "In combat: shown, faint while nothing is cast")
		startCast(b, 686, false, 6)
		e.wait(0.5)
		e.expect(f and f:GetAlpha() == 1, "Focus casting: the button lights up")
		e.click("MageEverythingCounterspell")
		e.wait(0.3)
		e.expect(b.cast == nil, "Clicking it interrupts the focus")
		e.expect(W.unit("target") == a, "Your target stays the same")
		e.killAll()
	end })

add({ key = "fmana", name = "Mana: gem early, Evocation only when the filler is unaffordable", group = "Fight",
	desc = "Fire mage against an elite: Pyroblast too dear but Fireball fine is not 'out of mana'. Low on mana with a gem: the gem is suggested while you can still cast.",
	zone = TARREN,
	player = { talents = { 0, 20, 0 } },
	settings = { hud = { fireballFiller = true } },
	setup = function(e)
		noGems()
		e.SC.a = SC.spawn("farmer", { dist = 22, angle = 0, classification = "elite" })
	end,
	script = function(e)
		local a = e.SC.a
		e.target(a)
		W.aggro(a)
		a.rooted = true
		e.wait(0.5)
		local pyro = W.spellCost(W.spell(W.highest("Pyroblast")))
		local ffb = W.spellCost(W.spell(W.highest("Fireball")))
		P.mana = math.floor((pyro + ffb) / 2)
		W.fire("UNIT_POWER_UPDATE", "player", "MANA")
		e.wait(0.5)
		e.expect(pyro > ffb and reactKey() ~= "Evocation" and not build().oom,
			("Pyroblast (%d) unaffordable, filler (%d) fine: no Evocation"):format(pyro, ffb))
		P.mana = math.max(0, ffb - 5)
		W.fire("UNIT_POWER_UPDATE", "player", "MANA")
		e.wait(0.5)
		e.expect(reactKey() == "Evocation", "Filler unaffordable: Evocation suggested")

		-- Proactive gem: plenty missing, filler still affordable.
		P.mana = ffb * 2
		W.addItem(5514, 1, true)
		W.fire("BAG_UPDATE", 0)
		W.fire("UNIT_POWER_UPDATE", "player", "MANA")
		e.wait(0.5)
		local r = build()
		e.expect(r.reaction and r.reaction.key == "item:5514" and r.queue[1] and r.queue[1].key ~= "Shoot",
			"Mana gem suggested while you can still cast (" .. tostring(r.reaction and r.reaction.key) .. ")")
		P.mana = P.manaMax
		W.fire("UNIT_POWER_UPDATE", "player", "MANA")
		e.wait(0.5)
		e.expect(reactKey() ~= "item:5514", "Full mana: no gem")
		e.killAll()
	end })

-- The distance on the target's nameplate, as the game gives it: no exact one.
local function noExact()
	local ud, up = rawget(_G, "UnitDistanceSquared"), rawget(_G, "UnitPosition")
	rawset(_G, "UnitDistanceSquared", function() return nil, false end)
	rawset(_G, "UnitPosition", function() return nil end)
	return function() rawset(_G, "UnitDistanceSquared", ud) rawset(_G, "UnitPosition", up) end
end

add({ key = "fdistance", name = "Distance in a fight", group = "Fight",
	desc = "In a fight the game hides how fast you and the enemy move, but the range steps of 5 yards still answer: the number on the nameplate goes on, never more than 3 yards off, and does not run away when the enemy stops.",
	zone = TARREN,
	setup = function(e)
		W.mode.secrets = "combat"
		e.SC.a = SC.spawn("farmer", { dist = 34, angle = 0, hp = 60000 })
	end,
	script = function(e)
		local ns, a = ME(), e.SC.a
		local back = noExact()
		e.target(a)
		e.wait(0.5)
		W.aggro(a) a.rooted = true
		e.wait(1.5)
		e.expect(P.combat and not ns.Range.Restricted("target"), "In the fight the fine checks are used")
		local plate = C_NamePlate.GetNamePlateForUnit("target")
		local function shown()
			local o
			ns.Plates:Each(function(x, u) if UnitIsUnit(u or x.unit or x.look.unit, "target") then o = x end end)
			return o and o.range and tostring(UI.reveal(o.range:GetText()) or "") or "?"
		end
		local worst, bad, seen = 0, nil, {}
		local function look()
			local t = shown()
			local n = tonumber(t:match("^~(%d+)$"))
			seen[#seen + 1] = t
			if not n then bad = t else worst = math.max(worst, math.abs(n - a.dist)) end
		end
		-- It runs at you from 33 to 6 yards.
		for i = 1, 40 do a.dist = 34 - i * 0.7 e.wait(0.1) if i > 3 then look() end end
		e.expect(plate and not bad, "A number all the way, no band (" .. tostring(bad) .. "): " .. table.concat(seen, " "))
		e.expect(worst <= 3.6, ("Never more than 3 yards off while it runs (%.1f)"):format(worst))
		-- It stops at 12.
		for i = 1, 6 do a.dist = 6 + i e.wait(0.1) end
		a.dist = 12
		e.wait(0.6)
		local first = shown()
		e.wait(4)
		look()
		e.expect(shown() == first and math.abs((tonumber(first:match("%d+")) or 99) - 12) <= 3, "It stops at 12 yards: the number stops too: " .. first)
		-- Far apart steps (nothing answers in between): the band.
		e.expect(ns.Range:Estimate({}, 5, 20, GetTime(), "target") == nil, "Steps far apart: no number made up")
		back()
		e.killAll()
		e.expect(ns.Errors:Count() == 0, "No errors (" .. ns.Errors:Count() .. ")")
		W.mode.secrets = "off"
	end })

add({ key = "frangeno", name = "A client that blocks the range checks", group = "Fight",
	desc = "Should this client block item range checks in fights, one single check finds out: it is not counted as an error, the add-on goes back to its spells' ranges and remembers it for this version of the game.",
	zone = TARREN,
	setup = function(e)
		W.rangeBlocked = true
		e.SC.a = SC.spawn("farmer", { dist = 24, angle = 0, hp = 60000 })
	end,
	script = function(e)
		local ns, a = ME(), e.SC.a
		ns.root.rangeBlocked = nil
		local back = noExact()
		local calls = UI.apiCalls
		e.target(a)
		e.wait(0.5)
		local errors = ns.Errors:Count()
		local i0, c0 = calls["C_Item.IsItemInRange"] or 0, calls["CheckInteractDistance"] or 0
		W.aggro(a) a.rooted = true
		e.wait(3)
		e.expect((calls["C_Item.IsItemInRange"] or 0) == i0 and (calls["CheckInteractDistance"] or 0) == c0 + 1, ("One check tried, no more (%d, %d)"):format((calls["C_Item.IsItemInRange"] or 0) - i0, (calls["CheckInteractDistance"] or 0) - c0))
		e.expect(ns.Range.Restricted("target") and ns.root.rangeBlocked ~= nil and ns.Errors:Count() == errors, "Remembered, and not in the error log")
		local lo, hi = ns.Range:Get("target")
		e.expect(lo == 20 and hi == 30, ("Your spells still give a band: %s-%s"):format(tostring(lo), tostring(hi)))
		a.dist = 4
		e.wait(0.3)
		lo, hi = ns.Range:Get("target")
		e.expect(lo == 0 and hi == 5, ("...and melee range: %s-%s"):format(tostring(lo), tostring(hi)))
		back()
		e.killAll()
		W.rangeBlocked, ns.root.rangeBlocked = nil, nil
	end })

add({ key = "frange", name = "No cone at range when the range checks are blocked", group = "Fight",
	desc = "Where the item and interact range checks on enemies are blocked in combat they are not called, and an enemy whose distance is unknown is not 'close' (no Cone of Cold at 25 yards).",
	zone = TARREN,
	setup = function(e)
		W.rangeBlocked = true
		e.SC.pack = {}
		for i = 1, 4 do e.SC.pack[i] = SC.spawn("farmer", { dist = 24 + i, angle = -0.3 + i * 0.15 }) end
	end,
	script = function(e)
		local pack = e.SC.pack
		e.target(pack[1])
		for _, u in ipairs(pack) do W.aggro(u) u.rooted = true end
		e.wait(0.5)
		local ud, up = rawget(_G, "UnitDistanceSquared"), rawget(_G, "UnitPosition")
		rawset(_G, "UnitDistanceSquared", function() return nil, false end)
		rawset(_G, "UnitPosition", function() return nil end)
		local calls = UI.apiCalls
		local i0, c0 = calls["C_Item.IsItemInRange"] or 0, calls["CheckInteractDistance"] or 0
		e.wait(1.5)
		e.expect((calls["C_Item.IsItemInRange"] or 0) == i0 and (calls["CheckInteractDistance"] or 0) == c0,
			"Blocked range checks not called on enemies in combat")
		e.expect(not queueHas("ConeOfCold") and not queueHas("ArcaneExplosion"), "Unknown distance: no Cone of Cold / Arcane Explosion")
		rawset(_G, "UnitDistanceSquared", ud)
		rawset(_G, "UnitPosition", up)
		for _, u in ipairs(pack) do u.dist = 6 end
		e.wait(0.6)
		e.expect(queueHas("ConeOfCold") or queueHas("ArcaneExplosion"), "Enemies close (exact distance): AoE suggested")
		W.rangeBlocked, ME().root.rangeBlocked = nil, nil
		e.killAll()
	end })

add({ key = "fstate", name = "Fingers of Frost guess, caster check, stacks after a spell update", group = "Fight",
	desc = "Mage Armor does not count as a chill armor for the Fingers of Frost guess; a hidden power type still reads the 'MANA' token; a spellbook update mid-fight keeps the Heating Up reading.",
	zone = TARREN,
	player = { talents = { 0, 15, 0 } },
	setup = function(e)
		e.SC.a = SC.spawn("farmer", { dist = 20, angle = 0 })
	end,
	script = function(e)
		local ns = ME()
		local a = e.SC.a
		e.target(a)
		W.aggro(a)
		e.until_(function() return a.dist < 6 end, 6)
		local orig = ns.TalentRank
		ns.TalentRank = function(id, fb) if id == 400647 then return 1 end return orig(id, fb) end
		ns.Forget("ChillArmor")
		ns.Remember("Armor", 1800) -- as after Mage Armor
		e.wait(1.5)
		W.fire("COMBAT_TEXT_UPDATE", "SPELL_AURA_START")
		e.expect(ns.FingersEstimate() == 0, "Mage Armor only: a buff starting is not taken for Fingers of Frost")
		e.castWait("Frost Armor")
		e.wait(1.3)
		W.fire("COMBAT_TEXT_UPDATE", "SPELL_AURA_START")
		e.expect(ns.FingersEstimate() == 2, "Frost Armor up and hit in melee: Fingers of Frost guessed")
		ns.TalentRank = orig

		local upt = rawget(_G, "UnitPowerType")
		rawset(_G, "UnitPowerType", function() return UI.Secret(0), "MANA" end)
		e.expect(ns.TargetIsCaster(), "Hidden power type, readable 'MANA' token: counts as a caster")
		rawset(_G, "UnitPowerType", upt)

		W.addAura(P, 400625, { stacks = 2, duration = 20 })
		e.wait(0.5)
		local before = ns.HeatingUpStacks()
		ns:Fire("SPELLS_UPDATED")
		e.wait(0.5)
		local after = ns.HeatingUpStacks()
		e.expect(before == 2 and after == 2, ("Heating Up read the same after a spellbook update (%s, %s)"):format(tostring(before), tostring(after)))
		e.killAll()
	end })

add({ key = "fflee", name = "Humanoid runs away", group = "Fight",
	desc = "The farmer 'attempts to run away in fear': the HUD says to slow or root it.",
	zone = TARREN,
	setup = function(e) e.SC.a = SC.spawn("farmer", { dist = 20, angle = 0, hpNow = 90 }) end,
	script = function(e)
		local a = e.SC.a
		e.target(a)
		W.aggro(a)
		a.rooted = true
		e.wait(0.5)
		e.expect(not reactReason():find("running away"), "No flee prompt before it runs")
		W.chatEvent("CHAT_MSG_MONSTER_EMOTE", "%s attempts to run away in fear!", a.name)
		e.wait(0.3)
		local k = reactKey()
		e.expect((k == "Frostbolt" or k == "FrostNova" or k == "ConeOfCold" or k == "Shoot") and reactReason():find("running away"),
			"Fleeing: " .. tostring(k) .. " - " .. reactReason())
		e.killAll()
	end })

add({ key = "fsheeptype", name = "Only sheep what Polymorph can hit", group = "Fight",
	desc = "An elemental add is not offered for Polymorph; a beast add is.",
	zone = TARREN,
	setup = function(e)
		e.SC.a = SC.spawn("farmer", { dist = 22, angle = -0.2 })
		e.SC.b = SC.spawn("farmer", { name = "Dust Stormer", creature = "Elemental", creatureID = 4, dist = 26, angle = 0.25 })
	end,
	script = function(e)
		local a, b = e.SC.a, e.SC.b
		e.wait(1) -- plates seen out of combat
		e.target(a)
		W.aggro(a)
		a.rooted = true
		e.wait(1)
		W.aggro(b)
		b.rooted = true
		e.wait(0.6)
		local r = reactReason()
		if strict() then
			e.expect(true, "Creature type hidden all the time (strict): unknown counts as allowed")
		else
			e.expect(not r:find("Sheep the add"), "Elemental add: no 'sheep the add' (" .. r .. ")")
		end
		e.killAll()
		e.wait(2)
		local c = SC.spawn("farmer", { dist = 22, angle = -0.2 })
		local d = SC.spawn("lion", { creatureID = 1, dist = 26, angle = 0.25 })
		e.wait(1)
		e.target(c)
		W.aggro(c)
		c.rooted = true
		e.wait(1)
		W.aggro(d)
		d.rooted = true
		e.wait(0.6)
		e.expect(reactReason():find("Sheep the add") ~= nil, "Beast add: 'sheep the add' (" .. reactReason() .. ")")
		e.killAll()
	end })

add({ key = "fward", name = "Fire Ward against a Fireball", group = "Fight",
	desc = "Counterspell is on cooldown and the caster starts a Fireball at you: Fire Ward is suggested. A Frostbolt brings Frost Ward.",
	zone = TARREN,
	setup = function(e) e.SC.a = SC.spawn("apprentice", { dist = 24, angle = 0, casts = false }) end,
	script = function(e)
		local a = e.SC.a
		e.target(a)
		W.aggro(a)
		a.rooted = true
		e.wait(0.5)
		P.cds[W.highest("Counterspell")] = { start = W.now, dur = 30 }
		startCast(a, 133, false, 4) -- Fireball
		e.wait(0.4)
		e.expect(reactKey() == "FireWard", "Fireball coming, Counterspell on cooldown: Fire Ward (" .. tostring(reactKey()) .. ")")
		stopCast(a)
		e.wait(0.4)
		startCast(a, 116, false, 4) -- Frostbolt
		e.wait(0.4)
		e.expect(reactKey() == "FrostWard", "Frostbolt coming: Frost Ward (" .. tostring(reactKey()) .. ")")
		stopCast(a)
		e.killAll()
	end })

add({ key = "fclear", name = "Clearcasting in a Frost build", group = "Fight",
	desc = "Clearcasting (from Arcane Concentration) makes the next spell free: spend it on Frostbolt, or on Blizzard with a pack.",
	zone = TARREN,
	player = { talents = { 10, 0, 18 } },
	setup = function(e)
		e.SC.pack = {}
		for i = 1, 3 do e.SC.pack[i] = SC.spawn("farmer", { dist = 24 + i, angle = -0.3 + i * 0.2 }) end
	end,
	script = function(e)
		local pack = e.SC.pack
		e.target(pack[1])
		W.aggro(pack[1])
		pack[1].rooted = true
		e.wait(0.5)
		W.addAura(P, 12536, { duration = 15 })
		e.wait(0.4)
		e.expect(queueHas("Frostbolt", "Clearcasting"), "Clearcasting, one enemy: free Frostbolt")
		for _, u in ipairs(pack) do W.aggro(u) u.rooted = true end
		e.wait(0.6)
		local q = build().queue
		e.expect(q[1] and q[1].key == "Blizzard" and (q[1].reason or ""):find("Clearcasting"), "Clearcasting with a pack: free Blizzard first")
		e.killAll()
	end })

-- Arcane with Fire as the second tree (level 60: 32 / 16 / 3), every talent
-- readable: Missile Barrage, Clearcasting, Heating Up.
local ARCANE = { level = 60, talents = { 32, 16, 3 }, talentRanks = { [400588] = 2, [11213] = 5, [400624] = 1, [11078] = 2 } }
local function key(i) local e = build().queue[i] return e and e.key or "-" end
local function why(i) local e = build().queue[i] return e and e.reason or "" end
local function list() local t = {} for i, e in ipairs(build().queue) do t[i] = e.key .. " (" .. (e.reason or "") .. ")" end return table.concat(t, ", ") end
local function stacks(n)
	W.removeAura(P, W.BLAST_BUFF)
	if n > 0 then local a = W.addAura(P, W.BLAST_BUFF, { duration = 18 }) a.stacks = n end
	W.fire("UNIT_AURA", "player")
end
-- Cooldowns out of the way, to look at the rest of the list.
local function busy(...) for _, n in ipairs({ ... }) do P.cds[W.highest(n)] = { start = W.now, dur = 60 } end W.fire("SPELL_UPDATE_COOLDOWN") end
local function idle(...) for _, n in ipairs({ ... }) do P.cds[W.highest(n)] = nil end W.fire("SPELL_UPDATE_COOLDOWN") end
local function place(slot, id) W.actions[slot] = id and { kind = "spell", id = id } or nil W.fire("ACTIONBAR_SLOT_CHANGED", slot) end

add({ key = "farcane", name = "Arcane with Fire: Heating Up, stacks, cheap filler", group = "Fight",
	desc = "Pyroblast at 3 Heating Up, Fire Blast on cooldown, Arcane Blast to 4 stacks on an elite and to 2 on a normal enemy, then a cheaper filler: a rank 1 Fireball when it is on your bars. The spell you are casting already counts.",
	zone = TARREN,
	player = ARCANE,
	setup = function(e)
		P.noProcs = true
		SC.defaultBar()
		e.SC.a = SC.spawn("farmer", { dist = 18, angle = 0, level = 60, classification = "elite", hp = 60000 })
		e.SC.b = SC.spawn("farmer", { dist = 19, angle = 0.8, level = 58, hp = 60000 })
	end,
	script = function(e)
		local ns, a, b = ME(), e.SC.a, e.SC.b
		local S = ns.state
		e.wait(1)
		e.target(a)
		e.wait(0.3)
		e.expect(ns.spec == "ARCANE" and ns.HasHeatingUp(), "Arcane, with the Heating Up talent")
		e.expect(key(1) == "Pyroblast" and why(1):find("Opener") and key(2) == "ArcaneWrath", "Opener on your own: the long Pyroblast: " .. list())
		W.cast("Arcane Wrath")
		e.wait(0.5)
		e.expect(key(1) == "ArcaneBlast", "While Wrath is being cast the list is about what comes next: " .. key(1))
		e.castWait("Arcane Wrath")
		W.aggro(a) a.rooted = true
		e.wait(0.5)
		e.expect(S.inCombat and S.targetElite, "In a fight with an elite")
		e.expect(key(1) == "ArcanePower", "Elite: Arcane Power first: " .. list())
		busy("Arcane Power", "Presence of Mind", "Arcane Wrath")
		e.wait(0.3)
		e.expect(key(1) == "FireBlast" and why(1) == "Build Heating Up", "Fire Blast on cooldown builds Heating Up: " .. list())
		a.dist = 26
		e.wait(0.5)
		e.expect(not queueHas("FireBlast"), "...but not while the enemy is out of its 20 yards")
		a.dist = 18
		e.castWait("Fire Blast")
		e.wait(0.2)
		e.expect(ns.HeatingUpStacks() == 1, "One stack from it")
		-- Stacks on an elite: up to four, then something cheaper.
		stacks(3)
		e.wait(0.3)
		e.expect(ns.ArcaneBlastStacks() == 3 and key(1) == "ArcaneBlast" and why(1) == "Stacks 3/4", "Elite: a fourth stack is worth it: " .. list())
		W.cast("Arcane Blast")
		e.wait(0.4)
		e.expect(P.cast and key(1) == "Frostbolt", "While the fourth is on its way: the filler comes next, not a fifth at five times the cost: " .. list())
		e.until_(function() return not P.cast end, 3)
		local early
		for _ = 1, 8 do if key(1) == "ArcaneBlast" then early = true end e.wait(0.1) end
		e.expect(ns.ArcaneBlastStacks() == 4 and not early, "Four stacks, and Blast does not flash up in between")
		-- The rank 1 Fireball, once it is on a button.
		local full = W.highest("Fireball")
		place(2, 133)
		place(6, full)
		e.wait(0.8)
		e.expect(key(1) == "FireballR1" and ns.SpellLabel("FireballR1") == "Fireball (Rank 1)", "With a rank 1 Fireball on the bars that is the filler: " .. list())
		e.expect(ns.Keybind("FireballR1") == "2" and ns.Keybind("Fireball") == "6", ("Each shows its own key (%s, %s)"):format(tostring(ns.Keybind("FireballR1")), tostring(ns.Keybind("Fireball"))))
		e.expect(#ns.LowRank:Scan() == 0, "The rank check does not offer to replace it")
		place(2, nil)
		W.actions[2] = { kind = "macro", id = 9 }
		local spellOf = rawget(_G, "GetMacroSpell")
		rawset(_G, "GetMacroSpell", function(id) if id == 9 then return 133 end return spellOf and spellOf(id) end)
		W.fire("ACTIONBAR_SLOT_CHANGED", 2)
		e.wait(0.8)
		e.expect(key(1) == "FireballR1" and ns.Keybind("FireballR1") == "2", "A macro with Fireball(Rank 1) counts too")
		rawset(_G, "GetMacroSpell", spellOf)
		-- The tooltip does not answer: rank 1 may be the game's word for any rank.
		local tip = C_TooltipInfo.GetAction
		place(2, 133)
		C_TooltipInfo.GetAction = function() return nil end
		ns.ForgetActionSlots()
		e.wait(0.8)
		e.expect(key(1) == "Frostbolt" and not ns.OnBars("FireballR1"), "Rank not certain: not suggested")
		C_TooltipInfo.GetAction = tip
		ns.ForgetActionSlots()
		place(2, 133)
		e.wait(0.8)
		-- A normal enemy is dead before the dear stacks pay off.
		busy("Fire Blast")
		stacks(2)
		e.target(b)
		W.aggro(b) b.rooted = true
		e.wait(0.5)
		e.expect(not S.targetElite and key(1) == "FireballR1", "Normal enemy: two stacks are enough: " .. list())
		stacks(1)
		e.wait(0.3)
		e.expect(key(1) == "ArcaneBlast" and why(1) == "Stacks 1/2", "...the second one still is: " .. list())
		stacks(2)
		idle("Arcane Power")
		e.castWait("Arcane Power")
		e.wait(0.3)
		e.expect(key(1) == "ArcaneBlast" and why(1) == "Stacks 2/4", "Under Arcane Power: up to four: " .. list())
		W.removeAura(P, "Arcane Power") ns.Forget("ArcanePower")
		-- Heating Up x3.
		busy("Arcane Power")
		idle("Presence of Mind", "Arcane Wrath")
		e.wait(0.3)
		e.expect(queueHas("PresenceOfMind"), "Presence of Mind is offered: " .. list())
		W.addAura(P, 400625, { stacks = 3, duration = 20 })
		e.wait(0.3)
		e.expect(key(1) == "Pyroblast" and why(1) == "Heating Up x3", "Three stacks: Pyroblast first: " .. list())
		e.expect(not queueHas("PresenceOfMind"), "...and no Presence of Mind for a cast that is short already")
		W.cast("Pyroblast")
		e.wait(0.3)
		e.expect(P.cast and P.cast.s.name == "Pyroblast" and P.cast.endAt - P.cast.start < 1.6, "Pyroblast takes 1.5 s")
		e.expect(not queueHas("Pyroblast"), "While it is being cast: not again (that one would take 6 s): " .. list())
		e.until_(function() return not P.cast end, 3)
		local again
		for _ = 1, 8 do if key(1) == "Pyroblast" then again = true end e.wait(0.1) end
		e.expect(ns.HeatingUpStacks() == 0 and not again, "The stacks are gone with it")
		-- Presence of Mind goes to Wrath at three stacks: Pyroblast is short then.
		W.addAura(P, 400625, { stacks = 3, duration = 20 })
		e.wait(0.3)
		e.castWait("Presence of Mind")
		e.wait(0.2)
		e.expect(key(1) == "ArcaneWrath" and why(1):find("Presence of Mind"), "Presence of Mind up: Arcane Wrath: " .. list())
		e.castWait("Arcane Wrath")
		e.wait(0.3)
		e.expect(key(1) == "Pyroblast", "...then the Pyroblast: " .. list())
		W.removeAura(P, 400625)
		e.wait(0.3)
		-- Procs.
		W.addAura(P, 400589, { duration = 15 })
		e.wait(0.3)
		e.expect(key(1) == "ArcaneMissiles" and why(1) == "Missile Barrage", "Missile Barrage: Arcane Missiles")
		W.removeAura(P, 400589)
		stacks(2)
		W.addAura(P, 12536, { duration = 15 })
		e.wait(0.3)
		e.expect(key(1) == "ArcaneBlast" and why(1):find("free"), "Clearcasting: a free Blast at two stacks, dearer than Arcane Wrath by now: " .. list())
		W.cast("Arcane Blast")
		e.wait(0.4)
		e.expect(not queueHas("ArcaneBlast", "free") and not queueHas("ArcaneMissiles", "free"), "The spell being cast is the free one, not the next: " .. list())
		e.killAll()
		e.expect(ns.Errors:Count() == 0, "No errors (" .. ns.Errors:Count() .. ")")
	end })

add({ key = "farcanepom", name = "Arcane: big cooldowns wait for a big fight", group = "Fight",
	desc = "Presence of Mind and Arcane Power are not suggested against a single normal enemy, but are as soon as a second one joins, and on an elite: Arcane Power at once, Presence of Mind when your Arcane Blast stacks are up.",
	zone = TARREN,
	player = ARCANE,
	setup = function(e)
		P.noProcs = true
		SC.defaultBar()
		e.SC.a = SC.spawn("farmer", { dist = 18, angle = 0, level = 59, hp = 60000 })
		e.SC.b = SC.spawn("farmer", { dist = 19, angle = 0.8, level = 58, hp = 60000 })
	end,
	script = function(e)
		local ns, a, b = ME(), e.SC.a, e.SC.b
		local S = ns.state
		e.target(a)
		W.aggro(a) a.rooted = true
		busy("Fire Blast")
		e.wait(0.6)
		e.expect(S.inCombat and not S.targetElite and S.enemies == 1, "One normal enemy (" .. tostring(S.enemies) .. ")")
		e.expect(ns.Ready("PresenceOfMind") and ns.Ready("ArcanePower"), "Both cooldowns are ready")
		e.expect(not queueHas("PresenceOfMind") and not queueHas("ArcanePower"), "...and neither is suggested: " .. list())
		e.expect(key(1) == "ArcaneBlast" and key(2) == "ArcaneWrath", "Arcane Blast first, Arcane Wrath once the stacks are up: " .. list())
		stacks(2)
		e.wait(0.3)
		e.expect(key(1) == "ArcaneWrath" and why(1) == "Your stacks are up", "...which is now: " .. list())
		-- Pressed anyway: the suggestions still say what to do with it.
		e.castWait("Presence of Mind")
		e.wait(0.2)
		e.expect(key(1) == "Pyroblast" and why(1):find("Presence of Mind"), "Pressed by yourself: Pyroblast as the instant: " .. list())
		W.removeAura(P, "Presence of Mind") ns.Forget("PoM")
		idle("Presence of Mind")
		-- A second enemy joins.
		W.aggro(b) b.rooted = true
		e.wait(0.6)
		e.expect(S.enemies == 2 and key(1) == "ArcanePower" and key(2) == "PresenceOfMind", "Two enemies: Arcane Power, then Presence of Mind: " .. list())
		-- An elite on its own.
		e.killAll()
		e.wait(1)
		local boss = SC.spawn("farmer", { dist = 18, angle = 0, level = 60, classification = "elite", hp = 60000 })
		e.target(boss)
		W.aggro(boss) boss.rooted = true
		busy("Fire Blast")
		stacks(3)
		e.wait(0.6)
		e.expect(key(1) == "ArcanePower" and not queueHas("PresenceOfMind"), "An elite, three stacks: Presence of Mind waits for the fourth: " .. list())
		stacks(4)
		e.wait(0.3)
		e.expect(S.targetElite and S.enemies == 1 and key(1) == "ArcanePower" and key(2) == "PresenceOfMind", "An elite alone: both again: " .. list())
		e.killAll()
		e.expect(ns.Errors:Count() == 0, "No errors (" .. ns.Errors:Count() .. ")")
	end })

add({ key = "farcanepyro", name = "Arcane: Pyroblast just learned", group = "Fight",
	desc = "Arcane with 11 points in Fire, before Heating Up: Pyroblast opens the fight when you are on your own (its long cast costs nothing then), not in a group; in the fight it is the spell for Presence of Mind and is never cast the long way. Bar swap has one button for it, on the main bar.",
	zone = TARREN,
	player = { level = 51, talents = { 32, 11, 0 }, talentRanks = { [400588] = 2, [11213] = 5 } },
	setup = function(e)
		P.noProcs = true
		SC.defaultBar()
		e.SC.a = SC.spawn("farmer", { dist = 28, angle = 0, level = 52, classification = "elite", hp = 60000 })
	end,
	script = function(e)
		local ns, a = ME(), e.SC.a
		e.target(a)
		e.wait(0.6)
		e.expect(ns.spec == "ARCANE" and not ns.HasHeatingUp() and ns.Known("Pyroblast"), "Arcane, Pyroblast known, no Heating Up")
		e.expect(key(1) == "Pyroblast" and key(2) == "ArcaneWrath", "On your own: Pyroblast opens: " .. list())
		W.cast("Pyroblast")
		e.wait(0.5)
		e.expect(P.cast and not queueHas("Pyroblast") and not queueHas("ArcaneWrath", "Opener"), "While it is on its way: what comes next: " .. list())
		W.stopCast()
		e.wait(0.4)
		local group = rawget(_G, "IsInGroup")
		rawset(_G, "IsInGroup", function() return true end)
		e.wait(0.4)
		e.expect(key(1) == "ArcaneWrath" and not queueHas("Pyroblast"), "In a group: Arcane Wrath opens: " .. list())
		rawset(_G, "IsInGroup", group)
		P.moving = true
		e.wait(0.4)
		e.expect(not queueHas("Pyroblast"), "Not while you run: " .. list())
		P.moving = false
		W.aggro(a) a.rooted = true
		a.dist = 18
		busy("Arcane Power")
		stacks(4)
		e.wait(0.6)
		e.expect(key(1) == "FireBlast" and key(2) == "PresenceOfMind" and not queueHas("Pyroblast"), "In the fight: Fire Blast, then Presence of Mind at four stacks: " .. list())
		e.castWait("Presence of Mind")
		e.wait(0.3)
		e.expect(key(1) == "Pyroblast" and why(1):find("Presence of Mind"), "Presence of Mind up: Pyroblast: " .. list())
		W.cast("Pyroblast")
		e.wait(0.4)
		e.expect(not P.cast and not queueHas("Pyroblast"), "An instant, and not asked for again: " .. list())
		e.killAll()
		e.expect(ns.Errors:Count() == 0, "No errors (" .. ns.Errors:Count() .. ")")
	end })

add({ key = "farcanelow", name = "Arcane: low on mana, no Heating Up, packs", group = "Fight",
	desc = "Too little mana for Arcane Blast: the 30 mana Fireball before the wand, and Evocation as the way back. Without the Heating Up talent Fire Blast is still used on cooldown. Clearcasting with a pack goes to an area spell.",
	zone = TARREN,
	player = { level = 52, talents = { 35, 5, 3 }, talentRanks = { [400588] = 2, [11213] = 5 } },
	setup = function(e)
		P.noProcs = true
		noGems()
		SC.defaultBar()
		e.SC.a = SC.spawn("farmer", { dist = 18, angle = 0, level = 52, hp = 60000 })
		e.SC.more = {}
		for i = 1, 3 do e.SC.more[i] = SC.spawn("farmer", { dist = 20 + i, angle = 0.6 + i * 0.15, level = 52, hp = 60000 }) end
	end,
	script = function(e)
		local ns, a = ME(), e.SC.a
		e.target(a)
		W.aggro(a) a.rooted = true
		busy("Arcane Power", "Presence of Mind", "Arcane Wrath")
		e.wait(0.6)
		e.expect(not ns.HasHeatingUp() and key(1) == "FireBlast" and why(1) == "On cooldown" and key(2) == "ArcaneBlast" and not queueHas("Pyroblast"), "No Heating Up: Fire Blast on cooldown, no hard-cast Pyroblast in the fight: " .. list())
		busy("Fire Blast")
		place(2, 133)
		stacks(1)
		local dear = W.spellCost(W.spell(W.highest("Arcane Blast")))
		P.mana = dear - 5
		W.fire("UNIT_POWER_UPDATE", "player", "MANA")
		e.wait(0.9)
		e.expect(key(1) == "FireballR1" and why(1):find("Low mana") and key(2) == "Shoot", "Arcane Blast too dear: the 30 mana Fireball, then the wand: " .. list())
		e.expect(reactKey() == "Evocation", "...and Evocation as the way back: " .. tostring(reactKey()))
		P.mana = 10
		W.fire("UNIT_POWER_UPDATE", "player", "MANA")
		e.wait(0.4)
		e.expect(key(1) == "Shoot", "Nothing left: the wand: " .. list())
		P.mana = P.manaMax
		W.fire("UNIT_POWER_UPDATE", "player", "MANA")
		stacks(0)
		for _, u in ipairs(e.SC.more) do W.aggro(u) u.rooted = true end
		W.addAura(P, 12536, { duration = 15 })
		e.wait(0.8)
		e.expect(key(1) == "Blizzard" and why(1):find("free"), "A pack at range with Clearcasting: a free Blizzard: " .. list())
		a.dist = 6
		for _, u in ipairs(e.SC.more) do u.dist = 6 end
		e.wait(0.8)
		e.expect(key(1) == "ArcaneExplosion" and why(1):find("free"), "...and Arcane Explosion when they are on you: " .. list())
		-- Another build: the rank check speaks up about a rank 1 Fireball again.
		e.killAll()
		e.wait(1)
		P.talents = { 5, 38, 0 }
		P.talentRanks = { [400624] = 1 }
		W.fire("TRAIT_CONFIG_UPDATED", 77)
		W.fire("SPELLS_CHANGED")
		e.wait(2)
		local low = ns.LowRank:Scan()
		e.expect(ns.spec == "FIRE" and #low == 1 and low[1].old == 133, "As a Fire mage the rank check offers to update it (" .. #low .. ")")
		e.expect(ns.Errors:Count() == 0, "No errors (" .. ns.Errors:Count() .. ")")
	end })

add({ key = "fmoving", name = "On the move in a fight", group = "Fight",
	desc = "Your speed is hidden in combat. While you run the HUD asks for spells you can cast on the move, and the distance between two far steps shows as a plain band.",
	zone = TARREN,
	player = ARCANE,
	setup = function(e)
		P.noProcs = true
		SC.defaultBar()
		e.SC.a = SC.spawn("farmer", { dist = 18, angle = 0, level = 60, classification = "elite", hp = 60000 })
	end,
	script = function(e)
		local ns, a = ME(), e.SC.a
		e.target(a)
		W.aggro(a) a.rooted = true
		busy("Arcane Power", "Presence of Mind")
		e.wait(0.6)
		stacks(4)
		e.wait(0.3)
		e.expect(key(1) == "FireBlast" and key(2) == "ArcaneWrath", "Standing: Fire Blast, then Arcane Wrath: " .. list())
		busy("Fire Blast")
		e.wait(0.3)
		e.expect(key(1) == "ArcaneWrath", "Fire Blast on cooldown: Arcane Wrath: " .. list())
		idle("Fire Blast")
		P.moving = true
		a.dist = 18
		e.wait(0.3)
		local bad
		for i, q in ipairs(build().queue) do if q.key == "ArcaneWrath" or q.key == "Pyroblast" or q.key == "ArcaneMissiles" then bad = q.key end end
		e.expect(ns.state.moving and key(1) == "FireBlast" and not bad, "Running: only what works on the move comes first: " .. list())
		P.moving = false
		e.wait(0.3)
		e.expect(not ns.state.moving and queueHas("ArcaneWrath"), "Standing again: Arcane Wrath is back: " .. list())
		-- The distance between two wide steps: a band while speeds are hidden.
		local st, now = {}, GetTime()
		local first = ns.Range:Estimate(st, 20, 30, now, "target")
		local second = ns.Range:Estimate(st, 10, 20, now + 1, "target")
		local third = ns.Range:Estimate(st, 10, 20, now + 3, "target")
		e.expect(first == nil and second == nil and third == nil, "Speeds hidden: no made-up number")
		e.killAll()
	end })

add({ key = "fmine", name = "Whose enemies count", group = "Fight",
	desc = "Another player's enemies next to you are no reason for area spells or a sheep. Your own sheep does not count towards them either, and nothing that would wake it is suggested.",
	zone = TARREN,
	setup = function(e)
		e.SC.a = SC.spawn("farmer", { dist = 20, angle = 0, hp = 60000 })
		e.SC.o = {}
		for i = 1, 3 do e.SC.o[i] = SC.spawn("farmer", { dist = 22 + i, angle = 0.4 + 0.15 * i, hp = 60000 }) end
	end,
	script = function(e)
		local ns, a, o = ME(), e.SC.a, e.SC.o
		e.target(a)
		W.aggro(a) a.rooted = true
		for _, u in ipairs(o) do u.others = true u.aggro = true u.rooted = true end
		e.wait(0.6)
		e.expect(ns.state.enemies == 1 and not queueHas("Blizzard"), "Three of someone else's enemies: one enemy, no Blizzard: " .. list())
		e.expect(not reactReason():find("Sheep the add"), "...and no 'sheep the add' (" .. reactReason() .. ")")
		-- They turn on you.
		for _, u in ipairs(o) do u.others = nil end
		e.wait(0.6)
		e.expect(ns.state.enemies == 4 and queueHas("Blizzard"), "All four on you: Blizzard: " .. list())
		-- One of them becomes a sheep: it stays in the fight.
		e.target(o[1])
		e.castWait("Polymorph")
		e.target(a)
		e.wait(1)
		e.expect(o[1].sheeped and o[1].aggro and ns.state.enemies == 4 and ns.state.sheeped, "The sheep stays in combat and is known as one")
		e.expect(not queueHas("Blizzard") and not queueHas("ArcaneExplosion") and not queueHas("ConeOfCold"), "Nothing that would wake it: " .. list())
		e.killAll()
	end })

add({ key = "frefused", name = "A key pressed too early, and fear", group = "Fight",
	desc = "Pressing a key while Arcane Missiles runs is refused by the game: the HUD keeps saying not to clip. Feared as an undead mage: Will of the Forsaken; a stun does not ask for it. A running enemy's warning ends when you change target.",
	zone = TARREN,
	player = ARCANE,
	setup = function(e)
		P.noProcs = true
		SC.defaultBar()
		e.SC.a = SC.spawn("farmer", { dist = 18, angle = 0, level = 60, hp = 60000 })
		e.SC.b = SC.spawn("farmer", { dist = 19, angle = 0.8, level = 60, hp = 60000 })
	end,
	script = function(e)
		local ns, a, b = ME(), e.SC.a, e.SC.b
		e.target(a)
		W.aggro(a) a.rooted = true
		W.cast("Arcane Missiles")
		e.wait(0.4)
		e.expect(ns.state.channeling == "ArcaneMissiles" and why(1):find("clip"), "Channelling: don't clip")
		W.cast("Frostbolt") -- refused
		e.wait(0.2)
		e.expect(P.cast and ns.state.channeling == "ArcaneMissiles" and why(1):find("clip"), "A refused key press changes nothing: " .. list())
		e.until_(function() return not P.cast end, 6)
		e.wait(0.2)
		e.expect(not ns.state.channeling and not ns.state.casting, "The channel's own end is noticed")
		-- A stop event that never came.
		ns.state.casting, ns.state.castStartAt = "ArcaneBlast", GetTime()
		e.wait(1)
		e.expect(ns.state.casting == nil, "A lost stop event does not leave 'casting' on")
		-- Loss of control.
		local ready, known = ns.Ready, ns.Known
		ns.Ready = function(k) if k == "WillOfTheForsaken" then return true end return ready(k) end
		P.control = { kind = "FEAR", full = false }
		e.wait(0.3)
		e.expect(ns.Controlled() == true and reactKey() == "WillOfTheForsaken" and build().panic == "WillOfTheForsaken", "Feared (kind hidden): Will of the Forsaken")
		P.control = { kind = "STUN" }
		e.wait(0.3)
		e.expect(ns.Controlled() == "unknown" and reactKey() ~= "WillOfTheForsaken", "Stunned: no prompt for it")
		P.control = nil
		ns.Ready = ready
		-- Someone runs away; you change target.
		a.hp = 90
		W.fire("CHAT_MSG_MONSTER_EMOTE", "%s attempts to run away in fear!", a.name)
		e.wait(0.2)
		e.expect(ns.TargetFleeing(), "It runs away")
		e.target(b)
		W.aggro(b) b.rooted = true
		e.wait(0.3)
		e.expect(not ns.TargetFleeing(), "Your next target does not")
		e.killAll()
	end })

add({ key = "fcount", name = "Arcane Power, the x4 banner, room for herbs", group = "Fight",
	desc = "Arcane Power's dearer spells do not spoil the Arcane Blast count afterwards, 'Arcane Blast x4' shows once per build-up, a herb bag counts as room for herbs, and the switched-off shield icon stays away.",
	zone = TARREN,
	player = ARCANE,
	setup = function(e)
		P.noProcs = true
		SC.defaultBar()
		e.SC.a = SC.spawn("farmer", { dist = 18, angle = 0, level = 60, classification = "elite", hp = 60000 })
		e.SC.x4 = 0
		ME():Listen("MEM_PROC", function(n) if n == "ArcaneBlast4" then e.SC.x4 = e.SC.x4 + 1 end end)
	end,
	script = function(e)
		local ns, a = ME(), e.SC.a
		e.target(a)
		W.aggro(a) a.rooted = true
		e.wait(0.5)
		e.expect(ns.ArcaneBlastStacks() == 0, "No stacks")
		-- The timer says Arcane Power, the buff is not there yet.
		ns.Remember("ArcanePower", 15)
		e.wait(0.5)
		ns.Forget("ArcanePower")
		stacks(2)
		e.wait(0.3)
		e.expect(ns.ArcaneBlastStacks() == 2, "Two stacks read as two afterwards (" .. ns.ArcaneBlastStacks() .. ")")
		stacks(0)
		e.wait(0.3)
		for _ = 1, 6 do P.mana = P.manaMax e.castWait("Arcane Blast") e.wait(0.1) end
		e.expect(e.SC.x4 == 1, "Six Blasts in a row: the banner once (" .. e.SC.x4 .. ")")
		e.killAll()
		e.wait(3)
		e.expect(strict() or (ns.root.procIDs or {}).ArcaneBlast == W.BLAST_BUFF, "The buff's ID is noted for the proc strip")
		-- Bags: 2 free slots, and 8 in a herb bag.
		P.bagFamily = {}
		for b = 0, 4 do for s = 1, P.bagSize[b] or 0 do P.bags[b][s] = P.bags[b][s] or { id = 159, count = 1 } end end
		P.bags[0][1], P.bags[0][2] = nil, nil
		local before = ns.BagSpace(32)
		P.bagSize[4], P.bags[4], P.bagFamily[4] = 8, {}, 32
		e.expect(before == 2 and ns.BagSpace(32) == 10 and ns.BagSpace() == 2 and ns.Focus.BagsFree() == 10, "A herb bag is room for herbs, not for other things")
		-- "Ice Barrier left" switched off.
		ns.db.hud.shieldIcon = false
		ns.Shield:ApplySettings()
		e.castWait("Mana Shield")
		e.wait(0.5)
		e.expect(not rawget(_G, "ClassEverythingShield"):IsShown(), "Shield icon off: casting a shield does not bring it back")
	end })

add({ key = "fopts", name = "Options: suggestions without a target, sheep banners off", group = "Fight",
	desc = "With 'Only with an enemy targeted' off, the HUD suggests buffs out of combat. With the Polymorph timer off, no sheep banners.",
	zone = TARREN,
	settings = { hud = { onlyWithTarget = false, sheepTimer = false } },
	setup = function(e)
		e.SC.a = SC.spawn("farmer", { dist = 20, angle = -0.15 })
		e.SC.b = SC.spawn("footman", { dist = 24, angle = 0.2 })
		e.SC.broke = counter("SHEEP_BROKE")
		local A = ME().Alerts
		local orig = A.Show
		e.SC.banners = 0
		A.Show = function(self, id, ...)
			if id == "sheep" then e.SC.banners = e.SC.banners + 1 end
			return orig(self, id, ...)
		end
	end,
	script = function(e)
		local a, b = e.SC.a, e.SC.b
		e.wait(1)
		local q = build().queue
		if strict() then
			-- Buffs hidden all the time: "unknown" is never taken for "missing".
			e.expect(q[1] == nil, "No target, buffs hidden (strict): nothing guessed")
		else
			e.expect(q[1] ~= nil and (q[1].key == "ArcaneIntellect" or q[1].key == "FrostArmor" or q[1].key == "IceArmor"),
				"No target, out of combat: buffs suggested (" .. tostring(q[1] and q[1].key) .. ")")
		end
		W.aggro(a); W.aggro(b)
		a.rooted = true
		e.target(b)
		e.castWait("Polymorph")
		e.target(b)
		e.castWait("Fire Blast")
		e.wait(0.5)
		e.expect(e.SC.broke.v >= 1 and e.SC.banners == 0, "Sheep broke with the timer off: no banner")
		e.killAll()
	end })

add({ key = "fcache", name = "HUD: spell reads shared and kept briefly, never stale", group = "Fight",
	desc = "The HUD, the cooldown bar and the reminders ask about the same spells many times a second, and each game answer is a new table. The answers are now shared and kept for a moment, so the game is asked far less often, yet a cooldown still shows the moment it starts and the moment it ends.",
	zone = TARREN,
	setup = function(e)
		e.SC.a = SC.spawn("footman", { dist = 18, angle = 0 })
	end,
	script = function(e)
		local a = e.SC.a
		local M = ME()
		e.target(a)
		W.aggro(a)
		a.rooted = true
		e.wait(1)
		local R = M.SpellReads
		local c0, m0 = R.cooldown, R.cost
		e.wait(3)
		local cps, mps = (R.cooldown - c0) / 3, (R.cost - m0) / 3
		e.expect(cps < 60, ("In a fight with the HUD up: %.0f cooldown reads a second"):format(cps))
		e.expect(mps < 15, ("In a fight with the HUD up: %.0f mana-cost reads a second"):format(mps))
		e.castWait("Fire Blast")
		e.expect(M.OnCooldown("FireBlast"), "Fire Blast cast: on cooldown straight away")
		e.expect(not M.Ready("FireBlast"), "Fire Blast cast: not suggested as ready")
		local cd = M.SpellCooldown(M.Spell("FireBlast"))
		local dur = cd and not M.issecret(cd.duration) and cd.duration or nil
		local left = (dur and dur > 0) and (cd.startTime + dur - W.now) or 8
		e.wait(left + 0.25)
		e.expect(not M.OnCooldown("FireBlast"), ("Fire Blast ready again: shown within a quarter second (%.1f s cooldown)"):format(left))
		e.killAll()
	end })
