-- Class Everything, Warlock: every talent and the builds of the talent guide.
-- Talents from the client tables (1.60.1.71619); builds and their order from the
-- guides of Method and MaxDPS, each checked point by point. Made by a script.
ClassEverything.TALENT_GUIDE = {
	trees = { { "Affliction", 0.55, 0.85, 0.45 }, { "Demonology", 0.75, 0.55, 1 }, { "Destruction", 1, 0.5, 0.3 } },
	-- [spell] = { tree, row, column, ranks, the talent (or talents) it needs in full, name }
	talents = {
		[18182] = { 1, 1, 1, 2, nil, "Improved Life Tap" },
		[18174] = { 1, 1, 2, 5, nil, "Suppression" },
		[17810] = { 1, 1, 3, 5, nil, "Improved Corruption" },
		[18218] = { 1, 2, 1, 2, nil, "Grim Reach" },
		[437032] = { 1, 2, 2, 2, nil, "Soul Harvest" },
		[403511] = { 1, 2, 3, 3, nil, "Improved Drains" },
		[18827] = { 1, 3, 1, 2, nil, "Improved Bane of Agony" },
		[17783] = { 1, 3, 2, 3, nil, "Fel Concentration" },
		[18288] = { 1, 3, 3, 1, nil, "Amplify Curse" },
		[427712] = { 1, 3, 4, 3, nil, "Pandemic" },
		[1310949] = { 1, 4, 1, 5, nil, "Malevolence" },
		[18094] = { 1, 4, 2, 2, nil, "Nightfall" },
		[18223] = { 1, 4, 3, 1, 18288, "Curse of Exhaustion" },
		[18265] = { 1, 5, 2, 1, nil, "Siphon Life" },
		[17804] = { 1, 5, 3, 3, nil, "Soul Siphon" },
		[18271] = { 1, 6, 3, 5, nil, "Shadow Mastery" },
		[1316697] = { 1, 7, 2, 1, 18265, "Wrack" },
		[18703] = { 2, 1, 1, 2, nil, "Improved Health Funnel" },
		[18694] = { 2, 1, 2, 3, nil, "Improved Imp" },
		[18697] = { 2, 1, 3, 5, nil, "Demonic Embrace" },
		[18769] = { 2, 1, 4, 5, nil, "Unholy Power" },
		[1235316] = { 2, 2, 1, 2, nil, "Demonic Aegis" },
		[18705] = { 2, 2, 2, 3, nil, "Improved Voidwalker" },
		[18731] = { 2, 2, 3, 3, nil, "Fel Vitality" },
		[1225214] = { 2, 2, 4, 2, nil, "Demonic Energies" },
		[18754] = { 2, 3, 1, 3, nil, "Improved Sayaad" },
		[18788] = { 2, 3, 2, 1, nil, "Demonic Sacrifice" },
		[18709] = { 2, 3, 3, 2, nil, "Master Summoner" },
		[440870] = { 2, 4, 1, 2, nil, "Decimation" },
		[18708] = { 2, 4, 3, 1, 18709, "Fel Domination" },
		[1293695] = { 2, 4, 4, 3, nil, "Demonic Brand" },
		[1225217] = { 2, 5, 1, 3, nil, "Improved Felhunter" },
		[19028] = { 2, 5, 2, 1, 18788, "Soul Link" },
		[412732] = { 2, 5, 3, 3, nil, "Demonic Knowledge" },
		[23785] = { 2, 6, 3, 5, nil, "Master Demonologist" },
		[425464] = { 2, 7, 2, 1, 19028, "Demonic Pact" },
		[17917] = { 3, 1, 1, 2, nil, "Destructive Reach" },
		[17793] = { 3, 1, 2, 5, nil, "Improved Shadow Bolt" },
		[17788] = { 3, 1, 3, 5, nil, "Bane" },
		[1225220] = { 3, 2, 1, 5, nil, "Molten Skin" },
		[17778] = { 3, 2, 2, 3, nil, "Cataclysm" },
		[18119] = { 3, 2, 3, 5, nil, "Aftermath" },
		[17959] = { 3, 3, 2, 5, nil, "Ruin" },
		[17877] = { 3, 3, 3, 1, nil, "Shadowburn" },
		[18135] = { 3, 4, 1, 3, nil, "Intensity" },
		[17927] = { 3, 4, 2, 3, nil, "Agonizing Flames" },
		[1293817] = { 3, 4, 3, 1, nil, "Conflagrate" },
		[18073] = { 3, 5, 1, 2, 18135, "Pyroclasm" },
		[1225228] = { 3, 5, 2, 1, nil, "Bane of Havoc" },
		[412751] = { 3, 5, 3, 3, 1293817, "Fire and Brimstone" },
		[426316] = { 3, 6, 3, 5, nil, "Shadow and Flame" },
		[412758] = { 3, 7, 2, 1, 1225228, "Incinerate" },
	},
	-- { name, { talent, points, ... in the order to spend them }, src = whose, lv = a
	-- leveling build, upto = the level it ends at }
	builds = {
		{ "Affliction: leveling", { 18174, 4, 17810, 5, 18182, 1, 427712, 3, 17783, 3, 18094, 2, 1310949, 2, 17804, 3, 1310949, 2, 18271, 5, 1310949, 1, 18265, 1, 18182, 1, 403511, 3, 18769, 5, 1225214, 2, 18731, 3, 18827, 2, 18218, 2, 18174, 1 }, src = "Method", lv = true }, -- 41/10/0
		{ "Demonology: leveling", { 18174, 4, 18769, 5, 1225214, 2, 18731, 3, 18709, 2, 18697, 2, 18788, 1, 18708, 1, 1293695, 3, 440870, 2, 412732, 3, 19028, 1, 23785, 5, 425464, 1, 17810, 5, 18174, 1, 427712, 3, 18827, 2, 1310949, 5 }, src = "Method", lv = true }, -- 20/31/0
		{ "Destruction: leveling", { 18174, 4, 17788, 5, 18119, 5, 17877, 1, 17959, 4, 1293817, 1, 17959, 1, 17927, 3, 412751, 3, 1225228, 1, 17778, 1, 426316, 5, 412758, 1, 17778, 2, 17810, 5, 18174, 1, 18182, 2, 18769, 5, 1225214, 1 }, src = "Method", lv = true }, -- 12/6/33
		{ "Affliction: Wrack", { 17810, 5, 18174, 5, 18182, 2, 427712, 3, 18288, 1, 18827, 2, 1310949, 2, 18094, 2, 1310949, 3, 18271, 5, 18265, 1, 1316697, 1, 18697, 5, 18731, 3, 1235316, 2, 18788, 1, 17793, 5, 17804, 3 }, src = "Method" }, -- 35/11/5
		{ "Affliction: Ruin", { 18174, 4, 17810, 3, 18174, 1, 18182, 2, 18827, 2, 427712, 3, 18288, 1, 1310949, 5, 18265, 1, 18094, 2, 17810, 1, 18271, 5, 17793, 5, 17788, 5, 17778, 2, 17959, 5, 17927, 3, 17810, 1 }, src = "Method" }, -- 31/0/20
		{ "Affliction: MaxDPS", { 17810, 5, 18174, 5, 427712, 3, 18827, 2, 1310949, 5, 18265, 1, 18094, 2, 17804, 3, 18271, 4, 1316697, 1, 18271, 1, 18182, 2, 403511, 3, 18697, 5, 18731, 3, 437032, 2, 17783, 3, 18218, 1 }, src = "MaxDPS" }, -- 43/8/0
		{ "Demonology: fire", { 18694, 3, 18769, 5, 18731, 3, 18788, 1, 18709, 2, 1225214, 1, 440870, 2, 1293695, 3, 412732, 3, 19028, 1, 18708, 1, 23785, 5, 425464, 1, 17788, 5, 18119, 5, 17959, 5, 17927, 3, 18174, 2 }, src = "Method" }, -- 2/31/18
		{ "Demonology: Execute", { 18694, 3, 18769, 5, 18731, 3, 18788, 1, 18709, 2, 1225214, 1, 440870, 2, 1293695, 3, 412732, 3, 19028, 1, 18708, 1, 23785, 5, 425464, 1, 17793, 4, 17788, 5, 17778, 2, 17959, 5, 17927, 3, 17793, 1 }, src = "Method" }, -- 0/31/20
		{ "Demonology: MaxDPS", { 18697, 5, 18731, 3, 1225214, 2, 18788, 1, 18709, 2, 18754, 2, 1293695, 3, 440870, 2, 412732, 3, 19028, 1, 1225217, 1, 23785, 5, 425464, 1, 17788, 5, 17778, 3, 17793, 5, 17959, 2, 17927, 2, 17959, 3 }, src = "MaxDPS" }, -- 0/31/20
		{ "Destruction", { 17788, 5, 18119, 5, 17778, 3, 17959, 5, 18174, 5, 17810, 5, 18827, 2, 427712, 3, 1293817, 1, 17877, 1, 17927, 3, 1225228, 1, 412751, 3, 426316, 5, 412758, 1, 18182, 2, 18288, 1 }, src = "Method" }, -- 18/0/33
		{ "Destruction: MaxDPS", { 17788, 5, 17793, 5, 17959, 5, 1293817, 1, 17927, 3, 18135, 1, 412751, 3, 1225228, 1, 17877, 1, 426316, 5, 412758, 1, 18174, 5, 17778, 3, 17810, 5, 18119, 5, 18182, 2 }, src = "MaxDPS" }, -- 12/0/39
	},
}
