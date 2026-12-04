-- Reads Blizzard_APIDocumentationGenerated (Forever UI source) and writes a
-- compact JSON description of every API function, event and widget method:
-- names, arguments, returns and the secret-value rules.
-- usage: lua5.1 docs2json.lua <docs dir> <out.json>
local dir, out = arg[1], arg[2]
local tables = {}
APIDocumentation = { AddDocumentationTable = function(_, t) tables[#tables + 1] = t end }
Enum = setmetatable({}, { __index = function(_, k) return setmetatable({}, { __index = function(_, v) return k .. "." .. v end }) end })
Constants = setmetatable({}, { __index = function(_, k) return setmetatable({}, { __index = function() return 0 end }) end })
local p = io.popen('ls "' .. dir .. '"/*.lua')
for f in p:lines() do
	local chunk = loadfile(f)
	if chunk then pcall(chunk) end
end
p:close()

local function esc(s) return (tostring(s):gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end)) end
local function enc(v)
	local t = type(v)
	if t == "table" then
		if #v > 0 or next(v) == nil then
			local parts = {}
			for _, x in ipairs(v) do parts[#parts + 1] = enc(x) end
			return "[" .. table.concat(parts, ",") .. "]"
		end
		local keys = {}
		for k in pairs(v) do keys[#keys + 1] = k end
		table.sort(keys)
		local parts = {}
		for _, k in ipairs(keys) do parts[#parts + 1] = '"' .. esc(k) .. '":' .. enc(v[k]) end
		return "{" .. table.concat(parts, ",") .. "}"
	elseif t == "string" then return '"' .. esc(v) .. '"'
	elseif t == "number" then return tostring(v)
	elseif t == "boolean" then return v and "true" or "false" end
	return "null"
end

local FLAGS = { "SecretReturns", "SecretWhenUnitStatsRestricted", "SecretWhenUnitIdentityRestricted", "SecretWhenUnitAuraRestricted",
	"SecretWhenUnitSpellCastRestricted", "SecretWhenCooldownsRestricted", "SecretWhenUnitPowerRestricted", "SecretWhenInCombat",
	"SecretInChatMessagingLockdown", "ReturnsNeverSecret", "SecretWhenAnchoringSecret", "SecretWhenCurveSecret", "SecretPayloads" }
local function fields(list)
	local o = {}
	for _, a in ipairs(list or {}) do o[#o + 1] = { a.Name, a.Type, a.Nilable and 1 or 0 } end
	return o
end
local function fn(f)
	local o = { a = fields(f.Arguments), r = fields(f.Returns) }
	if f.SecretArguments then o.sa = f.SecretArguments end
	for _, k in ipairs(FLAGS) do if f[k] then o.f = o.f or {}; o.f[#o.f + 1] = k end end
	return o
end

local api, events, objects, structs = {}, {}, {}, {}
for _, t in ipairs(tables) do
	for _, st in ipairs(t.Tables or {}) do
		if st.Type == "Structure" then
			local never = {}
			for _, f in ipairs(st.Fields or {}) do if f.NeverSecret then never[#never + 1] = f.Name end end
			structs[st.Name] = never
		end
	end
	if t.Type == "ScriptObject" then
		local m = objects[t.Name] or {}
		for _, f in ipairs(t.Functions or {}) do m[f.Name] = fn(f) end
		objects[t.Name] = m
	else
		local ns = t.Namespace
		for _, f in ipairs(t.Functions or {}) do
			local key = ns and (ns .. "." .. f.Name) or f.Name
			api[key] = fn(f)
		end
	end
	for _, e in ipairs(t.Events or {}) do
		if e.LiteralName then
			local o = { p = fields(e.Payload) }
			if e.SecretPayloads then o.s = 1 end
			events[e.LiteralName] = o
		end
	end
end
local fh = io.open(out, "w")
fh:write(enc({ api = api, events = events, objects = objects, structs = structs, build = "1.60.1.70938" }))
fh:close()
local n, e, o = 0, 0, 0
for _ in pairs(api) do n = n + 1 end
for _ in pairs(events) do e = e + 1 end
for _ in pairs(objects) do o = o + 1 end
print(("api %d, events %d, script objects %d"):format(n, e, o))
