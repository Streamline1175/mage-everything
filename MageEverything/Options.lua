-- MageEverything: settings panel, slash commands, diagnostics.
local ADDON, ME = ...
local Options = ME:NewModule("Options")

local category

local function apply()
	for _, m in ipairs(ME.modules) do
		if m.ApplySettings then pcall(m.ApplySettings, m) end
	end
	if ME.HUD and ME.HUD.BuildCurves then ME.HUD:BuildCurves() end
	if ME.Reminders then ME.Reminders:Update() end
	if ME.Cooldowns then ME.Cooldowns:Layout() end
end

---------------------------------------------------------------------------
-- What goes on each tab. A row is a heading, a tick box, a slider, a list
-- to pick from, or a button.
---------------------------------------------------------------------------
local function define()
	local tabs, cur = {}, nil
	local function add(row) cur.rows[#cur.rows + 1] = row end
	local function tab(name) cur = { name = name, rows = {}, widgets = {} }; tabs[#tabs + 1] = cur end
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

	local db = ME.db

	tab("HUD")
	check(db.hud, "enabled", "Next-spell HUD", "Show the spell suggestion display.")
	check(db.hud, "showQueue", "Show the next two spells", "Smaller icons to the right of the main suggestion.")
	check(db.hud, "showReason", "Show the reason text", "A short explanation under the main icon.")
	check(db.hud, "showKeybind", "Show keybinds on icons", "Print the key that casts the suggested spell.")
	check(db.hud, "showBars", "Show health and mana bars", "Thin bars under the HUD.")
	check(db.hud, "showRing", "Animated rune ring", "Rotating ring behind the main icon.")
	check(db.hud, "onlyWithTarget", "Only with an enemy targeted", "Hide suggestions when nothing hostile is targeted.")
	slider(db.hud, "scale", "HUD scale", nil, 0.6, 2, 0.05, "%.2f")
	slider(db.hud, "alphaOOC", "HUD opacity out of combat", nil, 0, 1, 0.05, "%.2f")
	check(db.hud, "gameProcs", "Procs drawn by the game (exact stacks in combat)",
		"Fingers of Frost, Heating Up, Missile Barrage, Clearcasting and Winter's Chill, drawn by the game's own aura display, so they are exact even while the game hides buffs from addons.")
	head("Rotation")
	check(db.hud, "useWand", "Suggest the wand when out of mana", "Falls back to Shoot when the filler is unaffordable.")
	check(db.hud, "frostInstant", "Frost: use Fire Blast / Ice Lance between Frost Novas",
		"They share a cooldown. On: spent as instant damage whenever Frost Nova is on cooldown. Off: saved strictly for frozen targets.")
	check(db.hud, "fireballFiller", "Fire: Fireball filler instead of Frostfire Bolt",
		"Frostfire Bolt is the default filler once learned. Deep Fire builds may prefer Fireball.")
	check(db.hud, "useBlizzardAssist", "Prefer Blizzard's assistant when offered",
		"Uses the game's own rotation assistant if this client provides one. WoW Forever currently does not.")
	slider(db.hud, "aoeThreshold", "Enemies for AoE", "Switch to area spells at this many enemies in combat.", 2, 6, 1, "%d")
	head("Cooldown row")
	check(db.cooldowns, "enabled", "Cooldown row", "Icons for your main cooldowns.")
	slider(db.cooldowns, "scale", "Cooldown row scale", nil, 0.6, 2, 0.05, "%.2f")

	tab("Reactions")
	check(db.reaction, "enabled", "Reaction icon", "Interrupts, roots, shields and Evocation beside the main icon.")
	check(db.reaction, "counterspell", "Reaction: Counterspell", "When your target starts casting.")
	check(db.reaction, "nova", "Reaction: Frost Nova", "When an enemy has turned on you.")
	check(db.reaction, "shields", "Reaction: Ice Barrier / Mana Shield", nil)
	check(db.reaction, "evocation", "Reaction: Evocation", "When the filler spell is unaffordable.")
	check(db.reaction, "gem", "Reaction: mana gem", "Suggested before Evocation when out of mana.")
	check(db.reaction, "polymorph", "Reaction: Polymorph", "Sheep the add when a second enemy joins, and re-sheep before the timer ends.")
	check(db.reaction, "magicWard", "Dampen / Amplify Magic badge and prompts",
		"A badge on the HUD for the targeted enemy: Dampen against casters, Amplify only in a group with a healer against enemies that do not cast, 'No ward' otherwise. Also prompted before a pull, and in combat against casters.")
	check(db.reaction, "forsaken", "Reaction: Will of the Forsaken (Undead)",
		"When you are feared, charmed or asleep and it is ready. It also leads the low-health alert then.")
	dropdown(db.lowrank, "mode", "Old spell ranks on action bars", { "Auto (off while another rank checker is on)", "Always", "Off" },
		"After training, offers to move action buttons to your newest rank. Nothing changes until you click Update. Auto stays off while OneForAll's low-rank check or Nova Spell Rank Checker is on.")
	button("Check action bars for old ranks now", "Lists buttons on an old rank (/mage ranks).", function() ME.LowRank:Check() end)
	head("Polymorph and wand")
	check(db.hud, "sheepFocus", "Polymorph always sets focus",
		"The keys that cast Polymorph from your action bars also make the sheep your focus, so the sheep button re-sheeps the right mob. Clicking the action button with the mouse casts it as before.")
	check(db.hud, "markSheep", "Mark the remembered sheep with a moon",
		"The 'Polymorph target and remember it' keybind also puts a moon marker on it.")
	check(db.hud, "sheepTimer", "Polymorph timer", "Countdown from your own Polymorph cast. Ends early when the sheep is seen to break or die.")
	check(db.hud, "wandFinish", "Wand finisher badge", "Shows when your target is nearly dead, to save mana on the kill.")
	slider(db.hud, "wandFinishAt", "Wand finisher threshold", "Target health at which the wand badge appears.", 0.05, 0.5, 0.05, "%.2f")
	head("Low health and mana")
	check(db.panic, "enabled", "Low health and low mana alerts", "Shown by the client from thresholds, even while values are hidden.")
	slider(db.panic, "health", "Low health threshold", nil, 0.1, 0.7, 0.05, "%.2f")
	slider(db.panic, "mana", "Low mana threshold", nil, 0.05, 0.6, 0.05, "%.2f")

	tab("Nameplates")
	check(db.plates, "enabled", "Mage enemy nameplates",
		"Health, casts with KICK, your debuffs, Polymorph / Frozen / Winter's Chill / Fire Vulnerability, threat and caster marks. Instances that lock nameplates keep the default ones.")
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
	check(db.plates, "targetBorder", "Nameplates: spec-coloured border on your target", nil)
	check(db.plates, "targetBigger", "Nameplates: draw your target slightly larger", nil)
	check(db.plates, "focus", "Nameplates: purple border on your focus", nil)
	check(db.plates, "finish", "Nameplates: gold edge in wand-finish range", nil)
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
	head("Look  (the quick editor, /mage plates, is faster)")
	dropdown(db.plates, "style", "Nameplate style", ME.Plates.STYLES, "Faster: type /mage plates for the quick editor with sample plates.")
	dropdown(db.plates, "texture", "Nameplate bar texture", ME.Plates.TEXTURES)
	dropdown(db.plates, "marker", "Nameplate target marker", ME.Plates.MARKERS)
	dropdown(db.plates, "colorMode", "Nameplate bar colour", ME.Plates.COLOR_MODES,
		"Reaction: your enemy / neutral colours. Gradient: green to red by health. Spec: your spec colour. Dark: grey bar, the missing health shows the colour.")
	dropdown(db.plates, "font", "Nameplate font", ME.Plates.FONTS)
	slider(db.plates, "scale", "Nameplate scale", nil, 0.6, 2, 0.05, "%.2f")
	slider(db.plates, "width", "Nameplate width", nil, 70, 220, 2, "%d")
	slider(db.plates, "height", "Nameplate height", nil, 5, 24, 1, "%d")
	slider(db.plates, "fontScale", "Nameplate text size", nil, 0.6, 1.6, 0.05, "%.2f")

	tab("XP")
	check(db.xp, "enabled", "Mage experience bar", "Spec-themed XP bar.")
	check(db.xp, "hideBlizzard", "Hide the default XP bar (needs /reload)", "Also hides the default reputation bar.")
	check(db.xp, "showText", "XP bar text", nil)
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
	check(db.reminders, "intellect", "Remind: Arcane Intellect", nil)
	check(db.reminders, "armor", "Remind: armor spell", nil)
	check(db.reminders, "conjure", "Remind: conjure water and food", nil)
	check(db.reminders, "gem", "Remind: mana gem", nil)
	check(db.reminders, "drink", "Button: drink",
		"Appears when mana is low. Uses your best conjured water. Mana is hidden from addons, so 'low' is detected when you can no longer afford one of your spells that costs less than the threshold.")
	check(db.reminders, "eat", "Button: eat", "Appears when health is low. Uses your best conjured food.")
	check(db.reminders, "cannibalize", "Button: Cannibalize (Undead)", "Appears when health is low and Cannibalize is off cooldown.")
	slider(db.reminders, "drinkAt", "Show Drink below this mana", nil, 0.1, 0.95, 0.05, "%.2f")
	slider(db.reminders, "eatAt", "Show Eat below this health", nil, 0.1, 0.95, 0.05, "%.2f")
	slider(db.reminders, "healWindow", "Offer Eat / Cannibalize for this long after a fight (seconds)",
		"Outside this window the buttons are removed completely, so nothing can be hovered or clicked.", 10, 180, 5, "%d")
	check(db.reminders, "nameplates", "Warn when enemy nameplates are off", "They are needed to count enemies for AoE suggestions.")
	check(db.reminders, "wand", "Remind: no wand equipped", nil)
	check(db.reminders, "curse", "Button: Remove Lesser Curse", "Out of combat only; curses are hidden from addons during a fight.")
	check(db.reminders, "trainer", "Remind: new spells at the trainer", "Also announces them when you level up.")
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
	check(db.loot, "coinIcons", "Loot window: coin icons for money", "Gold, silver and copper icons in place of g / s / c.")
	check(db.loot, "bar", "Loot: session gold bar", "Session loot value and gold per hour. Hover for the best drops; click to print them; drag to move.")
	slider(db.loot, "barScale", "Loot bar scale", nil, 0.6, 2, 0.05, "%.2f")
	check(db.loot, "keepJunk", "Loot: keep grey items the auction house values", "With Sell junk on, grey items an auction addon prices well above vendor value are not sold.")
	head("Dungeons and groups")
	check(db.loot, "runs", "Track dungeon runs", "Time, XP, bosses, your loot and each party member's, with a summary at the end and a comparison with your earlier runs.")
	slider(db.loot, "hourLimit", "Instances per hour before a warning (0 = never warn)", "Dungeons count for an hour from when you leave them. The warning comes one short of the limit.", 0, 10, 1, "%d")
	check(db.loot, "services", "Track water, food, portals and tips", "What you hand out to each player, and who has had nothing yet.")
	check(db.loot, "sourceTips", "Item tooltips: where it drops and who sells it", "From Questie's database and Dungeon Quest Atlas, for items you have not looted yet.")
	check(db.loot, "tooltips", "Farm lines on tooltips", "On a mob: your kills, value per kill and a verdict. On an item: which mobs have dropped it for you and how often.")
	slider(db.loot, "goal", "Gold goal (0 = none)", "Shows how far off it is and how long at your current pace.", 0, 1000, 5, "%dg")
	check(db.loot, "autoGreed", "Roll Greed for me on lesser items that are not upgrades",
		"Off by default. Only Greed, never Need; never on a wishlist item or an upgrade. Hold Shift as the roll appears to skip it.")
	dropdown(db.loot, "barLine", "Gold bar: second line", ME.Insights.BAR_LINES,
		"Custom: /mage loot text <template>, with {total} {rate} {net} {cash} {pace} {kills} {luck} {fight} {drink} {lap} and more.")
	check(db.loot, "lapOnZone", "Gold bar: start a new lap on each zone change", "Laps compare farming spots within one session (Insights tab).")
	check(db.loot, "slowNudge", "Gold bar: tell me when the pace drops",
		"After 30 minutes, when the last 15 minutes earned well under the session's rate (someone else farming the spot?), with your next best farm.")
	dropdown(db.loot, "autoGreedMax", "Auto-greed up to this quality", { "Common", "Uncommon (green)", "Rare (blue)" })
	check(db.loot, "sellOldGear", "Vendor pile includes soulbound gear I do not wear",
		"Off by default: such gear is listed as Old gear in the Bags tab and left alone.")
	check(db.loot, "rollAdvice", "Advice when a need / greed roll starts", "Need if the item is an upgrade for you, otherwise what it sells or disenchants for. It never rolls for you.")
	button("Open the loot window", "Session, last kills, mobs ranked by gold per hour, dungeon runs and party loot (/mage loot).",
		function() ME.LootWindow:Toggle(1) end)
	head("Gear upgrades")
	check(db.upgrades, "enabled", "Gear upgrade alerts", "Scores cloth, jewellery, off-hands, staves, wands, daggers and swords for your spec and compares with what you wear.")
	check(db.upgrades, "loot", "Upgrades: banner when you loot one", nil)
	check(db.upgrades, "quest", "Upgrades: point out the best quest reward", nil)
	check(db.upgrades, "tooltip", "Upgrades: line on item tooltips", "Left out when Pawn is installed: it writes its own.")
	check(db.upgrades, "pawn", "Upgrades: use Pawn's verdict when installed", "Pawn's percentage with your Pawn scale replaces the addon's own score.")
	slider(db.upgrades, "margin", "Upgrades: ignore gains under (percent)", nil, 0, 25, 1, "%d%%")

	tab("Gathering")
	check(db.herbs, "mini", "Mini herb tracker", "A small bar with the next herb to unlock. Drag it anywhere; click it for the full tracker.")
	slider(db.herbs, "miniScale", "Mini herb tracker scale", nil, 0.6, 2, 0.05, "%.2f")
	check(db.alerts, "herbs", "Banner when you can gather a new herb", nil)
	head("Gathering overlay")
	check(db.overlay, "enabled", "Gathering overlay while I follow a herb route",
		"A live map round you over the game world: the loop as walked, chevrons along the way to go, herb icons at the stops, every herb spot near you (dimmed while it regrows), danger in red and a header with gold per hour. /mage overlay shows it any time as a gathering radar.")
	dropdown(db.overlay, "style", "Gathering overlay: look", { "Clean (the next few stops, the rest faint)", "Detailed (the whole loop, every spot)" },
		"Clean shows the next stops as icons with their legs, the rest of the loop as a faint thread and dots, drops and stuck places only near you, spots off the route only when found up, and a short header.")
	slider(db.overlay, "dangerAlpha", "Gathering overlay: elite / danger area fill", "How strongly the areas round elites and mobs well above you are filled in (0: outline only).", 0, 1, 0.05, "%.2f")
	slider(db.overlay, "aheadStops", "Gathering overlay: stops shown in full ahead (clean look)", nil, 1, 8, 1, "%d")
	check(db.overlay, "replaceHud", "Gathering overlay: hide the route arrow and route bar while it shows", "It shows the way ahead and the run's numbers itself.")
	check(db.overlay, "rotate", "Gathering overlay: turn with me (off: north up)", nil)
	check(db.overlay, "autoZoom", "Gathering overlay: zoom to keep the next stop in view", "Off: the zoom below (or /mage overlay + and -).")
	slider(db.overlay, "yards", "Gathering overlay: yards from the middle to the edge", nil, 80, 600, 20, "%d yd")
	slider(db.overlay, "size", "Gathering overlay: size on screen", "Hold Alt over it to drag it (or /mage unlock).", 200, 800, 20, "%d px")
	slider(db.overlay, "alpha", "Gathering overlay: opacity", nil, 0.3, 1, 0.05, "%.2f")
	slider(db.overlay, "backdropAlpha", "Gathering overlay: backdrop darkness", "A faint dark disc under it so lines read on bright ground (0: none).", 0, 0.6, 0.02, "%.2f")
	check(db.overlay, "spots", "Gathering overlay: every herb spot near me", "Dimmed with minutes left while a spot you picked regrows.")
	check(db.overlay, "chevrons", "Gathering overlay: moving chevrons along the way to go", nil)
	check(db.overlay, "danger", "Gathering overlay: elite camps, drops and stuck places", nil)
	check(db.overlay, "labels", "Gathering overlay: names and distances", nil)
	check(db.overlay, "header", "Gathering overlay: header with gold per hour, goal and bag slots", nil)
	check(db.overlay, "hideCombat", "Gathering overlay: hide in combat", nil)
	head("Herb prices")
	check(db.routes, "ahPanel", "Herb prices: panel beside the auction house", "One click scans every herb's lowest price, used ahead of TSM while fresh; and a button to reload the interface, which loads TSM's newest data.")
	slider(db.routes, "scanHours", "Herb prices: use a scan for this many hours", "After that, TSM's (or Auctionator's) prices again.", 1, 72, 1, "%d h")
	head("Herb spots on the map")
	check(db.herbs, "pins", "Herb spots on the world map", "Every spot you have picked a herb at, coloured by its skill-up chance for you now.")
	check(db.herbs, "minimapPins", "Herb spots on the minimap", nil)
	check(db.herbs, "gatherMate", "Herb spots: include GatherMate2's data when installed", nil)
	check(db.routes, "hud", "Herb routes: show the route bar while following a route", "Next stop, distance, herbs picked and live gold per hour (/mage routes).")
	check(db.routes, "worldLine", "Herb routes: draw the loop on the world map", nil)
	slider(db.routes, "loopMinutes", "Herb routes: loop length in minutes (0 = the whole zone)",
		"Routes cover the best area of the zone for a loop this long, so busy zones like Stranglethorn get a loop you can run, not one through every spot.", 0, 60, 5, "%d")
	check(db.routes, "nearMe", "Herb routes: open on the loop near me", "Busy zones offer several loops (best, near you, other areas); with this on the window opens on the one that starts where you stand, not the best-paying one.")
	slider(db.routes, "cheapPercent", "Herb routes: leave out herbs under this % of the best herb's pick",
		"Cheap herbs are left out of the loop (click one in the list to take it anyway). 0 takes every herb that sells.", 0, 60, 5, "%d%%")
	slider(db.routes, "farmAbove", "Where to farm: zones may go up to this many levels above you",
		"Zones that start at or below your level but whose mobs go higher are listed as Careful, up to this many levels above you. Zones whose mobs top out at most 2 above you are Safe.", 3, 15, 1, "%d")
	check(db.routes, "avoidDanger", "Herb routes: keep away from elite camps and mobs well above you",
		"Uses where every mob stands (Questie's QuestieDB) and the elites you have seen on nameplates: spots near elites, or mobs 4+ levels above you, are left out, and loops go around camps. Drawn in red on the routes map.")
	button("Forget the elites I have seen", "Clears the elite sightings remembered from nameplates (QuestieDB's data stays).", function() ME.Routes:ForgetDanger(true) ME:Print("Elite sightings forgotten.") end)
	slider(db.routes, "passYards", "Herb routes: a stop counts as passed within this many yards",
		"Herbs that are up show on your minimap from well off, so the arrow moves on once you are this close instead of walking you onto every spot. Loop times count the corners you no longer walk into. From a cliff or ledge above a stop it counts too (at once within 60% of this, or after 2 s of looking from further off), so you need not walk down to it.", 20, 200, 10, "%d yd")
	slider(db.routes, "arrowScale", "Herb routes: guide arrow size", "Or turn the mouse wheel over the arrow. Drag the arrow to move it.", 0.6, 2, 0.1, "%.1f")
	check(db.routes, "terrain", "Herb routes: follow the ground round cliffs and drops",
		"Each leg walks round mountains, cliffs and drops using Polestar's walking maps (loaded out of combat when Polestar is installed; about 26 MB), and round the drops and stuck places you have hit. Off: straight lines.")
	check(db.routes, "cutDetours", "Herb routes: cut out-of-the-way stretches",
		"A few stops reached only by a long way round (the walk bends through a town or round a canyon, or goes wide of an elite camp) are left out when their herbs are worth less than the walk. "
		.. "Checked again on the real walks once they are worked out. Takes effect on the next plan (Replan in /mage routes).")
	check(db.routes, "learnGround", "Herb routes: remember where I drop off ledges or get stuck",
		"While you follow a route: a fall of more than a second, or moving for 10 s without getting closer, is kept for that zone, and routes there go round it from then on.")
	button("Forget the drops and stuck places", "Clears the ledges and stuck places remembered on herb routes, in every zone.", function() ME.Terrain:Forget() ME:Print("Drops and stuck places forgotten.") end)
	check(db.routes, "liveNodes", "Herb routes: live herb detection (spots up or empty as you pass)",
		"Uses the herb the game marks in front of you (the herb icon option above): a marked herb shows as UP on the overlay and the arrow leads to it; "
		.. "a known spot close in front of you with nothing marked counts as empty and regrowing. Spots learn how often they are up, and routes weigh them by it. "
		.. "Needs 'Show an icon over herbs and ore' (or the game's Interact Key) on; switches itself off if the game never marks a herb you pick.")
	check(db.routes, "upSound", "Herb routes: a ping when a herb is found up", "Plays the map ping sound when live detection marks a herb in front of you.")
	check(db.routes, "focus", "Herb routes: focus mode (other panels fade while I follow a route)",
		"The XP log, gold tracker, herbalism bar, reminders, procs, HUD and other Mage Everything panels fade while you follow a herb route out of combat. "
		.. "A panel comes back while the mouse is over it, and all come back the moment a fight starts. /mage focus toggles it.")
	slider(db.routes, "focusAlpha", "Herb routes: focus mode panel opacity", nil, 0, 1, 0.05, "%.2f")
	check(db.routes, "focusTracker", "Herb routes: focus mode fades the quest tracker too", "The game's quest tracker and Questie's. Other add-ons' panels: put the mouse over one and type /mage focus add.")
	check(db.routes, "focusHover", "Herb routes: focus mode shows a panel while the mouse is over it", nil)
	check(db.routes, "bagWarnRun", "Herb routes: warn once per run when bags are nearly full", "3 free slots or fewer (bags for herbs or other special bags are not counted).")
	check(db.routes, "skipRegrowing", "Herb routes: skip stops still regrowing",
		"A stop you picked, or found empty, within the regrow time is passed over and the arrow goes on to the next.")
	check(db.routes, "enemyZones", "Where to farm: include enemy-side zones", "Zones of the other faction (their towns and guards) are left out unless this is on.")
	check(db.routes, "arrow", "Herb routes: guide arrow to the next stop", "Turns as you turn. Drag it to move it, mouse wheel to resize; click to skip a stop, right-click to stop the route.")
	check(db.routes, "minimap", "Herb routes: draw the loop and the next stop on the minimap", "Live, while you follow a route or have the routes window open.")
	slider(db.routes, "miniThickness", "Herb routes: minimap line thickness",
		"Thinner lines cover less of the minimap, so the herb icons stay easy to see. Lines also stop short of each stop.", 0.5, 3, 0.5, "%.1f")
	slider(db.routes, "miniAlpha", "Herb routes: minimap line opacity", "How solid the loop is drawn on the minimap.", 0.2, 1, 0.05, "%.2f")
	check(db.routes, "external", "Herb routes: also lead with TomTom, Polestar or the map pin", "Always used when the guide arrow is off.")
	check(db.herbs, "pinsWithGatherMate", "Herb spots: draw mine even when GatherMate2 draws its own",
		"Off by default: GatherMate2 already puts herb pins on both maps, so mine stay off to avoid doubles.")
	button("Arrow to the nearest useful herb", "Nearest known herb that still gives you skill-ups (/mage way herb). Uses TomTom or Polestar when installed, the game's map pin otherwise.",
		function() ME.HerbMap:WaypointNearest() end)
	head("Icon over the herb or ore in front of you")
	check(db.qol, "nodeIcons", "Show an icon over herbs and ore in front of you",
		"Uses the game's Interact Key system (it also enables the Interact Key). Turning this off restores your previous settings.")
	slider(db.qol, "nodeRange", "Herb / ore icon range (yards)", "How far ahead the game looks for a node to mark.", 5, 30, 1, "%d")
	check(db.qol, "nodeFX", "Sparkle effects on the herb / ore icon",
		"A bigger icon with a turning starburst and rising sparkles; gold until you are close enough to gather, then green.")
	slider(db.qol, "nodeFXSize", "Herb / ore effect size", nil, 20, 72, 2, "%d")
	check(db.qol, "nodeFXObjectsOnly", "Effects on objects only (not NPCs)", "Herbs, ore, chests and quest objects; not vendors or quest givers.")
	check(db.qol, "nodeFXSound", "Sound when a new node is marked", nil)
	check(db.qol, "nodeBadge", "Herb alert badge when the node's icon is unavailable",
		"If the game does not give the node a usable icon, show a sparkling badge on screen instead (movable).")

	tab("Group")
	check(db.group, "enabled", "Group helper", nil)
	check(db.group, "intellect", "Group: remind to buff Arcane Intellect", "A reminder button per party member without it (mana users).")
	check(db.group, "intellectAll", "Group: Intellect for everyone, not only mana users", nil)
	check(db.group, "curse", "Group: remind to remove curses", nil)
	check(db.group, "decurseBar", "Group: decurse bar", "One row per party member once you know Remove Curse; debuffs you can remove show beside the name, in combat too. Click a row to cast.")
	slider(db.group, "barScale", "Decurse bar scale", nil, 0.6, 2, 0.05, "%.2f")
	check(db.group, "requests", "Group: banner when someone asks for water, food or a portal", nil)

	tab("Chores")
	head("Troubleshooting")
	button("Copy the error log", "Lua errors and blocked actions caught from Mage Everything, with their stacks (/mage errors).", function() ME.Errors:Show() end)
	button("Clear the error log", "Empties the error log (/mage errors clear).", function() ME.Errors:Clear() end)
	head("Vendors")
	check(db.qol, "sellJunk", "Sell junk at vendors", nil)
	check(db.qol, "autoRepair", "Repair at vendors", nil)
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
	check(db.chores, "hideErrors", "Hide red error messages", "\"Spell is not ready yet\", \"Not enough mana\" and the like. Bags-full, money and quest-log messages still show.")
	head("Other addons")
	check(db.chores, "stepAside", "Step aside when another addon does the same job",
		"When OneForAll or Leatrix Plus has its own fast loot, quest automation, junk selling, repair, loot feed, node glow, error hiding, chatter skip, flight timer, durability or bags-full helper switched on, Mage Everything's leaves that job to it.")

	-- Shortcuts on the tabs they belong to.
	local function at(name) for _, t in ipairs(tabs) do if t.name == name then cur = t end end end
	at("HUD")
	head("Layout")
	button("Unlock / lock the frames", "Shows blue boxes on every part of the addon so you can drag them. Click again to lock.",
		function() ME:SetLocked(not ME.db.locked) end)
	button("Demo mode on / off", "Plays sample content in every section, for arranging the layout.",
		function() if ME.Demo and ME.Demo.Toggle then ME.Demo:Toggle() end end)
	check(db.hub, "minimap", "Minimap button", "Click it for a quick menu of every part of the addon; right-click for these options; Shift-click for loot and gold.")
	button("Open the quick menu", "Every part of the addon, one click each (/mage menu). It can also be bound to a key under Key Bindings > AddOns.",
		function() ME.Hub:Menu() end)
	at("Nameplates")
	button("Open the quick nameplate editor", "Sample plates with every style, texture and colour one click away (/mage plates).",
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
		menu = CreateFrame("Frame", "MageEverythingOptionsMenu", panel)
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
	s:EnableMouseWheel(true)
	s:SetScript("OnMouseWheel", function(self, delta)
		set((row.tbl[row.key] or row.min) + delta * row.step)
		self:SetValue(row.tbl[row.key])
	end)
	f.slider, f.Set = s, set
	function f:Refresh()
		s:SetValue(row.tbl[row.key] or row.min)
		show(row.tbl[row.key] or row.min)
	end
	tipFor(s, row.label, (row.tip and (row.tip .. "\n") or "") .. "Drag, or use the mouse wheel.")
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

local TAB_ICON = {
	["HUD"] = "Interface\\Icons\\Spell_Frost_FrostBolt02", ["Reactions"] = "Interface\\Icons\\Spell_Frost_IceShock",
	["Nameplates"] = "Interface\\Icons\\Spell_Frost_FrostArmor02", ["XP"] = "Interface\\Icons\\Spell_Holy_MagicalSentry",
	["Alerts"] = "Interface\\Icons\\Spell_Nature_WispSplode", ["Reminders"] = "Interface\\Icons\\INV_Drink_07",
	["Loot & gear"] = "Interface\\Icons\\INV_Misc_Coin_01", ["Gathering"] = "Interface\\Icons\\INV_Misc_Flower_02",
	["Group"] = "Interface\\Icons\\INV_Misc_GroupLooking", ["Chores"] = "Interface\\Icons\\INV_Misc_Bag_08",
}

-- Lays rows out in two columns inside `content`. kind "search" uses each
-- row's own search widget, so the same setting can show in both places.
local function layout(t, content, search, heads)
	local y, col, rowH = 4, 0, 0
	local function newline()
		if col > 0 then y = y + rowH + 4 end
		col, rowH = 0, 0
	end
	for _, row in ipairs(t.rows) do
		if row.kind == "head" then
			newline()
			y = y + 8
			local fs = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			FX.Font(fs, 13)
			fs:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
			fs:SetText(row.label)
			local ar, ag, ab = FX.Accent()
			fs:SetTextColor(ar, ag, ab)
			local line = content:CreateTexture(nil, "ARTWORK")
			FX.Gradient(line, "HORIZONTAL", ar, ag, ab, 0.5, ar, ag, ab, 0)
			line:SetHeight(1)
			line:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(y + 16))
			line:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -(y + 16))
			if heads then heads[#heads + 1] = { fs, line } end
			y = y + 22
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
		Options:SelectTab(current or 1)
		return
	end
	if menu then menu:Hide() end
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
			if row.kind ~= "head" then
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
	-- Headings are plain text: made fresh each time, old ones hidden above.
	searchHeads = {}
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

function Options:ResetTab()
	local t = tabs and tabs[current or 1]
	if not t then return end
	for _, row in ipairs(t.rows) do
		if row.tbl and row.key then
			local def = defaultsOf(row.tbl)
			if def and def[row.key] ~= nil and type(def[row.key]) ~= "table" then row.tbl[row.key] = def[row.key] end
		end
	end
	apply()
	Options:SelectTab(current or 1)
	ME:Print(("\"%s\" settings are back to their defaults."):format(t.name))
end

function Options:SelectTab(i)
	if not panel or not tabs[i] then return end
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
	title:SetText("|cff69ccf0Mage|r Everything  |cff888888" .. tostring(ME.version) .. "|r")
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
	reset:SetScript("OnClick", function() Options:ResetTab() end)
	tipFor(reset, "Reset this tab", "Puts every setting on the tab you are looking at back to its default.")
	local search = CreateFrame("EditBox", "MageEverythingOptionsSearch", panel)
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
		C_Timer.After(0.3, function()
			pendingSearch = false
			Options:Search(self:GetText() or "")
		end)
	end)
	search:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
	search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	panel.search = search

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

	scroll = CreateFrame("ScrollFrame", "MageEverythingOptionsScroll", panel, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", PADX, -90)
	scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -PADX - 22, 10)
	Options:SelectTab(ME.root.optionsTab and tabs[ME.root.optionsTab] and ME.root.optionsTab or 1)
end

local function buildPanel()
	panel = CreateFrame("Frame", "MageEverythingOptions", UIParent)
	panel:Hide()
	panel:SetScript("OnShow", function()
		fill()
		if current then Options:SelectTab(current) end
	end)
	panel:SetScript("OnHide", function()
		if menu then menu:Hide() end
		if current then ME.root.optionsTab = current end
	end)
	if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
		-- A page in the game's own options, under AddOns.
		category = Settings.RegisterCanvasLayoutCategory(panel, "Mage Everything")
		Settings.RegisterAddOnCategory(category)
	else
		-- No settings panel on this client: a window of its own.
		panel:SetSize(680, 560)
		panel:SetPoint("CENTER")
		panel:SetFrameStrata("DIALOG")
		panel:EnableMouse(true)
		FX.Window(panel, { header = 30, accent = { 0.41, 0.8, 0.94 } })
		if UISpecialFrames then table.insert(UISpecialFrames, "MageEverythingOptions") end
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

function ME.StripColors(str) return (str:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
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
	p("Mage Everything diagnostics")
	if ME.Errors then
		local n, now = ME.Errors:Count()
		p(("  errors logged: %d distinct, %d this session%s"):format(n, now, n > 0 and " (/mage errors to copy them)" or ""))
	end
	if ME.Focus then
		local names = {}
		for _, f in ipairs(ME.Focus.ExternalFrames()) do names[#names + 1] = tostring(f.GetName and f:GetName() or "?") end
		p(("  herb run focus mode: %s, fading now: %s, other panels faded: %s"):format(ME.db.routes.focus ~= false and "on" or "off",
			yn(ME.Focus:Active()), #names > 0 and table.concat(names, ", ") or "none found"))
	end
	p("  client:", (select(4, GetBuildInfo())), "project:", tostring(WOW_PROJECT_ID),
		"Forever:", yn(WOW_PROJECT_CAMELOT ~= nil and WOW_PROJECT_ID == WOW_PROJECT_CAMELOT))
	p("  spec:", ME.spec, ("(Arcane %d / Fire %d / Frost %d, detected: %s)"):format(
		ME.specPoints.ARCANE, ME.specPoints.FIRE, ME.specPoints.FROST, tostring(ME.specDetected)))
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
	if C_Secrets and C_Secrets.ShouldSpellAuraBeSecret then
		local parts = {}
		for _, key in ipairs({ "Clearcasting", "MissileBarrage", "FingersOfFrost", "HeatingUp" }) do
			local def = ME.Spells.DEFS[key]
			parts[#parts + 1] = key .. " " .. yn(ME.Try(C_Secrets.ShouldSpellAuraBeSecret, def[2]))
		end
		p("  proc auras hidden now:", table.concat(parts, ", "))
	end
	p("  mana cost readable:", yn(ME.ManaCost(ME.FirstKnown("Frostbolt", "Fireball") or "Fireball") ~= nil),
		"Heating Up stacks:", ME.HeatingUpStacks(), "Arcane Blast stacks:", ME.ArcaneBlastStacks(),
		"Winter's Chill:", ME.WintersChill())
	-- Cooldown and cast-time signals the rotation depends on in combat.
	do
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
			p("  left to other addons:", #y > 0 and table.concat(y, ", ") or "nothing")
		end
		if ME.Farm and ME.Farm.Describe then p("  farm:", ME.Farm:Describe()) end
		if ME.Dungeon then
			local n, wait = ME.Dungeon:HourCount()
			p("  dungeons:", ("%d saved runs, %d instances this hour%s, loot history API %s"):format(#(ME.Farm.Data().runs or {}), n,
				wait and (" (next slot in " .. ME.Dungeon.Clock(wait) .. ")") or "", rawget(_G, "C_LootHistory") and "available" or "missing"))
		end
		if ME.HerbMap then p("  herb map:", ME.HerbMap:Describe()) end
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
		for _, key in ipairs({ "Frostbolt", "Fireball", "FireBlast", "IceLance", "FrostNova", "ArcaneMissiles", "ArcaneExplosion",
			"ConeOfCold", "Blizzard", "Flamestrike", "Pyroblast", "Scorch", "ArcaneBlast", "ArcaneWrath", "Counterspell",
			"Polymorph", "IceBarrier", "IceBlock", "ManaShield", "Evocation", "Blink", "ColdSnap", "Shoot" }) do
			if ME.Known(key) and not ME.Keybind(key) then unbound[#unbound + 1] = key end
		end
		p("  suggested spells with no keybind found:", #unbound > 0 and table.concat(unbound, ", ") or "none")
		if C_Secrets and C_Secrets.GetPowerTypeSecrecy and C_Secrets.GetSpellAuraSecrecy then
			local names = { [0] = "never hidden", [1] = "always hidden", [2] = "hidden in combat" }
			local function level(v) return names[ME.Plain(v, -1)] or "?" end
			p("  secrecy: mana", level(ME.Try(C_Secrets.GetPowerTypeSecrecy, 0)),
				"| Clearcasting", level(ME.Try(C_Secrets.GetSpellAuraSecrecy, 12536)),
				"| Fingers of Frost", level(ME.Try(C_Secrets.GetSpellAuraSecrecy, 400669)))
		end
	end
	do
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
			p("  |cffff5555the game's 'Enable Interact Key' is off: nodes are only marked for gamepads. /mage herbicons fixes it.|r")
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
		if st.on and st.keyOff then p("  |cffff5555live herb detection cannot work while the game's Interact Key is off (/mage herbicons).|r") end
	end
	do
		local get = (C_CVar and C_CVar.GetCVar) or GetCVar
		p(("  Fingers of Frost: talent %d, estimate %d charge(s) | buff-gained events seen %d, guesses %d | game combat text %s, auras %s"):format(
			ME.TalentRank(400647, 0), ME.FingersEstimate(), ME.seen.auraStarts or 0, ME.seen.fofGuesses or 0,
			tostring(get and ME.Try(get, "enableFloatingCombatText")), tostring(get and ME.Try(get, "floatingCombatTextAuras_v2"))))
	end
	-- What the game has actually sent this session.
	do
		local seen = ME.seen
		p(("  events this session: own casts %d, target casts %d, focus casts %d, aura updates %d, proc glows %d"):format(
			seen.casts, seen.targetCasts, seen.focusCasts, seen.auraEvents, seen.glows))
		local unknown = {}
		for name in pairs(seen.unknown) do unknown[#unknown + 1] = name end
		table.sort(unknown)
		p("  casts the addon does not recognise:", #unknown > 0 and table.concat(unknown, ", ") or "none")
		local extra = ME.Spells.Uncatalogued()
		p("  spellbook spells the addon has no entry for:", #extra > 0 and table.concat(extra, ", ") or "none")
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
	p("  known spells:", table.concat(known, ", "))
	p("  not known:", table.concat(missing, ", "))
	local overlays = {}
	for k in pairs(ME.state.overlay) do overlays[#overlays + 1] = k end
	p("  active proc glows:", #overlays > 0 and table.concat(overlays, ", ") or "none")
	if ME.lastError then p("  last error:", ME.lastError) end
	p("  profile:", tostring(ME.profileName), "version:", ME.version)

	lines[1] = ("== %s, %s =="):format(ME.state.inCombat and "IN COMBAT" or "out of combat", date and date("%H:%M:%S") or "")
	if quiet then return stripColors(table.concat(lines, "\n")) end
	diagRuns[#diagRuns + 1] = stripColors(table.concat(lines, "\n"))
	if #diagRuns > 4 then table.remove(diagRuns, 1) end
	-- Kept in the saved-variables file too (written on logout or /reload).
	ME.root.lastDiag = table.concat(diagRuns, "\n\n")
	if ME.state.inCombat then
		ME:Print("Diagnostics saved. Run /mage diag again after the fight to open the copy window with both runs.")
	else
		Options:ShowCopy(ME.root.lastDiag)
	end
end

-- Window with selectable text: Ctrl+A, Ctrl+C to copy.
local copyFrame
function Options:ShowCopy(str)
	if not copyFrame then
		local f = CreateFrame("Frame", "MageEverythingCopy", UIParent)
		f:SetSize(640, 420)
		f:SetPoint("CENTER")
		f:SetFrameStrata("DIALOG")
		f:SetMovable(true)
		f:EnableMouse(true)
		f:RegisterForDrag("LeftButton")
		f:SetScript("OnDragStart", f.StartMoving)
		f:SetScript("OnDragStop", f.StopMovingOrSizing)
		if UISpecialFrames then table.insert(UISpecialFrames, "MageEverythingCopy") end
		ME.FX.Window(f, { title = "Copy - press Ctrl+A then Ctrl+C", icon = ME.ICON, header = 30, accent = { 0.41, 0.8, 0.94 } })
		local scroll = CreateFrame("ScrollFrame", "MageEverythingCopyScroll", f, "UIPanelScrollFrameTemplate")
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
		copyFrame = f
	end
	copyFrame.edit:SetText(str or "")
	copyFrame:Show()
	copyFrame.edit:SetFocus()
	copyFrame.edit:HighlightText()
end


---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local function help()
	ME:Print("commands:")
	print("  /mage - open options")
	print("  /mage unlock | lock | reset - move frames")
	print("  /mage portals - teleport and portal menu")
	print("  /mage spec auto|arcane|fire|frost - override spec detection")
	print("  /mage diag - show what the client lets the addon read (opens a window to copy from)")
	print("  /mage profile - per-character settings: list, share, copy, reset")
	print("  /mage demo - play sample content in every section, for arranging the layout")
	print("  /mage herbs - Herbalism tracker: skill, next herb, timeline and herbs gathered")
	print("  /mage routes - Herb routes: most profitable herbs in this zone and the best loop to farm them")
	print("  /mage farm - Where to farm herbs: every zone's best loop for your level, best gold per hour first")
	print("  /mage overlay - the gathering overlay (live map of herbs round you); /mage overlay + and - zoom, auto (auto zoom back on), reset (back to the middle). Hold Alt over it to drag it or zoom with the wheel")
	print("  /mage run - start / stop the herb route here; /mage skip - skip the stop; /mage focus - fade other panels on herb runs (toggle); /mage focus add - with the mouse over another add-on's panel, fade it too; /mage focus remove")
	print("  /mage prices - scan herb prices at the open auction house")
	print("  /mage menu - quick menu of every part of the addon (also on the minimap button)")
	print("  /mage way herb | way vendor - arrow to the nearest useful herb / a reagent vendor")
	print("  /mage ranks - action buttons on an old spell rank (/mage ranks reset forgets the ones you kept)")
	print("  /mage plates - quick nameplate editor with sample plates")
	print("  /mage loot - loot window: session, last kills, mobs, dungeon runs, party loot")
	print("  /mage loot report - send the dungeon run summary to your party")
	print("  /mage loot goal 50 - set a gold goal (no number clears it); /mage loot reset - start the session over")
	print("  /mage loot pause - pause / resume the session; /mage loot lap [name] - start a new lap")
	print("  /mage insights - luck, where the time goes, records and what to farm")
	print("  /mage loot text <template> - your own gold bar line, e.g. {net}/h net  {luck} luck  {fight} fighting")
	print("  /mage run new | undo - start a new dungeon run now / remove the last saved run")
	print("  /mage bags - what your bags are worth and what to do with each item; /mage sell - sell the vendor pile (at a vendor)")
	print("  /mage gold - gold in and out by source, and net worth per character; /mage export - copyable data")
	print("  /mage goal [item] 20 | price [item] 2g50s | ignore [item] | wish [item] - Shift-click the item into the chat box")
	print("  /mage nodes - saved herb spots (/mage nodes clear to forget them)")
	print("  /mage fct - turn on the game's combat text for buffs (shows '+Fingers of Frost' by name)")
	print("  /mage session - everything since you logged in, ready to copy")
	print("  /mage errors - Lua errors and blocked actions with their stacks, ready to copy (/mage errors clear empties it)")
	print("  /mage herbicons - turn herb and ore icons back on (and keep them on)")
	print("  /mage xplog - show / hide the XP log (/mage xplog clear empties it)")
	print("  /mage rescan - re-read your spellbook and talents now")
	print("  /mage restock - buy reagents up to your limits from the open vendor")
	print("  /mage welcome - setup guide")
	print("  /mage on | off - enable or disable the addon (then /reload)")
end

local function slash(msg)
	local raw = (msg or ""):match("^%s*(.-)%s*$")
	msg = raw:lower()
	local cmd, arg = msg:match("^(%S+)%s*(.*)$")
	if msg == "on" or msg == "off" then
		ME.root.enabled = (msg == "on")
		ME:Print("Addon " .. (msg == "on" and "enabled" or "disabled") .. ". /reload to apply.")
		return
	end
	if not ME.active then
		ME:Print(ME.isMage and "Disabled. /mage on, then /reload." or "This character is not a mage.")
		return
	end
	if msg == "" or msg == "config" or msg == "options" then
		Options:Open()
	elseif msg == "unlock" then
		ME:SetLocked(false)
	elseif msg == "lock" then
		ME:SetLocked(true)
	elseif msg == "reset" then
		ME:ResetPositions()
	elseif msg == "portals" or msg == "portal" then
		ME.Portals:Toggle()
	elseif msg == "demo" or msg == "test" then
		ME.Demo:Toggle()
	elseif msg == "welcome" or msg == "guide" or msg == "setup" then
		ME.Welcome:Toggle()
	elseif msg == "diag" or msg == "debug" then
		Options:Diagnose()
	elseif msg == "herbs" or msg == "herb" or msg == "herbalism" then
		ME.Herbs:Toggle()
	elseif msg == "farm" or msg == "where" or msg == "farm herbs" or msg == "where to farm" then
		ME.Routes:ToggleFarm()
	elseif msg == "overlay" or msg == "radar" or msg == "gather" then
		ME.Overlay:Toggle()
	elseif msg == "overlay reset" then
		ME.Overlay:ResetPosition()
	elseif msg == "overlay auto" then
		ME.db.overlay.autoZoom = true
		ME:Print("Gathering overlay: auto zoom on.")
	elseif msg == "route start" or msg == "route stop" or msg == "run" then
		ME.Routes:StartOrStop()
	elseif msg == "skip" or msg == "route skip" then
		ME.Routes:Skip()
	elseif msg:find("^focus add") then
		ME.Focus:Add(raw:match("^%s*[Ff][Oo][Cc][Uu][Ss]%s+[Aa][Dd][Dd]%s+(%S+)"))
	elseif msg == "focus remove" or msg == "focus clear" then
		ME.Focus:RemoveAll()
	elseif msg == "focus" then
		ME.db.routes.focus = not (ME.db.routes.focus ~= false)
		ME:Print("Herb run focus mode " .. (ME.db.routes.focus and "on: other panels fade while you follow a herb route." or "off."))
		ME.Focus:Update()
	elseif msg == "overlay +" or msg == "overlay in" then
		ME.Overlay:Zoom(-40)
	elseif msg == "overlay -" or msg == "overlay out" then
		ME.Overlay:Zoom(40)
	elseif msg == "prices" or msg == "scan" or msg == "herb prices" then
		ME.HerbPrices:Scan()
	elseif msg == "farm best" then
		ME.Routes:AnnounceFarm()
	elseif msg == "routes" or msg == "route" then
		ME.Routes:Toggle()
	elseif msg == "routes best" or msg == "herbs best" then
		if not (ME.Routes.plan and ME.Routes.plan.z) then ME.Routes:Plan() C_Timer.After(1.5, function() ME.Routes:Announce() end) else ME.Routes:Announce() end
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
		ME.Errors:Clear()
	elseif msg == "session" or msg == "log" then
		ME.Session:Show()
	elseif msg == "way herb" or msg == "way" then
		ME.HerbMap:WaypointNearest()
	elseif msg == "way vendor" then
		ME.Providers:WaypointVendor({ 17020, 17031, 17032 }, "reagents")
	elseif msg == "ranks" then
		ME.LowRank:Check()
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
			ME:Print("Usage: /mage loot text <template>. Tokens: " .. ME.Insights.TOKENS)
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
		ME:Print(ME.HerbMap:Describe())
	elseif msg == "nodes clear" then
		ME.HerbMap:Clear()
		ME:Print("Saved herb spots cleared.")
	elseif msg == "herbicons" then
		ME.db.qol.nodeIcons = true
		ME.QoL:ApplyNodeIcons()
		ME.Nodes:Refresh()
		ME:Print("Herb and ore icons on (Interact Key enabled). The addon keeps them on if a patch resets them.")
	elseif msg == "xplog clear" then
		ME.XPFeed:Clear()
		ME:Print("XP log cleared.")
	elseif msg == "xplog" then
		ME.db.xpfeed.enabled = not ME.db.xpfeed.enabled
		ME.XPFeed:ApplySettings()
	elseif msg == "rescan" then
		ME.Spells:Rebuild()
		ME.Spec:Update()
		local n = 0
		for key in pairs(ME.Spells.DEFS) do if ME.Known(key) then n = n + 1 end end
		ME:Print(("Rescanned: %d spells recognised. Ice Lance: %s."):format(n, ME.Known("IceLance") and "known" or "not found"))
	elseif msg == "restock" then
		if MerchantFrame and MerchantFrame:IsShown() then ME.Reagents:Restock() else ME:Print("Open a vendor first.") end
	elseif cmd == "profile" then
		Options:Profile(arg)
	elseif cmd == "spec" then
		local v = arg:upper()
		if v == "AUTO" or v == "ARCANE" or v == "FIRE" or v == "FROST" then
			ME.db.specOverride = v
			ME.Spec:Update()
			ME:Print("Spec: " .. (v == "AUTO" and ("auto (" .. ME.spec .. ")") or v))
		else
			ME:Print("Usage: /mage spec auto|arcane|fire|frost")
		end
	else
		help()
	end
end

-- /mage profile [use|copy <name>] [reset]
function Options:Profile(arg)
	local sub, name = (arg or ""):match("^(%S*)%s*(.-)$")
	local root = ME.root
	if sub == "use" or sub == "copy" then
		local found = ME:FindProfile(name)
		if not found then
			ME:Print("No profile called '" .. name .. "'. Type /mage profile to list them.")
		elseif found == ME.profileName then
			ME:Print("That is already this character's profile.")
		elseif sub == "use" then
			root.chars[ME.charKey] = found
			ME:Print("This character now shares the profile '" .. found .. "'. /reload to apply.")
		else
			root.profiles[ME.profileName] = CopyTable(root.profiles[found])
			ME:Print("Copied '" .. found .. "' into this character's profile. /reload to apply.")
		end
	elseif sub == "reset" then
		root.profiles[ME.profileName] = {}
		ME:Print("Profile reset to defaults. /reload to apply.")
	else
		ME:Print("profiles (this character uses |cff69ccf0" .. tostring(ME.profileName) .. "|r):")
		local names = {}
		for n in pairs(root.profiles) do names[#names + 1] = n end
		table.sort(names)
		for _, n in ipairs(names) do print("  " .. n) end
		print("  /mage profile use <name> - share that profile with this character")
		print("  /mage profile copy <name> - copy its settings into this character's profile")
		print("  /mage profile reset - back to defaults")
	end
end

SLASH_MAGEEVERYTHING1 = "/mage"
SLASH_MAGEEVERYTHING2 = "/mageeverything"
SlashCmdList.MAGEEVERYTHING = slash

-- Addon compartment (minimap dropdown): left-click options, right-click portals.
function MageEverything_OnCompartmentClick(_, button)
	if not ME.active then return end
	if button == "RightButton" then ME.Portals:Toggle()
	elseif button == "MiddleButton" or (IsShiftKeyDown and IsShiftKeyDown()) then ME.LootWindow:Toggle()
	else Options:Open() end
end

function Options:OnLogin()
	local ok, err = pcall(buildPanel)
	if not ok then ME:Error("options", err) end
end
