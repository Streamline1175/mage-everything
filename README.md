# Class Everything

<img src="logo.png" width="160" alt="Class Everything logo">

A personal addon for **World of Warcraft: Forever** (client 1.60.1, interface 16001).
It was called Mage Everything up to 1.48.0.

On every class it values your loot and tracks gold, draws enemy nameplates, replaces the XP
bar, keeps herb and ore routes and prices, mails herbs, ore and cloth to an alt, tracks
dungeon runs, and marks quest mobs, rares and gear upgrades. It shows the best spell to press
next for every class and all three talent trees, with cooldowns, interrupts and buff reminders;
healers in a group also get a heal suggestion for each member. On a mage it also tracks mana
gems and Polymorph, lays out the action bars and guides your talents.

## Install

Extract the zip into your Forever AddOns directory, so that it holds these folders:

```
World of Warcraft/_forever_/Interface/AddOns/
  ClassEverything              the core, for every class
  ClassEverything_Mage         spell suggestions and tools for mages
  ClassEverything_Fights       spell suggestions for the other classes: the shared part
  ClassEverything_Warrior      ... and one small folder for each class:
  ClassEverything_Paladin      Warrior, Paladin, Hunter, Rogue, Priest, Shaman, Warlock, Druid
  ...
  ClassEverything_Gathering    herbs, ore, routes and prices
  ClassEverything_Windows      options and the larger windows
  MageEverything               only while updating from 1.48.0 or older
```

Restart the game (a `/reload` does not find new folders).

**Coming from Mage Everything:** let the zip overwrite the old `MageEverything` folder. It now
only hands over your old settings. Log in once, wait for the chat line that says the settings
were copied, log out normally, then delete the `MageEverything` folder. Settings, frame
positions, herb spots, the pick log, gold history, Bar swap layouts and key bindings carry over.
Keep all the `ClassEverything` folders.

## What loads when

| Folder | Loads | Code in memory |
|---|---|---|
| `ClassEverything` | at login, on every class | 1.6 MB |
| `ClassEverything_Mage` | at login, on a mage | 0.5 MB |
| `ClassEverything_Fights` and `ClassEverything_<your class>` | at login, on any class but a mage | 0.1 MB together |
| `ClassEverything_Gathering` | at login with Herbalism or Mining; when you learn one; when you open one of its windows; at the auction house if one of your characters gathers | 1.1 MB |
| `ClassEverything_Windows` | the first time you open the options or a large window | 1.0 MB |

Mage Everything 1.48.0 always held 4.0 MB of code. A class without a gathering profession now
starts with 1.7 MB, a mage with Herbalism with 3.2 MB, and a mage who opens everything is back at
about 4 MB. (Measured in plain Lua; what you have recorded comes on
top.) Processor time depends on what is on screen, mostly nameplates, and is about the same as
before. A loaded part stays until you `/reload` or log out.

## What it does

Every window shares one modern look: dark glass with a soft shadow, a slim accent line, flat buttons and tabs that fade on hover, toggle switches in the options, and windows that fade in. With Polestar installed the text uses its Inter font.

Mana gems, Polymorph and portals are for mages. The rest works on every class; the spell HUD, reactions, low-health alert, cooldown row and reminders use what your class has. Gear advice on other classes comes from the Pawn addon; without Pawn there is none.

| Part | What you see |
|---|---|
| **Next-spell HUD** | A large icon for the spell to cast now, the next two beside it, the keybind on each icon, and a one-line reason ("Frozen - shatter", "Heating Up x3", "AoE - cone"). The icon turns red when the target is out of range. |
| **Reaction icon** | To the left of the main icon: Counterspell when your target (or focus) starts casting, Frost Nova when an enemy turns on you, Ice Barrier / Mana Shield, Cold Snap, Polymorph, and a mana gem or Evocation when you run dry (in hard fights the gem comes as soon as none of it is wasted). Undead also get Will of the Forsaken when feared, charmed or asleep. |
| **Low-health alert** | A pulsing red icon with your best defensive (Ice Barrier, Ice Block, Frost Nova, Mana Shield, Blink) when health drops under the threshold. A "LOW MANA" line does the same for mana. |
| **Enemy nameplates** | Drawn on the game's enemy nameplates, with Blizzard's default plates kept hidden underneath (their hidden debuff icons are moved away so they cannot catch clicks). **30 styles** modelled on Plater, Plater Round, Kui, ElvUI, Threat Plates, Platynator (Rabbit, Hedgehog, Squirrel), Blizzard Modern / Thin / Classic, Neon, Quatre, Graphite, Alvara and others; each sets its own layout: where the name, level and health text go, border (pixel, thick, double gold, bevel, shadow, soft, neon), fill effects (gloss, bottom fade, spec sheen, stripes), cast bar position and icon (left, right, big, over the health bar) and debuff size. On top of any style: 13 bar textures, 5 fonts, bar colour by reaction (your enemy / neutral colours), health gradient, spec or Dark (grey bar, missing health in colour), threat colours, 8 target markers (glow, arrows, both, none, chevron, underline, brackets, starburst), target border, larger target, focus border, mouseover highlight, fading of other plates (adjustable), real health text in 6 formats, smooth health, a damage trail, absorb shields, a spark on the fill, raid icons, elite / rare dragon, caster mark, gold edge in wand-finish range. **Distance to each enemy** as a moving number ("~23", by default) or the confirmed yard band ("20-25", "<8", "35+") with the icon of the shortest-range spell you can cast from there (Frost Nova close up, Fire Blast inside its range, Frostbolt inside yours), coloured orange (close), yellow (Fire Blast range), green (casting range) or red (out of range). The game gives addons no exact distance, so the band comes from in-range checks: your own enemy-targeted spells at their real range, the duel distance, and items with fixed ranges (the item list for Forever is from LibRangeCheck-3.0) to fill the gaps; If the game gives addons the enemy's position (`UnitDistanceSquared` or `UnitPosition`), the exact distance in yards is shown instead, updating as the mob moves (the colour and icon still come from the in-range checks, because spell range is measured to the edge of a large mob, not its centre). The moving number is worked out between range steps: crossing a step pins the mob to that distance at that moment, two crossings give the closing speed, and your and the mob's movement speeds cap it (it holds still when neither of you moves). This is the method the Good Range addon describes; between 15 and 40 yards the game's steps are 5 yards apart (with extra steps at the follow distance, 27-28 yards), so the number is an estimate, marked with ~. `/ce diag` lists the checks in use and whether exact distance is available. **Enemy casts** on the addon's own bar with real progress, time left, the spell's target (>> YOU << when it is you), a glow on important spells, a shield when it cannot be interrupted, gold / orange by whether Counterspell is ready, KICK or Counterspell's cooldown beside it, and a red flash when interrupted (if the client refuses the addon's bar, the game's own bar shows through instead). **Your debuffs above the plate with stacks and timers, in combat too** (Blizzard's aura container). Polymorph countdown, FROZEN, Winter's Chill / Fire Vulnerability / Fingers of Frost, SILENCED / LOCKED after Counterspell. `/ce plates` opens a quick editor with four sample enemies above it: style grid (hover for what each copies), texture / marker / health text / colour / font buttons, colour swatches, size sliders (width, height, scale, text, cast height, debuff size, faded alpha; the mouse wheel nudges), 22 show / hide toggles and a Stack plates switch, all applied instantly. |
| **Session log** | `/ce session`: everything since you logged in, ready to copy — a full diagnostics snapshot at login, each fight (length, enemies, your casts, how often you cast what the HUD suggested, procs and prompts, XP), sheep events, level-ups, new spells, spec and zone changes, deaths, addon errors and anything the game blocked, plus a fresh snapshot at the end. Starts over at each login; the last session also stays in the saved-variables file until the next login. |
| **Cooldown row** | Your main cooldowns with swipe timers; each one flashes and pops when it comes back. The last icon is your mana gems: the next one to use, how many you carry and the cooldown they share. |
| **Mana gems** | Agate (28), Jade (38), Citrine (48) and Ruby (58): one of each can be carried, and they share one 2-minute cooldown. Biggest first. Against elites, three or more enemies and in dungeons a gem is suggested as soon as you are missing the mana it gives, so the next one is ready sooner; on ordinary enemies only when you run dry, because conjuring a new one costs a third more mana than it gives. Your own mana is hidden from addons in a fight, so "missing" is worked out from which spells you can no longer pay for: the prompt can come late, never early. Bar swap puts all of them on one key: a macro of its own, "ME Gems", uses the biggest gem you carry in a fight and conjures the next missing one out of it. The addon keeps that macro right as you use gems and learn new ones, and leaves it alone once you have changed it. `/ce gems` lists what you carry. |
| **Proc banners** | Animated banners for Missile Barrage, Fingers of Frost, Heating Up, Clearcasting, the shatter window after Frost Nova, level-ups and newly learned spells. |
| **XP bar** | In your class colour; on a mage an Arcane (violet), Fire (orange) or Frost (blue) theme. Energy flows through the fill, motes drift off it (embers rise fast for Fire, frost falls slowly) and "+XP" numbers float up on each gain. Outlined text shows level, XP and percent; a line above shows rested XP, quest XP waiting, XP per hour, time to level and kills to level. Hover for a full breakdown. |
| **XP log** | A small scrollable window listing every XP gain: time, amount, source (the mob killed, the quest handed in, the place discovered, gathering, other), rested part and share of the level. Shows the latest 18 (adjustable); the mouse wheel scrolls back. Every gain is kept and saved per character (up to 5,000). Drag it anywhere; hover for session totals; `/ce xplog clear` empties it. |
| **Polymorph** | A clickable Sheep button counts down from your cast and turns red ("Re-sheep") when the sheep breaks. Click it, or bind a key under Key Bindings > AddOns > Class Everything, to re-sheep in combat: it casts on your focus if that is a live enemy, otherwise on your previous target. A second binding, "Polymorph target and remember it", sets the sheep as focus (and marks it with a moon) so re-sheeping is exact. |
| **Wand** | A "Wand finish" badge fades in when your target is nearly dead; a reminder appears if no wand is equipped. |
| **Reminders** | Out of combat, clickable buttons appear for missing Arcane Intellect, missing armor spell, no conjured water or food, no mana gem, a curse on you, and Drink / Eat buttons that use your best conjured water and food (shown only when mana or health is low; Undead also get a Cannibalize button). Info icons flag a missing wand and spells or ranks waiting at the trainer (hover for the list). |
| **Trainer** | When a level unlocks new spells or ranks, a banner and a chat line list them. |
| **Portal menu** | `/ce portals`: left-click a city to teleport, right-click for a portal. |
| **Vendors** | A "Sell junk" button below the vendor window (selling by itself is an option, off by default); repairs automatically. |
| **Herbs and ore** | Optional (off by default): turns on the game's interact icons so the herb or ore node in front of you is marked, then adds sparkle effects around that icon: a bigger copy of it, a turning starburst and rune ring, and rising sparkles. Gold until you can gather it, then green with your Interact key shown. Turning it off restores your previous settings. | If a node's icon is unavailable, a movable sparkling badge appears on screen instead. While the option is on, the addon puts the game's interact settings back if anything resets them.
| **Herbalism tracker** | `/ce herbs`: your Herbalism skill bar with a mark at every herb unlock, the next training rank and the level it needs, a card for the next herb you can unlock with a progress bar, and a vertical timeline of all 28 herb nodes showing the skill each needs, its skill-up colour for you right now (orange, yellow, green, grey) and how many you have gathered. Rare extras (Frilled Lichen, Rosecap, Stranglevine, seeds and so on) are counted too. Node data is from the Forever game data and the Warcraft Wiki. |
| **Mini herb tracker** | A small always-on bar (on whenever you have Herbalism): the next herb to unlock, a progress bar and points to go, and a warning when you need to train first. Drag it anywhere; click it for the full tracker; hover for which herbs still give skill-ups. |
| **Loot value** | Everything you loot is priced: auction value from TradeSkillMaster or Auctionator when one is installed (the addon keeps no price data itself), otherwise vendor value. A banner and sound for drops worth at least the amount you set (1g by default) and for rare / epic / legendary items whatever they are worth. An item's value is the highest of its auction price, its disenchant value (green to epic gear) and its vendor price. A random-suffix item TSM has no price for uses the plain item's price ("similar item"). Bind-on-equip gear with no auction price at all is flagged too, since it may be worth far more than vendor. A gold bar shows the session's loot value and gold per hour on a dark glass card: your last drop as a round icon, numbers that roll up as they change, a trend arrow (last 15 minutes against the session), a 30-minute sparkline of value per minute and a goal line; big drops sweep a shine across it (with Polestar installed it uses Polestar's Inter font). Hover for the best drops, the last kill, net rate, likely cash and luck; click for the loot window. **Likely cash** is the auction value after the 5% cut and deposit, weighted by how often the item sells (TSM sale rate); slow sellers are counted apart and banners say when a price is old. Things bought from a vendor, taken from the mail, returned from the auction house or traded are not counted as loot. With Sell junk on, grey items the auction house values well above vendor price are kept. The herb tracker's tooltip shows what your gathered herbs are worth. |
| **Mobs and farming** | Click the gold bar (or `/ce loot`) for the loot window: tabs for Session, Last kills, Mobs, Dungeon, Party, History, Bags, Gold and Insights with icons on every row, class colours and the game's roll icons; click a mob to open its drop table, Shift-click an item to link it, Ctrl-click to try it on. A loot feed above the bar shows each pickup with its icon and value; the bar flags corpses with loot still waiting ("2 unlooted") and has a right-click menu. History keeps value, gold per hour and kills per day. The bar's second line is your last kill: what it dropped, its value and its average. Per mob, saved per character: kills, corpses looted and found empty, coin and item value, XP, time per kill, **gold and XP per hour of fighting**, each item's drop rate from your own loots with its margin of error, and for a dry streak how often one that long happens. Mobs are ranked (this zone or everywhere; by gold, XP or value per kill) with a good / average / poor verdict; mob tooltips show the same, and item tooltips show which mobs dropped that item for you. Session extras: a 15-minute rate beside the session rate, a clock that pauses on breaks over five minutes and survives a `/reload`, **loot left on the ground** (corpses with loot you never opened and what they were probably worth), **which pull size pays best**, when your bags will be full, kills since a green dropped, and a gold goal with time to reach it (`/ce loot goal 50`). **Insights tab** (`/ce insights`): net gold per hour after repairs, vendor buys and flights; where the time goes (fighting, drinking and Evocation, looting, looking for mobs, flying, dead) with a tip; luck against what your mobs usually drop and the normal rate for the farm; value by source (mobs, herbs, mining, skinning, fishing, chests, containers, quests); laps (a new one on each zone change, or `/ce loot lap`); records (best hour, best session of 20 minutes or more, best lap per zone, average session); and what to farm: your best mobs that still give XP (at 60: your best for gold), the level each turns grey, and other mobs that drop your most valuable items (Questie / Dungeon Quest Atlas). Pause the session from the bar's right-click menu or `/ce loot pause`. A note comes when the last 15 minutes fall well below the session's rate, with your next best farm. The bar's second line can be chosen in options or written yourself (`/ce loot text {net}/h net  {luck} luck`). Kills are counted without the combat log from the game's kill event and XP line, merged; loot is tied to each corpse through the loot window. |
| **Bags and selling** | `/ce bags`: every stack you carry with its value and a verdict. **Auction** (beats its vendor price by a margin), **Vendor** (junk, and things the auction house pays no better for), **Disenchant** (materials worth more), **Equip** (an upgrade sitting in your bags), **Old gear** (soulbound gear you do not wear), **No price** (sellable but never seen on the auction house) or **Keep** (things you use, quest items, your goals and ignore list). At a vendor, "Sell the vendor pile" sells exactly the Vendor group (Old gear too, if you turn that on). Right-click an item to ignore it (left out of loot totals, never sold for you); `/ce price [item] 2g50s` sets your own price when the auction data is wrong. **Goals**: Alt-click an item or `/ce goal [item] 20`; progress shows in the loot feed, the Session tab gives time to go at the rate you are finding it and the mob it drops from most. |
| **Gold ledger** | `/ce gold`: every change in your gold filed by what you were doing: loot, quests, vendor sales, vendor purchases, repairs, mail and auctions, auction house fees and purchases, training, flights, trades. Today, 7 days or 60 days. History shows what your loot actually sold for (vendor sales plus gold taken from the mailbox) beside its estimated value, and gold and XP per hour for each zone. **Net worth** per character: gold, bags and bank (the bank, its eight bags too, is counted while it is open). `/ce export` gives a copyable text of all of it. |
| **Dungeons and groups** | A run is tracked from the moment you enter: time, share of it spent fighting, XP, kills, deaths, bosses with split times against your average, your coin and loot value, and what each party member got. A reset starts a new run (noticed from the instance's id or the game's reset message); running back in after a wipe continues the same one. At the end: a summary, a comparison with your earlier runs of that dungeon and with your open-world rate, and the repair bill taken off at the next vendor. **Rolls** come from the game's loot history: who chose Need or Greed, the numbers, the winner and the boss. Loot value per player is split into "needed" (won on Need) and "cash", shown against an even split. **Roll advice** when a roll starts (Need for an upgrade, otherwise what it sells or disenchants for; it never rolls for you). **Boss loot is learned from your own runs**: the window lists upgrades still ahead and how often you have seen them drop. The **instances-per-hour limit** is counted from when you leave each one, with a warning one short of the limit and when the next slot frees. **Wishlist**: `/ce wish [item]` or right-click an upgrade in the Dungeon tab; you are told when it drops, reminded when you target its boss, and roll advice says Need. An optional rule (off by default) rolls Greed for you on lesser items that are neither an upgrade nor on the wishlist; it never rolls Need. **Mage services**: water and food handed out per player, portals, tips, and which mana users have had nothing yet. `/ce loot report` posts the run summary to your party; `/ce run new` and `/ce run undo` correct the run list. |
| **Quest marks and ranks** | A sword (kill) or bag (loot) with your progress ("3/10") on the nameplates of mobs you need, read from the game's own unit tooltip (Questie's data as a second source); off in dungeons, where the game hides it. After training, a small window lists action buttons still on an old spell rank with "Update all"; "Keep" remembers a rank you use on purpose. Both have Auto / Always / Off. `/ce ranks` checks now. |
| **Procs drawn by the game** | Fingers of Frost, Heating Up, Missile Barrage, Clearcasting and Winter's Chill (with stacks) shown by the game's own aura display next to the HUD, so they are exact in combat while the game hides buffs from addons. |
| **Conveniences** | Flight timer (learns each route, then counts down), durability warning, bags-full helper (names your cheapest junk item and puts it on your cursor; click the ground, confirm the game's destroy prompt, and the rest is looted), skip NPC chatter at service NPCs, hide red error spam (bag-full, money and quest-log messages still show), arrows to the nearest herb that still gives skill-ups or to a reagent vendor. |
| **Gear upgrades** | Scores gear a mage can wear (cloth, cloaks, jewellery, off-hands, staves, wands, daggers, one-handed swords) from its stats with weights for your spec that shift from Intellect and Stamina early on to spell power by 60, counting school damage (+Frost damage) for your spec, or uses Pawn's verdict when Pawn is installed, and compares it with what is equipped: a banner when you loot an upgrade, the best pick named among quest reward choices, and a line on item tooltips. "Use:" and "Equip:" effects are not in an item's stats, so trinkets and proc items are not judged. |
| **Rare mobs** | A banner and sound when a rare, rare-elite or world boss shows up on a nameplate, as your target or under the mouse, and for the game's minimap finds where the client has them. Each is announced once every five minutes at most. |
| **Herb and ore routes** | `/ce routes`: what grows in this zone, what a pick of each brings (your own price, a fresh scan, TSM, Auctionator, after the auction cut; what comes along with it, such as finds and the odd Black Lotus, counts too) and a farming loop past the known spots: walking paths from Polestar when it is installed, around elite camps and mobs far above you (QuestieDB). Loops are judged by gold an hour with the time herbs need to grow back in it, so a loop of one or two spots cannot win. Long rides with no spot on them (over 350 yards, an option) count against a loop, so it stays among its spots instead of riding from hotspot to hotspot. While you follow one: an arrow, the next stops on the map and the minimap, a see-through live map over the game world (`/ce overlay`), a small route bar, and live stats. A stop counts as "had a herb" or "bare" once you have ridden on from it; time away from the zone or the keyboard is left out. "Where to farm" compares the zones of both continents for your level and skill, Riverglades, Shen'dralas and Mount Hyjal included. Your own picks set the yield, the share of spots up and the regrowth time. |
| **Herb spots** | Every place you pick a herb is saved (account-wide) and shown as the herb's icon on the world map and, when near, on the minimap, edged in its skill-up colour for you now. GatherMate2's herb data is shown too when that addon is installed. `/ce nodes` counts them; `/ce nodes clear` forgets them. |
| **Mining** | Only once you have learned Mining. Every vein you mine is saved and shown with its ore's icon on the world map and minimap, edged in its skill-up colour (GatherMate2's mining data too). Stones and gems are learned per vein and add to its value. The routes window builds mining loops, or herbs and ore together when you have both professions (`/ce routes ore`, `herbs`, `both`). |
| **Smelt or sell** | Only with Mining. Ore and bar tooltips say whether smelting pays (bars sold against the ore sold, after the auction cut, coal at the vendor price) and the smelt's skill-up colour. A panel opens beside the Mining window (or `/ce smelt`): what your bags hold, with the total gain and likely skill points, and every smelt within your skill, colours read from the window. The auction-house price scan covers bars too. |
| **Talent guide** | `/ce talents` or the minimap menu: your build as a tree, with what is done, what comes next and at which level. While a point is waiting, a reminder icon shows the next talent (a click opens your talents, where it has a gold frame), and a level-up says it in chat. For every class: leveling and level 60 builds for each talent tree, with their point order, from the guides of Method and MaxDPS; the one your points fit is picked, or choose one with the arrows (kept for each class). Points outside the build are worked around. It never spends a point. |
| **XP buffs** | Reminder icons for XP buffs you own but are not using: Cozy Sleeping Bag (missing, under 3 of 3, or in its last five minutes), cooked food with the 5% XP bonus (best one for a mage), Camp Tent (rested XP, builds the campfire first when you carry a kit). Only while you gain XP from kills or quests, on foot, outside towns, below the level cap. |
| **Bar swap** | `/ce bars` or the minimap menu: for every class and talent tree: lays your action bars out for the build you play. Main bar: what you press in fight after fight, with the interrupt, crowd control and escape or charge on 7, 8 and 9. Warriors get a main bar for each stance, druids for cat and bear, rogues for stealth, on the same keys. Bar 2: the big cooldowns first (Arcane Power, Death Wish, Rapid Fire), then the rest you need in a fight (Bar 3 as well when that takes a third bar). The bars after that: optional spells (armor, buffs, conjures, wards), and from Bar 4 on what is not a spell of your class (items, macros, mounts, professions), moved as it is and never lost. **Set my keys** (or `/ce bars keys`) gives Bar 2 Shift + 1-12, Bar 3 Ctrl + 1-12 and Bar 4 Alt + 1-12, or another order you click; it names what those keys did before, and switches the game's Alt self-cast key off when a bar gets Alt. Shows the finished bars first, one click applies, one click undoes spells and keys (also after a `/reload`). Right-click a spell in the window to leave it out, click a button to pin it. A mage's mana gems share one key. "Best layout", "Keep my spots" or "My saved bars" (remembered per character and build). Never in combat. Opens by itself after a respec (Options), changes nothing until you press Apply. |
| **Mail herbs** | A button below the mailbox mails every herb in your bags to the character you name (twelve stacks a mail, as many mails as it takes). Right-click it or `/ce mailherbs` to set who gets them, add ore, bars and stones, add cloth, have the game's "someone you don't know" question accepted for your own saved alt (off by default), or have it send by itself when you open a mailbox (off by default; hold Shift to skip once). Never sends without a name, or to the character you are on; seeds and bound items stay. |
| **Pick log** | Every herb, ore and extra looted, with time, spot (to about a yard), item, quantity, layer and whether on a route; newest 20,000 kept. Routes weigh spots by how they do at this time of day (three-hour bands, from stops passed) and cost legs walked twice by their real time. `/ce picklog`; `/ce export picks [days|all]`, `/ce export spots`, `/ce export legs` give CSV for a spreadsheet. |
| **TSM price age** | TSM's prices only load at login or `/reload`. The add-on learns how often new TSM data shows up for you and, once what is loaded is older than that, says once that a `/reload` would probably bring newer prices (an estimate: the game cannot see the TSM app's file). `/ce tsm` for details. |
| **Herb and ore prices** | `/ce prices` (or `/ce prices herbs`, `/ce prices ore`): two price tables. Herbs and their scarce finds; ore, bars, stones and gems. Price each (your auction scan while fresh, else TSM, else Auctionator, else vendor), against the usual price, sold a day, how many were up, a stack, your bags and what the price is as of. One cheap listing does not set a price: when your scan's lowest is far under TSM's market value, and TSM had not seen it that low, the market value counts and the table says so. **Top 10**: the ten dearest hang below the gold bar, with their price against the usual; the tab on the bar's lower edge or `/ce top` opens and closes it (`/ce top ore` for ore). Columns sort, the list scrolls, a row's tooltip lists every source; tiles show the top price, the biggest riser and what your bags would sell for. Scan now reads live prices with the auction house open. |
| **Layers** | The layer you are on is read from nearby creatures out of combat (`/ce layer`). Herb and vein spots you picked or found empty are kept per layer: after a hop (LayerSwap or a group invite) routes go straight back to spots that are fresh on the new layer, and hopping back restores the old layer's. On a route, when your picks drop (the last 12 stops under half your usual, or a loop 30% under your earlier loops), chat and the screen tell you to layer swap. |
| **Best time to farm** | From your own route runs: each hour you follow a herb or ore route is filed by the hour of the day and day of the week, per zone, as picks per 10 stops (fair to part loops and any loop size), gold an hour and minutes farmed. Stats (Gathering) shows a bar per hour with your best two hours, Route stats shows this hour against your usual, `/ce hours` lists them, and a route started in a good or slow hour says so in chat. |
| **Auction house** | `/ce auction`: the loot window's Auction tab lists everything worth auctioning with the price to post at, TSM's sale rate and sales a day, the deposit (exact at the auction house), the 5% cut, the deposits lost relisting and the expected net and profit over a vendor. Listing length and how many times you relist are buttons. Charts (`/ce auction charts` or click a row): where the money goes, demand against profit, sell-through, and per item a price ladder, net against sale rate with the break-even point, price history and stats for nerds. |
| **Stats and graphs** | `/ce stats [gold, xp, loot, mobs, dungeons, gathering]`: charts of gold in and out per day, net worth over time, spending by category, time and XP an hour per level, XP sources, loot per minute and per day, mobs, dungeon runs and gathering. Hover for the numbers. |
| **Gathering trainers** | `/ce trainers`: every Herbalism and Mining trainer of your side on both continents, only for the professions you have learned, nearest first, with what each teaches and what you can train next; click for a waypoint. Pins on the world map and minimap. Opening a trainer's window records what it really teaches. |
| **Group helper** | Out of combat the reminder row gains a button per party member without Arcane Intellect (mana users, or everyone) or with a curse. Once you know Remove Curse, a decurse bar in groups: one row per member, debuffs you can remove shown beside the name by the game itself (so in combat too), click a row to cast. A banner when someone in your group or a whisper asks for water, food or a portal. |
| **Chores** | Faster auto-loot; a warning when bags are nearly full; optional automatic quest accept and hand-in (off by default, hold Shift to skip, never chooses between rewards for you). Auto-accept takes the quests worth doing from an NPC with several and leaves grey ones (or ones more than a set number of levels below you) for you to click and accept yourself; it says which it left. |
| **Reagents** | A reminder when you are out of Rune of Teleportation, Rune of Portals, Arcane Powder or Light Feather for spells you know. Optional restocking at vendors (off by default): a limit per reagent, and a number of bag slots it will always leave free. `/ce restock` does it on demand. |

### Rotations

The spec is read from where your talent points are spent, so the list changes by itself
when you respec or swap dual spec. `/ce spec fire` forces one.

- **Levels 1-9**: Frostbolt (or Fireball) at range, Fire Blast when ready, wand when out of mana.
- **Frost**: Frostbolt opener and filler; Ice Barrier kept up (it also raises Frost damage);
  on Fingers of Frost, Frostbolt then Ice Lance right behind it; Ice Lance inside the shatter
  window after Frost Nova; Cone of Cold at 5 Winter's Chill stacks when the enemy is on you;
  Cone of Cold / Blizzard / Arcane Explosion on packs; Cold Snap when Nova and Barrier are both spent.
- **Fire**: Pyroblast opener; Pyroblast again at 3 Heating Up stacks (a 1.5 second cast, so not
  while moving); Combustion on elites and multi-pulls; Scorch to 5 stacks on elites and refreshed
  before it expires; Fire Blast on cooldown; Frostfire Bolt filler (Fireball is an option).
- **Arcane** (the order of the Wowhead and Method guides for Arcane with Fire): Pyroblast opener on
  your own, Arcane Wrath in a group; Arcane Power on elites and multi-pulls; Pyroblast at 3 Heating Up
  stacks; Fire Blast on cooldown; Arcane Missiles on Missile Barrage; Clearcasting spent on the most
  expensive spell; Arcane Blast to 2 stacks (4 on elites and under Arcane Power); with the stacks up
  Presence of Mind (into Pyroblast; elites and multi-pulls) and Arcane Wrath, then a cheaper
  filler while the stacks last: rank 1 Fireball when it is on your bars (30 mana, the same lift
  from the stacks), else Frostbolt. Low on mana: rank 1 Fireball, wand, Arcane Missiles.

"AoE" starts at 3 enemies in combat by default (changeable in options), and is never suggested
while your own sheep is up.

### The other classes

Each class has a list for each of its three talent trees; the tree with the most points is used.
Spells you have not learned are skipped and the best rank you know is used, so the same lists work
from level 1 to 60; where a level range plays differently (a bear before Cat Form, Wrath before 24,
Thunder Clap before Whirlwind) the list changes by itself. In a group your role counts too: a healer
gets the heal rows whatever the talents are, a tank does not. The orders come
from MaxDPS's Forever spec pages, with details from Method's class guides.

| Class | Lists |
|---|---|
| Warrior | Arms, Fury, Protection (Sunder Armor, threat, Taunt when an enemy leaves you) |
| Paladin | Holy (heals), Protection, Retribution |
| Hunter | Beast Mastery, Marksmanship, Survival (melee) |
| Rogue | Assassination, Combat, Subtlety |
| Priest | Discipline (heals), Holy (heals), Shadow |
| Shaman | Elemental, Enhancement, Restoration (heals) |
| Warlock | Affliction, Demonology, Destruction |
| Druid | Balance, Feral (cat and bear, by the form you are in), Restoration (heals) |

What it goes by, since the game hides health, rage, energy, mana and buffs from add-ons in a fight:

- **Resources**: the game says whether a spell can be cast right now, not how much rage or energy
  you have. The next spell shows greyed while you wait for it. A badge beside the HUD lights up by
  itself when there is rage or energy to spare; combo points are shown as pips.
- **Damage over time and debuffs**: followed from your own casts, with the time they last. One that
  did not land is noticed and suggested again; after two misses in a row the enemy counts as immune.
- **Healing**: in a group, a row for each member with a health bar and the heal that fits. The game
  picks which icon is visible, so the add-on cannot say who needs it most. Heals over time that
  still run are not asked for again. Alone, a healer gets damage suggestions.
- **Reminders** between fights: blessings, auras, stances, aspects, poisons, weapon enchants,
  class buffs, and a missing pet.

### Other addons it reads

Class Everything keeps no databases of its own; when these are installed it reads them. The **Add-ons** tab in Options (`/ce addons`) lists them with a green tick for each one you have (yellow: installed but turned off), and Copy missing list gives the names of the rest:

| Addon | What it adds |
|---|---|
| TradeSkillMaster, Auctionator, auxForever | Auction prices (auxForever also says how old the price is) |
| Questie + QuestieDB | Where an item drops and who sells it (item tooltips, goals), vendor arrows, quest-mark data |
| Dungeon Quest Atlas | Dungeon quests (in your log, not picked up, blocked) and bosses on the Dungeon tab; boss drop chances |
| Pawn | Upgrade percentages with your Pawn scale (loot banners, quest rewards, roll advice) |
| Syndicator | How many of a goal item you have in the bank, mail and on other characters |
| What's Training? | What the spells at the trainer cost against your gold |
| Deadly Boss Mods | The exact moment and name of each boss kill for dungeon splits |
| GatherMate2 + GatherMate2_Data | Herb nodes for the nearest-herb arrow (GatherMate2 draws its own pins, so Class Everything's stay off) |
| TomTom or Polestar | The arrow for `/ce way herb` and `/ce way vendor` (the game's map pin otherwise) |
| Any LibDataBroker display | A "Class Everything" feed with your loot per hour |

**No doubles.** Where another addon already does the same job, Class Everything's version stands aside: quest marks (Questie, OneForAll), the rank check (OneForAll, Nova Spell Rank Checker), herb pins (GatherMate2), item tooltip lines (Pawn, Syndicator), and fast loot, quest automation, junk selling, repairing, the loot feed, node glow, error hiding, chatter skip, flight timer, durability and bags-full warnings when OneForAll or Leatrix Plus has its own switched on. `/ce diag` lists what was left to whom; one option turns this off.

### Getting around

- **Minimap button**: click for a quick menu with an icon for every part of the addon; right-click for options; Shift-click for the loot window; drag it around the minimap. `/ce menu` opens the same menu at the mouse.
- **Key bindings** (Key Bindings > AddOns > Class Everything): quick menu, options, loot window, nameplate editor, portal menu, herb tracker, unlock frames, and the two Polymorph keys. The keys of the action bars themselves: see Bar swap.
- **Options** are in tabs with icons, a search box (finds any setting by name or description) and a "Reset this tab" button.
- **Moving and sizing**: `/ce unlock` shows a blue box on every part. Drag to move, mouse wheel to resize (where a part has a size), right-click to put that one part back.

## Commands

`/ce`, `/classeverything` and the old `/mage` all work.

```
/ce                 options (tabs on a mage: HUD, Reactions, Nameplates, XP, Alerts, Reminders,
                    Loot & gear, Gathering, Group, Chores)
/ce menu            quick menu of every part (also the minimap button)
/ce way herb | vendor   arrow to the nearest useful herb / a reagent vendor
/ce bars            lay out the action bars for your build (/ce bars list)
/ce bars keys       the same, and set Shift, Ctrl and Alt + 1-12 for Bars 2, 3 and 4
/ce talents         talent guide: your build and the next points (/ce talents list)
/ce gems            your mana gems: carried, missing, and when the next one is ready
/ce ranks           action buttons on an old spell rank (/ce ranks reset)
/ce unlock | lock   move the frames (drag the blue boxes; wheel resizes, right-click resets one)
                    - opening the game's Edit Mode shows the same blue boxes
                    - Shift-drag the XP bar to move it at any time
/ce reset           put frames back
/ce demo            play sample content in every section, for arranging the layout
/ce portals         teleport / portal menu
/ce spec auto|arcane|fire|frost
/ce diag            show what the client lets the addon read, in a window you can copy from
/ce perf            live performance panel: frame rate, freezes, busiest addons, this addon's slowest parts
/ce perf report     the same as text in chat (/ce perf reset clears this addon's timings)
/ce perf copy       full performance report in a copy window (also saved at each logout as perfReport)
/ce session         everything since you logged in, ready to copy
/ce plates          quick nameplate editor with sample enemies
/ce loot            loot window: session, last kills, mobs, dungeon runs, party loot
/ce loot report     post the dungeon run summary to your party
/ce loot goal 50    gold goal (no number clears it); /ce loot reset starts the session over
/ce loot pause      pause / resume the session; /ce loot lap [name] starts a new lap
/ce insights        net rate, time split, luck, laps, records, what to farm
/ce loot text ...   your own gold bar line: {total} {rate} {net} {cash} {slow} {costs} {pace}
                    {kills} {killsph} {luck} {typical} {time} {fight} {drink} {search} {lap} {lapname} {last}
/ce run new | undo  start a new dungeon run now / remove the last saved run
/ce bags | sell     bag values and verdicts / sell the vendor pile (at a vendor)
/ce gold | export   gold ledger and net worth / copyable data
/ce goal [item] 20  track an item (no number removes it); Shift-click the item into chat
/ce price [item] 2g50s | ignore [item] | wish [item]
/ce routes          herb and ore routes: what grows here and a farming loop (herbs, ore, both)
/ce hours           the best time of day to farm here, from your own runs
/ce prices | scan   herb and ore price tables / scan prices at the open auction house
/ce nodes           saved herb spots (/ce nodes clear forgets them, asks first)
/ce trainers        Herbalism and Mining trainers on both continents
/ce auction         Auction tab; /ce auction charts for the auction charts
/ce stats [page]    stats and graphs: gold, xp, loot, mobs, dungeons, gathering
/ce profile         per-character settings: list, share, copy, reset
/ce welcome         setup guide (opens by itself on first install and after updates)
/ce on | off        enable / disable (then /reload)
```

## What the game does not allow

WoW Forever runs on the modern client, which restricts combat addons. This shapes the design:

- **No addon can press buttons for you.** Casting and targeting must come from a key press or
  click. The HUD shows the key to press; it cannot press it.
- **The client hides exact health and mana from addons at all times, and buffs and debuffs in combat.** The engine
  therefore works from what stays readable: whether a spell is usable or on cooldown, Blizzard's
  proc-glow events, your own casts, how many enemies are in combat, and whether your target is
  attacking you. Two more readable signals stand in for hidden buffs: a spell's current **mana
  cost** (Arcane Missiles costing nothing means Missile Barrage; everything costing nothing means
  Clearcasting; Arcane Blast's cost doubles per stack) and its current **cast time** (Pyroblast
  gets 25% faster per Heating Up stack). Other things are remembered from your own casts, such
  as the 8 second shatter window after Frost Nova.
- **Fingers of Frost is estimated in combat.** The buff is hidden, and the game's "buff gained" event does not name the buff. With the talent, a buff that starts right after one of your Chill spells (or while you are being hit with Frost Armor up), when you have not just cast a buff yourself, is counted as Fingers of Frost (2 charges, 15 s, one used per damaging spell). `/ce fct` turns on the game's own buff combat text, which shows "+Fingers of Frost" by name.
- **Health and mana alerts** are drawn by the client from a threshold curve, so they work even
  though the addon never sees the numbers.
- **Enemy debuffs** (Fire Vulnerability stacks, whether a mob is really still frozen) are estimates
  from your own casts. A root broken early by damage is not detected.
- Forever does not include Blizzard's rotation assistant. If a later patch adds it, turn on
  "Prefer Blizzard's assistant when offered" in the options.

## Status

Spell IDs, ranks, cooldowns, durations, proc buffs, teleports and conjured items were checked
against the datamined tables for Forever build 1.60.1.70938 (wago.tools; re-checked in builds
71346 of 9 December and 71619 of 22 December 2026) and Wowhead's Forever
tooltips. The API usage was checked against Blizzard's published UI source for build 71619.
The priority lists follow the confirmed spell mechanics and, for Arcane, a damage model; they
were compared with the Method, Timesaver and MaxDPS guides (Icy Veins and Wowhead guides could
only be read as search snippets because those pages block automated access).

Changes are tested against a simulated game client (`sim/`), **not inside the game itself**. If
something looks off, run `/ce diag` once out of combat and once in combat: it lists
which spells were found in your spellbook, the detected spec, what the client is hiding, and
the stack counts it is currently reading.

Spells are matched by name from your spellbook, so new ranks are picked up automatically.

The default XP bar is hidden by default, which also hides the default reputation bar; untick
"Hide the default XP bar" and `/reload` to get it back.
