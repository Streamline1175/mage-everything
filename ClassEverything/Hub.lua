-- ClassEverything: one place to reach everything.
--   * A minimap button: left-click opens a quick menu with an icon for each
--     part of the addon, right-click opens the options, Shift-click the
--     loot window. Drag it around the minimap.
--   * /ce menu opens the same menu at the mouse.
--   * Key bindings (Key Bindings > AddOns > Class Everything) for the menu
--     and the main windows.
local ADDON, ME = ...
local Hub = ME:NewModule("Hub")
local FX = ME.FX

local function db() return ME.db.hub end
local function G(name) return rawget(_G, name) end

ME.ICON = "Interface\\AddOns\\" .. ADDON .. "\\Media\\Icon"

-- Everything the menu offers: { icon, label, what it does, hint }.
local MAGE_ONLY = { ["Bar swap"] = true, ["Talent guide"] = true, ["Portals and teleports"] = true, ["Arrow: reagent vendor"] = true }
local function entries()
	local list = {
		{ ME.ICON, "Options", function() ME:Open("Options", "Open") end, "Every setting, in tabs" },
		{ "Interface\\Icons\\INV_Misc_Book_11", "Bar swap", function() ME:Open("BarSwap", "Toggle") end, "Lays your spells out on the action bars for the build you play, and sets the keys if you like" },
		{ "Interface\\Icons\\INV_Misc_Book_11", "Talent guide", function() ME:Open("TalentGuide", "Toggle") end, "Where your next talent points go for the build you play, up to level 60" },
		{ "Interface\\Icons\\INV_Misc_Coin_01", "Loot and gold", function() ME:Open("LootWindow", "Toggle") end, "Session, last kills, mobs, dungeons, party, history" },
		{ "Interface\\Icons\\INV_Misc_Spyglass_03", "Stats and graphs", function() ME:Open("Stats", "Toggle") end, "Gold, XP, loot, mobs, dungeons and gathering as charts" },
		{ "Interface\\Icons\\INV_Misc_Coin_17", "Auction pile", function() ME:Open("Auction", "Toggle") end, "What to post, what it sells for, deposits and sales a day, with charts" },
		{ "Interface\\Icons\\Spell_Frost_FrostArmor02", "Nameplate editor", function() ME:Open("PlateEditor", "Toggle") end, "Styles, colours and sizes with sample plates" },
		{ "Interface\\Icons\\Spell_Arcane_PortalDalaran", "Portals and teleports", function() ME:Open("Portals", "Toggle") end, "Left-click teleports, right-click opens a portal" },
		{ "Interface\\Icons\\INV_Misc_Flower_02", "Herbalism tracker", function() ME:Open("Herbs", "Toggle") end, "Skill, next herb and every node" },
		{ "Interface\\Icons\\INV_Misc_Map_01", "Gathering routes", function() ME:Open("Routes", "Toggle") end, "Best herbs (or ore) in this zone and a farming loop" },
		{ "Interface\\Icons\\INV_Misc_Spyglass_02", "Gathering overlay", function() ME:Open("Overlay", "Toggle") end, "A live map of the herbs round you over the game world" },
		{ "Interface\\Icons\\INV_Misc_Book_09", "Gathering trainers", function() ME:Open("Trainers", "Toggle") end, "Herbalism and Mining trainers, nearest first, and what you can train next" },
		{ "Interface\\Icons\\INV_Misc_Flower_04", "Where to farm herbs", function() ME:Open("Routes", "ToggleFarm") end, "Every zone's best loop for your level, best gold per hour first" },
		{ "Interface\\Icons\\INV_Misc_Flower_02", "Herb prices", function() ME:Open("Market", "Toggle", "herb") end, "Every herb's price as a table: against its usual, sold a day, how many are up" },
		{ "Interface\\Icons\\INV_Ore_Copper_01", "Ore prices", function() ME:Open("Market", "Toggle", "ore") end, "Ore, bars, stones and gems as a price table" },
		{ "Interface\\Icons\\INV_Misc_Note_01", "Session log", function() ME.Session:Show() end, "Everything since login, ready to copy" },
		{ "Interface\\Icons\\INV_Misc_Map_01", "Arrow: nearest herb", function() ME:Open("HerbMap", "WaypointNearest") end,
			"Nearest known herb that still gives you skill-ups (TomTom, Polestar or the map pin)" },
		{ "Interface\\Icons\\INV_Misc_Dust_01", "Arrow: reagent vendor", function() ME.Providers:WaypointVendor({ 17020, 17031, 17032 }, "reagents") end,
			"A vendor selling Arcane Powder or runes (needs Questie)" },
		{ "Interface\\Icons\\INV_Misc_Gear_01", function() return ME.db.locked and "Unlock the frames" or "Lock the frames" end,
			function() ME:SetLocked(not ME.db.locked) end, "Drag the blue boxes; mouse wheel resizes; right-click resets one" },
		{ "Interface\\Icons\\INV_Misc_Spyglass_03", "Demo mode", function() ME:Open("Demo", "Toggle") end, "Sample content in every part" },
		{ "Interface\\Icons\\INV_Misc_Book_09", "Setup guide", function() ME:Open("Welcome", "Toggle") end, "What each part does, and what changed" },
		{ "Interface\\Icons\\INV_Misc_EngGizmos_17", "Diagnostics", function() ME:Open("Options", "Diagnose") end, "What the game lets the addon read" },
	}
	-- What only a mage has stays off everyone else's menu.
	if not ME.isMage then
		for i = #list, 1, -1 do if MAGE_ONLY[list[i][2]] then table.remove(list, i) end end
	end
	return list
end

---------------------------------------------------------------------------
-- Quick menu
---------------------------------------------------------------------------
local menu

function Hub:Menu(anchor)
	if menu and menu:IsShown() then menu:Hide() return end
	local list = entries()
	if not menu then
		menu = CreateFrame("Frame", "ClassEverythingMenu", UIParent)
		menu:SetFrameStrata("DIALOG")
		menu:SetClampedToScreen(true)
		menu:EnableMouse(true)
		menu.chrome = FX.Window(menu, { title = ME.FX.Title(), header = 28, close = false, noAppear = true, drag = false,
			accent = { 0.41, 0.8, 0.94 } })
		FX.Font(menu.chrome.title, 12)
		menu:HookScript("OnShow", function(self) FX.Appear(self, 0.95) end)
		menu.version = menu:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		FX.Font(menu.version, 10)
		menu.version:SetTextColor(unpack(FX.UI.faint))
		menu.version:SetPoint("RIGHT", menu, "TOPRIGHT", -9, -14)
		menu.buttons = {}
		if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingMenu") end
		-- Two small icon buttons in the header: hide everything, what's new.
		local function headerButton(icon, title, tip, fn)
			local b = CreateFrame("Button", nil, menu)
			b:SetSize(16, 16)
			local t = b:CreateTexture(nil, "ARTWORK")
			t:SetAllPoints()
			t:SetTexture(icon)
			t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			local hl = b:CreateTexture(nil, "HIGHLIGHT")
			hl:SetAllPoints()
			hl:SetColorTexture(1, 1, 1, 0.25)
			b:SetScript("OnClick", function() menu:Hide() ME.Call("menu", fn) end)
			b:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText(type(title) == "function" and title() or title, 1, 1, 1)
				GameTooltip:AddLine(tip, nil, nil, nil, true)
				GameTooltip:Show()
			end)
			b:SetScript("OnLeave", function() GameTooltip:Hide() end)
			return b
		end
		menu.hideAll = headerButton("Interface\\Icons\\Spell_Nature_Invisibilty",
			function() return ME.hiddenAll and "Show everything" or "Hide everything" end,
			"Hides every Class Everything frame at once, or brings them back (/ce hide, or a key binding).", function() ME.Tools:ToggleHidden() end)
		menu.changes = headerButton("Interface\\Icons\\INV_Misc_Note_02", "What's new",
			"Every version's changes, newest first (/ce changes).", function() ME:Open("Welcome", "ShowChanges") end)
		menu.version:ClearAllPoints()
		menu.version:SetPoint("RIGHT", menu, "TOPRIGHT", -9, -14)
		menu.hideAll:SetPoint("RIGHT", menu.version, "LEFT", -6, 0)
		menu.changes:SetPoint("RIGHT", menu.hideAll, "LEFT", -4, 0)
	end
	menu.version:SetText(tostring(ME.version))
	for i, e in ipairs(list) do
		local b = menu.buttons[i]
		if not b then
			b = CreateFrame("Button", nil, menu)
			b:SetSize(204, 24)
			b:SetPoint("TOPLEFT", 3, -32 - (i - 1) * 24)
			b.icon = b:CreateTexture(nil, "ARTWORK")
			b.icon:SetSize(18, 18)
			b.icon:SetPoint("LEFT", 2, 0)
			b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			b.icon:SetPoint("LEFT", 6, 0)
			b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			FX.Font(b.text, 12)
			b.text:SetTextColor(unpack(FX.UI.text))
			b.text:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
			FX.RowHighlight(b, 0.41, 0.8, 0.94)
			b:SetScript("OnLeave", function() GameTooltip:Hide() end)
			menu.buttons[i] = b
		end
		local label = type(e[2]) == "function" and e[2]() or e[2]
		b.icon:SetTexture(e[1])
		b.text:SetText(label)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(label, 1, 1, 1)
			GameTooltip:AddLine(e[4], nil, nil, nil, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnClick", function()
			menu:Hide()
			if InCombatLockdown() and i == 1 then ME:Print("Options can't be opened in combat.") return end
			local ok, err = pcall(e[3])
			if not ok then ME:Error("menu", err) end
		end)
	end
	for i = #list + 1, #menu.buttons do menu.buttons[i]:Hide() end
	menu:SetSize(210, 38 + #list * 24)
	menu:ClearAllPoints()
	if anchor then
		menu:SetPoint("TOPRIGHT", anchor, "BOTTOMLEFT", 4, 4)
	else
		-- At the mouse.
		local x, y = 0, 0
		if G("GetCursorPosition") then
			x, y = GetCursorPosition()
			local scale = UIParent:GetEffectiveScale() or 1
			x, y = x / scale, y / scale
		end
		menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
	end
	menu:Show()
end

---------------------------------------------------------------------------
-- Minimap button
---------------------------------------------------------------------------
local button

local function place()
	if not button then return end
	local mm = G("Minimap")
	if type(mm) ~= "table" then return end
	local angle = math.rad(db().angle or 215)
	local radius = ((mm:GetWidth() or 140) / 2) + 6
	button:ClearAllPoints()
	button:SetPoint("CENTER", mm, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function build()
	local mm = G("Minimap")
	if button or type(mm) ~= "table" then return end
	button = CreateFrame("Button", "ClassEverythingMinimapButton", mm)
	button:SetSize(31, 31)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel((mm:GetFrameLevel() or 1) + 8)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp")
	button:RegisterForDrag("LeftButton")
	local icon = button:CreateTexture(nil, "BACKGROUND")
	icon:SetSize(20, 20)
	icon:SetPoint("CENTER", 0, 0)
	icon:SetTexture(ME.ICON)
	local ring = button:CreateTexture(nil, "OVERLAY")
	ring:SetSize(53, 53)
	ring:SetPoint("TOPLEFT")
	ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	local hl = button:CreateTexture(nil, "HIGHLIGHT")
	hl:SetSize(24, 24)
	hl:SetPoint("CENTER")
	hl:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	hl:SetBlendMode("ADD")
	button:SetScript("OnClick", function(self, which)
		if which == "RightButton" then ME:Open("Options", "Open")
		elseif which == "MiddleButton" or (IsShiftKeyDown and IsShiftKeyDown()) then ME:Open("LootWindow", "Toggle")
		else Hub:Menu(self) end
	end)
	-- Dragging moves it around the minimap's edge.
	button:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", function()
			local cx, cy = mm:GetCenter()
			local x, y = GetCursorPosition()
			local scale = mm:GetEffectiveScale() or 1
			if cx and x then
				db().angle = math.deg(math.atan2(y / scale - cy, x / scale - cx))
				place()
			end
		end)
	end)
	button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText(ME.FX.Title(), 1, 1, 1)
		GameTooltip:AddLine("Click: quick menu", 1, 1, 1)
		GameTooltip:AddLine("Right-click: options", 1, 1, 1)
		GameTooltip:AddLine("Shift-click: loot and gold", 1, 1, 1)
		GameTooltip:AddLine("Drag: move around the minimap", 0.6, 0.6, 0.6)
		if ME.Loot then
			local s = ME.Loot.session
			GameTooltip:AddDoubleLine("Loot this session", ME.Value.Money(s.coin + s.items, true), 1, 0.82, 0, 1, 1, 1)
		end
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)
	place()
end

function Hub:ApplySettings()
	if db().minimap and not ME.hiddenAll then
		build()
		if button then button:Show() end
	elseif button then
		button:Hide()
	end
end

-- Key bindings land here (see Bindings.xml).
function ClassEverything_Bind(what)
	if not ME.active then return end
	if what == "menu" then Hub:Menu()
	elseif what == "options" then ME:Open("Options", "Open")
	elseif what == "loot" then ME:Open("LootWindow", "Toggle")
	elseif what == "plates" then ME:Open("PlateEditor", "Toggle")
	elseif what == "portals" then ME:Open("Portals", "Toggle")
	elseif what == "herbs" then ME:Open("Herbs", "Toggle")
	elseif what == "lock" then ME:SetLocked(not ME.db.locked)
	elseif what == "overlay" then ME:Open("Overlay", "Toggle")
	elseif what == "overlayin" then ME:Open("Overlay", "Zoom", -40)
	elseif what == "overlayout" then ME:Open("Overlay", "Zoom", 40)
	elseif what == "route" then ME:Open("Routes", "StartOrStop")
	elseif what == "skip" then ME:Open("Routes", "Skip")
	elseif what == "leaveout" then ME:Open("Routes", "LeaveOut")
	elseif what == "routebigger" then ME:Open("Routes", "Resize", true)
	elseif what == "routesmaller" then ME:Open("Routes", "Resize", false)
	elseif what == "routestats" then ME:Open("RouteStats", "Toggle")
	elseif what == "trainers" then ME:Open("Trainers", "Toggle")
	elseif what == "stats" then ME:Open("Stats", "Toggle")
	elseif what == "auction" then ME:Open("Auction", "Toggle")
	elseif what == "bagsfull" then if ME.Extras.Destroy then ME.Extras.Destroy() end
	elseif what == "demo" then ME:Open("Demo", "Toggle")
	elseif what == "focus" then ME:Open("Focus", "Toggle")
	elseif what == "routes" then ME:Open("Routes", "Toggle")
	elseif what == "farm" then ME:Open("Routes", "ToggleFarm")
	elseif what == "errors" then ME.Errors:Show()
	elseif what == "diag" then ME:Open("Options", "Diagnose")
	elseif what == "hide" then ME.Tools:ToggleHidden()
	end
end

BINDING_NAME_MAGEEVERYTHING_MENU = "Quick menu"
BINDING_NAME_MAGEEVERYTHING_OVERLAY = "Gathering overlay"
BINDING_NAME_MAGEEVERYTHING_OVERLAYIN = "Gathering overlay: zoom in"
BINDING_NAME_MAGEEVERYTHING_OVERLAYOUT = "Gathering overlay: zoom out"
BINDING_NAME_MAGEEVERYTHING_ROUTE = "Herb route: start / stop"
BINDING_NAME_MAGEEVERYTHING_SKIP = "Herb route: skip this stop"
BINDING_NAME_MAGEEVERYTHING_ROUTE_LEAVEOUT = "Herb route: leave the next stop out"
BINDING_NAME_MAGEEVERYTHING_ROUTE_BIGGER = "Herb route: make the loop bigger"
BINDING_NAME_MAGEEVERYTHING_ROUTE_SMALLER = "Herb route: make the loop smaller"
BINDING_NAME_MAGEEVERYTHING_ROUTE_STATS = "Herb route: stats and pick list"
BINDING_NAME_MAGEEVERYTHING_OPTIONS = "Options"
BINDING_NAME_MAGEEVERYTHING_LOOT = "Loot and gold window"
BINDING_NAME_MAGEEVERYTHING_PLATES = "Nameplate editor"
BINDING_NAME_MAGEEVERYTHING_PORTALS = "Portal menu"
BINDING_NAME_MAGEEVERYTHING_HERBS = "Herbalism tracker"
BINDING_NAME_MAGEEVERYTHING_TRAINERS = "Gathering trainers"
BINDING_NAME_MAGEEVERYTHING_STATS = "Stats and graphs"
BINDING_NAME_MAGEEVERYTHING_AUCTION = "Auction pile"
BINDING_NAME_MAGEEVERYTHING_LOCK = "Unlock / lock the frames"
BINDING_NAME_MAGEEVERYTHING_BAGSFULL = "Bags full: destroy the item offered"
BINDING_NAME_MAGEEVERYTHING_DEMO = "Demo mode on / off"
BINDING_NAME_MAGEEVERYTHING_FOCUS = "Herb run focus mode on / off"
BINDING_NAME_MAGEEVERYTHING_ROUTES = "Herb routes window"
BINDING_NAME_MAGEEVERYTHING_FARM = "Where to farm herbs"
BINDING_NAME_MAGEEVERYTHING_ERRORS = "Error log"
BINDING_NAME_MAGEEVERYTHING_DIAG = "Diagnostics"
BINDING_NAME_MAGEEVERYTHING_HIDE = "Hide everything / show it again"

function Hub:OnLogin()
	self:ApplySettings()
end
