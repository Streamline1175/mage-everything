-- Class Everything simulator: mana gems (one key for all of them, when to use
-- one, and the ones a higher level brings).
local SC = SIMSCENARIOS; local W, UI = SIMWORLD, SIMUI; local P = W.player; local add = SC.add
local TARREN = { "Hillsbrad Foothills", "Tarren Mill" }
local RUBY, CITRINE, JADE, AGATE = 8008, 8007, 5513, 5514

local function ME() return SIMAPI.ns end
local function G(n) return rawget(_G, n) end
local function build() return ME().Rotation:Build() end
local function reactKey() local r = build().reaction return r and r.key end
local function mana(v) P.mana = v W.fire("UNIT_POWER_UPDATE", "player", "MANA") end
-- The most mana at which the add-on can know that a gem's worth is missing:
-- mana itself is hidden, so it takes a spell you can no longer pay for.
local function known(id)
	local max = P.manaMax
	local _, share = ME().ManaBelow((max - ME().GemMana("item:" .. id)) / max)
	return math.floor(share * max) - 5
end
local function mine() for _, m in ipairs(W.macros.mine) do if m.name == "ME Gems" then return m end end end
local function slotOf() for s, a in pairs(W.actions) do if a.macro and a.macro.name == "ME Gems" then return s end end end
local function placed(plan) local t = {} for _, s in ipairs(plan.slots) do if s.to then t[s.to] = s end end return t end
local function put(slot, name) local id = W.highest(name) if id then W.actions[slot] = { kind = "spell", id = id } end end
local function press(slot) W.withHardware(SIMBLIZZ.UseAction, slot) end
-- The gem icon in the cooldown row: its number, and whether it is greyed.
local function gemIcon()
	local row = G("ClassEverythingCooldowns")
	for _, f in ipairs(row and { row:GetChildren() } or {}) do
		if f.key == "ManaGems" and f:IsVisible() then return f end
	end
end
local BAGS = { { 6948, 1 }, { 8079, 20 }, { 22895, 20 } }
-- The bars of a twelve-button mouse, with an Arcane mage's spells on them.
local function arcaneBars(e)
	SC.bars(e)
	W.actions = {}
	for i, n in ipairs({ "Arcane Blast", "Arcane Missiles", "Fire Blast", "Arcane Wrath", "Frost Nova", "Cone of Cold", "Counterspell", "Polymorph", "Blink", "Frostbolt", "Evocation", "Arcane Explosion" }) do put(i, n) end
end

add({ key = "gemkey", name = "Mana gems: every gem on one key", group = "Combat",
	desc = "Level 51, Arcane. Bar swap makes one macro and places it: out of a fight it conjures the Citrine, the Jade and the Agate in turn, in a hard fight it uses the biggest, and two minutes later the next.",
	zone = TARREN,
	player = { level = 51, talents = { 35, 7, 0 }, bags = BAGS },
	setup = arcaneBars,
	script = function(e)
		local ns = ME()
		e.wait(6)
		SlashCmdList.CLASSEVERYTHING("bars")
		e.wait(0.5)
		local win = G("ClassEverythingBarSwap")
		local s = placed(win.plan).ManaGems
		e.expect(s and s.key, "Bar swap gives the gems one key (" .. tostring(s and s.key) .. ")")
		e.expect(not placed(win.plan).ConjureManaCitrine, "...and no button for each conjure spell")
		e.expect(#W.macros.mine + #W.macros.shared == 0, "Nothing is made before you press Apply")
		ns.BarSwap:Apply(win.plan)
		e.wait(2)
		local m, slot = mine(), slotOf()
		e.expect(m and slot == s.slot, "Apply makes one macro of yours and puts it on that button")
		if not slot then return end
		e.say((m.body:gsub("\n", " | ")))
		e.expect(#m.body <= 255, "It fits a macro (" .. #m.body .. " characters)")
		e.expect(not e.chatHas("did not take"), "The check afterwards is happy")
		e.expect(#ns.BarSwap:Plan("best").changes == 0, "Applying again would change nothing")
		-- Out of a fight: one press, one gem, the biggest missing first.
		local order = {}
		for i, id in ipairs({ CITRINE, JADE, AGATE }) do
			mana(P.manaMax)
			press(slot)
			e.wait(3.8)
			order[i] = W.itemCount(id) == 1
		end
		e.expect(order[1] and order[2] and order[3], "Three presses: Citrine, Jade, Agate")
		e.expect(not mine().body:find("/cast"), "All carried: nothing left to conjure")
		mana(P.manaMax)
		press(slot)
		e.wait(0.5)
		e.expect(not P.cast and W.itemCount(CITRINE) == 1, "Pressed once more: nothing is cast and no gem is used")
		local icon = gemIcon()
		e.expect(icon and icon.num:GetText() == "3", "The cooldown row shows how many you carry (" .. tostring(icon and icon.num:GetText()) .. ")")
		-- A hard fight.
		local a = SC.spawn("farmer", { dist = 22, angle = 0, classification = "elite", level = 52, hp = 90000 })
		e.target(a)
		W.aggro(a)
		a.rooted = true
		mana(P.manaMax - 600)
		e.wait(0.5)
		e.expect(reactKey() == "ManaShield", "600 missing: the Citrine (up to 925) would be partly wasted, so not yet (" .. tostring(reactKey()) .. ")")
		local low = known(CITRINE)
		mana(low)
		e.wait(0.5)
		local b = build()
		local r = b.reaction
		e.expect(r and r.key == "item:8007" and not b.oom, ("%d of %d mana: the Citrine, before you run dry (%s)"):format(low, P.manaMax, tostring(r and r.reason)))
		e.expect(ns.Keybind("item:8007") == ns.Keybind("item:5514") and ns.Keybind("item:8007") ~= nil, "The HUD shows its key: " .. tostring(ns.Keybind("item:8007")))
		press(slot)
		e.wait(0.5)
		e.expect(W.itemCount(CITRINE) == 0 and W.itemCount(JADE) == 1 and W.itemCount(AGATE) == 1, "One press uses the Citrine and only that")
		mana(low)
		e.wait(0.5)
		e.expect(not tostring(reactKey()):find("^item:"), "On cooldown: no gem suggested")
		press(slot)
		e.wait(0.3)
		e.expect(W.itemCount(JADE) == 1, "Pressing again too early uses nothing")
		icon = gemIcon()
		e.expect(icon and icon.num:GetText() == "2" and icon.tex:IsDesaturated(), "The icon: 2 left, on cooldown")
		-- Two minutes later.
		W.gemCD.start = W.now - 121
		W.fire("BAG_UPDATE_COOLDOWN")
		mana(low)
		e.wait(0.5)
		e.expect(reactKey() == "item:5513", "Two minutes on: the Jade (" .. tostring(reactKey()) .. ")")
		press(slot)
		e.wait(0.5)
		e.expect(W.itemCount(JADE) == 0 and W.itemCount(AGATE) == 1, "The same key uses it")
		e.killAll()
		W.leaveCombatIfDone()
		e.wait(1.5)
		e.expect(mine().body:find("/cast %[nocombat%]Conjure Mana Citrine"), "After the fight the key conjures the Citrine again")
		SlashCmdList.CLASSEVERYTHING("gems")
		e.expect(e.chatHas("Mana Citrine: 775%-925 mana, .*missing") and e.chatHas("Mana Ruby: from level 58"), "/mage gems: what is missing, and the Ruby to come")
		SC.tidyBars(e)
		e.expect(ns.Errors:Count() == 0, "No errors (" .. ns.Errors:Count() .. ")")
	end })

add({ key = "gemwhen", name = "Mana gems: early in hard fights only", group = "Fight",
	desc = "An ordinary enemy: no gem while you can still cast, because the next one costs more mana than this one gives. Dry: a gem. Three enemies, an elite or a dungeon: as soon as none of it is wasted.",
	zone = TARREN,
	player = { level = 51, talents = { 35, 7, 0 }, bags = { { 6948, 1 }, { CITRINE, 1 }, { AGATE, 1 }, { 8079, 20 } } },
	script = function(e)
		local a = SC.spawn("farmer", { dist = 22, angle = 0, level = 51, hp = 90000 })
		e.wait(1)
		e.target(a)
		W.aggro(a)
		a.rooted = true
		local low = known(CITRINE)
		mana(low)
		e.wait(0.5)
		e.expect(reactKey() ~= "item:8007", ("One ordinary enemy, %d of %d mana: the gem is kept"):format(low, P.manaMax))
		mana(20)
		e.wait(0.5)
		local r = build().reaction
		e.expect(r and r.key == "item:8007" and r.reason:find("Out of mana"), "Dry: use the Citrine (" .. tostring(r and r.reason) .. ")")
		mana(low)
		local pack = { SC.spawn("farmer", { dist = 24, angle = 0.3, level = 51, hp = 90000 }), SC.spawn("farmer", { dist = 24, angle = -0.3, level = 51, hp = 90000 }) }
		for _, u in ipairs(pack) do W.aggro(u) u.rooted = true end
		e.wait(9)
		mana(low)
		e.wait(0.5)
		e.expect(ME().state.enemies >= 3 and reactKey() == "item:8007", "Three of them: early (" .. ME().state.enemies .. " enemies, " .. tostring(reactKey()) .. ")")
		for _, u in ipairs(pack) do W.damage(u, u.hp + 1) end
		e.wait(1)
		mana(low)
		e.wait(0.3)
		e.expect(reactKey() ~= "item:8007", "Back to one: kept again")
		ME().db.reaction.gemEarly = false
		W.zone.instance = { name = "Maraudon", type = "party", map = 349 }
		e.wait(0.5)
		e.expect(reactKey() ~= "item:8007", "In a dungeon with 'early' turned off: kept")
		ME().db.reaction.gemEarly = true
		e.wait(0.5)
		e.expect(reactKey() == "item:8007", "In a dungeon: early")
		W.zone.instance = nil
		e.killAll()
		W.leaveCombatIfDone()
		e.wait(1)
		mana(low)
		e.wait(0.5)
		e.expect(reactKey() ~= "item:8007", "Out of a fight: no gem (drink instead)")
	end })

add({ key = "gemruby", name = "Mana gems: the Ruby at 58 joins by itself", group = "Combat",
	desc = "The gem key is set up before Conjure Mana Ruby is trained. Once it is, the same key conjures and uses the Ruby first, with nothing for you to do.",
	zone = TARREN,
	player = { level = 58, talents = { 35, 14, 0 }, bags = BAGS },
	setup = function(e)
		P.known = P.known or {}
		P.known[10054] = false
		arcaneBars(e)
	end,
	script = function(e)
		local ns = ME()
		e.wait(6)
		ns.BarSwap:Apply(ns.BarSwap:Plan("best"))
		e.wait(1)
		local m, slot = mine(), slotOf()
		e.expect(m and slot and m.body:find("Conjure Mana Citrine", 1, true) and not m.body:find("8008"), "Before training: Citrine first, no Ruby")
		e.expect(table.concat(ns.Gems:Tip(), " "):find("Mana Ruby joins it by itself once you learn it %(level 58%)"), "The tooltip says the Ruby will join")
		P.known[10054] = nil
		W.fire("LEARNED_SPELL_IN_SKILL_LINE", 10054, 1)
		W.fire("SPELLS_CHANGED")
		e.wait(3)
		e.expect(m.body:find("/cast [nocombat]Conjure Mana Ruby", 1, true) and m.body:find("/use %[combat%]item:8008\n/use %[combat%]item:8007"), "Trained: the Ruby comes first (" .. m.body:gsub("\n", " | ") .. ")")
		e.expect(slotOf() == slot and #ns.BarSwap:Plan("best").changes == 0, "Same key, nothing to apply")
		mana(P.manaMax)
		press(slot)
		e.wait(3.8)
		e.expect(W.itemCount(RUBY) == 1, "Pressing it conjures the Ruby")
		SC.tidyBars(e)
		e.expect(ns.Errors:Count() == 0, "No errors (" .. ns.Errors:Count() .. ")")
	end })

add({ key = "gemown", name = "Mana gems: Undo, and a macro you changed", group = "Combat",
	desc = "Undo takes the macro away with the button. Once you change the text of the macro yourself it is yours: the add-on neither rewrites it nor deletes it.",
	zone = TARREN,
	player = { level = 51, talents = { 35, 7, 0 }, bags = BAGS },
	setup = function(e)
		arcaneBars(e)
		W.macros.mine = { { name = "AAA", icon = 134400, body = "/dance" }, { name = "Zzz", icon = 134400, body = "/sleep" } }
	end,
	script = function(e)
		local ns = ME()
		e.wait(6)
		ns.BarSwap:Apply(ns.BarSwap:Plan("best"))
		e.wait(1)
		local slot = slotOf()
		e.expect(slot and #W.macros.mine == 3, "Made beside your own macros")
		if not slot then return end
		ns.Tools:Undo()
		e.wait(0.5)
		e.expect(not mine() and not slotOf() and #W.macros.mine == 2 and W.actions[slot] == nil, "Undo: the button is empty again and the macro is gone; yours are untouched")
		-- Again, and now you make it your own.
		ns.BarSwap:Apply(ns.BarSwap:Plan("best"))
		e.wait(1)
		local text = "#showtooltip\n/use Mana Citrine"
		EditMacro("ME Gems", nil, 136116, text)
		W.addItem(CITRINE, 1)
		W.fire("SPELLS_CHANGED")
		e.wait(2)
		e.expect(mine().body == text and mine().icon == 136116, "You changed it: the add-on leaves it as it is")
		SlashCmdList.CLASSEVERYTHING("gems")
		e.expect(e.chatHas("You have changed the macro 'ME Gems'"), "/mage gems says so")
		ns.Tools:Undo()
		e.wait(0.5)
		e.expect(mine() and mine().body == text, "Undo does not delete it")
		-- A new icon only is no change of the text: it stays, and the text keeps up.
		DeleteMacro("ME Gems")
		ns.BarSwap:Apply(ns.BarSwap:Plan("best"))
		e.wait(1)
		EditMacro("ME Gems", nil, 136116)
		W.addItem(JADE, 1)
		e.wait(1)
		e.expect(mine().icon == 136116 and mine().body:find("Conjure Mana Agate"), "Your own icon stays while the text keeps up")
		-- The macro window is open: not under your hands.
		local f = CreateFrame("Frame", "MacroFrame", UIParent)
		W.addItem(AGATE, 1)
		e.wait(1)
		e.expect(mine().body:find("Conjure Mana Agate"), "Macro window open: it waits")
		f:Hide()
		W.fire("SPELLS_CHANGED")
		e.wait(2)
		e.expect(not mine().body:find("/cast"), "Closed: it catches up")
		rawset(_G, "MacroFrame", nil)
		SC.tidyBars(e)
		e.expect(ns.Errors:Count() == 0, "No errors (" .. ns.Errors:Count() .. ")")
	end })

add({ key = "gemfull", name = "Mana gems: no room for a macro, or left out", group = "Combat",
	desc = "All 150 macros used, or the gem key left out by you: Bar swap gives each conjure spell a button instead. Buttons you had for them are never taken away without the one key in their place.",
	zone = TARREN,
	player = { level = 51, talents = { 35, 7, 0 }, bags = BAGS },
	setup = function(e)
		arcaneBars(e)
		for i = 1, 120 do W.macros.shared[i] = { name = ("S%03d"):format(i), icon = 134400, body = "/dance" } end
		for i = 1, 30 do W.macros.mine[i] = { name = ("M%03d"):format(i), icon = 134400, body = "/dance" } end
	end,
	script = function(e)
		local ns = ME()
		local BS = ns.BarSwap
		e.wait(6)
		local p = placed(BS:Plan("best"))
		e.expect(not p.ManaGems and p.ConjureManaCitrine and p.ConjureManaJade and p.ConjureManaAgate, "Macros full: Citrine, Jade and Agate each get a button")
		-- Room only in the account's list.
		table.remove(W.macros.shared)
		e.expect(placed(BS:Plan("best")).ManaGems, "One free in the account's list: the one key")
		BS:Apply(BS:Plan("best"))
		e.wait(1)
		local shared
		for _, m in ipairs(W.macros.shared) do if m.name == "ME Gems" then shared = m end end
		e.expect(shared and #W.macros.mine == 30 and slotOf(), "Made there")
		-- Left out by you.
		BS.Record().skip.ManaGems = true
		p = placed(BS:Plan("best"))
		e.expect(not p.ManaGems and p.ConjureManaCitrine and p.ConjureManaAgate, "Left out: the conjure spells get their buttons")
		BS.Record().skip.ManaGems = nil
		-- A conjure button of yours stays beside the one key where there is room.
		put(70, "Conjure Mana Citrine")
		W.fire("ACTIONBAR_SLOT_CHANGED", 70)
		p = placed(BS:Plan("swap"))
		e.expect(p.ManaGems and p.ConjureManaCitrine and p.ConjureManaCitrine.slot == 70, "Keep my keys: your own Citrine button stays")
		SC.tidyBars(e)
		e.expect(ns.Errors:Count() == 0, "No errors (" .. ns.Errors:Count() .. ")")
	end })
