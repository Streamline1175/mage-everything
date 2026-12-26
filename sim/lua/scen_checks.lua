-- Mage Everything simulator: what the December 2026 review of the whole
-- add-on found (gear advice, nameplates, dungeon limits, settings, the
-- loot feed, herb spots).
local SC = SIMSCENARIOS; local W, UI = SIMWORLD, SIMUI; local P = W.player; local add = SC.add
local TARREN = { "Hillsbrad Foothills", "Tarren Mill" }

local function ME() return SIMAPI.ns end
local function G(name) return rawget(_G, name) end

add({ key = "gearpawn", name = "Upgrades with Pawn: what it cannot say", group = "Loot",
	desc = "Pawn gives no answer for trinkets, for a staff while a one-hander is worn, or for wands (its mage weights leave their damage out). That silence is not a 'no'. An off-hand piece beside a staff is no upgrade, and an empty slot is not '10000%'.",
	zone = TARREN,
	setup = function(e)
		local it = W.items
		local function gear(id, name, inv, class, sub) it[id] = { id = id, name = name, q = 2, sell = 500, buy = 2500, ilvl = 30, req = 20, stack = 1, inv = inv, icon = 132666, class = class, sub = sub } end
		gear(990101, "Test Dagger", 13, 2, 15)
		gear(990102, "Test Staff", 17, 2, 10)
		gear(990103, "Test Trinket", 12, 4, 0)
		gear(990104, "Weak Wand", 26, 2, 19)
		gear(990105, "Strong Wand", 26, 2, 19)
		gear(990106, "Test Orb", 23, 4, 0)
		gear(990107, "Test Ring", 11, 4, 0)
		gear(990108, "Test Hood", 1, 4, 1)
		local stats = {
			[990101] = { ITEM_MOD_INTELLECT_SHORT = 5 }, [990102] = { ITEM_MOD_INTELLECT_SHORT = 14, ITEM_MOD_STAMINA_SHORT = 5 },
			[990103] = { ITEM_MOD_SPELL_POWER_SHORT = 9 }, [990104] = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 20 }, [990105] = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 34 },
			[990106] = { ITEM_MOD_INTELLECT_SHORT = 4 }, [990107] = { ITEM_MOD_INTELLECT_SHORT = 4 }, [990108] = { ITEM_MOD_INTELLECT_SHORT = 4 },
		}
		e.SC.stats, e.SC.worn = rawget(C_Item, "GetItemStats"), { [16] = W.equipped[16], [18] = W.equipped[18] }
		rawset(C_Item, "GetItemStats", function(link) return stats[W.linkID(link)] or {} end)
		W.providerDefs.Pawn(true)
		W.pawnSays = { [990107] = 100, [990108] = false }
	end,
	script = function(e)
		local U = ME().Upgrades
		local function wear(slot, id) W.equipped[slot] = id W.fire("PLAYER_EQUIPMENT_CHANGED", slot, false) end
		local function ask(id) return U:Compare(W.item(id).link) end
		wear(16, 990101) wear(18, 990104)
		ME():Fire("PROVIDERS_CHANGED")
		e.wait(0.2)
		local c = ask(990102)
		e.expect(c and c.pawn == nil and U:IsUpgrade(c), "A better staff while you hold a dagger: an upgrade")
		c = ask(990103)
		e.expect(c and c.pawn == nil and U:IsUpgrade(c), "A trinket with spell power for an empty slot: an upgrade")
		c = ask(990105)
		e.expect(c and U:IsUpgrade(c) and c.percent > 50 and c.percent < 90, ("A wand with more damage: an upgrade (+%d%%)"):format(c and c.percent or 0))
		wear(18, 990105)
		c = ask(990104)
		e.expect(c and not U:IsUpgrade(c), "...and a weaker wand is not")
		c = ask(990108)
		e.expect(c and c.pawn == false and not U:IsUpgrade(c), "Where Pawn does compare (a hood), its 'no' still counts")
		c = ask(990107)
		e.expect(c and U:IsUpgrade(c) and c.percent <= 999, ("A ring for an empty finger: %d%%, not 10000%%"):format(c and c.percent or 0))
		-- With a staff in hand.
		wear(16, 990102)
		c = ask(990106)
		e.expect(c and not U:IsUpgrade(c) and c.replaces == W.item(990102).link, "An orb while you hold a staff: compared with the staff, not an 'empty slot'")
		c = ask(990101)
		e.expect(c and not U:IsUpgrade(c), "A weaker dagger while you hold a staff: no upgrade")
		W.providerDefs.Pawn(false)
		ME():Fire("PROVIDERS_CHANGED")
		c = ask(990106)
		e.expect(c and not U:IsUpgrade(c), "The orb is no upgrade without Pawn either")
		rawset(C_Item, "GetItemStats", e.SC.stats)
		W.pawnSays = nil
		W.equipped[16], W.equipped[18] = e.SC.worn[16], e.SC.worn[18]
		e.expect(ME().Errors:Count() == 0, "No errors")
	end })

add({ key = "platespool", name = "Nameplates: a hidden plate is shown again for the next mob", group = "Fight",
	desc = "The game lends its plate frames from a shared pool. A frame that sat under one of our plates must be visible again when a friend's plate gets it next, and everywhere once our plates are off. Also: the 'Stack plates' switch, and threat events painting one plate instead of all.",
	zone = TARREN,
	setup = function(e)
		e.SC.a = SC.spawn("farmer", { dist = 14, angle = -0.2 })
		e.SC.b = SC.spawn("footman", { dist = 18, angle = 0.2 })
	end,
	script = function(e)
		local ns = ME()
		local Plates = ns.Plates
		local function uf(u) local i = W.plates[u.guid] local p = i and W.plateFrames[i] return p and p.UnitFrame end
		e.wait(1)
		local mine = uf(e.SC.a)
		e.expect(mine and mine:GetAlpha() == 0 and mine.AurasFrame:GetParent() ~= mine, "Under our plate the game's own is hidden")
		-- That mob is gone, and a friendly NPC gets the same frame.
		W.removeUnit(e.SC.a)
		W.updatePlates()
		e.wait(0.3)
		e.expect(mine:GetAlpha() == 1 and mine.AurasFrame:GetParent() == mine, "Given back: visible again, its auras too")
		W.cvars.nameplateShowFriends = "1"
		local friend = W.addUnit({ name = "Deathguard Humbert", hostile = false, level = 30, dist = 10, angle = 0, kind = "mob", reaction = 5, hp = 900 })
		W.updatePlates()
		e.wait(0.5)
		e.expect(uf(friend) == mine and mine:GetAlpha() == 1 and mine:IsShown(), "The friend's plate shows")
		-- One of ours again, then our plates switched off.
		W.removeUnit(friend)
		W.updatePlates()
		local c = SC.spawn("farmer", { dist = 12, angle = 0 })
		W.updatePlates()
		e.wait(0.5)
		e.expect(uf(c):GetAlpha() == 0, "An enemy again: hidden under ours")
		ns.db.plates.enabled = false
		Plates:ApplySettings()
		e.wait(0.5)
		e.expect(uf(c):GetAlpha() == 1 and uf(e.SC.b):GetAlpha() == 1, "Our plates off: the game's are back")
		ns.db.plates.enabled = true
		Plates:ApplySettings()
		e.wait(0.3)
		-- Stacking.
		e.expect(Plates.Stacking() == false, "Stack plates: off, as in the game")
		Plates.SetStacking(true)
		e.expect(Plates.Stacking() == true and W.cvarBits.nameplateStackingTypes[1] == true and W.cvarBits.nameplateStackingTypes[2] == false, "The button switches it on for enemies only")
		Plates.SetStacking(false)
		e.expect(Plates.Stacking() == false, "...and off again")
		W.cvars.nameplateShowFriends = "0"
		-- A threat event paints the plate it is about.
		W.aggro(c)
		local n = 0
		local real = UnitThreatSituation
		rawset(_G, "UnitThreatSituation", function(...) n = n + 1 return real(...) end)
		W.fire("UNIT_THREAT_LIST_UPDATE", "nameplate" .. W.plates[c.guid])
		local one = n
		n = 0
		W.fire("UNIT_THREAT_LIST_UPDATE", "target")
		e.expect(one >= 1 and one <= 2 and n == 0, ("A mob's threat event reads that mob only (%d reads)"):format(one))
		rawset(_G, "UnitThreatSituation", real)
		e.expect(ns.Errors:Count() == 0, "No errors")
	end })

add({ key = "dungeonhour", name = "Five instances an hour: a reload inside", group = "Progress",
	desc = "After a /reload inside a dungeon, leaving still starts the hour for that visit. A line left open by an older version stops counting for ever.",
	zone = TARREN,
	script = function(e)
		local ns = ME()
		local D = ns.Dungeon
		local data = ns.Farm.Data()
		-- An old line that was never closed, from yesterday.
		table.insert(data.entries, { name = "Scarlet Monastery", entered = time() - 86400 })
		W.setZone("Shadowfang Keep", "", { type = "party", name = "Shadowfang Keep", id = 33 })
		e.wait(3)
		e.expect(D.run ~= nil and D:HourCount() == 2, "Inside: this visit counts, and so does the old open line")
		-- What a /reload does: the saved data comes back as separate copies.
		data.active = CopyTable(data.active)
		D.run = nil
		D:OnLogin()
		e.expect(D.run ~= nil and D.run.entry == data.entries[1], "After a reload the run finds its line again")
		e.expect(D:HourCount() == 1, "...and yesterday's line no longer counts")
		W.setZone("Hillsbrad Foothills", "Tarren Mill")
		e.wait(3)
		e.expect(data.entries[1].left ~= nil, "Leaving marks the visit")
		data.entries[1].left = time() - 3700
		e.expect((D:HourCount()) == 0, "An hour later the slot is free")
		-- Loot told by the game with your whole name is yours.
		P.surname = "Incendio"
		local me = P.name
		e.expect(ns.FromMe(me .. "-Incendio") and ns.FromMe(me .. " Incendio-" .. P.realm) and ns.FromMe(me) and not ns.FromMe(me .. "-Montero") and not ns.FromMe("Bob-Incendio"),
			"Your full name is you, another character with the same first name is not")
		P.surname = nil
		e.expect(ns.FromMe(me .. "-" .. P.realm) and not ns.FromMe("Bob-" .. P.realm), "Without a surname: name and realm")
		e.expect(ns.Errors:Count() == 0, "No errors")
	end })

add({ key = "setfix", name = "Settings: clicks, imports, the Interact Key and clearing logs", group = "Setup",
	desc = "Clicking a drag handle without dragging moves nothing. Importing settings puts every part where they say. The game's interact settings you had come back even after a profile reset. The rune ring can be switched on without a /reload. Forgetting herb spots or the XP log asks first and can be undone.",
	zone = TARREN,
	player = { level = 40, herbalism = 150 },
	atLogin = { hud = { showRing = false } },
	settings = { qol = { nodeIcons = true } },
	script = function(e)
		local ns = ME()
		local db, root = ns.db, ns.root
		e.wait(0.5)
		-- A click on the handle of a part docked to the HUD.
		local cds = ns.movableByKey.cooldowns
		local docked
		for _, f in ipairs(ns.movers) do if type(f.meDock) == "table" and not db.pos[f.meKey] then docked = docked or f end end
		ns:SetLocked(false, true)
		local h = (docked or cds).meHandle
		local key = (docked or cds).meKey
		h:GetScript("OnMouseUp")(h, "LeftButton")
		e.expect(docked ~= nil and db.pos[key] == nil, ("A click on the '%s' handle leaves it docked"):format(key))
		ns:SetLocked(true, true)
		-- Settings from someone else: the HUD goes where they had it.
		local hud = G("MageEverythingHUD")
		local text = ns.Profiles:Export()
		local function at() e.wait(0.1) return (hud:GetCenter()) end -- (the simulator lays frames out once a frame)
		local x0 = at()
		db.pos.hud = { "CENTER", "CENTER", 200, 40 }
		local theirs = ns.Profiles:Export()
		db.pos.hud = nil
		local undo = ns.Profiles:Import(theirs)
		local x1 = at()
		e.expect(undo and math.abs(x1 - x0 - 200) < 2, ("Importing settings moves the HUD to where they had it, at once (%d px)"):format(x1 - x0))
		undo()
		e.expect(math.abs(at() - x0) < 1 and db.pos.hud == nil, "Undo takes it back")
		ns.Profiles:Import(text)
		-- The rune ring, off at login.
		local ring
		local function findRing(f)
			for _, r in ipairs({ f:GetRegions() }) do if r.spin then ring = r end end
			for _, c in ipairs({ f:GetChildren() }) do findRing(c) end
		end
		findRing(G("MageEverythingHUD"))
		e.expect(ring == nil, "Rune ring off at login: none made")
		db.hud.showRing = true
		ns.HUD:ApplySettings()
		findRing(G("MageEverythingHUD"))
		e.expect(ring ~= nil, "Switched on: there without a /reload")
		-- The interact settings you had, after the profile was reset.
		W.zone.resting = false
		root.savedNodeCVars, db.qol.savedNodeCVars = nil, nil
		C_CVar.SetCVar("softTargetInteract", "1") C_CVar.SetCVar("SoftTargetInteractRange", "12")
		ns.QoL:ApplyNodeIcons(true)
		e.expect(C_CVar.GetCVar("softTargetInteract") == "3" and C_CVar.GetCVar("SoftTargetInteractRange") == "20", "Out gathering: ours")
		db.qol = CopyTable(ns.defaults.qol) -- (what a profile reset leaves)
		db.qol.nodeIcons = false
		ns.QoL:ApplySettings()
		e.expect(C_CVar.GetCVar("softTargetInteract") == "1" and C_CVar.GetCVar("SoftTargetInteractRange") == "12", "After a profile reset yours are still known, and come back")
		-- From an older version: kept in the profile then.
		db.qol.nodeIcons = true
		root.savedNodeCVars = nil
		db.qol.savedNodeCVars = { softTargetInteract = "0", SoftTargetInteractRange = "9" }
		ns.QoL:ApplyNodeIcons(true)
		e.expect(db.qol.savedNodeCVars == nil and root.savedNodeCVars and root.savedNodeCVars.SoftTargetInteractRange == "9", "The copy an older version kept is taken over")
		db.qol.nodeIcons = false
		ns.QoL:ApplySettings()
		e.expect(C_CVar.GetCVar("SoftTargetInteractRange") == "9", "...and used")
		-- Clearing asks first.
		local map = 1424
		root.nodes = { [map] = { { x = 0.5, y = 0.5, n = 1, ids = { [3818] = 1 } }, { x = 0.6, y = 0.5, n = 1, ids = { [3818] = 1 } } } }
		SlashCmdList.MAGEEVERYTHING("nodes clear")
		local box = G("MageEverythingConfirm")
		e.expect(ns.HerbMap:Count() == 2 and box and box:IsShown() and box.text:GetText():find("2 herb spots", 1, true), "/mage nodes clear asks first")
		box.yes:Click()
		e.expect(ns.HerbMap:Count() == 0, "Yes forgets them")
		root.nodes[map] = { { x = 0.7, y = 0.5, n = 1, ids = { [3818] = 1 } } }
		box.yes:Click()
		e.expect(ns.HerbMap:Count() == 3, "Undo brings them back beside what you found since")
		ns.XPFeed:Clear()
		local log = root.xplog[ns.charKey]
		log[1] = { amount = 100, kind = "kill", label = "A", rested = 0, t = time(), lvl = 40, cur = 1, max = 2 }
		SlashCmdList.MAGEEVERYTHING("xplog clear")
		e.expect(#log == 1 and box:IsShown(), "/mage xplog clear asks first too")
		box.yes:Click()
		e.expect(#log == 0, "Yes empties it")
		SlashCmdList.MAGEEVERYTHING("undo")
		e.expect(#log == 1 and log[1].amount == 100, "/mage undo brings it back")
		-- The help names the commands that do things.
		local n0 = #UI.chat
		SlashCmdList.MAGEEVERYTHING("help")
		local help = {}
		for i = n0 + 1, #UI.chat do help[#help + 1] = UI.chat[i].text end
		help = table.concat(help, "\n")
		local missing = {}
		for _, c in ipairs({ "/mage scan", "/mage prices", "/mage tsm", "/mage picklog", "/mage hours", "/mage layer", "/mage smelt", "/mage mailherbs", "/mage addons" }) do
			if not help:find(c, 1, true) then missing[#missing + 1] = c end
		end
		e.expect(#missing == 0, "Every command is in the help" .. (#missing > 0 and " (missing: " .. table.concat(missing, ", ") .. ")" or ""))
		e.expect(ns.Errors:Count() == 0, "No errors")
	end })

add({ key = "lootfeed", name = "Loot feed: clear of the herb tracker, and off means off", group = "Loot",
	desc = "The herb tracker starts out right above the loot bar, where the last pickups were listed: the list goes below the bar while something is there. Switching the feed off hides it at once.",
	zone = TARREN,
	player = { level = 40, herbalism = 150 },
	script = function(e)
		local ns = ME()
		local bar, tracker = G("MageEverythingLoot"), G("MageEverythingHerbMini")
		for i = 1, 6 do ns.Loot:Feed(136246, ("|cffffffff[Herb %d]|r"):format(i), 1000 * i) end
		e.wait(1)
		local feed
		for _, c in ipairs({ bar:GetChildren() }) do if c.lines then feed = c end end
		local function overlap(a, b) return a:GetLeft() < b:GetRight() and a:GetRight() > b:GetLeft() and a:GetBottom() < b:GetTop() and a:GetTop() > b:GetBottom() end
		e.expect(tracker and tracker:IsShown() and feed and feed:IsShown(), "Herb tracker and loot feed both on screen")
		local hit = 0
		for _, fs in ipairs(feed.lines) do if fs:IsShown() and overlap(fs, tracker) then hit = hit + 1 end end
		e.expect(hit == 0, "No pickup is hidden behind the tracker")
		e.expect(feed.lines[1]:GetTop() < bar:GetBottom() + 1, "The newest one is right under the bar")
		-- Tracker gone: above again.
		ns.db.herbs.mini = false
		ns.Herbs:ApplySettings()
		tracker:Hide()
		e.wait(1)
		e.expect(feed.lines[1]:GetBottom() > bar:GetTop() - 1, "Without the tracker: above the bar")
		-- Off.
		ns.db.loot.feed = false
		ns.Loot:ApplySettings()
		local lit = 0
		for _, fs in ipairs(feed.lines) do if fs:IsShown() then lit = lit + 1 end end
		e.expect(not feed:IsShown() and lit == 0, "Switched off: gone at once")
		e.wait(1)
		e.expect(not feed:IsShown(), "...and stays gone")
		ns.db.loot.feed = true
		ns.Loot:ApplySettings()
		e.expect(feed:IsShown(), "Switched on again: the last items are back")
		ns.db.herbs.mini = true
		e.expect(ns.Errors:Count() == 0, "No errors")
	end })

add({ key = "herbspots", name = "Herb spots: kept, not worked out again every few seconds", group = "Gathering",
	desc = "With GatherMate2 a zone has over a thousand herb spots. The list is worked out once and kept until a pick, new data or an option changes it. GatherMate2's own spots and its bundled data both count.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 45, herbalism = 260 },
	script = function(e)
		local ns = ME()
		local HM, root = ns.HerbMap, ns.root
		local map = 1424
		W.zone.mapID = map
		P.mapX, P.mapY = 0.5, 0.5
		HM.Here()
		root.nodes = { [map] = { { x = 0.30, y = 0.30, n = 1, ids = { [3818] = 1 } } } }
		local names = { "Fadeleaf", "Goldthorn", "Khadgar's Whisker", "Wild Steelbloom" }
		local own, data = {}, {}
		for i = 0, 1199 do own[(1000 + (i % 40) * 200) * 1000000 + (1000 + math.floor(i / 40) * 260) * 100] = 414 + i % 4 end
		data[9500950000] = 417                                          -- only in the bundled data
		data[next(own)] = 414                                           -- in both
		data[3000300000] = 413                                          -- the spot you picked yourself
		rawset(_G, "GatherMate2HerbDB", { [map] = own })
		rawset(_G, "GatherMateData2HerbDB", { [map] = data })
		local asked = 0
		rawset(_G, "GatherMate2", { GetNameForNode = function(_, _, id) asked = asked + 1 return names[id % 4 + 1] end })
		local list, stamp = HM:NodesOn(map)
		local n, extra = #list, 0
		for _, s in ipairs(list) do if math.abs(s.x - 0.95) < 0.001 and math.abs(s.y - 0.95) < 0.001 then extra = extra + 1 end end
		e.expect(n == 1202 and extra == 1, ("GatherMate2's own spots and its bundled data, no spot twice (%d)"):format(n))
		e.expect(asked <= 6, ("Each kind of herb is looked up once, not once a spot (%d lookups)"):format(asked))
		asked = 0
		local again, s2 = HM:NodesOn(map)
		e.expect(again == list and s2 == stamp and asked == 0, "Asked again: the same list, nothing worked out")
		local v = HM:Record(3821)
		local after, s3 = HM:NodesOn(map)
		e.expect(v and #after == n + 1 and s3 ~= stamp, "A pick at a new spot: in the list at once")
		HM:Record(3818)
		local same, s4 = HM:NodesOn(map)
		e.expect(same == after and s4 ~= s3, "Another pick there: the same list, marked as changed")
		own[9100910000] = 414
		e.expect(#(HM:NodesOn(map)) == n + 2, "A spot GatherMate2 adds is seen")
		ns.db.herbs.gatherMate = false
		e.expect(#(HM:NodesOn(map)) == 2, "GatherMate2's data switched off: your own only")
		ns.db.herbs.gatherMate = true
		-- Following along: overlay and live detection for half a minute.
		ns.db.overlay.enabled, ns.db.overlay.always = true, true
		asked = 0
		e.wait(16)
		e.expect(asked <= 8, ("The overlay on for 16 s: %d lookups"):format(asked))
		ns.db.overlay.always = false
		rawset(_G, "GatherMate2", nil) rawset(_G, "GatherMate2HerbDB", nil) rawset(_G, "GatherMateData2HerbDB", nil)
		e.expect(ns.Errors:Count() == 0, "No errors")
	end })

---------------------------------------------------------------------------
-- Gathering routes
---------------------------------------------------------------------------
local function herbItem(id, name) W.items[id] = { id = id, name = name, q = 1, sell = 60, buy = 240, ilvl = 40, req = 0, stack = 20, icon = 134193, class = 7, sub = 9 } end
-- A loop of `n` herb spots round a circle on a map.
local function ring(map, n, id, rx, ry)
	local list = {}
	for i = 1, n do
		local a = (i - 1) / n * 2 * math.pi
		list[i] = { x = 0.5 + rx * math.cos(a), y = 0.5 + ry * math.sin(a), n = 2, ids = { [id] = 2 } }
	end
	ME().root.nodes = { [map] = list }
	for _, g in ipairs({ "GatherMate2", "GatherMate2HerbDB", "GatherMateData2HerbDB" }) do rawset(_G, g, nil) end
	return list
end
local function stopKey(s) return ("%.4f:%.4f"):format(s.x, s.y) end

add({ key = "routefarmed", name = "Herb route: a loop really farmed", group = "Gathering",
	desc = "You see a stop from 100 yards off, ride on to it, pick its herb and ride on. The stop is noted as having had a herb (it used to be noted before you got there, always as bare), so no false layer hint and no spots marked down. What comes out of the mailbox is not picked, a Black Lotus found in another herb is not a lotus spot, time in another zone is not farming, and logging out keeps the run.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 60, herbalism = 300 },
	atLogin = { overlay = { enabled = false } },
	setup = function(e)
		herbItem(3818, "Fadeleaf") herbItem(13463, "Dreamfoil") herbItem(13468, "Black Lotus")
		W.zone.mapID = 1424
		P.mapX, P.mapY = 0.5, 0.5
		ring(1424, 14, 3818, 0.14, 0.18)
		local r = ME().root
		r.ground, r.pickLog, r.savedLoops, r.runHistory, r.routeCalib, r.herbStats, r.liveSeen, r.regrow, r.picked = nil, nil, nil, nil, nil, nil, nil, nil, nil
	end,
	script = function(e)
		local ns = ME()
		local R, PL, root = ns.Routes, ns.PickLog, ns.root
		local map = 1424
		ns.db.routes.mountSpeed = 30
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 30)
		R:Toggle()
		R:Start()
		e.wait(0.3)
		local f = R.FollowState()
		e.expect(f and #f.route >= 10, ("On a loop of %d stops"):format(f and #f.route or 0))
		if not f then return end
		-- Rides on until `within` yards of a place, fast (the clock is short here).
		local function ride(x, y, within)
			for _ = 1, 400 do
				local dx, dy = (x - P.mapX) * f.w, (y - P.mapY) * f.h
				local d = math.sqrt(dx * dx + dy * dy)
				if d <= within then return end
				local s = math.min(d, 12)
				P.mapX, P.mapY = P.mapX + dx / d * s / f.w, P.mapY + dy / d * s / f.h
				e.wait(0.1)
			end
		end
		local up, picks, seen = {}, 0, 0
		-- Three stops in four have their herb.
		for i, s in ipairs(f.route) do if not s.via then up[stopKey(s)] = i % 4 ~= 0 end end
		local function lap(want)
			for _ = 1, 40 do
				if #R.FollowState().laps >= want then break end
				local _, s = R:Current()
				ride(s.x, s.y, 85)
				e.until_(function() local _, now = R:Current() return now ~= s end, 1.5)
				if not s.via then
					seen = seen + 1
					ride(s.x, s.y, 3)
					if up[stopKey(s)] then
						up[stopKey(s)] = nil
						W.addItem(3818, 3)
						picks = picks + 1
						e.wait(0.3)
					end
				end
			end
		end
		lap(1)
		-- On to the next loop's first stop, so the last one is behind you.
		local _, s = R:Current()
		ride(s.x, s.y, 3)
		e.wait(0.5)
		f = R.FollowState()
		local passes, had = 0, 0
		for _, rec in pairs(root.pickLog.spots[map] or {}) do
			for b = 1, 8 do
				local p, h = tostring(rec[b] or "0,0"):match("^(%d+),(%d+)$")
				passes, had = passes + tonumber(p), had + tonumber(h)
			end
		end
		e.expect(picks >= 6 and had == picks, ("Each stop with a herb is noted as having had one (%d of %d)"):format(had, picks))
		e.expect(passes >= seen - 1 and passes <= seen + 1 and passes > had, ("...and the bare ones as bare (%d stops noted, %d passed)"):format(passes, seen))
		local share, own = R:Active(map)
		e.expect(math.abs(share - picks / f.passed) < 0.02 or not own, ("Share of stops with a herb: %.2f"):format(share))
		e.expect(not e.chatHas("Picks are dropping"), "No layer hint while the herbs are up")
		local _, stuck = ns.Terrain:Marks(map)
		e.expect(stuck == 0, "Stopping to pick is not 'no way through' (" .. stuck .. " marks)")
		e.expect(e.chatHas("Loop 1 done in %d+:%d%d: " .. 3 * picks .. " herbs from " .. picks .. " picks"), "The loop is reported with every pick of it")
		-- Out of the mailbox, in reach of a stop.
		local found, spots, log = f.found, #root.nodes[map], PL:Count()
		local count0 = ns.Herbs.Counts()[3818]
		W.fire("MAIL_SHOW")
		W.addItem(3818, 20, false, true)
		W.addItem(13463, 20, false, true)
		e.wait(0.2)
		W.fire("MAIL_CLOSED")
		e.expect(f.found == found and #root.nodes[map] == spots and PL:Count() == log and ns.Herbs.Counts()[3818] == count0, "Herbs taken from the mailbox are not picks")
		e.wait(2.2)
		-- A Black Lotus that comes with another herb, before it or after it; and one by itself.
		local function lotusSpots()
			local n = 0
			for _, q in ipairs(root.nodes[map]) do n = n + (q.ids[13468] or 0) end
			return n
		end
		W.addItem(13463, 4) W.addItem(13468, 1)
		e.wait(2)
		e.expect(f.found == found + 1 and lotusSpots() == 0 and f.herbs[13468] == 1, "A Black Lotus found in a Dreamfoil: one pick, its worth counts, no lotus spot")
		W.addItem(13468, 1) W.addItem(13463, 4)
		e.wait(2)
		e.expect(f.found == found + 2 and lotusSpots() == 0 and f.herbs[13468] == 2, "...also when the lotus is listed first")
		W.addItem(13468, 1)
		e.wait(1)
		e.expect(f.found == found + 3 and lotusSpots() == 1, "A Black Lotus by itself: a pick, and its spot is kept")
		-- Off to another zone for a moment.
		local secs = R.RunSeconds(f)
		W.zone.mapID = 1420
		e.wait(6)
		local away = R.RunSeconds(f) - secs
		W.zone.mapID = map
		e.wait(1)
		e.expect(away < 1.5, ("Six seconds in another zone add %.1f s to the run"):format(away))
		-- Logging out ends it without Stop.
		W.fire("PLAYER_LOGOUT")
		local h = root.runHistory
		e.expect(h and #h == 1 and h[1].herbs == f.found and h[1].loops == f.loops, "Logging out keeps the run")
		R:Stop()
		e.expect(ns.Errors:Count() == 0, "No errors")
	end })

add({ key = "routerepair", name = "Route data put right once", group = "Gathering",
	desc = "What versions before 1.44 saved wrong is worked out again from the pick log, once: which stops had a herb, herbs per pick since they doubled, mailbox herbs that counted as picks, Black Lotuses that came with another herb. What is taken out is kept for 30 days.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 60, herbalism = 300 },
	script = function(e)
		local ns = ME()
		local PL, root = ns.PickLog, ns.root
		local map = 1424
		local day = 1797552000 + 3 * 86400 -- 21 December 2026
		local function at(h) return day + h * 3600 end
		root.nodes = { [map] = {
			{ x = 0.30, y = 0.30, n = 9, ids = { [13463] = 9 } },
			{ x = 0.40, y = 0.30, n = 4, ids = { [13463] = 3, [13468] = 1 } },
			{ x = 0.60, y = 0.60, n = 2, ids = { [13463] = 1, [3818] = 1 } },        -- the mailbox, from the log
			{ x = 0.80, y = 0.80, n = 6, ids = { [2447] = 1, [765] = 1, [785] = 1, [2450] = 1, [3818] = 1, [3821] = 1 } }, -- one from before it
		} }
		root.oreNodes = {}
		root.pickLog = { list = {}, legs = {}, spots = { [map] = { ["0.3000:0.3000"] = {}, ["0.4000:0.3000"] = {}, ["0.7000:0.3000"] = {} } } }
		local list, spots = root.pickLog.list, root.pickLog.spots[map]
		local function line(t, x, y, id, qty, route) list[#list + 1] = ("%d,%d,%d,%d,%d,%d,,%d"):format(t, map, x, y, id, qty, route and 1 or 0) end
		-- Two before herbs doubled; then eight picks at one stop in the evening, one in the morning.
		line(at(-100), 3000, 3000, 13463, 1, false) line(at(-99), 3000, 3000, 13463, 1, false)
		for i = 1, 8 do line(at(20) + i * 300, 3002, 3001, 13463, 4, true) end
		line(at(8), 3001, 3000, 13463, 4, true)
		-- A lotus in a Dreamfoil at the second stop, and a pick off any route.
		line(at(21), 4000, 3000, 13463, 4, true) line(at(21), 4000, 3000, 13468, 1, true)
		line(at(21) + 60, 5500, 5500, 13463, 4, false)
		-- The mailbox: two stacks and, a minute later, a few more.
		line(at(22), 6000, 6000, 13463, 20, false) line(at(22) + 1, 6000, 6000, 3818, 20, false) line(at(22) + 61, 6000, 6000, 3818, 5, false)
		spots["0.3000:0.3000"][3], spots["0.3000:0.3000"][7] = "2,0", "10,0"
		spots["0.4000:0.3000"][8], spots["0.7000:0.3000"][7] = "2,0", "5,0"
		root.herbStats = { [13463] = { picks = 100, qty = 210 }, [2770] = { picks = 7, qty = 21 } }
		root.routeCalib = { [map] = { passed = 240, found = 120 } }
		root.rareUp = { [13468] = { passes = 5, picks = 1 } }
		root.liveSeen = { [map] = { ["0.3000:0.3000"] = { up = 9, empty = 11, t = at(21) } } }
		root.regrow = { [map] = { 1500, 1700, 1800 } }
		root.ground = { [map] = { drops = { { x = 0.2, y = 0.2, n = 1, t = 0 } }, stuck = { { x = 0.3, y = 0.3, n = 4, t = 0 } }, walked = {}, cells = 0 } }
		root.repaired144, root.before144 = nil, nil
		PL.Now = function() return at(24) end
		PL:Repair()
		e.expect(spots["0.3000:0.3000"][7] == "10,8" and spots["0.3000:0.3000"][3] == "2,1", ("The stop you farmed had a herb 8 times of 10 in the evening, once of 2 in the morning (%s; %s)"):format(tostring(spots["0.3000:0.3000"][7]), tostring(spots["0.3000:0.3000"][3])))
		e.expect(spots["0.4000:0.3000"][8] == "2,1" and spots["0.7000:0.3000"][7] == "5,0", "A pick counts for its own stop only; a bare stop stays bare")
		e.expect(#root.pickLog.list == 14 and #root.before144.lines == 3, ("The mailbox's herbs are out of the log (%d lines left, %d taken out and kept)"):format(#root.pickLog.list, #root.before144.lines))
		local n = root.nodes[map]
		e.expect(#n == 2 and n[2].ids[13468] == nil and n[2].ids[13463] == 3 and n[1].ids[13463] == 9, "...and off the map, with the lotus that was no lotus spot")
		local y, own = ns.Routes:Yield(13463)
		e.expect(own and y == 4, ("Herbs per pick since they doubled: %.1f"):format(y))
		e.expect(root.herbStats[2770].picks == 7, "Ore stays as it was")
		e.expect(root.routeCalib[map].passed == 60 and root.routeCalib[map].found == 30, "How often a stop has a herb is kept, but new runs soon outweigh it")
		e.expect(root.rareUp[13468].picks == 0 and root.liveSeen[map]["0.3000:0.3000"].empty == 2 and root.regrow == nil, "Lotus odds, found-empty marks and regrowth put right")
		e.expect(#root.ground[map].stuck == 0 and #root.ground[map].drops == 1, "False 'no way through' marks are gone, real drops stay")
		e.expect(e.chatHas("put right once: 10 of the 19 stops"), "Chat says so, once")
		PL:Repair()
		e.expect(#root.pickLog.list == 14 and root.before144 ~= nil, "Done once only")
		PL.Now = function() return at(24 * 40) end
		PL:Repair()
		e.expect(root.before144 == nil, "The copy goes after 30 days")
		PL.Now = function() return time() end
		-- Nothing saved yet (a new install): nothing to say.
		root.pickLog, root.nodes, root.repaired144 = nil, nil, nil
		PL:Repair()
		e.expect(root.repaired144 and ns.Errors:Count() == 0, "With nothing saved it does nothing, and no errors")
	end })

add({ key = "routeonespot", name = "Where to farm: one rich spot is no gold mine", group = "Gathering",
	desc = "A zone with a single Purple Lotus spot used to top the list: the loop took only the seconds of the pick, as if the herb grew back at once. A spot gives one herb a regrowth.",
	zone = TARREN,
	player = { level = 40, herbalism = 230 },
	script = function(e)
		W.providerDefs.TSM(true)
		local ns = ME()
		local R = ns.Routes
		local NAMES = { [501] = "Khadgar's Whisker", [502] = "Purple Lotus", [503] = "Liferoot", [506] = "Goldthorn", [510] = "Fadeleaf" }
		local seed = 11
		local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648 return seed / 2147483648 end
		local function coord(x, y) return math.floor(x * 10000) * 1000000 + math.floor(y * 10000) * 100 end
		local db = { [1434] = {}, [1443] = { [coord(0.5, 0.5)] = 502, [coord(0.505, 0.505)] = 502, [coord(0.495, 0.505)] = 502 } }
		local ids = { 501, 502, 503, 506, 510 }
		for i = 1, 70 do db[1434][coord(0.15 + rnd() * 0.7, 0.15 + rnd() * 0.7)] = ids[i % #ids + 1] end
		rawset(_G, "GatherMate2", { GetNameForNode = function(_, _, id) return NAMES[id] end })
		rawset(_G, "GatherMate2HerbDB", db)
		R:ToggleFarm()
		e.until_(function() return R.farm and not R.farm.busy end, 30)
		local by = {}
		for _, list in ipairs({ R:FarmPicks() }) do for _, z in ipairs(list) do by[z.map] = z end end
		local many, few = by[1434], by[1443]
		e.expect(many and many.gph > 0, "Stranglethorn with 70 spots is rated")
		e.expect(many and (not few or few.gph < many.gph * 0.6), ("Three spots side by side in Desolace: %s against %s an hour"):format(few and ns.Value.Money(few.gph) or "not offered", ns.Value.Money(many and many.gph or 0)))
		-- Standing on one spot: a herb a regrowth, not one every few seconds.
		ns.root.routeCalib = { [1443] = { passed = 40, found = 40 } }
		local T, copper = R:Numbers(1443, 0, 1000, 1)
		local respawn = (tonumber(ns.db.routes.respawnMinutes) or 5) * 60
		e.expect(math.abs(copper / T * respawn - 1000) < 1, ("One spot worth 10 silver brings %d copper a regrowth"):format(copper / T * respawn + 0.5))
		R:ToggleFarm()
		e.expect(ns.Errors:Count() == 0, "No errors")
	end })
