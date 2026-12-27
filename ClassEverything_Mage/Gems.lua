-- ClassEverything: mana gems.
--
-- A mage can carry one of each: Agate (conjured from level 28), Jade (38),
-- Citrine (48) and Ruby (58). They share one 2-minute cooldown, and share it
-- with Healthstones too, so a long fight uses them one after the other, the
-- biggest first. Conjuring one costs a third more mana than it gives back:
-- do it before you drink, and do not spend them on ordinary enemies.
--
-- One key for all of them: when you press Apply in Bar swap, it makes one
-- macro of its own, "ME Gems". In a fight it uses the biggest gem you carry,
-- out of a fight it conjures the next one you are missing. This file keeps
-- that macro right as you use gems and learn new ones: only that macro, only
-- out of combat, and no longer once you have changed it yourself.
-- /ce gems says what you carry. The gems themselves: ME.GEMS (Spells.lua).
local ME = ClassEverything
local Gems = ME:NewModule("Gems")

local function G(name) return rawget(_G, name) end

local NAME = "ME Gems"
local QUESTION_MARK = 134400 -- lets #showtooltip choose the icon
local SHARED, MINE = 120, 30 -- macros of the account, then of the character
Gems.MACRO = NAME

---------------------------------------------------------------------------
-- What you have
---------------------------------------------------------------------------
local function count(id)
	return ME.Plain(ME.Try(C_Item and C_Item.GetItemCount, id), 0) or 0
end
Gems.Count = count

-- known: the gems you can conjure. carried, missing: of those. later: the
-- ones a higher level brings. All biggest first.
function Gems:List()
	local l = { known = {}, carried = {}, missing = {}, later = {} }
	for _, g in ipairs(ME.GEMS) do
		if ME.Known(g.key) then
			l.known[#l.known + 1] = g
			local to = count(g.item) > 0 and l.carried or l.missing
			to[#to + 1] = g
		else l.later[#l.later + 1] = g end
	end
	return l
end

-- The shared cooldown: start and length, or nil when gems are ready.
function Gems:Cooldown()
	for _, g in ipairs(ME.GEMS) do
		local start, dur = ME.Try(C_Item and C_Item.GetItemCooldown, g.item)
		start, dur = ME.Plain(start), ME.Plain(dur)
		if type(start) == "number" and type(dur) == "number" and dur > 1.6 and start + dur > GetTime() then return start, dur end
	end
end

-- "Citrine, Jade and Agate"
function Gems.Names(list)
	local n = {}
	for i, g in ipairs(list) do n[i] = g.name end
	if #n < 2 then return n[1] or "none" end
	return table.concat(n, ", ", 1, #n - 1) .. " and " .. n[#n]
end

---------------------------------------------------------------------------
-- The macro
---------------------------------------------------------------------------
local function record() return ME.BarSwap.Record() end
local function tidy(s) return (tostring(s or ""):gsub("\r", ""):gsub("%s+$", "")) end

-- Where it is and what it says (nil: there is none).
local function find()
	local shared, mine = ME.Try(G("GetNumMacros"))
	shared, mine = tonumber(ME.Plain(shared)) or 0, tonumber(ME.Plain(mine)) or 0
	for _, r in ipairs({ { SHARED + 1, SHARED + mine }, { 1, shared } }) do
		for i = r[1], r[2] do
			local name, _, body = ME.Try(G("GetMacroInfo"), i)
			if ME.Plain(name) == NAME then return i, tidy(ME.Plain(body)) end
		end
	end
end
Gems.Find = find

-- What it should say now. Gems you do not carry are listed as well (using
-- one does nothing), so a gem that turns up late still works.
function Gems.Body()
	local l = Gems:List()
	if #l.known == 0 then return nil end
	local miss = l.missing[1]
	local lines = { miss and "#showtooltip" or "#showtooltip item:" .. l.known[1].item }
	if miss then lines[2] = "/cast [nocombat]" .. ME.SpellLabel(miss.key) end
	for _, g in ipairs(l.known) do lines[#lines + 1] = "/use [combat]item:" .. g.item end
	return table.concat(lines, "\n")
end

-- Can the one key be had: a gem to conjure, a client that lets add-ons make
-- macros, and the macro there already or room for one.
function Gems:Usable()
	if not (G("CreateMacro") and G("EditMacro") and G("PickupMacro") and G("GetMacroInfo") and G("GetNumMacros")) then return false end
	local any = false
	for _, g in ipairs(ME.GEMS) do any = any or ME.Known(g.key) end
	if not any then return false end
	if find() then return true end
	local shared, mine = ME.Try(G("GetNumMacros"))
	return (tonumber(ME.Plain(mine)) or 0) < MINE or (tonumber(ME.Plain(shared)) or 0) < SHARED
end

-- Is it still what we wrote? One without a note of ours (the add-on's data
-- was reset) counts as ours when it reads like it.
local function ours(body)
	local wrote = record().gemMacro
	if wrote then return body == wrote end
	return body:find("/use [combat]item:", 1, true) ~= nil
end

-- Writes what it should say, if that has changed. Returns true when it is
-- right afterwards.
function Gems:Sync()
	if InCombatLockdown() then return false end
	local i, body = find()
	if not i or not ours(body) then return false end
	local want = Gems.Body()
	if not want then return false end
	if body ~= tidy(want) then
		-- Not under an open macro window: it shows the text as it was.
		local f = G("MacroFrame")
		if type(f) == "table" and f.IsShown and f:IsShown() then return false end
		-- (Only the text: a name or an icon you gave it stays.)
		if not pcall(G("EditMacro"), i, nil, nil, want) then return false end
		-- As the game keeps it, so that a later look tells your changes.
		local _
		_, body = find()
	end
	record().gemMacro = body
	return true
end

-- The macro's place, making it when it is not there. Second result: made now.
function Gems:Make()
	if InCombatLockdown() then return nil end
	if find() then
		self:Sync()
		return (find()), false
	end
	local want = self:Usable() and Gems.Body()
	if not want then return nil end
	local _, mine = ME.Try(G("GetNumMacros"))
	if not pcall(G("CreateMacro"), NAME, QUESTION_MARK, want, (tonumber(ME.Plain(mine)) or 0) < MINE) then return nil end
	local i, body = find()
	if i then record().gemMacro = body end
	return i, i ~= nil
end

-- For Bar swap's Undo: takes it away again, unless you have changed it or
-- keep it on a button.
function Gems:Remove()
	if InCombatLockdown() then return false end
	local i, body = find()
	if not i or not ours(body) or not G("DeleteMacro") then return false end
	for slot = 1, 180 do if Gems.OnSlot(slot) then return false end end
	record().gemMacro = nil
	return (pcall(G("DeleteMacro"), i))
end

-- Is this action slot the macro? The game names a macro by the spell or item
-- it shows, so the text under the button is what tells it apart.
function Gems.OnSlot(slot)
	local kind, id = ME.Try(G("GetActionInfo"), slot)
	if ME.Plain(kind) ~= "macro" then return false end
	local C = G("C_ActionBar")
	local text = ME.Plain((ME.Try(type(C) == "table" and C.GetActionText or G("GetActionText"), slot)))
	if type(text) == "string" and text ~= "" then return text == NAME end
	id = ME.Plain(id)
	return type(id) == "number" and id <= SHARED + MINE and ME.Plain((ME.Try(G("GetMacroInfo"), id))) == NAME
end

---------------------------------------------------------------------------
-- In words
---------------------------------------------------------------------------
-- What the one key does, for Bar swap's tooltip.
function Gems:Tip()
	local l = self:List()
	local t = { "In a fight: uses the biggest gem you carry. They share a 2-minute cooldown, so press it again two minutes later for the next one.",
		"Out of a fight: conjures the next gem you are missing." }
	for _, g in ipairs(l.known) do t[#t + 1] = ("Mana %s: %d-%d mana, %d to conjure"):format(g.name, g.least, g.most, g.cost) end
	local nextUp = l.later[#l.later]
	if nextUp then t[#t + 1] = ("Mana %s joins it by itself once you learn it (level %d)."):format(nextUp.name, nextUp.level) end
	return t
end

-- /ce gems
function Gems:Print()
	local l = self:List()
	if #l.known == 0 then
		ME:Print(("Mana gems: none yet. Conjure Mana Agate is taught at level %d."):format(ME.GEMS[#ME.GEMS].level))
		return
	end
	local total = 0
	ME:Print("Mana gems, biggest first (one of each can be carried):")
	for _, g in ipairs(l.known) do
		local have = count(g.item) > 0
		if have then total = total + (g.least + g.most) / 2 end
		ME:Print(("  Mana %s: %d-%d mana, %s"):format(g.name, g.least, g.most, have and "|cff55ff55in your bags|r" or ("|cffff8866missing|r (costs %d to conjure)"):format(g.cost)))
	end
	for i = #l.later, 1, -1 do ME:Print(("  Mana %s: from level %d, at the mage trainer"):format(l.later[i].name, l.later[i].level)) end
	local start, dur = self:Cooldown()
	ME:Print(("  About %d mana in your bags. %s"):format(total, start and ("The next one is ready in %d s."):format(math.ceil(start + dur - GetTime())) or "Ready to use."))
	local i, body = find()
	if not i then ME:Print("  One key for all of them: /ce bars, then Apply.")
	elseif not ours(body) then ME:Print("  You have changed the macro '" .. NAME .. "', so it is left as it is. Delete it and press Apply in /ce bars for a fresh one.") end
end

---------------------------------------------------------------------------
-- Keeping up
---------------------------------------------------------------------------
function Gems:OnLogin()
	local queued = false
	local function soon()
		if queued then return end
		queued = true
		ME.After(0.2, function()
			queued = false
			ME.Call("mana gem macro", Gems.Sync, Gems)
		end)
	end
	-- The macro names gems by number: the game must have heard of them.
	for _, g in ipairs(ME.GEMS) do ME.Try(C_Item and C_Item.RequestLoadItemDataByID, g.item) end
	ME.After(3, soon)
	ME:Listen("SPELLS_UPDATED", soon)
	ME:On("PLAYER_REGEN_ENABLED", soon)
	local last
	ME:On("BAG_UPDATE_DELAYED", function()
		local sig = ""
		for _, g in ipairs(ME.GEMS) do sig = sig .. (count(g.item) > 0 and "1" or "0") end
		if sig ~= last then last = sig soon() end
	end)
end
