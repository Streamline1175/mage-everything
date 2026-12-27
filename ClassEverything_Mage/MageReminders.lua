-- Class Everything, Mage: the reminders only a mage gets. Curses, Intellect,
-- armor, conjured food and water, mana gems, reagents, the mage trainer and
-- Evocation. The row itself is the core's (Reminders.lua, Rem.class).
local ME = ClassEverything
local Rem = ME.Reminders
local class = Rem.class
local Mage = ME:NewModule("MageReminders")

local function queue() if Rem.Queue then Rem.Queue() end end

local function itemCount(id)
	local n = C_Item and C_Item.GetItemCount and ME.Try(C_Item.GetItemCount, id)
	return ME.Plain(n, 0) or 0
end

-- Conjured water and food, one item per rank (Forever 1.60.1 data).
local WATER = { 5350, 2288, 2136, 3772, 8077, 8078, 8079, 231778 }
local FOOD = { 5349, 1113, 1114, 1487, 8075, 8076, 22895 }

-- Conjure Water / Food spell IDs by rank: rank n makes WATER[n] / FOOD[n].
local WATER_RANKS = { 5504, 5505, 5506, 6127, 10138, 10139, 10140 }
local FOOD_RANKS = { 587, 597, 990, 6129, 10144, 10145, 28612 }

-- Highest rank of a conjure spell the player knows (nil: unknown variant).
local function rankOf(key, ranks)
	local id = ME.Spell(key)
	if not id then return nil end
	for i, r in ipairs(ranks) do
		if r == id then return i end
	end
end

-- Conjured stock: total, how many are of the rank you make now, how many
-- are older ranks, and that rank.
local function stock(items, key, ranks)
	local rank = rankOf(key, ranks)
	local total, cur, old = 0, 0, 0
	for i, id in ipairs(items) do
		local n = itemCount(id)
		total = total + n
		if rank and i == rank then cur = cur + n elseif rank and i < rank then old = old + n end
	end
	return total, cur, old, rank
end

-- A curse on the player (auras are readable out of combat).
local function cursed()
	if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return false end
	for i = 1, 40 do
		local aura = ME.Try(C_UnitAuras.GetAuraDataByIndex, "player", i, "HARMFUL")
		if type(aura) ~= "table" then break end
		if ME.Plain(aura.dispelName) == "Curse" then return true end
	end
	return false
end

-- Someone in the group asked for water or food (or ran low on mana): carry
-- more for a while. Only raises the stock the reminder asks for.
local wantedUntil, wantedWhy = 0, nil
local WANTED_FOR = 120

local inDungeon = ME.InDungeon

-- A party member who uses mana and is low on it (out of combat only; the
-- values can be hidden, and then nobody counts as low).
local function partyLowOnMana()
	if not ME.Bool(IsInGroup and IsInGroup()) then return nil end
	for _, unit in ipairs(ME.GroupUnits()) do
		if ME.Bool(UnitExists(unit)) and not ME.Bool(UnitIsDeadOrGhost(unit)) and ME.Plain((UnitPowerType(unit))) == 0 then
			local cur, max = ME.Plain(UnitPower(unit, 0)), ME.Plain(UnitPowerMax(unit, 0))
			if type(cur) == "number" and type(max) == "number" and max > 0 and cur / max < 0.3 then
				return ME.Plain((UnitName(unit))) or "A party member"
			end
		end
	end
end

-- How much more to carry than usual, and why (nil: the normal amount).
local function groupNeed(db)
	if db.groupStock == false then return 1 end
	if inDungeon() then return 2, "You are in a dungeon: the reminder asks for twice the usual." end
	if GetTime() < wantedUntil and wantedWhy then return 2, wantedWhy end
	local name = partyLowOnMana()
	if name then return 2, name .. " is low on mana and may ask for water." end
	return 1
end

-- Conjure reminder for water or food: low stock, or stock of an old rank.
local function conjureReminder(list, db, key, items, ranks, label, noun, low, why)
	if not ME.Known(key) then return end
	local total, cur, old, rank = stock(items, key, ranks)
	if total < low then
		local tip = { ("You carry %d %s. This shows when you have fewer than %d."):format(total, noun, low) }
		if why then tip[#tip + 1] = why end
		tip[#tip + 1] = "Click to conjure."
		list[#list + 1] = { key = key, label = total > 0 and ("%s (%d)"):format(label, total) or label, tip = tip }
	elseif db.oldRank ~= false and rank and old > 0 and cur < low then
		list[#list + 1] = { key = key, label = "New " .. noun, tip = {
			("Your %s is from an older rank. %s (Rank %d) makes better %s: conjure fresh, the old ones can go."):format(
				noun, ME.SpellLabel(key), rank, noun),
			"Click to conjure." } }
	end
end

-- An enemy you are about to fight: a living hostile target.
local function aboutToFight()
	return ME.Bool(UnitExists("target")) and ME.Bool(UnitCanAttack("player", "target"))
		and not ME.Bool(UnitIsDead("target"))
end

-- Tooltip of the trainer reminder, built when it is pointed at.
local function trainerTip()
	local missing = ME.Training:Missing()
	local tip = { "Available at the mage trainer:" }
	for i = 1, math.min(#missing, 12) do
		tip[#tip + 1] = (missing[i].isNew and "|cff55ff55New:|r " or "") .. ME.Training:Describe(missing[i])
	end
	if #missing > 12 then tip[#tip + 1] = ("...and %d more"):format(#missing - 12) end
	-- Spells from books are not counted: the trainer cannot clear them.
	for _, b in ipairs(ME.Training.Books and ME.Training:Books() or {}) do
		tip[#tip + 1] = "|cff888888Not at the trainer:|r " .. ME.Training:DescribeBook(b)
	end
	-- What it costs, from What's Training? when installed.
	local wt = ME.Providers and ME.Providers:Training()
	if wt then
		local gold = GetMoney() or 0
		if wt.nowCost > 0 then
			tip[#tip + 1] = ("Cost now: %s (you have %s)%s"):format(ME.Value.Money(wt.nowCost), ME.Value.Money(gold),
				gold < wt.nowCost and "  |cffff6655short|r" or "")
		end
		if #wt.next > 0 then
			tip[#tip + 1] = ("Next level: %d more, %s"):format(#wt.next, ME.Value.Money(wt.nextCost))
		end
	end
	return tip
end
Rem.TrainerTip = trainerTip

class.samples = { { "ArcaneIntellect", "Intellect" }, { "IceArmor", "Armor" }, { "ConjureWater", "Water" },
	{ "ConjureManaRuby", "Mana gem" }, { "ConjureFood", "Eat" }, { "Polymorph", "Trainer (3)", "Interface\\Icons\\INV_Misc_Book_09" } }

function class.first(list, db, lap, t0)
	if db.curse and ME.Known("RemoveCurse") and cursed() then
		list[#list + 1] = { key = "RemoveCurse", label = "Curse", unit = "player" }
	end
	if db.intellect and ME.HasBuff("ArcaneIntellect") == false and ME.HasBuff("ArcaneBrilliance") == false then
		local key = ME.FirstKnown("ArcaneIntellect")
		if key then list[#list + 1] = { key = key, label = "Intellect", unit = "player" } end
	end
	if db.armor and ME.HasBuff("IceArmor") == false and ME.HasBuff("FrostArmor") == false
		and ME.HasBuff("MageArmor") == false then
		local key = ME.FirstKnown("IceArmor", "FrostArmor", "MageArmor")
		if key then list[#list + 1] = { key = key, label = "Armor" } end
	end

	t0 = lap("reminders: buffs", t0)
	-- Party members without Intellect or with a curse.
	if ME.Group then ME.Group:Reminders(list) end
	t0 = lap("reminders: group", t0)

	local gemsMissing = 0
	if db.conjure then
		-- Low stock, not only none: more in a dungeon or when the group needs it.
		local more, why = groupNeed(db)
		conjureReminder(list, db, "ConjureWater", WATER, WATER_RANKS, "Water", "water",
			(tonumber(db.waterLow) or 10) * more, why)
		conjureReminder(list, db, "ConjureFood", FOOD, FOOD_RANKS, "Food", "food",
			(tonumber(db.foodLow) or 10) * more, why)
	end
	t0 = lap("reminders: conjure", t0)
	if db.gem then
		if db.gemAll ~= false then
			-- One of each gem can be carried: remind for every known one missing.
			local missing = ME.Gems:List().missing
			for _, g in ipairs(missing) do
				list[#list + 1] = { key = g.key, label = #missing == 1 and "Mana gem" or g.name,
					tip = { ("You have no Mana %s. You can carry one of each gem you know."):format(g.name),
						("It gives %d-%d mana in a fight and costs %d to conjure: do it before you drink."):format(g.least, g.most, g.cost),
						"Click to conjure." } }
			end
			gemsMissing = #missing
		else
			local l = ME.Gems:List()
			if l.known[1] and #l.carried == 0 then list[#list + 1] = { key = l.known[1].key, label = "Mana gem" } end
		end
	end
	t0 = lap("reminders: gems", t0)
	return gemsMissing > 0 and "Conjure your missing mana gems first: this drink pays for them." or nil, t0
end

function class.second(list, db, lap, t0)
	-- Enemy counting (for AoE suggestions) relies on enemy nameplates.
	if db.nameplates and ME.EnemyNameplatesOff() then
		list[#list + 1] = { key = "ArcaneExplosion", label = "Nameplates", info = true,
			tip = { "Enemy nameplates are turned off.", "The addon counts enemies by their nameplates, so AoE suggestions "
				.. "will not appear. Turn them on in the game's Nameplates options (default key: V)." } }
	end

	-- Reagents for spells you know that have run out.
	if ME.db.reagents.warn and ME.Reagents then
		local low = ME.Reagents:Low()
		if #low > 0 then
			local tip = { "Out of reagents:" }
			for _, item in ipairs(low) do
				tip[#tip + 1] = ("%s: %d  |cff888888(%s)|r"):format(item.name, item.have, item.reagent.use)
			end
			tip[#tip + 1] = "Sold by reagent vendors."
			list[#list + 1] = { key = "SlowFall", label = "Reagents", info = true,
				icon = "Interface\\Icons\\INV_Misc_Rune_06", tip = tip }
		end
	end

	t0 = lap("reminders: wand, plates, reagents", t0)
	if db.trainer and ME.Training then
		local missing = ME.Training:Missing()
		if #missing > 0 then
			-- The tooltip (with What's Training?'s costs, which take it a
			-- while to work out) is only built when you point at the button.
			list[#list + 1] = { key = "Polymorph", label = ("Trainer (%d)"):format(#missing), info = true,
				icon = "Interface\\Icons\\INV_Misc_Book_09", tipFn = trainerTip }
		end
	end
	t0 = lap("reminders: trainer", t0)
	return t0
end

function class.last(list, db, mounted)
	-- Evocation instead of drinking: ready, low on mana, nothing to fight.
	-- (Reminders are only built out of combat; checked again to be sure.)
	if db.evocate ~= false and not mounted and ME.Known("Evocation") and not InCombatLockdown()
		and not ME.Bool(UnitAffectingCombat("player")) and not aboutToFight() and ME.Ready("Evocation") then
		local low = ME.ManaBelow(db.drinkAt)
		local tip = { "Evocation is ready: channel it instead of drinking.", "It saves your water and is back before you run low again.",
			"Click to cast." }
		if low == true then
			list[#list + 1] = { key = "Evocation", label = "Evocate", tip = tip }
		elseif low == nil then
			list[#list + 1] = { key = "Evocation", label = "Evocate", need = "mana", tip = tip }
		end
	end
end

function class.ready() return ME.Known("Evocation") and ME.Ready("Evocation") and 1 or 0 end

function Mage:OnLogin()
	-- A party member asking for water or food raises the stock asked for.
	local function onChat(text, sender, _, _, _, _, _, _, _, _, _, guid)
		local db = ME.db.reminders
		if not (db.enabled and db.conjure and db.groupStock ~= false and ME.Group and ME.Group.Request) then return end
		local what = ME.Group.Request(text)
		if what ~= "water" and what ~= "food" then return end
		if ME.FromMe(sender, guid) then return end
		local who = ME.Plain(sender) or "Someone"
		who = who:match("^[^-]+") or who
		wantedUntil, wantedWhy = GetTime() + WANTED_FOR, ("%s asked for %s."):format(who, what)
		queue()
	end
	for _, e in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_WHISPER" }) do
		ME:On(e, onChat)
	end

	-- Entering a dungeon short of water or food: one line in chat.
	local promptedFor
	local function dungeonPrompt()
		local db = ME.db.reminders
		if not inDungeon() then promptedFor = nil return end
		if not (db.enabled and db.conjure and db.groupStock ~= false) or InCombatLockdown() then return end
		local name = ME.Plain((GetInstanceInfo())) or "the dungeon"
		if promptedFor == name then return end
		promptedFor = name
		local short = {}
		if ME.Known("ConjureWater") then
			local n, want = stock(WATER, "ConjureWater", WATER_RANKS), (tonumber(db.waterLow) or 10) * 2
			if n < want then short[#short + 1] = ("%d water"):format(n) end
		end
		if ME.Known("ConjureFood") then
			local n, want = stock(FOOD, "ConjureFood", FOOD_RANKS), (tonumber(db.foodLow) or 10) * 2
			if n < want then short[#short + 1] = ("%d food"):format(n) end
		end
		if #short > 0 then
			ME:Print(("You enter %s with only %s: conjure some more before the first pull, the group will ask too."):format(
				name, table.concat(short, " and ")))
		end
	end
	local function soon() ME.After(2, function() ME.Call("dungeonPrompt", dungeonPrompt) end) end
	ME:On("PLAYER_ENTERING_WORLD", soon)
	ME:On("ZONE_CHANGED_NEW_AREA", soon)
end
