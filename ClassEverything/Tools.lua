-- ClassEverything: interface tools shared by every part.
--   * ME.Confirm: a small "are you sure?" box for resets, with an Undo
--     afterwards (/ce undo) where the old settings are kept for the session.
--   * Hide everything: /ce hide, a key binding or the quick menu hides all
--     of the add-on's own frames at once and brings them back, no /reload.
--   * Layout tools while the frames are unlocked: arrow keys nudge the part
--     under the mouse (Shift: 10 px), snap to an 8 px grid while dragging
--     (an option), and one scale for every movable part.
local ADDON, ME = ...
local Tools = ME:NewModule("Tools")
local FX = ME.FX

local function G(name) return rawget(_G, name) end
local function inCombat() return InCombatLockdown() and true or false end
local function protected(f) return f and f.IsProtected and ME.Try(f.IsProtected, f) and true or false end

---------------------------------------------------------------------------
-- Confirm box with Undo
---------------------------------------------------------------------------
local box
local boxRun, boxCloseAt -- what Yes does, and when the "Done" box closes itself
local function buildBox()
	box = CreateFrame("Frame", "ClassEverythingConfirm", UIParent)
	box:SetSize(360, 128)
	box:SetPoint("CENTER", 0, 120)
	box:SetFrameStrata("FULLSCREEN_DIALOG")
	box:SetFrameLevel(200)
	box:SetClampedToScreen(true)
	box:EnableMouse(true)
	box:SetMovable(true)
	box:RegisterForDrag("LeftButton")
	box:SetScript("OnDragStart", box.StartMoving)
	box:SetScript("OnDragStop", box.StopMovingOrSizing)
	FX.Window(box, { title = ME.FX.Title(), header = 26, accent = { 0.41, 0.8, 0.94 }, close = false })
	box.text = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	FX.Font(box.text, 12)
	box.text:SetPoint("TOPLEFT", 14, -36)
	box.text:SetPoint("TOPRIGHT", -14, -36)
	box.text:SetJustifyH("LEFT")
	box.text:SetJustifyV("TOP")
	box.yes = FX.Button(box, "Yes", 120, 24, { size = 12 })
	box.yes:SetPoint("BOTTOMLEFT", 14, 12)
	box.no = FX.Button(box, "Cancel", 120, 24, { size = 12 })
	box.no:SetPoint("BOTTOMRIGHT", -14, 12)
	box.no:SetScript("OnClick", function() box:Hide() end)
	box:SetScript("OnHide", function() boxRun, boxCloseAt = nil, nil end)
	box:SetScript("OnUpdate", ME.Timed("Tools update", function(self)
		if boxCloseAt and GetTime() >= boxCloseAt then self:Hide() end
	end))
	if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingConfirm") end
end

-- Undo of the last confirmed reset, kept for the session.
ME.lastUndo = nil
function Tools:Undo()
	local u = ME.lastUndo
	if not u then ME:Print("Nothing to undo.") return false end
	ME.lastUndo = nil
	local ok, did = ME.Call("undo", u.fn)
	-- An undo that cannot run now (in combat) says so itself and stays.
	if ok and did == false then ME.lastUndo = u return false end
	if ok then ME:Print(("Undone: %s."):format(u.what)) end
	if box and box:IsShown() then box:Hide() end
	return ok
end

-- Keeps an undo (fn) for /ce undo and the box's Undo button.
function Tools:Remember(what, fn)
	if type(fn) == "function" then ME.lastUndo = { what = what, fn = fn } end
end

-- Asks first; run() does it and may return a function that undoes it.
-- opts: yes (button text), what (short name for "Undone: ..."), done (text after).
function ME.Confirm(text, run, opts)
	opts = opts or {}
	if not box then buildBox() end
	boxRun = run
	box.text:SetText(text)
	box.yes:SetText(opts.yes or "Yes")
	box.no:SetText("Cancel")
	box.yes:Show()
	boxCloseAt = nil
	box.yes:SetScript("OnClick", function()
		local fn = boxRun
		boxRun = nil
		if not fn then box:Hide() return end
		local ok, undo = ME.Call("confirm", fn)
		if ok and type(undo) == "function" then
			Tools:Remember(opts.what or "the reset", undo)
			box.text:SetText((opts.done or "Done.") .. "\n|cff888888Changed your mind? Undo puts it back (also /ce undo, until you log out).|r")
			box.yes:SetText("Undo")
			box.yes:SetScript("OnClick", function() Tools:Undo() end)
			box.no:SetText("Close")
			boxCloseAt = GetTime() + 12
		else
			box:Hide()
		end
	end)
	box:Show()
	return box
end

---------------------------------------------------------------------------
-- Hide everything
---------------------------------------------------------------------------
-- Windows you open yourself: closed by Hide everything, not kept closed.
local WINDOWS = {
	ClassEverythingHerbs = true, ClassEverythingRoutes = true, ClassEverythingRouteDetails = true, ClassEverythingFarmZones = true,
	ClassEverythingLootWindow = true, ClassEverythingLootMenu = true, ClassEverythingHerbPrices = true, ClassEverythingLowRank = true, ClassEverythingBarSwap = true,
	ClassEverythingPlateEditor = true, ClassEverythingPlateTest = true, ClassEverythingWelcome = true, ClassEverythingDemoPanel = true,
	ClassEverythingMenu = true, ClassEverythingPortals = true, ClassEverythingChanges = true, ClassEverythingRouteStats = true, ClassEverythingTrainers = true,
	ClassEverythingAuction = true, ClassEverythingStats = true, ClassEverythingTalents = true,
}
-- Never touched: the options and copy windows, this box, and the hidden
-- key-binding helpers of the sheep button (they draw nothing).
local KEEP = {
	ClassEverythingOptions = true, ClassEverythingCopy = true, ClassEverythingConfirm = true,
	MageEverythingSheepFocus = true, ClassEverythingSheepKeys = true, ClassEverythingGrid = true,
}

local hooked = setmetatable({}, { __mode = "k" })  -- frame -> true once its show/hide are watched
local wanted = setmetatable({}, { __mode = "k" })  -- frame -> shown when hidden (or asked to show since)
local hiding = false                               -- our own Hide calls, not the frame's module

local function nameOf(f)
	local n = f.GetName and ME.Try(f.GetName, f)
	return type(n) == "string" and n or nil
end

-- Hides f now, or after the fight for secure frames. Returns false if queued.
local function hideNow(f)
	if inCombat() and protected(f) then
		ME:AfterCombat(function() if ME.hiddenAll then hiding = true pcall(f.Hide, f) hiding = false end end)
		return false
	end
	hiding = true
	pcall(f.Hide, f)
	hiding = false
	return true
end

local function watch(f)
	if hooked[f] then return end
	hooked[f] = true
	f:HookScript("OnShow", function(self)
		if not ME.hiddenAll or hiding then return end
		wanted[self] = true
		hideNow(self)
	end)
	-- A part its module puts away while everything is hidden stays away after.
	local hook = G("hooksecurefunc")
	if hook then
		pcall(hook, f, "Hide", function(self) if ME.hiddenAll and not hiding then wanted[self] = nil end end)
		pcall(hook, f, "SetShown", function(self, on) if ME.hiddenAll and not hiding and not on then wanted[self] = nil end end)
	end
end

-- The add-on's displays: every movable part, and its other top-level frames.
function Tools.Displays()
	local list, seen = {}, {}
	local function add(f)
		if seen[f] then return end
		local n = nameOf(f)
		if n and (WINDOWS[n] or KEEP[n]) then return end
		seen[f] = true
		list[#list + 1] = f
	end
	for _, f in ipairs(ME.movers or {}) do add(f) end
	local mm = G("Minimap")
	for name, f in pairs(_G) do
		if type(name) == "string" and name:find("^ClassEverything") and type(f) == "table" and f.GetParent and f.HookScript and not WINDOWS[name] and not KEEP[name] then
			local p = ME.Try(f.GetParent, f)
			if p == UIParent or (mm and p == mm) then add(f) end
		end
	end
	return list
end

local function windows()
	local list = {}
	for name in pairs(WINDOWS) do
		local f = G(name)
		if type(f) == "table" and f.IsShown then list[#list + 1] = f end
	end
	return list
end

local function applyAll()
	for _, m in ipairs(ME.modules) do
		if m.ApplySettings and m ~= Tools then pcall(m.ApplySettings, m) end
	end
end

function Tools:Hidden() return ME.hiddenAll and true or false end

function Tools:SetHidden(on, quiet)
	on = on and true or false
	ME.db.hideAll = on
	if on == (ME.hiddenAll and true or false) then return end
	ME.hiddenAll = on
	local queued = false
	if on then
		if ME.demo and ME.Demo then ME.Demo:Stop() end
		for _, f in ipairs(windows()) do
			if f:IsShown() and not hideNow(f) then queued = true end
		end
		for _, f in ipairs(Tools.Displays()) do
			watch(f)
			if f:IsShown() then
				wanted[f] = true
				if not hideNow(f) then queued = true end
			end
		end
		-- Nameplates go back to the game's own (Plates.lua checks ME.hiddenAll).
		if ME.Plates and ME.Plates.RefreshAll then pcall(ME.Plates.RefreshAll, ME.Plates) end
		if not quiet then
			ME:Print("Everything hidden. /ce hide (or the key binding, or the add-on menu by the minimap) brings it back."
				.. (queued and " Secure buttons (sheep, reminders, portals) hide when this fight ends." or ""))
		end
	else
		for f in pairs(wanted) do
			if inCombat() and protected(f) then
				queued = true
				ME:AfterCombat(function() if not ME.hiddenAll then pcall(f.Show, f) end end)
			else
				pcall(f.Show, f)
			end
		end
		wipe(wanted)
		applyAll()
		if not quiet then
			ME:Print("Everything is back." .. (queued and " Secure buttons come back when this fight ends." or ""))
		end
	end
	ME:Fire("HIDE_ALL", on)
end

function Tools:ToggleHidden() self:SetHidden(not ME.hiddenAll) end

---------------------------------------------------------------------------
-- Layout tools
---------------------------------------------------------------------------
local function layout() return ME.db.layout or {} end

-- One scale for every movable part, on top of each part's own size.
local own = setmetatable({}, { __mode = "k" })  -- frame -> scale its module set
local scaling = false
local function globalScale() return math.max(0.5, math.min(2, tonumber(layout().scale) or 1)) end

local scalePending = setmetatable({}, { __mode = "k" })
local function applyScale(f)
	local s = own[f]
	if not s then return end
	if inCombat() and protected(f) then
		if not scalePending[f] then
			scalePending[f] = true
			ME:AfterCombat(function() scalePending[f] = nil applyScale(f) end)
		end
		return
	end
	scaling = true
	pcall(f.SetScale, f, s * globalScale())
	scaling = false
end

local function hookScale(f)
	if own[f] then return end
	local hook = G("hooksecurefunc")
	if not hook then return end
	own[f] = tonumber(ME.Try(f.GetScale, f)) or 1
	local ok = pcall(hook, f, "SetScale", function(self, s)
		if scaling then return end
		own[self] = tonumber(s) or 1
		applyScale(self)
	end)
	if not ok then own[f] = nil return end
	if globalScale() ~= 1 then applyScale(f) end
end

-- Nudges a part by (dx, dy) of its own units and keeps the new place.
function Tools.Nudge(f, dx, dy)
	if inCombat() then return false end
	local l, b = ME.Try(f.GetLeft, f), ME.Try(f.GetBottom, f)
	if type(l) ~= "number" or type(b) ~= "number" then return false end
	f:ClearAllPoints()
	f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l + dx, b + dy)
	ME.SavePosition(f)
	return true
end

local ARROWS = { UP = { 0, 1 }, DOWN = { 0, -1 }, LEFT = { -1, 0 }, RIGHT = { 1, 0 } }

-- Keyboard only while the frames are unlocked, out of combat and the mouse
-- is over this part's handle; every other key goes on to the game.
local keysOn = setmetatable({}, { __mode = "k" })
local function keyboard(h, on)
	if on and (inCombat() or ME.db.locked) then on = false end
	if not on and not keysOn[h] then return end
	keysOn[h] = on or nil
	pcall(h.EnableKeyboard, h, on)
	if on and h.SetPropagateKeyboardInput then pcall(h.SetPropagateKeyboardInput, h, true) end
end

local handles = {}
function Tools:Attach(f, h)
	hookScale(f)
	handles[#handles + 1] = h
	h:HookScript("OnEnter", function(self) keyboard(self, true) end)
	h:HookScript("OnLeave", function(self) keyboard(self, false) end)
	h:HookScript("OnHide", function(self) keyboard(self, false) end)
	h:SetScript("OnKeyDown", function(self, key)
		local d = ARROWS[key]
		if not d or inCombat() or ME.db.locked then
			if self.SetPropagateKeyboardInput and not inCombat() then pcall(self.SetPropagateKeyboardInput, self, true) end
			return
		end
		if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, false) end
		local step = (IsShiftKeyDown and IsShiftKeyDown()) and 10 or 1
		Tools.Nudge(f, d[1] * step, d[2] * step)
		-- Only this arrow press is kept from the game: every later key goes on again.
		ME.After(0, function()
			if self.SetPropagateKeyboardInput and not inCombat() then pcall(self.SetPropagateKeyboardInput, self, true) end
		end)
	end)
end

-- A fight starting while the mouse rests on a handle: let go of the keyboard
-- at once, so movement keys can never be held back in combat.
local releaser = CreateFrame("Frame")
releaser:RegisterEvent("PLAYER_REGEN_DISABLED")
releaser:SetScript("OnEvent", function()
	for h in pairs(keysOn) do
		keysOn[h] = nil
		pcall(h.EnableKeyboard, h, false)
	end
end)

-- A faint grid on screen while a part is dragged with snapping on.
local GRID = 8
local grid
local function showGrid(on)
	if on and not grid then
		grid = CreateFrame("Frame", "ClassEverythingGrid", UIParent)
		grid:SetAllPoints(UIParent)
		grid:SetFrameStrata("BACKGROUND")
		grid:EnableMouse(false)
		local w, h = UIParent:GetWidth() or 1600, UIParent:GetHeight() or 900
		local cx, cy = w / 2, h / 2
		-- A line every 4 grid steps from the middle out; the middle lines brighter.
		local stepPx = GRID * 4
		for x = cx % stepPx, w, stepPx do
			local t = grid:CreateTexture(nil, "BACKGROUND")
			t:SetColorTexture(0.4, 0.8, 1, math.abs(x - cx) < 1 and 0.35 or 0.1)
			t:SetPoint("TOPLEFT", grid, "TOPLEFT", x, 0)
			t:SetPoint("BOTTOMLEFT", grid, "BOTTOMLEFT", x, 0)
			t:SetWidth(1)
		end
		for y = cy % stepPx, h, stepPx do
			local t = grid:CreateTexture(nil, "BACKGROUND")
			t:SetColorTexture(0.4, 0.8, 1, math.abs(y - cy) < 1 and 0.35 or 0.1)
			t:SetPoint("BOTTOMLEFT", grid, "BOTTOMLEFT", 0, y)
			t:SetPoint("BOTTOMRIGHT", grid, "BOTTOMRIGHT", 0, y)
			t:SetHeight(1)
		end
	end
	if grid then grid:SetShown(on and true or false) end
end

-- Rounds a frame's left / bottom to the grid (8 screen units at UIParent's scale).
function Tools.Snap(f, l, b)
	local ui = UIParent:GetEffectiveScale() or 1
	local fs = (f.GetEffectiveScale and ME.Try(f.GetEffectiveScale, f)) or ui
	local g = GRID * ui / fs
	return math.floor(l / g + 0.5) * g, math.floor(b / g + 0.5) * g
end

local drag
local dragger = CreateFrame("Frame")
dragger:Hide()
dragger:SetScript("OnUpdate", function()
	if not drag then dragger:Hide() return end
	local f = drag.f
	local x, y = GetCursorPosition()
	local es = (f.GetEffectiveScale and ME.Try(f.GetEffectiveScale, f)) or 1
	local l, b = Tools.Snap(f, drag.l + (x - drag.x) / es, drag.b + (y - drag.y) / es)
	f:ClearAllPoints()
	f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l, b)
end)

function Tools:DragStart(f)
	if not layout().grid then return false end
	local l, b = ME.Try(f.GetLeft, f), ME.Try(f.GetBottom, f)
	if type(l) ~= "number" or type(b) ~= "number" or not G("GetCursorPosition") then return false end
	local x, y = GetCursorPosition()
	drag = { f = f, l = l, b = b, x = x, y = y }
	showGrid(true)
	dragger:Show()
	return true
end

function Tools:DragStop(f)
	if not drag or drag.f ~= f then return end
	dragger:GetScript("OnUpdate")(dragger)
	drag = nil
	dragger:Hide()
	showGrid(false)
end

function Tools:ApplySettings()
	for f in pairs(own) do applyScale(f) end
end

function Tools:OnLogin()
	-- A fight: hand the keyboard back before the lockdown.
	ME:On("PLAYER_REGEN_DISABLED", function()
		for _, h in ipairs(handles) do keyboard(h, false) end
		if drag then Tools:DragStop(drag.f) end
	end)
	ME:Listen("LOCK_CHANGED", function(locked)
		if locked then for _, h in ipairs(handles) do keyboard(h, false) end end
	end)
	-- Still hidden from last time: hide again once every part exists.
	ME:Listen("READY", function()
		if ME.db.hideAll then
			Tools:SetHidden(true, true)
			ME:Print("Everything is hidden (from last time). /ce hide brings it back.")
		end
	end)
	-- A part that loads while everything is hidden is hidden too.
	ME:Listen("PART_LOADED", function()
		if not ME.hiddenAll then return end
		for _, f in ipairs(Tools.Displays()) do
			watch(f)
			if f:IsShown() then wanted[f] = true hideNow(f) end
		end
	end)
end
