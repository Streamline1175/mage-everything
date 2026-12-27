-- ClassEverything: the keys of the action bars, for Bar swap.
--
-- "Set my keys" in the Bar swap window gives every spot of a bar the main
-- bar's key with Shift, Ctrl or Alt held: Shift + 1 to 12 on Bar 2, Ctrl +
-- 1 to 12 on Bar 3, Alt + 1 to 12 on Bar 4, or another order picked there.
-- This file works that out, sets it and takes it back. Nothing here runs by
-- itself: Bar swap shows the plan, sets the keys when you press Apply (never
-- in combat), and gives every key back with its Undo.
--
-- What the keys did before is named in the window first (the game's own
-- defaults: Shift + 1 to 6 turns the page of the main bar, Ctrl + 1 to 10
-- are pet buttons). Alt is the game's self-cast key as well: held down, a
-- spell goes on you and not on your target ("Invalid target" for an attack),
-- so that is switched off when a bar gets Alt.
local ME = ClassEverything
local BK = ME:NewModule("BarKeys")

local function G(name) return rawget(_G, name) end

---------------------------------------------------------------------------
-- Keys
---------------------------------------------------------------------------
-- Spots 1 to 12 as a mouse with twelve thumb buttons (a Razer Naga) sends
-- them: 1..9, 0, - and = (or the number pad's keys).
local STANDARD = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "=" }
local PAD = { NUMPAD1 = 1, NUMPAD2 = 2, NUMPAD3 = 3, NUMPAD4 = 4, NUMPAD5 = 5, NUMPAD6 = 6, NUMPAD7 = 7, NUMPAD8 = 8, NUMPAD9 = 9, NUMPAD0 = 10,
	NUMPADMINUS = 11, NUMPADPLUS = 12 }
for i, k in ipairs(STANDARD) do PAD[k] = i end
local MODS = { [""] = 0, CTRL = 12, SHIFT = 24, ALT = 36 }

-- "CTRL-SHIFT-3" -> "CTRL-SHIFT", "3"
local function split(key)
	local mods, base = {}, key
	for _, m in ipairs({ "ALT", "CTRL", "SHIFT", "META" }) do
		if base:find(m .. "-", 1, true) then mods[#mods + 1] = m base = base:gsub(m .. "%-", "", 1) end
	end
	return table.concat(mods, "-"), base
end

-- How easy a key is to press, lowest first: 1 to 12, then with Ctrl, Shift
-- and Alt, then every other key. Nil for no key.
function BK.Ease(key)
	if type(key) ~= "string" or key == "" then return nil end
	local mods, base = split(key)
	local n, add = PAD[base], MODS[mods]
	-- The number pad a hair after the number row, so ties never flip.
	if n and add then return n + add + (base:find("^NUMPAD") and 0.5 or 0) end
	return 100 + (add or 48)
end

-- Every key of a command in the game's order (its button shows the first).
local function keysOf(cmd)
	local got, out = { pcall(GetBindingKey, cmd) }, {}
	if got[1] then
		for i = 2, #got do
			local k = ME.Plain(got[i])
			if type(k) == "string" and k ~= "" then out[#out + 1] = k end
		end
	end
	return out
end
BK.Keys = keysOf

-- What a key does now, or nil.
local function actionOf(key)
	local a = ME.Plain((ME.Try(G("GetBindingAction"), key)))
	return type(a) == "string" and a ~= "" and a or nil
end

local function same(a, b)
	if #a ~= #b then return false end
	for i = 1, #a do if a[i] ~= b[i] then return false end end
	return true
end

---------------------------------------------------------------------------
-- Which bar gets which key held
---------------------------------------------------------------------------
-- First slot of the bar -> the key to hold (false: its keys stay as they are).
local DEFAULT = { [61] = "SHIFT", [49] = "CTRL", [25] = "ALT" }
local NEXT = { SHIFT = "CTRL", CTRL = "ALT", ALT = "SHIFT" }
BK.WORDS = { SHIFT = "Shift", CTRL = "Ctrl", ALT = "Alt" }

local function choice()
	local r = ME.BarSwap.Record()
	if type(r.mods) ~= "table" then r.mods = CopyTable(DEFAULT) end
	return r.mods
end
function BK:Mod(first) return choice()[first] or nil end

-- The bar that had this one takes over what the changed bar had.
function BK:SetMod(first, mod)
	local c = choice()
	if mod then
		for bar, m in pairs(c) do if m == mod and bar ~= first then c[bar] = c[first] or false end end
	end
	c[first] = mod or false
end

-- The next one in turn; a bar without one gets the first that is free.
function BK:Turn(first)
	local c = choice()
	local to = c[first] and NEXT[c[first]]
	if not to then
		local taken = {}
		for _, m in pairs(c) do if m then taken[m] = true end end
		to = not taken.SHIFT and "SHIFT" or not taken.CTRL and "CTRL" or not taken.ALT and "ALT" or "SHIFT"
	end
	self:SetMod(first, to)
end

---------------------------------------------------------------------------
-- The plan
---------------------------------------------------------------------------
local function drop(list, key)
	for i = #list, 1, -1 do if list[i] == key then table.remove(list, i) end end
end

-- The plain keys of each spot, from the main bar: the number row first. A
-- spot whose button has none gets its standard key, on the main bar as well
-- when that key is free (second result: spot -> key).
local function spots()
	local base, taken, add = {}, {}, {}
	for i = 1, 12 do
		local pad, other = {}, nil
		for _, k in ipairs(keysOf("ACTIONBUTTON" .. i)) do
			local mods, b = split(k)
			if mods == "" and PAD[b] then pad[#pad + 1] = b elseif mods == "" then other = other or b end
		end
		table.sort(pad, function(a, b) return BK.Ease(a) < BK.Ease(b) end)
		if #pad == 0 and other then pad[1] = other end
		for _, k in ipairs(pad) do taken[k] = true end
		base[i] = pad
	end
	for i = 1, 12 do
		if #base[i] == 0 then
			local k = not taken[STANDARD[i]] and STANDARD[i] or nil
			for _, s in ipairs(STANDARD) do if not k and not taken[s] then k = s end end
			if k then
				base[i][1], taken[k] = k, true
				if i <= ME.BarSize(1) and not actionOf(k) then add[i] = k end
			end
		end
	end
	return base, add
end

-- What "Set my keys" would do; changes nothing.
--   after    command -> its keys afterwards, for every command it touches
--   lists    the same, only where that is a change
--   buttons  how many buttons get another key
--   bars     { { first, mod }, ... } it sets; off: bars that would be, but are off
--   taken    commands that end up without a key
--   self     the key held for self-cast, when a bar needs it; focus: the same
--   any      is there anything to do
function BK:Plan()
	local p = { after = {}, lists = {}, buttons = 0, bars = {}, off = {}, taken = {} }
	local owner, want, order = {}, {}, {} -- key -> command; command -> new keys; commands in order
	local function give(cmd, key)
		if owner[key] then return end
		owner[key] = cmd
		if not want[cmd] then want[cmd] = {} order[#order + 1] = cmd end
		table.insert(want[cmd], key)
	end
	local base, add = spots()
	local held = {}
	for _, bar in ipairs(ME.ActionBars) do
		local first, prefix = bar[1], bar[2]
		if first == 1 then
			for i = 1, 12 do if add[i] then give(prefix .. i, add[i]) end end
		else
			local mod, n = self:Mod(first), ME.BarSize(first)
			if mod and n == 0 then p.off[#p.off + 1] = first
			elseif mod then
				p.bars[#p.bars + 1] = { first = first, mod = mod }
				held[mod] = true
				for i = 1, n do for _, k in ipairs(base[i]) do give(prefix .. i, mod .. "-" .. k) end end
			end
		end
	end
	local function now(cmd)
		p.after[cmd] = p.after[cmd] or keysOf(cmd)
		return p.after[cmd]
	end
	-- Who has those keys at the moment loses them...
	for key, cmd in pairs(owner) do
		local a = actionOf(key)
		if a and a ~= cmd then drop(now(a), key) end
	end
	-- ...and each button gets its new one first, its other keys behind it.
	for _, cmd in ipairs(order) do
		local list = CopyTable(want[cmd])
		for _, k in ipairs(now(cmd)) do if owner[k] ~= cmd then list[#list + 1] = k end end
		p.after[cmd] = list
	end
	for cmd, list in pairs(p.after) do
		if not same(list, keysOf(cmd)) then
			p.lists[cmd] = list
			if want[cmd] then p.buttons = p.buttons + 1
			elseif #list == 0 then p.taken[#p.taken + 1] = cmd end
		end
	end
	local function modifier(what) return ME.Plain((ME.Try(G("GetModifiedClick"), what))) end
	local hold, focus = modifier("SELFCAST"), modifier("FOCUSCAST")
	if held[hold] and G("SetModifiedClick") then p.self = hold end
	if held[focus] then p.focus = focus end
	p.shared = ME.Plain((ME.Try(G("GetCurrentBindingSet")))) ~= 2
	p.any = next(p.lists) ~= nil or p.self ~= nil
	return p
end

---------------------------------------------------------------------------
-- Setting them, and back
---------------------------------------------------------------------------
-- Gives each command exactly these keys. The game lists a command's keys in
-- the order they were set, so all of them are cleared first.
local function write(lists)
	for cmd in pairs(lists) do
		for _, k in ipairs(keysOf(cmd)) do pcall(SetBinding, k) end
	end
	for cmd, list in pairs(lists) do
		for _, k in ipairs(list) do pcall(SetBinding, k, cmd) end
	end
end
local function save()
	local set = ME.Plain((ME.Try(G("GetCurrentBindingSet"))))
	pcall(G("SaveBindings"), set == 2 and 2 or 1)
end

-- Sets what Plan() worked out. rec is what Undo needs, kept by Bar swap:
-- { was = { command = keys }, now = { ... }, self }. After a second Apply it
-- still holds the oldest keys. Returns it, and how many keys did not take.
function BK:Apply(p, rec)
	if InCombatLockdown() or not p.any then return rec, 0 end
	rec = rec or { was = {}, now = {} }
	for cmd in pairs(p.lists) do
		local cur = keysOf(cmd)
		if not (rec.now[cmd] and same(rec.now[cmd], cur)) then rec.was[cmd] = cur end
	end
	write(p.lists)
	if p.self then
		rec.self = rec.self or p.self
		pcall(G("SetModifiedClick"), "SELFCAST", "NONE")
	end
	save()
	local bad = 0
	for cmd, list in pairs(p.lists) do
		for _, k in ipairs(list) do if actionOf(k) ~= cmd then bad = bad + 1 end end
		rec.now[cmd] = keysOf(cmd)
	end
	return rec, bad
end

-- Gives every key back. What you have changed since stays as you set it;
-- returns how many commands that were.
function BK:Undo(rec)
	if InCombatLockdown() then return 0 end
	local lists, kept = {}, 0
	for cmd, now in pairs(rec.now) do
		if same(keysOf(cmd), now) then lists[cmd] = rec.was[cmd] or {} else kept = kept + 1 end
	end
	for cmd, list in pairs(lists) do
		local back = {}
		for _, k in ipairs(list) do
			local a = actionOf(k)
			if not a or a == cmd or lists[a] then back[#back + 1] = k end
		end
		lists[cmd] = back
	end
	write(lists)
	if rec.self and ME.Plain((ME.Try(G("GetModifiedClick"), "SELFCAST"))) == "NONE" then pcall(G("SetModifiedClick"), "SELFCAST", rec.self) end
	save()
	return kept
end

---------------------------------------------------------------------------
-- In words
---------------------------------------------------------------------------
local function nameOf(cmd)
	local n = ME.Plain((ME.Try(G("GetBindingName"), cmd)))
	if type(n) ~= "string" or n == "" or n == cmd then n = G("BINDING_NAME_" .. cmd) end
	return type(n) == "string" and n or cmd
end

-- "Action Page 1-6, Master Volume Up, Pet Action Button 1-10"
function BK.Names(cmds)
	local stems, out = {}, {}
	for _, cmd in ipairs(cmds) do
		local name = nameOf(cmd)
		local stem, n = name:match("^(.-)%s*(%d+)$")
		stem = stem or name
		if not stems[stem] then stems[stem] = {} out[#out + 1] = stem end
		if n then table.insert(stems[stem], tonumber(n)) end
	end
	table.sort(out)
	for i, stem in ipairs(out) do
		local l, runs = stems[stem], {}
		table.sort(l)
		for _, n in ipairs(l) do
			local r = runs[#runs]
			if r and n == r[2] + 1 then r[2] = n else runs[#runs + 1] = { n, n } end
		end
		for j, r in ipairs(runs) do runs[j] = r[1] == r[2] and tostring(r[1]) or r[1] .. "-" .. r[2] end
		if #runs > 0 then out[i] = stem .. " " .. table.concat(runs, ", ") end
	end
	return table.concat(out, ", ")
end

-- The lines under the preview. label(first) names a bar.
function BK:Lines(p, label)
	local lines, sets = {}, {}
	for _, b in ipairs(p.bars) do sets[#sets + 1] = ("%s + 1-12 on %s"):format(self.WORDS[b.mod], label(b.first)) end
	if #sets > 0 then
		lines[1] = ("|cff69ccf0Keys:|r %s%s."):format(table.concat(sets, ", "), next(p.lists) and "" or " (set already)")
			.. (next(p.lists) and p.shared and " They count for all your characters." or "")
	else lines[1] = "|cff69ccf0Keys:|r none of the bars you see gets new ones. Click a name on the left to give a bar Shift, Ctrl or Alt." end
	if #p.taken > 0 then lines[#lines + 1] = "|cffffd100Lose their key:|r " .. self.Names(p.taken) .. "." end
	if p.self then
		local C = G("C_CVar")
		local auto = ME.Bool((ME.Try(type(C) == "table" and C.GetCVarBool or G("GetCVarBool"), "autoSelfCast")))
		lines[#lines + 1] = ("|cffffd100%s is also the game's self-cast key.|r That is switched off, or a spell on %s + a key would go on you, not on your target.%s"):format(
			self.WORDS[p.self], self.WORDS[p.self], auto and " Buffs still go on you when you have no friendly target." or "")
	end
	if p.focus then
		lines[#lines + 1] = ("|cffffd100%s is your focus-cast key too|r (the game's options, Combat): with it held, a spell goes on your focus."):format(self.WORDS[p.focus])
	end
	return lines
end
