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
local lastLoot = 0
local function autoLootOn()
	local get = (G("C_CVar") and C_CVar.GetCVar) or G("GetCVar")
	local on = get and ME.Try(get, "autoLootDefault") == "1"
	local toggled = G("IsModifiedClick") and ME.Bool(ME.Try(IsModifiedClick, "AUTOLOOTTOGGLE"))
	return on ~= toggled
end

local function fastLoot()
	if not db().fastLoot or not autoLootOn() then return end
	if GetTime() - lastLoot < 0.2 then return end
	lastLoot = GetTime()
	local n = G("GetNumLootItems") and GetNumLootItems() or 0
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
local function gossip()
	local d = db()
	local C_GossipInfo = G("C_GossipInfo")
	if held() or not C_GossipInfo then return end
	if d.autoTurnIn and C_GossipInfo.GetActiveQuests then
		for _, q in ipairs(ME.Try(C_GossipInfo.GetActiveQuests) or {}) do
			if q.isComplete and q.questID then pcall(C_GossipInfo.SelectActiveQuest, q.questID) return end
		end
	end
	if d.autoAccept and C_GossipInfo.GetAvailableQuests then
		for _, q in ipairs(ME.Try(C_GossipInfo.GetAvailableQuests) or {}) do
			if q.questID then pcall(C_GossipInfo.SelectAvailableQuest, q.questID) return end
		end
	end
end

-- NPCs that list their quests on the old greeting page.
local function greeting()
	local d = db()
	if held() then return end
	if d.autoTurnIn and G("GetNumActiveQuests") then
		for i = 1, GetNumActiveQuests() do
			local _, complete = GetActiveTitle(i)
			if complete then pcall(SelectActiveQuest, i) return end
		end
	end
	if d.autoAccept and G("GetNumAvailableQuests") then
		if GetNumAvailableQuests() > 0 then pcall(SelectAvailableQuest, 1) end
	end
end

local function detail()
	if db().autoAccept and not held() and G("AcceptQuest") then pcall(AcceptQuest) end
end

local function progress()
	if db().autoTurnIn and not held() and G("IsQuestCompletable") and IsQuestCompletable() then pcall(CompleteQuest) end
end

local function complete()
	if not db().autoTurnIn or held() or not G("GetNumQuestChoices") then return end
	local n = GetNumQuestChoices()
	-- With a choice to make, it is yours: the upgrade alert names the best one.
	if n <= 1 then pcall(GetQuestReward, n) end
end

function Chores:OnLogin()
	ME:On("LOOT_READY", fastLoot)
	ME:On("BAG_UPDATE_DELAYED", bagCheck)
	ME:On("GOSSIP_SHOW", gossip)
	ME:On("QUEST_GREETING", greeting)
	ME:On("QUEST_DETAIL", detail)
	ME:On("QUEST_PROGRESS", progress)
	ME:On("QUEST_COMPLETE", complete)
end
