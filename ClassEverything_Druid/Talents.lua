-- Class Everything, Druid: every talent and the builds of the talent guide.
-- Talents from the client tables (1.60.1.71619); builds and their order from the
-- guides of Method and MaxDPS, each checked point by point. Made by a script.
ClassEverything.TALENT_GUIDE = {
	trees = { { "Balance", 0.6, 0.65, 1 }, { "Feral Combat", 1, 0.6, 0.25 }, { "Restoration", 0.4, 0.9, 0.5 } },
	-- [spell] = { tree, row, column, ranks, the talent (or talents) it needs in full, name }
	talents = {
		[16814] = { 1, 1, 2, 5, nil, "Improved Wrath" },
		[1223081] = { 1, 1, 3, 5, nil, "Genesis" },
		[16845] = { 1, 2, 1, 3, nil, "Moonglow" },
		[16821] = { 1, 2, 2, 2, nil, "Improved Moonfire" },
		[1223082] = { 1, 2, 3, 2, nil, "Nature's Majesty" },
		[16819] = { 1, 2, 4, 2, nil, "Nature's Reach" },
		[16918] = { 1, 3, 1, 3, nil, "Improved Entangling Roots" },
		[1223083] = { 1, 3, 3, 1, { 1223082, 1223082 }, "Nature's Splendor" },
		[5570] = { 1, 4, 1, 1, nil, "Insect Swarm" },
		[16909] = { 1, 4, 2, 5, 16821, "Vengeance" },
		[16850] = { 1, 4, 3, 2, nil, "Improved Starfire" },
		[17245] = { 1, 5, 1, 2, nil, "Overgrowth" },
		[16880] = { 1, 5, 2, 1, nil, "Nature's Grace" },
		[408248] = { 1, 5, 3, 3, nil, "Eclipse" },
		[408258] = { 1, 6, 2, 5, nil, "Dreamstate" },
		[24858] = { 1, 7, 2, 1, nil, "Moonkin Form" },
		[16934] = { 2, 1, 2, 5, nil, "Ferocity" },
		[17056] = { 2, 1, 3, 5, nil, "Furor" },
		[17002] = { 2, 2, 1, 2, nil, "Feral Swiftness" },
		[16947] = { 2, 2, 2, 3, nil, "Feral Instinct" },
		[16940] = { 2, 2, 3, 2, nil, "Brutal Impact" },
		[16929] = { 2, 2, 4, 3, nil, "Thick Hide" },
		[16966] = { 2, 3, 1, 3, nil, "Shredding Attacks" },
		[16998] = { 2, 3, 2, 2, nil, "Savage Fury" },
		[1238122] = { 2, 3, 3, 1, nil, "Feral Charge" },
		[16942] = { 2, 3, 4, 2, nil, "Sharpened Claws" },
		[16972] = { 2, 4, 1, 3, nil, "Predatory Strikes" },
		[1328617] = { 2, 4, 2, 1, 16998, "Lacerate" },
		[1328613] = { 2, 4, 3, 1, nil, "Predatory Discipline" },
		[16958] = { 2, 4, 4, 2, 16942, "Blood Frenzy" },
		[17007] = { 2, 5, 2, 1, nil, "Leader of the Pack" },
		[1223242] = { 2, 5, 4, 2, nil, "Natural Instinct" },
		[1223246] = { 2, 6, 1, 5, 16972, "Rend and Tear" },
		[417051] = { 2, 6, 4, 5, nil, "Natural Reaction" },
		[407995] = { 2, 7, 2, 1, 17007, "Primal Bite" },
		[1322605] = { 2, 7, 3, 1, 1328613, "Shifting Power" },
		[17063] = { 3, 1, 2, 5, nil, "Nature's Focus" },
		[17003] = { 3, 1, 3, 5, nil, "Heart of the Wild" },
		[17069] = { 3, 2, 1, 5, nil, "Naturalist" },
		[17106] = { 3, 2, 2, 3, nil, "Reflection" },
		[16833] = { 3, 2, 3, 3, nil, "Natural Shapeshifter" },
		[17118] = { 3, 3, 2, 3, nil, "Subtlety" },
		[17104] = { 3, 3, 3, 5, nil, "Gift of Nature" },
		[1328621] = { 3, 3, 4, 1, nil, "Bloom" },
		[24968] = { 3, 4, 2, 5, nil, "Tranquil Spirit" },
		[17111] = { 3, 4, 3, 3, nil, "Improved Rejuvenation" },
		[18562] = { 3, 4, 4, 1, nil, "Swiftmend" },
		[17116] = { 3, 5, 1, 1, 17069, "Nature's Swiftness" },
		[1309631] = { 3, 5, 2, 3, nil, "Living Spirit" },
		[17123] = { 3, 5, 4, 2, nil, "Improved Tranquility" },
		[17074] = { 3, 6, 3, 5, 17111, "Improved Regrowth" },
		[408120] = { 3, 7, 2, 1, 1309631, "Wild Growth" },
	},
	-- { name, { talent, points, ... in the order to spend them }, src = whose, lv = a
	-- leveling build, upto = the level it ends at }
	builds = {
		{ "Feral: leveling as a cat", { 16934, 5, 17056, 3, 17002, 2, 16942, 2, 16998, 2, 1238122, 1, 16958, 2, 16972, 3, 17007, 1, 1328613, 1, 1223242, 2, 17056, 1, 1223246, 5, 1322605, 1, 17056, 1, 1223081, 5, 16819, 2, 1223082, 2, 17003, 5, 17069, 5 }, src = "Method", lv = true }, -- 9/32/10
		{ "Feral: leveling, cat and bear", { 16934, 5, 16929, 3, 16947, 3, 17002, 2, 1238122, 1, 16998, 2, 16942, 2, 1328617, 1, 1328613, 1, 17007, 1, 1223242, 2, 16972, 3, 1223246, 4, 407995, 1, 1322605, 1, 1223246, 1, 417051, 4, 17003, 5, 1223081, 5, 1223082, 2, 16819, 2 }, src = "Method", lv = true }, -- 9/37/5
		{ "Feral cat: raids", { 16934, 5, 17056, 3, 17002, 2, 16966, 3, 16998, 2, 1238122, 1, 16942, 2, 16972, 3, 1328613, 1, 16958, 2, 1223242, 2, 17007, 1, 1223246, 4, 1322605, 1, 17003, 5, 1223081, 5, 1223082, 2, 16819, 2, 17069, 5 }, src = "Method" }, -- 9/32/10
		{ "Feral cat with a bear", { 16934, 5, 17002, 2, 16947, 3, 16998, 2, 1238122, 1, 16942, 2, 1328617, 1, 16972, 3, 1328613, 1, 17007, 1, 1223242, 2, 16929, 2, 1223246, 4, 16929, 1, 407995, 1, 1322605, 1, 17003, 5, 17069, 5, 1223081, 5, 1223082, 2, 16819, 2 }, src = "Method" }, -- 9/32/10
		{ "Feral bear: tank", { 17003, 5, 17069, 5, 16934, 5, 17002, 2, 16947, 3, 16929, 3, 16942, 2, 1238122, 1, 16998, 2, 16966, 3, 16972, 3, 1328617, 1, 1328613, 1, 1223242, 2, 17007, 1, 1223246, 5, 407995, 1, 1322605, 1, 417051, 5 }, src = "Method" }, -- 0/41/10
		{ "Balance: leveling", { 16814, 5, 16845, 3, 16819, 2, 1223082, 2, 1223083, 1, 16821, 2, 5570, 1, 16850, 2, 16909, 2, 16880, 1, 408248, 3, 16909, 3, 1223081, 3, 24858, 1, 17063, 5, 17106, 3, 16918, 3, 17069, 5, 1223081, 2, 17245, 2 }, src = "Method", lv = true }, -- 38/0/13
		{ "Balance: MaxDPS", { 16814, 5, 16819, 2, 16845, 3, 16821, 2, 1223082, 2, 1223083, 1, 5570, 1, 16909, 5, 408248, 3, 16880, 1, 1223081, 5, 24858, 1, 17003, 5, 17069, 5, 17106, 3, 408258, 5, 17118, 2 }, src = "MaxDPS" }, -- 36/0/15
		{ "Restoration", { 1223081, 5, 1223082, 2, 16845, 3, 1223083, 1, 17063, 5, 17003, 5, 17069, 5, 17106, 3, 17104, 5, 1328621, 1, 17111, 3, 18562, 1, 1309631, 3, 17116, 1, 17123, 2, 17074, 5, 408120, 1 }, src = "Method" }, -- 11/0/40
		{ "Restoration: MaxDPS", { 17003, 5, 17069, 5, 1328621, 1, 17104, 5, 17106, 3, 17111, 3, 18562, 1, 1309631, 3, 17116, 1, 17074, 5, 408120, 1, 1223081, 5, 1223082, 2, 16845, 3, 24968, 5, 17063, 3 }, src = "MaxDPS" }, -- 10/0/41
	},
}
