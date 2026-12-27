-- ClassEverything: proc stacks drawn by the game itself.
--
-- In combat the game hides your buffs from addons, so the HUD estimates
-- Fingers of Frost, Winter's Chill and the rest. Blizzard's aura container
-- can still show them: the addon asks for an aura by spell ID and the game
-- draws its icon, stack count and timer, without the addon reading any
-- hidden value. This small strip does that, next to the HUD:
--   your buffs:   Fingers of Frost, Heating Up, Missile Barrage, Clearcasting,
--                 Arcane Blast (stacks and time left)
--   your target:  Winter's Chill (with its stack count)
-- Each icon only appears while the aura is up. Off with the option.
local ME = ClassEverything
local Procs = ME:NewModule("Procs")

local function db() return ME.db.hud end

-- Every spell ID the client has under each name: the game data holds
-- several "Fingers of Frost" spells (400669 and 400670), and the one that
-- shows as your buff is not certain, so the slot accepts any of them. The
-- ID the game really used is recorded by /ce diag when it is seen out
-- of combat, and added here on the next login.
local PLAYER = {
	{ "fof", { 400669, 400670 }, "FingersOfFrost" },
	{ "heat", { 400625, 460878 }, "HeatingUp" },
	{ "mb", { 400589, 1326083, 467409 }, "MissileBarrage" },
	{ "cc", { 12536 }, "Clearcasting" },
	-- 1337226 is the buff you see; 400573 holds its effect.
	{ "ab", { 1337226, 400573 }, "ArcaneBlast" },
}
local TARGET = {
	{ "wc", { 12579 } },     -- Winter's Chill
}
local SIZE = 30

local root, containers = nil, {}

local function initButton(button)
	button:SetSize(SIZE, SIZE)
	if button.SetMouseClickEnabled then pcall(button.SetMouseClickEnabled, button, false) end
	local bg = button:CreateTexture(nil, "BACKGROUND")
	bg:SetPoint("TOPLEFT", -1, 1)
	bg:SetPoint("BOTTOMRIGHT", 1, -1)
	bg:SetColorTexture(0.41, 0.8, 0.94, 1)
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints()
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button:SetIcon(icon)
	local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
	cd:SetAllPoints()
	cd:SetDrawEdge(false)
	cd:SetReverse(true)
	button:SetDurationCooldown(cd)
	local count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
	count:SetPoint("BOTTOMRIGHT", 2, -2)
	button:SetApplicationCount(count)
end

-- One container per unit; one slot per spell, placed left to right.
local function make(unit, list, filter, x0)
	local ok, c = pcall(CreateFrame, "AuraContainer", nil, root, "CustomAuraContainerTemplate")
	if not ok or not c then return nil end
	local made = 0
	local seen = ME.root and ME.root.procIDs or {}
	for i, e in ipairs(list) do
		local ids = {}
		for _, id in ipairs(e[2]) do ids[id] = true end
		if e[3] and type(seen[e[3]]) == "number" then ids[seen[e[3]]] = true end
		local okSlot, frame = pcall(c.AddAuraSlot, c, e[1], filter, {
			candidateFilters = { includeSpellIDs = ids },
			initializeFrame = initButton,
		})
		if okSlot and frame then
			made = made + 1
			pcall(frame.ClearAllPoints, frame)
			pcall(frame.SetPoint, frame, "LEFT", root, "LEFT", x0 + (i - 1) * (SIZE + 4), 0)
		end
	end
	if made == 0 then return nil end
	pcall(c.SetUnit, c, unit)
	if c.DenyTaintedAccessWhenAurasAreSecret then pcall(c.DenyTaintedAccessWhenAurasAreSecret, c) end
	return c
end

local function build()
	root = CreateFrame("Frame", "ClassEverythingProcs", UIParent)
	root:SetSize(#PLAYER * (SIZE + 4) + 12 + #TARGET * (SIZE + 4), SIZE)
	ME:MakeMovable(root, "procs", "Procs drawn by the game", "CENTER", 0, -30)
	-- Sits just above the HUD (and moves with it) until dragged elsewhere.
	ME:Dock(root, "BOTTOM", function() return rawget(_G, "ClassEverythingHUD") end, "TOP", 0, 6)
	containers.player = make("player", PLAYER, "HELPFUL", 0)
	containers.target = make("target", TARGET, "HARMFUL|PLAYER", #PLAYER * (SIZE + 4) + 12)
	Procs.available = containers.player ~= nil or containers.target ~= nil
end

function Procs:ApplySettings()
	if not root then return end
	root:SetShown(db().gameProcs ~= false and Procs.available)
	root:SetScale(db().scale or 1)
end

function Procs:Describe()
	if db().gameProcs == false then return "off" end
	if not Procs.available then return "not available on this client" end
	local seen, parts = ME.root and ME.root.procIDs or {}, {}
	for _, e in ipairs(PLAYER) do
		if type(seen[e[3]]) == "number" then parts[#parts + 1] = ("%s=%d"):format(e[3], seen[e[3]]) end
	end
	return "on (Fingers of Frost, Heating Up, Missile Barrage, Clearcasting, Arcane Blast, Winter's Chill); buff IDs seen: "
		.. (#parts > 0 and table.concat(parts, ", ") or "none yet (get a proc out of combat)")
end

function Procs:OnLogin()
	local ok, err = pcall(build)
	if not ok then ME:Error("procs", err) Procs.available = false end
	self:ApplySettings()
end
