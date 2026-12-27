-- ClassEverything: Ice Barrier / Mana Shield left until it breaks.
--
-- An icon beside the HUD while your shield is up: how much damage it can
-- still take, a fill that drains as it is hit, and the seconds left on it.
--
-- Ice Barrier: the game gives the total of your absorb shields
-- (UnitGetTotalAbsorbs). In combat it is secret: the add-on may show it but
-- not read it, so it goes straight into the text and the fill.
--
-- Mana Shield is not in that total: it reads 0 however much is left. Its
-- amount may be in the buff itself (aura.points), which an add-on can also
-- show in combat without reading it. Whether the game counts that number
-- down is checked out of combat, where it can be read: once after a fight
-- in which the shield took a hit, and remembered. Until then, or where it
-- does not count down, the number is only shown while the shield is
-- untouched; after that the icon counts the hits it took, and the fill
-- drains by the absorbed amounts of the game's own combat text.
--
-- A buff's instance number is never secret, so a shield that breaks in a
-- fight takes its icon with it.
local ME = ClassEverything
local Shield = ME:NewModule("Shield")
local FX = ME.FX
local Plain, Bool, Try = ME.Plain, ME.Bool, ME.Try

local SIZE = 38
local DURATION = 60
-- Base absorb per rank at level 60, as of the December 2026 hotfixes (used
-- when the description gives no number).
local BASE = {
	[11426] = 537, [13031] = 673, [13032] = 762, [13033] = 819,               -- Ice Barrier
	[1463] = 144, [8494] = 252, [8495] = 360, [10191] = 468, [10192] = 518, [10193] = 570, -- Mana Shield
}
local COLOR = { IceBarrier = { 0.45, 0.8, 1 }, ManaShield = { 0.75, 0.55, 1 } }

local root, body
-- key -> { at = cast time, max = full absorb, id = aura instance, first =
-- the amount in the buff when it went on, hits = blows it took }
local shields = {}

-- The full absorb of the rank just cast, from its description.
function Shield.FullSize(spellID)
	local text = C_Spell and C_Spell.GetSpellDescription and Plain(Try(C_Spell.GetSpellDescription, spellID))
	if type(text) == "string" then
		local n = text:match("[Aa]bsorb%a*%s+(%d[%d,]*)") or text:match("(%d[%d,]*)%s+damage")
		n = n and tonumber((n:gsub(",", "")))
		if n and n > 0 then return n end
	end
	return BASE[spellID]
end

local function now() return GetTime() end
-- The cast event can come before the buff is on you: for this long after
-- a cast, "no buff" is not taken to mean the shield is gone.
local GRACE = 3

-- What is known about Mana Shield's own number: { counts = true / false,
-- index = which of the buff's numbers it is, hits = blows seen at all }.
local function known()
	ME.root.manaShield = ME.root.manaShield or {}
	return ME.root.manaShield
end

-- Your buffs by instance number (set), or nil when they cannot be read.
local function buffIDs()
	local f = C_UnitAuras and C_UnitAuras.GetUnitAuraInstanceIDs
	local ids = f and Try(f, "player", "HELPFUL")
	if type(ids) ~= "table" or ME.issecret(ids) then return nil end
	local set = {}
	for _, id in ipairs(ids) do
		if ME.issecret(id) then return nil end
		set[id] = true
	end
	return set
end

-- The buff's instance number: from the buff where it can be read, else the
-- one that came with the cast.
local before
local function findID(key, s)
	local has, aura = ME.HasBuff(key)
	local id = has == true and type(aura) == "table" and Plain(aura.auraInstanceID) or nil
	if not id and before and before.key == key and now() - s.at > 0.3 and now() - s.at < GRACE then
		local ids, new, n = buffIDs(), nil, 0
		for i in pairs(ids or {}) do if not before.ids[i] then new, n = i, n + 1 end end
		if n == 1 then id = new
		elseif n == 0 and before.id and ids and ids[before.id] then id = before.id end -- renewed
	end
	return id
end

-- The numbers of a buff, by instance number.
local function points(id)
	local f = id and C_UnitAuras and C_UnitAuras.GetAuraDataByAuraInstanceID
	local aura = f and Try(f, "player", id)
	local list = aura and aura.points
	if type(list) ~= "table" or ME.issecret(list) then return nil end
	return list
end
local function manaAmount(s)
	local list = points(s.id)
	return list and list[known().index or 1]
end

-- Out of combat: note the number a fresh shield starts with, and see
-- whether it has gone down once the shield has been hit.
local function learn(s)
	local list = points(s.id)
	if not list or ME.issecret(list[1]) then return end
	local k = known()
	if not s.first then
		if s.hits > 0 then return end
		for i, v in ipairs(list) do
			-- (another of its numbers is the mana it costs)
			if type(v) == "number" and v >= 50 then k.index, s.first = i, v break end
		end
		if s.first then s.max = s.first end
	elseif s.hits > 0 and k.counts == nil then
		k.counts = (list[k.index or 1] or s.first) < s.first
	end
end

-- Shields still up, as far as can be told: within their minute, and not
-- seen gone.
local function active()
	local list = {}
	local ids = next(shields) and buffIDs()
	for key, s in pairs(shields) do
		local left = s.at + DURATION - now()
		local has = ME.HasBuff(key)
		s.id = s.id or findID(key, s)
		local gone = s.id and ids and not ids[s.id]
		if left <= 0 or gone or (has == false and now() - s.at > GRACE) then
			shields[key] = nil
		else
			list[#list + 1] = key
			if key == "ManaShield" and s.id then Try(learn, s) end
		end
	end
	table.sort(list, function(a, b) return shields[a].at > shields[b].at end)
	return list
end

local function short(v)
	if AbbreviateNumbers then
		local ok, s = pcall(AbbreviateNumbers, v)
		if ok and (ME.issecret(s) or s ~= nil) then return s end
	end
	return v
end

-- The part of Mana Shield that is gone, as dark bars from the top down: one
-- a blow, each starting where the last one ends, so the game adds up the
-- secret amounts by itself.
local SPENT_MAX = 14
local spent = {}
local function clearSpent() for _, b in ipairs(spent) do b:Hide() end end
local function addSpent(s, amount)
	local i = #s.spent + 1
	if i > SPENT_MAX then return end
	s.spent[i] = true
	local b = spent[i]
	if not b then
		b = CreateFrame("StatusBar", nil, body.clip)
		b:SetOrientation("VERTICAL")
		b:SetReverseFill(true)
		b:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
		b:SetStatusBarColor(0, 0, 0, 0.7)
		b:SetSize(body.clip:GetWidth(), body.clip:GetHeight())
		if i == 1 then b:SetPoint("TOP", body.clip, "TOP")
		else b:SetPoint("TOP", spent[i - 1]:GetStatusBarTexture(), "BOTTOM") end
		spent[i] = b
	end
	b:SetMinMaxValues(0, math.max(1, s.max or 1))
	b:SetValue(amount)
	b:Show()
end

-- A blow landed on the shield; amount: what it took of it, if known.
local function onHit(source, amount)
	local s = shields.ManaShield
	if not s then return end
	-- Two events tell of the same blow: count each kind, take the larger.
	s.seen = s.seen or {}
	s.seen[source] = (s.seen[source] or 0) + 1
	s.hits = math.max(s.hits, s.seen[source])
	known().hits = (known().hits or 0) + 1
	if source == "text" then
		if type(amount) == "nil" or not pcall(addSpent, s, amount) then s.blind = true end
	end
end

-- Mana Shield: the number to show (may be secret), and the line below it.
local function manaText(s)
	local k = known()
	local amount = manaAmount(s)
	if k.counts and type(amount) ~= "nil" then return amount end
	-- Untouched: still its full size. In combat only once blows are known to
	-- be reported here at all.
	if s.hits == 0 and (k.hits or not InCombatLockdown()) then return s.max end
	if s.hits == 0 then return nil, "" end
	return nil, ("%d hit%s"):format(s.hits, s.hits == 1 and "" or "s")
end

local adopt
local function render()
	if not root then return end
	if adopt then adopt() end
	if root.off then root:Hide() return end -- switched off: a cast does not bring it back
	local list = active()
	local demo = (ME.demo or not ME.db.locked) and #list == 0
	if #list == 0 and not demo then
		root:Hide()
		return
	end
	root:Show()
	local key = list[1] or "IceBarrier"
	local s = shields[key]
	local c = COLOR[key] or COLOR.IceBarrier
	body.tex:SetTexture(ME.SpellIcon(key))
	local max = math.max(1, demo and 818 or s.max or 1)
	local amount, note
	if demo then amount = 612
	elseif key == "ManaShield" then amount, note = manaText(s)
	else amount = Try(UnitGetTotalAbsorbs, "player") end
	body.fill:SetMinMaxValues(0, max)
	local none = type(amount) == "nil"
	if not none then
		body.fill:SetValue(amount)
		body.value:SetFormattedText("%s", short(amount))
		-- The percent only where the number can be read: the game no longer
		-- works it out for add-ons.
		local plain = Plain(amount)
		note = type(plain) == "number" and ("%d%%"):format(math.min(100, plain / max * 100 + 0.5)) or ""
	else
		body.fill:SetValue(max)
		body.value:SetText(key == "ManaShield" and "" or "?")
	end
	body.pct:SetText(note or "")
	-- Blows without a number: the fill drains by them, or is left out.
	local drain = key == "ManaShield" and not demo and none
	body.clip:SetShown(drain and not s.blind)
	body.fill:SetStatusBarColor(c[1], c[2], c[3], drain and (s.blind or s.hits == 0) and 0.15 or 0.55)
	local left = s and (s.at + DURATION - now()) or 42
	body.time:SetText(left > 0 and ("%ds"):format(left + 0.5) or "")
end
Shield.Render = render
function Shield.Body() return body end

local function start(key, at, max, id)
	if key == "ManaShield" then clearSpent() end
	shields[key] = { at = at, max = max or 1, id = id, hits = 0, spent = {} }
end

-- Your own cast: start following it.
local function onCast(spellID, key)
	local old = shields[key]
	start(key, now(), Shield.FullSize(spellID) or (old and old.max))
	ME.ForgetBuffs()
	render()
end

-- A shield already up (after a reload): its time left from the aura,
-- readable out of combat.
function adopt()
	for _, key in ipairs({ "IceBarrier", "ManaShield" }) do
		local has, aura = ME.HasBuff(key)
		if has == true and not shields[key] then
			aura = type(aura) == "table" and aura or {}
			local id = Plain(aura.spellId) or ME.Spell(key)
			local exp = Plain(aura.expirationTime)
			local at = (exp and exp > now()) and (exp - DURATION) or now()
			start(key, at, id and Shield.FullSize(id), Plain(aura.auraInstanceID))
		end
	end
end

-- For /ce diag.
function Shield:Describe()
	local k = known()
	local s = shields.ManaShield
	local function show(v) if type(v) == "nil" then return "-" end return ME.issecret(v) and "hidden" or tostring(v) end
	local list, nums = s and points(s.id), {}
	for i = 1, list and #list or 0 do nums[i] = show(list[i]) end
	return ("Mana Shield %s; number in the buff counts down: %s; hits reported: %d; now: total %s, buff %s, hits %s, amounts %s"):format(
		s and ("up, full size " .. show(s.max)) or "not up", k.counts == nil and "not known yet" or k.counts and "yes" or "no", k.hits or 0,
		show(Try(UnitGetTotalAbsorbs, "player")), #nums > 0 and table.concat(nums, "/") or "-", s and s.hits or "-", s and (s.blind and "missing" or #s.spent) or "-")
end

function Shield:ApplySettings()
	if not root then return end
	root:SetScale(ME.db.hud.scale or 1)
	if ME.db.hud.enabled == false or ME.db.hud.shieldIcon == false then root:Hide() root.off = true else root.off = nil render() end
end

function Shield:OnLogin()
	root = CreateFrame("Frame", "ClassEverythingShield", UIParent)
	root:SetSize(SIZE, SIZE + 14)
	-- Right of the HUD, level with the Polymorph button on its left: the
	-- left side already holds Polymorph and Counterspell.
	ME:MakeMovable(root, "shield", "Ice Barrier left", "CENTER", 200, -150)
	ME:Dock(root, "TOPLEFT", function() return rawget(_G, "ClassEverythingHUD") end, "TOPRIGHT", 6, -91)
	body = FX.Icon(root, SIZE)
	body:SetPoint("TOP")
	body.border = FX.Border(body, 1, 0, 0, 0, 1)
	local fill = CreateFrame("StatusBar", nil, body)
	fill:SetAllPoints(body.tex)
	fill:SetOrientation("VERTICAL")
	fill:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
	fill:SetFrameLevel(body:GetFrameLevel() + 1)
	body.fill = fill
	body.clip = CreateFrame("Frame", nil, body)
	body.clip:SetSize(SIZE, SIZE)
	body.clip:SetPoint("CENTER", body.tex)
	body.clip:SetClipsChildren(true)
	body.clip:SetFrameLevel(fill:GetFrameLevel() + 1)
	body.clip:Hide()
	local top = CreateFrame("Frame", nil, body)
	top:SetAllPoints()
	top:SetFrameLevel(fill:GetFrameLevel() + 3)
	body.value = top:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	FX.Font(body.value, 12, "OUTLINE")
	body.value:SetPoint("CENTER", 0, -1)
	body.time = top:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	FX.Font(body.time, 9, "OUTLINE")
	body.time:SetPoint("TOPRIGHT", -1, -2)
	body.time:SetTextColor(0.85, 0.85, 0.85)
	body.pct = root:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(body.pct, 11, "OUTLINE")
	body.pct:SetPoint("TOP", body, "BOTTOM", 0, -2)
	root:Hide()

	-- Your buffs just before a shield goes on: the new one is the shield.
	ME:On("UNIT_SPELLCAST_SENT", function(unit, _, _, spellID)
		if unit ~= "player" or type(spellID) == "nil" or ME.issecret(spellID) then return end
		local key = ME.KeyForSpell(spellID)
		if key ~= "IceBarrier" and key ~= "ManaShield" then return end
		local ids = buffIDs()
		before = ids and { key = key, ids = ids, id = shields[key] and shields[key].id } or nil
	end)
	-- Blows on the shield. Both the game's combat text and the portrait's hit
	-- number say so; the amounts are secret.
	ME:On("COMBAT_TEXT_UPDATE", function(kind)
		if not shields.ManaShield or ME.issecret(kind) or (kind ~= "ABSORB" and kind ~= "SPELL_ABSORB") then return end
		local f = C_CombatText and C_CombatText.GetCurrentEventInfo
		local _, absorbed = Try(f)
		onHit("text", absorbed)
		render()
	end)
	ME:On("UNIT_COMBAT", function(unit, _, flag)
		if unit ~= "player" or not shields.ManaShield or ME.issecret(flag) or flag ~= "ABSORB" then return end
		onHit("portrait")
		render()
	end)
	ME:On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
		if unit ~= "player" or ME.issecret(spellID) then return end
		local key = ME.KeyForSpell(spellID)
		if key == "IceBarrier" or key == "ManaShield" then onCast(spellID, key) end
	end)
	local function update() if not root.off then render() end end
	ME:On("UNIT_ABSORB_AMOUNT_CHANGED", function(unit) if unit == "player" then update() end end)
	-- Read the buffs afresh (the shared buff answer may still be from just
	-- before the shield went on).
	ME:On("UNIT_AURA", function(unit) if unit == "player" then ME.ForgetBuffs() update() end end)
	ME:On("PLAYER_REGEN_ENABLED", update)
	ME:Listen("DEMO", update)
	ME:Listen("LOCK_CHANGED", update)
	-- Seconds left: ticks only while the icon shows.
	local acc = 0
	root:SetScript("OnUpdate", function(_, dt)
		acc = acc + dt
		if acc < 0.25 then return end
		acc = 0
		update()
	end)
	ME.After(2, function() adopt() update() end)
	self:ApplySettings()
end
