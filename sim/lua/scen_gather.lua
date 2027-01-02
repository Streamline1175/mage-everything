-- Class Everything simulator: herb route scenarios (gathering area).
local SC = SIMSCENARIOS; local W, UI = SIMWORLD, SIMUI; local P = W.player; local add = SC.add

-- Spots of your own on a map: n of them, a fixed pseudo-random spread.
local function seedSpots(map, n, herbs, seed, x0, x1, y0, y1)
	local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648 return seed / 2147483648 end
	local list = {}
	for i = 1, n do
		list[#list + 1] = { x = x0 + rnd() * (x1 - x0), y = y0 + rnd() * (y1 - y0), n = 2, ids = { [herbs[i % #herbs + 1]] = 2 } }
	end
	local ME = SIMAPI.ns
	ME.root.nodes = ME.root.nodes or {}
	ME.root.nodes[map] = list
	rawset(_G, "GatherMate2HerbDB", nil)
	return list
end
local function count(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end
local function keysOf(route)
	local out = {}
	for _, s in ipairs(route or {}) do if not s.via then out[#out + 1] = ("%.4f:%.4f"):format(s.x, s.y) end end
	return table.concat(out, ",")
end

-- A walking router stand-in: straight walks, each answered after `delay`
-- seconds, one at a time; Available() as `avail` says.
local function polestar(e, delay)
	local MW, MH = 3000, 2000
	local C = rawget(_G, "C_Map")
	C.GetWorldPosFromMapPos = function(_, v) return 0, CreateVector2D(-v.y * MH, -v.x * MW) end
	local st = { calls = 0, avail = true }
	rawset(_G, "Polestar_NavEngine", {
		Available = function() return st.avail end,
		Cancel = function() end,
		Find = function(c, from, to, cb)
			st.calls = st.calls + 1
			C_Timer.After(delay, function()
				local L = math.sqrt((to.x - from.x) ^ 2 + (to.y - from.y) ^ 2)
				cb({ { map = c, x = from.x, y = from.y }, { map = c, x = to.x, y = to.y } }, L, { yards = L })
			end)
			return {}
		end,
	})
	W.addons.Polestar = true
	e.SC.pole = st
	return MW, MH
end

---------------------------------------------------------------------------
add({ key = "gatherground", name = "Herb route: walks given up cleanly", group = "Gathering",
	desc = "While the walks of a loop are still being worked out, picking another loop, Rebuild, or starting a cut on trial leaves nothing stuck on \"working out the walks\"; Rebuild while following keeps the followed loop's walks coming; a walk worked out while the walking map was not loaded is asked again later.",
	zone = { "Alterac Mountains", "Uplands" },
	player = { level = 40, herbalism = 230 },
	setup = function(e)
		W.zone.mapID = 1416
		polestar(e, 0.25)
		seedSpots(1416, 70, { 3358, 3821, 3818, 3357 }, 5, 0.08, 0.92, 0.1, 0.9)
		local ME = SIMAPI.ns
		ME.root.ground = nil
		ME.db.routes.loopMinutes = 6
		ME.db.overlay.enabled = false
		P.mapX, P.mapY = 0.3, 0.3
	end,
	script = function(e)
		W.providerDefs.TSM(true)
		local ME, R, T = SIMAPI.ns, SIMAPI.ns.Routes, SIMAPI.ns.Terrain
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		local p = R.plan
		local v1 = p.variants[p.pick]
		e.expect(#p.variants >= 2, "Several loops on offer (" .. #p.variants .. ")")
		e.expect(v1 and v1.groundBusy, "The first loop's walks are being worked out")
		local other = p.pick == 1 and 2 or 1
		R:Pick(other)
		e.expect(not v1.groundBusy and v1.legs == nil, "Picking another loop gives up the first one's walks (not stuck working them out)")
		e.expect(T:Waiting(v1) == 0, "Its waiting searches are dropped")
		local v2 = p.variants[other]
		e.until_(function() return v2.legs and not v2.groundBusy end, 30)
		e.expect(v2.legs and not v2.groundBusy, "The loop picked gets its walks")
		local note = rawget(_G, "ClassEverythingRoutes").note:GetText() or ""
		e.expect(not note:find("working out the walks"), "The window no longer says it is working out the walks")
		-- Back to the first, then Rebuild while it is still working.
		R:Pick(p.pick == 1 and 2 or 1)
		local busyOne = p.variants[p.pick]
		e.expect(busyOne.groundBusy, "The first loop works its walks out again")
		R:Plan()
		e.expect(not busyOne.groundBusy, "Rebuild gives up the old plan's walks")
		e.until_(function() local q = R.plan return q and q.z and not q.busy end, 40)
		-- Start while the walks are still coming, then Rebuild: they keep coming.
		local q = R.plan
		local fv = q.variants[q.pick]
		R:Start()
		e.expect(R:Following(), "Following the new loop while its walks are worked out")
		R:Plan()
		local f = R.FollowState()
		e.until_(function()
			local st = R.FollowState()
			if not (st and st.legs) then return false end
			for i = 1, #st.route do if not st.legs[i] then return false end end
			return true
		end, 40)
		local all = f and f.legs ~= nil
		for i = 1, f and #f.route or 0 do if not (f.legs and f.legs[i]) then all = false end end
		e.expect(all, "Rebuild while following keeps the followed loop's walks coming (all " .. (f and #f.route or 0) .. " legs)")
		R:Stop()
		e.until_(function() local r = R.plan return r and r.z and not r.busy end, 40)
		-- A cut on trial (an out-of-the-way stretch left out, its walks not
		-- checked yet) when Start is pressed: the checked loop is followed.
		local r = R.plan
		local v = r.variants[r.pick]
		e.until_(function() return v.legs and not v.groundBusy end, 30)
		local keep = { route = v.route, legs = v.legs, L = v.L, T = v.T, copper = v.copper, gph = v.gph, trimmed = v.trimmed }
		local cut = {}
		for i = 1, math.min(5, #v.route) do cut[i] = v.route[i] end
		v.refine = v.refine or { tries = 0, tried = {}, cut = 0, saved = 0, gone = {} }
		v.refine.trial = { score = 1, herbs = #v.route - #cut, keep = keep, gone = {} }
		v.route, v.legs, v.groundBusy, v.trimmed = cut, {}, true, 2
		r.route = cut
		R:Start()
		local fs = R.FollowState()
		e.expect(fs and fs.route == keep.route, "Start during a trial follows the checked loop, not the unchecked cut")
		e.expect(v.trimmed == keep.trimmed and not v.groundBusy and not v.refine.trial, "The trial is put back whole (stops left out by it too)")
		R:Stop()
		-- A walk asked while the walking map is not loaded is not kept.
		local pole = e.SC.pole
		pole.avail = false
		local res1
		T:Path(1416, { x = 0.111, y = 0.222 }, { x = 0.141, y = 0.252 }, function(res) res1 = res end)
		e.wait(0.3)
		e.expect(res1 and res1.why == "nomap", "Without the walking map the walk is straight, and says why")
		pole.avail = true
		local before, res2 = pole.calls, nil
		T:Path(1416, { x = 0.111, y = 0.222 }, { x = 0.141, y = 0.252 }, function(res) res2 = res end)
		e.until_(function() return res2 ~= nil end, 5)
		e.expect(pole.calls > before and res2 and res2.source == "polestar", "Asked again once it is loaded (the straight answer was not kept)")
		e.wait(0.5)
	end })

---------------------------------------------------------------------------
add({ key = "gatherlive", name = "Live detection: a herb where no spot is known", group = "Gathering",
	desc = "A herb up where no spot is known yet, marked while you walk and turn: it counts once, pings once, and leaves no trail of new spots behind; old live marks are pruned.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 40, herbalism = 230 },
	script = function(e)
		local ME, L = SIMAPI.ns, SIMAPI.ns.LiveNodes
		local map = W.zone.mapID or 1424
		seedSpots(map, 6, { 3818 }, 3, 0.1, 0.2, 0.1, 0.2)
		ME.root.live, ME.root.liveUp, ME.root.liveEmpty, ME.root.liveSeen = { herbs = 0, empties = 0, proven = true }, nil, nil, nil
		ME.db.overlay.always, ME.db.overlay.enabled = true, true
		ME.Overlay:Refresh()
		P.mapX, P.mapY, P.facing = 0.6, 0.6, 0
		e.wait(0.5)
		local pings0, herbs0 = L._stats.pings or 0, L._stats.herbs
		local node = W.addUnit({ name = "Fadeleaf", kind = "node", node = "herb", herb = 3818, hostile = false, dist = 12, angle = 0 })
		node.reaction = 5
		W.setToken("softinteract", node.guid)
		W.fire("PLAYER_SOFT_INTERACT_CHANGED", nil, node.guid)
		-- Walk up to it, turning a little: it stays marked for 3 seconds.
		e.wait(0.2)
		local first = L:Chase(map)
		local k1 = first and first.key
		for i = 1, 15 do
			P.facing = (i % 3 - 1) * 0.3
			P.mapY = P.mapY - 0.4 / 2667
			e.wait(0.2)
		end
		e.expect((L._stats.pings or 0) - pings0 == 1, ("One ping for the herb (%d)"):format((L._stats.pings or 0) - pings0))
		e.expect(L._stats.herbs - herbs0 == 1, ("It counts once (%d)"):format(L._stats.herbs - herbs0))
		e.expect(count(ME.root.liveSeen and ME.root.liveSeen[map]) == 0, "No new spots tallied for a herb where none is known")
		e.expect(count(ME.root.liveUp and ME.root.liveUp[map]) == 1, "One mark for it")
		local c = L:Chase(map)
		-- By its GUID, or (the game hiding it) a fixed point: not a point ahead of you.
		e.expect(c and k1 and c.key == k1, "It keeps one key as you walk and turn (" .. tostring(c and c.key) .. ")")
		W.setToken("softinteract", nil)
		W.fire("PLAYER_SOFT_INTERACT_CHANGED", node.guid, nil)
		-- Old marks: pruned to the newest, junk tallies dropped.
		local seen = ME.root.liveSeen or {}
		ME.root.liveSeen = seen
		seen[map] = {}
		for i = 1, 2000 do seen[map][("%.4f:%.4f"):format(i / 4000, 0.5)] = { up = 1, empty = 0 } end
		for i = 1, 5 do seen[map][("%.4f:%.4f"):format(i / 10, 0.7)] = { up = 3, empty = 1, t = time() } end
		local ups = ME.root.liveUp[map]
		for i = 1, 600 do ups[("%.4f:%.4f"):format(i / 4000, 0.3)] = { t = time() - 4000, x = 0, y = 0 } end
		L:Prune()
		e.expect(count(seen[map]) == 5, ("Stray tallies dropped, real ones kept (%d left)"):format(count(seen[map])))
		e.expect(count(ups) <= 2, ("Up marks older than an hour dropped (%d left)"):format(count(ups)))
		e.wait(0.3)
	end })

---------------------------------------------------------------------------
add({ key = "gatherzones", name = "Herb route: another zone, a cave", group = "Gathering",
	desc = "Following a loop and walking into another zone: the overlay does not draw the loop on the wrong map, and stops still regrowing do not make the arrow work out a walk from the wrong place (or error in a cave). Picks away from the loop's stops do not count towards how often a stop has a herb.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 40, herbalism = 230 },
	script = function(e)
		W.providerDefs.TSM(true)
		local ME, R, L = SIMAPI.ns, SIMAPI.ns.Routes, SIMAPI.ns.LiveNodes
		local map = 1424
		W.zone.mapID = map
		seedSpots(map, 40, { 2453, 3356, 3357, 3355 }, 13, 0.3, 0.7, 0.3, 0.7)
		ME.db.overlay.enabled, ME.db.overlay.always = true, false
		ME.root.routeCalib = nil
		P.mapX, P.mapY = 0.5, 0.5
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		R:Start()
		R:Toggle()
		e.wait(0.6)
		local ov = rawget(_G, "ClassEverythingGatherOverlay")
		local function loopLines()
			local n = 0
			for _, g in ipairs({ ov.canvas:GetRegions() }) do
				local st = UI.state[g]
				if g:IsShown() and g:GetObjectType() == "Line" and st.color and st.color[1] == 1 and math.abs(st.color[2] - 0.82) < 0.01 and math.abs(st.color[3] - 0.25) < 0.01 then n = n + 1 end
			end
			return n
		end
		e.expect(ov and ov:IsShown() and loopLines() > 0, "The overlay draws the loop in its zone")
		-- Into the next zone (same spot on its map): no loop drawn there.
		W.zone.mapID = 1416
		e.wait(0.6)
		e.expect(R:Following() and loopLines() == 0, "In another zone the overlay does not draw the loop at the wrong place (" .. loopLines() .. " lines)")
		-- A stop still regrowing skipped there: no walk worked out from the wrong map.
		local f = R.FollowState()
		local n = #f.route
		local after = f.route[f.idx % n + 1]
		ME.root.liveEmpty = ME.root.liveEmpty or {}
		ME.root.liveEmpty[map] = ME.root.liveEmpty[map] or {}
		ME.root.liveEmpty[map][L.Key(after.x, after.y)] = time()
		R:Skip()
		e.wait(0.3)
		e.expect(R:Following() and R.FollowState().live == nil, "Skipping in another zone works out no walk from there")
		-- In a cave (no map at all): the same, and no error.
		local C = rawget(_G, "C_Map")
		local best = C.GetBestMapForUnit
		C.GetBestMapForUnit = function() return nil end
		local f2 = R.FollowState()
		local after2 = f2.route[f2.idx % n + 1]
		ME.root.liveEmpty[map][L.Key(after2.x, after2.y)] = time()
		local ok = pcall(R.Skip, R)
		e.wait(0.5)
		e.expect(ok and R:Following(), "Skipping a stop in a cave does not error")
		C.GetBestMapForUnit = best
		W.zone.mapID = map
		e.wait(0.3)
		-- A pick away from every stop: counted as picked, not as a stop with a herb.
		local c0 = (ME.root.routeCalib and ME.root.routeCalib[map] or { found = 0 }).found
		local far = { x = 0.05, y = 0.95 }
		P.mapX, P.mapY = far.x, far.y
		ME:Fire("HERB_LOOTED", 2453, 1)
		e.wait(0.3)
		local c1 = (ME.root.routeCalib and ME.root.routeCalib[map] or { found = 0 }).found
		e.expect(c1 == c0 and (R.FollowState().offRoute or 0) == 1, "A herb picked off the loop does not count as a stop with a herb up")
		local _, stop = R:Current()
		P.mapX, P.mapY = stop.x, stop.y
		ME:Fire("HERB_LOOTED", 2453, 1)
		e.wait(0.3)
		local c2 = (ME.root.routeCalib and ME.root.routeCalib[map] or { found = 0 }).found
		e.expect(c2 == c1 + 1, "A herb picked at a stop does")
		e.expect(select(4, R:Current()) == 2, "Both picks show as herbs picked")
		e.wait(0.5)
	end })

---------------------------------------------------------------------------
add({ key = "gatherskill", name = "Herb routes for skill-ups", group = "Gathering",
	desc = "Herbalism 120: in skill-up mode the routes window rates herbs and loops by skill points an hour (orange herbs first, grey ones give nothing) and says which herbs still give points; Where to farm ranks zones the same way.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 30, herbalism = 120 },
	script = function(e)
		W.providerDefs.TSM(true)
		local ME, R = SIMAPI.ns, SIMAPI.ns.Routes
		local map = 1424
		W.zone.mapID = map
		-- Peacebloom (grey at 120), Mageroyal (green), Briarthorn (yellow), Bruiseweed (orange).
		seedSpots(map, 48, { 2447, 785, 2450, 2453 }, 21, 0.2, 0.8, 0.2, 0.8)
		ME.db.overlay.enabled = false
		ME.db.routes.skillUp = false
		P.mapX, P.mapY = 0.5, 0.5
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		e.expect(not R.plan.z.skillUp, "Gold mode by default")
		local win = rawget(_G, "ClassEverythingRoutes")
		win.mode:Click()
		e.expect(ME.db.routes.skillUp == true, "The Skill-up mode button turns it on")
		e.until_(function() local p = R.plan return p and p.z and p.z.skillUp and not p.busy end, 40)
		local p = R.plan
		local top = p.z.herbs[1]
		e.expect(top and top.id == 2453 and top.points == 1, "The orange herb (Bruiseweed, a point a pick) comes first")
		local byId = p.z.byId
		e.expect(byId[2447] and byId[2447].points == 0 and not R:Included(p.z, byId[2447]), "Grey Peacebloom gives no points and is left out")
		e.expect(byId[2450] and byId[2450].points > 0.5 and byId[2450].points < 1, ("Yellow Briarthorn: most picks (%.2f)"):format(byId[2450] and byId[2450].points or -1))
		e.expect(byId[785] and byId[785].points > 0 and byId[785].points < 0.5, ("Green Mageroyal: now and then (%.2f)"):format(byId[785] and byId[785].points or -1))
		e.expect((win.summary:GetText() or ""):find("points/h") ~= nil, "The loop says skill points an hour")
		e.expect((win.note:GetText() or ""):find("Herbs that still give skill points here") ~= nil, "The window lists the herbs that still give points")
		local inLoop = false
		for _, s in ipairs(p.route) do if s.probs[2447] then inLoop = true end end
		e.expect(not inLoop, "The loop leaves grey herbs out")
		R:ToggleDetails()
		local det = rawget(_G, "ClassEverythingRouteDetails")
		e.expect(det and det:IsShown(), "Details show the skill-point breakdown")
		R:ToggleDetails()
		R:ToggleFarm()
		e.until_(function() return R.farm and not R.farm.busy end, 40)
		e.expect(R.farm.skillUp == true, "Where to farm ranks zones by skill points too")
		local farm = rawget(_G, "ClassEverythingFarmZones")
		e.expect(farm and (farm.status:GetText() or ""):find("skill points") ~= nil, "Where to farm says so")
		R:ToggleFarm()
		e.wait(0.5)
	end })

---------------------------------------------------------------------------
add({ key = "gatherfind", name = "Herb route: Find Herbs is off", group = "Gathering",
	desc = "Starting a herb route with Find Herbs off: it says so once and shows a button that casts Find Herbs when you click it; the add-on never changes tracking itself. Once Find Herbs is on, the button goes.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 40, herbalism = 230 },
	script = function(e)
		W.providerDefs.TSM(true)
		local ME, R = SIMAPI.ns, SIMAPI.ns.Routes
		local map = 1424
		W.zone.mapID = map
		seedSpots(map, 30, { 3818, 3821 }, 31, 0.3, 0.7, 0.3, 0.7)
		ME.db.overlay.enabled = false
		local track = { active = false, set = 0 }
		local known = IsPlayerSpell
		rawset(_G, "IsPlayerSpell", function(id) if id == 2383 then return true end return known(id) end)
		rawset(_G, "C_Minimap", {
			GetNumTrackingTypes = function() return 2 end,
			GetTrackingInfo = function(i)
				if i == 1 then return { name = "Find Minerals", texture = 136025, active = false, spellID = 2580 } end
				return { name = "Find Herbs", texture = 133939, active = track.active, spellID = 2383 }
			end,
			SetTracking = function() track.set = track.set + 1 end,
		})
		P.mapX, P.mapY = 0.5, 0.5
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		e.expect(R:FindHerbsOn() == false, "Find Herbs read as off")
		R:Start()
		R:Toggle()
		e.wait(0.4)
		e.expect(e.chatHas("Find Herbs is off"), "It says Find Herbs is off")
		local b = rawget(_G, "ClassEverythingFindHerbs")
		e.expect(b and b:IsShown(), "A button to turn it on shows")
		e.expect(b and b:GetAttribute("type") == "spell" and b:GetAttribute("spell") ~= nil, "The button casts Find Herbs when clicked (your click)")
		e.expect(track.set == 0, "Tracking is never changed by the add-on")
		track.active = true
		W.fire("MINIMAP_UPDATE_TRACKING")
		e.wait(0.4)
		e.expect(not b:IsShown(), "Once Find Herbs is on, the button goes")
		R:Stop()
		track.active = false
		R:Start()
		e.wait(0.3)
		local said = 0
		for i = 1, #UI.chat do if UI.chat[i].text:find("Find Herbs is off") then said = said + 1 end end
		e.expect(said == 1, "It is said once a session (" .. said .. ")")
		R:Stop()
		e.expect(not b:IsShown(), "Stopping the route hides the button")
		-- On a route again with it off: the button is back (for the picture).
		R:Start()
		e.wait(0.6)
		e.expect(b:IsShown(), "On the next route with it off, the button is back")
	end })

---------------------------------------------------------------------------
add({ key = "gathersaved", name = "Herb route: keep and edit your loop", group = "Gathering",
	desc = "Save the loop shown: it stays as it is after Rebuild and a settings change, and opens first. While following, leave the next stop out, and add the spot nearest you; each edit keeps the loop saved. Forget brings the best loop back.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 40, herbalism = 230 },
	script = function(e)
		W.providerDefs.TSM(true)
		local ME, R = SIMAPI.ns, SIMAPI.ns.Routes
		local map = 1424
		W.zone.mapID = map
		seedSpots(map, 50, { 3818, 3821, 3358, 3357 }, 41, 0.25, 0.75, 0.25, 0.75)
		ME.db.overlay.enabled = false
		ME.root.savedLoops = nil
		P.mapX, P.mapY = 0.5, 0.5
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		local shown = keysOf(R.plan.route)
		local win = rawget(_G, "ClassEverythingRoutes")
		win.save:Click()
		local sv = ME.root.savedLoops and ME.root.savedLoops[map]
		e.expect(sv and #sv.s == 2 * R.HerbStops(R.plan.route), "Save loop keeps the loop's stops for the zone")
		e.expect(R.plan.variants[R.plan.pick].saved and keysOf(R.plan.route) == shown, "The saved loop is shown, as it was")
		R:Plan()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		e.expect(R.plan.variants[R.plan.pick].saved and keysOf(R.plan.route) == shown, "After Rebuild the saved loop opens first, unchanged")
		ME.db.routes.cheapPercent = 60
		R:ApplySettings()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		e.expect(keysOf(R.plan.route) == shown, "A settings change does not change the saved loop")
		local best
		for _, v in ipairs(R.plan.variants) do if not v.saved then best = v break end end
		e.expect(best ~= nil, "The other loops are still on offer")
		-- Follow it and edit it on the way.
		R:Start()
		local n0 = R.HerbStops(R.FollowState().route)
		local _, next0 = R:Current()
		R:LeaveOut()
		local f = R.FollowState()
		e.expect(R:Following() and R.HerbStops(f.route) == n0 - 1, "Leave stop out: one stop fewer, still following")
		local gone = true
		for _, s in ipairs(f.route) do if s.x == next0.x and s.y == next0.y then gone = false end end
		e.expect(gone and #ME.root.savedLoops[map].s == 2 * (n0 - 1), "That stop is gone from the saved loop too")
		e.expect(e.chatHas("left out of this loop for good"), "Chat says so")
		-- Add the spot nearest you (one not in the loop).
		local inLoop = {}
		for _, s in ipairs(f.route) do inLoop[("%.4f:%.4f"):format(s.x, s.y)] = true end
		local target
		for _, s in ipairs(ME.root.nodes[map]) do
			if not inLoop[("%.4f:%.4f"):format(s.x, s.y)] then target = s break end
		end
		P.mapX, P.mapY = target.x + 0.002, target.y
		e.wait(0.3)
		R:AddNearest()
		f = R.FollowState()
		e.expect(R.HerbStops(f.route) == n0, "Add spot near me: the spot joins the loop")
		local has = false
		for _, s in ipairs(f.route) do if ("%.4f:%.4f"):format(s.x, s.y) == ("%.4f:%.4f"):format(target.x, target.y) then has = true end end
		e.expect(has, "It is the spot nearest you")
		R:Stop()
		win.forget:Click()
		e.expect(ME.root.savedLoops[map] == nil, "Forget drops the saved loop")
		e.expect(not R.plan.variants[R.plan.pick].saved, "The best loop is back")
		e.wait(0.5)
	end })

---------------------------------------------------------------------------
add({ key = "gatherregrow", name = "Herb routes learn how fast herbs grow back", group = "Gathering",
	desc = "Spots seen picked and then up again teach each zone how long herbs take to grow back; regrowing spots and the loop's numbers use that instead of the usual 5 minutes. Walked ground is kept within a total across zones.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 40, herbalism = 230 },
	script = function(e)
		local ME, R, L, O, T = SIMAPI.ns, SIMAPI.ns.Routes, SIMAPI.ns.LiveNodes, SIMAPI.ns.Overlay, SIMAPI.ns.Terrain
		local map = 1424
		W.zone.mapID = map
		local list = seedSpots(map, 6, { 3818 }, 51, 0.4, 0.6, 0.4, 0.6)
		ME.root.regrow, ME.root.picked, ME.root.liveUp, ME.root.liveEmpty = nil, nil, nil, nil
		ME.root.live = { herbs = 0, empties = 0, proven = true }
		ME.db.overlay.always, ME.db.overlay.enabled = true, true
		ME.Overlay:Refresh()
		e.expect(L:Regrow(map) == 300 and not select(2, L:Regrow(map)), "The usual 5 minutes until regrowth is learned")
		local w, h = ME.HerbMap.MapSize(map)
		-- Three spots picked 12, 13 and 14 minutes ago, each seen up now.
		for i = 1, 3 do
			local s = list[i]
			ME.root.picked = ME.root.picked or {}
			ME.root.picked[map] = ME.root.picked[map] or {}
			ME.root.picked[map][L.Key(s.x, s.y)] = time() - (660 + 60 * i)
			P.mapX, P.mapY, P.facing = s.x, s.y + 10 / h, 0
			local node = W.addUnit({ name = "Fadeleaf", kind = "node", node = "herb", herb = 3818, hostile = false, dist = 10, angle = 0 })
			W.setToken("softinteract", node.guid)
			W.fire("PLAYER_SOFT_INTERACT_CHANGED", nil, node.guid)
			e.wait(0.3)
			W.setToken("softinteract", nil)
			W.fire("PLAYER_SOFT_INTERACT_CHANGED", node.guid, nil)
			W.removeUnit(node)
			e.wait(0.2)
		end
		local secs, learned, n = L:Regrow(map)
		-- You see a spot again only when you come by, so the quickest says how fast herbs grow.
		e.expect(learned and n == 3 and math.abs(secs - 720) < 2, ("Regrowth learned for the zone: %d s from %d regrowths"):format(secs, n or 0))
		e.expect(R.RegrowSecs(map) == secs, "Herb routes use it for their numbers")
		local k = L.Key(list[5].x, list[5].y)
		ME.root.picked[map][k] = time() - 400
		e.expect(O.RegrowLeft(map, k) > 300, ("A spot picked 400 s ago still regrows (%d s left)"):format(O.RegrowLeft(map, k)))
		L:LearnRegrow(map, 20000)
		e.expect(select(3, L:Regrow(map)) == 3, "A regrowth far too long to mean anything is not learned")
		for _ = 1, 5 do L:LearnRegrow(map, 2600) end
		e.expect(L:Regrow(map) <= 1800, "Regrowth is kept to 30 minutes at most")
		e.expect(L:Regrow(1416) == 300, "Other zones keep the usual time until learned")
		-- Walked ground: a total across zones (the zones walked longest ago go first).
		ME.root.ground = {}
		local function zone(m, cells, at)
			local g = { drops = {}, stuck = {}, walked = {}, cells = cells, walkedAt = at }
			for i = 1, cells do g.walked[i] = true end
			ME.root.ground[m] = g
		end
		zone(1416, 300, 100)
		zone(1417, 300, 200)
		zone(map, 300, 300)
		local total = T.TrimWalked(map, 700)
		e.expect(total <= 700 and ME.root.ground[1416].cells == 0 and ME.root.ground[1417].cells == 300 and ME.root.ground[map].cells == 300,
			"Over the total, the zone walked longest ago gives up its walked ground")
		ME.root.ground = nil
		e.wait(0.3)
	end })

---------------------------------------------------------------------------
add({ key = "gatherlayer", name = "Herb spots are kept per layer", group = "Gathering",
	desc = "The layer is read from creature IDs (two must agree). Hopping to another layer puts this layer's picked and empty spots away, so the route goes back to them, and hopping back brings them back; a herb seen while the hop is under way teaches no regrowth. Few herbs in a row on a route suggest another layer.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 40, herbalism = 230 },
	setup = function(e)
		W.zone.mapID = 1424
		polestar(e, 0.1)
		seedSpots(1424, 30, { 3818, 3355 }, 61, 0.2, 0.8, 0.2, 0.8)
		local ME = SIMAPI.ns
		ME.root.ground = nil
		ME.db.overlay.enabled = false
		P.mapX, P.mapY = 0.5, 0.5
	end,
	script = function(e)
		local ME, R, L, O, Y = SIMAPI.ns, SIMAPI.ns.Routes, SIMAPI.ns.LiveNodes, SIMAPI.ns.Overlay, SIMAPI.ns.Layer
		local map = 1424
		local list = ME.root.nodes[map]
		local function K(i) return L.Key(list[i].x, list[i].y) end
		e.expect(Y.FromGUID("GameObject-0-4455-0-10-1617-00001234") == nil, "Herb and ore IDs say nothing about the layer")
		e.expect(Y.FromGUID("Player-4455-0001ABCD") == nil, "Nor do players'")
		e.expect(Y.FromGUID("Creature-0-4455-0-0-1000-00001234") == nil, "A creature ID without a zone part is ignored")
		local function mob(name) return W.addUnit({ name = name, hostile = true, dist = 35, angle = 1 }) end
		if W.mode.secrets == "strict" then
			-- Creature IDs hidden: the layer stays unknown and nothing is swapped.
			ME.root.picked = { [map] = { [K(1)] = time() - 100 } }
			local before = ME.root.picked
			for _, l in ipairs({ 10, 22, 10 }) do
				W.layer = l
				W.target(mob("Hillsbrad Farmer"))
				W.target(mob("Hillsbrad Peasant"))
			end
			W.target(nil)
			e.wait(0.1)
			e.expect(Y:Current() == nil and ME.root.picked == before, "Hidden creature IDs: no layer, spots stay as they are")
			Y:Report()
			e.expect(e.chatHas("not known yet"), "/mage layer says it is not known")
			W.layer = 10
			return
		end
		W.layer = 10
		W.target(mob("Hillsbrad Farmer"))
		W.target(mob("Hillsbrad Peasant"))
		W.target(nil)
		e.wait(0.1)
		e.expect(Y:Current() == "0-10" and Y:Steady(), "On layer 10, read from creature IDs (" .. tostring(Y:Current()) .. ")")
		ME.root.regrow = nil
		ME.root.picked = { [map] = { [K(1)] = time() - 200, [K(2)] = time() - 150, [K(3)] = time() - 100 } }
		ME.root.liveEmpty = { [map] = { [K(4)] = time() - 60 } }
		e.expect(O.RegrowLeft(map, K(1)) > 0 and O.RegrowLeft(map, K(4)) > 0, "Spots picked and found empty are regrowing on layer 10")
		-- One creature on a new layer: not enough yet.
		W.layer = 22
		local first = mob("Dun Garok Soldier")
		W.target(first)
		W.target(first) -- the same creature twice counts once
		e.wait(0.1)
		e.expect(Y:Current() == "0-10" and Y:Switching(), "One creature on layer 22 is not enough to switch")
		-- A herb up at a spot picked 200 s ago, seen mid-hop: no regrowth learned.
		local s = list[1]
		local w, h = ME.HerbMap.MapSize(map)
		P.mapX, P.mapY, P.facing = s.x, s.y + 10 / h, 0
		local node = W.addUnit({ name = "Fadeleaf", kind = "node", node = "herb", herb = 3818, hostile = false, dist = 10, angle = 0 })
		W.setToken("softinteract", node.guid)
		W.fire("PLAYER_SOFT_INTERACT_CHANGED", nil, node.guid)
		e.wait(0.3)
		W.setToken("softinteract", nil)
		W.fire("PLAYER_SOFT_INTERACT_CHANGED", node.guid, nil)
		W.removeUnit(node)
		e.expect(select(3, L:Regrow(map)) == 0, "A herb seen while the layer is changing teaches no regrowth")
		-- A second creature: switched.
		W.target(mob("Dun Garok Rifleman"))
		W.target(nil)
		e.wait(0.1)
		e.expect(Y:Current() == "0-22" and not Y:Switching(), "A second creature confirms layer 22")
		e.expect(e.chatHas("New layer %(22%)") and e.chatHas("4 spots you picked or found empty"), "Chat says the hop and how many spots are fresh here")
		local fresh = true
		for i = 1, 4 do if O.RegrowLeft(map, K(i)) > 0 then fresh = false end end
		e.expect(fresh, "On the new layer those spots are not regrowing: routes go back to them")
		e.expect(Y:Count() == 2, "Two layers of this continent seen (" .. Y:Count() .. ")")
		-- Picked on layer 22, then back to 10.
		ME.root.picked = ME.root.picked or {}
		ME.root.picked[map] = ME.root.picked[map] or {}
		ME.root.picked[map][K(5)] = time() - 30
		W.layer = 10
		W.target(mob("Hillsbrad Farmer"))
		W.target(mob("Hillsbrad Peasant"))
		W.target(nil)
		e.wait(0.1)
		e.expect(Y:Current() == "0-10", "Back on layer 10")
		e.expect(O.RegrowLeft(map, K(1)) > 0 and O.RegrowLeft(map, K(4)) > 0, "Layer 10's picked and empty spots come back")
		e.expect(O.RegrowLeft(map, K(5)) == 0, "The spot picked on layer 22 is kept with layer 22")
		local saved = ME.root.layers.saved
		local key22
		for k in pairs(saved) do if k:find("/0%-22$") then key22 = k end end
		e.expect(key22 and saved[key22].picked and saved[key22].picked[map][K(5)], "Layer 22's spots wait in the saved variables")
		-- Route hint: stops in a row with nothing on them.
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		R:Start()
		e.expect(R:Following(), "Following a loop")
		local f = R.FollowState()
		for _ = 1, 11 do R.noteStop(false) end
		e.expect(not e.chatHas("Picks are dropping"), "Eleven bare stops: no hint yet")
		R.noteStop(false)
		e.expect(e.chatHas("Picks are dropping: 0 of the last 12 stops") and e.chatHas("Time to layer swap") and f.hints == 1, "Twelve stops far under the usual: chat says to layer swap")
		for _ = 1, 12 do R.noteStop(false) end
		e.expect(f.hints == 1, "The hint is not repeated within 10 minutes")
		-- A hop resets the tally and counts in the run's stats.
		W.layer = 22
		W.target(mob("Dun Garok Soldier"))
		W.target(mob("Dun Garok Rifleman"))
		W.target(nil)
		e.wait(0.1)
		e.expect(#f.recent == 0 and (f.layers or 0) == 1, "A hop starts the tally again and is counted for the run")
		-- Just after a hop: no hint, however bare the stops.
		f.hintAt = nil
		for _ = 1, 12 do R.noteStop(false) end
		e.expect(f.hints == 1, "No hint in the first minutes on a new layer")
		-- A loop well under the loops before it.
		f.hintAt, f.hoppedAt = nil, nil
		f.laps = { { picks = 10, passed = 20 }, { picks = 11, passed = 20 } }
		local lap = { picks = 3, passed = 20 }
		f.laps[3] = lap
		R.NoteLap(lap)
		e.expect(e.chatHas("Last loop: 3 picks, 71%% under your usual") and f.hints == 2, "A loop 70% under your earlier loops: chat says to layer swap")
		f.hintAt = nil
		local ok = { picks = 9, passed = 20 }
		f.laps[3] = ok
		R.NoteLap(ok)
		e.expect(f.hints == 2, "A loop near your usual: no hint")
		f.laps = {}
		R:Stop()
		-- Keeping spots per layer turned off: hops change nothing.
		ME.db.routes.perLayer = false
		local before = ME.root.picked
		W.layer = 10
		W.target(mob("Hillsbrad Farmer"))
		W.target(mob("Hillsbrad Peasant"))
		W.target(nil)
		e.wait(0.1)
		e.expect(Y:Current() == "0-10" and ME.root.picked == before, "With keeping per layer off, spots stay as they are")
		ME.db.routes.perLayer = true
		Y:Report()
		e.expect(e.chatHas("Layer 10 %("), "/mage layer says the layer")
		W.layer = 10
	end })

---------------------------------------------------------------------------
add({ key = "gatherhours", name = "Best time of day to farm, from your runs", group = "Gathering",
	desc = "Each few seconds on a route are filed by the hour of the day: picks per 10 stops each hour (the same for a small loop and a big one), the best two hours, this hour against your usual. A route started at a slow or a good hour says so; Stats (Gathering) and Route stats show a bar per hour; /mage hours lists them.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 40, herbalism = 230 },
	setup = function(e)
		W.zone.mapID = 1424
		polestar(e, 0.1)
		seedSpots(1424, 30, { 3818, 3355 }, 61, 0.2, 0.8, 0.2, 0.8)
		local ME = SIMAPI.ns
		ME.root.ground, ME.root.farmHours, ME.root.runHistory = nil, nil, nil
		ME.db.overlay.enabled = false
		P.mapX, P.mapY = 0.5, 0.5
	end,
	script = function(e)
		local ME, R, FH = SIMAPI.ns, SIMAPI.ns.Routes, SIMAPI.ns.FarmHours
		local map = 1424
		local clock = { hour = 12, wday = 3 }
		FH.Now = function() return { hour = clock.hour, wday = clock.wday, min = 0 } end
		e.expect(FH:Zone(map, "herb") == nil, "Nothing kept before any run")
		FH:Report()
		e.expect(e.chatHas("Best time to farm: nothing yet"), "/mage hours says there is nothing yet")
		-- Half an hour of runs at most hours, on a loop of 20 stops: 6 picks a loop; 7-9 pm 9; 8 am 4.
		local function farm(h, wday, mins, loops, perLoop)
			clock.hour, clock.wday = h, wday
			FH.Add("herb", map, { sec = mins * 60, st = loops * 20, f = loops * perLoop, q = loops * perLoop * 2, g = loops * perLoop * 900, l = loops })
		end
		for h = 6, 23 do
			local r = (h == 19 or h == 20) and 9 or (h == 8 and 4 or 6)
			farm(h, 3, 30, 3, r)
			farm(h, 7, 10, 1, r)
		end
		farm(2, 3, 5, 0.5, 2) -- a few minutes after midnight: too little to count
		-- At 3 pm on a loop of 60 stops: three times the picks a loop, the same luck a stop.
		clock.hour, clock.wday = 15, 3
		FH.Add("herb", map, { sec = 3600, st = 240, f = 72, q = 144, g = 64800, l = 4 })
		local z = FH:Zone(map, "herb")
		e.expect(z.best and z.best.from == 19 and z.best.to == 21 and math.abs(z.best.rate - 4.5) < 0.01, ("The best two hours: 7-9 pm (%s, %.1f picks per 10 stops), not the hour with the biggest loop"):format(z.best and FH.Span(z.best.from, z.best.to) or "-", z.best and z.best.rate or 0))
		e.expect(z.worst and z.worst.from == 8, "The slowest hour: 8 am")
		e.expect(z.reliable == 18 and not FH.Reliable(z.hours[2]), ("Hours farmed 15 minutes count (%d); 5 minutes at 2 am does not"):format(z.reliable))
		e.expect(z.avg > 3 and z.avg < 3.25, ("The usual rate: %.2f picks per 10 stops"):format(z.avg))
		e.expect(FH.Span(19, 21) == "7-9 pm" and FH.Span(23, 1) == "11 pm-1 am" and FH.Span(11, 13) == "11 am-1 pm" and FH.HourName(0) == "12 am", "Hours read as on a clock")
		-- Old numbers fade.
		clock.hour, clock.wday = 4, 1
		FH.Add("herb", map, { sec = 5 * 3600, f = 50, l = 10 })
		FH.Add("herb", map, { sec = 2 * 3600, f = 20, l = 4 })
		local slot = ME.root.farmHours.herb[map][4]
		e.expect(math.abs(slot.sec - 3.5 * 3600) < 1 and math.abs(slot.f - 35) < 0.01, "Past 6 hours farmed, a slot is halved (recent runs count most)")
		ME.root.farmHours.herb[map][4] = nil
		-- A route started at a slow hour, then at a good one.
		clock.hour, clock.wday = 8, 3
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		R:Start()
		e.wait(0.2)
		e.expect(e.chatHas("8 am here has been slow on your runs") and e.chatHas("best time here is 7%-9 pm"), "Started at a slow hour: chat says so and names the best time")
		R:Stop()
		clock.hour = 19
		R:Start()
		e.wait(0.2)
		e.expect(e.chatHas("Good time to farm here: 7%-9 pm"), "Started in the best hours: chat says it is a good time")
		-- Live: what the run gains is filed under the hour now.
		local f = R.FollowState()
		local before = { sec = z.hours[19].sec, f = z.hours[19].f }
		local s19 = ME.root.farmHours.herb[map][(3 - 1) * 24 + 19]
		local sec0, f0, l0 = s19.sec, s19.f, s19.l
		f.passed, f.found, f.qty, f.earned = f.passed + 6, f.found + 3, f.qty + 5, f.earned + 4000
		e.wait(5.5)
		e.expect(s19.sec - sec0 >= 4 and s19.sec - sec0 <= 7, ("Seconds on the route are filed under 7 pm (+%.1f s)"):format(s19.sec - sec0))
		e.expect(s19.f - f0 == 3 and s19.l > l0, "Picks and loops gone round are filed too")
		-- Away from keyboard: no time counted.
		local sec1 = s19.sec
		local afk = rawget(_G, "UnitIsAFK")
		rawset(_G, "UnitIsAFK", function(u) return u == "player" end)
		e.wait(5.5)
		e.expect(s19.sec == sec1, "Time away from the keyboard is not farming")
		rawset(_G, "UnitIsAFK", afk)
		-- Route stats, More: the hours section.
		ME.db.routes.statsFull = true
		ME.RouteStats:Show()
		e.wait(0.3)
		local found = false
		for _, t in ipairs(rawget(_G, "ClassEverythingRouteStats").texts or {}) do
			if t:IsShown() and (t:GetText() or ""):find("BY HOUR OF DAY") then found = true end
		end
		e.expect(found, "Route stats show picks per 10 stops by hour of day")
		e.key("ESCAPE")
		e.wait(0.2)
		e.expect(ME.RouteStats:Shown(), "Escape leaves Route stats open (a live panel)")
		R:Stop()
		ME.RouteStats:Hide()
		-- /mage hours
		SlashCmdList.CLASSEVERYTHING("hours")
		e.expect(e.chatHas("Best: 7%-9 pm, 4.5 picks per 10 stops") and e.chatHas("By day: Tue"), "/mage hours: the hours, best first, and the days of the week")
		-- Stats, Gathering: a bar per hour.
		ME.Stats:Show("gathering")
		e.wait(0.5)
		e.expect(ME.Stats:Shown(), "The Stats window's Gathering page shows the hours chart")
		e.wait(0.5)
		local function goodLines()
			local n = 0
			for _, l in ipairs(UI.chat) do if l.text:find("Good time to farm here") then n = n + 1 end end
			return n
		end
		local n0 = goodLines()
		ME.db.routes.hourHint = false
		R:Start()
		e.wait(0.2)
		e.expect(goodLines() == n0, "With the hint off, starting says nothing about the hour")
		R:Stop()
		ME.db.routes.hourHint = true
	end })

---------------------------------------------------------------------------
add({ key = "gatherrare", name = "Black Lotus counted at its real rate; the herb tracker goes once maxed", group = "Gathering",
	desc = "A Black Lotus spot has one up far less often than a common herb's spot, so routes and Where to farm count it at that share (refined by your own runs past its spots) instead of letting a few lotus spots carry a zone. At 300 Herbalism with every herb unlocked the mini tracker goes away (an option keeps it).",
	zone = { "Winterspring", "Everlook" },
	player = { level = 60, herbalism = 300 },
	script = function(e)
		local ME, R, H = SIMAPI.ns, SIMAPI.ns.Routes, SIMAPI.ns.Herbs
		local map = 1452
		W.zone.mapID = map
		P.skills.herbalism, P.skills.herbalismCap = 300, 300
		H.ForgetSkill()
		W.fire("SKILL_LINES_CHANGED")
		W.providerDefs.TSM(true)
		local function price(v) return { dbmarket = v, dbminbuyout = v, dbhistorical = v, dbregionmarketavg = v, dbregionsaleavg = v, dbregionhistorical = v, dbregionsalerate = 0.5, dbregionsoldperday = 40 } end
		W.tsmOverride = { [13468] = price(400000), [13463] = price(15000) }
		local list = seedSpots(map, 30, { 13463 }, 17, 0.3, 0.7, 0.3, 0.7)
		for i = 1, 4 do list[#list + 1] = { x = 0.35 + i * 0.07, y = 0.5, n = 1, ids = { [13468] = 1 } } end
		ME.root.rareUp = nil
		local function plan()
			R:Plan()
			e.until_(function() local p = R.plan return p and p.z and not p.busy end, 60)
			return R.plan.z
		end
		local z = plan()
		local lotus, dream = z.byId[13468], z.byId[13463]
		e.expect(lotus and math.abs(lotus.share - 0.08) < 1e-6 and dream.share == 1, "Black Lotus spots count as up 0.08 as often as a common herb's")
		local lg, dg = lotus.gph or 0, dream.gph or 0
		R.RARE[13468] = 1
		local lgOld = plan().byId[13468].gph or 0
		R.RARE[13468] = 0.08
		e.expect(lgOld > dg and lg < dg, ("Four lotus spots no longer outearn thirty Dreamfoil spots (lotus %dg/h, was %dg/h; Dreamfoil %dg/h)"):format(lg / 10000, lgOld / 10000, dg / 10000))
		e.expect(R.RareText():find("1 pass in 36"), "Where to farm says how Black Lotus is counted: " .. R.RareText())
		-- Your own runs past lotus spots refine it.
		R.NoteRare({ probs = { [13468] = 1 } })
		e.expect(ME.root.rareUp[13468].passes == 1, "A lotus stop passed on a route is counted")
		R.NoteRarePick(13468)
		R.NoteRarePick(13463)
		e.expect(ME.root.rareUp[13468].picks == 1 and ME.root.rareUp[13463] == nil, "A lotus picked at a stop is counted; common herbs are not")
		ME.root.rareUp[13468] = { passes = 40, picks = 4 }
		local share, own = R.UpShare(13468, map)
		e.expect(own and math.abs(share - 0.1 / R:Active(map)) < 1e-6, ("After 40 passes, your own rate is used (%.2f)"):format(share))
		e.expect(R.RareText():find("from your own runs"), "...and Where to farm says so")
		ME.root.rareUp = nil
		-- The mini tracker at 300.
		H:RefreshMini()
		local mini = rawget(_G, "ClassEverythingHerbMini")
		e.expect(not mini:IsShown(), "At 300 of 300 with every herb unlocked, the mini herb tracker is gone")
		ME.db.herbs.miniMaxed = true
		H:RefreshMini()
		e.expect(mini:IsShown(), "The option keeps it")
		ME.db.herbs.miniMaxed = false
		P.skills.herbalism = 290
		H.ForgetSkill()
		H:RefreshMini()
		e.expect(mini:IsShown(), "Below 300 it shows (Black Lotus still to unlock)")
		W.tsmOverride = nil
	end })

---------------------------------------------------------------------------
add({ key = "gatherhistory", name = "Herb route run history", group = "Gathering",
	desc = "Each run's summary is kept when you stop (zone, minutes, loops, herbs, gold, and the gold an hour expected against what it brought), and the routes details window shows your last runs in the zone. The Herbalism skill is read once a second, not for every stop drawn.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 40, herbalism = 230 },
	script = function(e)
		W.providerDefs.TSM(true)
		local ME, R = SIMAPI.ns, SIMAPI.ns.Routes
		local map = 1424
		W.zone.mapID = map
		seedSpots(map, 40, { 3818, 3821, 3358 }, 61, 0.3, 0.7, 0.3, 0.7)
		ME.db.overlay.enabled = false
		ME.root.runHistory = nil
		-- Two earlier runs here, for the estimate's score.
		ME.root.runHistory = {
			{ map = map, t = time() - 7200, min = 30, loops = 2, herbs = 40, gold = 300000, est = 1000000, stops = 60 },
			{ map = map, t = time() - 3600, min = 20, loops = 1, herbs = 25, gold = 200000, est = 1000000, stops = 40 },
		}
		P.mapX, P.mapY = 0.5, 0.5
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		R:Start()
		local _, stop = R:Current()
		P.mapX, P.mapY = stop.x, stop.y
		ME:Fire("HERB_LOOTED", 3818, 2)
		e.wait(1)
		ME:Fire("HERB_LOOTED", 3821, 1)
		e.wait(1)
		R:Stop()
		local h = ME.root.runHistory
		local last = h[#h]
		e.expect(#h == 3 and last.map == map and last.herbs == 2 and last.gold > 0, "The run is kept when you stop")
		e.expect((last.est or 0) > 0, "With the gold an hour the loop was expected to bring")
		R:ToggleDetails()
		local det = rawget(_G, "ClassEverythingRouteDetails")
		local found, score = false, false
		for _, l in ipairs(det.lines) do
			local t = l.cols[1]:IsShown() and (l.cols[1]:GetText() or "") or ""
			if t:find("YOUR LAST RUNS HERE") then found = true end
			if t:find("of the estimate on average") then score = true end
		end
		e.expect(found, "The details window shows your last runs here")
		e.expect(score, "And how they did against the estimate")
		R:ToggleDetails()
		local s, n = R:EstimateScore(map)
		e.expect(n == 2 and math.abs(s - 0.6) < 0.01, ("Runs here brought %d%% of the estimate"):format((s or 0) * 100))
		for i = 1, 60 do h[#h + 1] = { map = 1416, t = time(), min = 5, loops = 1, herbs = 1, gold = 1, est = 1 } end
		R:Start()
		ME:Fire("HERB_LOOTED", 3818, 1)
		R:Stop()
		e.expect(#ME.root.runHistory <= 50, "At most 50 runs are kept")
		-- The skill is read once a second, however often it is asked.
		e.wait(1.1)
		local reads = 0
		local orig = GetProfessions
		rawset(_G, "GetProfessions", function(...) reads = reads + 1 return orig(...) end)
		for _ = 1, 200 do ME.Herbs.NodeInfo(3818) end
		e.expect(reads <= 1, ("The skill is read at most once for 200 asks in a second (%d)"):format(reads))
		rawset(_G, "GetProfessions", orig)
		e.wait(0.5)
	end })

---------------------------------------------------------------------------
add({ key = "gathersize", name = "Herb route: make any loop bigger or smaller", group = "Gathering",
	desc = "Bigger grows the loop shown by about a third with the spots that bring the most for the walking they add, keeping every stop it had; Smaller drops the stops worth the least for their walking. Both save the loop, work while following, never add back a stop you left out, and stop at sensible limits.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 40, herbalism = 230 },
	script = function(e)
		W.providerDefs.TSM(true)
		local ME, R = SIMAPI.ns, SIMAPI.ns.Routes
		local map = 1424
		W.zone.mapID = map
		seedSpots(map, 90, { 3818, 3821, 3358, 3357 }, 77, 0.15, 0.85, 0.2, 0.8)
		ME.db.overlay.enabled = false
		ME.db.routes.loopMinutes = 4
		ME.root.savedLoops, ME.root.routeOut = nil, nil
		P.mapX, P.mapY = 0.5, 0.5
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		local win = rawget(_G, "ClassEverythingRoutes")
		local function stops() local f = R.FollowState() return (f and f.route) or R.plan.route end
		local function set(route) local t = {} for _, s in ipairs(route) do if not s.via then t[("%.4f:%.4f"):format(s.x, s.y)] = true end end return t end
		local function yards(route)
			local h = {}
			for _, s in ipairs(route) do if not s.via then h[#h + 1] = s end end
			local L = 0
			for i = 1, #h do local a, b = h[i], h[i % #h + 1] L = L + math.sqrt((a.px - b.px) ^ 2 + (a.py - b.py) ^ 2) end
			return L
		end
		local n0, L0, k0 = R.HerbStops(stops()), yards(stops()), set(stops())
		e.expect(n0 >= 4 and n0 < 60, ("A short loop to start from (%d stops)"):format(n0))
		e.expect(win.bigger:IsShown() and win.bigger:IsEnabled() and win.smaller:IsEnabled(), "Bigger and Smaller are in the window")
		-- Bigger.
		win.bigger:Click()
		local n1, L1, k1 = R.HerbStops(stops()), yards(stops()), set(stops())
		e.expect(n1 >= n0 + 2, ("Bigger adds stops (%d -> %d)"):format(n0, n1))
		e.expect(L1 >= L0 * 1.25, ("...about a third more walking (%.0f -> %.0f yd)"):format(L0, L1))
		local kept = true
		for k in pairs(k0) do if not k1[k] then kept = false end end
		e.expect(kept, "Every stop the loop had is still in it")
		e.expect(R.plan.variants[R.plan.pick].saved and ME.root.savedLoops[map] and #ME.root.savedLoops[map].s == 2 * n1, "The bigger loop is saved for the zone and shown")
		e.expect(e.chatHas("Loop made bigger"), "Chat says what changed")
		-- A stop you leave out is never added back by Bigger.
		local out
		for _, s in ipairs(stops()) do if not s.via and not k0[("%.4f:%.4f"):format(s.x, s.y)] then out = s break end end
		local outKey = ("%.4f:%.4f"):format(out.x, out.y)
		R:RemoveStop(out)
		win.bigger:Click()
		local k2 = set(stops())
		e.expect(R.HerbStops(stops()) > n1 - 1 and not k2[outKey], "Bigger again grows it without the stop you left out")
		-- Smaller.
		local n2, L2 = R.HerbStops(stops()), yards(stops())
		win.smaller:Click()
		local n3, L3 = R.HerbStops(stops()), yards(stops())
		e.expect(n3 < n2 and L3 <= L2 * 0.8, ("Smaller drops stops and walking (%d -> %d stops, %.0f -> %.0f yd)"):format(n2, n3, L2, L3))
		-- While following.
		R:Start()
		e.wait(0.3)
		local nf = R.HerbStops(stops())
		R:Resize(true)
		e.expect(R:Following() and R.HerbStops(R.FollowState().route) > nf, "Bigger works while following, and you keep following")
		R:Stop()
		-- Down to the smallest loop, then no further.
		for _ = 1, 30 do R:Resize(false) end
		e.expect(R.HerbStops(stops()) == 4, ("Smaller stops at 4 stops (%d)"):format(R.HerbStops(stops())))
		e.expect(e.chatHas("as small as a loop gets"), "...and says so")
		-- Forget: the automatic loop and the left-out stops are forgotten.
		win.forget:Click()
		e.expect(ME.root.savedLoops[map] == nil and (ME.root.routeOut == nil or ME.root.routeOut[map] == nil), "Forget drops the loop and the left-out stops")
		-- End on a bigger loop, for the screenshot.
		e.until_(function() local p = R.plan return p and p.route and #p.route > 0 and not p.busy end, 40)
		win.bigger:Click()
		e.wait(0.5)
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
	end })

---------------------------------------------------------------------------
add({ key = "gatheroversize", name = "Gathering overlay: - and + make the loop smaller or bigger", group = "Gathering",
	desc = "While following a herb route, the gathering overlay has - and + in its top corners: they shrink or grow the loop just like Smaller and Bigger in the routes window, and you keep following. They show only while following, and an option hides them.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 40, herbalism = 230 },
	script = function(e)
		W.providerDefs.TSM(true)
		local ME, R = SIMAPI.ns, SIMAPI.ns.Routes
		local map = 1424
		W.zone.mapID = map
		seedSpots(map, 90, { 3818, 3821, 3358, 3357 }, 77, 0.3, 0.7, 0.3, 0.7)
		ME.db.overlay.enabled, ME.db.overlay.always = true, true
		ME.db.routes.loopMinutes = 4
		ME.root.savedLoops, ME.root.routeOut = nil, nil
		P.mapX, P.mapY = 0.5, 0.5
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		R:Toggle()
		ME.Overlay:Refresh()
		e.wait(0.4)
		local ov = rawget(_G, "ClassEverythingGatherOverlay")
		e.expect(ov and ov:IsShown() and not ov.bigger:IsShown(), "As a radar (not following) the overlay has no - / +")
		R:Start()
		e.wait(0.4)
		e.expect(ov.bigger:IsShown() and ov.smaller:IsShown(), "While following, - and + are in its corners")
		local n0 = R.HerbStops(R.FollowState().route)
		UI.Click(ov.bigger, "LeftButton", false)
		local n1 = R.HerbStops(R.FollowState().route)
		e.expect(R:Following() and n1 >= n0 + 2, ("+ grows the loop and you keep following (%d -> %d stops)"):format(n0, n1))
		e.expect(ME.root.savedLoops[map] ~= nil, "The new loop is saved for the zone")
		UI.Click(ov.smaller, "LeftButton", false)
		local n2 = R.HerbStops(R.FollowState().route)
		e.expect(R:Following() and n2 < n1, ("- shrinks it (%d -> %d stops)"):format(n1, n2))
		ME.db.overlay.sizeButtons = false
		e.wait(0.3)
		e.expect(not ov.bigger:IsShown(), "The option hides them")
		ME.db.overlay.sizeButtons = true
		UI.Click(ov.bigger, "LeftButton", false)
		e.wait(0.6)
		e.expect(ov.bigger:IsShown() and R:Following(), "Back on: shown again (the screenshot shows the bigger loop)")
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
	end })

---------------------------------------------------------------------------
add({ key = "gatherstats", name = "Route stats: loops, pick list and stats for nerds", group = "Gathering",
	desc = "Started mid-loop, a loop is done once you have gone on from every stop. Each loop keeps its time, picks, herbs and gold; the route stats panel opens with the route and shows the loop you are on, loop times and a live pick list, and More shows every number, a table of the loops and all runs here. Save on the overlay keeps the loop and reads Saved; each run's loops go into the run history.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 40, herbalism = 230 },
	script = function(e)
		W.providerDefs.TSM(true)
		local ME, R = SIMAPI.ns, SIMAPI.ns.Routes
		local map = 1424
		W.zone.mapID = map
		seedSpots(map, 40, { 3818, 3821, 3358 }, 19, 0.42, 0.58, 0.42, 0.58)
		ME.db.overlay.enabled, ME.db.overlay.always = true, false
		ME.db.routes.loopMinutes, ME.db.routes.skipRegrowing, ME.db.routes.statsFull = 3, false, false
		ME.root.savedLoops, ME.root.routeOut, ME.root.runHistory = nil, nil, nil
		P.mapX, P.mapY = 0.5, 0.5
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		R:Toggle()
		R:Start()
		e.wait(0.3)
		local f = R.FollowState()
		local n = #f.route
		local panel = rawget(_G, "ClassEverythingRouteStats")
		e.expect(panel and panel:IsShown(), "The route stats panel opens when the route starts")
		-- Walk the loop: to each stop in small steps; pick a herb at every other stop.
		local function walkTo(s)
			local x0, y0 = P.mapX, P.mapY
			local steps = math.max(1, math.ceil(math.sqrt(((s.x - x0) * f.w) ^ 2 + ((s.y - y0) * f.h) ^ 2) / 40))
			for k = 1, steps do
				P.mapX, P.mapY = x0 + (s.x - x0) * k / steps, y0 + (s.y - y0) * k / steps
				e.wait(0.26)
			end
		end
		local picks, startIdx = 0, f.idx
		-- Until the next loop is done (stops close together pass together).
		local function lap(withPicks)
			local want = #R.FollowState().laps + 1
			for k = 1, 3 * n do
				if #R.FollowState().laps >= want then break end
				local _, s = R:Current()
				if withPicks and k % 2 == 0 and not s.via then
					P.mapX, P.mapY = s.x, s.y
					e.wait(0.05)
					ME:Fire("HERB_LOOTED", 3821, 2)
					picks = picks + 1
					e.wait(0.3)
				else
					walkTo(s)
				end
			end
		end
		lap(true)
		f = R.FollowState()
		e.expect(#f.laps == 1 and f.loops == 1, ("One loop done after going on from all %d stops, from stop %d (%d)"):format(n, startIdx, #f.laps))
		local l1 = f.laps[1]
		e.expect(l1 and l1.picks == picks and l1.qty == 2 * picks and l1.gold > 0, ("The loop kept its picks, herbs and gold (%d picks)"):format(l1 and l1.picks or -1))
		e.expect(l1 and l1.dur > 0 and l1.passed >= 1, ("...its time (%.0f s) and stops passed (%d)"):format(l1 and l1.dur or 0, l1 and l1.passed or 0))
		e.expect((f.walked or 0) > 100, ("Yards walked are counted (%d)"):format(f.walked or 0))
		local p1 = picks
		lap(false)
		e.expect(e.chatHas("Loop 1 done in %d+:%d%d: " .. 2 * p1 .. " herbs from " .. p1 .. " picks"), "Chat says the loop is done, with its time and every pick of it")
		f = R.FollowState()
		e.expect(#f.laps == 2 and f.laps[2].picks == 0 and f.lap.picks == 0, "A second loop with no picks is its own loop")
		e.expect(f.herbs[3821] == 2 * p1, "The run keeps the herbs by kind")
		-- The panel: live, the loop you are on, the pick list.
		local RS = ME.RouteStats
		RS:Refresh()
		local function textsOf()
			local all = {}
			for _, r in ipairs({ panel.body:GetRegions() }) do
				if r:IsShown() and r.GetText and r:GetText() then all[#all + 1] = tostring(r:GetText()) end
			end
			return table.concat(all, " | ")
		end
		local t = textsOf()
		e.expect(t:find("LOOP 3", 1, true) and t:find("PICK LIST", 1, true), "The panel shows the loop you are on and the pick list")
		e.expect(t:find("Goldthorn", 1, true) ~= nil, "The pick list names the herb picked")
		e.expect(not t:find("THIS RUN", 1, true), "Compact by default")
		UI.Click(panel.more, "LeftButton", false)
		t = textsOf()
		e.expect(t:find("THIS RUN", 1, true) and t:find("LOOPS", 1, true) and t:find("Herb up", 1, true) and t:find("Walked", 1, true), "More shows every number and the loops table")
		-- Overlay: Save turns into Saved; Stats closes and opens the panel.
		local ov = rawget(_G, "ClassEverythingGatherOverlay")
		e.expect(ov.save:IsShown() and ov.stats:IsShown(), "The overlay has Save and Stats while following")
		e.expect(not (ov.save.text:GetText() or ""):find("Saved"), "Save reads Save before the loop is saved")
		UI.Click(ov.save, "LeftButton", false)
		e.wait(0.3)
		e.expect(ME.root.savedLoops[map] ~= nil and R:Following(), "Save on the overlay keeps the loop for the zone, and you keep following")
		e.expect((ov.save.text:GetText() or ""):find("Saved") ~= nil, "...and the button reads Saved")
		UI.Click(ov.stats, "LeftButton", false)
		e.expect(not panel:IsShown(), "Stats closes the panel")
		UI.Click(ov.stats, "LeftButton", false)
		e.expect(panel:IsShown(), "...and opens it again")
		-- Stop: the run's loops go into the history; the panel shows the last run.
		R:Stop()
		local h = ME.root.runHistory
		local last = h and h[#h]
		e.expect(last and last.loops == 2 and last.laps and #last.laps == 2 and last.qty == 2 * p1, "The run history keeps the loops with each one's numbers")
		local tot = R:Totals(map)
		e.expect(tot.runs == 1 and tot.loops == 2 and tot.bestLap ~= nil, "All runs here: runs, loops and best loop")
		RS:Refresh()
		t = textsOf()
		e.expect(t:find("2 LOOPS DONE", 1, true) and t:find("ALL RUNS HERE", 1, true), "After stopping the panel shows that run and all runs here")
		-- End live, for the screenshot: a fresh run with a pick.
		R:Start()
		e.wait(0.3)
		local _, s = R:Current()
		P.mapX, P.mapY = s.x, s.y
		ME:Fire("HERB_LOOTED", 3358, 3)
		e.wait(0.5)
		ME.db.routes.statsFull = true
		RS:Refresh()
		e.wait(0.6)
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
	end })

---------------------------------------------------------------------------
add({ key = "herbicons", name = "Every herb shows its own icon", group = "Gathering",
	desc = "Each herb's icon is the game's, or when the game has not loaded the item, that item's icon from this client's data; never another herb's (a Firebloom loop in the Badlands shows Firebloom, not Peacebloom). GatherMate2's herb numbers map to the right herb even when only its data add-on is loaded.",
	zone = { "Badlands", "" },
	player = { level = 45, herbalism = 260 },
	script = function(e)
		W.providerDefs.TSM(true)
		local ME, R, H = SIMAPI.ns, SIMAPI.ns.Routes, SIMAPI.ns.Herbs
		local map = 1418
		W.zone.mapID = map
		local C = rawget(_G, "C_Item")
		local realIcon = C.GetItemIconByID
		local ids = { 2447, 765, 2449, 785, 2450, 3820, 2453, 3355, 3369, 3356, 3357, 3818, 3821, 3358, 3819, 4625, 8831, 8836, 8838, 8839, 8845, 8846, 13464, 13463, 13465, 13466, 13467, 13468 }
		-- 1. With the game's icons: each herb's own.
		local bad = {}
		for _, id in ipairs(ids) do
			local _, _, icon = H.NodeInfo(id)
			if icon ~= realIcon(id) then bad[#bad + 1] = tostring(id) end
		end
		e.expect(#bad == 0, "Every herb shows the game's icon for it: " .. table.concat(bad, ", "))
		-- 2. The game has no icon yet (an item it has not loaded): the herb's own all the same.
		local function check(label)
			local wrong, seen = {}, {}
			for _, id in ipairs(ids) do
				local _, _, icon = H.NodeInfo(id)
				if icon ~= realIcon(id) then wrong[#wrong + 1] = tostring(id) .. "=" .. tostring(icon) end
				if seen[icon] then wrong[#wrong + 1] = ("%d shares %d's icon"):format(id, seen[icon]) end
				seen[icon] = id
			end
			e.expect(#wrong == 0, label .. table.concat(wrong, ", "))
		end
		C.GetItemIconByID = function() return nil end
		check("No icon from the game: each herb still shows its own, no two alike ")
		C.GetItemIconByID = function() return 134400 end
		check("The game's question mark (not loaded): each herb still shows its own ")
		local _, _, fb = H.NodeInfo(4625)
		e.expect(fb == 134200 and fb ~= 133939, "Firebloom is Firebloom's icon, not Peacebloom's (" .. tostring(fb) .. ")")
		e.expect(H.ItemIcon(999999) == H.GENERIC_ICON, "An unknown item gets the Herbalism icon, not a herb's")
		-- 3. A Firebloom loop in the Badlands with the game giving no icons.
		C.GetItemIconByID = function() return nil end
		local list = {}
		for i = 1, 24 do list[i] = { x = 0.3 + (i % 6) * 0.06, y = 0.3 + math.floor(i / 6) * 0.07, n = 2, ids = { [4625] = 2 } } end
		ME.root.nodes = ME.root.nodes or {}
		ME.root.nodes[map] = list
		rawset(_G, "GatherMate2HerbDB", nil)
		ME.db.overlay.enabled = true
		P.mapX, P.mapY = 0.45, 0.45
		R:Plan(map)
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		local stops, wrongStops = 0, 0
		for _, s in ipairs(R.plan.route or {}) do
			if not s.via then
				stops = stops + 1
				if R.StopIcon(s) ~= 134200 then wrongStops = wrongStops + 1 end
			end
		end
		e.expect(stops > 0 and wrongStops == 0, ("Every stop of the Firebloom loop shows Firebloom (%d of %d wrong)"):format(wrongStops, stops))
		R:Start()
		local _, first = R:Current()
		P.mapX, P.mapY = first.x + 0.01, first.y
		e.wait(0.8)
		local ov = rawget(_G, "ClassEverythingGatherOverlay")
		e.expect(ov and ov:IsShown(), "The overlay shows on the Firebloom loop")
		local peace, fire = 0, 0
		for _, g in ipairs({ ov.canvas:GetRegions() }) do
			if g:IsShown() and g:GetObjectType() == "Texture" then
				local t = tostring(g:GetTexture()):gsub("^fileID:", "")
				if t == "133939" then peace = peace + 1 elseif t == "134200" then fire = fire + 1 end
			end
		end
		e.expect(fire >= 1 and peace == 0, ("The overlay draws Firebloom icons and no Peacebloom (%d / %d)"):format(fire, peace))
		R:Stop()
		-- 3b. A saved loop whose spots are now known a few yards off (a
		-- GatherMate2 spot replaced by the one you picked beside it).
		local flat = {}
		for _, s2 in ipairs(R.plan.route) do
			if not s2.via then flat[#flat + 1] = s2.x + 0.003 flat[#flat + 1] = s2.y end
		end
		ME.root.savedLoops = { [map] = { s = flat, t = time() } }
		R:Plan(map)
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 40)
		local v = R.plan.variants[R.plan.pick]
		local off, total = 0, 0
		for _, s2 in ipairs(v.route) do
			if not s2.via then total = total + 1 if R.StopIcon(s2) ~= 134200 or next(s2.probs) == nil then off = off + 1 end end
		end
		e.expect(v.saved and total > 0 and off == 0, ("A saved loop whose spots moved a few yards still knows each stop is Firebloom (%d of %d lost)"):format(off, total))
		e.expect((v.gph or 0) > 0, "...and still counts what they are worth")
		ME.root.savedLoops = nil
		-- 4. Only GatherMate2's data add-on: its herb numbers are the right herbs.
		ME.root.nodes[map] = {}
		rawset(_G, "GatherMate2", nil)
		rawset(_G, "GatherMateData2HerbDB", { [map] = { [4500005000] = 417, [5200045000] = 401, [6000060000] = 431 } })
		local got = {}
		for _, n in ipairs(ME.HerbMap:NodesOn(map)) do got[#got + 1] = n.id end
		table.sort(got)
		e.expect(table.concat(got, ",") == "2447,4625,13468", "GatherMate2's numbers 401, 417, 431 are Peacebloom, Firebloom, Black Lotus: " .. table.concat(got, ","))
		rawset(_G, "GatherMateData2HerbDB", nil)
		C.GetItemIconByID = realIcon
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
	end })

add({ key = "gatherpicklog", name = "Pick log: every pick kept, spots by time of day, real leg times, CSV export", group = "Gathering",
	desc = "Every herb looted is logged with the time, the spot to four decimals, the herb, how many, the layer and whether on a route (newest 20,000 kept). Route stops passed are tallied per three-hour band, and routes weigh a spot by how it does at this time of day; legs walked twice are costed by their real time. /mage export picks|spots|legs copies it out as CSV.",
	zone = { "Hillsbrad Foothills", "Darrow Hill" },
	player = { level = 40, herbalism = 230 },
	setup = function(e)
		W.zone.mapID = 1424
		polestar(e, 0.1)
		seedSpots(1424, 30, { 3818, 3355 }, 61, 0.2, 0.8, 0.2, 0.8)
		local ME = SIMAPI.ns
		ME.root.ground, ME.root.pickLog = nil, nil
		ME.db.overlay.enabled = false
		P.mapX, P.mapY = 0.5, 0.5
	end,
	script = function(e)
		local ME, R, PL = SIMAPI.ns, SIMAPI.ns.Routes, SIMAPI.ns.PickLog
		local map = 1424
		-- A pick off any route: logged with where and when.
		P.mapX, P.mapY = 0.4321, 0.6543
		ME:Fire("HERB_LOOTED", 3818, 2)
		e.expect(PL:Count() == 1, "A pick is logged")
		local p = PL.Parse(ME.root.pickLog.list[1])
		e.expect(p.map == map and math.abs(p.x - 0.4321) < 0.0001 and math.abs(p.y - 0.6543) < 0.0001 and p.id == 3818 and p.qty == 2 and not p.route,
			("...with the zone, the spot to four decimals, the herb and how many (%s)"):format(ME.root.pickLog.list[1]))
		-- Spots by time of day: one spot bare every evening, full every morning.
		local spot = ME.root.nodes[map][1]
		local clock = 1800000000 - (1800000000 % 86400) -- midnight UTC; the sim's clock zone is UTC
		local function at(h) return clock + h * 3600 end
		PL.Now = function() return at(20) end
		for _ = 1, 6 do PL:NotePass(map, spot.x, spot.y, false, at(20)) PL:NotePass(map, spot.x, spot.y, true, at(8)) end
		local eve, morn = PL:HourFactor(map, spot.x, spot.y, 0.4, at(20)), PL:HourFactor(map, spot.x, spot.y, 0.4, at(8))
		e.expect(eve < 0.6 and morn > 1.4, ("A spot bare in the evening counts for less then (x%.2f), more in the morning (x%.2f)"):format(eve, morn))
		e.expect(PL:HourFactor(map, spot.x, spot.y, 0.4, at(14)) == 1, "A band with no passes yet changes nothing")
		e.expect(PL:HourFactor(map, 0.9, 0.9, 0.4, at(20)) == 1, "A spot never passed changes nothing")
		-- Routes built in the evening expect less from spots bare in the evening.
		for _, s in ipairs(ME.root.nodes[map]) do
			for _ = 1, 6 do PL:NotePass(map, s.x, s.y, false, at(20)) PL:NotePass(map, s.x, s.y, true, at(8)) end
		end
		local z = R:Analyze(map)
		local set = { [3818] = true, [3355] = true }
		PL.Now = function() return at(8) end
		local _, _, _, cMorning = R:Build(z, set)
		PL.Now = function() return at(20) end
		local _, _, _, cEvening = R:Build(z, set)
		e.expect(cEvening < cMorning * 0.7, ("A loop built in the evening expects less where evenings are bare (%d against %d copper a loop)"):format(cEvening, cMorning))
		ME.db.picklog.hours = false
		local _, _, _, cOff = R:Build(z, set)
		e.expect(cOff > cEvening, "Turned off in Options, the time of day is not used")
		ME.db.picklog.hours = true
		ME.root.pickLog.spots = {}
		-- On a route: stops passed are noted, legs are timed.
		PL.Now = function() return time() end
		ME.db.routes.mountSpeed = 30 -- mounted: legs take seconds
		R:Toggle()
		e.until_(function() local pl = R.plan return pl and pl.z and not pl.busy end, 40)
		R:Start()
		e.wait(0.3)
		local f = R.FollowState()
		e.expect(f ~= nil, "Following a route")
		local speed = R:Speed()
		local function pickAt(i)
			local st = f.route[f.idx]
			P.mapX, P.mapY = st.x, st.y
			e.wait(0.6)
			ME:Fire("HERB_LOOTED", 3818, 1)
			e.wait(0.2)
			return st
		end
		pickAt()
		-- The last stop passed (a stop close by can go with the one picked).
		local a, b = f.route[(f.idx - 2) % #f.route + 1], f.route[f.idx]
		local yards = math.sqrt(((b.x - a.x) * f.w) ^ 2 + ((b.y - a.y) * f.h) ^ 2)
		e.wait(yards / speed + 3)
		pickAt()
		local leg = PL:Leg(a, b)
		e.expect(leg and leg.n == 1 and leg.s > 0, ("The walk from one stop to the next is timed (%.1f s for %d yd)"):format(leg and leg.s or 0, yards))
		local n0 = 0
		for _ in pairs(ME.root.pickLog.spots[map] or {}) do n0 = n0 + 1 end
		e.expect(n0 >= 2, "The stops passed are tallied for this time of day (" .. n0 .. ")")
		local last = PL.Parse(ME.root.pickLog.list[#ME.root.pickLog.list])
		e.expect(last.route, "Picks on a route are marked as such")
		e.expect(PL.LegYards(a, b, yards, speed) == nil, "One timing is not enough to change the route")
		PL:NoteLeg(map, a, b, yards / speed * 2, yards)
		local cost = PL.LegYards(a, b, yards, speed)
		e.expect(cost and cost > yards * 1.2, ("Timed twice and slower than the distance says, the leg costs more (%d yd for %d yd walked)"):format(cost or 0, yards))
		e.expect(PL.LegYards(b, a, yards, speed) == cost, "Either way round")
		-- A walk with a long stop in it is not a leg time.
		local c = f.route[f.idx]
		PL:StopPassed({ map = map, w = f.w, h = f.h, plLast = { x = b.x, y = b.y, t = GetTime() - 400 } }, c, false)
		e.expect(PL:Leg(b, c) == nil, "A walk with a long stop on it is not taken as the leg's time")
		R:Stop()
		-- Route stats shows what the log has learned.
		R:Start()
		e.wait(0.5)
		ME.db.routes.statsFull = true
		if not ME.RouteStats:Shown() then ME.RouteStats:Toggle() end
		ME.RouteStats:Refresh()
		e.wait(0.4)
		local rs = rawget(_G, "ClassEverythingRouteStats")
		local txt = ""
		for _, t in ipairs(rs and rs.texts or {}) do if t:IsShown() then txt = txt .. (t:GetText() or "") .. "\n" end end
		e.expect(txt:find("FROM YOUR PICK LOG") and txt:find("Legs timed"), "Route stats has a section on what the pick log has taught")
		R:Stop()
		-- Export.
		local week = PL:Export("picks", 7)
		e.expect(week:find("Fadeleaf") and select(2, week:gsub("\n", "")) <= 10, "The last 7 days only by default")
		-- The cap.
		for i = 1, 20600 do PL:Add(2447, 1, map, 0.5, 0.5, false, nil, 1000000000 + i) end
		e.expect(PL:Count() <= 20000 + 500 and PL:Count() >= 20000, "The log keeps the newest 20,000 picks: " .. PL:Count())
		local text, note = PL:Export("picks", "all")
		local header = text:match("^[^\n]+")
		e.expect(header == "time,date,zone,map_id,x,y,item_id,item,qty,layer,on_route", "Picks export as CSV with a header")
		e.expect(note:find("cut to the newest"), "A very long export is cut to what the copy box takes, and says so")
		local spots = PL:Export("spots")
		e.expect(spots:find("^zone,map_id,x,y,band,passes,had_herb,share"), "Spots export: passes and herbs per spot and time of day")
		local legs = PL:Export("legs")
		e.expect(legs:find("^zone,map_id,from_x,from_y,to_x,to_y,yards,times_walked,avg_seconds"), "Legs export: real walking times")
		SlashCmdList.CLASSEVERYTHING("export spots")
		e.wait(0.2)
		local cp = rawget(_G, "ClassEverythingCopy")
		e.expect(cp and cp:IsShown() and cp.edit:GetText():find("^zone,map_id"), "/mage export spots opens it in the copy box")
		cp:Hide()
		SlashCmdList.CLASSEVERYTHING("picklog")
		e.expect(e.chatHas("Pick log: %d+ picks kept"), "/mage picklog sums it up")
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
	end })

---------------------------------------------------------------------------
-- Long empty rides between hotspots (routes.emptyRide)
---------------------------------------------------------------------------
local function hotspots(map, groups, seed)
	local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648 return seed / 2147483648 end
	local herbs, list = { 3358, 3821, 3818, 3357 }, {}
	for _, g in ipairs(groups) do
		for _ = 1, g[3] do
			local a, q = rnd() * 6.283, math.sqrt(rnd()) * g[4]
			list[#list + 1] = { x = g[1] + math.cos(a) * q, y = g[2] + math.sin(a) * q * 1.5, n = 2, ids = { [herbs[#list % #herbs + 1]] = 2 } }
		end
	end
	local ME = SIMAPI.ns
	ME.root.nodes = ME.root.nodes or {}
	ME.root.nodes[map] = list
	rawset(_G, "GatherMate2HerbDB", nil)
	return list
end
add({ key = "gathergaps", name = "Herb route: no long empty rides between hotspots", group = "Gathering",
	desc = "Hotspots with long empty stretches between them. The loop must stay among its spots instead of riding from hotspot to hotspot, for no less gold; with the setting at 0 it rides over as before. A hotspot that clearly pays is still visited, the limit grows where spots are sparse, a saved loop stays as it was made, and the window names the longest ride.",
	zone = { "Badlands", "" },
	player = { level = 51, herbalism = 250 },
	script = function(e)
		W.providerDefs.TSM(true)
		W.zone.mapID = 1418
		local ME, R = SIMAPI.ns, SIMAPI.ns.Routes
		R.Speed = function() return 11.2, "mounted" end
		local function plan(ride)
			ME.db.routes.emptyRide = ride
			R:Plan(1418)
			e.until_(function() local p = R.plan return p and p.z and not p.busy end, 30)
			return R.plan.variants[1]
		end
		local function groupsOn(v, groups)
			local n = 0
			for _, g in ipairs(groups) do
				for _, s in ipairs(v.route) do
					if not s.via and math.abs(s.x - g[1]) <= g[4] + 0.001 and math.abs(s.y - g[2]) <= g[4] * 1.5 + 0.001 then n = n + 1 break end
				end
			end
			return n
		end
		-- Three big hotspots, far apart.
		local G3 = { { 0.2, 0.3, 50, 0.1 }, { 0.75, 0.25, 48, 0.1 }, { 0.5, 0.82, 40, 0.09 } }
		hotspots(1418, G3, 77)
		ME.db.routes.loopMinutes = 15
		local off = plan(0)
		local offRide, offG, offN = R.GAP.longest(off.route), off.gph, groupsOn(off, G3)
		local on = plan(350)
		local ride = R.GAP.longest(on.route)
		e.expect(offN >= 2 and offRide > 500, ("Setting at 0: the loop rides between hotspots (%d of them, longest ride %d yd)"):format(offN, offRide))
		e.expect(groupsOn(on, G3) == 1 and ride <= 350, ("On: it stays in one (longest ride %d yd)"):format(ride))
		e.expect(on.gph >= offG * 0.85, ("For about the gold: %.1fg -> %.1fg an hour"):format(offG / 10000, on.gph / 10000))
		e.expect(#R.plan.variants >= 2, ("The other hotspots are loops of their own (%d on offer)"):format(#R.plan.variants))
		for _, v in ipairs(R.plan.variants) do
			e.expect(v.wide or R.GAP.longest(v.route) <= 350, ("%s: longest ride %d yd"):format(v.name, R.GAP.longest(v.route)))
			e.expect(not v.wide or (v.name == "Long rides" and v.gph > on.gph), "A loop with long rides is offered only as such, and only for more gold")
		end
		local seen, twice = {}, false
		for _, s in ipairs(on.route) do local k = s.x .. ":" .. s.y if seen[k] then twice = true end seen[k] = true end
		e.expect(not twice, "No spot is on the loop twice")
		-- The window says it.
		R:Toggle()
		e.until_(function() local p = R.plan return p and p.z and not p.busy end, 30)
		e.wait(0.2)
		e.expect((rawget(_G, "ClassEverythingRoutes").note:GetText() or ""):find("Longest ride without a spot: %d+ yd") ~= nil, "The window names the longest ride")
		R:ToggleDetails()
		e.wait(0.2)
		e.expect(rawget(_G, "ClassEverythingRouteDetails"):IsShown(), "The details open with it")
		R:ToggleDetails()
		-- Small hotspots are picked clean before they grow back: riding on pays.
		local S3 = { { 0.2, 0.3, 24, 0.07 }, { 0.75, 0.25, 22, 0.07 }, { 0.5, 0.85, 11, 0.04 } }
		hotspots(1418, S3, 77)
		local far = plan(350)
		local tight
		for _, v in ipairs(R.plan.variants) do if not v.wide and (not tight or v.gph > tight.gph) then tight = v end end
		e.expect(groupsOn(far, S3) >= 2 and far.wide and far.less, "Small hotspots: the long ride clearly pays, so that loop comes first")
		e.expect(tight and R.GAP.longest(tight.route) <= 350 and tight.gph < far.gph * 0.85, ("A loop without it is on offer too (%.1fg against %.1fg an hour)"):format(tight and tight.gph / 10000 or 0, far.gph / 10000))
		-- Few spots, far apart: the limit grows, the loop is not cut to bits.
		seedSpots(1418, 16, { 3358, 3821 }, 9, 0.05, 0.95, 0.05, 0.95)
		local few = plan(100)
		e.expect(R.plan.z.gap > 300 and R.HerbStops(few.route) >= 6, ("Sparse zone: the limit grows to %d yd, %d stops"):format(R.plan.z.gap, R.HerbStops(few.route)))
		-- A loop you saved is yours.
		hotspots(1418, G3, 77)
		plan(0)
		R:SaveLoop()
		local was = keysOf(R.plan.route)
		plan(350)
		local sv = R.plan.variants[1]
		e.expect(sv.saved and keysOf(sv.route) == was, "A saved loop keeps its stops")
		R:ForgetSaved()
		e.wait(0.3)
	end })

add({ key = "gathergapsore", name = "Mining route: no long empty rides, on the real walks", group = "Gathering",
	desc = "Veins in hotspots, with walks from Polestar: the loop mined has no long empty ride once the walks are known, and nothing is left half worked out.",
	zone = { "Badlands", "" },
	player = { level = 51, herbalism = 250 },
	setup = function(e) polestar(e, 0.01) P.mapX, P.mapY = 0.2, 0.3 end,
	script = function(e)
		W.providerDefs.TSM(true)
		W.zone.mapID = 1418
		local ME, R = SIMAPI.ns, SIMAPI.ns.Routes
		local list = hotspots(1418, { { 0.2, 0.3, 24, 0.07 }, { 0.75, 0.25, 22, 0.07 }, { 0.5, 0.85, 11, 0.04 } }, 31)
		ME.Gather.Learned = function(k) return k == "ore" end
		ME.Mining.Skill = function() return 250 end
		local ores = { 2772, 3858 }
		for i, n in ipairs(list) do n.ids = { [ores[i % 2 + 1]] = 2 } end
		ME.root.oreNodes = { [1418] = list }
		R:Toggle()
		local function settled()
			local p = R.plan
			local v = p and p.variants and p.variants[p.pick]
			return v and v.legs and not v.groundBusy and not (v.refine and v.refine.trial) and v or nil
		end
		e.until_(settled, 60)
		local v = settled()
		e.expect(v and R.plan.z.kind == "ore" and R.HerbStops(v.route) >= 8, ("A mining loop (%d veins)"):format(v and R.HerbStops(v.route) or 0))
		e.expect(v and R.GAP.longest(v.route, v.legs) <= 350, ("Longest ride as walked: %d yd"):format(v and R.GAP.longest(v.route, v.legs) or 0))
		e.wait(0.3)
	end })
