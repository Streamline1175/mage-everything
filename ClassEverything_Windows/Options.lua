-- ClassEverything: settings panel, slash commands, diagnostics.
local ME = ClassEverything local ADDON = ME.name
local Options = ME:NewModule("Options")

local category

local function apply()
	for _, m in ipairs(ME.modules) do
		if m.ApplySettings then pcall(m.ApplySettings, m) end
	end
	if ME.HUD and ME.HUD.BuildCurves then ME.HUD:BuildCurves() end
	if ME.Reminders then ME.Reminders:Update() end
	if ME.Cooldowns then ME.Cooldowns:Layout() end
	if ME.Heals then ME.Heals:ApplySettings() end
end

---------------------------------------------------------------------------
-- What goes on each tab. A row is a heading, a tick box, a slider, a list
-- to pick from, or a button.
---------------------------------------------------------------------------
local function define()
	local tabs, cur = {}, nil
	-- What only one class can use is left out for the others: only(false) drops
	-- the rows (and tabs) that follow, up to only(true).
	local MAGE, GATHERS = ME.isMage and true or false, ME:HasPart("Gathering")
	local on = true
	local function only(yes) on = yes and true or false end
	local function add(row) if on then cur.rows[#cur.rows + 1] = row end end
	local function tab(name)
		cur = { name = name, rows = {}, widgets = {} }
		if on then tabs[#tabs + 1] = cur end
	end
	local function head(text) add({ kind = "head", label = text }) end
	local function check(tbl, key, label, tip)
		assert(tbl[key] ~= nil, "setting missing: " .. tostring(key))
		add({ kind = "check", tbl = tbl, key = key, label = label, tip = tip })
	end
	local function slider(tbl, key, label, tip, min, max, step, fmt)
		assert(tbl[key] ~= nil, "setting missing: " .. tostring(key))
		add({ kind = "slider", tbl = tbl, key = key, label = label, tip = tip, min = min, max = max, step = step, fmt = fmt or "%s" })
	end
	local function dropdown(tbl, key, label, values, tip)
		assert(tbl[key] ~= nil, "setting missing: " .. tostring(key))
		add({ kind = "dropdown", tbl = tbl, key = key, label = label, tip = tip, values = values })
	end
	local function button(label, tip, fn) add({ kind = "button", label = label, tip = tip, fn = fn }) end
	-- A full-width block drawn by build(parent, row) (profiles, add-on overlaps).
	local function custom(label, build) add({ kind = "custom", wide = true, label = label, build = build }) end
	-- Settings with no row of their own that "Reset this tab" also resets.
	local function extra(tbl, key) if not on then return end cur.extra = cur.extra or {}; cur.extra[#cur.extra + 1] = { tbl = tbl, key = key } end

	local db = ME.db

	local kit = ME.Fight and ME.Fight.kit
	local FIGHTS = MAGE or kit ~= nil -- a class part with suggestions is there
	local HEALER = kit ~= nil and kit.heals ~= nil
	local FIRST = FIGHTS and "HUD" or "Layout"
	tab(FIRST)
	only(FIGHTS)
	check(db.hud, "enabled", "Next-spell HUD", "Show the spell suggestion display.")
	check(db.hud, "showQueue", "Show the next two spells", "Smaller icons to the right of the main suggestion.")
	check(db.hud, "showReason", "Show the reason text", "A short explanation under the main icon.")
	check(db.hud, "showKeybind", "Show keybinds on icons", "Print the key that casts the suggested spell.")
	check(db.hud, "showBars", MAGE and "Show health and mana bars" or "Show health and power bars", "Thin bars under the HUD.")
	check(db.hud, "showRing", "Animated rune ring", "Rotating ring behind the main icon.")
	check(db.hud, "onlyWithTarget", "Only with an enemy targeted",
		"Off: with nothing targeted the HUD still suggests buffs before a pull, and spells that need no target when enemies are right next to you.")
	slider(db.hud, "scale", "HUD scale", nil, 0.6, 2, 0.05, "%.2f")
	slider(db.hud, "alphaOOC", "HUD opacity out of combat", nil, 0, 1, 0.05, "%.2f")
	only(kit ~= nil and kit.combo ~= nil)
	check(db.hud, "combo", "Show combo points", "Five marks under the bars.")
	only(kit ~= nil and kit.badge ~= nil)
	check(db.hud, "badge", "Badge for spare rage or low mana",
		"An icon left of the main one: what to spend extra rage on, or what brings mana back. The game shows it from the amount itself, which addons cannot read in a fight.")
	only(MAGE)
	check(db.hud, "gameProcs", "Procs drawn by the game (exact stacks in combat)",
		"Fingers of Frost, Heating Up, Missile Barrage, Clearcasting, Arcane Blast stacks and Winter's Chill, drawn by the game's own aura display, so they are exact even while the game hides buffs from addons.")
	only(FIGHTS)
	head("Rotation")
	only(MAGE or ME.class == "PRIEST" or ME.class == "WARLOCK")
	check(db.hud, "useWand", "Suggest the wand when out of mana", "Falls back to Shoot when the filler is unaffordable.")
	only(MAGE)
	check(db.hud, "frostInstant", "Frost: use Fire Blast / Ice Lance between Frost Novas",
		"They share a cooldown. On: spent as instant damage whenever Frost Nova is on cooldown. Off: saved strictly for frozen targets.")
	check(db.hud, "fireballFiller", "Fire: Fireball filler instead of Frostfire Bolt",
		"Frostfire Bolt is the default filler once learned. Deep Fire builds may prefer Fireball.")
	only(FIGHTS)
	check(db.hud, "useBlizzardAssist", "Prefer Blizzard's assistant when offered",
		"Uses the game's own rotation assistant if this client provides one. WoW Forever currently does not.")
	slider(db.hud, "aoeThreshold", "Enemies for AoE", "Switch to area spells at this many enemies in combat.", 2, 6, 1, "%d")
	head("Cooldown row")
	check(db.cooldowns, "enabled", "Cooldown row", MAGE and "Icons for your main cooldowns, and your mana gems: how many you carry and their shared cooldown." or "Icons for your main cooldowns.")
	slider(db.cooldowns, "scale", "Cooldown row scale", nil, 0.6, 2, 0.05, "%.2f")

	only(HEALER)
	head("Heal suggestions")
	check(db.heals, "enabled", "Heal suggestions for my group",
		"With a healing build, or with the healer role, in a group: a row for you and each party member with the heal that fits how hurt they are. The game picks the icon from their health, which addons cannot read in a fight, so the rows cannot be sorted by need. For looking only, not for clicking.")
	check(db.heals, "always", "Heal suggestions: always show the rows", "Also alone, as a tank, and with a build that is not for healing.")
	slider(db.heals, "scale", "Heal suggestions: scale", nil, 0.6, 2, 0.05, "%.2f")

	only(FIGHTS)
	tab("Reactions")
	check(db.reaction, "enabled", "Reaction icon", MAGE and "Interrupts, roots, shields and Evocation beside the main icon." or "Interrupts, defences and big cooldowns beside the main icon.")
	check(db.reaction, "counterspell", MAGE and "Reaction: Counterspell" or "Reaction: interrupts", "When your target or focus casts something you can interrupt and it is in range. Heals and fears come first.")
	only(MAGE)
	check(db.reaction, "nova", "Reaction: Frost Nova", "When an enemy has turned on you.")
	only(FIGHTS)
	check(db.reaction, "shields", MAGE and "Reaction: Ice Barrier / Mana Shield" or "Reaction: defences", not MAGE and "Your shield, block or threat drop, when an enemy is on you." or nil)
	only(kit ~= nil)
	check(db.reaction, "burst", "Reaction: big cooldowns", "Damage cooldowns against elites or several enemies, free rage in any fight.")
	only(MAGE or ME.class == "WARLOCK")
	check(db.reaction, "evocation", MAGE and "Reaction: Evocation" or "Reaction: Life Tap", MAGE and "When the filler spell is unaffordable." or "When your mana runs low.")
	only(MAGE)
	check(db.reaction, "gem", "Reaction: mana gem", "Suggested before Evocation when out of mana, the biggest gem you carry first. All gems share a 2-minute cooldown.")
	check(db.reaction, "gemEarly", "Reaction: mana gem early in hard fights",
		"Against an elite, three or more enemies, and in dungeons: suggests a gem as soon as you are missing the mana it gives back, so the next one is ready sooner. Ordinary enemies: only when you run dry, because conjuring a new gem costs more mana than it gives. Off: only when you run dry, everywhere.")
	check(db.reaction, "wards", "Reaction: Fire Ward / Frost Ward",
		"When your target, or an enemy that has you targeted, starts casting a Fire or Frost spell and you cannot interrupt it.")
	check(db.reaction, "flee", "Reaction: enemy running away",
		"When a humanoid runs away at low health: Frost Nova, Cone of Cold, Frostbolt or your wand to stop it bringing friends.")
	check(db.reaction, "polymorph", "Reaction: Polymorph", "Sheep the add when a second enemy joins (only Beasts, Humanoids and Critters), and re-sheep before the timer ends.")
	check(db.reaction, "magicWard", "Dampen / Amplify Magic badge and prompts",
		"A badge on the HUD for the targeted enemy: Dampen against casters, Amplify only in a group with a healer against enemies that do not cast, 'No ward' otherwise. Also prompted before a pull, and in combat against casters.")
	only(FIGHTS)
	check(db.reaction, "forsaken", "Reaction: Will of the Forsaken (Undead)",
		"When you are feared, charmed or asleep and it is ready. It also leads the low-health alert then.")
	only(true)
	dropdown(db.lowrank, "mode", "Old spell ranks on action bars", { "Auto (off while another rank checker is on)", "Always", "Off" },
		"Every class: after training, offers to move action buttons to your newest rank. Nothing changes until you click Update. Auto stays off while OneForAll's low-rank check or Nova Spell Rank Checker is on.")
	button("Check action bars for old ranks now", "Lists buttons on an old rank (/ce ranks).", function() ME:Open("LowRank", "Check") end)
	only(ME.BARS ~= nil)
	button("Bar swap: lay out my bars for this build", "Shows your action bars laid out for your talents: what you press in every fight on the main bar, big cooldowns on Bar 2, optional spells, macros and items after that. One click applies it, one undoes it (/ce bars).", function() ME:Open("BarSwap", "Open") end)
	button("Bar swap: set my keys too", "The same window with 'Set my keys' on: Shift + 1-12 for Bar 2, Ctrl + 1-12 for Bar 3, Alt + 1-12 for Bar 4, or another order you pick there (/ce bars keys).", function() ME:Open("BarSwap", "Open", nil, true) end)
	check(db.barswap, "offer", "Offer Bar swap after a respec",
		"Opens the Bar swap window when your main talent tree changes. It only shows the plan: your bars stay as they are until you press Apply.")
	only(MAGE)
	head("Polymorph and wand")
	check(db.hud, "sheepFocus", "Polymorph always sets focus",
		"The keys that cast Polymorph from your action bars also make the sheep your focus, so the sheep button re-sheeps the right mob. Clicking the action button with the mouse casts it as before.")
	check(db.hud, "markSheep", "Mark the remembered sheep with a moon",
		"The 'Polymorph target and remember it' keybind also puts a moon marker on it.")
	check(db.hud, "shieldIcon", "Ice Barrier left", "While Ice Barrier or Mana Shield is up, an icon beside the HUD shows how much damage it can still take (number and percent), drains as it is hit, and counts down its minute. Drag it with the other parts when they are unlocked.")
	check(db.hud, "sheepTimer", "Polymorph timer", "Countdown from your own Polymorph cast, and the 'sheep ending' / 'sheep broke' banners. Ends early when the sheep is seen to break or die.")
	check(db.hud, "csButton", "Counterspell button",
		"A clickable Counterspell next to the sheep button: interrupts your focus if it is an enemy, otherwise your target, without changing targets. Lights up when one of them casts something you can interrupt. Drag it with /ce unlock.")
	only(MAGE or ME.class == "PRIEST" or ME.class == "WARLOCK")
	check(db.hud, "wandFinish", "Wand finisher badge", "Shows when your target is nearly dead, to save mana on the kill.")
	slider(db.hud, "wandFinishAt", "Wand finisher threshold", "Target health at which the wand badge appears.", 0.05, 0.5, 0.05, "%.2f")
	only(FIGHTS)
	head("Low health and mana")
	check(db.panic, "enabled", "Low health and low mana alerts", "Shown by the client from thresholds, even while values are hidden.")
	slider(db.panic, "health", "Low health threshold", nil, 0.1, 0.7, 0.05, "%.2f")
	slider(db.panic, "mana", "Low mana threshold", nil, 0.05, 0.6, 0.05, "%.2f")

	only(true)
	tab("Nameplates")
	check(db.plates, "enabled", MAGE and "Mage enemy nameplates" or "Enemy nameplates",
		not MAGE and "Health, casts, your debuffs, threat and caster marks. Instances that lock nameplates keep the game's own." or "Health, casts with KICK, your debuffs, Polymorph / Frozen / Winter's Chill / Fire Vulnerability, threat and caster marks. Instances that lock nameplates keep the default ones.")
	check(db.plates, "replace", "Hide the default bars under them", nil)
	check(db.plates, "names", "Nameplates: names and levels", nil)
	check(db.plates, "debuffs", "Nameplates: your debuffs", nil)
	check(db.plates, "healthText", "Nameplates: health text", nil)
	dropdown(db.plates, "healthMode", "Nameplate health text", ME.Plates.HEALTH_MODES)
	head("Enemy casts")
	check(db.plates, "castbar", "Nameplates: enemy casts", nil)
	check(db.plates, "castTimer", "Nameplates: cast time left", nil)
	check(db.plates, "castTarget", "Nameplates: who the enemy is casting at", "Shows >> YOU << when it is you.")
	check(db.plates, "importantCast", "Nameplates: glow on important enemy spells", nil)
	check(db.plates, "useGameCast", "Nameplates: use the game's cast bar instead",
		"The addon draws its own cast bar with real progress. With this on, the game's own bar shows through instead (it is also used automatically if the client refuses the addon's).")
	head("Highlights")
	check(db.plates, "threat", "Nameplates: threat colours", "Yellow: close to pulling it. Orange: about to. Red: it is attacking you.")
	check(db.plates, "fade", "Nameplates: fade the others while you have a target", nil)
	check(db.plates, "targetBorder", (MAGE and "Nameplates: spec-coloured" or "Nameplates: class-coloured") .. " border on your target", nil)
	check(db.plates, "targetBigger", "Nameplates: draw your target slightly larger", nil)
	check(db.plates, "focus", "Nameplates: purple border on your focus", nil)
	only(MAGE)
	check(db.plates, "finish", "Nameplates: gold edge in wand-finish range", nil)
	only(true)
	check(db.plates, "raidIcon", "Nameplates: raid target icons", nil)
	head("Health bar")
	check(db.plates, "smooth", "Nameplates: smooth health changes", nil)
	check(db.plates, "trail", "Nameplates: damage trail", "A light bar that drains slowly behind the health, showing the chunk just lost.")
	check(db.plates, "spark", "Nameplates: bright edge on the health fill (styles that have one)", nil)
	check(db.plates, "absorbs", "Nameplates: absorb shields", nil)
	head("Distance")
	check(db.plates, "range", "Nameplates: distance to each enemy",
		"A yard band like 20-25 with the icon of the shortest-range spell you can cast from there. Orange: close (Frost Nova / cone range). Yellow: Fire Blast range. Green: casting range. Red: out of range.")
	check(db.plates, "rangeTargetOnly", "Nameplates: distance on your target only", nil)
	dropdown(db.plates, "questMarks", "Quest marks on nameplates", { "Auto (off while Questie / OneForAll draw them)", "Always", "Off" },
		"A sword (kill) or bag (loot) with your progress on mobs you need for a quest. Auto stays off while Questie's nameplate icons or OneForAll's quest marks are on, so nothing is drawn twice.")
	dropdown(db.plates, "rangeMode", "Nameplate distance shown as", { "Estimate (~23)", "Band (20-25)" },
		"The game only tells addons which range band an enemy is in. Estimate turns that into a moving number from when it crosses each edge and how fast.")
	head("Look  (the quick editor, /ce plates, is faster)")
	dropdown(db.plates, "style", "Nameplate style", ME.Plates.STYLES, "Faster: type /ce plates for the quick editor with sample plates.")
	dropdown(db.plates, "texture", "Nameplate bar texture", ME.Plates.TEXTURES)
	dropdown(db.plates, "marker", "Nameplate target marker", ME.Plates.MARKERS)
	dropdown(db.plates, "colorMode", "Nameplate bar colour", ME.Plates.COLOR_MODES,
		"Reaction: your enemy / neutral colours. Gradient: green to red by health. Spec: your spec colour. Dark: grey bar, the missing health shows the colour.")
	dropdown(db.plates, "font", "Nameplate font", ME.Plates.FONTS)
	slider(db.plates, "scale", "Nameplate scale", nil, 0.6, 2, 0.05, "%.2f")
	slider(db.plates, "width", "Nameplate width", nil, 60, 240, 2, "%d")
	slider(db.plates, "height", "Nameplate height", nil, 2, 30, 1, "%d")
	slider(db.plates, "fontScale", "Nameplate text size", nil, 0.6, 1.6, 0.05, "%.2f")
	extra(db.plates, "hostileColor")
	extra(db.plates, "neutralColor")

	tab("XP")
	check(db.xp, "enabled", "Mage experience bar", "Spec-themed XP bar.")
	check(db.xp, "hideBlizzard", "Hide the default XP bar (needs /reload)", "Also hides the default reputation bar.")
	check(db.xp, "showText", "XP bar text", nil)
	check(db.xp, "questPrompt", "Say when handing in finished quests levels you up", nil)
	check(db.xp, "restNote", "Note when you start resting at an inn or a city", "With the time to full rested XP. At most every half hour.")
	check(db.xp, "showDetail", "XP bar details line", "Rested, XP per hour, time to level and kills, above the bar.")
	check(db.xp, "showQuestXP", "Show XP from completed quests", "Gold overlay for quests ready to hand in.")
	check(db.xp, "effects", "XP bar animations", nil)
	slider(db.xp, "width", "XP bar width", nil, 200, 1200, 10, "%d")
	slider(db.xp, "height", "XP bar height", nil, 8, 32, 1, "%d")
	head("XP log")
	check(db.xpfeed, "enabled", "XP log window", "Every XP gain: kills, quests, discoveries, gathering. Mouse wheel scrolls back; hover for session totals.")
	slider(db.xpfeed, "lines", "XP log lines shown", nil, 10, 25, 1, "%d")
	slider(db.xpfeed, "scale", "XP log scale", nil, 0.6, 2, 0.05, "%.2f")

	tab("Alerts")
	check(db.alerts, "enabled", "Proc banners", "Animated banners for procs, level-ups and new spells.")
	check(db.alerts, "sound", "Proc sound", nil)
	slider(db.alerts, "scale", "Banner scale", nil, 0.6, 2, 0.05, "%.2f")
	head("Rare mobs")
	check(db.rares, "enabled", "Rare mob alerts", "A banner when a rare or rare-elite enemy shows up (nameplate, target, mouseover).")
	check(db.rares, "sound", "Rares: sound", nil)
	check(db.rares, "chat", "Rares: also print in chat", nil)
	check(db.rares, "vignettes", "Rares: also announce minimap finds", "The star icons the game puts on the minimap, where the client has them.")

	tab("Reminders")
	check(db.reminders, "enabled", "Clickable reminders", "Out-of-combat buttons for missing buffs and supplies.")
	only(kit ~= nil)
	check(db.reminders, "buffs", "Remind: my own buffs",
		"Out of a fight: a blessing, aspect, armor, form, weapon enchant or poison you are missing, and a pet that is not out.")
	only(MAGE)
	check(db.reminders, "intellect", "Remind: Arcane Intellect", nil)
	check(db.reminders, "armor", "Remind: armor spell", nil)
	check(db.reminders, "conjure", "Remind: conjure water and food", nil)
	slider(db.reminders, "waterLow", "Remind when you carry fewer drinks than", nil, 1, 40, 1, "%d")
	slider(db.reminders, "foodLow", "Remind when you carry less food than", nil, 1, 40, 1, "%d")
	check(db.reminders, "groupStock", "Carry extra in dungeons and when the group needs it",
		"Twice the amount above inside a dungeon, for two minutes after someone in your group asks for water or food, and while a party member is low on mana. Also one line in chat when you enter a dungeon short of water or food.")
	check(db.reminders, "oldRank", "Remind: water and food from an older rank",
		"After you learn a better Conjure Water or Conjure Food, asks you to conjure fresh. The old ones can go.")
	check(db.reminders, "gem", "Remind: mana gem", nil)
	check(db.reminders, "gemAll", "Remind for every mana gem you know",
		"You can carry one of each gem (Agate, Jade, Citrine, Ruby). Off: only when you carry no gem at all.")
	only(true)
	check(db.reminders, "drink", "Button: drink",
		"Appears when mana is low. Uses your best conjured water. Mana is hidden from addons, so 'low' is detected when you can no longer afford one of your spells that costs less than the threshold.")
	only(MAGE)
	check(db.reminders, "evocate", "Button: Evocate instead of drinking",
		"Out of combat, when mana is low, Evocation is ready and no enemy is targeted. Never in combat.")
	only(true)
	check(db.reminders, "eat", "Button: eat", "Appears when health is low. Uses your best conjured food.")
	check(db.reminders, "cannibalize", "Button: Cannibalize (Undead)", "Appears when health is low and Cannibalize is off cooldown.")
	slider(db.reminders, "drinkAt", "Show Drink below this mana", nil, 0.1, 0.95, 0.05, "%.2f")
	slider(db.reminders, "eatAt", "Show Eat below this health", nil, 0.1, 0.95, 0.05, "%.2f")
	slider(db.reminders, "healWindow", "Offer Eat / Cannibalize for this long after a fight (seconds)",
		"Outside this window the buttons are removed completely, so nothing can be hovered or clicked.", 10, 180, 5, "%d")
	check(db.reminders, "nameplates", "Warn when enemy nameplates are off", "They are needed to count enemies for AoE suggestions.")
	check(db.reminders, "wand", "Remind: no wand equipped", nil)
	only(MAGE)
	check(db.reminders, "curse", "Button: Remove Lesser Curse", "Out of combat only; curses are hidden from addons during a fight.")
	check(db.reminders, "trainer", "Remind: new spells at the trainer", "Also announces them when you level up.")
	only(true)
	head("XP buffs you own")
	check(db.reminders, "xpBag", "Remind: Cozy Sleeping Bag",
		"When the bag in your bags is ready and its XP buff is missing, not full, or down to its last five minutes (one minute in the bag then brings back the full two hours). Like the two below: only while you gain XP from kills or quests, on foot, outside towns, and not at the level cap.")
	check(db.reminders, "xpFood", "Remind: food with the XP bonus", "Most cooked food gives 5% more XP from kills for 15 minutes. Picks the best one for a mage from your bags.")
	check(db.reminders, "xpTent", "Remind: camping tent", "A Camp Tent beside a campfire fills rested XP up to 5% of a level, once an hour. Shown when you carry one and have less rested XP than that.")
	only(ME.TalentGuide ~= nil and ME.TalentGuide.Ready())
	head("Talent guide")
	button("Open the talent guide", "Your build as a tree: what is done, what comes next and at which level (/ce talents).", function() ME:Open("TalentGuide", "Open") end)
	if ME.TalentGuide then ME.TalentGuide.Choice() end
	dropdown(db.talentGuide.choice, ME.class or "MAGE", "Build to follow", ME.TalentGuide and ME.TalentGuide.CHOICES or {}, "By my talents: the guide build your points fit best. The builds and their order are from the guides of Method and MaxDPS. Kept for each class.")
	check(db.talentGuide, "remind", "Remind: talent point to spend", "An icon with the talent that is next. A click opens your talents; you spend the point yourself.")
	check(db.talentGuide, "announce", "Say the next talent at a level-up", nil)
	check(db.talentGuide, "mark", "Mark the next talent in the talent window", "A gold frame round it while a point is waiting.")
	only(MAGE)
	head("Portal menu")
	check(db.portals, "enabled", "Portal menu",
		"The teleport and portal menu (/ce portals). It shows how many runes you carry and greys out what you cannot cast. Off: the menu stays closed.")
	head("Reagents")
	check(db.reagents, "warn", "Remind: out of reagents", "Rune of Teleportation, Rune of Portals, Arcane Powder and Light Feather, for spells you know.")
	slider(db.reagents, "warnBelow", "Remind when fewer than", nil, 1, 10, 1, "%d")
	check(db.reagents, "autoBuy", "Buy reagents at vendors automatically",
		"Off by default. Tops each reagent up to its limit below, for spells you know, while enough bag slots stay free.")
	slider(db.reagents, "keepFree", "Bag slots to leave free when buying", "Reagents are not bought into the last few empty slots.", 0, 20, 1, "%d")
	slider(db.reagents.stock, "teleport", "Keep: Rune of Teleportation", nil, 0, 40, 1, "%d")
	slider(db.reagents.stock, "portal", "Keep: Rune of Portals", nil, 0, 40, 1, "%d")
	slider(db.reagents.stock, "powder", "Keep: Arcane Powder", nil, 0, 60, 1, "%d")
	slider(db.reagents.stock, "feather", "Keep: Light Feather", nil, 0, 40, 1, "%d")

	only(true)
	tab("Loot & gear")
	check(db.loot, "enabled", "Loot value tracking", "Prices everything you loot: auction value from TSM or Auctionator when installed, otherwise vendor value.")
	check(db.loot, "alerts", "Loot: banner and sound for valuable drops", "For anything worth at least the amount below, and for rare / epic / legendary items whatever they are worth.")
	slider(db.loot, "minValue", "Loot: alert at this value (gold)", nil, 0.5, 100, 0.5, "%.1fg")
	dropdown(db.loot, "qualityAt", "Loot: always alert from this quality", { "Common", "Uncommon", "Rare", "Epic", "Legendary" })
	check(db.loot, "boe", "Loot: alert on bind-on-equip gear with no auction price yet",
		"Green or better gear you can sell that the price addon has no data for. It may be worth far more than its vendor price.")
	check(db.loot, "chat", "Loot: also print valuable drops in chat", nil)
	check(db.loot, "feed", "Loot: feed of pickups above the gold bar", "Each item or coin you loot, with its icon and value.")
	check(db.loot, "feedKeep", "Loot: keep the last 10 items listed above the gold bar",
		"The last 10 items you looted stay listed (newest next to the bar, older ones dimmer) and are kept across a reload or relog. Coin lines still fade. Off: every line fades after a few seconds. Clear the list from the bar's right-click menu.")
	dropdown(db.loot, "feedSide", "Loot: list the pickups", { "Above the gold bar (below when there is no room)", "Above the gold bar", "Below the gold bar" })
	check(db.loot, "top", "Loot: top 10 prices below the gold bar", "The ten dearest herbs (or ores) with their price each and how it stands against the usual. The small tab under the gold bar and /ce top open and close it too.")
	dropdown(db.loot, "topKind", "Loot: top 10 lists", { "Herbs", "Ore, bars and gems" })
	check(db.loot, "topMine", "Loot: top 10 only with what I can gather", "Leaves out herbs and ore above your skill.")
	check(db.loot, "coinIcons", "Loot window: coin icons for money", "Gold, silver and copper icons in place of g / s / c.")
	check(db.loot, "bar", "Loot: session gold bar", "Session loot value and gold per hour. Hover for the best drops; click to print them; drag to move.")
	slider(db.loot, "barScale", "Loot bar scale", nil, 0.6, 2, 0.05, "%.2f")
	check(db.loot, "keepJunk", "Loot: keep grey items the auction house values", "With Sell junk on, grey items an auction addon prices well above vendor value are not sold.")
	head("Dungeons and groups")
	check(db.loot, "runs", "Track dungeon runs", "Time, XP, bosses, your loot and each party member's, with a summary at the end and a comparison with your earlier runs.")
	slider(db.loot, "hourLimit", "Instances per hour before a warning (0 = never warn)", "Dungeons count for an hour from when you leave them. The warning comes one short of the limit.", 0, 10, 1, "%d")
	only(MAGE)
	check(db.loot, "services", "Track water, food, portals and tips", "What you hand out to each player, and who has had nothing yet.")
	only(true)
	check(db.loot, "sourceTips", "Item tooltips: where it drops and who sells it", "From Questie's database and Dungeon Quest Atlas, for items you have not looted yet.")
	check(db.loot, "tooltips", "Farm lines on tooltips", "On a mob: your kills, value per kill and a verdict. On an item: which mobs have dropped it for you and how often.")
	slider(db.loot, "goal", "Gold goal (0 = none)", "Shows how far off it is and how long at your current pace.", 0, 1000, 5, "%dg")
	check(db.loot, "autoGreed", "Roll Greed for me on lesser items that are not upgrades",
		"Off by default. Only Greed, never Need; never on a wishlist item or an upgrade. Hold Shift as the roll appears to skip it.")
	dropdown(db.loot, "barLine", "Gold bar: second line", ME.Insights.BAR_LINES,
		"Custom: /ce loot text <template>, with {total} {rate} {net} {cash} {pace} {kills} {luck} {fight} {drink} {lap} and more.")
	check(db.loot, "lapOnZone", "Gold bar: start a new lap on each zone change", "Laps compare farming spots within one session (Insights tab).")
	check(db.loot, "slowNudge", "Gold bar: tell me when the pace drops",
		"After 30 minutes, when the last 15 minutes earned well under the session's rate (someone else farming the spot?), with your next best farm.")
	dropdown(db.loot, "autoGreedMax", "Auto-greed up to this quality", { "Common", "Uncommon (green)", "Rare (blue)" })
	check(db.loot, "sellOldGear", "Vendor pile includes soulbound gear I do not wear",
		"Off by default: such gear is listed as Old gear in the Bags tab and left alone.")
	check(db.loot, "rollAdvice", "Advice when a need / greed roll starts", "Need if the item is an upgrade for you, otherwise what it sells or disenchants for. It never rolls for you.")
	button("Open the loot window", "Session, last kills, mobs ranked by gold per hour, dungeon runs and party loot (/ce loot).",
		function() ME.LootWindow:Toggle(1) end)
	head("Gear upgrades")
	check(db.upgrades, "enabled", "Gear upgrade alerts", MAGE and "Scores cloth, jewellery, off-hands, staves, wands, daggers and swords for your spec and compares with what you wear."
		or "Tells you when something is an upgrade. For your class this is Pawn's answer, so it needs the Pawn add-on: Pawn knows every class's stat weights.")
	check(db.upgrades, "loot", "Upgrades: banner when you loot one", nil)
	check(db.upgrades, "quest", "Upgrades: point out the best quest reward", nil)
	check(db.upgrades, "tooltip", "Upgrades: line on item tooltips", "Left out when Pawn is installed: it writes its own.")
	check(db.upgrades, "pawn", "Upgrades: use Pawn's verdict when installed", "Pawn's percentage with your Pawn scale replaces the addon's own score.")
	slider(db.upgrades, "margin", "Upgrades: ignore gains under (percent)", nil, 0, 25, 1, "%d%%")

	only(GATHERS)
	tab("Gathering")
	check(db.herbs, "mini", "Mini herb tracker", "A small bar with the next herb to unlock. Drag it anywhere; click it for the full tracker.")
	check(db.herbs, "miniMaxed", "Mini herb tracker: keep it once Herbalism is maxed", "Off: the bar goes away once every herb is unlocked and your skill is at its top (300).")
	slider(db.herbs, "miniScale", "Mini herb tracker scale", nil, 0.6, 2, 0.05, "%.2f")
	check(db.alerts, "herbs", "Banner when you can gather a new herb", nil)
	head("Gathering overlay")
	check(db.overlay, "enabled", "Gathering overlay while I follow a herb route",
		"A live map round you over the game world: the loop as walked, chevrons along the way to go, herb icons at the stops, every herb spot near you (dimmed while it regrows), danger in red and a header with gold per hour. /ce overlay shows it any time as a gathering radar.")
	dropdown(db.overlay, "style", "Gathering overlay: look", { "Clean (the next few stops, the rest faint)", "Detailed (the whole loop, every spot)" },
		"Clean shows the next stops as icons with their legs, the rest of the loop as a faint thread and dots, drops and stuck places only near you, spots off the route only when found up, and a short header.")
	slider(db.overlay, "dangerAlpha", "Gathering overlay: elite / danger area fill", "How strongly the areas round elites and mobs well above you are filled in (0: outline only).", 0, 1, 0.05, "%.2f")
	slider(db.overlay, "aheadStops", "Gathering overlay: stops shown in full ahead (clean look)", nil, 1, 8, 1, "%d")
	check(db.overlay, "replaceHud", "Gathering overlay: hide the route arrow and route bar while it shows", "It shows the way ahead and the run's numbers itself.")
	check(db.overlay, "rotate", "Gathering overlay: turn with me (off: north up)", nil)
	check(db.overlay, "autoZoom", "Gathering overlay: zoom to keep the next stop in view", "Off: the zoom below (or /ce overlay + and -).")
	slider(db.overlay, "yards", "Gathering overlay: yards from the middle to the edge", nil, 80, 600, 20, "%d yd")
	slider(db.overlay, "size", "Gathering overlay: size on screen", "Hold Alt over it to drag it (or /ce unlock).", 200, 800, 20, "%d px")
	slider(db.overlay, "alpha", "Gathering overlay: opacity", nil, 0.3, 1, 0.05, "%.2f")
	slider(db.overlay, "backdropAlpha", "Gathering overlay: backdrop darkness", "A faint dark disc under it so lines read on bright ground (0: none).", 0, 0.6, 0.02, "%.2f")
	check(db.overlay, "spots", "Gathering overlay: every herb spot near me", "Dimmed with minutes left while a spot you picked regrows.")
	check(db.overlay, "chevrons", "Gathering overlay: moving chevrons along the way to go", nil)
	check(db.overlay, "danger", "Gathering overlay: elite camps, drops and stuck places", nil)
	check(db.overlay, "labels", "Gathering overlay: names and distances", nil)
	check(db.overlay, "header", "Gathering overlay: header with gold per hour, goal and bag slots", nil)
	check(db.overlay, "sizeButtons", "Gathering overlay: buttons (-, +, Save, Stats)", "In its corners while you follow a route: - and + shrink or grow the loop, Save keeps it for the zone, Stats opens the route stats. Only these small buttons take clicks.")
	check(db.overlay, "hideCombat", "Gathering overlay: hide in combat", nil)
	check(db.routes, "statsAuto", "Route stats: open when a herb route starts", "The live panel with the loop you are on, loop times, the pick list and gold (/ce routes stats).")
	check(db.routes, "lapChat", "Route stats: a chat line for each loop done", "Its time, herbs, picks and gold, and your best loop.")
	head("Herb prices")
	check(db.routes, "ahPanel", "Herb prices: panel beside the auction house", "One click scans every herb's lowest price, used ahead of TSM while fresh; and a button to reload the interface, which loads TSM's newest data.")
	slider(db.routes, "scanHours", "Herb prices: use a scan for this many hours", "After that, TSM's (or Auctionator's) prices again.", 1, 72, 1, "%d h")
	head("Herb spots on the map")
	check(db.herbs, "pins", "Herb spots on the world map", "Every spot you have picked a herb at, coloured by its skill-up chance for you now.")
	check(db.herbs, "minimapPins", "Herb spots on the minimap", nil)
	check(db.herbs, "gatherMate", "Herb spots: include GatherMate2's data when installed", nil)
	check(db.routes, "hud", "Herb routes: show the route bar while following a route", "Next stop, distance, herbs picked and live gold per hour (/ce routes).")
	check(db.routes, "worldLine", "Herb routes: draw the loop on the world map", nil)
	slider(db.routes, "loopMinutes", "Herb routes: loop length in minutes (0 = the whole zone)",
		"Routes cover the best area of the zone for a loop this long, so busy zones like Stranglethorn get a loop you can run, not one through every spot.", 0, 60, 5, "%d")
	slider(db.routes, "emptyRide", "Herb routes: avoid rides without a spot longer than (0 = do not mind)",
		"Herb and ore loops stay among their spots: a hotspot a long empty ride away is left out, and spots close by take its place. Only when that would cost more than 15% of the gold an hour does the loop with the long rides come first. "
		.. "Lower: tighter loops, maybe a little less gold. Where spots are few and far apart the limit grows by itself. Takes effect on the next plan (Rebuild in /ce routes); loops you saved stay as they are.", 0, 1000, 50, "%d yd")
	check(db.routes, "skillUp", "Herb routes: skill-up mode (rate by Herbalism skill points an hour)",
		"Herbs, loops and Where to farm are rated by skill points an hour instead of gold: orange herbs give a point every pick, yellow most picks, green now and then, grey none. The routes window has a button for it too.")
	slider(db.routes, "respawnMinutes", "Herb routes: minutes a herb takes to grow back (until learned)",
		"Used until live herb detection has seen a few spots grow back in a zone; from then on that zone's own time is used (3-30 min).", 1, 30, 1, "%d min")
	check(db.routes, "nearMe", "Herb routes: open on the loop near me", "Busy zones offer several loops (best, near you, other areas); with this on the window opens on the one that starts where you stand, not the best-paying one.")
	slider(db.routes, "cheapPercent", "Herb routes: leave out herbs under this % of the best herb's pick",
		"Cheap herbs are left out of the loop (click one in the list to take it anyway). 0 takes every herb that sells.", 0, 60, 5, "%d%%")
	slider(db.routes, "farmAbove", "Where to farm: zones may go up to this many levels above you",
		"Zones that start at or below your level but whose mobs go higher are listed as Careful, up to this many levels above you. Zones whose mobs top out at most 2 above you are Safe.", 3, 15, 1, "%d")
	check(db.routes, "avoidDanger", "Herb routes: keep away from elite camps and mobs well above you",
		"Uses where every mob stands (Questie's QuestieDB) and the elites you have seen on nameplates: spots near elites, or mobs 4+ levels above you, are left out, and loops go around camps. Drawn in red on the routes map.")
	button("Forget the elites I have seen", "Clears the elite sightings remembered from nameplates (QuestieDB's data stays).", function() ME:Open("Routes", "ForgetDanger", true) ME:Print("Elite sightings forgotten.") end)
	slider(db.routes, "passYards", "Herb routes: a stop counts as passed within this many yards",
		"Herbs that are up show on your minimap from well off, so the arrow moves on once you are this close instead of walking you onto every spot. Loop times count the corners you no longer walk into. From a cliff or ledge above a stop it counts too (at once within 60% of this, or after 2 s of looking from further off), so you need not walk down to it.", 20, 200, 10, "%d yd")
	slider(db.routes, "arrowScale", "Herb routes: guide arrow size", "Or turn the mouse wheel over the arrow. Drag the arrow to move it.", 0.6, 2, 0.1, "%.1f")
	check(db.routes, "terrain", "Herb routes: follow the ground round cliffs and drops",
		"Each leg walks round mountains, cliffs and drops using Polestar's walking maps (loaded out of combat when Polestar is installed; about 26 MB), and round the drops and stuck places you have hit. Off: straight lines.")
	check(db.routes, "cutDetours", "Herb routes: cut out-of-the-way stretches",
		"A few stops reached only by a long way round (the walk bends through a town or round a canyon, or goes wide of an elite camp) are left out when their herbs are worth less than the walk. "
		.. "Checked again on the real walks once they are worked out. Takes effect on the next plan (Rebuild in /ce routes).")
	check(db.routes, "learnGround", "Herb routes: remember where I drop off ledges or get stuck",
		"While you follow a route: a fall of more than a second, or moving for 10 s without getting closer, is kept for that zone, and routes there go round it from then on.")
	button("Forget the drops and stuck places", "Clears the ledges and stuck places remembered on herb routes, in every zone.", function() ME:Open("Terrain", "Forget") ME:Print("Drops and stuck places forgotten.") end)
	check(db.routes, "liveNodes", "Herb routes: live herb detection (spots up or empty as you pass)",
		"Uses the herb the game marks in front of you (the herb icon option above): a marked herb shows as UP on the overlay and the arrow leads to it; "
		.. "a known spot close in front of you with nothing marked counts as empty and regrowing. Spots learn how often they are up, and routes weigh them by it. "
		.. "Needs 'Show an icon over herbs and ore' (or the game's Interact Key) on; switches itself off if the game never marks a herb you pick.")
	check(db.routes, "upSound", "Herb routes: a ping when a herb is found up", "Plays the map ping sound when live detection marks a herb in front of you.")
	check(db.routes, "focus", "Herb routes: focus mode (other panels fade while I follow a route)",
		"The XP log, gold tracker, herbalism bar, reminders, procs, HUD and other Class Everything panels fade while you follow a herb route out of combat. "
		.. "A panel comes back while the mouse is over it, and all come back the moment a fight starts. /ce focus toggles it.")
	slider(db.routes, "focusAlpha", "Herb routes: focus mode panel opacity", nil, 0, 1, 0.05, "%.2f")
	check(db.routes, "focusTracker", "Herb routes: focus mode fades the quest tracker too", "The game's quest tracker and Questie's. Other add-ons' panels: put the mouse over one and type /ce focus add.")
	check(db.routes, "focusHover", "Herb routes: focus mode shows a panel while the mouse is over it", nil)
	check(db.routes, "bagWarnRun", "Herb routes: warn once per run when bags are nearly full", "3 free slots or fewer (bags for herbs or other special bags are not counted).")
	check(db.routes, "skipRegrowing", "Herb routes: skip stops still regrowing",
		"A stop you picked, or found empty, within the regrow time is passed over and the arrow goes on to the next.")
	check(db.routes, "perLayer", "Herb routes: keep picked spots per layer",
		"Each layer of the world has its own herbs and veins. Spots you picked or found empty are kept for the layer you were on; after a layer change (LayerSwap, a group invite) "
		.. "the route goes back to them, as they are likely up on the new layer. The layer is read from creatures near you out of combat. /ce layer shows it.")
	check(db.routes, "layerChat", "Herb routes: say when the layer changes", "With how many spots in this zone are fresh on the new layer.")
	check(db.routes, "layerHint", "Herb routes: tell me to layer swap when picks drop",
		"When the last 12 stops had under half the herbs or veins usual here, or a loop came in 30% under your loops before it: chat and the middle of the screen say to layer swap. At most every 10 minutes, and not just after a layer change.")
	check(db.routes, "hourHint", "Herb routes: say when it is a good or slow hour to farm",
		"From your own runs: each hour you follow a route is filed by the hour of the day. When a route starts in your best hours, or an hour that has been slow, chat says so. /ce hours, and Stats, Gathering.")
	check(db.picklog, "log", "Keep a pick log", "Every herb, ore and extra you loot: when, where (to about a yard), what, how many, the layer, and whether you were on a route. The newest 20,000 are kept (about 1 MB). /ce picklog for a summary, /ce export picks to copy it out as CSV.")
	check(db.picklog, "hours", "Herb routes: weigh spots by how they do at this time of day",
		"Each route stop you pass is noted with whether it had a herb, per three-hour band of your clock. Once a spot has been passed 3 times in a band, routes built in that band weigh it by how it does then against how it does overall.")
	check(db.picklog, "legs", "Herb routes: use the real walking time of legs you have walked",
		"The seconds from one route stop to the next (picking and fights left out). After a leg has been walked twice, route building costs it by its real time instead of the distance alone.")
	button("Forget the pick log", "Clears the pick log, the time-of-day spot tallies and the leg times. Asks first.", function()
		ME.Confirm("Forget the pick log? Every logged pick, spot tally and leg time is removed.", function() ME:Open("PickLog", "Forget") return true end,
			{ yes = "Forget", what = "forgetting the pick log", done = "Pick log forgotten." })
	end)
	check(db.routes, "enemyZones", "Where to farm: include enemy-side zones", "Zones of the other faction (their towns and guards) are left out unless this is on.")
	check(db.routes, "arrow", "Herb routes: guide arrow to the next stop", "Turns as you turn. Drag it to move it, mouse wheel to resize; click to skip a stop, right-click to stop the route.")
	check(db.routes, "minimap", "Herb routes: draw the loop and the next stop on the minimap", "Live, while you follow a route or have the routes window open.")
	slider(db.routes, "miniThickness", "Herb routes: minimap line thickness",
		"Thinner lines cover less of the minimap, so the herb icons stay easy to see. Lines also stop short of each stop.", 0.5, 3, 0.5, "%.1f")
	slider(db.routes, "miniAlpha", "Herb routes: minimap line opacity", "How solid the loop is drawn on the minimap.", 0.2, 1, 0.05, "%.2f")
	check(db.routes, "external", "Herb routes: also lead with TomTom, Polestar or the map pin", "Always used when the guide arrow is off.")
	check(db.herbs, "pinsWithGatherMate", "Herb spots: draw mine even when GatherMate2 draws its own",
		"Off by default: GatherMate2 already puts herb pins on both maps, so mine stay off to avoid doubles.")
	button("Arrow to the nearest useful herb", "Nearest known herb that still gives you skill-ups (/ce way herb). Uses TomTom or Polestar when installed, the game's map pin otherwise.",
		function() ME:Open("HerbMap", "WaypointNearest") end)
	head("Mining (shows only once Mining is learned)")
	check(db.herbs, "orePins", "Vein spots on the world map", "Every vein you have mined, and GatherMate2's when installed, with the ore's own icon, coloured by its skill-up chance for you now.")
	check(db.herbs, "oreMinimapPins", "Vein spots on the minimap", nil)
	check(db.herbs, "smeltPanel", "Smelt or sell: a panel beside the Mining window",
		"Opens beside the Mining (Smelting) window at a forge: the ore in your bags, whether its bars sell for more than the ore (after the auction cut), and the Mining skill smelting would give. /ce smelt opens it anywhere.")
	check(db.herbs, "smeltTips", "Smelt or sell: on ore and bar tooltips", "Smelt or sell it, by how much, and whether the smelt still gives skill.")
	button("Routes: herbs, ore, or both (click for the next)",
		"With Herbalism and Mining both learned, routes can gather herbs, ore, or both in one loop. Each keeps its own saved loops and numbers. The routes window has the same button.",
		function() ME:Open("Routes", "CycleKind") end)
	head("Trainers (only the professions you have learned)")
	check(db.herbs, "trainerPins", "Herbalism and Mining trainers on the world map", "Gold ring: teaches past your rank. Click a pin for a waypoint.")
	check(db.herbs, "trainerMinimap", "Trainers on the minimap when near", nil)
	button("Trainer list", "Every Herbalism and Mining trainer on both continents, nearest first, with what each teaches and what you can train next (/ce trainers).",
		function() ME:Open("Trainers", "Toggle") end)
	head("Icon over the herb or ore in front of you")
	check(db.qol, "nodeIcons", "Show an icon over herbs and ore in front of you",
		"Uses the game's Interact Key system (it also enables the Interact Key). That system also picks the nearest NPC you could talk to as a soft target, so it is only on while you are out gathering: in rest areas (towns, flight masters), instances and on flights your own settings are back. Turning this off restores your previous settings for good.")
	check(db.qol, "nodeIconsEverywhere", "Keep the interact icons on everywhere (towns and instances too)",
		"Off: paused in rest areas, instances and on flights, so NPCs near you are not soft-targeted there.")
	slider(db.qol, "nodeRange", "Herb / ore icon range (yards)", "How far ahead the game looks for a node to mark.", 5, 30, 1, "%d")
	check(db.qol, "nodeFX", "Sparkle effects on the herb / ore icon",
		"A bigger icon with a turning starburst and rising sparkles; gold until you are close enough to gather, then green.")
	slider(db.qol, "nodeFXSize", "Herb / ore effect size", nil, 20, 72, 2, "%d")
	check(db.qol, "nodeFXObjectsOnly", "Effects on objects only (not NPCs)", "Herbs, ore, chests and quest objects; not vendors or quest givers.")
	check(db.qol, "nodeFXSound", "Sound when a new node is marked", nil)
	check(db.qol, "nodeBadge", "Herb alert badge when the node's icon is unavailable",
		"If the game does not give the node a usable icon, show a sparkling badge on screen instead (movable).")

	only(MAGE)
	tab("Group")
	check(db.group, "enabled", "Group helper", nil)
	check(db.group, "intellect", "Group: remind to buff Arcane Intellect", "A reminder button per party member without it (mana users).")
	check(db.group, "intellectAll", "Group: Intellect for everyone, not only mana users", nil)
	check(db.group, "curse", "Group: remind to remove curses", nil)
	check(db.group, "decurseBar", "Group: decurse bar", "One row per party member once you know Remove Curse; debuffs you can remove show beside the name, in combat too. Click a row to cast.")
	slider(db.group, "barScale", "Decurse bar scale", nil, 0.6, 2, 0.05, "%.2f")
	check(db.group, "requests", "Group: banner when someone asks for water, food or a portal", nil)

	only(true)
	tab("Chores")
	head("Troubleshooting")
	button("Copy the error log", "Lua errors and blocked actions caught from Class Everything, with their stacks (/ce errors).", function() ME.Errors:Show() end)
	button("Clear the error log", "Empties the error log (/ce errors clear). Asks first; Undo brings it back until you log out.", function()
		ME.Confirm("Clear the error log? Every error caught so far is removed.", function() return ME.Errors:Clear() end,
			{ yes = "Clear", what = "clearing the error log", done = "Error log cleared." })
	end)
	head("Vendors")
	check(db.qol, "sellJunkButton", "Sell junk button at vendors", "A button below the vendor window sells your grey items in one click and says what it sold. Greys an auction addon prices well are kept.")
	check(db.qol, "sellJunk", "Also sell junk by itself when you open a vendor", "Off by default. Same rules as the button.")
	check(db.qol, "autoRepair", "Repair at vendors", nil)
	check(db.qol, "openMail", "Open all button at the mailbox", "Takes gold and items from all your mail in one click. Cash-on-delivery mail is left alone; it stops when your bags are full. Auction sales are noted (Loot window, Days tab).")
	check(db.mailout, "button", "Mail herbs button at the mailbox", "One click mails every herb in your bags to the character you named, twelve stacks a mail. Right-click it (or /ce mailherbs) to say who gets them. Herb seeds and bound items stay with you.")
	check(db.mailout, "auto", "Mail herbs by itself when you open a mailbox", "Off by default. Needs the name of who gets them (/ce mailherbs). Says in chat what it sends; hold Shift while opening the mailbox to skip it once.")
	check(db.mailout, "ore", "Mail ore, bars, stones and gems too", nil)
	check(db.tsmAge, "remind", "Remind me when newer TSM prices are probably waiting", "TSM's prices come from the TSM desktop app and only load at login or /reload. This learns how often new data shows up for you and, once what is loaded is older than that, says once in chat that a /reload would probably bring newer prices. It never reloads by itself. /ce tsm shows how old the loaded data is.")
	check(db.mailout, "acceptOwn", "Accept the game's mail question for my own bank alt", "Off by default. The game asks 'This character might be someone you don't know' before mail to someone not on your friends list or in your guild. With this on, Mail herbs presses Accept only when the question names the character you saved, and only if you have logged in on that character with this add-on. Anyone else: it waits for you.")
	check(db.mailout, "cloth", "Mail cloth too", "Linen, wool, silk, mageweave, runecloth, felcloth, mooncloth and their bolts.")
	button("Who gets the herbs", "Opens the Mail herbs panel: the character's name, what goes and whether it sends by itself.", function() ME.MailOut:TogglePanel(true) end)
	head("Looting and bags")
	check(db.chores, "fastLoot", "Faster auto-loot", nil)
	check(db.chores, "bagWarn", "Warn when bags are nearly full", nil)
	slider(db.chores, "bagWarnAt", "Bag warning at this many free slots", nil, 0, 10, 1, "%d")
	head("Quests")
	check(db.chores, "autoAccept", "Accept quests automatically", "Hold Shift while talking to an NPC to skip it. Skips repeatable, daily and grey quests: from an NPC with several quests it takes the ones worth doing and leaves the low ones, which you can still click and accept yourself.")
	slider(db.chores, "questLowGap", "Auto-accept: also skip quests this many levels below you (0 = only grey ones)",
		"Quests at least this many levels below you are left for you to accept by hand, like grey ones.", 0, 15, 1, "%d")
	check(db.chores, "polestarGrey", "Polestar: do not let its guide auto-accept grey quests", "Polestar accepts every quest its guide lists, grey ones too. With this on it leaves grey quests (and ones under the levels-below setting above) for you to accept by hand; the rest of its guide is untouched.")
	check(db.chores, "autoTurnIn", "Hand in finished quests automatically", "Never picks between several rewards for you. Hold Shift to skip.")
	head("Getting around")
	check(db.chores, "gossip", "Skip NPC chatter at service NPCs", "A vendor, banker, trainer, flight master or innkeeper with only that to offer opens it at once. Hold Shift to talk normally.")
	check(db.chores, "flightTimer", "Flight timer", "Times each flight route; the next time, a countdown bar shows while you fly.")
	head("Warnings and screen")
	check(db.chores, "durability", "Durability warning", nil)
	slider(db.chores, "durabilityAt", "Warn when the worst item is below", nil, 0.05, 0.5, 0.05, "%.2f")
	check(db.chores, "bagsFull", "Bags-full helper", "When loot will not fit, names your cheapest junk item (or, with no junk, the cheapest thing you would sell); Destroy it (or the Bags full key binding) destroys it in one press and loots the rest.")
	check(db.chores, "supplies", "Running low on potions or bandages", "A quiet chat note out of combat when mana potions, healing potions or bandages drop below the number below. Only for kinds you have carried before.")
	slider(db.chores, "suppliesAt", "Supplies note below this many", nil, 1, 10, 1, "%d")
	check(db.chores, "hearthNote", "Hearthstone ready note", "After more than 45 minutes away from an inn or a city, says when your hearthstone is ready again.")
	check(db.chores, "hideErrors", "Hide red error messages", "\"Spell is not ready yet\", \"Not enough mana\" and the like. Bags-full, money and quest-log messages still show.")
	head("When another add-on does the same thing")
	custom("Add-ons doing the same job", function(parent, row) return Options.OverlapsWidget(parent, row) end)

	tab("Add-ons")
	cur.noReset = true
	head("Recommended add-ons")
	custom("Recommended add-ons installed", function(parent, row) return Options.AddonsWidget(parent, row) end)

	-- Shortcuts on the tabs they belong to.
	local function at(name) for _, t in ipairs(tabs) do if t.name == name then cur = t end end end
	at(FIRST)
	head("Layout")
	button("Unlock / lock the frames", "Shows blue boxes on every part of the addon so you can drag them. Click again to lock.",
		function() ME:SetLocked(not ME.db.locked) end)
	button("Demo mode on / off", "Plays sample content in every section, for arranging the layout.",
		function() if ME.Demo and ME.Demo.Toggle then ME.Demo:Toggle() end end)
	check(db.hub, "minimap", "Minimap button", "Click it for a quick menu of every part of the addon; right-click for these options; Shift-click for loot and gold.")
	button("Open the quick menu", "Every part of the addon, one click each (/ce menu). It can also be bound to a key under Key Bindings > AddOns.",
		function() ME.Hub:Menu() end)
	button("Hide everything / show it again", "Hides every Class Everything frame at once, and brings them back (/ce hide, or a key binding). Secure buttons follow after a fight.",
		function() ME.Tools:ToggleHidden() end)
	slider(db.layout, "scale", "Scale of every part", "Multiplies each part's own size (the HUD, XP bar, gold bar and the rest).", 0.5, 2, 0.05, "%.2f")
	check(db.layout, "grid", "Snap to an 8 px grid while dragging", "While the frames are unlocked. Arrow keys also nudge the part under the mouse by 1 px (Shift: 10 px).")
	button("What's new: every version", "The full list of changes, newest first (/ce changes).", function() ME.Welcome:ShowChanges() end)
	at("Nameplates")
	button("Open the quick nameplate editor", "Sample plates with every style, texture and colour one click away (/ce plates).",
		function()
			local sp = rawget(_G, "SettingsPanel")
			if sp and sp.IsShown and sp:IsShown() and HideUIPanel then pcall(HideUIPanel, sp) end
			ME.PlateEditor:Open()
		end)
	return tabs
end

---------------------------------------------------------------------------
-- The window: tabs across the top, two columns of settings under them.
---------------------------------------------------------------------------
local FX = ME.FX
local panel, scroll, menu
local copyFrame -- the copy / paste window (ShowCopy)
local tabs, tabButtons, current = nil, {}, nil
local COLW, GAPX, PADX = 296, 16, 14

local function tipFor(frame, title, text)
	frame:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(title, 1, 1, 1, 1, true)
		if text then GameTooltip:AddLine(text, nil, nil, nil, true) end
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function plainButton(parent, text, width, height)
	return FX.Button(parent, text, width, height or 20)
end

local function valueName(v) return type(v) == "table" and v[1] or tostring(v) end

-- One shared pick-list for the dropdowns.
local function showMenu(anchor, row, onPick)
	if menu and menu:IsShown() and menu.owner == anchor then menu:Hide() return end
	if not menu then
		menu = CreateFrame("Frame", "ClassEverythingOptionsMenu", panel)
		menu:SetFrameStrata("FULLSCREEN_DIALOG")
		menu:EnableMouse(true)
		FX.Menu(menu)
		menu.items = {}
	end
	menu.owner = anchor
	local values = row.values
	local cols = #values > 12 and 2 or 1
	local perCol = math.ceil(#values / cols)
	local w = cols == 2 and 150 or 220
	for i, v in ipairs(values) do
		local b = menu.items[i]
		if not b then
			b = plainButton(menu, "", w, 18)
			menu.items[i] = b
		end
		b:SetSize(w, 18)
		b.text:SetText(valueName(v))
		b:SetSelected(row.tbl[row.key] == i)
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", menu, "TOPLEFT", 4 + math.floor((i - 1) / perCol) * (w + 4), -4 - ((i - 1) % perCol) * 20)
		b:SetScript("OnClick", function() menu:Hide(); onPick(i) end)
		b:Show()
	end
	for i = #values + 1, #menu.items do menu.items[i]:Hide() end
	menu:SetSize(cols * (w + 4) + 4, perCol * 20 + 6)
	menu:ClearAllPoints()
	menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
	menu:Show()
end

local make = {}

function make.check(parent, row)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(COLW, 22)
	b.h = 22
	-- A toggle switch: a track with a knob that slides across.
	local track = b:CreateTexture(nil, "BACKGROUND")
	track:SetSize(26, 12)
	track:SetPoint("LEFT", 2, 0)
	local edge = CreateFrame("Frame", nil, b)
	edge:SetAllPoints(track)
	local border = FX.Border(edge, 1, 1, 1, 1, 0.12)
	local knob = b:CreateTexture(nil, "ARTWORK")
	knob:SetSize(10, 10)
	b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	FX.Font(b.label, 11)
	b.label:SetPoint("LEFT", track, "RIGHT", 8, 0)
	b.label:SetPoint("RIGHT", -2, 0)
	b.label:SetJustifyH("LEFT")
	b.label:SetWordWrap(false)
	b.label:SetText(row.label)
	FX.RowHighlight(b)
	local pos
	local function place(x) knob:ClearAllPoints(); knob:SetPoint("LEFT", track, "LEFT", 1 + x, 0) end
	function b:Refresh(animate)
		local on = row.tbl[row.key] and true or false
		local ar, ag, ab = FX.Accent()
		if on then
			FX.Gradient(track, "HORIZONTAL", ar * 0.6, ag * 0.6, ab * 0.6, 1, ar, ag, ab, 1)
			border:SetColor(ar, ag, ab, 0.6)
			knob:SetColorTexture(1, 1, 1, 1)
		else
			track:SetColorTexture(1, 1, 1, 0.08)
			border:SetColor(1, 1, 1, 0.14)
			knob:SetColorTexture(0.6, 0.62, 0.68, 1)
		end
		local target = on and 14 or 0
		if animate and pos then FX.Tween(self, pos, target, 0.15, place) else place(target) end
		pos = target
		local c = on and FX.UI.text or FX.UI.dim
		self.label:SetTextColor(c[1], c[2], c[3])
	end
	b:SetScript("OnClick", function(self)
		row.tbl[row.key] = not row.tbl[row.key]
		self:Refresh(true)
		apply()
	end)
	tipFor(b, row.label, row.tip)
	return b
end

function make.slider(parent, row)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(COLW, 36)
	f.h = 36
	local label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	label:SetPoint("TOPLEFT", 2, -1)
	label:SetWidth(COLW - 56)
	label:SetJustifyH("LEFT")
	label:SetWordWrap(false)
	label:SetText(row.label)
	local value = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	value:SetPoint("TOPRIGHT", -4, -1)
	local s = CreateFrame("Slider", nil, f)
	s:SetOrientation("HORIZONTAL")
	s:SetSize(COLW - 12, 14)
	s:SetPoint("TOPLEFT", 4, -18)
	s:SetMinMaxValues(row.min, row.max)
	s:SetValueStep(row.step)
	s:SetObeyStepOnDrag(true)
	local track = s:CreateTexture(nil, "BACKGROUND")
	track:SetPoint("LEFT")
	track:SetPoint("RIGHT")
	track:SetHeight(4)
	track:SetColorTexture(1, 1, 1, 0.08)
	local fillTex = s:CreateTexture(nil, "BORDER")
	fillTex:SetPoint("LEFT", track, "LEFT")
	fillTex:SetHeight(4)
	local thumb = s:CreateTexture(nil, "OVERLAY")
	thumb:SetSize(8, 14)
	thumb:SetColorTexture(1, 1, 1, 1)
	s:SetThumbTexture(thumb)
	FX.Font(label, 11)
	label:SetTextColor(unpack(FX.UI.text))
	FX.Font(value, 11)
	local function snap(v) return math.floor(v / row.step + 0.5) * row.step end
	local function show(v)
		value:SetText(row.fmt:format(v))
		local ar, ag, ab = FX.Accent()
		value:SetTextColor(ar, ag, ab)
		local span = row.max - row.min
		local frac = span > 0 and (v - row.min) / span or 0
		fillTex:SetWidth(math.max(1, (COLW - 12) * math.max(0, math.min(1, frac))))
		FX.Gradient(fillTex, "HORIZONTAL", ar * 0.5, ag * 0.5, ab * 0.5, 1, ar, ag, ab, 1)
	end
	local function set(v)
		v = math.max(row.min, math.min(row.max, snap(v)))
		if row.tbl[row.key] ~= v then
			row.tbl[row.key] = v
			apply()
		end
		show(v)
	end
	s:SetScript("OnValueChanged", function(_, v, byUser)
		if byUser then set(v) else show(snap(v)) end
	end)
	-- The wheel changes the value only with Shift held, or once the slider
	-- was clicked; otherwise it scrolls the list as over everything else.
	s:EnableMouseWheel(true)
	local focused = false
	s:HookScript("OnMouseDown", function() focused = true end)
	s:HookScript("OnLeave", function() focused = false end)
	s:SetScript("OnMouseWheel", function(self, delta)
		if not (focused or (IsShiftKeyDown and IsShiftKeyDown())) then
			local p = self:GetParent()
			while p and not (p.GetObjectType and p:GetObjectType() == "ScrollFrame") do p = p:GetParent() end
			local fn = p and p:GetScript("OnMouseWheel")
			if fn then fn(p, delta) end
			return
		end
		set((row.tbl[row.key] or row.min) + delta * row.step)
		self:SetValue(row.tbl[row.key])
	end)
	f.slider, f.Set = s, set
	function f:Refresh()
		s:SetValue(row.tbl[row.key] or row.min)
		show(row.tbl[row.key] or row.min)
	end
	tipFor(s, row.label, (row.tip and (row.tip .. "\n") or "") .. "Drag, or Shift + mouse wheel (or click it, then the wheel).")
	return f
end

function make.dropdown(parent, row)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(COLW, 36)
	f.h = 36
	local label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	label:SetPoint("TOPLEFT", 2, -1)
	label:SetWidth(COLW - 4)
	label:SetJustifyH("LEFT")
	label:SetWordWrap(false)
	label:SetText(row.label)
	FX.Font(label, 11)
	label:SetTextColor(unpack(FX.UI.text))
	local b = plainButton(f, "", COLW - 8, 18)
	b:SetPoint("TOPLEFT", 4, -16)
	b.text:SetJustifyH("LEFT")
	b.text:SetPoint("RIGHT", -18, 0)
	local arrow = b:CreateTexture(nil, "OVERLAY")
	arrow:SetSize(12, 12)
	arrow:SetPoint("RIGHT", -4, 0)
	FX.SetAtlasOr(arrow, "common-dropdown-a-button-open", "Interface\\ChatFrame\\ChatFrameExpandArrow")
	if not FX.HasAtlas("common-dropdown-a-button-open") and arrow.SetRotation then pcall(arrow.SetRotation, arrow, -math.pi / 2) end
	arrow:SetVertexColor(0.75, 0.77, 0.82)
	function f:Refresh()
		b.text:SetText(valueName(row.values[row.tbl[row.key]] or "?"))
	end
	function f.Pick(i)
		row.tbl[row.key] = i
		f:Refresh()
		apply()
	end
	b:SetScript("OnClick", function(self) showMenu(self, row, f.Pick) end)
	tipFor(b, row.label, row.tip)
	f.button = b
	return f
end

function make.button(parent, row)
	local b = plainButton(parent, row.label, COLW, 22)
	b.h = 22
	b.text:SetJustifyH("CENTER")
	b:SetScript("OnClick", function() row.fn() end)
	tipFor(b, row.label, row.tip)
	function b:Refresh() end
	return b
end

function make.custom(parent, row)
	local w = row.build(parent, row)
	w.h = w.h or w:GetHeight() or 40
	return w
end

-- A full-width block changed its height: make room for it in its tab.
local function grow(w, h)
	w.h = h
	w:SetHeight(h)
	local content = w:GetParent()
	if content and w.layoutY then
		local want = w.layoutY + h + 16
		if (content:GetHeight() or 0) < want or w.last then content:SetHeight(want) end
	end
end

local function smallText(parent, font)
	local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
	FX.Font(fs, 11)
	fs:SetJustifyH("LEFT")
	fs:SetWordWrap(false)
	return fs
end

-- "When another add-on does the same thing": each job another loaded
-- add-on also does, and which of the two does it (Providers.lua).
function Options.OverlapsWidget(parent)
	local f = CreateFrame("Frame", nil, parent)
	local width = COLW * 2 + GAPX
	f:SetSize(width, 40)
	f.h, f.last, f.rows = 40, true, {}
	f.intro = smallText(f, "GameFontDisableSmall")
	f.intro:SetPoint("TOPLEFT", 2, -2)
	f.intro:SetWidth(width - 4)
	f.intro:SetText("Class Everything does these by default. Pick the other add-on to leave a job to it.")
	local BW = 150
	local function makeRow(i)
		local r = CreateFrame("Frame", nil, f)
		r:SetSize(width, 22)
		r.label = smallText(r)
		r.label:SetPoint("LEFT", 2, 0)
		r.label:SetWidth(width - BW * 2 - 16)
		r.me = plainButton(r, "Class Everything", BW, 20)
		r.other = plainButton(r, "", BW, 20)
		r.other:SetPoint("RIGHT", r, "RIGHT", -2, 0)
		r.me:SetPoint("RIGHT", r.other, "LEFT", -6, 0)
		f.rows[i] = r
		return r
	end
	function f:Refresh()
		local P = ME.Providers
		local list = P and P.Overlaps and ME.Try(P.Overlaps, P)
		if type(list) ~= "table" then list = {} end
		local y = 20
		for i, o in ipairs(list) do
			local r = self.rows[i] or makeRow(i)
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", 0, -y)
			r.label:SetText(tostring(o.label or o.feature or "?"))
			r.other.text:SetText(tostring(o.other or "Other add-on"))
			local other = o.prefer == "other"
			r.me:SetSelected(not other)
			r.other:SetSelected(other)
			local function pick(who)
				if P and P.Prefer then ME.Call("prefer", P.Prefer, P, o.feature, who) end
				apply()
				f:Refresh()
			end
			r.me:SetScript("OnClick", function() pick("me") end)
			r.other:SetScript("OnClick", function() pick("other") end)
			tipFor(r.other, tostring(o.other or "Other add-on"), "Leave this job to it. Class Everything stops doing it; nothing in the other add-on is changed.")
			r:Show()
			y = y + 24
		end
		for i = #list + 1, #self.rows do self.rows[i]:Hide() end
		if #list == 0 then
			self.intro:SetText("No overlaps found: none of your other add-ons does a job Class Everything also does.")
		else
			self.intro:SetText("Class Everything does these by default. Pick the other add-on to leave a job to it.")
		end
		grow(self, y + 4)
	end
	return f
end

-- The Add-ons tab: recommended add-ons by what they help with, each with a
-- mark for whether you have it (green tick: on; yellow: installed but
-- turned off; grey: not installed).
local MARK = {
	on = { "Interface\\RaidFrame\\ReadyCheck-Ready", "|cff55ff55Installed|r", 1 },
	demand = { "Interface\\RaidFrame\\ReadyCheck-Ready", "|cff55ff55Installed|r |cff888888(loads when needed)|r", 1 },
	off = { "Interface\\RaidFrame\\ReadyCheck-Waiting", "|cffffcc33Installed, turned off|r", 1 },
	missing = { "Interface\\RaidFrame\\ReadyCheck-NotReady", "|cff888888Not installed|r", 0.35 },
}
function Options.AddonsWidget(parent)
	local f = CreateFrame("Frame", nil, parent)
	local width = COLW * 2 + GAPX
	f:SetSize(width, 60)
	f.h, f.last, f.lines, f.heads = 60, true, {}, {}
	f.summary = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	FX.Font(f.summary, 13)
	f.summary:SetJustifyH("LEFT")
	f.summary:SetPoint("TOPLEFT", 2, -2)
	f.summary:SetWidth(width - 130)
	f.copy = plainButton(f, "Copy missing list", 120, 20)
	f.copy:SetPoint("TOPRIGHT", -2, 0)
	f.copy:SetScript("OnClick", function()
		local P = ME.Providers
		Options:ShowCopy(P and ME.Try(P.MissingText, P) or "")
	end)
	tipFor(f.copy, "Copy missing list", "The names of the recommended add-ons you do not have, in a box to copy, to look up on your add-on site or manager.")
	f.key = smallText(f, "GameFontDisableSmall")
	f.key:SetPoint("TOPLEFT", 2, -20)
	f.key:SetWidth(width - 4)
	f.key:SetWordWrap(true)
	f.foot = smallText(f, "GameFontDisableSmall")
	f.foot:SetWidth(width - 4)
	f.foot:SetWordWrap(true)
	f.key:SetText("Green: installed and on. Yellow: installed but turned off (turn it on in the AddOns list at character select). Grey: not installed. None of these is needed; each adds data to the parts named.")
	local function head(i)
		local h = f.heads[i]
		if h then return h end
		h = CreateFrame("Frame", nil, f)
		h:SetSize(width, 34)
		h.title = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		FX.Font(h.title, 12)
		h.title:SetPoint("TOPLEFT", 2, 0)
		h.title:SetJustifyH("LEFT")
		h.title:SetWidth(width - 4)
		h.title:SetWordWrap(false)
		h.why = smallText(h, "GameFontDisableSmall")
		h.why:SetPoint("TOPLEFT", h.title, "BOTTOMLEFT", 0, -2)
		h.why:SetWidth(width - 4)
		h.why:SetWordWrap(true)
		h.line = h:CreateTexture(nil, "ARTWORK")
		h.line:SetColorTexture(1, 1, 1, 0.08)
		h.line:SetHeight(1)
		h.line:SetPoint("TOPLEFT", 0, 4)
		h.line:SetPoint("TOPRIGHT", 0, 4)
		f.heads[i] = h
		return h
	end
	-- One add-on: tick, name and status on the first line, what it adds under it.
	local SW = 190 -- status column
	local function line(i)
		local r = f.lines[i]
		if r then return r end
		r = CreateFrame("Frame", nil, f)
		r:SetSize(width, 32)
		r.icon = r:CreateTexture(nil, "ARTWORK")
		r.icon:SetSize(16, 16)
		r.icon:SetPoint("TOPLEFT", 6, -1)
		r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		FX.Font(r.name, 12)
		r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 6, -1)
		r.name:SetWidth(width - 28 - SW - 8)
		r.name:SetJustifyH("LEFT")
		r.name:SetWordWrap(false)
		r.state = smallText(r)
		r.state:SetPoint("TOPRIGHT", -4, -3)
		r.state:SetWidth(SW)
		r.state:SetJustifyH("RIGHT")
		r.powers = smallText(r, "GameFontDisableSmall")
		r.powers:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -2)
		r.powers:SetWidth(width - 28 - 8)
		r.powers:SetWordWrap(true)
		r:EnableMouse(true)
		f.lines[i] = r
		return r
	end
	function f:Refresh()
		local P = ME.Providers
		local groups, found, total = nil, 0, 0
		if P and P.Recommended then groups, found, total = ME.Try(P.Recommended, P) end
		if type(groups) ~= "table" then groups, found, total = {}, 0, 0 end
		self.summary:SetText(("You have |cff55ff55%d|r of the %d recommended add-ons."):format(found or 0, total or 0))
		local y, li = 20 + math.max(12, self.key:GetStringHeight() or 12) + 12, 0
		for gi, g in ipairs(groups) do
			local h = head(gi)
			h:ClearAllPoints()
			h:SetPoint("TOPLEFT", 0, -y)
			local tag = g.any and (g.have > 0 and "  |TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t |cff55ff55covered|r" or "  |cff888888(any one)|r") or ""
			if g.top then tag = tag .. "  |cff69ccf0recommended|r" end
			h.title:SetText(tostring(g.group) .. tag)
			h.why:SetText(tostring(g.why or ""))
			local hh = 16 + math.max(11, h.why:GetStringHeight() or 11) + 4
			h:SetHeight(hh)
			h:Show()
			y = y + hh
			for _, e in ipairs(g.list) do
				li = li + 1
				local r = line(li)
				r:ClearAllPoints()
				r:SetPoint("TOPLEFT", 0, -y)
				local m = MARK[e.state] or MARK.missing
				r.icon:SetTexture(m[1])
				r.icon:SetAlpha(m[3])
				r.icon:SetDesaturated(e.state == "missing")
				r.name:SetText(tostring(e.name))
				r.name:SetAlpha(e.state == "missing" and 0.6 or 1)
				r.powers:SetText("Adds " .. tostring(e.powers or ""))
				r.state:SetText(m[2])
				tipFor(r, tostring(e.name), ("Adds: %s.\n\n%s"):format(tostring(e.powers or ""),
					e.state == "missing" and "Not installed. Class Everything works without it." or
					e.state == "off" and "Installed but turned off: tick it in the AddOns list at character select." or
					"Installed; Class Everything reads it."))
				local rh = 18 + math.max(11, r.powers:GetStringHeight() or 11) + 5
				r:SetHeight(rh)
				r:Show()
				y = y + rh
			end
			y = y + 10
		end
		for i = #groups + 1, #self.heads do self.heads[i]:Hide() end
		for i = li + 1, #self.lines do self.lines[i]:Hide() end
		-- Jobs another add-on also does are chosen on the Chores tab.
		local n = 0
		local P2 = ME.Providers
		local ov = P2 and P2.Overlaps and ME.Try(P2.Overlaps, P2)
		if type(ov) == "table" then n = #ov end
		self.foot:ClearAllPoints()
		self.foot:SetPoint("TOPLEFT", 2, -y)
		self.foot:SetText(n > 0 and ("%d job%s %s also done by another add-on you have; Class Everything does them unless you pick the other one on the Chores tab (When another add-on does the same thing)."):format(n, n == 1 and "" or "s", n == 1 and "is" or "are")
			or "None of your other add-ons does a job Class Everything also does, so there is nothing to choose (Chores tab).")
		y = y + math.max(12, self.foot:GetStringHeight() or 12) + 6
		grow(self, y)
	end
	return f
end

-- The Profiles tab: switch, create, copy, delete, export and import.
function Options.ProfilesWidget(parent)
	local P = ME.Profiles
	local f = CreateFrame("Frame", nil, parent)
	local width = COLW * 2 + GAPX
	f:SetSize(width, 300)
	f.h, f.last, f.rows = 300, true, {}
	local function say(msg) if msg then ME:Print(msg) end end
	local function line(font)
		local fs = f:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
		FX.Font(fs, 12)
		fs:SetJustifyH("LEFT")
		fs:SetWidth(width - 4)
		return fs
	end
	f.status = line()
	f.status:SetPoint("TOPLEFT", 2, -4)
	f.reload = plainButton(f, "Reload now", 110, 20)
	f.reload:SetScript("OnClick", function() local reload = rawget(_G, "ReloadUI") if reload and not InCombatLockdown() then reload() end end)
	tipFor(f.reload, "Reload now", "Reloads the interface so the profile change takes effect.")
	f.note = line("GameFontDisableSmall")
	FX.Font(f.note, 11)
	f.note:SetText("Using, copying or resetting a profile takes effect after a /reload. Importing settings changes this profile at once.")
	f.listHead = line("GameFontNormal")
	f.listHead:SetText("Profiles")

	local BW = 96
	local function makeRow(i)
		local r = CreateFrame("Frame", nil, f)
		r:SetSize(width, 22)
		r.name = smallText(r)
		r.name:SetPoint("LEFT", 2, 0)
		r.name:SetWidth(width - BW * 3 - 24)
		r.del = plainButton(r, "Delete", BW, 20)
		r.del:SetPoint("RIGHT", -2, 0)
		r.copy = plainButton(r, "Copy into mine", BW, 20)
		r.copy:SetPoint("RIGHT", r.del, "LEFT", -6, 0)
		r.use = plainButton(r, "Use", BW, 20)
		r.use:SetPoint("RIGHT", r.copy, "LEFT", -6, 0)
		tipFor(r.use, "Use", "This character shares that profile from the next /reload: changes made on either character show on both.")
		tipFor(r.copy, "Copy into mine", "Overwrites this character's profile with a copy of that one (after a /reload). Asks first.")
		tipFor(r.del, "Delete", "Removes the profile. Only for profiles no character uses. Asks first.")
		f.rows[i] = r
		return r
	end

	-- New profile: a name box and two buttons.
	f.newHead = line("GameFontNormal")
	f.newHead:SetText("New profile")
	f.newName = CreateFrame("EditBox", nil, f)
	f.newName:SetSize(200, 20)
	f.newName:SetAutoFocus(false)
	f.newName:SetFontObject("GameFontHighlightSmall")
	f.newName:SetTextInsets(6, 6, 0, 0)
	f.newName:SetMaxLetters(40)
	local nbg = f.newName:CreateTexture(nil, "BACKGROUND")
	nbg:SetAllPoints()
	nbg:SetColorTexture(1, 1, 1, 0.05)
	FX.Border(f.newName, 1, 1, 1, 1, 0.12)
	f.newName:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	f.newName:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	local function create(fromMine)
		local ok, msg = P:Create(f.newName:GetText(), fromMine)
		say(msg)
		if ok then f.newName:SetText("") end
		f:Refresh()
	end
	f.newDefault = plainButton(f, "New with default settings", 170, 20)
	f.newDefault:SetScript("OnClick", function() create(false) end)
	f.newCopy = plainButton(f, "New as a copy of mine", 170, 20)
	f.newCopy:SetScript("OnClick", function() create(true) end)

	-- Sharing settings as text.
	f.shareHead = line("GameFontNormal")
	f.shareHead:SetText("Share settings")
	f.export = plainButton(f, "Export this profile", 170, 22)
	f.export:SetScript("OnClick", function() Options:ExportProfile() end)
	tipFor(f.export, "Export this profile", "Opens this profile's settings as text to copy (Ctrl+C) and keep or paste on another character (/ce profile export).")
	f.import = plainButton(f, "Import settings...", 170, 22)
	f.import:SetScript("OnClick", function() Options:ImportProfile() end)
	tipFor(f.import, "Import settings", "Paste text made by Export. Only settings Class Everything knows are taken; this profile changes at once, with an Undo (/ce profile import).")
	f.reset = plainButton(f, "Reset this profile...", 170, 22)
	f.reset:SetScript("OnClick", function() Options:Profile("reset") end)
	tipFor(f.reset, "Reset this profile", "Every setting back to its default after a /reload. Asks first, with an Undo until then.")

	function f:Refresh()
		if not P then return end
		local pending = ME.pendingProfile or ME.root.chars[ME.charKey]
		local status = ("This character uses the profile |cff69ccf0%s|r."):format(tostring(ME.profileName))
		local reload = P:NeedsReload()
		if reload then
			status = status .. ((pending and pending ~= ME.profileName) and ("  |cffffd100Switches to %s after a /reload.|r"):format(pending)
				or "  |cffffd100Changes show after a /reload.|r")
		end
		self.status:SetText(status)
		self.reload:ClearAllPoints()
		self.reload:SetPoint("TOPRIGHT", self, "TOPRIGHT", -2, -2)
		self.reload:SetShown(reload)
		self.status:SetWidth(width - (reload and 120 or 4))
		local y = 4 + math.max(20, self.status:GetStringHeight() or 14) + 6
		self.note:ClearAllPoints()
		self.note:SetPoint("TOPLEFT", 2, -y)
		y = y + math.max(14, self.note:GetStringHeight() or 14) + 12
		self.listHead:ClearAllPoints()
		self.listHead:SetPoint("TOPLEFT", 2, -y)
		y = y + 20
		local list = P:List()
		for i, p in ipairs(list) do
			local r = self.rows[i] or makeRow(i)
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", 0, -y)
			local who = #p.users > 0 and ("  |cff888888used by " .. table.concat(p.users, ", ") .. "|r") or "  |cff888888not used|r"
			r.name:SetText((p.current and "|cff69ccf0" .. p.name .. "|r  (this character)" or p.name) .. who)
			local mine = p.current
			r.use:SetEnabled(not mine and p.name ~= pending)
			r.copy:SetEnabled(not mine)
			r.del:SetEnabled(not mine and #p.users == 0)
			r.use:SetScript("OnClick", function() local _, msg = P:Use(p.name) say(msg) f:Refresh() end)
			r.copy:SetScript("OnClick", function() Options:Profile("copy " .. p.name) end)
			r.del:SetScript("OnClick", function() Options:Profile("delete " .. p.name) end)
			r:Show()
			y = y + 24
		end
		for i = #list + 1, #self.rows do self.rows[i]:Hide() end
		y = y + 10
		self.newHead:ClearAllPoints()
		self.newHead:SetPoint("TOPLEFT", 2, -y)
		y = y + 20
		self.newName:ClearAllPoints()
		self.newName:SetPoint("TOPLEFT", 2, -y)
		self.newDefault:ClearAllPoints()
		self.newDefault:SetPoint("LEFT", self.newName, "RIGHT", 8, 0)
		self.newCopy:ClearAllPoints()
		self.newCopy:SetPoint("LEFT", self.newDefault, "RIGHT", 6, 0)
		y = y + 34
		self.shareHead:ClearAllPoints()
		self.shareHead:SetPoint("TOPLEFT", 2, -y)
		y = y + 20
		self.export:ClearAllPoints()
		self.export:SetPoint("TOPLEFT", 2, -y)
		self.import:ClearAllPoints()
		self.import:SetPoint("LEFT", self.export, "RIGHT", 6, 0)
		self.reset:ClearAllPoints()
		self.reset:SetPoint("LEFT", self.import, "RIGHT", 6, 0)
		grow(self, y + 30)
	end
	return f
end

-- Profile text to copy.
function Options:ExportProfile()
	Options:ShowCopy(ME.Profiles:Export())
end

-- A box to paste profile text into; imports it with an Undo.
function Options:ImportProfile()
	Options:ShowInput("Import settings - paste with Ctrl+V",
		"Paste text made by Export (it starts with ClassEverything1:), then press Import. Only known settings are taken.",
		function(text)
			local undo, info = ME.Profiles:Import(text)
			if not undo then
				ME:Print("|cffff5555Not imported:|r " .. tostring(info))
				return
			end
			if copyFrame then copyFrame:Hide() end
			ME.Tools:Remember("importing settings", undo)
			ME:Print(("Settings imported into '%s'%s. /ce undo puts the old ones back."):format(tostring(ME.profileName),
				(tonumber(info) or 0) > 0 and (" (%d unknown entries left out)"):format(info) or ""))
			Options:RefreshPage()
		end)
end

local TAB_ICON = {
	["HUD"] = "Interface\\Icons\\Spell_Frost_FrostBolt02", ["Layout"] = "Interface\\Icons\\INV_Misc_EngGizmos_17", ["Reactions"] = "Interface\\Icons\\Spell_Frost_IceShock",
	["Nameplates"] = "Interface\\Icons\\Spell_Frost_FrostArmor02", ["XP"] = "Interface\\Icons\\Spell_Holy_MagicalSentry",
	["Alerts"] = "Interface\\Icons\\Spell_Nature_WispSplode", ["Reminders"] = "Interface\\Icons\\INV_Drink_07",
	["Loot & gear"] = "Interface\\Icons\\INV_Misc_Coin_01", ["Gathering"] = "Interface\\Icons\\INV_Misc_Flower_02",
	["Group"] = "Interface\\Icons\\INV_Misc_GroupLooking", ["Chores"] = "Interface\\Icons\\INV_Misc_Bag_08",
	["Profiles"] = "Interface\\Icons\\INV_Misc_Note_02",
	["Add-ons"] = "Interface\\Icons\\INV_Misc_Gear_01",
}

-- Lays rows out in two columns inside `content`. kind "search" uses each
-- row's own search widget, so the same setting can show in both places.
-- heads: a pool of heading font strings and lines to reuse (search).
local function layout(t, content, search, heads)
	local y, col, rowH = 4, 0, 0
	local used = 0
	local function newline()
		if col > 0 then y = y + rowH + 4 end
		col, rowH = 0, 0
	end
	for _, row in ipairs(t.rows) do
		if row.kind == "head" then
			newline()
			y = y + 8
			local fs, line
			if heads and heads[used + 1] then
				fs, line = heads[used + 1][1], heads[used + 1][2]
			else
				fs = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
				FX.Font(fs, 13)
				line = content:CreateTexture(nil, "ARTWORK")
				line:SetHeight(1)
				if heads then heads[used + 1] = { fs, line } end
			end
			used = used + 1
			fs:ClearAllPoints()
			fs:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
			fs:SetText(row.label)
			local ar, ag, ab = FX.Accent()
			fs:SetTextColor(ar, ag, ab)
			FX.Gradient(line, "HORIZONTAL", ar, ag, ab, 0.5, ar, ag, ab, 0)
			line:ClearAllPoints()
			line:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(y + 16))
			line:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -(y + 16))
			fs:Show()
			line:Show()
			y = y + 22
		elseif row.wide then
			newline()
			local w = make[row.kind](content, row)
			w:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
			w.layoutY = y
			t.widgets[#t.widgets + 1] = w
			y = y + w.h + 4
		else
			local w
			if search then
				row.searchWidget = row.searchWidget or make[row.kind](content, row)
				w = row.searchWidget
				w:ClearAllPoints()
				w:Show()
			else
				w = make[row.kind](content, row)
			end
			w:SetPoint("TOPLEFT", content, "TOPLEFT", col * (COLW + GAPX), -y)
			t.widgets[#t.widgets + 1] = w
			rowH = math.max(rowH, w.h)
			if col == 1 then newline() else col = 1 end
		end
	end
	newline()
	content:SetHeight(y + 12)
	if heads then for i = used + 1, #heads do heads[i][1]:Hide(); heads[i][2]:Hide() end end
end

local function buildTab(t)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(COLW * 2 + GAPX, 10)
	layout(t, content)
	t.content = content
end

---------------------------------------------------------------------------
-- Search: every setting whose name or description contains the text
---------------------------------------------------------------------------
local searchTab, searchHeads = nil, {}

function Options:Search(text)
	if not panel or not tabs then return end
	text = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	if text == "" then
		if searchTab and searchTab.content then searchTab.content:Hide() end
		Options.searching = nil
		if not Options.onProfiles then Options:SelectTab(current or 1) end
		return
	end
	if menu then menu:Hide() end
	Options:HideProfiles()
	if not searchTab then
		searchTab = { name = "Search", rows = {}, widgets = {} }
		searchTab.content = CreateFrame("Frame", nil, scroll)
		searchTab.content:SetSize(COLW * 2 + GAPX, 10)
	end
	-- Hide what the last search showed.
	for _, w in ipairs(searchTab.widgets) do w:Hide() end
	for _, h in ipairs(searchHeads) do h[1]:Hide(); h[2]:Hide() end
	searchTab.rows, searchTab.widgets = {}, {}
	local found = 0
	for _, t in ipairs(tabs) do
		local hits = {}
		for _, row in ipairs(t.rows) do
			if row.kind ~= "head" and not row.wide then
				local hay = ((row.label or "") .. " " .. (row.tip or "")):lower()
				if hay:find(text, 1, true) then hits[#hits + 1] = row end
			end
		end
		if #hits > 0 then
			searchTab.rows[#searchTab.rows + 1] = { kind = "head", label = t.name }
			for _, row in ipairs(hits) do searchTab.rows[#searchTab.rows + 1] = row end
			found = found + #hits
		end
	end
	if found == 0 then searchTab.rows[1] = { kind = "head", label = "Nothing matches \"" .. text .. "\"" } end
	-- Headings come from a pool: the same font strings are reused each search.
	layout(searchTab, searchTab.content, true, searchHeads)
	for k, other in ipairs(tabs) do
		if other.content then other.content:Hide() end
		tabButtons[k]:SetSelected(false)
	end
	searchTab.content:Show()
	scroll:SetScrollChild(searchTab.content)
	scroll:SetVerticalScroll(0)
	for _, w in ipairs(searchTab.widgets) do w:Refresh() end
	Options.searching = found
end

-- Puts every setting on the current tab back to its default.
local function defaultsOf(tbl)
	local function walk(live, def)
		if live == tbl then return def end
		for k, v in pairs(live) do
			if type(v) == "table" and type(def[k]) == "table" then
				local r = walk(v, def[k])
				if r then return r end
			end
		end
	end
	return walk(ME.db, ME.defaults)
end

-- Resets tab t now; returns a function that puts the old values back.
local function resetTab(t)
	local before = {}
	local function reset(tbl, key)
		local def = defaultsOf(tbl)
		local d = def and def[key]
		if d == nil then return end
		local old = tbl[key]
		before[#before + 1] = { tbl, key, type(old) == "table" and CopyTable(old) or old }
		-- Table settings (colours) get a fresh copy of the default.
		tbl[key] = type(d) == "table" and CopyTable(d) or d
	end
	for _, row in ipairs(t.rows) do
		if row.tbl and row.key then reset(row.tbl, row.key) end
	end
	for _, e in ipairs(t.extra or {}) do reset(e.tbl, e.key) end
	apply()
	return function()
		for _, b in ipairs(before) do b[1][b[2]] = b[3] end
		apply()
		if panel and panel:IsShown() then Options:SelectTab(current or 1) end
	end
end
Options.ResetTabNow = resetTab

-- Resets the current tab at once (returns an undo function); the button
-- asks first (ConfirmResetTab).
function Options:ResetTab()
	local t = tabs and tabs[current or 1]
	if not t then return end
	local undo = resetTab(t)
	Options:SelectTab(current or 1)
	ME:Print(("\"%s\" settings are back to their defaults."):format(t.name))
	return undo
end

function Options:ConfirmResetTab()
	if Options.onProfiles then ME:Print("The Profiles page has its own Reset this profile button.") return end
	local t = tabs and tabs[current or 1]
	if not t then return end
	if t.noReset then ME:Print(("The \"%s\" tab has no settings to reset."):format(t.name)) return end
	local function run() return Options:ResetTab() end
	ME.Confirm(("Put every setting on the \"%s\" tab back to its default?"):format(t.name), run,
		{ yes = "Reset", what = ("resetting the \"%s\" tab"):format(t.name), done = ("\"%s\" is back to its defaults."):format(t.name) })
end

-- The Profiles page: opened by its button at the top, like a tab of its own.
local profilesTab
function Options:HideProfiles()
	Options.onProfiles = nil
	if profilesTab and profilesTab.content then profilesTab.content:Hide() end
	if panel and panel.profilesBtn then panel.profilesBtn:SetSelected(false) end
end

function Options:ShowProfiles()
	if not panel or not tabs then return end
	if menu then menu:Hide() end
	if searchTab and searchTab.content then searchTab.content:Hide() end
	Options.onProfiles = true
	if Options.searching and panel.search then
		Options.searching = nil
		panel.search:SetText("")
	end
	if not profilesTab then
		profilesTab = { name = "Profiles", widgets = {},
			rows = { { kind = "custom", wide = true, label = "Profiles", build = function(p, row) return Options.ProfilesWidget(p, row) end } } }
		profilesTab.content = CreateFrame("Frame", nil, scroll)
		profilesTab.content:SetSize(COLW * 2 + GAPX, 10)
		layout(profilesTab, profilesTab.content)
	end
	for k, other in ipairs(tabs) do
		if other.content then other.content:Hide() end
		tabButtons[k]:SetSelected(false)
	end
	profilesTab.content:Show()
	scroll:SetScrollChild(profilesTab.content)
	scroll:SetVerticalScroll(0)
	for _, w in ipairs(profilesTab.widgets) do w:Refresh() end
	if panel.profilesBtn then panel.profilesBtn:SetSelected(true) end
end

-- Redraws whatever page is showing (after a profile change).
function Options:RefreshPage()
	if not (panel and panel:IsShown()) then return end
	if Options.onProfiles then Options:ShowProfiles() elseif current then Options:SelectTab(current) end
end

-- Opens the options on the tab with this name (/ce addons).
function Options:OpenTab(name)
	if InCombatLockdown() then ME:Print("Options can't be opened in combat.") return end
	if not (panel and panel:IsShown()) then Options:Open() end
	if not tabs then return end
	for i, t in ipairs(tabs) do
		if t.name == name then Options:SelectTab(i) return i end
	end
end

function Options:SelectTab(i)
	if not panel or not tabs[i] then return end
	Options:HideProfiles()
	if menu then menu:Hide() end
	if searchTab and searchTab.content then searchTab.content:Hide() end
	if Options.searching and panel.search then
		Options.searching = nil
		panel.search:SetText("")
	end
	current = i
	local t = tabs[i]
	if not t.content then buildTab(t) end
	for k, other in ipairs(tabs) do
		if other.content then other.content:SetShown(k == i) end
		tabButtons[k]:SetSelected(k == i)
	end
	scroll:SetScrollChild(t.content)
	scroll:SetVerticalScroll(0)
	for _, w in ipairs(t.widgets) do w:Refresh() end
end

-- Fills in the window the first time it is shown (it has its size by then).
local function fill()
	if tabs then return end
	tabs = define()
	Options.tabs = tabs
	local width = panel:GetWidth() or 0
	if width < 300 then width = 660 end
	COLW = math.max(220, math.floor((width - PADX * 2 - 26 - GAPX) / 2))

	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	FX.Font(title, 15)
	title:SetPoint("TOPLEFT", PADX, -8)
	title:SetText(ME.FX.Title() .. "  |cff888888" .. tostring(ME.version) .. "|r")
	local logo = panel:CreateTexture(nil, "ARTWORK")
	logo:SetSize(18, 18)
	logo:SetPoint("TOPLEFT", PADX, -6)
	logo:SetTexture(ME.ICON)
	title:ClearAllPoints()
	title:SetPoint("LEFT", logo, "RIGHT", 6, 0)

	-- Search box and "reset this tab", top right.
	local reset = plainButton(panel, "Reset this tab", 100, 20)
	reset:SetPoint("TOPRIGHT", -PADX, -6)
	reset.text:SetJustifyH("CENTER")
	reset:SetScript("OnClick", function() Options:ConfirmResetTab() end)
	tipFor(reset, "Reset this tab", "Puts every setting on the tab you are looking at back to its default (colours too). Asks first; Undo puts them back.")
	local search = CreateFrame("EditBox", "ClassEverythingOptionsSearch", panel)
	search:SetSize(170, 20)
	search:SetPoint("RIGHT", reset, "LEFT", -8, 0)
	search:SetAutoFocus(false)
	search:SetFontObject("GameFontHighlightSmall")
	search:SetTextInsets(22, 6, 0, 0)
	local sbg = search:CreateTexture(nil, "BACKGROUND")
	sbg:SetAllPoints()
	sbg:SetColorTexture(1, 1, 1, 0.05)
	local sborder = FX.Border(search, 1, 1, 1, 1, 0.1)
	search:SetScript("OnEditFocusGained", function() local r, g, b = FX.Accent(); sborder:SetColor(r, g, b, 0.8) end)
	search:SetScript("OnEditFocusLost", function() sborder:SetColor(1, 1, 1, 0.1) end)
	local glass = search:CreateTexture(nil, "ARTWORK")
	glass:SetSize(14, 14)
	glass:SetPoint("LEFT", 4, 0)
	glass:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
	local ph = search:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	ph:SetPoint("LEFT", 22, 0)
	ph:SetText("Search settings")
	local pendingSearch
	search:SetScript("OnTextChanged", function(self)
		local text = self:GetText() or ""
		ph:SetShown(text == "")
		if pendingSearch then return end
		pendingSearch = true
		ME.After(0.3, function()
			pendingSearch = false
			Options:Search(self:GetText() or "")
		end)
	end)
	search:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
	search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	panel.search = search
	-- Profiles: a page of its own, left of the search box.
	local prof = FX.Button(panel, "Profiles", 80, 20, { icon = "Interface\\Icons\\INV_Misc_Note_02" })
	prof:SetPoint("RIGHT", search, "LEFT", -8, 0)
	prof:SetScript("OnClick", function() if Options.onProfiles then Options:SelectTab(current or 1) else Options:ShowProfiles() end end)
	tipFor(prof, "Profiles", "Switch, create, copy and delete profiles; export your settings as text or import them (/ce profiles).")
	panel.profilesBtn = prof

	-- Tabs in two rows.
	local perRow = math.ceil(#tabs / 2)
	local tw = math.floor((width - PADX * 2 - (perRow - 1) * 4) / perRow)
	for i, t in ipairs(tabs) do
		local b = FX.Button(panel, t.name, tw, 24, { tab = true, icon = TAB_ICON[t.name] })
		local col, r = (i - 1) % perRow, math.floor((i - 1) / perRow)
		b:SetPoint("TOPLEFT", panel, "TOPLEFT", PADX + col * (tw + 4), -32 - r * 26)
		b:SetScript("OnClick", function() Options:SelectTab(i) end)
		tabButtons[i] = b
	end

	scroll = CreateFrame("ScrollFrame", "ClassEverythingOptionsScroll", panel, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", PADX, -90)
	scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -PADX - 22, 10)
	local want = 1
	for i, t in ipairs(tabs) do if t.name == ME.root.optionsTab or i == ME.root.optionsTab then want = i end end
	Options:SelectTab(want)
end

local function buildPanel()
	-- The core made the empty page in the game's options (Packs.lua).
	panel, category = ME:OptionsPage()
	panel:SetScript("OnShow", function()
		fill()
		if current then Options:SelectTab(current) end
	end)
	panel:SetScript("OnHide", function()
		if menu then menu:Hide() end
		if current and tabs then ME.root.optionsTab = tabs[current] and tabs[current].name end
	end)
	if not category then
		-- No settings panel on this client: a window of its own.
		panel:SetSize(680, 560)
		panel:SetPoint("CENTER")
		panel:SetFrameStrata("DIALOG")
		panel:EnableMouse(true)
		FX.Window(panel, { header = 30, accent = { 0.41, 0.8, 0.94 } })
		if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingOptions") end
	end
end

function Options:Open()
	if InCombatLockdown() then
		ME:Print("Options can't be opened in combat.")
		return
	end
	if category and Settings.OpenToCategory then
		Settings.OpenToCategory(category:GetID())
	elseif panel then
		panel:SetShown(not panel:IsShown())
	end
end

---------------------------------------------------------------------------
-- Diagnostics: prints what this client lets the addon read.
---------------------------------------------------------------------------
local function yn(v)
	if v == nil then return "|cff888888n/a|r" end
	if ME.issecret(v) then return "|cffff5555hidden|r" end
	return v and "|cff55ff55yes|r" or "|cffffaa33no|r"
end

-- Runs kept for the copy window (newest last).
local diagRuns = {}

local function stripColors(str)
	return (str:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

function Options:Diagnose(quiet)
	local lines = {}
	local function p(...)
		local parts = {}
		for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
		local line = table.concat(parts, " ")
		lines[#lines + 1] = line
		if not quiet then print(line) end
	end
	p("Class Everything diagnostics")
	if ME.Errors then
		local n, now = ME.Errors:Count()
		p(("  errors logged: %d distinct, %d this session%s"):format(n, now, n > 0 and " (/ce errors to copy them)" or ""))
	end
	if ME.Focus then
		local names = {}
		for _, f in ipairs(ME.Focus.ExternalFrames()) do names[#names + 1] = tostring(f.GetName and f:GetName() or "?") end
		p(("  herb run focus mode: %s, fading now: %s, other panels faded: %s"):format(ME.db.routes.focus ~= false and "on" or "off",
			yn(ME.Focus:Active()), #names > 0 and table.concat(names, ", ") or "none found"))
	end
	p("  client:", (select(4, GetBuildInfo())), "project:", tostring(WOW_PROJECT_ID),
		"Forever:", yn(WOW_PROJECT_CAMELOT ~= nil and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT))
	do
		local t = {}
		for i, tree in ipairs(ME.trees) do t[i] = ("%s %d"):format(tree.name, tree.points) end
		p("  spec:", ME.spec, ("(%s, detected: %s)"):format(#t > 0 and table.concat(t, " / ") or "no talent trees read", tostring(ME.specDetected)))
		local parts = {}
		for name, part in pairs(ME.PARTS) do parts[#parts + 1] = name .. (part.loaded and " loaded" or part.why and (" failed: " .. part.why) or " not loaded") end
		table.sort(parts)
		p("  class:", tostring(ME.class), "| parts:", table.concat(parts, ", "))
	end
	p("  in combat:", yn(ME.state.inCombat), "enemies:", ME.state.enemies,
		"within 10 yd:", (ME.state.enemies or 0) == 0 and "-" or (ME.state.closeKnown and ME.state.close or "unknown"), "aggro:", yn(ME.state.aggro))
	p("  health readable:", yn(not ME.issecret(UnitHealth("player"))),
		"mana readable:", yn(not ME.issecret(UnitPower("player", 0))))
	if C_Secrets then
		p("  auras hidden now:", yn(ME.Try(C_Secrets.ShouldAurasBeSecret)),
			"cooldowns hidden now:", yn(ME.Try(C_Secrets.ShouldCooldownsBeSecret)))
	end
	p("  click on key down (ActionButtonUseKeyDown):", tostring(ME.Try(C_CVar and C_CVar.GetCVar, "ActionButtonUseKeyDown")),
		"sheep keys routed to focus:", ME.SheepButton and table.concat(ME.SheepButton.routedKeys or {}, " ") or "-")
	for _, line in ipairs(ME.clickTrace or {}) do p("    click:", line) end
	p("  health curve API:", yn(UnitHealthPercent ~= nil and C_CurveUtil ~= nil),
		"duration objects:", yn(C_Spell.GetSpellCooldownDuration ~= nil))
	if ME.isMage and C_Secrets and C_Secrets.ShouldSpellAuraBeSecret then
		local parts = {}
		for _, key in ipairs({ "Clearcasting", "MissileBarrage", "FingersOfFrost", "HeatingUp" }) do
			local def = ME.Spells.DEFS[key]
			parts[#parts + 1] = key .. " " .. yn(ME.Try(C_Secrets.ShouldSpellAuraBeSecret, def[2]))
		end
		p("  proc auras hidden now:", table.concat(parts, ", "))
	end
	if ME.isMage then p("  mana cost readable:", yn(ME.ManaCost(ME.FirstKnown("Frostbolt", "Fireball") or "Fireball") ~= nil),
		"Heating Up stacks:", ME.HeatingUpStacks(), "Arcane Blast stacks:", ME.ArcaneBlastStacks(),
		"Winter's Chill:", ME.WintersChill()) end
	if ME.Fight and ME.Fight.kit then
		local F = ME.Fight
		p("  talent tree in use:", tostring(ME.spec), "| form or stance:", tostring(F.form() or "none"), "| combo points:", tostring(F.combo()),
			"| in a group:", yn(F.grouped()), "| role:", tostring(F.role() or "none"), "| heal rows:", yn(F.healing()))
		p("  own effects on enemies:", ME.Track:Describe())
		local r = ME.Rotation:Build()
		local q = {}
		for i, e in ipairs(r and r.queue or {}) do q[i] = ("%s (%s)"):format(tostring(e.key), tostring(e.reason)) end
		p("  suggested now:", #q > 0 and table.concat(q, " > ") or "nothing")
	end
	-- Cooldown and cast-time signals the rotation depends on in combat.
	if ME.isMage then
		local key = ME.FirstKnown("FireBlast", "FrostNova", "Frostbolt")
		local id = key and ME.Spell(key)
		local cd = id and ME.Try(C_Spell.GetSpellCooldown, id)
		local info = id and ME.Try(C_Spell.GetSpellInfo, id)
		local ready, why = ME.Ready(key or "Frostbolt")
		p(("  %s: on-cooldown flag readable: %s, cast time readable: %s, ready: %s%s"):format(tostring(key),
			yn(cd and cd.isActive ~= nil and not ME.issecret(cd.isActive)),
			yn(info and info.castTime ~= nil and not ME.issecret(info.castTime)),
			tostring(ready), why and (" (" .. why .. ")") or ""))
		p("  wand equipped:", yn(ME.HasWand()), "target casting seen:", yn(ME.state.targetCasting))
		local st = ME.state
		p("  target looks like a caster:", yn(ME.TargetIsCaster()), "healer in group:", yn(ME.HealerInGroup()),
			"corpse usable for Cannibalize:", yn(ME.CannibalizeCorpse()), "corpse type hidden:", yn(st.corpseTypeHidden))
		p(("  sheep: %ds left, following %s, target signal %s, last break: %s"):format(ME.SheepRemaining(),
			tostring(st.sheepUnit or ("nothing (re-sheep uses " .. tostring(st.lastSheepUnit or "previous target") .. ")")),
			st.sheepSignal == nil and "not checked" or (st.sheepSignal and "usable" or "not usable"),
			st.sheepBrokeWhy or "none"))
	end
	-- Talents actually taken (drives talent-specific rotation rules).
	do
		local parts = {}
		for id, rank in pairs(ME.talents or {}) do
			parts[#parts + 1] = (ME.Spells.SpellName(id) or tostring(id)) .. " " .. rank
		end
		table.sort(parts)
		p("  talents read:", yn(ME.talentsRead), #parts > 0 and table.concat(parts, ", ") or "")
	end
	-- Settings and setup that silently change what the addon can do.
	do
		local off = ME.EnemyNameplatesOff()
		p("  enemy nameplates on (needed to count enemies for AoE):", yn(off == nil and nil or not off))
		if ME.Plates and ME.Plates.Describe then p("  nameplates:", ME.Plates:Describe()) end
		if ME.Value then p("  prices:", ME.Value:Describe()) end
		if ME.Providers then p("  other addons:", ME.Providers:Describe()) end
		if ME.QuestMarks then p("  quest marks:", ME.QuestMarks:Describe()) end
		if ME.LowRank then p("  rank check:", ME.LowRank:Describe()) end
		if ME.Procs then p("  game-drawn procs:", ME.Procs:Describe()) end
		if ME.Extras then p("  extras:", ME.Extras:Describe()) end
		if ME.Providers then
			local y = ME.Providers:Yielded()
			p("  left to other addons (your choice):", #y > 0 and table.concat(y, ", ") or "nothing")
		end
		if ME.Farm and ME.Farm.Describe then p("  farm:", ME.Farm:Describe()) end
		if ME.Dungeon then
			local n, wait = ME.Dungeon:HourCount()
			p("  dungeons:", ("%d saved runs, %d instances this hour%s, loot history API %s"):format(#(ME.Farm.Data().runs or {}), n,
				wait and (" (next slot in " .. ME.Dungeon.Clock(wait) .. ")") or "", rawget(_G, "C_LootHistory") and "available" or "missing"))
		end
		if ME.HerbMap then p("  herb map:", ME.HerbMap:Describe()) end
		if ME.Shield then p("  shield:", ME.Shield:Describe()) end
		if ME.XPBuffs then p("  XP buffs:", ME.XPBuffs:Diag()) end
		if ME.TalentGuide then
			local s = ME.TalentGuide:Status()
			p("  talent guide:", s and ("%s, %d spent, %d to spend, next %s"):format(s.build[1], s.spent, s.left, s.path[1] and ME.TalentGuide.Label(s.path[1]) or "nothing") or "talents not read")
		end
		if ME.Range and ME.Range.Describe then
			p("  range:", ME.Range:Describe())
			if UnitExists("target") then
				local exact = ME.Range:Exact("target")
				local lo, hi = ME.Range:Get("target")
				p("  target distance:", lo and ME.Range:Format(lo, hi) or "unknown", "yd; exact:",
					exact and ("%.1f yd"):format(exact) or "not given by the client")
			end
		end
		local unbound = {}
		if ME.isMage then
		for _, key in ipairs({ "Frostbolt", "Fireball", "FireBlast", "IceLance", "FrostNova", "ArcaneMissiles", "ArcaneExplosion",
			"ConeOfCold", "Blizzard", "Flamestrike", "Pyroblast", "Scorch", "ArcaneBlast", "ArcaneWrath", "Counterspell",
			"Polymorph", "IceBarrier", "IceBlock", "ManaShield", "Evocation", "Blink", "ColdSnap", "Shoot",
			"PresenceOfMind", "ArcanePower", "FireballR1" }) do
			if ME.Known(key) and not ME.Keybind(key) then unbound[#unbound + 1] = key end
		end
		p("  suggested spells with no keybind found:", #unbound > 0 and table.concat(unbound, ", ") or "none")
		end
		if C_Secrets and C_Secrets.GetPowerTypeSecrecy and C_Secrets.GetSpellAuraSecrecy then
			local names = { [0] = "never hidden", [1] = "always hidden", [2] = "hidden in combat" }
			local function level(v) return names[ME.Plain(v, -1)] or "?" end
			p("  secrecy: mana", level(ME.Try(C_Secrets.GetPowerTypeSecrecy, 0)),
				"| Clearcasting", level(ME.Try(C_Secrets.GetSpellAuraSecrecy, 12536)),
				"| Fingers of Frost", level(ME.Try(C_Secrets.GetSpellAuraSecrecy, 400669)))
		end
	end
	if ME.isMage then
		local function lvl(id)
			local v = C_Secrets and C_Secrets.GetSpellAuraSecrecy and ME.Try(C_Secrets.GetSpellAuraSecrecy, id)
			return ({ [0] = "never hidden", [1] = "always hidden", [2] = "hidden in combat" })[ME.Plain(v, -1)] or "?"
		end
		local d = ME.HasBuff("DampenMagic")
		p(("  Dampen Magic: buff %s, remembered %ds, game hides it: %s"):format(
			d == nil and "can't tell" or (d and "seen" or "not on you"), ME.RememberedLeft("Dampen"),
			lvl(ME.Spell("DampenMagic") or 604)))
	end
	if ME.Nodes then
		local find, attached = ME.Nodes:Status()
		p(("  herb/ore icons: addon option %s, game setting %s, sparkles: %s, last search: %s, attached: %s"):format(
			ME.db.qol.nodeIcons and "on" or "off", ME.Nodes.GameShowsObjectIcons() and "on" or "off",
			ME.db.qol.nodeFX and "on" or "off", find, yn(attached)))
		if ME.Nodes.InteractKeyOff() then
			p("  |cffff5555the game's 'Enable Interact Key' is off: nodes are only marked for gamepads. /ce herbicons fixes it.|r")
		end
		p("  interact settings:", ME.QoL:NodeCVarReport(),
			"| node marked now:", yn(ME.Bool(ME.Try(UnitIsGameObject, "softinteract"))))
	end
	if ME.LiveNodes then
		local st = ME.LiveNodes:Status()
		local now = st.marked == nil and "nothing" or (st.marked == false and "an object, not a herb") or (st.marked == true and "a herb (name hidden)") or (ME.Herbs.NodeInfo(st.marked) or "a herb")
		p(("  live herb detection: %s, works here: %s, range %d yd | this session %d herbs up, %d spots empty (all time %d / %d) | marked now: %s%s"):format(
			st.on and "on" or "off", st.proven and "yes" or "not shown yet", st.range, st.herbs, st.empties, st.allHerbs, st.allEmpties, now,
			st.off and (" | switched off: " .. st.off) or ""))
		if st.on and st.keyOff then p("  |cffff5555live herb detection cannot work while the game's Interact Key is off (/ce herbicons).|r") end
	end
	if ME.isMage then
		local get = (C_CVar and C_CVar.GetCVar) or GetCVar
		p(("  Fingers of Frost: talent %d, estimate %d charge(s) | buff-gained events seen %d, guesses %d | game combat text %s, auras %s"):format(
			ME.TalentRank(400647, 0), ME.FingersEstimate(), ME.seen.auraStarts or 0, ME.seen.fofGuesses or 0,
			tostring(get and ME.Try(get, "enableFloatingCombatText")), tostring(get and ME.Try(get, "floatingCombatTextAuras_v2"))))
	end
	-- What the game has actually sent this session.
	do
		local seen = ME.seen
		for _, line in ipairs(ME.PerfReport and ME.PerfReport(6) or {}) do p("  performance: " .. line) end
		p(("  events this session: own casts %d, target casts %d, focus casts %d, aura updates %d, proc glows %d"):format(
			seen.casts, seen.targetCasts, seen.focusCasts, seen.auraEvents, seen.glows))
		local unknown = {}
		for name in pairs(seen.unknown) do unknown[#unknown + 1] = name end
		table.sort(unknown)
		p("  casts the addon does not recognise:", #unknown > 0 and table.concat(unknown, ", ") or "none")
		local extra = ME.isMage and ME.Spells.Uncatalogued() or {}
		if ME.isMage then p("  spellbook spells the addon has no entry for:", #extra > 0 and table.concat(extra, ", ") or "none") end
	end
	do
		local low, share = ME.ManaBelow(ME.db.reminders.drinkAt)
		p(("  low-mana check from spell costs: %s (detects mana under about %d%% of maximum)"):format(
			low == nil and "unavailable" or (low and "LOW" or "not low"), (share or 0) * 100))
	end
	local assist = C_AssistedCombat and C_AssistedCombat.IsAvailable and ME.Try(C_AssistedCombat.IsAvailable)
	p("  Blizzard rotation assistant:", yn(assist))
	local known, missing = {}, {}
	for key in pairs(ME.Spells.DEFS) do
		if ME.Known(key) then known[#known + 1] = key .. "=" .. ME.Spell(key) else missing[#missing + 1] = key end
	end
	table.sort(known); table.sort(missing)
	if ME.isMage or ME.Fight then p("  known spells:", table.concat(known, ", "))
	p("  not known:", table.concat(missing, ", ")) end
	local overlays = {}
	for k in pairs(ME.state.overlay) do overlays[#overlays + 1] = k end
	p("  active proc glows:", #overlays > 0 and table.concat(overlays, ", ") or "none")
	if ME.lastError then p("  last error:", ME.lastError) end
	-- Jobs another loaded add-on also does, and which one does them.
	do
		local P = ME.Providers
		local list = P and P.Overlaps and ME.Try(P.Overlaps, P)
		if type(list) == "table" and #list > 0 then
			for _, o in ipairs(list) do
				p(("  overlap: %s - also %s; done by %s"):format(tostring(o.label or o.feature), tostring(o.other),
					o.prefer == "other" and tostring(o.other) or "Class Everything"))
			end
		else
			p("  overlaps with other add-ons: none found")
		end
	end
	p(("  hidden (/ce hide): %s, frames %s, global scale %.2f, grid snap %s"):format(yn(ME.hiddenAll and true or false), ME.db.locked and "locked" or "unlocked",
		tonumber(ME.db.layout and ME.db.layout.scale) or 1, ME.db.layout and ME.db.layout.grid and "on" or "off"))
	p("  profile:", tostring(ME.profileName), "version:", ME.version)

	lines[1] = ("== %s, %s =="):format(ME.state.inCombat and "IN COMBAT" or "out of combat", date and date("%H:%M:%S") or "")
	if quiet then return stripColors(table.concat(lines, "\n")) end
	diagRuns[#diagRuns + 1] = stripColors(table.concat(lines, "\n"))
	if #diagRuns > 4 then table.remove(diagRuns, 1) end
	-- Kept in the saved-variables file too (written on logout or /reload).
	ME.root.lastDiag = table.concat(diagRuns, "\n\n")
	if ME.state.inCombat then
		ME:Print("Diagnostics saved. Run /ce diag again after the fight to open the copy window with both runs.")
	else
		Options:ShowCopy(ME.root.lastDiag)
	end
end

-- Window with selectable text: Ctrl+A, Ctrl+C to copy.
function Options:ShowCopy(str)
	if not copyFrame then
		local f = CreateFrame("Frame", "ClassEverythingCopy", UIParent)
		f:SetSize(640, 420)
		f:SetPoint("CENTER")
		f:SetFrameStrata("DIALOG")
		f:SetMovable(true)
		f:EnableMouse(true)
		f:RegisterForDrag("LeftButton")
		f:SetScript("OnDragStart", f.StartMoving)
		f:SetScript("OnDragStop", f.StopMovingOrSizing)
		if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingCopy") end
		ME.FX.Window(f, { title = "Copy - press Ctrl+A then Ctrl+C", icon = ME.ICON, header = 30, accent = { 0.41, 0.8, 0.94 } })
		local scroll = CreateFrame("ScrollFrame", "ClassEverythingCopyScroll", f, "UIPanelScrollFrameTemplate")
		scroll:SetPoint("TOPLEFT", 14, -40)
		scroll:SetPoint("BOTTOMRIGHT", -34, 14)
		local edit = CreateFrame("EditBox", nil, scroll)
		edit:SetMultiLine(true)
		edit:SetAutoFocus(false)
		edit:SetFontObject("ChatFontNormal")
		edit:SetWidth(580)
		edit:SetScript("OnEscapePressed", function() f:Hide() end)
		scroll:SetScrollChild(edit)
		f.edit = edit
		-- Import mode (ShowInput): a button under the box takes the pasted text.
		f.accept = ME.FX.Button(f, "Import", 120, 22, { size = 12 })
		f.accept:SetPoint("BOTTOMRIGHT", -34, 10)
		f.accept:Hide()
		f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		f.hint:SetPoint("BOTTOMLEFT", 14, 16)
		f.hint:SetPoint("RIGHT", f.accept, "LEFT", -10, 0)
		f.hint:SetJustifyH("LEFT")
		f.hint:Hide()
		f.scroll = scroll
		copyFrame = f
	end
	copyFrame.scroll:SetPoint("BOTTOMRIGHT", -34, 14)
	copyFrame.accept:Hide()
	copyFrame.hint:Hide()
	if copyFrame.meWindow then copyFrame.meWindow.title:SetText("Copy - press Ctrl+A then Ctrl+C") end
	copyFrame.edit:SetText(str or "")
	copyFrame:Show()
	copyFrame.edit:SetFocus()
	copyFrame.edit:HighlightText()
end

-- The same window, empty, for pasting text in; onAccept(text) runs on Import.
function Options:ShowInput(title, hint, onAccept)
	self:ShowCopy("")
	local f = copyFrame
	if f.meWindow then f.meWindow.title:SetText(title or "Paste - Ctrl+V") end
	f.scroll:SetPoint("BOTTOMRIGHT", -34, 42)
	f.hint:SetText(hint or "Paste with Ctrl+V, then press Import.")
	f.hint:Show()
	f.accept:Show()
	f.accept:SetScript("OnClick", function() onAccept(f.edit:GetText() or "") end)
	return f
end


---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local MAGE_CMD = { portals = true, spec = true, gems = true, restock = true, fct = true }
local function help()
	ME:Print("commands:")
	-- Only what this character can use.
	local say = print
	local function print(line)
		if not ME.isMage and line:find("^  /%a+ (%a+)") then
			local cmd = line:match("^  /%a+ (%a+)")
			if MAGE_CMD[cmd] or line:find("way vendor", 1, true) then return end
		end
		say(line)
	end
	print("  /ce - open options")
	print("  /ce unlock | lock | reset - move frames (unlocked: arrow keys nudge the part under the mouse, Shift for 10 px)")
	print("  /ce hide - hide every Class Everything frame, and again to bring them back (also a key binding)")
	print("  /ce undo - undo the last reset (tab, profile, plate editor, error log), until you log out")
	print("  /ce changes - what changed in every version")
	print("  /ce portals - teleport and portal menu")
	print("  /ce spec auto|arcane|fire|frost - override spec detection")
	print("  /ce diag - show what the client lets the addon read (opens a window to copy from)")
	print("  /ce perf - live performance panel: frame rate, freezes, the busiest addons and this addon's slowest parts (/ce perf copy: full report to copy, /ce perf report prints it, /ce perf reset clears it)")
	print("  /ce profile - per-character settings: list, share, copy, new, delete, export, import, reset (/ce profiles opens the Profiles page)")
	print("  /ce demo - play sample content in every section, for arranging the layout")
	print("  /ce herbs - Herbalism tracker: skill, next herb, timeline and herbs gathered")
	print("  /ce routes - Gathering routes: most profitable herbs (or ore, with Mining) in this zone and the best loop to farm them; /ce routes ore | herbs | both - what the routes gather")
	print("  /ce trainers - Herbalism and Mining trainers on both continents, nearest first, and what you can train next")
	print("  /ce auction - the auction pile: post price, deposit, sales a day, expected profit (/ce ah charts for the graphs)")
	print("  /ce stats [gold | xp | loot | mobs | dungeons | gathering] - graphs of everything the addon records")
	print("  /ce farm - Where to farm herbs: every zone's best loop for your level, best gold per hour first")
	print("  /ce farm best - print the best zone to farm herbs now; /ce routes best - print this zone's best loop")
	print("  /ce routes save | forget - keep this zone's loop as it is, or forget it; /ce routes leaveout | addspot - leave the next stop out, or add the spot nearest you; /ce routes skill - rate routes by skill points or gold; /ce routes bigger | smaller - grow or shrink the loop shown; /ce routes stats - live run stats and pick list")
	print("  /ce overlay - the gathering overlay (live map of herbs round you); /ce overlay + and - zoom, auto (auto zoom back on), reset (back to the middle). Hold Alt over it to drag it or zoom with the wheel")
	print("  /ce picklog - every herb and vein you picked, counted; /ce export picks | spots | legs - copy them out as a table")
	print("  /ce hours - the best time of day to farm here, from your own runs; /ce layer - which layer you are on")
	print("  /ce smelt - smelt the ore in your bags or sell it; /ce mailherbs - who gets your herbs by mail (/ce mailherbs send: now)")
	print("  /ce run - start / stop the herb route here; /ce skip - skip the stop; /ce focus - fade other panels on herb runs (toggle); /ce focus add - with the mouse over another add-on's panel, fade it too; /ce focus remove")
	print("  /ce top - the ten best herb prices below the gold bar, on or off (/ce top herbs, /ce top ore)")
	print("  /ce prices - what your herbs and ore go for, as tables (/ce prices herbs, /ce prices ore); /ce scan - scan herb prices at the open auction house")
	print("  /ce tsm - how old the loaded TSM prices are")
	print("  /ce menu - quick menu of every part of the addon (also on the minimap button)")
	print("  /ce way herb | way vendor - arrow to the nearest useful herb / a reagent vendor")
	print("  /ce bars - Bar swap: lay out your action bars for your build (/ce bars keys: and set Shift, Ctrl and Alt + 1-12; /ce bars list says what it reads)")
	print("  /ce talents - the talent guide: your build as a tree and where the next points go (/ce talents list: in chat)")
	print("  /ce gems - your mana gems: what you carry, what is missing, and when the next one is ready")
	print("  /ce ranks - action buttons on an old spell rank (/ce ranks reset forgets the ones you kept)")
	print("  /ce plates - quick nameplate editor with sample plates")
	print("  /ce loot - loot window: session, last kills, mobs, dungeon runs, party loot")
	print("  /ce loot report - send the dungeon run summary to your party")
	print("  /ce loot goal 50 - set a gold goal (no number clears it); /ce loot reset - start the session over")
	print("  /ce loot pause - pause / resume the session; /ce loot lap [name] - start a new lap")
	print("  /ce loot print - print the session's loot and best drops in chat")
	print("  /ce insights - luck, where the time goes, records and what to farm")
	print("  /ce loot text <template> - your own gold bar line, e.g. {net}/h net  {luck} luck  {fight} fighting")
	print("  /ce run new | undo - start a new dungeon run now / remove the last saved run")
	print("  /ce bags - what your bags are worth and what to do with each item; /ce sell - sell the vendor pile (at a vendor)")
	print("  /ce gold - gold in and out by source, and net worth per character; /ce export - copyable data")
	print("  /ce goal [item] 20 | price [item] 2g50s | ignore [item] | wish [item] - Shift-click the item into the chat box")
	print("  /ce nodes - saved herb spots (/ce nodes clear forgets them, asks first)")
	print("  /ce fct - turn on the game's combat text for buffs (shows '+Fingers of Frost' by name)")
	print("  /ce session - everything since you logged in, ready to copy")
	print("  /ce errors - Lua errors and blocked actions with their stacks, ready to copy (/ce errors clear empties it)")
	print("  /ce herbicons - turn herb and ore icons back on")
	print("  /ce levels - how long each level took: time played, XP per hour, kills, quests, deaths")
	print("  /ce selljunk - sell your grey items at the open vendor; /ce openmail - take everything from your mail (not cash on delivery)")
	print("  /ce xplog - show / hide the XP log (/ce xplog clear empties it, asks first)")
	print("  /ce rescan - re-read your spellbook and talents now")
	print("  /ce restock - buy reagents up to your limits from the open vendor")
	print("  /ce addons - recommended add-ons and which ones you have")
	print("  /ce welcome - setup guide")
	print("  /ce on | off - enable or disable the addon (then /reload)")
end

function Options:Slash(msg)
	local raw = (msg or ""):match("^%s*(.-)%s*$")
	msg = raw:lower()
	local cmd, arg = msg:match("^(%S+)%s*(.*)$")
	if msg == "" or msg == "config" or msg == "options" then
		Options:Open()
	elseif msg == "unlock" then
		ME:SetLocked(false)
	elseif msg == "lock" then
		ME:SetLocked(true)
	elseif msg == "reset" then
		ME:ResetPositions()
	elseif msg == "portals" or msg == "portal" then
		ME:Open("Portals", "Toggle")
	elseif msg == "demo" or msg == "test" then
		ME.Demo:Toggle()
	elseif msg == "welcome" or msg == "guide" or msg == "setup" then
		ME.Welcome:Toggle()
	elseif msg == "diag" or msg == "debug" then
		Options:Diagnose()
	elseif msg == "perf" or msg == "lag" or msg == "cpu" or msg == "monitor" then
		if ME.PerfMonitor then ME.PerfMonitor:Toggle() else for _, line in ipairs(ME.PerfReport(8)) do ME:Print(line) end end
	elseif msg == "perf copy" or msg == "perf export" or msg == "lag copy" then
		if ME.PerfMonitor then ME.PerfMonitor:ShowReport() end
	elseif msg == "perf report" or msg == "lag report" then
		for _, line in ipairs(ME.PerfReport(8)) do ME:Print(line) end
	elseif msg == "perf reset" or msg == "lag reset" then
		ME.PerfReset()
		ME:Print("Timings cleared. /ce perf shows them again after a while.")
	elseif msg == "herbs" or msg == "herb" or msg == "herbalism" then
		ME:Open("Herbs", "Toggle")
	elseif msg == "picklog" or msg == "pick log" or msg == "picks" then
		ME:Open("PickLog", "Report")
	elseif cmd == "export" and (arg:find("^picks?%f[%A]") or arg:find("^spots") or arg:find("^legs")) then
		-- (Plain /ce export is the loot export, below.)
		local what, days = arg:match("^(%a+)%s*(%S*)$")
		what = what == "pick" and "picks" or what
		ME:Open("PickLog", "ShowExport", what, days == "all" and "all" or tonumber(days))
	elseif msg == "hours" or msg == "besttime" or msg == "best time" then
		ME:Open("FarmHours", "Report")
	elseif msg == "layer" or msg == "layers" then
		ME:Open("Layer", "Report")
	elseif msg == "smelt" or msg == "smelting" then
		ME:Open("Smelt", "Toggle")
	elseif msg == "mailherbs" or msg == "mail herbs" or msg == "mailherbs setup" then
		ME.MailOut:TogglePanel()
	elseif msg == "tsm" or msg == "tsm age" then
		ME:Open("TSMAge", "Report")
	elseif msg == "mailherbs popup" or msg == "mailherbs dialog" then
		ME.MailOut:PopupReport()
	elseif msg == "mailherbs bags" then
		ME.MailOut:BagReport()
	elseif msg == "mailherbs send" then
		ME.MailOut:Send(true)
	elseif msg == "mailherbs off" or msg == "mailherbs none" then
		ME.MailOut:SetRecipient("")
	elseif msg:find("^mailherbs%s+%S") then
		-- The name as typed (the command itself is lower case by now).
		local name = (raw or msg):match("^%s*%S+%s+(%S+)")
		ME.MailOut:SetRecipient(name or "")
	elseif msg == "prices" or msg == "price" or msg == "market" then
		ME:Open("Market", "Toggle")
	elseif msg == "prices herbs" or msg == "prices herb" or msg == "herb prices" or msg == "herbprices" then
		ME:Open("Market", "Toggle", "herb")
	elseif msg == "prices ore" or msg == "ore prices" or msg == "oreprices" then
		ME:Open("Market", "Toggle", "ore")
	elseif cmd == "top" then
		ME:Open("TopPrices", "Command", msg:match("^top%s+(%S+)"))
	elseif msg == "auction" or msg == "ah" then
		ME.LootWindow:Toggle(10)
	elseif msg == "auction charts" or msg == "ah charts" or msg == "auction pile" then
		ME.Auction:Show()
	elseif cmd == "stats" or cmd == "graphs" or cmd == "charts" then
		ME.Stats:Show((arg and arg ~= "") and arg:lower() or nil)
	elseif msg == "trainers" or msg == "trainer" or msg == "train" then
		ME:Open("Trainers", "Toggle")
	elseif msg == "routes ore" or msg == "routes mining" or msg == "routes herbs" or msg == "routes both" then
		local want = msg:match("routes (%a+)")
		ME:Open("Routes", "SetKind", (want == "mining" or want == "ore") and "ore" or (want == "herbs" and "herb" or want))
	elseif msg == "farm" or msg == "where" or msg == "farm herbs" or msg == "where to farm" then
		ME:Open("Routes", "ToggleFarm")
	elseif msg == "overlay" or msg == "radar" or msg == "gather" then
		ME:Open("Overlay", "Toggle")
	elseif msg == "overlay reset" then
		ME:Open("Overlay", "ResetPosition")
	elseif msg == "overlay auto" then
		ME.db.overlay.autoZoom = true
		ME:Print("Gathering overlay: auto zoom on.")
	elseif msg == "route start" or msg == "route stop" or msg == "run" then
		ME:Open("Routes", "StartOrStop")
	elseif msg == "skip" or msg == "route skip" then
		ME:Open("Routes", "Skip")
	elseif msg:find("^focus add") then
		ME:Open("Focus", "Add", raw:match("^%s*[Ff][Oo][Cc][Uu][Ss]%s+[Aa][Dd][Dd]%s+(%S+)"))
	elseif msg == "focus remove" or msg == "focus clear" then
		ME:Open("Focus", "RemoveAll")
	elseif msg == "focus" then
		ME:Open("Focus", "Toggle")
	elseif msg == "overlay +" or msg == "overlay in" then
		ME:Open("Overlay", "Zoom", -40)
	elseif msg == "overlay -" or msg == "overlay out" then
		ME:Open("Overlay", "Zoom", 40)
	elseif msg == "scan" then
		ME:Open("HerbPrices", "Scan")
	elseif msg == "farm best" then
		ME:Open("Routes", "AnnounceFarm")
	elseif msg == "routes" or msg == "route" then
		ME:Open("Routes", "Toggle")
	elseif msg == "routes save" then ME:Open("Routes", "SaveLoop")
	elseif msg == "routes forget" then ME:Open("Routes", "ForgetSaved")
	elseif msg == "routes leaveout" or msg == "routes leave out" then ME:Open("Routes", "LeaveOut")
	elseif msg == "routes addspot" or msg == "routes add" then ME:Open("Routes", "AddNearest")
	elseif msg == "routes skill" then ME:Open("Routes", "ToggleSkillUp")
	elseif msg == "routes stats" then ME:Open("RouteStats", "Toggle")
	elseif msg == "routes bigger" or msg == "routes grow" then ME:Open("Routes", "Resize", true)
	elseif msg == "routes smaller" or msg == "routes shrink" then ME:Open("Routes", "Resize", false)
	elseif msg == "routes best" or msg == "herbs best" then
		if not ME:LoadPart("Gathering") then return end
		if not (ME.Routes.plan and ME.Routes.plan.z) then ME.Routes:Plan() ME.After(1.5, function() ME.Routes:Announce() end) else ME.Routes:Announce() end
	elseif msg == "plates" or msg == "plates test" then
		ME.PlateEditor:Toggle()
	elseif msg == "fct" then
		local set = (C_CVar and C_CVar.SetCVar) or SetCVar
		pcall(set, "enableFloatingCombatText", "1")
		pcall(set, "floatingCombatTextAuras_v2", "1")
		ME:Print("Game combat text for buffs is on: you will see '+Fingers of Frost' (and other procs) when they happen.")
	elseif msg == "errors" or msg == "error" or msg == "bugs" or msg == "lua" then
		ME.Errors:Show()
	elseif msg == "errors clear" or msg == "bugs clear" then
		-- Typed on purpose, so no question; the old log stays for /ce undo.
		ME.Tools:Remember("clearing the error log", ME.Errors:Clear())
	elseif msg == "session" or msg == "log" then
		ME.Session:Show()
	elseif msg == "way herb" or msg == "way" then
		ME:Open("HerbMap", "WaypointNearest")
	elseif msg == "way vendor" then
		ME.Providers:WaypointVendor({ 17020, 17031, 17032 }, "reagents")
	elseif msg == "bars" or msg == "barswap" or msg == "bar swap" then
		ME:Open("BarSwap", "Toggle")
	elseif msg == "bars keys" or msg == "bar keys" then
		ME:Open("BarSwap", "Open", nil, true)
	elseif msg == "bars list" then
		ME:Open("BarSwap", "List")
	elseif msg == "talents" or msg == "talent" then
		ME:Open("TalentGuide", "Toggle")
	elseif msg == "talents list" then
		ME:Open("TalentGuide", "Print")
	elseif msg == "gems" or msg == "gem" then
		ME:Open("Gems", "Print")
	elseif msg == "ranks" then
		ME:Open("LowRank", "Check")
	elseif msg == "ranks reset" then
		ME.db.lowrank.keep = {}
		ME:Print("Kept ranks forgotten: every old rank will be offered again.")
	elseif msg == "menu" then
		ME.Hub:Menu()
	elseif msg == "loot" then
		ME.LootWindow:Toggle()
	elseif cmd == "goal" or cmd == "price" or cmd == "ignore" or cmd == "wish" then
		ME.Bags:Command(cmd, arg)
	elseif msg == "sell" then
		ME.Bags:SellPile()
	elseif msg == "loot export" or msg == "export" then
		Options:ShowCopy(ME.Ledger:Export())
	elseif msg == "bags" then
		ME.LootWindow:Toggle(7)
	elseif msg == "gold" then
		ME.LootWindow:Toggle(8)
	elseif msg:match("^loot goal") then
		local g = tonumber(msg:match("^loot goal%s+(%d+)"))
		ME.db.loot.goal = g or 0
		ME:Print(g and g > 0 and (ME.Loot:GoalLine() or "") or "Gold goal cleared.")
	elseif msg == "run new" then
		ME.Dungeon:NewRun()
	elseif msg == "run undo" then
		ME.Dungeon:Undo()
	elseif msg == "loot pause" or msg == "pause" then
		ME.Loot:SetPaused(not ME.Loot:Paused())
	elseif msg:match("^loot lap") then
		local name = raw:match("^%S+%s+%S+%s+(.+)$")
		ME.Insights:Lap(name)
	elseif msg:match("^loot text") then
		local t = raw:match("^%S+%s+%S+%s+(.+)$")
		if t then
			ME.db.loot.barText, ME.db.loot.barLine = t, 6
			ME.Loot:Refresh()
			ME:Print("Gold bar line: " .. ME.Insights:Format(t))
		else
			ME:Print("Usage: /ce loot text <template>. Tokens: " .. ME.Insights.TOKENS)
			ME:Print("Now: " .. (ME.db.loot.barText or ""))
		end
	elseif msg == "loot suggest" or msg == "insights" or msg == "loot insights" then
		ME.LootWindow:Toggle(9)
	elseif msg == "loot reset" then
		ME.Loot:NewSession()
		ME:Print("Loot session started over.")
	elseif msg == "loot print" then
		ME.Loot:Print()
	elseif msg == "loot report" then
		ME.Dungeon:Report()
	elseif msg == "nodes" then
		if not ME:LoadPart("Gathering") then return end
		ME:Print(ME.HerbMap:Describe())
	elseif msg == "nodes clear" then
		if not ME:LoadPart("Gathering") then return end
		local n = ME.HerbMap:Count()
		if n == 0 then ME:Print("No herb spots saved.") return end
		ME.Confirm(("Forget all %d herb spots you found yourself, in every zone? Routes are built from them."):format(n),
			function() return ME.HerbMap:Clear() end, { yes = "Forget them", what = "forgetting the herb spots", done = "Saved herb spots forgotten." })
	elseif msg == "herbicons" then
		if not ME:LoadPart("Gathering") then return end
		ME.db.qol.nodeIcons = true
		ME.QoL:ApplyNodeIcons(true)
		ME:Open("Nodes", "Refresh")
		ME:Print("Herb and ore icons on (Interact Key enabled).")
	elseif msg == "levels" then
		ME.XPFeed:PrintLevels()
	elseif msg == "selljunk" or msg == "sell junk" then
		ME.QoL:SellJunk(true)
	elseif msg == "openmail" or msg == "open mail" then
		ME.Mailbox:OpenAll()
	elseif msg == "xplog clear" then
		ME.Confirm("Empty this character's XP log?", function() return ME.XPFeed:Clear() end,
			{ yes = "Empty it", what = "emptying the XP log", done = "XP log emptied." })
	elseif msg == "xplog" then
		ME.db.xpfeed.enabled = not ME.db.xpfeed.enabled
		ME.XPFeed:ApplySettings()
	elseif msg == "rescan" then
		ME.Spells:Rebuild()
		ME.Spec:Update()
		if ME.isMage then ME:Print(("Rescanned: %d spells recognised. Ice Lance: %s."):format(ME.Spells.CountKnown(), ME.Known("IceLance") and "known" or "not found"))
		else ME:Print(("Rescanned: %s."):format(ME.SpecLabel())) end
	elseif msg == "restock" then
		if MerchantFrame and MerchantFrame:IsShown() then ME:Open("Reagents", "Restock") else ME:Print("Open a vendor first.") end
	elseif cmd == "profile" then
		-- The raw text: profile names keep their capitals.
		Options:Profile(raw:match("^%S+%s*(.-)$"))
	elseif msg == "profiles" then
		if InCombatLockdown() then ME:Print("Options can't be opened in combat.") return end
		if not (panel and panel:IsShown()) then Options:Open() end
		Options:ShowProfiles()
	elseif msg == "addons" or msg == "add-ons" then
		Options:OpenTab("Add-ons")
	elseif msg == "hide" or msg == "show" or msg == "hide all" then
		if msg == "show" then ME.Tools:SetHidden(false) else ME.Tools:ToggleHidden() end
	elseif msg == "undo" then
		ME.Tools:Undo()
	elseif msg == "changes" or msg == "changelog" or msg == "whatsnew" then
		ME.Welcome:ShowChanges()
	elseif cmd == "spec" and not ME.isMage then
		ME:Print(("You play %s. (Setting it by hand is for mages.)"):format(ME.SpecLabel()))
	elseif cmd == "spec" then
		local v = arg:upper()
		if v == "AUTO" or v == "ARCANE" or v == "FIRE" or v == "FROST" then
			ME.db.specOverride = v
			ME.Spec:Update()
			ME:Print("Spec: " .. (v == "AUTO" and ("auto (" .. ME.spec .. ")") or v))
		else
			ME:Print("Usage: /ce spec auto|arcane|fire|frost")
		end
	else
		help()
	end
end

-- /ce profile [use|copy <name>] [reset]
function Options:Profile(arg)
	local sub, name = (arg or ""):match("^(%S*)%s*(.-)$")
	sub = sub:lower()
	local root = ME.root
	local P = ME.Profiles
	local function refresh() Options:RefreshPage() end
	if sub == "use" then
		local _, msg = P:Use(name)
		ME:Print(msg)
		refresh()
	elseif sub == "copy" then
		local found = ME:FindProfile(name)
		if not found then
			ME:Print("No profile called '" .. name .. "'. Type /ce profile to list them.")
		elseif found == ME.profileName then
			ME:Print("That is already this character's profile.")
		else
			ME.Confirm(("Copy the profile '%s' over this character's settings? They change after a /reload."):format(found), function()
				local undo, msg = P:CopyFrom(found)
				if not undo then ME:Print(msg) return end
				ME:Print("Copied '" .. found .. "' into this character's profile. /reload to apply.")
				refresh()
				return function() undo() refresh() end
			end, { yes = "Copy", what = "copying the profile", done = "Copied. /reload to apply." })
		end
	elseif sub == "new" or sub == "create" then
		local _, msg = P:Create(name, false)
		ME:Print(msg)
		refresh()
	elseif sub == "delete" then
		local found = ME:FindProfile(name)
		ME.Confirm(("Delete the profile '%s'?"):format(found or name), function()
			local undo, msg = P:Delete(name)
			if not undo then ME:Print(msg) return end
			ME:Print(("Profile '%s' deleted."):format(found or name))
			refresh()
			return function() undo() refresh() end
		end, { yes = "Delete", what = "deleting the profile", done = "Profile deleted." })
	elseif sub == "export" then
		Options:ExportProfile()
	elseif sub == "import" then
		Options:ImportProfile()
	elseif sub == "reset" then
		ME.Confirm("Reset this character's profile? Every setting goes back to its default after a /reload.", function()
			local undo = P:Reset()
			ME:Print("Profile reset to defaults. /reload to apply.")
			refresh()
			return function() undo() refresh() end
		end, { yes = "Reset", what = "resetting the profile", done = "Profile reset. /reload to apply." })
	else
		ME:Print("profiles (this character uses |cff69ccf0" .. tostring(ME.profileName) .. "|r):")
		local names = {}
		for n in pairs(root.profiles) do names[#names + 1] = n end
		table.sort(names)
		for _, n in ipairs(names) do print("  " .. n) end
		print("  /ce profile use <name> - share that profile with this character")
		print("  /ce profile copy <name> - copy its settings into this character's profile")
		print("  /ce profile new <name> | delete <name> - create a profile with default settings / delete one")
		print("  /ce profile export | import - settings as text to copy / paste text back in")
		print("  /ce profile reset - back to defaults (asks first)")
		print("  /ce profiles - the Profiles page in the options, with buttons for all of this")
		print("  /ce addons - recommended add-ons and which ones you have")
	end
end

function Options:OnLogin()
	local ok, err = pcall(buildPanel)
	if not ok then ME:Error("options", err) end
end
