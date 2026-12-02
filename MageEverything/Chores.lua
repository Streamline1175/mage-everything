-- MageEverything: small time-savers.
--   * Faster auto-loot: takes everything the moment the loot window opens.
--   * Bag space warning when you are nearly full.
--   * Optional (off by default): accept quests and hand them in
--     automatically. Hold Shift while talking to an NPC to skip it. A quest
--     with several rewards to choose from is never completed for you; the
--     best upgrade is pointed out instead.
local _, ME = ...
local Chores = ME:NewModule("Chores")

local function db() return ME.db.chores end
local function G(name) return rawget(_G, name) end
local function held() return G("IsShiftKeyDown") and IsShiftKeyDown() end

---------------------------------------------------------------------------
-- Faster auto-loot
---------------------------------------------------------------------------
-- Auto loot is on when the game setting says so, flipped while the Auto
-- Loot key is held. With that key set to "None" the game reports it as held
-- all the time, so it only counts when a real key is bound.
local function autoLootOn()
	local get = (G("C_CVar") and C_CVar.GetCVar) or G("GetCVar")
	local on = get and ME.Try(get, "autoLootDefault") == "1"
	local bound = G("GetModifiedClick") and ME.Try(GetModifiedClick, "AUTOLOOTTOGGLE")
	local held_ = bound and bound ~= "NONE" and G("IsModifiedClick") and ME.Bool(ME.Try(IsModifiedClick, "AUTOLOOTTOGGLE"))
	return (on and true or false) ~= (held_ and true or false)
end
Chores.AutoLootOn = autoLootOn

-- Once per loot window. With full bags every slot fails and the game opens
-- the same window again; trying again each time would loop, so the window
-- is only retried after it has closed (or after 10 seconds).
local lootedAt
local function fastLoot()
	if not db().fastLoot or not autoLootOn() or ME.Providers:Yield("fastLoot") then return end
	if lootedAt and GetTime() - lootedAt < 10 then return end
	local n = G("GetNumLootItems") and GetNumLootItems() or 0
	if n == 0 then return end -- not filled in yet: the next loot event does it
	lootedAt = GetTime()
	for i = n, 1, -1 do pcall(LootSlot, i) end
end

---------------------------------------------------------------------------
-- Bag space
---------------------------------------------------------------------------
local warned = false
function Chores.FreeSlots()
	local C_Container = G("C_Container")
	if not (C_Container and C_Container.GetContainerNumFreeSlots) then return nil end
	local free = 0
	for bag = 0, 4 do
		local n, family = C_Container.GetContainerNumFreeSlots(bag)
		-- Special bags (herb, soul...) only take their own items.
		if n and (family == nil or family == 0) then free = free + n end
	end
	return free
end

local function bagCheck()
	local d = db()
	if not d.bagWarn then return end
	local free = Chores.FreeSlots()
	if not free then return end
	if free <= (d.bagWarnAt or 2) then
		if not warned then
			warned = true
			ME.Alerts:Show("bags", "Interface\\Icons\\INV_Misc_Bag_08", free == 0 and "BAGS FULL" or "BAGS NEARLY FULL",
				("%d free slot%s"):format(free, free == 1 and "" or "s"), 1, 0.6, 0.2, (G("SOUNDKIT") or {}).IG_BACKPACK_CLOSE or 863)
		end
	else
		warned = false
	end
end

---------------------------------------------------------------------------
-- Quests
---------------------------------------------------------------------------
-- Repeatable and daily quests, grey quests and a quest handed in a moment
-- ago are left alone (handing in a repeatable one over and over, or picking
-- up every grey quest, is never what you want).
local recent = {} -- quest title or ID -> when it was handed in automatically

local function repeatable(id)
	local Q = G("C_QuestLog")
	return id and Q and Q.IsRepeatableQuest and ME.Bool(ME.Try(Q.IsRepeatableQuest, id)) or false
end

local function justDone(key)
	return key and recent[key] and GetTime() - recent[key] < 60 or false
end

local function grey(level, trivial)
	if trivial then return true end
	if not level or level <= 0 then return false end
	local diff = G("GetQuestGreenRange") and ME.Try(GetQuestGreenRange) or 8
	return (UnitLevel("player") or 1) - level > (diff or 8)
end

local function gossip()
	local d = db()
	local C_GossipInfo = G("C_GossipInfo")
	if held() or not C_GossipInfo then return end
	local quests = not ME.Providers:Yield("autoQuest")
	if quests and d.autoTurnIn and C_GossipInfo.GetActiveQuests then
		for _, q in ipairs(ME.Try(C_GossipInfo.GetActiveQuests) or {}) do
			if q.isComplete and q.questID and not q.repeatable and (q.frequency or 0) == 0 and not repeatable(q.questID)
				and not justDone(q.questID) then
				pcall(C_GossipInfo.SelectActiveQuest, q.questID)
				return
			end
		end
	end
	if quests and d.autoAccept and C_GossipInfo.GetAvailableQuests then
		for _, q in ipairs(ME.Try(C_GossipInfo.GetAvailableQuests) or {}) do
			if q.questID and not q.repeatable and (q.frequency or 0) == 0 and not grey(q.questLevel, q.isTrivial) then
				pcall(C_GossipInfo.SelectAvailableQuest, q.questID)
				return
			end
		end
	end
	if Chores.Service then Chores.Service() end
end

-- NPCs that list their quests on the old greeting page.
local function greeting()
	local d = db()
	if held() or ME.Providers:Yield("autoQuest") then return end
	if d.autoTurnIn and G("GetNumActiveQuests") then
		for i = 1, GetNumActiveQuests() or 0 do
			local title, complete = GetActiveTitle(i)
			local id = G("GetActiveQuestID") and ME.Try(GetActiveQuestID, i)
			if complete and not repeatable(id) and not justDone(id or title) then pcall(SelectActiveQuest, i) return end
		end
	end
	if d.autoAccept and G("GetNumAvailableQuests") then
		for i = 1, GetNumAvailableQuests() or 0 do
			local trivial, frequency, rep, _, id
			if G("GetAvailableQuestInfo") then trivial, frequency, rep, _, id = GetAvailableQuestInfo(i) end
			local level = G("GetAvailableLevel") and ME.Try(GetAvailableLevel, i)
			if not rep and (frequency or 0) == 0 and not repeatable(id) and not grey(level, trivial) then
				pcall(SelectAvailableQuest, i)
				return
			end
		end
	end
end

local function detail()
	if not db().autoAccept or held() or not G("AcceptQuest") or ME.Providers:Yield("autoQuest") then return end
	local id = G("GetQuestID") and ME.Try(GetQuestID)
	if repeatable(id) then return end
	pcall(AcceptQuest)
end

local function progress()
	if db().autoTurnIn and not held() and not ME.Providers:Yield("autoQuest") and G("IsQuestCompletable") and IsQuestCompletable() then pcall(CompleteQuest) end
end

-- Reward choices in the quest log for a quest (known since you accepted it).
local function logChoices(id)
	if not (id and id > 0 and G("GetNumQuestLogChoices")) then return 0 end
	local ok, n = pcall(GetNumQuestLogChoices, id, true)
	return ok and tonumber(n) or 0
end

-- The reward page can show before its choices are filled in, so the count
-- is read twice, a moment apart, and checked against the quest log; any
-- doubt and the quest is left for you. A choice of rewards is always yours.
local function complete()
	if not db().autoTurnIn or held() or ME.Providers:Yield("autoQuest") or not G("GetNumQuestChoices") or not G("GetQuestReward") then return end
	local id = G("GetQuestID") and ME.Try(GetQuestID) or 0
	local title = G("GetTitleText") and ME.Try(GetTitleText)
	local first = GetNumQuestChoices() or 0
	if first > 1 or logChoices(id) > 1 then return end
	C_Timer.After(0.3, function()
		if held() then return end
		local qf = G("QuestFrame")
		if type(qf) == "table" and qf.IsShown and not qf:IsShown() then return end
		if (G("GetQuestID") and ME.Try(GetQuestID) or 0) ~= id then return end
		local now = GetNumQuestChoices() or 0
		if now ~= first or now > 1 or logChoices(id) > 1 then return end
		recent[id ~= 0 and id or title or "?"] = GetTime()
		pcall(GetQuestReward, now)
	end)
end

function Chores:OnLogin()
	ME:On("LOOT_READY", fastLoot)
	ME:On("LOOT_OPENED", fastLoot)
	ME:On("LOOT_CLOSED", function() lootedAt = nil end)
	ME:On("BAG_UPDATE_DELAYED", bagCheck)
	ME:On("GOSSIP_SHOW", gossip)
	ME:On("QUEST_GREETING", greeting)
	ME:On("QUEST_DETAIL", detail)
	ME:On("QUEST_PROGRESS", progress)
	ME:On("QUEST_COMPLETE", complete)
end
