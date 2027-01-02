-- ClassEverything: core namespace, saved variables, event bus, shared helpers.
local ADDON, ME = ...
_G.ClassEverything = ME -- the parts (Packs.lua) work on this same table

ME.name = ADDON
ME.version = "2.4.0"
ME.modules = {}

---------------------------------------------------------------------------
-- Secret-value helpers
-- The WoW Forever client (interface 16001) uses the modern "secret values"
-- model: in combat many API returns are opaque values that may be passed to
-- widgets but must never be compared, added or branched on in addon code.
-- Every read of a possibly-secret value goes through these helpers.
---------------------------------------------------------------------------
local issecretvalue = issecretvalue or function() return false end
ME.issecret = issecretvalue

-- Returns v when it is a normal value, or `fallback` when it is nil/secret.
-- A fallback that is itself secret gives nil: ME.Plain(F()) on a function
-- returning several values passes F's second value as the fallback (the
-- realm of UnitName, the run speed of GetUnitSpeed), and in combat that one
-- can be secret too.
function ME.Plain(v, fallback)
	if issecretvalue(v) or v == nil then
		if issecretvalue(fallback) then return nil end
		return fallback
	end
	return v
end

-- Boolean read that treats secret/nil as `fallback` (default false).
function ME.Bool(v, fallback)
	if issecretvalue(v) then
		if issecretvalue(fallback) then return false end
		return fallback and true or false
	end
	return v and true or false
end

-- pcall wrapper returning nil on error (APIs that may not exist or may refuse).
function ME.Try(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, a, b, c, d = pcall(fn, ...)
	if ok then return a, b, c, d end
	return nil
end

-- Is this you? For names in chat and loot. First names are not unique here
-- ("El" Incendio, "El" Montero) and UnitName gives the surname apart, so the
-- GUID decides where the game gives one, else the whole name.
local function bare(s) return (tostring(s or ""):gsub("[%s%-']", ""):lower()) end
function ME.FromMe(name, guid)
	guid = ME.Plain(guid)
	local mine = ME.Plain((ME.Try(UnitGUID, "player")))
	if mine and type(guid) == "string" and guid ~= "" then return guid == mine end
	name = ME.Plain(name)
	local first, second = ME.Try(UnitName, "player")
	first, second = ME.Plain(first), ME.Plain(second)
	if type(name) ~= "string" or type(first) ~= "string" then return false end
	if name == first then return true end
	local full = bare(first .. (type(second) == "string" and second or ""))
	return bare(name) == full or bare(name:match("^(.*)%-[^%-]*$")) == full
end

-- Click handling for the addon's secure (cast-on-click) buttons.
-- SecureActionButton_OnClick acts on the press when the button's
-- useOnKeyDown attribute says so (nil: the ActionButtonUseKeyDown CVar, on
-- by default), else on the release, and it cannot tell an addon button's
-- mouse clicks from key presses. A button registered with "AnyUp"/"AnyDown"
-- and left on the CVar did nothing when clicked (the reminder icons, the
-- sheep button). Polestar's working buttons register each edge by name and
-- set useOnKeyDown false: exactly one action, on the release, whatever the
-- CVar. Key bindings to these buttons then act when the key comes up.
-- The last few clicks are kept for /ce diag.
ME.clickTrace = {}
function ME.SecureClicks(b)
	-- Registering clicks on a secure button is blocked in combat (a /reload
	-- mid-fight): done once the fight ends.
	local function register()
		b:RegisterForClicks("LeftButtonUp", "LeftButtonDown", "RightButtonUp", "RightButtonDown")
		b:SetAttribute("useOnKeyDown", false)
	end
	if InCombatLockdown() then ME:AfterCombat(register) else register() end
	b:HookScript("PostClick", function(self, which, down)
		local t = ME.clickTrace
		local kind = self:GetAttribute("type") or self:GetAttribute("type1")
		local what = self:GetAttribute("spell") or self:GetAttribute("spell1") or self:GetAttribute("item")
			or (self:GetAttribute("macrotext") and "macro") or "-"
		t[#t + 1] = ("%s %s %s (useOnKeyDown %s) -> %s %s"):format(self:GetName() or "?", tostring(which),
			down and "press" or "release", tostring(self:GetAttribute("useOnKeyDown")), tostring(kind), tostring(what))
		if #t > 6 then table.remove(t, 1) end
	end)
end

---------------------------------------------------------------------------
-- Defaults
---------------------------------------------------------------------------
ME.defaults = {
	enabled = true,
	locked = true,
	specOverride = "AUTO", -- AUTO / ARCANE / FIRE / FROST
	hud = { gameProcs = true,
		enabled = true, scale = 1.0, alphaOOC = 0.55, showQueue = true, showReason = true,
		showKeybind = true, showBars = true, showRing = true, onlyWithTarget = true,
		aoeThreshold = 3, useBlizzardAssist = false, useWand = true, fireballFiller = false,
		wandFinish = true, wandFinishAt = 0.2, sheepTimer = true, markSheep = true, sheepFocus = true, frostInstant = true, csButton = true,
		shieldIcon = true, combo = true, badge = true,
	},
	reaction = { enabled = true, nova = true, counterspell = true, shields = true, evocation = true,
		polymorph = true, gem = true, magicWard = true, forsaken = true, wards = true, flee = true, gemEarly = true, burst = true },
	panic = { enabled = true, health = 0.35, mana = 0.20 },
	cooldowns = { enabled = true, scale = 1.0 },
	heals = { enabled = true, scale = 1.0, bars = true, always = false },
	alerts = { enabled = true, sound = true, scale = 1.0, herbs = true },
	xp = {
		enabled = true, hideBlizzard = true, width = 520, height = 20, showText = true, showDetail = true,
		showQuestXP = true, effects = true, questPrompt = true, restNote = true,
	},
	xpfeed = { enabled = true, lines = 18, scale = 1.0 },
	routes = { hud = true, worldLine = true, arrow = true, minimap = true, external = false, pickSeconds = 4, respawnMinutes = 5, skillUp = false, kind = "herb", loopMinutes = 15, emptyRide = 350, cheapPercent = 25, nearMe = false,
		farmAbove = 10, enemyZones = false, goldGoal = 0, avoidDanger = true, miniThickness = 1, miniAlpha = 0.55, terrain = true, cutDetours = true, learnGround = true, passYards = 100, arrowScale = 1, scanHours = 12, ahPanel = true,
		liveNodes = true, skipRegrowing = true, focus = true, focusAlpha = 0.25, focusHover = true, focusTracker = true, focusExtra = {}, upSound = true, bagWarnRun = true,
		lapChat = true, statsAuto = true, statsFull = false, perLayer = true, layerChat = true, layerHint = true, hourHint = true },
	overlay = { enabled = true, always = false, replaceHud = true, size = 260, yards = 220, autoZoom = true, rotate = true, alpha = 0.9, scale = 1, spots = true,
		chevrons = true, danger = true, labels = true, header = true, backdrop = true, backdropAlpha = 0.22, hideCombat = false, shape = "round",
		style = 1, aheadStops = 3, dangerAlpha = 0.35, sizeButtons = true },
	herbs = { mini = true, miniMaxed = false, miniScale = 1.0, pins = true, minimapPins = true, gatherMate = true, pinsWithGatherMate = false, orePins = true, oreMinimapPins = true,
		trainerPins = true, trainerMinimap = true, smeltPanel = true, smeltTips = true },
	plates = { enabled = true, replace = true, scale = 1.0, names = true, debuffs = true, castbar = true, finish = true,
		container = true, threat = true, fade = true, style = 1, texture = 1, width = 128, height = 11,
		marker = 3, healthText = true, fontScale = 1.0, healthMode = 3,
		targetBorder = true, targetBigger = true,
		font = 1, colorMode = 1, castHeight = 9, auraSize = 18, fadeAlpha = 0.6, smooth = true, trail = true, spark = true,
		absorbs = true, raidIcon = true, castTarget = true, importantCast = true, castTimer = true, focus = true,
		mouseover = true, casterMark = true, useGameCast = false, range = true, rangeTargetOnly = false, rangeMode = 1, questMarks = 1,
		hostileColor = { 0.72, 0.12, 0.1 }, neutralColor = { 0.9, 0.75, 0.15 } },
	reminders = { enabled = true, intellect = true, armor = true, conjure = true, gem = true, drink = true, drinkAt = 0.45,
		gemAll = true, waterLow = 10, foodLow = 10, groupStock = true, oldRank = true, evocate = true,
		eat = true, eatAt = 0.6, cannibalize = true, healWindow = 30, wand = true, curse = true, trainer = true, nameplates = true,
		xpBag = true, xpFood = true, xpTent = true, buffs = true },
	talentGuide = { remind = true, announce = true, mark = true,
		-- The build of each class: 1 = by your talents.
		choice = { WARRIOR = 1, PALADIN = 1, HUNTER = 1, ROGUE = 1, PRIEST = 1, SHAMAN = 1, MAGE = 1, WARLOCK = 1, DRUID = 1 } },
	portals = { enabled = true },
	tsmAge = { remind = true },
	picklog = { log = true, hours = true, legs = true },
	mailout = { button = true, auto = false, herbs = true, ore = false, cloth = false, acceptOwn = false },
	qol = { sellJunk = false, sellJunkButton = true, openMail = true, autoRepair = true, nodeIcons = false, nodeIconsEverywhere = false, nodeRange = 20,
		nodeFX = true, nodeFXSize = 36, nodeFXObjectsOnly = true, nodeFXSound = false, nodeBadge = true },
	reagents = { warn = true, warnBelow = 1, autoBuy = false, keepFree = 2,
		stock = { teleport = 5, portal = 5, powder = 10, feather = 10 } },
	loot = { enabled = true, alerts = true, chat = true, bar = true, barScale = 1.0, minValue = 1, qualityAt = 3, keepJunk = true, boe = true, runs = true, rollAdvice = true, tooltips = true, goal = 0, hourLimit = 5, services = true, feed = true, feedKeep = true, feedSide = 1, coinIcons = true, top = true, topKind = 1, topMine = false,
		ignore = {}, prices = {}, goals = {}, wish = {}, sourceTips = true, sellOldGear = false, autoGreed = false, autoGreedMax = 2,
		slowNudge = true, lapOnZone = true, ahHours = 24, ahRelists = 5, barLine = 1, barText = "{net}/h net  luck {luck}" },
	upgrades = { enabled = true, loot = true, quest = true, tooltip = true, margin = 5, pawn = true },
	rares = { enabled = true, sound = true, chat = true, vignettes = true, repeatAfter = 300 },
	group = { enabled = true, intellect = true, intellectAll = false, curse = true, decurseBar = true, barScale = 1.0, requests = true },
	chores = { fastLoot = true, bagWarn = true, bagWarnAt = 2, autoAccept = false, autoTurnIn = false, questLowGap = 0, polestarGrey = true,
		hideErrors = false, gossip = false, flightTimer = true, durability = true, durabilityAt = 0.2, bagsFull = true,
		supplies = true, suppliesAt = 2, hearthNote = true },
	hub = { minimap = true, angle = 215 },
	lowrank = { mode = 1, keep = {} },
	barswap = { offer = true }, -- the window after a respec
	pos = {},
	-- Which add-on does a job both can do: feature -> "me" / "other" (Providers.lua).
	providers = { prefer = {} },
	-- Layout tools: one scale for every movable part, snap to a grid while dragging.
	layout = { scale = 1.0, grid = false },
	-- Hide everything (/ce hide): kept across a reload.
	hideAll = false,
}

local function applyDefaults(dst, src)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			applyDefaults(dst[k], v)
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
end

---------------------------------------------------------------------------
-- Spike tracker
-- Every event handler, timer and frame update of the add-on is timed. The
-- slowest call of each is kept (/ce perf), a call over SPIKE_MS goes in
-- the session log, and a game freeze over HITCH_MS is logged with how much
-- of it was this add-on's code, so a hitch can be pinned on us or ruled out.
---------------------------------------------------------------------------
local clock = rawget(_G, "debugprofilestop")
local stackOf = rawget(_G, "debugstack")
local perf = { places = {}, used = 0, spikes = 0, hitches = 0, oursHitches = 0, worstHitch = 0,
	frameTop = 0, frameTopLabel = nil, usedAtFrame = 0, lastFreeze = {}, freezes = {} }
ME.perf = perf
perf.SPIKE_MS, perf.HITCH_MS = 30, 150

-- "File:line" of the code `level` calls above the caller ("?" if unknown).
local function whereFrom(level)
	if not stackOf then return "?" end
	-- Called directly (no pcall), so level 1 is this function's caller.
	local s = stackOf((level or 1) + 2, 1, 0)
	if type(s) ~= "string" then return "?" end
	local file, line = s:match("([%w_]+)%.lua[\"%]]*:(%d+)")
	return file and (file .. ":" .. line) or "?"
end
ME.WhereFrom = whereFrom

local function now() return GetTime and GetTime() or 0 end

-- Memory in KB, to see how much garbage each part makes (garbage is what
-- the game has to clean up later, in pauses of its own). 0 if unreadable.
local gc = rawget(_G, "collectgarbage")
if gc and not pcall(gc, "count") then gc = nil end
local function memKB() return gc and gc("count") or 0 end
perf.measuresGarbage = gc ~= nil

-- depth: timed calls inside timed calls (an event firing a message) count
-- once towards the total.
local depth = 0
local function note(label, ms, kb)
	local p = perf.places[label]
	if not p then
		p = { n = 0, total = 0, max = 0, over16 = 0, over50 = 0, kb = 0, freezes = 0 }
		perf.places[label] = p
	end
	p.n, p.total = p.n + 1, p.total + ms
	if ms >= 16 then
		p.over16 = p.over16 + 1 -- longer than a whole frame at 60 fps
		if ms >= 50 then p.over50 = p.over50 + 1 end
	end
	-- A collection during the call can make memory drop: count no garbage then.
	if kb and kb > 0 then p.kb = p.kb + kb end
	if ms > p.max then p.max, p.maxAt = ms, now() end
	if depth == 0 then perf.used = perf.used + ms end
	if ms > perf.frameTop then perf.frameTop, perf.frameTopLabel = ms, label end
	if ms >= perf.SPIKE_MS then
		perf.spikes = perf.spikes + 1
		if ME.SessionLog and now() - (p.loggedAt or -1e9) > 60 then
			p.loggedAt = now()
			pcall(ME.SessionLog, "SPIKE", ("%s took %d ms"):format(label, ms))
		end
	end
end
ME.PerfNote = note

-- fn wrapped so each call is timed under `label`.
function ME.Timed(label, fn)
	if not clock then return fn end
	return function(...)
		local t0, k0 = clock(), memKB()
		depth = depth + 1
		ME.Call(label, fn, ...) -- an error is logged (/ce errors) and does not stop the timing
		depth = depth - 1
		note(label, clock() - t0, memKB() - k0)
	end
end

-- C_Timer.After / NewTicker, timed and labelled with where they were made.
function ME.After(seconds, fn)
	if not clock then return C_Timer.After(seconds, fn) end
	return C_Timer.After(seconds, ME.Timed("timer " .. whereFrom(1), fn))
end
function ME.NewTicker(seconds, fn, iterations)
	if not clock then return C_Timer.NewTicker(seconds, fn, iterations) end
	return C_Timer.NewTicker(seconds, ME.Timed("ticker " .. whereFrom(1), fn), iterations)
end

-- Freeze detector: the time between two frames, and how much of it was ours.
do
	local f = CreateFrame("Frame")
	local last, loggedAt = nil, -1e9
	-- Lua memory each frame: a big drop means the game cleaned up garbage
	-- in that frame, which is a pause no add-on's own timing shows.
	local lastMem
	perf.cleanups, perf.cleanupFreezes, perf.cleanupFreed = 0, 0, 0
	perf.forcedGC, perf.forcedThisFrame = {}, nil
	local function onUpdate()
		local t = clock()
		local mem = gc and gc("count")
		local memChange = (mem and lastMem) and (mem - lastMem) or 0
		lastMem = mem
		local cleaned = memChange <= -1024 -- over 1 MB freed between two frames
		if cleaned and now() > perf.quietUntil then
			perf.cleanups, perf.cleanupFreed = perf.cleanups + 1, perf.cleanupFreed - memChange
		end
		local forced = perf.forcedThisFrame
		perf.forcedThisFrame = nil
		if last and now() > perf.quietUntil then
			local ms = t - last
			if ms >= perf.HITCH_MS then
				if cleaned then perf.cleanupFreezes = perf.cleanupFreezes + 1 end
				local ours = perf.used - perf.usedAtFrame
				perf.hitches = perf.hitches + 1
				if ms > perf.worstHitch then perf.worstHitch = ms end
				if ours >= ms / 2 then perf.oursHitches = perf.oursHitches + 1 end
				-- The part of ours that ran longest in this frame was part of the freeze.
				local top = perf.frameTopLabel and perf.places[perf.frameTopLabel]
				if top and perf.frameTop >= 16 then top.freezes = (top.freezes or 0) + 1 end
				local lf = perf.lastFreeze -- reused, for the performance panel
				lf.ms, lf.ours, lf.at = ms, ours, now()
				lf.label, lf.labelMs = perf.frameTopLabel, perf.frameTop
				-- The last 30, for the performance report.
				local list = perf.freezes
				list[#list + 1] = { when = date and date("%H:%M:%S") or "", ms = ms, ours = ours, label = perf.frameTopLabel,
					labelMs = perf.frameTop, combat = InCombatLockdown and InCombatLockdown() or false,
					zone = GetZoneText and GetZoneText() or nil, memMB = memChange / 1024, forced = forced }
				if #list > 30 then table.remove(list, 1) end
				-- Which add-ons ran in that frame (the performance panel asks the game).
				if ME.OnFreeze then pcall(ME.OnFreeze, list[#list]) end
				if ME.SessionLog and now() - loggedAt > 20 then
					loggedAt = now()
					local top = perf.frameTopLabel and (", most in %s (%d ms)"):format(perf.frameTopLabel, perf.frameTop) or ""
					pcall(ME.SessionLog, "FREEZE", ("game paused %d ms; Class Everything code ran %d ms of it%s"):format(ms, ours, top))
				end
			end
		end
		last = clock()
		perf.usedAtFrame, perf.frameTop, perf.frameTopLabel = perf.used, 0, nil
	end
	if clock then f:SetScript("OnUpdate", onUpdate) end
	perf.frame = f
	-- Loading screens are long gaps that are nobody's fault.
	f:RegisterEvent("PLAYER_ENTERING_WORLD")
	pcall(f.RegisterEvent, f, "LOADING_SCREEN_ENABLED")
	pcall(f.RegisterEvent, f, "LOADING_SCREEN_DISABLED")
	f:SetScript("OnEvent", function() perf.quietUntil = now() + 5; last = nil end)
	perf.quietUntil = now() + 20
end

-- Another add-on asking for a full garbage collection pauses the game for
-- as long as it takes to walk all add-ons' memory. Noted with who asked.
if rawget(_G, "hooksecurefunc") and gc and stackOf then
	pcall(hooksecurefunc, "collectgarbage", function(opt)
		if opt == "count" or opt == "isrunning" then return end
		local s = stackOf(2, 8, 0)
		local who = type(s) == "string" and s:match("AddOns[/\\]([^/\\]+)[/\\]") or "the game"
		local key = who .. ": " .. tostring(opt or "collect")
		local e = perf.forcedGC[key]
		if not e then
			e = { n = 0 }
			perf.forcedGC[key] = e
		end
		e.n, e.at = e.n + 1, now()
		perf.forcedThisFrame = key
	end)
end

-- Lines for /ce perf and the session log.
function ME.PerfReport(limit)
	local lines, list = {}, {}
	for label, p in pairs(perf.places) do list[#list + 1] = { label = label, p = p } end
	local up = math.max(1, now() - (perf.since or 0))
	lines[#lines + 1] = ("game freezes over %d ms: %d (worst %d ms), of which this add-on's code was at least half: %d; add-on calls over %d ms: %d; add-on code on average %.2f ms a second"):format(
		perf.HITCH_MS, perf.hitches, perf.worstHitch, perf.oursHitches, perf.SPIKE_MS, perf.spikes, perf.used / up)
	table.sort(list, function(a, b) return a.p.max > b.p.max end)
	local slow = {}
	for i = 1, math.min(limit or 6, #list) do
		local e = list[i]
		slow[#slow + 1] = ("%s %.1f ms (%d calls)"):format(e.label, e.p.max, e.p.n)
	end
	lines[#lines + 1] = "slowest single calls: " .. (#slow > 0 and table.concat(slow, ", ") or "none yet")
	table.sort(list, function(a, b) return a.p.total > b.p.total end)
	local busy = {}
	for i = 1, math.min(limit or 6, #list) do
		local e = list[i]
		busy[#busy + 1] = ("%s %.2f ms/s"):format(e.label, e.p.total / up)
	end
	lines[#lines + 1] = "busiest overall: " .. (#busy > 0 and table.concat(busy, ", ") or "none yet")
	return lines
end

function ME.PerfReset()
	wipe(perf.places)
	perf.used, perf.spikes, perf.hitches, perf.oursHitches, perf.worstHitch = 0, 0, 0, 0, 0
	perf.usedAtFrame, perf.since = 0, now()
	wipe(perf.lastFreeze)
	wipe(perf.freezes)
	if perf.forcedGC then wipe(perf.forcedGC) end
	perf.cleanups, perf.cleanupFreezes, perf.cleanupFreed = 0, 0, 0
end
perf.since = now()

---------------------------------------------------------------------------
-- Event bus
---------------------------------------------------------------------------
local frame = CreateFrame("Frame")
local handlers, labels = {}, {}
ME.eventFrame = frame

function ME:On(event, fn)
	local list = handlers[event]
	if not list then
		list = {}
		handlers[event] = list
		labels[event] = {}
		-- Some events may not exist on every build; never let that break loading.
		pcall(frame.RegisterEvent, frame, event)
	end
	list[#list + 1] = fn
	labels[event][#list] = event .. " " .. whereFrom(1)
	-- A part loaded after login has missed this one: Packs.lua calls it.
	if ME.missed and (event == "PLAYER_ENTERING_WORLD" or (event == "AUCTION_HOUSE_SHOW" and ME.atAH)) then
		ME.missed[#ME.missed + 1] = { event, fn }
	end
end

-- Calls fn(...) safely: an error is logged (with its stack once Errors.lua
-- has loaded: /ce errors) instead of breaking the caller.
local function call(where, fn, ...)
	local ok, err
	if ME.SafeCall then ok, err = ME.SafeCall(where, fn, ...) else ok, err = pcall(fn, ...) end
	if not ok then ME:Error(where, err) end
	return ok, err
end
ME.Call = call

-- Internal (non-game) messages between modules.
local messages, msgLabels = {}, {}
function ME:Listen(msg, fn)
	messages[msg] = messages[msg] or {}
	msgLabels[msg] = msgLabels[msg] or {}
	table.insert(messages[msg], fn)
	msgLabels[msg][#messages[msg]] = msg .. " " .. whereFrom(1)
end
function ME:Fire(msg, ...)
	local list = messages[msg]
	if not list then return end
	local names = msgLabels[msg]
	for i = 1, #list do
		local t0 = clock and clock()
		local k0 = t0 and memKB()
		if t0 then depth = depth + 1 end
		call(msg, list[i], ...)
		if t0 then depth = depth - 1; note(names[i], clock() - t0, memKB() - k0) end
	end
end

local errorsSeen = {}
function ME:Error(where, err)
	local key = tostring(where) .. tostring(err)
	if errorsSeen[key] then return end
	errorsSeen[key] = true
	ME.lastError = key
	if ME.SessionLog then pcall(ME.SessionLog, "ERROR", tostring(where) .. ": " .. tostring(err)) end
	if ME.db and ME.db.debug then
		print("|cffff5555ClassEverything error|r", where, err)
	end
end

frame:SetScript("OnEvent", function(_, event, ...)
	local list = handlers[event]
	if not list then return end
	if not clock then
		for i = 1, #list do call(event, list[i], ...) end
		return
	end
	local names = labels[event]
	for i = 1, #list do
		local t0, k0 = clock(), memKB()
		depth = depth + 1
		call(event, list[i], ...)
		depth = depth - 1
		note(names[i], clock() - t0, memKB() - k0)
	end
end)

---------------------------------------------------------------------------
-- Modules
---------------------------------------------------------------------------
function ME:NewModule(name)
	local m = { name = name, part = ME.loadingPart }
	self.modules[#self.modules + 1] = m
	self[name] = m
	return m
end

function ME:Print(...)
	print("|TInterface\\AddOns\\ClassEverything\\Media\\Icon:14:14|t |cff69ccf0Class Everything|r:", ...)
end

---------------------------------------------------------------------------
-- After-combat queue (for anything touching secure frames)
---------------------------------------------------------------------------
local afterCombat = {}
function ME:AfterCombat(fn)
	if InCombatLockdown() then
		afterCombat[#afterCombat + 1] = fn
	else
		fn()
	end
end
ME:On("PLAYER_REGEN_ENABLED", function()
	if #afterCombat == 0 then return end
	local list = afterCombat
	afterCombat = {}
	for i = 1, #list do call("AfterCombat", list[i]) end
end)

---------------------------------------------------------------------------
-- Movable frames
---------------------------------------------------------------------------
ME.movers = {}

-- Where a docked part sits, as a point on UIParent: the dock frame's
-- relPoint plus (x, y), worked out from where that frame is on screen now.
local FRAC = { TOPLEFT = { 0, 1 }, TOP = { 0.5, 1 }, TOPRIGHT = { 1, 1 }, LEFT = { 0, 0.5 }, CENTER = { 0.5, 0.5 },
	RIGHT = { 1, 0.5 }, BOTTOMLEFT = { 0, 0 }, BOTTOM = { 0.5, 0 }, BOTTOMRIGHT = { 1, 0 } }
local function dockedSpot(f, d)
	local rel = d.frame
	if type(rel) == "function" then rel = rel() end
	if not (rel and rel.GetRect) then return nil end
	local l, b, w, h = rel:GetRect()
	if not (l and b and w and h) then return nil end
	local fr = FRAC[d.relPoint] or FRAC.CENTER
	local ui = UIParent:GetEffectiveScale()
	local rs, fs = rel:GetEffectiveScale() / ui, f:GetEffectiveScale() / ui
	local px = (l + w * fr[1]) * rs / fs + d.x
	local py = (b + h * fr[2]) * rs / fs + d.y
	return px, py
end

local placePending = setmetatable({}, { __mode = "k" })
function ME:RestorePosition(f, key, point, x, y)
	if InCombatLockdown() and f:IsProtected() then
		-- Secure frames (the sheep button) cannot be placed in a fight, for
		-- example after a /reload in combat: place them once it ends.
		if not placePending[f] then
			placePending[f] = true
			ME:AfterCombat(function()
				placePending[f] = nil
				ME:RestorePosition(f, key, point, x, y)
			end)
		end
		return
	end
	local p = self.db.pos[key]
	f:ClearAllPoints()
	if p then
		f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
		return
	end
	local d = type(f.meDock) == "table" and f.meDock
	if d then
		-- Secure buttons are placed at the spot, not anchored to the frame:
		-- anchoring would make the dock frame protected in combat too.
		local rel = type(d.frame) == "function" and d.frame() or d.frame
		if rel and not f:IsProtected() then
			f:SetPoint(d.point, rel, d.relPoint, d.x, d.y)
			return
		end
		local px, py = dockedSpot(f, d)
		if px then
			f:SetPoint(d.point, UIParent, "BOTTOMLEFT", px, py)
			return
		end
	end
	f:SetPoint(point or "CENTER", UIParent, point or "CENTER", x or 0, y or 0)
end

-- Docks a part next to another (the HUD): it follows that frame and never
-- sits on top of it, until you drag the part somewhere yourself.
function ME:Dock(f, point, frame, relPoint, x, y)
	f.meDock = { point = point, frame = frame, relPoint = relPoint, x = x or 0, y = y or 0 }
	local d = f.meDefault or {}
	self:RestorePosition(f, f.meKey, d[1], d[2], d[3])
end

-- Docked parts placed at a spot (secure ones) are put back next to their
-- dock frame after it moves or is resized.
function ME:Redock()
	for _, f in ipairs(self.movers or {}) do
		if type(f.meDock) == "table" and not self.db.pos[f.meKey] then
			local d = f.meDefault
			self:RestorePosition(f, f.meKey, d[1], d[2], d[3])
		end
	end
end

local function savePosition(f)
	f:StopMovingOrSizing()
	local p, _, rp, px, py = f:GetPoint(1)
	if p then ME.db.pos[f.meKey] = { p, rp, px, py } end
	ME:Redock()
end

-- Makes a frame movable three ways:
--   * /ce unlock shows a blue drag handle over it,
--   * the game's Edit Mode shows the same handles while it is open,
--   * with `shiftDrag`, Shift+drag on the frame itself works at any time.
-- Which setting holds each movable part's scale: with the frames
-- unlocked, the mouse wheel over a part resizes it.
ME.scalers = {
	hud = { "hud", "scale" }, cooldowns = { "cooldowns", "scale" }, heals = { "heals", "scale" }, alerts = { "alerts", "scale" }, xpfeed = { "xpfeed", "scale" },
	herbmini = { "herbs", "miniScale" }, routearrow = { "routes", "arrowScale" }, overlay = { "overlay", "scale" }, lootbar = { "loot", "barScale" }, decurse = { "group", "barScale" },
}

ME.SavePosition = savePosition
ME.movableByKey = {}
function ME:MakeMovable(f, key, label, point, x, y, shiftDrag)
	ME.movableByKey[key] = f
	f.meDefault = { point or "CENTER", x or 0, y or 0 }
	f.meKey = key
	self:RestorePosition(f, key, point, x, y)
	f:SetMovable(true)
	f:SetClampedToScreen(true)

	-- The handle is padded so thin frames (the XP bar) are easy to grab.
	local h = CreateFrame("Frame", nil, f)
	h:SetPoint("TOPLEFT", f, "TOPLEFT", -4, 10)
	h:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 4, -10)
	h:SetFrameStrata("DIALOG")
	h:SetFrameLevel(100)
	h:EnableMouse(true)
	h:RegisterForDrag("LeftButton")
	-- Light tint and an outline, so the content underneath stays visible.
	local bg = h:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.2, 0.7, 1, 0.16)
	if ME.FX then ME.FX.Border(h, 1, 0.3, 0.8, 1, 0.9) end
	local tab = h:CreateTexture(nil, "ARTWORK")
	tab:SetColorTexture(0.05, 0.25, 0.45, 0.95)
	local txt = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	txt:SetPoint("BOTTOMLEFT", h, "TOPLEFT", 4, 3)
	local function caption()
		local sc = ME.scalers[key]
		local size = sc and ME.db and ME.db[sc[1]] and ME.db[sc[1]][sc[2]]
		txt:SetText((label or key) .. " - drag" .. (size and (", wheel resizes (%.2f)"):format(size) or "") .. ", right-click resets")
	end
	h:SetScript("OnShow", caption)
	-- Mouse wheel: resize this part (where it has a size setting).
	h:EnableMouseWheel(true)
	h:SetScript("OnMouseWheel", function(_, delta)
		local sc = ME.scalers[key]
		local tbl = sc and ME.db[sc[1]]
		if not tbl or type(tbl[sc[2]]) ~= "number" then return end
		tbl[sc[2]] = math.max(0.6, math.min(2, math.floor((tbl[sc[2]] + delta * 0.05) * 20 + 0.5) / 20))
		for _, m in ipairs(ME.modules) do
			if m.ApplySettings then pcall(m.ApplySettings, m) end
		end
		if not InCombatLockdown() then ME:Redock() end
		caption()
	end)
	tab:SetPoint("TOPLEFT", txt, "TOPLEFT", -4, 2)
	tab:SetPoint("BOTTOMRIGHT", txt, "BOTTOMRIGHT", 4, -2)
	h:SetScript("OnDragStart", function()
		-- Secure buttons (the sheep button) cannot be moved during a fight.
		if InCombatLockdown() and f:IsProtected() then return end
		-- Snap to the grid (Tools.lua) moves the frame itself.
		if ME.Tools and ME.Tools.DragStart and ME.Tools:DragStart(f) then return end
		f:StartMoving()
	end)
	h:SetScript("OnDragStop", function()
		if ME.Tools and ME.Tools.DragStop then ME.Tools:DragStop(f) end
		savePosition(f)
	end)
	-- (A plain click changes nothing: only a drag saves a new place, so a
	-- part docked to another stays docked.)
	h:SetScript("OnMouseUp", function(_, which)
		if which ~= "RightButton" then return end
		-- Back to where this part started.
		if InCombatLockdown() and f:IsProtected() then return end
		ME.db.pos[key] = nil
		local d = f.meDefault
		ME:RestorePosition(f, key, d[1], d[2], d[3])
	end)
	h:Hide()
	f.meHandle = h
	-- Arrow-key nudging and the global scale (Tools.lua).
	if ME.Tools and ME.Tools.Attach then ME.Tools:Attach(f, h) end

	if shiftDrag then
		f:EnableMouse(true)
		f:RegisterForDrag("LeftButton")
		f:SetScript("OnDragStart", function(self)
			if IsShiftKeyDown() then
				self.meDragging = true
				self:StartMoving()
			end
		end)
		f:SetScript("OnDragStop", function(self)
			if self.meDragging then
				self.meDragging = nil
				savePosition(self)
			end
		end)
	end
	self.movers[#self.movers + 1] = f
end

function ME:SetLocked(locked, silent)
	self.db.locked = locked
	for _, f in ipairs(self.movers) do
		f.meHandle:SetShown(not locked)
	end
	self:Fire("LOCK_CHANGED", locked)
	if not silent then
		self:Print(locked and "Frames locked." or "Frames unlocked - drag the blue boxes, then /ce lock.")
	end
end

-- Follow the game's Edit Mode: handles appear while it is open.
local unlockedByEditMode = false
function ME:HookEditMode()
	if not (EventRegistry and EventRegistry.RegisterCallback) then return end
	EventRegistry:RegisterCallback("EditMode.Enter", function()
		if ME.active and ME.db.locked then
			unlockedByEditMode = true
			ME:SetLocked(false, true)
		end
	end, ME)
	EventRegistry:RegisterCallback("EditMode.Exit", function()
		if ME.active and unlockedByEditMode then
			unlockedByEditMode = false
			ME:SetLocked(true, true)
		end
	end, ME)
end

function ME:ResetPositions()
	wipe(self.db.pos)
	for _, f in ipairs(self.movers) do
		local d = f.meDefault
		self:RestorePosition(f, f.meKey, d[1], d[2], d[3])
	end
	self:Print("Positions reset.")
end

---------------------------------------------------------------------------
-- Small utilities
---------------------------------------------------------------------------
function ME.Short(n)
	if n >= 1e6 then return ("%.2fm"):format(n / 1e6) end
	if n >= 1e4 then return ("%.1fk"):format(n / 1e3) end
	return tostring(math.floor(n + 0.5))
end

-- The bags you carry: the backpack, the bag slots and, where the client
-- has one, the reagent bag (a herb bag may sit there too). Read from the
-- game's own numbers; bank bags are never in it.
function ME.BagIDs()
	local ids, seen = {}, {}
	local function add(b)
		b = tonumber(b)
		if b and b >= 0 and not seen[b] then seen[b] = true ids[#ids + 1] = b end
	end
	local n = tonumber(rawget(_G, "NUM_BAG_SLOTS")) or 4
	for b = 0, n do add(b) end
	local E = rawget(_G, "Enum") and rawget(_G, "Enum").BagIndex
	if type(E) == "table" then
		add(E.Backpack)
		for i = 1, n do add(E["Bag_" .. i]) end
		add(E.ReagentBag)
	end
	for i = 1, tonumber(rawget(_G, "NUM_REAGENTBAG_SLOTS")) or 0 do add(n + i) end
	table.sort(ids)
	return ids
end

-- Free slots an item can go into: ordinary bags take anything; `family`
-- (32 herbs, 1024 ore) adds the special bags made for it, and the reagent
-- bag. nil when the client does not say.
function ME.BagSpace(family)
	local C = rawget(_G, "C_Container")
	local fn = (C and C.GetContainerNumFreeSlots) or rawget(_G, "GetContainerNumFreeSlots")
	if not fn then return nil end
	local last, n = tonumber(rawget(_G, "NUM_BAG_SLOTS")) or 4, 0
	for _, bag in ipairs(ME.BagIDs()) do
		local free, kind = ME.Try(fn, bag)
		free, kind = tonumber((ME.Plain(free))), tonumber((ME.Plain(kind))) or 0
		-- Families are single bits; a bag can carry several.
		local special = family and math.floor(kind / family) % 2 == 1
		if free and (special or (kind == 0 and (bag <= last or family))) then n = n + free end
	end
	return n
end

function ME.StripColors(str) return (str:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

function ME.Comma(n)
	local s = tostring(math.floor(n + 0.5))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

function ME.Duration(sec)
	if not sec or sec ~= sec or sec == math.huge or sec < 0 then return "--" end
	if sec >= 3600 then return ("%dh %02dm"):format(sec / 3600, (sec % 3600) / 60) end
	if sec >= 60 then return ("%dm"):format(sec / 60 + 0.5) end
	return ("%ds"):format(sec)
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------
---------------------------------------------------------------------------
-- Profiles: each character gets its own settings (copied from the first
-- character's on first login). /ce profile lists, shares and copies them.
---------------------------------------------------------------------------
-- Realm names come back with spaces on some logins and without on others
-- ("CAMWOW US2 Realm 7 PvE" / "CAMWOWUS2Realm7PvE"), so strip them.
local function squash(realm)
	return (tostring(realm or ""):gsub("[%s%-']", ""))
end

local function characterKey()
	local name = UnitName("player")
	local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or ""
	if type(name) ~= "string" or name == "" or issecretvalue(name) then return nil end
	local r = squash(realm)
	-- Early in loading the realm can come back blank: never file settings
	-- under a blank realm (that made a fresh "Name-" profile).
	if r == "" then return nil, name end
	return name .. "-" .. r, name
end

-- Earlier versions could file one character under two keys. Fold any such
-- duplicate into the canonical key: keep the original settings, keep the
-- duplicate profile listed, and add up herb counts.
local function reconcile(root, key, name)
	local canonRealm = key:sub(#name + 2)
	for k in pairs(CopyTable(root.chars)) do
		local n, r = k:match("^(.-)%-(.*)$")
		-- Same character: same realm written differently, or a blank realm.
		if k ~= key and n == name and (squash(r) == canonRealm or squash(r) == "") then
			if not root.chars[key] then
				root.chars[key] = root.chars[k]
			else
				ME.profileNotice = ("Restored your original settings. A second copy made by an earlier version is kept as profile '%s' (/ce profile copy %s to use it instead)."):format(root.chars[k], root.chars[k])
			end
			root.chars[k] = nil
			if root.herbs and root.herbs[k] then
				root.herbs[key] = root.herbs[key] or {}
				for id, c in pairs(root.herbs[k]) do root.herbs[key][id] = (root.herbs[key][id] or 0) + c end
				root.herbs[k] = nil
			end
		end
	end
end

function ME:SelectProfile(lastTry)
	local root = self.root
	local key, charName = characterKey()
	if not key and lastTry and charName then
		-- Realm still unknown at login: use this character's existing
		-- profile if there is exactly one with a realm.
		local found
		for k in pairs(root.chars) do
			local n, r = k:match("^(.-)%-(.*)$")
			if n == charName and r ~= "" then
				if found then found = nil break end
				found = k
			end
		end
		key = found or (charName .. "-")
	end
	if not key then return false end
	reconcile(root, key, charName)
	self.charKey = key
	local name = root.chars[key]
	if not name or not root.profiles[name] then
		name = key
		if not root.profiles[name] then
			-- New character: start from the original settings if there are any.
			root.profiles[name] = root.profiles.Default and CopyTable(root.profiles.Default) or {}
		end
		root.chars[key] = name
	end
	applyDefaults(root.profiles[name], self.defaults)
	self.db = root.profiles[name]
	self.profileName = name
	return true
end

-- Finds a profile by name, ignoring case.
function ME:FindProfile(name)
	name = (name or ""):lower()
	for n in pairs(self.root.profiles) do
		if n:lower() == name then return n end
	end
end

ME:On("ADDON_LOADED", function(name)
	if name ~= ADDON then return end
	local _, class = UnitClass("player")
	ME.class = ME.Plain(class) or "NONE"
	ME.isMage = ME.class == "MAGE"
	local root = ME:CarryOver(ClassEverythingDB)
	if type(root) ~= "table" then root = {} end
	if type(root.profiles) ~= "table" then
		-- Older versions kept one flat settings table: keep it as "Default".
		local old = root
		root = { enabled = old.enabled ~= false, profiles = {}, chars = {} }
		old.enabled = nil
		if next(old) then root.profiles.Default = old end
	end
	root.chars = root.chars or {}
	if root.enabled == nil then root.enabled = true end
	ClassEverythingDB = root
	ME.root = root
	if not ME:SelectProfile() then
		-- Character name not available yet: use defaults until login.
		ME.db = {}
		applyDefaults(ME.db, ME.defaults)
	end
end)

-- Starts the modules from number `first` on.
function ME:StartModules(first)
	for i = first or 1, #ME.modules do
		local m = ME.modules[i]
		if m.OnLogin and not m.started then
			m.started = true
			local ok, err = call("init " .. m.name, m.OnLogin, m)
			if not ok then
				ME:Print("|cffff5555" .. m.name .. " failed to start:|r", err)
			end
		end
	end
end

ME:On("PLAYER_LOGIN", function()
	local name, class = UnitClass("player")
	ME.class = ME.Plain(class) or ME.class
	ME.className = ME.Plain(name) or "Character"
	ME.isMage = ME.class == "MAGE"
	if not ME.charKey then ME:SelectProfile(true) end
	if not ME.root.enabled then
		ME:Print("Disabled. Type /ce on to enable, then /reload.")
		return
	end
	ME.active = true
	ME.FX.ClassTheme()
	-- The parts this character needs from the start, then everything starts.
	ME:LoadLoginParts()
	ME:StartModules(1)
	ME.started = true
	-- Never start a session with handles left showing.
	ME.db.locked = true
	pcall(ME.HookEditMode, ME)
	-- Secure docked parts (the sheep button) are placed once the HUD has its
	-- final size and scale.
	ME.After(1, function() ME:AfterCombat(function() ME:Redock() end) end)
	ME:Fire("READY")
	if ME.profileNotice then ME:Print(ME.profileNotice) ME.profileNotice = nil end
	if ME.carried then ME:Print(ME.carried) end
	ME:Print(("v%s loaded. /ce for options."):format(ME.version))
end)
