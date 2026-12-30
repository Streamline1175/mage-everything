-- Class Everything simulator: leveling scenarios (talent guide, XP buffs).
local SC = SIMSCENARIOS; local W, UI = SIMWORLD, SIMUI; local P = W.player; local add = SC.add
local TARREN = { "Hillsbrad Foothills", "Tarren Mill" }

local function reminder(prefix)
	for i = 1, 24 do
		local f = rawget(_G, "ClassEverythingReminder" .. i)
		local text = f and f:IsVisible() and f.label:GetText()
		if text and text:sub(1, #prefix) == prefix then return f, text, "ClassEverythingReminder" .. i end
	end
end
local function row()
	local out = {}
	for i = 1, 24 do
		local f = rawget(_G, "ClassEverythingReminder" .. i)
		if f and f:IsVisible() then out[#out + 1] = f.label:GetText() or "?" end
	end
	return table.concat(out, ", ")
end
local function tipOf(f)
	f:GetScript("OnEnter")(f)
	local out = {}
	for i = 1, GameTooltip:NumLines() do out[i] = _G["GameTooltipTextLeft" .. i]:GetText() or "" end
	f:GetScript("OnLeave")(f)
	return table.concat(out, " | ")
end
local function path(s)
	local out = {}
	for i, p in ipairs(s.path) do out[i] = ("%s %s"):format(p.level or "now", SIMAPI.ns.TalentGuide.Label(p)) end
	return table.concat(out, ", ")
end
-- One point more in a talent, as the game's own window does it.
local function spend(id, tree)
	P.talentRanks[id] = (P.talentRanks[id] or 0) + 1
	P.talents[tree] = P.talents[tree] + 1
	W.fire("TRAIT_CONFIG_UPDATED", 77)
end
local function levelUp() W.gainXP(W.xpMax() - P.xp + 1) end

-- Arcane with Fire at 52, all 43 points spent.
local function arcaneFire()
	return { [11069] = 2, [400574] = 1, [11213] = 5, [11242] = 3, [15058] = 3, [18462] = 3, [11232] = 5, [12042] = 1, [11210] = 2,
		[1326079] = 1, [11119] = 3, [11237] = 5, [18459] = 5, [400588] = 2, [12043] = 1, [11366] = 1 }
end

add({ key = "talentguide", name = "Talent guide: Arcane with Fire", group = "Leveling",
	desc = "Level 52, Arcane with 11 points in Fire. The guide picks Arcane / Pyroblast by the points, says at the level-up that Ignite is next, shows it in the reminder row (a click opens the talents) and marks it in the game's talent window; the window lays out the way to Heating Up at 57.",
	zone = TARREN,
	player = { level = 52, talents = { 32, 11, 0 }, talentRanks = arcaneFire() },
	script = function(e)
		local ns = SIMAPI.ns
		local G = ns.TalentGuide
		e.wait(1.5)
		local s = G:Status()
		e.expect(s and s.build[1] == "Arcane / Pyroblast" and s.auto and #s.outside == 0, "The build your points fit: " .. tostring(s and s.build[1]))
		e.expect(s and s.spent == 43 and s.left == 0, ("43 points spent, none waiting (%s, %s)"):format(tostring(s and s.spent), tostring(s and s.left)))
		e.expect(path(s) == "53 Ignite 4/5, 54 Ignite 5/5, 55 Improved Fire Blast 1/2, 56 Improved Fire Blast 2/2, 57 Heating Up 1/1, 58 Precision 1/3, 59 Precision 2/3, 60 Precision 3/3",
			"The way to 60: " .. path(s))
		e.expect(not reminder("Talent"), "No point waiting, no icon: " .. row())
		levelUp()
		e.wait(6)
		e.expect(P.level == 53 and e.chatHas("Talent point to spend: .*Ignite 4/5"), "The level-up says Ignite 4/5")
		local b, text, name = reminder("Talent")
		e.expect(b and text == "Talent", "One point waiting: an icon: " .. row())
		local tip = b and tipOf(b) or ""
		e.expect(tip:find("Next talent point: Ignite 4/5", 1, true) and tip:find("Level 57: Heating Up 1/1", 1, true), "It says what is next and what follows: " .. tip)
		-- The game's talent window: a click on the icon opens it, the next talent is marked.
		local win = CreateFrame("Frame", "PlayerSpellsFrame", UIParent)
		win:SetSize(600, 400) win:SetPoint("CENTER", 0, -100) win:Hide()
		win.TalentsFrame = CreateFrame("Frame", nil, win)
		win.TalentsFrame:SetAllPoints()
		win.TalentsFrame.nodeIDToButton = {}
		local at = {}
		for node, id in pairs(W.TALENT_TREE) do
			local t = G.TALENTS[id]
			local tb = CreateFrame("Button", nil, win.TalentsFrame)
			tb:SetSize(30, 30)
			tb:SetPoint("TOPLEFT", (t[1] - 1) * 190 + t[3] * 40, -t[2] * 50)
			win.TalentsFrame.nodeIDToButton[node] = tb
			at[id] = tb
		end
		local micro = CreateFrame("Button", "TalentMicroButton", UIParent)
		micro:SetScript("OnClick", function() win:SetShown(not win:IsShown()) end)
		ns.Reminders:Update()
		_, _, name = reminder("Talent")
		e.click(name)
		e.wait(1)
		e.expect(win:IsShown(), "A click on the icon opens your talents")
		local mark = rawget(_G, "ClassEverythingTalentMark")
		local function on(id)
			if not (mark and mark:IsVisible()) then return false end
			UI.NewPass()
			local m, t = UI.Rect(mark), UI.Rect(at[id])
			return math.abs((m[1] + m[3]) - (t[1] + t[3])) < 1 and math.abs((m[2] + m[4]) - (t[2] + t[4])) < 1
		end
		e.expect(on(11119), "Ignite has the frame")
		spend(11119, 2)
		e.wait(1.2)
		e.expect(not mark:IsShown() and not reminder("Talent"), "Spent: the mark and the icon are gone: " .. row())
		for _ = 1, 2 do levelUp() e.wait(0.5) end
		e.wait(1)
		s = G:Status()
		e.expect(s.left == 2 and s.path[1].level == nil and s.path[2].level == nil and s.path[3].level == 56, "Two levels later two points wait: " .. path(s))
		e.expect(select(2, reminder("Talent")) == "Talents (2)", "and the icon counts them: " .. row())
		-- Spent elsewhere: worked around, and named.
		spend(29441, 1)
		e.wait(1.2)
		s = G:Status()
		e.expect(s.build[1] == "Arcane / Pyroblast" and #s.outside == 1 and s.outside[1].id == 29441 and #s.path == 6, "A point elsewhere: the rest goes on: " .. path(s))
		win:Hide()
		SlashCmdList.CLASSEVERYTHING("talents")
		e.wait(0.6)
		e.expect(e.shown("ClassEverythingTalents"), "/mage talents opens the guide")
		SlashCmdList.CLASSEVERYTHING("talents list")
		e.expect(e.chatHas("Now: Ignite 5/5") and e.chatHas("1 point outside this build"), "/mage talents list says it in chat")
	end })

add({ key = "talentbuilds", name = "Talent guide: every build", group = "Leveling",
	desc = "Every build of the guide can be spent point by point from level 10 to 60 in the order it gives (rows opened, needed talents first), the game's own tree has each talent, and each finished build is recognised as itself.",
	zone = TARREN,
	player = { level = 60, talents = { 0, 0, 0 }, talentRanks = {} },
	script = function(e)
		local G = SIMAPI.ns.TalentGuide
		e.wait(1)
		local known, all = {}, 0
		for _, id in pairs(W.TALENT_TREE) do known[id] = true end
		for id in pairs(G.TALENTS) do all = all + 1 if not known[id] then e.expect(false, "Not in the game's tree: " .. id) end end
		e.expect(all == 53, "All 53 mage talents")
		for i, b in ipairs(G.BUILDS) do
			local p = G:Path(b, {}, 51)
			local ranks, pts, bad = {}, { 0, 0, 0 }, nil
			for _, x in ipairs(p) do
				local t = G.TALENTS[x.id]
				if pts[t[1]] < 5 * (t[2] - 1) or (t[5] and (ranks[t[5]] or 0) < G.TALENTS[t[5]][4]) or x.rank > t[4] then bad = x.id end
				ranks[x.id], pts[t[1]] = x.rank, pts[t[1]] + 1
			end
			e.expect(#p == 51 and not bad, ("%s: 51 points, each one open when its turn comes (%d)"):format(b[1], #p))
			e.expect(G:Pick(ranks, 51) == i, b[1] .. ": recognised when finished")
		end
		-- Nothing spent yet, 51 points waiting: the leveling build.
		local s = G:Status()
		e.expect(s and s.left == 51 and s.build[1] == "Frost: leveling" and G.Label(s.path[1]) == "Improved Frostbolt 1/5", "No points yet: the leveling build")
		-- Your own choice counts.
		G:Open()
		SIMAPI.ns.db.talentGuide.choice.MAGE = 3
		G:ApplySettings()
		e.wait(0.3)
		e.expect(G:Status().build[1] == "Pure Arcane" and not G:Status().auto, "The build you choose is used")
		SIMAPI.ns.db.talentGuide.remind = false
		SIMAPI.ns.Reminders:Update()
		e.expect(not reminder("Talent"), "Icon switched off: " .. row())
	end })

add({ key = "xpbuffs", name = "XP buffs you own", group = "Leveling",
	desc = "A Cozy Sleeping Bag, cooked food and a Camp Tent with a campfire kit in the bags. Quiet until you gain XP from a kill; then an icon for each. They go away with the buff, on the mount, in town, and come back when the bag's buff has five minutes left.",
	zone = TARREN,
	player = { level = 52 },
	settings = { reminders = { trainer = false, conjure = false, gem = false, wand = false, intellect = false, armor = false }, reagents = { warn = false } },
	script = function(e)
		local ns = SIMAPI.ns
		W.zone.resting = false
		P.rested = 0
		for _, id in ipairs({ 211527, 13935, 2682, 279978, 279981 }) do W.addItem(id, id == 13935 and 5 or 1, true) end
		W.fire("BAG_UPDATE_DELAYED")
		e.wait(1)
		e.expect(not reminder("XP") and not reminder("Campfire"), "Quiet before you gain any XP: " .. row())
		W.gainXP(200, "Forest Bear")
		e.wait(1)
		if W.mode.secrets == "strict" then
			e.expect(not reminder("XP bag") and not reminder("XP food"), "Buffs hidden: no guessing about them: " .. row())
			return
		end
		local bag, _, bagName = reminder("XP bag")
		local food = reminder("XP food")
		e.expect(bag and food and reminder("Campfire"), "After a kill: sleeping bag, food and the campfire for the tent: " .. row())
		e.expect(food and food:GetAttribute("item") == "item:13935", "The food best for a mage: " .. tostring(food and food:GetAttribute("item")))
		P.mounted = true
		ns.Reminders:Update()
		e.expect(not reminder("XP") and not reminder("Campfire"), "Not while riding: " .. row())
		P.mounted = false
		W.zone.resting = true
		ns.Reminders:Update()
		e.expect(not reminder("XP") and not reminder("Campfire"), "Not in town: " .. row())
		W.zone.resting = false
		ns.Reminders:Update()
		bag, _, bagName = reminder("XP bag")
		e.click(bagName)
		e.wait(1)
		e.expect(W.itemCooldown(211527) > 0 and not reminder("XP bag"), "Clicked: unrolled, and the icon goes while it cools down: " .. row())
		W.addAura(P, 1248421, { duration = 900 })
		W.addAura(P, 429959, { duration = 7200, stacks = 1 })
		W.addAura(P, 1229739, { duration = 60 })
		e.wait(1)
		e.expect(not reminder("XP food"), "Well fed: no food icon: " .. row())
		local tent = reminder("Tent")
		e.expect(tent and tent:GetAttribute("item") == "item:279978", "By a campfire: the tent itself: " .. row())
		P.rested = W.xpMax() * 0.3
		ns.Reminders:Update()
		e.expect(not reminder("Tent"), "Rested already: no tent: " .. row())
		-- An hour later the bag is ready again.
		W.itemCDs[211527] = nil
		ns.Reminders:Update()
		local _, text = reminder("XP bag")
		e.expect(text == "XP bag 1/3", "One of three: worth more minutes: " .. row())
		W.addAura(P, 429959, { duration = 7200, stacks = 3 })
		e.wait(1)
		e.expect(not reminder("XP bag") and not reminder("Refresh"), "All three: quiet: " .. row())
		W.addAura(P, 429959, { duration = 310, stacks = 3 })
		e.wait(1)
		e.expect(not reminder("Refresh"), "Over five minutes left: still quiet: " .. row())
		e.wait(22)
		local f = reminder("Refresh")
		e.expect(f and tipOf(f):find("One minute in the bag", 1, true), "Under five minutes: one minute refreshes it: " .. row())
		P.level = 60
		ns.Reminders:Update()
		e.expect(not reminder("Refresh"), "Never at 60: " .. row())
	end })
