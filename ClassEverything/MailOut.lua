-- ClassEverything: mail your herbs to an alt.
--
--   * "Mail herbs" below the mailbox window: one click attaches every herb
--     in your bags and sends them to the character you named, twelve
--     stacks a mail, one mail after the other.
--   * By itself when you open a mailbox, if you turn that on (off by
--     default). Hold Shift while opening the mailbox to skip it once.
--   * Ore, bars, stones and gems go too if you turn that on.
--
-- Nothing is sent without a name you set yourself, and never to the
-- character you are on. Each slot is read again just before it is
-- attached, so an item moved or sold meanwhile is simply left out. Bound
-- items and herb seeds stay with you. A mail that fails stops the run and
-- puts the attached items back.
local _, ME = ...
local Out = ME:NewModule("MailOut")
local FX = ME.FX

local function G(name) return rawget(_G, name) end
local function db() return ME.db.mailout end

local mailOpen = false
local run          -- the sending in progress
local button, panel

-- Seeds are for your own camp, not for the alt.
local SEEDS = { [268415] = true, [268416] = true, [268417] = true, [268418] = true }

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function plural(n, one, many) return n == 1 and one or (many or one .. "s") end

---------------------------------------------------------------------------
-- Who and what
---------------------------------------------------------------------------
-- Who gets them is kept per character (account-wide, ME.root.mailTo), not
-- in the profile: characters that share a profile would otherwise share the
-- name, and your alt would be told to mail its herbs to itself.
local function store()
	ME.root.mailTo = ME.root.mailTo or {}
	return ME.root.mailTo
end
local myFull
-- Your full name is part of the key: where the game gives two characters
-- the same first name ("El" Incendio, "El" Montero), the add-on's own
-- character key can be the same for both.
local function key()
	local full = myFull and myFull()
	return (ME.charKey or "?") .. (full and ("|" .. full) or "")
end

Out.StoreKey = function() return key() end

function Out:Recipient()
	local to = trim(store()[key()])
	return to ~= "" and to or nil
end

local function myName()
	local n = G("UnitName") and ME.Plain((UnitName("player")))
	return type(n) == "string" and n or nil
end
local function squash(s) return (tostring(s or ""):gsub("[%s%-']", ""):lower()) end
-- What tells this character apart after its first name: the second part
-- the game gives for you (on some servers a surname: "El" "Incendio"), else
-- the realm.
local function mySuffix()
	local _, second = ME.Try(G("UnitName"), "player")
	second = ME.Plain(second)
	if type(second) == "string" and second ~= "" then return second end
	local realm = (G("GetNormalizedRealmName") and ME.Plain((ME.Try(GetNormalizedRealmName))))
		or (G("GetRealmName") and ME.Plain((ME.Try(GetRealmName))))
	return type(realm) == "string" and realm ~= "" and realm or nil
end
-- "Name-Rest" split at the first hyphen (Rest may be empty).
local function split(name)
	local n, rest = tostring(name or ""):match("^([^%-]*)%-?(.*)$")
	return n or "", rest or ""
end
-- Whether a name you typed is the character you are on. The whole name
-- counts: "El-Montero" is not "El" "Incendio", though both start with El.
function Out:IsMe(name)
	local me = myName()
	if not me then return false end
	local n, rest = split(name)
	if n:lower() ~= me:lower() then return false end
	if rest == "" then return true end -- just the first name: could be you
	local suf = mySuffix()
	return suf == nil or squash(rest) == squash(suf)
end
-- How you are named, in full ("El-Incendio", or "Name" when the game gives
-- no second part).
function myFull()
	local _, second = ME.Try(G("UnitName"), "player")
	second = ME.Plain(second)
	local me = myName()
	if me and type(second) == "string" and second ~= "" then return me .. "-" .. second end
	return me
end
Out.MyFull = myFull

-- Your other characters that this add-on has seen: on your realm by name,
-- the others as Name-Realm (on servers where the second part is a surname,
-- that is the name to mail).
function Out:Alts()
	local same, other = {}, {}
	local mine = tostring(ME.charKey or "")
	local _, realm = mine:match("^(.-)%-(.*)$")
	for k in pairs(ME.root.chars or {}) do
		k = tostring(k)
		local n, r = k:match("^(.-)%-(.*)$")
		if n and n ~= "" and k ~= mine and r ~= "" and not self:IsMe(k) then
			if r == realm then same[#same + 1] = n else other[#other + 1] = n .. "-" .. r end
		end
	end
	table.sort(same)
	table.sort(other)
	for _, n in ipairs(other) do same[#same + 1] = n end
	return same
end
function Out:KnownAlt(name)
	local want = squash(name)
	for _, n in ipairs(self:Alts()) do if squash(n) == want then return n end end
end
-- Characters you have logged in on with this add-on, by full name (kept
-- at each login): only these can have the game's question answered.
local function seen()
	ME.root.mailSeen = ME.root.mailSeen or {}
	return ME.root.mailSeen
end
function Out:NoteMe()
	local full, k = myFull and myFull(), ME.charKey
	if full then seen()[squash(full)] = true end
	if k then seen()[squash(k)] = true end
end
-- Yours for sure: a character you have played with the add-on, not this one.
function Out:Own(name)
	if not name or self:IsMe(name) then return false end
	return seen()[squash(name)] == true or self:KnownAlt(name) ~= nil
end

-- Sets who gets the mail ("" for nobody). Says what it understood.
function Out:SetRecipient(name, quiet)
	name = trim(name)
	local known = self:KnownAlt(name)
	if known then name = known end
	local changed = name ~= trim(store()[key()])
	store()[key()] = name
	if changed and not quiet then
		if name == "" then ME:Print("Mail herbs: nobody set, nothing will be sent.")
		elseif self:IsMe(name) and select(2, split(name)) == "" and select(2, split(myFull())) ~= "" then
			ME:Print(("Mail herbs: '%s' alone could be you (%s). Type the whole name of the character who gets them, like %s-Othername."):format(name, tostring(myFull()), name))
		elseif self:IsMe(name) then ME:Print(("Mail herbs: %s is the character you are logged in as, and mail cannot go to yourself. Pick the alt that should get them (right-click the button)."):format(name))
		elseif known then ME:Print(("Mail herbs: they go to %s (your character)."):format(name))
		else ME:Print(("Mail herbs: they go to |cffffd100%s|r. This add-on has not seen a character of yours by that name on this realm, so check the spelling: mail to a wrong name cannot be taken back."):format(name)) end
	end
	self:Refresh()
	return name
end

-- Item IDs that go: id -> "herb" or "ore".
local function wanted()
	local set = {}
	-- (Without the herb part, on a bank alt, the game's own item kinds say it: slotItem.)
	if db().herbs ~= false and ME.Herbs then
		for _, id in ipairs(ME.Herbs.ItemIDs()) do if not SEEDS[id] then set[id] = "herb" end end
	end
	if db().ore and ME.Mining then
		for _, id in ipairs(ME.Mining.ItemIDs()) do set[id] = set[id] or "ore" end
		for _, r in ipairs(ME.Smelt and ME.Smelt.RECIPES or {}) do set[r[3]] = set[r[3]] or "ore" end
	end
	if db().cloth then
		for _, id in ipairs(Out.CLOTH) do set[id] = set[id] or "cloth" end
	end
	return set
end

-- Cloth: the game's own item type (Trade Goods, Cloth), so every cloth and
-- bolt counts, with the usual ones listed for when the type is not known yet.
Out.CLOTH = { 2589, 2996, 2592, 2997, 4306, 4305, 4338, 4339, 14047, 14048, 14256, 14342 }
local kindKnown = {}
local function tradeKind(id)
	if kindKnown[id] ~= nil then return kindKnown[id] end
	local get = (G("C_Item") and C_Item.GetItemInfoInstant) or G("GetItemInfoInstant")
	if not get then return false end
	-- pcall itself: ME.Try keeps only four of the answers.
	local ok, _, _, _, _, _, class, sub = pcall(get, id)
	if not ok then return false end
	class, sub = ME.Plain(class), ME.Plain(sub)
	if class == nil then return false end -- not known yet: ask again later
	local E = G("Enum")
	local TG = E and E.ItemClass and E.ItemClass.Tradegoods or 7
	local S = E and E.ItemTradeGoodsSubclass or {}
	local kind = false
	if class == TG then
		kind = sub == (S.Cloth or 5) and "cloth" or sub == (S.Herb or 9) and "herb" or sub == (S.MetalAndStone or 7) and "ore"
	end
	kindKnown[id] = kind
	return kind
end
function Out.IsCloth(id) return tradeKind(id) == "cloth" end

local function maxAttach() return math.max(1, math.min(tonumber(G("ATTACHMENTS_MAX_SEND")) or 12, 16)) end

-- One bag slot, if it holds something that goes: id, count, link.
local function slotItem(set, bag, slot)
	local C = G("C_Container")
	local item = ME.Try(C.GetContainerItemInfo, bag, slot)
	if type(item) ~= "table" then return nil end
	local id = ME.Plain(item.itemID)
	if id and not set[id] and db().cloth and Out.IsCloth(id) then set[id] = "cloth" end
	if id and not set[id] and not ME.Herbs then
		local k = tradeKind(id)
		if (k == "herb" and db().herbs ~= false and not SEEDS[id]) or (k == "ore" and db().ore) then set[id] = k end
	end
	if not (id and set[id]) or ME.Bool(item.isLocked) or ME.Bool(item.isBound) then return nil end
	return id, tonumber(ME.Plain(item.stackCount)) or 1, ME.Plain(item.hyperlink)
end

-- What would go: { { bag, slot, id, count, link } }, and the sums
-- { stacks, count, mails, postage (copper, 30c a stack), herbs, ore }.
function Out:List()
	local C = G("C_Container")
	local list, sum = {}, { stacks = 0, count = 0, mails = 0, postage = 0, herbs = 0, ore = 0, cloth = 0 }
	if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return list, sum end
	local set = wanted()
	for _, bag in ipairs(ME.BagIDs()) do
		for slot = 1, tonumber(ME.Plain((ME.Try(C.GetContainerNumSlots, bag)))) or 0 do
			local id, count, link = slotItem(set, bag, slot)
			if id then
				list[#list + 1] = { bag = bag, slot = slot, id = id, count = count, link = link }
				sum.stacks, sum.count = sum.stacks + 1, sum.count + count
				local k = set[id] == "herb" and "herbs" or set[id]
				sum[k] = (sum[k] or 0) + 1
			end
		end
	end
	sum.mails = math.ceil(sum.stacks / maxAttach())
	sum.postage = sum.stacks * 30
	return list, sum
end

-- "herbs", "ore" or "herbs and ore": what is switched on.
function Out:What()
	local parts = {}
	if db().herbs ~= false then parts[#parts + 1] = "herbs" end
	if db().ore then parts[#parts + 1] = "ore" end
	if db().cloth then parts[#parts + 1] = "cloth" end
	if #parts == 0 then return "herbs" end
	if #parts == 1 then return parts[1] end
	return table.concat(parts, ", ", 1, #parts - 1) .. " and " .. parts[#parts]
end

-- Something already attached on the Send Mail tab (a mail you are writing).
local function attached()
	local get = G("GetSendMailItem")
	if not get then return 0 end
	local n = 0
	for i = 1, maxAttach() do if ME.Plain((ME.Try(get, i))) then n = n + 1 end end
	return n
end

-- Why nothing can be sent right now (nil: it can), and the list if it can.
function Out:Check()
	if not mailOpen then return "Open a mailbox first." end
	if not (G("SendMail") and G("ClickSendMailItemButton") and G("GetSendMailItem") and G("C_Container") and C_Container.PickupContainerItem) then
		return "This game client gives add-ons no way to send mail."
	end
	local to = self:Recipient()
	if not to then return "Say who gets them first (right-click the button, or /ce mailherbs Name)." end
	if self:IsMe(to) then return ("%s is the character you are logged in as (%s). Pick another character to send to."):format(to, tostring(myFull())) end
	if run then return "Already sending." end
	local list, sum = self:List()
	if #list == 0 then return ("No %s in your bags to send."):format(self:What()) end
	if attached() > 0 then return "The Send Mail tab already has items attached. Send or clear that mail first." end
	if G("GetCursorInfo") and ME.Plain((ME.Try(GetCursorInfo))) then return "Put down what is on your cursor first." end
	local money = G("GetMoney") and tonumber(ME.Plain((ME.Try(GetMoney))))
	if money and money < math.min(sum.stacks, maxAttach()) * 30 then return "Not enough money for the postage." end
	return nil, list, sum
end

---------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------
local function clearAttached()
	if G("ClearSendMail") then pcall(ClearSendMail) end
	if G("ClearCursor") then pcall(ClearCursor) end
end

local function finish(why)
	local r = run
	if not r then return end
	if r.ticker then r.ticker:Cancel() end
	run = nil
	if why and why ~= "done" and r.state ~= "fill" then clearAttached() end
	local text
	if r.stacks > 0 then
		text = ("Mailed %d %s (%d %s) to %s in %d %s, postage %s."):format(r.stacks, plural(r.stacks, "stack"), r.count, plural(r.count, "item"),
			r.to, r.mails, plural(r.mails, "mail"), ME.Value.Money(r.cost))
	else
		text = ("Nothing was mailed to %s."):format(r.to)
	end
	if why == "failed" then text = text .. (" Stopped: the game refused the mail%s. Is the name right, and a character of your faction on this realm?"):format(r.error and (" (" .. r.error .. ")") or "")
	elseif why == "timeout" then text = text .. " Stopped: the game did not answer."
	elseif why == "money" then text = text .. " Stopped: not enough money for the postage."
	elseif why == "closed" then text = text .. " Stopped: the mailbox closed."
	elseif why == "attach" then text = text .. " Stopped: the items could not be attached."
	elseif why == "cancelled" then text = text .. " Stopped: the game's question about the mail was cancelled." end
	if (r.skipped or 0) > 0 and why ~= "attach" then text = text .. (" %d %s left in your bags (moved or in use)."):format(r.skipped, plural(r.skipped, "stack")) end
	ME:Print(text)
	ME:Fire("MAILOUT_DONE", r.stacks, r.count, r.to, why)
	Out:Refresh()
end

-- Attaches the next stacks, up to a mail's worth. Returns how many.
local function fill(r)
	local C, set, n = G("C_Container"), wanted(), 0
	r.batch = { stacks = 0, count = 0 }
	while n < maxAttach() and #r.queue > 0 do
		local q = table.remove(r.queue, 1)
		-- Still the same thing in that slot?
		local id, count = slotItem(set, q.bag, q.slot)
		local ok = id == q.id
		if ok then
			if G("ClearCursor") then pcall(ClearCursor) end
			ok = pcall(C.PickupContainerItem, q.bag, q.slot) and pcall(ClickSendMailItemButton, n + 1)
			ok = ok and ME.Plain((ME.Try(GetSendMailItem, n + 1))) ~= nil
			-- Not taken: back into the bag it goes.
			if not ok and G("ClearCursor") then pcall(ClearCursor) end
		end
		if ok then
			n = n + 1
			r.batch.stacks, r.batch.count = r.batch.stacks + 1, r.batch.count + count
		else
			r.skipped = (r.skipped or 0) + 1
		end
	end
	return n
end

local function step()
	local r = run
	if not r then return end
	if not mailOpen then finish("closed") return end
	local now = GetTime()
	if r.at and now < r.at then return end
	if r.state == "fill" then
		if #r.queue == 0 then finish("done") return end
		if fill(r) == 0 then finish(r.stacks > 0 and "done" or "attach") return end
		r.state, r.at = "ready", now + 0.3
	elseif r.state == "ready" then
		local price = G("GetSendMailPrice") and tonumber(ME.Plain((ME.Try(GetSendMailPrice)))) or r.batch.stacks * 30
		local money = G("GetMoney") and tonumber(ME.Plain((ME.Try(GetMoney))))
		if money and money < price then finish("money") return end
		r.batch.cost = price
		-- Only the items: no gold, no cash on delivery.
		if G("SetSendMailMoney") then pcall(SetSendMailMoney, 0) end
		if G("SetSendMailCOD") then pcall(SetSendMailCOD, 0) end
		r.state, r.at, r.deadline = "wait", nil, now + 12
		local ok, err = pcall(SendMail, r.to, r.subject, "")
		if not ok then r.error = tostring(err) finish("failed") end
	elseif r.state == "wait" then
		-- The game's own "someone you don't know" question holds the mail
		-- until it is answered: wait as long as it is up. Answered for you
		-- only with 'Accept for my own bank alt' on, only when it names the
		-- character you saved exactly, and only if that is one of yours.
		local ask = Out.AskFrame(r.to)
		if ask then
			r.asked, r.askGone = true, nil
			r.deadline = now + 12
			if db().acceptOwn and not r.noAccept then
				if not Out:Own(r.to) then
					r.noAccept = true
					ME:Print(("Mail herbs: not accepting the game's question for you: %s is not a character you have logged in on with this add-on. Accept it yourself, or log in on %s once."):format(r.to, r.to))
				else
					local b = Out.AcceptButton(ask)
					r.askSince = r.askSince or now
					if not b then
						if now - r.askSince > 6 then
							r.noAccept = true
							ME:Print("Mail herbs: found the game's question but not its Accept button, so press it yourself. What is on screen:")
							Out:PopupReport()
						end
					elseif ME.Bool(b:IsEnabled()) and ME.Bool(b:IsShown()) then
						-- Only once the game lets Accept be pressed (after its countdown).
						if not r.clickedAt then
							r.clickedAt = now
							r.presses = (r.presses or 0) + 1
							pcall(b.Click, b, "LeftButton")
						elseif now - r.clickedAt > 4 then
							-- Still there: the game did not let an add-on press it.
							r.noAccept = true
							ME:Print("Mail herbs: pressed Accept but the game did not take it from an add-on. Press it yourself; the mail waits for you. What is on screen:")
							Out:PopupReport()
						end
					elseif now - r.askSince > 20 then
						r.noAccept = true
						ME:Print("Mail herbs: the game's Accept stayed greyed, so press it yourself. What is on screen:")
						Out:PopupReport()
					end
				end
			elseif not Out.toldAsk then
				Out.toldAsk = true
				ME:Print(("Mail herbs: the game asks before mail goes to a character it does not know as a friend or guildmate. Accept it to send, Cancel to stop. To have it accepted for you when it names %s, turn on 'Accept for my own bank alt' (right-click Mail herbs)."):format(r.to))
			end
		elseif r.asked then
			r.askGone = r.askGone or now
			-- Answered: the next mail may be asked about again.
			r.clickedAt, r.askSince = nil, nil
			if now - r.askGone > 6 then finish("cancelled") end
		else
			-- Nothing found that names the alt: with accepting on, say what
			-- is on screen once (a question this add-on cannot see).
			r.waitSince = r.waitSince or now
			if db().acceptOwn and not r.toldNone and now - r.waitSince > 5 and (#Out.Dialogs(true) > 0 or (Out.locked or 0) > 0) then
				r.toldNone = true
				if (Out.locked or 0) > 0 then
					ME:Print(("Mail herbs: the game most likely asks about mail to %s in a protected window that add-ons may not read or press, so Accept has to be pressed by you. The add-on keeps going once you do. ('Accept for my own bank alt' can be turned off: it cannot help with this question.)"):format(r.to))
				else
					ME:Print(("Mail herbs: waiting for the mail to go, but found no question naming %s to accept. If the game is asking, press Accept yourself. What is on screen:"):format(r.to))
					Out:PopupReport()
				end
			end
			-- A game popup still up (one this add-on cannot read): keep waiting.
			if #Out.Dialogs(false) > 0 then r.deadline = math.max(r.deadline, now + 2) end
			-- A protected window may hold the question: give you a minute to answer it.
			if (Out.locked or 0) > 0 then r.deadline = math.max(r.deadline, r.waitSince + 60) end
			if now > r.deadline then finish("timeout") end
		end
	end
end

-- The game's question about the mail on screen (a dialog naming who it is for).
-- The name must stand on its own in the text: El-Montero is not
-- El-Monteros (a realm after it, El-Montero-Realm, is still the name).
local function names(text, want)
	local from = 1
	while true do
		local a, b = text:find(want, from, true)
		if not a then return false end
		local before, after = text:sub(a - 1, a - 1), text:sub(b + 1, b + 1)
		if not before:find("[%w%-]") and not after:find("%w") then return true end
		from = b + 1
	end
end
Out.Names = names

-- A protected (forbidden) game window: an add-on may not even ask whether
-- it is shown, so it is left alone and only counted.
local function forbidden(f)
	if type(f) ~= "table" or not f.IsForbidden then return false end
	local ok, v = pcall(f.IsForbidden, f)
	return not ok or ME.Bool(v)
end
Out.Forbidden = forbidden
local function shown(f)
	if type(f) ~= "table" or not f.IsShown or forbidden(f) then return false end
	local ok, v = pcall(f.IsShown, f)
	return ok and ME.Bool(v)
end
-- Every piece of text a frame shows, a few levels down.
local function texts(f, depth, out)
	out = out or {}
	if f.GetRegions then
		for _, r in ipairs({ f:GetRegions() }) do
			if r.GetObjectType and r:GetObjectType() == "FontString" and shown(r) then
				local t = ME.Plain(r:GetText())
				if type(t) == "string" and t ~= "" then out[#out + 1] = t end
			end
		end
	end
	if depth > 0 and f.GetChildren then
		for _, c in ipairs({ f:GetChildren() }) do
			if shown(c) then texts(c, depth - 1, out) end
		end
	end
	return out
end
local function textOf(f)
	local fs = f.text or f.Text or (f.GetTextFontString and f:GetTextFontString())
	local t = fs and fs.GetText and ME.Plain(fs:GetText())
	if type(t) == "string" and t ~= "" then return t end
	return table.concat(texts(f, 2), "\n")
end
Out.TextOf = textOf

-- The dialogs on screen: the game's popups first, then any other
-- dialog-like window (some clients and skins use their own).
local DIALOG_STRATA = { DIALOG = true, FULLSCREEN_DIALOG = true, FULLSCREEN = true, TOOLTIP = false }
function Out.Dialogs(wide)
	local list, seen = {}, {}
	local function add(f)
		if shown(f) and not seen[f] then seen[f] = true list[#list + 1] = f end
	end
	for i = 1, tonumber(G("STATICPOPUP_NUMDIALOGS")) or 4 do add(G("StaticPopup" .. i)) end
	local disp = G("StaticPopup_DisplayedFrames")
	if type(disp) == "table" then for _, f in pairs(disp) do add(f) end end
	local locked = 0
	if wide and G("UIParent") and UIParent.GetChildren then
		for _, f in ipairs({ UIParent:GetChildren() }) do
			if forbidden(f) then
				locked = locked + 1
			elseif shown(f) and f.GetFrameStrata then
				local ok, strata = pcall(f.GetFrameStrata, f)
				if ok and DIALOG_STRATA[strata] then add(f) end
			end
		end
		Out.locked = locked
	end
	return list
end

function Out.AskFrame(to)
	local want = tostring(to or ""):lower()
	if want == "" then return nil end
	for _, f in ipairs(Out.Dialogs(false)) do
		if names(textOf(f):lower(), want) then return f end
	end
	-- Not one of the game's popups: look wider, at most once a second.
	local now = GetTime()
	if (Out.wideAt or 0) + 1 > now then return Out.wideHit end
	Out.wideAt, Out.wideHit = now, nil
	for _, f in ipairs(Out.Dialogs(true)) do
		if names(textOf(f):lower(), want) then Out.wideHit = f return f end
	end
	return nil
end

-- The Accept button of a dialog (also one counting down, "Accept (3)").
local ACCEPTS
local function acceptWords()
	if ACCEPTS then return ACCEPTS end
	ACCEPTS = { "accept", "yes", "okay", "ok", "send" }
	for _, g in ipairs({ "ACCEPT", "YES", "OKAY", "SEND_LABEL" }) do
		local v = G(g)
		if type(v) == "string" and v ~= "" then ACCEPTS[#ACCEPTS + 1] = v:lower() end
	end
	return ACCEPTS
end
local function buttonText(b)
	local t = (b.GetText and ME.Plain(b:GetText())) or (b.Text and b.Text.GetText and ME.Plain(b.Text:GetText()))
	if not t and b.GetFontString then local fs = b:GetFontString() t = fs and ME.Plain(fs:GetText()) end
	return type(t) == "string" and t or nil
end
local function isAccept(b)
	local t = buttonText(b)
	if not t then return false end
	t = t:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", "")
	for _, w in ipairs(acceptWords()) do
		if t == w or t:sub(1, #w + 1) == w .. " " or t:sub(1, #w + 1) == w .. "(" then return true end
	end
	return false
end
local function buttons(f, depth, out)
	out = out or {}
	if f.GetChildren then
		for _, c in ipairs({ f:GetChildren() }) do
			if c.GetObjectType and c:GetObjectType() == "Button" then out[#out + 1] = c end
			if depth > 0 then buttons(c, depth - 1, out) end
		end
	end
	return out
end
function Out.AcceptButton(f)
	local name = f.GetName and f:GetName()
	for _, b in ipairs({ f.button1, f.Button1, name and G(name .. "Button1") }) do
		if type(b) == "table" and b.Click then return b end
	end
	for _, b in ipairs(buttons(f, 3)) do
		if shown(b) and isAccept(b) then return b end
	end
	return nil
end

-- /ce mailherbs popup: what dialogs are on screen, to sort out one this
-- add-on cannot find or press.
function Out:PopupReport()
	local list = Out.Dialogs(true)
	if #list == 0 then
		ME:Print("Mail herbs: no dialog on screen that an add-on may read. Run this while the game's question is up.")
		if (Out.locked or 0) > 0 then ME:Print(("%d protected game window(s) skipped: add-ons may not read or press those."):format(Out.locked)) end
		return
	end
	for _, f in ipairs(list) do
		local name = f.GetName and f:GetName() or "(no name)"
		local which = f.which and (" which=" .. tostring(f.which)) or ""
		local t = textOf(f):gsub("\n", " / ")
		if #t > 90 then t = t:sub(1, 90) .. "..." end
		local bl = {}
		for _, b in ipairs(buttons(f, 3)) do
			if shown(b) then
				local bt = buttonText(b)
				if bt then bl[#bl + 1] = ("%s%s%s"):format(bt, b.IsEnabled and not b:IsEnabled() and " (greyed)" or "", isAccept(b) and " *" or "") end
			end
		end
		ME:Print(("Dialog %s%s [%s]: \"%s\" buttons: %s"):format(name, which, tostring(f.GetFrameStrata and f:GetFrameStrata() or "?"), t, #bl > 0 and table.concat(bl, ", ") or "none"))
	end
	local to = Out:Recipient()
	if to then
		local ask = Out.AskFrame(to)
		ME:Print(ask and ("The question for %s: found (%s), Accept button: %s."):format(to, tostring(ask:GetName() or "no name"), Out.AcceptButton(ask) and "found" or "not found")
			or ("No dialog naming %s found."):format(to))
	end
	if (Out.locked or 0) > 0 then
		ME:Print(("%d protected game window(s) skipped: add-ons may not read or press those."):format(Out.locked))
	end
end
function Out.AskShown(to) return Out.AskFrame(to) ~= nil end

-- Sends what Check() allows. manual: from a click (says why not).
function Out:Send(manual)
	local why, list = self:Check()
	if why then
		if manual then ME:Print("Mail herbs: " .. why) end
		return false, why
	end
	local what = self:What()
	run = { to = self:Recipient(), queue = list, state = "fill", stacks = 0, count = 0, mails = 0, cost = 0, manual = manual,
		subject = what:sub(1, 1):upper() .. what:sub(2) }
	self:Refresh()
	step()
	if run then run.ticker = ME.NewTicker(0.2, function() ME.Call("Mail herbs", step) end) end
	return true
end

function Out:Busy() return run ~= nil end

-- /ce mailherbs bags: which bags are read and what goes from each.
function Out:BagReport()
	local C = G("C_Container")
	local set, lines = wanted(), {}
	local counted = {}
	for _, b in ipairs(ME.BagIDs()) do counted[b] = true end
	local last = 0
	for b in pairs(counted) do if b > last then last = b end end
	for bag = 0, last + 1 do
		local slots = C and tonumber(ME.Plain((ME.Try(C.GetContainerNumSlots, bag)))) or 0
		if slots > 0 or counted[bag] then
			local stacks = 0
			for slot = 1, slots do if slotItem(set, bag, slot) then stacks = stacks + 1 end end
			local name = C and C.GetBagName and ME.Plain((ME.Try(C.GetBagName, bag)))
			lines[#lines + 1] = ("  bag %d%s: %d slots, %d %s to send%s"):format(bag, name and (" (" .. tostring(name) .. ")") or "", slots, stacks,
				plural(stacks, "stack"), counted[bag] and "" or " |cffff8866(not read: not one of your carried bags)|r")
		end
	end
	local n1, n2 = ME.Try(G("UnitName"), "player")
	ME:Print(("Name parts from the game: %s / %s; realm: %s; add-on key: %s."):format(tostring(ME.Plain(n1)), tostring(ME.Plain(n2)),
		tostring(G("GetRealmName") and ME.Plain((ME.Try(GetRealmName)))), tostring(ME.charKey)))
	ME:Print(("Mail herbs reads bags %s. Logged in as %s, sending to %s."):format(table.concat(ME.BagIDs(), ", "), tostring(myFull()), tostring(self:Recipient() or "nobody yet")))
	for _, l in ipairs(lines) do ME:Print(l) end
end

---------------------------------------------------------------------------
-- The button below the mailbox
---------------------------------------------------------------------------
local function rectOf(f)
	if type(f) ~= "table" or not f.GetLeft or not (f.IsShown and f:IsShown()) then return nil end
	local l, b, w, h = ME.Plain(f:GetLeft()), ME.Plain(f:GetBottom()), ME.Plain(f:GetWidth()), ME.Plain(f:GetHeight())
	if not (l and b and w and h) then return nil end
	return l, b, l + w, b + h
end
local function touches(a, b)
	local al, ab, ar, at = rectOf(a)
	local bl, bb, br, bt = rectOf(b)
	if not (al and bl) then return false end
	return al < br + 4 and bl < ar + 4 and ab < bt + 2 and bb < at + 2
end

local AVOID = { "ClassEverythingOpenMail", "PostalOpenAllButton", "Postal_OpenAllMenuButton", "OpenAllMail", "MailFrameTab2", "MailFrameTab1" }
local W_BUTTON = 150

local function ensureButton()
	if button then return button end
	local parent = G("MailFrame")
	button = ME.QoL.WindowButton("ClassEverythingMailHerbs", parent, "Mail herbs", W_BUTTON, AVOID)
	if not button then return nil end
	-- Beside the other buttons below the mailbox while there is room, else
	-- a row further down.
	function button:Place()
		local function try(y)
			local x = -6
			for _ = 1, 5 do
				self:ClearAllPoints()
				self:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", x, y)
				local hit
				for _, other in ipairs(AVOID) do
					local f = G(other)
					if f and f ~= self and touches(self, f) then hit = f break end
				end
				if not hit then
					local l, pl = ME.Plain(self:GetLeft()), ME.Plain(parent:GetLeft())
					return not (l and pl) or l >= pl
				end
				x = x - (ME.Plain(hit:GetWidth()) or 0) - 6
			end
			return false
		end
		if try(-3) or try(-31) or try(-59) then return end
		self:ClearAllPoints()
		self:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", -6, -59)
	end
	local b = button.button
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnClick", function(_, mouse)
		if mouse == "RightButton" or not Out:Recipient() then Out:TogglePanel(true) return end
		Out:Send(true)
	end)
	b:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Mail herbs")
		local to = Out:Recipient()
		local _, sum = Out:List()
		if not to then
			GameTooltip:AddLine("Click to say which character gets them.", 1, 1, 1, true)
		else
			GameTooltip:AddLine(("Sends the %s in your bags to %s, twelve stacks a mail."):format(Out:What(), to), 1, 1, 1, true)
			if sum.stacks > 0 then
				GameTooltip:AddDoubleLine(("%d %s, %d %s"):format(sum.stacks, plural(sum.stacks, "stack"), sum.mails, plural(sum.mails, "mail")),
					"postage " .. ME.Value.Money(sum.postage), 0.8, 0.8, 0.8, 1, 0.82, 0)
			end
			local why = Out:Check()
			if why and not run then GameTooltip:AddLine(why, 1, 0.5, 0.4, true) end
		end
		GameTooltip:AddLine(db().auto and "Sends by itself when you open a mailbox (hold Shift to skip)." or "Right-click: who gets them, and sending by itself.", 0.6, 0.6, 0.6, true)
		if db().auto then GameTooltip:AddLine("Right-click: settings.", 0.6, 0.6, 0.6, true) end
		GameTooltip:Show()
	end)
	b:HookScript("OnLeave", function() GameTooltip:Hide() end)
	button:Hide()
	return button
end

function Out:UpdateButton()
	if not button then return end
	local show = mailOpen and db().button ~= false
	button:SetShown(show)
	if not show then return end
	local _, sum = self:List()
	local to = self:Recipient()
	button.button:SetText(run and "Mailing..." or (not to and "Mail herbs: set up") or (sum.stacks > 0 and ("Mail herbs (%d)"):format(sum.stacks) or "Mail herbs"))
	button.button:SetEnabled(not run and (not to or (sum.stacks > 0 and not self:IsMe(to))))
	button:Place()
end

---------------------------------------------------------------------------
-- The settings panel
---------------------------------------------------------------------------
local PW = 320

local function toggle(parent, y, label, tip, get, set)
	local b = FX.Button(parent, "", PW - 24, 22)
	b:SetPoint("TOPLEFT", 12, y)
	b.text:SetJustifyH("LEFT")
	function b:Sync()
		local on = get() and true or false
		self:SetText(("%s: %s"):format(label, on and "|cff40ff40on|r" or "off"))
		self:SetSelected(on)
	end
	b:SetScript("OnClick", function(self) set(not get()) Out:Refresh() end)
	b:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(label)
		GameTooltip:AddLine(tip, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	b:HookScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

local function buildPanel()
	panel = CreateFrame("Frame", "ClassEverythingMailOut", UIParent)
	panel:SetSize(PW, 300)
	panel:SetFrameStrata("HIGH")
	ME:MakeMovable(panel, "mailout", "Mail herbs", "CENTER", 280, 60)
	if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingMailOut") end
	panel.w = FX.Window(panel, { title = "Mail herbs to an alt", subtitle = true, icon = "Interface\\Icons\\INV_Letter_15", header = 40, accent = { 0.45, 0.8, 0.45 } })
	panel:EnableMouse(true)

	local lbl = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(lbl, 11)
	lbl:SetPoint("TOPLEFT", 12, -54)
	lbl:SetText("Send to")
	local eb = CreateFrame("EditBox", "ClassEverythingMailOutName", panel)
	eb:SetSize(PW - 24 - 60, 20)
	eb:SetPoint("TOPLEFT", 72, -50)
	eb:SetAutoFocus(false)
	eb:SetFontObject("GameFontHighlightSmall")
	eb:SetTextInsets(6, 6, 0, 0)
	eb:SetMaxLetters(40)
	local bg = eb:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(1, 1, 1, 0.05)
	FX.Border(eb, 1, 1, 1, 1, 0.12)
	local function commit(self)
		self:ClearFocus()
		if trim(self:GetText()) ~= (Out:Recipient() or "") then Out:SetRecipient(self:GetText()) end
	end
	eb:SetScript("OnEnterPressed", commit)
	eb:SetScript("OnEditFocusLost", commit)
	eb:SetScript("OnEscapePressed", function(self) self:SetText(Out:Recipient() or "") self:ClearFocus() end)
	panel.name = eb

	-- Your characters, one click each.
	panel.altsLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(panel.altsLabel, 10)
	panel.altsLabel:SetPoint("TOPLEFT", 12, -78)
	panel.altsLabel:SetPoint("RIGHT", -12, 0)
	panel.altsLabel:SetJustifyH("LEFT")
	panel.altsLabel:SetTextColor(unpack(FX.UI.dim))
	panel.alts = {}

	panel.toggles = {
		toggle(panel, 0, "Herbs", "Every herb in your bags, and the scarce finds that come with them. Herb seeds and bound items stay with you.",
			function() return db().herbs ~= false end, function(v) db().herbs = v end),
		toggle(panel, 0, "Ore, bars, stones and gems", "What mining and smelting bring goes too.",
			function() return db().ore end, function(v) db().ore = v end),
		toggle(panel, 0, "Cloth", "Every cloth in your bags: linen, wool, silk, mageweave, runecloth, felcloth, mooncloth and their bolts. Bound cloth stays.",
			function() return db().cloth end, function(v) db().cloth = v end),
		toggle(panel, 0, "Accept for my own bank alt", "The game asks 'This character might be someone you don't know' before mail goes to someone not on your friends list or in your guild. With this on, the add-on presses Accept for you, but only when the question names the character you saved here exactly and that is a character you have logged in on with this add-on. For anyone else it waits for you.",
			function() return db().acceptOwn end, function(v) db().acceptOwn = v end),
		toggle(panel, 0, "By itself when I open a mailbox", "Sends as soon as you open a mailbox, and says so in chat. Hold Shift while opening the mailbox to skip it once. Off: only when you click the button.",
			function() return db().auto end, function(v) db().auto = v end),
	}

	panel.sum = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(panel.sum, 11)
	panel.sum:SetPoint("RIGHT", -12, 0)
	panel.sum:SetJustifyH("LEFT")
	panel.sum:SetWordWrap(true)

	panel.send = FX.Button(panel, "Send now", 120, 24, { accent = { 0.45, 0.8, 0.45 } })
	panel.send:SetScript("OnClick", function()
		if panel.name:HasFocus() then panel.name:ClearFocus() end
		Out:Send(true)
	end)
	panel:SetScript("OnShow", function() Out:Refresh() end)
	panel:Hide()
end

local function altButton(i)
	local b = panel.alts[i]
	if b then return b end
	b = FX.Button(panel, "", 70, 20)
	b:SetScript("OnClick", function(self) Out:SetRecipient(self.who) end)
	panel.alts[i] = b
	return b
end

function Out:DrawPanel()
	if not (panel and panel:IsShown()) then return end
	local to = self:Recipient()
	if not panel.name:HasFocus() then panel.name:SetText(to or "") end
	panel.w.subtitle:SetText(to and (self:IsMe(to) and (to .. " is you: pick another character") or ("From " .. tostring(myFull() or "you") .. " to " .. to)) or "Nobody set yet for " .. tostring(myFull() or "this character"))
	-- Your characters: a row or two of names.
	local alts, y = self:Alts(), -78
	panel.altsLabel:SetText(#alts > 0 and "Your characters here:" or "Type the name of the character who gets them, then Enter.")
	y = y - 16
	local x, shown = 12, 0
	for i = 1, math.min(#alts, 8) do
		local b = altButton(i)
		local w = math.max(56, math.min(96, #alts[i] * 7 + 16))
		if x + w > PW - 12 then x, y = 12, y - 24 end
		b.who = alts[i]
		b:SetSize(w, 20)
		b:SetText(alts[i])
		b:SetSelected(to ~= nil and squash(to) == squash(alts[i]))
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", x, y)
		b:Show()
		x, shown = x + w + 6, shown + 1
	end
	for i = shown + 1, #panel.alts do panel.alts[i]:Hide() end
	if shown > 0 then y = y - 30 else y = y - 6 end
	for _, t in ipairs(panel.toggles) do
		t:ClearAllPoints()
		t:SetPoint("TOPLEFT", 12, y)
		t:Sync()
		y = y - 26
	end
	y = y - 6
	local _, sum = self:List()
	local why = self:Check()
	local text
	if run then text = "Sending..."
	elseif sum.stacks > 0 then
		text = ("In your bags: %d %s (%d %s). That is %d %s, postage %s."):format(sum.stacks, plural(sum.stacks, "stack"), sum.count, plural(sum.count, "item"),
			sum.mails, plural(sum.mails, "mail"), ME.Value.Money(sum.postage))
		if why and why ~= "Open a mailbox first." then text = text .. "\n|cffff8866" .. why .. "|r"
		elseif why then text = text .. "\nOpen a mailbox to send them." end
	else
		text = ("No %s in your bags right now."):format(self:What())
	end
	panel.sum:ClearAllPoints()
	panel.sum:SetPoint("TOPLEFT", 12, y)
	panel.sum:SetPoint("RIGHT", -12, 0)
	panel.sum:SetText(text)
	y = y - math.max(14, ME.Plain(panel.sum:GetStringHeight()) or 14) - 10
	panel.send:ClearAllPoints()
	panel.send:SetPoint("TOPLEFT", 12, y)
	panel.send:SetEnabled(why == nil and not run)
	panel:SetHeight(-y + 24 + 12)
end

function Out:TogglePanel(show)
	if not panel then buildPanel() end
	if show == nil then show = not panel:IsShown() end
	panel:SetShown(show)
	if show then FX.Front(panel) self:DrawPanel() end
end
function Out:PanelShown() return panel ~= nil and panel:IsShown() end

function Out:Refresh()
	self:UpdateButton()
	self:DrawPanel()
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
-- By itself, a moment after the mailbox opens.
local function autoSend()
	if not (mailOpen and db().auto) or run then return end
	local to = Out:Recipient()
	if not to or Out:IsMe(to) then return end
	local why, _, sum = Out:Check()
	if why then
		-- Quiet when there is simply nothing to send.
		if not why:find("^No ") then ME:Print("Mail herbs: not sent by itself. " .. why) end
		return
	end
	ME:Print(("Mailing %d %s of %s to %s (hold Shift while opening the mailbox to skip this)."):format(sum.stacks, plural(sum.stacks, "stack"), Out:What(), to))
	Out:Send(false)
end

-- 1.42.22 kept the name in the profile: it becomes this character's,
-- unless it is this character itself.
function Out:Migrate()
	local old = trim(db().to)
	if old ~= "" and store()[key()] == nil and not self:IsMe(old) then store()[key()] = old end
	db().to = nil
	-- 1.42.23 kept it under the character key alone.
	local k = ME.charKey
	if k and k ~= key() and type(store()[k]) == "string" then
		if store()[key()] == nil and not self:IsMe(store()[k]) then store()[key()] = store()[k] end
		store()[k] = nil
	end
end

function Out:OnLogin()
	self:Migrate()
	self:NoteMe()
	ME:On("MAIL_SHOW", function()
		mailOpen = true
		ensureButton()
		Out:Refresh()
		ME.After(0.15, function() ME.Call("Mail herbs button", function() Out:Refresh() end) end)
		local shift = G("IsShiftKeyDown") and ME.Bool(IsShiftKeyDown())
		if db().auto and not shift then
			ME.After(0.8, function() ME.Call("Mail herbs by itself", autoSend) end)
		end
	end)
	ME:On("MAIL_CLOSED", function()
		mailOpen = false
		if run then finish("closed") end
		if button then
			if GameTooltip.IsOwned and GameTooltip:IsOwned(button.button) then GameTooltip:Hide() end
			button:Hide()
		end
		Out:DrawPanel()
	end)
	ME:On("MAIL_SEND_SUCCESS", function()
		local r = run
		if not (r and r.state == "wait") then return end
		r.stacks, r.count = r.stacks + r.batch.stacks, r.count + r.batch.count
		r.mails, r.cost = r.mails + 1, r.cost + (r.batch.cost or 0)
		-- The bags catch up, then the next mail.
		r.state, r.at = "fill", GetTime() + 0.5
	end)
	ME:On("MAIL_FAILED", function()
		if run and run.state == "wait" then finish("failed") end
	end)
	ME:On("UI_ERROR_MESSAGE", function(_, msg)
		msg = ME.Plain(msg)
		if run and run.state == "wait" and type(msg) == "string" then run.error = msg end
	end)
	local pending
	ME:On("BAG_UPDATE_DELAYED", function()
		if not (mailOpen or (panel and panel:IsShown())) or pending then return end
		pending = true
		ME.After(0.3, function() pending = nil ME.Call("Mail herbs refresh", function() Out:Refresh() end) end)
	end)
end
