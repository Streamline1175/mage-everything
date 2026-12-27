-- ClassEverything: when TSM's prices were last new.
--
-- TSM's prices (market value, historical, region) come from the TSM
-- desktop app, which writes them to a file the game reads only at login or
-- /reload. Nothing in the game can see a newer file on your PC, so this is
-- an estimate: at each login or reload the prices of your herbs and ore are
-- compared with last time; when they differ, new data came in then. From
-- the gaps between those times it learns how often new data usually
-- arrives for you, and once the loaded data is older than that it says, once,
-- that a /reload would probably bring newer prices. It never reloads.
local ME = ClassEverything
local Age = ME:NewModule("TSMAge")

local function G(name) return rawget(_G, name) end
local function db() return ME.db.tsmAge end

local DEFAULT_GAP = 6 * 3600 -- until two gaps of your own are known
local MIN_GAP, MAX_GAP = 3600, 48 * 3600
local KEEP = 12

Age.Now = function() return time() end

local function store()
	ME.root.tsmAge = ME.root.tsmAge or { gaps = {} }
	ME.root.tsmAge.gaps = ME.root.tsmAge.gaps or {}
	return ME.root.tsmAge
end

-- A fingerprint of the TSM data that is loaded: the values of every herb
-- and ore that only the desktop app sets. nil without TSM or prices.
function Age.Signature()
	if not G("TSM_API") then return nil end
	local ids = {}
	for _, id in ipairs(ME.Herbs.ItemIDs()) do ids[#ids + 1] = id end
	for _, id in ipairs(ME.Mining.ItemIDs()) do ids[#ids + 1] = id end
	local parts, n = {}, 0
	for _, id in ipairs(ids) do
		for _, src in ipairs({ "dbmarket", "dbhistorical", "dbregionmarketavg" }) do
			local v = ME.Value.TSM(id, src)
			v = tonumber(ME.Plain(v))
			if v then n = n + 1 end
			parts[#parts + 1] = v and tostring(math.floor(v)) or "-"
		end
	end
	if n == 0 then return nil end
	return table.concat(parts, ",")
end

-- How often new data usually arrives (seconds), and whether that is from
-- your own logins (learned) or the starting guess.
function Age:Gap()
	local g = store().gaps
	if #g < 2 then return DEFAULT_GAP, false end
	local list = {}
	for i, v in ipairs(g) do list[i] = v end
	table.sort(list)
	local mid = list[math.floor((#list + 1) / 2)]
	return math.max(MIN_GAP, math.min(MAX_GAP, mid)), true
end

-- At login or reload: is the loaded data new since last time?
function Age:Check()
	local sig = self.Signature()
	if not sig then return nil end
	local s, now = store(), self.Now()
	if s.sig ~= sig then
		if s.changedAt and s.sig then
			local gap = now - s.changedAt
			if gap >= 600 then
				table.insert(s.gaps, gap)
				while #s.gaps > KEEP do table.remove(s.gaps, 1) end
			end
		end
		s.sig, s.changedAt, s.told = sig, now, nil
		return true
	end
	return false
end

-- How old the loaded data is at least (since it first showed up), and
-- whether newer data is probably waiting on your PC.
function Age:Age()
	local s = store()
	if not s.changedAt or not G("TSM_API") then return nil end
	local age = self.Now() - s.changedAt
	local gap, learned = self:Gap()
	return age, age > gap, gap, learned
end
function Age:Due()
	local _, due = self:Age()
	return due == true
end

local function hours(sec)
	if sec < 5400 then return ("%d min"):format(math.floor(sec / 60 + 0.5)) end
	return ("%.0f h"):format(sec / 3600)
end
Age.Hours = hours

-- A short note for the price tables (nil when there is nothing to say).
function Age:Note()
	local age, due = self:Age()
	if not age then return nil end
	if due then return ("TSM data loaded %s ago: newer is probably on your PC, /reload to load it"):format(hours(age)) end
	return nil
end

-- Says it once per loaded data, when it is due.
function Age:Tick()
	if db().remind == false then return end
	local s = store()
	if s.told or not self:Due() then return end
	if G("InCombatLockdown") and ME.Bool(InCombatLockdown()) then return end
	s.told = true
	local age, _, gap, learned = self:Age()
	local how = learned and ("new TSM data usually comes about every %s for you"):format(hours(gap))
		or ("guessing every %s until it has seen a few updates"):format(hours(gap))
	ME:Print(("TSM prices: the data in game first showed up %s ago (%s). If the TSM desktop app has downloaded since, |cff69ccf0/reload|r loads it. This is an estimate: the game cannot see the app's new file until you reload."):format(hours(age), how))
	local E = G("UIErrorsFrame")
	if E and E.AddMessage then pcall(E.AddMessage, E, "Newer TSM prices are probably waiting: /reload when convenient", 0.4, 0.85, 1) end
	ME:Fire("TSM_AGE_DUE", age)
end

-- /ce tsm
function Age:Report()
	local s = store()
	if not G("TSM_API") then ME:Print("TSM is not loaded, so there are no TSM prices to date.") return end
	if not s.changedAt then ME:Print("TSM prices: not dated yet (no herb or ore prices from TSM).") return end
	local age, due, gap, learned = self:Age()
	ME:Print(("TSM prices in game first showed up %s ago. New data %s. %s"):format(hours(age),
		learned and ("usually comes about every %s for you (%d updates seen)"):format(hours(gap), #s.gaps + 1) or ("is guessed at every %s until a few updates have been seen"):format(hours(gap)),
		due and "Newer data is probably on your PC: /reload to load it." or "Nothing newer is expected yet."))
end

function Age:OnLogin()
	-- TSM's data is ready a little after login.
	ME.After(8, function()
		ME.Call("TSM age check", function()
			Age:Check()
			if ME.Market and ME.Market.Refresh then
				pcall(ME.Market.Refresh, ME.Market, "herb")
				pcall(ME.Market.Refresh, ME.Market, "ore")
			end
		end)
	end)
	ME.NewTicker(300, function() ME.Call("TSM age reminder", function() Age:Tick() end) end)
end
