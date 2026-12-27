-- ClassEverything: the talent guide. Where your next talent point goes for
-- the build you play, said when a point is waiting and shown as a tree
-- (/ce talents). The builds and the order of their points are Method's
-- guides for this version. It only shows: points are always spent by you.
local ME = ClassEverything
local G = ME:NewModule("TalentGuide")
local FX = ME.FX

local function db() return ME.db.talentGuide end
local function global(name) return rawget(_G, name) end

-- Every mage talent (1.60.1 client data): tree (1 Arcane, 2 Fire, 3 Frost),
-- row, column, ranks, the talent it needs in full, name. A row opens with
-- five points in its tree for every row above it.
local T = {
	[6057] = { 1, 1, 1, 2, nil, "Wand Specialization" },
	[11237] = { 1, 1, 2, 5, nil, "Improved Channeling" },
	[28574] = { 1, 1, 3, 3, nil, "Arcane Resilience" },
	[11210] = { 1, 2, 1, 2, nil, "Arcane Subtlety" },
	[29441] = { 1, 2, 2, 2, nil, "Magic Absorption" },
	[11213] = { 1, 2, 3, 5, nil, "Arcane Concentration" },
	[400588] = { 1, 2, 4, 2, nil, "Missile Barrage" },
	[11247] = { 1, 3, 1, 2, nil, "Arcane Geometry" },
	[11242] = { 1, 3, 2, 3, nil, "Arcane Impact" },
	[400574] = { 1, 3, 4, 1, nil, "Arcane Blast" },
	[11252] = { 1, 4, 1, 2, nil, "Arcane Shielding" },
	[11255] = { 1, 4, 2, 2, nil, "Improved Counterspell" },
	[18462] = { 1, 4, 3, 3, 11213, "Arcane Meditation" },
	[1326079] = { 1, 4, 4, 1, 400574, "Arcane Wrath" },
	[12043] = { 1, 5, 2, 1, nil, "Presence of Mind" },
	[11232] = { 1, 5, 3, 5, nil, "Arcane Mind" },
	[15058] = { 1, 6, 3, 3, nil, "Arcane Instability" },
	[12042] = { 1, 7, 2, 1, 12043, "Arcane Power" },
	[18459] = { 2, 1, 2, 5, nil, "Incineration" },
	[11069] = { 2, 1, 3, 5, nil, "Accelerant" },
	[11119] = { 2, 2, 1, 5, nil, "Ignite" },
	[11100] = { 2, 2, 2, 2, nil, "Flame Throwing" },
	[11103] = { 2, 2, 3, 3, nil, "Impact" },
	[11083] = { 2, 3, 1, 3, nil, "Burning Soul" },
	[11108] = { 2, 3, 2, 3, nil, "Improved Flamestrike" },
	[11366] = { 2, 3, 3, 1, nil, "Pyroblast" },
	[11078] = { 2, 3, 4, 2, nil, "Improved Fire Blast" },
	[11095] = { 2, 4, 1, 3, nil, "Improved Scorch" },
	[11094] = { 2, 4, 2, 2, nil, "Improved Fire Ward" },
	[400624] = { 2, 4, 3, 1, 11366, "Heating Up" },
	[29074] = { 2, 4, 4, 3, nil, "Master of Elements" },
	[11115] = { 2, 5, 2, 3, nil, "Critical Mass" },
	[11113] = { 2, 5, 3, 1, nil, "Blast Wave" },
	[11124] = { 2, 6, 3, 3, nil, "Fire Power" },
	[11129] = { 2, 7, 2, 1, 11115, "Combustion" },
	[11189] = { 3, 1, 1, 2, nil, "Frost Warding" },
	[11070] = { 3, 1, 2, 5, nil, "Improved Frostbolt" },
	[29438] = { 3, 1, 3, 3, nil, "Precision" },
	[11207] = { 3, 2, 1, 5, nil, "Ice Shards" },
	[11071] = { 3, 2, 2, 3, nil, "Frostbite" },
	[11165] = { 3, 2, 3, 2, nil, "Improved Frost Nova" },
	[11175] = { 3, 2, 4, 3, nil, "Permafrost" },
	[11160] = { 3, 3, 1, 3, nil, "Frost Channeling" },
	[11185] = { 3, 3, 2, 3, nil, "Improved Blizzard" },
	[1312002] = { 3, 3, 3, 1, nil, "Ice Lance" },
	[16757] = { 3, 4, 1, 2, nil, "Arctic Reach" },
	[11958] = { 3, 4, 2, 1, nil, "Ice Block" },
	[11170] = { 3, 4, 4, 3, nil, "Shatter" },
	[11190] = { 3, 5, 1, 3, nil, "Improved Cone of Cold" },
	[12472] = { 3, 5, 2, 1, nil, "Cold Snap" },
	[400647] = { 3, 5, 3, 2, 1312002, "Fingers of Frost" },
	[11180] = { 3, 6, 3, 5, nil, "Winter's Chill" },
	[11426] = { 3, 7, 2, 1, 12472, "Ice Barrier" },
}
G.TALENTS = T

-- The builds, 51 points each, as talent, points, talent, points ... in the
-- order to spend them.
G.BUILDS = {
	{ "Arcane / Pyroblast", { 11237, 5, 11210, 2, 11213, 5, 400588, 2, 400574, 1, 1326079, 1, 18462, 3, 11242, 3, 12043, 1, 11232, 5, 15058, 3, 12042, 1, 11069, 1, 18459, 5, 11069, 1, 11119, 5, 11366, 1, 11078, 2, 400624, 1, 29438, 3 } }, -- 32/16/3
	{ "Pure Arcane", { 29438, 3, 11237, 5, 18459, 5, 11069, 5, 11210, 2, 11213, 5, 400588, 2, 11247, 2, 11242, 3, 400574, 1, 18462, 3, 1326079, 1, 12043, 1, 11232, 5, 15058, 3, 12042, 1, 6057, 2, 11255, 2 } }, -- 38/10/3
	{ "Fireball / Arcane", { 29438, 3, 18459, 5, 11069, 5, 11119, 5, 11366, 1, 11078, 2, 29074, 2, 400624, 1, 11115, 3, 11095, 3, 11124, 3, 11129, 1, 11237, 5, 11210, 2, 11213, 5, 400588, 2, 400574, 1, 18462, 1, 29074, 1 } }, -- 16/32/3
	{ "Frostfire and Shatter", { 18459, 5, 11069, 5, 11119, 5, 11366, 1, 11078, 2, 400624, 1, 29074, 1, 11095, 3, 11115, 3, 11124, 3, 11189, 2, 29438, 3, 11207, 5, 11071, 2, 11160, 3, 1312002, 1, 11958, 1, 11170, 3, 400647, 2 } }, -- 0/29/22
	{ "Frost: dungeons", { 11237, 5, 11210, 2, 400588, 2, 29438, 3, 11070, 5, 11207, 5, 11160, 3, 11185, 3, 1312002, 1, 11958, 1, 11170, 3, 11165, 1, 11190, 3, 12472, 1, 400647, 2, 11180, 5, 11426, 1, 18459, 5 } }, -- 9/5/37
	{ "Frost: one target", { 11237, 5, 11210, 2, 11213, 2, 400588, 2, 11213, 3, 18459, 5, 11070, 5, 29438, 3, 11207, 5, 1312002, 1, 11160, 3, 11958, 1, 11170, 3, 12472, 1, 400647, 2, 11165, 2, 11180, 5, 11426, 1 } }, -- 14/5/32
	{ "Frost: raids", { 11070, 5, 29438, 3, 11207, 5, 1312002, 1, 11185, 1, 16757, 2, 11958, 1, 11170, 3, 11190, 3, 12472, 1, 400647, 2, 11180, 5, 11426, 1, 6057, 2, 28574, 3, 11210, 2, 29441, 2, 11213, 5, 11247, 1, 18462, 3 } }, -- 18/0/33
	{ "Frost: leveling", { 11070, 5, 29438, 3, 11071, 2, 1312002, 1, 11071, 1, 11207, 3, 11958, 1, 11170, 3, 11207, 1, 400647, 2, 11190, 2, 12472, 1, 11180, 5, 11426, 1, 11190, 1, 11207, 1, 11237, 5, 11213, 5, 400588, 2, 11210, 2, 400574, 1, 18462, 3 } }, -- 18/0/33
}
local LEVELING = #G.BUILDS

-- The choices of the option: 1 is by your talents, then the builds.
G.CHOICES = { "By my talents" }
for i, b in ipairs(G.BUILDS) do
	G.CHOICES[i + 1] = b[1]
	b.target = {}
	local order = b[2]
	for k = 1, #order, 2 do b.target[order[k]] = (b.target[order[k]] or 0) + order[k + 1] end
end

local names = {}
function G.Name(id)
	if not names[id] then
		local S = global("C_Spell")
		local n = S and S.GetSpellName and ME.Plain((ME.Try(S.GetSpellName, id)))
		if type(n) ~= "string" or n == "" then return T[id] and T[id][6] or tostring(id) end
		names[id] = n
	end
	return names[id]
end
local function iconOf(id)
	local S = global("C_Spell")
	return S and S.GetSpellTexture and ME.Plain((ME.Try(S.GetSpellTexture, id))) or "Interface\\Icons\\INV_Misc_QuestionMark"
end
G.Icon = iconOf

---------------------------------------------------------------------------
-- Which build, and what comes next
---------------------------------------------------------------------------
-- How a build fits the talents taken: points outside it, and how many of
-- the points are among the first ones of its order.
local function fit(build, ranks, spent)
	local outside, early, seen = 0, 0, 0
	for id, r in pairs(ranks) do
		if T[id] then outside = outside + math.max(0, r - (build.target[id] or 0)) end
	end
	local first, order = {}, build[2]
	for k = 1, #order, 2 do
		local n = math.min(order[k + 1], spent - seen)
		if n <= 0 then break end
		first[order[k]] = (first[order[k]] or 0) + n
		seen = seen + n
	end
	for id, n in pairs(first) do early = early + math.min(n, ranks[id] or 0) end
	return outside, early
end

-- The build with the fewest points outside it (index). With no point spent
-- yet: the leveling build.
function G:Pick(ranks, spent)
	if spent == 0 then return LEVELING end
	local best, bestOut, bestEarly
	for i, b in ipairs(G.BUILDS) do
		local out, early = fit(b, ranks, spent)
		if not best or out < bestOut or (out == bestOut and early > bestEarly) then best, bestOut, bestEarly = i, out, early end
	end
	return best
end

local function openFor(id, ranks, points)
	local t = T[id]
	if points[t[1]] < 5 * (t[2] - 1) then return false end
	return not t[5] or (ranks[t[5]] or 0) >= T[t[5]][4]
end

-- The next `count` points of a build from these talents: { id, rank } each.
-- Points you put elsewhere are worked around: the first talent of the order
-- that is short of its points and open is next.
function G:Path(build, ranks, count)
	local have, points = {}, { 0, 0, 0 }
	for id, r in pairs(ranks) do
		if T[id] then have[id] = r points[T[id][1]] = points[T[id][1]] + r end
	end
	local out, order = {}, build[2]
	for _ = 1, count do
		local due, pick = {}, nil
		for k = 1, #order, 2 do
			local id = order[k]
			due[id] = (due[id] or 0) + order[k + 1]
			if (have[id] or 0) < due[id] and openFor(id, have, points) then pick = id break end
		end
		if not pick then break end
		have[pick] = (have[pick] or 0) + 1
		points[T[pick][1]] = points[T[pick][1]] + 1
		out[#out + 1] = { id = pick, rank = have[pick] }
	end
	return out
end

-- Talent points waiting to be spent.
local function pointsLeft()
	local C = global("C_ClassTalents")
	if type(C) == "table" and ME.Plain((ME.Try(C.HasUnspentTalentPoints))) == false then return 0 end
	local TR = global("C_Traits")
	local config, tree = ME.TalentConfig()
	local list = config and tree and TR and ME.Plain((ME.Try(TR.GetTreeCurrencyInfo, config, tree, false)))
	local n = type(list) == "table" and list[1] and ME.Plain(list[1].quantity)
	if type(n) == "number" then return n end
	return ME.BarSwap.PointsLeft()
end

-- What the guide says now, or nil while talents cannot be read (or below
-- level 10): build, index, auto, spent, left, path (every point to 60),
-- outside (list of { id, points }) and level.
local cached
function G:Status()
	if cached ~= nil then return cached or nil end
	cached = false
	local level = tonumber((ME.Plain((UnitLevel("player"))))) or 0
	if not ME.talentsRead or level < 10 then return nil end
	local ranks, spent = {}, 0
	for id, r in pairs(ME.talents) do
		if T[id] then ranks[id] = r spent = spent + r end
	end
	local chosen = (tonumber(db().build) or 1) - 1
	local index = G.BUILDS[chosen] and chosen or self:Pick(ranks, spent)
	local build = G.BUILDS[index]
	local left = pointsLeft()
	local s = { build = build, index = index, auto = not G.BUILDS[chosen], ranks = ranks, spent = spent, left = left, level = level, outside = {} }
	s.path = self:Path(build, ranks, math.max(0, left + math.max(0, 60 - level)))
	for i, p in ipairs(s.path) do p.level = i > left and level + i - left or nil end
	for id, r in pairs(ranks) do
		local n = r - (build.target[id] or 0)
		if n > 0 then s.outside[#s.outside + 1] = { id = id, points = n } end
	end
	table.sort(s.outside, function(a, b) if a.points ~= b.points then return a.points > b.points end return a.id < b.id end)
	cached = s
	return s
end
function G.Forget() cached = nil end

-- "Ignite 4/5"
function G.Label(p) return ("%s %d/%d"):format(G.Name(p.id), p.rank, T[p.id][4]) end

-- The coming points with runs of one talent joined: "Ignite (2 points)".
-- Each: id, count, rank after it, and the level of its first point.
function G:Runs(path)
	local out = {}
	for _, p in ipairs(path) do
		local last = out[#out]
		if last and last.id == p.id then last.count, last.rank, last.to = last.count + 1, p.rank, p.level
		else out[#out + 1] = { id = p.id, count = 1, rank = p.rank, level = p.level, to = p.level } end
	end
	return out
end

local function runText(r)
	local when = r.level and (r.to ~= r.level and ("Level %d-%d"):format(r.level, r.to) or ("Level %d"):format(r.level))
		or r.to and ("Now to level %d"):format(r.to) or "Now"
	return ("%s: %s"):format(when, G.Label(r))
end

local function outsideText(s)
	if #s.outside == 0 then return nil end
	local parts, n = {}, 0
	for i, o in ipairs(s.outside) do
		n = n + o.points
		if i <= 3 then parts[i] = ("%s %d"):format(G.Name(o.id), o.points) end
	end
	if #s.outside > 3 then parts[#parts + 1] = "..." end
	return ("%d point%s outside this build (%s): worked around, only a respec moves them."):format(n, n == 1 and "" or "s", table.concat(parts, ", "))
end

---------------------------------------------------------------------------
-- The reminder and the words at a level-up
---------------------------------------------------------------------------
-- Adds the icon to the reminder row while a point waits.
function G:Reminder(list)
	if not db().remind then return end
	local s = self:Status()
	local p = s and s.left > 0 and s.path[1]
	if not p then return end
	list[#list + 1] = { key = "ArcaneIntellect", label = s.left > 1 and ("Talents (%d)"):format(s.left) or "Talent", icon = iconOf(p.id),
		title = "Next talent point: " .. G.Label(p), click = global("TalentMicroButton") or global("PlayerSpellsMicroButton"), info = true,
		tipFn = function()
			local tip = { "Build: " .. s.build[1] }
			for i, r in ipairs(self:Runs(s.path)) do
				if i > 5 then break end
				tip[#tip + 1] = runText(r)
			end
			tip[#tip + 1] = "Click opens your talents, where the talent is marked. /ce talents shows the whole build."
			return tip
		end }
end

function G:Announce()
	local s = self:Status()
	local p = s and s.left > 0 and s.path[1]
	if not (p and db().announce) then return end
	local after = self:Runs(s.path)[2]
	ME:Print(("Talent point to spend: |cffffd100%s|r (%s%s). /ce talents shows the build."):format(G.Label(p), s.build[1],
		after and ", then " .. G.Name(after.id) or ""))
	if ME.Alerts then ME.Alerts:Show("talent", iconOf(p.id), "TALENT POINT", G.Label(p), 1, 0.82, 0.1) end
end

---------------------------------------------------------------------------
-- A mark on the game's own talent window
---------------------------------------------------------------------------
-- The node of each talent in the game's tree (read once).
local nodes
local function nodeOf(id)
	if not nodes then
		local TR, map, any = global("C_Traits"), {}, false
		local config, tree = ME.TalentConfig()
		local list = config and tree and TR and ME.Try(TR.GetTreeNodes, tree)
		if type(list) ~= "table" then return nil end
		for _, node in ipairs(list) do
			local info = ME.Try(TR.GetNodeInfo, config, node)
			local entry = info and info.entryIDs and info.entryIDs[1] and ME.Try(TR.GetEntryInfo, config, info.entryIDs[1])
			local def = entry and entry.definitionID and ME.Try(TR.GetDefinitionInfo, entry.definitionID)
			if def and def.spellID then map[def.spellID] = node any = true end
		end
		if not any then return nil end
		nodes = map
	end
	return nodes[id]
end

local mark
-- Our own frame laid over the talent's button; the game's window is only
-- read, never changed.
local function placeMark()
	local f = global("PlayerSpellsFrame")
	local tf = f and f.TalentsFrame
	local s = db().mark and tf and tf.nodeIDToButton and ME.Bool(tf:IsVisible()) and G:Status()
	local p = s and s.left > 0 and s.path[1]
	local node = p and nodeOf(p.id)
	local b = node and tf.nodeIDToButton[node]
	if not (b and ME.Bool(b:IsVisible())) then
		if mark then mark:Hide() end
		return
	end
	if not mark then
		mark = CreateFrame("Frame", "ClassEverythingTalentMark", UIParent)
		mark:EnableMouse(false)
		mark.border = FX.Border(mark, 2, 1, 0.82, 0.1, 1)
		mark.glow = mark:CreateTexture(nil, "BACKGROUND")
		mark.glow:SetAllPoints()
		mark.glow:SetColorTexture(1, 0.82, 0.1, 0.35)
		mark.pulse = FX.Pulse(mark.glow, 1, 0.2, 0.8)
		mark.text = mark:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		mark.text:SetPoint("BOTTOM", mark, "TOP", 0, 2)
		mark.text:SetText("Next")
	end
	mark:SetFrameStrata(tf:GetFrameStrata())
	mark:SetFrameLevel(math.min(9000, (b:GetFrameLevel() or 1) + 20))
	mark:ClearAllPoints()
	mark:SetPoint("TOPLEFT", b, -3, 3)
	mark:SetPoint("BOTTOMRIGHT", b, 3, -3)
	if not mark:IsShown() then mark:Show() mark.pulse:Play() end
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local win
local CELL, STEP, TOP, LEFT = 36, 46, 86, 16
local TREE_W = 4 * STEP + 14
local WIDTH = LEFT * 2 + 3 * TREE_W - 14 - (STEP - CELL)
local TREES = { { "Arcane", 0.41, 0.8, 0.94 }, { "Fire", 1, 0.5, 0.25 }, { "Frost", 0.5, 0.75, 1 } }

local function cell(id)
	local t = T[id]
	local b = CreateFrame("Frame", nil, win)
	b:SetSize(CELL, CELL)
	b:SetPoint("TOPLEFT", LEFT + (t[1] - 1) * TREE_W + (t[3] - 1) * STEP, -(TOP + (t[2] - 1) * STEP))
	b:EnableMouse(true)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetAllPoints()
	b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	b.border = FX.Border(b, 2, 1, 1, 1, 0.1)
	b.shade = b:CreateTexture(nil, "ARTWORK", nil, 1)
	b.shade:SetPoint("BOTTOMLEFT")
	b.shade:SetPoint("BOTTOMRIGHT")
	b.shade:SetHeight(13)
	b.shade:SetColorTexture(0, 0, 0, 0.7)
	b.rank = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(b.rank, 11, "OUTLINE")
	b.rank:SetPoint("BOTTOM", 0, 1)
	b.when = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(b.when, 11, "OUTLINE")
	b.when:SetPoint("TOP", 0, -2)
	b.when:SetTextColor(1, 0.82, 0.1)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(G.Name(id), 1, 1, 1)
		if GameTooltip.SetSpellByID then pcall(GameTooltip.SetSpellByID, GameTooltip, id) end
		for _, line in ipairs(self.lines or {}) do GameTooltip:AddLine(line, 1, 0.82, 0.1, true) end
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

local function build()
	win = CreateFrame("Frame", "ClassEverythingTalents", UIParent)
	win:SetSize(WIDTH, 500)
	win:SetPoint("CENTER", 0, 60)
	win:SetFrameStrata("DIALOG")
	win:SetClampedToScreen(true)
	win:EnableMouse(true)
	FX.Movable(win)
	if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingTalents") end
	local chrome = FX.Window(win, { title = "Talent guide", subtitle = true, icon = "Interface\\Icons\\INV_Misc_Book_11", header = 38, accent = { 0.41, 0.8, 0.94 } })
	win.title, win.subtitle = chrome.title, chrome.subtitle
	local function step(by)
		local n = #G.CHOICES
		db().build = ((tonumber(db().build) or 1) - 1 + by) % n + 1
		G.Forget()
		ME:Fire("TALENTS_UPDATED")
	end
	win.next = FX.Button(win, ">", 22, 20)
	win.next:SetPoint("TOPRIGHT", -34, -9)
	win.next:SetScript("OnClick", function() step(1) end)
	win.choice = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(win.choice, 11)
	win.choice:SetSize(190, 14)
	win.choice:SetPoint("RIGHT", win.next, "LEFT", -4, 0)
	win.choice:SetWordWrap(false)
	win.prev = FX.Button(win, "<", 22, 20)
	win.prev:SetPoint("RIGHT", win.choice, "LEFT", -4, 0)
	win.prev:SetScript("OnClick", function() step(-1) end)
	win.trees = {}
	for i, t in ipairs(TREES) do
		local fs = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		FX.Font(fs, 12)
		fs:SetPoint("TOPLEFT", LEFT + (i - 1) * TREE_W, -(TOP - 24))
		fs:SetTextColor(t[2], t[3], t[4])
		win.trees[i] = fs
	end
	win.cells = {}
	for id in pairs(T) do win.cells[id] = cell(id) end
	win.info = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(win.info, 11)
	win.info:SetJustifyH("LEFT")
	win.info:SetJustifyV("TOP")
	win.info:SetWidth(WIDTH - 2 * LEFT)
	win.info:SetSpacing(3)
	win.info:SetPoint("TOPLEFT", LEFT, -(TOP + 7 * STEP + 2))
	win:Hide()
end

function G:Refresh()
	if not (win and win:IsShown()) then return end
	local s = self:Status()
	win.choice:SetText(G.CHOICES[tonumber(db().build) or 1] or G.CHOICES[1])
	if not s then
		win.subtitle:SetText("Your talents cannot be read right now (they start at level 10).")
		win.info:SetText("")
		for _, c in pairs(win.cells) do c:Hide() end
		return
	end
	win.subtitle:SetText(("%s%s"):format(s.build[1], s.left > 0 and ("  |cffffd100%d point%s to spend|r"):format(s.left, s.left == 1 and "" or "s") or ""))
	local now, want = { 0, 0, 0 }, { 0, 0, 0 }
	local first = {}
	for i, p in ipairs(s.path) do first[p.id] = first[p.id] or { i = i, p = p } end
	for id, c in pairs(win.cells) do
		local t, r, goal, f = T[id], s.ranks[id] or 0, s.build.target[id] or 0, first[id]
		now[t[1]], want[t[1]] = now[t[1]] + r, want[t[1]] + goal
		c:Show()
		c.icon:SetTexture(iconOf(id))
		local inBuild = goal > 0 or r > 0
		c.icon:SetDesaturated(not inBuild)
		c:SetAlpha(inBuild and 1 or 0.28)
		c.shade:SetShown(inBuild)
		c.rank:SetText(inBuild and ("%d/%d"):format(r, math.max(goal, 0)) or "")
		c.when:SetText(f and (f.p.level and tostring(f.p.level) or "now") or "")
		c.lines = {}
		if r > goal then
			c.border:SetColor(1, 0.35, 0.3, 1)
			c.rank:SetTextColor(1, 0.5, 0.45)
			c.lines[1] = goal > 0 and ("The build stops at %d here."):format(goal) or "Not in this build."
		elseif f and f.i == 1 then
			c.border:SetColor(1, 0.82, 0.1, 1)
			c.rank:SetTextColor(1, 0.82, 0.1)
			c.lines[1] = f.p.level and ("Your next point, at level %d."):format(f.p.level) or "Your next point goes here."
		elseif goal > 0 and r >= goal then
			c.border:SetColor(0.3, 0.9, 0.4, 0.9)
			c.rank:SetTextColor(0.5, 1, 0.55)
			c.lines[1] = goal < t[4] and ("Done: the build wants %d of %d."):format(goal, t[4]) or "Done."
		else
			c.border:SetColor(1, 1, 1, goal > 0 and 0.35 or 0.08)
			c.rank:SetTextColor(0.85, 0.85, 0.9)
			c.lines[1] = goal == 0 and "Not in this build." or f and ("From level %d."):format(f.p.level or s.level) or "Not reached by level 60 with your points as they are."
		end
	end
	for i, fs in ipairs(win.trees) do fs:SetText(("%s  |cff999999%d of %d|r"):format(TREES[i][1], now[i], want[i])) end
	local lines, list = {}, {}
	for i, r in ipairs(self:Runs(s.path)) do
		if i > 8 then list[#list + 1] = "..." break end
		list[#list + 1] = runText(r)
	end
	lines[1] = #list > 0 and "|cffffd100What comes next.|r " .. table.concat(list, "  |cff666666/|r  ")
		or (s.left > 0 and "The build is complete: this point is yours to place." or "The build is complete.")
	local o = outsideText(s)
	if o then lines[#lines + 1] = "|cffff7766" .. o .. "|r" end
	lines[#lines + 1] = "|cff888888The numbers on the icons: the level at which that talent's next point comes. Green: done. Red: not in the build. Builds and order: Method's mage guides. They are made for level 60; the arrows at the top show the others.|r"
	win.info:SetText(table.concat(lines, "\n"))
	win:SetHeight(TOP + 7 * STEP + 2 + FX.TextHeight(win.info) + 14)
end

function G:IsShown() return win ~= nil and win:IsShown() and true or false end
function G:Open()
	if not win then build() end
	G.Forget()
	win:Show()
	self:Refresh()
end
function G:Toggle()
	if self:IsShown() then win:Hide() else self:Open() end
end

-- /ce talents list: the same in chat.
function G:Print()
	local s = self:Status()
	if not s then ME:Print("Your talents cannot be read right now (they start at level 10).") return end
	ME:Print(("Talent guide: %s%s, %d points spent, %d to spend."):format(s.build[1], s.auto and " (picked by your talents)" or "", s.spent, s.left))
	for _, r in ipairs(self:Runs(s.path)) do ME:Print("  " .. runText(r)) end
	if #s.path == 0 then ME:Print("  The build is complete.") end
	local o = outsideText(s)
	if o then ME:Print("  " .. o) end
end

function G:ApplySettings()
	G.Forget()
	self:Refresh()
end

function G:OnLogin()
	ME:Listen("TALENTS_UPDATED", function()
		G.Forget()
		G:Refresh()
		if ME.Reminders and ME.Reminders.Queue then ME.Reminders.Queue() end
	end)
	-- The point arrives a moment after the level-up, and the banners for the
	-- level itself and for the trainer come first.
	ME:On("PLAYER_LEVEL_UP", function()
		G.Forget()
		ME.After(4, function() ME.Call("talent guide", function() G.Forget() G:Announce() end) end)
	end)
	ME.NewTicker(0.4, function() ME.Call("talent mark", placeMark) end)
end
