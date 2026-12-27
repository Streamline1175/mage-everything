-- ClassEverything: smelt or sell.
--
-- For each smelt, what its bars bring against selling what goes into them
-- (the ore, or Copper and Tin Bars for Bronze; Coal is bought from a vendor
-- at 5s), each priced as Herb routes price herbs: the auction price after
-- the cut and deposit, weighted by how often it sells (TSM, Auctionator, a
-- fresh auction house scan), or the vendor price when that pays more. Also
-- whether a smelt still gives Mining skill.
--
-- Shown:
--   * in a panel beside the Mining (Smelting) window when you open it at a
--     forge, and with /ce smelt anywhere: the ore in your bags, what
--     smelting it all gains or loses, and the skill it would give; below,
--     every smelt you know per ore;
--   * on the tooltips of ore and bars.
--
-- Recipes, reagents and skill colours are the client's own (Forever
-- 1.60.1: its SkillLineAbility, SpellReagents and SpellEffect tables);
-- Azerothium and Heavy Thorium are from the Warcraft Wiki. While the Mining
-- window is open, the game's own colours and which smelts you know are used
-- (and the known ones remembered for this character).
local ME = ClassEverything
local Smelt = ME:NewModule("Smelt")
local FX = ME.FX

local function G(name) return rawget(_G, name) end
local function db() return ME.db.herbs end

local COAL, COAL_COST = 3857, 500 -- Coal: bought from trade goods vendors, 5s

-- { smelt spell, its name, bar, bars made, reagents { { item, count, bought } },
--   yellow, grey, trained at, special forge }
local RECIPES = {
	{ 2657, "Smelt Copper", 2840, 1, { { 2770, 1 } }, 20, 60, 1 },
	{ 3304, "Smelt Tin", 3576, 1, { { 2771, 1 } }, 40, 75, 50 },
	{ 2659, "Smelt Bronze", 2841, 2, { { 2840, 1 }, { 3576, 1 } }, 50, 100, 50 },
	{ 2658, "Smelt Silver", 2842, 1, { { 2775, 1 } }, 100, 110, 65 },
	{ 3307, "Smelt Iron", 3575, 1, { { 2772, 1 } }, 100, 150, 100 },
	{ 3308, "Smelt Gold", 3577, 1, { { 2776, 1 } }, 150, 160, 115 },
	{ 3569, "Smelt Steel", 3859, 1, { { 3575, 1 }, { COAL, 1, true } }, 125, 135, 125 },
	{ 10097, "Smelt Mithril", 3860, 1, { { 3858, 1 } }, 150, 200, 150 },
	{ 10098, "Smelt Truesilver", 6037, 1, { { 7911, 1 } }, 200, 210, 165 },
	{ 16153, "Smelt Thorium", 12359, 1, { { 10620, 1 } }, 200, 290, 200 },
	{ 14891, "Smelt Dark Iron", 11371, 1, { { 11370, 8 } }, 300, 310, 230, "the Black Forge" },
	{ 1249637, "Smelt Azerothium", 249726, 1, { { 249426, 2 }, { COAL, 1, true } }, 275, 275, 275, "a Molten Foundry" },
	{ 1306126, "Smelt Heavy Thorium", 251291, 1, { { 248815, 1 } }, 300, 315, 300, "a Molten Foundry" },
}
Smelt.RECIPES = RECIPES
local BY_SPELL, BY_NAME, USES = {}, {}, {} -- USES: item -> recipes using it or making it
for _, r in ipairs(RECIPES) do
	BY_SPELL[r[1]] = r
	BY_NAME[r[2]] = r
	USES[r[3]] = USES[r[3]] or {}
	table.insert(USES[r[3]], r)
	for _, g in ipairs(r[5]) do
		USES[g[1]] = USES[g[1]] or {}
		table.insert(USES[g[1]], r)
	end
end

-- Items to price-scan at the auction house: bars and what goes into them.
function Smelt.ItemIDs()
	local seen, out = {}, {}
	for _, r in ipairs(RECIPES) do
		for _, id in ipairs({ r[3], r[5][1][1], r[5][2] and r[5][2][1] }) do
			if id and id ~= COAL and not seen[id] then seen[id] = true out[#out + 1] = id end
		end
	end
	return out
end

---------------------------------------------------------------------------
-- Known smelts and their colours
---------------------------------------------------------------------------
local live = {} -- spell -> { diff = 0-3, learned } read from the open Mining window this session

local function knownStore()
	ME.root.smeltKnown = ME.root.smeltKnown or {}
	local k = ME.charKey or "?"
	ME.root.smeltKnown[k] = ME.root.smeltKnown[k] or {}
	return ME.root.smeltKnown[k]
end

-- Whether you know a smelt: true, false, or nil when it cannot be told.
function Smelt:Known(r)
	local l = live[r[1]]
	if l and l.learned ~= nil then return l.learned end
	if knownStore()[r[1]] then return true end
	for _, f in ipairs({ G("IsPlayerSpell"), G("IsSpellKnown") }) do
		local v = ME.Plain((ME.Try(f, r[1])))
		if v == true then return true end
	end
	local SB = G("C_SpellBook")
	if SB and SB.IsSpellKnown and ME.Plain((ME.Try(SB.IsSpellKnown, r[1]))) == true then return true end
	return nil
end

local COLORS = { [0] = "orange", "yellow", "green", "grey" }
local RGB = { orange = { 1, 0.5, 0.25 }, yellow = { 1, 0.9, 0.2 }, green = { 0.25, 0.85, 0.3 }, grey = { 0.55, 0.55, 0.55 } }
Smelt.RGB = RGB

-- A smelt's colour at a skill: orange, yellow, green or grey. The open
-- Mining window's own colour wins (for your skill now).
function Smelt.Color(r, skill)
	local l = live[r[1]]
	if l and l.diff ~= nil and (skill == nil or skill == l.skill) then return COLORS[l.diff] or "grey" end
	skill = skill or 0
	local yellow, grey = r[6], r[7]
	local green = math.floor((yellow + grey) / 2)
	if skill < yellow then return "orange" end
	if skill < green then return "yellow" end
	if skill < grey then return "green" end
	return "grey"
end

-- Skill points smelting `n` times from `skill` is likely to give.
function Smelt.SkillUps(r, skill, n, cap)
	if not skill then return 0 end
	-- The open Mining window says grey at this skill: none.
	local l = live[r[1]]
	if l and l.diff == 3 and l.skill == skill then return 0 end
	local s, got = skill, 0
	cap = cap or 300
	for _ = 1, n do
		if s >= cap then break end
		local chance
		if s < r[6] then chance = 1
		elseif s >= r[7] then chance = 0
		else chance = (r[7] - s) / math.max(1, r[7] - r[6]) end
		if chance <= 0 then break end
		got = got + chance
		s = skill + math.floor(got)
	end
	return got
end

-- Reads the open Mining window: which smelts you know and their colours.
local function readWindow()
	local T = G("C_TradeSkillUI")
	local skill = ME.Mining and (ME.Mining:Skill())
	local any = false
	if T and T.GetRecipeInfo then
		for _, r in ipairs(RECIPES) do
			local info = ME.Try(T.GetRecipeInfo, r[1])
			if type(info) == "table" then
				any = true
				local learned = ME.Plain(info.learned)
				local diff = ME.Plain(info.relativeDifficulty)
				live[r[1]] = { learned = learned, diff = type(diff) == "number" and diff or nil, skill = skill }
				if learned == true then knownStore()[r[1]] = true end
			end
		end
	end
	if not any and G("GetNumTradeSkills") and G("GetTradeSkillInfo") then
		local types = { optimal = 0, medium = 1, easy = 2, trivial = 3 }
		for i = 1, (ME.Plain((ME.Try(GetNumTradeSkills))) or 0) do
			local name, kind = ME.Try(GetTradeSkillInfo, i)
			local r = name and BY_NAME[name]
			if r then
				any = true
				live[r[1]] = { learned = true, diff = types[kind], skill = skill }
				knownStore()[r[1]] = true
			end
		end
	end
	return any
end

---------------------------------------------------------------------------
-- Prices
---------------------------------------------------------------------------
-- Cash for one item (as herb routes price herbs), its auction price and
-- whether an auction price backs it.
local function cash(id)
	if ME.Routes and ME.Routes.Price then
		local c, auction = ME.Routes:Price(id)
		return c or 0, auction
	end
	local best, auction = ME.Value:BestByID(id)
	return best or 0, auction
end
Smelt.Cash = cash

local function bagCount(id)
	local C = G("C_Item")
	local f = (C and C.GetItemCount) or G("GetItemCount")
	return ME.Plain((ME.Try(f, id))) or 0
end
Smelt.BagCount = bagCount

local function itemName(id)
	local info = ME.Value:Info(id)
	return info and info.name or ("item " .. id), info and info.icon
end

-- One smelt weighed: { recipe, gain (per smelt, copper), barCash, inCash,
-- priced (all parts have an auction price), have (smelts your bags allow) }.
function Smelt:Weigh(r)
	local barCash, barAuction = cash(r[3])
	local out = barCash * r[4]
	local inCash, priced, have = 0, barAuction ~= nil, math.huge
	for _, g in ipairs(r[5]) do
		if g[3] then
			inCash = inCash + COAL_COST * g[2]
		else
			local c, a = cash(g[1])
			inCash = inCash + c * g[2]
			if not a then priced = false end
			have = math.min(have, math.floor(bagCount(g[1]) / g[2]))
		end
	end
	if have == math.huge then have = 0 end
	return { recipe = r, gain = out - inCash, barCash = barCash, inCash = inCash, priced = priced, have = have }
end

-- Every smelt worth listing for you: known (or not known to be unknown)
-- and within your skill, best gain first; with `inBags`, only those your
-- bags hold the makings of.
function Smelt:List(inBags)
	local skill = ME.Mining and (ME.Mining:Skill())
	local out = {}
	for _, r in ipairs(RECIPES) do
		local known = self:Known(r)
		local reach = known == true or (known == nil and (skill or 0) >= r[8])
		if reach then
			local w = self:Weigh(r)
			w.known, w.color = known, Smelt.Color(r, skill)
			if not inBags or w.have > 0 then out[#out + 1] = w end
		end
	end
	table.sort(out, function(a, b)
		if inBags then return a.gain * a.have > b.gain * b.have end
		return a.gain > b.gain
	end)
	return out
end

---------------------------------------------------------------------------
-- Tooltips
---------------------------------------------------------------------------
local function money(v) return ME.Value.Money(math.floor(math.abs(v) + 0.5)) end

function Smelt:TipLines(id)
	if db().smeltTips == false or not (ME.Mining and ME.Mining:Learned()) then return nil end
	local list = USES[id]
	if not list then return nil end
	local skill = ME.Mining:Skill()
	local lines = {}
	for _, r in ipairs(list) do
		local w = self:Weigh(r)
		local barName = itemName(r[3])
		local per = r[4] > 1 and (" x%d"):format(r[4]) or ""
		local verdict
		if w.gain > 0 then
			verdict = ("|cff40ff40smelt: +%s a smelt|r"):format(money(w.gain))
		else
			verdict = ("|cffff9a4dsell it: smelting loses %s|r"):format(money(w.gain))
		end
		local col = Smelt.Color(r, skill)
		local skillNote = col ~= "grey" and ((" |cff%02x%02x%02x(%s)|r"):format(RGB[col][1] * 255, RGB[col][2] * 255, RGB[col][3] * 255, col == "orange" and "skill-up" or col)) or ""
		lines[#lines + 1] = { ("Smelt %s%s: %s"):format(barName, per, verdict) .. skillNote,
			("%s vs %s%s"):format(money(w.barCash * r[4]), money(w.inCash), w.priced and "" or " (vendor price only)") }
	end
	return lines
end

local function itemTip(tip, data)
	if tip ~= GameTooltip and tip ~= G("ItemRefTooltip") then return end
	local id = type(data) == "table" and ME.Plain(data.id)
	if type(id) ~= "number" or not USES[id] then return end
	for _, l in ipairs(Smelt:TipLines(id) or {}) do
		tip:AddDoubleLine("|cff69ccf0" .. l[1] .. "|r", l[2], 1, 1, 1, 0.75, 0.75, 0.75)
	end
end

---------------------------------------------------------------------------
-- The panel
---------------------------------------------------------------------------
local W, ROW_H, HEAD_H, MAX_ROWS = 380, 30, 22, 12
local win, rows = nil, {}

local function build()
	win = CreateFrame("Frame", "ClassEverythingSmelt", UIParent)
	win:SetSize(W, 120)
	win:SetFrameStrata("HIGH")
	ME:MakeMovable(win, "smelt", "Smelt or sell", "CENTER", 300, 60)
	if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingSmelt") end
	win.w = FX.Window(win, { title = "Smelt or sell", subtitle = true, icon = "Interface\\Icons\\INV_Ingot_03", header = 40, accent = { 0.95, 0.6, 0.3 } })
	win.empty = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(win.empty, 11)
	win.empty:SetPoint("TOPLEFT", 12, -50)
	win.empty:SetPoint("RIGHT", -12, 0)
	win.empty:SetJustifyH("LEFT")
	win.foot = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(win.foot, 11)
	win.foot:SetPoint("BOTTOMLEFT", 12, 10)
	win.foot:SetPoint("RIGHT", -12, 0)
	win.foot:SetJustifyH("LEFT")
	win.foot:SetWordWrap(true)
end

local function row(i)
	local r = rows[i]
	if r then return r end
	r = CreateFrame("Frame", nil, win)
	r:SetSize(W - 20, ROW_H)
	r:EnableMouse(true)
	r.icon = FX.Icon(r, 24)
	r.icon:SetPoint("LEFT", 0, 0)
	r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(r.name, 11)
	r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, 0)
	r.name:SetPoint("RIGHT", r, "RIGHT", -96, 0)
	r.name:SetJustifyH("LEFT")
	r.name:SetWordWrap(false)
	r.note = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	FX.Font(r.note, 10)
	r.note:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, 0)
	r.note:SetPoint("RIGHT", r, "RIGHT", -96, 0)
	r.note:SetJustifyH("LEFT")
	r.note:SetWordWrap(false)
	r.gain = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(r.gain, 11)
	r.gain:SetPoint("TOPRIGHT", 0, -1)
	r.gain:SetJustifyH("RIGHT")
	r.verdict = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	FX.Font(r.verdict, 10)
	r.verdict:SetPoint("BOTTOMRIGHT", 0, 1)
	r.verdict:SetJustifyH("RIGHT")
	r.head = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	FX.Font(r.head, 11)
	r.head:SetPoint("BOTTOMLEFT", 2, 4)
	r.head:SetJustifyH("LEFT")
	r:SetScript("OnEnter", function(self)
		if not self.bar then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. self.bar)
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	rows[i] = r
	return r
end

local function heading(i, text)
	local r = row(i)
	r.bar = nil
	r:SetHeight(HEAD_H)
	r.icon:Hide()
	r.head:SetText("|cffffd100" .. text .. "|r")
	r.head:Show()
	r.name:SetText("")
	r.note:SetText("")
	r.gain:SetText("")
	r.verdict:SetText("")
	return r
end

local function fill(i, w, bags)
	local r, rec = row(i), w.recipe
	r.bar = rec[3]
	r:SetHeight(ROW_H)
	r.head:Hide()
	local barName, icon = itemName(rec[3])
	r.icon:Show()
	r.icon.tex:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
	local parts = {}
	for _, g in ipairs(rec[5]) do
		local n = itemName(g[1])
		parts[#parts + 1] = (g[2] > 1 and (g[2] .. " ") or "") .. n .. (g[3] and " (vendor)" or "")
	end
	local made = rec[4] > 1 and (rec[4] .. " ") or ""
	if bags then
		r.name:SetText(("%d x %s -> %s%s"):format(w.have, table.concat(parts, " + "), made, barName))
	else
		r.name:SetText(("%s -> %s%s"):format(table.concat(parts, " + "), made, barName))
	end
	local c = RGB[w.color] or RGB.grey
	local skill = ME.Mining and (ME.Mining:Skill())
	local ups = bags and Smelt.SkillUps(rec, skill, w.have) or 0
	local skillText = w.color == "grey" and "no skill-up" or (bags and ("about +%d skill"):format(ups + 0.5) or (w.color == "orange" and "skill-up" or (w.color .. " skill-up chance")))
	local notes = { ("|cff%02x%02x%02x%s|r"):format(c[1] * 255, c[2] * 255, c[3] * 255, skillText) }
	if rec[9] then notes[#notes + 1] = "needs " .. rec[9] end
	if w.known == nil then notes[#notes + 1] = "if trained" end
	if not w.priced then notes[#notes + 1] = "vendor prices only" end
	r.note:SetText(table.concat(notes, ", "))
	local total = bags and w.gain * w.have or w.gain
	r.gain:SetText((total >= 0 and "|cff40ff40+" or "|cffff9a4d-") .. money(total) .. "|r")
	r.verdict:SetText(w.gain > 0 and "smelt" or "sell as is")
	return r
end

function Smelt:Refresh()
	if not (win and win:IsShown()) then return end
	readWindow()
	for _, r in ipairs(rows) do r:Hide() end
	local skill = ME.Mining and (ME.Mining:Skill())
	win.w.subtitle:SetText(skill and ("Mining %d. Gain = bars sold against the ore sold (after the auction cut)."):format(skill) or "Mining not learned.")
	local y, i = -46, 0
	local function place(r)
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", 10, y)
		r:Show()
		y = y - r:GetHeight()
	end
	local bagsList = self:List(true)
	local sum, ups = 0, 0
	if #bagsList > 0 then
		i = i + 1 place(heading(i, "In your bags"))
		for k = 1, math.min(#bagsList, 6) do
			local w = bagsList[k]
			i = i + 1 place(fill(i, w, true))
			if w.gain > 0 then
				sum = sum + w.gain * w.have
				ups = ups + Smelt.SkillUps(w.recipe, skill, w.have)
			end
		end
	end
	local all = self:List(false)
	if #all > 0 and i < MAX_ROWS - 1 then
		i = i + 1 place(heading(i, "Every smelt you can do, per smelt"))
		for k = 1, math.min(#all, MAX_ROWS - i) do
			i = i + 1 place(fill(i, all[k], false))
		end
	end
	win.empty:SetShown(i == 0)
	win.empty:SetText(skill and "No smelts within your Mining skill yet." or "Learn Mining to smelt ore into bars.")
	if #bagsList > 0 then
		win.foot:SetText(sum > 0 and ("Smelting what pays: |cff40ff40+%s|r%s. The rest sells better as it is."):format(money(sum), ups >= 1 and (", about +%d skill"):format(ups + 0.5) or "")
			or "Nothing in your bags pays more as bars: sell the ore as it is.")
	else
		win.foot:SetText("No ore in your bags. Prices: TSM, Auctionator or a scan at the auction house (Herb prices panel).")
	end
	local h = math.max(-y + 40, 120)
	win:SetHeight(h)
end

function Smelt:Show(anchor)
	if not win then build() end
	if anchor and anchor.GetRight then
		win:ClearAllPoints()
		win:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 6, -30)
	end
	win:Show()
	self:Refresh()
end
function Smelt:Hide() if win then win:Hide() end end
function Smelt:Toggle() if win and win:IsShown() then win:Hide() else self:Show() end end
function Smelt:Shown() return win ~= nil and win:IsShown() end

-- The open crafting window is Mining (Smelting).
local function miningOpen()
	local T = G("C_TradeSkillUI")
	if T and T.GetBaseProfessionInfo then
		local info = ME.Try(T.GetBaseProfessionInfo)
		if type(info) == "table" then
			local id = ME.Plain(info.professionID)
			local name = ME.Plain(info.professionName)
			if id == 186 or id == 2946 or name == "Mining" or name == "Smelting" then return true end
		end
	end
	local line = G("GetTradeSkillLine") and ME.Plain((ME.Try(GetTradeSkillLine)))
	if line == "Mining" or line == "Smelting" then return true end
	return readWindow()
end

local function onTradeShow()
	if db().smeltPanel == false or not miningOpen() then return end
	local frame = G("ProfessionsFrame") or G("TradeSkillFrame")
	-- Beside the Mining window, unless you moved the panel yourself.
	Smelt:Show(not (ME.db.pos and ME.db.pos.smelt) and type(frame) == "table" and frame or nil)
	Smelt.fromWindow = true
end

function Smelt:OnLogin()
	ME:On("TRADE_SKILL_SHOW", onTradeShow)
	ME:On("TRADE_SKILL_LIST_UPDATE", function() if Smelt:Shown() then Smelt:Refresh() end end)
	ME:On("TRADE_SKILL_CLOSE", function() if Smelt.fromWindow then Smelt.fromWindow = nil Smelt:Hide() end end)
	ME:On("BAG_UPDATE_DELAYED", function() if Smelt:Shown() then Smelt:Refresh() end end)
	local proc = G("TooltipDataProcessor")
	local kinds = G("Enum") and Enum.TooltipDataType
	if proc and proc.AddTooltipPostCall and kinds and kinds.Item then
		pcall(proc.AddTooltipPostCall, kinds.Item, ME.Timed("tooltip: item (Smelt)", function(tip, d) pcall(itemTip, tip, d) end))
	end
end
