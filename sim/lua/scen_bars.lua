-- Mage Everything simulator: Bar swap (the action bars laid out for a build).
local SC = SIMSCENARIOS; local W, UI = SIMWORLD, SIMUI; local P = W.player; local add = SC.add

local function ME() return SIMAPI.ns end
local KEYS = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "=" }

-- Three bars as on a twelve-button mouse: 1-12, Ctrl + 1-12, Shift + 1-12.
local function bars(e)
	local old = {}
	for k, v in pairs(W.bindings) do old[k] = v end
	e.SC.out = { old = old, frames = {} }
	for i = 1, 12 do
		W.bindings["MULTIACTIONBAR1BUTTON" .. i] = "CTRL-" .. KEYS[i]
		W.bindings["MULTIACTIONBAR2BUTTON" .. i] = "SHIFT-" .. KEYS[i]
	end
	for _, n in ipairs({ "MultiBarBottomLeft", "MultiBarBottomRight" }) do
		local f = CreateFrame("Frame", n, UIParent)
		f:SetSize(10, 10)
		f:SetPoint("BOTTOMLEFT", 0, 0)
		e.SC.out.frames[n] = f
	end
end
local function tidy(e)
	for k in pairs(W.bindings) do W.bindings[k] = nil end
	for k, v in pairs(e.SC.out.old) do W.bindings[k] = v end
	for n in pairs(e.SC.out.frames) do rawset(_G, n, nil) end
end
local function put(slot, name) W.actions[slot] = { kind = "spell", id = W.highest(name) } end
local function at(slot)
	local a = W.actions[slot]
	if not a then return "-" end
	return a.kind == "spell" and W.spells[a.id].name or a.kind
end
local function row(first) local t = {} for i = 0, 11 do t[#t + 1] = at(first + i) end return table.concat(t, ", ") end
local function copy() local t = {} for s, a in pairs(W.actions) do t[s] = a.kind .. a.id end return t end
local function same(a, b)
	for k, v in pairs(a) do if b[k] ~= v then return false end end
	for k, v in pairs(b) do if a[k] ~= v then return false end end
	return true
end
local function respec(a, f, fr)
	P.talents = { a, f, fr }
	W.fire("TRAIT_CONFIG_UPDATED", 77)
	W.fire("SPELLS_CHANGED")
end

add({ key = "barswap", name = "Bar swap: a respec from Frost to Arcane", group = "Combat",
	desc = "After a respec the Bar swap window shows the action bars laid out for the new build: 1-12, then Ctrl, then Shift. Apply sets them, Undo puts them back, and coming back to Frost offers the old bars.",
	player = { level = 60, talents = { 10, 0, 41 } },
	setup = function(e)
		bars(e)
		local frost = { "Frostbolt", "Ice Lance", "Fire Blast", "Ice Barrier", "Frost Nova", "Cone of Cold", "Counterspell", "Polymorph", "Blink", "Blizzard", "Arcane Explosion", "Ice Block" }
		W.actions = {}
		for i, n in ipairs(frost) do put(i, n) end
		put(61, "Cold Snap") put(62, "Evocation") put(63, "Arcane Intellect")
		W.actions[64] = { kind = "item", id = 5350 }
		W.actions[72] = { kind = "macro", id = 3 }
		-- A bar that is switched off: never touched.
		put(25, "Fireball")
	end,
	script = function(e)
		local BS = ME().BarSwap
		e.wait(6)
		e.expect(not BS:IsShown() and BS.Record().spec == "FROST", "Login: no window, and the build is noted")
		e.expect(BS.Record().layouts.FROST ~= nil, "Complete Frost bars are remembered")
		local frostBars = copy()
		-- The order the keys are filled in.
		local E = BS.Ease
		e.expect(E("1") < E("=") and E("=") < E("CTRL-1") and E("CTRL--") < E("CTRL-=") and E("CTRL-=") < E("SHIFT-1") and E("SHIFT-=") < E("Q") and E("NUMPAD3") < E("4"), "Keys: 1-12, Ctrl + 1-12, Shift + 1-12, then the rest")

		respec(35, 16, 0)
		e.wait(6)
		e.expect(BS:IsShown() and ME().spec == "ARCANE", "Respec to Arcane: the window opens")
		e.expect(same(frostBars, copy()), "...and nothing on the bars has changed yet")
		local p = BS:Plan("best")
		e.expect(#p.lost == 4, "Lost spells found: " .. #p.lost)
		e.shot = nil
		local before = copy()
		e.expect(BS:Apply(p) > 0, "Applied")
		e.say(row(1)) e.say(row(61)) e.say(row(49))
		e.expect(at(1) == "Arcane Blast" and at(2) == "Arcane Missiles" and at(3) == "Fire Blast" and at(4) == "Arcane Wrath", "1-4: " .. row(1))
		e.expect(at(5) == "Frost Nova" and at(7) == "Counterspell" and at(8) == "Polymorph" and at(9) == "Blink", "5-9 keep the job they had in Frost")
		e.expect(at(10) == "Presence of Mind" and at(11) == "Arcane Power" and at(12) == "Pyroblast", "10-12: Presence of Mind, Arcane Power, Pyroblast")
		e.expect(at(61) == "Arcane Explosion", "Then Ctrl + 1: " .. at(61))
		e.expect(W.actions[64].kind == "item" and W.actions[72].kind == "macro" and at(25) == "Fireball", "The item, the macro and the hidden bar are untouched")
		local bad, count = nil, {}
		for s, a in pairs(W.actions) do if a.kind == "spell" and s ~= 25 then
			if not W.knows(a.id) then bad = at(s) end
			count[a.id] = (count[a.id] or 0) + 1
			if count[a.id] > 1 then bad = "twice " .. at(s) end
		end end
		e.expect(not bad, "No unknown spell and none twice" .. (bad and (": " .. bad) or ""))
		e.expect(W.cursor == nil, "Nothing left on the cursor")
		e.wait(1)
		e.expect(ME().Keybind("ArcaneBlast") == "1", "The HUD shows the new keys")
		e.expect(#BS:Plan("best").changes == 0, "Applying again changes nothing")
		e.wait(1.5)
		e.expect(not e.chatHas("did not take"), "The check afterwards is happy")

		-- Undo: exactly the old bars, except spells no longer known.
		P.combat, P.lockdown = true, true
		local applied = copy()
		ME().Tools:Undo()
		e.expect(same(applied, copy()) and not e.chatHas("Undone: the bar swap") and e.chatHas("Undo works after the fight"), "Undo in combat waits, and says so")
		P.combat, P.lockdown = false, false
		ME().Tools:Undo()
		e.expect(ME().lastUndo == nil and BS.undo == nil, "Undo runs once")
		local ok = true
		for s, v in pairs(before) do
			local a = W.actions[s]
			local known = not v:find("^spell") or W.knows(tonumber(v:match("%d+")))
			if known and (not a or a.kind .. a.id ~= v) then ok = false end
		end
		for s in pairs(W.actions) do if not before[s] then ok = false end end
		e.expect(ok, "Undo puts the old buttons back")
		e.expect(BS.Record().layouts.ARCANE == nil, "...and the layout is not remembered")

		-- Keep my keys: known spells do not move.
		put(4, "Remove Lesser Curse")
		local swap = BS:Plan("swap")
		local moved
		for _, s in ipairs(swap.changes) do if s.spell and not s.lost and s.kind == "spell" then moved = s.name end end
		e.expect(not moved, "Keep my keys: nothing you still use moves" .. (moved and (": " .. moved) or ""))
		local has = {}
		for _, s in ipairs(swap.slots) do if s.to then has[s.to] = s.slot end end
		e.expect(has.ArcaneBlast and has.ArcaneBlast <= 12 and has.ArcanePower and has.PresenceOfMind, "...and the missing Arcane spells fill the gaps")

		-- A pinned button stays as it is.
		BS.Record().pins[5] = true
		put(5, "Slow Fall")
		W.fire("ACTIONBAR_SLOT_CHANGED", 5)
		local pin = BS:Plan("best")
		local five, twice
		for _, s in ipairs(pin.slots) do if s.slot == 5 then five = s elseif s.to == "SlowFall" then twice = true end end
		e.expect(five.locked and not five.to and not twice, "A pinned button stays, and its spell is not placed again")
		BS.Record().pins[5] = nil

		-- Not in combat.
		local pre = copy()
		P.combat, P.lockdown = true, true
		e.expect(BS:Apply(pin) == 0 and same(pre, copy()), "In combat it does nothing")
		P.combat, P.lockdown = false, false
		BS:Apply(BS:Plan("best"))
		e.expect(at(5) == "Frost Nova", "Unpinned: Frost Nova is back on 5")
		e.wait(4)

		-- Back to Frost: the old bars are offered and come back.
		respec(10, 0, 41)
		e.wait(6)
		e.expect(BS:IsShown() and BS:DefaultMode() == "saved", "Back to Frost: your saved bars are offered")
		BS:Apply(BS:Plan("saved"))
		local back = true
		for i = 1, 12 do local a = W.actions[i] if not a or a.kind .. a.id ~= frostBars[i] then back = false end end
		e.expect(back and at(61) == "Cold Snap" and at(62) == "Evocation", "The Frost bars are back as they were: " .. row(1))
		e.wait(4)
		tidy(e)
		e.expect(ME().Errors:Count() == 0, "No errors (" .. ME().Errors:Count() .. ")")
	end })

add({ key = "uibarswap", name = "Bar swap window", group = "Windows",
	desc = "The Bar swap window for an Arcane build with Fire as the second tree: three bars, what is added and what is gone.",
	player = { level = 60, talents = { 35, 16, 0 } },
	setup = function(e)
		bars(e)
		SC.defaultBar()
		W.actions[11] = { kind = "spell", id = 11426 }
		W.actions[61] = { kind = "item", id = 5350 }
	end,
	script = function(e)
		local BS = ME().BarSwap
		e.wait(6)
		e.expect(not BS:IsShown() and e.chatHas("not set up for Arcane yet"), "The first time: one line in chat, no window")
		SlashCmdList.MAGEEVERYTHING("bars")
		e.wait(1)
		e.expect(BS:IsShown(), "/mage bars opens it")
		e.expect(e.frame("MageEverythingBarSwap"):GetHeight() > 200, "The window fits its rows")
		SlashCmdList.MAGEEVERYTHING("bars list")
		e.expect(e.chatHas("Ice Barrier %(not known%)"), "/mage bars list says what it reads")
		-- A macro named by its spell counts as that spell's button.
		local real = GetActionInfo
		W.actions[66] = { kind = "macro", id = 7 }
		rawset(_G, "GetActionInfo", function(s) if s == 66 then return "macro", W.highest("Blink"), "spell" end return real(s) end)
		local twice
		for _, s in ipairs(BS:Plan("best").slots) do if s.to == "Blink" then twice = true end end
		e.expect(not twice, "A Blink macro counts as Blink: not placed again")
		rawset(_G, "GetActionInfo", real)
		W.actions[66] = nil
		-- Only the main bar: says what has no room.
		for _, f in pairs(e.SC.out.frames) do f:Hide() end
		BS:Refresh()
		e.expect(#BS:Plan("best").missing > 0, "One bar: tells what has no room")
		for _, f in pairs(e.SC.out.frames) do f:Show() end
		BS:Refresh()
		e.wait(3)
		tidy(e)
		e.expect(ME().Errors:Count() == 0, "No errors (" .. ME().Errors:Count() .. ")")
	end })
