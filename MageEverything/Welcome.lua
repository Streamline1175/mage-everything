-- MageEverything: welcome / setup guide.
-- Opens on first install (or after saved settings are wiped) and once after
-- each update. Reopen any time with /mage welcome.
local ADDON, ME = ...
local Welcome = ME:NewModule("Welcome")
local FX = ME.FX

local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
ME.LOGO = MEDIA .. "Logo"

-- Shown on the first page after an update. Newest first.
local CHANGES = {
	["1.35.1"] = {
		"Herb routes: a stop now counts when you look down at it from a cliff or ledge above (or across a gap), instead of only once the walk to it was short. Within 60 yd (with stops passed at 100 yd) it counts at once; from further off but still in reach, after you stand looking at it for 2 seconds. No more walking down among its mobs to check an empty spot. The arrow then leads on from where you stand.",
	},
	["1.35.0"] = {
		"Herb routes no longer take long walks for a few herbs. Once the real walks are known (Polestar), a stretch of stops reached only by a long way round (through a town, round a canyon or ridge) is cut when its herbs are worth less than the walk, and the loop is checked again; a cut that turns out worse is put back. In the Badlands, for example, the loop should no longer go round through Kargath for a handful of herbs.",
		"Ways round elite camps are weighed the same way: a few stops that need a wide way round, or still pass a camp with no way round, are left out when not worth it, so fewer loops come out Risky.",
		"The routes window says how many out-of-the-way stops were cut and how much shorter the loop got. Safety on the window now goes by the real walks. An option turns the cutting off (Herb routes: cut out-of-the-way stretches). Press Rebuild in /mage routes to get the new loop.",
	},
	["1.34.0"] = {
		"Gathering overlay: smaller, 260 px across instead of 340 (if you had kept the old size it changes too; the size slider still goes from 200 to 800).",
		"Herb run focus mode now fades the quest tracker too (the game's and Questie's; an option). Any other add-on's panel can join: put the mouse over it and type /mage focus add (/mage focus remove takes them all off). Their own opacity is put back when the fade ends. /mage diag lists what is faded.",
		"Gold tracker: the last 10 items you looted stay listed beside it (newest next to the bar, older ones dimmer) instead of fading after a few seconds, and are kept across a reload or relog, per character. Coin lines still fade. The list goes above the bar, or below it when there is no room above (an option); turn it off or clear it from the bar's right-click menu.",
	},
	["1.33.0"] = {
		"Herb run focus mode: while you follow a herb route out of combat, the other Mage Everything panels (XP log, gold tracker, herbalism bar, reminders, procs, HUD, portals, cooldowns) fade to 25%, so the overlay and the world stand out. A panel comes back while the mouse is over it, and all of them come back the moment a fight starts or the route ends. Opacity and hover are options; /mage focus toggles it.",
		"Gathering overlay: move it any time by holding Alt over it and dragging (the wheel zooms, right-click puts it back in the middle); without Alt your clicks still go through it to the world. /mage overlay reset and /mage overlay auto (auto zoom back on).",
		"Gathering overlay: the red areas round elites are much lighter, a thin ring with a faint hatch instead of a solid disc, and no longer spill past the overlay's edge. How strongly they are filled is an option (0: ring only).",
		"Herb runs: a soft ping when a herb is found up (an option); a warning once per run when your bags are down to 3 free slots; when you stop, gold per hour, loops and what you gathered by herb. New key bindings: start / stop the herb route (it works out the loop first if there is none) and skip a stop; also /mage run and /mage skip.",
	},
	["1.32.2"] = {
		"Fixed: errors over and over in combat while following a herb route. The check for being stuck read your speed in a way that, once the game hides it in combat, compared a hidden value (about four errors a second). The same kind of read of names (and anything else returning several values) is made safe everywhere.",
		"Error log: /mage errors opens every Lua error from Mage Everything, and any action the game blocked for it, ready to copy: each error once with how often, when, in or out of combat, the zone, the call stack and the locals, plus the add-ons you have loaded. Kept across /reload; /mage errors clear empties it (also buttons under Chores, Troubleshooting). Chat says once when an error is caught. Errors still reach BugSack and the game's own error window as before.",
		"The herb route, overlay, live detection, herb minimap and herb sparkles now run safely: a fault in them is logged once instead of interrupting every quarter second. Ground walked on a route is now also learned when the game hides your speed.",
	},
	["1.32.1"] = {
		"Gathering overlay: a new clean look, now the default. The next stop and its herb are large, the following stops (3, an option) show their icons and legs, and the rest of the loop is a faint thread with small dots instead of an icon and ring at every stop. Drops and stuck places show only close to you, herb spots off the route only when found up, only North is lettered, and it zooms in closer (to 300 yd at most). The header's second line is shorter: stop, picks, up/empty, gold per hour, and bag slots only when 5 or fewer are left. The old look is 'Detailed' in /mage options.",
	},
	["1.32.0"] = {
		"Live herb detection on herb routes: the herb the game marks in front of you (the herb icon option, the game's soft interact target, within its interact range of about 20 yd) is matched to its spot and shows as UP on the gathering overlay, which zooms in on it. The overlay's header and the route arrow lead to it until you pick it or leave it behind. A known spot close in front of you with nothing marked counts as empty: it regrows (dimmed, with the minutes left) like a spot you picked, and if it was your next stop the route goes on.",
		"Herb routes skip stops that are still regrowing (picked by you or found empty within the regrow time; an option), and the way on is worked out from where you stand.",
		"Spots learn how often they are up or empty when you come by, and routes weigh them by it: spots that are usually empty count for less, spots usually up for more.",
		"It checks itself: empty spots count only once the game has marked at least one herb, and if you pick 6 herbs and none was ever marked, it switches itself off and says so. The herb icon option now also widens the game's interact cone to 180 degrees, so herbs beside your path are marked, not only those straight ahead. /mage diag shows what it has seen. Options: live herb detection, skip regrowing stops.",
	},
	["1.31.0"] = {
		"Gathering overlay: a live map of the ground round you, drawn see-through over the game world while you follow a herb route (or any time with /mage overlay, as a gathering radar). It turns with you (or stays north up) and zooms to keep the next stop in view. It shows the loop as walked, the way ahead in bright green with chevrons flowing the way to go, each stop as its herb's icon (the next one large, pulsing, named, with the yards), a pointer at the rim when the next stop is off it, every herb spot near you (dimmed with the minutes left while a spot you picked regrows), the ring where a stop counts as passed, elite camps in red and the drops and stuck places you hit. A header under it gives the next stop with yards and time, loop, herbs picked, gold and gold per hour, time to your gold goal and free bag slots. While it shows, the route arrow and bar make way (an option). Size, zoom, opacity and each layer are options; key bindings toggle and zoom it.",
		"Herb prices from the auction house: open the auction house and a panel beside it scans every herb's lowest price in one click. Herb routes, Where to farm and loot values use those prices ahead of TSM's for 12 hours (an option). The panel also has a Reload button: the TSM desktop app keeps downloading prices, but the game hands them to addons only at login or a reload.",
	},
	["1.30.1"] = {
		"Herb routes: a stop now counts once you are within 100 yd (was 45; an option, 20-200), since herbs that are up show on the minimap well before you get there. If you had kept 45, it moves to 100.",
		"The herb route arrow is redrawn: a bevelled arrow in a compass ring over a soft dark disc, turning smoothly, green when you head at the stop through gold to red behind you, with the distance, the time and the herb's icon under it. Drag it anywhere to move it (no unlocking), turn the mouse wheel over it to resize it; click still skips a stop and right-click stops the route.",
	},
	["1.30.0"] = {
		"Herb routes follow the ground: with Polestar installed, each leg of the loop is a real walking path from Polestar's walking maps, round mountains, cliffs and drops, instead of a straight line over them. The arrow steers by the path's corners, the lines on the minimap, routes map and world map bend with it, and loop times use the walking distance. Herb spots no walk reaches (a peak, a closed ledge) are left out.",
		"Herb routes remember what you run into: a drop off a ledge (falling more than a second) or a place you got stuck (moving 10 s without getting closer) is kept for the zone, the way on is worked out again from where you stand, and later loops there go round it (this is all you get without Polestar).",
		"Herb routes: a stop counts once you are within 45 yd (an option, 10-100), so you are not led onto every spot: herbs that are up show on your minimap. Loop times count the corners you no longer walk into.",
		"The routes window and Details say what the ground comes from. Options: follow the ground, remember drops and stuck places, and a button to forget them.",
	},
	["1.29.1"] = {
		"Herb routes on the minimap: thinner, see-through lines (1 px) that stop short of each stop, and a wider ring on the next stop, so the game's herb icon there stays easy to see. Thickness and opacity are options.",
	},
	["1.29.0"] = {
		"Fixed: Where to farm called a zone Safe from its level range alone, so a loop could run straight through an elite camp (Alterac Mountains' ogres). Loops are now checked against where every mob stands, from Questie's QuestieDB: spots near an elite (up to 4 levels below you) or a mob 4+ levels above you are left out, and the loop goes around camps with turning points of its own.",
		"Herb routes: elite camps and mobs well above you are drawn in red on the routes map, and the window says how safe the loop shown is: Safe (nothing in reach above your level + 2), Careful, Risky (it still passes danger) or Unchecked (no mob data).",
		"Where to farm rates each zone by its loop, not its level range. Without Questie installed zones read Unchecked, never Safe.",
		"Elites you see on nameplates are remembered where you saw them, and loops keep away from them too (Options can forget them). The check can be turned off in Options.",
	},
	["1.28.0"] = {
		"Where to farm herbs (/mage farm, or the button at the top of Herb routes): every zone's best loop for your level, faction and Herbalism skill, best gold per hour first. Each zone is marked Safe (its mobs top out at most 2 levels above you) or Careful (it starts at your level, but parts go higher), with the herbs that carry the loop.",
		"Where to farm: type the gold you need and each zone says how long it takes. Zones a few levels too high are listed apart, for later; enemy-side zones are left out (an option), and zones on the other continent are marked.",
		"Where to farm: click a zone to open its loop in Herb routes; Start then reads Lead me there and puts a waypoint on the loop. When you arrive, the window works the loop out for where you stand.",
	},
	["1.27.1"] = {
		"Fixed: clicking a reminder icon (the Mana gem, water, food, buffs) and clicking the sheep button did nothing. These buttons now act once when you let go of the mouse button, as Polestar's buttons do, whatever your 'cast on key down' setting. Portal menu and decurse bar buttons too. Keybinds to them act when the key comes up.",
		"Polymorph always sets focus (new option, on): the keys that cast Polymorph from your action bars now make the sheep your focus, so the sheep button always re-sheeps the right mob. Clicking the action button with the mouse casts it as before.",
		"The sheep button re-sheeps your focus; with no focus it re-sheeps your previous target and makes that your focus, then switches back to the mob you are fighting.",
		"/mage diag lists your last few button clicks and whether each was a press or a release, for when a click does not cast.",
	},
	["1.27.0"] = {
		"Herb routes: busy zones offer up to four loops as tabs under the map: the best one, one that starts where you stand, and other areas of the zone (named by where they are, like North-east), each with its gold per hour. Click one to show it; Start follows the one shown.",
		"Herb routes: new option to open on the loop near you instead of the best-paying one.",
		"Herb routes: Details opens the full breakdown of the loop shown. It lists gold per hour and per loop, stops and how many were dropped as not worth the detour, length and the average gap between stops, loop time split into moving and picking, and loops per hour. It also gives picks and herbs per loop and per hour, and the value of a pick and of a stop.",
		"Herb routes, Details, part two: a herb-by-herb table per hour (stops, picks, herbs, gold, share), how many of each herb the region sells a day against what you would gather, every assumption the estimate rests on and where it comes from, and the other loops in the zone. Tell me in chat lists the loops too.",
	},
	["1.26.2"] = {
		"Herb routes in crowded zones (Stranglethorn with GatherMate2's data): the loop now covers the best area of the zone for a 15-minute run instead of every spot in it, so it is one you can actually ride. It tries several dense spots, grows an area around each and keeps the one that pays best per hour. Loop length is an option (0 = the whole zone, as before).",
		"Herb routes: cheap herbs (under 25% of what the zone's best herb brings a pick) are left out of the loop; click one in the list to take it anyway. The limit is an option.",
		"Herb routes: spots that are not on the loop are drawn small and faint, so the map and the loop stay readable.",
	},
	["1.26.1"] = {
		"Polestar no longer auto-accepts grey quests: its guide takes every quest it lists at an NPC, low ones too, so Mage Everything now has it leave grey quests (and ones under your levels-below setting) for you to accept by hand, with a note in chat. The rest of Polestar's guide works as before. Option: Polestar: do not let its guide auto-accept grey quests.",
	},
	["1.26.0"] = {
		"Herb routes: the window draws the zone's real map (the game's own map art) with the spots and the loop on it, plus a live arrow for you that turns as you turn.",
		"Herb routes: a guide arrow points at the next stop and turns as you turn, green when you are heading at it and red when it is behind you, with the distance and time to it. It moves on by itself when you get there or pick the herb. Click it to skip a stop, right-click to stop the route.",
		"Herb routes: the loop, the stop you are heading to and a line to it are drawn live on the minimap (round or square, and rotating minimaps too), while you follow a route or have the window open.",
		"Herb routes: TomTom or Polestar can still lead too (an option, and always when the guide arrow is off). Options for the arrow and the minimap drawing are on the options page.",
		"Bags full: Destroy it now destroys the item in one press (as Polestar's bag button does) and loots the rest; there is also a key binding for it (Key Bindings, AddOns). If the game refuses, the item stays on your cursor: click the ground and confirm, and the helper goes that way from then on. With no junk left it offers the cheapest thing you would sell anyway. The game only allows destroying from a press, so it cannot happen with no click at all.",
	},
	["1.25.1"] = {
		"On-screen banners wrap long text (the pace note, records and others) instead of running off in one long line, stay up a little longer when there is more to read, and stack downwards without overlapping each other or the reminders.",
		"Gold bar: the second line (last kill, dungeon run) uses the whole width when the trend or unlooted note is not there, so it is no longer cut short with free space beside it.",
		"Nameplates: a name alone on its row may run past the bar's ends, so long names show in full.",
	},
	["1.25.0"] = {
		"New Herb routes window (/mage routes, or the minimap menu): the herbs that grow in your zone, most profitable first, with the price each brings after the auction cut and how often it sells (TSM or Auctionator), herbs per pick, spots known and an estimated gold per hour.",
		"The best loop through the zone's herb spots (yours and GatherMate2's), drawn on a small map and on the world map. It leaves out spots that cost more time than they pay. Click a herb to leave it out of the loop.",
		"Start route: the arrow (TomTom, Polestar or the game's map pin) leads you from stop to stop, and a small bar shows the next stop, herbs picked and live gold per hour. The estimate learns your own herbs per pick, how often spots have a herb up, and your mount speed.",
		"/mage routes best tells you the top herbs for your zone in chat.",
		"Reminder icons are spaced by their captions, so long ones (Cannibalize, Reagents, No wand) no longer run together.",
	},
	["1.24.0"] = {
		"Auto-accept leaves low quests to you: from an NPC with several quests it takes the ones worth doing, one after another, and skips the grey ones, telling you which it left. Click one to accept it yourself.",
		"A grey quest's own page is no longer accepted for you (an NPC with only that quest, or one you clicked to read).",
		"New setting: also skip quests a set number of levels below you, not only grey ones (Chores tab; 0 = grey only).",
	},
	["1.23.0"] = {
		"A modern look for every window: dark glass with a soft shadow, a slim accent line along the top, a flat close button, and windows that fade in.",
		"Loot window: tabs with an accent underline, striped rows with a coloured hover bar, section headings with a fading rule, and stat tiles on the Session and Insights tabs (net per hour, likely cash, luck, your average).",
		"Insights: where the time goes, value by source and laps are drawn as coloured bars.",
		"Options: toggle switches in place of tick boxes, sliders that fill with your spec colour, flat dropdowns and buttons, and a search box that lights up while you type.",
		"The minimap menu, the gold bar's right-click menu, the rank checker, herbalism, nameplate editor, copy window, welcome guide and demo panel share the same style.",
	},
	["1.22.0"] = {
		"New Insights tab in the loot window (/mage insights): what your loot is really worth, where the hour goes, luck, laps, records and what to farm.",
		"Likely cash: auction value after the 5% cut and deposit, weighted by how often the item really sells (TSM sale rate). Slow sellers (under 10% sell) are counted apart, and drop banners say when a price is old or the item sells slowly.",
		"Net gold per hour: repairs, vendor buys (water, food, reagents) and flights during the session are taken off.",
		"Where the hour goes: fighting, drinking (and Evocation), looting, looking for the next mob, flying, dead, with a tip when one stands out.",
		"Luck: your kills against what those mobs usually drop for you, the normal rate for the farm, and which drop made a lucky session lucky.",
		"Pause the session (right-click the gold bar, or /mage loot pause), and laps to compare spots: a new lap on each zone change, or /mage loot lap.",
		"Value by source: mobs, herbs, mining, skinning, fishing, chests, containers, quests.",
		"Records: best hour, best session, best lap per zone, your average session and this one against it, with a banner when you beat one.",
		"A note when the last 15 minutes fall well below your session's rate (someone else on the spot?), naming your next best farm.",
		"What to farm: your best mobs that still give XP and the level each turns grey, and other mobs that drop your most valuable items (from Questie or Dungeon Quest Atlas).",
		"The gold bar's second line can show net rate and luck, likely cash, the time split, the current lap, or your own text (/mage loot text {net}/h net  {luck} luck).",
		"Fixed: things you buy from a vendor, take from the mailbox, get back from the auction house or trade no longer count as loot.",
	},
	["1.21.0"] = {
		"New look for the gold bar: a dark glass card with your last drop as a round icon, the total and gold per hour rolling up as they change, a green or red trend (last 15 minutes against your session), a 30-minute sparkline of what you looted each minute, and a goal line along the bottom. Big drops sweep a shine across it.",
		"Bags-full helper restyled to match: it slides in with the item glowing, points at the item's slot in your bags if the game will not hand it over, and turns green with a tick once the slot is free.",
		"With Polestar installed, both use its cleaner Inter font.",
	},
	["1.20.3"] = {
		"Fixed: the proc icon strip sat on top of the HUD's top row, and the Sheep button on the Dampen Magic icon. The strip now sits just above the HUD, the cooldowns just below it and the Sheep button to its left, and they follow the HUD when you move or resize it (until you drag one yourself; /mage reset puts everything back).",
		"Fingers of Frost on the proc strip: the game has more than one spell by that name, and the strip only asked for one. It now accepts all of them and learns the one your client really uses (shown in /mage diag).",
		"At most three proc banners at once, so they no longer climb into the reminders.",
	},
	["1.20.2"] = {
		"Bags-full helper fixed: the game does not let addons destroy items, so clicking Destroy did nothing. It now puts the item on your cursor; click the ground and confirm the game's own destroy prompt, and what did not fit is looted. The window also sizes to its text now.",
	},
	["1.20.1"] = {
		"Fixed: a sheep was often counted as over the moment you cast it (the game re-creates the nameplate when the enemy turns into a sheep). The timer now follows it onto its new plate.",
		"Cone of Cold, Arcane Explosion, Blast Wave and the Frost Nova prompt are only suggested when enemies are within 10 yards, not whenever enough enemies are in the fight.",
		"Will of the Forsaken is only prompted when the game says you are feared, charmed or asleep, not for stuns and roots it cannot break.",
		"Cold Snap is only prompted once Frost Nova and Ice Block (or Ice Barrier) are both spent in a hard fight.",
		"No more \"check the AH\" alerts for BoE items that have no sell price (quest bags and the like).",
	},
	["1.20.0"] = {
		"Fixed: fast loot stopped working with the Auto Loot key set to None, and could retry endlessly with full bags; auto hand-in could read the reward count too early; auto-accept took repeatable and grey quests; HUD keybinds could miss higher ranks.",
		"Reads your other addons: Questie (where items drop, who sells them), Dungeon Quest Atlas (dungeon quests and bosses), Pawn (upgrade %), Syndicator (items on all characters), What's Training? (costs), DBM (boss kills), auxForever (prices), GatherMate2 data, TomTom / Polestar (arrows). /mage diag lists what it found.",
		"Quest marks on nameplates (sword or bag with 3/10) and a check for action buttons on old spell ranks. Both stay off while Questie, OneForAll or Nova already do the job.",
		"Game-drawn proc icons: Fingers of Frost, Heating Up, Missile Barrage, Clearcasting and Winter's Chill with exact stacks, even in combat.",
		"New: flight timer, durability warning, bags-full helper, skip NPC chatter, hide red error spam, arrow to the nearest useful herb or a reagent vendor. Gear scoring counts Frost damage and changes with your level.",
		"Anything OneForAll or Leatrix Plus already does (fast loot, quests, junk, repair, loot feed, node glow, error hiding...) is left to it, so nothing happens twice.",
	},
	["1.19.0"] = {
		"Bags tab (/mage bags): what everything you carry is worth, with a verdict for each item: Auction, Vendor, Disenchant, Equip, Old gear, No price or Keep. At a vendor, one button sells the vendor pile.",
		"Gold tab (/mage gold): real gold in and out by source (loot, quests, vendor sales, repairs, mail and auctions, training, flights), and net worth per character. History now shows what your loot actually sold for, and gold and XP per hour by zone.",
		"Goals: Alt-click any item (or /mage goal [item] 20) to track it, with progress in the loot feed and time to go. Right-click an item to ignore it in totals; /mage price [item] 2g sets your own price.",
		"Wishlist: /mage wish [item], or right-click an upgrade in the Dungeon tab. You are told when it drops, reminded at the boss, and roll advice says Need.",
		"Optional auto-greed rule (off by default): rolls Greed on lesser items that are neither an upgrade nor on your wishlist. It never rolls Need.",
		"/mage export gives a copyable text of days, ledger, mobs, zones, runs and characters.",
	},
	["1.18.0"] = {
		"Minimap button: click for a quick menu with an icon for every part of the addon, right-click for options, Shift-click for loot and gold. /mage menu opens the same menu.",
		"Key bindings for the quick menu, options, loot window, nameplate editor, portals, herb tracker and unlocking frames (Key Bindings > AddOns > Mage Everything).",
		"Options: icons on the tabs, a search box that finds any setting by name or description, and Reset this tab.",
		"Unlocked frames: the mouse wheel over a blue box resizes that part, and right-click puts just that part back.",
		"Nameplate editor: each texture button shows a strip of its texture, each font button is written in its font. Chat messages from the addon carry its icon.",
	},
	["1.17.0"] = {
		"Loot window: icons on every row (items, coin, mobs, bosses, class icons and colours for party members, the game's Need / Greed / Pass icons on rolls), icons on the tabs, and coin icons for money.",
		"Click a mob in the Mobs tab to open its drop table in place. Shift-click any item to link it in chat; Ctrl-click to try it on.",
		"New History tab: value, gold per hour and kills for each day you played, and the last 7 days together.",
		"Loot feed above the gold bar: each pickup with its icon and value, fading after a few seconds. The bar's icon is your last drop.",
		"The gold bar warns when corpses with loot are waiting (\"2 unlooted\"), and right-click opens a menu: loot window, mobs, party report, feed and alerts on / off, new session.",
	},
	["1.16.0"] = {
		"Loot: the gold bar now shows your last kill (what it dropped, its value, and its average). Click it for the new loot window: Session, Last kills, Mobs, Dungeon, Party.",
		"Every mob you farm is tracked: kills, value per kill, time per kill, gold and XP per hour of fighting, drop rates from your own loots (with how sure they are and how unlucky a dry streak is), and a good / average / poor farm verdict. Mob and item tooltips show it too.",
		"New: loot left on the ground (corpses with loot you never opened), which pull size pays best, when your bags will be full, a 15-minute rate beside the session rate, a gold goal, and the session clock pausing on breaks and surviving a /reload.",
		"Dungeons: runs are tracked (time, XP, bosses with split times against your average, deaths, your loot and the party's) with a summary, a comparison with earlier runs and a net figure after repairs. A reset starts a new run; the instances-per-hour limit is counted.",
		"Group loot: every roll with who chose what and who won, loot value per player split into needed and cash against an even split, roll advice (Need for upgrades, else what it is worth), and upgrades still ahead learned from drops you have seen.",
		"Mage services: water and food handed out per player, portals and tips, and which mana users have had nothing yet.",
	},
	["1.15.0"] = {
		"The options page now has tabs: HUD, Reactions, Nameplates, XP, Alerts, Reminders, Loot & gear, Gathering, Group and Chores. Settings sit in two columns under section headings; hover one for details.",
		"Will of the Forsaken (Undead): the reaction icon shows it when you are feared, charmed or asleep, and it leads the low-health alert then.",
	},
	["1.14.1"] = {
		"Loot alerts now catch green BoEs better: a random-suffix item (\"of the Eagle\") with no price of its own uses the plain item's price, disenchant value counts, and BoE gear with no price data at all is flagged so you can check the auction house.",
	},
	["1.14.0"] = {
		"Loot value: every drop is priced (TSM or Auctionator if installed, else vendor). Banner and sound for valuable drops and for rare / epic / legendary items; a gold bar shows session loot and gold per hour. /mage loot lists the best drops.",
		"Gear upgrades: a banner when you loot one, the best quest reward pointed out, and an upgrade line on item tooltips.",
		"Rare mob alerts from nameplates, target, mouseover and minimap finds.",
		"Herb spots: where you pick herbs is saved and shown on the world map and minimap (GatherMate2's data too, if installed).",
		"Group helper: reminders to buff Intellect and remove curses on party members, a decurse bar that works in combat, and a banner when someone asks for water, food or a portal.",
		"Faster auto-loot, a bags-nearly-full warning, and optional automatic quest accept / hand-in (off by default; Shift skips). Grey items the auction house values are no longer auto-sold.",
	},
	["1.13.3"] = {
		"Nameplate distance is now a single moving number (\"~23\") by default: worked out from when the mob crosses each range step, its speed and yours (the method the Good Range addon describes). It holds still when you both stop. The confirmed band (\"20-25\") is still a choice in /mage plates.",
		"Finer range steps: the game's follow distance (27-28 yd) and a 15 yd check were added.",
	},
	["1.13.2"] = {
		"Nameplate distance shows exact yards, updating as the mob moves, whenever the game gives addons the enemy's position; otherwise the yard band. Your target's distance updates 10 times a second.",
		"/mage diag says whether exact distance is available (\"exact:\" on the target distance line).",
	},
	["1.13.1"] = {
		"Nameplates show how far each enemy is, as a yard band (\"20-25\"), with the icon of the shortest-range spell you can cast from there: Frost Nova up close, Fire Blast inside its range, Frostbolt inside yours.",
		"Colours: orange close (Nova / cone range), yellow Fire Blast range, green casting range, red out of range. Turn it off or limit it to your target in /mage plates.",
	},
	["1.13.0"] = {
		"Nameplates: 30 styles modelled on Plater, Kui, ElvUI, Threat Plates, Platynator, Blizzard and more. Hover one in /mage plates to see what it copies.",
		"Enemy cast bars now fill with real progress, show the time left, who the spell is aimed at (>> YOU << when it is you), glow on important spells and flash red when interrupted.",
		"Nameplates: damage trail, smooth health, absorb shields, raid icons, focus border, fill spark, 13 bar textures, 5 fonts.",
		"Bar colour by reaction, health gradient, spec, or Dark (the missing health shows the colour). Target markers: chevron, underline, brackets and starburst added.",
		"Sliders for cast bar height, debuff size and how faded the other plates are; a Stack plates switch; the sample plates now sit above the editor.",
		"Fixed: Blizzard's hidden debuff icons could block clicks on a nameplate; a channelled cast could disappear from its plate as soon as it began.",
	},
	["1.12.0"] = {
		"Nameplates: pick the enemy and neutral bar colours (swatches or any colour) in /mage plates.",
		"Nameplates: the target border and the larger target can each be turned off.",
		"Nameplates: Improved Counterspell's silence shows as SILENCED before LOCKED; Arctic Reach widens the Frost Nova check.",
	},
	["1.11.2"] = {
		"Nameplate target marker can now be None (no glow, no arrows).",
	},
	["1.11.1"] = {
		"Nameplates show real health: value and percent by default (also percent only, value only, or current / max).",
		"Quick nameplate editor re-laid out so nothing overlaps; health text choice added.",
		"Fixed: the gold wand-finish edge on nameplates never appeared in combat.",
	},
	["1.11.0"] = {
		"Quick nameplate editor: /mage plates opens a small panel beside sample plates. Clicks apply instantly.",
		"Four one-click looks (Arcane glow, Clean flat, Minimal, Big & bold) to start from.",
	},
	["1.10.1"] = {
		"Nameplates: enemy casts now fill up as they progress, using the game's own cast bar, with KICK beside it.",
		"Dampen Magic cast before logging in is now picked up, so the badge knows it is on during fights.",
		"Session log: each fight lists what you cast when it differed from the suggestion.",
	},
	["1.10.0"] = {
		"Nameplates: your debuffs now show above each enemy, with timers, in combat too.",
		"Nameplates: styles, bar textures, sizes, target arrows, threat colours, mouseover and fading. Preview with /mage plates.",
		"Blizzard's default enemy plates stay hidden under the custom ones.",
		"Dampen Magic: no longer shown as missing when the game simply won't say; your casts are remembered across logins.",
	},
	["1.9.1"] = {
		"Fingers of Frost is now estimated in combat (the game hides the buff), so the rotation and banner can use it.",
		"Nameplates: LOCKED countdown on the enemy you Counterspelled, and Counterspell's cooldown beside enemy casts.",
		"/mage fct turns on the game's buff combat text, which names Fingers of Frost when it procs.",
	},
	["1.9.0"] = {
		"Mage enemy nameplates: health, casts with KICK, your debuffs, sheep / frozen / stack states, threat and caster marks.",
		"Session log: /mage session shows everything since you logged in, with fight summaries, ready to copy.",
	},
	["1.8.3"] = {
		"Fixed: a blank realm name on login could start a fresh settings profile. Your settings are restored.",
		"Herb icons: the addon now spots when the game's Interact Key setting was turned off; /mage herbicons fixes it.",
	},
	["1.8.2"] = {
		"The XP feed is now a scrollable XP log: every gain is kept (saved per character); mouse wheel scrolls back.",
		"Mini herb tracker: a small always-on bar with the next herb to unlock.",
	},
	["1.8.1"] = {
		"Mini herb tracker: a small always-on bar with the next herb to unlock. Drag it anywhere; click for the full tracker.",
		"Live XP feed beside the XP bar.",
	},
	["1.8.0"] = {
		"Live XP feed beside the XP bar: every gain with its source, rested part and share of the level. Hover for session totals.",
		"Herb icons: settings are re-applied if the game resets them, and a sparkling on-screen alert appears if a node's icon is unavailable.",
	},
	["1.7.3"] = {
		"Fixed: some logins started you on a fresh settings profile. Your original settings and herb counts are restored.",
		"Herb sparkles also work when the game's own Interact Icons setting is on.",
	},
	["1.7.2"] = {
		"Fixed: the herb and ore sparkles could fail to find the node's icon. /mage diag reports on them.",
		"Dampen / Amplify Magic badge on the HUD for every targeted enemy.",
	},
	["1.7.1"] = {
		"Dampen / Amplify Magic badge on the HUD for every targeted enemy, and an in-combat prompt against casters.",
		"Herbalism tracker (/mage herbs): skill bar, next herb, a timeline of every herb and how many you've gathered.",
	},
	["1.7.0"] = {
		"Herbalism tracker (/mage herbs): skill bar, next herb to unlock, a timeline of every herb and how many you've gathered.",
		"Banner when a skill-up lets you gather a new herb.",
		"Herb and ore icon sparkles, and turns green when in reach.",
	},
	["1.6.2"] = {
		"Herb and ore icon now sparkles: bigger icon, turning starburst, rising sparkles; turns green when in reach.",
		"Sheep button: click (or bind a key) to re-sheep in combat. Key Bindings > AddOns > Mage Everything.",
	},
	["1.6.1"] = {
		"Optional: an icon over the herb or ore node in front of you (off by default, see /mage).",
		"Sheep button: click (or bind a key) to re-sheep in combat. Key Bindings > AddOns > Mage Everything.",
		"Fewer false procs and freezes; Cannibalize only with a usable corpse; Dampen / Amplify by target.",
	},
	["1.6.0"] = {
		"Sheep button: click (or bind a key) to re-sheep in combat. Key Bindings > AddOns > Mage Everything.",
		"Fewer false 'sheep broke' alerts: tabbing away mid-cast no longer counts as hitting the sheep.",
		"Frost Nova: shatter suggestions only when the target was in range, and only for one spell.",
		"Heating Up, Missile Barrage, Clearcasting and Fingers of Frost need their talent before they are suggested.",
		"Cannibalize only appears while you target a usable corpse in range.",
		"Dampen / Amplify Magic suggested before a pull, chosen by whether the enemy is a caster.",
	},
	["1.5.4"] = {
		"Rotation display re-laid out: status badges in their own row, and each line of text on its own full-width line, so nothing overlaps.",
		"Frost: Fire Blast / Ice Lance are used between Frost Novas instead of being held back.",
		"Spells granted by talents are picked up straight away; /mage rescan forces a re-read.",
	},
	["1.5.3"] = {
		"Frost: Fire Blast / Ice Lance are now used between Frost Novas instead of being held back (toggle in /mage).",
		"Spells granted by talents are picked up straight away; /mage rescan forces a re-read.",
		"Eat and Cannibalize are only offered for a short while after a fight.",
	},
	["1.5.2"] = {
		"Eat and Cannibalize are now only offered for a short while after a fight, and are removed completely otherwise.",
		"Drink is properly hidden until your mana is low; no hidden button shows a tooltip.",
		"Reagent check with optional restocking at vendors (off by default). See /mage.",
	},
	["1.5.1"] = {
		"The Drink button is now properly hidden (no tooltip, no click) until your mana is low.",
		"Eat and Cannibalize no longer show a tooltip while they are invisible.",
		"Reagent check with optional restocking at vendors (off by default). See /mage.",
	},
	["1.5.0"] = {
		"Reagent check: a reminder when you are out of runes, Arcane Powder or Light Feathers for spells you know.",
		"Optional restocking at vendors (off by default) with a limit per reagent and bag slots kept free. See /mage.",
		"Removed the spinning orb from the experience bar.",
	},
	["1.4.3"] = {
		"Removed the spinning orb from the leading edge of the experience bar.",
		"Undead: a Cannibalize button appears out of combat when your health is low.",
		"Polymorph timer ends when the sheep breaks or dies.",
	},
	["1.4.2"] = {
		"Undead: a Cannibalize button appears out of combat when your health is low.",
		"Polymorph timer ends when the sheep breaks or dies, with a SHEEP BROKE banner and a re-sheep prompt.",
		"Drink and Eat buttons only appear when your mana or health is low.",
	},
	["1.4.1"] = {
		"Polymorph timer now ends when the sheep breaks or dies, with a SHEEP BROKE banner and a re-sheep prompt.",
		"Drink and Eat buttons only appear when your mana or health is low.",
		"The addon reads your individual talents; /mage diag reports much more.",
	},
	["1.4.0"] = {
		"Drink and Eat buttons now only appear when your mana or health is low.",
		"The addon reads your individual talents, so talent-specific advice (Winter's Chill, Improved Scorch) is exact.",
		"A warning appears if enemy nameplates are off, since AoE suggestions need them.",
		"/mage diag now lists talents, missing keybinds, unrecognised spells and what the game has sent this session.",
	},
	["1.3.3"] = {
		"Experience bar: brighter fill, lighter text backing, and no pale strips above or below it.",
		"Drink and Eat buttons now work: they stay available out of combat and glow when mana or health is low.",
		"/mage diag reports more about what the game allows in combat.",
	},
	["1.3.2"] = {
		"Drink and Eat buttons now work: they stay available out of combat and glow when mana or health is low.",
		"Removed the pale glow strips above and below the experience bar.",
		"/mage diag reports more about what the game allows in combat.",
	},
	["1.3.1"] = {
		"Removed the pale glow strips above and below the experience bar.",
		"Everything from 1.3.0: Polymorph timer, wand badge, food and drink buttons, trainer reminders, profiles.",
	},
	["1.3.0"] = {
		"Polymorph: a countdown from your cast, a warning before it ends, and a prompt to sheep the add.",
		"Wand: a finisher badge when your target is nearly dead, and a reminder if no wand is equipped.",
		"Click-to-use food and drink buttons; mana gem suggested when you run dry.",
		"Trainer reminders: what you can learn now, and a banner when a level unlocks more.",
		"Interrupt prompt for a casting focus; Remove Lesser Curse button out of combat.",
		"Settings are now per character (/mage profile). /mage diag opens a window you can copy from.",
	},
	["1.2.0"] = {
		"Demo mode: /mage demo plays sample content in every section so you can arrange the layout.",
		"Experience bar redesign: outlined text on a dark plate, with details on their own line.",
		"New bar effects: flowing energy, drifting motes, a spinning orb, breathing glow and floating +XP.",
		"Drag handles are now see-through outlines, so you can see what you are moving.",
	},
	["1.1.1"] = {
		"Frames can now be moved from the game's Edit Mode: open it and drag the blue boxes.",
		"Shift-drag the XP bar to move it at any time.",
		"Drag handles are larger, so the thin XP bar is easy to grab.",
	},
	["1.1.0"] = {
		"New logo and this welcome guide.",
		"Spell data matched to the Forever 1.60.1 game tables.",
		"Procs read from mana cost and cast time, which stay visible in combat.",
		"Rotation fixes for Heating Up, Arcane Blast, Fingers of Frost and Winter's Chill.",
	},
}

local W, H = 600, 440
local frame, pages, pageIndex, firstRun = nil, {}, 1, false

---------------------------------------------------------------------------
-- Small widget helpers
---------------------------------------------------------------------------
local function text(parent, font, str, r, g, b)
	local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
	fs:SetJustifyH("LEFT")
	fs:SetJustifyV("TOP")
	if str then fs:SetText(str) end
	if r then fs:SetTextColor(r, g, b) end
	return fs
end

local function button(parent, label, width, onClick)
	local b = FX.Button(parent, label, width or 110, 26, { size = 12 })
	b:SetScript("OnClick", onClick)
	return b
end

-- Checkbox bound to a settings table entry.
local function checkbox(parent, label, tbl, key, onChange)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(260, 22)
	local box = b:CreateTexture(nil, "BACKGROUND")
	box:SetSize(18, 18)
	box:SetPoint("LEFT", 0, 0)
	box:SetColorTexture(0.05, 0.06, 0.12, 1)
	local edge = b:CreateTexture(nil, "BORDER")
	edge:SetPoint("TOPLEFT", box, -1, 1)
	edge:SetPoint("BOTTOMRIGHT", box, 1, -1)
	edge:SetColorTexture(0.41, 0.8, 0.94, 0.9)
	box:SetDrawLayer("ARTWORK")
	local mark = b:CreateTexture(nil, "OVERLAY")
	mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
	mark:SetSize(22, 22)
	mark:SetPoint("CENTER", box, "CENTER", 0, 0)
	local fs = text(b, "GameFontHighlight", label)
	fs:SetPoint("LEFT", box, "RIGHT", 8, 0)
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.06)
	function b:Refresh() mark:SetShown(tbl[key] and true or false) end
	b:SetScript("OnClick", function(self)
		tbl[key] = not tbl[key]
		self:Refresh()
		if onChange then onChange() end
	end)
	b:Refresh()
	return b
end

local function applyAll()
	for _, m in ipairs(ME.modules) do
		if m.ApplySettings then pcall(m.ApplySettings, m) end
	end
	if ME.Reminders then ME.Reminders:Update() end
end

---------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------
local function newPage(title)
	local p = CreateFrame("Frame", nil, frame)
	p:SetPoint("TOPLEFT", 28, -132)
	p:SetPoint("BOTTOMRIGHT", -28, 52)
	p.title = title
	p:Hide()
	pages[#pages + 1] = p
	return p
end

local function paragraph(p, str, anchor, gap, font, r, g, b)
	local fs = text(p, font or "GameFontHighlight", str, r, g, b)
	fs:SetWidth(W - 56)
	fs:SetSpacing(3)
	if anchor then
		fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -(gap or 10))
	else
		fs:SetPoint("TOPLEFT", 0, 0)
	end
	return fs
end

local function buildPages()
	-- 1. Welcome / what's new -----------------------------------------------
	local p = newPage("Welcome")
	p.body = paragraph(p, "")
	p.OnShow = function(self)
		local lines = {}
		if firstRun then
			lines[#lines + 1] = "Your mage companion for WoW Forever is installed."
			lines[#lines + 1] = ""
			lines[#lines + 1] = "|cff69ccf0What it does|r"
			lines[#lines + 1] = "  - Shows the best spell to press next, with its keybind and the reason"
			lines[#lines + 1] = "  - Warns you to interrupt, root, shield or recover mana"
			lines[#lines + 1] = "  - Pops a banner when a proc is ready"
			lines[#lines + 1] = "  - Tracks your cooldowns and flashes them when they return"
			lines[#lines + 1] = "  - Replaces the XP bar with one themed to your talent tree"
			lines[#lines + 1] = "  - Reminds you about buffs, water and mana gems out of combat"
			lines[#lines + 1] = ""
			lines[#lines + 1] = "The next few pages take about a minute."
		else
			lines[#lines + 1] = ("Updated to version |cff69ccf0%s|r."):format(ME.version)
			lines[#lines + 1] = ""
			lines[#lines + 1] = "|cff69ccf0What's new|r"
			for _, line in ipairs(CHANGES[ME.version] or { "Maintenance update." }) do
				lines[#lines + 1] = "  - " .. line
			end
			lines[#lines + 1] = ""
			lines[#lines + 1] = "Your settings and frame positions were kept. Page through for a refresher, or close this window."
		end
		self.body:SetText(table.concat(lines, "\n"))
	end

	-- 2. Your mage ------------------------------------------------------------
	p = newPage("Your mage")
	local specPage = p
	p.body = paragraph(p, "")
	local label = paragraph(p, "Rotation used:", p.body, 16, "GameFontNormal")
	local specButtons = {}
	local function refreshSpec()
		for _, b in ipairs(specButtons) do
			local on = (ME.db.specOverride or "AUTO") == b.value
			b:SetAlpha(on and 1 or 0.55)
			if on then b:LockHighlight() else b:UnlockHighlight() end
		end
	end
	for i, v in ipairs({ "AUTO", "ARCANE", "FIRE", "FROST" }) do
		local b = button(p, v == "AUTO" and "Automatic" or FX.themes[v].name, 104, function()
			ME.db.specOverride = v
			ME.Spec:Update()
			refreshSpec()
			specPage:OnShow()
		end)
		b.value = v
		b:SetPoint("TOPLEFT", label, "BOTTOMLEFT", (i - 1) * 110, -8)
		specButtons[i] = b
	end
	p.OnShow = function(self)
		local t = FX.Theme()
		local pts = ME.specPoints
		local known = 0
		for key in pairs(ME.Spells.DEFS) do
			if ME.Known(key) then known = known + 1 end
		end
		local lines = {
			("Level |cffffffff%d|r mage, playing |cff%02x%02x%02x%s|r."):format(UnitLevel("player") or 1,
				t.r * 255, t.g * 255, t.b * 255, t.name),
			("Talent points:  Arcane |cffb873ff%d|r   Fire |cffff8c1a%d|r   Frost |cff73d9ff%d|r"):format(
				pts.ARCANE, pts.FIRE, pts.FROST),
			("Spells recognised in your spellbook: |cffffffff%d|r"):format(known),
			"",
			"The rotation follows the tree with the most points, and switches by itself when you respec. "
				.. "Before your first talent point it uses a simple leveling list.",
		}
		if not ME.specDetected then
			lines[#lines + 1] = ""
			lines[#lines + 1] = "|cffffaa33Talent points could not be read on this client - pick a tree below.|r"
		end
		self.body:SetText(table.concat(lines, "\n"))
		refreshSpec()
	end

	-- 3. Reading the display ----------------------------------------------------
	p = newPage("Reading the display")
	local demo = CreateFrame("Frame", nil, p)
	demo:SetSize(W - 56, 78)
	demo:SetPoint("TOPLEFT", 0, 0)
	local function demoIcon(size, key, x, caption, r, g, b)
		local icon = FX.Icon(demo, size)
		icon.cd:Hide()
		icon:SetPoint("LEFT", demo, "LEFT", x, 8)
		icon.tex:SetTexture(ME.SpellIcon(key))
		FX.Border(icon, 1, r or 0, g or 0, b or 0, 1)
		local fs = text(demo, "GameFontNormalSmall", caption, r or 1, g or 0.82, b or 0)
		fs:SetPoint("TOP", icon, "BOTTOM", 0, -3)
		return icon
	end
	demoIcon(38, "Counterspell", 60, "Reaction", 1, 0.82, 0.2)
	local mainIcon = demoIcon(54, "Frostbolt", 150, "Cast now", 0.45, 0.85, 1)
	FX.Glow(mainIcon):Start()
	demoIcon(32, "FireBlast", 250, "Next")
	demoIcon(32, "FrostNova", 292, "Then")
	demoIcon(38, "IceBlock", 400, "Low health", 1, 0.2, 0.2)
	paragraph(p, table.concat({
		"|cff73d9ffCast now|r - the big icon. The corner shows your keybind; the line under it says why. "
			.. "It glows for a proc and turns red when the target is out of range.",
		"|cffffffffNext / Then|r - what is likely to follow, so you can plan a step ahead.",
		"|cffffd133Reaction|r - appears only when needed: Counterspell, Frost Nova, Ice Barrier, Cold Snap, Evocation.",
		"|cffff4040Low health|r - a pulsing icon with your best defensive when health drops under the threshold.",
		"Below the display sit thin health and mana bars and the cooldown row. Proc banners appear above your character.",
	}, "\n"), demo, 12)

	-- 4. Quick setup ---------------------------------------------------------------
	p = newPage("Quick setup")
	local intro = paragraph(p, "Choose what to show. Everything here can be changed later with |cff69ccf0/mage|r.")
	local db = ME.db
	local items = {
		{ "Next-spell display", db.hud, "enabled" },
		{ "Cooldown row", db.cooldowns, "enabled" },
		{ "Proc banners", db.alerts, "enabled" },
		{ "Proc sound", db.alerts, "sound" },
		{ "Mage experience bar", db.xp, "enabled" },
		{ "Hide the default XP bar (needs /reload)", db.xp, "hideBlizzard" },
		{ "Clickable reminders", db.reminders, "enabled" },
		{ "Low health / mana alerts", db.panic, "enabled" },
		{ "Sell junk at vendors", db.qol, "sellJunk" },
		{ "Repair at vendors", db.qol, "autoRepair" },
	}
	p.checks = {}
	for i, it in ipairs(items) do
		local c = checkbox(p, it[1], it[2], it[3], applyAll)
		local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
		c:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", col * 275, -12 - row * 26)
		p.checks[i] = c
	end
	local move = button(p, "Move the frames", 150, function()
		Welcome:Close()
		ME:SetLocked(false)
	end)
	move:SetPoint("BOTTOMLEFT", 0, 4)
	local demoBtn = button(p, "Demo mode", 110, function()
		Welcome:Close()
		ME.Demo:Start()
	end)
	demoBtn:SetPoint("LEFT", move, "RIGHT", 8, 0)
	local moveHint = text(p, "GameFontDisableSmall", "Demo mode plays sample content in every section while you drag things into place.")
	moveHint:SetPoint("LEFT", demoBtn, "RIGHT", 10, 0)
	moveHint:SetWidth(250)
	p.OnShow = function(self)
		for _, c in ipairs(self.checks) do c:Refresh() end
	end

	-- 5. Good to know ---------------------------------------------------------------
	p = newPage("Good to know")
	paragraph(p, table.concat({
		"|cff69ccf0Commands|r",
		"  /mage                   options",
		"  /mage unlock  |  lock   move the frames (or open Edit Mode; Shift-drag the XP bar)",
		"  /mage demo              sample content everywhere, for arranging the layout",
		"  /mage portals           teleport and portal menu",
		"  /mage herbs             Herbalism tracker",
		"  /mage routes            Herb routes: best herbs here and a farming loop",
		"  /mage session           everything since you logged in, ready to copy",
		"  /mage plates            quick nameplate editor with sample plates",
		"  /mage spec fire         force a rotation (auto, arcane, fire, frost)",
		"  /mage diag              show what the game lets the addon read (copyable)",
		"  /mage profile           per-character settings",
		"  /mage welcome           this guide",
		"",
		"|cff69ccf0What the game allows|r",
		"  - No addon may press buttons for you: the display shows the key, you press it.",
		"  - In combat the game hides exact health, mana and buffs from addons. Suggestions use what "
			.. "stays visible - cooldowns, spell costs, cast times and your own casts - so a few things "
			.. "(Fingers of Frost, whether a root broke early) can be missed.",
		"",
		"If a suggestion looks wrong, run |cff69ccf0/mage diag|r in and out of combat and compare.",
	}, "\n"))
end

---------------------------------------------------------------------------
-- Frame
---------------------------------------------------------------------------
local function showPage(i)
	pageIndex = math.max(1, math.min(#pages, i))
	for n, p in ipairs(pages) do p:SetShown(n == pageIndex) end
	local p = pages[pageIndex]
	if p.OnShow then
		local ok, err = pcall(p.OnShow, p)
		if not ok then ME:Error("welcome page", err) end
	end
	frame.pageTitle:SetText(p.title)
	frame.back:SetEnabled(pageIndex > 1)
	frame.next:SetText(pageIndex == #pages and "Finish" or "Next")
	for n, dot in ipairs(frame.dots) do
		local t = FX.Theme()
		if n == pageIndex then dot:SetColorTexture(t.r, t.g, t.b, 1) else dot:SetColorTexture(1, 1, 1, 0.2) end
	end
end

local function build()
	frame = CreateFrame("Frame", "MageEverythingWelcome", UIParent)
	frame:SetSize(W, H)
	frame:SetPoint("CENTER", 0, 40)
	frame:SetFrameStrata("DIALOG")
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:Hide()
	if UISpecialFrames then table.insert(UISpecialFrames, "MageEverythingWelcome") end -- Escape closes

	frame.glass = FX.Glass(frame, 0.41, 0.8, 0.94, { tint = 0 })
	frame.border = frame.glass.border
	frame:HookScript("OnShow", function(self) FX.Appear(self) end)

	-- Header band with a three-school gradient line under it.
	local band = frame:CreateTexture(nil, "BORDER")
	band:SetPoint("TOPLEFT")
	band:SetPoint("TOPRIGHT")
	band:SetHeight(112)
	band:SetColorTexture(1, 1, 1, 1)
	band:SetGradient("VERTICAL", CreateColor(0.04, 0.05, 0.1, 0), CreateColor(0.16, 0.1, 0.3, 0.9))
	local schools = { FX.themes.ARCANE, FX.themes.FIRE, FX.themes.FROST }
	for i, t in ipairs(schools) do
		local line = frame:CreateTexture(nil, "ARTWORK")
		line:SetHeight(2)
		line:SetWidth(W / 3)
		line:SetPoint("TOPLEFT", (i - 1) * W / 3, -112)
		line:SetColorTexture(t.r, t.g, t.b, 1)
	end

	-- Logo with a slow ring behind it and a pop on open.
	local logoHolder = CreateFrame("Frame", nil, frame)
	logoHolder:SetSize(92, 92)
	logoHolder:SetPoint("TOPLEFT", 22, -10)
	local ring = FX.Ring(logoHolder, 150, 24)
	ring:SetAlpha(0.35)
	ring:SetVertexColor(0.6, 0.5, 1)
	local logo = logoHolder:CreateTexture(nil, "ARTWORK")
	logo:SetAllPoints()
	logo:SetTexture(ME.LOGO)
	frame.logoPop = FX.Pop(logoHolder, 1.6, 0.35)
	local sheen = FX.Pulse(ring, 0.45, 0.15, 2.2)
	sheen:Play()

	local title = text(frame, "GameFontNormalHuge", "|cff69ccf0Mage|r Everything")
	title:SetPoint("TOPLEFT", logoHolder, "TOPRIGHT", 18, -16)
	local sub = text(frame, "GameFontHighlight", "")
	sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
	frame.subtitle = sub
	frame.pageTitle = text(frame, "GameFontNormalLarge", "")
	frame.pageTitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -30)

	local close = FX.CloseButton(frame)
	close:SetPoint("TOPRIGHT", -6, -6)
	close:SetScript("OnClick", function() Welcome:Close() end)

	frame.back = button(frame, "Back", 90, function() showPage(pageIndex - 1) end)
	frame.back:SetPoint("BOTTOMLEFT", 24, 16)
	frame.next = button(frame, "Next", 110, function()
		if pageIndex == #pages then Welcome:Close() else showPage(pageIndex + 1) end
	end)
	frame.next:SetPoint("BOTTOMRIGHT", -24, 16)

	buildPages()

	frame.dots = {}
	for i = 1, #pages do
		local dot = frame:CreateTexture(nil, "ARTWORK")
		dot:SetSize(10, 4)
		dot:SetPoint("BOTTOM", frame, "BOTTOM", (i - (#pages + 1) / 2) * 16, 26)
		frame.dots[i] = dot
	end

	-- Closing by any route (button, Escape) records that this version was seen.
	frame:SetScript("OnHide", function() ME.db.seenVersion = ME.version end)
end

function Welcome:Open(asFirstRun)
	if not frame then build() end
	if asFirstRun ~= nil then firstRun = asFirstRun end
	frame.subtitle:SetText(firstRun and "Welcome - let's get you set up" or ("Version " .. ME.version))
	showPage(1)
	frame:Show()
	frame.logoPop:Stop()
	frame.logoPop:Play()
end

function Welcome:Close()
	if frame then frame:Hide() end
end

function Welcome:Toggle()
	if frame and frame:IsShown() then self:Close() else self:Open() end
end

function Welcome:OnLogin()
	local seen = ME.db.seenVersion
	if seen == ME.version then return end
	firstRun = (seen == nil)
	-- Wait for the world (and talent / spellbook data) before opening, and
	-- never open on top of a fight.
	C_Timer.After(2, function()
		if InCombatLockdown() then
			ME:AfterCombat(function() Welcome:Open(firstRun) end)
		else
			Welcome:Open(firstRun)
		end
	end)
end
