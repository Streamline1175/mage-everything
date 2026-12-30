-- Class Everything simulator: every class, and the parts that load on demand.
local SC = SIMSCENARIOS; local W, UI = SIMWORLD, SIMUI; local P = W.player; local add = SC.add
local TARREN = { "Hillsbrad Foothills", "Tarren Mill" }
local function ns() return SIMAPI.ns end
local function cmd(s) SlashCmdList.CLASSEVERYTHING(s) end
local function has(part) return ns():HasPart(part) end
local function chatFrom(n)
	local t = {}
	for i = n + 1, #UI.chat do t[#t + 1] = UI.chat[i].text end
	return table.concat(t, "\n")
end
local function calm()
	for _, u in pairs(W.units) do u.aggro = nil end
	W.leaveCombatIfDone()
end
local function menuLabels()
	ns().Hub:Menu()
	local f, out = rawget(_G, "ClassEverythingMenu"), {}
	for _, b in ipairs(f and f.buttons or {}) do if b:IsVisible() then out[#out + 1] = b.text:GetText() end end
	return table.concat(out, ", "), f
end
local function tabNames()
	local out = {}
	for i, t in ipairs(ns().Options.tabs or {}) do out[i] = t.name end
	return table.concat(out, ", ")
end

-- Commands anyone may type; none of them may raise an error, whatever the class.
local COMMANDS = { "", "unlock", "lock", "portals", "demo", "demo", "welcome", "welcome", "diag", "perf", "perf", "herbs", "herbs", "picklog", "hours", "layer", "smelt", "smelt",
	"mailherbs", "tsm", "mailherbs bags", "prices", "prices", "top", "top", "auction", "ah charts", "stats", "stats gold", "stats gathering", "trainers", "trainers", "routes", "routes",
	"farm", "farm", "overlay", "overlay", "routes best", "farm best", "focus", "focus", "scan", "plates", "plates", "errors", "session", "way herb", "way vendor", "bars", "bars keys", "bars list",
	"talents", "talents list", "gems", "ranks", "menu", "menu", "loot", "loot", "bags", "gold", "insights", "loot print", "loot report", "nodes", "herbicons", "levels", "xplog", "xplog", "rescan", "restock",
	"profile", "addons", "hide", "hide", "undo", "changes", "changes", "spec fire", "spec auto", "fct", "help" }

-- A level 40 character of any class: a fight, loot, all windows.
local CLASSES = {
	{ "WARRIOR", { 5, 26, 0 }, "Fury Warrior", wear = { 4, 1 }, not_ = { 2, 19 } },
	{ "PALADIN", { 0, 0, 31 }, "Retribution Paladin", wear = { 4, 4 }, not_ = { 2, 15 } },
	{ "HUNTER", { 10, 21, 0 }, "Marksmanship Hunter", wear = { 2, 2 }, not_ = { 4, 4 } },
	{ "ROGUE", { 0, 31, 0 }, "Combat Rogue", wear = { 2, 15 }, not_ = { 4, 3 } },
	{ "PRIEST", { 0, 0, 31 }, "Shadow Priest", wear = { 2, 19 }, not_ = { 4, 2 } },
	{ "SHAMAN", { 0, 31, 0 }, "Enhancement Shaman", wear = { 4, 6 }, not_ = { 2, 7 } },
	{ "WARLOCK", { 31, 0, 0 }, "Affliction Warlock", wear = { 2, 7 }, not_ = { 2, 4 } },
	{ "DRUID", { 0, 31, 0 }, "Feral Combat Druid", wear = { 4, 2 }, not_ = { 4, 6 } },
}
for _, c in ipairs(CLASSES) do
	local name = c[1]:sub(1, 1) .. c[1]:sub(2):lower()
	add({ key = "class" .. c[1]:lower(), name = "Every class: " .. name, group = "Classes", lazy = true,
		desc = ("A level 40 %s without Herbalism or Mining: only the core and that class load. A mob is fought and looted, every command is typed, the menu and each option tab are opened. Nothing of the mage shows, and no error comes up."):format(name:lower()),
		zone = TARREN,
		player = { class = c[1], level = 40, talents = c[2], herbalism = false },
		script = function(e)
			local M = ns()
			e.wait(4)
			local own, others = 0, 0
			for part, def in pairs(M.PARTS) do if def.class and has(part) then if def.class == c[1] then own = own + 1 else others = others + 1 end end end
			e.expect(has("Fights") and own == 1 and others == 0 and not has("Gathering") and not has("Windows"), ("The core and this class are loaded, no other (%d, %d)"):format(own, others))
			e.expect(e.shown("ClassEverythingHUD") or not M.db.hud.enabled or M.Rotation:Build() ~= nil, "It has suggestions")
			e.expect(M.SpecLabel() == c[3], "Talents read: " .. M.SpecLabel())
			local xp = rawget(_G, "ClassEverythingXPBar")
			e.expect(xp and xp:IsVisible(), "The XP bar shows")
			local t, rc = M.FX.Theme(), RAID_CLASS_COLORS[c[1]]
			e.expect(math.abs(t.r - rc.r) < 0.01 and math.abs(t.g - rc.g) < 0.01, "In the class colour")
			local U = M.Upgrades
			e.expect(U:Wearable({ equipLoc = c.wear[1] == 2 and "INVTYPE_WEAPON" or "INVTYPE_CHEST", classID = c.wear[1], subclassID = c.wear[2] })
				and not U:Wearable({ equipLoc = c.not_[1] == 2 and "INVTYPE_WEAPON" or "INVTYPE_CHEST", classID = c.not_[1], subclassID = c.not_[2] }), "Knows what this class can wear")
			-- A fight.
			local u = SC.spawn("farmer", { dist = 6, angle = 0.1 })
			W.target(u)
			e.wait(1)
			W.aggro(u)
			for _ = 1, 4 do W.damage(u, math.ceil(u.hpMax / 5)) e.wait(0.8) end
			W.damage(u, u.hp + 1)
			e.wait(1)
			e.loot(u)
			e.wait(2)
			e.expect(M.Loot.session.items + M.Loot.session.coin > 0, "The loot is counted")
			e.expect(not has("Mage") and not has("Windows"), "A fight loads nothing more")
			calm()
			e.wait(0.5)
			-- The quick menu.
			local labels, menu = menuLabels()
			e.expect(labels:find("Bar swap") and labels:find("Talent guide") and not labels:find("Portals") and labels:find("Loot and gold") and labels:find("Options"), "The menu fits the class: " .. labels)
			menu:Hide()
			-- Options: every tab.
			cmd("")
			e.expect(has("Windows"), "The options load the windows part")
			local names = tabNames()
			e.expect(names:find("^HUD, Reactions, Nameplates, XP") and not names:find("Group") and not names:find("Gathering"), "Option tabs: " .. names)
			for i in ipairs(M.Options.tabs) do M.Options:SelectTab(i) e.wait(0.05) end
			HideUIPanel(SettingsPanel)
			-- Everything that can be typed.
			local n0 = #UI.chat
			for _, s in ipairs(COMMANDS) do cmd(s) e.wait(0.05) end
			e.wait(1)
			e.expect(not has("Mage"), "No command loads the mage part")
			e.expect(has("Gathering"), "The herb windows load when asked for")
			n0 = #UI.chat
			cmd("help")
			local help = chatFrom(n0)
			e.expect(#help > 500 and not help:find("/ce portals") and help:find("/ce bars") and help:find("/ce talents") and not help:find("/ce gems"), "The help leaves the mage's commands out")
			n0 = #UI.chat
			cmd("portals")
			e.expect(chatFrom(n0):find("only loads on a mage"), "/ce portals says it is for mages")
			local d = M.Options:Diagnose(true)
			e.expect(d:find("class: " .. c[1], 1, true) and d:find("Mage not loaded", 1, true) and d:find("talent tree in use: TREE", 1, true) and d:find("suggested now", 1, true), "The diagnostics name the class and the parts")
			for _, f in ipairs({ "Options", "Copy", "Menu", "Perf", "Herbs", "Routes", "FarmZones", "LootWindow", "Auction", "Stats", "Welcome", "Changes", "Trainers", "PlateEditor", "BarSwap", "Talents", "Smelt", "MailOut", "HerbPrices", "RouteStats" }) do
				local w = rawget(_G, "ClassEverything" .. f)
				if w and w.Hide then w:Hide() end
			end
			e.expect(M.Errors:Count() == 0, "No error logged")
			e.wait(0.5)
		end })
end

add({ key = "classherb", name = "Warrior with Herbalism; Mining learned later", group = "Classes", lazy = true,
	desc = "A warrior with Herbalism gets the herb and ore part at login, still without the mage part.",
	zone = TARREN,
	player = { class = "WARRIOR", level = 30, talents = { 21, 0, 0 }, herbalism = 150 },
	script = function(e)
		e.wait(4)
		e.expect(has("Gathering") and not has("Mage"), "Herbs and ore loaded, mage not")
		e.expect(ns().root.gathers[ns().charKey] == true, "Remembered for the next login")
		cmd("routes") e.wait(1)
		e.expect(e.shown("ClassEverythingRoutes"), "The routes window opens")
		cmd("routes")
		cmd("") e.wait(0.2)
		e.expect(tabNames():find("Gathering"), "The Gathering tab is there: " .. tabNames())
		HideUIPanel(SettingsPanel)
		e.expect(ns().Errors:Count() == 0, "No error logged")
	end })

add({ key = "classlearn", name = "Herbalism learned while playing", group = "Classes", lazy = true,
	desc = "A priest without professions learns Herbalism: the herb part loads a moment later, also in a fight, and starts like at login.",
	zone = TARREN,
	player = { class = "PRIEST", level = 20, talents = { 0, 11, 0 }, herbalism = false },
	script = function(e)
		e.wait(4)
		e.expect(not has("Gathering"), "No herb part at first")
		local u = SC.spawn("farmer", { dist = 20 })
		W.target(u) W.aggro(u)
		P.skills.herbalism = 1
		W.fire("SKILL_LINES_CHANGED")
		e.wait(2)
		e.expect(P.combat and has("Gathering"), "Loaded within two seconds, in the fight")
		e.expect(rawget(_G, "ClassEverythingHerbMini") ~= nil or ns().Herbs ~= nil, "The herb tracker exists")
		e.expect(ns().Herbs.started and ns().Routes.started, "Its modules are started")
		calm()
		e.wait(1)
		e.expect(ns().Errors:Count() == 0, "No error logged")
	end })

add({ key = "partsmage", name = "Mage: what loads when", group = "Classes", lazy = true,
	desc = "A mage without professions: core and mage part at login, the windows the first time one is opened (also in a fight, and from the game's own options), the herb part when a herb window is asked for.",
	zone = TARREN,
	player = { level = 40, talents = { 31, 0, 0 }, herbalism = false },
	script = function(e)
		local M = ns()
		e.wait(4)
		e.expect(has("Mage") and not has("Gathering") and not has("Windows"), "Core and mage part at login")
		e.expect(e.shown("ClassEverythingHUD"), "The next-spell HUD shows")
		local u = SC.spawn("farmer", { dist = 25 })
		W.target(u) W.aggro(u)
		cmd("loot") e.wait(0.3)
		e.expect(has("Windows") and e.shown("ClassEverythingLootWindow"), "The loot window opens in a fight")
		cmd("loot")
		e.killAll() calm() e.wait(1)
		cmd("prices herbs") e.wait(0.3)
		e.expect(has("Gathering") and M.Market:Shown("herb"), "The price table loads the herb part")
		cmd("prices herbs")
		e.wait(4)
		e.expect(M.ClassPart and M:ClassPart() == "Mage" and M.Errors:Count() == 0, "No error logged")
	end })

add({ key = "partspage", name = "The page in the game's options loads the rest", group = "Classes", lazy = true,
	desc = "The add-on's page in the game's options is there from login and fills itself the first time it is shown.",
	zone = TARREN,
	player = { class = "ROGUE", level = 25, talents = { 0, 16, 0 }, herbalism = false },
	script = function(e)
		e.wait(2)
		local p = rawget(_G, "ClassEverythingOptions")
		e.expect(p and not has("Windows"), "The page is registered, the windows part is not loaded")
		local _, cat = ns():OptionsPage()
		Settings.OpenToCategory(cat:GetID())
		e.wait(0.3)
		e.expect(has("Windows") and p:IsVisible() and ns().Options.tabs and #ns().Options.tabs >= 6, "Shown: it fills itself")
		e.expect(ClassEverythingOptionsScroll and ClassEverythingOptionsScroll:IsVisible(), "With its settings in it")
	end })

add({ key = "partsmissing", name = "A folder is missing, another is switched off", group = "Classes", lazy = true,
	desc = "The mage folder was not copied: the core still works and says which folder is missing. The windows folder is switched off in the AddOns list: it is switched on and loads.",
	zone = TARREN,
	player = { level = 30, talents = { 0, 0, 21 }, herbalism = false },
	missing = { ClassEverything_Mage = true }, off = { ClassEverything_Windows = true },
	script = function(e)
		e.wait(3)
		e.expect(not has("Mage") and e.chatHas("Could not load the mage part %(MISSING%).*ClassEverything_Mage"), "Says which folder is missing")
		e.expect(e.shown("ClassEverythingXPBar"), "The rest works")
		cmd("loot") e.wait(0.2)
		e.expect(has("Windows") and e.shown("ClassEverythingLootWindow"), "The windows part was switched off: on again")
		cmd("loot")
		cmd("bars")
		e.expect(ns().Errors:Count() == 0, "No error logged")
	end })

-- A bank alt: no professions, but another of your characters gathers.
add({ key = "classbank", name = "Bank alt of a herbalist", group = "Classes", lazy = true,
	desc = "A rogue bank alt: herbs in the bags are recognised for mailing without the herb part; at the auction house the herb part loads, with its price scan beside the window.",
	zone = { "Orgrimmar", "The Drag" },
	player = { class = "ROGUE", level = 10, herbalism = false },
	atLogin = {},
	script = function(e)
		local M = ns()
		e.wait(2)
		M.root.gathers["Other - Forever"] = true
		W.addItem(3356, 12) W.addItem(2589, 5) W.addItem(2770, 4)
		M.db.mailout.cloth, M.db.mailout.ore = true, true
		e.wait(0.5)
		local _, sum = M.MailOut:List()
		e.expect(not has("Gathering") and sum.herbs == 1 and sum.cloth == 1 and sum.ore == 1, ("Herbs, cloth and ore known by the game's own kinds (%d, %d, %d)"):format(sum.herbs, sum.cloth, sum.ore))
		W.fire("AUCTION_HOUSE_SHOW")
		e.wait(0.5)
		e.expect(has("Gathering"), "At the auction house the herb part loads")
		e.expect(e.shown("ClassEverythingHerbPrices"), "With the herb price scan")
		W.fire("AUCTION_HOUSE_CLOSED")
		e.wait(0.3)
		e.expect(not e.shown("ClassEverythingHerbPrices") and M.Errors:Count() == 0, "Closed again, no error")
	end })

-- From 1.48.0: the old folder's saved settings.
add({ key = "carryover", name = "First login after Mage Everything", group = "Classes", lazy = true, fresh = true,
	desc = "The settings, positions, herb spots and gold history saved by Mage Everything are copied at the first login, once; what's new opens; a settings text copied out of the old add-on still imports.",
	zone = TARREN,
	player = { level = 51, talents = { 32, 10, 0 }, herbalism = 250 },
	oldSaved = { enabled = true, chars = { ["Testmage-Forever"] = "Testmage-Forever" },
		profiles = { ["Testmage-Forever"] = { seenVersion = "1.48.0", hud = { scale = 1.35, showReason = false }, pos = { hud = { "CENTER", "CENTER", 11, -77 } }, mailout = { cloth = true } } }, mailTo = { ["Testmage-Forever"] = "Otheralt" },
		optionsTab = 3, sentinel = { deep = { 1, 2, 3 } } },
	script = function(e)
		local M = ns()
		e.wait(1)
		e.expect(M.db.hud.scale == 1.35 and M.db.hud.showReason == false and M.db.mailout.cloth == true and M.MailOut:Recipient() == "Otheralt", "Settings carried over")
		e.expect(M.db.pos.hud and M.db.pos.hud[3] == 11, "Positions too")
		e.expect(M.root.sentinel and M.root.sentinel.deep[3] == 3, "And everything recorded")
		e.expect(M.root.carried and e.chatHas("can be deleted after this login"), "Says the old folder can go")
		e.wait(3)
		e.expect(e.shown("ClassEverythingWelcome") and ClassEverythingWelcome:IsVisible(), "What's new opens")
		M.Welcome:Close()
		-- A later change is not overwritten by the old file.
		M.db.hud.scale = 0.9
		M:CarryOver(M.root)
		e.expect(M.db.hud.scale == 0.9, "Copied once only")
		local t = M.Profiles.Export and M.Profiles:Export()
		if t then
			local back = M.Profiles:Import((t:gsub("^ClassEverything1:", "MageEverything1:")))
			e.expect(back, "Settings text from the old add-on imports")
		end
		cmd("") e.wait(0.2)
		e.expect(M.Options.tabs and M.Errors:Count() == 0, "The options open, no error")
		HideUIPanel(SettingsPanel)
	end })
