-- ClassEverything: profiles and settings export / import.
-- Each character has a profile (Core.lua picks it); profiles can be shared,
-- copied, created and deleted here (the Profiles tab and /ce profile).
-- Export writes this profile as compact text to copy; import reads such
-- text back without running it: it is parsed by hand, and only settings
-- the add-on knows, of the right type, are taken.
local ME = ClassEverything local ADDON = ME.name
local Profiles = ME:NewModule("Profiles")

local PREFIX = "ClassEverything1:"

---------------------------------------------------------------------------
-- Writing a table as text
---------------------------------------------------------------------------
local function quote(str)
	return '"' .. str:gsub('[%c"\\]', function(c)
		if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" end
		return ("\\%03d"):format(c:byte())
	end) .. '"'
end

local function write(v, out, depth)
	local t = type(v)
	if t == "number" then
		if v ~= v or v == math.huge or v == -math.huge then out[#out + 1] = "0"
		elseif v == math.floor(v) and math.abs(v) < 1e15 then out[#out + 1] = ("%d"):format(v)
		else out[#out + 1] = ("%.10g"):format(v) end
	elseif t == "string" then out[#out + 1] = quote(v)
	elseif t == "boolean" then out[#out + 1] = v and "true" or "false"
	elseif t == "table" and depth < 8 then
		out[#out + 1] = "{"
		local n = #v
		local first = true
		local function sep() if first then first = false else out[#out + 1] = "," end end
		for i = 1, n do sep() write(v[i], out, depth + 1) end
		local keys = {}
		for k in pairs(v) do
			if not (type(k) == "number" and k >= 1 and k <= n and k == math.floor(k)) and (type(k) == "string" or type(k) == "number") then
				keys[#keys + 1] = k
			end
		end
		table.sort(keys, function(a, b)
			if type(a) == type(b) then return a < b end
			return type(a) == "number"
		end)
		for _, k in ipairs(keys) do
			local val = v[k]
			local vt = type(val)
			if vt == "number" or vt == "string" or vt == "boolean" or vt == "table" then
				sep()
				if type(k) == "string" and k:match("^[%a_][%w_]*$") then out[#out + 1] = k
				else out[#out + 1] = "["; write(k, out, depth + 1); out[#out + 1] = "]" end
				out[#out + 1] = "="
				write(val, out, depth + 1)
			end
		end
		out[#out + 1] = "}"
	else
		out[#out + 1] = "nil"
	end
end

function Profiles.Serialize(tbl)
	local out = {}
	write(tbl, out, 0)
	return table.concat(out)
end

---------------------------------------------------------------------------
-- Reading it back (a small parser: no code is ever run)
---------------------------------------------------------------------------
function Profiles.Parse(str)
	if type(str) ~= "string" or #str > 400000 then return nil, "too long" end
	local pos = 1
	local function fail(msg) error({ msg = msg .. " at character " .. pos }, 0) end
	local function skip() pos = str:find("[^%s]", pos) or (#str + 1) end
	local value
	local function readString()
		local q = str:sub(pos, pos)
		pos = pos + 1
		local buf = {}
		while true do
			local c = str:sub(pos, pos)
			if c == "" then fail("unfinished text") end
			if c == q then pos = pos + 1 break end
			if c == "\\" then
				local n = str:sub(pos + 1, pos + 1)
				local d = str:match("^%d%d?%d?", pos + 1)
				if d then
					local b = tonumber(d)
					if b > 255 then fail("bad character") end
					buf[#buf + 1] = string.char(b)
					pos = pos + 1 + #d
				else
					local map = { n = "\n", t = "\t", r = "\r", ['"'] = '"', ["'"] = "'", ["\\"] = "\\", ["\n"] = "\n" }
					if not map[n] then fail("bad escape") end
					buf[#buf + 1] = map[n]
					pos = pos + 2
				end
			else
				buf[#buf + 1] = c
				pos = pos + 1
			end
		end
		return table.concat(buf)
	end
	local function readTable(depth)
		if depth > 10 then fail("too deep") end
		pos = pos + 1
		local t, n = {}, 0
		while true do
			skip()
			local c = str:sub(pos, pos)
			if c == "}" then pos = pos + 1 return t end
			local key
			if c == "[" then
				pos = pos + 1
				skip()
				key = value(depth + 1)
				if type(key) ~= "string" and type(key) ~= "number" then fail("bad key") end
				skip()
				if str:sub(pos, pos) ~= "]" then fail("expected ]") end
				pos = pos + 1
				skip()
				if str:sub(pos, pos) ~= "=" then fail("expected =") end
				pos = pos + 1
			else
				local name = str:match("^[%a_][%w_]*", pos)
				if name and name ~= "true" and name ~= "false" and str:match("^%s*=", pos + #name) then
					key = name
					pos = str:find("=", pos + #name, true) + 1
				end
			end
			skip()
			local v = value(depth + 1)
			if key == nil then n = n + 1; key = n end
			if key ~= key then fail("bad key") end
			t[key] = v
			skip()
			c = str:sub(pos, pos)
			if c == "," or c == ";" then pos = pos + 1
			elseif c ~= "}" then fail("expected , or }") end
		end
	end
	function value(depth)
		skip()
		local c = str:sub(pos, pos)
		if c == "{" then return readTable(depth) end
		if c == '"' or c == "'" then return readString() end
		local num = str:match("^-?%d+%.?%d*[eE][-+]?%d+", pos) or str:match("^-?%d+%.?%d*", pos) or str:match("^-?%.%d+", pos)
		if num then
			pos = pos + #num
			local v = tonumber(num)
			if not v or v ~= v or v == math.huge or v == -math.huge then fail("bad number") end
			return v
		end
		if str:find("^true", pos) then pos = pos + 4 return true end
		if str:find("^false", pos) then pos = pos + 5 return false end
		if str:find("^nil", pos) then pos = pos + 3 return nil end
		fail("unexpected '" .. c .. "'")
	end
	local ok, res = pcall(function()
		local v = value(0)
		skip()
		if pos <= #str then fail("extra text") end
		return v
	end)
	if not ok then return nil, type(res) == "table" and res.msg or tostring(res) end
	return res
end

---------------------------------------------------------------------------
-- Checking an import against the known settings
---------------------------------------------------------------------------
-- Settings kept outside the defaults that still belong in a profile.
local EXTRA = { ["plates.appliedStyle"] = "number", seenVersion = "string" }

-- Tables whose keys are free (positions, item lists): any plain keys and values.
local function freeForm(def) return type(def) == "table" and next(def) == nil end

local function cleanFree(v, depth)
	if type(v) ~= "table" then
		local t = type(v)
		if t == "string" or t == "number" or t == "boolean" then return v end
		return nil
	end
	if depth > 4 then return nil end
	local out = {}
	for k, x in pairs(v) do
		if type(k) == "string" or type(k) == "number" then out[k] = cleanFree(x, depth + 1) end
	end
	return out
end

-- Returns a copy of src with only known keys of the right type, and how
-- many entries were left out.
function Profiles.Sanitize(src, def, path)
	def = def or ME.defaults
	local out, skipped = {}, 0
	if type(src) ~= "table" then return out, 1 end
	for k, v in pairs(src) do
		local d = def[k]
		local where = path and (path .. "." .. tostring(k)) or tostring(k)
		if d == nil then
			if freeForm(def) then
				if (type(k) == "string" or type(k) == "number") then
					local c = cleanFree(v, 1)
					if c ~= nil then out[k] = c else skipped = skipped + 1 end
				else
					skipped = skipped + 1
				end
			elseif EXTRA[where] and type(v) == EXTRA[where] then
				out[k] = v
			else
				skipped = skipped + 1
			end
		elseif type(d) == "table" then
			if type(v) == "table" then
				local c, s = Profiles.Sanitize(v, d, where)
				out[k] = c
				skipped = skipped + s
			else
				skipped = skipped + 1
			end
		elseif type(v) == type(d) then
			out[k] = v
		else
			skipped = skipped + 1
		end
	end
	return out, skipped
end

-- Makes dst hold exactly src's contents, keeping dst's own tables (the
-- options window and modules hold on to them).
local function replaceInPlace(dst, src)
	for k in pairs(dst) do if src[k] == nil then dst[k] = nil end end
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			replaceInPlace(dst[k], v)
		else
			dst[k] = v
		end
	end
end
Profiles.ReplaceInPlace = replaceInPlace

-- Copies src's settings into dst; free-form tables are replaced whole.
local function mergeInto(dst, src, def)
	for k, v in pairs(src) do
		local d = def and def[k]
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			if freeForm(d) or d == nil then replaceInPlace(dst[k], v) else mergeInto(dst[k], v, d) end
		else
			dst[k] = v
		end
	end
end

local function applyAll()
	for _, f in ipairs(ME.movers or {}) do
		local d = f.meDefault
		if d and not (InCombatLockdown() and f:IsProtected()) then pcall(ME.RestorePosition, ME, f, f.meKey, d[1], d[2], d[3]) end
	end
	for _, m in ipairs(ME.modules) do
		if m.ApplySettings then pcall(m.ApplySettings, m) end
	end
end

---------------------------------------------------------------------------
-- Export / import
---------------------------------------------------------------------------
function Profiles:Export()
	return PREFIX .. Profiles.Serialize(ME.db)
end

-- Reads the text; returns the clean settings, or nil and why.
function Profiles.Decode(text)
	text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if text == "" then return nil, "Nothing pasted." end
	text = text:gsub("^MageEverything1:", PREFIX) -- copied out before 2.0.0
	if text:sub(1, #PREFIX) ~= PREFIX then return nil, "This is not Class Everything settings text (it should start with " .. PREFIX .. ")." end
	local t, err = Profiles.Parse(text:sub(#PREFIX + 1))
	if type(t) ~= "table" then return nil, "The text is damaged (" .. tostring(err or "not a list of settings") .. "). Copy it again in full." end
	local clean, skipped = Profiles.Sanitize(t)
	if next(clean) == nil then return nil, "No settings Class Everything knows were found in it." end
	return clean, skipped
end

-- Puts the settings into this profile at once; returns an undo function.
function Profiles:Import(text)
	local clean, skipped = Profiles.Decode(text)
	if not clean then return nil, skipped end
	local before = CopyTable(ME.db)
	mergeInto(ME.db, clean, ME.defaults)
	applyAll()
	return function()
		replaceInPlace(ME.db, before)
		applyAll()
	end, skipped
end

---------------------------------------------------------------------------
-- Profiles
---------------------------------------------------------------------------
-- Names of every profile, sorted, with the characters using each.
function Profiles:List()
	local root = ME.root
	local users = {}
	for char, name in pairs(root.chars or {}) do
		users[name] = users[name] or {}
		table.insert(users[name], (char:match("^(.-)%-") or char))
	end
	local list = {}
	for name in pairs(root.profiles or {}) do
		local u = users[name] or {}
		table.sort(u)
		list[#list + 1] = { name = name, users = u, current = (name == ME.profileName) }
	end
	table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
	return list
end

-- This character shares `name` from the next /reload.
function Profiles:Use(name)
	local found = ME:FindProfile(name)
	if not found then return false, "No profile called '" .. tostring(name) .. "'." end
	if found == ME.profileName then return false, "That is already this character's profile." end
	ME.root.chars[ME.charKey] = found
	ME.pendingProfile = found
	return true, "This character now uses the profile '" .. found .. "'. /reload to switch."
end

-- A new profile: empty (defaults) or a copy of this character's settings.
function Profiles:Create(name, fromMine)
	name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if name == "" then return false, "Type a name for the new profile first." end
	if #name > 40 then return false, "That name is too long (40 letters at most)." end
	if ME:FindProfile(name) then return false, "There is already a profile called '" .. name .. "'." end
	ME.root.profiles[name] = fromMine and CopyTable(ME.db) or {}
	return true, ("Profile '%s' created%s. Use it to switch this character to it."):format(name, fromMine and " from your settings" or " with the default settings")
end

-- Deletes a profile no character uses; returns an undo function.
function Profiles:Delete(name)
	local found = ME:FindProfile(name)
	if not found then return nil, "No profile called '" .. tostring(name) .. "'." end
	if found == ME.profileName or found == ME.pendingProfile then return nil, "This character uses that profile; switch to another one first." end
	for char, p in pairs(ME.root.chars) do
		if p == found then return nil, ("'%s' is used by %s; switch that character first."):format(found, (char:match("^(.-)%-") or char)) end
	end
	local saved = ME.root.profiles[found]
	ME.root.profiles[found] = nil
	return function() ME.root.profiles[found] = ME.root.profiles[found] or saved end
end

-- Copies another profile over this character's (from the next /reload).
function Profiles:CopyFrom(name)
	local found = ME:FindProfile(name)
	if not found then return nil, "No profile called '" .. tostring(name) .. "'." end
	if found == ME.profileName then return nil, "That is already this character's profile." end
	local mine = ME.profileName
	local before = ME.root.profiles[mine]
	ME.root.profiles[mine] = CopyTable(ME.root.profiles[found])
	return function() ME.root.profiles[mine] = before end
end

-- Back to defaults (from the next /reload); returns an undo function.
function Profiles:Reset()
	local mine = ME.profileName
	local before = ME.root.profiles[mine]
	ME.root.profiles[mine] = {}
	return function() ME.root.profiles[mine] = before end
end

-- Whether a /reload is needed for a profile change to show.
function Profiles:NeedsReload()
	local root = ME.root
	return (root.chars[ME.charKey] ~= ME.profileName) or (root.profiles[ME.profileName] ~= ME.db)
end
