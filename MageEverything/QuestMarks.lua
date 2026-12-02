-- MageEverything: quest marks on the addon's enemy nameplates.
--
-- A mob you still need for a quest gets a mark on its plate: a sword for
-- "kill" objectives, a bag for "loot" objectives, with your progress
-- ("3/10"). Read from the game's own unit tooltip (the quest objective
-- lines), with Questie's database as a second source when installed.
--
-- Other addons draw quest marks on nameplates too. So nothing is drawn
-- twice, the setting has three choices:
--   Auto     (default) marks only when no other addon is drawing them:
--            Questie's nameplate icons or OneForAll's quest marks
--   Always   marks even then (turn the other addon's off yourself)
--   Off
-- The marks live on Mage Everything's own plates only; with those plates
-- off, nothing is drawn. In dungeons the game hides the data, so no marks.
local _, ME = ...
local QM = ME:NewModule("QuestMarks")

local function db() return ME.db.plates end
local function G(name) return rawget(_G, name) end

QM.MODES = { "Auto", "Always", "Off" }

local KILL_ICON = "Interface\\Icons\\INV_Sword_04"
local LOOT_ICON = "Interface\\Icons\\INV_Misc_Bag_10"

---------------------------------------------------------------------------
-- Who else draws quest marks on nameplates
---------------------------------------------------------------------------
-- The name of the addon drawing them, or nil.
function QM:Competitor()
	local q = G("Questie")
	local qdb = type(q) == "table" and type(q.db) == "table" and type(q.db.profile) == "table" and q.db.profile
	if qdb and qdb.nameplateEnabled then return "Questie" end
	local ofa = G("OneForAll")
	local qol = type(ofa) == "table" and type(ofa.QoL) == "table" and ofa.QoL
	if qol and type(qol.Get) == "function" then
		local ok, on = pcall(qol.Get, "questMarks")
		if ok and on then return "OneForAll" end
	end
	return nil
end

function QM:Active()
	local mode = db().questMarks or 1
	if mode == 3 then return false end
	if mode == 1 and self:Competitor() then return false end
	return true
end

function QM:Describe()
	local mode = QM.MODES[db().questMarks or 1]
	local other = self:Competitor()
	if (db().questMarks or 1) == 1 and other then
		return ("Auto: off, %s draws quest marks on nameplates"):format(other)
	end
	return mode .. (self:Active() and ": on" or ": off") .. (other and (" (" .. other .. " draws them too)") or "")
end

---------------------------------------------------------------------------
-- What a unit is needed for
---------------------------------------------------------------------------
local function inInstance()
	local inside = G("IsInInstance") and IsInInstance()
	return ME.Bool(inside)
end

-- kind ("kill" / "loot"), progress text or nil; nil when not needed.
function QM:Objective(unit)
	local TI = G("C_TooltipInfo")
	local E = G("Enum")
	local want = E and E.TooltipDataLineType and E.TooltipDataLineType.QuestObjective
	if TI and TI.GetUnit and want then
		local ok, data = pcall(TI.GetUnit, unit)
		if ok and type(data) == "table" and type(data.lines) == "table" then
			for _, line in ipairs(data.lines) do
				local util = G("TooltipUtil")
				if line.leftText == nil and util and util.SurfaceArgs then pcall(util.SurfaceArgs, line) end
				local text = ME.Plain(line.leftText)
				if line.type == want and type(text) == "string" then
					local have, need = text:match("(%d+)%s*/%s*(%d+)")
					have, need = tonumber(have), tonumber(need)
					if have and need and have < need then
						local lower = text:lower()
						local kill = lower:find("slain", 1, true) or lower:find("killed", 1, true)
						return kill and "kill" or "loot", ("%d/%d"):format(have, need)
					end
				end
			end
		end
	end
	-- Questie's own judgement (its database knows loot quests by mob).
	local q = G("Questie")
	local api = type(q) == "table" and q.API
	if type(api) == "table" and api.isReady and type(api.GetQuestObjectiveIconForUnit) == "function" then
		local guid = ME.Plain(ME.Try(UnitGUID, unit))
		if type(guid) == "string" then
			local ok, icon = pcall(api.GetQuestObjectiveIconForUnit, guid)
			if ok and type(icon) == "string" then
				return icon:lower():find("loot") and "loot" or "kill", nil
			end
		end
	end
	return nil
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local function mark(o)
	if o.questMark then return o.questMark end
	local m = CreateFrame("Frame", nil, o.text or o)
	m:SetSize(18, 18)
	m.ring = m:CreateTexture(nil, "BACKGROUND")
	m.ring:SetPoint("TOPLEFT", -1, 1)
	m.ring:SetPoint("BOTTOMRIGHT", 1, -1)
	m.ring:SetColorTexture(1, 0.82, 0, 1)
	m.icon = m:CreateTexture(nil, "ARTWORK")
	m.icon:SetAllPoints()
	m.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	m.count = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	m.count:SetPoint("LEFT", m, "RIGHT", 2, 0)
	m.count:SetTextColor(1, 0.82, 0)
	m.count:SetShadowOffset(1, -1)
	m:Hide()
	o.questMark = m
	return m
end

-- Draws (or hides) the mark on one of the addon's plates.
function QM:Paint(o, unit)
	if not o then return end
	if not unit or not self:Active() or inInstance() then
		if o.questMark then o.questMark:Hide() end
		return
	end
	local kind, progress = self:Objective(unit)
	if not kind then
		if o.questMark then o.questMark:Hide() end
		return
	end
	local m = mark(o)
	m.icon:SetTexture(kind == "loot" and LOOT_ICON or KILL_ICON)
	m.count:SetText(progress or "")
	-- Above the right end of the plate, clear of the debuff row on the left.
	local aura = db().auraSize or 18
	m:ClearAllPoints()
	m:SetPoint("BOTTOMRIGHT", o.top or o, "TOPRIGHT", -(m.count:GetStringWidth() or 0) - 2, aura + 6)
	m:Show()
end

-- The sample plates in the nameplate editor.
function QM:PaintSample(o, kind, progress)
	local m = mark(o)
	m.icon:SetTexture(kind == "loot" and LOOT_ICON or KILL_ICON)
	m.count:SetText(progress or "")
	local aura = db().auraSize or 18
	m:ClearAllPoints()
	m:SetPoint("BOTTOMRIGHT", o.top or o, "TOPRIGHT", -(m.count:GetStringWidth() or 0) - 2, aura + 6)
	m:Show()
end

function QM:Hide(o)
	if o and o.questMark then o.questMark:Hide() end
end

-- After quest progress changes: redraw every plate (throttled).
local pending
function QM:RefreshAll()
	if pending then return end
	pending = true
	C_Timer.After(0.5, function()
		pending = false
		if ME.Plates and ME.Plates.Each then
			ME.Plates:Each(function(o, unit) QM:Paint(o, unit) end)
		end
	end)
end

function QM:ApplySettings() self:RefreshAll() end

function QM:OnLogin()
	for _, e in ipairs({ "QUEST_LOG_UPDATE", "UNIT_QUEST_LOG_CHANGED", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED" }) do
		ME:On(e, function() QM:RefreshAll() end)
	end
	-- Say once why the marks are off, so it never looks broken.
	C_Timer.After(12, function()
		local other = QM:Competitor()
		-- Once per other addon, not every login.
		if other and (db().questMarks or 1) == 1 and db().enabled and db().questMarkNotice ~= other then
			db().questMarkNotice = other
			ME:Print(("%s is drawing quest marks on nameplates, so Mage Everything's stay off to avoid doubles. To use these instead, turn off %s's nameplate quest icons, or set Quest marks to Always (Options > Nameplates)."):format(other, other))
		end
	end)
end
