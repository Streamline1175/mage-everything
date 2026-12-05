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
-- up every grey quest, is never what you want). Grey quests (or ones
-- further below you than your own limit) are never accepted for you,
-- but you can still click them and accept them yourself.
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
	level = ME.Plain(level)
	if type(level) ~= "number" or level <= 0 then return false end
	local me = ME.Plain(UnitLevel("player")) or 1
	-- Your own limit: this many levels below you or more (0 = grey only).
	local gap = db().questLowGap or 0
	if gap > 0 and me - level >= gap then return true end
	local diff = G("GetQuestGreenRange") and ME.Plain(ME.Try(GetQuestGreenRange)) or 8
	return me - level > (diff or 8)
end

-- What the quest list said about each quest (level, grey), so the quest
-- page that opens next knows too. Keyed by quest ID and by title.
local listed = {}
local function remember(id, title, level, trivial)
	local e = { level = ME.Plain(level), trivial = ME.Bool(trivial) or false, at = GetTime(), title = type(title) == "string" and not ME.issecret(title) and title or nil }
	if id then listed[id] = e end
	if type(title) == "string" then listed[title] = e end
end

-- Quests just opened automatically: not opened again within 15 seconds
-- (a full quest log would otherwise loop on the same quest).
local opened = {}
local function openedRecently(id)
	return id and opened[id] and GetTime() - opened[id] < 15 or false
end

-- Tells you once per NPC which quests were left for you to take by hand.
local toldFor = {}
local function tellSkipped(skipped)
	if #skipped == 0 then return end
	local key = table.concat(skipped, "|")
	if toldFor[key] and GetTime() - toldFor[key] < 300 then return end
	toldFor[key] = GetTime()
	ME:Print(("Left %d low-level quest%s for you (click to take %s): %s"):format(#skipped, #skipped == 1 and "" or "s",
		#skipped == 1 and "it" or "them", table.concat(skipped, ", ")))
end
local function label(title, level)
	title = type(title) == "string" and title or "a quest"
	level = ME.Plain(level)
	return type(level) == "number" and level > 0 and ("%s (%d)"):format(title, level) or title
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
		local pick, skipped = nil, {}
		for _, q in ipairs(ME.Try(C_GossipInfo.GetAvailableQuests) or {}) do
			remember(q.questID, q.title, q.questLevel, q.isTrivial)
			if q.questID and not q.repeatable and (q.frequency or 0) == 0 then
				if grey(q.questLevel, q.isTrivial) then
					skipped[#skipped + 1] = label(q.title, q.questLevel)
				elseif not pick and not openedRecently(q.questID) then
					pick = q.questID
				end
			end
		end
		tellSkipped(skipped)
		if pick then
			opened[pick] = GetTime()
			pcall(C_GossipInfo.SelectAvailableQuest, pick)
			return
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
		local pick, skipped = nil, {}
		for i = 1, GetNumAvailableQuests() or 0 do
			local trivial, frequency, rep, _, id
			if G("GetAvailableQuestInfo") then trivial, frequency, rep, _, id = GetAvailableQuestInfo(i) end
			local level = G("GetAvailableLevel") and ME.Try(GetAvailableLevel, i)
			local title = G("GetAvailableTitle") and ME.Try(GetAvailableTitle, i)
			remember(id, title, level, trivial)
			if not rep and (frequency or 0) == 0 and not repeatable(id) then
				if grey(level, trivial) then
					skipped[#skipped + 1] = label(title, level)
				elseif not pick and not openedRecently(id or title) then
					pick = i
					opened[id or title or i] = GetTime()
				end
			end
		end
		tellSkipped(skipped)
		if pick then pcall(SelectAvailableQuest, pick) return end
	end
end

-- The quest page itself. A grey (or too low) quest is left for you to
-- accept by hand: you may have clicked it to read it, or the NPC has
-- only that one quest.
local function detail()
	if not db().autoAccept or held() or not G("AcceptQuest") or ME.Providers:Yield("autoQuest") then return end
	local id = G("GetQuestID") and ME.Plain(ME.Try(GetQuestID))
	if repeatable(id) then return end
	local title = G("GetTitleText") and ME.Plain(ME.Try(GetTitleText))
	local info = (id and listed[id]) or (title and listed[title])
	local level, trivial = info and info.level, info and info.trivial
	local Q = G("C_QuestLog")
	if not trivial and id and Q and Q.IsQuestTrivial then trivial = ME.Bool(ME.Try(Q.IsQuestTrivial, id)) end
	if not level and id and Q and Q.GetQuestDifficultyLevel then level = ME.Plain(ME.Try(Q.GetQuestDifficultyLevel, id)) end
	if grey(level, trivial) then
		local key = id or title
		if key and not (toldFor[key] and GetTime() - toldFor[key] < 60) then
			toldFor[key] = GetTime()
			ME:Print(("%s is low level: not accepted automatically. Click Accept if you want it."):format(label(title, level)))
		end
		return
	end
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

---------------------------------------------------------------------------
-- Polestar's auto-accept: no grey quests
---------------------------------------------------------------------------
-- Polestar accepts every quest its loaded guide lists at the NPC you talk
-- to (its live step, later steps, later guides, While-you're-here pick-ups),
-- grey ones too. With chores.polestarGrey on, its question "does the guide
-- want this quest accepted?" (Polestar.Engine.WantsQuest("accept", id))
-- answers no for a grey quest (or one under your "levels below" setting),
-- so Polestar leaves it for you to click; everything else it does is as
-- before.

-- Level and grey flag of quest q from the open window (gossip, greeting),
-- what an earlier list said, or the quest log API.
local function offered(q)
	local e = listed[q]
	if e then return e.level, e.trivial end
	local GI = G("C_GossipInfo")
	if GI and GI.GetAvailableQuests then
		for _, x in ipairs(ME.Try(GI.GetAvailableQuests) or {}) do
			if x.questID == q then
				remember(q, x.title, x.questLevel, x.isTrivial)
				return ME.Plain(x.questLevel), ME.Bool(x.isTrivial)
			end
		end
	end
	if G("GetNumAvailableQuests") and G("GetAvailableQuestInfo") then
		for i = 1, ME.Plain(ME.Try(GetNumAvailableQuests)) or 0 do
			local trivial, _, _, _, id = GetAvailableQuestInfo(i)
			if id == q then
				local level = G("GetAvailableLevel") and ME.Plain(ME.Try(GetAvailableLevel, i))
				remember(q, G("GetAvailableTitle") and ME.Try(GetAvailableTitle, i), level, trivial)
				return level, ME.Bool(trivial)
			end
		end
	end
	local Q = G("C_QuestLog")
	local trivial = Q and Q.IsQuestTrivial and ME.Bool(ME.Try(Q.IsQuestTrivial, q))
	local level = Q and Q.GetQuestDifficultyLevel and ME.Plain(ME.Try(Q.GetQuestDifficultyLevel, q))
	return level, trivial
end

local guarded
local function guardPolestar()
	if guarded then return end
	local ps = G("Polestar")
	local E = type(ps) == "table" and rawget(ps, "Engine")
	if type(E) ~= "table" or type(E.WantsQuest) ~= "function" then return end
	guarded = true
	local wants = E.WantsQuest
	E.WantsQuest = function(verb, q, ...)
		local yes = wants(verb, q, ...)
		if yes and verb == "accept" and q and q ~= 0 and db().polestarGrey and not held() then
			local ok, level, trivial = pcall(offered, q)
			if ok and grey(level, trivial) then
				local e = listed[q]
				local key = "ps:" .. q
				if not (toldFor[key] and GetTime() - toldFor[key] < 300) then
					toldFor[key] = GetTime()
					ME:Print(("Polestar's guide wanted %s, but it is low level: left for you to accept by hand."):format(label(e and e.title, level)))
				end
				return false
			end
		end
		return yes
	end
end
Chores.GuardPolestar = guardPolestar

function Chores:OnLogin()
	guardPolestar()
	ME:On("ADDON_LOADED", guardPolestar)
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
