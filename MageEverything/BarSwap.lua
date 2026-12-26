-- MageEverything: Bar swap. Your mage spells on the action bars, laid out
-- for the build you play, with one click.
--
-- After a respec the game leaves old talent spells on the bars and puts the
-- new ones nowhere. This works out a layout from the same priorities the
-- HUD uses: the spells you press most on 1 to 12, then Ctrl + 1 to 12, then
-- Shift + 1 to 12, buffs and conjures after the fight spells. The first nine places mean the same in
-- every build (main spell, second spell, instant, ... Counterspell, Blink),
-- so your fingers keep working when you change trees.
--
-- What it never does:
--   * change anything before you press Apply, or in combat;
--   * touch macros, items, mounts, other spells (professions, portals), a
--     button you pinned, or a low rank you keep on purpose;
--   * change key bindings, or bars that are not shown.
-- Undo (in the window, or /mage undo) puts the old buttons back.
--
-- Bars that are complete for a build are remembered per character, and
-- offered again when you come back to that build.
local _, ME = ...
local BS = ME:NewModule("BarSwap")
local FX = ME.FX

local function db() return ME.db.barswap end
local function G(name) return rawget(_G, name) end

---------------------------------------------------------------------------
-- What each build wants
---------------------------------------------------------------------------
-- { spell (or a list: the first one you know), what it is for, kind }
-- kind: nil = the build needs it; "want" = placed when there is room;
-- "old" = only when it was on your bars already.
-- Places 1-9 are the same job in every build. When you do not know a spell
-- for one of them, the first extra takes the place and the rest stay put.
local ROLES = 9
local UTILITY = {
	{ "FrostNova", "Root" }, { "ConeOfCold", "Close range, slows" }, { "Counterspell", "Interrupt" },
	{ "Polymorph", "Crowd control" }, { "Blink", "Escape" },
}
local BUILDS = {
	FROST = {
		first = { { { "Frostbolt", "Fireball" }, "Main spell" }, { "IceLance", "Shatter and moving" }, { "FireBlast", "Instant" }, { "IceBarrier", "Shield" } },
		extra = { { "Blizzard", "Area, channelled" }, { "ArcaneExplosion", "Area, close" }, { "IceBlock", "Emergency" }, { "ColdSnap", "Resets Frost cooldowns" },
			{ "Evocation", "Mana back" }, { "ManaShield", "Shield", "want" }, { "Shoot", "Wand", "want" },
			{ "Fireball", "Not used by this build", "old" }, { "ArcaneMissiles", "Missile Barrage", "old" }, { "Flamestrike", "Not used by this build", "old" },
			{ "Scorch", "Not used by this build", "old" } },
	},
	FIRE = {
		first = { { { "FrostfireBolt", "Fireball", "Frostbolt" }, "Main spell" }, { "Pyroblast", "Opener and Heating Up" }, { "FireBlast", "Instant" }, { "Scorch", "Short cast, Fire Vulnerability" } },
		extra = { { "Flamestrike", "Area" }, { "BlastWave", "Area, close" }, { "Combustion", "Burst" }, { "ArcaneExplosion", "Area, close" }, { "Evocation", "Mana back" },
			{ "IceBlock", "Emergency" }, { "IceBarrier", "Shield" }, { "Fireball", "Second main spell", "want" }, { "Frostbolt", "Slow", "want" },
			{ "ManaShield", "Shield", "want" }, { "Shoot", "Wand", "want" }, { "IceLance", "Moving", "old" }, { "ArcaneMissiles", "Missile Barrage", "old" },
			{ "Blizzard", "Not used by this build", "old" } },
	},
	ARCANE = {
		first = { { { "ArcaneBlast", "Frostbolt", "Fireball" }, "Main spell" }, { "ArcaneMissiles", "Missile Barrage, Clearcasting" }, { "FireBlast", "Instant" }, { "ArcaneWrath", "On cooldown" } },
		extra = { { "PresenceOfMind", "Instant next cast" }, { "ArcanePower", "Burst" }, { "Pyroblast", "With Presence of Mind" }, { "ArcaneExplosion", "Area, close" },
			{ "Blizzard", "Area, channelled" }, { "Evocation", "Mana back" }, { "IceBlock", "Emergency" }, { "IceBarrier", "Shield" },
			{ { "Frostbolt", "Fireball" }, "While Arcane Blast drops, slow" }, { "ManaShield", "Shield", "want" }, { "Shoot", "Wand", "want" },
			{ "IceLance", "Moving", "old" }, { "Fireball", "Not used by this build", "old" }, { "Scorch", "Not used by this build", "old" },
			{ "Flamestrike", "Not used by this build", "old" }, { "BlastWave", "Area, close", "old" } },
	},
}
BUILDS.NONE = BUILDS.FROST
-- Out of a fight: on the keys the fight spells leave.
local PREP = {
	{ { "IceArmor", "FrostArmor" }, "Armor", "want" }, { "MageArmor", "Armor", "want" }, { "ArcaneIntellect", "Buff", "want" }, { "ArcaneBrilliance", "Group buff", "want" },
	{ "ConjureWater", "Conjure", "want" }, { "ConjureFood", "Conjure", "want" },
	{ { "ConjureManaRuby", "ConjureManaCitrine", "ConjureManaJade", "ConjureManaAgate" }, "Mana gem", "want" },
	{ "RemoveCurse", "Utility", "want" }, { "SlowFall", "Utility", "want" }, { "WillOfTheForsaken", "Racial", "want" }, { "Cannibalize", "Racial", "want" },
	{ "FireWard", "Ward", "want" }, { "FrostWard", "Ward", "want" }, { "DampenMagic", "Buff", "want" },
}
BS.BUILDS = BUILDS

-- The spells this build wants, best first: { key, label, kind, prep }.
-- had: keys on your bars now (the "old" ones are only kept, never added).
local function wantedList(spec, had)
	local b = BUILDS[spec] or BUILDS.FROST
	local seen = {}
	local function pick(e)
		local keys = type(e[1]) == "table" and e[1] or { e[1] }
		if spec == "FIRE" and keys[1] == "FrostfireBolt" and ME.db.hud.fireballFiller then keys = { "Fireball", "FrostfireBolt" } end
		for _, k in ipairs(keys) do
			if ME.Known(k) then
				if seen[k] or (e[3] == "old" and not had[k]) then return nil end
				seen[k] = true
				return { key = k, label = e[2], kind = e[3] }
			end
		end
	end
	local roles, extra, prep = {}, {}, {}
	for i, e in ipairs(b.first) do roles[i] = pick(e) or false end
	for i, e in ipairs(UTILITY) do roles[#b.first + i] = pick(e) or false end
	for _, e in ipairs(b.extra) do extra[#extra + 1] = pick(e) end
	local fight = {}
	for i = 1, ROLES do
		local e = roles[i]
		if not e then
			-- An extra the build needs takes the empty place.
			if extra[1] and not extra[1].kind then e = table.remove(extra, 1) end
		end
		if e then fight[#fight + 1] = e end
	end
	for _, e in ipairs(extra) do fight[#fight + 1] = e end
	for _, e in ipairs(PREP) do prep[#prep + 1] = pick(e) end
	-- Anything else of yours that was on the bars keeps a button too.
	local rest = {}
	for k in pairs(had) do if not seen[k] and ME.Known(k) then rest[#rest + 1] = k end end
	table.sort(rest)
	for _, k in ipairs(rest) do prep[#prep + 1] = { key = k, label = "Was on your bars", kind = "old" } end
	for _, e in ipairs(prep) do e.prep = true end
	return fight, prep
end
BS.Wanted = wantedList

---------------------------------------------------------------------------
-- Keys: the order buttons are filled in
---------------------------------------------------------------------------
-- Laid out for a mouse with twelve thumb buttons (a Razer Naga): 1 to 12
-- first, then Ctrl + 1 to 12, then Shift + 1 to 12, then every other key.
-- The thumb pad sends 1..9, 0, - and = (or the number pad's keys).
local PAD = { ["1"] = 1, ["2"] = 2, ["3"] = 3, ["4"] = 4, ["5"] = 5, ["6"] = 6, ["7"] = 7, ["8"] = 8, ["9"] = 9, ["0"] = 10, ["-"] = 11, ["="] = 12,
	NUMPAD1 = 1, NUMPAD2 = 2, NUMPAD3 = 3, NUMPAD4 = 4, NUMPAD5 = 5, NUMPAD6 = 6, NUMPAD7 = 7, NUMPAD8 = 8, NUMPAD9 = 9, NUMPAD0 = 10,
	NUMPADMINUS = 11, NUMPADPLUS = 12 }
local MODS = { [""] = 0, CTRL = 12, SHIFT = 24, ALT = 36 }
local function ease(key)
	if type(key) ~= "string" or key == "" then return nil end
	local mods, base = {}, key
	for _, m in ipairs({ "ALT", "CTRL", "SHIFT", "META" }) do
		if base:find(m .. "-", 1, true) then mods[#mods + 1] = m base = base:gsub(m .. "%-", "", 1) end
	end
	local n, add = PAD[base], MODS[table.concat(mods, "-")]
	-- The number pad a hair after the number row, so ties never flip.
	if n and add then return n + add + (base:find("^NUMPAD") and 0.5 or 0) end
	return 100 + (add or 48)
end
BS.Ease = ease

---------------------------------------------------------------------------
-- Reading the bars
---------------------------------------------------------------------------
-- First slot -> the bar's frame. The main bar is always there.
local FRAMES = { [61] = "MultiBarBottomLeft", [49] = "MultiBarBottomRight", [25] = "MultiBarRight", [37] = "MultiBarLeft",
	[145] = "MultiBar5", [157] = "MultiBar6", [169] = "MultiBar7" }
local LABELS = { [1] = "Main bar", [61] = "Bar 2", [49] = "Bar 3", [25] = "Bar 4", [37] = "Bar 5", [145] = "Bar 6", [157] = "Bar 7", [169] = "Bar 8" }
-- How many buttons of a bar you can see (0: the bar is off).
local function barSize(first)
	local f = first == 1 and (G("MainActionBar") or G("MainMenuBar")) or (FRAMES[first] and G(FRAMES[first]))
	if first ~= 1 and not (type(f) == "table" and f.IsShown and ME.Bool(ME.Try(f.IsShown, f))) then return 0 end
	local n = type(f) == "table" and ME.Plain(f.numButtonsShowable)
	return type(n) == "number" and n >= 1 and math.min(12, math.floor(n)) or 12
end

local function rankOf(id)
	local sub = C_Spell and C_Spell.GetSpellSubtext and ME.Plain(ME.Try(C_Spell.GetSpellSubtext, id))
	return type(sub) == "string" and tonumber(sub:match("(%d+)")) or nil
end

-- This character's record (by GUID: two characters can share a first name).
local function record()
	local root = ME.root
	root.barSwap = root.barSwap or {}
	local id = ME.Plain((ME.Try(UnitGUID, "player"))) or ME.charKey or "?"
	local r = root.barSwap[id]
	if not r then r = {} root.barSwap[id] = r end
	r.pins, r.layouts = r.pins or {}, r.layouts or {}
	return r
end
BS.Record = record

-- Every button you can see:
-- { slot, bar, i, key (binding), cost, id, name, spell (catalogue key),
--   kind, lost, locked (why it stays) }
function BS:Read()
	local list, bySpell = {}, {}
	local pins = record().pins
	for order, bar in ipairs(ME.ActionBars) do
		for i = 1, barSize(bar[1]) do
			local slot = bar[1] + i - 1
			local s = { slot = slot, bar = bar[1], order = order, i = i }
			local k1, k2 = ME.Try(GetBindingKey, bar[2] .. i)
			local c1, c2 = ease(k1), ease(k2)
			if c2 and (not c1 or c2 < c1) then k1, c1 = k2, c2 end
			s.key, s.cost = c1 and k1 or nil, c1
			local real, kind, id = ME.ActionSpellID(slot)
			s.kind = kind
			if kind == "spell" and real then
				s.id, s.name = real, ME.Spells.SpellName(real)
				s.spell = ME.KeyForSpell(real)
				if not s.spell then s.locked = "Not a mage spell"
				elseif not ME.Known(s.spell) then s.lost = true
				else bySpell[s.spell] = bySpell[s.spell] or {} table.insert(bySpell[s.spell], s) end
			elseif kind then
				s.locked = kind == "macro" and "Your macro" or kind == "item" and "Item" or "Not a spell"
				s.name = ME.ActionName(slot)
				if kind == "macro" and G("GetMacroSpell") then
					local spell = ME.Plain((ME.Try(GetMacroSpell, id)))
					-- Newer clients name the macro's spell instead of the macro.
					local _, sid, sub = ME.Try(GetActionInfo, slot)
					if type(spell) ~= "number" and sub == "spell" then spell = ME.Plain(sid) end
					s.id = type(spell) == "number" and spell or nil
					s.covers = s.id and ME.KeyForSpell(s.id) or nil
				elseif kind == "item" then s.item = id end
			elseif G("HasAction") and ME.Bool(ME.Try(HasAction, slot)) then
				s.locked = "Not readable"
			end
			if pins[slot] then
				s.pinned = true
				s.locked = s.locked or "Pinned by you"
				if s.spell and not s.lost then s.covers = s.spell end
			end
			list[#list + 1] = s
		end
	end
	-- A low rank next to the full one is there on purpose (a rank 1
	-- Frostbolt to slow), and so is one kept in the rank check.
	local keep = ME.db.lowrank and ME.db.lowrank.keep or {}
	for key, slots in pairs(bySpell) do
		local best = ME.Spell(key)
		local bestRank, full = rankOf(best), false
		for _, s in ipairs(slots) do if s.id == best then full = true end end
		for _, s in ipairs(slots) do
			local r = rankOf(s.id)
			if s.id ~= best and not s.locked and (keep[s.id] or (full and r and bestRank and r < bestRank)) then s.locked = "Low rank kept on purpose" end
		end
	end
	return list
end

---------------------------------------------------------------------------
-- The plan
---------------------------------------------------------------------------
BS.MODES = {
	{ "best", "Best layout", "Every mage spell where it works best for this build: what you press most on 1-12, then Ctrl + 1-12, then Shift + 1-12." },
	{ "swap", "Keep my keys", "Spells this build still uses stay where they are. Only old or empty buttons are filled with what is missing." },
	{ "saved", "My saved bars", "The bars you had the last time you played this build, with anything new added." },
}

local function savedLayout() return record().layouts[ME.spec] end

function BS:DefaultMode() return savedLayout() and "saved" or "best" end

-- mode -> { mode, slots, changes = { slot entries with .to / .clear },
-- added, removed, missing (no room), lost }. Changes nothing.
function BS:Plan(mode)
	mode = mode or self:DefaultMode()
	if mode == "saved" and not savedLayout() then mode = "best" end
	local slots = self:Read()
	local had, covered, free = {}, {}, {}
	for _, s in ipairs(slots) do
		if s.covers then covered[s.covers] = true end
		if not s.locked then
			free[#free + 1] = s
			if s.spell and not s.lost then had[s.spell] = true end
		end
	end
	local fight, prep = wantedList(ME.spec, had)
	local todo, info = {}, {}
	for _, l in ipairs({ fight, prep }) do
		for _, e in ipairs(l) do
			info[e.key] = e
			if not covered[e.key] then todo[#todo + 1] = e end
		end
	end
	local used, placed = {}, {}      -- slot -> entry; key -> slot
	local function put(s, e)
		used[s.slot], placed[e.key] = e, s
	end
	-- 1-12, Ctrl, Shift, other keys; buttons without a key last, bar by bar.
	local byEase = {}
	for i, s in ipairs(free) do byEase[i] = s end
	table.sort(byEase, function(a, b)
		local ca, cb = a.cost or 1000 + a.order, b.cost or 1000 + b.order
		if ca ~= cb then return ca < cb end
		if a.order ~= b.order then return a.order < b.order end
		return a.i < b.i
	end)
	local function nextFree()
		for _, s in ipairs(byEase) do if not used[s.slot] then return s end end
	end
	local function stay(test)
		for _, s in ipairs(byEase) do
			local e = s.spell and not s.lost and info[s.spell]
			if e and not used[s.slot] and not placed[e.key] and not covered[e.key] and test(e, s) then put(s, e) end
		end
	end
	if mode == "best" then
		for _, e in ipairs(todo) do
			if not e.prep then
				local s = nextFree()
				if s then put(s, e) end
			end
		end
		-- Buffs and conjures already on a key the fight spells leave stay there.
		stay(function(e, s) return e.prep and s.cost ~= nil end)
	else
		if mode == "saved" then
			local saved = savedLayout().slots
			for _, s in ipairs(byEase) do
				local e = saved[s.slot] and info[saved[s.slot]]
				if not e and saved[s.slot] and ME.Known(saved[s.slot]) then
					e = { key = saved[s.slot], label = "On your saved bars", kind = "old" }
					info[e.key] = e
				end
				if e and not placed[e.key] and not covered[e.key] then put(s, e) end
			end
		end
		-- What the build needs may push out what it does not use.
		stay(function(e) return e.kind ~= "old" end)
	end
	for _, e in ipairs(todo) do
		if not placed[e.key] and e.kind ~= "old" then
			local s = nextFree()
			if s then put(s, e) end
		end
	end
	stay(function() return true end)
	for _, e in ipairs(todo) do
		if not placed[e.key] then
			local s = nextFree()
			if s then put(s, e) end
		end
	end

	local p = { mode = mode, spec = ME.spec, slots = slots, changes = {}, added = {}, removed = {}, missing = {}, lost = {}, needs = {}, nokey = 0 }
	for _, s in ipairs(slots) do
		if s.lost then p.lost[#p.lost + 1] = s end
		if not s.locked then
			local e = used[s.slot]
			if e then
				s.to, s.label = e.key, e.label
				if ME.Spell(e.key) ~= s.id then p.changes[#p.changes + 1] = s end
				if not e.prep and not e.kind and not s.cost then p.nokey = p.nokey + 1 end
			elseif s.id then
				s.clear = true
				p.changes[#p.changes + 1] = s
			end
		end
	end
	local onNow = {}
	for k in pairs(had) do onNow[k] = true end
	for k in pairs(covered) do onNow[k] = true end
	for _, e in ipairs(todo) do
		if not placed[e.key] then p.missing[#p.missing + 1] = e.key
		elseif not onNow[e.key] then p.added[#p.added + 1] = e.key end
	end
	local gone = {}
	for _, s in ipairs(p.lost) do
		if not s.locked and not gone[s.spell] then gone[s.spell] = true p.removed[#p.removed + 1] = s.spell end
	end
	-- What the build needs that is on no button now.
	for _, e in ipairs(fight) do
		if not e.kind and not onNow[e.key] then p.needs[#p.needs + 1] = e.key end
	end
	return p
end

---------------------------------------------------------------------------
-- Changing the bars
---------------------------------------------------------------------------
local function cursorEmpty() return not (G("GetCursorInfo") and ME.Try(GetCursorInfo)) end
local function setSlot(slot, id)
	if G("ClearCursor") then pcall(ClearCursor) end
	if id then
		local pickup = (C_Spell and C_Spell.PickupSpell) or G("PickupSpell")
		if not pickup or not pcall(pickup, id) or cursorEmpty() then return false end
		pcall(PlaceAction, slot)
	else
		pcall(PickupAction, slot)
	end
	-- What was on the button is on the cursor now: put it away.
	if G("ClearCursor") then pcall(ClearCursor) end
	ME.ForgetActionSlots(slot)
	return true
end

local busy = false -- our own changes are not "you moved a button"

-- Keeps the bars of the build you play, once they hold all it needs.
local function snapshot(slots)
	local out = {}
	for _, s in ipairs(slots) do if s.spell and not s.lost then out[s.slot] = s.spell end end
	return { slots = out, at = time() }
end
function BS:SaveIfComplete()
	if busy or InCombatLockdown() or ME.spec == "NONE" or not (ME.specDetected or ME.db.specOverride ~= "AUTO") then return false end
	local r = record()
	if r.spec ~= ME.spec then return false end
	local p = self:Plan("swap")
	if #p.lost > 0 or #p.needs > 0 then return false end
	r.layouts[ME.spec] = snapshot(p.slots)
	return true
end

function BS:Apply(plan)
	if InCombatLockdown() then ME:Print("Bar swap: not in combat. Press it again after the fight.") return 0 end
	if not (G("PlaceAction") and G("PickupAction")) then ME:Print("Bar swap: this client does not let add-ons place spells.") return 0 end
	-- Worked out again now, so it never acts on bars that changed since.
	local p = self:Plan(plan and plan.mode)
	if #p.changes == 0 then ME:Print("Bar swap: your bars already match.") return 0 end
	local r, spec = record(), ME.spec
	local before, oldLayout = {}, r.layouts[spec]
	busy = true
	local n, failed = 0, 0
	for _, s in ipairs(p.changes) do
		if setSlot(s.slot, s.to and ME.Spell(s.to) or nil) then
			before[#before + 1] = { slot = s.slot, id = s.id }
			n = n + 1
		else failed = failed + 1 end
	end
	busy = false
	r.spec = spec
	r.layouts[spec] = snapshot(self:Read())
	self.undo = function()
		if InCombatLockdown() then
			ME:Print("Bar swap: Undo works after the fight.")
			return false
		end
		busy = true
		local gone = 0
		for _, b in ipairs(before) do
			if not setSlot(b.slot, b.id) then
				-- A spell you no longer know cannot be put back.
				setSlot(b.slot, nil)
				gone = gone + 1
			end
		end
		busy = false
		r.layouts[spec] = oldLayout
		-- Once only, from the window or from /mage undo.
		if ME.lastUndo and ME.lastUndo.fn == BS.undo then ME.lastUndo = nil end
		BS.undo = nil
		if gone > 0 then ME:Print(("Bar swap: %d button%s held a spell you no longer know and stay%s empty."):format(gone, gone == 1 and "" or "s", gone == 1 and "s" or "")) end
		BS:Refresh()
		return true
	end
	ME.Tools:Remember("the bar swap", self.undo)
	ME:Print(("Bar swap: %d button%s set for %s. Undo in the window, or /mage undo."):format(n, n == 1 and "" or "s", self.SpecName(spec)))
	-- The game may refuse a button without saying so: look again.
	ME.After(1, function()
		if InCombatLockdown() or not BS.undo then return end
		local bad = failed
		local now = {}
		for _, s in ipairs(BS:Read()) do now[s.slot] = s end
		for _, s in ipairs(p.changes) do
			local c = now[s.slot]
			if c and s.to and c.spell ~= s.to then bad = math.max(bad, failed) + 1 end
		end
		if bad > 0 then ME:Print(("Bar swap: %d button%s did not take. Press Apply again; if it stays like that, tell me what /mage bars list says."):format(bad, bad == 1 and "" or "s")) end
	end)
	self:Refresh()
	return n
end

function BS.SpecName(spec)
	spec = spec or ME.spec
	return spec == "NONE" and "no talents yet" or spec:sub(1, 1) .. spec:sub(2):lower()
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local win
local SIZE, GAP, LEFT, WIDTH = 32, 4, 70, 516

local function names(keys, max)
	local out = {}
	for i, k in ipairs(keys) do
		if i > max then out[#out + 1] = ("%d more"):format(#keys - max) break end
		out[#out + 1] = ME.SpellLabel(k)
	end
	return table.concat(out, ", ")
end

local function cell(row, i)
	local b = CreateFrame("Button", nil, row)
	b:SetSize(SIZE, SIZE)
	b:SetPoint("LEFT", LEFT + (i - 1) * (SIZE + GAP), 0)
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAllPoints()
	b.bg:SetColorTexture(1, 1, 1, 0.05)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetAllPoints()
	b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	b.border = FX.Border(b, 1, 1, 1, 1, 0.1)
	b.keytext = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
	b.keytext:SetPoint("TOPRIGHT", -1, -2)
	b.keytext:SetTextColor(1, 1, 1)
	b.pin = b:CreateTexture(nil, "OVERLAY")
	b.pin:SetSize(8, 8)
	b.pin:SetPoint("BOTTOMLEFT", 2, 2)
	b.pin:SetColorTexture(1, 0.82, 0, 1)
	b.pin:Hide()
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.15)
	b:SetScript("OnEnter", function(self)
		local s = self.s
		if not s then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		local now = s.item and ME.SpellLabel("item:" .. s.item) or s.name or (s.kind and "?") or "empty"
		if s.locked then
			GameTooltip:SetText(now, 1, 1, 1)
			GameTooltip:AddLine("Stays: " .. s.locked, 0.6, 0.6, 0.6)
		else
			GameTooltip:SetText(s.to and ME.SpellLabel(s.to) or "Empty", 1, 1, 1)
			if s.label then GameTooltip:AddLine(s.label, 0.41, 0.8, 0.94) end
			if s.changed then GameTooltip:AddLine("Now: " .. now .. (s.lost and " (you no longer know it)" or ""), 0.8, 0.8, 0.8) end
		end
		GameTooltip:AddLine(s.key and ("Key: " .. s.key) or "No key bound", 0.6, 0.6, 0.6)
		GameTooltip:AddLine(s.pinned and "Click to let Bar swap use this button again" or "Click to pin: this button stays as it is now", 1, 0.82, 0, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetScript("OnClick", function(self)
		local s = self.s
		if not s then return end
		local pins = record().pins
		pins[s.slot] = not pins[s.slot] or nil
		GameTooltip:Hide()
		BS:Refresh()
	end)
	return b
end

local function build()
	win = CreateFrame("Frame", "MageEverythingBarSwap", UIParent)
	win:SetSize(WIDTH, 300)
	win:SetPoint("CENTER", 0, 80)
	win:SetFrameStrata("DIALOG")
	win:SetClampedToScreen(true)
	win:EnableMouse(true)
	FX.Movable(win)
	if UISpecialFrames then table.insert(UISpecialFrames, "MageEverythingBarSwap") end
	local chrome = FX.Window(win, { title = "Bar swap", subtitle = true, icon = "Interface\\Icons\\INV_Misc_Book_09", header = 38, accent = { 0.41, 0.8, 0.94 } })
	win.title, win.subtitle = chrome.title, chrome.subtitle
	win.modes = {}
	for i, m in ipairs(BS.MODES) do
		local b = FX.Button(win, m[2], 120, 22)
		b:SetPoint("TOPLEFT", 12 + (i - 1) * 126, -46)
		b:SetScript("OnClick", function() win.mode = m[1] BS:Refresh() end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(m[2], 1, 1, 1)
			GameTooltip:AddLine(m[3], nil, nil, nil, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		win.modes[i] = b
	end
	win.rows = {}
	for i, bar in ipairs(ME.ActionBars) do
		local row = CreateFrame("Frame", nil, win)
		row:SetSize(WIDTH - 24, SIZE)
		row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		FX.Font(row.label, 11)
		row.label:SetTextColor(unpack(FX.UI.dim))
		row.label:SetPoint("LEFT", 0, 0)
		row.label:SetText(LABELS[bar[1]])
		row.cells = {}
		for c = 1, 12 do row.cells[c] = cell(row, c) end
		row.first = bar[1]
		win.rows[i] = row
	end
	win.info = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(win.info, 11)
	win.info:SetJustifyH("LEFT")
	win.info:SetJustifyV("TOP")
	win.info:SetWidth(WIDTH - 24)
	win.info:SetSpacing(3)
	win.apply = FX.Button(win, "Apply", 180, 28, { size = 13 })
	win.apply:SetPoint("BOTTOMLEFT", 12, 12)
	win.apply:SetSelected(true)
	win.apply:SetScript("OnClick", function() ME.Call("Bar swap", function() BS:Apply(win.plan) end) end)
	win.undo = FX.Button(win, "Undo", 90, 28, { size = 12 })
	win.undo:SetPoint("LEFT", win.apply, "RIGHT", 8, 0)
	win.undo:SetScript("OnClick", function()
		if BS.undo then ME.Call("Bar swap undo", BS.undo) end
	end)
	win.done = FX.Button(win, "Close", 90, 28, { size = 12 })
	win.done:SetPoint("BOTTOMRIGHT", -12, 12)
	win.done:SetScript("OnClick", function() win:Hide() end)
	win:Hide()
end

function BS:Refresh()
	if not (win and win:IsShown()) then return end
	local p = self:Plan(win.mode)
	win.plan, win.mode = p, p.mode
	local pts = ME.specPoints
	win.title:SetText("Bar swap: " .. self.SpecName())
	win.subtitle:SetText(("Arcane %d / Fire %d / Frost %d. A preview: nothing changes until you press Apply."):format(pts.ARCANE or 0, pts.FIRE or 0, pts.FROST or 0))
	for i, m in ipairs(self.MODES) do
		win.modes[i]:SetSelected(m[1] == p.mode)
		win.modes[i]:SetEnabled(m[1] ~= "saved" or savedLayout() ~= nil)
	end
	local changed, bySlot = {}, {}
	for _, s in ipairs(p.changes) do s.changed = true changed[s.slot] = true end
	for _, s in ipairs(p.slots) do bySlot[s.slot] = s end
	local y = -78
	for _, row in ipairs(win.rows) do
		local any = false
		for c, b in ipairs(row.cells) do
			local s = bySlot[row.first + c - 1]
			b.s = s
			b:SetShown(s ~= nil)
			if s then
				any = true
				local key = s.key and ME.ShortKey(s.key) or ""
				b.keytext:SetText(#key <= 4 and key or "")
				local tex
				if s.locked then
					tex = ME.Plain((ME.Try(GetActionTexture, s.slot))) or (s.id and ME.Plain((ME.Try(C_Spell.GetSpellTexture, s.id))))
				elseif s.to then tex = ME.SpellIcon(s.to) end
				b.icon:SetTexture(tex)
				b.icon:SetShown(tex ~= nil)
				b.icon:SetDesaturated(s.locked and true or false)
				b.icon:SetAlpha(s.locked and 0.55 or 1)
				b.pin:SetShown(s.pinned or false)
				if s.changed and s.clear then b.border:SetColor(1, 0.35, 0.3, 0.9)
				elseif s.changed then b.border:SetColor(0.3, 1, 0.4, 0.95)
				else b.border:SetColor(1, 1, 1, 0.1) end
			end
		end
		row:SetShown(any)
		if any then
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 12, y)
			y = y - SIZE - 6
		end
	end
	local lines = {}
	if ME.spec == "NONE" then lines[#lines + 1] = "|cffff8866No talent points found: spend them first, then this follows your build.|r" end
	if #p.removed > 0 then lines[#lines + 1] = "|cffff8866No longer known:|r " .. names(p.removed, 6) end
	if #p.added > 0 then lines[#lines + 1] = "|cff4dff66Added:|r " .. names(p.added, 6) end
	if #p.missing > 0 then lines[#lines + 1] = "|cffffd100No room for:|r " .. names(p.missing, 5) .. ". Turn on another bar in the game's options." end
	if p.nokey > 0 then lines[#lines + 1] = ("|cffffd100%d fight spell%s on a button without a key.|r Bind more keys for a better layout."):format(p.nokey, p.nokey == 1 and " is" or "s are") end
	if #p.changes == 0 then lines[#lines + 1] = "|cff4dff66Your bars already match this layout.|r" end
	lines[#lines + 1] = "|cff888888Green: changes. Red: emptied. Faded: stays (macros, items, other spells). Click a button to pin it.|r"
	win.info:ClearAllPoints()
	win.info:SetPoint("TOPLEFT", 12, y - 4)
	win.info:SetText(table.concat(lines, "\n"))
	local h = win.info:GetStringHeight()
	win:SetHeight(-y + 4 + math.max(14, tonumber(ME.Plain(h)) or #lines * 15) + 54)
	win.apply:SetText(#p.changes > 0 and ("Apply (%d change%s)"):format(#p.changes, #p.changes == 1 and "" or "s") or "Apply")
	win.apply:SetEnabled(#p.changes > 0 and not InCombatLockdown())
	win.undo:SetEnabled(self.undo ~= nil and not InCombatLockdown())
end

function BS:IsShown() return win ~= nil and win:IsShown() and true or false end
function BS:Open(mode)
	if not win then build() end
	win.mode = mode or self:DefaultMode()
	win:Show()
	self:Refresh()
end
function BS:Toggle()
	if self:IsShown() then win:Hide() else self:Open() end
end

-- /mage bars list: what it reads, in chat.
function BS:List()
	local p = self:Plan()
	ME:Print(("Bar swap: %s, layout '%s', %d buttons seen, %d change%s."):format(self.SpecName(), p.mode, #p.slots, #p.changes, #p.changes == 1 and "" or "s"))
	for _, s in ipairs(p.changes) do
		ME:Print(("  slot %d (%s): %s%s -> %s"):format(s.slot, s.key or "no key", s.name or "empty", s.lost and " (not known)" or "", s.to and ME.SpellLabel(s.to) or "empty"))
	end
end

---------------------------------------------------------------------------
-- After a respec
---------------------------------------------------------------------------
-- Once the talents have settled: a new build opens the window (it still
-- changes nothing by itself); the first time only a line in chat.
function BS:CheckBuild()
	if ME.spec == "NONE" or not ME.specDetected then return end
	local r = record()
	local old = r.spec
	r.spec = ME.spec
	if old == nil or old == ME.spec then self:SaveIfComplete() end
	local p = self:Plan()
	if old == ME.spec then
		-- Same tree, other talents: a line in chat, once per set of lost spells.
		local sig = {}
		for _, s in ipairs(p.lost) do if not s.locked then sig[#sig + 1] = s.slot .. s.spell end end
		local text = table.concat(sig, ",")
		if text ~= "" and text ~= r.told and db().offer then
			ME:Print(("%d button%s on your bars hold%s a spell you no longer know. /mage bars fills %s for this build."):format(#sig, #sig == 1 and "" or "s", #sig == 1 and "s" or "", #sig == 1 and "it" or "them"))
		end
		r.told = text
		return
	end
	if #p.changes == 0 or not db().offer then return end
	if old == nil then
		if #p.lost > 0 or #p.needs > 0 then
			ME:Print(("Your bars are not set up for %s yet (%d spell%s missing). /mage bars lays them out."):format(self.SpecName(), #p.needs, #p.needs == 1 and "" or "s"))
		end
		return
	end
	ME:Print(("New build: %s. Bar swap shows how your bars could look; press Apply to use it."):format(self.SpecName()))
	self:Open()
end

function BS:OnLogin()
	-- Each new event starts the wait again: points can be spent one by one.
	local token, saveToken = 0, 0
	local function soon()
		token = token + 1
		local mine = token
		ME.After(4, function()
			if mine ~= token then return end
			local function go() ME.Call("Bar swap check", function() BS:CheckBuild() BS:Refresh() end) end
			if InCombatLockdown() then ME:AfterCombat(go) else go() end
		end)
	end
	ME:Listen("SPEC_CHANGED", soon)
	ME:Listen("SPELLS_UPDATED", soon)
	ME:On("ACTIONBAR_SLOT_CHANGED", function()
		if busy or saveToken > 0 then return end
		saveToken = 1
		ME.After(3, function()
			saveToken = 0
			ME.Call("Bar swap save", function() BS:SaveIfComplete() BS:Refresh() end)
		end)
	end)
	ME:On("UPDATE_BINDINGS", function() BS:Refresh() end)
	ME:On("PLAYER_REGEN_DISABLED", function() BS:Refresh() end)
	ME:On("PLAYER_REGEN_ENABLED", function() BS:Refresh() end)
end
