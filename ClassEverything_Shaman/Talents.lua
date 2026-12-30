-- Class Everything, Shaman: every talent and the builds of the talent guide.
-- Talents from the client tables (1.60.1.71619); builds and their order from the
-- guides of Method and MaxDPS, each checked point by point. Made by a script.
ClassEverything.TALENT_GUIDE = {
	trees = { { "Elemental", 0.4, 0.7, 1 }, { "Enhancement", 1, 0.65, 0.35 }, { "Restoration", 0.4, 0.9, 0.6 } },
	-- [spell] = { tree, row, column, ranks, the talent (or talents) it needs in full, name }
	talents = {
		[16039] = { 1, 1, 2, 5, nil, "Convection" },
		[16035] = { 1, 1, 3, 5, nil, "Concussion" },
		[30160] = { 1, 2, 1, 3, nil, "Elemental Devastation" },
		[16040] = { 1, 2, 2, 5, nil, "Reverberation" },
		[16578] = { 1, 2, 3, 3, nil, "Elemental Alacrity" },
		[16038] = { 1, 2, 4, 3, nil, "Call of Flame" },
		[16164] = { 1, 3, 1, 1, nil, "Elemental Focus" },
		[28996] = { 1, 3, 2, 3, nil, "Elemental Warding" },
		[16086] = { 1, 4, 1, 2, nil, "Trial by Fire" },
		[29062] = { 1, 4, 2, 3, nil, "Eye of the Storm" },
		[1222988] = { 1, 4, 4, 1, nil, "Earthbound" },
		[28999] = { 1, 5, 1, 2, nil, "Elemental Reach" },
		[16120] = { 1, 5, 2, 1, nil, "Call of Thunder" },
		[408438] = { 1, 5, 3, 3, 16578, "Lightning Overload" },
		[16089] = { 1, 6, 3, 5, 408438, "Elemental Fury" },
		[16166] = { 1, 7, 2, 1, 16120, "Lightning Mastery" },
		[16043] = { 2, 1, 1, 2, nil, "Earth's Grasp" },
		[16255] = { 2, 1, 2, 5, nil, "Thundering Strikes" },
		[17485] = { 2, 1, 3, 5, nil, "Ancestral Knowledge" },
		[16258] = { 2, 2, 1, 2, nil, "Guardian Totems" },
		[415140] = { 2, 2, 2, 3, nil, "Mental Dexterity" },
		[16261] = { 2, 2, 3, 3, nil, "Improved Lightning Shield" },
		[16266] = { 2, 3, 1, 3, nil, "Elemental Weapons" },
		[1223030] = { 2, 3, 3, 1, nil, "Shamanistic Focus" },
		[16254] = { 2, 3, 4, 3, nil, "Anticipation" },
		[16252] = { 2, 4, 1, 5, nil, "Toughness" },
		[16256] = { 2, 4, 2, 5, 415140, "Flurry" },
		[17364] = { 2, 4, 3, 1, nil, "Stormstrike" },
		[16262] = { 2, 4, 4, 2, nil, "Improved Ghost Wolf" },
		[16268] = { 2, 5, 1, 1, nil, "Spirit Weapons" },
		[30812] = { 2, 5, 2, 2, nil, "Mental Quickness" },
		[1223031] = { 2, 5, 3, 2, 17364, "Improved Stormstrike" },
		[408498] = { 2, 6, 3, 5, nil, "Maelstrom Weapon" },
		[425336] = { 2, 7, 2, 1, 30812, "Rage of the Farseer" },
		[16182] = { 3, 1, 2, 5, nil, "Improved Healing Wave" },
		[16179] = { 3, 1, 3, 5, nil, "Tidal Focus" },
		[1223033] = { 3, 2, 1, 3, nil, "Mindfulness" },
		[29187] = { 3, 2, 2, 3, nil, "Natural Grace" },
		[16173] = { 3, 2, 3, 5, nil, "Totemic Focus" },
		[16184] = { 3, 2, 4, 2, nil, "Improved Reincarnation" },
		[16176] = { 3, 3, 1, 3, nil, "Ancestral Healing" },
		[16181] = { 3, 3, 2, 3, nil, "Healing Focus" },
		[408510] = { 3, 3, 3, 1, nil, "Water Shield" },
		[16194] = { 3, 4, 1, 5, nil, "Tidal Mastery" },
		[16187] = { 3, 4, 2, 5, nil, "Restorative Totems" },
		[16190] = { 3, 4, 3, 1, nil, "Mana Tide Totem" },
		[29206] = { 3, 5, 2, 3, nil, "Healing Way" },
		[16188] = { 3, 5, 3, 1, nil, "Nature's Swiftness" },
		[16178] = { 3, 6, 3, 5, nil, "Purification" },
		[408521] = { 3, 7, 2, 1, 29206, "Riptide" },
	},
	-- { name, { talent, points, ... in the order to spend them }, src = whose, lv = a
	-- leveling build, upto = the level it ends at }
	builds = {
		{ "Enhancement: leveling", { 16255, 5, 415140, 3, 17485, 2, 1223030, 1, 16266, 3, 17485, 1, 17364, 1, 16262, 2, 16256, 2, 1223031, 2, 30812, 2, 16256, 1, 408498, 5, 425336, 1, 16256, 2, 16268, 1, 16035, 5, 30160, 3, 16039, 2, 16164, 1, 16039, 3, 16040, 1, 1222988, 1, 16086, 1 }, src = "Method", lv = true }, -- 17/34/0
		{ "Enhancement: raids", { 16255, 5, 415140, 3, 17485, 2, 1223030, 1, 16266, 3, 17485, 1, 17364, 1, 16256, 4, 1223031, 2, 16268, 1, 30812, 2, 408498, 5, 425336, 1, 16035, 5, 30160, 3, 16038, 2, 16164, 1, 16038, 1, 16040, 3, 16086, 2, 16256, 1, 17485, 2 }, src = "Method" }, -- 17/34/0
		{ "Enhancement: extra hit, mana", { 16255, 5, 415140, 3, 17485, 2, 1223030, 1, 16266, 3, 17485, 1, 17364, 1, 16256, 4, 1223031, 1, 16268, 1, 1223031, 1, 16179, 5, 1223033, 3, 30812, 2, 408498, 5, 425336, 1, 16256, 1, 16035, 5, 30160, 3, 16038, 2, 16164, 1 }, src = "Method" }, -- 11/32/8
		{ "Enhancement: MaxDPS", { 16255, 5, 415140, 3, 17485, 2, 1223030, 1, 16266, 3, 17485, 1, 17364, 1, 16256, 4, 30812, 2, 16256, 1, 17485, 2, 408498, 1, 1223031, 2, 408498, 2, 425336, 1, 16035, 5, 16040, 5, 16039, 5, 408498, 2, 30160, 3 }, src = "MaxDPS" }, -- 18/33/0
		{ "Elemental: one target", { 16035, 5, 16578, 3, 16038, 2, 16164, 1, 16038, 1, 16039, 3, 29062, 3, 16039, 2, 408438, 3, 16120, 1, 28999, 1, 16089, 5, 16166, 1, 16255, 5, 17485, 5, 1223030, 1, 16179, 5, 1223033, 3, 28999, 1 }, src = "Method" }, -- 32/11/8
		{ "Elemental: Fire Nova", { 16035, 5, 16578, 3, 16038, 2, 16164, 1, 16038, 1, 16039, 3, 16086, 2, 29062, 3, 408438, 3, 16120, 1, 16039, 1, 16089, 5, 16166, 1, 17485, 5, 16255, 5, 1223030, 1, 16179, 5, 1223033, 3, 16039, 1 }, src = "Method" }, -- 32/11/8
		{ "Restoration", { 16179, 5, 1223033, 3, 16173, 2, 408510, 1, 16176, 3, 16173, 1, 16190, 1, 16187, 4, 29206, 3, 16188, 1, 16187, 1, 16178, 5, 408521, 1, 16182, 5, 16173, 2, 16194, 5, 17485, 5, 16181, 3 }, src = "Method" }, -- 0/5/46
		{ "Restoration: MaxDPS", { 16179, 5, 1223033, 3, 16182, 2, 408510, 1, 16182, 3, 16181, 1, 16190, 1, 16194, 4, 29206, 3, 16194, 1, 16188, 1, 16178, 5, 408521, 1, 17485, 3, 16255, 4, 17485, 2, 16255, 1, 16181, 2, 16187, 5, 16176, 3 }, src = "MaxDPS" }, -- 0/10/41
	},
}
