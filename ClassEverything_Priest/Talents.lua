-- Class Everything, Priest: every talent and the builds of the talent guide.
-- Talents from the client tables (1.60.1.71619); builds and their order from the
-- guides of Method and MaxDPS, each checked point by point. Made by a script.
ClassEverything.TALENT_GUIDE = {
	trees = { { "Discipline", 0.95, 0.9, 0.7 }, { "Holy", 0.75, 0.88, 1 }, { "Shadow", 0.7, 0.5, 1 } },
	-- [spell] = { tree, row, column, ranks, the talent (or talents) it needs in full, name }
	talents = {
		[1309969] = { 1, 1, 1, 5, nil, "Power in Light" },
		[14524] = { 1, 1, 2, 2, nil, "Wand Specialization" },
		[1225132] = { 1, 1, 3, 5, nil, "Twin Disciplines" },
		[14523] = { 1, 2, 1, 3, nil, "Silent Resolve" },
		[1309957] = { 1, 2, 2, 3, nil, "Holy Precision" },
		[18551] = { 1, 2, 3, 5, nil, "Mental Strength" },
		[14531] = { 1, 2, 4, 2, nil, "Martyrdom" },
		[14520] = { 1, 3, 1, 3, nil, "Mental Agility" },
		[14751] = { 1, 3, 2, 1, nil, "Inner Focus" },
		[14748] = { 1, 3, 3, 3, nil, "Improved Power Word: Shield" },
		[14521] = { 1, 3, 4, 3, nil, "Meditation" },
		[14747] = { 1, 4, 1, 3, nil, "Improved Inner Fire" },
		[14750] = { 1, 4, 2, 2, nil, "Improved Mana Burn" },
		[402000] = { 1, 4, 3, 1, 14748, "Soul Warding" },
		[402174] = { 1, 5, 2, 1, nil, "Penance" },
		[425280] = { 1, 5, 3, 5, 402000, "Renewed Hope" },
		[431622] = { 1, 6, 3, 3, nil, "Divine Aegis" },
		[10060] = { 1, 7, 2, 1, 402174, "Power Infusion" },
		[14913] = { 2, 1, 1, 3, nil, "Twilight Focus" },
		[14908] = { 2, 1, 2, 3, nil, "Improved Renew" },
		[14889] = { 2, 1, 3, 5, nil, "Holy Specialization" },
		[27900] = { 2, 2, 2, 5, nil, "Spell Warding" },
		[18530] = { 2, 2, 3, 5, nil, "Divine Fury" },
		[15237] = { 2, 3, 1, 1, nil, "Holy Nova" },
		[27811] = { 2, 3, 2, 3, nil, "Blessed Recovery" },
		[14892] = { 2, 3, 4, 3, nil, "Inspiration" },
		[27789] = { 2, 4, 1, 2, nil, "Holy Reach" },
		[14912] = { 2, 4, 2, 3, nil, "Improved Healing" },
		[14909] = { 2, 4, 3, 2, 18530, "Searing Light" },
		[1328569] = { 2, 4, 4, 1, nil, "Holy Binding" },
		[1317006] = { 2, 5, 1, 2, nil, "Litany of Light" },
		[20711] = { 2, 5, 2, 1, nil, "Spirit of Redemption" },
		[14901] = { 2, 5, 3, 5, nil, "Spiritual Guidance" },
		[14898] = { 2, 6, 3, 3, nil, "Spiritual Healing" },
		[401859] = { 2, 7, 2, 1, 20711, "Prayer of Mending" },
		[15260] = { 3, 1, 1, 5, nil, "Shadow Focus" },
		[15326] = { 3, 1, 2, 5, nil, "Blackout" },
		[15270] = { 3, 1, 3, 5, nil, "Spirit Tap" },
		[15273] = { 3, 2, 1, 5, nil, "Improved Mind Blast" },
		[15275] = { 3, 2, 3, 2, nil, "Improved Shadow Word: Pain" },
		[17322] = { 3, 2, 4, 2, nil, "Shadow Reach" },
		[15392] = { 3, 3, 2, 2, 15326, "Improved Psychic Scream" },
		[15407] = { 3, 3, 3, 1, nil, "Mind Flay" },
		[1225139] = { 3, 3, 4, 2, 15407, "Improved Mind Flay" },
		[1326159] = { 3, 4, 1, 5, nil, "Dark Inspiration" },
		[15286] = { 3, 4, 2, 1, nil, "Vampiric Embrace" },
		[15257] = { 3, 4, 3, 3, nil, "Shadow Weaving" },
		[15487] = { 3, 5, 1, 1, nil, "Silence" },
		[1309950] = { 3, 5, 3, 2, nil, "Devouring Contagion" },
		[1310076] = { 3, 6, 1, 2, nil, "Early Demise" },
		[15259] = { 3, 6, 3, 5, nil, "Darkness" },
		[15473] = { 3, 7, 2, 1, 15286, "Shadowform" },
	},
	-- { name, { talent, points, ... in the order to spend them }, src = whose, lv = a
	-- leveling build, upto = the level it ends at }
	builds = {
		{ "Leveling to 39", { 14524, 2, 15270, 5, 15275, 2, 1225132, 5, 14531, 2, 18551, 1, 14751, 1, 14521, 3, 14520, 2, 14747, 3, 14748, 1, 402174, 1, 14748, 2 }, src = "Method", lv = true, upto = 39, done = "At level 40 the guide respecs to Shadow: pick 'Shadow: leveling from 40' then." }, -- 23/0/7
		{ "Shadow: leveling from 40", { 15270, 5, 15275, 2, 15273, 3, 15407, 1, 1225139, 2, 15273, 1, 15260, 1, 15257, 3, 15286, 1, 1326159, 1, 1309950, 2, 15487, 1, 1326159, 2, 15259, 5, 15473, 1, 1225132, 5, 14531, 2, 18551, 3, 14521, 3, 14751, 1, 1326159, 2, 15260, 4 }, src = "Method", lv = true }, -- 14/0/37
		{ "Shadow", { 15260, 5, 15275, 2, 17322, 1, 15273, 4, 15407, 1, 1225139, 2, 15257, 3, 15286, 1, 1326159, 5, 1309950, 2, 15259, 5, 15473, 1, 1310076, 2, 1225132, 5, 18551, 5, 14751, 1, 14521, 3, 14523, 3 }, src = "Method" }, -- 17/0/34
		{ "Shadow: MaxDPS", { 15270, 5, 15275, 2, 15260, 3, 15407, 1, 1225139, 2, 15260, 2, 15257, 3, 15286, 1, 15273, 1, 1309950, 2, 15273, 2, 1326159, 1, 15259, 5, 15473, 1, 15273, 2, 1225132, 5, 18551, 5, 14521, 3, 1326159, 2, 14520, 3 }, src = "MaxDPS" }, -- 16/0/35
		{ "Discipline: raids", { 1225132, 5, 18551, 5, 14751, 1, 14748, 3, 14521, 3, 14520, 3, 402000, 1, 402174, 1, 425280, 5, 431622, 3, 10060, 1, 14889, 5, 18530, 5, 14892, 3, 14908, 3, 14912, 3, 1328569, 1 }, src = "Method" }, -- 31/20/0
		{ "Discipline / Holy: Litany", { 1225132, 5, 18551, 5, 14751, 1, 14748, 3, 14521, 3, 14520, 2, 402000, 1, 402174, 1, 425280, 5, 431622, 3, 14889, 5, 18530, 5, 14892, 3, 15237, 1, 14908, 2, 14912, 3, 1328569, 1, 1317006, 2 }, src = "Method" }, -- 29/22/0
		{ "Discipline: Smite and Penance", { 1225132, 5, 18551, 5, 14751, 1, 14748, 3, 14521, 3, 14520, 2, 1309957, 3, 402000, 1, 402174, 1, 425280, 5, 431622, 3, 10060, 1, 14889, 5, 18530, 5, 14892, 3, 15237, 1, 14913, 1, 14909, 2, 1328569, 1 }, src = "Method" }, -- 33/18/0
		{ "Holy: raids", { 14908, 3, 14889, 5, 18530, 5, 15237, 1, 14892, 3, 27789, 2, 14912, 3, 1328569, 1, 1317006, 2, 20711, 1, 14901, 5, 14898, 3, 401859, 1, 1225132, 5, 14523, 3, 18551, 4, 14751, 1, 14521, 3 }, src = "Method" }, -- 16/35/0
		{ "Holy / Discipline: Penance", { 1225132, 5, 14523, 3, 18551, 3, 14520, 1, 14751, 1, 14748, 3, 14521, 3, 402000, 1, 402174, 1, 14908, 3, 14889, 5, 18530, 5, 14913, 2, 15237, 1, 14892, 3, 14912, 3, 1328569, 1, 1317006, 2, 14901, 5 }, src = "Method" }, -- 21/30/0
		{ "Holy: MaxDPS", { 14889, 5, 18530, 5, 14892, 3, 14908, 3, 15237, 1, 14912, 3, 1328569, 1, 14901, 5, 20711, 1, 14898, 3, 401859, 1, 1225132, 5, 18551, 5, 14521, 3, 14520, 3, 14751, 1, 14747, 3 }, src = "MaxDPS" }, -- 20/31/0
	},
}
