-- Class Everything simulator: Bar swap's keys (Shift, Ctrl and Alt + 1-12),
-- which spell goes on which bar, and what happens to buttons of your own.
local SC = SIMSCENARIOS; local W, UI = SIMWORLD, SIMUI; local P = W.player; local add = SC.add

local function ME() return SIMAPI.ns end
local function G(n) return rawget(_G, n) end
local KEYS = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "=" }
local BARS = { { 1, "ACTIONBUTTON" }, { 61, "MULTIACTIONBAR1BUTTON" }, { 49, "MULTIACTIONBAR2BUTTON" }, { 25, "MULTIACTIONBAR3BUTTON" },
	{ 37, "MULTIACTIONBAR4BUTTON" }, { 145, "MULTIACTIONBAR5BUTTON" }, { 157, "MULTIACTIONBAR6BUTTON" }, { 169, "MULTIACTIONBAR7BUTTON" } }

-- Four bars. plain: with the keys of a new character (Shift + 1-6 turn the
-- page, Ctrl + 1-10 are pet buttons, Ctrl with - and = the volume); else
-- Ctrl + 1-12 on Bar 2 and Shift + 1-12 on Bar 3.
local function four(e, plain)
	SC.bars(e)
	local f = CreateFrame("Frame", "MultiBarRight", UIParent)
	f:SetSize(10, 10)
	f:SetPoint("BOTTOMRIGHT", 0, 0)
	e.SC.out.frames.MultiBarRight = f
	if plain then
		for i = 1, 12 do
			W.bindings["MULTIACTIONBAR1BUTTON" .. i], W.bindings["MULTIACTIONBAR2BUTTON" .. i] = nil, nil
			if i <= 6 then W.bindings["ACTIONPAGE" .. i] = "SHIFT-" .. KEYS[i] end
			if i <= 10 then W.bindings["BONUSACTIONBUTTON" .. i] = "CTRL-" .. KEYS[i] end
		end
		W.bindings.MASTERVOLUMEUP, W.bindings.MASTERVOLUMEDOWN = "CTRL-=", "CTRL--"
	end
	W.actions = {}
	W.macros.mine, W.macros.shared = {}, {}
end
local function tidy(e)
	SC.tidyBars(e)
	SIM_MODCLICK.SELFCAST = "ALT"
	W.refuseKeys, W.bindSet = nil, nil
	W.macros.mine, W.macros.shared = {}, {}
end
local function put(slot, name) W.actions[slot] = { kind = "spell", id = W.highest(name) } end
local function item(slot, id) W.actions[slot] = { kind = "item", id = id } end
local function macro(slot, name, body)
	local m
	for _, x in ipairs(W.macros.mine) do if x.name == name then m = x end end
	if not m then
		m = { name = name, icon = 134400, body = body }
		table.insert(W.macros.mine, m)
	end
	W.actions[slot] = { kind = "macro", id = W.macroIndex(m), macro = m }
end
local function nameAt(slot)
	local a = W.actions[slot]
	if not a then return "-" end
	return a.macro and a.macro.name or a.kind == "spell" and W.spells[a.id].name or a.kind == "item" and W.item(a.id).name or a.kind .. a.id
end
local function row(first) local t = {} for i = 0, 11 do t[#t + 1] = nameAt(first + i) end return table.concat(t, ", ") end
local function sig(a) return a.kind .. ":" .. (a.macro and a.macro.name or a.id) end
local function buttons() local t = {} for s, a in pairs(W.actions) do t[s] = sig(a) end return t end
local function keyCopy()
	local t = {}
	for cmd in pairs(W.bindings) do
		local l = { GetBindingKey(cmd) }
		if #l > 0 then t[cmd] = table.concat(l, " ") end
	end
	return t
end
-- The first thing in which two tables differ, or nil.
local function differ(a, b)
	for k, v in pairs(a) do if b[k] ~= v then return ("%s: %s -> %s"):format(tostring(k), tostring(v), tostring(b[k])) end end
	for k, v in pairs(b) do if a[k] == nil then return ("%s: nothing -> %s"):format(tostring(k), tostring(v)) end end
end
-- Whatever is not a mage spell, counted.
local function things()
	local t = {}
	for _, a in pairs(W.actions) do
		if (a.kind ~= "spell" or not ME().KeyForSpell(a.id)) and not (a.macro and a.macro.name == "ME Gems") then t[sig(a)] = (t[sig(a)] or 0) + 1 end
	end
	return t
end
local function respec(level, a, f, fr)
	P.level, P.talents = level, { a, f, fr }
	W.fire("TRAIT_CONFIG_UPDATED", 77)
	W.fire("SPELLS_CHANGED")
end
local function changed() W.fire("ACTIONBAR_SLOT_CHANGED", 0) end
local function bound(prefix, mod)
	for i, k in ipairs(KEYS) do
		if GetBindingKey(prefix .. i) ~= mod .. "-" .. k or GetBindingAction(mod .. "-" .. k) ~= prefix .. i then return false end
	end
	return true
end
local function rowOf(first) for _, r in ipairs(G("ClassEverythingBarSwap").rows) do if r.first == first then return r end end end
local function press(b, button) b:GetScript("OnClick")(b, button or "LeftButton") end

---------------------------------------------------------------------------
add({ key = "barkeys", name = "Bar swap: Shift, Ctrl and Alt + 1-12", group = "Combat",
	desc = "Set my keys: Shift + 1-12 on Bar 2, Ctrl + 1-12 on Bar 3, Alt + 1-12 on Bar 4. The window names what those keys did before, Apply sets them together with the spells, one click gives another order, and Undo gives every key back.",
	player = { level = 51, talents = { 31, 11, 0 } },
	setup = function(e)
		four(e, true)
		for i, n in ipairs({ "Frostbolt", "Fire Blast", "Arcane Missiles", "Fireball", "Frost Nova", "Cone of Cold", "Counterspell", "Polymorph", "Blink", "Arcane Intellect" }) do put(i, n) end
		item(11, 6948)
		macro(12, "Intellect", "#showtooltip\n/cast [mod:alt,@player][] Arcane Intellect")
	end,
	script = function(e)
		local ns = ME()
		local BS = ns.BarSwap
		e.wait(6)
		local keys, bars = keyCopy(), buttons()
		SlashCmdList.CLASSEVERYTHING("bars keys")
		e.wait(0.5)
		local win = G("ClassEverythingBarSwap")
		local text = win.info:GetText()
		e.expect(win.keys and win.plan.keys and win.plan.keys.buttons == 36, "/mage bars keys: the window opens with 36 new keys")
		e.expect(not differ(keys, keyCopy()) and not differ(bars, buttons()) and GetModifiedClick("SELFCAST") == "ALT", "Nothing has changed before Apply")
		e.expect(text:find("Action Page 1%-6") and text:find("Pet Action Button 1%-10") and text:find("Master Volume Down, Master Volume Up"), "It names what Shift and Ctrl + 1-12 did until now")
		e.expect(text:find("self%-cast key") and text:find("Buffs still go on you"), "...and that Alt casts on yourself")
		e.expect(text:find("They count for all your characters"), "...and that the keys count for every character")
		e.expect(text:find("Try this macro afterwards:|r Intellect"), "...and the macro that checks for Alt itself")
		press(win.apply)
		e.expect(bound("MULTIACTIONBAR1BUTTON", "SHIFT") and bound("MULTIACTIONBAR2BUTTON", "CTRL") and bound("MULTIACTIONBAR3BUTTON", "ALT"), "Apply: Bar 2 = Shift + 1-12, Bar 3 = Ctrl + 1-12, Bar 4 = Alt + 1-12")
		e.expect(GetBindingKey("ACTIONBUTTON1") == "1" and GetBindingKey("ACTIONBUTTON12") == "=" and not GetBindingKey("ACTIONPAGE1") and not GetBindingKey("MASTERVOLUMEUP"), "The main bar keeps 1-12, the old commands have let go")
		e.expect(W.bindSaved and W.savedSet == 1 and GetModifiedClick("SELFCAST") == "NONE", "Saved, and Alt no longer casts on yourself")
		e.expect(e.chatHas("36 buttons with a new key"), "Chat says what it did")
		e.wait(1)
		e.expect(ns.Keybind("ArcanePower") == "S1" and ns.Keybind("PresenceOfMind") == "S2", ("The HUD shows them: Arcane Power %s, Presence of Mind %s"):format(tostring(ns.Keybind("ArcanePower")), tostring(ns.Keybind("PresenceOfMind"))))
		e.expect(#win.plan.changes == 0 and not win.plan.keys.any and win.info:GetText():find("already match"), "Nothing is left to do afterwards")

		-- Another order: one click on the name.
		local set = buttons()
		press(rowOf(61).hold)
		e.expect(ns.BarKeys:Mod(61) == "CTRL" and ns.BarKeys:Mod(49) == "SHIFT" and win.plan.keys.buttons == 24 and #win.plan.changes == 0, "A click on Bar 2's key swaps it with Bar 3")
		press(win.apply)
		e.expect(bound("MULTIACTIONBAR1BUTTON", "CTRL") and bound("MULTIACTIONBAR2BUTTON", "SHIFT") and bound("MULTIACTIONBAR3BUTTON", "ALT") and not differ(set, buttons()), "Applied: Ctrl on Bar 2, Shift on Bar 3, the spells stay")
		press(rowOf(25).hold, "RightButton")
		e.expect(not ns.BarKeys:Mod(25) and not win.plan.keys.any and rowOf(25).hold:GetText() == "as they are", "Right-click: a bar's keys stay as they are")
		press(rowOf(25).hold)
		e.expect(ns.BarKeys:Mod(25) == "ALT", "Clicked again it gets the one that is free")
		press(win.undo)
		local d = differ(keys, keyCopy()) or differ(bars, buttons())
		e.expect(not d and GetModifiedClick("SELFCAST") == "ALT" and W.bindSaved, "Undo: every key and button is back" .. (d and (" (" .. d .. ")") or ""))
		press(rowOf(61).hold)
		e.expect(ns.BarKeys:Mod(61) == "ALT" and ns.BarKeys:Mod(25) == "CTRL", "Shift, Ctrl, Alt in turn")
		press(rowOf(61).hold) press(rowOf(25).hold)
		e.expect(ns.BarKeys:Mod(61) == "SHIFT" and ns.BarKeys:Mod(49) == "CTRL" and ns.BarKeys:Mod(25) == "ALT", "...and round to the first order")

		-- A key the game refuses, and one you set yourself afterwards.
		W.refuseKeys = { ["ALT-3"] = true }
		BS:Apply(BS:Plan("best", true))
		e.expect(e.chatHas("the game refused 1 key%."), "A refused key is told")
		W.refuseKeys = nil
		SetBinding("SHIFT-1", "TOGGLEBAG")
		SaveBindings(1)
		ns.lastUndo = nil -- as after a /reload
		BS:Undo()
		keys.ACTIONPAGE1, keys.TOGGLEBAG = nil, "SHIFT-1"
		d = differ(keys, keyCopy())
		e.expect(not d and e.chatHas("the keys of 1 button you have changed since stay"), "Undo leaves a key alone that you have set since" .. (d and (" (" .. d .. ")") or ""))

		-- Never in combat.
		local plan = BS:Plan("best", true)
		P.combat, P.lockdown = true, true
		e.expect(BS:Apply(plan) == 0 and not differ(keys, keyCopy()), "In combat it does nothing")
		P.combat, P.lockdown = false, false
		-- Keys of this character only; two keys on a button of the main bar.
		W.bindSet = 2
		W.bindings.ACTIONBUTTON1 = { "NUMPAD1", "1", "MOUSEWHEELUP" }
		BS:Refresh()
		e.expect(not win.info:GetText():find("all your characters"), "Character keys: no word about the others")
		BS:Apply(BS:Plan("best", true))
		local a, b, c = GetBindingKey("MULTIACTIONBAR1BUTTON1")
		e.expect(W.savedSet == 2 and a == "SHIFT-1" and b == "SHIFT-NUMPAD1" and not c, ("Saved for this character; the number pad works too (%s, %s)"):format(tostring(a), tostring(b)))
		BS:Undo()
		W.cvars.autoSelfCast = "0"
		BS:Refresh()
		e.expect(win.info:GetText():find("self%-cast key") and not win.info:GetText():find("Buffs still go on you"), "Without the game's automatic self-cast it does not promise it")
		W.cvars.autoSelfCast = "1"
		-- Shift + 2 pressed by mistake before the keys were set.
		W.page = 2
		W.fire("ACTIONBAR_PAGE_CHANGED")
		e.expect(win.info:GetText():find("Your main bar shows page 2"), "The main bar on page 2: the window says how to get back")
		W.page = nil
		W.fire("ACTIONBAR_PAGE_CHANGED")
		e.expect(not win.info:GetText():find("Your main bar shows page"), "...and is quiet on page 1")
		win:Hide()
		SlashCmdList.CLASSEVERYTHING("bars")
		e.expect(not win.keys and not win.plan.keys, "/mage bars leaves the keys alone")
		tidy(e)
		e.expect(ns.Errors:Count() == 0, "No errors (" .. ns.Errors:Count() .. ")")
	end })

---------------------------------------------------------------------------
add({ key = "barorder", name = "Bar swap: which spell goes on which bar", group = "Combat",
	desc = "In every build: what you press in fight after fight on the main bar, the big cooldowns from the first key of Bar 2, then the rest you need in a fight. Bars 3 and 4 only hold optional spells and what is not a mage spell.",
	player = { level = 60, race = "Troll", raceName = "Troll", talents = { 35, 16, 0 } },
	setup = function(e) four(e) end,
	script = function(e)
		local ns = ME()
		local BS = ns.BarSwap
		e.wait(6)
		ns.db.barswap.offer = false
		local function where(key)
			for s, a in pairs(W.actions) do
				if key == ns.ALLGEMS then if a.macro and a.macro.name == "ME Gems" then return s end
				elseif a.kind == "spell" and a.id == ns.Spell(key) then return s end
			end
		end
		local FIRST = { ARCANE = { "Arcane Blast", "Arcane Power", "Presence of Mind" }, FIRE = { false, "Combustion", "Berserking" }, FROST = { "Frostbolt", "Cold Snap", "Berserking" } }
		for _, b in ipairs({ { 60, 35, 16, 0 }, { 51, 31, 11, 0 }, { 60, 10, 41, 0 }, { 60, 10, 0, 41 }, { 44, 0, 0, 35 } }) do
			respec(b[1], b[2], b[3], b[4])
			e.wait(1)
			W.actions = {}
			item(1, 6948) item(61, 13446) put(2, "Conjure Water") put(3, "Arcane Intellect")
			macro(62, "Ride", "/use Horse")
			changed()
			local p = BS:Plan("best")
			BS:Apply(p)
			local spec, wrong = ns.spec, nil
			e.say(("%s %d: %s | %s | %s | %s"):format(spec, b[1], row(1), row(61), row(49), row(25)))
			local fight, rest = BS.Wanted(spec, {}, {})
			local n = { 0, 0, 0 }
			for _, x in ipairs(fight) do
				local s = where(x.key)
				local main, second = s and s <= 12, s and s >= 61 and s <= 72
				n[x.tier] = n[x.tier] + 1
				if not (main or second) or (x.tier == 1 and s ~= n[1]) or (x.tier == 2 and s ~= 60 + n[2]) then wrong = x.key .. " on " .. tostring(s) end
			end
			for _, x in ipairs(rest) do
				local s = where(x.key)
				if x.kind ~= "old" and not (s and s >= 25 and s <= 60) then wrong = x.key .. " on " .. tostring(s) end
			end
			e.expect(not wrong, ("%s, level %d: %d spells for every fight on the main bar, %d big cooldowns from the first key of Bar 2, the optional ones on Bars 3 and 4%s"):format(spec, b[1], n[1], n[2], wrong and (" (" .. wrong .. ")") or ""))
			local f = FIRST[spec]
			e.expect((not f[1] or nameAt(1) == f[1]) and (b[1] < 60 or nameAt(61) == f[2] and nameAt(62) == f[3]), ("%s: %s on 1, %s and %s first on Bar 2"):format(spec, nameAt(1), nameAt(61), nameAt(62)))
			e.expect(nameAt(25) == "Hearthstone" and nameAt(26) == "Major Healing Potion" and nameAt(27) == "Ride", "What is not a spell is on Bar 4: " .. nameAt(25) .. ", " .. nameAt(26) .. ", " .. nameAt(27))
			e.expect(p.lane == 1 and p.boss == 61 and p.fight[61] and not p.fight[49] and not p.fight[25], "The window says so too")
			BS:Undo()
		end
		-- An Orc has another one.
		P.race = "Orc"
		respec(60, 35, 16, 0)
		e.wait(1)
		BS:Apply(BS:Plan("best"))
		e.expect(where("BloodFury") and where("BloodFury") > 60 and not where("Berserking"), "An Orc's Blood Fury sits with the big cooldowns")
		-- Only two bars: the optional spells take the keys that are left.
		BS:Undo()
		W.actions = {}
		changed()
		G("MultiBarBottomRight"):Hide()
		G("MultiBarRight"):Hide()
		BS:Apply(BS:Plan("best"))
		e.expect(where("ArcanePower") == 61 and where("PresenceOfMind") == 62 and where("IceArmor") and #BS:Plan("best").missing > 0, "With two bars the optional spells get what is left: " .. row(61))
		-- Small bars: what you need goes on to a third one.
		BS:Undo()
		G("MultiBarBottomRight"):Show()
		G("MultiBarBottomLeft").numButtonsShowable = 6
		BS:Apply(BS:Plan("best"))
		e.expect(where("ArcanePower") == 61 and where("Blizzard") and where("Blizzard") >= 49 and where("Blizzard") <= 60, "Six buttons on Bar 2: the rest you need goes on Bar 3: " .. row(49))
		P.race = "Scourge"
		ns.db.barswap.offer = true
		tidy(e)
		e.expect(ns.Errors:Count() == 0, "No errors (" .. ns.Errors:Count() .. ")")
	end })

---------------------------------------------------------------------------
add({ key = "barthings", name = "Bar swap: your macros, items and professions", group = "Combat",
	desc = "What is not a mage spell moves to Bar 4 as it is. A focus macro takes the place of its spell, a pinned button stays, saved bars bring your own buttons back too, and when the game refuses to move one nothing is lost.",
	player = { level = 60, talents = { 35, 16, 0 } },
	setup = function(e)
		four(e)
		W.spells[2383] = W.spells[2383] or { id = 2383, name = "Find Herbs", icon = 133939, kind = "skill" }
		P.known = { [2383] = true }
		for i, n in ipairs({ "Arcane Missiles", "Fire Blast", "Arcane Blast" }) do put(i, n) end
		item(4, 6948)
		macro(5, "Sheep focus", "#showtooltip\n/cast [@focus] Polymorph")
		macro(6, "Kick focus", "#showtooltip\n/cast [@focus] Counterspell")
		put(7, "Counterspell")
		W.actions[8] = { kind = "spell", id = 2383 }
		W.actions[9] = { kind = "spell", id = 116 } -- a rank 1 Frostbolt
		put(10, "Frostbolt")
		item(12, 5350)
		macro(61, "Ride", "/use Horse")
		item(64, 13446)
		item(30, 14529)
	end,
	script = function(e)
		local ns = ME()
		local BS = ns.BarSwap
		e.wait(6)
		BS.Record().pins[64] = true
		local was, had = buttons(), things()
		SlashCmdList.CLASSEVERYTHING("bars")
		e.wait(0.5)
		local win = G("ClassEverythingBarSwap")
		e.expect(win.info:GetText():find("Moves, as they are:|r") and win.info:GetText():find("Hearthstone"), "The window says what moves")
		press(win.apply)
		e.say(row(1)) e.say(row(61)) e.say(row(49)) e.say(row(25))
		local lost = differ(had, things())
		e.expect(not lost and W.cursor == nil, "Every macro and item is still there, once" .. (lost and (" (" .. lost .. ")") or ""))
		e.expect(nameAt(8) == "Sheep focus" and not row(1):find("Polymorph"), "The focus macro sits where Polymorph would: " .. row(1))
		e.expect(row(61):find("Kick focus") and nameAt(7) == "Counterspell", "A second Counterspell stays with the spells of a fight, by its spell: " .. row(61))
		local _, bolts = row(61):gsub("Frostbolt", "")
		e.expect(bolts == 2, "The rank 1 Frostbolt you keep on purpose is there too, beside the full one")
		e.expect(nameAt(64) == "Major Healing Potion" and nameAt(30) == "Runecloth Bandage", "The pinned potion and the bandages on Bar 4 stay where they are")
		local four4 = row(25)
		e.expect(four4:find("Hearthstone") and four4:find("Ride") and four4:find("Find Herbs") and four4:find("Conjured Water"), "The rest is on Bar 4: " .. four4)
		e.expect(#BS:Plan("best").changes == 0 and #BS:Plan("saved").changes == 0 and #BS:Plan("swap").changes == 0, "Every layout agrees afterwards")
		e.wait(1.5)
		e.expect(not e.chatHas("did not take"), "The look a second later is happy")
		ns.lastUndo = nil -- as after a /reload
		BS:Undo()
		local d = differ(was, buttons())
		e.expect(not d, "Undo: every button is back where it was" .. (d and (" (" .. d .. ")") or ""))

		-- The game keeps one of them on the cursor.
		local place, refuse = PlaceAction, true
		rawset(_G, "PlaceAction", function(slot) if refuse and slot == 25 then return end return place(slot) end)
		BS:Apply(BS:Plan("best"))
		lost = differ(had, things())
		e.expect(e.chatHas("would not move one of your own buttons") and not lost and W.cursor == nil, "A button the game will not move: it stops, and nothing is lost" .. (lost and (" (" .. lost .. ")") or ""))
		refuse = false
		BS:Undo()
		d = differ(was, buttons())
		e.expect(not d, "Undo from there: all as before" .. (d and (" (" .. d .. ")") or ""))
		rawset(_G, "PlaceAction", place)

		-- An Apply from last week is not what Undo goes back to today.
		BS:Apply(BS:Plan("best"))
		BS.Record().undo.at = time() - 7 * 86400
		W.actions[36] = W.actions[25]
		W.actions[25] = nil
		put(2, "Slow Fall")
		changed()
		local today = buttons()
		BS:Apply(BS:Plan("best"))
		BS:Undo()
		d = differ(today, buttons())
		e.expect(not d, "Undo goes back to just before this Apply, not to last week's bars" .. (d and (" (" .. d .. ")") or ""))
		W.actions = {}
		for s, v in pairs(was) do
			local kind, id = v:match("^(%a+):(.*)$")
			if kind == "macro" then macro(s, id) else W.actions[s] = { kind = kind, id = tonumber(id) } end
		end
		changed()

		-- Keep my spots: none of yours moves.
		local p = BS:Plan("swap")
		e.expect(#p.moved == 0 and #p.dropped == 0, "Keep my spots moves none of them")

		-- Saved bars: they come back with the build.
		BS:Apply(BS:Plan("best"))
		item(60, 2288) -- fresh water at the end of Bar 3
		changed()
		e.wait(4)
		win:Hide()
		local arcane = buttons()
		respec(60, 10, 41, 0)
		e.wait(9)
		BS:Apply(BS:Plan("best"))
		e.wait(4)
		win:Hide()
		-- In Fire you put the hearthstone somewhere else.
		local home
		for s, a in pairs(W.actions) do if a.kind == "item" and a.id == 6948 then home = s end end
		W.actions[36], W.actions[home] = W.actions[home], W.actions[36]
		changed()
		e.wait(4)
		respec(60, 35, 16, 0)
		e.wait(9)
		e.expect(BS:IsShown() and win.mode == "saved", "Back to Arcane: the saved bars are offered")
		press(win.apply)
		d = differ(arcane, buttons())
		e.expect(not d, "The Arcane bars are back, your own buttons too" .. (d and (" (" .. d .. ")") or ""))
		win:Hide()

		-- Bars full of your own things: nothing of yours makes room.
		W.actions = {}
		local n = 0
		for _, b in ipairs({ 1, 61, 49, 25 }) do for i = 0, 11 do n = n + 1 if n <= 47 then item(b + i, n % 2 == 0 and 5350 or 2288) end end end
		put(36, "Slow Fall")
		changed()
		had = things()
		p = BS:Plan("best")
		BS:Apply(p)
		lost = differ(had, things())
		e.expect(not lost and nameAt(1) == "Arcane Blast" and #p.missing > 5, "47 items on 48 buttons: one spell, no item lost" .. (lost and (" (" .. lost .. ")") or ""))
		BS.Record().pins[64] = nil
		P.known = nil
		tidy(e)
		e.expect(ns.Errors:Count() == 0, "No errors (" .. ns.Errors:Count() .. ")")
	end })

---------------------------------------------------------------------------
add({ key = "baroff", name = "Bar swap: a bar that is switched off", group = "Combat",
	desc = "Bar 4 is off in the game's options: the window says so and opens that page with one click. Once the bar is on and the options are closed, the window is back with it.",
	player = { level = 51, talents = { 31, 11, 0 } },
	setup = function(e)
		four(e, true)
		G("MultiBarRight"):Hide()
		SC.defaultBar()
	end,
	script = function(e)
		local ns = ME()
		local BS = ns.BarSwap
		e.wait(6)
		SlashCmdList.CLASSEVERYTHING("bars keys")
		e.wait(0.5)
		local win = G("ClassEverythingBarSwap")
		local r = rowOf(25)
		e.expect(r:IsShown() and r.on:IsShown() and r.off:IsShown() and not r.cells[1]:IsShown(), "Bar 4 is off: a row says so")
		e.expect(win.plan.keys.buttons == 24 and not win.plan.keys.self and not win.info:GetText():find("Alt %+ 1%-12"), "It sets no keys for it, and Alt stays the self-cast key")
		press(win.setKeys)
		e.expect(not r:IsShown() or #win.plan.missing + #win.plan.dropped > 0, "Without the keys it only shows when something has no room")
		press(win.setKeys)
		local opened
		local open = Settings.OpenToCategory
		Settings.OpenToCategory = function(id) opened = id return open(id) end
		P.combat, P.lockdown = true, true
		press(r.on)
		e.expect(not opened and BS:IsShown() and e.chatHas("open after the fight"), "In combat it waits")
		P.combat, P.lockdown = false, false
		press(r.on)
		e.expect(opened == "ActionBars" and SettingsPanel:IsShown() and not BS:IsShown(), "One click opens the game's Action Bars page")
		e.wait(3)
		e.expect(not BS:IsShown(), "The window waits while the options are open")
		G("MultiBarRight"):Show()
		SettingsPanel:Hide()
		e.wait(1.5)
		e.expect(BS:IsShown() and win.keys and r.cells[1]:IsShown() and not r.on:IsShown() and win.plan.keys.buttons == 36, "Closed: it is back, with Bar 4 and its keys")
		-- Switched on while the window is open: it follows by itself.
		G("MultiBarRight"):Hide()
		e.wait(1)
		e.expect(r.on:IsShown() and win.plan.keys.buttons == 24, "Bar 4 off again: the window follows")
		Settings.OpenToCategory = nil
		press(r.on)
		e.expect(BS:IsShown() and e.chatHas("tick the bar there"), "Without that page it says where to look")
		Settings.OpenToCategory = open
		win:Hide()
		tidy(e)
		e.expect(ns.Errors:Count() == 0, "No errors (" .. ns.Errors:Count() .. ")")
	end })

---------------------------------------------------------------------------
add({ key = "barrandom", name = "Bar swap: hundreds of random bars", group = "Combat",
	desc = "Random spells, ranks, macros, items, pins, keys and bars in every build and all three layouts: Apply never loses or doubles anything, has nothing left to do afterwards, and Undo gives every button and key back.",
	player = { level = 60, talents = { 35, 16, 0 } },
	setup = function(e)
		four(e)
		for _, n in ipairs({ "MultiBarLeft", "MultiBar5", "MultiBar6", "MultiBar7" }) do
			local f = CreateFrame("Frame", n, UIParent)
			f:SetSize(10, 10)
			f:SetPoint("BOTTOMRIGHT", 0, 0)
			e.SC.out.frames[n] = f
		end
		W.spells[2383] = W.spells[2383] or { id = 2383, name = "Find Herbs", icon = 133939, kind = "skill" }
		P.known = { [2383] = true }
	end,
	script = function(e)
		local ns = ME()
		local BS = ns.BarSwap
		e.wait(6)
		ns.db.barswap.offer = false
		local seed = 20261226
		local function rnd(n) seed = (seed * 48271) % 2147483647 return seed % n + 1 end
		local FRAME = { [61] = "MultiBarBottomLeft", [49] = "MultiBarBottomRight", [25] = "MultiBarRight", [37] = "MultiBarLeft", [145] = "MultiBar5", [157] = "MultiBar6", [169] = "MultiBar7" }
		local ITEMS = { 6948, 5350, 2288, 14529, 13446, 3928, 1113 }
		local CASTS = { "Polymorph", "Counterspell", "Blink", "Arcane Intellect", "Frostbolt", "Arcane Power", "Evocation" }
		local mage = {}
		for id, s in pairs(W.spells) do if ns.KeyForSpell(id) and s.kind ~= "proc" then mage[#mage + 1] = id end end
		table.sort(mage)
		local SPARE = { "Q", "E", "R", "SHIFT-Q", "CTRL-R", "ALT-3", "SHIFT-5", "CTRL-=", "F1", "NUMPAD4", "MOUSEWHEELUP", "BUTTON4" }

		-- One set of random bars.
		local shown, free = {}, {}
		local function scramble()
			W.macros.mine, W.macros.shared, W.actions = {}, {}, {}
			wipe(shown) wipe(free)
			for _, b in ipairs(BARS) do
				local f, n = FRAME[b[1]] and G(FRAME[b[1]]), 12
				local on = b[1] == 1 or rnd(10) <= (b[1] == 61 and 9 or b[1] == 49 and 8 or b[1] == 25 and 6 or 2)
				if f then
					f:SetShown(on)
					if rnd(6) == 1 then n = 5 + rnd(7) end
					f.numButtonsShowable = n
				end
				if on then for i = 0, n - 1 do shown[b[1] + i] = true end end
			end
			local all = {}
			for _, b in ipairs(BARS) do for i = 0, 11 do all[#all + 1] = b[1] + i end end
			local density = rnd(11) - 1
			for _, slot in ipairs(all) do
				if rnd(10) <= density then
					local r = rnd(12)
					if r <= 6 then W.actions[slot] = { kind = "spell", id = mage[rnd(#mage)] }
					elseif r <= 9 then item(slot, ITEMS[rnd(#ITEMS)])
					elseif r == 10 then local c = CASTS[rnd(#CASTS)] macro(slot, "Focus " .. c, "#showtooltip\n/cast [@focus] " .. c)
					elseif r == 11 then macro(slot, "Macro " .. rnd(4), "/use Horse")
					else W.actions[slot] = { kind = "spell", id = 2383 } end
				end
			end
			local r = BS.Record()
			wipe(r.pins) wipe(r.skip) wipe(r.low)
			for slot in pairs(shown) do free[slot] = true end
			if rnd(3) == 1 then for _ = 1, rnd(6) do local s = all[rnd(#all)] r.pins[s] = true free[s] = nil end end
			if rnd(4) == 1 then r.skip[({ "Shoot", "ArcanePower", "FireWard", ns.ALLGEMS })[rnd(4)]] = true end
			for k in pairs(W.bindings) do W.bindings[k] = nil end
			for i, k in ipairs(KEYS) do
				if rnd(12) > 1 then W.bindings["ACTIONBUTTON" .. i] = k end
				if rnd(3) > 1 then W.bindings["MULTIACTIONBAR1BUTTON" .. i] = "CTRL-" .. k end
				if rnd(3) > 1 then W.bindings["MULTIACTIONBAR2BUTTON" .. i] = "SHIFT-" .. k end
			end
			for _, k in ipairs(SPARE) do
				if rnd(3) == 1 then SetBinding(k, ({ "ACTIONBUTTON", "MULTIACTIONBAR1BUTTON", "MULTIACTIONBAR3BUTTON", "ACTIONPAGE" })[rnd(4)] .. rnd(12)) end
			end
			SIM_MODCLICK.SELFCAST = rnd(4) == 1 and "NONE" or "ALT"
			for _, first in ipairs({ 61, 49, 25, 37 }) do if rnd(5) == 1 then ns.BarKeys:Turn(first) elseif rnd(12) == 1 then ns.BarKeys:SetMod(first, nil) end end
			changed()
		end

		local rounds, applied, bad = 0, {}, {}
		local function wrong(what, detail) if #bad < 6 then bad[#bad + 1] = ("round %d: %s (%s)"):format(rounds, what, tostring(detail)) end end
		local function round()
			rounds = rounds + 1
			scramble()
			local saved = BS.Record().layouts[ns.spec] ~= nil
			local mode = ({ "best", "best", "swap", "saved" })[rnd(4)]
			if mode == "saved" and not saved then mode = "best" end
			local keys = rnd(2) == 1
			local was, had, keysWere, self = buttons(), things(), keyCopy(), SIM_MODCLICK.SELFCAST
			local layout = BS.Record().layouts[ns.spec]
			local p = BS:Plan(mode, keys)
			local d = differ(was, buttons()) or differ(keysWere, keyCopy())
			if d then wrong("the preview changed something", d) end
			BS:Apply(p)
			if BS:CanUndo() then applied[mode] = (applied[mode] or 0) + 1 end
			local now = buttons()
			d = differ(had, things())
			if d then wrong(mode .. " lost or doubled one of yours", d) end
			for s = 1, 180 do if not free[s] and was[s] ~= now[s] then wrong(mode .. " touched a pinned or hidden button", s) end end
			local again = BS:Plan(mode, keys)
			if #again.changes > 0 then local c = again.changes[1] wrong(mode .. " is not done after Apply", ("slot %d %s -> %s"):format(c.slot, nameAt(c.slot), c.from and "yours from " .. c.from.slot or tostring(c.to))) end
			if keys and again.keys.any then wrong("keys are not done after Apply", next(again.keys.lists)) end
			local seen, room = {}, 0
			for s in pairs(free) do
				local a = W.actions[s]
				if not a then room = room + 1
				elseif a.kind == "spell" and ns.KeyForSpell(a.id) then
					if not W.knows(a.id) then wrong(mode .. " left an unknown spell", nameAt(s)) end
					-- (A low rank beside the full one is yours, however many.)
					if mode == "best" and seen[a.id] and a.id == ns.Spell(ns.KeyForSpell(a.id)) then wrong("a spell twice", nameAt(s)) end
					seen[a.id] = true
				end
			end
			-- (The saved bars are what they were: other spells lose their button.)
			if room > 0 and #p.missing + (mode == "saved" and 0 or #p.dropped) > 0 then wrong(mode .. " leaves a spell out with room left", p.missing[1] or p.dropped[1]) end
			if mode == "swap" then
				for _, s in ipairs(p.slots) do
					if s.thing and (s.from or s.to) then wrong("Keep my spots moved one of yours", s.slot) end
				end
			end
			if W.cursor then wrong("something is left on the cursor", W.cursor.kind) W.cursor = nil end
			if BS:CanUndo() then
				BS:Undo()
				now = buttons()
				for s = 1, 180 do
					local a = was[s]
					local id = a and tonumber(a:match("^spell:(%d+)"))
					if a ~= now[s] and not (id and not W.knows(id) and now[s] == nil) then wrong("Undo after " .. mode, ("slot %d: %s -> %s"):format(s, tostring(a), tostring(now[s]))) end
				end
				d = differ(keysWere, keyCopy())
				if d then wrong("Undo of the keys", d) end
				if SIM_MODCLICK.SELFCAST ~= self then wrong("Undo of the self-cast key", SIM_MODCLICK.SELFCAST) end
				if BS.Record().layouts[ns.spec] ~= layout then wrong("Undo keeps the saved bars", mode) end
				if #W.macros.mine > 0 and W.macros.mine[1].name == "ME Gems" then wrong("Undo left the gem macro", "") end
			end
			-- Every fourth set of bars is kept as the build's saved ones.
			if rounds % 4 == 0 then BS:Apply(BS:Plan("best")) BS.Record().undo = nil end
		end
		for _, b in ipairs({ { 60, 35, 16, 0 }, { 60, 10, 41, 0 }, { 60, 10, 0, 41 }, { 51, 31, 11, 0 }, { 38, 0, 29, 0 }, { 22, 0, 0, 13 }, { 12, 3, 0, 0 } }) do
			respec(b[1], b[2], b[3], b[4])
			e.wait(1)
			for n = 1, 40 do
				round()
				if n % 8 == 0 then e.wait(0.1) end -- (lets the page draw)
			end
		end
		for _, text in ipairs(bad) do e.expect(false, text) end
		e.expect(#bad == 0 and rounds == 280, ("%d random sets of bars: nothing lost, nothing doubled, Undo exact (best %d, spots %d, saved %d)"):format(rounds, applied.best or 0, applied.swap or 0, applied.saved or 0))
		ns.db.barswap.offer = true
		local r = BS.Record()
		wipe(r.pins) wipe(r.skip)
		r.mods = nil
		P.known = nil
		tidy(e)
		e.expect(ns.Errors:Count() == 0, "No errors (" .. ns.Errors:Count() .. ")")
	end })
