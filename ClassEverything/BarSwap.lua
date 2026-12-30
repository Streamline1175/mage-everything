-- ClassEverything: Bar swap. Your spells on the action bars, laid out for
-- the build you play, with one click.
--
-- After a respec the game leaves old talent spells on the bars and puts the
-- new ones nowhere. This works out a layout from the same priorities the
-- HUD uses, bar by bar (what goes where comes with the class: its Bars.lua):
--   * main bar: what you press in every fight. Its first nine places mean
--     the same in every build of a class (main spell, second spell, ...
--     7 interrupt, 8 control, 9 escape), so your fingers keep working when
--     you change trees;
--   * Bar 2: the big cooldowns, for a boss or a pull that goes wrong, then
--     what else the build needs and the main bar has no room for;
--   * Bar 3: only when that takes a third bar;
--   * every bar after those: optional spells (buffs, conjures, wards), and
--     what is not a class spell: your macros, items, professions, mounts.
-- A stance, a form or stealth gives the main bar other buttons. The one your
-- build fights in is laid out as the main bar; each of the others gets what
-- you press there, and your own buttons on it stay where they are.
--
-- What it never does:
--   * change anything before you press Apply, or in combat;
--   * edit or lose a button of yours. Macros, items and other spells are
--     moved as they are, and stay where they are when no other button is
--     free. One you pinned is not touched. The one macro it makes and places
--     is its own: every mana gem on one key (Gems.lua);
--   * change your keys, unless you press "Set my keys" first (BarKeys.lua),
--     or bars that are not shown.
-- Undo (in the window, or /ce undo) puts the old buttons and keys back.
--
-- Bars that are complete for a build are remembered per character, and
-- offered again when you come back to that build.
local _, ME = ...
local BS = ME:NewModule("BarSwap")
local FX = ME.FX

local function db() return ME.db.barswap end
local function G(name) return rawget(_G, name) end
-- These moved into C_ActionBar; older clients have them as globals.
local function action(name, slot)
	local C = G("C_ActionBar")
	return ME.Try(type(C) == "table" and C[name] or G(name), slot)
end

---------------------------------------------------------------------------
-- What each build wants
---------------------------------------------------------------------------
-- ME.BARS, from the class: { utility, builds = { [spec] = build }, prep, pages,
-- change = what gives the main bar other buttons ("stance") }.
-- An entry: { spell (or a list: the first one you know), what it is for, kind }
-- kind: nil = the build needs it; "want" = placed when there is room;
-- "old" = only when it was on your bars already.
-- A build:
--   first  with utility the places 1-9: the same job in every build. When you
--          do not know a spell for one of them, the next spell the build
--          needs takes the place and the rest stay put
--   pull   what else you press in fight after fight (main bar)
--   big    cooldowns of two minutes and more, for bosses (Bar 2)
--   more   needed, but not in every fight: the keys these leave
--   old    not used by this build: with the optional spells
-- Where the main bar changes, a build has base (the pages it fights in, the
-- first one you have) in place of first and pull, and the lists are the
-- pages': { first = slot, name, short, needs = a spell that opens it, list };
-- build.pages[key] stands in for a page's list.
-- prep: optional, not pressed in a fight, or hardly ever.
local ROLES = 9
local function build(spec)
	local B = ME.BARS.builds
	return B[spec or ME.spec] or B.NONE
end

-- The pages the main bar has for you, the one this build fights in first.
local PLAIN = { { first = 1 } }
local function pages(spec)
	local defs = ME.BARS and ME.BARS.pages
	if not defs then return PLAIN end
	local b, out = build(spec), {}
	local function open(k) return not defs[k].needs or ME.FirstKnown(unpack(defs[k].needs)) ~= nil end
	local base
	for _, k in ipairs(b.base) do if open(k) then base = k break end end
	if not base then return PLAIN end
	local function add(k)
		local d = defs[k]
		out[#out + 1] = { key = k, first = d.first, name = d.name, short = d.short, list = b.pages and b.pages[k] or d.list }
	end
	add(base)
	local rest = {}
	for k in pairs(defs) do if k ~= base and open(k) then rest[#rest + 1] = k end end
	table.sort(rest, function(x, y) return defs[x].first < defs[y].first end)
	for _, k in ipairs(rest) do add(k) end
	return out
end
BS.Pages = pages

-- The bars this works on: { first slot, key binding, page, extra }. The main
-- bar, the other bars, then (extra) what else the main bar shows.
local function barList()
	local out, pg = {}, pages()
	for _, bar in ipairs(ME.ActionBars) do
		out[#out + 1] = bar[1] == 1 and { pg[1].first, bar[2], page = pg[1] } or bar
	end
	for i = 2, #pg do out[#out + 1] = { pg[i].first, ME.ActionBars[1][2], page = pg[i], extra = true } end
	return out
end
-- Slots 73 to 120 are the main bar's too: what a stance, a form or stealth
-- puts there.
local function isMain(first) return first == 1 or (first >= 73 and first <= 120) end

-- "Known" and "which spell" for the one key as well.
-- (Mana gems: a mage's, ME.ALLGEMS.)
local GEMS = "ManaGems"
local function known(key)
	if key == GEMS then return ME.Gems ~= nil and ME.Gems:Usable() end
	return ME.Known(key)
end
local function gemsOn(slot) return ME.Gems ~= nil and ME.Gems.OnSlot(slot) end
local function idOf(key)
	if key == GEMS then return GEMS end
	return ME.Spell(key)
end

-- The spells for this build, best first: { key, label, kind, tier }. Two
-- lists: what you need in a fight (tier 1: every fight, 2: big cooldowns,
-- 3: the rest) and what is optional (tier 4).
-- had: keys on your bars now (the "old" ones are only kept, never added).
-- skip: spells you have told it to leave out.
-- away: spells with a place on another page of the main bar; they need no
-- second button.
local function wantedList(spec, had, skip, away)
	local B, b = ME.BARS, build(spec)
	local seen = {}
	for k in pairs(skip or {}) do seen[k] = true end
	local oneKey = not seen[GEMS] and known(GEMS)
	local function pick(e)
		local keys = type(e[1]) == "table" and e[1] or { e[1] }
		if spec == "FIRE" and keys[1] == "FrostfireBolt" and ME.db.hud.fireballFiller then keys = { "Fireball", "FrostfireBolt" } end
		local kind = e[3]
		if e.gem then kind = oneKey and "old" or "want" end
		for _, k in ipairs(keys) do
			if known(k) then
				if seen[k] or (kind == "old" and not had[k]) then return nil end
				seen[k] = true
				return { key = k, label = e[2], kind = kind }
			end
		end
	end
	local function picks(tier, list)
		local l = {}
		for _, e in ipairs(list) do
			local x = pick(e)
			if x then x.tier = tier l[#l + 1] = x end
		end
		return l
	end
	local roles, after = {}, b.pull
	local list = pages(spec)[1].list
	if list then
		after = {}
		for i, e in ipairs(list) do
			if i <= ROLES then roles[i] = pick(e) or false else after[#after + 1] = e end
		end
	elseif b.first then
		for i, e in ipairs(b.first) do roles[i] = pick(e) or false end
		for i, e in ipairs(B.utility) do roles[#b.first + i] = pick(e) or false end
	end
	local pull, big, more = picks(1, after or {}), picks(2, b.big), picks(3, b.more)
	local fight = {}
	for i = 1, ROLES do
		local e = roles[i]
		if not e then
			-- The next one the build needs takes the empty place.
			for _, l in ipairs({ pull, more }) do
				for j, x in ipairs(l) do
					if not e and not x.kind then e = table.remove(l, j) end
				end
			end
		end
		if e then e.tier = 1 fight[#fight + 1] = e end
	end
	for _, l in ipairs({ pull, big, more }) do for _, e in ipairs(l) do fight[#fight + 1] = e end end
	local rest = picks(4, B.prep)
	for _, e in ipairs(picks(4, b.old or {})) do rest[#rest + 1] = e end
	-- Anything else of yours that was on the bars keeps a button too.
	local others = {}
	for k in pairs(had) do if not seen[k] and known(k) and not (away and away[k]) then others[#others + 1] = k end end
	table.sort(others)
	for _, k in ipairs(others) do rest[#rest + 1] = { key = k, label = "Was on your bars", kind = "old", tier = 4 } end
	return fight, rest
end
BS.Wanted = wantedList

-- What you press on another page of the main bar, in order: { key, label,
-- kind, tier }.
local function pageList(page, had, skip)
	local seen, roles, after = {}, {}, {}
	for k in pairs(skip or {}) do seen[k] = true end
	for i, e in ipairs(page.list or {}) do
		local x = false
		for _, k in ipairs(type(e[1]) == "table" and e[1] or { e[1] }) do
			if known(k) then
				if not seen[k] and (e[3] ~= "old" or had[k]) then seen[k] = true x = { key = k, label = e[2], kind = e[3], tier = 1 } end
				break
			end
		end
		if i <= ROLES then roles[i] = x elseif x then after[#after + 1] = x end
	end
	local out = {}
	for _, x in ipairs(roles) do
		if not x then for j, a in ipairs(after) do if not a.kind then x = table.remove(after, j) break end end end
		if x then out[#out + 1] = x end
	end
	for _, x in ipairs(after) do out[#out + 1] = x end
	return out
end

---------------------------------------------------------------------------
-- Reading the bars
---------------------------------------------------------------------------
-- Which button of a bar comes first: the one with the easiest key.
local ease = ME.BarKeys.Ease
BS.Ease = ease

-- First slot -> the bar's frame. The main bar is always there.
local FRAMES = { [61] = "MultiBarBottomLeft", [49] = "MultiBarBottomRight", [25] = "MultiBarRight", [37] = "MultiBarLeft",
	[145] = "MultiBar5", [157] = "MultiBar6", [169] = "MultiBar7" }
local NAMES = { [1] = "Main bar", [61] = "Bar 2", [49] = "Bar 3", [25] = "Bar 4", [37] = "Bar 5", [145] = "Bar 6", [157] = "Bar 7", [169] = "Bar 8" }
local function label(first)
	if not isMain(first) then return NAMES[first] end
	local pg = pages()
	for _, page in ipairs(pg) do if page.first == first and page.name and #pg > 1 then return "Main bar, " .. page.name end end
	return NAMES[1]
end
-- These hold what you need in a fight, as many of them as that takes.
local function inFights(first) return first == 61 or first == 49 or isMain(first) end
-- How many buttons of a bar you can see (0: the bar is off).
local function barSize(first)
	local main = isMain(first)
	local f = main and (G("MainActionBar") or G("MainMenuBar")) or (FRAMES[first] and G(FRAMES[first]))
	if not main and not (type(f) == "table" and f.IsShown and ME.Bool(ME.Try(f.IsShown, f))) then return 0 end
	local n = type(f) == "table" and ME.Plain(f.numButtonsShowable)
	return type(n) == "number" and n >= 1 and math.min(12, math.floor(n)) or 12
end
ME.BarSize = barSize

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
	r.low = r.low or {}   -- slot -> the low rank Bar swap put there
	r.skip = r.skip or {} -- spells you want on no button
	return r
end
BS.Record = record

-- Something of yours on a button, told apart by what it is.
local function signature(slot, kind, id)
	if kind == "macro" then
		local text = ME.Plain((action("GetActionText", slot)))
		if type(text) == "string" and text:find("%S") then return "=macro:" .. text end
	end
	return ("=%s:%s"):format(tostring(kind), tostring(ME.Plain(id)))
end
-- What is on a button now, as Undo notes it: a class spell's ID, the gem key,
-- false for an empty one, a signature for something else.
local function onSlot(slot)
	local real, kind, id = ME.ActionSpellID(slot, true)
	if kind == nil then return false end
	if kind == "spell" and real and ME.KeyForSpell(real) then return real end
	if kind == "macro" and gemsOn(slot) then return GEMS end
	return signature(slot, kind, kind == "spell" and real or id)
end
local function isThing(was) return type(was) == "string" and was:sub(1, 1) == "=" end

-- The easier one of a button's first two keys, and how easy it is.
local function bestKey(keys)
	local k1, k2 = keys[1], keys[2]
	local c1, c2 = ease(k1), ease(k2)
	if c2 and (not c1 or c2 < c1) then k1, c1 = k2, c2 end
	return c1 and k1 or nil, c1
end

-- Every button you can see:
-- { slot, bar, i, extra (another page of the main bar), key (binding), cost,
--   id, name, spell (catalogue key),
--   kind, lost,
--   thing (not a spell to lay out, but yours: what it is; tag tells it apart),
--   was (what is on it, as onSlot says it), locked (why it stays put) }
-- kp: the keys as "Set my keys" would have them.
function BS:Read(kp)
	local list, bySpell = {}, {}
	local r = record()
	local pins = r.pins
	for order, bar in ipairs(barList()) do
		for i = 1, barSize(bar[1]) do
			local slot = bar[1] + i - 1
			local s = { slot = slot, bar = bar[1], order = order, i = i, extra = bar.extra }
			local cmd = bar[2] .. i
			local keys = ME.BarKeys.Keys(cmd)
			s.key, s.cost = bestKey(keys)
			if kp and kp.after[cmd] then
				local old = s.key
				s.key, s.cost = bestKey(kp.after[cmd])
				s.newKey = s.key ~= old
			end
			local real, kind, id = ME.ActionSpellID(slot)
			s.kind = kind
			if kind == "spell" and real then
				s.id, s.name = real, ME.Spells.SpellName(real)
				-- A rank 1 Fireball this window placed is not one you keep on
				-- purpose once you play another build.
				s.spell = ME.CheapKey(real) or (r.low[slot] == real and "FireballR1") or ME.KeyForSpell(real)
				if not s.spell then s.thing, s.tag = "Other spell", signature(slot, kind, real)
				elseif s.spell == "FireballR1" and not ME.CheapKey(real) then s.lost, s.unused = true, true
				elseif not ME.Known(s.spell) then s.lost = true
				else
					-- (Each page of the main bar by itself.)
					local at = (s.extra and s.bar or 0) .. s.spell
					bySpell[at] = bySpell[at] or {}
					table.insert(bySpell[at], s)
				end
			elseif kind == "macro" and gemsOn(slot) then
				s.id, s.spell, s.name = GEMS, GEMS, ME.SpellLabel(GEMS)
			elseif kind then
				s.thing, s.tag = kind == "macro" and "Your macro" or kind == "item" and "Item" or "Not a spell", signature(slot, kind, id)
				s.name = ME.ActionName(slot)
				if kind == "macro" then
					s.id = ME.MacroSpellID(slot, id)
					s.covers = s.id and (ME.CheapKey(s.id) or ME.KeyForSpell(s.id)) or nil
					s.macro = ME.Plain((action("GetActionText", slot)))
				elseif kind == "item" then s.item = id end
			elseif ME.Bool((action("HasAction", slot))) then
				s.locked = "Not readable"
			end
			if pins[slot] then
				s.pinned = true
				s.locked = s.locked or "Pinned by you"
				if s.spell and not s.lost then s.covers = s.spell end
			end
			s.was = s.tag or s.id or false
			list[#list + 1] = s
		end
	end
	-- A low rank next to the full one is there on purpose (a rank 1
	-- Frostbolt to slow), and so is one kept in the rank check.
	local keep = ME.db.lowrank and ME.db.lowrank.keep or {}
	for _, slots in pairs(bySpell) do
		local best = ME.Spell(slots[1].spell)
		local bestRank, full = rankOf(best), false
		for _, s in ipairs(slots) do if s.id == best then full = true end end
		for _, s in ipairs(slots) do
			local rank = rankOf(s.id)
			if s.id ~= best and not s.locked and (keep[s.id] or (full and rank and bestRank and rank < bestRank)) then
				s.thing, s.tag, s.beside = "Low rank kept on purpose", "=low:" .. s.id, not keep[s.id]
			end
		end
	end
	return list
end

---------------------------------------------------------------------------
-- The plan
---------------------------------------------------------------------------
BS.MODES = {
	{ "best", "Best layout", "Main bar: what you press in fight after fight. Bar 2: your big cooldowns first, then the rest you need in a fight. The bars after that: optional spells, macros, items." },
	{ "swap", "Keep my spots", "Every button you still use stays where it is. What this build needs goes on empty buttons and on those of spells you no longer know." },
	{ "saved", "My saved bars", "The bars you had the last time you played this build, button for button, plus what it needs or you have learned since." },
}

local function savedLayout() return record().layouts[ME.spec] end
local function gemSpell(key)
	for _, g in ipairs(ME.GEMS or {}) do if g.key == key then return true end end
	return false
end

-- Always the best layout. Only coming back to a build you had set up opens
-- on the bars you had then (see CheckBuild).
function BS:DefaultMode() return "best" end

-- The first of these buttons that is not in use yet (and passes the test).
local function firstOf(list, used, test)
	for _, s in ipairs(list) do if not used[s.slot] and (not test or test(s)) then return s end end
end

-- The best layout. c: what Plan() found (see there). Never takes the last
-- button from something of yours: spells only get what your own buttons
-- leave.
local function bestLayout(c, p)
	local used, needs = c.used, c.needs
	if #needs == 0 then return end
	local room = #needs - #c.things
	local function place(e, s)
		if not s or (not e.thing and room <= 0) then return false end
		if not e.thing then room = room - 1 end
		c.put(s, e)
		return true
	end
	-- A macro of yours that casts a spell you need sits where the spell would
	-- (of two such macros the first by name, wherever they are now).
	local stands, own = {}, {}
	for _, t in ipairs(c.things) do
		local other = t.covers and stands[t.covers]
		if t.covers and not c.had[t.covers] and (not other or t.tag < other.tag) then stands[t.covers] = t end
	end
	local tiers = { {}, {}, {} }
	local inFight = {}
	for _, e in ipairs(c.fight) do
		inFight[e.key] = true
		local t = stands[e.key]
		if t then
			own[t] = true
			e = { key = e.key, label = e.label, tier = e.tier, thing = t }
		end
		-- (On a macro you pinned: nothing to place.)
		if t or c.had[e.key] or not c.covered[e.key] then table.insert(tiers[e.tier], e) end
	end

	-- 1. What you need. Every fight: the main bar. Big cooldowns: the next
	-- bar, from its first key. Then all that is left, on the keys left.
	local lane, keyed = needs[1].bar, needs[1].cost ~= nil
	local function onLane(s) return s.bar == lane and (s.cost ~= nil) == keyed end
	local function offLane(s) return s.bar ~= lane end
	local late = {}
	for _, e in ipairs(tiers[1]) do if not place(e, firstOf(needs, used, onLane)) then late[#late + 1] = e end end
	for _, e in ipairs(tiers[2]) do
		local s = firstOf(needs, used, offLane)
		if place(e, s) then p.boss = p.boss or s.bar else late[#late + 1] = e end
	end
	for _, l in ipairs({ late, tiers[3] }) do for _, e in ipairs(l) do place(e, firstOf(needs, used)) end end
	local fight = { [lane] = true } -- the bars that hold what you need
	for _, s in ipairs(needs) do if used[s.slot] then fight[s.bar] = true end end
	p.lane, p.fight = lane, fight

	-- 2. Your own buttons. One more macro, or a low rank, of a spell you need
	-- goes with it while those bars have a key left. The rest goes to the
	-- other bars, Bar 4 first. What is on a good button already stays there.
	local move = {}
	local function key(s) return fight[s.bar] and s.cost ~= nil end
	local function helps(t) return inFight[t.covers or t.spell or ""] end
	for _, t in ipairs(c.things) do
		if not own[t] and helps(t) and key(t) and not used[t.slot] then own[t] = true place(c.entry(t), t) end
	end
	for _, t in ipairs(c.things) do
		if not own[t] then
			local s = helps(t) and firstOf(needs, used, key)
			if s then place(c.entry(t), s)
			elseif not fight[t.bar] then place(c.entry(t), t)
			else move[#move + 1] = t end
		end
	end
	local spots = c.sorted(function(s) return fight[s.bar] and 2 or inFights(s.bar) and 1 or 0 end, true)
	local spare = c.sorted(function(s) return fight[s.bar] and 1 or 0 end, true)
	for _, t in ipairs(move) do
		place(c.entry(t), firstOf(spots, used, function(s) return not fight[s.bar] end) or not used[t.slot] and t or firstOf(spare, used))
	end

	-- 3. Optional spells: they keep a key they have there. New ones go on
	-- the first bar that is not for fights, and only when all those are full
	-- on what the fight bars have left, from the right.
	for _, s in ipairs(needs) do
		local e = not used[s.slot] and not fight[s.bar] and s.cost and not s.thing and not s.lost and c.info[s.spell or ""]
		if e and e.tier == 4 and not c.placed[e.key] then place(e, s) end
	end
	local at = {}
	for _, s in ipairs(needs) do if s.spell and not s.thing and not s.lost then at[s.spell] = at[s.spell] or s end end
	local rest = c.sorted(function(s) return s.cost and 0 or 1 end)
	for _, e in ipairs(c.todo) do
		if e.tier == 4 and not c.placed[e.key] and (e.kind ~= "old" or c.had[e.key]) then
			local mine = at[e.key]
			if mine and used[mine.slot] then mine = nil end
			local function there(s) return not fight[s.bar] and s.cost ~= nil end
			place(e, firstOf(rest, used, there) or mine and not fight[mine.bar] and mine
				or firstOf(rest, used, function(s) return not fight[s.bar] end) or mine or firstOf(spare, used))
		end
	end
end

-- Keep my spots, and the bars saved for this build.
local function keptLayout(c, saved, skip, slots)
	local used, placed, info = c.used, c.placed, c.info
	local needs = c.needs
	-- Bar 4 and up before Bar 3, 2 and the main bar, for optional spells.
	local rest = c.sorted(function(s) return (s.cost and 0 or 10) + (inFights(s.bar) and 4 - s.order or 0) end)
	-- An empty button for a spell the build needs, or else one that holds
	-- something it can do without: a spell it does not use, a second button.
	local function makeRoom()
		local s = firstOf(needs, used)
		if s then return s end
		for i = #needs, 1, -1 do if used[needs[i].slot].kind == "old" then return needs[i] end end
		for i = #needs, 1, -1 do
			local u = used[needs[i].slot]
			if not u.thing and placed[u.key] ~= needs[i] then return needs[i] end
		end
	end
	local again = {} -- spells whose saved button something else of yours has now
	if not saved then
		for _, t in ipairs(c.things) do c.put(t, c.entry(t)) end
		for _, s in ipairs(needs) do
			local e = s.spell and not s.thing and not s.lost and info[s.spell]
			if e and not used[s.slot] then c.put(s, e) end
		end
	else
		-- Your own buttons first: back to where they were saved, else as they
		-- are. Where two would get the same button, the one on it keeps it.
		local by, goal = {}, {}
		for _, t in ipairs(c.things) do goal[t] = t by[t.tag] = by[t.tag] or {} table.insert(by[t.tag], t) end
		for _, s in ipairs(needs) do
			local l = by[saved.slots[s.slot] or ""]
			if l and #l > 0 then
				local n = 1
				for i, t in ipairs(l) do if t == s then n = i end end
				goal[table.remove(l, n)] = s
			end
		end
		repeat
			local clash, stays = false, {}
			for t, s in pairs(goal) do if s == t then stays[t.slot] = true end end
			for t, s in pairs(goal) do if s ~= t and stays[s.slot] then goal[t] = t clash = true end end
		until not clash
		for _, t in ipairs(c.things) do c.put(goal[t], c.entry(t)) end
		-- Then button for button as it was, second buttons and empty ones
		-- included. false: it was empty. nil: it was not one to fill then (a
		-- bar that was off), so what it holds now stays.
		for _, s in ipairs(slots) do if s.locked or used[s.slot] then again[saved.slots[s.slot] or ""] = true end end
		for _, s in ipairs(needs) do
			local key = saved.slots[s.slot]
			if not used[s.slot] then
				if (key == nil or isThing(key)) and not s.lost and not s.thing then key = s.spell end
				local e = key and info[key]
				if not e and key and known(key) and not skip[key] then
					e = { key = key, label = "On your saved bars", kind = "old", tier = 4 }
					info[e.key] = e
				end
				if e then c.put(s, e) end
			end
		end
	end
	for _, e in ipairs(c.todo) do
		if not placed[e.key] and e.kind ~= "old" then
			-- Saved bars: what they did not have is only added when the build
			-- needs it, or when you have learned it since.
			local new = not saved or not e.kind or again[e.key] or (saved.known and not saved.known[e.key])
			local s = new and (not e.kind and makeRoom() or firstOf(e.tier == 4 and rest or needs, used))
			if s then
				local out = used[s.slot]
				if out and placed[out.key] == s then placed[out.key] = nil end
				c.put(s, e)
			end
		end
	end
end

-- Another page of the main bar: what you press there, on its easiest keys
-- first. Your own buttons on it stay; so does a spell this does not ask for,
-- while a button is free. slots: that page's buttons. Returns { list, placed,
-- had, covered }.
local layPage
function layPage(page, slots, used, mode, saved, skip)
	local had, covered, free, placed = {}, {}, {}, {}
	for _, s in ipairs(slots) do
		if s.covers then covered[s.covers] = true end
		if not s.locked then
			if s.thing then used[s.slot] = { key = s.tag .. "@" .. s.slot, label = s.thing, thing = s }
			else
				free[#free + 1] = s
				if s.spell and not s.lost and not skip[s.spell] then had[s.spell] = true end
			end
		end
	end
	table.sort(free, function(a, b)
		local ca, cb = a.cost or 1000 + a.i, b.cost or 1000 + b.i
		if ca == cb then return a.i < b.i end
		return ca < cb
	end)
	local list, info = pageList(page, had, skip), {}
	for _, e in ipairs(list) do info[e.key] = e end
	local function put(s, e) used[s.slot], placed[e.key] = e, placed[e.key] or s end
	local function entry(key)
		if not info[key] then
			info[key] = { key = key, label = "Was on this bar", kind = "old", tier = 4 }
			list[#list + 1] = info[key]
		end
		return info[key]
	end
	local function stay() -- what is there and still yours, where nothing else goes
		for _, s in ipairs(free) do
			if not used[s.slot] and s.spell and had[s.spell] and not s.lost and (mode == "swap" or not placed[s.spell]) then put(s, entry(s.spell)) end
		end
	end
	if saved then
		for _, s in ipairs(free) do
			local key = saved.slots[s.slot]
			if (key == nil or isThing(key)) and had[s.spell or ""] and not s.lost then key = s.spell end
			if key and not isThing(key) and known(key) and not skip[key] then put(s, entry(key)) end
		end
	elseif mode == "swap" then stay() end
	for _, e in ipairs({ unpack(list) }) do
		local new = e.kind ~= "old" and (had[e.key] or not covered[e.key])
		if saved then new = new and (not e.kind or (saved.known and not saved.known[e.key])) end
		if new and not placed[e.key] then
			local s = firstOf(free, used)
			-- Full: the place of one this page does not ask for.
			if not s and not e.kind then
				for i = #free, 1, -1 do
					local u = used[free[i].slot]
					if u and u.kind == "old" then s = free[i] placed[u.key] = nil break end
				end
			end
			if s then put(s, e) end
		end
	end
	if mode == "best" then
		stay()
		for _, s in ipairs(free) do
			local k = s.spell
			local to = k and had[k] and not placed[k] and firstOf(free, used)
			if to then put(to, entry(k)) end
		end
	end
	-- A low rank is no use without the full one beside it: when that found no
	-- room, its button is the spell's.
	local again = false
	for _, s in ipairs(slots) do
		if s.thing and s.beside and not s.locked and not placed[s.spell] and not covered[s.spell] then s.thing, s.tag, s.beside, again = nil, nil, nil, true end
	end
	if again then
		for _, s in ipairs(slots) do used[s.slot] = nil end
		return layPage(page, slots, used, mode, saved, skip)
	end
	return { list = list, placed = placed, had = had, covered = covered }
end

-- One try at it: fills used (slot -> entry) and placed (key -> slot), and
-- returns them with what they are based on. out: spells that found no room
-- for a button of their own in the try before.
local function layOut(p, all, out)
	local mode = p.mode
	local slots = {} -- (without the other pages of the main bar)
	for _, s in ipairs(all) do if not s.extra then slots[#slots + 1] = s end end
	-- had: on a button of its own now. covered: on a macro or a pinned
	-- button, so it need not be added; a button of its own stays all the same
	-- (your macro may do more, or less, than cast it).
	local had, covered, free, things = {}, {}, {}, {}
	for _, s in ipairs(slots) do
		if s.covers then covered[s.covers] = true end
		if not s.locked then
			free[#free + 1] = s
			if s.thing then things[#things + 1] = s
			elseif s.spell and not s.lost and not out[s.spell] then had[s.spell] = true end
		end
	end
	local skip = record().skip
	local pg, away = pages(), nil
	if mode == "best" then
		away = {}
		for i = 2, #pg do for _, e in ipairs(pageList(pg[i], {}, skip)) do away[e.key] = true end end
	end
	local fight, rest = wantedList(ME.spec, had, skip, away)
	local todo, info = {}, {}
	for _, l in ipairs({ fight, rest }) do
		for _, e in ipairs(l) do
			info[e.key] = e
			if had[e.key] or not covered[e.key] then todo[#todo + 1] = e end
		end
	end
	local used, placed = {}, {}      -- slot -> entry; key -> slot
	local c = { had = had, covered = covered, things = things, fight = fight, todo = todo, info = info, used = used, placed = placed }
	function c.put(s, e) used[s.slot], placed[e.key] = e, placed[e.key] or s end
	function c.entry(t) return { key = t.tag .. "@" .. t.slot, label = t.thing, thing = t } end
	-- The free buttons, lowest rank first, then bar by bar, the easiest key
	-- first. right: bars that share a rank above 0 from the last one, and
	-- from their right end.
	function c.sorted(rank, right)
		local l = {}
		for i, s in ipairs(free) do l[i] = s end
		table.sort(l, function(a, b)
			local ra, rb = rank(a), rank(b)
			if ra ~= rb then return ra < rb end
			local back = right and ra > 0
			if a.order ~= b.order then return (a.order < b.order) ~= (back or false) end
			local ca, cb = a.cost or 1000 + a.i, b.cost or 1000 + b.i
			if ca == cb then ca, cb = a.i, b.i end
			if ca == cb then return false end
			return (ca < cb) ~= (back or false)
		end)
		return l
	end
	-- For what you need: a key before none, Bars 1 to 3 before the others.
	c.needs = c.sorted(function(s) return (s.cost and 0 or 2) + (inFights(s.bar) and 0 or 1) end)
	local index = {}
	for i, s in ipairs(c.needs) do index[s.slot] = i end
	table.sort(things, function(a, b) return index[a.slot] < index[b.slot] end)
	p.boss, p.lane, p.fight = nil, nil, nil
	if mode == "best" then bestLayout(c, p) else keptLayout(c, mode == "saved" and savedLayout(), skip, slots) end
	c.own, c.pages = slots, {}
	for i = 2, #pg do
		local on = {}
		for _, s in ipairs(all) do if s.extra and s.bar == pg[i].first then on[#on + 1] = s end end
		c.pages[#c.pages + 1] = layPage(pg[i], on, used, mode, mode == "saved" and savedLayout(), skip)
	end
	return c
end

-- Full bars: when a spell found no room, the low rank you keep beside it is
-- no use alone, so that button becomes the spell's; and a macro that casts it
-- counts as the spell. True when that asks for another try.
local function another(c, slots, out)
	local found = false
	for _, t in ipairs(c.things) do
		if t.beside and not c.placed[t.spell] then
			local pinned = false
			for _, s in ipairs(slots) do if s.locked and s.spell == t.spell and s.id == ME.Spell(t.spell) then pinned = true end end
			if not pinned then t.thing, t.tag, t.beside, found = nil, nil, nil, true end
		end
	end
	if found then return true end -- (that made room)
	for _, t in ipairs(c.things) do
		if t.covers and c.info[t.covers] and c.had[t.covers] and not c.placed[t.covers] then out[t.covers], found = true, true end
	end
	return found
end

-- Two of the same (one macro on two buttons) are as good as each other: one
-- that is on a button that gets it anyway stays there.
local function settle(slots, used)
	local open, taken = {}, {}
	for _, s in ipairs(slots) do
		local e = used[s.slot]
		if e and e.thing then
			if s.thing and not s.locked and s.tag == e.thing.tag then e.thing, taken[s.slot] = s, true else open[#open + 1] = e end
		end
	end
	for _, e in ipairs(open) do
		for _, s in ipairs(slots) do
			if s.thing and not s.locked and s.tag == e.thing.tag and not taken[s.slot] then e.thing, taken[s.slot] = s, true break end
		end
	end
end

-- mode, keys -> { mode, slots, changes = { slot entries with .to (a spell),
-- .from (the button of yours that moves here) or .clear }, keys (what "Set
-- my keys" does, when it is on), added, removed, moved, missing (no room),
-- lost, needs }. Changes nothing.
function BS:Plan(mode, keys)
	mode = mode or self:DefaultMode()
	if mode == "saved" and not savedLayout() then mode = "best" end
	local kp = keys and ME.BarKeys:Plan() or nil
	local slots = self:Read(kp)
	local p = { mode = mode, spec = ME.spec, slots = slots, keys = kp, changes = {}, added = {}, removed = {}, moved = {}, missing = {}, dropped = {}, lost = {}, needs = {}, nokey = 0 }
	local out, c = {}, nil
	repeat c = layOut(p, slots, out) until not another(c, c.own, out)
	settle(c.own, c.used)
	-- From here on all pages of the main bar count together.
	local used, placed, had, covered, todo, fight = c.used, {}, {}, {}, {}, c.fight
	local listed = {}
	for _, l in ipairs({ c, unpack(c.pages) }) do
		for k, s in pairs(l.placed) do placed[k] = placed[k] or s end
		for k in pairs(l.had) do had[k] = true end
		for k in pairs(l.covered) do covered[k] = true end
		for _, e in ipairs(l.todo or l.list) do
			-- (Optional on another page: no word about it.)
			if not listed[e.key] and (l == c or not e.kind or e.kind == "old") then listed[e.key] = true todo[#todo + 1] = e end
		end
	end
	for k in pairs(c.had) do -- (left to another page)
		if not listed[k] and not placed[k] and not record().skip[k] then listed[k] = true todo[#todo + 1] = { key = k, kind = "old" } end
	end
	for k in pairs(out) do if not placed[k] then p.dropped[#p.dropped + 1] = k end end
	table.sort(p.dropped)

	for _, s in ipairs(slots) do
		if s.lost then p.lost[#p.lost + 1] = s end
		if not s.locked then
			local e = used[s.slot]
			if e and e.thing then
				s.label = e.label ~= e.thing.thing and e.label or nil
				if e.thing ~= s then
					s.from = e.thing
					p.moved[#p.moved + 1] = e.thing
					p.changes[#p.changes + 1] = s
				end
			elseif e then
				s.to, s.label = e.key, e.label
				if idOf(e.key) ~= s.was then p.changes[#p.changes + 1] = s end
				if not e.kind and not s.cost then p.nokey = p.nokey + 1 end
			elseif s.was then
				s.clear = true
				p.changes[#p.changes + 1] = s
			end
		end
	end
	local onNow = {}
	for k in pairs(had) do onNow[k] = true end
	for k in pairs(covered) do onNow[k] = true end
	for _, e in ipairs(todo) do
		if placed[e.key] then
			if not onNow[e.key] then p.added[#p.added + 1] = e.key end
		-- The one key does what this button did.
		elseif placed[GEMS] and gemSpell(e.key) then -- nothing to tell
		-- Spells you still know that lose their button (told apart from those
		-- there was never room for).
		elseif had[e.key] then p.dropped[#p.dropped + 1] = e.key
		elseif mode ~= "saved" or not e.kind then p.missing[#p.missing + 1] = e.key end
	end
	local gone = {}
	for _, s in ipairs(p.lost) do
		if not s.locked and not gone[s.spell] then
			gone[s.spell] = true
			local to = s.unused and p.dropped or p.removed
			to[#to + 1] = s.spell
		end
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
local function clearCursor() if G("ClearCursor") then pcall(ClearCursor) end end
local function pickUp(id)
	if id == GEMS then
		local i, made = ME.Gems:Make()
		return i ~= nil and pcall(G("PickupMacro"), i), made
	end
	local pickup = (C_Spell and C_Spell.PickupSpell) or G("PickupSpell")
	return pickup ~= nil and pcall(pickup, id)
end
-- Second result: the gem macro was made for it.
local function setSlot(slot, id)
	clearCursor()
	local made
	if id then
		local ok
		ok, made = pickUp(id)
		if not ok or cursorEmpty() then return false, made end
		pcall(PlaceAction, slot)
	else
		pcall(PickupAction, slot)
	end
	-- What was on the button is on the cursor now: put it away.
	clearCursor()
	ME.ForgetActionSlots(slot)
	return true, made
end

-- Buttons of yours to other places, as they are: { [from] = to }. Each one
-- is picked up and put down. What it lands on is on the cursor then: another
-- one that moves goes straight on to its own place, a spell is put away (it
-- gets its new button afterwards). Returns false when the game refuses: what
-- is in hand goes back to where the first one came from, which is empty.
local function moveAll(moves)
	local done = {}
	for from in pairs(moves) do
		if not done[from] then
			clearCursor()
			local holds, at = onSlot(from), from
			pcall(PickupAction, from)
			while moves[at] and not done[at] do
				if cursorEmpty() then return false end
				done[at] = true
				local to = moves[at]
				local lands = onSlot(to)
				local kind, id = ME.Try(GetCursorInfo)
				pcall(PlaceAction, to)
				local kind2, id2 = ME.Try(GetCursorInfo)
				if kind2 ~= nil and kind2 == kind and id2 == id and lands ~= holds then
					pcall(PlaceAction, from)
					return false
				end
				holds, at = lands, to
			end
			clearCursor()
		end
	end
	for from, to in pairs(moves) do ME.ForgetActionSlots(from) ME.ForgetActionSlots(to) end
	return true
end

local busy = false -- our own changes are not "you moved a button"

-- Keeps the bars of the build you play, once they hold all it needs.
local function snapshot(slots)
	local out, can = {}, {}
	for _, s in ipairs(slots) do
		if s.tag then out[s.slot] = s.tag
		elseif s.spell and not s.lost then out[s.slot] = s.spell
		elseif not s.kind and not s.locked then out[s.slot] = false end
	end
	for key in pairs(ME.Spells.DEFS) do if ME.Known(key) then can[key] = true end end
	if known(GEMS) then can[GEMS] = true end
	return { slots = out, known = can, at = time() }
end
function BS:SaveIfComplete()
	if busy or not ME.BARS or InCombatLockdown() or ME.spec == "NONE" or not (ME.specDetected or ME.db.specOverride ~= "AUTO") then return false end
	local r = record()
	if r.spec ~= ME.spec then return false end
	local p = self:Plan("swap")
	if #p.lost > 0 or #p.needs > 0 then return false end
	r.layouts[ME.spec] = snapshot(p.slots)
	return true
end

-- Undo is kept with the character, so a /reload does not lose it:
--   undo = { spec, at = when, layout = the saved bars before, slots = {
--     [slot] = { was = what was on it (see onSlot), now = what Apply put
--     there } }, madeGems = it made the gem macro, keys = see BarKeys:Apply }
-- Pressing Apply again within ten minutes (say a few buttons did not take)
-- keeps the oldest "was"; later it is a new one, so Undo never goes back
-- further than you would think. A button you have changed yourself since is
-- left alone.
local TOGETHER = 600
function BS:CanUndo() return record().undo ~= nil end

function BS:Undo()
	local r = record()
	local u = r.undo
	if not u then ME:Print("Bar swap: nothing to undo.") return false end
	if InCombatLockdown() then
		ME:Print("Bar swap: Undo works after the fight.")
		return false
	end
	busy = true
	local gone, kept = 0, 0
	-- As Apply left it?
	local intact, at = {}, {}
	for slot, b in pairs(u.slots) do
		intact[slot] = onSlot(slot) == b.now
		if intact[slot] and isThing(b.now) then at[b.now] = at[b.now] or {} table.insert(at[b.now], slot) end
	end
	-- Your own buttons first, from where they are now. One that cannot go
	-- home stays, and so does what would have to land on it.
	local moves = {}
	for slot, b in pairs(u.slots) do
		local l = intact[slot] and b.was ~= b.now and isThing(b.was) and at[b.was]
		if l and #l > 0 then moves[table.remove(l)] = slot end
	end
	repeat
		local again = false
		for from, to in pairs(moves) do
			if isThing(u.slots[to].now) and not moves[to] then moves[from] = nil again = true end
		end
	until not again
	local home = {}
	for _, to in pairs(moves) do home[to] = true end
	if next(moves) and not moveAll(moves) then
		busy = false
		ME:Print("Bar swap: the game would not move one of your own buttons. Press Undo again.")
		return false
	end
	for slot, b in pairs(u.slots) do
		if b.was == b.now or home[slot] then r.low[slot] = b.low
		elseif not intact[slot] or isThing(b.was) or (isThing(b.now) and not moves[slot]) then kept = kept + 1
		else
			if not setSlot(slot, b.was or nil) then
				-- A spell you no longer know cannot be put back.
				setSlot(slot, nil)
				gone = gone + 1
			end
			r.low[slot] = b.low
		end
	end
	if u.madeGems then ME.Gems:Remove() end
	local keys = u.keys and ME.BarKeys:Undo(u.keys) or 0
	busy = false
	r.layouts[u.spec] = u.layout
	r.undo = nil
	-- Once only, from the window or from /ce undo.
	if ME.lastUndo and ME.lastUndo.fn == BS.undoFn then ME.lastUndo = nil end
	if gone > 0 then ME:Print(("Bar swap: %d button%s held a spell you no longer know and stay%s empty."):format(gone, gone == 1 and "" or "s", gone == 1 and "s" or "")) end
	if kept > 0 then ME:Print(("Bar swap: %d button%s you have changed since stay%s as %s."):format(kept, kept == 1 and "" or "s", kept == 1 and "s" or "", kept == 1 and "it is" or "they are")) end
	if keys > 0 then ME:Print(("Bar swap: the keys of %d button%s you have changed since stay as they are."):format(keys, keys == 1 and "" or "s")) end
	self:Refresh()
	return true
end
function BS.undoFn() return BS:Undo() end

function BS:Apply(plan)
	if InCombatLockdown() then ME:Print("Bar swap: not in combat. Press it again after the fight.") return 0 end
	if not (G("PlaceAction") and G("PickupAction")) then ME:Print("Bar swap: this client does not let add-ons place spells.") return 0 end
	-- Worked out again now, so it never acts on bars that changed since.
	local p = self:Plan(plan and plan.mode, plan and plan.keys ~= nil)
	local kp = p.keys and p.keys.any and p.keys or nil
	if #p.changes == 0 and not kp then ME:Print("Bar swap: your bars already match.") return 0 end
	local r, spec = record(), ME.spec
	-- Another build or some time since the last Apply: that undo is over.
	local u = r.undo
	if not u or u.spec ~= spec or not u.at or time() - u.at > TOGETHER then u = { spec = spec, layout = r.layouts[spec], slots = {} } end
	u.at = time()
	busy = true
	local n, stuck, nokeys = 0, false, 0
	if kp then u.keys, nokeys = ME.BarKeys:Apply(kp, u.keys) end
	local function note(s, now)
		local old = u.slots[s.slot]
		-- Still as the last Apply left it: its "was" is the older one.
		if old and old.now == s.was then old.now = now
		else u.slots[s.slot] = { was = s.was, now = now, low = r.low[s.slot] } end
		r.low[s.slot] = s.to == "FireballR1" and now or nil
		n = n + 1
	end
	-- Your own buttons go first: a spell must not land on one of them.
	local moves = {}
	for _, s in ipairs(p.changes) do if s.from then moves[s.from.slot] = s.slot end end
	if next(moves) then stuck = not moveAll(moves) end
	for _, s in ipairs(p.changes) do
		if stuck then
			local now = onSlot(s.slot)
			if now ~= s.was then note(s, now) end
		elseif s.from then note(s, s.from.was)
		else
			local id = s.to and idOf(s.to) or nil
			local ok, made = setSlot(s.slot, id)
			if made then u.madeGems = true end
			if ok then note(s, id or false) end
		end
	end
	busy = false
	r.spec, r.undo = spec, u
	if not stuck then r.layouts[spec] = snapshot(self:Read()) end
	ME.Tools:Remember("the bar swap", BS.undoFn)
	local parts = {}
	if n > 0 then parts[1] = ("%d button%s set for %s"):format(n, n == 1 and "" or "s", self.SpecName(spec)) end
	if kp and kp.buttons > 0 then parts[#parts + 1] = ("%d button%s with a new key"):format(kp.buttons, kp.buttons == 1 and "" or "s") end
	ME:Print(("Bar swap: %s. Undo in the window, or /ce undo."):format(#parts > 0 and table.concat(parts, ", ") or "done"))
	if stuck then ME:Print("Bar swap: the game would not move one of your own buttons, so I stopped there. Press Undo, or Apply again.") end
	if nokeys > 0 then ME:Print(("Bar swap: the game refused %d key%s."):format(nokeys, nokeys == 1 and "" or "s")) end
	if stuck then self:Refresh() return n end
	-- The game may refuse a button without saying so: look again.
	ME.After(1, function()
		if InCombatLockdown() or r.undo ~= u then return end
		local bad, now = 0, {}
		for _, s in ipairs(BS:Read()) do now[s.slot] = s end
		for _, s in ipairs(p.changes) do
			local c = now[s.slot]
			if c and ((s.to and c.spell ~= s.to) or (s.from and c.was ~= s.from.was)) then
				bad = bad + 1
				-- For Undo: this is what Apply left there, not a change of yours.
				if u.slots[s.slot] then u.slots[s.slot].now = c.was end
			end
		end
		if bad > 0 then ME:Print(("Bar swap: %d button%s did not take. Press Apply again; if it stays like that, tell me what /ce bars list says."):format(bad, bad == 1 and "" or "s")) end
	end)
	self:Refresh()
	return n + (kp and kp.buttons or 0)
end

function BS.SpecName(spec)
	spec = spec or ME.spec
	if spec == "NONE" then return "no talents yet" end
	if not ME.isMage then
		for _, t in ipairs(ME.trees) do if t.key == spec then return t.name end end
	end
	return spec:sub(1, 1) .. spec:sub(2):lower()
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local win
local SIZE, GAP, LEFT, WIDTH = 32, 4, 82, 528

local function names(keys, max, label)
	local out = {}
	for i, k in ipairs(keys) do
		if i > max then out[#out + 1] = ("%d more"):format(#keys - max) break end
		out[#out + 1] = (label or ME.SpellLabel)(k)
	end
	return table.concat(out, ", ")
end
-- What a button of yours is called.
local function thingName(s)
	if s.item then return ME.SpellLabel("item:" .. s.item) end
	if type(s.macro) == "string" and s.macro:find("%S") then return s.macro end
	return s.name or s.thing or "?"
end
-- "Bar 2", "Bars 3 and 4", "the main bar and Bar 2"
local function barNames(list, start)
	local nums, main = {}, false
	for _, first in ipairs(list) do
		local n = label(first):match("%d+")
		if n then nums[#nums + 1] = n else main = true end
	end
	local out = #nums > 0 and ((#nums == 1 and "Bar " or "Bars ") .. (#nums == 1 and nums[1] or table.concat(nums, ", ", 1, #nums - 1) .. " and " .. nums[#nums])) or nil
	if main then out = (start and "Main bar" or "the main bar") .. (out and " and " .. out or "") end
	return out
end

-- The game's page with the bars you can switch on; back here once it is
-- closed. (Switching one on from an add-on can break the bars in a fight.)
local function gameOptions()
	if InCombatLockdown() then ME:Print("Bar swap: the game's options open after the fight.") return end
	local St = G("Settings")
	local id = type(St) == "table" and St.ACTION_BAR_CATEGORY_ID
	if not id or not pcall(St.OpenToCategory, id) then
		ME:Print("Bar swap: open the game's Options, Action Bars, and tick the bar there.")
		return
	end
	local mode, keys, tries = win.mode, win.keys, 0
	win:Hide()
	local function back()
		tries = tries + 1
		local panel = G("SettingsPanel")
		if type(panel) == "table" and panel.IsShown and panel:IsShown() then
			if tries < 600 then ME.After(1, back) end
		elseif not BS:IsShown() then BS:Open(mode, keys) end
	end
	ME.After(1, back)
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
		local now = s.thing and thingName(s) or s.name or (s.kind and "?") or "empty"
		if s.locked then
			GameTooltip:SetText(now, 1, 1, 1)
			GameTooltip:AddLine("Stays: " .. s.locked, 0.6, 0.6, 0.6)
		elseif s.from or (s.thing and not s.to and not s.clear) then
			-- Something of yours: here already, or on its way.
			local t = s.from or s
			GameTooltip:SetText(thingName(t), 1, 1, 1)
			GameTooltip:AddLine(t.thing .. (s.label and (": " .. s.label) or ""), 0.41, 0.8, 0.94, true)
			if s.from then
				GameTooltip:AddLine(("Moves here from %s, button %d, as it is."):format(label(t.bar), t.i), 0.85, 0.85, 0.9, true)
				GameTooltip:AddLine("Now: " .. now, 0.8, 0.8, 0.8)
			end
		else
			GameTooltip:SetText(s.to and ME.SpellLabel(s.to) or "Empty", 1, 1, 1)
			if s.label then GameTooltip:AddLine(s.label, 0.41, 0.8, 0.94, true) end
			if s.to == GEMS then for _, line in ipairs(ME.Gems:Tip()) do GameTooltip:AddLine(line, 0.85, 0.85, 0.9, true) end end
			if s.changed then GameTooltip:AddLine("Now: " .. now .. (s.unused and " (not used by this build)" or s.lost and " (you no longer know it)" or ""), 0.8, 0.8, 0.8) end
		end
		GameTooltip:AddLine((s.newKey and "New key: " or "Key: ") .. (s.key or "none"), 0.6, 0.6, 0.6)
		GameTooltip:AddLine(s.pinned and "Click to let Bar swap use this button again" or "Click to pin: this button stays as it is now", 1, 0.82, 0, true)
		if not s.locked and s.to then GameTooltip:AddLine("Right-click to leave this spell out from now on", 1, 0.82, 0, true) end
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnClick", function(self, button)
		local s = self.s
		if not s then return end
		local r = record()
		if button == "RightButton" then
			if s.locked or not s.to then return end
			r.skip[s.to] = true
		else r.pins[s.slot] = not r.pins[s.slot] or nil end
		GameTooltip:Hide()
		BS:Refresh()
	end)
	return b
end

local function build()
	win = CreateFrame("Frame", "ClassEverythingBarSwap", UIParent)
	win:SetSize(WIDTH, 300)
	win:SetPoint("CENTER", 0, 80)
	win:SetFrameStrata("DIALOG")
	win:SetClampedToScreen(true)
	win:EnableMouse(true)
	FX.Movable(win)
	if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingBarSwap") end
	local chrome = FX.Window(win, { title = "Bar swap", subtitle = true, icon = "Interface\\Icons\\INV_Misc_Book_09", header = 38, accent = { 0.41, 0.8, 0.94 } })
	win.title, win.subtitle = chrome.title, chrome.subtitle
	win.modes = {}
	local function tip(b, title, text)
		b:HookScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(title, 1, 1, 1)
			GameTooltip:AddLine(text, nil, nil, nil, true)
			GameTooltip:Show()
		end)
		b:HookScript("OnLeave", function() GameTooltip:Hide() end)
	end
	for i, m in ipairs(BS.MODES) do
		local b = FX.Button(win, m[2], 118, 22)
		b:SetPoint("TOPLEFT", 12 + (i - 1) * 124, -46)
		b:SetScript("OnClick", function() win.mode = m[1] BS:Refresh() end)
		tip(b, m[2], m[3])
		win.modes[i] = b
	end
	win.setKeys = FX.Button(win, "Set my keys", 118, 22, { accent = { 0.35, 0.95, 0.45 } })
	win.setKeys:SetPoint("TOPRIGHT", -12, -46)
	win.setKeys:SetScript("OnClick", function() win.keys = not win.keys BS:Refresh() end)
	tip(win.setKeys, "Set my keys", "Gives the bars their keys as well: the main bar's own keys (1-12) with Shift held for Bar 2, Ctrl for Bar 3 and Alt for Bar 4. Click a name on the left for another order. Nothing changes until you press Apply, and Undo gives your old keys back.")
	win.rows, win.places = {}, { unpack(ME.ActionBars) }
	for _ = 1, 3 do win.places[#win.places + 1] = { false } end
	-- (The last three: other pages of the main bar.)
	for i, bar in ipairs(win.places) do
		local row = CreateFrame("Frame", nil, win)
		row:SetSize(WIDTH - 24, SIZE)
		row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		FX.Font(row.label, 11)
		row.label:SetTextColor(unpack(FX.UI.dim))
		row.label:SetText(NAMES[bar[1]] or NAMES[1])
		row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		FX.Font(row.sub, 10)
		row.sub:SetTextColor(unpack(FX.UI.dim))
		row.sub:SetPoint("BOTTOMLEFT", 0, 2)
		if bar[1] and bar[1] ~= 1 then
			row.hold = FX.Button(row, "", 74, 16, { size = 10, accent = { 0.35, 0.95, 0.45 } })
			row.hold:SetPoint("BOTTOMLEFT", 0, 0)
			row.hold:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			row.hold:SetScript("OnClick", function(_, button)
				if button == "RightButton" then ME.BarKeys:SetMod(bar[1], nil) else ME.BarKeys:Turn(bar[1]) end
				BS:Refresh()
			end)
			tip(row.hold, "The key you hold for " .. NAMES[bar[1]], "Click for the next one: Shift, Ctrl, Alt. The bar that had it gets this one's. Right-click: leave the keys of this bar as they are.")
			row.off = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			FX.Font(row.off, 11)
			row.off:SetTextColor(unpack(FX.UI.dim))
			row.off:SetPoint("LEFT", LEFT, 0)
			row.off:SetText("This bar is off.")
			row.on = FX.Button(row, "Turn it on in the game's options", 210, 22)
			row.on:SetPoint("LEFT", LEFT + 100, 0)
			row.on:SetScript("OnClick", gameOptions)
		end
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
	win.apply = FX.Button(win, "Apply", 168, 28, { size = 13 })
	win.apply:SetPoint("BOTTOMLEFT", 12, 12)
	win.apply:SetSelected(true)
	win.apply:SetScript("OnClick", function() ME.Call("Bar swap", function() BS:Apply(win.plan) end) end)
	win.undo = FX.Button(win, "Undo", 90, 28, { size = 12 })
	win.undo:SetPoint("LEFT", win.apply, "RIGHT", 8, 0)
	win.undo:SetScript("OnClick", function()
		if BS:CanUndo() then ME.Call("Bar swap undo", BS.Undo, BS) end
	end)
	tip(win.undo, "Undo", "Buttons and keys as they were before you pressed Apply. (Pressed more than once within ten minutes, that counts as one.)")
	win.back = FX.Button(win, "Bring back", 116, 28, { size = 12 })
	win.back:SetPoint("LEFT", win.undo, "RIGHT", 8, 0)
	win.back:SetScript("OnClick", function() wipe(record().skip) BS:Refresh() end)
	win.done = FX.Button(win, "Close", 90, 28, { size = 12 })
	win.done:SetPoint("BOTTOMRIGHT", -12, 12)
	win.done:SetScript("OnClick", function() win:Hide() end)
	-- A bar switched on or off meanwhile shows up here by itself.
	local wait = 0
	win:SetScript("OnUpdate", function(_, dt)
		wait = wait + dt
		if wait < 0.5 then return end
		wait = 0
		if win.sizes ~= BS.Sizes() then BS:Refresh() end
	end)
	win:Hide()
end

-- The bars you see and how many buttons each has, as one number.
function BS.Sizes()
	local n = 0
	for _, bar in ipairs(ME.ActionBars) do n = n * 13 + barSize(bar[1]) end
	return n
end

-- "Arms 12 / Fury 5 / Protection 0"
local function pointsText()
	local out = {}
	if ME.isMage then
		local pts = ME.specPoints
		return ("Arcane %d / Fire %d / Frost %d"):format(pts.ARCANE or 0, pts.FIRE or 0, pts.FROST or 0)
	end
	for i, t in ipairs(ME.trees) do out[i] = ("%s %d"):format(t.name, t.points) end
	return #out > 0 and table.concat(out, " / ") or "No talents yet"
end

function BS:Refresh()
	if not (win and win:IsShown()) then return end
	local p = self:Plan(win.mode, win.keys)
	local kp = p.keys
	win.plan, win.mode, win.sizes = p, p.mode, BS.Sizes()
	win.title:SetText("Bar swap: " .. self.SpecName())
	win.subtitle:SetText(pointsText() .. ". A preview: nothing changes until you press Apply.")
	for i, m in ipairs(self.MODES) do
		win.modes[i]:SetSelected(m[1] == p.mode)
		win.modes[i]:SetEnabled(m[1] ~= "saved" or savedLayout() ~= nil)
	end
	win.setKeys:SetSelected(win.keys)
	local bySlot = {}
	for _, s in ipairs(p.changes) do s.changed = true end
	for _, s in ipairs(p.slots) do bySlot[s.slot] = s end
	-- Bars 2 to 4 that are off, when they are missed.
	local off = {}
	for _, first in ipairs(kp and kp.off or {}) do off[first] = true end
	if #p.missing > 0 or #p.dropped > 0 then
		for _, bar in ipairs(ME.ActionBars) do
			if (inFights(bar[1]) or bar[1] == 25) and barSize(bar[1]) == 0 then off[bar[1]] = true break end
		end
	end
	local y = -78
	-- The main bar, its other pages below it, then the other bars.
	local pg, rows = pages(), { win.rows[1] }
	win.rows[1].first, win.rows[1].page = pg[1].first, pg[1]
	for i = 1, 3 do
		local row = win.rows[#ME.ActionBars + i]
		row.first, row.page = pg[i + 1] and pg[i + 1].first or -99, pg[i + 1]
		rows[#rows + 1] = row
	end
	for i = 2, #ME.ActionBars do rows[#rows + 1] = win.rows[i] end
	for _, row in ipairs(rows) do
		local any = off[row.first] or false
		if row.off then
			row.off:SetShown(any)
			row.on:SetShown(any)
			row.hold:SetShown(kp ~= nil)
			local mod = ME.BarKeys:Mod(row.first)
			row.hold:SetText(mod and ME.BarKeys.WORDS[mod] .. " + 1-12" or "as they are")
			row.hold:SetSelected(mod ~= nil)
		end
		-- What the bar is for, in the best layout.
		local use = p.fight and (row.first == p.lane and "every fight" or row.first == p.boss and "big cooldowns" or p.fight[row.first] and "needed" or "the rest") or ""
		if row.page and row.page.short then use = row.page.short end
		if any or (kp and row.hold) then use = "" end
		row.sub:SetText(use)
		row.label:ClearAllPoints()
		if use ~= "" or (kp and row.hold) then row.label:SetPoint("TOPLEFT", 0, -2) else row.label:SetPoint("LEFT", 0, 0) end
		for c, b in ipairs(row.cells) do
			local s = bySlot[row.first + c - 1]
			b.s = s
			b:SetShown(s ~= nil)
			if s then
				any = true
				local key = s.key and ME.ShortKey(s.key) or ""
				b.keytext:SetText(#key <= 4 and key or "")
				if s.newKey then b.keytext:SetTextColor(0.4, 1, 0.5) else b.keytext:SetTextColor(1, 1, 1) end
				local tex
				local t = s.from or (s.locked or (s.thing and not s.to and not s.clear)) and s
				if t then
					tex = ME.Plain((action("GetActionTexture", t.slot))) or (type(t.id) == "number" and ME.Plain((ME.Try(C_Spell.GetSpellTexture, t.id))))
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
	local page = ME.Plain((action("GetActionBarPage")))
	if type(page) == "number" and page ~= 1 then
		lines[#lines + 1] = ("|cffff8866Your main bar shows page %d.|r This lays out page 1: click the small arrow beside that bar until it says 1."):format(page)
	end
	if p.fight then
		local needed, rest = {}, {}
		for _, bar in ipairs(barList()) do
			if not bar.extra and barSize(bar[1]) > 0 then table.insert(p.fight[bar[1]] and needed or rest, bar[1]) end
		end
		lines[#lines + 1] = ("|cff69ccf0%s:|r what you need in a fight%s."):format(barNames(needed, true) .. (pg[2] and pg[1].name and pg[1].first ~= 1 and " in " .. pg[1].name or ""), p.boss and p.boss ~= p.lane and (", big cooldowns first on " .. barNames({ p.boss })) or "")
			.. (#rest > 0 and (" |cff69ccf0%s:|r optional spells and what is not a %s spell."):format(barNames(rest, true), (ME.className or "class"):lower()) or "")
	end
	if pg[2] then
		local l = {}
		for i = 2, #pg do l[#l + 1] = pg[i].name end
		lines[#lines + 1] = ("|cff69ccf0The main bar changes with your %s:|r with %s it shows other buttons, on the same keys. %s what you press there; macros and items on %s stay where they are."):format(
			ME.BARS.change, #l == 1 and l[1] or table.concat(l, ", ", 1, #l - 1) .. " and " .. l[#l], #l == 1 and "It gets" or "Each gets", #l == 1 and "it" or "them")
	end
	if kp then
		for _, line in ipairs(ME.BarKeys:Lines(kp, function(first) return NAMES[first] end)) do lines[#lines + 1] = line end
		-- "[mod:shift]" in a macro: the bars take that key first now.
		local look, seen = {}, {}
		for _, s in ipairs(next(kp.lists) and p.slots or {}) do
			local _, _, body = ME.Try(s.macro and G("GetMacroInfo"), s.macro)
			body = ME.Plain(body)
			if type(body) == "string" and body:find("%[[^%]]*mod") and not seen[s.macro] then seen[s.macro] = true look[#look + 1] = s end
		end
		if #look > 0 then
			lines[#lines + 1] = ("|cffffd100Try %s afterwards:|r %s. %s for Shift, Ctrl or Alt, and the bars use those now."):format(
				#look == 1 and "this macro" or "these macros", names(look, 6, thingName), #look == 1 and "It checks" or "They check")
		end
	end
	if #p.removed > 0 then lines[#lines + 1] = "|cffff8866No longer known:|r " .. names(p.removed, 6) end
	if #p.added > 0 then lines[#lines + 1] = "|cff4dff66Added:|r " .. names(p.added, 6) end
	if #p.moved > 0 then lines[#lines + 1] = ("|cff69ccf0Moves, as %s:|r "):format(#p.moved == 1 and "it is" or "they are") .. names(p.moved, 6, thingName) end
	if #p.dropped > 0 then lines[#lines + 1] = "|cffffd100Loses its button:|r " .. names(p.dropped, 6) end
	if #p.missing > 0 then lines[#lines + 1] = "|cffffd100No room for:|r " .. names(p.missing, 5) .. ". Turn on another bar in the game's options." end
	if p.nokey > 0 then
		lines[#lines + 1] = ("|cffffd100%d fight spell%s on a button without a key.|r "):format(p.nokey, p.nokey == 1 and " is" or "s are")
			.. (kp and "Bind more keys for a better layout." or "Set my keys (top right) gives every button of Bars 2, 3 and 4 one.")
	end
	local todo = #p.changes + (kp and kp.buttons or 0)
	if todo == 0 and not (kp and kp.any) then lines[#lines + 1] = "|cff4dff66Your bars already match this layout.|r" end
	-- The one macro this makes is announced before Apply makes it.
	for _, s in ipairs(p.changes) do
		if s.to == GEMS then
			lines[#lines + 1] = ("|cff69ccf0Mana gems on one key:|r uses the biggest you carry in a fight, conjures the next missing one out of it (%s). Apply %s; Undo takes it back."):format(
				ME.Gems.Names(ME.Gems:List().known), ME.Gems.Find() and "places its macro, " .. ME.Gems.MACRO or "makes one macro for it, " .. ME.Gems.MACRO)
			break
		end
	end
	local out = {}
	for k in pairs(record().skip) do if known(k) then out[#out + 1] = k end end
	table.sort(out)
	if #out > 0 then lines[#lines + 1] = "|cff888888Left out by you:|r " .. names(out, 6) end
	win.back:SetShown(#out > 0)
	win.back:SetText(("Bring back (%d)"):format(#out))
	lines[#lines + 1] = "|cff888888Green: changes. Red: emptied. Click a button to pin it (faded: it stays as it is), right-click to leave its spell out.|r"
	win.info:ClearAllPoints()
	win.info:SetPoint("TOPLEFT", 12, y - 4)
	win.info:SetText(table.concat(lines, "\n"))
	win:SetHeight(-y + 4 + math.max(14, FX.TextHeight(win.info)) + 54)
	win.apply:SetText(todo > 0 and ("Apply (%d change%s)"):format(todo, todo == 1 and "" or "s") or "Apply")
	win.apply:SetEnabled((todo > 0 or (kp ~= nil and kp.any)) and not InCombatLockdown())
	win.undo:SetEnabled(self:CanUndo() and not InCombatLockdown())
end

function BS:IsShown() return win ~= nil and win:IsShown() and true or false end
-- keys: with "Set my keys" switched on.
function BS:Open(mode, keys)
	if not ME.BARS then ME:Print("Bar swap needs the part of your class: copy every folder of the download into AddOns.") return end
	if not win then build() end
	win.mode, win.keys = mode or self:DefaultMode(), keys and true or false
	win:Show()
	self:Refresh()
end
function BS:Toggle()
	if self:IsShown() then win:Hide() else self:Open() end
end

-- /ce bars list: what it reads, in chat.
function BS:List()
	if not ME.BARS then return end
	local p = self:Plan()
	ME:Print(("Bar swap: %s, layout '%s', %d buttons seen, %d change%s."):format(self.SpecName(), p.mode, #p.slots, #p.changes, #p.changes == 1 and "" or "s"))
	if #p.changes == 0 then ME:Print("  Nothing to do: your bars match.") end
	for _, s in ipairs(p.changes) do
		ME:Print(("  slot %d (%s): %s%s -> %s"):format(s.slot, s.key or "no key", s.thing and thingName(s) or s.name or "empty", s.lost and " (not known)" or "",
			s.from and ("%s (from slot %d)"):format(thingName(s.from), s.from.slot) or s.to and ME.SpellLabel(s.to) or "empty"))
	end
end

---------------------------------------------------------------------------
-- After a respec
---------------------------------------------------------------------------
-- Talent points still to spend: 0 when there are none.
function BS.PointsLeft()
	local C = G("C_ClassTalents")
	if type(C) == "table" and ME.Plain((ME.Try(C.HasUnspentTalentPoints))) == false then return 0 end
	local spent = 0
	for _, n in pairs(ME.specPoints or {}) do spent = spent + (tonumber(n) or 0) end
	return math.max(0, (tonumber((ME.Plain((ME.Try(UnitLevel, "player"))))) or 0) - 9 - spent)
end

-- Once the talents have settled: a new build opens the window (it still
-- changes nothing by itself); the first time only a line in chat.
function BS:CheckBuild()
	if not ME.BARS or ME.spec == "NONE" or not ME.specDetected then return end
	local r = record()
	local old = r.spec
	r.spec = ME.spec
	if old == nil or old == ME.spec then self:SaveIfComplete() end
	-- Back to a build you had set up: the bars you had then.
	local mode = old ~= nil and old ~= ME.spec and savedLayout() and "saved" or "best"
	local p = self:Plan(mode)
	local sig, lost = {}, 0
	for _, s in ipairs(p.lost) do
		if not s.locked and not s.unused then sig[#sig + 1] = s.slot .. s.spell lost = lost + 1 end
	end
	for _, k in ipairs(p.needs) do sig[#sig + 1] = "+" .. k end
	local text = table.concat(sig, ",")
	if old == ME.spec then
		-- Same tree, other talents: a line in chat, once per set of spells.
		if text ~= "" and text ~= r.told and db().offer then
			local parts = {}
			if #p.needs > 0 then parts[1] = ("%s %s on no button"):format(names(p.needs, 4), #p.needs == 1 and "is" or "are") end
			if lost > 0 then parts[#parts + 1] = ("%d button%s hold%s a spell you no longer know"):format(lost, lost == 1 and "" or "s", lost == 1 and "s" or "") end
			ME:Print(("Your bars: %s. /ce bars puts that right."):format(table.concat(parts, ", and ")))
		end
		r.told = text
		return
	end
	r.told = text
	if #p.changes == 0 or not db().offer then return end
	if old == nil then
		if text ~= "" then
			local parts = {}
			if #p.needs > 0 then parts[1] = ("%d spell%s missing"):format(#p.needs, #p.needs == 1 and "" or "s") end
			if lost > 0 then parts[#parts + 1] = ("%d button%s with a spell you no longer know"):format(lost, lost == 1 and "" or "s") end
			ME:Print(("Your bars are not set up for %s yet (%s). /ce bars lays them out."):format(self.SpecName(), table.concat(parts, ", ")))
		end
		return
	end
	ME:Print(("New build: %s. Bar swap shows how your bars could look; press Apply to use it."):format(self.SpecName()))
	self:Open(mode)
end

function BS:OnLogin()
	-- Each new event starts the wait again: points can be spent one by one.
	-- With points left the build is not finished; it is looked at anyway a
	-- minute after the last change (some people keep a point).
	local token, saveToken = 0, 0
	local function soon()
		token = token + 1
		local mine, since = token, GetTime()
		local function check()
			if mine ~= token then return end
			if GetTime() - since < 60 and BS.PointsLeft() > 0 then ME.After(4, check) return end
			local function go() ME.Call("Bar swap check", function() BS:CheckBuild() BS:Refresh() end) end
			if InCombatLockdown() then ME:AfterCombat(go) else go() end
		end
		ME.After(4, check)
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
	-- One change of keys sends this event for every key.
	local waiting = false
	ME:On("UPDATE_BINDINGS", function()
		if waiting or busy or not BS:IsShown() then return end
		waiting = true
		ME.After(0.1, function() waiting = false BS:Refresh() end)
	end)
	ME:On("ACTIONBAR_PAGE_CHANGED", function() BS:Refresh() end)
	ME:On("PLAYER_REGEN_DISABLED", function() BS:Refresh() end)
	ME:On("PLAYER_REGEN_ENABLED", function() BS:Refresh() end)
end
