-- ClassEverything: Lua error log.
--
-- Catches the add-on's own errors with where they came from, so they can be
-- copied out and fixed:
--   * errors in its event handlers and messages (already kept from breaking
--     anything; now kept with the call stack),
--   * errors anywhere else in its code (timers, frame scripts, clicks) via
--     the game's error handler, which still shows them as before (and still
--     reaches BugSack / BugGrabber),
--   * actions the game blocked or forbade for it (often what goes wrong when
--     a fight starts).
-- Each distinct error is kept once with how often it happened, first and
-- last time, in or out of combat, the stack and the locals. /ce errors
-- opens them in a copy window; /ce errors clear empties the log. The log
-- is saved, so it survives a /reload (up to 60 distinct errors).
local ADDON, ME = ...
local Errors = ME:NewModule("Errors")

local function G(name) return rawget(_G, name) end
local MAX = 60
local session = { list = {}, byKey = {}, total = 0 } -- until the saved log is loaded
local told = false

local function store()
	if ME.root then
		ME.root.errors = ME.root.errors or { list = {} }
		return ME.root.errors
	end
	return session
end

local function clip(s, n)
	s = tostring(s or "")
	if #s > n then s = s:sub(1, n) .. "\n  ...(cut)" end
	return s
end

local function inCombat()
	local f = G("InCombatLockdown")
	local ok, v = pcall(f or function() return false end)
	return ok and v == true
end

-- Lines of the stack that are not this file's catching code.
local function trimStack(stack)
	local out = {}
	for line in tostring(stack or ""):gmatch("[^\n]+") do
		if not line:find("Errors%.lua") then out[#out + 1] = line end
	end
	return table.concat(out, "\n")
end

-- Whether a message or stack is the add-on's own. The catching code's own
-- lines (this file) are left out first: they are on every stack the game's
-- error handler sees, which made other add-ons' errors look like ours.
-- The same goes for a message that names this file: the game's "script ran
-- too long" lands on whatever line is running, and when another add-on has
-- used the time up and then reports its error, that line is this handler.
-- Such a message is ours only if the rest of the stack is, or if no other
-- add-on is on the stack at all.
local function ours(msg, stack)
	local pat = "AddOns[\\/]" .. ADDON .. "[_%a]*[\\/]" -- the core and its parts
	local rest = trimStack(stack)
	if rest:find(pat) then return true end
	msg = tostring(msg)
	if not msg:find(pat) then return false end
	if not msg:find(pat .. "Errors%.lua") then return true end
	return not rest:find("AddOns[\\/]")
end
Errors.Ours = ours

-- Records one error: where (event, message or "game"), the message, stack, locals.
function Errors:Record(where, msg, stack, locals, kind)
	local s = store()
	s.list = s.list or {}
	msg = tostring(msg)
	-- Same error, same place: counted, not repeated.
	local key = tostring(where) .. "|" .. msg:gsub("%s+$", "")
	local e
	for _, x in ipairs(s.list) do if x.key == key then e = x break end end
	local now = time()
	local combat = inCombat()
	if e then
		e.count = e.count + 1
		e.last = now
		if combat then e.combat = (e.combat or 0) + 1 end
		if (not e.stack or e.stack == "") and stack then e.stack = clip(trimStack(stack), 2500) end
	else
		e = { key = key, where = tostring(where), msg = clip(msg, 600), stack = clip(trimStack(stack), 2500), locals = locals and clip(locals, 1500) or nil,
			count = 1, first = now, last = now, combat = combat and 1 or 0, kind = kind or "error",
			version = ME.version, zone = G("GetZoneText") and tostring(ME.Try(GetZoneText) or "") or "" }
		table.insert(s.list, 1, e)
		while #s.list > MAX do table.remove(s.list) end
	end
	s.total = (s.total or 0) + 1
	session.seen = (session.seen or 0) + 1
	if not told and ME.Print and ME.db then
		told = true
		pcall(ME.Print, ME, ("Caught an error%s (logged, nothing else is affected). Type |cff69ccf0/ce errors|r to copy the log."):format(combat and " in combat" or ""))
	end
	return e
end

---------------------------------------------------------------------------
-- Catching
---------------------------------------------------------------------------
-- The stack where an error happened, for the wrapped handlers.
local caughtStack, caughtLocals
local function handler(err)
	caughtStack = G("debugstack") and debugstack(2, 30, 10) or ""
	caughtLocals = G("debuglocals") and ME.Try(debuglocals, 2) or nil
	return err
end
-- WoW's xpcall passes arguments on (plain Lua 5.1 does not).
local xpArgs = select(2, xpcall(function(a) return a end, function() end, true)) == true

-- Calls fn(...) like pcall, keeping the stack of an error for the log.
function ME.SafeCall(where, fn, ...)
	if xpArgs then
		caughtStack, caughtLocals = nil, nil
		local ok, err = xpcall(fn, handler, ...)
		if not ok then Errors:Record(where, err, caughtStack, caughtLocals) end
		return ok, err
	end
	local ok, err = pcall(fn, ...)
	if not ok then Errors:Record(where, err, G("debugstack") and debugstack(2) or nil) end
	return ok, err
end

-- The game's error handler: the add-on's errors are logged, and every error
-- still goes on to whatever showed it before.
local previous
local function onGameError(msg, ...)
	local ok = pcall(function()
		local stack = G("debugstack") and debugstack(3, 30, 10) or ""
		if ours(msg, stack) then
			Errors:Record("game", msg, stack, G("debuglocals") and ME.Try(debuglocals, 4) or nil)
		end
	end)
	-- Guarded: with the script's time already used up by whoever raised the
	-- error, the call itself can fail, and that must not become a new error.
	if previous then
		local shown, r = pcall(previous, msg, ...)
		if shown then return r end
	end
	return ok
end
Errors.OnGameError = onGameError
local function hookHandler()
	local get, set = G("geterrorhandler"), G("seterrorhandler")
	if not (get and set) then return false end
	local cur = get()
	if cur == onGameError then return true end
	previous = cur
	return pcall(set, onGameError)
end
hookHandler()

---------------------------------------------------------------------------
-- The log as text
---------------------------------------------------------------------------
local function when(t) return (G("date") and date("%m-%d %H:%M:%S", t)) or tostring(t) end

local function addonList()
	local C = G("C_AddOns")
	local num = (C and C.GetNumAddOns) or G("GetNumAddOns")
	local info = (C and C.GetAddOnInfo) or G("GetAddOnInfo")
	local loaded = (C and C.IsAddOnLoaded) or G("IsAddOnLoaded")
	if not (num and info and loaded) then return "?" end
	local out = {}
	for i = 1, (ME.Try(num) or 0) do
		local name = ME.Try(info, i)
		if name and ME.Try(loaded, i) then out[#out + 1] = name end
	end
	table.sort(out)
	return #out .. ": " .. table.concat(out, ", ")
end

function Errors:Text()
	local s = store()
	local list = s.list or {}
	-- ("a and f()" would keep only f's first value.)
	local _, build, _, iface
	if G("GetBuildInfo") then _, build, _, iface = GetBuildInfo() end
	local lines = {
		("Class Everything %s error log - client %s (%s) - %s"):format(ME.version, tostring(build), tostring(iface), when(time())),
		("%d distinct error(s), %d in all, %d this session. In combat now: %s."):format(#list, s.total or 0, session.seen or 0, inCombat() and "yes" or "no"),
		"Add-ons loaded " .. addonList(),
		"",
	}
	if #list == 0 then lines[#lines + 1] = "No errors logged. If you see errors, they may come from another add-on (BugSack names the add-on)." end
	for i, e in ipairs(list) do
		lines[#lines + 1] = ("#%d  x%d  %s  (%d in combat)  first %s, last %s  [%s, v%s, %s]"):format(i, e.count, e.kind == "blocked" and "BLOCKED ACTION" or "error",
			e.combat or 0, when(e.first), when(e.last), e.where, tostring(e.version), e.zone ~= "" and e.zone or "?")
		lines[#lines + 1] = "  " .. tostring(e.msg)
		if e.stack and e.stack ~= "" then
			lines[#lines + 1] = "  stack:"
			for l in e.stack:gmatch("[^\n]+") do lines[#lines + 1] = "    " .. l end
		end
		if e.locals and e.locals ~= "" then
			lines[#lines + 1] = "  locals:"
			for l in e.locals:gmatch("[^\n]+") do lines[#lines + 1] = "    " .. l end
		end
		lines[#lines + 1] = ""
	end
	return table.concat(lines, "\n")
end

function Errors:Show()
	ME:Open("Options", "ShowCopy", self:Text())
end

-- Empties the log; returns a function that puts it back (for Undo).
function Errors:Clear()
	local s = store()
	local list, total, seen = s.list, s.total, session.seen
	s.list, s.total = {}, 0
	session.seen = 0
	told = false
	ME:Print("Error log cleared.")
	return function()
		local now = store()
		-- Anything caught since the clear stays, ahead of the old entries.
		for _, e in ipairs(list or {}) do now.list[#now.list + 1] = e end
		while #now.list > MAX do table.remove(now.list) end
		now.total = (now.total or 0) + (total or 0)
		session.seen = (session.seen or 0) + (seen or 0)
	end
end

function Errors:Count()
	local s = store()
	return #(s.list or {}), session.seen or 0
end

-- Other add-ons' errors that older versions logged as ours go.
function Errors:Prune()
	local s = store()
	s.list = s.list or {}
	for i = #s.list, 1, -1 do
		local e = s.list[i]
		if type(e) ~= "table" or (e.where == "game" and not ours(e.msg, e.stack)) then
			if type(e) == "table" then s.total = math.max(0, (s.total or 0) - (tonumber(e.count) or 0)) end
			table.remove(s.list, i)
		end
	end
end

function Errors:OnLogin()
	-- Errors from before the saved log was loaded join it.
	local s = store()
	s.list = s.list or {}
	for i = #session.list, 1, -1 do table.insert(s.list, 1, session.list[i]) end
	Errors:Prune()
	s.total = (s.total or 0) + (session.total or 0)
	session.list, session.total = {}, 0
	while #s.list > MAX do table.remove(s.list) end
	-- Another add-on may have taken the handler over since load.
	hookHandler()
	ME.After(5, hookHandler)
	-- BugGrabber keeps the handler to itself: listen to it instead.
	local BG = G("BugGrabber")
	if type(BG) == "table" and BG.RegisterCallback then
		pcall(BG.RegisterCallback, Errors, "BugGrabber_BugGrabbed", function(_, e)
			if type(e) == "table" and ours(e.message, e.stack) then Errors:Record("game", e.message, e.stack, e.locals) end
		end)
	end
	-- Actions the game blocked for this add-on.
	local function blocked(kind)
		return function(addon, func)
			if addon ~= ADDON and not (type(addon) == "string" and addon:find("^" .. ADDON .. "_%a+$")) then return end
			if ME.Range and ME.Range.OnBlocked and ME.Range.OnBlocked(func) then return end -- expected: see Range.lua
			Errors:Record(kind, ("the game %s %s while %s"):format(kind == "ADDON_ACTION_FORBIDDEN" and "forbade" or "blocked", tostring(func),
				inCombat() and "in combat" or "out of combat"), G("debugstack") and debugstack(2, 20, 5) or nil, nil, "blocked")
		end
	end
	ME:On("ADDON_ACTION_BLOCKED", blocked("ADDON_ACTION_BLOCKED"))
	ME:On("ADDON_ACTION_FORBIDDEN", blocked("ADDON_ACTION_FORBIDDEN"))
end
