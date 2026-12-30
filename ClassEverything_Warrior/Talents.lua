-- Class Everything, Warrior: every talent and the builds of the talent guide.
-- Talents from the client tables (1.60.1.71619); builds and their order from the
-- guides of Method and MaxDPS, each checked point by point. Made by a script.
ClassEverything.TALENT_GUIDE = {
	trees = { { "Arms", 0.95, 0.75, 0.45 }, { "Fury", 1, 0.45, 0.35 }, { "Protection", 0.6, 0.75, 1 } },
	-- [spell] = { tree, row, column, ranks, the talent (or talents) it needs in full, name }
	talents = {
		[12282] = { 1, 1, 1, 3, nil, "Improved Heroic Strike" },
		[16462] = { 1, 1, 2, 5, nil, "Deflection" },
		[12286] = { 1, 1, 3, 3, nil, "Improved Rend" },
		[12285] = { 1, 2, 1, 2, nil, "Improved Charge" },
		[12295] = { 1, 2, 2, 3, nil, "Improved Tactical Mastery" },
		[12290] = { 1, 2, 4, 2, nil, "Improved Overpower" },
		[12296] = { 1, 3, 2, 1, 12295, "Anger Management" },
		[12834] = { 1, 3, 3, 3, 12286, "Deep Wounds" },
		[1310222] = { 1, 4, 1, 1, nil, "Spearing Strike" },
		[12163] = { 1, 4, 2, 3, nil, "Two-Handed Weapon Specialization" },
		[16493] = { 1, 4, 3, 2, 12834, "Impale" },
		[1289682] = { 1, 5, 1, 2, nil, "Bloodthrill" },
		[12292] = { 1, 5, 2, 1, nil, "Sweeping Strikes" },
		[1290261] = { 1, 5, 3, 5, nil, "Weaponmaster" },
		[12862] = { 1, 6, 1, 2, nil, "Improved Slam" },
		[12289] = { 1, 6, 3, 3, nil, "Improved Hamstring" },
		[12294] = { 1, 7, 2, 1, 12292, "Mortal Strike" },
		[12321] = { 2, 1, 2, 5, nil, "Booming Voice" },
		[12320] = { 2, 1, 3, 5, nil, "Cruelty" },
		[1323964] = { 2, 2, 2, 5, nil, "Lingering Rage" },
		[12322] = { 2, 2, 3, 5, nil, "Unbridled Wrath" },
		[1323963] = { 2, 3, 1, 3, nil, "Furious Precision" },
		[12323] = { 2, 3, 2, 1, nil, "Piercing Howl" },
		[16487] = { 2, 3, 3, 3, nil, "Blood Craze" },
		[12317] = { 2, 3, 4, 5, nil, "Enrage" },
		[23584] = { 2, 4, 1, 5, nil, "Dual Wield Specialization" },
		[1329555] = { 2, 4, 2, 1, nil, "Reckless Swings" },
		[20502] = { 2, 4, 4, 2, nil, "Improved Execute" },
		[20500] = { 2, 5, 1, 2, nil, "Improved Berserker Rage" },
		[12328] = { 2, 5, 2, 1, nil, "Death Wish" },
		[1323967] = { 2, 5, 3, 2, 16487, "Gore Drinker" },
		[20504] = { 2, 5, 4, 2, nil, "Improved Intercept" },
		[1310315] = { 2, 6, 1, 2, nil, "Improved Whirlwind" },
		[12319] = { 2, 6, 3, 3, nil, "Flurry" },
		[23881] = { 2, 7, 2, 1, 12328, "Bloodthirst" },
		[12301] = { 3, 1, 1, 2, nil, "Improved Bloodrage" },
		[12298] = { 3, 1, 2, 5, nil, "Shield Specialization" },
		[12962] = { 3, 1, 3, 3, nil, "Iron Will" },
		[12297] = { 3, 2, 1, 5, nil, "Anticipation" },
		[12797] = { 3, 2, 3, 3, nil, "Improved Revenge" },
		[12287] = { 3, 2, 4, 3, nil, "Improved Thunder Clap" },
		[12975] = { 3, 3, 1, 1, nil, "Last Stand" },
		[1310316] = { 3, 3, 2, 2, 12298, "Master of Defense" },
		[12313] = { 3, 3, 3, 3, nil, "Improved Disarm" },
		[12792] = { 3, 3, 4, 3, nil, "Defiance" },
		[12308] = { 3, 4, 1, 3, nil, "Improved Sunder Armor" },
		[1310317] = { 3, 4, 2, 1, nil, "Vanguard" },
		[12311] = { 3, 4, 3, 2, nil, "Improved Shield Bash" },
		[12312] = { 3, 5, 1, 2, nil, "Improved Shield Wall" },
		[12809] = { 3, 5, 2, 1, nil, "Concussion Blow" },
		[29787] = { 3, 5, 3, 3, nil, "Focused Rage" },
		[16538] = { 3, 6, 3, 5, nil, "Bastion" },
		[23922] = { 3, 7, 2, 1, 12809, "Shield Slam" },
	},
	-- { name, { talent, points, ... in the order to spend them }, src = whose, lv = a
	-- leveling build, upto = the level it ends at }
	builds = {
		{ "Arms: leveling", { 12286, 3, 16462, 2, 12290, 2, 12295, 3, 12296, 1, 12834, 3, 12285, 1, 12163, 3, 1310222, 1, 12285, 1, 12292, 1, 1289682, 2, 1290261, 2, 12862, 2, 1290261, 3, 12294, 1, 12320, 5, 1323964, 5, 12317, 5, 16462, 3, 12301, 2 }, src = "Method", lv = true }, -- 34/15/2
		{ "Arms: raids", { 12286, 3, 12282, 2, 12295, 3, 12290, 2, 12296, 1, 12834, 3, 12282, 1, 12163, 3, 16493, 2, 1310222, 1, 12292, 1, 1289682, 2, 1290261, 5, 12862, 2, 12294, 1, 12320, 5, 12322, 5, 12317, 5, 1329555, 1, 20502, 2, 1323964, 1 }, src = "Method" }, -- 32/19/0
		{ "Fury", { 12320, 5, 12322, 5, 1323963, 3, 12317, 2, 23584, 5, 1329555, 1, 20502, 2, 12328, 1, 20500, 1, 12319, 3, 1310315, 2, 23881, 1, 12286, 3, 12282, 3, 12295, 3, 12290, 2, 12834, 3, 12296, 1, 16493, 2, 20500, 1, 12317, 2 }, src = "Method" }, -- 17/34/0
		{ "Protection: leveling", { 12298, 5, 12797, 3, 12287, 2, 1310316, 2, 12975, 1, 12287, 1, 12301, 1, 1310317, 1, 12301, 1, 12297, 3, 12809, 1, 29787, 3, 12297, 1, 16538, 5, 23922, 1, 12320, 5, 12322, 5, 12317, 5, 16462, 5 }, src = "Method", lv = true }, -- 5/15/31
		{ "Protection: raids", { 12320, 5, 12322, 5, 12317, 5, 12298, 5, 12797, 3, 16462, 2, 1329555, 1, 16462, 1, 12297, 2, 1310316, 2, 12792, 3, 12975, 1, 1310317, 1, 12297, 3, 12809, 1, 29787, 2, 12312, 2, 16538, 5, 23922, 1, 29787, 1 }, src = "Method" }, -- 3/16/32
		{ "Protection: dungeons", { 12320, 5, 12322, 5, 12317, 5, 12298, 5, 12797, 3, 12287, 3, 1310316, 2, 12792, 3, 12975, 1, 1310317, 1, 12311, 2, 12809, 1, 29787, 2, 12312, 2, 16538, 5, 23922, 1, 12323, 1, 29787, 1, 16462, 2, 1329555, 1 }, src = "Method" }, -- 2/17/32
		{ "Protection: deep", { 12298, 5, 12297, 5, 12792, 3, 12797, 3, 12975, 1, 12308, 3, 1310317, 1, 29787, 3, 12809, 1, 16538, 5, 23922, 1, 16462, 5, 12282, 3, 12301, 2, 12313, 3, 1310316, 2, 12311, 2, 12287, 3 }, src = "MaxDPS" }, -- 8/0/43
	},
}
