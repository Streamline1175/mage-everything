-- Runs the simulator without a browser (plain Lua 5.1), for quick checks.
local print = function(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end io.write(table.concat(t, " "), "\n") end
-- usage: lua5.1 sim/tools/headless.lua <scenario key> [seconds] [secrets mode]
local key, seconds, secrets = arg[1] or "free", tonumber(arg[2] or "20"), arg[3]
local root = "sim/"
local logs = {}
SIMHOST = {
	log = function(kind, text)
		if kind == "chat" or kind == "sound" then return end
		logs[#logs + 1] = kind .. ": " .. tostring(text)
		if os.getenv("SIMVERBOSE") then print("[" .. kind .. "] " .. tostring(text)) end
	end,
	error = function(e) print("LUA ERROR: " .. tostring(e)) end,
}
dofile(root .. "build/data.lua")
local atlasNames
function SIMHOST_ATLAS(name)
	if not atlasNames then
		atlasNames = {}
		for line in io.lines(root .. "data/atlasnames.txt") do
			local n, w, h = line:match("^(.-)|(%d+)|(%d+)$")
			if n then atlasNames[n] = { tonumber(w), tonumber(h) } end
		end
	end
	local a = atlasNames[name]
	if a then return a[1], a[2] end
end
for _, f in ipairs({ "ui", "framexml", "world", "api" }) do dofile(root .. "lua/" .. f .. ".lua") end
SIMWORLD.installAPI()
for _, f in ipairs({ "blizzui", "scenarios", "checks", "sim" }) do dofile(root .. "lua/" .. f .. ".lua") end
-- Text measure: average glyph width of Friz Quadrata ~0.55 em.
SIMUI.SetMeasure(function(font, size, text)
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "  "):gsub("|H.-|h", ""):gsub("|h", "")
	return #text * size * 0.55
end, function(font, size, text, width)
	if width <= 0 then return 1 end
	local lines, cur = 0, 0
	for para in (text .. "\n"):gmatch("([^\n]*)\n") do
		lines = lines + 1
		cur = 0
		for word in para:gmatch("%S+") do
			local w = (#word + 1) * size * 0.55
			if cur > 0 and cur + w > width then lines = lines + 1; cur = w else cur = cur + w end
		end
	end
	return math.max(1, lines)
end)
local files = {}
for _, dir in ipairs({ "ClassEverything", "ClassEverything_Mage", "ClassEverything_Gathering", "ClassEverything_Windows" }) do
	for line in io.lines(dir .. "/" .. dir .. ".toc") do
		local f = line:match("^([%w_]+%.lua)%s*$")
		if f then
			local h = assert(io.open(dir .. "/" .. f))
			files[#files + 1] = { dir .. "/" .. f, h:read("*a") }
			h:close()
		end
	end
end
local sc = SIMSCENARIOS.byKey[key]
local n = SIMAPI.Boot({ files = files, scenario = key, secrets = secrets, version = "test", saved = (sc and sc.fresh) and nil or nil })
print(("booted: %d files, scenario %s"):format(n, key))
SIMAPI.Run(seconds, 0.05)
print("--- scenario results")
for _, r in ipairs(SIMSCENARIOS.results) do print((r.ok and "PASS " or "FAIL ") .. r.text) end
print("--- state")
print(SIMAPI.State())
print("--- checks")
local list = SIMCHECKS.Run()
local order = { error = 1, warn = 2, info = 3 }
table.sort(list, function(a, b) if order[a.sev] ~= order[b.sev] then return order[a.sev] < order[b.sev] end return a.kind < b.kind end)
for _, x in ipairs(list) do
	print(("%-5s %-12s %s %s"):format(x.sev, x.kind, x.text, x.rect ~= "" and ("@" .. x.rect) or ""))
	if x.detail and os.getenv("SIMDETAIL") then print(x.detail) end
end
print("--- chat (last 25)")
for i = math.max(1, #SIMUI.chat - 24), #SIMUI.chat do print("  " .. SIMUI.chat[i].text) end
