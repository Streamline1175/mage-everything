-- ClassEverything: Herbalism and Mining trainers on both continents.
--
-- Only the professions you have learned: a trainer list (/ce trainers)
-- sorted by how far each is from you, pins on the world map and, when you
-- are near one, on the minimap. The list says what you can train next, and
-- whether you can train it now; click a trainer for a waypoint.
--
-- Where they stand comes from QuestieDB's Forever data (its NPC database
-- with the Forever corrections, client 1.60.1). How far each one teaches
-- is in that data only for Forever's new Junior trainers (Apprentice); for
-- the rest it is a guess, marked "?", until you open their training
-- window: then what they offer is remembered (account-wide).
local ME = ClassEverything
local Trainers = ME:NewModule("Trainers")
local FX = ME.FX

local function db() return ME.db.herbs end
local function G(name) return rawget(_G, name) end

local RANK = { "Apprentice", "Journeyman", "Expert", "Artisan" }
local CAP = { [75] = 1, [150] = 2, [225] = 3, [300] = 4 }
-- What the next rank needs: skill, level (as Herbs.lua and Mining.lua).
local NEED = { [2] = { 50, 10 }, [3] = { 125, 20 }, [4] = { 200, 35 } }
local PROF = {
	herb = { name = "Herbalism", icon = 136246, r = 0.35, g = 0.85, b = 0.45 },
	ore = { name = "Mining", icon = 136248, r = 0.85, g = 0.72, b = 0.45 },
}
Trainers.RANK = RANK

-- { npc ID, name, title, friendly to (A, H or AH), map, x, y, kind, top rank (1-4), rank known }
local LIST = {
	{ 2114, "Faruza", "Apprentice Herbalist", "H", 1420, 0.5979, 0.5212, "herb", 2, false },
	{ 812, "Alma Jainrose", "Herbalism Trainer", "A", 1433, 0.1660, 0.4577, "herb", 3, false },
	{ 4204, "Firodren Mooncaller", "Herbalism Trainer", "A", 1457, 0.4795, 0.6803, "herb", 3, false },
	{ 1218, "Herbalist Pomeroy", "Herbalism Trainer", "A", 1429, 0.3996, 0.4841, "herb", 3, false },
	{ 3404, "Jandi", "Herbalism Trainer", "H", 1454, 0.5562, 0.3946, "herb", 3, false },
	{ 3013, "Komin Winterhoof", "Herbalism Trainer", "H", 1456, 0.4995, 0.4041, "herb", 3, false },
	{ 4614, "Martha Alliestar", "Herbalism Trainer", "H", 1458, 0.5400, 0.4955, "herb", 3, false },
	{ 5137, "Reyna Stonebranch", "Herbalism Trainer", "A", 1455, 0.5590, 0.5913, "herb", 3, false },
	{ 8146, "Ruw", "Herbalism Trainer", "H", 1444, 0.7598, 0.4333, "herb", 4, false },
	{ 5502, "Shylamiir", "Herbalism Trainer", "A", 1453, 0.3150, 0.6261, "herb", 3, false },
	{ 5566, "Tannysa", "Herbalism Trainer", "A", 1453, 0.5429, 0.8410, "herb", 3, false },
	{ 1458, "Telurinon Moonshadow", "Herbalism Trainer", "A", 1437, 0.0799, 0.5584, "herb", 3, false },
	{ 2390, "Aranae Venomblood", "Herbalist", "H", 1424, 0.6171, 0.1952, "herb", 2, false },
	{ 4898, "Brant Jasperbloom", "Herbalist", "A", 1445, 0.6401, 0.4753, "herb", 2, false },
	{ 3965, "Cylania Rootstalker", "Herbalist", "A", 1440, 0.5069, 0.6717, "herb", 2, false },
	{ 275321, "Edward Egan", "Herbalist", "A", 1416, 0.1840, 0.6320, "herb", 2, false },
	{ 257021, "Halassa Fernbreeze", "Herbalist", "AH", 2521, 0.4296, 0.4354, "herb", 2, false },
	{ 1473, "Kali Healtouch", "Herbalist", "A", 1432, 0.3647, 0.4854, "herb", 2, false },
	{ 3604, "Malorne Bladeleaf", "Herbalist", "A", 1438, 0.5772, 0.6064, "herb", 2, false },
	{ 12025, "Malvor", "Herbalist", "AH", 1450, 0.4542, 0.4697, "herb", 4, false },
	{ 3185, "Mishiki", "Herbalist", "H", 1411, 0.5544, 0.7508, "herb", 2, false },
	{ 254345, "Syriel Nightrain", "Herbalist", "AH", 2521, 0.5780, 0.7540, "herb", 2, false },
	{ 267335, "Eleyna Duskbreeze", "Junior Herbalism Trainer", "A", 1438, 0.5986, 0.4131, "herb", 1, true },
	{ 267338, "Emrys Flintbeard", "Junior Herbalism Trainer", "A", 1426, 0.2895, 0.6659, "herb", 1, true },
	{ 267326, "Florence Nightshade", "Junior Herbalism Trainer", "H", 1420, 0.3246, 0.6514, "herb", 1, true },
	{ 267332, "Garan Sunstrider", "Junior Herbalism Trainer", "H", 1412, 0.4413, 0.7797, "herb", 1, true },
	{ 247223, "Nancy Songflower", "Junior Herbalism Trainer", "A", 1429, 0.5241, 0.4387, "herb", 1, true },
	{ 267329, "Zor'la", "Junior Herbalism Trainer", "H", 1411, 0.4266, 0.6739, "herb", 1, true },
	{ 267334, "Fanorran Stilloak", "Junior Mining Trainer", "A", 1438, 0.5816, 0.4142, "ore", 1, true },
	{ 247226, "Kelsey Fargo", "Junior Mining Trainer", "A", 1429, 0.4718, 0.3216, "ore", 1, true },
	{ 267328, "Norzsh", "Junior Mining Trainer", "H", 1411, 0.4053, 0.6814, "ore", 1, true },
	{ 267337, "Sally Swiftwrench", "Junior Mining Trainer", "A", 1426, 0.2893, 0.6772, "ore", 1, true },
	{ 267331, "Vartha Rockmane", "Junior Mining Trainer", "H", 1412, 0.4429, 0.7836, "ore", 1, true },
	{ 267325, "Walter Mason", "Junior Mining Trainer", "H", 1420, 0.3222, 0.6582, "ore", 1, true },
	{ 255891, "Grungle", "Miner", "A", 2548, 0.7760, 0.5180, "ore", 2, false },
	{ 3555, "Johan Focht", "Miner", "H", 1421, 0.4341, 0.4045, "ore", 2, false },
	{ 3175, "Krunn", "Miner", "H", 1411, 0.5181, 0.4088, "ore", 2, false },
	{ 257022, "Messana Crestwind", "Miner", "AH", 2521, 0.4460, 0.4460, "ore", 2, false },
	{ 8128, "Pikkle", "Miner", "AH", 1446, 0.5108, 0.2810, "ore", 4, false },
	{ 3001, "Brek Stonehoof", "Mining Trainer", "H", 1456, 0.3437, 0.5790, "ore", 3, false },
	{ 1681, "Brock Stoneseeker", "Mining Trainer", "A", 1432, 0.3702, 0.4781, "ore", 3, false },
	{ 4598, "Brom Killian", "Mining Trainer", "H", 1458, 0.5603, 0.3745, "ore", 3, false },
	{ 1701, "Dank Drizzlecut", "Mining Trainer", "A", 1426, 0.6932, 0.5546, "ore", 3, false },
	{ 5513, "Gelman Stonehand", "Mining Trainer", "A", 1453, 0.5925, 0.3783, "ore", 3, false },
	{ 4254, "Geofram Bouldertoe", "Mining Trainer", "A", 1455, 0.5000, 0.2629, "ore", 3, false },
	{ 252388, "Halavuul Cragwind", "Mining Trainer", "AH", 2521, 0.6544, 0.8047, "ore", 3, false },
	{ 6297, "Kurdram Stonehammer", "Mining Trainer", "A", 1439, 0.3825, 0.4101, "ore", 3, false },
	{ 3357, "Makaru", "Mining Trainer", "H", 1454, 0.7312, 0.2608, "ore", 3, false },
	{ 3137, "Matt Johnson", "Mining Trainer", "A", 1431, 0.7405, 0.4962, "ore", 3, false },
	{ 5392, "Yarr Hammerstone", "Mining Trainer", "A", 1426, 0.5001, 0.5031, "ore", 3, false },
	{ 2856, "Angrun", "Superior Herbalist", "H", 1434, 0.3225, 0.2743, "herb", 3, false },
	{ 908, "Flora Silverwind", "Superior Herbalist", "AH", 1434, 0.2772, 0.7786, "herb", 3, false },
}
Trainers.LIST = LIST

-- Classic zone maps by continent (when the game does not say).
local KALIMDOR = {}
for _, m in ipairs({ 1411, 1412, 1413, 1438, 1439, 1440, 1441, 1442, 1443, 1444, 1445, 1446, 1447, 1448, 1449, 1450, 1451, 1452, 1454, 1456, 1457, 2482, 2652 }) do KALIMDOR[m] = true end
local EASTERN = {}
for _, m in ipairs({ 1416, 1417, 1418, 1419, 1420, 1421, 1422, 1423, 1424, 1425, 1426, 1427, 1428, 1429, 1430, 1431, 1432, 1433, 1434, 1435, 1436, 1437, 1453, 1455, 1458, 2548 }) do EASTERN[m] = true end

---------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------
local function seen()
	ME.root.trainerSeen = ME.root.trainerSeen or {}
	return ME.root.trainerSeen
end

-- How far a trainer teaches (1-4) and whether that is known.
function Trainers.Rank(t)
	local s = seen()[t[1]]
	if s then return s, true end
	return t[9], t[10]
end

-- Your rank in a profession: skill, cap, rank (1-4) or nil.
local function standing(kind)
	local skill, cap
	if kind == "ore" then skill, cap = ME.Mining:Skill() else skill, cap = ME.Herbs:Skill() end
	if not skill then return nil end
	return skill, cap, CAP[cap] or 1
end
Trainers.Standing = standing

-- The kinds whose profession you have learned.
function Trainers.Kinds()
	local out = {}
	for _, k in ipairs({ "herb", "ore" }) do if standing(k) then out[#out + 1] = k end end
	return out
end

local function side()
	local f = ME.Plain((UnitFactionGroup("player")))
	return f == "Horde" and "H" or (f == "Alliance" and "A" or nil)
end
local function friendly(t)
	local me = side()
	return not me or t[4]:find(me, 1, true) ~= nil
end

local names = {}
local function zoneName(map)
	if names[map] then return names[map] end
	local C = G("C_Map")
	local info = C and C.GetMapInfo and ME.Try(C.GetMapInfo, map)
	local n = type(info) == "table" and ME.Plain(info.name)
	names[map] = type(n) == "string" and n or ("Map " .. map)
	return names[map]
end

local conts = {}
-- The continent a zone map is on: the game's map tree, else the zone lists.
local function continentOf(map)
	if conts[map] then return conts[map] end
	local name
	local C = G("C_Map")
	if C and C.GetMapInfo then
		local m, guard = map, 0
		while m and guard < 8 do
			local info = ME.Try(C.GetMapInfo, m)
			if type(info) ~= "table" then break end
			if ME.Plain(info.mapType) == 2 then name = ME.Plain(info.name) break end
			m, guard = ME.Plain(info.parentMapID), guard + 1
		end
	end
	if type(name) ~= "string" then
		name = KALIMDOR[map] and "Kalimdor" or (EASTERN[map] and "Eastern Kingdoms" or "Other lands")
	end
	conts[map] = name
	return name
end
Trainers.ContinentOf = continentOf

-- World position (continent, yards) of a point on a zone map.
local function worldPos(map, x, y)
	local C = G("C_Map")
	if not (C and C.GetWorldPosFromMapPos and G("CreateVector2D")) then return nil end
	local ok, inst, pos = pcall(C.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
	if not ok or type(pos) ~= "table" or not pos.GetXY then return nil end
	local a, b = pos:GetXY()
	a, b = ME.Plain(a), ME.Plain(b)
	if type(a) ~= "number" or type(b) ~= "number" then return nil end
	return ME.Plain(inst), a, b
end

-- Yards from you to a trainer (same continent only), or nil.
local function yardsTo(t, me)
	if not me then return nil end
	if me.map == t[5] then
		local w, h = ME.HerbMap.MapSize(t[5])
		return math.sqrt(((t[6] - me.x) * w) ^ 2 + ((t[7] - me.y) * h) ^ 2)
	end
	t.wp = t.wp or { worldPos(t[5], t[6], t[7]) }
	local inst, a, b = t.wp[1], t.wp[2], t.wp[3]
	if not a or not me.wa or inst ~= me.inst then return nil end
	return math.sqrt((a - me.wa) ^ 2 + (b - me.wb) ^ 2)
end

local function whereAmI()
	local map, x, y = ME.HerbMap.Here()
	if not map then return nil end
	local inst, a, b = worldPos(map, x, y)
	return { map = map, x = x, y = y, inst = inst, wa = a, wb = b, cont = continentOf(map) }
end

-- Trainers of the professions you know (your side's, unless every side is
-- asked for), with distance and whether each teaches past what you have.
function Trainers:List(kinds, all)
	local want = {}
	for _, k in ipairs(kinds or self.Kinds()) do want[k] = true end
	local me = whereAmI()
	local out = {}
	for _, t in ipairs(LIST) do
		if want[t[8]] and (all or friendly(t)) then
			local top, known = Trainers.Rank(t)
			local _, _, mine = standing(t[8])
			out[#out + 1] = { t = t, kind = t[8], top = top, known = known, more = mine and top > mine,
				yards = yardsTo(t, me), cont = continentOf(t[5]), zone = zoneName(t[5]), here = me and me.map == t[5] }
		end
	end
	local myCont = me and me.cont
	table.sort(out, function(a, b)
		local ca, cb = a.cont == myCont, b.cont == myCont
		if ca ~= cb then return ca end
		if (a.yards ~= nil) ~= (b.yards ~= nil) then return a.yards ~= nil end
		if a.yards and b.yards and a.yards ~= b.yards then return a.yards < b.yards end
		if a.cont ~= b.cont then return a.cont < b.cont end
		if a.zone ~= b.zone then return a.zone < b.zone end
		return a.t[2] < b.t[2]
	end)
	return out, me
end

-- What you can train next in a profession: rank name, needs, whether you
-- can now, and the nearest trainer that teaches it (or nil).
function Trainers:Next(kind)
	local skill, cap, rank = standing(kind)
	if not skill then return nil end
	local nxt = rank + 1
	if nxt > 4 then return { done = true, skill = skill, cap = cap } end
	local need = NEED[nxt]
	local level = ME.Plain(UnitLevel("player")) or 1
	local info = { rank = RANK[nxt], need = need[1], level = need[2], skill = skill, cap = cap,
		ready = skill >= need[1] and level >= need[2], capped = skill >= cap }
	for _, e in ipairs((self:List({ kind }))) do
		if e.top >= nxt then info.at = e break end
	end
	return info
end

local function distText(y)
	if not y then return "" end
	if y < 1000 then return ("%d yd"):format(y + 0.5) end
	return ("%.1f km"):format(y / 1094)
end
Trainers.DistText = distText

-- One line for a profession: "Herbalism 148/150: train Expert (125, level
-- 20) - you can now: Komin Winterhoof, Thunder Bluff, 1.2 km".
function Trainers:NextText(kind)
	local n = self:Next(kind)
	if not n then return nil end
	local P = PROF[kind]
	if n.done then return ("%s %d/%d: fully trained."):format(P.name, n.skill, n.cap) end
	local head = ("%s %d/%d: %s at skill %d and level %d"):format(P.name, n.skill, n.cap, n.rank, n.need, n.level)
	local state = n.ready and (n.capped and " - |cffffd100train it now|r" or " - you can train it now") or ""
	local at = n.at and (": nearest %s (%s%s%s)"):format(n.at.t[2], n.at.zone, n.at.yards and (", " .. distText(n.at.yards)) or "",
		n.at.known and "" or ", rank not seen yet") or ""
	return head .. state .. at
end

---------------------------------------------------------------------------
-- Seeing what a trainer teaches (its training window)
---------------------------------------------------------------------------
local RANK_OF = {}
for i, r in ipairs(RANK) do RANK_OF[r] = i end
local function npcID(unit)
	local guid = ME.Plain((ME.Try(UnitGUID, unit)))
	if type(guid) ~= "string" then return nil end
	return tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)"))
end
local BY_NPC = {}
for _, t in ipairs(LIST) do BY_NPC[t[1]] = t end

function Trainers:OnTrainerShow()
	local id = npcID("npc")
	local t = id and BY_NPC[id]
	if not t then return end
	local num, info = G("GetNumTrainerServices"), G("GetTrainerServiceInfo")
	if not (num and info) then return end
	local P = PROF[t[8]].name
	local best = 0
	for i = 1, math.min(tonumber(ME.Plain((ME.Try(num)))) or 0, 60) do
		local name, sub = ME.Try(info, i)
		name, sub = ME.Plain(name), ME.Plain(sub)
		if name == P and type(sub) == "string" then
			for word in sub:gmatch("%a+") do
				if RANK_OF[word] and RANK_OF[word] > best then best = RANK_OF[word] end
			end
		end
	end
	if best > 0 then
		local s = seen()
		if (s[id] or 0) < best then
			s[id] = best
			ME:Print(("%s teaches %s up to %s (remembered for the trainer list)."):format(t[2], P, RANK[best]))
			self:Refresh()
		end
	end
end

---------------------------------------------------------------------------
-- Pins
---------------------------------------------------------------------------
local worldPins, miniPins = {}, {}
local function makePin(parent, size)
	local p = CreateFrame("Button", nil, parent)
	p:SetSize(size, size)
	p.ring = p:CreateTexture(nil, "BACKGROUND")
	p.ring:SetPoint("TOPLEFT", -2, 2)
	p.ring:SetPoint("BOTTOMRIGHT", 2, -2)
	p.ring:SetColorTexture(0, 0, 0, 1)
	p.tex = p:CreateTexture(nil, "ARTWORK")
	p.tex:SetAllPoints()
	p.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	p:SetScript("OnEnter", function(self)
		local e = self.e
		if not e then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(e.t[2])
		GameTooltip:AddLine(e.t[3], 1, 0.82, 0)
		GameTooltip:AddDoubleLine("Teaches up to", RANK[e.top] .. (e.known and "" or " (not seen yet)"), 1, 1, 1, 1, 1, 1)
		if e.yards then GameTooltip:AddDoubleLine("From you", distText(e.yards), 1, 1, 1, 1, 1, 1) end
		if e.more then GameTooltip:AddLine("Teaches past your rank.", 0.45, 1, 0.55) end
		GameTooltip:AddLine("Click for a waypoint.", 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	p:SetScript("OnLeave", function() GameTooltip:Hide() end)
	p:SetScript("OnClick", function(self) if self.e then Trainers:Waypoint(self.e) end end)
	p:Hide()
	return p
end
local function dress(p, e)
	p.e = e
	local P = PROF[e.kind]
	p.tex:SetTexture(P.icon)
	if e.more then p.ring:SetColorTexture(1, 0.82, 0.25, 1) else p.ring:SetColorTexture(P.r * 0.6, P.g * 0.6, P.b * 0.6, 1) end
end

function Trainers:Waypoint(e)
	local ok, how = ME.Providers:Waypoint(e.t[5], e.t[6], e.t[7], ("%s (%s)"):format(e.t[2], e.t[3]))
	if ok then ME:Print(("Waypoint: %s, %s in %s%s (%s)."):format(e.t[2], e.t[3], e.zone, e.yards and (", " .. distText(e.yards)) or "", how))
	else ME:Print("Could not set a waypoint there.") end
	return ok
end

local function worldCanvas()
	local wm = G("WorldMapFrame")
	if type(wm) ~= "table" or not wm.GetCanvas then return nil end
	local ok, c = pcall(wm.GetCanvas, wm)
	return ok and c or nil, wm
end

function Trainers:RefreshWorld()
	local canvas, wm = worldCanvas()
	for _, p in ipairs(worldPins) do p:Hide() end
	if not canvas or db().trainerPins == false or not wm:IsShown() then return end
	local ok, map = pcall(wm.GetMapID, wm)
	if not ok or not map then return end
	local kinds = self.Kinds()
	if #kinds == 0 then return end
	local w, h = canvas:GetWidth(), canvas:GetHeight()
	local cs = (canvas.GetScale and canvas:GetScale()) or 1
	if not cs or cs <= 0 then cs = 1 end
	local scale = 1 / cs
	local n = 0
	for _, e in ipairs((self:List(kinds))) do
		if e.t[5] == map then
			n = n + 1
			local p = worldPins[n]
			if not p then
				p = makePin(canvas, 16)
				p:SetFrameStrata("HIGH")
				worldPins[n] = p
			end
			dress(p, e)
			p:SetScale(scale)
			p:ClearAllPoints()
			p:SetPoint("CENTER", canvas, "TOPLEFT", e.t[6] * w / scale, -e.t[7] * h / scale)
			p:Show()
		end
	end
end

function Trainers:RefreshMinimap()
	for _, p in ipairs(miniPins) do p:Hide() end
	local mm = G("Minimap")
	if type(mm) ~= "table" or db().trainerMinimap == false or not mm:IsVisible() then return end
	local map, px, py = ME.HerbMap.Here()
	if not map then return end
	local kinds = self.Kinds()
	if #kinds == 0 then return end
	local w, h = ME.HerbMap.MapSize(map)
	local radius, half, facing = ME.HerbMap.MinimapView(mm)
	local n = 0
	for _, t in ipairs(LIST) do
		if t[5] == map and friendly(t) and (t[8] == kinds[1] or t[8] == kinds[2]) then
			local east, north = (t[6] - px) * w, -(t[7] - py) * h
			local d = math.sqrt(east * east + north * north)
			if d < radius * 0.92 then
				local sx, sy = east, north
				if facing then
					sx = east * math.cos(facing) + north * math.sin(facing)
					sy = -east * math.sin(facing) + north * math.cos(facing)
				end
				n = n + 1
				local p = miniPins[n]
				if not p then
					p = makePin(mm, 12)
					p:SetFrameLevel((mm:GetFrameLevel() or 1) + 6)
					miniPins[n] = p
				end
				local top, known = Trainers.Rank(t)
				local _, _, mine = standing(t[8])
				dress(p, { t = t, kind = t[8], top = top, known = known, more = mine and top > mine, yards = d, zone = zoneName(map) })
				p.mmMap, p.mmX, p.mmY = map, t[6], t[7]
				p:ClearAllPoints()
				p:SetPoint("CENTER", mm, "CENTER", sx / radius * half, sy / radius * half)
				p:Show()
			end
		end
	end
end

---------------------------------------------------------------------------
-- The list window
---------------------------------------------------------------------------
local win, rows = nil, {}
local W, H, ROW = 440, 480, 34

local function fs(parent, size, r, g, b)
	local t = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(t, size or 11)
	if r then t:SetTextColor(r, g, b) end
	t:SetJustifyH("LEFT")
	return t
end

local function makeRow(i)
	local r = CreateFrame("Button", nil, win.child)
	r:SetSize(W - 50, ROW - 2)
	r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
	r.bg = r:CreateTexture(nil, "BACKGROUND")
	r.bg:SetAllPoints()
	r.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0.02)
	r.head = fs(r, 11, 0.6, 0.6, 0.6)
	r.head:SetPoint("BOTTOMLEFT", 2, 4)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(24, 24)
	r.icon:SetPoint("LEFT", 4, 0)
	r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	r.name = fs(r, 12)
	r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, 0)
	r.name:SetWidth(220)
	r.name:SetWordWrap(false)
	r.sub = fs(r, 10, 0.7, 0.7, 0.7)
	r.sub:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, 0)
	r.sub:SetWidth(250)
	r.sub:SetWordWrap(false)
	r.rank = fs(r, 11)
	r.rank:SetPoint("TOPRIGHT", -6, -3)
	r.rank:SetJustifyH("RIGHT")
	r.dist = fs(r, 10, 0.8, 0.8, 0.8)
	r.dist:SetPoint("BOTTOMRIGHT", -6, 3)
	r.dist:SetJustifyH("RIGHT")
	r:SetScript("OnClick", function(self) if self.e then Trainers:Waypoint(self.e) end end)
	r:SetScript("OnEnter", function(self)
		if not self.e then return end
		self.bg:SetColorTexture(1, 1, 1, 0.1)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(self.e.t[2])
		GameTooltip:AddLine(("%s, %s"):format(self.e.t[3], self.e.zone), 1, 0.82, 0)
		GameTooltip:AddLine(self.e.known and ("Teaches up to %s (seen)."):format(RANK[self.e.top])
			or ("Teaches up to %s, most likely: open their training window once and it is known."):format(RANK[self.e.top]), 1, 1, 1, true)
		GameTooltip:AddLine("Click for a waypoint.", 0.5, 1, 0.55)
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", function(self)
		self.bg:SetColorTexture(1, 1, 1, self.i % 2 == 0 and 0.04 or 0.02)
		GameTooltip:Hide()
	end)
	r.i = i
	rows[i] = r
	return r
end

local function build()
	win = CreateFrame("Frame", "ClassEverythingTrainers", UIParent)
	win:SetSize(W, H)
	win:SetFrameStrata("HIGH")
	win:SetClampedToScreen(true)
	ME:MakeMovable(win, "trainers", "Trainers", "CENTER", -240, 20)
	if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingTrainers") end
	win.w = FX.Window(win, { title = "Gathering trainers", subtitle = true, icon = "Interface\\Icons\\INV_Misc_Book_09", header = 40, accent = { 0.85, 0.72, 0.45 } })
	win.next = fs(win, 11)
	win.next:SetPoint("TOPLEFT", 12, -50)
	win.next:SetWidth(W - 24)
	win.next:SetWordWrap(true)
	win.all = FX.Button(win, "Both sides", 78, 18)
	win.all:SetPoint("TOPRIGHT", win, "TOPRIGHT", -34, -12)
	win.all:SetScript("OnClick", function()
		Trainers.showAll = not Trainers.showAll
		Trainers:Refresh()
	end)
	win.all:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("Both sides")
		GameTooltip:AddLine("Also lists the other faction's trainers (they will not train you).", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	win.all:SetScript("OnLeave", function() GameTooltip:Hide() end)
	win.scroll = CreateFrame("ScrollFrame", "ClassEverythingTrainersScroll", win, "UIPanelScrollFrameTemplate")
	win.scroll:SetPoint("TOPLEFT", win.next, "BOTTOMLEFT", 0, -8)
	win.scroll:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -30, 12)
	win.child = CreateFrame("Frame", nil, win.scroll)
	win.child:SetSize(W - 50, 10)
	win.scroll:SetScrollChild(win.child)
	win:HookScript("OnShow", function() Trainers:Refresh() end)
	win:Hide()
end

function Trainers:Refresh()
	self:RefreshWorld()
	if not (win and win:IsShown()) then return end
	local kinds = self.Kinds()
	win.all:SetSelected(self.showAll == true)
	if #kinds == 0 then
		win.w.subtitle:SetText("Neither Herbalism nor Mining is learned")
		win.next:SetText("Learn Herbalism or Mining (any capital, or a Junior trainer in the starting zones) and their trainers show here, on your maps, and nearest first.")
		for _, r in ipairs(rows) do r:Hide() end
		return
	end
	local lines = {}
	for _, k in ipairs(kinds) do lines[#lines + 1] = self:NextText(k) end
	win.next:SetText(table.concat(lines, "\n"))
	local list, me = self:List(kinds, self.showAll)
	win.w.subtitle:SetText(("%d trainers%s  -  click one for a waypoint"):format(#list, me and (", nearest first from " .. zoneName(me.map)) or ""))
	local i, lastCont = 0, nil
	for _, e in ipairs(list) do
		if e.cont ~= lastCont then
			lastCont = e.cont
			i = i + 1
			local r = rows[i] or makeRow(i)
			r.e = nil
			r.head:SetText(e.cont:upper())
			r.head:Show()
			for _, part in ipairs({ r.icon, r.name, r.sub, r.rank, r.dist }) do part:Hide() end
			r.bg:SetColorTexture(1, 1, 1, 0)
			r:Show()
		end
		i = i + 1
		local r = rows[i] or makeRow(i)
		r.e = e
		r.head:Hide()
		for _, part in ipairs({ r.icon, r.name, r.sub, r.rank, r.dist }) do part:Show() end
		r.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0.02)
		r.icon:SetTexture(PROF[e.kind].icon)
		r.name:SetText(e.t[2] .. (friendly(e.t) and "" or " |cffff6060(other side)|r"))
		r.sub:SetText(("%s  -  %s"):format(e.t[3], e.zone))
		local rk = RANK[e.top] .. (e.known and "" or "?")
		r.rank:SetText(e.more and ("|cffffd100up to %s|r"):format(rk) or ("|cff999999up to %s|r"):format(rk))
		r.dist:SetText(e.here and ("|cff73ff80here|r  " .. distText(e.yards)) or distText(e.yards))
		r:Show()
	end
	for j = i + 1, #rows do rows[j]:Hide() end
	win.child:SetHeight(math.max(10, i * ROW))
end

function Trainers:Toggle()
	if not win then build() end
	if win:IsShown() then win:Hide() else win:Show() end
end
function Trainers:Shown() return win ~= nil and win:IsShown() end

-- Capped and able to train the next rank: said once per rank, with the
-- nearest trainer that teaches it.
local told = {}
function Trainers:CheckCapped()
	for _, k in ipairs(self.Kinds()) do
		local n = self:Next(k)
		if n and not n.done and n.capped and n.ready then
			local key = k .. n.rank
			if not told[key] then
				told[key] = true
				ME:Print(("%s is at its cap (%d): train %s%s. /ce trainers lists them all."):format(PROF[k].name, n.cap, n.rank,
					n.at and (" - nearest: %s, %s%s"):format(n.at.t[2], n.at.zone, n.at.yards and (", " .. distText(n.at.yards)) or "") or ""))
			end
		end
	end
end

function Trainers:ApplySettings()
	self:RefreshWorld()
	self:RefreshMinimap()
end

function Trainers:OnLogin()
	local _, wm = worldCanvas()
	if wm then
		pcall(function()
			local refresh = ME.Timed("world map: trainer pins", function() Trainers:RefreshWorld() end)
			wm:HookScript("OnShow", refresh)
			if wm.OnMapChanged then hooksecurefunc(wm, "OnMapChanged", refresh) end
			if wm.OnCanvasScaleChanged then hooksecurefunc(wm, "OnCanvasScaleChanged", refresh) end
		end)
	end
	ME.NewTicker(0.5, function() ME.Call("trainer minimap", Trainers.RefreshMinimap, Trainers) end)
	ME.HerbMap.FollowPins(miniPins) -- moved every frame with the herb pins
	ME:On("TRAINER_SHOW", function() ME.Call("trainer seen", Trainers.OnTrainerShow, Trainers) end)
	ME:Listen("PROFESSIONS_CHANGED", function() Trainers:Refresh() end)
	local function skill() ME.After(0.5, function() ME.Call("trainer cap", Trainers.CheckCapped, Trainers) Trainers:Refresh() end) end
	ME:On("CHAT_MSG_SKILL", skill)
	ME:On("SKILL_LINES_CHANGED", skill)
	ME:On("ZONE_CHANGED_NEW_AREA", function() Trainers:Refresh() end)
	ME.After(5, function() ME.Call("trainer cap", Trainers.CheckCapped, Trainers) end)
end
