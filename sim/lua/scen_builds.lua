-- Class Everything simulator: Bar swap and the talent guide for the eight
-- classes beside the mage: every spec, with stance, form and stealth bars.
local SC = SIMSCENARIOS; local W, UI = SIMWORLD, SIMUI; local P = W.player; local add = SC.add
local function ME() return SIMAPI.ns end
local function G(n) return rawget(_G, n) end
local TARREN = { "Hillsbrad Foothills", "Tarren Mill" }
local KEYS = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "=" }
local FRAME = { [61] = "MultiBarBottomLeft", [49] = "MultiBarBottomRight", [25] = "MultiBarRight", [37] = "MultiBarLeft", [145] = "MultiBar5", [157] = "MultiBar6", [169] = "MultiBar7" }

local function setup(e)
	SC.bars(e)
	for first, n in pairs(FRAME) do
		if not e.SC.out.frames[n] then
			local f = CreateFrame("Frame", n, UIParent)
			f:SetSize(10, 10)
			f:SetPoint("BOTTOMRIGHT", 0, 0)
			f:SetShown(first == 25)
			e.SC.out.frames[n] = f
		end
	end
	for i = 1, 12 do W.bindings["MULTIACTIONBAR3BUTTON" .. i] = "ALT-" .. KEYS[i] end
	W.actions, W.macros.mine, W.macros.shared = {}, {}, {}
end
local function tidy(e)
	SC.tidyBars(e)
	W.actions, W.macros.mine, W.macros.shared = {}, {}, {}
	SIM_MODCLICK.SELFCAST = "ALT"
end
local function macro(slot, name, body)
	local m
	for _, x in ipairs(W.macros.mine) do if x.name == name then m = x end end
	if not m then m = { name = name, icon = 134400, body = body } table.insert(W.macros.mine, m) end
	W.actions[slot] = { kind = "macro", id = W.macroIndex(m), macro = m }
end
local function nameAt(slot)
	local a = W.actions[slot]
	if not a then return "-" end
	return a.macro and a.macro.name or a.kind == "spell" and W.spells[a.id].name or a.kind .. a.id
end
local function row(first) local t = {} for i = 0, 11 do t[#t + 1] = nameAt(first + i) end return table.concat(t, ", ") end
local function sig(a) return a.kind .. ":" .. (a.macro and a.macro.name or a.id) end
local function buttons() local t = {} for s, a in pairs(W.actions) do t[s] = sig(a) end return t end
local function differ(a, b)
	for k, v in pairs(a) do if b[k] ~= v then return ("%s: %s -> %s"):format(tostring(k), tostring(v), tostring(b[k])) end end
	for k, v in pairs(b) do if a[k] == nil then return ("%s: nothing -> %s"):format(tostring(k), tostring(v)) end end
end
local function things()
	local t = {}
	for _, a in pairs(W.actions) do if a.kind ~= "spell" or not ME().KeyForSpell(a.id) then t[sig(a)] = (t[sig(a)] or 0) + 1 end end
	return t
end
local function respec(level, t)
	P.level, P.talents = level, { t[1], t[2], t[3] }
	W.fire("TRAIT_CONFIG_UPDATED", 77)
	W.fire("SPELLS_CHANGED")
end
local function changed() W.fire("ACTIONBAR_SLOT_CHANGED", 0) end

-- pages: the extra main bars, with the spec that fights in each. first: what
-- is on key 1 at 60, for each tree. seventh: key 7 on that bar.
local CLASSES = {
	{ "WARRIOR", pages = { 73, 85, 97 }, base = { 73, 97, 85 }, first = { "Mortal Strike", "Bloodthirst", "Shield Slam" }, seventh = { "Shield Bash", "Pummel", "Shield Bash" } },
	{ "PALADIN", pages = {}, base = { 1, 1, 1 }, first = { "Flash of Light", "Holy Strike", "Holy Strike" }, seventh = { "Hammer of Justice", "Hammer of Justice", "Hammer of Justice" } },
	{ "HUNTER", pages = {}, base = { 1, 1, 1 }, first = { "Aimed Shot", "Aimed Shot", "Strider Kick" }, seventh = { false, "Scatter Shot", false } },
	{ "ROGUE", pages = { 73 }, base = { 1, 1, 1 }, first = { "Mutilate", "Sinister Strike", "Hemorrhage" }, seventh = { "Kick", "Kick", "Kick" } },
	{ "PRIEST", pages = {}, base = { 1, 1, 1 }, first = { "Greater Heal", "Greater Heal", "Mind Flay" }, seventh = { false, false, "Silence" } },
	{ "SHAMAN", pages = {}, base = { 1, 1, 1 }, first = { "Lightning Bolt", "Stormstrike", "Healing Wave" }, seventh = { "Earth Shock", "Earth Shock", "Earth Shock" } },
	{ "WARLOCK", pages = {}, base = { 1, 1, 1 }, first = { "Wrack", "Shadow Bolt", "Incinerate" }, seventh = { "Death Coil", "Death Coil", "Death Coil" } },
	{ "DRUID", pages = { 73, 97 }, base = { 1, 73, 1 }, first = { "Wrath", "Shred", "Healing Touch" }, seventh = { "Faerie Fire", "Feral Charge", "Remove Curse" } },
}
local TREES = { { 31, 10, 10 }, { 10, 31, 10 }, { 10, 10, 31 } }

for _, c in ipairs(CLASSES) do
	local class = c[1]
	local low = class:lower()
	add({ key = "bars" .. low, name = "Bar swap: " .. class:sub(1, 1) .. low:sub(2) .. ", every spec", group = "Classes", lazy = true,
		desc = "Bar swap lays the bars out for each talent tree at 60 and on the way up, " .. (#c.pages > 0 and "with the main bar of every " .. (class == "ROGUE" and "stealth" or class == "DRUID" and "form" or "stance") .. ", " or "") .. "then for random bars with macros, items and pins: nothing of yours is lost, a second look finds nothing to do, and Undo is exact.",
		zone = TARREN,
		player = { class = class, level = 60, talents = TREES[1], herbalism = false },
		setup = setup,
		script = function(e)
			local ns = ME()
			local BS = ns.BarSwap
			e.wait(5)
			ns.db.barswap.offer = false
			local main = { [1] = true }
			for _, first in ipairs(c.pages) do main[first] = true end
			if class == "WARRIOR" then main[1] = nil end
			for i = 1, 3 do
				W.actions = {}
				changed()
				respec(60, TREES[i])
				e.wait(1)
				local base = c.base[i]
				local p = BS:Plan("best")
				BS:Apply(p)
				local shown = { ("[%d] %s"):format(base, row(base)) }
				for first in pairs(main) do if first ~= base then shown[#shown + 1] = ("[%d] %s"):format(first, row(first)) end end
				for _, first in ipairs({ 61, 49, 25 }) do shown[#shown + 1] = ("[%d] %s"):format(first, row(first)) end
				e.expect(nameAt(base) == c.first[i], ("%s: key 1 is %s. %s"):format(BS.SpecName(), nameAt(base), table.concat(shown, " | ")))
				if c.seventh[i] then e.expect(nameAt(base + 6) == c.seventh[i], ("Key 7: %s"):format(nameAt(base + 6))) end
				local short = {}
				for _, x in ipairs((BS.Wanted(ns.spec, {}, {}))) do for _, k in ipairs(p.missing) do if k == x.key and not x.kind then short[#short + 1] = k end end end
				e.expect(#short == 0, "Room for all that is needed" .. (#short > 0 and ", not for " .. table.concat(short, ", ") or ""))
				e.expect(#BS:Plan("best").changes == 0, "Nothing left to do after Apply")
				-- The window.
				BS:Open("best")
				e.wait(0.2)
				local win = G("ClassEverythingBarSwap")
				local rows = 0
				for _, r in ipairs(win.rows) do if r:IsShown() then rows = rows + 1 end end
				local pages = 0
				for _ in pairs(main) do pages = pages + 1 end
				e.expect(rows == 3 + pages, ("The window shows the main bar %d time%s and Bars 2 to 4 (%d rows)"):format(pages, pages == 1 and "" or "s", rows))
				e.expect(not win.info:GetText():find("mage") and win.subtitle:GetText():find(ns.trees[i].name .. " 31", 1, true), "Its words fit the class: " .. win.subtitle:GetText())
				win:Hide()
				if i < 3 then BS.Record().undo = nil end
			end
			-- The keys the HUD prints: of the bar that shows, then the others.
			if class == "WARRIOR" or class == "DRUID" then
				local a, b = class == "WARRIOR" and "Overpower" or "Rake", class == "WARRIOR" and "Revenge" or "Growl"
				respec(60, TREES[2])
				W.actions = {}
				BS:Apply(BS:Plan("best"))
				P.form = class == "WARRIOR" and "Battle Stance" or "Cat Form"
				W.fire("UPDATE_SHAPESHIFT_FORM")
				e.wait(1.2)
				local slotA, slotB
				for s = 73, 108 do if nameAt(s) == W.spells[ns.Spell(a)].name then slotA = s elseif nameAt(s) == W.spells[ns.Spell(b)].name then slotB = s end end
				e.expect(ns.Keybind(a) == KEYS[(slotA - 1) % 12 + 1] and ns.Keybind(b) == KEYS[(slotB - 1) % 12 + 1], ("The HUD knows their keys: %s %s, %s %s"):format(a, tostring(ns.Keybind(a)), b, tostring(ns.Keybind(b))))
			end

			-- Random bars.
			local seed = 20261230
			local function rnd(n) seed = (seed * 48271) % 2147483647 return seed % n + 1 end
			local ITEMS = { 6948, 5350, 2288, 14529, 13446, 3928, 1113 }
			local mine = {}
			for id in pairs(W.spells) do if ns.KeyForSpell(id) and W.spells[id].kind == "class" then mine[#mine + 1] = id end end
			table.sort(mine)
			local BAR = { 1, 73, 85, 97, 61, 49, 25, 37, 145 }
			local visible, free = {}, {}
			local function scramble()
				W.macros.mine, W.actions = {}, {}
				wipe(visible) wipe(free)
				local have = {}
				for _, pg in ipairs(BS.Pages()) do have[pg.first] = true end
				for _, first in ipairs(BAR) do
					local f, n = FRAME[first] and G(FRAME[first]), 12
					local on = f and rnd(10) <= (first == 61 and 9 or first == 49 and 8 or first == 25 and 6 or 2) or not f and have[first]
					if f then
						f:SetShown(on)
						if rnd(6) == 1 then n = 5 + rnd(7) end
						f.numButtonsShowable = n
					end
					if on then for i = 0, n - 1 do visible[first + i] = first end end
				end
				local density = rnd(11) - 1
				for _, first in ipairs(BAR) do
					for slot = first, first + 11 do
						if rnd(10) <= density then
							local r = rnd(10)
							if r <= 6 then W.actions[slot] = { kind = "spell", id = mine[rnd(#mine)] }
							elseif r <= 8 then W.actions[slot] = { kind = "item", id = ITEMS[rnd(#ITEMS)] }
							elseif r == 9 then local s = W.spells[mine[rnd(#mine)]].name macro(slot, "Focus " .. s:sub(1, 10), "#showtooltip\n/cast [@focus] " .. s)
							else macro(slot, "Macro " .. rnd(4), "/use Horse") end
						end
					end
				end
				local r = BS.Record()
				wipe(r.pins) wipe(r.skip) wipe(r.low)
				for slot, first in pairs(visible) do free[slot] = first end
				if rnd(3) == 1 then for _ = 1, rnd(6) do local s = BAR[rnd(#BAR)] + rnd(12) - 1 r.pins[s] = true free[s] = nil end end
				changed()
			end
			local rounds, bad = 0, {}
			local function wrong(what, detail) if #bad < 6 then bad[#bad + 1] = ("round %d, %s %d: %s (%s)"):format(rounds, ns.spec, P.level, what, tostring(detail)) end end
			local function round()
				rounds = rounds + 1
				scramble()
				local mode = ({ "best", "best", "swap", "saved" })[rnd(4)]
				if mode == "saved" and not BS.Record().layouts[ns.spec] then mode = "best" end
				local was, had = buttons(), things()
				local p = BS:Plan(mode)
				local d = differ(was, buttons())
				if d then wrong("the preview changed something", d) end
				BS:Apply(p)
				local now = buttons()
				d = differ(had, things())
				if d then wrong(mode .. " lost or doubled one of yours", d) end
				for s = 1, 180 do if not free[s] and was[s] ~= now[s] then wrong(mode .. " touched a pinned or hidden button", s) end end
				local again = BS:Plan(mode)
				if #again.changes > 0 then local x = again.changes[1] wrong(mode .. " is not done after Apply", ("slot %d %s -> %s"):format(x.slot, nameAt(x.slot), tostring(x.to or x.from and "yours" or "empty"))) end
				local base = BS.Pages()[1].first
				local seen, room = {}, {}
				for s, first in pairs(free) do
					local on = (first == base or FRAME[first]) and 0 or first
					local a = W.actions[s]
					room[on] = room[on] or 0
					if not a then room[on] = room[on] + 1
					elseif a.kind == "spell" and ns.KeyForSpell(a.id) then
						if not W.knows(a.id) then wrong(mode .. " left an unknown spell", nameAt(s)) end
						if on ~= 0 and first ~= base and mode ~= "best" then -- (your spots: as they are)
						elseif mode == "best" and seen[on .. a.id] and a.id == ns.Spell(ns.KeyForSpell(a.id)) then wrong("a spell twice on " .. on, nameAt(s)) end
						seen[on .. a.id] = true
					end
				end
				local least = 99
				for _, n in pairs(room) do least = math.min(least, n) end
				if least > 0 and #p.missing + (mode == "saved" and 0 or #p.dropped) > 0 then wrong(mode .. " leaves a spell out with room left", p.missing[1] or p.dropped[1]) end
				if W.cursor then wrong("something is left on the cursor", W.cursor.kind) W.cursor = nil end
				if BS:CanUndo() then
					BS:Undo()
					now = buttons()
					for s = 1, 180 do
						local id = was[s] and tonumber(was[s]:match("^spell:(%d+)"))
						if was[s] ~= now[s] and not (id and not W.knows(id) and now[s] == nil) then wrong("Undo after " .. mode, ("slot %d: %s -> %s"):format(s, tostring(was[s]), tostring(now[s]))) end
					end
				end
				if rounds % 4 == 0 then BS:Apply(BS:Plan("best")) BS.Record().undo = nil end
			end
			for _, b in ipairs({ { 60, 31, 10, 10 }, { 60, 10, 31, 10 }, { 60, 10, 10, 31 }, { 40, 0, 31, 0 }, { 40, 0, 0, 31 }, { 25, 16, 0, 0 }, { 14, 0, 5, 0 }, { 7, 0, 0, 0 }, { 1, 0, 0, 0 } }) do
				respec(b[1], { b[2], b[3], b[4] })
				e.wait(0.6)
				for n = 1, 12 do
					round()
					if n % 6 == 0 then e.wait(0.1) end
				end
			end
			for _, text in ipairs(bad) do e.expect(false, text) end
			e.expect(#bad == 0 and rounds == 108, ("%d random sets of bars: nothing lost, nothing doubled, Undo exact"):format(rounds))
			tidy(e)
			e.expect(ns.Errors:Count() == 0, "No errors (" .. ns.Errors:Count() .. ")")
		end })

	add({ key = "guide" .. low, name = "Talent guide: " .. class:sub(1, 1) .. low:sub(2), group = "Classes", lazy = true,
		desc = "From level 10 with no point spent to 60, the talent guide's next point is taken each time, for every build of the class: each point is one the game allows, and at 60 the build is complete. The window, the reminder and the choice are the class's own.",
		zone = TARREN,
		player = { class = class, level = 10, talents = { 0, 0, 0 }, talentRanks = {}, herbalism = false },
		script = function(e)
			local ns = ME()
			local T = ns.TalentGuide
			e.wait(4)
			local s = T:Status()
			e.expect(s and s.auto and s.build.lv and s.left == 1 and #s.path > 0, "At 10 with no point spent, a leveling build: " .. tostring(s and s.build[1]))
			if not s then return end
			local waiting
			for i = 1, 8 do
				local f = G("ClassEverythingReminder" .. i)
				if f and f:IsVisible() and (f.label:GetText() or ""):find("^Talent") then waiting = f end
			end
			e.expect(waiting, "The reminder row shows the point")
			local function read() W.fire("TRAIT_CONFIG_UPDATED", 77) ns.Spec:Update() end
			local data = SIMCLASSES[class].talents
			local wrong, done = {}, 0
			for b, build in ipairs(T.BUILDS) do
				ns.db.talentGuide.choice[class] = b + 1
				P.talentRanks, P.talents = {}, { 0, 0, 0 }
				local last = build.upto or 60
				for level = 10, last do
					P.level = level
					read()
					local st = T:Status()
					local p = st and st.path[1]
					local t = p and T.TALENTS[p.id]
					if not p then wrong[#wrong + 1] = ("%s: nothing for level %d"):format(build[1], level) break end
					if not (data[p.id] or data[tostring(p.id)]) then wrong[#wrong + 1] = build[1] .. ": not a talent of the client: " .. T.Label(p) end
					if P.talents[t[1]] < 5 * (t[2] - 1) then wrong[#wrong + 1] = ("%s: %s at level %d is not open"):format(build[1], T.Label(p), level) end
					P.talentRanks[p.id] = (P.talentRanks[p.id] or 0) + 1
					if P.talentRanks[p.id] > t[4] then wrong[#wrong + 1] = build[1] .. ": too many points in " .. T.Label(p) end
					P.talents[t[1]] = P.talents[t[1]] + 1
				end
				read()
				local st = T:Status()
				local n = 0
				for id, goal in pairs(build.target) do n = n + math.abs(goal - (P.talentRanks[id] or 0)) end
				if n == 0 and #st.path == 0 and #st.outside == 0 then done = done + 1 else wrong[#wrong + 1] = ("%s: %d points short, %d left in the path"):format(build[1], n, #st.path) end
				-- By your talents it finds the same build again (or its twin).
				ns.db.talentGuide.choice[class] = 1
				T.Forget()
				st = T:Status()
				if #st.outside > 0 and not build.upto then wrong[#wrong + 1] = build[1] .. ": picked as " .. st.build[1] end
				if b % 3 == 0 then e.wait(0.1) end
			end
			for i = 1, math.min(6, #wrong) do e.expect(false, wrong[i]) end
			e.expect(done == #T.BUILDS and #wrong == 0, ("All %d builds: every point allowed, complete at the end"):format(#T.BUILDS))
			-- The window.
			P.level, P.talentRanks, P.talents = 24, {}, { 0, 0, 0 }
			read()
			for _ = 1, 9 do
				local p = T:Status().path[1]
				P.talentRanks[p.id] = (P.talentRanks[p.id] or 0) + 1
				P.talents[T.TALENTS[p.id][1]] = P.talents[T.TALENTS[p.id][1]] + 1
				read()
			end
			SlashCmdList.CLASSEVERYTHING("talents")
			e.wait(0.3)
			local win = G("ClassEverythingTalents")
			local n, icons = 0, 0
			for _ in pairs(T.TALENTS) do n = n + 1 end
			for _, x in pairs(win.cells) do if x:IsVisible() then icons = icons + 1 end end
			e.expect(win:IsVisible() and icons == n, ("The window shows all %d talents"):format(n))
			e.expect(win.trees[1]:GetText():find(ns.trees[1].name, 1, true) and win.trees[3]:GetText():find(ns.trees[3].name, 1, true) and not win.info:GetText():find("mage"), "Under the names of its trees: " .. win.trees[1]:GetText())
			win.next:GetScript("OnClick")(win.next)
			e.wait(0.1)
			e.expect(ns.db.talentGuide.choice[class] == 2 and ns.db.talentGuide.choice.MAGE == 1 and win.choice:GetText() == T.BUILDS[1][1], "The arrows choose a build for this class only: " .. win.choice:GetText())
			ns.db.talentGuide.choice[class] = 1
			win:Hide()
			e.expect(ns.Errors:Count() == 0, "No errors (" .. ns.Errors:Count() .. ")")
		end })
end
