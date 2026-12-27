-- ClassEverything: running session log.
--
-- Everything noteworthy since you logged in, in one exportable text:
--   * a full diagnostics snapshot at login,
--   * fights: length, enemies, your casts, how often you cast what the HUD
--     suggested, procs and prompts seen,
--   * sheep, level-ups, new spells, spec changes, zones, deaths,
--   * addon errors and any action the game blocked,
--   * XP gains summarised per fight.
-- /ce session opens it in a copy window (with a fresh snapshot at the
-- end). It starts over at every login; the last session also stays in the
-- saved-variables file until you next log in.
local _, ME = ...
local Session = ME:NewModule("Session")
local S = ME.state

local MAX_LINES = 3000
local log = {}
local fight -- the fight in progress

local function stamp() return date and date("%H:%M:%S") or "" end

local function add(tag, text)
	log[#log + 1] = ("%s  %-7s %s"):format(stamp(), tag, ME.StripColors and ME.StripColors(tostring(text)) or tostring(text))
	if #log > MAX_LINES then table.remove(log, 1) end
end
ME.SessionLog = add

local function countKeys(t)
	local list = {}
	for k, v in pairs(t) do list[#list + 1] = { k, v } end
	table.sort(list, function(a, b) return a[2] > b[2] end)
	local out = {}
	for i = 1, math.min(#list, 8) do
		local k = list[i][1]
		local label = (ME.Spells.DEFS[k] or ME.ItemID(k)) and ME.SpellLabel(k) or k
		out[#out + 1] = ("%s %d"):format(label, list[i][2])
	end
	return table.concat(out, ", ")
end

local function startFight()
	fight = { start = GetTime(), casts = {}, total = 0, followed = 0, suggestedCasts = 0, reacted = 0, swaps = {},
		maxEnemies = S.enemies or 0, procs = {}, prompts = {}, xp = 0, kills = 0, level = UnitLevel("player") }
	add("FIGHT", ("start - %d enemy(s), target %s%s"):format(S.enemies or 0,
		S.targetElite and "elite" or "normal", S.aggro and ", attacking you" or ""))
end

local function endFight()
	if not fight then return end
	local f = fight
	fight = nil
	local secs = GetTime() - f.start
	local pct = f.suggestedCasts > 0 and math.floor(f.followed / f.suggestedCasts * 100 + 0.5) or nil
	add("FIGHT", ("end - %.0fs, up to %d enemies, %d casts%s%s"):format(secs, f.maxEnemies, f.total,
		pct and (", cast the suggestion %d%% of the time (%d/%d)"):format(pct, f.followed, f.suggestedCasts) or "",
		f.reacted > 0 and (", reaction prompts used %d"):format(f.reacted) or ""))
	if f.total > 0 then add("", "  casts: " .. countKeys(f.casts)) end
	if next(f.swaps) then add("", "  you cast instead: " .. countKeys(f.swaps)) end
	if next(f.procs) then add("", "  procs: " .. countKeys(f.procs)) end
	if next(f.prompts) then add("", "  prompts shown: " .. countKeys(f.prompts)) end
	if f.xp > 0 then add("", ("  XP: +%s"):format(ME.Comma(f.xp))) end
end

function Session:Text()
	local snap = ME.Options and ME.Options.Diagnose and ME.Options:Diagnose(true) or ""
	return table.concat({
		("Class Everything session log - %d lines"):format(#log),
		table.concat(log, "\n"),
		"",
		"---- snapshot now ----",
		snap,
	}, "\n")
end

function Session:Show()
	if ME:LoadPart("Windows") then ME.Options:ShowCopy(self:Text()) end
end

function Session:OnLogin()
	ME.root.session = log -- the file keeps the latest session until next login
	local _, _, _, build = GetBuildInfo()
	add("LOGIN", ("Class Everything %s, client %s, level %d, profile %s, zone %s"):format(ME.version, tostring(build),
		UnitLevel("player") or 0, tostring(ME.profileName), tostring(GetZoneText and GetZoneText() or "?")))
	-- Full snapshot once the spellbook and talents have settled.
	ME.After(6, function()
		if not ME.Options then return end -- the snapshot is made when the log is opened (/ce session)
		add("DIAG", "snapshot at login:")
		for line in (ME.Options:Diagnose(true) or ""):gmatch("[^\n]+") do log[#log + 1] = "            " .. line end
	end)

	ME:Listen("PART_LOADED", function(part) add("PART", part .. " part loaded") end)
	ME:On("PLAYER_REGEN_DISABLED", function() ME.After(0.1, startFight) end)
	ME:On("PLAYER_REGEN_ENABLED", endFight)
	-- Prompts the HUD showed (counted once per change).
	local lastReaction
	ME.NewTicker(0.25, function()
		if fight then
			fight.maxEnemies = math.max(fight.maxEnemies, S.enemies or 0)
			local r = ME.suggestedReaction
			if r and r ~= lastReaction then fight.prompts[r] = (fight.prompts[r] or 0) + 1 end
			lastReaction = r
		end
	end)
	-- What the HUD suggested when a cast began (for spells with a cast time).
	local atStart, atStartAt = nil, 0
	ME:On("UNIT_SPELLCAST_START", function(unit)
		if unit == "player" then atStart, atStartAt = ME.suggested, GetTime() end
	end)
	ME:On("UNIT_SPELLCAST_CHANNEL_START", function(unit)
		if unit == "player" then atStart, atStartAt = ME.suggested, GetTime() end
	end)
	ME:Listen("PLAYER_CAST", function(key, spellID)
		if not fight then return end
		key = ME.CheapKey(spellID) or key
		fight.total = fight.total + 1
		fight.casts[key] = (fight.casts[key] or 0) + 1
		local suggested = ME.suggested
		if GetTime() - atStartAt < 12 and S.castStartKey == nil then suggested = atStart or suggested end
		atStartAt = 0
		if suggested then
			fight.suggestedCasts = fight.suggestedCasts + 1
			if key == suggested then
				fight.followed = fight.followed + 1
			else
				-- Remember what you cast instead, to tune the suggestions.
				local pair = ME.SpellLabel(key) .. " (HUD said " .. ME.SpellLabel(suggested) .. ")"
				fight.swaps[pair] = (fight.swaps[pair] or 0) + 1
			end
		end
		if ME.suggestedReaction and key == ME.suggestedReaction then fight.reacted = fight.reacted + 1 end
	end)
	ME:Listen("PROC", function(name, on)
		if on and fight then fight.procs[name] = (fight.procs[name] or 0) + 1 end
		if on and not fight then add("PROC", name) end
	end)
	ME:Listen("MEM_PROC", function(name) if fight then fight.procs[name] = (fight.procs[name] or 0) + 1 end end)
	ME:Listen("SHEEP", function(d) add("SHEEP", ("cast (%ds), following %s"):format(d, tostring(S.sheepUnit or "?"))) end)
	ME:Listen("SHEEP_BROKE", function(why) add("SHEEP", "broke: " .. tostring(why)) end)
	ME:Listen("SHEEP_ENDED", function() add("SHEEP", "ended (died or out of sight)") end)
	ME:Listen("NEW_SPELL", function(key) add("SPELL", "learned " .. ME.SpellLabel(key)) end)
	ME:Listen("SPEC_CHANGED", function(spec) add("SPEC", tostring(spec)) end)
	ME:Listen("XP_FEED", function(amount, kind, label)
		if fight then
			fight.xp = fight.xp + amount
			if kind == "kill" then fight.kills = fight.kills + 1 end
		else
			add("XP", ("+%s %s (%s)"):format(ME.Comma(amount), tostring(label), tostring(kind)))
		end
	end)
	ME:On("PLAYER_LEVEL_UP", function(level) add("LEVEL", "reached " .. tostring(level)) end)
	ME:On("PLAYER_DEAD", function() add("DEATH", ("died%s"):format(fight and (" after %.0fs of fighting"):format(GetTime() - fight.start) or "")) end)
	ME:On("ZONE_CHANGED_NEW_AREA", function() add("ZONE", tostring(GetZoneText and GetZoneText() or "?")) end)
	ME:On("ADDON_ACTION_BLOCKED", function(addon, func)
		if addon == ME.name then add("BLOCKED", "the game blocked " .. tostring(func)) end
	end)
	ME:On("ADDON_ACTION_FORBIDDEN", function(addon, func)
		if addon == ME.name then add("BLOCKED", "forbidden: " .. tostring(func)) end
	end)
	ME:On("CVAR_UPDATE", function(name, value)
		if type(name) == "string" and name:lower():find("softtarget") then add("SETTING", ("%s = %s"):format(name, tostring(value))) end
	end)
end
