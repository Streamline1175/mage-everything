-- MageEverything: herb run focus mode, and small helpers for herb runs.
--
-- While you follow a herb route (out of combat), the add-on's other panels
-- (XP log, gold tracker, herbalism bar, reminders, procs, HUD and so on)
-- fade to routes.focusAlpha, so the gathering overlay and the world stand
-- out. A panel comes back while the mouse is over it, and all of them come
-- back the moment a fight starts or the route ends. The route's own parts
-- (overlay, arrow, bar), alerts and the herb badge never fade.
--
-- The quest tracker fades too (the game's, Questie's), and any other
-- add-on's panel you add with /mage focus add (with the mouse over it).
-- Those frames are not the add-on's own, so their alpha is only set, never
-- wrapped: it is put back to what it was when the fade ends.
--
-- Also: a warning once per run when your bags are nearly full.
local _, ME = ...
local Focus = ME:NewModule("Focus")

local function G(name) return rawget(_G, name) end
local function db() return ME.db.routes end

-- Panels faded on a herb run, by their saved-position key.
Focus.FADE = { "xpfeed", "xp", "lootbar", "herbmini", "reminders", "procs", "portals", "cooldowns", "hud", "decurse", "flight" }

-- Each faded frame keeps its own alpha: its SetAlpha is wrapped so the
-- module's own fading (HUD out of combat, reminders) multiplies with ours.
local orig = setmetatable({}, { __mode = "k" })  -- frame -> its real SetAlpha
local base = setmetatable({}, { __mode = "k" })  -- frame -> alpha it asked for
local mul = setmetatable({}, { __mode = "k" })   -- frame -> our factor
local function wrap(f)
	if orig[f] ~= nil then return orig[f] end
	local set = f.SetAlpha
	if type(set) ~= "function" then orig[f] = false return false end
	-- Never wrap a protected frame (one holding secure buttons): replacing
	-- its method would taint them. Those are faded like other add-ons' frames.
	if f.IsProtected and ME.Try(f.IsProtected, f) then orig[f] = false return false end
	orig[f] = set
	base[f] = tonumber(ME.Try(f.GetAlpha, f)) or 1
	mul[f] = 1
	f.SetAlpha = function(self, a)
		base[self] = tonumber(a) or 1
		set(self, base[self] * (mul[self] or 1))
	end
	return set
end
local function apply(f, m)
	if mul[f] == m then return end
	local set = wrap(f)
	if not set then return end
	mul[f] = m
	pcall(set, f, (base[f] or 1) * m)
end

local inFight = false
local function fighting()
	return inFight or ME.Bool(UnitAffectingCombat("player")) or (G("InCombatLockdown") and InCombatLockdown() == true)
end

-- Whether the focus fade is on now.
function Focus:Active()
	return db().focus ~= false and ME.Routes:Following() and not fighting()
end

-- Quest trackers (the game's own across versions, and Questie's).
Focus.TRACKERS = { "ObjectiveTrackerFrame", "QuestWatchFrame", "WatchFrame", "Questie_BaseFrame", "QuestieTrackerBaseFrame", "Questie_TrackerBaseFrame" }

-- Other add-ons' frames: alpha set directly, the frame's own put back after.
local ext = setmetatable({}, { __mode = "k" }) -- frame -> { base = alpha before, m = factor }
local function setExternal(f, m)
	local st = ext[f]
	if m >= 1 then
		if st then
			pcall(f.SetAlpha, f, st.base)
			ext[f] = nil
		end
		return
	end
	local cur = tonumber(ME.Try(f.GetAlpha, f)) or 1
	if not st then
		st = { base = cur, m = m }
		ext[f] = st
	elseif math.abs(cur - st.base * st.m) > 0.02 then
		-- Its add-on changed it meanwhile: that is its alpha now.
		st.base = cur
	end
	st.m = m
	local want = st.base * m
	if math.abs(cur - want) > 0.01 then pcall(f.SetAlpha, f, want) end
end

-- Reused every update (four times a second); read straight away.
local frameList, listedSet, NONE = {}, {}, {}
local function externalFrames()
	local list = frameList
	for i = #list, 1, -1 do list[i] = nil end
	if db().focusTracker ~= false then
		for _, name in ipairs(Focus.TRACKERS) do
			local f = G(name)
			if type(f) == "table" and f.SetAlpha then list[#list + 1] = f end
		end
	end
	for _, name in ipairs(db().focusExtra or NONE) do
		local f = G(name)
		if type(f) == "table" and f.SetAlpha then list[#list + 1] = f end
	end
	return list
end
Focus.ExternalFrames = externalFrames

function Focus:Update()
	local active = self:Active()
	local a = math.max(0, math.min(1, tonumber(db().focusAlpha) or 0.25))
	local hover = db().focusHover ~= false and G("MouseIsOver")
	local listed = listedSet
	for f in pairs(listed) do listed[f] = nil end
	for _, f in ipairs(externalFrames()) do
		listed[f] = true
		local m = 1
		if active and not (hover and ME.Try(MouseIsOver, f)) then m = a end
		setExternal(f, m)
	end
	-- One taken off the list, or the tracker option turned off: back to normal.
	for _, key in ipairs(Focus.FADE) do local f = ME.movableByKey[key] if f then listed[f] = true end end
	for f in pairs(ext) do
		if not listed[f] then setExternal(f, 1) end
	end
	local locked = G("InCombatLockdown") and InCombatLockdown()
	for _, key in ipairs(Focus.FADE) do
		local f = ME.movableByKey[key]
		if f then
			local m = 1
			if active and not (hover and f.IsShown and f:IsShown() and ME.Try(MouseIsOver, f)) then m = a end
			if wrap(f) then
				if active or mul[f] ~= nil then apply(f, m) end
			elseif not locked and (m < 1 or ext[f]) then
				-- Protected frames: alpha set directly, and only out of combat.
				setExternal(f, m)
			end
		end
	end
end

function Focus:ApplySettings() self:Update() end

-- /mage focus and its key binding.
function Focus:Toggle()
	db().focus = not (db().focus ~= false)
	ME:Print("Herb run focus mode " .. (db().focus and "on: other panels fade while you follow a herb route." or "off."))
	self:Update()
end

-- /mage focus add: the named panel under the mouse (its outermost named
-- parent below the screen) fades on herb runs too.
local function underMouse()
	local foci = G("GetMouseFoci") and ME.Try(GetMouseFoci)
	local f = type(foci) == "table" and foci[1] or (G("GetMouseFocus") and ME.Try(GetMouseFocus))
	local best
	local up = 0
	while type(f) == "table" and f ~= UIParent and f ~= G("WorldFrame") and up < 20 do
		local name = f.GetName and ME.Try(f.GetName, f)
		if type(name) == "string" and name ~= "" then best = name end
		f = f.GetParent and ME.Try(f.GetParent, f)
		up = up + 1
	end
	return best
end
function Focus:Add(name)
	name = name and name ~= "" and name or underMouse()
	if not name then
		ME:Print("Put the mouse over the panel you want faded on herb runs, then type /mage focus add (or /mage focus add FrameName).")
		return
	end
	if name:find("^MageEverything") then ME:Print("Mage Everything's own panels already fade in focus mode.") return end
	local list = db().focusExtra or {}
	db().focusExtra = list
	for _, n in ipairs(list) do if n == name then ME:Print(name .. " is already on the focus list.") return end end
	list[#list + 1] = name
	ME:Print(("%s fades on herb runs from now on (/mage focus remove takes everything off the list)."):format(name))
	self:Update()
end
function Focus:RemoveAll()
	local list = db().focusExtra or {}
	db().focusExtra = {}
	self:Update()
	ME:Print(#list > 0 and ("Taken off the focus list: " .. table.concat(list, ", ") .. ".") or "Nothing was on the focus list.")
end

---------------------------------------------------------------------------
-- Bags nearly full on a run
---------------------------------------------------------------------------
function Focus.BagsFree()
	local C = G("C_Container")
	local fn = (C and C.GetContainerNumFreeSlots) or G("GetContainerNumFreeSlots")
	if not fn then return nil end
	local free = 0
	for bag = 0, 4 do
		local n, family = ME.Try(fn, bag)
		if type(n) == "number" and (family == nil or family == 0) then free = free + n end
	end
	return free
end
local warnedRun
local function checkBags()
	local R = ME.Routes
	if not R:Following() then warnedRun = nil return end
	if db().bagWarnRun == false then return end
	local free = Focus.BagsFree()
	local run = R.FollowState()
	if free and free <= 3 and warnedRun ~= run then
		warnedRun = run
		ME:Print(("|cffff5050Bags nearly full: %d free slot%s.|r Herbs you pick from here on may not fit."):format(free, free == 1 and "" or "s"))
		pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959, "SFX")
	end
end

function Focus:OnLogin()
	C_Timer.NewTicker(0.25, function() ME.Call("focus", Focus.Update, Focus) end)
	C_Timer.NewTicker(2, function() ME.Call("run bags", checkBags) end)
	-- A fight: everything back at once.
	ME:On("PLAYER_REGEN_DISABLED", function() inFight = true Focus:Update() end)
	ME:On("PLAYER_REGEN_ENABLED", function() inFight = false C_Timer.After(0.5, function() Focus:Update() end) end)
end
