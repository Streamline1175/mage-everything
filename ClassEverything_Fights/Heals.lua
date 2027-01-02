-- Class Everything, Fights: heal suggestions for your group.
--
-- In a fight nobody's health can be read, by any addon. The game does draw
-- by it, though: each row holds one icon per health band (hurt, badly hurt,
-- nearly dead), and the game itself shows the one that fits. So the right
-- heal stands beside each name, while the add-on never learns who is hurt:
-- it cannot sort the rows, or say who comes first. Your own heals over time
-- are known, and what is still running is not suggested again.
--
-- The rows are for looking only: heal with your own frames, keys or macros.
local ME = ClassEverything
local Heals = ME:NewModule("Heals")
local F, S, FX = ME.Fight, ME.state, ME.FX
local Plain, Bool, Try = ME.Plain, ME.Bool, ME.Try

local UNITS = { "player", "party1", "party2", "party3", "party4" }
local WIDTH, ROW, ICON = 172, 24, 22
local root, title
local rows, curves = {}, {}

-- 1 for a health share between lo and hi, 0 outside.
local function band(lo, hi)
	local key = lo * 1000 + hi
	if curves[key] ~= nil then return curves[key] or nil end
	local c
	if C_CurveUtil and C_CurveUtil.CreateCurve then
		c = C_CurveUtil.CreateCurve()
		if Enum.LuaCurveType and c.SetType then c:SetType(Enum.LuaCurveType.Step) end
		if lo > 0 then c:AddPoint(0, 0) c:AddPoint(lo, 1) else c:AddPoint(0, 1) end
		c:AddPoint(hi, 0)
		c:AddPoint(1, 0)
	end
	curves[key] = c or false
	return c
end

local function makeRow(i)
	local r = CreateFrame("Frame", nil, root)
	r:SetSize(WIDTH, ROW)
	r:SetPoint("TOPLEFT", 0, -(i - 1) * (ROW + 2))
	r.bar = CreateFrame("StatusBar", nil, r)
	r.bar:SetPoint("TOPLEFT", 0, -2)
	r.bar:SetPoint("BOTTOMRIGHT", -(ICON + 6), 2)
	r.bar:SetStatusBarTexture(FX.BAR)
	local bg = r.bar:CreateTexture(nil, "BACKGROUND")
	bg:SetPoint("TOPLEFT", -1, 1)
	bg:SetPoint("BOTTOMRIGHT", 1, -1)
	bg:SetColorTexture(0, 0, 0, 0.7)
	r.name = r.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.name:SetPoint("LEFT", 5, 0)
	r.name:SetPoint("RIGHT", -30, 0)
	r.name:SetJustifyH("LEFT")
	r.name:SetWordWrap(false)
	r.hot = r.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.hot:SetPoint("RIGHT", -4, 0)
	r.hot:SetTextColor(0.45, 1, 0.55)
	r.icons = {}
	rows[i] = r
	return r
end

local function iconFor(r, n)
	local icon = r.icons[n]
	if icon then return icon end
	icon = FX.Icon(r, ICON)
	icon.cd:Hide()
	icon.border = FX.Border(icon, 1, 0, 0, 0, 1)
	icon:SetPoint("RIGHT")
	icon.keybind = icon.top:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
	icon.keybind:SetPoint("TOPRIGHT", -1, -1)
	icon.keybind:SetTextColor(1, 1, 1)
	icon:SetAlpha(0)
	r.icons[n] = icon
	return icon
end

-- The heal for one band on one unit: the first of its list that is known,
-- ready when it has to be, and not already running. without: stands in for
-- a spell you have not learned yet.
local function pick(list, unit)
	for i = 3, #list do
		local e = list[i]
		local key = type(e) == "table" and e[1] or e
		if ME.Known(key) then
			local fine = true
			if type(e) == "table" then
				if e.without and ME.Known(e.without) then fine = false end
				if e.hot and F.on(unit, key) > 1.5 then fine = false end
				if fine and e.over then
					fine = false
					for _, k in ipairs(e.over) do if F.on(unit, k) > 0 then fine = true break end end
				end
			end
			if fine then
				local ok, why = ME.Ready(key)
				if ok or (why ~= "mana" and why ~= "unusable" and not (type(e) == "table" and e.ready)) then return key end
			end
		end
	end
end

local function setAlpha(frame, fn, ...) frame:SetAlpha(fn(...)) end
local function setHealth(bar, unit)
	bar:SetMinMaxValues(0, UnitHealthMax(unit))
	bar:SetValue(UnitHealth(unit))
end
local function showIn(icon, unit, lo, hi)
	local curve = band(lo, hi)
	if curve and UnitHealthPercent and pcall(setAlpha, icon, UnitHealthPercent, unit, true, curve) then return end
	local hp, max = Plain((Try(UnitHealth, unit))), Plain((Try(UnitHealthMax, unit)))
	local v = hp and max and max > 0 and hp / max
	icon:SetAlpha(v and v >= lo and v < hi and 1 or 0)
end

local SAMPLE = { { "You", "PRIEST", 0.9 }, { "Tank", "WARRIOR", 0.4 }, { "Rogue", "ROGUE", 0.7 }, { "Hunter", "HUNTER", 1 }, { "Mage", "MAGE", 0.2 } }

local function paint(i, unit, bands)
	local r = rows[i] or makeRow(i)
	local demo = ME.demo and SAMPLE[i]
	if not demo and not (unit == "player" or Bool(UnitExists(unit))) then r:Hide() return end
	local name, class
	if demo then name, class = demo[1], demo[2]
	else
		name = Plain((Try(UnitName, unit)))
		local _, c = Try(UnitClass, unit)
		class = Plain(c)
	end
	name = name or unit
	if r.who ~= name or r.class ~= class then
		r.who, r.class = name, class
		local c = (rawget(_G, "RAID_CLASS_COLORS") or {})[class or ""]
		r.bar:SetStatusBarColor(c and c.r * 0.6 or 0.2, c and c.g * 0.6 or 0.5, c and c.b * 0.6 or 0.25)
		r.name:SetText(name)
	end
	local gone = not demo and (Bool(UnitIsDeadOrGhost(unit)) or unit ~= "player" and Bool(Try(rawget(_G, "UnitIsConnected"), unit)) == false)
	if demo then r.bar:SetMinMaxValues(0, 1) r.bar:SetValue(demo[3]) else pcall(setHealth, r.bar, unit) end

	local quick = bands.quick and ME.Proc(bands.quick[1]) and bands.quick[2]
	local range -- of your first heal in the list that has one
	local n = 0
	for b = 1, #bands do
		local icon = iconFor(r, b)
		local key = not gone and pick(bands[b], unit)
		if key and quick and b > 1 then key = quick end
		if key then
			n = n + 1
			if icon.key ~= key then
				icon.key = key
				icon.tex:SetTexture(ME.SpellIcon(key))
				icon.keybind:SetText(ME.Keybind(key) or "")
				local red = bands[b][1] == 0
				icon.border:SetColor(red and 1 or 0, red and 0.15 or 0, red and 0.1 or 0, 1)
			end
			if range == nil and not demo and unit ~= "player" then
				local v = Try(C_Spell.IsSpellInRange, ME.Spell(key), unit)
				range = Plain(v)
			end
			icon:Show()
			if demo then icon:SetAlpha(demo[3] >= bands[b][1] and demo[3] < bands[b][2] and 1 or 0)
			else showIn(icon, unit, bands[b][1], bands[b][2]) end
		else icon:Hide() end
	end
	-- The heal over time that runs out first.
	local text = ""
	if not gone and not demo then
		local least
		for key in pairs(F.kit.onGroup) do
			local v = F.on(unit, key)
			if v > 0 and v < 100 and (not least or v < least) then least = v end
		end
		if least then text = ("%d"):format(math.ceil(least)) end
	end
	if r.hotText ~= text then r.hotText = text r.hot:SetText(text) end
	r:SetAlpha(gone and 0.25 or range == false and 0.4 or 1)
	r.inRange = range
	r:Show()
end

function Heals:Update()
	if not root then return end
	local kit, db = F.kit, ME.db.heals
	local bands = kit and F.bands()
	local show = db.enabled and bands and (ME.demo or (F.healing() or db.always) and not Bool(UnitIsDeadOrGhost("player")))
	if not show then
		if root:IsShown() then root:Hide() end
		return
	end
	root:Show()
	root:SetAlpha((S.inCombat or ME.demo) and 1 or 0.55)
	for i, unit in ipairs(UNITS) do paint(i, unit, bands) end
end

function Heals:Rows() return rows end

function Heals:ApplySettings()
	if not root then return end
	root:SetScale(ME.db.heals.scale or 1)
	self:Update()
end

function Heals:OnLogin()
	if not (F.kit and F.kit.heals) then return end
	root = CreateFrame("Frame", "ClassEverythingHeals", UIParent)
	root:SetSize(WIDTH, 5 * (ROW + 2))
	root:Hide()
	ME:MakeMovable(root, "heals", "Heal suggestions", "CENTER", -290, -170)
	title = root:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	title:SetPoint("BOTTOMLEFT", root, "TOPLEFT", 0, 2)
	title:SetText("Heals")
	self:ApplySettings()
	ME.NewTicker(0.15, function() Heals:Update() end)
	ME:Listen("DEMO", function() Heals:Update() end)
	local function rekey() for _, r in ipairs(rows) do for _, icon in ipairs(r.icons) do icon.key = nil end end end
	ME:On("UPDATE_BINDINGS", function() ME.After(1, rekey) end)
	ME:On("ACTIONBAR_SLOT_CHANGED", function() ME.After(1, rekey) end)
	ME:Listen("SPELLS_UPDATED", rekey)
end
