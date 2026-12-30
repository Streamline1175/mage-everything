-- Class Everything, Hunter: every talent and the builds of the talent guide.
-- Talents from the client tables (1.60.1.71619); builds and their order from the
-- guides of Method and MaxDPS, each checked point by point. Made by a script.
ClassEverything.TALENT_GUIDE = {
	trees = { { "Beast Mastery", 1, 0.65, 0.35 }, { "Marksmanship", 0.67, 0.83, 0.45 }, { "Survival", 0.4, 0.8, 0.65 } },
	-- [spell] = { tree, row, column, ranks, the talent (or talents) it needs in full, name }
	talents = {
		[19552] = { 1, 1, 2, 5, nil, "Deadly Aspects" },
		[19583] = { 1, 1, 3, 5, nil, "Endurance Training" },
		[1223755] = { 1, 2, 1, 2, nil, "Focused Fire" },
		[19549] = { 1, 2, 2, 3, nil, "Improved Aspect of the Monkey" },
		[24443] = { 1, 2, 3, 2, nil, "Improved Revive Pet" },
		[19559] = { 1, 3, 1, 2, nil, "Pathfinding" },
		[19596] = { 1, 3, 2, 1, nil, "Bestial Swiftness" },
		[19616] = { 1, 3, 3, 5, nil, "Unleashed Fury" },
		[19572] = { 1, 4, 1, 2, nil, "Improved Mend Pet" },
		[19598] = { 1, 4, 3, 5, nil, "Ferocity" },
		[1293241] = { 1, 4, 4, 1, nil, "Summon Hawk" },
		[19578] = { 1, 5, 1, 2, nil, "Spirit Bond" },
		[19577] = { 1, 5, 2, 1, 19596, "Intimidation" },
		[19590] = { 1, 5, 4, 2, nil, "Bestial Discipline" },
		[19621] = { 1, 6, 3, 5, 19598, "Frenzy" },
		[19574] = { 1, 7, 2, 1, { 19577, 19577 }, "Bestial Wrath" },
		[19498] = { 2, 1, 1, 3, nil, "Hawk Eye" },
		[19407] = { 2, 1, 2, 5, nil, "Improved Concussive Shot" },
		[19426] = { 2, 1, 3, 5, nil, "Lethal Attacks" },
		[1310661] = { 2, 2, 1, 3, nil, "Improved Stings" },
		[19416] = { 2, 2, 2, 5, nil, "Efficiency" },
		[1223984] = { 2, 2, 3, 5, nil, "Careful Aim" },
		[415405] = { 2, 3, 1, 2, nil, "Rapid Killing" },
		[19454] = { 2, 3, 2, 5, nil, "Improved Arcane Shot" },
		[415370] = { 2, 3, 4, 1, nil, "Lone Wolf" },
		[1299346] = { 2, 4, 2, 1, nil, "Trueshot Aura" },
		[19485] = { 2, 4, 3, 5, 1223984, "Mortal Shots" },
		[1223987] = { 2, 5, 1, 2, 415405, "Rapid Recuperation" },
		[19461] = { 2, 5, 3, 3, nil, "Barrage" },
		[19503] = { 2, 5, 4, 1, nil, "Scatter Shot" },
		[19507] = { 2, 6, 3, 5, nil, "Ranged Weapon Specialization" },
		[1310687] = { 2, 7, 2, 1, 1299346, "Sniper Shot" },
		[24293] = { 3, 1, 2, 5, nil, "Improved Tracking" },
		[19295] = { 3, 1, 3, 5, nil, "Deflection" },
		[19184] = { 3, 2, 1, 5, nil, "Entrapment" },
		[19159] = { 3, 2, 2, 2, nil, "Savage Strikes" },
		[19255] = { 3, 2, 3, 5, nil, "Survivalist" },
		[19228] = { 3, 2, 4, 3, nil, "Improved Wing Clip" },
		[19239] = { 3, 3, 1, 2, nil, "Clever Traps" },
		[19290] = { 3, 3, 2, 3, nil, "Surefooted" },
		[19263] = { 3, 3, 3, 1, nil, "Deterrence" },
		[19376] = { 3, 4, 1, 2, nil, "Survival Tactics" },
		[1310627] = { 3, 4, 2, 5, nil, "Predator's Edge" },
		[19306] = { 3, 4, 3, 1, 19263, "Counterattack" },
		[440529] = { 3, 5, 1, 2, nil, "Resourcefulness" },
		[1310532] = { 3, 5, 2, 2, nil, "Expose Prey" },
		[1310496] = { 3, 5, 3, 2, nil, "Survivalist's Discipline" },
		[1317257] = { 3, 5, 4, 1, nil, "Strider Kick" },
		[19168] = { 3, 6, 3, 5, nil, "Lightning Reflexes" },
		[1310533] = { 3, 7, 2, 1, 1310532, "Lacerating Strikes" },
	},
	-- { name, { talent, points, ... in the order to spend them }, src = whose, lv = a
	-- leveling build, upto = the level it ends at }
	builds = {
		{ "Beast Mastery: leveling", { 19552, 5, 1223755, 2, 24443, 2, 19583, 1, 19559, 2, 19616, 3, 1293241, 1, 19596, 1, 19616, 1, 19598, 2, 19577, 1, 19590, 2, 19598, 3, 19621, 4, 19574, 1, 19426, 5, 1223984, 5, 415405, 2, 19416, 3, 1299346, 1, 19485, 4 }, src = "Method", lv = true }, -- 31/20/0
		{ "Beast Mastery", { 19552, 5, 1223755, 2, 24443, 2, 19583, 1, 19596, 1, 19616, 4, 1293241, 1, 19616, 1, 19598, 3, 19577, 1, 19598, 2, 19590, 2, 19621, 5, 19574, 1, 19426, 5, 1223984, 5, 19498, 3, 415405, 2, 1299346, 1, 19485, 4 }, src = "Method" }, -- 31/20/0
		{ "Beast Mastery: MaxDPS", { 19552, 5, 1223755, 2, 19549, 3, 19616, 5, 19598, 5, 19596, 1, 19590, 2, 19577, 1, 1293241, 1, 19621, 5, 19574, 1, 19426, 5, 1223984, 5, 19454, 5, 19416, 5 }, src = "MaxDPS" }, -- 31/20/0
		{ "Marksmanship: Lone Wolf", { 19426, 5, 1223984, 5, 415370, 1, 19498, 3, 415405, 1, 1299346, 1, 415405, 1, 19485, 5, 1223987, 2, 19461, 1, 19507, 5, 1310687, 1, 19461, 2, 19552, 5, 24293, 5, 19184, 5, 19290, 3 }, src = "Method" }, -- 5/33/13
		{ "Marksmanship: with a pet", { 19426, 5, 1223984, 5, 19498, 3, 415405, 2, 1299346, 1, 19485, 5, 19461, 3, 1223987, 1, 19507, 5, 1310687, 1, 1223987, 1, 19552, 5, 1223755, 2, 24443, 2, 19583, 1, 19616, 5, 19596, 1, 19416, 3 }, src = "Method" }, -- 16/35/0
		{ "Marksmanship: MaxDPS", { 19426, 5, 1223984, 5, 415370, 1, 1310661, 3, 19454, 1, 1299346, 1, 19454, 4, 19461, 3, 19485, 2, 19507, 5, 1310687, 1, 19416, 5, 19485, 3, 19552, 5, 415405, 2, 1223987, 2, 19498, 3 }, src = "MaxDPS" }, -- 5/46/0
		{ "Survival: shots and melee", { 24293, 5, 19159, 2, 19255, 3, 19263, 1, 19290, 3, 19239, 1, 1310627, 5, 1317257, 1, 1310532, 2, 440529, 2, 19426, 5, 1223984, 5, 19552, 5, 1223755, 2, 24443, 2, 19583, 1, 19616, 5, 19239, 1 }, src = "Method" }, -- 15/10/26
		{ "Survival: melee", { 24293, 5, 19159, 2, 19295, 3, 19263, 1, 19290, 3, 19295, 1, 19306, 1, 1310627, 4, 1317257, 1, 1310532, 2, 440529, 2, 19552, 5, 1223755, 2, 24443, 2, 19583, 1, 19616, 5, 1293241, 1, 19426, 5, 1223984, 5 }, src = "Method" }, -- 16/10/25
		{ "Survival: MaxDPS", { 24293, 5, 19159, 2, 19255, 3, 19290, 3, 19255, 2, 1310627, 5, 1317257, 1, 1310532, 2, 440529, 2, 19168, 5, 1310533, 1, 19426, 5, 19552, 5, 1310661, 3, 1223984, 2, 1223755, 2, 1223984, 3 }, src = "MaxDPS" }, -- 7/13/31
	},
}
