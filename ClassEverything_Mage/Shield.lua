-- ClassEverything: Ice Barrier / Mana Shield left until it breaks.
--
-- An icon beside the HUD while your shield is up: how much damage it can
-- still take, a fill that drains as it is hit, and the seconds left on it.
--
-- Ice Barrier: the game gives the total of your absorb shields
-- (UnitGetTotalAbsorbs). In combat it is secret: the add-on may show it but
-- not read it, so it goes straight into the text and the fill.
--
-- Mana Shield is not in that total, and nothing else says what is left of
-- it: of all the shields it is the only one whose spell lacks the flag by
-- which the game sends the amount in the buff (attribute 8, 0x1000), and its
-- buff text names no number. So what is left is worked out here:
--   * The game's combat text says how much of each blow was absorbed, as a
--     secret number. Secret numbers cannot be added in Lua, but bars can: a
--     hidden ruler, one unit high for each point the shield can take, gets a
--     bar for every blow, each starting where the one before ends. What is
--     free below the last one is what is left, and its height (secret too)
--     goes into the text and the fill.
--   * Where the combat text names no amounts: the game's damage meter, once
--     it was seen to count Mana Shield (it can be read after a fight).
--   * Neither: the icon counts the blows.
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
-- key -> { at = cast time, max = full absorb, id = aura instance, hits =
-- blows it took, bars = those on the ruler }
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

-- What is known about this client: { hits = blows seen at all, meter =
-- whether the damage meter counts Mana Shield }.
local function known()
	local k = ME.root.manaShield or {}
	ME.root.manaShield = k
	k.counts, k.index = nil, nil -- (up to 2.2.0)
	return k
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

---------------------------------------------------------------------------
-- Mana Shield: the ruler
---------------------------------------------------------------------------
local BARS_MAX = 60    -- blows on one shield
local METER_SPAN = 20  -- the damage meter's bars: this many shields long
local ruler, blows, meterBars, gap = nil, {}, {}, nil

local function newBar()
	local b = CreateFrame("StatusBar", nil, ruler)
	b:SetOrientation("VERTICAL")
	b:SetReverseFill(true) -- from the top down
	b:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
	b:SetWidth(1)
	return b
end
local function setBar(b, size, value)
	b:SetHeight(size)
	b:SetMinMaxValues(0, size)
	b:SetValue(value)
	b:Show()
end
local function clearRuler()
	for _, b in ipairs(blows) do b:Hide() end
end
local function makeRuler()
	if ruler then return end
	ruler = CreateFrame("Frame", nil, body)
	ruler:SetPoint("TOP", body, "TOP")
	ruler:SetSize(1, 1)
	ruler:SetAlpha(0)
	gap = CreateFrame("Frame", nil, ruler)
	gap:SetWidth(1)
end

-- One blow more; amount: secret as a rule.
local function addBlow(s, amount)
	makeRuler()
	local i = s.bars + 1
	if i > BARS_MAX then error("too many blows") end
	local b = blows[i]
	if not b then
		b = newBar()
		if i == 1 then b:SetPoint("TOP", ruler, "TOP")
		else b:SetPoint("TOP", blows[i - 1]:GetStatusBarTexture(), "BOTTOM") end
		blows[i] = b
	end
	setBar(b, s.max, amount)
	s.bars = i
end

-- The height between a bar's end and a point below another region's edge.
local function measure(from, to, edge, below)
	gap:ClearAllPoints()
	gap:SetPoint("TOP", from, "BOTTOM")
	gap:SetPoint("BOTTOM", to, edge, 0, -below)
	return gap:GetHeight()
end
local function leftByBlows(s)
	return measure(blows[s.bars]:GetStatusBarTexture(), ruler, "TOP", s.max)
end

---------------------------------------------------------------------------
-- Mana Shield: the game's damage meter
---------------------------------------------------------------------------
-- What Mana Shield absorbed in this fight (may be secret), or nil.
local function metered()
	local f = type(C_DamageMeter) == "table" and C_DamageMeter.GetCombatSessionSourceFromType
	local E = Enum or {}
	local src = f and Try(f, E.DamageMeterSessionType and E.DamageMeterSessionType.Current or 1, E.DamageMeterType and E.DamageMeterType.Absorbs or 4, Plain(UnitGUID("player")))
	local list = type(src) == "table" and not ME.issecret(src) and src.combatSpells
	if type(list) ~= "table" or ME.issecret(list) then return nil end
	for _, x in ipairs(list) do
		local id = Plain(x.spellID)
		-- (One hidden name in the list can only be it.)
		if id and ME.KeyForSpell(id) == "ManaShield" or (not id and #list == 1) then return x.totalAmount end
	end
	for _, x in ipairs(list) do if ME.issecret(x.spellID) then return nil end end
	return 0
end
-- s.base: the meter's number when the shield went on. s.prior: what earlier
-- fights took of it.
local function leftByMeter(s)
	if s.noMeter or not known().meter then return nil end
	if s.settled then return math.max(0, s.max - (s.prior or 0)) end
	local total = metered()
	if type(total) == "nil" then return nil end
	makeRuler()
	for i = 1, 2 do
		if not meterBars[i] then
			meterBars[i] = newBar()
			meterBars[i]:SetPoint("TOP", ruler, "TOP")
		end
		setBar(meterBars[i], s.max * METER_SPAN, i == 1 and total or s.base)
	end
	return measure(meterBars[1]:GetStatusBarTexture(), meterBars[2]:GetStatusBarTexture(), "BOTTOM", s.max - (s.prior or 0))
end

-- After a fight the meter can be read: does it count Mana Shield, and what
-- did this fight take of one that is still up?
local fightHits = 0
local function settle()
	if InCombatLockdown() then return end
	local total, s = Plain(metered()), shields.ManaShield
	if fightHits > 0 and type(total) == "number" then known().meter = total > 0 end
	fightHits = 0
	if s and not s.settled and type(total) == "number" and type(Plain(s.base)) == "number" then
		s.prior, s.base, s.settled = (s.prior or 0) + math.max(0, total - s.base), 0, true
	end
end
local function fightStarts()
	fightHits = 0
	local s = shields.ManaShield
	if not s then return end
	if s.fought and not s.settled then s.noMeter = true end
	s.base, s.settled, s.fought = 0, nil, true
end

---------------------------------------------------------------------------
-- Mana Shield: blows
---------------------------------------------------------------------------
local function warded() return ME.Remembered("FireWard") or ME.Remembered("FrostWard") end
-- A blow landed on the shield; amount: what it took of it, if known.
local function onHit(source, amount)
	local s = shields.ManaShield
	-- (Ice Barrier takes a blow first.)
	if not s or shields.IceBarrier then return end
	-- Two events tell of the same blow: count each kind, take the larger.
	s.seen[source] = (s.seen[source] or 0) + 1
	s.hits = math.max(s.hits, s.seen[source])
	known().hits = (known().hits or 0) + 1
	fightHits = fightHits + 1
	if source == "text" then
		if type(amount) == "nil" or not pcall(addBlow, s, amount) then s.blind = true end
	else s.portraitAt = now() end
end
-- Blows whose amounts are not known: named without one, or not at all.
local function blind(s)
	if not s.blind and (s.seen.portrait or 0) > (s.seen.text or 0) and now() - (s.portraitAt or 0) > 0.5 then s.blind = true end
	return s.blind or s.bars == 0
end

-- Mana Shield: the number to show (may be secret), and the line below it.
local function manaText(s)
	-- Untouched: still its full size. In combat only once blows are known to
	-- be reported here at all.
	if s.hits == 0 then
		if known().hits or not InCombatLockdown() then return s.max end
		return nil, ""
	end
	local amount
	if blind(s) then amount = Try(leftByMeter, s) else amount = Try(leftByBlows, s) end
	if type(amount) ~= "nil" then return amount, ("of %d"):format(s.max) end
	return nil, ("%d hit%s"):format(s.hits, s.hits == 1 and "" or "s")
end

-- A number without decimals, secret or not.
local function whole(v)
	local f = C_StringUtil and C_StringUtil.RoundToNearestString
	local text = f and Try(f, v)
	if type(text) ~= "nil" then return "%s", text end
	return "%.0f", v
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
		if key == "ManaShield" then body.value:SetFormattedText(whole(amount))
		else body.value:SetFormattedText("%s", short(amount)) end
		-- The percent only where the number can be read: the game no longer
		-- works it out for add-ons.
		local plain = Plain(amount)
		note = type(plain) == "number" and ("%d%%"):format(math.min(100, plain / max * 100 + 0.5)) or note or ""
	else
		body.fill:SetValue(max)
		body.value:SetText(key == "ManaShield" and "" or "?")
	end
	body.pct:SetText(note or "")
	-- Blows without a number: no fill that says full.
	body.fill:SetStatusBarColor(c[1], c[2], c[3], key == "ManaShield" and none and 0.15 or 0.55)
	local left = s and (s.at + DURATION - now()) or 42
	body.time:SetText(left > 0 and ("%ds"):format(left + 0.5) or "")
end
Shield.Render = render
function Shield.Body() return body end

local function start(key, at, max, id)
	local s = { at = at, max = max or 1, id = id, hits = 0, bars = 0, seen = {}, base = 0 }
	if key == "ManaShield" then
		clearRuler()
		s.fought = InCombatLockdown() and true or nil
		if s.fought then
			local base = metered()
			if type(base) == "nil" then s.noMeter = true else s.base = base end
		end
	end
	shields[key] = s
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
	return ("Mana Shield %s; blows reported so far: %d; damage meter counts it: %s (now %s); this one: blows %s by combat text, %s by the portrait, amounts %s, left %s; the game's own total: %s"):format(
		s and ("up, full size " .. show(s.max)) or "not up", k.hits or 0, k.meter == nil and "not known yet" or k.meter and "yes" or "no", show(metered()),
		s and s.seen.text or "-", s and s.seen.portrait or "-", s and (s.blind and "missing" or s.bars) or "-", s and show((manaText(s))) or "-", show(Try(UnitGetTotalAbsorbs, "player")))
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
		-- (A spell on a ward is not Mana Shield's: that takes physical blows.)
		if kind == "SPELL_ABSORB" and warded() then return end
		local f = C_CombatText and C_CombatText.GetCurrentEventInfo
		local _, absorbed = Try(f)
		onHit("text", absorbed)
		render()
	end)
	ME:On("UNIT_COMBAT", function(unit, _, flag)
		if unit ~= "player" or not shields.ManaShield or ME.issecret(flag) or flag ~= "ABSORB" or warded() then return end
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
	ME:On("PLAYER_REGEN_DISABLED", fightStarts)
	ME:On("PLAYER_REGEN_ENABLED", function()
		update()
		ME.After(1, function() Try(settle) update() end)
	end)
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
