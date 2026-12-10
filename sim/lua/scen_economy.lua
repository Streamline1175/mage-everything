-- Mage Everything simulator: economy scenarios (junk, money text, XP
-- lines, bag verdicts, hidden loot text, repairs, mail, supplies, levels).
local SC = SIMSCENARIOS; local W, UI = SIMWORLD, SIMUI; local P = W.player; local add = SC.add

local TARREN = { "Hillsbrad Foothills", "Tarren Mill" }
local VENDOR = { name = "Kayren Soothallow", repair = true, items = { { id = 17031 }, { id = 17032 }, { id = 159 } } }
local GREYS = { { 6948, 1 }, { 4865, 4 }, { 7074, 6 }, { 17031, 1 }, { 5350, 10 } }

local function ME() return SIMAPI.ns end
local function greys()
	local n = 0
	for b = 0, 4 do for sl = 1, P.bagSize[b] do local x = P.bags[b][sl] if x and W.item(x.id).q == 0 then n = n + 1 end end end
	return n
end
-- Two screen rectangles touch (UI.Rect: left, top, right, bottom).
local function touch(a, b)
	if not (a and b) then return false end
	local ax1, ax2 = math.min(a[1], a[3]), math.max(a[1], a[3])
	local ay1, ay2 = math.min(a[2], a[4]), math.max(a[2], a[4])
	local bx1, bx2 = math.min(b[1], b[3]), math.max(b[1], b[3])
	local by1, by2 = math.min(b[2], b[4]), math.max(b[2], b[4])
	return ax1 < bx2 and bx1 < ax2 and ay1 < by2 and by1 < ay2
end
-- Items the sim's item list lacks.
local function extraItems()
	W.items[3385] = W.items[3385] or { name = "Lesser Mana Potion", q = 1, sell = 30, buy = 120, ilvl = 24, req = 14, stack = 5, inv = 0, icon = 134851, class = 0, sub = 1 }
	W.items[1251] = W.items[1251] or { name = "Linen Bandage", q = 1, sell = 10, buy = 40, ilvl = 5, req = 0, stack = 20, inv = 0, icon = 133685, class = 0, sub = 7 }
	-- A robe you are not old enough for: an upgrade at level 30.
	W.items[990001] = { name = "Robe of the Apprentice Test", q = 2, sell = 500, buy = 2500, ilvl = 33, req = 30, stack = 1, inv = 20, icon = 132666, class = 4, sub = 1 }
	for id, it in pairs(W.items) do it.id = it.id or id end
end

add({ key = "econjunk", name = "Sell junk button (auto-sell off)", group = "Town",
	desc = "Junk is not sold by itself any more (auto-sell off): a Sell junk button below the vendor window sells the greys in one click and says what it sold.",
	zone = TARREN,
	settings = { qol = { sellJunk = false, autoRepair = false } },
	player = { bags = GREYS },
	script = function(e)
		local before = P.money
		e.talk({ name = VENDOR.name, vendor = VENDOR })
		e.wait(1)
		e.expect(e.shown("MerchantFrame"), "Vendor window open")
		e.expect(greys() == 3, "Greys still in the bags: nothing sold without a click")
		e.expect(e.shown("MageEverythingSellJunk"), "Sell junk button shown")
		local ours, mf = UI.Rect(e.frame("MageEverythingSellJunk")), UI.Rect(e.frame("MerchantFrame"))
		e.expect(ours and not touch(ours, mf), "The button sits outside the vendor window (covers none of its buttons)")
		e.click("MageEverythingSellJunk")
		e.wait(1)
		e.expect(greys() == 0, "One click sold the greys")
		e.expect(e.chatHas("Sold 3 junk items for"), "Chat says what was sold and for how much")
		e.expect(P.money > before, "Gold went up")
		e.expect(W.itemCount(6948) == 1 and W.itemCount(17031) == 1, "Nothing else sold")
		e.click("MageEverythingSellJunk")
		e.wait(0.5)
		e.expect(not e.chatHas("scenario script error"), "A second click with nothing left is harmless")
	end })

add({ key = "econleatrix", name = "Sell junk with Leatrix Plus also selling", group = "Town",
	desc = "Leatrix Plus has its own junk selling on. By default Mage Everything still does it (and says so once); choose Leatrix Plus and ours stands down.",
	zone = TARREN,
	settings = { qol = { sellJunk = true, autoRepair = false } },
	player = { bags = GREYS },
	setup = function(e)
		rawset(_G, "LeaPlusDB", { AutoSellJunk = "On" })
		rawset(_G, "LeaPlusLC", {})
		-- The per-job choice as the default settings will have it.
		ME().db.providers = { prefer = {} }
	end,
	script = function(e)
		local Pv = ME().Providers
		e.expect(Pv:Other("sellJunk") == "Leatrix Plus", "Leatrix Plus is seen selling junk too")
		e.expect(Pv:Yield("sellJunk") == nil, "Mage Everything does it by default")
		local o = Pv:Overlaps()
		e.expect(#o == 1 and o[1].feature == "sellJunk" and o[1].prefer == "me", "Listed as an overlap, Mage Everything chosen")
		e.talk({ name = VENDOR.name, vendor = VENDOR })
		e.wait(1)
		e.expect(greys() == 0, "Our auto-sell sold the greys")
		e.expect(e.chatHas("Leatrix Plus also does selling junk"), "Says once who does it")
		e.expect(e.shown("MageEverythingSellJunk"), "Our button is shown")
		W.closeMerchant()
		e.wait(0.5)
		Pv:Prefer("sellJunk", "other")
		e.expect(Pv:Yield("sellJunk") == "Leatrix Plus", "Leatrix Plus chosen: ours yields")
		W.addItem(4865, 3, true)
		e.talk({ name = VENDOR.name, vendor = VENDOR })
		e.wait(1)
		e.expect(greys() == 1, "Ours stands down: the grey stays for Leatrix Plus")
		e.expect(not e.shown("MageEverythingSellJunk"), "Our button is hidden while Leatrix Plus does it")
		W.closeMerchant()
	end })

add({ key = "econmoney", name = "Money text: losses keep their sign", group = "Loot",
	desc = "A loss of 1g 50s reads -1g 50s (it used to read 50s 00c).",
	zone = TARREN,
	script = function(e)
		local V = ME().Value
		e.expect(V.Money(-15000) == "-1g 50s", "-1g 50s: " .. tostring(V.Money(-15000)))
		e.expect(V.Money(-50) == "-50c", "-50c: " .. tostring(V.Money(-50)))
		e.expect(V.Money(-250) == "-2s 50c", "-2s 50c: " .. tostring(V.Money(-250)))
		e.expect(V.Money(15000) == "1g 50s", "1g 50s unchanged")
		e.expect(tostring(V.Money(-15000, true)):sub(1, 1) == "-", "With coin icons too")
		e.wait(0.2)
	end })

add({ key = "econxpline", name = "XP lines: only kills count, rested only", group = "Progress",
	desc = "A quest or discovery line is not a kill; a group bonus is not taken off as if it were rested XP.",
	zone = TARREN,
	script = function(e)
		local s = ME().XPBar.Session()
		local kills = s.kills
		W.chatEvent("CHAT_MSG_COMBAT_XP_GAIN", "You gain 500 experience.")
		e.wait(0.2)
		e.expect(s.kills == kills, "A plain XP line is not counted as a kill")
		W.chatEvent("CHAT_MSG_COMBAT_XP_GAIN", "Hillsbrad Farmer dies, you gain 160 experience. (+10 exp group bonus)")
		e.wait(0.2)
		e.expect(s.kills == kills + 1, "The kill line counts once")
		e.expect(s.recent[#s.recent] == 160, "Group bonus kept as part of the kill: " .. tostring(s.recent[#s.recent]))
		W.chatEvent("CHAT_MSG_COMBAT_XP_GAIN", "Hillsbrad Farmer dies, you gain 300 experience. (+150 exp Rested bonus)")
		e.wait(0.2)
		e.expect(s.recent[#s.recent] == 150, "The rested part is taken off: " .. tostring(s.recent[#s.recent]))
	end })

add({ key = "econbags", name = "Future upgrade is kept, not vendored", group = "Loot",
	desc = "A robe you can wear at level 30 that the auction house prices near vendor: kept ('upgrade at level 30'), and the vendor pile leaves it.",
	zone = TARREN,
	setup = function(e)
		extraItems()
		W.addItem(990001, 1, true)
		W.addItem(4865, 2, true)
		-- Its auction price is barely above vendor, and it has stats to score.
		local tsm = rawget(_G, "TSM_API")
		local get = tsm.GetCustomPriceValue
		tsm.GetCustomPriceValue = function(src, s)
			if tostring(s):match("i:990001") then return src ~= "destroy" and 550 or nil end
			return get(src, s)
		end
		rawset(C_Item, "GetItemStats", function(link)
			if tostring(UI.reveal(link) or link):find("item:990001") then return { ITEM_MOD_INTELLECT_SHORT = 12, ITEM_MOD_STAMINA_SHORT = 6 } end
			return {}
		end)
	end,
	script = function(e)
		local B = ME().Bags
		local found
		for _, it in ipairs(B:Scan()) do if it.id == 990001 then found = it end end
		e.expect(found ~= nil, "The robe is scanned")
		e.expect(found and found.verdict == "Keep" and found.why == "upgrade at level 30", "Verdict: Keep, upgrade at level 30 (" .. tostring(found and found.verdict) .. ", " .. tostring(found and found.why) .. ")")
		e.talk({ name = VENDOR.name, vendor = VENDOR })
		e.wait(1)
		W.withHardware(function() B:SellPile() end)
		e.wait(0.5)
		e.expect(W.itemCount(990001) == 1, "Selling the vendor pile leaves the robe")
		W.closeMerchant()
	end })

add({ key = "econhidden", name = "Loot with hidden chat text", group = "Loot",
	desc = "Every restricted value is secret, chat text included: the loot and coin still reach the session totals (from the loot window), once each.",
	zone = TARREN,
	setup = function(e)
		e.SC.mob = SC.spawn("farmer", { dist = 4, angle = 0, hpNow = 1, loot = { { 2589, 2 }, { 4865, 1 } }, money = 140 })
	end,
	script = function(e)
		local L = ME().Loot
		local s = L.session
		local count, coin = s.count, s.coin
		W.mode.secrets = "strict"
		W.damage(e.SC.mob, 10)
		e.wait(1)
		e.loot(e.SC.mob)
		e.wait(2)
		e.expect(W.itemCount(2589) >= 2, "Looted")
		e.expect(L.session.count - count == 3, "Items counted once each from the loot window: " .. tostring(L.session.count - count))
		e.expect(L.session.coin - coin == 140, "Coin counted once: " .. tostring(L.session.coin - coin))
		-- Readable text again: the message counts, the slot is not added on top.
		W.mode.secrets = "off"
		local m2 = SC.spawn("farmer", { dist = 4, angle = 0.2, hpNow = 1, loot = { { 2589, 1 } }, money = 60 })
		count, coin = L.session.count, L.session.coin
		W.damage(m2, 10)
		e.wait(1)
		e.loot(m2)
		e.wait(2)
		e.expect(L.session.count - count == 1 and L.session.coin - coin == 60, "Readable messages: counted once, not twice")
	end })

add({ key = "econresume", name = "Session clock across a reload", group = "Loot",
	desc = "Fourteen minutes standing idle and then a reload: the idle stretch is not counted as play.",
	zone = TARREN,
	script = function(e)
		local L = ME().Loot
		local now = time()
		local old = { active = 0, resumed = now - 1800, seen = now - 30, lastAct = now - 30 - 840, idle = 0, coin = 0, items = 0, count = 0, kills = 0,
			sinceGreen = 0, drops = {}, events = {}, started = now - 1800 }
		e.expect(L.Resume(old), "The session carries on")
		local elapsed = L:Elapsed()
		-- 1770 s before the reload, of which 840 - 300 idle past the limit.
		e.expect(math.abs(elapsed - (1770 - 540)) <= 2, "Idle time before the reload left out: " .. tostring(elapsed))
		e.wait(0.2)
	end })

add({ key = "econrepair", name = "Repair bill after a run", group = "Progress",
	desc = "Opening a repair vendor without repairing records no bill; repairing records what was paid.",
	zone = TARREN,
	settings = { qol = { autoRepair = false, sellJunk = false } },
	setup = function(e)
		P.durability = 0.5
		local D = ME().Dungeon
		local now = time()
		D.lastRun = { name = "Shadowfang Keep", start = now - 1800, ended = now - 60, mine = 30000, coin = 0, party = {}, xp = 9000 }
	end,
	script = function(e)
		local D = ME().Dungeon
		e.talk({ name = VENDOR.name, vendor = VENDOR })
		e.wait(1.5)
		e.expect(D.lastRun.repair == nil, "No bill just for opening the vendor")
		local cost = GetRepairAllCost()
		W.withHardware(RepairAllItems)
		e.wait(1)
		e.expect(D.lastRun.repair == cost, ("The bill is what was paid (%s, recorded %s)"):format(tostring(cost), tostring(D.lastRun.repair)))
		e.expect(e.chatHas("Repair bill after Shadowfang Keep"), "Chat gives the net for the run")
		W.closeMerchant()
		e.wait(0.5)
		e.expect(D.lastRun.repair == cost, "Recorded once")
	end })

add({ key = "econmail", name = "Mailbox: Open all (with Postal there)", group = "Town",
	desc = "One click takes the gold and items from all mail except cash on delivery, noting auction sales. Postal's button is there too; ours moves so they never overlap.",
	zone = TARREN,
	setup = function(e)
		extraItems()
		-- The mailbox window and its API (the sim has none).
		local mf = CreateFrame("Frame", "MailFrame", UIParent)
		mf:SetSize(340, 420)
		mf:SetPoint("TOPLEFT", 60, -120)
		mf:Hide()
		local mail = {
			{ sender = "Auction House", subject = "Auction successful: Linen Cloth", money = 4200, invoice = { "seller", "Linen Cloth", 20 } },
			{ sender = "Friend", subject = "Bandages", money = 0, items = { { id = 1251, n = 5 } } },
			{ sender = "Shady", subject = "Pay me", money = 0, cod = 5000, items = { { id = 3385, n = 1 } } },
			{ sender = "Auction House", subject = "Auction successful: Wool Cloth", money = 9000, invoice = { "seller", "Wool Cloth", 20 } },
		}
		e.SC.mail = mail
		rawset(_G, "GetInboxNumItems", function() return #mail, #mail end)
		rawset(_G, "GetInboxHeaderInfo", function(i)
			local m = mail[i]
			if not m then return nil end
			local n = 0
			for _, it in ipairs(m.items or {}) do if it.n > 0 then n = n + 1 end end
			return nil, nil, m.sender, m.subject, m.money, m.cod or 0, 30, n > 0 and n or nil, true, false, false, true, false
		end)
		rawset(_G, "GetInboxItem", function(i, a)
			local it = mail[i] and mail[i].items and mail[i].items[a]
			if it and it.n > 0 then local d = W.item(it.id) return d.name, it.id, d.icon, it.n, d.q, true end
		end)
		rawset(_G, "GetInboxInvoiceInfo", function(i)
			local v = mail[i] and mail[i].invoice
			if v then return v[1], v[2], "Buyer", 0, 0, 0, 0, 0, 0, 0, v[3] end
		end)
		rawset(_G, "TakeInboxMoney", function(i)
			local m = mail[i]
			if m and m.money > 0 then local c = m.money m.money = 0 W.addMoney(c) W.fire("MAIL_INBOX_UPDATE") end
		end)
		rawset(_G, "TakeInboxItem", function(i, a)
			local it = mail[i] and mail[i].items and mail[i].items[a]
			if it and it.n > 0 and not ((mail[i].cod or 0) > 0) then W.addItem(it.id, it.n, true) it.n = 0 W.fire("MAIL_INBOX_UPDATE") end
		end)
		-- Postal's Open All button, put right where ours would go.
		local postal = CreateFrame("Button", "PostalOpenAllButton", mf)
		postal:SetSize(120, 25)
		postal:SetPoint("TOPRIGHT", mf, "BOTTOMRIGHT", -6, -3)
		ME().db.providers = { prefer = {} } -- the default settings to come
	end,
	script = function(e)
		local mf = e.frame("MailFrame")
		mf:Show()
		W.fire("MAIL_SHOW")
		e.wait(0.5)
		e.expect(e.shown("MageEverythingOpenMail"), "Open all button shown (Postal is there too)")
		local ours, postal = UI.Rect(e.frame("MageEverythingOpenMail")), UI.Rect(e.frame("PostalOpenAllButton"))
		e.expect(ours and postal and not touch(ours, postal), "Our button does not overlap Postal's")
		e.expect(ME().Providers:Other("openMail") ~= nil, "Postal's open-all is seen as an overlap")
		local before = P.money
		e.click("MageEverythingOpenMail")
		e.wait(4)
		e.expect(P.money - before == 13200, "Took the gold from both auction mails: " .. tostring(P.money - before))
		e.expect(W.itemCount(1251) == 5, "Took the items")
		e.expect(W.itemCount(3385) == 0, "Left the cash-on-delivery mail alone")
		e.expect(e.chatHas("Took 1g 32s and 5 items from your mail"), "Says what it took")
		e.expect(e.chatHas("Left 1 mail with cash on delivery"), "Says what it left")
		local s = ME().Mailbox:Sales(7)
		e.expect(s.count == 2 and s.total == 13200, "Auction sales noted: " .. tostring(s.count) .. ", " .. tostring(s.total))
		W.fire("MAIL_CLOSED")
		mf:Hide()
		e.wait(0.3)
		e.expect(not e.shown("MageEverythingOpenMail"), "Button gone with the mailbox")
	end })

add({ key = "econsupply", name = "Supplies, hearthstone, repair cost, zones", group = "Town",
	desc = "Mana potion count and a gentle low warning, the hearthstone line, the repair cost in the durability warning, and zones split by level.",
	zone = TARREN,
	settings = { qol = { autoRepair = false, sellJunk = false } },
	setup = function(e)
		extraItems()
		W.addItem(3385, 3, true)
		W.addItem(1251, 6, true)
		W.addItem(6948, 1, true)
		rawset(_G, "GetBindLocation", function() return "Tarren Mill" end)
		P.durability = 0.15
	end,
	script = function(e)
		local X = ME().Extras
		e.wait(1)
		e.expect(tostring(X:SuppliesText()):find("3 mana potions"), "Counts mana potions: " .. tostring(X:SuppliesText()))
		e.expect(tostring(X:SuppliesText()):find("6 bandages"), "Counts bandages")
		e.wait(3)
		W.removeItem(3385, 2)
		e.wait(3)
		e.expect(e.chatHas("Running low: 1 mana potion left"), "A gentle note when mana potions run low")
		e.expect(X:HearthText() == "ready (Tarren Mill)", "Hearthstone: " .. tostring(X:HearthText()))
		-- A repair vendor teaches what a point of durability costs.
		e.talk({ name = VENDOR.name, vendor = VENDOR })
		e.wait(1)
		local exact = GetRepairAllCost()
		e.expect(tostring(X:RepairText()):find("repair " .. ME().Value.Money(exact), 1, true), "Exact cost at the vendor: " .. tostring(X:RepairText()))
		W.closeMerchant()
		e.wait(0.5)
		e.expect(tostring(X:RepairText()):find("repair about", 1, true), "Estimated away from a vendor: " .. tostring(X:RepairText()))
		W.fire("UPDATE_INVENTORY_DURABILITY")
		e.wait(0.5)
		-- Zones split by level band.
		ME():Fire("LOOT_VALUE", 1234)
		local band = ME().Farm.Data().zoneBands["21-25"]
		e.expect(band and band["Hillsbrad Foothills"] and band["Hillsbrad Foothills"].v == 1234, "Loot filed under the zone at levels 21-25")
		e.expect(ME().Ledger.BandKey(33) == "31-35", "Level 33 is in the 31-35 band")
	end })

add({ key = "econlevel", name = "Level history, rested plan, quest XP", group = "Progress",
	desc = "Levelling up records how long the level took; rested planning while resting; finished quests that would level you up are pointed out.",
	zone = TARREN,
	player = { level = 25 },
	setup = function(e)
		P.xp = W.xpMax() - 50
		e.SC.mob = SC.spawn("lion", { dist = 20, angle = 0, hpNow = 120 })
	end,
	script = function(e)
		local F = ME().XPFeed
		local levels = ME().root.levels[ME().charKey]
		-- As if level 25 had been played from its start for 50 minutes.
		levels[25].partial = nil
		levels[25].played = 3000
		e.fight(e.SC.mob, { "Fire Blast", "Frostbolt" })
		e.wait(1)
		e.expect(P.level == 26, "Reached level 26")
		local r = F:Level(25)
		e.expect(r and r.finished, "Level 25 recorded as finished")
		local line = F:LevelLine(25)
		e.expect(line and line:find("Level 25 took 50m") and line:find("XP/h"), "Level line: " .. tostring(line))
		-- Quest log: a finished quest worth more than what is left of the level.
		P.xp = W.xpMax() - 100
		P.quests[9003] = { have = 10, need = 10, complete = true }
		W.fire("QUEST_LOG_UPDATE")
		e.wait(4)
		e.expect(e.chatHas("Handing in your finished quests levels you up"), "Points out that the quests level you up")
		-- Resting at an inn.
		W.zone.resting = true
		W.fire("PLAYER_UPDATE_RESTING")
		e.wait(0.5)
		local rested, cap, toFull = ME().XPBar.RestedPlan()
		e.expect(rested and cap and toFull > 0, "Rested plan: time to full rested")
		e.expect(e.chatHas("You are resting"), "A note on arriving at an inn")
		ME().XPBar:Tooltip()
		GameTooltip:Hide()
		-- The saved XP log is capped; older gains are summed by level.
		local list = F:Entries()
		for i = 1, 1200 do list[#list + 1] = { amount = 10, kind = "kill", label = "Old", level = 20, when = 0 } end
		W.gainXP(20, "Forest Moss Creeper")
		e.wait(1)
		e.expect(#F:Entries() <= 1000, "XP log capped at 1000: " .. tostring(#F:Entries()))
		e.expect(F:Summary()[20] and F:Summary()[20].n > 0, "Older gains kept as a summary per level")
	end })

add({ key = "econcvars", name = "Node icon settings: set once, not fought over", group = "Gathering",
	desc = "With herb and ore icons on, the game's interact settings are set once; when something else changes one afterwards it is left alone and noted for /mage diag.",
	zone = TARREN,
	player = { herbalism = 120 },
	settings = { qol = { nodeIcons = true } },
	script = function(e)
		local Q = ME().QoL
		Q:ApplyNodeIcons()
		e.wait(1.5)
		e.expect(tostring(C_CVar.GetCVar("SoftTargetIconGameObject")) == "1", "Icons switched on")
		-- Another addon (or the game's options) changes the range.
		C_CVar.SetCVar("SoftTargetInteractRange", "35")
		W.fire("CVAR_UPDATE", "SoftTargetInteractRange", "35")
		e.wait(2)
		Q:ApplySettings()
		e.wait(0.5)
		e.expect(tostring(C_CVar.GetCVar("SoftTargetInteractRange")) == "35", "The outside change is left as it is")
		e.expect(Q:NodeCVarReport():find("changed by something else", 1, true), "Noted for /mage diag")
		Q:ApplyNodeIcons(true)
		e.expect(tostring(C_CVar.GetCVar("SoftTargetInteractRange")) == "20", "/mage herbicons sets ours again")
		ME().db.qol.nodeIcons = false
		Q:ApplyNodeIcons()
		e.expect(ME().db.qol.savedNodeCVars == nil, "Turning it off puts the old values back")
	end })

add({ key = "econsoftpause", name = "Node icons pause where NPCs would be soft-targeted", group = "Gathering",
	desc = "The game's interact system that marks herbs also makes the nearest NPC your soft target (not on the target frame, not cleared by Escape). So the add-on's interact settings are on only out gathering: in a rest area (a town or flight master), an instance, on a flight or without Herbalism or Mining your own settings come back, and the all-around arc is used only while you follow a route.",
	zone = TARREN,
	player = { herbalism = 120 },
	settings = { qol = { nodeIcons = true } },
	script = function(e)
		local ME = ME()
		local Q = ME.QoL
		C_CVar.SetCVar("softTargetInteract", "1")
		ME.db.qol.savedNodeCVars = nil
		W.zone.resting = false
		Q:ApplyNodeIcons(true)
		e.expect(C_CVar.GetCVar("softTargetInteract") == "3" and C_CVar.GetCVar("SoftTargetIconGameObject") == "1", "Out in the world with Herbalism: interact icons on")
		e.expect(C_CVar.GetCVar("SoftTargetInteractArc") == "0", "...with your own arc while no route is followed (front only)")
		-- Saved by an older version: no arc kept, and ours (all around) left set.
		C_CVar.SetCVar("SoftTargetInteractArc", "2")
		ME.db.qol.savedNodeCVars.SoftTargetInteractArc = nil
		Q:ApplyNodeIcons(true)
		e.expect(C_CVar.GetCVar("SoftTargetInteractArc") == "0", "A left-over all-around arc from an older version is put back to the game's default")
		-- Landing at a flight master in town.
		W.zone.resting = true
		W.fire("PLAYER_UPDATE_RESTING")
		e.wait(0.5)
		e.expect(C_CVar.GetCVar("softTargetInteract") == "1" and C_CVar.GetCVar("SoftTargetIconInteract") == "0", "In a rest area your own settings are back: NPCs are not soft-targeted")
		e.expect(Q:NodeCVarReport():find("paused: in a rest area", 1, true), "/mage diag says it is paused and why")
		W.zone.resting = false
		W.fire("PLAYER_UPDATE_RESTING")
		e.wait(0.5)
		e.expect(C_CVar.GetCVar("softTargetInteract") == "3", "Out of town again: on")
		-- On a flight.
		P.onTaxi = { arrive = W.now + 3600 }
		e.wait(2.5)
		e.expect(C_CVar.GetCVar("softTargetInteract") == "1", "On a flight: paused")
		P.onTaxi = nil
		e.wait(2.5)
		e.expect(C_CVar.GetCVar("softTargetInteract") == "3", "Landed out in the world: on again")
		-- Everywhere, by choice.
		ME.db.qol.nodeIconsEverywhere = true
		W.zone.resting = true
		Q:ApplyNodeIcons()
		e.expect(C_CVar.GetCVar("softTargetInteract") == "3", "With 'everywhere' ticked it stays on in town")
		ME.db.qol.nodeIconsEverywhere = false
		Q:ApplyNodeIcons()
		e.expect(C_CVar.GetCVar("softTargetInteract") == "1", "...and pauses again when unticked")
		W.zone.resting = false
		ME.db.qol.nodeIcons = false
		Q:ApplyNodeIcons()
		e.expect(C_CVar.GetCVar("softTargetInteract") == "1" and ME.db.qol.savedNodeCVars == nil, "Option off: your settings for good")
	end })
