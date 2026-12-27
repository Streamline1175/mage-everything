-- ClassEverything: mailbox helper.
--
--   * "Open all" below the mailbox window: one click takes the gold and the
--     items from every mail, a few at a time. Mail with cash on delivery is
--     left alone, and it stops when your bags are full. Each step reads the
--     mail again first, so another addon (Postal) taking the same mail at
--     the same moment does no harm.
--   * Auction sales: every "Auction successful" payment you take from the
--     mail (with this button, Postal or by hand) is noted, for a summary of
--     what sold and for how much (Loot window, Days tab).
local _, ME = ...
local Mail = ME:NewModule("Mailbox")

local function G(name) return rawget(_G, name) end
-- pcall keeping every return (ME.Try keeps four; mail headers have more).
local function pass(ok, ...) if ok then return ... end end
local function try(fn, ...)
	if type(fn) ~= "function" then return nil end
	return pass(pcall(fn, ...))
end

local mailOpen = false
local run          -- the open-all in progress
local button

---------------------------------------------------------------------------
-- Auction sales
---------------------------------------------------------------------------
local function sales()
	ME.root.ahSales = ME.root.ahSales or {}
	local key = ME.charKey or "?"
	ME.root.ahSales[key] = ME.root.ahSales[key] or {}
	return ME.root.ahSales[key]
end

-- index -> { key, at }: one payment is reported more than once (by this
-- button and by the hook, and again if the take is repeated). The number
-- of mails is part of the key: a paid mail disappears, so an equal sale
-- that moves up to the same place in the list is another one.
local lastNoted = {}
local function noteSale(index)
	local get = G("GetInboxInvoiceInfo")
	if not get then return end
	local kind, itemName, _, _, _, _, _, _, _, _, count = try(get, index)
	if ME.Plain(kind) ~= "seller" then return end
	local _, _, sender, subject, money = try(G("GetInboxHeaderInfo"), index)
	money = tonumber(ME.Plain(money)) or 0
	if money <= 0 then return end
	local shown, total = try(G("GetInboxNumItems"))
	local key = table.concat({ tostring(ME.Plain(sender)), tostring(ME.Plain(subject)), money, tostring(ME.Plain(shown)), tostring(ME.Plain(total)) }, "|")
	local prev = lastNoted[index]
	if prev and prev.key == key and GetTime() - prev.at < 5 then return end
	lastNoted[index] = { key = key, at = GetTime() }
	local list = sales()
	list[#list + 1] = { t = time(), name = ME.Plain(itemName) or "item", n = tonumber(ME.Plain(count)) or 1, money = money }
	-- About two months, at most 300 sales.
	local cutoff = time() - 60 * 86400
	while list[1] and (list[1].t < cutoff or #list > 300) do table.remove(list, 1) end
	if run then run.sales, run.salesMoney = run.sales + 1, run.salesMoney + money end
end

-- Sales over the last `days` days: { count, total, items = { { name, n, total } } } best first.
function Mail:Sales(days)
	local cutoff = time() - (days or 7) * 86400
	local by, out = {}, { count = 0, total = 0, items = {} }
	for _, e in ipairs(sales()) do
		if e.t >= cutoff then
			out.count, out.total = out.count + 1, out.total + e.money
			local it = by[e.name]
			if not it then it = { name = e.name, n = 0, total = 0 } by[e.name] = it out.items[#out.items + 1] = it end
			it.n, it.total = it.n + (e.n or 1), it.total + e.money
		end
	end
	table.sort(out.items, function(a, b) return a.total > b.total end)
	return out
end

---------------------------------------------------------------------------
-- Open all
---------------------------------------------------------------------------
local function freeSlots()
	local C = G("C_Container")
	if not (C and C.GetContainerNumFreeSlots) then return 99 end
	local n = 0
	for bag = 0, tonumber(G("NUM_BAG_SLOTS")) or 4 do
		local free, kind = ME.Try(C.GetContainerNumFreeSlots, bag)
		-- Only ordinary bags take any item.
		if (tonumber(kind) or 0) == 0 then n = n + (tonumber(free) or 0) end
	end
	return n
end

local function finish(why)
	local r = run
	if not r then return end
	if r.ticker then r.ticker:Cancel() end
	run = nil
	local parts = {}
	if r.money > 0 then parts[#parts + 1] = ME.Value.Money(r.money) end
	if r.items > 0 then parts[#parts + 1] = ("%d item%s"):format(r.items, r.items == 1 and "" or "s") end
	local text = #parts > 0 and ("Took %s from your mail"):format(table.concat(parts, " and ")) or "Nothing to take from your mail"
	if r.sales > 0 then text = text .. (" (%d auction sale%s: %s)"):format(r.sales, r.sales == 1 and "" or "s", ME.Value.Money(r.salesMoney)) end
	text = text .. "."
	if r.cod > 0 then text = text .. (" Left %d mail%s with cash on delivery."):format(r.cod, r.cod == 1 and "" or "s") end
	if why == "full" then text = text .. " Stopped: your bags are full." end
	ME:Print(text)
	Mail:UpdateButton()
end

local MAX_ATTACH = 16
local function step()
	local r = run
	if not r then return end
	if not mailOpen then finish() return end
	r.steps = r.steps + 1
	if r.steps > 600 then finish() return end
	-- Wait for the last take to arrive (the mailbox updates), a short while at most.
	if r.waitUntil and GetTime() < r.waitUntil then return end
	local header = G("GetInboxHeaderInfo")
	while r.i >= 1 do
		local idx = r.i
		local _, _, _, _, money, cod, _, itemCount = try(header, idx)
		money, cod, itemCount = tonumber(ME.Plain(money)) or 0, tonumber(ME.Plain(cod)) or 0, tonumber(ME.Plain(itemCount)) or 0
		if cod > 0 then
			r.cod, r.i = r.cod + 1, idx - 1
		elseif money > 0 then
			noteSale(idx) -- before it is taken, while the mail still says what sold
			if pcall(TakeInboxMoney, idx) then r.money = r.money + money end
			r.waitUntil = GetTime() + 0.5
			return
		elseif itemCount > 0 then
			local attach, n
			for a = 1, tonumber(G("ATTACHMENTS_MAX_RECEIVE")) or MAX_ATTACH do
				local name, _, _, count = try(G("GetInboxItem"), idx, a)
				if ME.Plain(name) then attach, n = a, tonumber(ME.Plain(count)) or 1 break end
			end
			if not attach then r.i = idx - 1
			elseif freeSlots() <= 0 then finish("full") return
			else
				if pcall(TakeInboxItem, idx, attach) then r.items = r.items + n end
				r.waitUntil = GetTime() + 0.5
				return
			end
		else
			r.i = idx - 1
		end
	end
	finish()
end

-- From a click on "Open all".
function Mail:OpenAll()
	if run then return end
	if not mailOpen or not (G("GetInboxNumItems") and G("GetInboxHeaderInfo") and G("TakeInboxMoney") and G("TakeInboxItem")) then
		ME:Print("Open your mailbox first.")
		return
	end
	ME.Providers:Note("openMail")
	local n = tonumber(ME.Plain((GetInboxNumItems()))) or 0
	-- Newest last: work from the end, so a mail removed once empty does
	-- not shift the ones still to do.
	run = { i = n, money = 0, items = 0, cod = 0, sales = 0, salesMoney = 0, steps = 0 }
	self:UpdateButton()
	step()
	if run then run.ticker = ME.NewTicker(0.15, function() ME.Call("Mailbox open all", step) end) end
end

-- Mail you could take something from (not cash on delivery).
local function takeable()
	if not (G("GetInboxNumItems") and G("GetInboxHeaderInfo")) then return 0 end
	local n, count = tonumber(ME.Plain((GetInboxNumItems()))) or 0, 0
	for i = 1, n do
		local _, _, _, _, money, cod, _, itemCount = try(GetInboxHeaderInfo, i)
		if (tonumber(ME.Plain(cod)) or 0) == 0 and ((tonumber(ME.Plain(money)) or 0) > 0 or (tonumber(ME.Plain(itemCount)) or 0) > 0) then count = count + 1 end
	end
	return count
end

function Mail:UpdateButton()
	if not button then return end
	local show = mailOpen and ME.db.qol.openMail ~= false and not ME.Providers:Yield("openMail")
	button:SetShown(show)
	if not show then return end
	local n = takeable()
	button.button:SetText(run and "Opening..." or (n > 0 and ("Open all (%d)"):format(n) or "Open all"))
	button.button:SetEnabled(n > 0 and not run)
	button:Place()
end

local function ensureButton()
	if button then return button end
	-- Below the mailbox, moving left past Postal's and the game's buttons
	-- if it would touch them.
	button = ME.QoL.WindowButton("ClassEverythingOpenMail", G("MailFrame"), "Open all", 110,
		{ "PostalOpenAllButton", "Postal_OpenAllMenuButton", "OpenAllMail", "MailFrameTab2", "MailFrameTab1" })
	if not button then return nil end
	local b = button.button
	b:SetScript("OnClick", function() Mail:OpenAll() end)
	b:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Open all")
		GameTooltip:AddLine("Takes the gold and items from all your mail, a few at a time. Mail with cash on delivery is left alone; it stops when your bags are full.", 1, 1, 1, true)
		local s = Mail:Sales(7)
		if s.count > 0 then GameTooltip:AddDoubleLine(("Auction sales, last 7 days (%d)"):format(s.count), ME.Value.Money(s.total), 0.8, 0.8, 0.8, 1, 0.82, 0) end
		GameTooltip:Show()
	end)
	b:HookScript("OnLeave", function() GameTooltip:Hide() end)
	button:Hide()
	return button
end

function Mail:OnLogin()
	ME:On("MAIL_SHOW", function()
		mailOpen = true
		ensureButton()
		Mail:UpdateButton()
		ME.After(0.1, function() ME.Call("Mailbox button", function() Mail:UpdateButton() end) end)
	end)
	ME:On("MAIL_CLOSED", function()
		mailOpen = false
		if run then finish() end
		if button then
			if GameTooltip.IsOwned and GameTooltip:IsOwned(button.button) then GameTooltip:Hide() end
			button:Hide()
		end
	end)
	ME:On("MAIL_INBOX_UPDATE", function()
		if run then run.waitUntil = nil end
		if mailOpen then Mail:UpdateButton() end
	end)
	ME:On("UI_ERROR_MESSAGE", function(_, msg)
		msg = ME.Plain(msg)
		if run and msg and (msg == G("ERR_INV_FULL") or msg == G("ERR_BAG_FULL")) then finish("full") end
	end)
	ME:Listen("PROVIDERS_CHANGED", function() Mail:UpdateButton() end)
	-- Auction payments, whoever takes them (this button, Postal, a click).
	for _, name in ipairs({ "TakeInboxMoney", "AutoLootMailItem" }) do
		if type(G(name)) == "function" then hooksecurefunc(name, function(index) ME.Call("Mailbox sale", noteSale, index) end) end
	end
end
