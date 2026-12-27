-- Class Everything simulator: Bar swap (the action bars laid out for a build).
local SC = SIMSCENARIOS; local W, UI = SIMWORLD, SIMUI; local P = W.player; local add = SC.add

local function ME() return SIMAPI.ns end
local function G(n) return rawget(_G, n) end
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
SC.bars, SC.tidyBars = bars, tidy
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
	desc = "After a respec the Bar swap window shows the action bars laid out for the new build: every fight on the main bar, big cooldowns on Bar 2, the rest after that. Apply sets them, Undo puts them back, and coming back to Frost offers the old bars.",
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
		-- Which key of a bar is the easiest.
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
		e.expect(at(10) == "Fireball" and W.actions[10].id == 133 and at(11) == "Pyroblast" and at(12) == "Arcane Explosion", "10-12: the rank 1 Fireball, Pyroblast for Heating Up, Arcane Explosion")
		e.expect(at(61) == "Arcane Power" and at(62) == "Presence of Mind", "Bar 2 starts with the big cooldowns: " .. at(61) .. ", " .. at(62))
		e.expect(#ME().LowRank:Scan() == 0, "The rank check leaves the rank 1 Fireball alone")
		local kinds = {}
		for s, a in pairs(W.actions) do if a.kind ~= "spell" and a.macro == nil then kinds[#kinds + 1] = a.kind .. a.id .. (s >= 49 and s <= 60 and "" or " on " .. s) end end
		table.sort(kinds)
		e.expect(table.concat(kinds, ", ") == "item5350, macro3" and at(25) == "Fireball", "The item and the macro are on Bar 3 now, as they were; the hidden bar is untouched (" .. table.concat(kinds, ", ") .. ")")
		local bad, count = nil, {}
		for s, a in pairs(W.actions) do if a.kind == "spell" and s ~= 25 then
			if not W.knows(a.id) then bad = at(s) end
			count[a.id] = (count[a.id] or 0) + 1
			if count[a.id] > 1 then bad = "twice " .. at(s) end
		end end
		e.expect(not bad, "No unknown spell and none twice" .. (bad and (": " .. bad) or ""))
		e.expect(W.cursor == nil, "Nothing left on the cursor")
		e.wait(1)
		e.expect(ME().Keybind("ArcaneBlast") == "1" and ME().Keybind("FireballR1") == "0", "The HUD shows the new keys")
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
		e.expect(ME().lastUndo == nil and not BS:CanUndo(), "Undo runs once")
		local ok = true
		for s, v in pairs(before) do
			local a = W.actions[s]
			local known = not v:find("^spell") or W.knows(tonumber(v:match("%d+")))
			if known and (not a or a.kind .. a.id ~= v) then ok = false end
		end
		for s in pairs(W.actions) do if not before[s] then ok = false end end
		e.expect(ok, "Undo puts the old buttons back")
		e.expect(BS.Record().layouts.ARCANE == nil, "...and the layout is not remembered")

		-- Keep my spots: known spells do not move.
		put(4, "Remove Lesser Curse")
		local swap = BS:Plan("swap")
		local moved
		for _, s in ipairs(swap.changes) do if s.spell and not s.lost and s.kind == "spell" then moved = s.name end end
		e.expect(not moved, "Keep my spots: nothing you still use moves" .. (moved and (": " .. moved) or ""))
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
		e.expect(BS:IsShown() and G("ClassEverythingBarSwap").mode == "saved", "Back to Frost: your saved bars are offered")
		BS:Apply(G("ClassEverythingBarSwap").plan)
		local back = true
		for i = 1, 12 do local a = W.actions[i] if not a or a.kind .. a.id ~= frostBars[i] then back = false end end
		e.expect(back and at(61) == "Cold Snap" and at(62) == "Evocation", "The Frost bars are back as they were: " .. row(1))
		local low
		for s, a in pairs(W.actions) do if a.kind == "spell" and a.id == 133 and s ~= 25 then low = s end end
		e.expect(not low, "...and the rank 1 Fireball is gone with the Arcane build")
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
		SlashCmdList.CLASSEVERYTHING("bars")
		e.wait(1)
		e.expect(BS:IsShown(), "/mage bars opens it")
		e.expect(e.frame("ClassEverythingBarSwap"):GetHeight() > 200, "The window fits its rows")
		SlashCmdList.CLASSEVERYTHING("bars list")
		e.expect(e.chatHas("Ice Barrier %(not known%)"), "/mage bars list says what it reads")
		-- A macro named by its spell counts as that spell's button.
		local real = GetActionInfo
		for s, a in pairs(W.actions) do if a.kind == "spell" and a.id == W.highest("Blink") then W.actions[s] = nil end end
		W.actions[66] = { kind = "macro", id = 7 }
		rawset(_G, "GetActionInfo", function(s) if s == 66 then return "macro", W.highest("Blink"), "spell" end return real(s) end)
		local twice
		for _, s in ipairs(BS:Plan("best").slots) do if s.to == "Blink" then twice = true end end
		e.expect(not twice, "A Blink macro counts as Blink: not placed again")
		ME().ForgetActionSlots()
		W.fire("ACTIONBAR_SLOT_CHANGED", 66)
		e.wait(1)
		e.expect(ME().Keybind("Blink") == "C6", "...and the HUD shows the macro's key for it (" .. tostring(ME().Keybind("Blink")) .. ")")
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

add({ key = "barkeep", name = "Bar swap: macros, second buttons, saved bars, Undo", group = "Combat",
	desc = "The easy button opens on the best layout, also when your own bars hold every spell. A focus macro does not cost a spell its own button. Keep my spots moves nothing, saved bars come back button for button, and Undo survives a second Apply and a reload.",
	player = { level = 60, talents = { 35, 16, 0 } },
	setup = function(e)
		bars(e)
		W.actions = {}
		-- Hand-made: everything Arcane needs, but in odd places.
		local mine = { "Frostbolt", "Fire Blast", "Arcane Missiles", "Arcane Wrath", "Frost Nova", "Cone of Cold", "Counterspell", "Polymorph", "Blink", "Presence of Mind", "Arcane Power", "Pyroblast" }
		for i, n in ipairs(mine) do put(i, n) end
		for i, n in ipairs({ "Arcane Blast", "Arcane Explosion", "Blizzard", "Evocation" }) do put(60 + i, n) end
		-- Two focus macros and a second Blink.
		W.actions[65] = { kind = "macro", id = 11 }
		W.actions[66] = { kind = "macro", id = 12 }
		put(70, "Blink")
		e.SC.macro = rawget(_G, "GetMacroSpell")
		rawset(_G, "GetMacroSpell", function(id)
			if id == 11 then return W.highest("Polymorph") elseif id == 12 then return W.highest("Counterspell") end
			return e.SC.macro and e.SC.macro(id)
		end)
	end,
	script = function(e)
		local ns = ME()
		local BS = ns.BarSwap
		local function place(p) local t = {} for _, s in ipairs(p.slots) do if s.to then t[s.slot] = s.to end end return t end
		local function slotsOf(name) local n = 0 for _, a in pairs(W.actions) do if a.kind == "spell" and W.spells[a.id].name == name then n = n + 1 end end return n end
		e.wait(6)
		e.expect(BS.Record().layouts.ARCANE ~= nil, "Your own bars hold all the build needs: remembered")
		SlashCmdList.CLASSEVERYTHING("bars")
		e.wait(0.5)
		local win = G("ClassEverythingBarSwap")
		e.expect(win.mode == "best" and place(win.plan)[1] == "ArcaneBlast", "/mage bars opens on the best layout: Arcane Blast on 1")
		for _, mode in ipairs({ "best", "swap", "saved" }) do
			local t, poly, counter = place(BS:Plan(mode)), 0, 0
			for _, k in pairs(t) do if k == "Polymorph" then poly = poly + 1 elseif k == "Counterspell" then counter = counter + 1 end end
			e.expect(poly == 1 and counter == 1, "Focus macros on the bars: Polymorph and Counterspell keep a button (" .. mode .. ")")
		end
		-- Keep my spots: every spell stays, the second Blink too.
		local p, moved = BS:Plan("swap"), nil
		for _, s in ipairs(p.changes) do if s.id then moved = s.name end end
		e.expect(not moved and #p.dropped == 0 and #p.moved == 0, "Keep my spots: only empty buttons change" .. (moved and " (" .. moved .. ")" or ""))

		-- Apply twice, with a change of your own in between; then Undo.
		local before = copy()
		BS:Apply(BS:Plan("best"))
		W.actions[3] = nil -- one button did not take
		e.wait(1.5)
		e.expect(slotsOf("Blink") == 1 and at(1) == "Arcane Blast" and e.chatHas("1 button did not take"), "Applied, one button refused: " .. row(1))
		W.actions[12] = { kind = "item", id = 5350 } -- you put water there
		W.fire("ACTIONBAR_SLOT_CHANGED", 0)
		e.expect(BS:Apply(BS:Plan("best")) > 0, "Applied again")
		local water
		for s, a in pairs(W.actions) do if a.kind == "item" and a.id == 5350 then water = s end end
		e.expect(water and water >= 49 and water <= 60 and at(12) ~= "item", "Your water has moved to Bar 3 (" .. tostring(water) .. ")")
		W.actions[2] = { kind = "item", id = 6948 } -- and the hearthstone here, on a button Apply has set
		W.fire("ACTIONBAR_SLOT_CHANGED", 2)
		ns.lastUndo = nil -- as after a /reload
		e.expect(BS:CanUndo(), "Undo is still there after a reload")
		BS:Undo()
		local wrong
		for s, v in pairs(before) do
			local a = W.actions[s]
			if s ~= 12 and s ~= 2 and (not a or a.kind .. a.id ~= v) then wrong = s end
		end
		for s in pairs(W.actions) do if not before[s] and s ~= 12 then wrong = s end end
		e.expect(not wrong, "Undo: back to the bars from before the first Apply" .. (wrong and (" (slot " .. wrong .. ")") or ""))
		e.expect(W.actions[12] and W.actions[12].kind == "item" and W.actions[12].id == 5350, "...with the water back where you put it")
		e.expect(W.actions[2] and W.actions[2].id == 6948 and e.chatHas("1 button you have changed since"), "...and not over the hearthstone you put there afterwards")
		W.actions[12], W.actions[2] = nil, nil
		put(12, "Pyroblast") put(2, "Fire Blast")
		W.fire("ACTIONBAR_SLOT_CHANGED", 0)

		-- Leave a spell out for good.
		local cellOf = {}
		for _, r in ipairs(win.rows) do for _, c in ipairs(r.cells) do if c.s and c.s.to then cellOf[c.s.to] = c end end end
		local ward = cellOf.FireWard
		if ward then
			ward:GetScript("OnClick")(ward, "RightButton")
			local found
			for _, k in pairs(place(BS:Plan("best"))) do if k == "FireWard" then found = true end end
			e.expect(not found and win.back:IsShown(), "Right-click: Fire Ward is left out from now on")
			win.back:GetScript("OnClick")(win.back)
			for _, k in pairs(place(BS:Plan("best"))) do if k == "FireWard" then found = true end end
			e.expect(found and not win.back:IsShown(), "Bring back: it is placed again")
		else e.expect(false, "Fire Ward is in the preview") end
		win:Hide()

		-- Another build, spent point by point: the window waits for the last one.
		e.wait(4)
		local arcane = copy()
		local free = {}
		for s = 1, 72 do if s <= 12 or s > 60 then if not W.actions[s] then free[s] = true end end end
		respec(0, 1, 0)
		e.wait(7)
		e.expect(not BS:IsShown(), "First point in Fire: no window yet (" .. BS.PointsLeft() .. " points left)")
		respec(10, 41, 0)
		e.wait(9)
		e.expect(ns.spec == "FIRE" and BS:IsShown(), "All points spent: now it opens")
		BS:Apply(BS:Plan("best"))
		e.wait(4)
		win:Hide()
		-- And back again: the Arcane bars, button for button.
		respec(35, 16, 0)
		e.wait(9)
		e.expect(BS:IsShown() and win.mode == "saved", "Back to Arcane: the saved bars are offered")
		BS:Apply(win.plan)
		local diff = {}
		for s, v in pairs(arcane) do local a = W.actions[s] if not a or a.kind .. a.id ~= v then diff[#diff + 1] = s end end
		for s in pairs(free) do if W.actions[s] then diff[#diff + 1] = s end end
		e.expect(#diff == 0, "They are back button for button, second Blink and empty buttons included" .. (#diff > 0 and (" (" .. table.concat(diff, ",") .. ")") or ""))
		win:Hide()

		-- The same tree, a new talent spell later on: one line in chat.
		for s, a in pairs(W.actions) do if a.kind == "spell" and a.id == W.highest("Arcane Power") then W.actions[s] = nil end end
		W.fire("SPELLS_CHANGED")
		ns:Fire("SPELLS_UPDATED")
		e.wait(6)
		e.expect(e.chatHas("Arcane Power is on no button"), "A spell the build needs on no button: said in chat")
		-- The rank check also looks at Bars 6 to 8.
		W.actions[145] = { kind = "spell", id = 116 }
		W.fire("ACTIONBAR_SLOT_CHANGED", 145)
		local found
		for _, x in ipairs(ns.LowRank:Scan()) do if x.slot == 145 then found = true end end
		e.expect(found, "/mage ranks sees a rank 1 Frostbolt on Bar 6")
		W.actions[145] = nil
		rawset(_G, "GetMacroSpell", e.SC.macro)
		tidy(e)
		e.expect(ns.Errors:Count() == 0, "No errors (" .. ns.Errors:Count() .. ")")
	end })
