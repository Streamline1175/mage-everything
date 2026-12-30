-- Class Everything simulator: start-up, the frame loop and the bridge to
-- the page. The page (engine.js) calls SIM.* and reads what it returns.
local UI, W, B = SIMUI, SIMWORLD, SIMBLIZZ
local P = W.player
local ST = UI.state
local rawtype = SIMRAWTYPE or type
local SIM = {}
SIMAPI = SIM

---------------------------------------------------------------------------
-- Saved variables (kept by the page between reloads)
---------------------------------------------------------------------------
local function ser(v, depth, seen)
	local t = rawtype(v)
	if t == "string" then return string.format("%q", v) end
	if t == "number" then
		if v ~= v or v == math.huge or v == -math.huge then return "0" end
		if v == math.floor(v) and math.abs(v) < 2^53 then return string.format("%.0f", v) end
		return string.format("%.17g", v)
	end
	if t == "boolean" then return v and "true" or "false" end
	if t ~= "table" or UI.issecret(v) then return "nil" end
	if seen[v] or depth > 40 then return "nil" end
	seen[v] = true
	local parts = {}
	local n = #v
	for i = 1, n do parts[#parts + 1] = ser(v[i], depth + 1, seen) end
	for k, x in pairs(v) do
		local kt = rawtype(k)
		if not (kt == "number" and k >= 1 and k <= n and k == math.floor(k)) and (kt == "string" or kt == "number" or kt == "boolean") then
			local xs = ser(x, depth + 1, seen)
			if xs ~= "nil" then parts[#parts + 1] = "[" .. ser(k, depth + 1, seen) .. "]=" .. xs end
		end
	end
	seen[v] = nil
	return "{" .. table.concat(parts, ",") .. "}"
end
function SIM.SaveVariables() return "return " .. ser(rawget(_G, "ClassEverythingDB"), 0, {}) end

---------------------------------------------------------------------------
-- Start-up
---------------------------------------------------------------------------
-- opts: { files = { {name, source}, ... }, saved = "return {...}" or nil, scenario = key }
function SIM.Boot(opts)
	local sc = opts.scenario and SIMSCENARIOS.byKey[opts.scenario]
	W.resetPlayer(sc and sc.player or nil)
	SIMSCENARIOS.defaultBar()
	W.mode.secrets = opts.secrets or W.mode.secrets
	for name, on in pairs(opts.providers or { TSM = true }) do W.setProvider(name, on) end
	if sc and sc.zone then W.zone.name, W.zone.sub, W.zone.instance = sc.zone[1], sc.zone[2], sc.zone[3] end
	-- Saved variables first, as the client does.
	rawset(_G, "ClassEverythingDB", nil)
	if opts.saved and opts.saved ~= "" then
		local fn = loadstring(opts.saved)
		if fn then
			local ok, v = pcall(fn)
			if ok and rawtype(v) == "table" then rawset(_G, "ClassEverythingDB", v) end
		end
	end
	W.strictGlobals()
	SIMADDON_VERSION = opts.version
	local ns = {}
	SIM.ns = ns
	-- Files come as "Folder/File.lua". The core runs now; the folders that
	-- load on demand run when the add-on asks for them (C_AddOns.LoadAddOn).
	local loaded, core, parts = 0, 0, {}
	local function run(f)
		local folder = f[1]:match("^([^/]+)/")
		local chunk, err = loadstring(f[2], "@" .. f[1])
		if not chunk then
			UI.Violation("error", "syntax error: " .. tostring(err))
			SIMHOST_LOG("error", tostring(err))
		else
			local ok = UI.Call(chunk, folder, folder == "ClassEverything" and ns or {})
			if ok then loaded = loaded + 1 end
		end
	end
	for _, f in ipairs(opts.files) do
		local folder = f[1]:match("^([^/]+)/")
		if folder == "ClassEverything" then
			core = core + 1
			run(f)
		else
			parts[folder] = parts[folder] or {}
			table.insert(parts[folder], f)
		end
	end
	SIMHOST_LOG("sim", ("loaded %d/%d core files"):format(loaded, core))
	for folder, list in pairs(parts) do
		if not (sc and sc.missing and sc.missing[folder]) then
			W.addonsInstalled[folder] = sc and sc.off and sc.off[folder] and "off" or "demand"
			W.addonLoaders[folder] = function() for _, f in ipairs(list) do run(f) end SIMHOST_LOG("sim", "loaded " .. folder) end
		end
	end
	-- The old add-on's folder, which holds only its saved settings.
	if sc and sc.oldSaved then
		W.addonsInstalled.MageEverything = "demand"
		W.addonLoaders.MageEverything = function() rawset(_G, "MageEverythingDB", CopyTable(sc.oldSaved)) end
	end
	-- The addon reports its own errors through ME:Error; route them here.
	if rawtype(ns.Error) == "function" then
		local orig = ns.Error
		ns.Error = function(self, where, err, ...)
			UI.Violation("error", tostring(where) .. ": " .. tostring(err):match("^[^\n]*"), tostring(err))
			SIMHOST_LOG("error", tostring(where) .. ": " .. tostring(err))
			return orig(self, where, err, ...)
		end
	end
	-- No saved settings given: an existing install that has seen this
	-- version (the welcome window stays shut), unless the scenario is a
	-- first login.
	if rawget(_G, "ClassEverythingDB") == nil and not (sc and sc.fresh) then
		local flat = { seenVersion = rawtype(ns.version) == "string" and ns.version or nil }
		-- A scenario may start from settings saved earlier (as they are at login).
		for k, v in pairs(sc and sc.atLogin or {}) do flat[k] = CopyTable(v) end
		rawset(_G, "ClassEverythingDB", flat)
	end
	W.fire("ADDON_LOADED", "ClassEverything")
	W.fire("VARIABLES_LOADED")
	W.loggedIn = true
	-- Most scenarios look into every part, so they start with all of them;
	-- "lazy" ones (and free play) load as the game does.
	if ns.LoadPart and not (sc and sc.lazy) then
		for _, part in ipairs({ "Mage", "Gathering", "Windows" }) do ns:LoadPart(part) end
	end
	W.fire("SPELLS_CHANGED")
	W.fire("PLAYER_LOGIN")
	W.fire("PLAYER_ENTERING_WORLD", not opts.reload, opts.reload or false)
	W.fire("UPDATE_BINDINGS")
	W.fire("PLAYER_TALENT_UPDATE")
	W.fire("TRAIT_CONFIG_UPDATED", 77)
	W.fire("QUEST_LOG_UPDATE")
	W.fire("BAG_UPDATE_DELAYED")
	W.fire("PLAYER_MONEY")
	W.fire("UPDATE_EXHAUSTION")
	W.fire("ZONE_CHANGED_NEW_AREA")
	SIM.Tick(0.05)
	if sc then SIMSCENARIOS.start(sc) end
	return loaded
end

---------------------------------------------------------------------------
-- The frame loop
---------------------------------------------------------------------------
local driverClock = 0
function SIM.Tick(dt)
	dt = math.min(dt or 0.016, 0.25) * (W.mode.speed or 1)
	W.now = W.now + dt
	UI.RunTimers()
	W.tickUnits(dt)
	SIMSCENARIOS.tick()
	driverClock = driverClock + dt
	if driverClock > 0.2 then driverClock = 0; W.evalDrivers() end
	UI.UpdateAuraContainers()
	B.Update()
	UI.SyncScrollBars()
	UI.Update(dt)
end

-- Advances the clock in steps (for the test runner).
function SIM.Run(seconds, step)
	step = step or 0.05
	local t = 0
	while t < seconds do SIM.Tick(step); t = t + step end
end

function SIM.Draw() return UI.Draw() end

-- What the world looks like, for the page to paint behind the UI.
local US, RS = "\31", "\30"
function SIM.World()
	local out = {}
	local tgt = W.unit("target")
	for _, u in pairs(W.units) do
		if u.dist < 60 and math.cos(u.angle) > -0.2 then
			local x, y, f = W.project(u.dist, u.angle)
			out[#out + 1] = table.concat({ "U", u.guid, string.format("%.1f", x), string.format("%.1f", y), string.format("%.2f", f), u.name,
				u.hostile and 1 or 0, u.alive and 1 or 0, tgt == u and 1 or 0, u.kind or "mob", u.creature or "", u.lootable and 1 or 0,
				u.sheeped and 1 or 0, u.rooted and 1 or 0, u.cast and 1 or 0, u.elite and 1 or 0, u.size or 1, u.color or "",
				string.format("%.2f", u.hp / math.max(1, u.hpMax)), u.npc or 0, u.node or "" }, US)
		end
	end
	for i = #(W.floaters or {}), 1, -1 do
		local fl = W.floaters[i]
		local u = W.units[fl.guid]
		if W.now - fl.at > 1.4 or not u then table.remove(W.floaters, i)
		else
			local x, y, f = W.project(u.dist, u.angle)
			out[#out + 1] = table.concat({ "F", string.format("%.1f", x), string.format("%.1f", y - 2.6 * f - 40 - (W.now - fl.at) * 40), fl.text, fl.crit and 1 or 0, fl.school or "", string.format("%.2f", 1 - (W.now - fl.at) / 1.4) }, US)
		end
	end
	local z = W.zone
	out[#out + 1] = table.concat({ "Z", z.name, z.sub or "", z.instance and z.instance.type or "", P.combat and 1 or 0, P.alive and 1 or 0, P.moving and 1 or 0,
		P.onTaxi and 1 or 0, W.mode.secrets, string.format("%.1f", W.now - W.startedAt) }, US)
	return table.concat(out, RS)
end

function SIM.Chat(since)
	local out = {}
	for i = (since or 0) + 1, #UI.chat do
		local c = UI.chat[i]
		out[#out + 1] = table.concat({ c.text, string.format("%.2f,%.2f,%.2f", c.r, c.g, c.b) }, US)
	end
	return table.concat(out, RS), #UI.chat
end

---------------------------------------------------------------------------
-- Input from the page
---------------------------------------------------------------------------
function SIM.MouseMove(x, y)
	UI.MouseMove(x, y)
end
function SIM.MouseDown(button) W.withHardware(UI.MouseDown, button) end
function SIM.MouseUp(button) W.withHardware(UI.MouseUp, button) end
function SIM.Wheel(d) UI.Wheel(d) end
function SIM.OverUI(x, y)
	UI.NewPass()
	return UI.hitTest(x, UI.H - y) ~= nil
end
function SIM.Mods(shift, ctrl, alt) SIMHOST_KEYS.shift, SIMHOST_KEYS.ctrl, SIMHOST_KEYS.alt = shift, ctrl, alt end
-- Keys: edit boxes first, then key bindings (action bar, Tab, Escape).
function SIM.Key(key, char)
	if UI.Key(key, char) then return true end
	if UI.focus then return true end
	if W.pressOverride(key) then return true end
	for i, k in ipairs(SIMBLIZZ.KEYS) do
		if key == k then W.withHardware(SIMBLIZZ.UseAction, SIMBLIZZ.first() + i - 1) return true end
	end
	if key == "TAB" then SIM.TargetNearest() return true end
	if key == "ESCAPE" then
		if W.unit("target") then W.target(nil) return true end
	end
	return false
end
function SIM.TargetNearest()
	local best
	for _, u in pairs(W.units) do
		if u.alive and u.hostile and u.dist < 41 and (not best or u.dist < best.dist) and u ~= W.unit("target") then best = u end
	end
	if not best then for _, u in pairs(W.units) do if u.alive and u.hostile and u.dist < 41 then best = u end end end
	if best then W.target(best) end
end
-- Clicking a creature in the world: left targets, right interacts.
function SIM.WorldClick(guid, button)
	local u = W.units[guid]
	if not u then return end
	if button == "LeftButton" then W.target(u) return end
	W.target(u)
	if not u.alive and u.lootable then
		if u.dist > 5 then u.dist = 4 end
		W.withHardware(W.openLoot, u)
		SIMBLIZZ.ShowLoot()
		return
	end
	if u.node then
		W.withHardware(SIMSCENARIOS.gather, u)
		return
	end
	if not u.hostile and (u.quests or u.vendor or u.taxi or u.options) then
		if u.dist > 5 then u.dist = 4.5 end
		W.openNPC({ name = u.name, quests = u.quests, vendor = u.vendor, taxi = u.taxi, style = u.style, text = u.text, options = u.options })
		return
	end
	if u.hostile and u.alive then
		local id = W.highest("Fireball") or W.highest("Frostbolt")
		if id then W.cast(id) end
	end
end
function SIM.Hover(guid)
	W.setMouseover(guid and W.units[guid] or nil)
end
function SIM.SetMoving(on, dir)
	if on and not P.moving then P.moving = true; P.movingDir = dir or 1; W.fire("PLAYER_STARTED_MOVING")
	elseif not on and P.moving then P.moving = false; W.fire("PLAYER_STOPPED_MOVING") end
end
function SIM.Turn(rad)
	for _, u in pairs(W.units) do u.angle = u.angle - rad end
	P.facing = (P.facing + rad) % (2 * math.pi)
end

-- Slash commands typed in the page's chat box.
function SIM.Slash(text)
	text = tostring(text or "")
	UI.chatAdd("> " .. text, 0.7, 0.7, 0.7)
	local cmd, rest = text:match("^/(%S+)%s*(.-)$")
	if not cmd then
		if text ~= "" then A_SAY = text; SendChatMessage(text, "SAY") end
		return
	end
	cmd = cmd:lower()
	if cmd == "reload" or cmd == "rl" then if SIMHOST and SIMHOST.reload then SIMHOST.reload() end return end
	if cmd == "cast" then W.cast(rest) return end
	if cmd == "target" or cmd == "tar" then for _, u in pairs(W.units) do if u.name:lower():find(rest:lower(), 1, true) then W.target(u) return end end return end
	for name, fn in pairs(SlashCmdList or {}) do
		for i = 1, 9 do
			local s = rawget(_G, "SLASH_" .. name .. i)
			if not s then break end
			if s:lower() == "/" .. cmd then UI.Call(fn, rest, DEFAULT_CHAT_FRAME) return end
		end
	end
	UI.chatAdd("Type '/help' for a listing of a few commands.", 1, 1, 0)
end

---------------------------------------------------------------------------
-- Inspection, for the checks and the test runner
---------------------------------------------------------------------------
function SIM.Findings()
	local out = {}
	for _, f in ipairs(UI.findings) do
		out[#out + 1] = table.concat({ f.kind, f.text, f.count, string.format("%.1f", f.at - W.startedAt), (f.detail or ""):gsub("[\30\31]", "") }, US)
	end
	return table.concat(out, RS)
end
function SIM.ClearFindings()
	for i = #UI.findings, 1, -1 do UI.findings[i] = nil end
	UI.ResetFindingKeys()
end
function SIM.State()
	local q = {}
	for qid in pairs(P.quests) do q[#q + 1] = W.questDB[qid] and W.questDB[qid].title or tostring(qid) end
	table.sort(q)
	return table.concat({ "level=" .. P.level, "xp=" .. P.xp, "hp=" .. math.floor(P.hp) .. "/" .. P.hpMax, "mana=" .. math.floor(P.mana) .. "/" .. P.manaMax,
		"money=" .. P.money, "combat=" .. tostring(P.combat), "quests=" .. table.concat(q, "|"), "free=" .. W.freeSlots(), "zone=" .. W.zone.name,
		"target=" .. tostring(W.unit("target") and W.unit("target").name), "secrets=" .. W.mode.secrets }, "\n")
end
-- Runs Lua typed into the page's console (in the addon's world).
function SIM.Eval(code)
	local fn, err = loadstring("return " .. code, "=console")
	if not fn then fn, err = loadstring(code, "=console") end
	if not fn then return "syntax error: " .. tostring(err) end
	local ok, a, b, c = pcall(fn)
	if not ok then return "error: " .. tostring(a) end
	local function show(v)
		if UI.issecret(v) then return "<secret " .. tostring(UI.reveal(v)) .. ">" end
		if rawtype(v) == "table" then
			if ST[v] then return UI.Name(v) end
			local parts, n = {}, 0
			for k, x in pairs(v) do n = n + 1 if n > 12 then parts[#parts + 1] = "..." break end parts[#parts + 1] = tostring(k) .. "=" .. tostring(UI.reveal(x)) end
			return "{" .. table.concat(parts, ", ") .. "}"
		end
		return tostring(v)
	end
	return show(a) .. (b ~= nil and (", " .. show(b)) or "") .. (c ~= nil and (", " .. show(c)) or "")
end
-- Scenario list for the page: key, name, group, description.
function SIM.Scenarios()
	local out = {}
	for _, sc in ipairs(SIMSCENARIOS.list) do
		out[#out + 1] = table.concat({ sc.key, sc.name, sc.group or "", (sc.desc or ""):gsub("[\30\31]", "") }, US)
	end
	return table.concat(out, RS)
end
-- Results so far: ok (1/0), text; plus whether the script is still running.
function SIM.Results()
	local out = {}
	for _, r in ipairs(SIMSCENARIOS.results or {}) do out[#out + 1] = (r.ok and "1" or "0") .. US .. r.text end
	return table.concat(out, RS), SIMSCENARIOS.busy() and true or false
end
function SIM.Checks() return SIMCHECKS.Text() end
function SIM.SetSecrets(mode) W.mode.secrets = mode; SIMHOST_LOG("sim", "secret rules: " .. mode) end
function SIM.SetSpeed(s) W.mode.speed = s end
function SIM.SetProvider(name, on) W.setProvider(name, on) end
function SIM.FrameAt(x, y)
	UI.NewPass()
	local list = UI.VisibleFrames()
	local yy = UI.H - y
	for i = #list, 1, -1 do
		local st = list[i]
		local r = UI.resolve(st)
		if r and x >= r[1] and x <= r[3] and yy >= r[2] and yy <= r[4] and UI.EffAlpha(st) > 0.01 and st.obj ~= UIParent and st.obj ~= WorldFrame then
			return UI.Name(st.obj) .. string.format("  [%d x %d at %d,%d]  %s/%d", r[3] - r[1], r[4] - r[2], r[1], UI.H - r[4], st.strata or "", st.level or 0)
		end
	end
	return ""
end
-- Rectangle of a frame by global name (for the runner's screenshots).
function SIM.RectOf(name)
	local f = rawget(_G, name)
	if not f or not ST[f] then return "" end
	UI.NewPass()
	local r = UI.resolve(ST[f])
	if not r then return "" end
	return string.format("%d,%d,%d,%d", r[1], UI.H - r[4], r[3] - r[1], r[4] - r[2])
end
-- Clicks a frame by name (the runner drives the UI with these).
function SIM.ClickFrame(name, button)
	local f = rawget(_G, name)
	if not f or not ST[f] then return false end
	UI.NewPass()
	local r = UI.resolve(ST[f])
	if not r then return false end
	UI.MouseMove((r[1] + r[3]) / 2, UI.H - (r[2] + r[4]) / 2)
	SIM.MouseDown(button or "LeftButton")
	SIM.MouseUp(button or "LeftButton")
	return true
end

return SIM
