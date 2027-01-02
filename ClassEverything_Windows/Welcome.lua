-- ClassEverything: welcome / setup guide.
-- Opens on first install (or after saved settings are wiped) and once after
-- each update. Reopen any time with /ce welcome.
local ME = ClassEverything local ADDON = ME.name
local Welcome = ME:NewModule("Welcome")
local FX = ME.FX

local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
ME.LOGO = MEDIA .. "Logo"

-- Shown on the first page after an update. Newest first.
local CHANGES = {
	["2.4.0"] = {
		"Herb and ore loops avoid long empty rides between hotspots. A hotspot a long ride away is left out and spots close to the loop take its place, unless that would cost more than 15% of the gold an hour. When the longer loop pays a little more it has its own tab (Long rides).",
		"Strips of spots are shared between the way up and the way back, so neither is ridden empty.",
		"New setting: Herb routes: avoid rides without a spot longer than (350 yards; 0 turns it off). The routes window names the longest ride on the loop.",
		"Press Rebuild in /ce routes for a new loop. Loops you saved stay as they are; Forget brings the automatic one back.",
	},
	["2.3.0"] = {
		"Every class and talent tree reviewed at every level from 1 to 60, with the spells, ranks and talents a character has by then. What to press follows your level, what you have learned and the rank you know, and changes by itself when you train or respec.",
		"Ranks: effects now last as long as the rank you know. Rend, Thunder Clap, Corruption and Moonfire were counted as their top rank, so a low-level one was put back too late.",
		"Low levels: shamans get Lightning Bolt between shocks (and when out of reach), druids change from bear to cat when they learn Cat Form and use Maul on one enemy, balance druids stay with Wrath until 24, fury warriors get Thunder Clap before Whirlwind, survival hunters a trap before Strider Kick.",
		"Also: Conflagrate waits for the last seconds of Immolate until Shadow and Flame keeps it there, affliction drains when questing alone once it has Soul Siphon, Hemorrhage is used in any build that has it, and a paladin who tanks with a holy build gets the tank's list.",
		"Healing: the heal rows also show when your group role is healer, whatever your talents are, and every level has a heal for each row. With the tank role they stay away. Options > HUD has a switch to show them always.",
		"The check for old spell ranks on your action bars, with its one-click update, now works for every class (/ce ranks).",
	},
	["2.2.1"] = {
		"Mana Shield icon: it now shows how much the shield can still take, like Ice Barrier, instead of counting hits. The game does not say what is left of Mana Shield, so the add-on adds up what each blow took of it",
		"If your client leaves those amounts out, the icon learns from the game's damage meter after a fight, and counts hits until then. /ce diag has a line on it",
	},
	["2.2.0"] = {
		"Bar swap (/ce bars) now works for every class and all three talent trees: what you press in every fight on 1 to 12, big cooldowns on Bar 2, the rest after that. Keys can be set too (/ce bars keys). Nothing changes until you press Apply, and Undo puts it back",
		"Warriors get a main bar for each stance, druids for cat and bear, rogues for stealth: the game swaps the main bar there, so all of them are laid out. Interrupt, crowd control and charge or escape sit on 7, 8 and 9 throughout",
		"The talent guide (/ce talents) now covers every class: leveling and level 60 builds from Method and MaxDPS as a tree, with the next talent, its level, and a reminder icon while a point is waiting. The build you choose is kept for each class",
		"Fixed: the spell display showed no key, or the wrong one, for warriors in a stance and druids in a form",
	},
	["2.1.0"] = {
		"Every class now gets next-spell suggestions, for all three talent trees: warrior, paladin, hunter, rogue, priest, shaman, warlock and druid, tanks and healers included. The same display as the mage has: the spell for now, the next two, a reason and your key",
		"It follows your talents and what you have learned, so it works while leveling too: a spell you do not have yet is left out",
		"Health, rage, energy and mana are hidden from add-ons in a fight. Your resource bar still shows under the icons, a badge lights up when there is rage or energy to spare, and combo points are pips",
		"Your own effects on the enemy are followed from what you cast. If one fails to land twice on the same enemy, it is taken as immune and left out",
		"The reaction icon calls your interrupt, a taunt when an enemy leaves you as a tank, and a defensive when your health is low. The reminder row checks blessings and auras, stances and aspects, poisons, weapon enchants, pets and class buffs",
		"Healers in a group get a row for each member with the heal that fits their health. It cannot sort them by need: the game shows the health but does not tell the add-on",
		"Only your own class is loaded. A mage loads nothing new. The spell orders come from MaxDPS and Method's class guides",
	},
	["2.0.0"] = {
		"Mage Everything is now Class Everything, and works on every class: gold and loot, prices, routes, mail, nameplates, XP, dungeons, quests and rare mobs. Your mage keeps everything it had",
		"It loads only what a character needs: the mage part on a mage; herbs, ore and routes with Herbalism or Mining (and at the auction house); options and other windows the first time you open one",
		"Your settings, herb spots, pick log, gold history, key bindings and Bar swap layouts carry over at the first login. After that you can delete the old MageEverything folder in AddOns",
		"/ce opens the options; every /mage command still works",
		"A new logo and icon in the colours of all nine classes",
		"Gear advice on other classes comes from Pawn. Spell suggestions for other classes come later, one class at a time",
	},
	["1.48.0"] = {
		"New: a talent guide. When a talent point is waiting, an icon in the reminder row shows which talent is next for the build you play; a click opens your talents, where that talent has a gold frame. At a level-up it is said in chat too. /mage talents shows the whole build as a tree: what is done, what comes next, and at which level. It knows eight builds from Method's mage guides (Arcane / Pyroblast among them) and picks the one your points fit; choose another in the options. It never spends a point.",
		"New: reminders for XP buffs you own but are not using. The Cozy Sleeping Bag (up to 3% more XP for two hours, and a nudge in its last five minutes, when one minute in the bag refreshes all of it), cooked food (5% more XP from kills), and a Camp Tent (rested XP up to 5% of a level, once an hour). A click uses it. They show only while you gain XP from kills or quests, on foot and outside towns, so herb runs stay quiet, and never at 60. Each has its own switch in the options, under Reminders.",
	},
	["1.47.0"] = {
		"New: the ten best herb prices, always in view below the gold bar, each with how it stands against its usual price. The small tab on the bar's lower edge opens and closes the list, as does /mage top. Right-click its heading for ore; click it for the full price table. It moves and scales with the gold bar.",
		"Only what you can gather? 'Loot: top 10 only with what I can gather' in the options.",
	},
	["1.46.0"] = {
		"Pyroblast is part of your Arcane suggestions: it opens a fight when you are on your own (in a group Arcane Wrath does), it is the spell for Presence of Mind, and once you have the Heating Up talent it comes first at three stacks. Open /mage bars and press Apply once: it gives Pyroblast a button on the main bar.",
		"The Arcane order follows the guides for Arcane with Fire: Fire Blast on cooldown (also before you have Heating Up), Missile Barrage, Arcane Blast up to its stacks, and only then Presence of Mind and Arcane Wrath, which get the most out of the stacks.",
		"Mana Shield icon: it said 0 because the game leaves Mana Shield out of its count of absorbs. It now shows the shield's own number. Whether that number counts down in a fight is found out in your first fight with the shield up; until then the icon counts the hits taken ('2 hits') and the fill drains. A broken shield takes its icon away at once.",
		"Distance on the target's nameplate: in fights it fell back to a wide band like 20-30. It is a number again, within about 3 yards: the game hides how fast you both move, but its range checks every few yards do work on enemies. Should your client block them, the add-on notices at the first try and uses your spells' ranges.",
		"/mage diag has a line on the shield, and says whether the fine range checks work.",
	},
	["1.45.1"] = {
		"Arcane: the suggestions keep Presence of Mind for elites, bosses and fights with two or more enemies, as they do with Arcane Power. Against a single normal enemy they no longer ask for it.",
	},
	["1.45.0"] = {
		"New: Bar swap sets your keys as well. Type /mage bars keys (or press 'Set my keys' in the window), look, press Apply: Shift + 1 to 12 for Bar 2, Ctrl + 1 to 12 for Bar 3, Alt + 1 to 12 for Bar 4. Click the green name in front of a bar for another order. Undo gives every old key back.",
		"'Best layout' has a new order. Main bar: what you press in fight after fight. Bar 2: your big cooldowns first (Arcane Power, then Presence of Mind), then the rest you need in a fight. Bars 3 and 4: optional spells (armor, buffs, conjures, wards), and from Bar 4 on what is not a mage spell: items, macros, mounts, professions.",
		"So your own macros and items can move now. They move as they are, are never edited or lost, and stay where they are when no other button is free. Click a button in the window to pin it to its place.",
		"Before you press Apply the window names what the keys did until now (in a new game Shift + 1 to 6 turn the page of the main bar and Ctrl + 1 to 10 are pet buttons). Alt is also the game's self-cast key: that is switched off when a bar gets Alt, or a spell there would go on you and not on your target.",
		"Is Bar 4 switched off? The window says so and opens the game's page for it. Once you close that page, the window is back with the new bar.",
		"'Keep my keys' is now called 'Keep my spots': it moves nothing you still use. Saved bars bring back your own macros and items too. The racial cooldowns of Trolls and Orcs (Berserking, Blood Fury) get a place on Bar 2.",
		"Undo in Bar swap goes back to just before your last Apply (several within ten minutes count as one), no longer to before the very first one.",
	},
	["1.44.0"] = {
		"Do this once: open /mage bars and press Apply. It puts two new keys on your bars that the suggestions use: one for all your mana gems, and a rank 1 Fireball.",
		"Arcane, checked against the 22 December balance changes (your Arcane and Fire spells do 9 to 19 percent more; the best order stays the same). Gaps in the suggestions are closed: Arcane Wrath to open and on cooldown, Pyroblast at 3 Heating Up, Arcane Blast to 2 stacks (4 on elites and under Arcane Power), then a cheaper spell while the stacks last.",
		"Mana gems, all of them: Agate, Jade and Citrine now, Ruby by itself once you learn it at 58. The one key uses the biggest gem you carry in a fight and conjures the next missing one out of it. /mage gems lists them.",
		"Herb routes, a big fix: every stop was noted as bare as you came near, before you had picked it, so routes kept away from the very spots you farm most. A stop is now judged once you ride on, and your saved route data is put right once at your next login.",
		"What the new Arcane order brings, by a damage model (not measured in game): over a 90-second fight about 5% more damage than before at level 52 and 14% at 60. In long fights the rank 1 Fireball makes the difference, because it costs 30 mana and gets the same lift from your stacks as a dear spell: over 3 minutes 17% and 23% more with it, 5% and 6% with Frostbolt, which is suggested when it is not on your bars. Blizzard has closed a trick like it before, so it may not last.",
		"When to use a gem: against elites, three or more enemies and in dungeons as soon as none of it is wasted; on ordinary enemies only when you run dry, because conjuring the next one costs more mana than it gives. The cooldown row shows how many you carry and their shared 2-minute cooldown. Fixed: out of mana, the Mana Shield prompt hid the gem and Evocation prompts.",
		"More on routes: loops of one or two spots no longer top the list, because herbs have to grow back; time away is left out; a run is kept when you log out; herbs from the mailbox no longer count as picks. The best hour to farm is measured in picks per 10 stops, and herb runs with GatherMate2 stutter less. New zones: Riverglades, Shen'dralas and Mount Hyjal, with Marefoil and Demonsage.",
		"Herb prices: one cheap listing no longer sets a herb's price. When your scan's lowest is far under TSM's market value, the market value counts, and the table says so. Your own price (/mage price) counts in routes too, and so does what comes along with a herb: finds and, since December, the odd Black Lotus.",
		"Loot and gold: no more 'Pace dropping' after a break. Picked herbs are listed as Herbs (they were under 'Chests and objects') and no longer show up among your mobs. Net worth reads all eight bank bags and keeps up while you move things at the bank. Equal auction sales each count. A best session is one of 20 minutes or longer. Cooked food and tea count as eating. At 60, 'What to farm' goes by gold.",
		"XP: rested XP covers half as many kills as was shown (a rested kill uses twice its XP), a quest's or a discovery's XP is no longer logged twice, and demo mode leaves nothing behind in your data.",
		"The trainer reminder goes away once you know all the trainer sells: Teleport: Dalaran, Arcane Brilliance and rank 7 of Conjure Water and Food are listed apart, with where they come from.",
		"Bar swap: right-click a spell in the window to leave it out, and Undo still works after a /reload. No area spells are suggested while your sheep is up.",
		"Also fixed: friendly nameplates that stayed invisible after an enemy had used the same plate; the 'Stack plates' switch; distance numbers that kept counting in fights; instances per hour after a /reload; a Pawn 'no' that hid upgrades it cannot judge (trinkets, wands, staff against one-hander); requests from players who share your first name; the loot feed hidden behind the herb tracker.",
		"Safer: runes, powder and feathers are never offered for selling or destroying. 'Forget mob data', /mage nodes clear and /mage xplog clear ask first and can be undone.",
	},
	["1.43.0"] = {
		"New: Bar swap (/mage bars, or the minimap menu). After a respec it lays your mage spells out on the action bars you can see: the spells your build presses most on 1 to 12, then Ctrl + 1 to 12, then Shift + 1 to 12. The window shows the finished bars first; Apply does it in one click, Undo puts everything back. The first nine keys do the same job in every build (main spell, second spell, instant, ... Frost Nova, Counterspell, Polymorph, Blink).",
		"Three layouts: 'Best layout', 'Keep my keys' (only replaces what the build lost or does not use) and 'My saved bars' (the bars you had the last time you played this build, remembered per character). Macros, items, professions, portals and pinned buttons are never touched, and neither are your key bindings. Click a button in the window to pin it.",
		"When your main talent tree changes the window opens by itself a few seconds later (Options can turn that off). It never changes a bar before you press Apply, and never in combat.",
	},
	["1.42.29"] = {
		"Fixed: Mail herbs errors ('Attempt to access forbidden object') while waiting for the game's question. Looking wider for the question ran into a window the game protects from add-ons, and every check stopped there. Protected windows are now skipped and counted.",
		"The game most likely asks the 'someone you don't know' question in such a protected window. Add-ons may not read or press it, so 'Accept for my own bank alt' cannot answer that question. Chat now says so, and Mail herbs waits up to a minute for you to press Accept, then carries on with the next mail.",
	},
	["1.42.28"] = {
		"Fixed: 'Accept for my own bank alt' did not press Accept. It only looked at the game's standard popups and read their text in one place, so a question drawn in another window (or restyled by a skin) was never found, and it said nothing. It now also finds the question in any dialog window by the name in its text, finds Accept by its label (also while it counts down, 'Accept (3)'), presses it once the countdown is over, and waits for you while a question is up instead of giving up after 12 seconds.",
		"When it cannot find or press Accept it now says so and lists what is on screen. /mage mailherbs popup does the same at any time: run it while the question is up and send me what it prints if Accept is still not pressed.",
	},
	["1.42.27"] = {
		"New: the pick log. Every herb, ore and extra you loot is kept with the time, the spot (to about a yard), what and how many, the layer and whether you were on a route; the newest 20,000 (about 1 MB). /mage picklog sums it up.",
		"Herb routes learn from it. Spots by time of day: each route stop you pass is noted with whether it had a herb, per three-hour band of your clock, and a spot that is usually bare at this time of day (or full) counts for less (or more) in routes built now, once it has been passed 3 times in that band. Real leg times: the seconds from one stop to the next (picking and fights left out, long stops thrown away); once a leg has been walked twice, routes cost it by its real time instead of the distance alone. Route stats (More) shows what it has learned. Each can be turned off in Options.",
		"Export: /mage export picks (the last 7 days; picks 30 or picks all for more), /mage export spots (every route stop per time of day: passes, herbs, share) and /mage export legs (real walking times between stops) open the copy box as CSV for a spreadsheet. Plain /mage export is still the loot export.",
	},
	["1.42.26"] = {
		"New: a reminder when newer TSM prices are probably waiting. TSM's prices come from the TSM desktop app and only load at login or /reload, and nothing in the game can see the app's newer file. So at each login or reload the add-on notes whether TSM's herb and ore prices changed, learns how often new data shows up for you (a guess of every 6 hours until it has seen a few), and once the loaded data is older than that it says once in chat and mid-screen that a /reload would probably bring newer prices. The price tables' top line shows how old the TSM data is. /mage tsm for the details; Options to turn the reminder off. It never reloads by itself.",
		"New: 'Accept for my own bank alt' in the Mail herbs panel (off by default). The game's 'This character might be someone you don't know' question is then pressed for you, but only when it names the character you saved exactly, only once the game lets Accept be pressed, and only if you have logged in on that character with this add-on (log in on your bank alt once after updating). For anyone else it waits for you. If the game does not let an add-on press it, chat says so and the mail waits for you.",
	},
	["1.42.25"] = {
		"New: Mail herbs can send your cloth too. Turn on 'Cloth' in the Mail herbs panel (right-click the button) or in Options: every cloth and bolt in your bags goes with the herbs, bound cloth stays.",
		"Mail herbs and the game's 'This character might be someone you don't know' question: that question is the game's own (not TSM, not Postal), asked before mail with items goes to a character that is not on your friends list or in your guild. Mail herbs now waits as long as it is up, sends when you Accept, and stops cleanly (herbs back in your bags) when you Cancel. It never answers the question for you. Add your alt to your friends list and the game stops asking.",
	},
	["1.42.24"] = {
		"Fixed: Mail herbs still said your alt was you when both characters share a first name (El Incendio and El Montero: the game gives add-ons just 'El' for each). It now compares the whole name, so El-Montero is your alt and only El-Incendio (or plain El) is you. Your characters are offered by their full name in the panel. Set who gets them once more: 1.42.23 dropped the name it wrongly took for you.",
		"/mage mailherbs bags now also prints the name parts and realm the game gives, to sort out anything left.",
	},
	["1.42.23"] = {
		"Fixed: Mail herbs could say your alt was the character you are logged in as. Who gets the herbs was kept in the settings profile, which characters can share, so one character's choice showed up on the other. It is now kept for each character on its own (a main can mail to the alt and the alt to the main), and the message names both characters if it ever happens again.",
		"Fixed: Mail herbs only read the backpack and the four bag slots. It now reads the reagent bag too, wherever the game puts a herb bag. /mage mailherbs bags lists each bag it reads and how many stacks would go from it. The bag value and junk checks read the reagent bag too.",
	},
	["1.42.22"] = {
		"New: Mail herbs. A 'Mail herbs' button below the mailbox sends every herb in your bags to the character you name, twelve stacks a mail, one mail after the other, and says in chat what went and the postage. Right-click the button (or /mage mailherbs) for the panel: who gets them (your own characters are listed, or type a name), whether ore, bars, stones and gems go too, and 'By itself when I open a mailbox'.",
		"Sending by itself is off until you turn it on. Then it sends a moment after the mailbox opens and says so first; hold Shift while opening the mailbox to skip it once. Nothing is ever sent without a name you set, or to the character you are on. Herb seeds and bound items stay with you, and a mail the game refuses (a wrong name) stops the run and puts the items back. A name this add-on has not seen among your characters gets a 'check the spelling' note, because mail to a wrong name cannot be taken back.",
	},
	["1.42.21"] = {
		"New: Herb prices and Ore prices, two price tables. /mage prices opens both (or /mage prices herbs, /mage prices ore; also in the minimap menu, and 'Price tables' on the scan panel at the auction house). Herbs lists every herb and the scarce finds; Ore lists ore, bars, stones and gems. Columns: price each, against its usual price (green: dearer than usual, a good day to sell; red: cheaper), sold a day, how many were on the auction house, a full stack, how many you carry, and what the price is as of.",
		"Where the prices come from: your own auction scan while it is fresh (live: open the auction house and press Scan now), else TSM (as of your last login or reload), else Auctionator, else the vendor's. The window's top line says which, and how old. Click a column to sort, mouse wheel to scroll, 'Showing' switches to only what you can gather, and a row's tooltip lists every source, what you get after the auction cut and what a pick brings. Three tiles sum up: top price, biggest riser, and what your bags would sell for.",
		"Once you have opened Ore prices, auction scans cover ore, bars, stones and gems even on a character without Mining.",
		"Fixed: 'Errors.lua: script ran too long' in the error log (seen near Gadgetzan). Another add-on had used up the game's script time and the error landed on this add-on's error catcher, so it was logged as ours. It no longer is, the catcher no longer adds an error of its own on top, and ones already logged are dropped at login. Herb routes also never start their next walking-path search from inside Polestar's own reply any more, and /mage perf shows how long asking Polestar takes ('Polestar path request').",
	},
	["1.42.20"] = {
		"Herb routes: when your picks drop, chat and the middle of the screen tell you to layer swap. It checks the last 12 stops against your usual here (under half sets it off) and each finished loop against your loops before it this run (30% under sets it off). It no longer waits for the add-on to have seen two layers or found LayerSwap. At most every 10 minutes, and not in the first 2 minutes after a layer change (Options, Gathering: 'Herb routes: tell me to layer swap when picks drop').",
		"/mage layer now also lists what it reads from nearby creatures (how many, how many the game hides, and the parts of their IDs seen in the last 30 minutes). If the layer is not picked up after a hop, run it before and after hopping and send me both lines.",
		"Herb routes and Where to farm: Black Lotus is counted at the rate its spots really have one up (about 1 pass in 36, not about 1 in 3 like common herbs: few spawns, long regrowth, camped), so a zone with a few lotus spots no longer shows 500g an hour and hides zones with Dreamfoil and the like. Your own runs past lotus spots refine that rate (after 40 passes). Lotus shows as 'rare' in the herb list.",
		"Mini herb tracker: goes away once Herbalism is maxed (300, every herb unlocked). Options, Gathering: 'Mini herb tracker: keep it once Herbalism is maxed' brings it back.",
	},
	["1.42.19"] = {
		"Route stats: Escape no longer closes it. It is a live panel you keep up while farming; close it with its X (it opens again when a route starts, if set to).",
	},
	["1.42.18"] = {
		"New: the best time of day to farm, from your own runs. Every few seconds you follow a herb or ore route are filed under the hour of the day (your computer's clock) and the day of the week, per zone: minutes, picks, loops gone round and gold. Picks a loop is the measure, so part loops and bigger or smaller loops compare fairly. An hour counts once you have farmed it 15 minutes; time AFK or out of the route's zone is left out, and old numbers fade so the realm as it is now counts most.",
		"Where it shows: Stats, Gathering (a bar per hour, your best two hours in green, your usual as a line); Route stats, More (best hours, this hour against your usual, and a small chart); /mage hours (the hours best first, and by day of the week); and in chat when a route starts in your best hours or an hour that has been slow here (Options, Gathering: 'Herb routes: say when it is a good or slow hour to farm').",
	},
	["1.42.17"] = {
		"New: herb and ore spots kept per layer. Each layer of a continent has its own herbs and veins, so after a hop (LayerSwap or a group invite) the spots you picked or found empty on the old layer are put away and the route goes straight back to them. Hopping back brings them back. The layer is read from nearby creatures (target, mouseover, nameplates) out of combat; see it with /mage layer. A herb seen mid-hop teaches no regrowth time. Options, Gathering: 'Herb routes: keep picked spots per layer' and 'say when the layer changes'.",
		"Herb routes: when the last 8 stops had far fewer herbs or veins than usual on that loop, chat suggests trying another layer (only once you have seen two layers, or have LayerSwap; at most once every 10 minutes). Route details show your layer and how many hops this run. Options, Gathering: 'Herb routes: say when a layer looks picked over'.",
		"New: Smelt or sell. Ore tooltips say whether smelting pays (bars sold against the ore sold, after the auction cut, with coal at the vendor price) and the smelt's skill-up colour. A Smelt or sell panel opens beside the Mining window: what your bags hold (total gain and likely skill points) and every smelt within your skill, colours read from the window itself. Also /mage smelt. The Herb prices scan at the auction house now prices bars too. Options, Gathering.",
	},
	["1.42.16"] = {
		"Loot window, Mobs tab: clicking a mob opens its drop table again (since 1.42.11 it failed for any mob with drops).",
		"Windows: the one you open or click last is fully in front. The Graphs window opened from the loot window had the loot window's text and tabs showing through it, and clicks on it went to the window behind.",
		"Every window now drags by its body, including Graphs, Auction pile, Herb routes, Route details, Where to farm, Gathering trainers and Performance (before, some moved only with /mage unlock). Each keeps its spot.",
	},
	["1.42.15"] = {
		"Error log: other add-ons' errors are no longer logged as Class Everything's. The log's own catching code is part of every error the game reports, and that made any add-on's error look like ours (for example hundreds of OpenMap aura errors in a fight). Those already in your log are cleared out on login. The log's first line also shows your client version again instead of 'nil'.",
	},
	["1.42.14"] = {
		"Ice Barrier left: the icon moved to the right side of the HUD, level with the Polymorph button on the left, so it no longer covers Polymorph. If you had already dragged it somewhere yourself, it stays where you put it.",
	},
	["1.42.13"] = {
		"Ice Barrier left: the icon now shows for every new shield. The game sometimes announces the cast a moment before the buff is on you; the icon checked for the buff at that moment, found none, and dropped the new shield (so it showed only some of the time). A shield found on you is now picked up even if its cast was missed.",
	},
	["1.42.12"] = {
		"Polymorph: no more 'sheep broke' after you sheep one mob and tab to another. In combat the game hides which mob is which, and when the sheep's nameplate was re-created the add-on took the next plate that appeared (often another mob joining the fight) for the sheep. The sheep is now followed through your focus or target (exact, never hidden); without either, only a plate that looks sheeped is taken, and if two could be it, neither is called a break. A Polymorph made instant by Presence of Mind goes to the target of that moment, and tabbing during the cast no longer moves the sheep to your new target.",
		"New: Ice Barrier left. While Ice Barrier or Mana Shield is up, an icon beside the HUD shows how much damage it can still take, as a number and a percent of the full shield, drains as it is hit, counts down its minute and fades out when it breaks (Options: HUD, 'Ice Barrier left').",
	},
	["1.42.11"] = {
		"Loot and gold window: every tab is now a real table. Values sit in their own columns, right-aligned under their headings (post at, sold/day, sells, deposit, expected net on the Auction tab; in and out, gold, bags, bank and total on Gold; value, per hour and kills on History; per kill, time and gold or XP an hour on Mobs; and so on), whatever the width of the coin amounts.",
		"Stats window: the XP an hour line's shading now follows the line (it was drawn as blocks that ran past the chart), the level line labels every level when there are only a few, stat tiles keep their note clear of the heading, the session average label no longer sits on the bars, and charts use the window's full height.",
	},
	["1.42.10"] = {
		"Performance report: each freeze now lists the add-ons the game's profiler timed in that frame, so a freeze can be put on the add-on that caused it. Buff answers are kept a little longer (until your auras change), which removes most of the garbage left from the buff sync every 2 seconds.",
	},
	["1.42.9"] = {
		"Less garbage, from your performance report. To tell which rank of a spell sits on an action button, the add-on asked the game for that button's whole tooltip, for every button, each time any button changed (even a water count): four scans (keybinds on the HUD, the Polymorph focus keys, the low-rank check) made about 450 KB of garbage each. Each button's answer is now kept until that button changes or you learn a spell.",
		"Asking whether you have a buff you do not have walked all your buffs, and the game makes a new table for each; the HUD asks ten times a second. Answers are now kept until your auras change. The reminder row no longer refreshes on every cooldown event, only when Evocation becomes ready or used, or your mana crosses the drink line. Quest XP for the XP bar is worked out once per quest log change.",
		"Performance report: the game's profiler keeps counting through reloads (its peak and counts are since the game was started), so the counts are now shown since this login. New: whether each freeze came with a garbage clean-up (Lua memory dropping in that frame), how many clean-ups there were, and any add-on that forces a full garbage collection, by name.",
	},
	["1.42.8"] = {
		"Performance report to share: Copy report on the performance panel (or /mage perf copy) opens everything in a copy window. It starts with the most likely causes in this add-on: each part ranked by how often it took over 50 ms and over 16 ms (a whole frame), with its worst and average time, how much garbage it makes and how many freezes it was part of. Then every add-on's times from the game's profiler, memory per add-on, the last 30 freezes (time, length, this add-on's share, in combat or not, zone), this add-on's slowest and busiest parts, and how big each part of its saved data is. The same report is saved at every logout, in WTF\\Account\\<account>\\SavedVariables\\ClassEverything.lua (look for perfReport).",
		"Tooltip additions, world map pins and the route on the world map are now timed too, so nothing of this add-on's is left out of the report.",
		"The reminder row no longer checks itself every second: it already refreshes when your buffs, bags, cooldowns, target or mana change, so the once-a-second check is now only made while you target a corpse you could Cannibalize. The healing buttons after a fight are removed by one timed refresh instead.",
	},
	["1.42.7"] = {
		"Lag spikes found with the new panel: the reminder row refreshes every time your buffs, bags or cooldowns change, and with spells waiting at the trainer it rebuilt the Trainer button's tooltip each time, including the cost line, for which What's Training? works out its whole spell list. That could take 50 to 100 ms, hundreds of times a session. The tooltip is now built only when you point at the button, and the costs are kept for a minute or until you level or learn a spell. Each part of the reminder check is now timed separately, so /mage perf names the slow part if one remains.",
		"Performance panel: the freeze and memory lines no longer run into each other, and the slowest-part rows are no longer cut off.",
	},
	["1.42.6"] = {
		"New performance panel (/mage perf): frame rate and how much of each frame is add-on code, a 30 second graph of the slowest frame in each half second (freezes show red), add-on memory, the five busiest add-ons from the game's own profiler with how often each one took over 50 and 100 ms in a frame, this add-on's slowest parts, and the last freeze with how much of it was this add-on. It does nothing while closed and updates twice a second while open. Memory per add-on is only measured when you press Measure memory, since the game pauses briefly to count it. At logout the add-ons with the worst peaks go in the session log. /mage perf report prints the old text version.",
	},
	["1.42.5"] = {
		"Lag spikes: the net worth snapshot after looting priced every item in your bags through TSM and asked Pawn about every piece of gear, each time your bags changed (at most every 10 seconds), which could freeze the game for a moment. It now only adds up prices, auction addon prices are kept per item for five minutes, and Pawn's upgrade answers are kept until your gear, level or spec changes, so the loot window and auction tab are quicker too.",
		"New lag tracker: every part of the add-on is timed. A game freeze over 150 ms goes in the session log with how much of it was this add-on's code (so a hitch from another add-on is not blamed on it), and so does any single call of ours over 30 ms, by name. /mage perf lists the freezes and the slowest parts; /mage diag and the session log include it.",
	},
	["1.42.4"] = {
		"Less memory churn and CPU in fights: the HUD, the cooldown bar and the reminders asked the game for the same spell cooldowns and mana costs many times a second, and every answer is a new table. The answers are now shared and kept for a moment (a cooldown still shows the moment it starts and ends), the suggestion queue reuses its tables, and text is only redrawn when it changes. Nameplates no longer build new tables, colours or functions for every plate several times a second, and the Focus fader reuses its frame list.",
	},
	["1.42.3"] = {
		"Less memory churn and CPU: the smooth minimap pins from 1.42.1 read your map position every frame, and the game makes a new table for each read, so memory climbed fast and dropped in spikes. Now nothing runs while no pin of ours is on the minimap, moving pins update about 30 times a second, and your map position is read again only once you have moved (every part of the add-on that asks shares the answer). The trainer check behind the reminder row is kept until you learn a spell or level up instead of being worked out every second.",
		"Fixed: the all-around interact range could stay on after a route (or from an older version), so NPCs behind you were still picked as soft targets. It is put back to your own setting, or the game's default when an older version did not save yours.",
	},
	["1.42.2"] = {
		"Fixed: NPCs near you were picked as a hidden \"soft\" target (not on the target frame, not cleared by Escape, dropped once you walk away), so a friendly spell like Arcane Intellect could go to them. The herb and ore icons option turns on the game's Interact Key system, which marks the nearest NPC as well as herbs and ore, and its all-around range made it pick NPCs behind you too. Now it is only on while you are out gathering: in rest areas (towns, inns, flight masters), instances, on flights and without Herbalism or Mining your own game settings are back, and the all-around range is used only while you follow a route. An option keeps it on everywhere if you prefer; /mage diag says when it is paused and why.",
	},
	["1.42.1"] = {
		"Raids: in a raid group the Arcane Intellect and Remove Curse buttons now check all 40 raid members instead of only your own subgroup (curses first, at most six buttons at a time), as do the low-mana water check and the list of mana users with no water from you yet (shortened to eight names in the loot window). Raid runs are tracked like dungeon runs.",
		"Minimap pins no longer stutter while you move: trainer, herb and vein pins now follow you every frame (they used to jump along twice or four times a second), turning with a rotating minimap too.",
		"Checked against the 9 December client (build 1.60.1.71346): the spells, talents, conjured items, herbs, ore and nodes the add-on uses are unchanged, and the interface number is still 16001.",
	},
	["1.42.0"] = {
		"Auction tab in the loot window (/mage auction): everything the Bags tab marks Auction, merged per item, with the price to post at (your own price, a fresh scan, else 1c under the cheapest listing unless that is far under market), TSM's sale rate and sales a day, the deposit (exact at the auction house), the 5% cut and the expected net and profit over a vendor. Items that sell too rarely to be worth the deposits are listed apart. Listing length (2, 8 or 24 h) and how many times you relist (3, 5, 10 or until sold, then the rest goes to a vendor) are buttons.",
		"Auction charts (Charts on the Auction tab, click any row, or /mage auction charts): where the money goes, demand against profit, and sell-through for the whole pile; per item a price ladder of every source, expected net if it sells less often with the break-even rate, a price history (a point a day from now on) and full stats for nerds.",
		"Stats and graphs window (/mage stats, the menu, a key binding, or Graphs on the loot window's tabs): gold in and out per day, net worth over time and spending by category; time per level, XP an hour by level and XP sources; loot value per minute and per day; mobs by gold and XP an hour; dungeon times and gold an hour per run; gathering runs and what you have gathered. Hover any bar or point for the numbers.",
		"/mage stats now opens the Stats window; the herb route stats are /mage routes stats.",
	},
	["1.41.0"] = {
		"Mining, once you have learned it (nothing about ore shows before): every vein you mine is saved and shown with its ore's icon on the world map and the minimap, edged in its skill-up colour for you (GatherMate2's mining data too). The stones and gems that come with ore are learned per kind of vein and add to what a vein is worth. Each part has its own option under Gathering.",
		"Mining routes: with Mining learned the routes window rates the ores in the zone and builds loops of veins, with Find Minerals for tracking, its own saved loop, run history and route stats (ore per vein, veins up). With Herbalism and Mining both learned, a button switches between Herbs, Ore and Herbs + ore (also /mage routes ore | herbs | both).",
		"Gathering trainers (/mage trainers, the menu or a key binding): every Herbalism and Mining trainer of your side on both continents, for the professions you have learned, nearest first, with what each teaches and what you can train next; click one for a waypoint. Pins on the world map and on the minimap near you (options). Opening a trainer's window remembers what it really teaches, the Herbalism tracker names the nearest trainer for your next rank, and a capped skill tells you where to train.",
		"Fixed: a herb picked at the stop that ends a loop now counts for that loop instead of the next one.",
	},
	["1.40.1"] = {
		"Herb icons fixed: a saved or edited loop lost track of a stop's herb once the spot it was made from was replaced by your own pick a few yards away (common with GatherMate2 spots), and showed Peacebloom's flower and no value for it. Stops now take the herbs of the nearest spot within 25 yd. Every herb also carries its own icon from this client's data for when the game has not loaded it, an unknown herb shows the Herbalism icon instead of Peacebloom's, and GatherMate2's herb numbers map to the right herb even with only its data add-on loaded.",
	},
	["1.40.0"] = {
		"Route stats (/mage routes stats, the overlay's Stats button, Stats in the routes window): a live panel for herb runs with the loop you are on and its time, last and best loop, herbs, gold and gold per hour, and a live pick list (each herb this loop and this run, and what it is worth). More shows stats for nerds: herbs and picks an hour, how often a stop had a herb up, regrowing stops skipped, stops counted from above, yards walked and speed, estimate against actual, a table of your loops, and all runs in the zone.",
		"Loops are now counted properly: one is done once you have gone on from every stop, wherever you started. Each keeps its time, picks, herbs and gold, a chat line says when one is done (an option), and the run history keeps them.",
		"Save on the gathering overlay keeps the loop you follow for the zone in one click; it reads Saved once it is.",
	},
	["1.39.0"] = {
		"Gathering overlay: - and + in its top corners while you follow a herb route make the loop smaller or bigger, as in the routes window; you keep following (an option hides them). Only those two small buttons take clicks.",
		"A loop can now keep up to 300 stops (was 80), and you are told if a loop ever has more than that.",
	},
	["1.38.0"] = {
		"Herb routes: Bigger and Smaller buttons in the routes window (also /mage routes bigger | smaller, or a key binding) make any loop about a third longer or a quarter shorter. Bigger adds the spots worth the most for the walking they add and keeps every stop you had; it never adds spots in danger or stops you left out. Works while you follow the loop; the new loop is saved, and Forget brings the automatic one back.",
	},
	["1.37.0"] = {
		"New Add-ons tab in Options (/mage addons): the add-ons that power parts of Class Everything, grouped by what they help with, with a green tick for each one you have, yellow when it is installed but turned off, and grey when it is missing. Copy missing list gives you their names to look up.",
	},
	["1.36.0"] = {
		"A big review release: about 50 fixes and new features across the whole add-on. Class Everything now goes first wherever another add-on does the same job; pick the other add-on per job in Options > Chores > When another add-on does the same thing.",
		"Fights: no more false 'sheep broke' alerts, Counterspell works on channelled spells (and skips ones it can't stop or can't reach; heals and fears first), Evocation and the mana gem only when your main spell is out of reach, and no Cone of Cold suggestions from range. New: a Counterspell button for your focus, mana gem as soon as its mana is missing, Fire / Frost Ward against incoming spells, a cue when a humanoid flees, Polymorph only on what it can hit, and Clearcasting spent in Fire and Frost builds.",
		"Reminders: one for each mana gem you know, low water and food (not only when you run out; more in dungeons), conjure the new rank after training, an Evocate button instead of drinking, and rune counts in the portal menu.",
		"Herb routes: a skill-up mode (skill points an hour), saved loops you can edit, each zone's own regrowth time, run history with estimate vs actual, and a Find Herbs check. Fixes for loops stuck on 'working out the walks', the overlay drawing another zone's loop, and one herb pinging over and over.",
		"Vendors and mail: junk is no longer sold by itself; a Sell junk button below the vendor window does it in one click (selling by itself is an option). Open all at the mailbox, with an auction sales summary.",
		"Gold and XP: losses show their minus sign, bank value counts the right bags, kills to level ignore quest XP, loot in combat or dungeons counts. New: level history (/mage levels), gold and XP per hour by zone at your level, rested XP planning, quest log XP, supplies and hearthstone notes, repair cost in the durability warning.",
		"Settings: hide everything with one key (/mage hide), resets ask first and can be undone (/mage undo), a Profiles page with export and import, more key bindings, arrow-key nudging and grid snap while unlocked, one scale for every part, and the mouse wheel no longer changes sliders by accident.",
		"This window now fits its text, lists every version since you last looked, and the full changelog is one click away (/mage changes).",
	},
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
		"Herb run focus mode: while you follow a herb route out of combat, the other Class Everything panels (XP log, gold tracker, herbalism bar, reminders, procs, HUD, portals, cooldowns) fade to 25%, so the overlay and the world stand out. A panel comes back while the mouse is over it, and all of them come back the moment a fight starts or the route ends. Opacity and hover are options; /mage focus toggles it.",
		"Gathering overlay: move it any time by holding Alt over it and dragging (the wheel zooms, right-click puts it back in the middle); without Alt your clicks still go through it to the world. /mage overlay reset and /mage overlay auto (auto zoom back on).",
		"Gathering overlay: the red areas round elites are much lighter, a thin ring with a faint hatch instead of a solid disc, and no longer spill past the overlay's edge. How strongly they are filled is an option (0: ring only).",
		"Herb runs: a soft ping when a herb is found up (an option); a warning once per run when your bags are down to 3 free slots; when you stop, gold per hour, loops and what you gathered by herb. New key bindings: start / stop the herb route (it works out the loop first if there is none) and skip a stop; also /mage run and /mage skip.",
	},
	["1.32.2"] = {
		"Fixed: errors over and over in combat while following a herb route. The check for being stuck read your speed in a way that, once the game hides it in combat, compared a hidden value (about four errors a second). The same kind of read of names (and anything else returning several values) is made safe everywhere.",
		"Error log: /mage errors opens every Lua error from Class Everything, and any action the game blocked for it, ready to copy: each error once with how often, when, in or out of combat, the zone, the call stack and the locals, plus the add-ons you have loaded. Kept across /reload; /mage errors clear empties it (also buttons under Chores, Troubleshooting). Chat says once when an error is caught. Errors still reach BugSack and the game's own error window as before.",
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
		"Polestar no longer auto-accepts grey quests: its guide takes every quest it lists at an NPC, low ones too, so Class Everything now has it leave grey quests (and ones under your levels-below setting) for you to accept by hand, with a note in chat. The rest of Polestar's guide works as before. Option: Polestar: do not let its guide auto-accept grey quests.",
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
		"Key bindings for the quick menu, options, loot window, nameplate editor, portals, herb tracker and unlocking frames (Key Bindings > AddOns > Class Everything).",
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
		"Sheep button: click (or bind a key) to re-sheep in combat. Key Bindings > AddOns > Class Everything.",
	},
	["1.6.1"] = {
		"Optional: an icon over the herb or ore node in front of you (off by default, see /mage).",
		"Sheep button: click (or bind a key) to re-sheep in combat. Key Bindings > AddOns > Class Everything.",
		"Fewer false procs and freezes; Cannibalize only with a usable corpse; Dampen / Amplify by target.",
	},
	["1.6.0"] = {
		"Sheep button: click (or bind a key) to re-sheep in combat. Key Bindings > AddOns > Class Everything.",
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

-- The notes, for the changelog window and tests.
Welcome.CHANGES = CHANGES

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
	b.label = fs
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

---------------------------------------------------------------------------
-- Fitting each page: every page measures its content and shrinks the text
-- (down to 10 px) until it fits; only then does it shorten what it shows.
---------------------------------------------------------------------------
local FLOOR = 10
local BOTTOM_ROW = 34 -- room kept at the foot of a page for its buttons

local function pageHeight(p)
	local h = p:GetHeight()
	if not h or h < 50 then h = H - 184 end
	return h
end

local normal = setmetatable({}, { __mode = "k" }) -- font string -> its size before any fitting
local function normalSize(fs)
	if not normal[fs] then normal[fs] = select(2, fs:GetFont()) or 12 end
	return normal[fs]
end

local function fit(fs, maxH)
	return FX.FitText(fs, maxH, normalSize(fs), FLOOR)
end

-- Version numbers compared as numbers: is a newer than b?
local function parts(v)
	local t = {}
	for n in tostring(v or ""):gmatch("%d+") do t[#t + 1] = tonumber(n) end
	return t
end
function Welcome.Newer(a, b)
	local x, y = parts(a), parts(b)
	for i = 1, math.max(#x, #y) do
		local p, q = x[i] or 0, y[i] or 0
		if p ~= q then return p > q end
	end
	return false
end

-- Every version with notes, newest first.
function Welcome.Versions()
	local list = {}
	for v in pairs(CHANGES) do list[#list + 1] = v end
	table.sort(list, function(a, b) return Welcome.Newer(a, b) end)
	return list
end

-- Versions newer than the one last seen, up to this one, newest first.
function Welcome.Since(seen)
	local list = {}
	for _, v in ipairs(Welcome.Versions()) do
		if (not seen or Welcome.Newer(v, seen)) and not Welcome.Newer(v, ME.version) then list[#list + 1] = v end
	end
	if #list == 0 and CHANGES[ME.version] then list[1] = ME.version end
	return list
end

-- The "what's new" text at a given level of detail:
--   1: every version since you last looked, in full
--   2: the newest in full, older ones one line each
--   3: the newest's first `keep` changes, the rest counted
local function whatsNew(versions, level, keep)
	local lines = {}
	local from = Welcome.lastSeen
	lines[1] = ("Updated to version |cff69ccf0%s|r%s."):format(ME.version,
		(from and from ~= ME.version and #versions > 1) and (" (from " .. from .. ")") or "")
	lines[#lines + 1] = ""
	lines[#lines + 1] = "|cff69ccf0What's new|r"
	local function bullets(v, n)
		local list = CHANGES[v] or { "Maintenance update." }
		for i = 1, math.min(n or #list, #list) do lines[#lines + 1] = "  - " .. list[i] end
		return #list
	end
	local function count(v) local n = #(CHANGES[v] or {}) return ("%d change%s"):format(n, n == 1 and "" or "s") end
	local newest = versions[1] or ME.version
	if level == 1 then
		for _, v in ipairs(versions) do
			if #versions > 1 then lines[#lines + 1] = "|cffffd100" .. v .. "|r" end
			bullets(v)
		end
	elseif level == 2 then
		if #versions > 1 then lines[#lines + 1] = "|cffffd100" .. newest .. "|r" end
		bullets(newest)
		for i = 2, #versions do lines[#lines + 1] = ("|cffffd100%s|r: %s (Full changelog)"):format(versions[i], count(versions[i])) end
	else
		if #versions > 1 then lines[#lines + 1] = "|cffffd100" .. newest .. "|r" end
		local total = bullets(newest, keep)
		if total > keep then lines[#lines + 1] = ("  ...and %d more (Full changelog)"):format(total - keep) end
		if #versions > 1 then
			local older = {}
			local shown = math.min(#versions, 9)
			for i = 2, shown do older[#older + 1] = ("%s (%d)"):format(versions[i], #(CHANGES[versions[i]] or {})) end
			if #versions > shown then older[#older + 1] = ("and %d earlier versions"):format(#versions - shown) end
			lines[#lines + 1] = "|cffffd100Also new since you last looked:|r " .. table.concat(older, ", ")
		end
	end
	lines[#lines + 1] = ""
	lines[#lines + 1] = "Your settings and frame positions were kept. Page through for a refresher, or close this window."
	return table.concat(lines, "\n")
end

-- A body that will not fit even when shortened: shown in a scroll box.
local scrollOf = setmetatable({}, { __mode = "k" }) -- page -> { scroll, child }
local function scrolled(p, on)
	local body = p.body
	local sc = scrollOf[p]
	if on and not sc then
		local s = CreateFrame("ScrollFrame", nil, p, "UIPanelScrollFrameTemplate")
		s:SetPoint("TOPLEFT", 0, 0)
		s:SetPoint("BOTTOMRIGHT", -24, BOTTOM_ROW)
		local child = CreateFrame("Frame", nil, s)
		child:SetSize(W - 56 - 26, 10)
		s:SetScrollChild(child)
		sc = { scroll = s, child = child }
		scrollOf[p] = sc
	end
	if on then
		body:SetParent(sc.child)
		body:ClearAllPoints()
		body:SetPoint("TOPLEFT", sc.child, "TOPLEFT", 0, 0)
		body:SetWidth(W - 56 - 26)
		sc.child:SetHeight(math.max(10, FX.TextHeight(body) + 6))
		sc.scroll:SetVerticalScroll(0)
		sc.scroll:Show()
	else
		if sc then sc.scroll:Hide() end
		body:SetParent(p)
		body:ClearAllPoints()
		body:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
		body:SetWidth(W - 56)
	end
end

local function buildPages()
	-- 1. Welcome / what's new -----------------------------------------------
	local p = newPage("Welcome")
	p.body = paragraph(p, "")
	p.full = button(p, "Full changelog", 140, function() Welcome:ShowChanges() end)
	p.full:SetPoint("BOTTOMLEFT", 0, 4)
	p.OnShow = function(self)
		scrolled(self, false)
		self.full:SetShown(not firstRun)
		if firstRun then
			local lines = {
				ME.isMage and "Your mage companion for WoW Forever is installed." or "Your companion for WoW Forever is installed.",
				"",
				"|cff69ccf0What it does|r",
				"  - Shows the best spell to press next, with its keybind and the reason",
				"  - Warns you to interrupt, root, shield or recover mana",
				"  - Pops a banner when a proc is ready",
				"  - Tracks your cooldowns and flashes them when they return",
				"  - Replaces the XP bar with one themed to your talent tree",
				"  - Reminds you about buffs, water and mana gems out of combat",
				"",
				"The next few pages take about a minute.",
			}
			if not ME.isMage then
				lines = {
					lines[1],
					"",
					"|cff69ccf0What it does|r",
					"  - Suggests your next spell, calls your interrupt and defensives, and reminds you of buffs",
					"  - Values everything you loot and tracks your gold, mobs and dungeon runs",
					"  - Shows enemy nameplates with casts, your debuffs, threat and distance",
					"  - Replaces the XP bar and keeps a log of your XP",
					"  - Points out rare mobs, quest mobs, gear upgrades (with Pawn) and what to do with your loot",
					"  - Mails herbs, ore and cloth to an alt, sells junk, repairs",
					"  - With Herbalism or Mining: routes, a map of the herbs round you, and prices",
					"",
					("This is %s: only that class's part is loaded."):format(ME.AClass()),
				}
			end
			self.body:SetText(table.concat(lines, "\n"))
			fit(self.body, pageHeight(self))
			return
		end
		-- The most that fits: everything since you last looked, then shorter.
		local versions = Welcome.Since(Welcome.lastSeen)
		local maxH = pageHeight(self) - BOTTOM_ROW
		local tries = { { 1 }, { 2 } }
		local n = #(CHANGES[versions[1] or ME.version] or {})
		for k = n - 1, 1, -1 do tries[#tries + 1] = { 3, k } end
		local level
		for _, t in ipairs(tries) do
			if not (t[1] == 2 and #versions < 2) then
				self.body:SetText(whatsNew(versions, t[1], t[2]))
				local _, fits = fit(self.body, maxH)
				if fits then level = t[1] break end
			end
		end
		if not level then
			-- Last resort: the full text in a scroll box.
			level = 4
			self.body:SetText(whatsNew(versions, 1))
			local face, _, fl = self.body:GetFont()
			if face then self.body:SetFont(face, normalSize(self.body), fl or "") end
			scrolled(self, true)
		end
		-- How much was shown (1 all, 2 newest + one line each, 3 shortened, 4 scroll box).
		Welcome.whatsNewLevel = level
	end

	-- 2. Your mage ------------------------------------------------------------
	if not ME.isMage then
		p = newPage("Your character")
		p.body = paragraph(p, "")
		p.OnShow = function(self)
			local t, lines = FX.Theme(), {}
			lines[1] = ("Level |cffffffff%d|r |cff%02x%02x%02x%s|r."):format(UnitLevel("player") or 1, t.r * 255, t.g * 255, t.b * 255, ME.SpecLabel())
			for _, tree in ipairs(ME.trees) do lines[#lines + 1] = ("  %s: |cffffffff%d|r"):format(tree.name, tree.points) end
			lines[#lines + 1] = ""
			lines[#lines + 1] = "Parts in use: the core" .. (ME:HasPart("Fights") and ", your class" or "") .. (ME:HasPart("Gathering") and ", herbs and ore" or "") .. ", and these windows while you use them."
			if not ME.Upgrades:CanJudge() then
				lines[#lines + 1] = ""
				lines[#lines + 1] = "|cffffaa33Install Pawn for gear advice on this class: the add-on uses its answer.|r"
			end
			self.body:SetText(table.concat(lines, "\n"))
			fit(self.body, pageHeight(self))
		end
	else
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
		local known = ME.Spells.CountKnown()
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
		-- Room for the "Rotation used" line and the buttons under the text.
		fit(self.body, pageHeight(self) - (16 + (label:GetStringHeight() or 14) + 8 + 26 + 4))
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
	p.body = paragraph(p, table.concat({
		"|cff73d9ffCast now|r - the big icon. The corner shows your keybind; the line under it says why. "
			.. "It glows for a proc and turns red when the target is out of range.",
		"|cffffffffNext / Then|r - what is likely to follow, so you can plan a step ahead.",
		"|cffffd133Reaction|r - appears only when needed: Counterspell, Frost Nova, Ice Barrier, Cold Snap, Evocation.",
		"|cffff4040Low health|r - a pulsing icon with your best defensive when health drops under the threshold.",
		"Below the display sit thin health and mana bars and the cooldown row. Proc banners appear above your character.",
	}, "\n"), demo, 12)
	p.OnShow = function(self) fit(self.body, pageHeight(self) - 78 - 12) end

	end -- (mage pages)

	-- 4. Quick setup: as many pages as the tick boxes need ---------------------
	local db = ME.db
	local items = {
		{ "Next-spell display", db.hud, "enabled" },
		{ "Cooldown row", db.cooldowns, "enabled" },
		{ ME.isMage and "Proc banners" or "Banners (level-ups, rare mobs, upgrades)", db.alerts, "enabled" },
		{ ME.isMage and "Proc sound" or "Banner sound", db.alerts, "sound" },
		{ ME.isMage and "Mage experience bar" or "Experience bar in your class colour", db.xp, "enabled" },
		{ "Hide the default XP bar (needs /reload)", db.xp, "hideBlizzard" },
		{ "Clickable reminders", db.reminders, "enabled" },
		{ "Low health / mana alerts", db.panic, "enabled" },
		{ "Sell junk automatically at vendors (off: a Sell junk button)", db.qol, "sellJunk" },
		{ "Repair at vendors", db.qol, "autoRepair" },
	}
	if not ME.isMage and not ME:HasPart("Fights") then
		for i = #items, 1, -1 do if items[i][2] == db.hud or items[i][2] == db.cooldowns or items[i][2] == db.panic then table.remove(items, i) end end
	end
	if not ME.isMage then
		table.insert(items, 1, { "Enemy nameplates", db.plates, "enabled" })
		table.insert(items, 2, { "Gold bar", db.loot, "bar" })
	end
	local COLX, ROWMIN, ROWMAX = 275, 22, 26
	local function setupPage(title, list, withButtons)
		local sp = newPage(title)
		sp.intro = paragraph(sp, "Choose what to show. Everything here can be changed later with |cff69ccf0/ce|r.")
		sp.checks = {}
		for i, it in ipairs(list) do sp.checks[i] = checkbox(sp, it[1], it[2], it[3], applyAll) end
		if withButtons then
			local move = button(sp, "Move the frames", 150, function()
				Welcome:Close()
				ME:SetLocked(false)
			end)
			move:SetPoint("BOTTOMLEFT", 0, 4)
			local demoBtn = button(sp, "Demo mode", 110, function()
				Welcome:Close()
				ME:Open("Demo", "Start")
			end)
			demoBtn:SetPoint("LEFT", move, "RIGHT", 8, 0)
			sp.hint = text(sp, "GameFontDisableSmall", "Demo mode plays sample content in every section while you drag things into place.")
			sp.hint:SetPoint("LEFT", demoBtn, "RIGHT", 10, 0)
			sp.hint:SetWidth(W - 56 - 150 - 8 - 110 - 10)
		end
		sp.OnShow = function(self)
			fit(self.intro, 60)
			if self.hint then fit(self.hint, 30) end
			-- Rows: two per line, a long label takes a line of its own; row
			-- height shrinks to fit, never below the tick box itself.
			local lines, col = {}, 0
			for _, c in ipairs(self.checks) do
				c:Refresh()
				local wide = (c.label:GetStringWidth() or 0) + 30 > COLX - 8
				if wide or col == 0 then
					lines[#lines + 1] = { c }
					col = wide and 0 or 1
				else
					table.insert(lines[#lines], c)
					col = 0
				end
				c.wide = wide
			end
			local top = (self.intro:GetStringHeight() or 14) + 12
			local avail = pageHeight(self) - top - BOTTOM_ROW
			local rowH = math.max(ROWMIN, math.min(ROWMAX, math.floor(avail / math.max(1, #lines))))
			for r, line in ipairs(lines) do
				for k, c in ipairs(line) do
					c:ClearAllPoints()
					c:SetPoint("TOPLEFT", self, "TOPLEFT", (k - 1) * COLX, -(top + (r - 1) * rowH))
					c:SetWidth(c.wide and (W - 56) or (COLX - 10))
				end
			end
		end
		return sp
	end
	-- Split the tick boxes over pages by measured room (a long list makes more).
	do
		local probe = paragraph(frame, "Choose what to show. Everything here can be changed later with |cff69ccf0/ce|r.")
		local top = (probe:GetStringHeight() or 14) + 12
		probe:Hide()
		local perPage = math.max(2, 2 * math.floor((H - 184 - top - BOTTOM_ROW) / ROWMIN))
		local chunk, n = {}, 0
		for i, it in ipairs(items) do
			chunk[#chunk + 1] = it
			if #chunk >= perPage or i == #items then
				n = n + 1
				setupPage(n == 1 and "Quick setup" or ("Quick setup (%d)"):format(n), chunk, n == 1)
				chunk = {}
			end
		end
	end

	-- 5. Commands ----------------------------------------------------------------
	p = newPage("Commands")
	local commands = {
		"|cff69ccf0Commands|r",
		"  /ce                   options",
		"  /ce unlock  |  lock   move the frames (or open Edit Mode; Shift-drag the XP bar)",
		"  /ce hide              hide every Class Everything frame (again to bring them back)",
		"  /ce demo              sample content everywhere, for arranging the layout",
		"  /ce portals           teleport and portal menu",
		"  /ce herbs             Herbalism tracker",
		"  /ce routes            Herb routes: best herbs here and a farming loop",
		"  /ce layer             the layer you are on (spots are kept per layer)",
		"  /ce hours             the best time of day to farm, from your runs",
		"  /ce smelt             smelt or sell: ore in your bags against its bars",
		"  /ce picklog           the pick log (/ce export picks, spots or legs: as CSV)",
		"  /ce tsm               how old the TSM prices are (/ce prices: tables, /ce top: top 10)",
		"  /ce mailherbs         mail your herbs to an alt: who gets them (or: /ce mailherbs Name, /ce mailherbs send, /ce mailherbs bags)",
		"  /ce bars              Bar swap: action bars for your build (/ce bars keys: and the keys; /ce talents: talent guide)",
		"  /ce session           everything since you logged in, ready to copy",
		"  /ce plates            quick nameplate editor with sample plates",
		"  /ce spec fire         force a rotation (auto, arcane, fire, frost)",
		"  /ce diag              show what the game lets the addon read (copyable)",
		"  /ce profile           per-character settings (also the Profiles tab)",
		"  /ce changes           what changed in every version",
		"  /ce welcome           this guide",
	}
	if not ME.isMage then
		for i = #commands, 1, -1 do
			local c = commands[i]:match("^  /%a+ (%a+)")
			if c == "portals" or c == "spec" then table.remove(commands, i) end
		end
	end
	p.body = paragraph(p, table.concat(commands, "\n"))
	p.OnShow = function(self) fit(self.body, pageHeight(self)) end

	-- 6. Good to know ---------------------------------------------------------------
	p = newPage("Good to know")
	p.body = paragraph(p, table.concat({
		"|cff69ccf0What the game allows|r",
		"  - No addon may press buttons for you: the display shows the key, you press it.",
		not ME.isMage and "  - In combat the game hides exact health, rage, energy, mana and buffs from addons. Suggestions use what stays visible: cooldowns, which buttons are lit, combo points and your own casts. An effect that was resisted or cleansed can be missed for a moment." or
			"  - In combat the game hides exact health, mana and buffs from addons. Suggestions use what "
			.. "stays visible - cooldowns, spell costs, cast times and your own casts - so a few things "
			.. "(Fingers of Frost, whether a root broke early) can be missed.",
		"",
		"If something looks wrong, run |cff69ccf0/ce diag|r in and out of combat and compare.",
	}, "\n"))
	p.OnShow = function(self) fit(self.body, pageHeight(self)) end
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
Welcome.ShowPage = function(_, i) if frame then showPage(i) end end
Welcome.PageCount = function() return #pages end

local function build()
	frame = CreateFrame("Frame", "ClassEverythingWelcome", UIParent)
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
	if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingWelcome") end -- Escape closes

	frame.glass = FX.Glass(frame, 0.41, 0.8, 0.94, { tint = 0 })
	frame.border = frame.glass.border
	frame:HookScript("OnShow", function(self) FX.Appear(self) end)

	-- Header band with a line in the nine class colours (as in the logo) under it.
	local band = frame:CreateTexture(nil, "BORDER")
	band:SetPoint("TOPLEFT")
	band:SetPoint("TOPRIGHT")
	band:SetHeight(112)
	band:SetColorTexture(1, 1, 1, 1)
	band:SetGradient("VERTICAL", CreateColor(0.04, 0.05, 0.1, 0), CreateColor(0.16, 0.1, 0.3, 0.9))
	local colours = { { 0.78, 0.61, 0.43 }, { 1, 0.49, 0.04 }, { 1, 0.96, 0.41 }, { 0.67, 0.83, 0.45 }, { 0.25, 0.78, 0.92 }, { 0, 0.44, 0.87 }, { 0.53, 0.53, 0.93 }, { 0.96, 0.55, 0.73 }, { 1, 1, 1 } }
	for i, t in ipairs(colours) do
		local line = frame:CreateTexture(nil, "ARTWORK")
		line:SetHeight(2)
		line:SetWidth(W / #colours)
		line:SetPoint("TOPLEFT", (i - 1) * W / #colours, -112)
		line:SetColorTexture(t[1], t[2], t[3], 1)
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

	local title = text(frame, "GameFontNormalHuge", ME.FX.Title())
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
	-- A new size means a new fit.
	frame:HookScript("OnSizeChanged", function() if frame:IsShown() then showPage(pageIndex) end end)
end

function Welcome:Open(asFirstRun)
	if not frame then build() end
	if asFirstRun ~= nil then firstRun = asFirstRun end
	frame.subtitle:SetText(firstRun and "Welcome - let's get you set up" or ("Version " .. ME.version))
	frame:Show()
	showPage(1)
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
	-- Kept for "what's new": every version after this one is listed.
	Welcome.lastSeen = seen
	if seen == ME.version then return end
	firstRun = (seen == nil)
	-- Wait for the world (and talent / spellbook data) before opening, and
	-- never open on top of a fight.
	ME.After(2, function()
		if InCombatLockdown() then
			ME:AfterCombat(function() Welcome:Open(firstRun) end)
		else
			Welcome:Open(firstRun)
		end
	end)
end

---------------------------------------------------------------------------
-- Changelog: every version's notes, newest first (/ce changes)
---------------------------------------------------------------------------
local changes
function Welcome:ShowChanges()
	if changes and changes:IsShown() then changes:Hide() return end
	if not changes then
		changes = CreateFrame("Frame", "ClassEverythingChanges", UIParent)
		changes:SetSize(620, 460)
		changes:SetPoint("CENTER", 0, 20)
		changes:SetFrameStrata("DIALOG")
		changes:SetClampedToScreen(true)
		changes:EnableMouse(true)
		changes:SetMovable(true)
		changes:RegisterForDrag("LeftButton")
		changes:SetScript("OnDragStart", changes.StartMoving)
		changes:SetScript("OnDragStop", changes.StopMovingOrSizing)
		FX.Window(changes, { title = "What's new in every version", icon = ME.ICON, header = 30, accent = { 0.41, 0.8, 0.94 } })
		if UISpecialFrames then table.insert(UISpecialFrames, "ClassEverythingChanges") end
		local scroll = CreateFrame("ScrollFrame", "ClassEverythingChangesScroll", changes, "UIPanelScrollFrameTemplate")
		scroll:SetPoint("TOPLEFT", 16, -40)
		scroll:SetPoint("BOTTOMRIGHT", -34, 14)
		local child = CreateFrame("Frame", nil, scroll)
		child:SetSize(560, 10)
		scroll:SetScrollChild(child)
		changes.scroll, changes.child, changes.blocks = scroll, child, {}
	end
	-- One heading and one paragraph per version, each hanging from the one
	-- above: whatever height the client gives a long text, nothing overlaps.
	local y, above = 0, nil -- y: the length of it all, for the scroll bar
	local width = 560
	for i, v in ipairs(Welcome.Versions()) do
		local b = changes.blocks[i]
		if not b then
			b = { head = text(changes.child, "GameFontNormal", ""), body = text(changes.child, "GameFontHighlight", "") }
			b.head:SetWidth(width)
			b.body:SetWidth(width - 10)
			b.body:SetSpacing(2)
			changes.blocks[i] = b
		end
		b.head:SetText(("|cff69ccf0%s|r%s"):format(v, v == ME.version and "  |cff888888(this version)|r" or ""))
		local lines = {}
		for _, line in ipairs(CHANGES[v]) do lines[#lines + 1] = "- " .. line end
		b.body:SetText(table.concat(lines, "\n"))
		b.head:ClearAllPoints()
		if above then b.head:SetPoint("TOPLEFT", above, "BOTTOMLEFT", -10, -14)
		else b.head:SetPoint("TOPLEFT", changes.child, "TOPLEFT", 0, 0) end
		b.body:ClearAllPoints()
		b.body:SetPoint("TOPLEFT", b.head, "BOTTOMLEFT", 10, -4)
		above = b.body
		y = y + FX.TextHeight(b.head) + 4 + FX.TextHeight(b.body) + 14
		b.head:Show()
		b.body:Show()
	end
	for i = #Welcome.Versions() + 1, #changes.blocks do changes.blocks[i].head:Hide() changes.blocks[i].body:Hide() end
	changes.child:SetHeight(math.max(10, y))
	changes.scroll:SetVerticalScroll(0)
	changes:Show()
end
