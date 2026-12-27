-- Class Everything simulator: ore, mining routes and gathering trainers.
local SC = SIMSCENARIOS; local W, UI = SIMWORLD, SIMUI; local P = W.player; local add = SC.add

-- Spots of one kind on a map ("herb" or "ore"), a fixed pseudo-random spread.
local function seed(kind, map, n, ids, s, x0, x1, y0, y1)
	local function rnd() s = (s * 1103515245 + 12345) % 2147483648 return s / 2147483648 end
	local list = {}
	for i = 1, n do
		list[#list + 1] = { x = x0 + rnd() * (x1 - x0), y = y0 + rnd() * (y1 - y0), n = 2, ids = { [ids[i % #ids + 1]] = 2 } }
	end
	local ME = SIMAPI.ns
	local key = kind == "ore" and "oreNodes" or "nodes"
	ME.root[key] = ME.root[key] or {}
	ME.root[key][map] = list
	return list
end
local function link(id) return W.item(id).link end
local function loot(id, qty)
	if (qty or 1) > 1 then W.chatEvent("CHAT_MSG_LOOT", LOOT_ITEM_SELF_MULTIPLE:format(link(id), qty))
	else W.chatEvent("CHAT_MSG_LOOT", LOOT_ITEM_SELF:format(link(id))) end
end
local function learnMining(skill, cap)
	P.skills.mining, P.skills.miningCap = skill, cap
	local ME = SIMAPI.ns
	ME.Mining.ForgetSkill()
	ME.Herbs.ForgetSkill()
	W.fire("SKILL_LINES_CHANGED")
end
local function minimapIcons()
	local got = {}
	for _, c in ipairs({ Minimap:GetChildren() }) do
		if c:IsShown() and c.tex then got[#got + 1] = tostring(c.tex:GetTexture()):gsub("^fileID:", "") end
	end
	return got
end
local function has(list, v) for _, x in ipairs(list) do if x == tostring(v) then return true end end return false end

---------------------------------------------------------------------------
add({ key = "orenodes", name = "Ore: veins only once Mining is learned", group = "Gathering",
	desc = "Without Mining nothing about ore shows: no vein pins, routes gather herbs, no Mining trainers. Once Mining is learned vein pins show with each ore's own icon (also from GatherMate2's numbers), skill-up colours follow your Mining skill, a vein's loot marks the spot, and the stones and gems that come with ore are learned per vein and add to what it is worth.",
	zone = { "Loch Modan", "Thelsamar" },
	player = { level = 24, herbalism = 120 },
	script = function(e)
		W.providerDefs.TSM(true)
		local ME, R, M, T = SIMAPI.ns, SIMAPI.ns.Routes, SIMAPI.ns.Mining, SIMAPI.ns.Trainers
		local map = 1432
		W.zone.mapID = map
		rawset(_G, "GatherMate2HerbDB", nil)
		seed("herb", map, 10, { 785, 2450 }, 3, 0.3, 0.7, 0.3, 0.7)
		seed("ore", map, 12, { 2770, 2771 }, 7, 0.45, 0.55, 0.45, 0.55)
		ME.root.oreExtras = nil
		P.mapX, P.mapY = 0.5, 0.5
		-- 1. No Mining.
		e.expect(M:Skill() == nil and not ME.Gather.Learned("ore"), "Mining is not learned")
		e.expect(R:Mode() == "herb" and not R:CanChoose(), "Routes gather herbs and offer no choice")
		ME.HerbMap:Refresh()
		local icons = minimapIcons()
		e.expect(not has(icons, 134566) and not has(icons, 134579), "No vein pins on the minimap without Mining (" .. #icons .. " pins)")
		local kinds = T.Kinds()
		e.expect(#kinds == 1 and kinds[1] == "herb", "Only Herbalism trainers")
		local anyOre = false
		for _, x in ipairs((T:List())) do if x.kind == "ore" then anyOre = true end end
		e.expect(not anyOre, "No Mining trainer in the list")
		-- 2. Mining learned (skill 120).
		learnMining(120, 150)
		e.expect(M:Skill() == 120 and ME.Gather.Learned("ore"), "Mining learned: skill 120")
		e.expect(R:CanChoose(), "Routes can now gather herbs, ore or both")
		ME.HerbMap:Refresh()
		icons = minimapIcons()
		e.expect(has(icons, 134566) and has(icons, 134579), "Vein pins with the ores' own icons on the minimap: " .. table.concat(icons, ","))
		-- Every ore's own icon, even when the game has not loaded it.
		local C = rawget(_G, "C_Item")
		local real = C.GetItemIconByID
		local ores = { 2770, 2771, 3340, 2775, 4278, 2772, 5833, 2776, 3858, 7911, 11370, 10620 }
		local function iconsOK(label)
			local bad = {}
			for _, id in ipairs(ores) do
				local _, _, icon = M.NodeInfo(id)
				if icon ~= real(id) then bad[#bad + 1] = id .. "=" .. tostring(icon) end
			end
			e.expect(#bad == 0, label .. table.concat(bad, ", "))
		end
		iconsOK("Every ore shows its icon ")
		C.GetItemIconByID = function() return nil end
		iconsOK("No icon from the game: every ore still shows its own ")
		C.GetItemIconByID = function() return 134400 end
		iconsOK("The game's question mark: every ore still shows its own ")
		C.GetItemIconByID = real
		-- Skill-up colours from Mining.
		local cp, cc = M.PointsPerPick(2770)
		local tp, tc = M.PointsPerPick(2771)
		local ip, ic = M.PointsPerPick(2772)
		e.expect(cp == 0 and cc == "grey", "Copper is grey at Mining 120")
		e.expect(tc == "yellow" and tp > 0.5 and tp < 1, ("Tin is yellow (%.2f a vein)"):format(tp))
		e.expect(ip == 0 and ic == "locked", "Iron needs 125: locked")
		-- GatherMate2's mining numbers, only its data add-on loaded.
		rawset(_G, "GatherMate2", nil)
		rawset(_G, "GatherMateData2MineDB", { [map] = { [2000020000] = 201, [2100021000] = 202, [2200022000] = 203, [2300023000] = 212,
			[2400024000] = 215, [2500025000] = 217, [2600026000] = 218, [2700027000] = 219 } })
		local got = {}
		for _, n in ipairs(ME.HerbMap:NodesOn(map, "ore")) do if n.gm then got[#got + 1] = n.id end end
		table.sort(got)
		e.expect(table.concat(got, ",") == "2770,2771,2772,3340,4278,10620,10620,11370",
			"GatherMate2's 201-203, 212, 215, 217-219 are Copper, Tin, Iron, Thorium, Thorium, Dark Iron, Lesser Bloodstone, Incendicite: " .. table.concat(got, ","))
		e.expect(#ME.HerbMap:NodesOn(map) == 10, "Herb spots stay herb spots (" .. #ME.HerbMap:NodesOn(map) .. ")")
		rawset(_G, "GatherMateData2MineDB", nil)
		-- A vein's loot: ore marks the spot; stones and gems count against the vein.
		local before = #(ME.root.oreNodes[map])
		local ores0, extras0 = 0, 0
		local u1 = ME:Listen("ORE_LOOTED", function() ores0 = ores0 + 1 end)
		local u2 = ME:Listen("ORE_EXTRA", function() extras0 = extras0 + 1 end)
		P.mapX, P.mapY = 0.2, 0.8
		for k = 1, 5 do
			loot(2771, 2)
			loot(2836, 1)
			if k == 3 then loot(1210, 1) end
			e.wait(2)
		end
		e.expect(ores0 == 5 and extras0 == 6, ("Five veins: ore 5 times, stones and gems 6 (%d, %d)"):format(ores0, extras0))
		e.expect(#ME.root.oreNodes[map] == before + 1, "The vein mined is saved as a spot (once, not five times)")
		local ex = ME.root.oreExtras and ME.root.oreExtras[2771]
		e.expect(ex and ex.picks == 5 and ex.got[2836] == 5 and ex.got[1210] == 1, "Tin veins: 5 mined, 5 Coarse Stone and a Shadowgem with them")
		local extra = M.ExtraValue(2771, function(i) return (R:Price(i)) end)
		e.expect(extra > 0, ("Stones and gems add to what a Tin vein is worth (%d copper a vein)"):format(extra))
		local counts = M.Counts()
		e.expect(counts[2771] == 10 and counts[2836] == 5, "Ore gathered is counted per character")
		-- Trainers for both now.
		kinds = T.Kinds()
		e.expect(#kinds == 2, "Herbalism and Mining trainers both listed now")
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
	end })

---------------------------------------------------------------------------
add({ key = "mineroute", name = "Mining routes, and herbs and ore together", group = "Gathering",
	desc = "With Herbalism and Mining both learned the routes window offers Herbs, Ore or Herbs + ore. A mining loop has only veins you can mine, its own title and heading, Find Minerals for tracking, its own saved loop and run history; a vein's stones and gems add to the run's gold without counting as picks, and herbs picked on a mining run do not count. Herbs + ore mixes both in one loop.",
	zone = { "Arathi Highlands", "" },
	player = { level = 40, herbalism = 230, mining = 200 },
	script = function(e)
		W.providerDefs.TSM(true)
		local ME, R = SIMAPI.ns, SIMAPI.ns.Routes
		local map = 1417
		W.zone.mapID = map
		rawset(_G, "GatherMate2HerbDB", nil)
		rawset(_G, "GatherMate2MineDB", nil)
		seed("herb", map, 30, { 3818, 3821, 3358 }, 11, 0.4, 0.6, 0.4, 0.6)
		seed("ore", map, 30, { 2772, 2776, 3858 }, 23, 0.4, 0.6, 0.4, 0.6)
		ME.db.routes.kind, ME.db.routes.loopMinutes, ME.db.routes.skipRegrowing = "herb", 4, false
		ME.db.overlay.enabled = false
		ME.root.savedLoops, ME.root.savedLoopsOre, ME.root.savedLoopsBoth, ME.root.runHistory = nil, nil, nil, nil
		P.mapX, P.mapY = 0.5, 0.5
		local function plan()
			e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
			return R.plan
		end
		R:Toggle()
		local p = plan()
		local win = rawget(_G, "ClassEverythingRoutes")
		e.expect(win.kind:IsShown() and (win.kind.text:GetText() or "") == "Herbs", "Both learned: the window offers what to gather, on Herbs")
		local oreRows = 0
		for _, row in ipairs(p.z.herbs) do if row.kind == "ore" then oreRows = oreRows + 1 end end
		e.expect(#p.z.herbs > 0 and oreRows == 0, "Herb mode lists herbs only")
		-- Ore.
		UI.Click(win.kind, "LeftButton", false)
		p = plan()
		e.expect(R:Mode() == "ore" and (win.kind.text:GetText() or "") == "Ore", "One click: Ore")
		local herbRows, mithril = 0, nil
		for _, row in ipairs(p.z.herbs) do
			if row.kind ~= "ore" then herbRows = herbRows + 1 end
			if row.id == 3858 then mithril = row end
		end
		e.expect(#p.z.herbs == 3 and herbRows == 0, "Mining mode lists the ores here: Iron, Gold, Mithril (" .. #p.z.herbs .. ")")
		e.expect(mithril and mithril.canPick, "Mithril (175) can be mined at 200")
		e.expect((win.w.title:GetText() or "") == "Mining routes" and (win.head:GetText() or ""):find("ORE") ~= nil, "Title Mining routes, heading about ore")
		local stops, wrong = 0, 0
		for _, s in ipairs(p.route or {}) do
			if not s.via then
				stops = stops + 1
				for id in pairs(s.probs) do if ME.Gather.KindOf(id) ~= "ore" then wrong = wrong + 1 end end
			end
		end
		e.expect(stops >= 3 and wrong == 0, ("The loop has only veins (%d stops)"):format(stops))
		local icon = R.StopIcon(p.route[1].via and p.route[2] or p.route[1])
		e.expect(icon == 134572 or icon == 134571 or icon == 134576, "Stops show the ore's icon (" .. tostring(icon) .. ")")
		-- Save and follow it.
		R:SaveLoop()
		e.expect(ME.root.savedLoopsOre and ME.root.savedLoopsOre[map] and not (ME.root.savedLoops and ME.root.savedLoops[map]), "The mining loop is saved apart from herb loops")
		R:Start()
		e.wait(0.3)
		e.expect(e.chatHas("Mining route started"), "Chat: Mining route started")
		e.expect(not win.kind:IsEnabled(), "What to gather cannot change while following")
		local _, s = R:Current()
		P.mapX, P.mapY = s.x, s.y
		e.wait(0.1)
		local f = R.FollowState()
		local found0 = f.found
		ME:Fire("ORE_LOOTED", 2772, 2)
		ME:Fire("ORE_EXTRA", 2838, 1)
		ME:Fire("ORE_EXTRA", 1529, 1)
		f = R.FollowState()
		e.expect(f.found == found0 + 1 and f.lap.picks == 1, "A vein is one pick; its stone and gem are not picks")
		e.expect(f.herbs[2838] == 1 and f.herbs[1529] == 1 and f.lap.gold > (R:Price(2772)) * 2, "...but they add to the run's gold and pick list")
		ME:Fire("HERB_LOOTED", 3821, 2)
		e.expect(R.FollowState().found == found0 + 1, "A herb picked on a mining run does not count")
		R:Stop()
		local h = ME.root.runHistory
		e.expect(h and h[#h].kind == "ore", "The run is kept as a mining run")
		e.expect(R:Totals(map).runs == 1 and R:Totals(map, "herb").runs == 0, "All mining runs here: 1; herb runs here: 0")
		-- Both.
		UI.Click(win.kind, "LeftButton", false)
		p = plan()
		e.expect(R:Mode() == "both" and (win.kind.text:GetText() or "") == "Herbs + ore", "Next click: Herbs + ore")
		local kindsIn = {}
		for _, row in ipairs(p.z.herbs) do kindsIn[row.kind] = true end
		e.expect(kindsIn.herb and kindsIn.ore, "Both herbs and ores are rated together")
		local seen = {}
		for _, st in ipairs(p.z.spots or {}) do
			for id in pairs(st.probs or {}) do seen[ME.Gather.KindOf(id) or "?"] = true end
		end
		e.expect(seen.herb and seen.ore and #p.z.spots >= 60, ("The loop is planned over herb and vein spots together (%d)"):format(#p.z.spots))
		e.expect(R:Totals(map).runs == 0, "Mining runs are not counted as herbs + ore runs")
		e.expect((win.w.title:GetText() or "") == "Gathering routes", "Title Gathering routes")
		-- Back to herbs: the herb tracking and loop again.
		UI.Click(win.kind, "LeftButton", false)
		plan()
		e.expect(R:Mode() == "herb", "Next click: Herbs again")
		-- Mining forgotten: herbs only, no choice.
		learnMining(nil)
		ME.db.routes.kind = "ore"
		e.expect(R:Mode() == "herb" and not R:CanChoose(), "Without Mining, routes gather herbs whatever was chosen")
		R:Refresh()
		e.expect(not win.kind:IsShown(), "...and the choice is hidden")
		learnMining(200, 225)
		ME.db.routes.kind = "ore"
		R:Plan(map)
		plan()
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
	end })

---------------------------------------------------------------------------
add({ key = "trainers", name = "Herbalism and Mining trainers", group = "Gathering",
	desc = "The trainer list shows your side's Herbalism and Mining trainers on both continents (only the professions you know), nearest first, what each teaches, what you can train next and the nearest trainer that teaches it; pins on the minimap near you and on the world map; opening a trainer's window remembers what it teaches; a capped skill says where to train.",
	zone = { "Durotar", "Razor Hill" },
	player = { level = 22, herbalism = 140, mining = 70, miningCap = 75, faction = "Horde" },
	script = function(e)
		local ME, T = SIMAPI.ns, SIMAPI.ns.Trainers
		local map = 1411
		W.zone.mapID = map
		ME.root.trainerSeen = nil
		P.mapX, P.mapY = 0.52, 0.42
		local list = T:List()
		local sides, kinds, alliance = {}, {}, 0
		for _, x in ipairs(list) do
			kinds[x.kind] = true
			if not x.t[4]:find("H") then alliance = alliance + 1 end
		end
		e.expect(kinds.herb and kinds.ore and alliance == 0, ("Your side's Herbalism and Mining trainers (%d, none Alliance-only)"):format(#list))
		e.expect(list[1] and list[1].t[2] == "Krunn" and list[1].here, "Nearest first: Krunn, here in Razor Hill (" .. tostring(list[1] and list[1].t[2]) .. ")")
		local conts = {}
		for _, x in ipairs(list) do conts[x.cont] = true end
		e.expect(conts["Kalimdor"] and conts["Eastern Kingdoms"], "Both continents are listed")
		local all = T:List(nil, true)
		e.expect(#all > #list, "Both sides: the other side's trainers too")
		-- What to train next.
		local nh, no = T:Next("herb"), T:Next("ore")
		e.expect(nh and nh.rank == "Expert" and nh.ready, "Herbalism 140/150: Expert next, and you can train it")
		e.expect(nh.at and nh.at.t[5] == 1454 and nh.at.yards and nh.at.yards > 1000, "The nearest that teaches Expert is in Orgrimmar, a walk away: " .. tostring(nh.at and (nh.at.t[2] .. ", " .. nh.at.zone .. ", " .. T.DistText(nh.at.yards))))
		e.expect(no and no.rank == "Journeyman" and no.ready and not no.capped, "Mining 70/75: Journeyman next, trainable, not yet at the cap")
		e.expect(no.at and no.at.top >= 2 and no.at.t[3]:find("Junior") == nil, "The nearest trainer for it teaches Journeyman (not a Junior trainer): " .. tostring(no.at and no.at.t[2]))
		-- The window.
		T:Toggle()
		local win = rawget(_G, "ClassEverythingTrainers")
		e.expect(win and win:IsShown(), "The trainer list opens")
		local txt = win.next:GetText() or ""
		e.expect(txt:find("Herbalism 140/150") and txt:find("Mining 70/75"), "It says what you can train next in each")
		local rowsShown, first = 0, nil
		for _, c in ipairs({ win.child:GetChildren() }) do
			if c:IsShown() and c.e then rowsShown = rowsShown + 1 first = first or c end
		end
		e.expect(rowsShown == #list, ("A row per trainer (%d)"):format(rowsShown))
		UI.Click(first, "LeftButton", false)
		e.expect(e.chatHas("Waypoint: "), "Clicking a trainer sets a waypoint")
		-- Minimap pins near you.
		T:RefreshMinimap()
		local mm = 0
		for _, c in ipairs({ Minimap:GetChildren() }) do
			if c:IsShown() and c.e and c.e.t[2] == "Krunn" then mm = mm + 1 end
		end
		e.expect(mm == 1, "Krunn shows on the minimap")
		-- The pin follows you every frame, not only on the twice-a-second refresh.
		local pin
		for _, c in ipairs({ Minimap:GetChildren() }) do
			if c:IsShown() and c.e and c.e.t[2] == "Krunn" then pin = c end
		end
		local _, _, _, x1, y1 = pin:GetPoint()
		local oldX = P.mapX
		P.mapX = (P.mapX or 0.52) + 0.0005
		ME.HerbMap.FollowTick()
		local _, _, _, x2, y2 = pin:GetPoint()
		e.expect(x2 < x1 - 0.01 and math.abs(y2 - y1) < 1e-6, ("Walking east moves Krunn's pin west at once (%.2f -> %.2f)"):format(x1, x2))
		P.mapX = (P.mapX or 0.52) + 0.0005
		e.wait(0.2)
		local _, _, _, x3 = pin:GetPoint()
		e.expect(x3 < x2 - 0.01, ("...from the next frame on, between refreshes (%.2f -> %.2f)"):format(x2, x3))
		P.mapX = oldX
		-- Standing still: the map position (a new table each read) is not read again.
		e.wait(0.5)
		local reads = W.mapReads or 0
		e.wait(3)
		e.expect((W.mapReads or 0) == reads, ("Standing still for 3 s: %d map position reads (the answer is kept until you move)"):format((W.mapReads or 0) - reads))
		-- World map pins (a stand-in world map).
		local wm = CreateFrame("Frame", "WorldMapFrame", UIParent)
		wm:SetSize(1000, 667)
		local canvas = CreateFrame("Frame", nil, wm)
		canvas:SetAllPoints()
		wm.GetCanvas = function() return canvas end
		wm.GetMapID = function() return 1454 end
		wm:Show()
		T:RefreshWorld()
		local pins = 0
		for _, c in ipairs({ canvas:GetChildren() }) do if c:IsShown() and c.e then pins = pins + 1 end end
		e.expect(pins == 2, ("Orgrimmar's map: its Herbalism and Mining trainers (%d pins)"):format(pins))
		wm:Hide()
		-- The training window: what Krunn teaches is remembered.
		local oldGUID, oldN, oldI = UnitGUID, rawget(_G, "GetNumTrainerServices"), rawget(_G, "GetTrainerServiceInfo")
		rawset(_G, "UnitGUID", function(u) if u == "npc" then return "Creature-0-1-2-3-3175-0000ABCD" end return oldGUID(u) end)
		rawset(_G, "GetNumTrainerServices", function() return 3 end)
		rawset(_G, "GetTrainerServiceInfo", function(i)
			return ({ { "Mining", "Journeyman" }, { "Mining", "Expert" }, { "Smelt Tin", "" } })[i][1], ({ "Journeyman", "Expert", "" })[i], "available"
		end)
		W.fire("TRAINER_SHOW")
		e.wait(0.1)
		rawset(_G, "UnitGUID", oldGUID)
		rawset(_G, "GetNumTrainerServices", oldN)
		rawset(_G, "GetTrainerServiceInfo", oldI)
		local krunn
		for _, t in ipairs(T.LIST) do if t[1] == 3175 then krunn = t end end
		local top, known = T.Rank(krunn)
		e.expect(top == 3 and known, "Krunn's window seen: teaches up to Expert, known")
		e.expect(e.chatHas("Krunn teaches Mining up to Expert"), "Chat says so once")
		-- Capped: told where to train.
		P.skills.mining = 75
		ME.Mining.ForgetSkill()
		T:CheckCapped()
		e.expect(e.chatHas("Mining is at its cap %(75%): train Journeyman"), "At the cap: told to train Journeyman, with the nearest trainer")
		-- Mining dropped: its trainers go.
		P.skills.mining = nil
		ME.Mining.ForgetSkill()
		ME:Fire("PROFESSIONS_CHANGED")
		local anyOre = false
		for _, x in ipairs((T:List())) do if x.kind == "ore" then anyOre = true end end
		e.expect(not anyOre, "Without Mining no Mining trainer is listed")
		P.skills.mining = 70
		ME.Mining.ForgetSkill()
		T:Refresh()
		e.wait(0.3)
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
	end })

---------------------------------------------------------------------------
add({ key = "smelt", name = "Smelt or sell: bars against ore, and smelting skill-ups", group = "Gathering",
	desc = "Each ore's tooltip says whether its bars sell for more than the ore (after the auction cut, coal bought counted) and the smelt's colour; the Smelt or sell panel opens beside the Mining window with what your bags hold and every smelt within your skill, colours read from the window.",
	zone = { "Loch Modan", "Thelsamar" },
	player = { level = 24, herbalism = 120 },
	script = function(e)
		local ME, S = SIMAPI.ns, SIMAPI.ns.Smelt
		-- Bars as the game has them.
		W.items[2840] = { id = 2840, name = "Copper Bar", icon = 133216, q = 1, sell = 10, buy = 0, stack = 20, inv = 0, class = 7, sub = 7 }
		W.items[3576] = { id = 3576, name = "Tin Bar", icon = 133217, q = 1, sell = 25, buy = 0, stack = 20, inv = 0, class = 7, sub = 7 }
		W.items[2841] = { id = 2841, name = "Bronze Bar", icon = 133217, q = 1, sell = 50, buy = 0, stack = 20, inv = 0, class = 7, sub = 7 }
		W.providerDefs.TSM(true)
		local function price(v) return { dbmarket = v, dbminbuyout = v, dbhistorical = v, dbregionmarketavg = v, dbregionsaleavg = v, dbregionhistorical = v, dbregionsalerate = 0.6, dbregionsoldperday = 50 } end
		W.tsmOverride = { [2770] = price(30), [2840] = price(150), [2771] = price(250), [3576] = price(120), [2841] = price(300) }
		e.expect(S:TipLines(2770) == nil, "No smelt lines on ore without Mining")
		learnMining(55, 75)
		W.addItem(2770, 20, true)
		W.addItem(2771, 10, true)
		local R = S.RECIPES
		local copper, tin, bronze
		for _, r in ipairs(R) do
			if r[1] == 2657 then copper = r elseif r[1] == 3304 then tin = r elseif r[1] == 2659 then bronze = r end
		end
		local wc, wt = S:Weigh(copper), S:Weigh(tin)
		e.expect(wc.gain > 0 and wc.have == 20 and wc.priced, ("Copper: a bar sells for more than its ore (%+d c a smelt, 20 in bags)"):format(wc.gain))
		e.expect(wt.gain < 0 and wt.have == 10, ("Tin: the ore sells for more than the bar (%+d c a smelt)"):format(wt.gain))
		e.expect(S.Color(copper, 55) == "green" and S.Color(tin, 55) == "yellow" and S.Color(bronze, 49) == "orange" and S.Color(copper, 60) == "grey",
			"Colours from the smelts' skill levels")
		e.expect(S.SkillUps(tin, 55, 10) > 2 and S.SkillUps(copper, 60, 10) == 0, "Skill-ups likely from smelting: some from yellow, none from grey")
		local inBags = S:List(true)
		e.expect(#inBags == 2 and inBags[1].recipe == copper, "In your bags: copper first (it pays), tin listed too")
		local all = S:List(false)
		local hasBronze, hasSilver = false, false
		for _, w in ipairs(all) do
			if w.recipe == bronze then hasBronze = true end
			if w.recipe[1] == 2658 then hasSilver = true end
		end
		e.expect(hasBronze and not hasSilver, "Every smelt within your skill (bronze at 55, not silver at 65)")
		-- Tooltips.
		local tc, tt = S:TipLines(2770), S:TipLines(2771)
		e.expect(tc and tc[1][1]:find("smelt: %+") and tc[1][1]:find("green"), "Copper Ore's tooltip: smelt, and the colour")
		e.expect(tt and tt[1][1]:find("sell it"), "Tin Ore's tooltip: sell it")
		local barLines = ""
		for _, l in ipairs(S:TipLines(2840) or {}) do barLines = barLines .. l[1] .. "\n" end
		e.expect(barLines:find("Bronze Bar x2"), "A bar used in another smelt gets that smelt's line")
		GameTooltip:SetOwner(UIParent, "ANCHOR_CURSOR")
		GameTooltip:SetItemByID(2770)
		e.wait(0.1)
		local found = false
		for i = 1, GameTooltip:NumLines() do
			local fs = rawget(_G, "GameTooltipTextLeft" .. i)
			local t = fs and fs:GetText()
			if t and t:find("Smelt Copper Bar") then found = true end
		end
		e.expect(found, "The game tooltip of Copper Ore shows the smelt line")
		GameTooltip:Hide()
		ME.db.herbs.smeltTips = false
		e.expect(S:TipLines(2770) == nil, "Tooltip lines can be turned off")
		ME.db.herbs.smeltTips = true
		-- The Mining window opens: the panel opens beside it, colours read from it.
		local info = {
			[2657] = { learned = true, relativeDifficulty = 3 },
			[3304] = { learned = true, relativeDifficulty = 1 },
			[2659] = { learned = false, relativeDifficulty = 1 },
		}
		local prof = { professionID = 186, professionName = "Mining" }
		rawset(_G, "C_TradeSkillUI", {
			GetRecipeInfo = function(id) return info[id] end,
			GetBaseProfessionInfo = function() return prof end,
		})
		local pf = CreateFrame("Frame", "ProfessionsFrame", UIParent)
		pf:SetSize(400, 500)
		pf:SetPoint("TOPLEFT", 20, -100)
		pf:Show()
		W.fire("TRADE_SKILL_SHOW")
		e.wait(0.2)
		local win = rawget(_G, "ClassEverythingSmelt")
		e.expect(S:Shown() and win:GetLeft() >= pf:GetRight(), "The panel opens beside the Mining window")
		e.expect(S.Color(copper, 55) == "grey", "The window's own colour wins (grey there)")
		local list = S:List(false)
		local bronzeListed = false
		for _, w in ipairs(list) do if w.recipe == bronze then bronzeListed = true end end
		e.expect(not bronzeListed, "A smelt the window says you have not learned is left out")
		e.expect(ME.root.smeltKnown[ME.charKey][2657], "Known smelts are kept for this character")
		local text = {}
		for _, r in ipairs({ win:GetChildren() }) do
			if r:IsShown() and r.name then text[#text + 1] = (r.head and r.head:IsShown() and r.head:GetText() or "") .. (r.name:GetText() or "") .. " " .. (r.verdict and r.verdict:GetText() or "") end
		end
		local joined = table.concat(text, "\n")
		e.expect(joined:find("In your bags") and joined:find("20 x Copper Ore") and joined:find("smelt") and joined:find("sell as is"), "Rows: what your bags hold, smelt or sell")
		e.expect((win.foot:GetText() or ""):find("Smelting what pays"), "The footer sums what smelting pays")
		e.wait(0.5)
		W.fire("TRADE_SKILL_CLOSE")
		e.expect(not S:Shown(), "Closing the Mining window closes the panel")
		-- Another profession's window: no panel.
		prof = { professionID = 182, professionName = "Herbalism" }
		info = {}
		W.fire("TRADE_SKILL_SHOW")
		e.expect(not S:Shown(), "Another profession's window opens no panel")
		W.fire("TRADE_SKILL_CLOSE")
		prof = { professionID = 186, professionName = "Mining" }
		ME.db.herbs.smeltPanel = false
		W.fire("TRADE_SKILL_SHOW")
		e.expect(not S:Shown(), "The panel beside the Mining window can be turned off")
		ME.db.herbs.smeltPanel = true
		W.fire("TRADE_SKILL_CLOSE")
		-- /mage smelt
		SlashCmdList.CLASSEVERYTHING("smelt")
		e.expect(S:Shown(), "/mage smelt opens it")
		e.wait(0.5)
		pf:Hide()
		rawset(_G, "C_TradeSkillUI", nil)
		W.tsmOverride = nil
	end })

---------------------------------------------------------------------------
add({ key = "topprices", name = "Top 10 herb prices below the gold bar", group = "Gathering",
	desc = "The ten dearest herbs hang below the gold bar with their price each and how it stands against the usual. The tab on the bar's edge, /mage top and the right-click menu open and close it. Right-click the heading for ore. The loot feed keeps clear of it.",
	zone = { "Hillsbrad Foothills", "Tarren Mill" },
	player = { level = 51, herbalism = 270 },
	script = function(e)
		local ME, T = SIMAPI.ns, SIMAPI.ns.TopPrices
		local bar = rawget(_G, "ClassEverythingLoot")
		local tab = rawget(_G, "ClassEverythingTopPricesTab")
		e.wait(4)
		local panel = rawget(_G, "ClassEverythingTopPrices")
		e.expect(panel and panel:IsVisible() and tab:IsVisible(), "There from the start, below the gold bar")
		local entry = ME.Market.Entry
		ME.Market.Entry = function(id) local x = entry(id) x.auction = nil return x end
		T:Refresh()
		ME.Market.Entry = entry
		e.expect(panel.empty:IsShown() and not panel.rows[1]:IsShown(), "No auction prices: it says so, and lists no vendor prices")
		W.providerDefs.TSM(true)
		local function price(v, usual) return { dbmarket = v, dbminbuyout = v, dbhistorical = usual or v, dbregionmarketavg = usual or v, dbregionsaleavg = v, dbregionhistorical = usual or v, dbregionsalerate = 0.5, dbregionsoldperday = 40 } end
		W.tsmOverride = { [2770] = price(90, 80), [2771] = price(260, 250) }
		local ids = ME.Herbs.ItemIDs()
		for i, id in ipairs(ids) do W.tsmOverride[id] = price(100 * i, 80 * i) end
		ME.root.herbScan = { [ids[3]] = { min = 990000, qty = 4, t = time() - 720 } }
		ME.Value.ForgetPrices()
		ME:Fire("HERB_PRICES_UPDATED")
		e.wait(1)
		local list = T.List("herb")
		e.expect(#list == 10 and list[1].id == ids[3] and list[2].id == ids[#ids] and list[10].auction < list[2].auction, "Ten herbs, the dearest first: " .. list[1].name)
		local shown = 0
		for _, r in ipairs(panel.rows) do if r:IsShown() then shown = shown + 1 end end
		e.expect(shown == 10 and panel.rows[1].price:GetText() == ME.Market.Coins(990000) and panel.rows[2].change:GetText() == "+25%", "Price each, and against its usual: " .. tostring(panel.rows[2].change:GetText()))
		e.expect(panel.head.asOf:GetText() == "scan 12 min ago", "How old the prices are: " .. tostring(panel.head.asOf:GetText()))
		e.expect(panel:GetTop() <= bar:GetBottom() and math.abs(panel:GetLeft() - bar:GetLeft()) < 1 and math.abs(panel:GetWidth() - bar:GetWidth()) < 1, "Right below the bar, as wide as it is")
		panel.rows[1]:GetScript("OnEnter")(panel.rows[1])
		e.expect(GameTooltip:IsShown(), "A row's tooltip lists every source")
		GameTooltip:Hide()
		-- The loot feed goes past it.
		for i = 1, 6 do ME.Loot:Feed(136246, ("|cffffffff[Herb %d]|r"):format(i), 1000 * i) end
		ME.db.loot.feedSide = 3
		e.wait(1)
		local feed
		for _, c in ipairs({ bar:GetChildren() }) do if c.lines then feed = c end end
		e.expect(feed.lines[1]:GetTop() <= panel:GetBottom() + 1, "The loot feed below the bar starts under the list")
		-- Off and on: the tab.
		tab:Click()
		e.expect(not panel:IsShown() and tab:IsVisible(), "The tab closes it and stays")
		e.wait(1)
		e.expect(feed.lines[1]:GetTop() > bar:GetBottom() - 20, "...and the feed moves up")
		ME:Fire("HERB_PRICES_UPDATED")
		e.wait(1)
		e.expect(not panel:IsShown(), "New prices do not open it again")
		SlashCmdList.CLASSEVERYTHING("top")
		e.expect(panel:IsShown(), "/mage top opens it")
		ME.db.loot.feedSide = 1
		e.wait(1)
		local tracker, hit = rawget(_G, "ClassEverythingHerbMini"), 0
		for _, fs in ipairs(feed.lines) do
			for _, o in ipairs({ tracker, panel, bar, rawget(_G, "ClassEverythingXPFeed") }) do
				if fs:IsShown() and o:IsVisible() and fs:GetLeft() < o:GetRight() and fs:GetRight() > o:GetLeft() and fs:GetBottom() < o:GetTop() and fs:GetTop() > o:GetBottom() then hit = hit + 1 end
			end
		end
		e.expect(tracker:IsVisible() and hit == 0, "The loot feed finds a place clear of the list, the bar and the herb tracker (" .. hit .. ")")
		-- Ore, and only what you can gather.
		panel.head:GetScript("OnClick")(panel.head, "RightButton")
		e.expect(panel.rows[1].e.id == T.List("ore")[1].id and panel.rows[1].e.id ~= ids[3] and panel.head.title:GetText():find("Ore"), "Right-click on the heading: ore")
		SlashCmdList.CLASSEVERYTHING("top herbs")
		ME.db.loot.topMine = true
		T:Refresh()
		local hard = 0
		for _, r in ipairs(panel.rows) do if r:IsShown() and not r.e.canGather then hard = hard + 1 end end
		e.expect(hard == 0 and panel.rows[1]:IsShown(), "Only what you can gather")
		ME.db.loot.topMine = false
		T:Refresh()
		-- Bar at the bottom of the screen: the list goes above it.
		local at = { bar:GetPoint(1) }
		bar:ClearAllPoints()
		bar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 20)
		e.wait(0.1)
		T:Refresh()
		e.wait(0.1)
		e.expect(panel:GetBottom() >= bar:GetTop(), "No room below: above the bar")
		bar:ClearAllPoints()
		bar:SetPoint(unpack(at))
		e.wait(0.1)
		T:Refresh()
		-- In a fight nothing is worked out; right after it is.
		local built, real = 0, T.List
		T.List = function(...) built = built + 1 return real(...) end
		local a = SC.spawn("farmer", { dist = 20, angle = 0, hp = 60000 })
		e.target(a)
		W.aggro(a) a.rooted = true
		e.wait(0.3)
		ME:Fire("HERB_PRICES_UPDATED")
		e.wait(1)
		local during = built
		e.killAll()
		e.until_(function() return built > 0 end, 10)
		T.List = real
		e.expect(during == 0 and built > 0, ("Not in a fight (%d), right after it (%d)"):format(during, built))
		-- With the bar off there is no list, and the command says why.
		ME.db.loot.bar = false
		ME.Loot:Refresh()
		e.expect(not panel:IsVisible() and not tab:IsVisible(), "Gold bar off: gone with it")
		ME.db.loot.bar = true
		ME.Loot:Refresh()
		e.wait(1)
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
	end })

add({ key = "marketprices", name = "Herb prices and ore prices: two price tables", group = "Gathering",
	desc = "/mage prices opens a table of herbs and one of ore, bars, stones and gems: price each (your auction scan while fresh, else TSM, else the vendor's), against the usual price, sold a day, how many were up, a stack, your bags and what the price is as of. Columns sort, the wheel scrolls, a row's tooltip lists every source.",
	zone = { "Hillsbrad Foothills", "Tarren Mill" },
	player = { level = 44, herbalism = 230 },
	script = function(e)
		local ME, M = SIMAPI.ns, SIMAPI.ns.Market
		W.items[2840] = { id = 2840, name = "Copper Bar", icon = 133216, q = 1, sell = 10, buy = 0, stack = 20, inv = 0, class = 7, sub = 7 }
		W.providerDefs.TSM(true)
		local function price(v, usual, perDay) return { dbmarket = v, dbminbuyout = v, dbhistorical = usual or v, dbregionmarketavg = usual or v, dbregionsaleavg = v, dbregionhistorical = usual or v, dbregionsalerate = 0.5, dbregionsoldperday = perDay or 40 } end
		-- Fadeleaf dear today, Kingsblood cheap today, Goldthorn the dearest.
		W.tsmOverride = { [3818] = price(1500, 1000, 55), [3356] = price(600, 1000, 120), [3821] = price(4200, 4000, 30), [2770] = price(90, 80, 300), [2840] = price(260, 250, 80) }
		learnMining(150, 225)
		ME.root.herbScan = { [3818] = { min = 1650, qty = 412, t = time() - 720 }, [2770] = { min = 95, qty = 3120, t = time() - 720 } }
		ME.Value.ForgetPrices()
		W.addItem(3818, 14, true)
		W.addItem(2770, 20, true)
		-- One entry, from each kind of source.
		local fade, kings, copper = M.Entry(3818), M.Entry(3356), M.Entry(2770)
		e.expect(fade.source == "scan" and fade.price == 1650 and fade.up == 412, "A fresh auction scan comes first: Fadeleaf at its scanned price, 412 up")
		e.expect(math.abs(fade.change - 0.65) < 0.001, ("...and against its usual price (%+d%%)"):format(fade.change * 100))
		e.expect(kings.source == "TSM" and kings.price == 600 and kings.change < 0 and kings.up == nil, "Without a scan, TSM's price (Kingsblood, under its usual)")
		e.expect(fade.have == 14 and fade.stack == 1650 * 20 and math.abs(fade.perDay - 55) < 0.01, "Bags, a stack and sold a day")
		e.expect(M.Coins(123456) == "12|cffffd100g|r 34|cffc7c7cfs|r" and M.Coins(45) == "45|cffeda55fc|r", "Coins read short, with coloured letters")
		-- Both panels.
		SlashCmdList.CLASSEVERYTHING("prices")
		e.wait(0.4)
		local hf, of = rawget(_G, "ClassEverythingMarketHerb"), rawget(_G, "ClassEverythingMarketOre")
		e.expect(M:Shown("herb") and M:Shown("ore") and hf:GetRight() <= of:GetLeft() + 1, "/mage prices opens both, herbs left of ore")
		local sub = hf.meWindow.subtitle:GetText() or ""
		e.expect(sub:find("Prices as of") and sub:find("your auction scan 12 min ago") and sub:find("TSM as of your last login"), "The subtitle says what the prices are as of: " .. sub)
		local function rowsOf(f)
			local out = {}
			for _, c in ipairs({ f:GetChildren() }) do
				if c:IsShown() and c.cells then out[#out + 1] = c end
			end
			table.sort(out, function(a, b) return a:GetTop() > b:GetTop() end)
			return out
		end
		local rows = rowsOf(hf)
		e.expect(#rows == 14 and rows[1].head:IsShown() and rows[1].head:GetText():find("Herbs"), "Fourteen rows, under a 'Herbs' heading")
		e.expect(rows[2].e and rows[2].e.id == 3821, "Dearest first: " .. tostring(rows[2].e and rows[2].e.name))
		local fadeRow
		for _, r in ipairs(rows) do if r.e and r.e.id == 3818 then fadeRow = r end end
		e.expect(fadeRow and fadeRow.cells.change:GetText() == "+65%" and fadeRow.cells.up:GetText() == "412" and fadeRow.cells.age:GetText() == "12 min" and fadeRow.cells.have:GetText() == "14",
			"Fadeleaf's row: +65%, 412 on the AH, as of 12 min, 14 in bags")
		-- Sort by a column: click 'vs usual'.
		local head
		for _, c in ipairs({ hf:GetChildren() }) do if c.text and c.text.GetText and (c.text:GetText() or ""):find("^vs usual") then head = c end end
		head:GetScript("OnClick")(head)
		rows = rowsOf(hf)
		e.expect(rows[2].e.id == 3818 and ME.db.market.herb.sort == "change", "Clicking 'vs usual' sorts by it: the biggest riser first")
		head:GetScript("OnClick")(head)
		rows = rowsOf(hf)
		e.expect(rows[2].e.id == 3356, "Clicking again turns it round: the biggest faller first")
		-- The wheel scrolls.
		local first = rows[2].e.id
		hf:GetScript("OnMouseWheel")(hf, -1)
		rows = rowsOf(hf)
		e.expect(not (rows[2].e and rows[2].e.id == first), "The mouse wheel scrolls the list")
		hf:GetScript("OnMouseWheel")(hf, 1)
		-- Only what you can gather.
		local total = 0
		for _, sec in ipairs(M.Sections("herb")) do total = total + #sec[2] end
		ME.db.market.herb.mine = true
		M:Refresh("herb")
		local list = M:Build("herb")
		local shown, locked = 0, false
		for _, it in ipairs(list) do if not it.head then shown = shown + 1 if it.kind and (it.req or 0) > 230 then locked = true end end end
		e.expect(shown < total and not locked, ("'What I can gather' leaves out herbs above your skill (%d of %d)"):format(shown, total))
		ME.db.market.herb.mine = false
		ME.db.market.herb.sort, ME.db.market.herb.desc = "price", true
		M:Refresh("herb")
		-- Ore: ore, bars, stones and gems.
		local heads = {}
		for _, it in ipairs(M:Build("ore")) do if it.head then heads[#heads + 1] = it.head end end
		e.expect(table.concat(heads, ", ") == "Ore, Bars, Stones and gems", "Ore prices list " .. table.concat(heads, ", "))
		e.expect(copper.source == "scan" and ME.root.marketOre == true, "Ore prices opened: auction scans cover ore and bars")
		-- A row's tooltip.
		rows = rowsOf(hf)
		for _, r in ipairs(rows) do if r.e and r.e.id == 3818 then fadeRow = r end end
		fadeRow:GetScript("OnEnter")(fadeRow)
		local tip = ""
		for i = 1, GameTooltip:NumLines() do
			local l, rt = rawget(_G, "GameTooltipTextLeft" .. i), rawget(_G, "GameTooltipTextRight" .. i)
			tip = tip .. (l and l:GetText() or "") .. " " .. (rt and rt:IsShown() and rt:GetText() or "") .. "\n"
		end
		e.expect(tip:find("Your scan, 12 min ago") and tip:find("TSM usual") and tip:find("You get, after the cut") and tip:find("In your bags: 14"), "A row's tooltip lists every source, what you get and your bags")
		fadeRow:GetScript("OnLeave")(fadeRow)
		-- Scan now away from the auction house.
		local scan
		for _, c in ipairs({ hf:GetChildren() }) do if c.GetText and c:GetText() == "Scan now" then scan = c end end
		scan:GetScript("OnClick")(scan)
		e.expect(e.chatHas("Open the auction house"), "Scan now away from the auction house says to open it")
		-- No prices at all: vendor prices, and it says so.
		W.providerDefs.TSM(false)
		ME.root.herbScan = {}
		ME.Value.ForgetPrices()
		M:Refresh("herb")
		e.expect((hf.meWindow.subtitle:GetText() or ""):find("No auction prices yet"), "Without any auction prices it says so and shows vendor prices")
		W.providerDefs.TSM(true)
		ME.root.herbScan = { [3818] = { min = 1650, qty = 412, t = time() - 720 }, [2770] = { min = 95, qty = 3120, t = time() - 720 } }
		ME.Value.ForgetPrices()
		M:Refresh("herb")
		M:Refresh("ore")
		e.wait(0.5)
		e.key("ESCAPE")
		e.wait(0.2)
		e.expect(not M:Shown("herb") or not M:Shown("ore"), "Escape closes a price table")
		M:Show()
		e.wait(0.3)
		W.tsmOverride = nil
	end })

---------------------------------------------------------------------------
add({ key = "tsmage", name = "TSM prices: reminder when newer data is probably waiting", group = "Gathering",
	desc = "TSM's prices only load at login or /reload. At each login the add-on notes whether TSM's herb and ore prices changed, learns how often new data shows up, and once the loaded data is older than that says once that a /reload would probably bring newer prices. It never reloads.",
	zone = { "Hillsbrad Foothills", "Tarren Mill" },
	player = { level = 44, herbalism = 230 },
	script = function(e)
		local ME, A = SIMAPI.ns, SIMAPI.ns.TSMAge
		local clock = 1800000000
		A.Now = function() return clock end
		local function hours(h) clock = clock + h * 3600 end
		local function chats(pat)
			local n = 0
			for _, c in ipairs(UI.chat) do if c.text:find(pat) then n = n + 1 end end
			return n
		end
		local function newData(v)
			W.tsmOverride = { [2447] = { dbmarket = v, dbhistorical = v, dbregionmarketavg = v } }
			ME.Value.ForgetPrices()
		end
		W.providerDefs.TSM(true)
		ME.root.tsmAge = nil
		newData(100)
		e.expect(A:Check() == true and ME.root.tsmAge.changedAt == clock, "The first login dates the TSM data that is loaded")
		hours(2)
		e.expect(A:Check() == false, "A reload with the same prices: nothing new came in")
		e.expect(not A:Due(), "Two hours old: nothing newer expected yet (guessing every 6 h)")
		A:Tick()
		e.expect(chats("TSM prices: the data in game") == 0, "No reminder while it is not due")
		hours(5)
		e.expect(A:Due(), "Seven hours old: newer is probably waiting")
		A:Tick()
		A:Tick()
		e.expect(chats("TSM prices: the data in game first showed up 7 h ago") == 1, "Said once in chat, with how old the data is")
		e.expect(e.chatHas("guessing every 6 h"), "...and that the 6 hours is a guess so far")
		-- New data at the next two reloads: it learns the gap.
		newData(120)
		e.expect(A:Check() == true and not A:Due(), "New prices at a reload: dated afresh")
		hours(3)
		newData(130)
		A:Check()
		local gap, learned = A:Gap()
		e.expect(learned and gap == 3 * 3600, ("Learns the usual gap from your own updates (%s)"):format(A.Hours(gap)))
		hours(4)
		e.expect(A:Due(), "Older than the learned gap: due again")
		-- The price tables say so on their top line.
		SlashCmdList.CLASSEVERYTHING("prices herbs")
		e.wait(0.5)
		local sub = rawget(_G, "ClassEverythingMarketHerb").meWindow.subtitle:GetText() or ""
		e.expect(sub:find("TSM loaded 4 h ago, newer probably on your PC: /reload", 1, true), "The herb price table top line says newer TSM data is probably waiting: " .. sub)
		A:Tick()
		e.expect(e.chatHas("usually comes about every 3 h for you"), "The reminder says how often new data usually comes")
		SlashCmdList.CLASSEVERYTHING("tsm")
		e.expect(e.chatHas("TSM prices in game first showed up 4 h ago") and e.chatHas("/reload to load it"), "/mage tsm tells how old the data is")
		-- Turned off: quiet.
		ME.db.tsmAge.remind = false
		newData(140)
		A:Check()
		hours(10)
		local before = chats("TSM prices: the data in game")
		A:Tick()
		e.expect(chats("TSM prices: the data in game") == before, "Turned off in Options: no reminder")
		ME.db.tsmAge.remind = true
		-- Without TSM: nothing to date.
		W.providerDefs.TSM(false)
		ME.Value.ForgetPrices()
		e.expect(A.Signature() == nil and A:Age() == nil, "Without TSM there is nothing to date")
		SlashCmdList.CLASSEVERYTHING("tsm")
		e.expect(e.chatHas("TSM is not loaded"), "/mage tsm says TSM is not loaded")
		W.providerDefs.TSM(true)
		W.tsmOverride = nil
		ME.Value.ForgetPrices()
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
	end })
