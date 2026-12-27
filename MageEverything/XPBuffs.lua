-- MageEverything: the XP buffs you own but are not using, as icons in the
-- reminder row: the Cozy Sleeping Bag (up to 3% more XP), cooked food (5%
-- more XP from kills) and a camping tent (rested XP). Only while leveling,
-- on foot, out in the world, and only while you are earning XP, so it stays
-- quiet on herb runs and in town. IDs from the 1.60.1 client data.
local _, ME = ...
local XB = ME:NewModule("XPBuffs")

local function db() return ME.db.reminders end
local function global(name) return rawget(_G, name) end

local BAG, WELL_RESTED = 211527, 429959       -- 1% a minute inside, three at most; two hours
local BAG_STACKS, BAG_REFRESH = 3, 300        -- refreshed with time left, a minute keeps all three
-- Tents: item, the part of a level they fill rested XP up to.
local TENTS = { { 288185, 0.20 }, { 279978, 0.05 } }
local KITS = { 279974, 279961, 279981 }       -- Expert, Journeyman and Basic Campfire Kit
local AT_FIRE = { 1229739, 1289723, 1283391 } -- buffs of a campfire close by
-- XP from kills or quests in the last ten minutes: you are leveling now.
local ACTIVE = 600

-- Cooked food with the XP bonus: { item, level }, the most useful to a mage
-- first, better food before weaker.
local FOODS = {
	-- Spell damage
	{ { 13933, 45 }, { 13935, 45 }, { 6887, 35 }, { 13931, 35 }, { 21217, 30 }, { 274971, 25 }, { 21072, 10 }, { 5095, 5 } },
	-- Intellect
	{ { 250066, 45 }, { 250067, 45 }, { 250075, 45 }, { 18254, 35 }, { 250076, 35 }, { 4457, 25 }, { 12216, 25 }, { 250073, 25 }, { 12210, 15 }, { 1082, 5 }, { 2683, 5 }, { 250077, 5 }, { 263512, 5 }, { 2682, 1 }, { 5477, 1 }, { 12224, 1 }, { 250079, 1 } },
	-- Critical strike
	{ { 13928, 35 }, { 13929, 35 }, { 287974, 1 } },
	-- Stamina
	{ { 250068, 45 }, { 250081, 45 }, { 12218, 35 }, { 16766, 35 }, { 17222, 35 }, { 6038, 25 }, { 12215, 25 }, { 250078, 25 }, { 3665, 15 }, { 3666, 15 }, { 3729, 15 }, { 5527, 15 }, { 12214, 15 }, { 5479, 5 }, { 5526, 5 }, { 12213, 5 }, { 250080, 5 }, { 263509, 5 }, { 268912, 5 }, { 268913, 5 }, { 3663, 1 }, { 5472, 1 }, { 5474, 1 }, { 5525, 1 }, { 6888, 1 } },
	-- Spirit
	{ { 249876, 45 }, { 249875, 35 }, { 249874, 25 }, { 249873, 15 }, { 249872, 5 }, { 249871, 1 } },
	-- anything else
	{ { 267341, 55 }, { 8957, 45 }, { 13934, 45 }, { 20452, 45 }, { 249870, 45 }, { 250069, 45 }, { 250070, 45 }, { 250071, 45 }, { 250072, 45 }, { 12212, 35 }, { 13927, 35 }, { 13930, 35 }, { 13932, 35 }, { 18045, 35 }, { 249869, 35 }, { 250065, 35 }, { 286152, 35 }, { 3728, 25 }, { 4594, 25 }, { 8364, 25 }, { 10841, 25 }, { 13851, 25 }, { 20074, 25 }, { 249868, 25 }, { 250074, 25 }, { 274976, 25 }, { 1017, 15 }, { 2685, 15 }, { 3664, 15 }, { 3727, 15 }, { 4593, 15 }, { 5480, 15 }, { 12209, 15 }, { 249867, 15 }, { 724, 5 }, { 733, 5 }, { 2684, 5 }, { 2687, 5 }, { 3220, 5 }, { 3662, 5 }, { 3726, 5 }, { 4592, 5 }, { 5476, 5 }, { 6316, 5 }, { 249866, 5 }, { 787, 1 }, { 2680, 1 }, { 2681, 1 }, { 2888, 1 }, { 6290, 1 }, { 6890, 1 }, { 249865, 1 }, { 287973, 1 } },
}
local WELL_FED = { 1248406, 1248420, 1248421, 1248422, 1248688, 1249519, 1249520, 1249521, 1249523, 1249907, 1249926, 1249927, 1294007, 1319310 }

local function count(id)
	local C = global("C_Item")
	return C and C.GetItemCount and ME.Plain((ME.Try(C.GetItemCount, id))) or 0
end

-- Is the item ready? Seconds left when it is not.
local function cooldown(id)
	local C, D = global("C_Item"), global("C_Container")
	local f = (C and C.GetItemCooldown) or (D and D.GetItemCooldown) or global("GetItemCooldown")
	local start, dur = ME.Try(f, id)
	start, dur = tonumber(ME.Plain(start)) or 0, tonumber(ME.Plain(dur)) or 0
	if start <= 0 or dur <= 1.5 then return 0 end
	return math.max(0, start + dur - GetTime())
end

-- One of your buffs by ID: the aura, false (not there) or nil (hidden).
local function buff(id)
	local UA = global("C_UnitAuras")
	if not (UA and UA.GetPlayerAuraBySpellID) then return nil end
	local aura = ME.Try(UA.GetPlayerAuraBySpellID, id)
	if type(aura) == "table" then return aura end
	if ME.AurasHidden() then return nil end
	local C = global("C_Secrets")
	if C and C.ShouldSpellAuraBeSecret then
		local hidden = ME.Try(C.ShouldSpellAuraBeSecret, id)
		if type(hidden) ~= "nil" and ME.Plain(hidden) ~= false then return nil end
	end
	return false
end
local function anyBuff(ids)
	local unknown = false
	for _, id in ipairs(ids) do
		local a = buff(id)
		if a then return a end
		if a == nil then unknown = true end
	end
	if unknown then return nil end
	return false
end

local lastXP = -ACTIVE
local function leveling() return GetTime() - lastXP < ACTIVE end

-- nil: nothing to do. Else stacks now and seconds left.
local function bagState()
	if not db().xpBag or count(BAG) <= 0 or cooldown(BAG) > 0 then return nil end
	local a = buff(WELL_RESTED)
	if a == nil then return nil end
	if a == false then return 0, 0 end
	local stacks, ends = ME.Plain(a.applications), ME.Plain(a.expirationTime)
	if type(stacks) ~= "number" or type(ends) ~= "number" then return nil end
	local left = math.max(0, ends - GetTime())
	if stacks >= BAG_STACKS and left > BAG_REFRESH then return nil end
	return math.max(1, stacks), left
end

local function bestFood()
	local level = UnitLevel("player") or 1
	for _, list in ipairs(FOODS) do
		for _, f in ipairs(list) do
			if f[2] <= level and count(f[1]) > 0 then return f[1] end
		end
	end
end
XB.BestFood = bestFood

local function tentState()
	if not db().xpTent then return nil end
	local max = ME.Plain((UnitXPMax("player"))) or 0
	if max <= 0 then return nil end
	local rested = ME.Plain((ME.Try(global("GetXPExhaustion")))) or 0
	for _, t in ipairs(TENTS) do
		if count(t[1]) > 0 and cooldown(t[1]) <= 0 and rested < max * t[2] * 0.8 then
			-- It stands only beside a campfire: the kit first when there is none.
			if anyBuff(AT_FIRE) == false then
				for _, kit in ipairs(KITS) do
					if count(kit) > 0 and cooldown(kit) <= 0 then return t, rested / max, kit end
				end
			end
			return t, rested / max
		end
	end
end

-- Adds what is missing to the reminder row.
function XB:Reminders(list)
	local d = db()
	if not (d.xpBag or d.xpFood or d.xpTent) or not leveling() then return end
	if ME.XPBar.AtCap() or ME.Bool(IsMounted()) or ME.Bool(ME.Try(global("IsResting"))) then return end
	local dungeon = ME.InDungeon()
	if not dungeon then
		local stacks, left = bagState()
		if stacks then
			local tip
			if stacks == 0 then
				tip = { "Your Cozy Sleeping Bag is ready: 1% more XP for every minute you stay in it, up to 3%, for two hours.", "Three minutes give all of it." }
			elseif stacks < BAG_STACKS then
				tip = { ("You have %d of 3: another %d minute%s in the bag give the rest."):format(stacks, BAG_STACKS - stacks, BAG_STACKS - stacks == 1 and "" or "s") }
			else
				tip = { ("3%% more XP runs out in %d minute%s. One minute in the bag now brings back the full two hours; once it is gone it takes three."):format(
					math.max(1, math.floor(left / 60)), left < 120 and "" or "s") }
			end
			tip[#tip + 1] = "Click to unroll it, then stand on it."
			list[#list + 1] = { key = "ArcaneIntellect", label = stacks == 0 and "XP bag" or stacks < BAG_STACKS and ("XP bag %d/3"):format(stacks) or "Refresh bag", item = BAG, tip = tip }
		end
	end
	if d.xpFood and anyBuff(WELL_FED) == false then
		local food = bestFood()
		if food then
			list[#list + 1] = { key = "ConjureFood", label = "XP food", item = food,
				tip = { ("%s: well fed, and 5%% more XP from kills, for 15 minutes."):format(ME.SpellLabel("item:" .. food)), "Click and stay seated for 10 seconds." } }
		end
	end
	if not dungeon then
		local tent, rested, kit = tentState()
		if tent then
			list[#list + 1] = { key = "ArcaneIntellect", label = kit and "Campfire" or "Tent", item = kit or tent[1],
				tip = { ("Your tent fills rested XP up to %d%% of a level (you have %d%%), once an hour."):format(tent[2] * 100 + 0.5, rested * 100),
					kit and "It needs a campfire: click to build it, then click the tent." or "It needs a campfire close by. Click to build it, then sit by it for half a minute." } }
		end
	end
end

-- What it sees, for /mage diag.
function XB:Diag()
	local function say(v) return v == nil and "hidden" or v and "yes" or "no" end
	local tent = 0
	for _, t in ipairs(TENTS) do tent = tent + count(t[1]) end
	return ("sleeping bag %d (cooldown %ds, buff %s) | XP food %s (well fed %s) | tents %d (campfire buff %s) | XP lately %s"):format(
		count(BAG), cooldown(BAG), say(buff(WELL_RESTED)), tostring(bestFood() or "none"), say(anyBuff(WELL_FED)), tent, say(anyBuff(AT_FIRE)), leveling() and "yes" or "no")
end

function XB:OnLogin()
	ME:Listen("XP_FEED", function(_, kind)
		if kind ~= "kill" and kind ~= "quest" then return end
		local was = leveling()
		lastXP = GetTime()
		if not was and ME.Reminders.Queue then ME.Reminders.Queue() end
	end)
	-- Time alone changes some of it (a buff about to run out, a cooldown
	-- over): the row is refreshed when that changes what it shows.
	local last = ""
	local function check()
		if InCombatLockdown() or not db().enabled then return end
		local t, sig = {}, {}
		ME.Call("XP buffs", function() XB:Reminders(t) end)
		for i, r in ipairs(t) do sig[i] = r.label .. r.item end
		sig = table.concat(sig, ",")
		if sig ~= last then
			last = sig
			if ME.Reminders.Queue then ME.Reminders.Queue() end
		end
	end
	ME.NewTicker(10, check)
	-- An item was used: its cooldown takes the icon away at once.
	local waiting = false
	ME:On("BAG_UPDATE_COOLDOWN", function()
		if waiting then return end
		waiting = true
		ME.After(0.3, function() waiting = false check() end)
	end)
end
