-- Class Everything, Priest: what to press, for Discipline, Holy and Shadow.
-- Orders: Method's rotation pages and MaxDPS's simulated loops for WoW
-- Forever, read 27 December 2026.
local ME = ClassEverything
local F, S = ME.Fight, ME.state
local add, keep = F.add, F.keep

local function shadow(heal)
	if ME.Known("Shadowform") and F.form() ~= "Shadowform" and F.buff("Shadowform") ~= nil and F.buff("Shadowform") == 0 then add("Shadowform", "Your form is off") end
	if not S.inCombat then add("MindBlast", "Open with it") end
	keep("ShadowWordPain", "Keep it on the target")
	if F.long() or S.aggro then keep("VampiricEmbrace", F.grouped() and "Heals the group" or "Heals you") end
	add("DevouringPlague", "On cooldown")
	add("MindBlast", "On cooldown")
	-- What does not kill hits you back.
	if F.long() then add("ShadowWordDeath", "On cooldown - it hits you back") end
	if S.moving and not F.long() then add("ShadowWordDeath", "Can be cast on the move") end
	F.filler(ME.FirstKnown("MindFlay", "Smite"), "Filler")
end

local function light(heal)
	if not S.inCombat then add("HolyFire", "Open with it") end
	keep("ShadowWordPain", "Keep it on the target")
	if not heal then add("Penance", "On cooldown") add("MindBlast", "On cooldown") end
	F.filler("Smite", heal and "While nobody needs you" or "Filler")
end

F.Kit({
	lists = { TREE1 = light, TREE2 = light, TREE3 = shadow, NONE = light },
	buffs = { Shadowform = 1e6, InnerFire = 600, InnerFocus = 1e6, PowerWordShield = 30, PowerWordFortitude = 3600, DivineSpirit = 3600 },
	debuffs = { ShadowWordPain = function() return F.talent(15275) > 0 and 18 + 3 * F.talent(15275) or 18 end, VampiricEmbrace = 30, DevouringPlague = 24, HolyFire = 10 },
	onGroup = { Renew = 15, PowerWordShield = 30, PrayerOfMending = 30 },
	chans = { MindFlay = true, Penance = true, Starshards = true, MindControl = true, ManaBurn = false },
	interrupts = { "Silence" },
	cooldowns = { "MindBlast", "DevouringPlague", "ShadowWordDeath", "VampiricEmbrace", "Penance", "PrayerOfMending", "PowerWordShield", "Silence", "PsychicScream", "Fade",
		"InnerFocus", "PowerInfusion", "DesperatePrayer" },
	panic = { "PowerWordShield", "DesperatePrayer", "PsychicScream", "FlashHeal", "Fade", "LesserHeal" },
	react = function(r)
		if not S.inCombat then return nil end
		if r.shields and S.aggro and F.on("player", "PowerWordShield") == 0 and not ME.Remembered("Weakened") and ME.Ready("PowerWordShield") then
			if F.grouped() and ME.Ready("Fade") then return F.answer("Fade", "It is on you - drop the threat", true) end
			return F.answer("PowerWordShield", "Hits no longer slow your casts")
		end
		if r.burst and F.healing() and S.targetElite then
			if ME.Ready("InnerFocus") then return F.answer("InnerFocus", "Then Prayer of Healing: free") end
		end
	end,
	cast = function(key) if key == "PowerWordShield" and F.on("player", key) > 0 then ME.Remember("Weakened", 15) end end,
	remind = {
		{ keys = { "InnerFire" }, label = "Inner Fire" },
		{ keys = { "PowerWordFortitude", "PrayerOfFortitude" }, label = "Fortitude" },
		{ keys = { "DivineSpirit", "PrayerOfSpirit" }, label = "Spirit" },
		{ keys = { "Shadowform" }, label = "Form", when = function() return F.form() ~= "Shadowform" end },
	},
	tend = function()
		if S.inCombat then add("PrayerOfMending", "On the tank") end
	end,
	healAs = "TREE2",
	heals = {
		TREE1 = {
			{ 0.75, 0.95, { "PowerWordShield", hot = true }, { "Renew", hot = true }, { "LesserHeal", without = "PowerWordShield" } },
			{ 0.35, 0.75, { "Penance", ready = true }, "GreaterHeal", "Heal", "LesserHeal" },
			{ 0, 0.35, { "PowerWordShield", hot = true, ready = true }, { "Penance", ready = true }, "FlashHeal", "GreaterHeal", "LesserHeal" },
		},
		TREE2 = {
			{ 0.7, 0.93, { "Renew", hot = true }, { "LesserHeal", without = "Renew" } },
			{ 0.35, 0.7, "GreaterHeal", "Heal", "LesserHeal" },
			{ 0, 0.35, "FlashHeal", "GreaterHeal", "LesserHeal" },
		},
	},
})
