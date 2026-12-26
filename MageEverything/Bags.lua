-- MageEverything: what is in your bags worth, and what to do with it.
--
--   * Every stack gets a verdict: Auction, Vendor, Disenchant, Equip (it is
--     an upgrade), Keep (quest items, things you use, things on your ignore
--     list) or No price (sellable, but the price addon has never seen it).
--   * "Sell the vendor pile" sells, at a vendor, exactly the stacks marked
--     Vendor: grey items and items whose auction price does not beat their
--     vendor price. Soulbound gear you do not wear is listed as Old gear
--     and only sold with it if you turn that on.
--   * Goals: "20 Wool Cloth" with progress, time to go at the rate you are
--     finding it, and where it drops for you.
--   * Your own price for an item (when the auction data is wrong) and an
--     ignore list (left out of loot totals and never sold for you).
local _, ME = ...
local Bags = ME:NewModule("Bags")
local Value = ME.Value

local function db() return ME.db.loot end
local function G(name) return rawget(_G, name) end

-- An auction price must beat the vendor price by this much to be worth
-- the trip, the deposit and the cut.
local AUCTION_MARGIN = 1.25

-- Item classes that are never sold for you: consumables (0), containers
-- (1), reagents (5), recipes (9, unless they auction well), quest (12),
-- keys (13). Trade goods are loot to sell, so they are judged by price.
local KEEP_CLASS = { [0] = true, [1] = true, [5] = true, [9] = true, [12] = true, [13] = true }

function Bags.ItemID(link)
	return type(link) == "string" and tonumber(link:match("item:(%d+)")) or (type(link) == "number" and link or nil)
end

-- "2g50s", "50s", "120" (gold) -> copper; nil when it is not an amount.
function Bags.ParseMoney(text)
	if type(text) ~= "string" then return nil end
	text = text:lower():gsub("%s+", "")
	local g, s, c = text:match("(%d+)g"), text:match("(%d+)s"), text:match("(%d+)c")
	if g or s or c then return (tonumber(g) or 0) * 10000 + (tonumber(s) or 0) * 100 + (tonumber(c) or 0) end
	local n = tonumber(text)
	return n and math.floor(n * 10000 + 0.5) or nil
end

---------------------------------------------------------------------------
-- Scanning
---------------------------------------------------------------------------
local VERDICTS = { "Equip", "Auction", "Disenchant", "Vendor", "Old gear", "No price", "Keep" }
Bags.VERDICTS = VERDICTS

-- One stack's verdict and the reason, from its prices.
local function judge(it)
	local d = db()
	local info = it.info
	if d.ignore[it.id] then return "Keep", "on your ignore list" end
	if d.goals[it.id] then return "Keep", "one of your goals" end
	if it.noValue and not it.auction then return "Keep", "cannot be sold" end
	-- Runes, powder and feathers: the game files them as plain goods.
	if ME.Reagents and ME.Reagents.Is(it.id) then return "Keep", "a reagent for your spells" end
	if info.classID and KEEP_CLASS[info.classID] and info.quality > 0 then
		-- Things you use. Trade goods are different: they are loot to sell.
		if not (it.auction and it.auction > it.vendor * AUCTION_MARGIN and info.classID == 9) then
			return "Keep", info.classID == 12 and "quest item" or "something you use"
		end
	end
	local c = ME.Upgrades and ME.Upgrades:Compare(it.link)
	if c and ME.Upgrades:IsUpgrade(c) then
		if not c.level then return "Equip", ("upgrade +%d%%"):format(c.percent + 0.5) end
		-- An upgrade once you are old enough: never in the vendor pile,
		-- whatever the auction house pays for it.
		return "Keep", ("upgrade at level %d"):format(c.level)
	end
	if info.quality == 0 then
		if it.auction and it.auction > it.vendor * 3 then return "Auction", "grey, but it sells" end
		return "Vendor", "junk"
	end
	if it.dis and it.dis > math.max(it.auction or 0, it.vendor) * AUCTION_MARGIN then
		return "Disenchant", "the materials are worth more"
	end
	if it.auction then
		if it.auction > it.vendor * AUCTION_MARGIN then return "Auction", it.source end
		return "Vendor", "the auction price is no better"
	end
	if it.bound then
		-- Soulbound gear you do not wear is listed apart: it is only sold
		-- for you if you turn that on.
		if info.equipLoc ~= "" and it.vendor > 0 then
			local wearable = ME.Upgrades and ME.Upgrades:Wearable(info)
			if wearable and not c then return "Keep", "soulbound; its effects cannot be scored" end
			return "Old gear", wearable and "soulbound, not an upgrade" or "soulbound, not for a mage"
		end
		return "Keep", "soulbound"
	end
	if #Value:Sources() == 0 then
		return it.vendor > 0 and "No price" or "Keep", "no auction addon installed"
	end
	return "No price", "never seen on the auction house"
end

-- Every stack in your bags (or the listed containers), judged.
function Bags:Scan(containers)
	local out = {}
	local C = G("C_Container")
	if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return out end
	for _, bag in ipairs(containers or ME.BagIDs()) do
		local n = ME.Try(C.GetContainerNumSlots, bag) or 0
		for slot = 1, n do
			local item = ME.Try(C.GetContainerItemInfo, bag, slot)
			if type(item) == "table" and item.hyperlink then
				local link = item.hyperlink
				local info = Value:Info(link)
				if info then
					local count = item.stackCount or 1
					local it = { bag = bag, slot = slot, link = link, id = item.itemID or Bags.ItemID(link), count = count, info = info,
						bound = item.isBound and true or false, noValue = item.hasNoValue and true or false, vendor = info.vendor or 0 }
					if not it.bound then
						it.auction, it.source = Value:Auction(link, info)
						it.dis = Value:Disenchant(link, info)
					end
					it.best = math.max(it.auction or 0, it.vendor, it.dis or 0)
					it.verdict, it.why = judge(it)
					-- What you would actually get by following the verdict.
					local each = it.verdict == "Auction" and it.auction or (it.verdict == "Disenchant" and it.dis)
						or ((it.verdict == "Vendor" or it.verdict == "Old gear") and it.vendor) or it.best
					it.value = (each or 0) * count
					out[#out + 1] = it
				end
			end
		end
	end
	return out
end

-- Stacks grouped by verdict, each group sorted by value:
--   { { verdict, total, items = { ... } }, ... }, and the grand total.
function Bags:Groups()
	local by, total = {}, 0
	for _, it in ipairs(self:Scan()) do
		by[it.verdict] = by[it.verdict] or { verdict = it.verdict, total = 0, items = {} }
		local g = by[it.verdict]
		g.items[#g.items + 1] = it
		g.total = g.total + it.value
		total = total + it.value
	end
	local out = {}
	for _, v in ipairs(VERDICTS) do
		if by[v] then
			table.sort(by[v].items, function(a, b) return a.value > b.value end)
			out[#out + 1] = by[v]
		end
	end
	return out, total
end

-- What everything in the given containers is worth (best price each).
-- What the bags (or given containers) are worth: prices only, without the
-- verdicts and upgrade checks of a full scan (net worth asks after loot).
function Bags:Worth(containers)
	local total = 0
	local C = G("C_Container")
	if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return total end
	for _, bag in ipairs(containers or ME.BagIDs()) do
		local n = ME.Try(C.GetContainerNumSlots, bag) or 0
		for slot = 1, n do
			local item = ME.Try(C.GetContainerItemInfo, bag, slot)
			local link = type(item) == "table" and item.hyperlink
			local info = link and Value:Info(link)
			if info then
				local best = info.vendor or 0
				if not item.isBound then
					best = math.max(best, Value:Auction(link, info) or 0, Value:Disenchant(link, info) or 0)
				end
				total = total + best * (item.stackCount or 1)
			end
		end
	end
	return total
end

---------------------------------------------------------------------------
-- Selling the vendor pile
---------------------------------------------------------------------------
function Bags:AtVendor()
	local m = G("MerchantFrame")
	return type(m) == "table" and m.IsShown and m:IsShown() or false
end

function Bags:SellPile()
	local C = G("C_Container")
	if not self:AtVendor() or not (C and C.UseContainerItem) then
		ME:Print("Open a vendor first: the vendor pile is sold there.")
		return 0
	end
	local n, total = 0, 0
	for _, it in ipairs(self:Scan()) do
		if (it.verdict == "Vendor" or (it.verdict == "Old gear" and db().sellOldGear)) and it.vendor > 0 then
			pcall(C.UseContainerItem, it.bag, it.slot)
			n, total = n + 1, total + it.vendor * it.count
		end
	end
	if n > 0 then
		ME:Print(("Sold %d stack%s from the vendor pile for %s."):format(n, n == 1 and "" or "s", Value.Money(total)))
	else
		ME:Print("Nothing in the vendor pile.")
	end
	return n, total
end

---------------------------------------------------------------------------
-- Goals
---------------------------------------------------------------------------
local function have(id)
	local C = G("C_Item")
	local n = C and C.GetItemCount and ME.Try(C.GetItemCount, id, true)
	return type(n) == "number" and n or 0
end
Bags.Have = have

function Bags:SetGoal(id, want)
	if not id then return end
	if want and want > 0 then
		db().goals[id] = { want = want }
	else
		db().goals[id] = nil
	end
	ME:Fire("FARM_UPDATED")
end

-- Alt-click cycles a goal through common amounts.
function Bags:CycleGoal(id)
	local steps = { 10, 20, 50, 100, 200 }
	local cur = db().goals[id] and db().goals[id].want
	local nxt = steps[1]
	if cur then
		nxt = nil
		for i, s in ipairs(steps) do if s == cur then nxt = steps[i + 1] break end end
	end
	self:SetGoal(id, nxt)
	return nxt
end

-- Your goals: { id, name, icon, have, want, perHour (found this session),
--   minutes (to go at that rate), source (the mob it drops from most) }.
function Bags:Goals()
	local out = {}
	local hours = math.max(60, ME.Loot:Elapsed()) / 3600
	for id, g in pairs(db().goals) do
		local info = Value:Info(id)
		local got = (ME.Loot.session.got or {})[id] or 0
		local e = { id = id, name = info and info.name or ("item " .. id), icon = info and info.icon, have = have(id), want = g.want }
		if got > 0 then
			e.perHour = got / hours
			if e.have < e.want then e.minutes = (e.want - e.have) / e.perHour * 60 end
		end
		local src = ME.Farm:Sources(id)
		if src[1] then
			e.source = ("%s %d%%"):format(src[1].name, src[1].rate * 100 + 0.5)
		elseif ME.Providers then
			local d = ME.Providers:Drops(id, 1)[1]
			if d then e.source = d.name .. (d.chance and (" %d%%"):format(d.chance + 0.5) or "") end
		end
		-- On other characters and in the bank (Syndicator).
		local total, where
		if ME.Providers then total, where = ME.Providers:Owned(id) end
		if total and total > e.have and where ~= "" then e.elsewhere = ("+%d: %s"):format(total - e.have, where) end
		out[#out + 1] = e
	end
	table.sort(out, function(a, b) return a.name < b.name end)
	return out
end

-- Called for each item looted: progress on a goal, and the banner at the end.
function Bags:Looted(id, qty)
	local s = ME.Loot.session
	s.got = s.got or {}
	s.got[id] = (s.got[id] or 0) + qty
	local g = db().goals[id]
	if not g then return nil end
	local n = have(id)
	if n >= g.want and not g.done then
		g.done = true
		local info = Value:Info(id)
		ME.Alerts:Show("goal" .. id, info and info.icon, "GOAL REACHED", ("%s  %d of %d"):format(info and info.name or "item", n, g.want),
			0.3, 1, 0.4, (G("SOUNDKIT") or {}).IG_QUEST_LIST_COMPLETE or 878)
	elseif n < g.want then
		g.done = nil
	end
	return n, g.want
end

---------------------------------------------------------------------------
-- Ignore list and your own prices
---------------------------------------------------------------------------
function Bags:ToggleIgnore(id)
	if not id then return end
	local d = db()
	d.ignore[id] = (not d.ignore[id]) or nil
	ME:Fire("FARM_UPDATED")
	return d.ignore[id]
end

function Bags:SetPrice(id, copper)
	if not id then return end
	db().prices[id] = (copper and copper > 0) and copper or nil
	ME:Fire("FARM_UPDATED")
end

-- Slash helpers: "/mage goal [link] 20", "/mage price [link] 2g50s",
-- "/mage ignore [link]", "/mage wish [link]".
function Bags:Command(cmd, arg)
	local id = Bags.ItemID(arg)
	local info = id and Value:Info(id)
	local name = info and info.name or (id and ("item " .. id))
	if not id then
		ME:Print(("Shift-click an item into the chat box after /mage %s."):format(cmd))
		return
	end
	local rest = arg:gsub("|c.-|r", ""):gsub("|h.-|h", ""):gsub("item:[%d:]+", "")
	if cmd == "goal" then
		local n = tonumber(rest:match("(%d+)%s*$"))
		self:SetGoal(id, n)
		ME:Print(n and n > 0 and ("Goal set: %d %s (you have %d)."):format(n, name, have(id)) or ("Goal for %s removed."):format(name))
	elseif cmd == "price" then
		local copper = Bags.ParseMoney(rest:match("(%S+)%s*$"))
		self:SetPrice(id, copper)
		ME:Print(copper and copper > 0 and ("Your price for %s: %s."):format(name, Value.Money(copper)) or ("Your price for %s removed."):format(name))
	elseif cmd == "ignore" then
		ME:Print(self:ToggleIgnore(id) and (name .. " is now ignored: left out of loot totals and never sold for you.") or (name .. " is no longer ignored."))
	elseif cmd == "wish" then
		local d = db()
		d.wish[id] = (not d.wish[id]) or nil
		ME:Print(d.wish[id] and (name .. " is on your wishlist: you will be told when it drops.") or (name .. " is off your wishlist."))
		ME:Fire("FARM_UPDATED")
	end
end

-- Lines for an item's tooltip about its goal, price, ignore and wishlist.
function Bags:TipLines(id)
	local d = db()
	local lines = {}
	if d.goals[id] then lines[#lines + 1] = ("Goal: %d of %d"):format(have(id), d.goals[id].want) end
	if d.wish[id] then lines[#lines + 1] = "On your wishlist" end
	if d.prices[id] then lines[#lines + 1] = "Your price: " .. Value.Money(d.prices[id]) end
	if d.ignore[id] then lines[#lines + 1] = "Ignored in loot totals" end
	return lines
end

function Bags:OnLogin()
	local d = db()
	d.ignore, d.prices, d.goals, d.wish = d.ignore or {}, d.prices or {}, d.goals or {}, d.wish or {}
	ME:On("BAG_UPDATE_DELAYED", function() ME:Fire("BAGS_CHANGED") end)
	ME:On("MERCHANT_SHOW", function() ME:Fire("BAGS_CHANGED") end)
	ME:On("MERCHANT_CLOSED", function() ME:Fire("BAGS_CHANGED") end)
end
