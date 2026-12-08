-- Mage Everything simulator: preparation scenarios (reminders, portal menu,
-- reagents, trainer list).
local SC = SIMSCENARIOS; local W, UI = SIMWORLD, SIMUI; local P = W.player; local add = SC.add
local TARREN = { "Hillsbrad Foothills", "Tarren Mill" }

-- The visible reminder buttons, by caption.
local function reminders()
	local out = {}
	for i = 1, 24 do
		local f = rawget(_G, "MageEverythingReminder" .. i)
		if f and f:IsVisible() and f.label:GetText() then out[f.label:GetText()] = f end
	end
	return out
end
local function hasPrefix(t, prefix)
	for label in pairs(t) do if label:sub(1, #prefix) == prefix then return label end end
end
local function names(list)
	local out = {}
	for _, x in ipairs(list) do out[#out + 1] = x.name end
	return table.concat(out, ", ")
end
local function setBags(list)
	P.bags = { [0] = {}, {}, {}, {}, {} }
	for _, b in ipairs(list) do W.addItem(b[1], b[2], true) end
	W.fire("BAG_UPDATE", 0)
	W.fire("BAG_UPDATE_DELAYED")
end
local VENDOR = { name = "Kayren Soothallow", vendor = { name = "Kayren Soothallow", items = { { id = 17031 }, { id = 17032 }, { id = 17056 } } } }

add({ key = "prepfaction", name = "Trainer list: faction read correctly", group = "Prep",
	desc = "The faction comes back hidden with a readable second value (the localised name, here 'Alliance'). Only the first value may be used, so no Alliance teleports appear for this Horde mage.",
	zone = TARREN,
	script = function(e)
		local ME = SIMAPI.ns
		e.wait(1)
		local real = rawget(_G, "UnitFactionGroup")
		rawset(_G, "UnitFactionGroup", function() return UI.Secret("Horde"), "Alliance" end)
		local missing = names(ME.Training:Missing())
		local at20 = table.concat(ME.Training:AtLevel(20), ", ")
		rawset(_G, "UnitFactionGroup", real)
		e.expect(not missing:find("Stormwind") and not missing:find("Ironforge"), "Missing spells: no Alliance teleports from the second value (" .. missing .. ")")
		e.expect(not at20:find("Stormwind") and not at20:find("Ironforge"), "Level 20 list: no Alliance teleports")
		local normal = table.concat(ME.Training:AtLevel(20), ", ")
		e.expect(normal:find("Orgrimmar") ~= nil, "With a readable faction the Horde teleports are listed (" .. normal .. ")")
	end })

add({ key = "preptome", name = "Arcane Brilliance comes from a tome", group = "Prep",
	desc = "Level 56 without Arcane Brilliance: it is not a trainer spell (the Tome of Arcane Brilliance drops in Dire Maul), so the trainer reminder must not wait for it.",
	zone = TARREN,
	player = { level = 56 },
	setup = function(e)
		P.known = P.known or {}
		P.known[23028] = false
	end,
	script = function(e)
		local ME = SIMAPI.ns
		ME.Spells:Rebuild()
		e.wait(1)
		local missing = names(ME.Training:Missing())
		e.expect(not missing:find("Arcane Brilliance"), "Not listed as a trainer spell (" .. missing .. ")")
		local books = ME.Training:Books()
		e.expect(#books == 1 and books[1].book == "Tome of Arcane Brilliance", "Listed as a book instead")
		e.expect(not table.concat(ME.Training:AtLevel(56), ", "):find("Brilliance"), "Not in the level 56 trainer list")
		W.fire("PLAYER_LEVEL_UP", 56)
		e.wait(2)
		e.expect(e.chatHas("Not at the trainer: Arcane Brilliance: from the Tome of Arcane Brilliance"), "Level-up says where it comes from")
	end })

add({ key = "preprestock", name = "Reagent restock without the newer vendor call", group = "Prep",
	desc = "Auto-buy on, one Rune of Teleportation. Without C_MerchantFrame.GetItemInfo the price comes from GetMerchantItemInfo; with no price at all nothing is bought.",
	zone = TARREN,
	settings = { reagents = { autoBuy = true } },
	player = { bags = { { 6948, 1 }, { 17031, 1 }, { 5350, 20 } } },
	script = function(e)
		local CM = rawget(_G, "C_MerchantFrame")
		local realInfo, realOld = CM.GetItemInfo, rawget(_G, "GetMerchantItemInfo")
		CM.GetItemInfo = nil
		rawset(_G, "GetMerchantItemInfo", function() return nil end)
		e.wait(1)
		local money = P.money
		e.talk(VENDOR)
		e.wait(1)
		e.expect(W.itemCount(17031) == 1 and P.money == money, "Price unknown: nothing bought")
		e.expect(e.chatHas("price unknown"), "Chat says why")
		W.closeMerchant()
		e.wait(1)
		rawset(_G, "GetMerchantItemInfo", realOld)
		e.talk(VENDOR)
		e.wait(1)
		e.expect(W.itemCount(17031) == 5, "Topped up to 5 runes using GetMerchantItemInfo")
		local cost = 4 * W.item(17031).buy + 10 * W.item(17056).buy -- runes and Light Feathers (Slow Fall)
		e.expect(cost > 0 and P.money == money - cost, ("Paid the real price (%d copper)"):format(money - P.money))
		e.expect(e.chatHas("Restocked 4 Rune of Teleportation") and not e.chatHas("for 0g 0s 0c"), "Chat shows the real cost")
		W.closeMerchant()
		CM.GetItemInfo = realInfo
	end })

add({ key = "prepportals", name = "Portal menu: runes and the on/off setting", group = "Prep",
	desc = "Level 40 with two Runes of Teleportation and no Rune of Portals: the menu shows the counts and greys out what cannot be cast. Turned off in the options, it closes and will not open.",
	zone = TARREN,
	player = { level = 40, bags = { { 6948, 1 }, { 17031, 2 }, { 5350, 20 } } },
	script = function(e)
		local ME = SIMAPI.ns
		e.wait(1)
		ME.Portals:Toggle()
		e.wait(0.5)
		e.expect(e.shown("MageEverythingPortals"), "Menu opens")
		local root = rawget(_G, "MageEverythingPortals")
		local text = root.runes:GetText() or ""
		e.expect(text:find("ffffff2|r teleport", 1, true) ~= nil and text:find("ff55550|r portal", 1, true) ~= nil, "Rune counts shown: 2 teleport, 0 portal (red)")
		local org = rawget(_G, "MageEverythingPortal1")
		e.expect(org and org.tp and org.po and not org.noTp and org.noPo, "Orgrimmar: teleport castable, portal greyed (no runes)")
		e.expect(org and not org.icon:IsDesaturated(), "Row stays in colour while the teleport can be cast")
		setBags({ { 6948, 1 }, { 5350, 20 } })
		e.wait(0.5)
		e.expect(org.noTp and org.icon:IsDesaturated() and select(1, org.text:GetTextColor()) < 0.6, "No runes at all: the row is greyed out")
		ME.db.portals.enabled = false
		ME.Portals:ApplySettings()
		e.wait(0.3)
		e.expect(not e.shown("MageEverythingPortals"), "Turned off: the menu closes")
		ME.Portals:Toggle()
		e.wait(0.3)
		e.expect(not e.shown("MageEverythingPortals") and e.chatHas("portal menu is turned off"), "...and will not open, saying why")
		ME.db.portals.enabled = true
		ME.Portals:Toggle()
		e.wait(0.3)
		e.expect(e.shown("MageEverythingPortals"), "Turned back on: opens again")
		W.addItem(17031, 3); W.addItem(17032, 1)
		W.fire("BAG_UPDATE_DELAYED")
		e.wait(0.5)
		e.expect(not org.noTp and not org.noPo and not org.icon:IsDesaturated(), "Runes back: the row is in colour again")
	end })

add({ key = "prepgems", name = "Mana gems: one of each", group = "Prep",
	desc = "Level 60 carrying only a Mana Agate: reminders for the Ruby, Citrine and Jade you know but do not carry.",
	zone = TARREN,
	player = { level = 60, bags = { { 6948, 1 }, { 5514, 1 }, { 8079, 20 }, { 22895, 20 } } },
	script = function(e)
		local ME = SIMAPI.ns
		e.wait(2)
		local r = reminders()
		e.expect(r.Ruby and r.Citrine and r.Jade, "Ruby, Citrine and Jade reminders")
		e.expect(not r.Agate and not r["Mana gem"], "No reminder for the Agate you carry")
		e.expect(r.Ruby and r.Ruby:GetAttribute("spell") == "Conjure Mana Ruby", "The Ruby button casts Conjure Mana Ruby")
		W.addItem(8008, 1); W.addItem(8007, 1)
		W.fire("BAG_UPDATE_DELAYED")
		e.wait(1)
		r = reminders()
		e.expect(r["Mana gem"] and not r.Ruby and not r.Citrine, "Only the Jade is left (shown as 'Mana gem')")
		ME.db.reminders.gemAll = false
		ME.Reminders:Update()
		e.expect(not reminders()["Mana gem"], "Old behaviour when turned off: no reminder while you carry any gem")
		ME.db.reminders.gemAll = true
	end })

add({ key = "prepwater", name = "Water and food: low stock, dungeons, old ranks", group = "Prep",
	desc = "Level 24 with 4 water: reminder below 10. In a dungeon or when the party asks, twice that. Water from an older rank asks for a fresh batch.",
	zone = TARREN,
	player = { bags = { { 6948, 1 }, { 2136, 4 }, { 1114, 20 } } },
	script = function(e)
		local ME = SIMAPI.ns
		e.wait(2)
		local r = reminders()
		e.expect(r["Water (4)"] ~= nil, "Low water (4 of 10): reminder shows with the count")
		e.expect(not hasPrefix(r, "Food") and not hasPrefix(r, "New "), "Enough food of the current rank: no food reminder")
		W.addItem(2136, 10)
		W.fire("BAG_UPDATE_DELAYED")
		e.wait(1)
		e.expect(not hasPrefix(reminders(), "Water"), "14 water: reminder gone")
		-- A party member asks for water.
		P.group = true
		local pr = W.addUnit({ name = "Holyfriend", hostile = false, isPlayer = true, class = "PRIEST", level = 24, dist = 8, angle = 0.4, kind = "player", reaction = 5, mana = 900 })
		pr.party = true
		W.setToken("party1", pr.guid)
		W.fire("GROUP_ROSTER_UPDATE")
		e.wait(1)
		e.expect(not hasPrefix(reminders(), "Water"), "In a group, nobody asking: still quiet")
		W.chatEvent("CHAT_MSG_PARTY", "could I get some water please?", "Holyfriend")
		e.wait(1)
		local b = reminders()["Water (14)"]
		e.expect(b ~= nil, "Party asks for water: reminder asks for more (14 of 20)")
		local tip = b and table.concat(b.tipLines or {}, " ") or ""
		e.expect(tip:find("Holyfriend asked for water") ~= nil, "Tooltip says who asked")
		-- Combat: nothing shows.
		local mob = SC.spawn("farmer", { dist = 20, angle = 0 })
		W.aggro(mob)
		e.wait(1)
		e.expect(not hasPrefix(reminders(), "Water"), "In combat: reminders hidden")
		W.damage(mob, mob.hp + 1)
		e.until_(function() return not P.combat end, 10)
		W.removeUnit(mob)
		W.removeUnit(pr)
		P.group = false
		W.fire("GROUP_ROSTER_UPDATE")
		-- Entering a dungeon short of water.
		W.setZone("Shadowfang Keep", "", { type = "party", name = "Shadowfang Keep", id = 33 })
		e.wait(3.5)
		e.expect(e.chatHas("You enter Shadowfang Keep with only 14 water"), "Entering a dungeon short: one line in chat")
		e.expect(reminders()["Water (14)"] ~= nil, "Inside, the reminder asks for 20")
		W.setZone("Hillsbrad Foothills", "Tarren Mill")
		e.wait(3)
		-- Old rank water only.
		setBags({ { 6948, 1 }, { 5350, 20 }, { 1114, 20 } })
		e.wait(1)
		local nw = reminders()["New water"]
		e.expect(nw ~= nil, "Water of an older rank: 'New water' reminder")
		e.expect(nw and table.concat(nw.tipLines or {}, " "):find("Rank 3") ~= nil, "Tooltip names the rank you can make now")
		e.expect(nw and nw:GetAttribute("spell") == "Conjure Water", "Clicking it conjures water")
	end })

add({ key = "prepevocate", name = "Evocation instead of drinking", group = "Prep",
	desc = "Low on mana with Evocation ready and nothing targeted: an Evocate reminder. Not with an enemy targeted, not in combat, not while it is on cooldown.",
	zone = TARREN,
	player = { bags = { { 6948, 1 }, { 2136, 20 }, { 1114, 20 } } },
	script = function(e)
		local ME = SIMAPI.ns
		P.mana = math.floor(P.manaMax * 0.05)
		W.fire("UNIT_POWER_UPDATE", "player", "MANA")
		W.fire("SPELL_UPDATE_USABLE")
		e.wait(1.5)
		local r = reminders()
		e.expect(r.Evocate ~= nil, "Low mana, Evocation ready: Evocate reminder")
		e.expect(r.Evocate and r.Evocate:GetAttribute("spell") == "Evocation", "Clicking it casts Evocation")
		local labels = {}
		for l in pairs(r) do labels[#labels + 1] = l end
		e.expect(r.Drink ~= nil, "The drink button stays as well (" .. table.concat(labels, ", ") .. ")")
		local mob = SC.spawn("farmer", { dist = 30, angle = 0 })
		e.target(mob)
		e.wait(1.5)
		e.expect(not reminders().Evocate, "Enemy targeted (about to fight): no Evocate")
		W.aggro(mob)
		e.wait(1)
		e.expect(not reminders().Evocate, "In combat: no Evocate")
		W.damage(mob, mob.hp + 1)
		e.until_(function() return not P.combat end, 10)
		W.target(nil)
		W.removeUnit(mob)
		P.mana = math.floor(P.manaMax * 0.05)
		e.wait(1.5)
		e.expect(reminders().Evocate ~= nil, "After the fight: back")
		e.castWait("Evocation")
		P.mana = math.floor(P.manaMax * 0.05)
		W.fire("SPELL_UPDATE_USABLE")
		e.wait(1.5)
		e.expect(not reminders().Evocate, "Evocation on cooldown: no Evocate")
	end })
