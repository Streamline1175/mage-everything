-- Class Everything simulator: the session clock, laps, records, net worth,
-- rested XP and what counts as a mob (December 2026 review).
local SC = SIMSCENARIOS; local W, UI = SIMWORLD, SIMUI; local P = W.player; local add = SC.add
local TARREN = { "Hillsbrad Foothills", "Tarren Mill" }

local function ME() return SIMAPI.ns end
local function near(a, b, by) return type(a) == "number" and math.abs(a - b) <= (by or 0.5) end
local function tipText()
	local tip = ""
	for i = 1, GameTooltip:NumLines() do
		local l, r = rawget(_G, "GameTooltipTextLeft" .. i), rawget(_G, "GameTooltipTextRight" .. i)
		tip = tip .. (l and l:GetText() or "") .. " " .. (r and r:IsShown() and r:GetText() or "") .. "\n"
	end
	return tip
end
-- A clock on the wall that can be put forward (hours in a test of seconds).
local function wallClock()
	local real, off = time, 0
	rawset(_G, "time", function(t) if t then return real(t) end return real() + off end)
	return function(seconds) off = off + seconds end
end
local function gold(copper) W.addMoney(copper or 10000, "loot") end
local function travel(name) W.zone.name = name W.fire("ZONE_CHANGED_NEW_AREA") end

---------------------------------------------------------------------------
add({ key = "lootclock", name = "Session clock: breaks, pauses, records", group = "Loot",
	desc = "A break at the keyboard is not a slow spell: the last 15 minutes are 15 minutes of play, so there is no 'Pace dropping' when you come back (a real slow spell still is one). Pausing after standing idle, or getting a kill while paused, leaves the session's length as it was. A finished session is saved without the hour you stood about at its end, and only one of 20 minutes or longer can be your best.",
	zone = TARREN,
	script = function(e)
		local L, I = ME().Loot, ME().Insights
		local skip = wallClock()
		L:NewSession()
		gold()
		for _ = 1, 35 do skip(60) gold() end
		e.expect(near(L:Elapsed(), 2100, 3), ("35 minutes played (%d s)"):format(L:Elapsed()))
		e.expect(near(L:Pace(900), 60 * 10000, 50000), ("About 60g an hour lately (%s)"):format(ME().Value.Money(L:Pace(900))))
		skip(2400)
		gold()
		e.expect(near(L:Elapsed(), 2400, 3), ("Of a 40-minute break the first five minutes count (%d s)"):format(L:Elapsed()))
		e.expect(L:Pace(900) > L:PerHour() * 0.6, ("Back from the break: the last 15 minutes of play are no slow spell (%s against %s)"):format(ME().Value.Money(L:Pace(900)), ME().Value.Money(L:PerHour())))
		I.Check()
		e.expect(not e.chatHas("in the last 15 minutes"), "No 'pace dropping' because of the break")
		for _ = 1, 16 do skip(60) gold(10) end
		I.Check()
		e.expect(e.chatHas("in the last 15 minutes"), "A real slow spell is still pointed out")
		-- Idle, then paused.
		L:NewSession()
		gold() skip(60) gold()
		skip(600)
		local before = L:Elapsed()
		L:SetPaused(true)
		skip(600)
		e.expect(near(L:Elapsed(), before, 2), "Paused: the clock stands still")
		L:SetPaused(false)
		e.expect(near(L:Elapsed(), before, 2), ("Resumed: the idle minutes before the pause stay left out (%d s, was %d s)"):format(L:Elapsed(), before))
		-- A kill while paused.
		local mob = SC.spawn("farmer", { dist = 4, angle = 0, hpNow = 1, money = 0, loot = {} })
		before = L:Elapsed()
		L:SetPaused(true)
		skip(900)
		W.damage(mob, 10)
		e.wait(1)
		L:SetPaused(false)
		e.expect(near(L:Elapsed(), before, 3), ("A kill while paused does not take the pause off twice (%d s, was %d s)"):format(L:Elapsed(), before))
		-- Finished sessions.
		local now, r = time(), I.Records()
		local function done(t)
			t.active, t.idle, t.items, t.count, t.kills, t.seen = 0, 0, 0, 0, 0, now
			I:Archive(L.Ensure(t))
		end
		r.bestSession = { perHour = 500000, secs = 3000, at = now }
		done({ resumed = now - 5400, lastAct = now - 3600, coin = 350000 })
		local last = r.sessions[#r.sessions]
		e.expect(last and last.secs == 2100, ("90 minutes logged in, the last hour idle: saved as 35 minutes of play (%s s)"):format(tostring(last and last.secs)))
		done({ resumed = now - 700, lastAct = now, coin = 900000 })
		e.expect(r.bestSession.secs ~= 700, "A session of 12 minutes is not your best one")
		r.bestSession = { perHour = 99999999, secs = 700, at = now }
		r = I.Records()
		e.expect(r.bestSession and r.bestSession.secs == 2100, "A best session saved from 12 minutes by an older version gives way to the best real one")
	end })

add({ key = "lootlaps", name = "Laps follow you to the next zone", group = "Loot",
	desc = "Passing through a zone in under two minutes does not leave the next lap named after it, so its record lands on the zone you really farm. A flight over several zones makes no empty laps. With laps by hand, one lap over two zones sets no record for either.",
	zone = TARREN,
	script = function(e)
		local L, I = ME().Loot, ME().Insights
		local skip = wallClock()
		local zones = I.Records().zones
		wipe(zones)
		L:NewSession()
		local s = L.session
		I:Lap(nil, true)
		skip(60) gold()
		travel("Arathi Highlands")
		e.expect(I:CurrentLap(s).name == "Arathi Highlands", "A minute in Hillsbrad, then Arathi: the lap is Arathi's (" .. tostring(I:CurrentLap(s).name) .. ")")
		for _ = 1, 16 do skip(60) gold() end
		I.Check()
		e.expect(zones["Arathi Highlands"] ~= nil and zones["Hillsbrad Foothills"] == nil, "The record of 16 minutes there is Arathi's")
		-- A flight.
		travel("Wetlands")
		e.expect(#s.laps == 1 and s.laps[1].name == "Arathi Highlands", "Leaving closes Arathi's lap")
		for _, z in ipairs({ "Loch Modan", "Searing Gorge", "Burning Steppes" }) do skip(140) travel(z) end
		e.expect(#s.laps == 1, ("Flying over makes no empty laps (%d)"):format(#s.laps))
		-- Laps by hand.
		ME().db.loot.lapOnZone = false
		wipe(zones)
		I:Lap("mine", true)
		for _ = 1, 10 do skip(60) gold() end
		travel("Un'Goro Crater")
		for _ = 1, 10 do skip(60) gold() end
		I.Check()
		e.expect(next(zones) == nil, "One lap over two zones is no record for either")
	end })

add({ key = "lootworth", name = "Net worth around a bank visit", group = "Loot",
	desc = "What you move between bags and bank counts once: the bank is counted again on every move, up to the moment you close it. All nine of this client's bank containers count. Two bag changes within ten seconds: the second one is counted too, a moment later.",
	zone = TARREN,
	script = function(e)
		W.items[3821] = W.items[3821] or { id = 3821, name = "Goldthorn", icon = 134200, q = 1, sell = 100, buy = 400, stack = 20, inv = 0, class = 7, sub = 9 }
		for b = 6, 14 do P.bagSize[b], P.bags[b] = 16, {} end
		local function worth() return ME().root.worth[ME().charKey] end
		local function total() local w = worth() return (w.bags or 0) + (w.bank or 0) end
		local empty = worth().bags or 0
		W.addItem(3821, 20)
		e.wait(1)
		W.addItem(3821, 20)
		e.wait(13)
		local full = worth().bags
		local each = (full - empty) / 40
		e.expect(each > 0 and near(full, empty + 40 * each) and each >= 100, ("Both stacks counted, the second within ten seconds of the first (%s)"):format(ME().Value.Money(full)))
		local one = ME().Bags:Worth()
		e.expect(near(full, one, 1), "Bags are worth what they hold: " .. tostring(full) .. " / " .. tostring(one))
		-- To the bank: into the first container and into the last.
		W.fire("BANKFRAME_OPENED")
		e.wait(1)
		e.expect(near(total(), full, 1), "Bank open and empty: the same total")
		local moved = 0
		for b = 0, 4 do for sl = 1, P.bagSize[b] do
			local x = P.bags[b][sl]
			if x and x.id == 3821 then
				P.bags[moved == 0 and 6 or 14][1], P.bags[b][sl] = x, nil
				moved = moved + 1
				W.fire("BAG_UPDATE_DELAYED")
				e.wait(0.2)
			end
		end end
		W.fire("BANKFRAME_CLOSED")
		e.wait(1)
		e.expect(moved == 2 and near(worth().bank or 0, full - empty, 1), ("Both stacks are in the bank's worth, the one in the last bank bag too (%s)"):format(ME().Value.Money(worth().bank or 0)))
		e.expect(near(total(), full, 1), ("Moving them changes nothing in your net worth (%s, was %s)"):format(ME().Value.Money(total()), ME().Value.Money(full)))
		-- And out again, closing at once.
		W.fire("BANKFRAME_OPENED")
		e.wait(1)
		P.bags[1][5], P.bags[6][1] = P.bags[6][1], nil
		W.fire("BAG_UPDATE_DELAYED")
		e.wait(0.7)
		W.fire("BANKFRAME_CLOSED")
		e.wait(1)
		e.expect(near(total(), full, 1), ("Taking one back out: still the same (%s)"):format(ME().Value.Money(total())))
	end })

add({ key = "lootnomob", name = "Herbs are not mobs; hidden corpses are not one", group = "Loot",
	desc = "A herb you loot is not listed among your mobs, whatever name the game gives its node (herbs an older version filed there are taken out). When the game hides which corpse a loot window belongs to, each one still counts as its own, coin included, and a herb is not credited to the mob you killed before it.",
	zone = TARREN,
	script = function(e)
		W.mode.secrets = "off"
		local F = ME().Farm
		local mobs = F.Data().mobs
		local function listed(name) for _, m in ipairs(F:Ranking(nil, 1)) do if m.name == name then return true end end return false end
		-- Filed by an older version.
		mobs["Peacebloom"] = { k = 0, l = 12, e = 0, c = 0, v = 9000, x = 0, xk = 0, t = 0, tk = 0, items = {}, zone = "Durotar", seen = time() }
		mobs["Old Crocolisk"] = { k = 9, l = 7, e = 0, c = 900, v = 100, x = 90, xk = 9, t = 80, tk = 9, items = {}, zone = "Durotar", seen = time() }
		F:OnLogin()
		e.expect(not listed("Peacebloom") and listed("Old Crocolisk"), "A herb filed as a mob earlier is off the list, the mob stays")
		-- A node looted now, known by name.
		local node = W.addUnit({ name = "Kingsblood", kind = "node", node = "herb", herb = 3356, hostile = false, dist = 4, angle = 0 })
		W.setToken("softinteract", node.guid)
		node.alive, node.lootable, node.loot = false, true, { { 3356, 2 } }
		local by = ME().Loot.session.bySource
		local herbs, chests = by.Herbs or 0, by["Chests and objects"] or 0
		W.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-gather", 11993)
		W.openLoot(node)
		e.wait(1)
		e.expect(W.itemCount(3356) == 2 and mobs["Kingsblood"] ~= nil, "Kingsblood looted")
		e.expect((by.Herbs or 0) > herbs and (by["Chests and objects"] or 0) == chests, "Its value is filed under Herbs, not under chests")
		e.expect(not listed("Kingsblood"), "It is not one of your mobs")
		W.setToken("softinteract", nil)
		-- Two corpses whose identity is hidden.
		local function sums()
			local l, c = 0, 0
			for _, m in pairs(mobs) do if not m.obj then l, c = l + m.l, c + m.c end end
			return l, c
		end
		local l0, c0 = sums()
		local seen0 = #F.recent
		local source = GetLootSourceInfo
		rawset(_G, "GetLootSourceInfo", function() return nil end)
		for i = 1, 2 do
			local mob = SC.spawn("farmer", { dist = 4, angle = 0.2 * i, hpNow = 1, loot = { { 2589, 1 } }, money = 100 })
			W.damage(mob, 10)
			e.wait(1)
			e.loot(mob)
			e.wait(1)
		end
		rawset(_G, "GetLootSourceInfo", source)
		local l1, c1 = sums()
		e.expect(#F.recent - seen0 == 2 and l1 - l0 == 2, ("Two corpses are two (%d listed, %d looted)"):format(#F.recent - seen0, l1 - l0))
		e.expect(near(c1 - c0, 200, 1), ("Their coin is counted: 200c (%s)"):format(tostring(c1 - c0)))
		-- A herb picked right after a kill, its owner hidden.
		local mob = SC.spawn("farmer", { dist = 4, angle = 0.3, hpNow = 1, loot = {}, money = 0 })
		W.damage(mob, 10)
		e.wait(1)
		local v = mobs[mob.name] and mobs[mob.name].v or 0
		rawset(_G, "GetLootSourceInfo", function() return nil end)
		W.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-gather", 2366)
		local herb = W.addUnit({ name = "Kingsblood", kind = "node", node = "herb", herb = 3356, hostile = false, dist = 4, angle = 0 })
		herb.alive, herb.lootable, herb.loot = false, true, { { 3356, 3 } }
		W.openLoot(herb)
		e.wait(1)
		local after = mobs[mob.name] and mobs[mob.name].v or 0
		e.expect(W.itemCount(3356) == 5 and after == v, ("A herb picked after a kill is not that mob's loot (%d herbs, %s; %s before, %s after)"):format(W.itemCount(3356), mob.name, tostring(v), tostring(after)))
	end })

add({ key = "loot60", name = "Farming at level 60: gold only", group = "Loot",
	desc = "At the level cap nothing gives XP, so grey mobs are no news: no notes about it, and 'What to farm' lists your mobs by gold alone. While levelling it stays as it was.",
	zone = TARREN,
	player = { level = 60 },
	script = function(e)
		local F, I = ME().Farm, ME().Insights
		local mobs = F.Data().mobs
		wipe(mobs)
		local function mob(name, lvl, zone, coin)
			mobs[name] = { k = 20, l = 20, e = 0, c = coin, v = 0, x = 0, xk = 0, t = 400, tk = 20, items = {}, lvl = lvl, zone = zone, seen = time() }
		end
		mob("Dust Stormer", 55, "Silithus", 300000)
		mob("Hillsbrad Councilman", 25, "Hillsbrad Foothills", 900000)
		F.last = { name = "Hillsbrad Councilman", coin = 0, value = 0 }
		local function rows()
			local out, text = {}, ""
			I:Rows(out, {})
			local on
			for _, r in ipairs(out) do
				if tostring(r[1]):find("What to farm", 1, true) then on = true end
				if on then text = text .. tostring(r[1]) .. " " .. tostring(r[2]) .. "\n" end
			end
			return text
		end
		e.expect(I:GreyNote() == nil, "No note that a mob gives no XP")
		local text = rows()
		local a, b = text:find("Hillsbrad Councilman", 1, true), text:find("Dust Stormer", 1, true)
		e.expect(a and b and a < b, "Both mobs listed, the one with more gold first")
		e.expect(not text:find("grey at", 1, true) and not text:find("no XP", 1, true), "Nothing about XP: " .. text:gsub("\n", " / "))
		-- Still levelling.
		P.level = 50
		e.expect(I:GreyNote() ~= nil, "At 50 the note is there")
		text = rows()
		e.expect(text:find("Best for gold alone", 1, true) ~= nil and text:find("grey at", 1, true) ~= nil, "And the list tells XP mobs from gold mobs")
		P.level = 60
	end })

add({ key = "lootbags", name = "Bags full: spell reagents are left alone", group = "Loot",
	desc = "The game files runes, Arcane Powder and Light Feathers as plain goods with a vendor price. They are for your spells: kept, not offered for destroying when the bags are full, not sold with the vendor pile. The same for mana gems.",
	zone = TARREN,
	player = { level = 51 },
	script = function(e)
		for id, name in pairs({ [17056] = "Light Feather", [17020] = "Arcane Powder", [17031] = "Rune of Teleportation" }) do
			W.items[id] = { id = id, name = name, icon = 132916, q = 1, sell = id == 17056 and 6 or 250, buy = 1000, stack = 20, inv = 0, class = 15, sub = 1 }
		end
		W.items[990101] = { id = 990101, name = "Plain Lamp", icon = 134237, q = 1, sell = 900, buy = 3600, stack = 1, inv = 0, class = 15, sub = 4 }
		for b = 0, 4 do wipe(P.bags[b]) end
		W.addItem(17056, 3) W.addItem(17020, 2) W.addItem(17031, 4) W.addItem(8007, 1) W.addItem(990101, 1)
		e.wait(1)
		local verdicts = {}
		for _, it in ipairs(ME().Bags:Scan()) do verdicts[it.id] = it.verdict end
		for _, id in ipairs({ 17056, 17020, 17031, 8007 }) do
			e.expect(verdicts[id] == "Keep", ("%s: Keep (%s)"):format(W.item(id).name, tostring(verdicts[id])))
		end
		local it = ME().Extras:Cheapest()
		e.expect(it and it.id == 990101, "Offered when the bags are full: the lamp, dear as it is (" .. tostring(it and W.item(it.id).name) .. ")")
	end })

add({ key = "lootforget", name = "Forget mob data: asks first, can be undone", group = "Loot",
	desc = "The button in the loot window's mob list used to empty weeks of drop data in one click. It asks first now, and Undo brings it back.",
	zone = TARREN,
	script = function(e)
		local F = ME().Farm
		F.Data().mobs["Old Crocolisk"] = { k = 9, l = 7, e = 0, c = 900, v = 100, x = 90, xk = 9, t = 80, tk = 9, items = {}, zone = "Durotar", seen = time() }
		ME().LootWindow:Toggle()
		e.wait(0.5)
		local win = e.frame("ClassEverythingLootWindow")
		UI.Click(win.resetBtn, "LeftButton", false)
		e.wait(0.3)
		e.expect(F.Data().mobs["Old Crocolisk"] ~= nil, "Nothing is gone on the first click")
		e.expect(e.shown("ClassEverythingConfirm"), "It asks")
		local box = e.frame("ClassEverythingConfirm")
		UI.Click(box.yes, "LeftButton", false)
		e.wait(0.3)
		e.expect(next(F.Data().mobs) == nil, "Yes: forgotten")
		UI.Click(box.yes, "LeftButton", false)
		e.wait(0.3)
		e.expect(F.Data().mobs["Old Crocolisk"] ~= nil, "Undo: back again")
		ME().LootWindow:Toggle()
	end })

---------------------------------------------------------------------------
add({ key = "xprested", name = "Rested XP lasts half as many kills", group = "Progress",
	desc = "The rested pool is the stretch of the bar you fill at the double rate (the game marks its end on its own bar): a kill worth 100 gives 200 and takes 200 out of it. So 1,400 rested XP last seven kills, not fourteen, and the kills to the next level count accordingly.",
	zone = TARREN,
	player = { level = 44 },
	script = function(e)
		local X = ME().XPBar
		P.rested, P.xp = 2000, 1000
		for _ = 1, 3 do W.gainXP(100, "Hillsbrad Farmer") e.wait(0.1) end
		e.expect(P.rested == 1400 and P.xp == 1600, "Three kills of 100: 600 XP, 600 of the pool")
		local _, _, _, kills = X.RestedPlan()
		e.expect(kills == 7, "1,400 rested XP last seven kills (" .. tostring(kills) .. ")")
		local n = 0
		while P.rested > 0 and n < 50 do W.gainXP(100, "Hillsbrad Farmer") n = n + 1 end
		e.expect(n == 7, "And seven it is (" .. n .. ")")
		-- 1,500 XP to the level with 1,000 rested: five kills of 200, five of 100.
		P.rested, P.xp = 1000, W.xpMax() - 1500
		W.fire("PLAYER_XP_UPDATE", "player")
		X:Tooltip()
		local tip = tipText()
		GameTooltip:Hide()
		e.expect(tip:find("~10", 1, true) ~= nil, "Ten kills to the level: " .. tostring(tip:match("Kills to level[^\n]*")))
	end })

add({ key = "xpquest", name = "Quest XP is logged once, the next kill as a kill", group = "Progress",
	desc = "The game reports a quest's XP by name and again as a plain 'You gain N experience' line. The log keeps one line for it, and the leftover is not pinned on the mob you kill next. The same for discovering a place.",
	zone = TARREN,
	player = { level = 44 },
	script = function(e)
		local F = ME().XPFeed
		local list = F:Entries()
		P.rested, P.xp = 0, 1000
		W.fire("PLAYER_XP_UPDATE", "player")
		e.wait(1)
		local n = #list
		W.fire("QUEST_TURNED_IN", 9003, 1150, 0)
		W.chatEvent("CHAT_MSG_SYSTEM", "Experience gained: 1150.")
		W.gainXP(1150)
		e.wait(1)
		W.gainXP(300, "Hillsbrad Farmer")
		e.wait(1)
		e.expect(#list - n == 2, ("One line for the quest, one for the kill (%d)"):format(#list - n))
		local q, k = list[n + 1], list[n + 2]
		e.expect(q and q.kind == "quest" and q.amount == 1150, "The quest: " .. tostring(q and q.kind) .. " " .. tostring(q and q.amount))
		e.expect(k and k.kind == "kill" and k.label == "Hillsbrad Farmer" and k.amount == 300, "The kill: " .. tostring(k and k.kind) .. " " .. tostring(k and k.label))
		-- The plain line first, then the name.
		n = #list
		W.gainXP(180)
		W.chatEvent("CHAT_MSG_SYSTEM", "Discovered Nethander Stead: 180 experience gained")
		e.wait(1)
		W.gainXP(290, "Hillsbrad Farmer")
		e.wait(1)
		q, k = list[n + 1], list[n + 2]
		e.expect(q and q.kind == "explore" and q.amount == 180 and k and k.kind == "kill" and k.amount == 290, "A discovery the same: " .. tostring(q and q.label) .. ", " .. tostring(k and k.label))
	end })

add({ key = "xpdemo", name = "Demo mode leaves no trace in your data", group = "Progress",
	desc = "The sample lines of demo mode show in the XP log while it runs. They are not saved, counted as XP of your level or zone, or filed as a kill.",
	zone = TARREN,
	script = function(e)
		local F, farm = ME().XPFeed, ME().Farm
		local n = #F:Entries()
		local lv = ME().root.levels[ME().charKey][P.level]
		local xp, kills = lv and lv.xp or 0, lv and lv.kills or 0
		local function shows(text)
			for _, r in ipairs({ e.frame("ClassEverythingXPFeed"):GetChildren() }) do
				if r.label and tostring(r.label:GetText()):find(text, 1, true) then return true end
			end
			return false
		end
		ME().Demo:Start()
		e.wait(2)
		e.expect(shows("Defias Pillager") and shows("The Defias Brotherhood"), "The samples show")
		ME().Demo:Stop()
		e.wait(2)
		lv = ME().root.levels[ME().charKey][P.level]
		e.expect(#F:Entries() == n and not shows("Defias Pillager"), "Gone again, nothing saved in the log")
		e.expect((lv and lv.xp or 0) == xp and (lv and lv.kills or 0) == kills, "Not counted for the level")
		e.expect(farm.Data().mobs["Defias Pillager"] == nil, "Not filed as a kill")
	end })

add({ key = "mailsales", name = "Equal auction sales are all noted", group = "Town",
	desc = "Three stacks sold at the same price are three equal mails. Taken one after the other from the top of the list, as the game's and Postal's buttons do, each one counts; a take that has to be repeated counts once.",
	zone = TARREN,
	script = function(e)
		local mail = {}
		for i = 1, 3 do mail[i] = { sender = "Auction House", subject = "Auction successful: Goldthorn (20)", money = 5000, invoice = { "seller", "Goldthorn", 20 } } end
		local stuck = false
		rawset(_G, "GetInboxNumItems", function() return #mail, #mail end)
		rawset(_G, "GetInboxHeaderInfo", function(i) local m = mail[i] if m then return nil, nil, m.sender, m.subject, m.money, 0, 30, nil, true, false, false, true, false end end)
		rawset(_G, "GetInboxItem", function() end)
		rawset(_G, "GetInboxInvoiceInfo", function(i) local v = mail[i] and mail[i].invoice if v then return v[1], v[2], "Buyer", 0, 0, 0, 0, 0, 0, 0, v[3] end end)
		rawset(_G, "TakeInboxItem", function() end)
		rawset(_G, "TakeInboxMoney", function(i)
			if stuck or not mail[i] then return end
			W.addMoney(mail[i].money)
			table.remove(mail, i)
			W.fire("MAIL_INBOX_UPDATE")
		end)
		ME().Mailbox:OnLogin() -- the mailbox functions are only here now
		W.fire("MAIL_SHOW")
		stuck = true
		TakeInboxMoney(1) -- the server is slow: asked again a moment later
		e.wait(0.6)
		stuck = false
		for _ = 1, 3 do TakeInboxMoney(1) e.wait(0.6) end
		W.fire("MAIL_CLOSED")
		local s = ME().Mailbox:Sales(7)
		e.expect(#mail == 0 and s.count == 3 and s.total == 15000, ("Three sales, 1g 50s (%s, %s)"):format(tostring(s.count), tostring(s.total)))
	end })

add({ key = "lootmeals", name = "Cooked food and tea count as eating", group = "Loot",
	desc = "Where your hour goes: most cooked food and tea in this game gives a buff called Nutritious Food or Nutritious Drink. That is time spent eating and drinking too, like plain food and water.",
	zone = TARREN,
	script = function(e)
		ME().Loot:NewSession()
		gold()
		e.wait(1)
		local times = ME().Loot.session.time
		local function during(id, name)
			local drink, search = times.drink or 0, times.search or 0
			local aura = W.addAura(P, id, { name = name, duration = 30 })
			e.wait(5)
			W.removeAura(P, aura)
			e.wait(1.5)
			return (times.drink or 0) - drink, (times.search or 0) - search
		end
		for _, m in ipairs({ { 430, "Drink" }, { 433, "Food" }, { 1249906, "Nutritious Drink" }, { 1248377, "Nutritious Food" } }) do
			local drink = during(m[1], m[2])
			e.expect(drink >= 4 and drink <= 6, ("%s: 5 seconds of eating or drinking (%d)"):format(m[2], drink))
		end
		local drink, search = during(24870, "Well Fed")
		e.expect(drink == 0 and search >= 4, ("Being well fed afterwards is not eating (%d)"):format(drink))
	end })
