-- Class Everything simulator: economy scenarios (junk, money text, XP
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
		e.expect(e.shown("ClassEverythingSellJunk"), "Sell junk button shown")
		local ours, mf = UI.Rect(e.frame("ClassEverythingSellJunk")), UI.Rect(e.frame("MerchantFrame"))
		e.expect(ours and not touch(ours, mf), "The button sits outside the vendor window (covers none of its buttons)")
		e.click("ClassEverythingSellJunk")
		e.wait(1)
		e.expect(greys() == 0, "One click sold the greys")
		e.expect(e.chatHas("Sold 3 junk items for"), "Chat says what was sold and for how much")
		e.expect(P.money > before, "Gold went up")
		e.expect(W.itemCount(6948) == 1 and W.itemCount(17031) == 1, "Nothing else sold")
		e.click("ClassEverythingSellJunk")
		e.wait(0.5)
		e.expect(not e.chatHas("scenario script error"), "A second click with nothing left is harmless")
	end })

add({ key = "econleatrix", name = "Sell junk with Leatrix Plus also selling", group = "Town",
	desc = "Leatrix Plus has its own junk selling on. By default Class Everything still does it (and says so once); choose Leatrix Plus and ours stands down.",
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
		e.expect(Pv:Yield("sellJunk") == nil, "Class Everything does it by default")
		local o = Pv:Overlaps()
		e.expect(#o == 1 and o[1].feature == "sellJunk" and o[1].prefer == "me", "Listed as an overlap, Class Everything chosen")
		e.talk({ name = VENDOR.name, vendor = VENDOR })
		e.wait(1)
		e.expect(greys() == 0, "Our auto-sell sold the greys")
		e.expect(e.chatHas("Leatrix Plus also does selling junk"), "Says once who does it")
		e.expect(e.shown("ClassEverythingSellJunk"), "Our button is shown")
		W.closeMerchant()
		e.wait(0.5)
		Pv:Prefer("sellJunk", "other")
		e.expect(Pv:Yield("sellJunk") == "Leatrix Plus", "Leatrix Plus chosen: ours yields")
		W.addItem(4865, 3, true)
		e.talk({ name = VENDOR.name, vendor = VENDOR })
		e.wait(1)
		e.expect(greys() == 1, "Ours stands down: the grey stays for Leatrix Plus")
		e.expect(not e.shown("ClassEverythingSellJunk"), "Our button is hidden while Leatrix Plus does it")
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
		e.expect(e.shown("ClassEverythingOpenMail"), "Open all button shown (Postal is there too)")
		local ours, postal = UI.Rect(e.frame("ClassEverythingOpenMail")), UI.Rect(e.frame("PostalOpenAllButton"))
		e.expect(ours and postal and not touch(ours, postal), "Our button does not overlap Postal's")
		e.expect(ME().Providers:Other("openMail") ~= nil, "Postal's open-all is seen as an overlap")
		local before = P.money
		e.click("ClassEverythingOpenMail")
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
		e.expect(not e.shown("ClassEverythingOpenMail"), "Button gone with the mailbox")
	end })

local function mailSetup(e)
	extraItems()
	local function herb(id, name, extra)
		local it = { id = id, name = name, q = 1, sell = 25, buy = 100, ilvl = 20, req = 0, stack = 20, inv = 0, icon = 134215, class = 7, sub = 9 }
		for k, v in pairs(extra or {}) do it[k] = v end
		W.items[id] = it
	end
	herb(2447, "Peacebloom") herb(3818, "Fadeleaf") herb(13463, "Dreamfoil") herb(2770, "Copper Ore", { sub = 7 })
	herb(268415, "Commonplace Herb Seeds") herb(19726, "Bloodvine", { class = 12 }) -- bound in the sim
	local mf = CreateFrame("Frame", "MailFrame", UIParent)
	mf:SetSize(340, 420)
	mf:SetPoint("TOPLEFT", 60, -120)
	mf:Hide()
	for i, name in ipairs({ "MailFrameTab1", "MailFrameTab2" }) do
		local t = CreateFrame("Button", name, mf)
		t:SetSize(80, 30)
		t:SetPoint("TOPLEFT", mf, "BOTTOMLEFT", 6 + (i - 1) * 84, 2)
	end
	-- Sending mail (the sim has none): attachments come off the cursor,
	-- SendMail takes them out of the bags a moment later.
	local M = { att = {}, sent = {}, known = { bankalt = true } }
	e.SC.out = M
	rawset(_G, "ATTACHMENTS_MAX_SEND", 12)
	rawset(_G, "GetInboxNumItems", function() return 0, 0 end)
	rawset(_G, "GetInboxHeaderInfo", function() return nil end)
	rawset(_G, "ClickSendMailItemButton", function(i)
		local c = W.cursor
		if not (c and c.kind == "item") or M.att[i] or M.refuseAttach then return end
		M.att[i] = { bag = c.bag, slot = c.slot, id = c.id, count = P.bags[c.bag][c.slot].count }
		W.cursor = nil
	end)
	rawset(_G, "GetSendMailItem", function(i)
		local a = M.att[i]
		if a then local d = W.item(a.id) return d.name, a.id, d.icon, a.count, d.q end
	end)
	rawset(_G, "GetSendMailPrice", function() local n = 0 for _ in pairs(M.att) do n = n + 1 end return math.max(30, n * 30) end)
	rawset(_G, "ClearSendMail", function() M.att = {} M.cleared = (M.cleared or 0) + 1 end)
	rawset(_G, "SetSendMailMoney", function(c) M.money = c end)
	rawset(_G, "SetSendMailCOD", function(c) M.cod = c end)
	-- The game's question for characters it does not know (StaticPopup1).
	local pop = CreateFrame("Frame", "StaticPopup1", UIParent)
	pop:SetSize(320, 80)
	pop:SetPoint("TOP", 0, -140)
	pop.text = pop:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	pop.text:SetPoint("CENTER")
	pop.button1 = CreateFrame("Button", "StaticPopup1Button1", pop)
	pop.button1:SetSize(100, 20)
	pop.button1:SetPoint("BOTTOM", 0, 8)
	pop.button1:SetScript("OnClick", function() if M.answer and not M.blockClick then M.clicks = (M.clicks or 0) + 1 M.answer(true) end end)
	pop:Hide()
	M.pop = pop
	-- A question in a window of its own (not the game's StaticPopup):
	-- unnamed text, and Accept counting down before it can be pressed.
	local cq = CreateFrame("Frame", "SimMailQuestion", UIParent)
	cq:SetSize(320, 90)
	cq:SetPoint("TOP", 0, -140)
	cq:SetFrameStrata("DIALOG")
	local cqText = cq:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	cqText:SetPoint("TOP", 0, -12)
	local cqOk = CreateFrame("Button", nil, cq)
	cqOk:SetSize(100, 22)
	cqOk:SetPoint("BOTTOMLEFT", 20, 10)
	local cqOkText = cqOk:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	cqOkText:SetPoint("CENTER")
	cqOk:SetFontString(cqOkText)
	local cqNo = CreateFrame("Button", nil, cq)
	cqNo:SetSize(100, 22)
	cqNo:SetPoint("BOTTOMRIGHT", -20, 10)
	local cqNoText = cqNo:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	cqNoText:SetPoint("CENTER")
	cqNo:SetFontString(cqNoText)
	cqNo:SetText("Cancel")
	cqOk:SetScript("OnClick", function() if M.answer then M.clicks = (M.clicks or 0) + 1 M.answer(true) end end)
	cqNo:SetScript("OnClick", function() if M.answer then M.answer(false) end end)
	cq:Hide()
	M.custom = cq
	local realSend
	rawset(_G, "SendMail", function(to, subject, body)
		if M.askCustom and not M.answering then
			cqText:SetText(("This character might be someone you don't know.\nReally send %s these items?"):format(to))
			cqOk:SetText("Accept (3)")
			cqOk:Disable()
			cq:Show()
			local n = 3
			local function count()
				n = n - 1
				if not cq:IsShown() then return end
				if n > 0 then cqOk:SetText(("Accept (%d)"):format(n)) C_Timer.After(1, count)
				else cqOk:SetText("Accept") cqOk:Enable() end
			end
			C_Timer.After(1, count)
			M.answer = function(yes)
				cq:Hide()
				M.answer = nil
				if yes then M.answering = true realSend(to, subject, body) M.answering = nil end
			end
			return
		end
		if M.askLocked and not M.answering then
			-- Asked in the protected window: nothing an add-on can read or press.
			M.answer = function(yes)
				M.answer = nil
				if yes then M.answering = true realSend(to, subject, body) M.answering = nil end
			end
			return
		end
		if M.ask and not M.answering then
			pop.text:SetText(("This character might be someone you don't know.\nReally send %s these items?"):format(to))
			pop:Show()
			-- Accept is greyed for the first three seconds.
			pop.button1:Disable()
			C_Timer.After(3, function() pop.button1:Enable() end)
			M.answer = function(yes)
				pop:Hide()
				M.answer = nil
				if yes then M.answering = true realSend(to, subject, body) M.answering = nil end
			end
			return
		end
		realSend(to, subject, body)
	end)
	realSend = function(to, subject, body)
		local att = M.att
		C_Timer.After(0.2, function()
			if not M.known[tostring(to):lower()] then
				W.fire("UI_ERROR_MESSAGE", 0, "Cannot find character.")
				W.fire("MAIL_FAILED")
				return
			end
			local n, stacks = 0, 0
			for _, a in pairs(att) do
				P.bags[a.bag][a.slot] = nil
				n, stacks = n + a.count, stacks + 1
			end
			W.addMoney(-stacks * 30)
			M.sent[#M.sent + 1] = { to = to, subject = subject, body = body, stacks = stacks, count = n }
			M.att = {}
			W.fire("BAG_UPDATE", 0) W.fire("BAG_UPDATE_DELAYED")
			W.fire("MAIL_SEND_SUCCESS")
		end)
	end
	local M0 = ME()
	M0.db.mailout.auto, M0.db.mailout.ore, M0.db.mailout.herbs = false, false, true
	M0.root.mailTo = nil
	-- A reagent bag (bag 5), with a herb stack in it.
	rawset(_G, "NUM_BAG_SLOTS", 4)
	rawset(_G, "NUM_REAGENTBAG_SLOTS", 1)
	P.bagSize[5], P.bags[5] = 12, {}
	local realm = tostring(M0.charKey):match("%-(.*)$") or ""
	M0.root.chars["Bankalt-" .. realm] = M0.root.chars["Bankalt-" .. realm] or "Bankalt-" .. realm
end

add({ key = "econmailout", name = "Mailbox: mail herbs to an alt", group = "Town",
	desc = "A Mail herbs button below the mailbox sends every herb in your bags to the character you named, twelve stacks a mail. Nothing goes without a name or to yourself; seeds and bound items stay; a refused mail puts the items back; it can send by itself when the mailbox opens (off by default, Shift skips).",
	zone = TARREN,
	setup = function(e)
		mailSetup(e)
	end,
	script = function(e)
		local M, O = e.SC.out, ME().MailOut
		local mf = e.frame("MailFrame")
		local function open()
			mf:Show()
			W.fire("MAIL_SHOW")
		end
		local function close()
			W.fire("MAIL_CLOSED")
			mf:Hide()
		end
		local function stock(stacks)
			for _ = 1, stacks do
				for b = 0, 4 do
					local put
					for s = 1, P.bagSize[b] do
						if not P.bags[b][s] then P.bags[b][s] = { id = ({ 2447, 3818, 13463 })[(s % 3) + 1], count = 20 } put = true break end
					end
					if put then break end
				end
			end
			W.fire("BAG_UPDATE", 0) W.fire("BAG_UPDATE_DELAYED")
		end
		local function herbStacks()
			local n = 0
			for b = 0, 5 do for s = 1, P.bagSize[b] or 0 do local x = P.bags[b][s] if x and (x.id == 2447 or x.id == 3818 or x.id == 13463) then n = n + 1 end end end
			return n
		end
		stock(13)
		P.bags[5][1] = { id = 13463, count = 20 }
		W.addItem(268415, 5, true)
		W.addItem(19726, 1, true)
		W.addItem(2770, 20, true)
		local have = herbStacks()
		e.expect(have == 14, "14 stacks of herbs in the bags, one in the reagent bag (" .. have .. ")")
		open()
		e.wait(1.5)
		local hb = e.frame("ClassEverythingMailHerbs")
		e.expect(e.shown("ClassEverythingMailHerbs") and hb.button:GetText() == "Mail herbs: set up", "Without a name the button asks to be set up")
		e.expect(#M.sent == 0, "Nothing is sent without a name")
		local tabs = UI.Rect(e.frame("MailFrameTab2"))
		e.expect(not touch(UI.Rect(hb), UI.Rect(e.frame("ClassEverythingOpenMail"))) and not touch(UI.Rect(hb), tabs), "The button sits clear of Open all and the mailbox tabs")
		-- A click opens the panel; your other characters are offered.
		hb.button:GetScript("OnClick")(hb.button, "LeftButton")
		e.wait(0.3)
		local panel = e.frame("ClassEverythingMailOut")
		e.expect(panel and panel:IsShown(), "A click without a name opens the Mail herbs panel")
		local alt
		for _, c in ipairs({ panel:GetChildren() }) do if c.who == "Bankalt" and c:IsShown() then alt = c end end
		e.expect(alt ~= nil, "Your other characters are listed to pick from")
		-- A name nobody has: the game refuses, the items come back.
		O:SetRecipient("Nobodyx")
		e.expect(e.chatHas("check the spelling"), "A name that is not one of your characters gets a spelling warning")
		e.expect(hb.button:GetText() == "Mail herbs (14)", "The button counts the stacks: " .. tostring(hb.button:GetText()))
		hb.button:GetScript("OnClick")(hb.button, "LeftButton")
		e.wait(2)
		e.expect(#M.sent == 0 and herbStacks() == 14 and (M.cleared or 0) > 0 and next(M.att) == nil, "A refused mail sends nothing and puts the items back")
		e.expect(e.chatHas("the game refused the mail %(Cannot find character"), "Chat says the game refused it and why")
		-- Your alt, picked from the list.
		alt:GetScript("OnClick")(alt)
		e.expect(O:Recipient() == "Bankalt" and e.chatHas("they go to Bankalt %(your character%)"), "Picking your character sets who gets them")
		local money = P.money
		panel.send:GetScript("OnClick")(panel.send)
		e.wait(0.1)
		e.expect(O:Busy() and hb.button:GetText() == "Mailing...", "While sending the button says so")
		e.wait(4)
		e.expect(#M.sent == 2 and M.sent[1].stacks == 12 and M.sent[2].stacks == 2, ("Two mails: twelve stacks, then the rest (%d mails)"):format(#M.sent))
		e.expect(M.sent[1].to == "Bankalt" and M.sent[1].subject == "Herbs" and M.money == 0 and M.cod == 0, "To your alt, subject Herbs, no gold and no cash on delivery")
		e.expect(herbStacks() == 0, "Every herb is gone from the bags")
		e.expect(W.itemCount(268415) == 5 and W.itemCount(19726) == 1 and W.itemCount(2770) == 20, "Seeds, bound items and ore stay")
		e.expect(money - P.money == 14 * 30, "Postage paid: " .. tostring(money - P.money))
		e.expect(e.chatHas("Mailed 14 stacks %(280 items%) to Bankalt in 2 mails, postage 4s 20c"), "Chat sums up what went")
		e.expect(P.bags[5][1] == nil, "The herbs in the reagent bag went too")
		e.expect(not hb.button:IsEnabled() or hb.button:GetAlpha() < 0.5, "Nothing left: the button is greyed")
		-- Ore too, from the panel.
		local oreToggle = panel.toggles[2]
		oreToggle:GetScript("OnClick")(oreToggle)
		e.wait(0.5)
		e.expect(ME().db.mailout.ore == true and hb.button:GetText() == "Mail herbs (1)", "With ore switched on the ore counts: " .. tostring(hb.button:GetText()))
		hb.button:GetScript("OnClick")(hb.button, "LeftButton")
		e.wait(2)
		e.expect(W.itemCount(2770) == 0 and M.sent[3] and M.sent[3].subject == "Herbs and ore", "The ore goes in a mail of its own run")
		oreToggle:GetScript("OnClick")(oreToggle)
		-- Cloth too: the listed ones and any cloth the game types as cloth.
		W.items[2589] = { id = 2589, name = "Linen Cloth", q = 1, sell = 1, buy = 4, ilvl = 5, req = 0, stack = 20, inv = 0, icon = 132889, class = 7, sub = 5 }
		W.items[990050] = { id = 990050, name = "Starweave Test Cloth", q = 1, sell = 50, buy = 200, ilvl = 50, req = 0, stack = 20, inv = 0, icon = 132889, class = 7, sub = 5 }
		W.addItem(2589, 40, true)
		W.addItem(990050, 7, true)
		e.wait(0.5)
		e.expect(hb.button:GetText() == "Mail herbs" and not hb.button:IsEnabled(), "Cloth stays until you switch it on")
		local clothToggle = panel.toggles[3]
		clothToggle:GetScript("OnClick")(clothToggle)
		e.wait(0.5)
		e.expect(ME().db.mailout.cloth == true and hb.button:GetText() == "Mail herbs (3)", "With cloth on, both cloths count (3 stacks): " .. tostring(hb.button:GetText()))
		hb.button:GetScript("OnClick")(hb.button, "LeftButton")
		e.wait(2)
		e.expect(W.itemCount(2589) == 0 and W.itemCount(990050) == 0 and M.sent[#M.sent].subject == "Herbs and cloth", "The cloth goes, in a mail called Herbs and cloth")
		e.expect(not ME().MailOut.IsCloth(13463) and not ME().MailOut.IsCloth(2770), "Herbs and ore are not taken for cloth")
		clothToggle:GetScript("OnClick")(clothToggle)
		-- A mail you are writing is left alone.
		stock(3)
		M.att[1] = { bag = 0, slot = 1, id = 2447, count = 1 }
		local ok, why = O:Send(true)
		e.expect(not ok and tostring(why):find("already has items attached"), "A mail you are writing is not touched")
		M.att = {}
		-- To yourself: never.
		O:SetRecipient(UnitName("player"))
		e.wait(0.4)
		ok = O:Send(true)
		e.expect(not ok and #M.sent == 4 and e.chatHas("is the character you are logged in as"), "Never to the character you are on")
		O:SetRecipient("Bankalt")
		-- Kept per character: another character sharing the profile keeps its own.
		local realm = tostring(ME().charKey):match("%-(.*)$") or ""
		local K = O.StoreKey()
		e.expect(ME().root.mailTo[K] == "Bankalt" and ME().db.mailout.to == nil, "Who gets them is kept for this character, not in the shared profile")
		ME().root.mailTo["Bankalt-" .. realm] = UnitName("player")
		e.expect(O:Recipient() == "Bankalt", "Your alt's own choice does not change yours")
		-- 1.42.22 kept it in the profile: an old name that is you is not taken.
		local mine = ME().root.mailTo[K]
		ME().root.mailTo[K] = nil
		ME().db.mailout.to = UnitName("player")
		O:Migrate()
		e.expect(O:Recipient() == nil and ME().db.mailout.to == nil, "An old shared name that is this character is dropped, not used")
		-- 1.42.23 kept it under the character key alone: moved over.
		ME().root.mailTo[ME().charKey] = "Bankalt"
		O:Migrate()
		e.expect(O:Recipient() == "Bankalt" and ME().root.mailTo[ME().charKey] == nil, "A name kept by 1.42.23 carries over")
		ME().root.mailTo[K] = mine
		-- Servers where the game gives a first name and a surname ("El" "Incendio"):
		-- El-Montero is someone else, El-Incendio and plain El are you.
		local before = O:Recipient()
		local realUnitName = UnitName
		local realChars = ME().root.chars
		rawset(_G, "UnitName", function(u) if u == "player" then return "El", "Incendio" end return realUnitName(u) end)
		ME().root.chars = { [ME().charKey] = realChars[ME().charKey], ["El-Montero"] = "El-Montero", ["El-Incendio"] = "El-Incendio" }
		e.expect(not O:IsMe("El-Montero") and O:IsMe("El-Incendio") and O:IsMe("El") and O:IsMe("el-incendio"), "With a surname, only your own full name counts as you")
		local alts = O:Alts()
		e.expect(#alts >= 1 and alts[#alts] == "El-Montero" and not table.concat(alts, ","):find("Incendio"), "Your other character is offered by its full name: " .. table.concat(alts, ", "))
		O:SetRecipient("El-Montero")
		e.expect(O:Recipient() == "El-Montero" and e.chatHas("they go to El%-Montero %(your character%)"), "Mail herbs to El-Montero is accepted")
		e.expect(O:Check() == nil, "And it can be sent: " .. tostring((O:Check())))
		O:SetRecipient("El")
		e.expect(e.chatHas("'El' alone could be you"), "Just the first name asks for the whole name")
		rawset(_G, "UnitName", realUnitName)
		ME().root.chars = realChars
		e.expect(O.StoreKey() == K and O:Recipient() == before, "Back as the test character, its own choice is still there")
		SlashCmdList.CLASSEVERYTHING("mailherbs bags")
		e.expect(e.chatHas("Mail herbs reads bags 0, 1, 2, 3, 4, 5") and e.chatHas("bag 5"), "/mage mailherbs bags lists the bags read, the reagent bag too")
		close()
		e.wait(0.3)
		e.expect(not e.shown("ClassEverythingMailHerbs"), "The button goes with the mailbox")
		-- By itself on opening, once switched on.
		open()
		e.wait(2)
		e.expect(#M.sent == 4 and herbStacks() == 3, "Sending by itself is off until you turn it on")
		close()
		ME().db.mailout.auto = true
		rawset(_G, "IsShiftKeyDown", function() return true end)
		open()
		e.wait(2.5)
		e.expect(#M.sent == 4, "Shift held while opening the mailbox skips it")
		close()
		rawset(_G, "IsShiftKeyDown", function() return false end)
		open()
		e.wait(3)
		e.expect(#M.sent == 5 and M.sent[5].stacks == 3 and herbStacks() == 0, "Switched on, opening the mailbox sends the herbs")
		e.expect(e.chatHas("Mailing 3 stacks of herbs to Bankalt"), "It says so before it sends")
		-- Leaving in the middle stops cleanly.
		stock(14)
		e.wait(0.5)
		O:Send(true)
		e.wait(0.05)
		close()
		e.wait(1)
		e.expect(not O:Busy() and e.chatHas("the mailbox closed"), "Closing the mailbox stops the run")
		M.ask = false
		close()
		e.wait(0.3)
		-- Slash commands.
		SlashCmdList.CLASSEVERYTHING("mailherbs Otheralt")
		e.expect(O:Recipient() == "Otheralt", "/mage mailherbs Name sets who gets them, as typed")
		SlashCmdList.CLASSEVERYTHING("mailherbs off")
		e.expect(O:Recipient() == nil, "/mage mailherbs off clears it")
		O:SetRecipient("Bankalt", true)
		ME().db.mailout.auto = false
		rawset(_G, "IsShiftKeyDown", nil)
		open()
		e.wait(0.6)
		O:TogglePanel(true)
		e.wait(0.3)
		e.expect(ME().Errors:Count() == 0, "No errors (" .. ME().Errors:Count() .. ")")
	end })

add({ key = "econmailask", name = "Mailbox: the game's question before mail to someone it does not know", group = "Town",
	desc = "The game asks 'This character might be someone you don't know' before mail to a character not on your friends list or in your guild. Mail herbs waits for it, stops cleanly on Cancel and, with 'Accept for my own bank alt' on, presses Accept once the countdown is over, only for the saved alt, also when the question is a window of its own.",
	zone = TARREN,
	setup = function(e) mailSetup(e) end,
	script = function(e)
		local M, O = e.SC.out, ME().MailOut
		local mf = e.frame("MailFrame")
		local function open()
			mf:Show()
			W.fire("MAIL_SHOW")
		end
		local function close()
			W.fire("MAIL_CLOSED")
			mf:Hide()
		end
		local function stock(stacks)
			for _ = 1, stacks do
				for b = 0, 4 do
					local put
					for s = 1, P.bagSize[b] do
						if not P.bags[b][s] then P.bags[b][s] = { id = ({ 2447, 3818, 13463 })[(s % 3) + 1], count = 20 } put = true break end
					end
					if put then break end
				end
			end
			W.fire("BAG_UPDATE", 0) W.fire("BAG_UPDATE_DELAYED")
		end
		local function herbStacks()
			local n = 0
			for b = 0, 5 do for s = 1, P.bagSize[b] or 0 do local x = P.bags[b][s] if x and (x.id == 2447 or x.id == 3818 or x.id == 13463) then n = n + 1 end end end
			return n
		end
		O:SetRecipient("Bankalt", true)
		-- The game asks first ("someone you don't know"): it waits for your
		-- answer, however long, and never answers it itself.
		M.ask = true
		for b = 0, 5 do for sl = 1, P.bagSize[b] or 0 do local x = P.bags[b][sl] if x and (x.id == 2447 or x.id == 3818 or x.id == 13463) then P.bags[b][sl] = nil end end end
		open()
		e.wait(1)
		stock(3)
		e.wait(0.5)
		local sent0 = #M.sent
		O:Send(true)
		e.wait(1.5)
		e.expect(M.pop:IsShown() and O:Busy(), "The game's question is up and the run waits")
		e.wait(20)
		e.expect(O:Busy() and #M.sent == sent0 and M.pop:IsShown(), "Still waiting after 20 s: the add-on never answers the question itself")
		e.expect(e.chatHas("names Bankalt, turn on .Accept for my own bank alt."), "Chat says how to have it answered for you")
		M.answer(true)
		e.wait(2)
		e.expect(#M.sent == sent0 + 1 and not O:Busy() and herbStacks() == 0, "Accepted: the mail goes")
		stock(2)
		e.wait(0.5)
		O:Send(true)
		e.wait(1.5)
		M.answer(false)
		e.wait(8)
		e.expect(not O:Busy() and #M.sent == sent0 + 1 and herbStacks() == 2 and next(M.att) == nil, "Cancelled: nothing goes and the herbs come back")
		e.expect(e.chatHas("question about the mail was cancelled"), "Chat says it stopped because of the cancel")
		-- 'Accept for my own bank alt': pressed for the saved alt, once enabled.
		ME().db.mailout.acceptOwn = true
		M.clicks = 0
		stock(14)
		e.wait(0.5)
		local sent1 = #M.sent
		O:Send(true)
		e.wait(2)
		e.expect(M.pop:IsShown() and M.clicks == 0, "Not pressed while the game still greys Accept")
		e.wait(12)
		e.expect(#M.sent == sent1 + 2 and M.clicks == 2 and not O:Busy() and herbStacks() == 0, ("Pressed for each mail to your bank alt: %d mails, %d presses"):format(#M.sent - sent1, M.clicks))
		-- A name that is not one of your characters: left to you.
		M.known.strangerx = true
		O:SetRecipient("Strangerx", true)
		stock(1)
		e.wait(0.5)
		O:Send(true)
		e.wait(6)
		e.expect(M.pop:IsShown() and M.clicks == 2 and O:Busy(), "Not pressed for a name you have not played")
		e.expect(e.chatHas("not accepting the game's question for you: Strangerx"), "Chat says why it was left to you")
		M.answer(false)
		e.wait(8)
		-- The game not letting the add-on press it: says so, and waits.
		O:SetRecipient("Bankalt", true)
		M.blockClick = true
		O:Send(true)
		e.wait(9)
		e.expect(M.pop:IsShown() and O:Busy() and e.chatHas("pressed Accept but the game did not take it from an add%-on"), "When the press does nothing it says so and waits for you")
		M.answer(true)
		e.wait(2)
		e.expect(not O:Busy() and herbStacks() == 0, "Pressed by hand, the mail goes")
		M.blockClick = nil
		-- A question in a window of its own, Accept counting down: found and
		-- pressed once the countdown is over.
		M.ask, M.askCustom = false, true
		M.clicks = 0
		stock(2)
		e.wait(0.5)
		O:Send(true)
		e.wait(1.5)
		e.expect(M.custom:IsShown() and M.clicks == 0 and O:Busy(), "A question in its own window: not pressed during its countdown")
		e.expect(O.AskFrame("Bankalt") == M.custom, "...but found, by the name in its text")
		SlashCmdList.CLASSEVERYTHING("mailherbs popup")
		e.expect(e.chatHas("Dialog SimMailQuestion") and e.chatHas("Accept %(%d%) %(greyed%) %*"), "/mage mailherbs popup lists the dialog, its text and its buttons")
		e.wait(4)
		e.expect(M.clicks == 1 and not M.custom:IsShown() and not O:Busy() and herbStacks() == 0, "Pressed once Accept can be pressed, and the mail goes")
		-- One that names someone else is never pressed.
		e.expect(not O.Names("really send bankalts these items?", "bankalt") and O.Names("really send bankalt-realm these items?", "bankalt"), "Only the saved name counts (a realm after it is fine, a longer name is not)")
		M.askCustom, M.ask = false, true
		ME().db.mailout.acceptOwn = false
		M.ask = false
		close()
		e.wait(0.3)
		e.expect(ME().Errors:Count() == 0, "No errors (" .. ME().Errors:Count() .. ")")
	end })

add({ key = "econmaillocked", name = "Mailbox: the game's question in a protected window", group = "Town",
	desc = "When the game asks in a window it protects from add-ons, Mail herbs leaves it alone (no errors), says Accept has to be pressed by you, waits a minute for it, and carries on once you do.",
	zone = TARREN,
	setup = function(e) mailSetup(e) end,
	script = function(e)
		local M, O = e.SC.out, ME().MailOut
		local mf = e.frame("MailFrame")
		mf:Show()
		W.fire("MAIL_SHOW")
		e.wait(1)
		local n = 0
		for b = 0, 4 do for sl = 1, P.bagSize[b] do if n < 2 and not P.bags[b][sl] then P.bags[b][sl] = { id = 2447, count = 20 } n = n + 1 end end end
		W.fire("BAG_UPDATE", 0) W.fire("BAG_UPDATE_DELAYED")
		e.wait(0.5)
		O:SetRecipient("Bankalt", true)
		-- A window the game protects (forbidden): touching it in any way is an
		-- error for an add-on, as in the game.
		local locked = CreateFrame("Frame", nil, UIParent)
		local function deny() error("Attempt to access forbidden object from code tainted by an AddOn - Usage: local isShown = self:IsShown()") end
		locked.IsForbidden = function() return true end
		for _, m in ipairs({ "IsShown", "IsVisible", "GetFrameStrata", "GetRegions", "GetChildren", "GetName", "GetText" }) do locked[m] = deny end
		M.locked = locked
		ME().db.mailout.acceptOwn = true
		M.askLocked = true
		local sent0 = #M.sent
		O:Send(true)
		e.wait(8)
		local dl = O.Dialogs(true)
		e.expect(O.Forbidden(M.locked) and (O.locked or 0) >= 1, "The protected window is skipped and counted")
		for _, f in ipairs(dl) do e.expect(f ~= M.locked, "...and never listed") end
		e.expect(e.chatHas("in a protected window that add%-ons may not read or press"), "Chat says Accept has to be pressed by you")
		e.wait(20)
		e.expect(O:Busy() and #M.sent == sent0, "Still waiting for you after 28 s")
		SlashCmdList.CLASSEVERYTHING("mailherbs popup")
		e.expect(e.chatHas("protected game window%(s%) skipped"), "/mage mailherbs popup counts the protected windows")
		M.answer(true)
		e.wait(2)
		e.expect(#M.sent == sent0 + 1 and not O:Busy(), "Pressed by you: the mail goes")
		M.askLocked = false
		ME().db.mailout.acceptOwn = false
		locked.IsForbidden = nil
		for _, m in ipairs({ "IsShown", "IsVisible", "GetFrameStrata", "GetRegions", "GetChildren", "GetName", "GetText" }) do locked[m] = nil end
		locked:Hide()
		W.fire("MAIL_CLOSED")
		mf:Hide()
		e.wait(0.3)
		e.expect(ME().Errors:Count() == 0, "No errors (" .. ME().Errors:Count() .. ")")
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
		e.expect(ME().root.savedNodeCVars == nil, "Turning it off puts the old values back")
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
		ME.root.savedNodeCVars = nil
		W.zone.resting = false
		Q:ApplyNodeIcons(true)
		e.expect(C_CVar.GetCVar("softTargetInteract") == "3" and C_CVar.GetCVar("SoftTargetIconGameObject") == "1", "Out in the world with Herbalism: interact icons on")
		e.expect(C_CVar.GetCVar("SoftTargetInteractArc") == "0", "...with your own arc while no route is followed (front only)")
		-- Saved by an older version: no arc kept, and ours (all around) left set.
		C_CVar.SetCVar("SoftTargetInteractArc", "2")
		ME.root.savedNodeCVars.SoftTargetInteractArc = nil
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
		e.expect(C_CVar.GetCVar("softTargetInteract") == "1" and ME.root.savedNodeCVars == nil, "Option off: your settings for good")
	end })
