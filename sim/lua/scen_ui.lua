-- Class Everything simulator: scenarios for the interface (options, plate
-- editor, demo mode, welcome window, hide everything, confirm boxes,
-- profiles, key bindings and the layout tools).
local SC = SIMSCENARIOS; local W, UI = SIMWORLD, SIMUI; local P = W.player; local add = SC.add
local TARREN = { "Hillsbrad Foothills", "Tarren Mill" }

local function G(name) return rawget(_G, name) end

-- Calls a widget's script as a click would.
local function press(b, ...)
	local fn = b and b:GetScript("OnClick")
	if fn then fn(b, ...) return true end
	return false
end

local function findTab(O, name)
	for i, t in ipairs(O.tabs or {}) do if t.name == name then return i, t end end
end

-- The widget of a setting row on a tab (rows and widgets are in the same order).
local function widgetFor(t, key)
	local n = 0
	for _, r in ipairs(t.rows) do
		if r.kind ~= "head" then
			n = n + 1
			if r.key == key then return t.widgets[n], r end
		end
	end
end

-- Every visible text and button of a window, with where it is drawn.
local function visibleParts(win)
	local texts, buttons = {}, {}
	local function walk(f, depth)
		if depth > 12 or not f:IsVisible() then return end
		for _, r in ipairs({ f:GetRegions() }) do
			if r.GetObjectType and r:GetObjectType() == "FontString" and r:IsVisible() then
				local t = r:GetText()
				if t and tostring(t):match("%S") then
					local l, top = r:GetLeft(), r:GetTop()
					if l and top then
						local w = r:GetStringWidth() or 0
						local bw = r:GetWidth() or 0
						if bw > 0 then
							local jh = r:GetJustifyH()
							w = math.min(w, bw)
							if jh == "CENTER" then l = l + (bw - w) / 2 elseif jh == "RIGHT" then l = l + bw - w end
						end
						texts[#texts + 1] = { r = r, owner = f, l = l, t = top, rt = l + w, b = top - (r:GetStringHeight() or 0), text = tostring(t) }
					end
				end
			end
		end
		for _, c in ipairs({ f:GetChildren() }) do
			if c:IsVisible() then
				if c:GetObjectType() == "Button" and c ~= win then
					local l, top, rt, b = c:GetLeft(), c:GetTop(), c:GetRight(), c:GetBottom()
					if l and top then buttons[#buttons + 1] = { f = c, l = l, t = top, rt = rt, b = b } end
				end
				walk(c, depth + 1)
			end
		end
	end
	walk(win, 0)
	return texts, buttons
end

local function overlaps(a, b, slack)
	slack = slack or 1
	return math.min(a.rt, b.rt) - math.max(a.l, b.l) > slack and math.min(a.t, b.t) - math.max(a.b, b.b) > slack
end

local function isInside(child, f)
	local p = child
	while p do
		if p == f then return true end
		p = p.GetParent and p:GetParent() or nil
	end
	return false
end

-- Problems on the window as drawn: parts outside it, texts on texts or on buttons.
local function layoutProblems(win)
	local L, T, R, B = win:GetLeft(), win:GetTop(), win:GetRight(), win:GetBottom()
	local texts, buttons = visibleParts(win)
	local out = {}
	for _, x in ipairs(texts) do
		if x.l < L - 1 or x.rt > R + 1 or x.t > T + 1 or x.b < B - 1 then out[#out + 1] = "outside: " .. x.text:sub(1, 40) end
	end
	for _, x in ipairs(buttons) do
		if x.l < L - 1 or x.rt > R + 1 or x.t > T + 1 or x.b < B - 1 then out[#out + 1] = "button outside" end
	end
	for i = 1, #texts do
		for j = i + 1, #texts do
			if overlaps(texts[i], texts[j]) then out[#out + 1] = ("'%s' on '%s'"):format(texts[i].text:sub(1, 30), texts[j].text:sub(1, 30)) end
		end
		for _, b in ipairs(buttons) do
			if not isInside(texts[i].r, b.f) and overlaps(texts[i], b, 2) then out[#out + 1] = ("'%s' on a button"):format(texts[i].text:sub(1, 30)) end
		end
	end
	return out, #texts
end

---------------------------------------------------------------------------
add({ key = "uifixes", name = "Interface fixes: plate editor, demo mode, option sliders", group = "Setup",
	desc = "Escape closes the plate editor and its sample plates; demo mode keeps unlocked frames unlocked and leaves the editor's samples alone; the wheel over an option slider scrolls the list unless Shift is held.",
	zone = TARREN,
	script = function(e)
		local ME = SIMAPI.ns
		local Pl = ME.Plates
		-- 1. Escape closes the editor, and the sample plates go with it.
		ME.PlateEditor:Open()
		e.wait(0.3)
		e.expect(Pl.testing and G("ClassEverythingPlateTest"):IsShown(), "The plate editor shows sample plates")
		e.key("ESCAPE")
		e.wait(0.3)
		e.expect(not G("ClassEverythingPlateEditor"):IsShown(), "Escape closes the plate editor")
		e.expect(not Pl.testing and not G("ClassEverythingPlateTest"):IsShown(), "Closing with Escape puts the sample plates away")
		Pl:ApplySettings()
		e.wait(0.2)
		e.expect(not G("ClassEverythingPlateTest"):IsShown(), "They stay away when settings are applied again")
		-- 8. Demo mode: frames you had unlocked stay unlocked after it.
		ME:SetLocked(false, true)
		ME.Demo:Start()
		e.wait(0.5)
		ME.Demo:Stop()
		e.expect(ME.db.locked == false, "Demo mode leaves frames unlocked when they were unlocked before")
		ME:SetLocked(true, true)
		ME.Demo:Start()
		e.wait(0.3)
		ME.Demo:Stop()
		e.expect(ME.db.locked == true, "...and locked when they were locked")
		-- 8. Ending demo mode leaves the editor's sample plates showing.
		ME.PlateEditor:Open()
		ME.Demo:Start()
		e.wait(0.5)
		ME.Demo:Stop()
		e.wait(0.2)
		e.expect(G("ClassEverythingPlateEditor"):IsShown() and Pl.testing and G("ClassEverythingPlateTest"):IsShown(), "Ending demo mode keeps the editor's sample plates")
		ME.PlateEditor:Close()
		e.wait(0.2)
		e.expect(not Pl.testing, "Closing the editor ends the samples")
		-- 3 and 4. Option sliders: the wheel scrolls the list unless Shift is held.
		SlashCmdList.CLASSEVERYTHING("")
		e.wait(0.5)
		local O = ME.Options
		local i, t = findTab(O, "Nameplates")
		O:SelectTab(i)
		e.wait(0.2)
		local w = widgetFor(t, "width")
		local s = w and w.slider
		local lo, hi = s:GetMinMaxValues()
		e.expect(lo == 60 and hi == 240, ("Nameplate width slider matches the editor (%s-%s)"):format(tostring(lo), tostring(hi)))
		local hw = widgetFor(t, "height")
		local hlo, hhi = hw.slider:GetMinMaxValues()
		e.expect(hlo == 2 and hhi == 30, ("Nameplate height slider matches the editor (%s-%s)"):format(tostring(hlo), tostring(hhi)))
		local scroll = G("ClassEverythingOptionsScroll")
		local before, top = ME.db.plates.width, scroll:GetVerticalScroll()
		s:GetScript("OnMouseWheel")(s, -1)
		e.wait(0.1)
		e.expect(ME.db.plates.width == before, "The wheel over a slider does not change it")
		e.expect(scroll:GetVerticalScroll() > top, ("...it scrolls the options list instead (%d -> %d)"):format(top, scroll:GetVerticalScroll()))
		SIMHOST_KEYS.shift = true
		s:GetScript("OnMouseWheel")(s, -1)
		SIMHOST_KEYS.shift = false
		e.expect(ME.db.plates.width == before - 2, "Shift + wheel changes the slider by one step")
		w.Set(before)
		-- 7. Searching twice reuses its headings (no new ones each time).
		O:Search("nameplate")
		O:Search("loot")
		O:Search("nameplate")
		e.expect((O.searching or 0) > 3, "Search still finds settings")
		O:Search("")
		local sp = G("SettingsPanel")
		if sp then sp:Hide() end
		e.wait(0.3)
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
	end })

---------------------------------------------------------------------------
add({ key = "uiwelcome", name = "Welcome window fits any amount of news", group = "Setup",
	desc = "Many long changes since the version last seen: the welcome window shrinks its text to fit (never below 10 px), shortens what it lists if it must, and nothing runs off the window or over other text on any page.",
	zone = TARREN,
	script = function(e)
		local ME = SIMAPI.ns
		local Wl = ME.Welcome
		local C = Wl.CHANGES
		local saved = C[ME.version]
		local function long(n)
			local list = {}
			for k = 1, n do
				list[k] = ("Change %d: a long description of something that changed, written out in full the way release notes are, with enough words to wrap over two or three lines of the welcome window at its normal size."):format(k)
			end
			return list
		end
		-- Short news first: the text keeps its normal size.
		C[ME.version] = { "A small fix." }
		Wl.lastSeen = ME.version
		Wl:Open(false)
		e.wait(0.5)
		local win = G("ClassEverythingWelcome")
		local page1
		for _, c in ipairs({ win:GetChildren() }) do if c:IsShown() and c.body then page1 = c end end
		local body = page1 and page1.body
		local _, size = body:GetFont()
		e.expect(body and size >= 12, ("Short news keeps the normal text size (%s px)"):format(tostring(size)))
		-- Lots of long news since an old version.
		C[ME.version] = long(4)
		Wl.lastSeen = "1.28.0"
		Wl:ShowPage(1)
		e.wait(0.3)
		_, size = body:GetFont()
		local level = Wl.whatsNewLevel
		e.expect(size < 12 and size >= 10, ("Long news shrinks the text, but not below 10 px (%s px, detail level %s)"):format(tostring(size), tostring(level)))
		local bt = body:GetText()
		e.expect(bt:find("Also new since you last looked", 1, true) ~= nil and bt:find("earlier versions", 1, true) ~= nil, "Older versions since the last one seen are listed too")
		local probs = layoutProblems(win)
		e.expect(#probs == 0, "What's new fits the window with nothing on top of anything" .. (#probs > 0 and (": " .. probs[1]) or ""))
		-- Much more: it shortens what it shows instead of overflowing.
		C[ME.version] = long(12)
		Wl.lastSeen = "1.10.0"
		Wl:ShowPage(1)
		e.wait(0.3)
		_, size = body:GetFont()
		e.expect(Wl.whatsNewLevel and Wl.whatsNewLevel >= 2 and size >= 10, ("A very long list is shortened (level %s, %s px)"):format(tostring(Wl.whatsNewLevel), tostring(size)))
		probs = layoutProblems(win)
		e.expect(#probs == 0, "Still inside the window with no overlaps" .. (#probs > 0 and (": " .. probs[1]) or ""))
		-- Every page.
		local bad, n = {}, Wl:PageCount()
		for pg = 1, n do
			Wl:ShowPage(pg)
			e.wait(0.2)
			local list, count = layoutProblems(win)
			if #list > 0 then bad[#bad + 1] = ("page %d: %s"):format(pg, list[1]) end
			if count == 0 then bad[#bad + 1] = ("page %d: no text"):format(pg) end
		end
		e.expect(#bad == 0, ("All %d pages fit the window with nothing overlapping"):format(n) .. (#bad > 0 and (" - " .. bad[1]) or ""))
		-- The full changelog.
		Wl:ShowChanges()
		e.wait(0.3)
		local ch = G("ClassEverythingChanges")
		e.expect(ch and ch:IsShown(), "Full changelog window opens")
		ch:Hide()
		SlashCmdList.CLASSEVERYTHING("changes")
		e.expect(ch:IsShown(), "/mage changes opens it too")
		ch:Hide()
		-- End on the shortened what's new page, for the screenshot.
		Wl:ShowPage(1)
		e.wait(0.2)
		C[ME.version] = saved
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
	end })

---------------------------------------------------------------------------
add({ key = "uitools", name = "Hide everything, confirm and undo, profiles, bindings, layout tools", group = "Setup",
	desc = "Hide everything and back; resets ask first and can be undone; profiles export and import; the new key bindings; arrow-key nudging, grid snapping and the global scale while unlocked.",
	zone = TARREN,
	script = function(e)
		local ME = SIMAPI.ns
		local T = ME.Tools
		local hud = G("ClassEverythingHUD")
		local xp = G("ClassEverythingXPBar")
		e.wait(0.5)
		-- A. Hide everything.
		local hudShown = hud:IsShown()
		SlashCmdList.CLASSEVERYTHING("hide")
		e.wait(0.3)
		e.expect(ME.hiddenAll and not hud:IsShown() and not xp:IsShown(), "/mage hide hides the HUD and the XP bar")
		local mm = G("ClassEverythingMinimapButton")
		e.expect(not (mm and mm:IsShown()), "...and the minimap button")
		hud:Show()
		e.expect(not hud:IsShown(), "A part that tries to show while hidden stays hidden")
		ME.Hub:ApplySettings()
		ClassEverything_Bind("hide")
		e.wait(0.3)
		e.expect(not ME.hiddenAll and xp:IsShown() and hud:IsShown() == hudShown, "The key binding brings everything back")
		e.expect(mm == nil or mm:IsShown(), "...the minimap button too")
		-- In a fight: secure buttons wait until it ends.
		local mob = SC.spawn("lion", { dist = 20, angle = 0.1 })
		e.target(mob)
		W.aggro(mob)
		e.wait(1)
		local sheep = G("MageEverythingSheep")
		local sheepShown = sheep and sheep:IsShown()
		T:SetHidden(true)
		e.wait(0.2)
		e.expect(not xp:IsShown(), "In a fight, ordinary parts hide at once")
		e.expect(not sheepShown or sheep:IsShown(), "...secure buttons are left alone until the fight ends")
		e.fight(mob, { "Fire Blast", "Frostbolt", "Fireball" })
		e.wait(2)
		e.expect(not (sheep and sheep:IsShown()), "After the fight the secure buttons are hidden too")
		T:SetHidden(false)
		e.wait(0.3)
		e.expect(xp:IsShown(), "Shown again")
		-- B. Resets ask first, and can be undone.
		SlashCmdList.CLASSEVERYTHING("")
		e.wait(0.5)
		local O = ME.Options
		O:SelectTab((findTab(O, "Chores")))
		ME.db.chores.bagWarnAt = 9
		O:ConfirmResetTab()
		local box = G("ClassEverythingConfirm")
		e.expect(box and box:IsShown() and ME.db.chores.bagWarnAt == 9, "Reset this tab asks first and changes nothing yet")
		press(box.yes)
		e.expect(ME.db.chores.bagWarnAt == 2, "Yes resets the tab")
		press(box.yes)
		e.expect(ME.db.chores.bagWarnAt == 9, "Undo puts the old value back")
		ME.db.chores.bagWarnAt = 2
		O:SelectTab((findTab(O, "Nameplates")))
		ME.db.plates.hostileColor = { 0, 0, 1 }
		O:ConfirmResetTab()
		press(box.yes)
		local c = ME.db.plates.hostileColor
		e.expect(math.abs(c[1] - 0.72) < 0.01 and c[3] < 0.5, "Reset this tab resets the plate colours too")
		box:Hide()
		ME.db.plates.neutralColor = { 0, 1, 0 }
		ME.PlateEditor:Open()
		ME.PlateEditor:ResetColors()
		press(box.yes)
		e.expect(math.abs(ME.db.plates.neutralColor[1] - 0.9) < 0.01, "The plate editor resets colours (after asking)")
		SlashCmdList.CLASSEVERYTHING("undo")
		e.expect(ME.db.plates.neutralColor[2] == 1, "/mage undo brings them back")
		ME.db.plates.neutralColor = { 0.9, 0.75, 0.15 }
		ME.PlateEditor:Close()
		box:Hide()
		O:Profile("reset")
		e.expect(box:IsShown() and ME.root.profiles[ME.profileName] == ME.db, "Profile reset asks first")
		box:Hide()
		-- C. Profiles: export and import.
		local Pr = ME.Profiles
		local text = Pr:Export()
		e.expect(text:find("^ClassEverything1:") ~= nil, "Export gives copyable text")
		local back = Pr.Parse(text:sub(#"ClassEverything1:" + 1))
		e.expect(type(back) == "table" and back.hud and back.hud.scale == ME.db.hud.scale, "The text reads back to the same settings")
		local was = ME.db.hud.scale
		ME.db.hud.scale = 1.7
		local undo = Pr:Import(text)
		e.expect(undo and ME.db.hud.scale == was, "Importing puts the exported settings back")
		undo()
		e.expect(ME.db.hud.scale == 1.7, "...and Undo returns to what was there")
		ME.db.hud.scale = was
		local u2, skipped = Pr:Import('ClassEverything1:{hud={scale="big",showQueue=false},bogus=1,pos={hud={"CENTER","CENTER",5,6}}}')
		e.expect(u2 and ME.db.hud.scale == was and ME.db.hud.showQueue == false and skipped == 2, ("Import takes only known settings of the right type (%s left out)"):format(tostring(skipped)))
		u2()
		local bad, why = Pr:Import("ClassEverything1:{hud=os.exit()}")
		e.expect(bad == nil and why, "Text with code in it is refused: " .. tostring(why))
		e.expect(Pr:Import("hello") == nil, "Text that is not settings is refused")
		local ok = Pr:Create("Spare", true)
		e.expect(ok and ME.root.profiles.Spare, "A new profile can be created")
		local d = Pr:Delete("Spare")
		e.expect(d and not ME.root.profiles.Spare, "...and deleted")
		d()
		e.expect(ME.root.profiles.Spare, "...and the delete undone")
		Pr:Delete("Spare")
		e.expect(Pr:Delete(ME.profileName) == nil, "This character's own profile cannot be deleted")
		O:ShowProfiles()
		e.wait(0.3)
		e.expect(O.onProfiles, "The Profiles page opens")
		O:SelectTab(1)
		local sp = G("SettingsPanel")
		if sp then sp:Hide() end
		-- D. Key bindings.
		for _, k in ipairs({ "DEMO", "FOCUS", "ROUTES", "FARM", "ERRORS", "DIAG", "HIDE" }) do
			e.expect(type(G("BINDING_NAME_MAGEEVERYTHING_" .. k)) == "string", "Key binding: " .. k)
		end
		ClassEverything_Bind("demo")
		e.expect(ME.demo, "The demo key binding starts demo mode")
		ClassEverything_Bind("demo")
		e.expect(not ME.demo, "...and stops it")
		local f0 = ME.db.routes.focus ~= false
		ClassEverything_Bind("focus")
		e.expect((ME.db.routes.focus ~= false) ~= f0, "The focus mode key binding toggles it")
		ClassEverything_Bind("focus")
		ClassEverything_Bind("errors")
		local copy = G("ClassEverythingCopy")
		e.expect(copy and copy:IsShown(), "The error log key binding opens the log")
		copy:Hide()
		-- E. Layout tools while unlocked.
		ME:SetLocked(false, true)
		e.wait(0.2)
		local h = hud.meHandle
		UI.Fire(h, "OnEnter")
		e.expect(UI.state[h].keyboard == true, "Over an unlocked part the arrow keys are taken")
		UI.NewPass()
		local l0, b0 = hud:GetLeft(), hud:GetBottom()
		UI.Fire(h, "OnKeyDown", "LEFT"); UI.NewPass()
		e.expect(math.abs(hud:GetLeft() - (l0 - 1)) < 0.01, ("Left arrow nudges it 1 px (%s -> %s)"):format(tostring(l0), tostring(hud:GetLeft())))
		SIMHOST_KEYS.shift = true
		UI.Fire(h, "OnKeyDown", "UP"); UI.NewPass()
		SIMHOST_KEYS.shift = false
		e.expect(math.abs(hud:GetBottom() - (b0 + 10)) < 0.01, "Shift + Up nudges it 10 px")
		UI.Fire(h, "OnKeyDown", "W"); UI.NewPass()
		e.expect(math.abs(hud:GetLeft() - (l0 - 1)) < 0.01, "Other keys (W) do nothing to it and go on to the game")
		UI.Fire(h, "OnLeave")
		e.expect(not UI.state[h].keyboard, "Moving the mouse off it gives the keyboard back")
		ME.db.layout.grid = true
		UI.mouseX, UI.mouseY = 700, 400
		UI.Fire(h, "OnDragStart")
		UI.mouseX, UI.mouseY = 713, 407
		e.wait(0.1)
		UI.Fire(h, "OnDragStop"); UI.NewPass()
		local ui = UIParent:GetEffectiveScale()
		local g = 8 * ui / hud:GetEffectiveScale()
		local function onGrid(v) return math.abs(v / g - math.floor(v / g + 0.5)) < 0.01 end
		e.expect(onGrid(hud:GetLeft()) and onGrid(hud:GetBottom()), ("With snapping on, a dragged part lands on the 8 px grid (%.1f, %.1f)"):format(hud:GetLeft(), hud:GetBottom()))
		ME.db.layout.grid = false
		ME.db.pos.hud = nil
		ME:ResetPositions()
		local s0 = hud:GetScale()
		ME.db.layout.scale = 1.5
		T:ApplySettings(); UI.NewPass()
		e.expect(math.abs(hud:GetScale() - s0 * 1.5) < 0.01, ("The global scale multiplies a part's own (%.2f -> %.2f)"):format(s0, hud:GetScale()))
		ME.HUD:ApplySettings(); UI.NewPass()
		e.expect(math.abs(hud:GetScale() - s0 * 1.5) < 0.01, "...and stays when the part sets its own scale again")
		ME.db.layout.scale = 1
		T:ApplySettings(); UI.NewPass()
		e.expect(math.abs(hud:GetScale() - s0) < 0.01, "Back to 1")
		ME:SetLocked(true, true)
		e.wait(0.3)
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
	end })

---------------------------------------------------------------------------
add({ key = "uiaddons", name = "Add-ons tab: recommended add-ons and which you have", group = "Setup",
	desc = "The Add-ons tab lists the add-ons that power parts of Class Everything, grouped by what they help with, with a green tick for each one installed and on, yellow for installed but turned off, and grey for not installed. /mage addons opens it; Copy missing list names the ones you lack.",
	zone = TARREN,
	script = function(e)
		local ME = SIMAPI.ns
		local P = ME.Providers
		-- Installed: Auctionator (a coloured title), Questie, GatherMate2 on;
		-- its data loads when needed; Pawn turned off; DBM by its folder name.
		W.addons.Auctionator = true
		W.addonTitles.Auctionator = "|cff00ccffAuctionator|r"
		W.addons.Questie = true
		W.addons.GatherMate2 = true
		W.addons["DBM-Core"] = true
		W.addonTitles["DBM-Core"] = "|cffffe00a<|r|cffff7d0aDBM|r|cffffe00a>|r |cff69ccf0Core|r"
		W.addonsInstalled.GatherMate2_Data = "demand"
		W.addonsInstalled.Pawn = "off"
		local groups, found, total = P:Recommended()
		local by = {}
		for _, g in ipairs(groups) do
			by[g.group] = g
			for _, x in ipairs(g.list) do by[x.name] = x.state end
		end
		e.expect(by.Auctionator == "on", "Auctionator found by its coloured title: " .. tostring(by.Auctionator))
		e.expect(by.Questie == "on" and by.GatherMate2 == "on", "Questie and GatherMate2 are on")
		e.expect(by.GatherMate2_Data == "demand", "GatherMate2_Data loads when needed: " .. tostring(by.GatherMate2_Data))
		e.expect(by.Pawn == "off", "Pawn is installed but turned off: " .. tostring(by.Pawn))
		e.expect(by["Deadly Boss Mods"] == "on", "Deadly Boss Mods found by its folder DBM-Core")
		e.expect(by.TomTom == "missing" and by.Syndicator == "missing", "TomTom and Syndicator are not installed")
		e.expect(by["Auction prices"].have == 2, "Auctionator and the TradeSkillMaster the sim has cover the auction prices group")
		e.expect(found == 5 and total >= 12, ("You have 5 of the recommended ones (%s of %s)"):format(tostring(found), tostring(total)))
		local miss = P:MissingText()
		e.expect(miss:find("TomTom", 1, true) and miss:find("Syndicator", 1, true), "The missing list names TomTom and Syndicator")
		e.expect(not miss:find("Auctionator", 1, true) and not miss:find("TradeSkillMaster", 1, true), "...and leaves out the covered auction prices group")
		e.expect(not miss:find("Pawn", 1, true), "...and Pawn, which is installed (only turned off)")
		-- /mage addons opens the tab.
		SlashCmdList.CLASSEVERYTHING("addons")
		e.wait(0.5)
		local O = ME.Options
		local i, t = findTab(O, "Add-ons")
		e.expect(i ~= nil, "There is an Add-ons tab")
		local w
		for _, x in ipairs(t and t.widgets or {}) do if x.summary then w = x end end
		e.expect(w and w:IsVisible(), "/mage addons opens the options on the Add-ons tab")
		e.expect(w and w.summary:GetText():find("5", 1, true) ~= nil, "The tab says how many you have: " .. tostring(w and w.summary:GetText()))
		local shown = {}
		for _, r in ipairs(w and w.lines or {}) do if r:IsShown() then shown[r.name:GetText()] = r end end
		local a, tt = shown.Auctionator, shown.TomTom
		e.expect(a and a.icon:GetTexture():find("Ready", 1, true) and a.state:GetText():find("Installed", 1, true), "Auctionator has a green tick")
		e.expect(tt and tt.icon:GetTexture():find("NotReady", 1, true) and tt.state:GetText():find("Not installed", 1, true), "TomTom is marked not installed")
		local pw = shown.Pawn
		e.expect(pw and pw.icon:GetTexture():find("Waiting", 1, true) and pw.state:GetText():find("turned off", 1, true), "Pawn is marked installed but turned off")
		-- Nothing on the tab sits on top of anything else.
		local probs = {}
		for _, p in ipairs((layoutProblems(w))) do if not p:find("^outside") then probs[#probs + 1] = p end end
		e.expect(#probs == 0, "No text sits on other text or a button: " .. table.concat(probs, "; "))
		-- The tab has no settings, so Reset this tab only says so.
		O:ConfirmResetTab()
		e.wait(0.2)
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
	end })

add({ key = "perfpanel", name = "Performance panel: frame time, busiest add-ons, this add-on's slowest parts", group = "Setup",
	desc = "/mage perf opens a live panel: frame rate, a 30 second graph of the slowest frame in each half second, add-on memory, the busiest add-ons from the game's profiler with their slow-frame counts, this add-on's slowest parts and the last freeze. Memory per add-on is measured only on a click. The add-ons with the worst peaks go in the session log at logout.",
	zone = TARREN,
	setup = function(e)
		W.addons.Questie, W.addons.GatherMate2, W.addons.TradeSkillMaster = true, true, true
		W.addonCPU.Questie = { recent = 1.8, peak = 240, over50 = 6, over100 = 3 }
		W.addonCPU.GatherMate2 = { recent = 0.6, peak = 35, over50 = 0, over100 = 0 }
		W.addonCPU.TradeSkillMaster = { recent = 0.9, peak = 120, over50 = 2, over100 = 1 }
		W.addonMemKB.Questie, W.addonMemKB.TradeSkillMaster = 61000, 23000
	end,
	script = function(e)
		local ME = SIMAPI.ns
		local PM = ME.PerfMonitor
		local perf = ME.perf
		perf.quietUntil = 0
		-- A 300 ms freeze, 50 ms of it this add-on's code, so the panel has one to show.
		local frameTick = perf.frame:GetScript("OnUpdate")
		frameTick(perf.frame, 0.016)
		W.addonCPU.Questie.last = 240
		ME.Timed("stall test", function() W.now = W.now + 0.05 end)()
		W.now = W.now + 0.25
		frameTick(perf.frame, 0.3)
		W.addonCPU.Questie.last = 0
		SlashCmdList.CLASSEVERYTHING("perf")
		e.expect(PM:Shown(), "/mage perf opens the panel")
		local f = ClassEverythingPerf
		-- Frames: mostly smooth, one of 180 ms.
		local tick = f:GetScript("OnUpdate")
		for i = 1, 40 do tick(f, i == 20 and 0.18 or 0.016) end
		local fps = f.fps:GetText() or ""
		e.expect(fps:find("%d+ fps") and fps:find("add%-ons [%d%.]+ ms"), "The top line has the frame rate and the add-ons' share (" .. fps .. ")")
		local red = 0
		for _, bar in ipairs(f.frameGraph.bars) do if bar:GetHeight() > 30 then red = red + 1 end end
		e.expect(red == 1, ("The 180 ms frame stands out as one tall bar (%d)"):format(red))
		local r1, r2 = PM.rows[1], PM.rows[2]
		e.expect(r1.name:GetText() == "Questie" and r2.name:GetText() == "TradeSkillMaster",
			("Busiest add-ons first (%s, %s)"):format(tostring(r1.name:GetText()), tostring(r2.name:GetText())))
		e.expect((r1.vals:GetText() or ""):find("240%.0%s+6%s+3"), "Peak and slow-frame counts shown (" .. tostring(r1.vals:GetText()) .. ")")
		e.expect(PM.own[1].name:IsShown() and (PM.own[1].name:GetText() or "") ~= "", "This add-on's slowest part is listed (" .. tostring(PM.own[1].name:GetText()) .. ")")
		local fr = f.freeze:GetText() or ""
		e.expect(fr:find("Last: 3%d%d ms") and fr:find("ran 5%d ms of it"), "The last freeze and this add-on's share (" .. fr .. ")")
		-- Memory only on a click.
		e.expect(W.memoryMeasured == nil, "Memory per add-on is not measured until asked")
		f.measure:Click()
		e.expect(W.memoryMeasured == 1, "Measure memory asks the game once")
		local mem = f.memResult:GetText() or ""
		e.expect(mem:find("Questie 59%.6 MB") and mem:find("ClassEverything|r 2%.5 MB"), "Memory per add-on, biggest first (" .. mem .. ")")
		e.wait(0.5)
		-- With the profiler off, the panel says so instead of showing rows.
		W.profilerOn = false
		PM:Update()
		e.expect(f.noProfiler:IsShown() and not r1.name:IsShown(), "Without the game's profiler the panel explains why the list is empty")
		W.profilerOn = true
		PM:Update()
		-- Closing stops all work; logout writes who froze the game.
		SlashCmdList.CLASSEVERYTHING("perf")
		e.expect(not PM:Shown(), "/mage perf again closes it")
		W.fire("PLAYER_LOGOUT")
		local log = table.concat(ME.root.session or {}, "\n")
		e.expect(log:find("PERF%s+add%-ons with slow frames since login %(game profiler%): Questie %(over 50 ms 6x, over 100 ms 3x%), TradeSkillMaster %(over 50 ms 2x"),
			"Logout writes the add-ons with the most slow frames to the session log")
		e.expect(log:find("PERF%s+game freezes over 150 ms"), "and this add-on's own timings")
		SlashCmdList.CLASSEVERYTHING("perf")
		-- The trainer reminder asks What's Training? (slow to answer) only when pointed at.
		local asked = 0
		rawset(_G, "WT_API", { Status = { AVAILABLE = 1, NEXTLEVEL = 2 }, IsReady = function() return true end,
			GetSpells = function()
				asked = asked + 1
				return { { name = "Frostbolt", subText = "Rank 5", level = 24, cost = 4500, status = 1 } }
			end })
		local realMissing = ME.Training.Missing
		local missingList = { { name = "Frostbolt", rank = 5, level = 24, isNew = false, ranks = 11 } }
		ME.Training.Missing = function() return missingList end
		ME.db.reminders.trainer = true
		for _ = 1, 5 do ME.Reminders:Update() end
		local trainer
		for i = 1, 24 do
			local b = rawget(_G, "ClassEverythingReminder" .. i)
			if b and b:IsShown() and (b.label:GetText() or ""):find("^Trainer") then trainer = b end
		end
		e.expect(trainer ~= nil, "The trainer reminder shows")
		e.expect(asked == 0, ("Refreshing the reminder row does not ask What's Training? (%d)"):format(asked))
		if trainer then
			trainer:GetScript("OnEnter")(trainer)
			trainer:GetScript("OnLeave")(trainer)
			e.expect(asked == 1, ("Pointing at it asks once (%d)"):format(asked))
			trainer:GetScript("OnEnter")(trainer); trainer:GetScript("OnLeave")(trainer)
			e.expect(asked == 1, "and the answer is kept")
		end
		local places = ME.perf.places
		e.expect(places["reminders: trainer"] and places["reminders: buffs"], "Each part of the reminder check is timed")
		rawset(_G, "WT_API", nil)
		ME.Training.Missing = realMissing
		-- The full report: copy window, and saved at logout.
		ME.root.session[#ME.root.session + 1] = string.rep("x", 200000) -- a big saved part to rank first
		SlashCmdList.CLASSEVERYTHING("perf copy")
		local copy = ClassEverythingCopy
		local report = copy and copy:IsShown() and copy.edit:GetText() or ""
		e.expect(report:find("performance report") and report:find("== Every add%-on"), "/mage perf copy opens the full report to copy")
		e.expect(report:find("\nQuestie%s+1%.80%s+240%.0%s+6%s+3"), "with every add-on's times")
		local causes = report:match("== Most likely causes in Class Everything ==\n(.-)\n\n") or ""
		e.expect(causes:find("frames over 50 ms") and causes:find("\nstall test%s+1%s+1%s+50%.0"),
			"The report starts with this add-on's parts ranked by slow runs (" .. causes:sub(1, 300) .. ")")
		e.expect(report:find("most garbage made") ~= nil or not ME.perf.measuresGarbage, "and the parts that make the most garbage")
		e.expect(report:find("clean%-ups seen") and report:find("full collections asked for by add%-ons"), "and what garbage collection did")
		e.expect(report:find("add%-ons in that frame %(game profiler%): Questie 240 ms"), "Each freeze names the add-on that ran in that frame")
		e.expect(report:find("since login: %d+ frames over 50 ms"), "Slow-frame counts are for this login, not since the game started")
		e.expect(report:find("last %d+ game freezes") and report:find("ours%s+50 ms%s+memory%s+[%+%-][%d%.]+ MB[^\n]-stall test"), "the freezes, newest first, with this add-on's part")
		e.expect(report:find("saved data") and report:find("\nsession%s+%d+ KB"), "and which saved data is biggest")
		local firstSaved = report:match("all saved data: %d+ KB\n(%S+)")
		e.expect(firstSaved == "session", "Biggest saved part listed first (" .. tostring(firstSaved) .. ")")
		copy:Hide()
		ME.root.session[#ME.root.session] = nil
		ME.root.perfReport = nil
		W.fire("PLAYER_LOGOUT")
		e.expect(type(ME.root.perfReport) == "string" and ME.root.perfReport:find("performance report"), "A report is saved at logout")
		-- Garbage fixes: action bar scans and buff checks reuse their answers.
		local TI = rawget(_G, "C_TooltipInfo")
		local origTip, tips = TI.GetAction, 0
		TI.GetAction = function(...) tips = tips + 1 return origTip(...) end
		ME.ForgetActionSlots()
		for slot = 1, 72 do ME.ActionName(slot) end
		local first = tips
		for slot = 1, 72 do ME.ActionName(slot) end
		e.expect(first > 0 and tips == first, ("Scanning the bars again asks for no action tooltips (%d, then %d)"):format(first, tips - first))
		W.fire("ACTIONBAR_SLOT_CHANGED", 1)
		for slot = 1, 72 do ME.ActionName(slot) end
		e.expect(tips - first <= 1, ("A changed slot is asked again, and only that one (%d)"):format(tips - first))
		TI.GetAction = origTip
		local UA = rawget(_G, "C_UnitAuras")
		local origAura, auras = UA.GetAuraDataByIndex, 0
		UA.GetAuraDataByIndex = function(...) auras = auras + 1 return origAura(...) end
		ME.ForgetBuffs()
		ME.HasBuff("Combustion")
		local walk = auras
		for _ = 1, 20 do ME.HasBuff("Combustion") end
		e.expect(auras == walk, ("Asking again for a missing buff does not walk the buffs again (%d, then %d)"):format(walk, auras - walk))
		W.fire("UNIT_AURA", "player")
		ME.HasBuff("Combustion")
		e.expect(auras > walk or walk == 0, "After an aura change it is asked again")
		UA.GetAuraDataByIndex = origAura
	end })

add({ key = "perfspike", name = "Lag tracker: slow calls and game freezes are logged", group = "Setup",
	desc = "Every event handler, timer and frame update of the add-on is timed. A call slower than 30 ms goes in the session log by name, a game freeze is logged with how much of it was the add-on's own code, and /mage perf lists the slowest parts.",
	zone = TARREN,
	script = function(e)
		local ME = SIMAPI.ns
		local perf = ME.perf
		e.expect(perf ~= nil and next(perf.places) ~= nil, "Timings are being collected")
		perf.quietUntil = 0
		local spikes0, freezes0 = perf.spikes, perf.hitches
		-- A handler that takes 60 ms (game time stands in for the clock here).
		ME:On("PLAYER_FLAGS_CHANGED", function() W.now = W.now + 0.06 end)
		W.fire("PLAYER_FLAGS_CHANGED", "player")
		e.wait(0.2)
		e.expect(perf.spikes > spikes0, "A 60 ms handler counts as a slow call")
		-- Add-on code that stalls the game for 400 ms between two frames.
		local frameTick = perf.frame:GetScript("OnUpdate")
		frameTick(perf.frame, 0.016)
		ME.Timed("stall test", function() W.now = W.now + 0.4 end)()
		frameTick(perf.frame, 0.4)
		e.expect(perf.hitches > freezes0 and perf.oursHitches > 0, "A 400 ms stall in add-on code counts as a freeze caused by the add-on")
		-- A freeze with none of our code in it is counted as someone else's.
		local ours0 = perf.oursHitches
		frameTick(perf.frame, 0.016)
		W.now = W.now + 0.3
		frameTick(perf.frame, 0.3)
		e.expect(perf.hitches > freezes0 + 1 and perf.oursHitches == ours0, "A 300 ms freeze outside the add-on is not put on the add-on")
		local log = table.concat(ME.root.session or {}, "\n")
		e.expect(log:find("SPIKE%s+PLAYER_FLAGS_CHANGED") ~= nil, "The session log names the slow handler")
		e.expect(log:find("FREEZE%s+game paused 4%d%d ms; Class Everything code ran 4%d%d ms") ~= nil, "The session log has the freeze and the add-on's share")
		local report = table.concat(ME.PerfReport(6), "\n")
		e.expect(report:find("game freezes over 150 ms: %d+") and report:find("slowest single calls: stall test"),
			"/mage perf lists the freezes and the slowest call first")
	end })

---------------------------------------------------------------------------
-- Windows over windows: the one you opened or clicked last is in front,
-- children and all, and every window drags by its body.
add({ key = "uiwindows", name = "Windows: the last one opened or clicked is in front, and every window drags", group = "Setup",
	desc = "Graphs opened from the loot window sits fully in front of it (no loot rows or tabs show through); clicking the loot window brings it back in front; the Graphs window drags by its body and keeps the spot.",
	zone = TARREN,
	script = function(e)
		local ME = SIMAPI.ns
		local function mouse(x, y) SIMAPI.MouseMove(x, UI.H - y) end
		local function centre(f) local r = UI.Rect(f) return (r[1] + r[3]) / 2, (r[2] + r[4]) / 2 end
		-- Draw order as the game uses it: strata, level, then the rest.
		local function before(a, b)
			local a1, a2, a3, a4 = UI.sortKey(UI.state[a])
			local b1, b2, b3, b4 = UI.sortKey(UI.state[b])
			if a1 ~= b1 then return a1 < b1 end
			if a2 ~= b2 then return a2 < b2 end
			if a3 ~= b3 then return a3 < b3 end
			return a4 < b4
		end
		-- Every shown part of `win` (frames, all levels down) draws below `top`.
		local function allBelow(win, top)
			local bad = 0
			local function walk(f)
				if f:IsShown() and f:GetFrameStrata() == top:GetFrameStrata() and not before(f, top) then bad = bad + 1 end
				for _, c in ipairs({ f:GetChildren() }) do walk(c) end
			end
			walk(win)
			return bad
		end
		ME.LootWindow:Toggle(2)
		local loot = G("ClassEverythingLootWindow")
		e.expect(loot and loot:IsShown(), "The loot window is open")
		e.wait(0.3)
		-- Open Graphs with the loot window's own button, as you would.
		local gx, gy = centre(loot.graphsBtn)
		mouse(gx, gy) SIMAPI.MouseDown("LeftButton") SIMAPI.MouseUp("LeftButton")
		e.wait(0.5)
		local stats = G("ClassEverythingStats")
		e.expect(stats and stats:IsShown(), "Graphs opens from the loot window")
		if not stats then return end
		local n = allBelow(loot, stats)
		e.expect(n == 0, ("Nothing of the loot window draws over Graphs (%d parts did)"):format(n))
		local sx, sy = centre(stats)
		local hit = UI.hitTest(sx, sy)
		local p, onStats = hit, false
		while p do if p == stats then onStats = true break end p = p:GetParent() end
		e.expect(onStats, "A click on Graphs lands on Graphs, not on the window behind it")
		-- Click the loot window where Graphs does not cover it: it comes back in front.
		local lr, sr = UI.Rect(loot), UI.Rect(stats)
		local cx = lr[1] + 12 < sr[1] and lr[1] + 12 or lr[3] - 12
		mouse(cx, lr[4] - 10) SIMAPI.MouseDown("LeftButton") SIMAPI.MouseUp("LeftButton")
		e.wait(0.2)
		n = allBelow(stats, loot)
		e.expect(n == 0, ("Clicking the loot window brings it in front (%d parts of Graphs still over it)"):format(n))
		-- Drag Graphs by its header.
		sr = UI.Rect(stats)
		local x0, y0 = sr[1] + 200, sr[4] - 8
		mouse(x0, y0) SIMAPI.MouseDown("LeftButton")
		mouse(x0 + 10, y0 - 5) mouse(x0 + 80, y0 - 40) SIMAPI.MouseUp("LeftButton")
		e.wait(0.2)
		local nr = UI.Rect(stats)
		-- (the window follows from where the drag began: 10, 5 in)
		e.expect(math.abs(nr[1] - sr[1] - 70) < 2 and math.abs(nr[4] - sr[4] + 35) < 2, ("Graphs drags by its header (moved %.0f, %.0f)"):format(nr[1] - sr[1], nr[4] - sr[4]))
		e.expect(ME.db.pos.stats ~= nil, "...and keeps the spot")
		e.expect(ME.Errors:Count() == 0, "No errors (" .. ME.Errors:Count() .. ")")
	end })
