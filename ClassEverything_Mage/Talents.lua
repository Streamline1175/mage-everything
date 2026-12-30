-- Class Everything, Mage: every talent (1.60.1 client data) and the builds of
-- the talent guide, from Method's guides for this version.
ClassEverything.TALENT_GUIDE = {
	trees = { { "Arcane", 0.41, 0.8, 0.94 }, { "Fire", 1, 0.5, 0.25 }, { "Frost", 0.5, 0.75, 1 } },
	-- [spell] = { tree, row, column, ranks, the talent it needs in full, name }
	talents = {
		[6057] = { 1, 1, 1, 2, nil, "Wand Specialization" },
		[11237] = { 1, 1, 2, 5, nil, "Improved Channeling" },
		[28574] = { 1, 1, 3, 3, nil, "Arcane Resilience" },
		[11210] = { 1, 2, 1, 2, nil, "Arcane Subtlety" },
		[29441] = { 1, 2, 2, 2, nil, "Magic Absorption" },
		[11213] = { 1, 2, 3, 5, nil, "Arcane Concentration" },
		[400588] = { 1, 2, 4, 2, nil, "Missile Barrage" },
		[11247] = { 1, 3, 1, 2, nil, "Arcane Geometry" },
		[11242] = { 1, 3, 2, 3, nil, "Arcane Impact" },
		[400574] = { 1, 3, 4, 1, nil, "Arcane Blast" },
		[11252] = { 1, 4, 1, 2, nil, "Arcane Shielding" },
		[11255] = { 1, 4, 2, 2, nil, "Improved Counterspell" },
		[18462] = { 1, 4, 3, 3, 11213, "Arcane Meditation" },
		[1326079] = { 1, 4, 4, 1, 400574, "Arcane Wrath" },
		[12043] = { 1, 5, 2, 1, nil, "Presence of Mind" },
		[11232] = { 1, 5, 3, 5, nil, "Arcane Mind" },
		[15058] = { 1, 6, 3, 3, nil, "Arcane Instability" },
		[12042] = { 1, 7, 2, 1, 12043, "Arcane Power" },
		[18459] = { 2, 1, 2, 5, nil, "Incineration" },
		[11069] = { 2, 1, 3, 5, nil, "Accelerant" },
		[11119] = { 2, 2, 1, 5, nil, "Ignite" },
		[11100] = { 2, 2, 2, 2, nil, "Flame Throwing" },
		[11103] = { 2, 2, 3, 3, nil, "Impact" },
		[11083] = { 2, 3, 1, 3, nil, "Burning Soul" },
		[11108] = { 2, 3, 2, 3, nil, "Improved Flamestrike" },
		[11366] = { 2, 3, 3, 1, nil, "Pyroblast" },
		[11078] = { 2, 3, 4, 2, nil, "Improved Fire Blast" },
		[11095] = { 2, 4, 1, 3, nil, "Improved Scorch" },
		[11094] = { 2, 4, 2, 2, nil, "Improved Fire Ward" },
		[400624] = { 2, 4, 3, 1, 11366, "Heating Up" },
		[29074] = { 2, 4, 4, 3, nil, "Master of Elements" },
		[11115] = { 2, 5, 2, 3, nil, "Critical Mass" },
		[11113] = { 2, 5, 3, 1, nil, "Blast Wave" },
		[11124] = { 2, 6, 3, 3, nil, "Fire Power" },
		[11129] = { 2, 7, 2, 1, 11115, "Combustion" },
		[11189] = { 3, 1, 1, 2, nil, "Frost Warding" },
		[11070] = { 3, 1, 2, 5, nil, "Improved Frostbolt" },
		[29438] = { 3, 1, 3, 3, nil, "Precision" },
		[11207] = { 3, 2, 1, 5, nil, "Ice Shards" },
		[11071] = { 3, 2, 2, 3, nil, "Frostbite" },
		[11165] = { 3, 2, 3, 2, nil, "Improved Frost Nova" },
		[11175] = { 3, 2, 4, 3, nil, "Permafrost" },
		[11160] = { 3, 3, 1, 3, nil, "Frost Channeling" },
		[11185] = { 3, 3, 2, 3, nil, "Improved Blizzard" },
		[1312002] = { 3, 3, 3, 1, nil, "Ice Lance" },
		[16757] = { 3, 4, 1, 2, nil, "Arctic Reach" },
		[11958] = { 3, 4, 2, 1, nil, "Ice Block" },
		[11170] = { 3, 4, 4, 3, nil, "Shatter" },
		[11190] = { 3, 5, 1, 3, nil, "Improved Cone of Cold" },
		[12472] = { 3, 5, 2, 1, nil, "Cold Snap" },
		[400647] = { 3, 5, 3, 2, 1312002, "Fingers of Frost" },
		[11180] = { 3, 6, 3, 5, nil, "Winter's Chill" },
		[11426] = { 3, 7, 2, 1, 12472, "Ice Barrier" },
	},
	-- { name, { talent, points, ... in the order to spend them }, lv = a leveling
	-- build }
	builds = {
		{ "Arcane / Pyroblast", { 11237, 5, 11210, 2, 11213, 5, 400588, 2, 400574, 1, 1326079, 1, 18462, 3, 11242, 3, 12043, 1, 11232, 5, 15058, 3, 12042, 1, 11069, 1, 18459, 5, 11069, 1, 11119, 5, 11366, 1, 11078, 2, 400624, 1, 29438, 3 } }, -- 32/16/3
		{ "Pure Arcane", { 29438, 3, 11237, 5, 18459, 5, 11069, 5, 11210, 2, 11213, 5, 400588, 2, 11247, 2, 11242, 3, 400574, 1, 18462, 3, 1326079, 1, 12043, 1, 11232, 5, 15058, 3, 12042, 1, 6057, 2, 11255, 2 } }, -- 38/10/3
		{ "Fireball / Arcane", { 29438, 3, 18459, 5, 11069, 5, 11119, 5, 11366, 1, 11078, 2, 29074, 2, 400624, 1, 11115, 3, 11095, 3, 11124, 3, 11129, 1, 11237, 5, 11210, 2, 11213, 5, 400588, 2, 400574, 1, 18462, 1, 29074, 1 } }, -- 16/32/3
		{ "Frostfire and Shatter", { 18459, 5, 11069, 5, 11119, 5, 11366, 1, 11078, 2, 400624, 1, 29074, 1, 11095, 3, 11115, 3, 11124, 3, 11189, 2, 29438, 3, 11207, 5, 11071, 2, 11160, 3, 1312002, 1, 11958, 1, 11170, 3, 400647, 2 } }, -- 0/29/22
		{ "Frost: dungeons", { 11237, 5, 11210, 2, 400588, 2, 29438, 3, 11070, 5, 11207, 5, 11160, 3, 11185, 3, 1312002, 1, 11958, 1, 11170, 3, 11165, 1, 11190, 3, 12472, 1, 400647, 2, 11180, 5, 11426, 1, 18459, 5 } }, -- 9/5/37
		{ "Frost: one target", { 11237, 5, 11210, 2, 11213, 2, 400588, 2, 11213, 3, 18459, 5, 11070, 5, 29438, 3, 11207, 5, 1312002, 1, 11160, 3, 11958, 1, 11170, 3, 12472, 1, 400647, 2, 11165, 2, 11180, 5, 11426, 1 } }, -- 14/5/32
		{ "Frost: raids", { 11070, 5, 29438, 3, 11207, 5, 1312002, 1, 11185, 1, 16757, 2, 11958, 1, 11170, 3, 11190, 3, 12472, 1, 400647, 2, 11180, 5, 11426, 1, 6057, 2, 28574, 3, 11210, 2, 29441, 2, 11213, 5, 11247, 1, 18462, 3 } }, -- 18/0/33
		{ "Frost: leveling", { 11070, 5, 29438, 3, 11071, 2, 1312002, 1, 11071, 1, 11207, 3, 11958, 1, 11170, 3, 11207, 1, 400647, 2, 11190, 2, 12472, 1, 11180, 5, 11426, 1, 11190, 1, 11207, 1, 11237, 5, 11213, 5, 400588, 2, 11210, 2, 400574, 1, 18462, 3 }, lv = true }, -- 18/0/33
	},
}
