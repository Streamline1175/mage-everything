-- Class Everything simulator: herb worth, auction prices and what the mage
-- trainer sells (December 2026 review).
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
local function tsm(v, o)
	local t = { dbmarket = v, dbminbuyout = v, dbhistorical = v, dbregionmarketavg = v, dbregionsaleavg = v, dbregionhistorical = v, dbregionsalerate = 0.5, dbregionsoldperday = 40 }
	for k, x in pairs(o or {}) do t[k] = x end
	return t
end
local function herb(id, name)
	W.items[id] = W.items[id] or { id = id, name = name, icon = 134200, q = 1, sell = 100, buy = 400, stack = 20, inv = 0, class = 7, sub = 9 }
end

---------------------------------------------------------------------------
add({ key = "pricesdumped", name = "One cheap listing does not set a price", group = "Loot",
	desc = "A scan shows the cheapest listing, not how many are that cheap. When it is far under TSM's market value and TSM's own last look was not, the market value counts for routes, bags and posting (the price table still shows the live price, and says so). When TSM saw it as low too, the price did fall and the scan counts. Your own price for an item wins everywhere. A price known only from TSM's region says so. The tooltip tells what you get after the cut apart from what is likely.",
	zone = TARREN,
	player = { level = 44, herbalism = 230 },
	script = function(e)
		local me = ME()
		local M, V, R, A = me.Market, me.Value, me.Routes, me.Auction
		W.providerDefs.TSM(true)
		-- Fadeleaf: one cheap listing. Kingsblood: a real fall. Goldthorn: fine.
		W.tsmOverride = { [3818] = tsm(1500), [3356] = tsm(1000, { dbminbuyout = 420 }), [3821] = tsm(4000), [3357] = tsm(900) }
		me.root.herbScan = { [3818] = { min = 300, qty = 210, t = time() - 60 }, [3356] = { min = 400, qty = 900, t = time() - 60 }, [3821] = { min = 3600, qty = 50, t = time() - 60 } }
		V.ForgetPrices()
		local function auction(id) return select(2, V:BestByID(id)) end
		e.expect(auction(3818) == 1500, ("Fadeleaf: 3s in the scan, 15s on the market and at TSM's last look: 15s counts (%s)"):format(tostring(auction(3818))))
		e.expect(auction(3356) == 400, ("Kingsblood: TSM's last look was as low as the scan, so the price fell: the scan counts (%s)"):format(tostring(auction(3356))))
		e.expect(auction(3821) == 3600, "Goldthorn: 10% under market is a normal price: the scan counts")
		W.addItem(3818, 20, true) W.addItem(3356, 5, true)
		local link = W.item(3818).link
		local v, source = V:Auction(link)
		e.expect(v == 1500 and tostring(source):find("market"), "Bags and loot count the same: " .. tostring(v) .. ", " .. tostring(source))
		local by = {}
		for _, x in ipairs(A:Pile().items) do by[x.id] = x end
		e.expect(by[3818] and by[3818].post == 1500 and by[3818].rule:find("80%% under market"), "Post at market, and why: " .. tostring(by[3818] and by[3818].rule))
		e.expect(by[3356] and by[3356].post == 400, "Kingsblood is posted at the scan's price")
		-- The price table: the live price, marked, and what it counts as.
		local fade, kings = M.Entry(3818), M.Entry(3356)
		e.expect(fade.price == 300 and fade.source == "scan" and fade.dumped and fade.counted == 1500 and not kings.dumped, "The table shows the live 3s, and counts 15s")
		e.expect(near(fade.net, 1425) and near(fade.cash, 0.5 * (1425 - 15) + 0.5 * 100, 40), ("After the cut 14s 25c; likely %d with half the listings selling"):format(fade.cash or 0))
		M:Show("herb")
		me.db.market.herb.sort, me.db.market.herb.desc = "have", true
		M:Refresh("herb")
		e.wait(0.3)
		local hf = rawget(_G, "ClassEverythingMarketHerb")
		local row
		for _, c in ipairs({ hf:GetChildren() }) do if c:IsShown() and c.cells and c.e and c.e.id == 3818 then row = c end end
		e.expect(row ~= nil, "Fadeleaf has a row")
		if row then
			row:GetScript("OnEnter")(row)
			local tip = tipText()
			e.expect(tip:find("Counted at the market price") and tip:find("You get, after the cut") and tip:find("Likely, as not every listing sells") and tip:find("average AH"),
				"The tooltip: counted at the market price, what you get after the cut, what is likely, and sold a day on an average auction house")
			row:GetScript("OnLeave")(row)
		end
		-- Your own price wins, the live one still shows.
		me.db.loot.prices = me.db.loot.prices or {}
		me.db.loot.prices[3821] = 5000
		local gold = M.Entry(3821)
		e.expect(auction(3821) == 5000 and near(R:Price(3821), 0.5 * (5000 * 0.95 - 15) + 50, 40) and gold.price == 3600 and gold.mine == 5000, "Your own price counts for routes and values; the table still shows the live 36s")
		me.db.loot.prices[3821] = nil
		-- Only TSM's region knows the price.
		W.tsmOverride[3357] = tsm(900, { dbmarket = -1, dbminbuyout = -1, dbhistorical = -1 })
		V.ForgetPrices()
		local life = M.Entry(3357)
		e.expect(life.source == "TSM" and life.regionOnly and life.price == 900 and life.change == 0, ("Liferoot: only the region's average is known, and it is called TSM's (%s)"):format(tostring(life.source)))
		-- Thousands of gold read with a decimal.
		local S = me.Charts.ShortMoney
		e.expect(S(12340000) == "1.2k g" and S(10000000) == "1k g" and S(123400000) == "12k g" and S(-12340000) == "-1.2k g", "1,234g reads 1.2k g: " .. S(12340000) .. ", " .. S(123400000))
		M:Hide("herb")
		W.tsmOverride = nil
		me.root.herbScan = {}
	end })

---------------------------------------------------------------------------
add({ key = "pricesscan", name = "Herb scan: no answer, another realm, TSM's window", group = "Gathering",
	desc = "A scan the auction house does not answer gives up after a while instead of hanging on 'Scanning...' until the window closes. Scans are kept per realm and side. 'Scan now' in the price table works with TSM's auction window, which hides the game's own.",
	zone = TARREN,
	player = { level = 44, herbalism = 230 },
	script = function(e)
		local me = ME()
		local H = me.HerbPrices
		me.root.herbScan = nil
		local answer, asked, results = false, 0, {}
		rawset(_G, "C_AuctionHouse", {
			MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
			SearchForItemKeys = function(keys)
				asked = asked + 1
				if not answer then return end
				results = {}
				for _, k in ipairs(keys) do if k.itemID == 3821 then results[1] = { itemKey = k, minPrice = 26000, totalQuantity = 12 } end end
				C_Timer.After(0.3, function() W.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end)
			end,
			GetBrowseResults = function() return results end,
		})
		-- TSM's window: the game's own frame is not shown.
		W.fire("AUCTION_HOUSE_SHOW")
		me.Market:Show("herb")
		e.wait(0.3)
		local hf = rawget(_G, "ClassEverythingMarketHerb")
		local scan
		for _, c in ipairs({ hf:GetChildren() }) do if c.GetText and c:GetText() == "Scan now" then scan = c end end
		scan:GetScript("OnClick")(scan)
		e.expect(asked == 1 and not e.chatHas("Open the auction house"), "Scan now asks the auction house, though the game's own window is hidden")
		local panel = rawget(_G, "ClassEverythingHerbPrices")
		e.expect(panel and panel.info:GetText() == "Scanning..." and not panel.scan:IsEnabled(), "It says it is scanning")
		e.wait(H.TIMEOUT and H.TIMEOUT + 2 or 22)
		e.expect(e.chatHas("did not answer the herb price scan"), "No answer: it says so")
		e.expect(panel.scan:IsEnabled() and panel.info:GetText() ~= "Scanning...", "...and the button can be pressed again")
		answer = true
		H:Scan()
		e.wait(2)
		e.expect(H:Get(3821) == 26000 and e.chatHas("Herb prices scanned"), "The next scan is answered")
		W.fire("AUCTION_HOUSE_CLOSED")
		-- One realm's scan is not another's.
		local n, keys = 0, {}
		for k in pairs(me.root.herbScan) do n = n + 1 keys[#keys + 1] = tostring(k) end
		e.expect(n == 1 and keys[1]:find("%-Horde$"), "Kept for this realm and side: " .. table.concat(keys, ", "))
		-- Scans saved by the version before are taken over.
		me.root.herbScan = { [3818] = { min = 1650, qty = 412, t = time() - 720 } }
		e.expect(H:Get(3818) == 1650 and type(next(me.root.herbScan)) == "string", "A scan from an older version still counts, filed under this realm")
		me.root.herbScan = { ["Elsewhere-Horde"] = { [3818] = { min = 9, qty = 1, t = time() } } }
		e.expect(H:Get(3818) == nil, "Another realm's scan does not count here")
		me.Market:Hide("herb")
		me.root.herbScan = {}
	end })

---------------------------------------------------------------------------
add({ key = "herbbonus", name = "Bonus Black Lotus, finds, Mount Hyjal's herbs and Forever's zones", group = "Gathering",
	desc = "Since 17 December 2026 the high herbs hold a Black Lotus 1-3% of the time: 2% of its price counts with every pick (your own picks refine it), and so do the finds that came along with a herb. Demonsage and Marefoil grow in Mount Hyjal and are herbs with spots of their own. One Black Lotus spot no longer makes every other herb in a zone 'cheap'. Where to farm knows Mount Hyjal, Riverglades and Shen'dralas, and that Orgrimmar is in Kalimdor.",
	zone = { "Winterspring", "Everlook" },
	player = { level = 60, herbalism = 300 },
	script = function(e)
		local me = ME()
		local H, R = me.Herbs, me.Routes
		herb(13463, "Dreamfoil") herb(13468, "Black Lotus") herb(8831, "Purple Lotus") herb(8153, "Wildvine") herb(248821, "Demonsage") herb(248823, "Marefoil") herb(8838, "Sungrass")
		P.skills.herbalism, P.skills.herbalismCap = 300, 300
		H.ForgetSkill()
		me.root.herbExtras = nil
		local function price(id) return ({ [13468] = 500000, [8153] = 3000 })[id] or 0 end
		e.expect(near(H.ExtraValue(13463, price), 10000), ("Dreamfoil: 2%% of a 50g Black Lotus with every pick, 1g (%s)"):format(tostring(H.ExtraValue(13463, price))))
		e.expect(H.ExtraValue(8838, price) == 0 and H.ExtraValue(248821, price) == 10000, "Not Sungrass (no bonus lotus); Demonsage too")
		-- Wildvine along with Purple Lotus: learned from your loot.
		for i = 1, 10 do
			W.addItem(8831, 4)
			if i % 5 == 0 then W.addItem(8153, 1) end
			e.wait(2.2)
		end
		local s = me.root.herbExtras and me.root.herbExtras[8831]
		e.expect(s and s.picks == 10 and s.got[8153] == 2, ("Ten Purple Lotus picks, two with Wildvine (%s, %s)"):format(tostring(s and s.picks), tostring(s and s.got[8153])))
		e.expect(near(H.ExtraValue(8831, price), 3000 * 2 / 20), "A Wildvine in five counts for less while there are few picks to go by")
		-- A lotus in a Dreamfoil, listed first or last, and one by itself.
		W.addItem(13463, 4) W.addItem(13468, 1)
		e.wait(2.2)
		W.addItem(13468, 1) W.addItem(13463, 4)
		e.wait(2.2)
		W.addItem(13468, 1)
		e.wait(2.2)
		local d, l = me.root.herbExtras[13463], me.root.herbExtras[13468]
		e.expect(d and d.picks == 2 and d.got[13468] == 2 and l and l.picks == 1 and l.got[13468] == nil, "Two came with a Dreamfoil, one grew by itself")
		e.expect(near(H.ExtraValue(13463, price), 500000 * 4 / 102), "...which nudges the 2%, not more")
		-- Mount Hyjal's herbs are nodes.
		local name, req = me.Gather.NodeInfo(248821)
		e.expect(name == "Demonsage" and req == 300 and me.Gather.KindOf(248823) == "herb" and H.NodeByName("Marefoil") == 248823, "Demonsage and Marefoil are herbs with spots, 300 skill")
		e.expect(me.HerbMap.GM_HERB[4401] == 248821 and me.HerbMap.GM_HERB[4402] == 248823, "GatherMate2's numbers for them are known")
		e.expect(R.FirstYield(248821) == 2 and R.FirstYield(13463) == 4 and R.FirstYield(13468) == 1, "About two a pick until yours are known (only common herbs were doubled)")
		-- The plan's numbers carry it.
		W.providerDefs.TSM(true)
		W.tsmOverride = { [13468] = tsm(1000000), [13463] = tsm(4000), [8838] = tsm(2500) }
		me.Value.ForgetPrices()
		me.root.herbExtras = nil
		local map = 1452
		W.zone.mapID = map
		local list, seed = {}, 17
		local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648 return seed / 2147483648 end
		for i = 1, 40 do list[#list + 1] = { x = 0.3 + rnd() * 0.4, y = 0.3 + rnd() * 0.4, n = 2, ids = { [i % 2 == 0 and 13463 or 8838] = 2 } } end
		list[#list + 1] = { x = 0.5, y = 0.5, n = 1, ids = { [13468] = 1 } }
		me.root.nodes = me.root.nodes or {}
		me.root.nodes[map] = list
		me.root.herbStats, me.root.rareUp = nil, nil
		rawset(_G, "GatherMate2HerbDB", nil)
		R:Plan(map)
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 60)
		local z = R.plan.z
		local dream, sun, lotus = z.byId[13463], z.byId[8838], z.byId[13468]
		e.expect(near(dream.extra, 0.02 * lotus.cash, 1) and near(dream.perPick, dream.cash * 4 + dream.extra, 1) and sun.extra == 0, ("A Dreamfoil pick: 4 herbs and 2%% of a lotus (%d copper)"):format(dream.perPick))
		e.expect(not R:Cheap(z, sun) and R:Included(z, sun), ("Sungrass stays in the loop: a lotus is worth %dx, but its spot rarely has one"):format(lotus.perPick / sun.perPick))
		-- Where to farm: Forever's zones, and continents.
		local has = {}
		for _, zd in ipairs(R.ZONES) do has[zd[1]] = zd end
		e.expect(has[2482] and has[2548] and has[2652] and has[2482][3] == 60, "Mount Hyjal (60), Riverglades and Shen'dralas are in the list")
		e.expect(R.CONTINENT[1454] == "Kalimdor" and R.CONTINENT[2482] == "Kalimdor" and R.CONTINENT[2548] == "Eastern Kingdoms" and R.CONTINENT[1453] == "Eastern Kingdoms" and R.CONTINENT[1420] == "Eastern Kingdoms", "Orgrimmar and Mount Hyjal are in Kalimdor, Riverglades is not")
		e.expect(R:Safety(60, 60, 52) == "high" and R:Safety(60, 60, 60) == "safe", "Mount Hyjal is offered near level 60 only")
		W.tsmOverride = nil
	end })

---------------------------------------------------------------------------
add({ key = "trainersells", name = "Trainer reminder: only what the trainer sells", group = "Prep",
	desc = "At level 60 with everything the mage trainer sells: Teleport: Dalaran, Arcane Brilliance, Conjure Water 7, Conjure Food 7 and Frost Ward 5 are not on the trainer's list, so the reminder must not wait for them. They are listed apart with where they come from, until you know them.",
	zone = TARREN,
	player = { level = 60 },
	setup = function(e)
		P.known = P.known or {}
		for _, id in ipairs({ 1297659, 23028, 10140, 28612, 28609 }) do P.known[id] = false end
	end,
	script = function(e)
		local me = ME()
		me.Spells:Rebuild()
		me.Training.Forget()
		e.wait(1)
		local names = {}
		for _, m in ipairs(me.Training:Missing()) do names[#names + 1] = m.name .. " " .. m.rank end
		local all = table.concat(names, ", ")
		e.expect(not all:find("Dalaran") and not all:find("Brilliance") and not all:find("Conjure Water") and not all:find("Conjure Food") and not all:find("Frost Ward"), "None of the five waits at the trainer (" .. (all == "" and "nothing" or all) .. ")")
		local list = {}
		for _, b in ipairs(me.Training:Books()) do list[#list + 1] = me.Training:DescribeBook(b) end
		local text = table.concat(list, "\n")
		e.expect(#list == 5 and text:find("Conjure Water %(Rank 7%): from the quest Arcane Refreshment") and text:find("Conjure Food %(Rank 7%)") and text:find("Frost Ward %(Rank 5%)") and text:find("Teleport: Dalaran") and text:find("Tome of Arcane Brilliance"),
			"Listed apart, with where they come from:\n" .. text)
		e.expect(not table.concat(me.Training:AtLevel(60), ", "):find("Conjure"), "Level 60's trainer list has no Conjure Food or Water")
		P.known[10140] = true
		me.Spells:Rebuild()
		me.Training.Forget()
		e.expect(#me.Training:Books() == 4, "Learned, Conjure Water 7 is off that list")
		local found = false
		for _, m in ipairs(me.Training:Missing()) do if m.name == "Conjure Water" then found = true end end
		e.expect(not found, "...and rank 7 known, the trainer has no Conjure Water for you")
	end })

---------------------------------------------------------------------------
add({ key = "questielib", name = "QuestieDB through its library", group = "Gathering",
	desc = "QuestieDB hands its data out through GetLibQuestieDB and means to drop the old globals. With only the library there, vendors, drop sources and where mobs stand still work, and the globals are not touched.",
	zone = { "Alterac Mountains", "Uplands" },
	player = { level = 40, herbalism = 230 },
	setup = function(e)
		local npc = { [1001] = { name = "Crushridge Mauler", lo = 38, hi = 40, rank = 1, spawns = { [36] = { { 50, 45 } } } }, [1004] = { name = "Zixil", lo = 40, hi = 40, rank = 0, spawns = { [36] = { { 20, 80 } } } } }
		local function get(f) return function(id) local n = npc[id] return n and n[f] end end
		e.SC.asked = {}
		local lib = {
			Npc = { GetAllIds = function() return { 1001, 1004 } end, spawns = get("spawns"), rank = get("rank"), minLevel = get("lo"), maxLevel = get("hi"), friendlyToFaction = function() end, name = get("name"), zoneID = function() return 36 end },
			Item = { vendors = function(id) return id == 17031 and { 1004 } or nil end, npcDrops = function(id) return id == 4306 and { 1001 } or nil end },
			Support = { Get = function(name) return name == "ZoneDB" and { private = { areaIdToUiMapId = { [36] = 1416 } } } or nil end },
		}
		rawset(_G, "NpcDB", nil) rawset(_G, "ItemDB", nil) rawset(_G, "LibQuestieDB", nil)
		rawset(_G, "GetLibQuestieDB", function(contract, who) e.SC.asked = { contract, who } return lib end)
	end,
	script = function(e)
		local me = ME()
		local v = me.Providers:Vendors(17031)
		e.expect(e.SC.asked[1] == 7 and e.SC.asked[2] == "ClassEverything", "Asked for by its contract number and this add-on's name")
		e.expect(v[1] and v[1].name == "Zixil", "Who sells a rune: " .. tostring(v[1] and v[1].name))
		local map, x, y = me.Providers:NpcPlace(1004)
		e.expect(map == 1416 and near(x, 0.2, 0.001) and near(y, 0.8, 0.001), "...and where they stand")
		local d = me.Providers:Drops(4306)
		e.expect(d[1] and d[1].name == "Crushridge Mauler", "What drops Silk Cloth: " .. tostring(d[1] and d[1].name))
		local status
		for _, s in ipairs(me.Providers:Status()) do if s[1] == "QuestieDB" then status = s[2] end end
		e.expect(status == true, "The add-on list says QuestieDB is there")
		W.zone.mapID = 1416
		local grid
		e.until_(function() me.Routes:DangerIndex() grid = me.Routes:DangerGrid(1416, 40) return grid ~= nil and grid ~= false end, 20)
		e.expect(type(grid) == "table", "Routes know where the elites stand")
		rawset(_G, "GetLibQuestieDB", nil)
	end })
