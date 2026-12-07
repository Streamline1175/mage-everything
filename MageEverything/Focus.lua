-- MageEverything: herb run focus mode, and small helpers for herb runs.
--
-- While you follow a herb route (out of combat), the add-on's other panels
-- (XP log, gold tracker, herbalism bar, reminders, procs, HUD and so on)
-- fade to routes.focusAlpha, so the gathering overlay and the world stand
-- out. A panel comes back while the mouse is over it, and all of them come
-- back the moment a fight starts or the route ends. The route's own parts
-- (overlay, arrow, bar), alerts and the herb badge never fade.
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

function Focus:Update()
	local active = self:Active()
	local a = math.max(0, math.min(1, tonumber(db().focusAlpha) or 0.25))
	local hover = db().focusHover ~= false and G("MouseIsOver")
	for _, key in ipairs(Focus.FADE) do
		local f = ME.movableByKey[key]
		if f then
			local m = 1
			if active and not (hover and f.IsShown and f:IsShown() and ME.Try(MouseIsOver, f)) then m = a end
			if active or mul[f] ~= nil then apply(f, m) end
		end
	end
end

function Focus:ApplySettings() self:Update() end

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
