-- ClassEverything: priority engine.
--
-- Produces, several times a second:
--   * a main queue (best spell now + the next two),
--   * a "reaction" (interrupt / root / shield / mana recovery) shown beside it,
--   * the best emergency defensive for the low-health alert.
-- Each tree has its own priority list; below level 10 (no talents) a simple
-- leveling list is used. All conditions use combat-readable data (see State).
local ME = ClassEverything
local Rotation = ME:NewModule("Rotation")
ME.COOLDOWN_ROW = {
	"FrostNova", "FireBlast", "IceLance", "ConeOfCold", "BlastWave", "ArcaneWrath",
	"Counterspell", "Blink", "IceBarrier", "IceBlock", "ColdSnap",
	"Combustion", "ArcanePower", "PresenceOfMind", "Evocation",
	ME.ALLGEMS, -- the mana gems: their shared cooldown and how many you carry
}
local S = ME.state

-- oom: the filler itself cannot be paid for (an unaffordable Pyroblast
-- while Fireball is fine is not "out of mana").
local out, oom, situation

-- The queue and its entries are reused from build to build (the HUD asks
-- ten times a second); callers read them straight away and keep only keys.
local outBuf, pool = {}, {}
local function entry(i, key, reason, glow)
	local e = pool[i]
	if not e then e = {}; pool[i] = e end
	e.key, e.reason, e.glow = key, reason, glow
	return e
end

local function add(key, reason, glow, once)
	if #out >= 3 or not key or not ME.Known(key) then return false end
	for i = 1, #out do
		if out[i].key == key then return false end
	end
	if not ME.Ready(key) then return false end
	if once and S.casting == key then return false end
	out[#out + 1] = entry(#out + 1, key, reason, glow)
	return true
end

-- Never with your own sheep up: any of these spells would wake it.
local function aoe()
	if S.sheeped or ME.SheepRemaining() > 0 then return false end
	return S.enemies >= (ME.db.hud.aoeThreshold or 3)
end

-- Cone of Cold / Arcane Explosion / Blast Wave reach 10 yards. n enemies
-- must be that close. When no range check can answer (in combat most of
-- them are blocked on enemies), nothing counts as close: suggesting a cone
-- at 30 yards is worse than missing one.
local function close(n)
	if not S.closeKnown then return false end
	return (S.close or 0) >= (n or 1)
end
local function closeAoE()
	return close(math.max(2, (ME.db.hud.aoeThreshold or 3) - 1))
end

-- Worth spending a long cooldown: elites, or several enemies at once (one
-- that is a sheep waits its turn).
local function bigFight()
	return S.inCombat and (S.targetElite or S.enemies - (S.sheeped and 1 or 0) >= 2)
end

-- A fight in which a mana gem pays as soon as none of it is wasted: long
-- enough for its 2-minute cooldown to matter, or a hard one. An ordinary
-- enemy is dead before that, and conjuring the next gem costs more mana than
-- this one gave (about 8 seconds of your time a gem): there it is for when
-- you run dry.
local function gemFight()
	return S.targetElite or S.enemies - (S.sheeped and 1 or 0) >= 3 or ME.InDungeon()
end

---------------------------------------------------------------------------
-- Shared pieces
---------------------------------------------------------------------------
local function fillerOrWand(filler, reason)
	-- Checked even when the queue is already full, so the mana reaction
	-- (gem / Evocation) follows the filler alone.
	local fillerOOM = filler ~= nil and ME.Known(filler) and ME.OutOfMana(filler)
	if fillerOOM then oom = true end
	local ok = add(filler, reason)
	if not ok and fillerOOM and ME.db.hud.useWand then
		add("Shoot", "Out of mana - wand")
	end
	return ok
end

-- Clearcasting in a Fire or Frost build (Arcane Concentration): the next
-- spell is free, so spend it on the dearest one that is useful now.
local function clearcast()
	-- The spell you are casting right now is the one that will be free (a
	-- channel was paid for when it began).
	if S.casting and not S.channeling and not S.casting:find("^Polymorph") then return false end
	return ME.Proc("Clearcasting")
end
local function clearcastFree(filler)
	if not S.inCombat or not clearcast() then return end
	situation = "PROC"
	if aoe() and not S.moving then
		add(ME.spec == "FIRE" and "Flamestrike" or "Blizzard", "Clearcasting - free AoE", true)
	end
	if close(1) then add("ConeOfCold", "Clearcasting - free cone", true) end
	if not S.moving then add(filler, "Clearcasting - free", true) end
end

-- Fire Blast reaches less far than your other spells: left out while the
-- target is known to be out of its range.
local function fireBlast(reason)
	if ME.InRange("FireBlast") == false then return false end
	return add("FireBlast", reason)
end

-- Fire Blast and Ice Lance share one 8 s cooldown, so only ever queue one.
local function quickInstant(reason, preferLance)
	if preferLance then
		if not add("IceLance", reason) then fireBlast(reason) end
	elseif not fireBlast(reason) then
		add("IceLance", reason)
	end
end

local function movingInstants()
	if not S.moving then return end
	local frozen = ME.Proc("FingersOfFrost") or ME.Proc("Frozen")
	if frozen then
		add("IceLance", "Moving - shatter", true)
	end
	quickInstant("Moving - instant", ME.spec == "FROST")
	if S.aggro and close(1) then add("ConeOfCold", "Moving - cone") end
	if aoe() and closeAoE() then add("ArcaneExplosion", "Moving - AoE") end
end

local function justCast(key, within)
	return S.casting == key or (S.lastCast == key and GetTime() - S.lastCastTime < (within or 2))
end

local function buildHeatingUp()
	-- A Pyroblast on its way uses the stacks up.
	local two = S.casting ~= "Pyroblast" and ME.HeatingUpStacks() == 2
	return fireBlast(two and "Heating Up -> 3" or "Build Heating Up")
end

---------------------------------------------------------------------------
-- Frost
---------------------------------------------------------------------------
local function frost()
	if not S.inCombat then
		situation = "OPENER"
		add("Frostbolt", "Open at max range")
	end
	if ME.Proc("FingersOfFrost") then
		situation = "SHATTER"
		-- Two charges: Frostbolt first, Ice Lance right behind it, so both
		-- hit a "frozen" target. Lance straight away only when moving.
		if S.moving or justCast("Frostbolt") then
			add("IceLance", "Fingers of Frost", true)
		else
			add("Frostbolt", "Fingers of Frost - then Ice Lance", true)
			add("IceLance", "Fingers of Frost", true)
		end
	end
	if ME.Proc("Frozen") then
		situation = "SHATTER"
		if not add("IceLance", "Frozen - shatter", true) then
			if not S.moving then add("Frostbolt", "Frozen - shatter crit", true) end
		end
	end
	clearcastFree(ME.FirstKnown("Frostbolt", "Fireball"))
	if aoe() then
		situation = "AOE x" .. S.enemies
		if closeAoE() then add("ConeOfCold", "AoE - cone") end
		if not S.moving then add("Blizzard", "AoE - channel") end
		if closeAoE() then add("ArcaneExplosion", "AoE - point blank") end
	end
	-- Winter's Chill (deep Frost) makes Cone of Cold worth it on one target.
	local chill = ME.TalentRank(11180, (ME.specPoints.FROST or 0) >= 26 and 1 or 0) -- Winter's Chill
	if chill > 0 and ME.WintersChill() >= 5 and S.aggro and close(1) then
		add("ConeOfCold", "Winter's Chill x5")
	end
	if ME.Proc("MissileBarrage") and not S.moving then
		add("ArcaneMissiles", "Missile Barrage", true)
	end
	movingInstants()
	if not ME.Known("IceLance") then
		-- Before Ice Lance exists, Fire Blast is simply free instant damage.
		fireBlast("Instant damage")
	elseif S.inCombat and ME.db.hud.frostInstant and not ME.Proc("Frozen") then
		-- Ice Lance and Fire Blast share an 8 s cooldown. Keep it for the
		-- shatter window while Frost Nova is available; once Nova is on
		-- cooldown (or not learned) there is no window coming, so spend it.
		-- Fire Blast hits harder than Ice Lance on a target that is not frozen.
		if not ME.Known("FrostNova") or ME.OnCooldown("FrostNova") then
			if S.aggro then
				quickInstant("Enemy on you - instant", false)
			else
				quickInstant("Instant damage", false)
			end
		end
	end
	fillerOrWand("Frostbolt", "Filler")
	if not ME.Known("Frostbolt") then fillerOrWand("Fireball", "Filler") end
end

---------------------------------------------------------------------------
-- Fire
---------------------------------------------------------------------------
local function fire()
	local filler = "Fireball"
	if ME.Known("FrostfireBolt") and not ME.db.hud.fireballFiller then filler = "FrostfireBolt" end
	if not S.inCombat then
		situation = "OPENER"
		if not add("Pyroblast", "Opener - long cast", false, true) then
			add(filler, "Opener")
		end
	end
	-- Three stacks make Pyroblast a 1.5 s cast (not an instant). The cast
	-- uses them up, so it is not suggested again while you cast it.
	if ME.Proc("HeatingUp") and not S.moving then
		if add("Pyroblast", "Heating Up x3", true, true) then situation = "PROC" end
	end
	clearcastFree(filler)
	if aoe() then
		situation = "AOE x" .. S.enemies
		if not S.moving then add("Flamestrike", "AoE") end
		if closeAoE() then
			add("BlastWave", "AoE - point blank")
			add("ConeOfCold", "AoE - cone")
			add("ArcaneExplosion", "AoE - point blank")
		end
	end
	if ME.Proc("MissileBarrage") and not S.moving then
		add("ArcaneMissiles", "Missile Barrage", true)
	end
	if bigFight() then
		if add("Combustion", "Burst") then situation = "BURST" end
	end
	-- Fire Vulnerability on targets that live long enough: build to 5, then
	-- refresh before it runs out.
	-- (only with Improved Scorch, which is what applies the debuff)
	if S.targetElite and S.inCombat and not S.moving and ME.TalentRank(11095, 1) > 0 then
		local n = ME.ScorchStacks()
		if n < 5 then
			add("Scorch", ("Fire Vulnerability %d/5"):format(n))
		elseif ME.ScorchRemaining() < 6 then
			add("Scorch", "Refresh Fire Vulnerability")
		end
	end
	if S.inCombat then buildHeatingUp() end
	movingInstants()
	if S.moving then add("Scorch", "Short cast") end
	fillerOrWand(filler, "Filler")
end

---------------------------------------------------------------------------
-- Arcane
---------------------------------------------------------------------------
-- The order of the Wowhead and Method guides for Arcane with Fire (1.60.1):
-- Pyroblast at three Heating Up, Fire Blast, Missile Barrage, Arcane Blast
-- to the cap, Arcane Wrath, then the rank 1 Fireball. Ours: the cap of two
-- on normal enemies, and Pyroblast as the opener when you are alone.
--
-- Each Arcane Blast stack adds 12% of your Intellect to the damage of every
-- spell and 100% to Blast's own cost; four at most, all gone 18 s after the
-- first. So: build the stacks, then let cheaper spells use them. A third
-- and fourth pay off on an elite or under Arcane Power; anything else is
-- dead before they do.
local function blastCap() return (S.targetElite or ME.Remembered("ArcanePower")) and 4 or 2 end

local function arcane()
	local filler = ME.FirstKnown("ArcaneBlast", "Frostbolt", "Fireball")
	-- A Blast on its way counts already: this is about what comes after it.
	local stacks = math.min(4, ME.ArcaneBlastStacks() + (S.casting == "ArcaneBlast" and 1 or 0))
	local pom = ME.Remembered("PoM")
	local hot = ME.HasHeatingUp() and ME.Proc("HeatingUp") and S.casting ~= "Pyroblast"
	-- Four stacks on a hard target, two on one that is dead before more pay.
	local ready = filler ~= "ArcaneBlast" or stacks >= blastCap()
	if not S.inCombat then
		situation = "OPENER"
		-- On your own the long Pyroblast costs no fighting time: the enemy only
		-- notices when it lands. In a group the fight has begun by then.
		local solo = not ME.Bool(IsInGroup and IsInGroup())
		if solo and not hot and not S.moving and S.casting ~= "ArcaneWrath" and add("Pyroblast", "Opener - long cast", false, true) then
			add("ArcaneWrath", "Opener", false, true)
		elseif S.casting ~= "Pyroblast" and not add("ArcaneWrath", "Opener", false, true) then
			add(filler, "Opener")
		end
	end
	local function burst()
		if bigFight() and add("ArcanePower", "Burst") then situation = "BURST" end
	end
	if not aoe() then burst() end
	if not S.moving then
		-- With Fire as the second tree: three stacks make Pyroblast a 1.5 s
		-- cast. Presence of Mind is worth more on another spell.
		if hot and not pom and add("Pyroblast", "Heating Up x3", true) then situation = "PROC" end
	end
	-- (A free cast is worth more on something dearer.)
	if S.inCombat and not aoe() and not pom and not clearcast() then
		if ME.HasHeatingUp() then buildHeatingUp() else fireBlast("On cooldown") end
	end
	if not S.moving then
		if ME.Proc("MissileBarrage") then
			situation = "PROC"
			add("ArcaneMissiles", "Missile Barrage", true)
		elseif clearcast() then
			-- Spend the free cast on the most expensive spell available.
			situation = "PROC"
			if aoe() then
				add(closeAoE() and "ArcaneExplosion" or "Blizzard", "Clearcasting - free AoE", true)
			elseif stacks >= 2 and filler == "ArcaneBlast" then
				add("ArcaneBlast", "Clearcasting - free", true) -- three times its price by now
			elseif not add("ArcaneWrath", "Clearcasting - free", true) then
				add("ArcaneMissiles", "Clearcasting - free", true)
			end
		end
	end
	if aoe() then
		situation = "AOE x" .. S.enemies
		if closeAoE() then
			add("ArcaneExplosion", "AoE - point blank")
			add("ConeOfCold", "AoE - cone")
		end
		if not S.moving then add("Blizzard", "AoE - channel") end
	end
	burst()
	if pom then
		-- Pyroblast has the longest cast to save, except when three stacks
		-- have made it short already.
		local first, second = "Pyroblast", "ArcaneWrath"
		if hot then first, second = second, first end
		if not add(first, "Presence of Mind - instant", true) then
			add(second, "Presence of Mind - instant", true)
		end
	elseif bigFight() and ready and not hot and ((ME.Ready("ArcaneWrath") and S.casting ~= "ArcaneWrath") or ME.Ready("Pyroblast")) then
		add("PresenceOfMind", "Instant next cast")
	end
	if S.inCombat and aoe() and ME.HasHeatingUp() then buildHeatingUp() end
	-- With the stacks up; until then Arcane Blast comes first.
	local function wrath()
		if not S.moving then add("ArcaneWrath", ready and filler == "ArcaneBlast" and "Your stacks are up" or "On cooldown", false, true) end
	end
	if ready then wrath() end
	movingInstants()
	if filler ~= "ArcaneBlast" then
		fillerOrWand(filler, "Filler")
		return
	end
	-- A rank 1 Fireball costs 30 mana, gets the same lift from the stacks and
	-- sets off Missile Barrage as often as a full one. Only when you have it
	-- on a button.
	local cheap = ME.OnBars("FireballR1") and "FireballR1" or nil
	local cap, dry = blastCap(), ME.OutOfMana("ArcaneBlast")
	-- Too little for the next Blast: time for a mana gem or Evocation.
	if dry then oom = true end
	if stacks >= cap then
		fillerOrWand(cheap or ME.FirstKnown("Frostbolt", "Fireball"), "Stacks are up - cheaper filler")
		return
	end
	if add("ArcaneBlast", ("Stacks %d/%d"):format(stacks, cap)) or not dry then wrath() return end
	wrath()
	-- The cheapest cast you can still pay for, then the wand.
	if cheap then add(cheap, "Low mana - 30 mana a cast") else add(ME.FirstKnown("Frostbolt", "Fireball"), "Low mana - cheaper") end
	if ME.db.hud.useWand then add("Shoot", "Out of mana - wand") end
	if not S.moving then add("ArcaneMissiles", "Low mana - cheaper") end
end

---------------------------------------------------------------------------
-- Levels 1-9 (no talents yet)
---------------------------------------------------------------------------
local function apprentice()
	local filler = ME.FirstKnown("Frostbolt", "Fireball")
	if not S.inCombat then
		situation = "OPENER"
		add(filler, "Open at max range")
	end
	if aoe() then
		situation = "AOE x" .. S.enemies
		if closeAoE() then add("ArcaneExplosion", "AoE - point blank") end
	end
	fireBlast("Instant damage")
	movingInstants()
	fillerOrWand(filler, "Filler")
end

local LISTS = { FROST = frost, FIRE = fire, ARCANE = arcane, NONE = apprentice }

-- Nothing hostile targeted (shown when "Only with an enemy targeted" is
-- off). Out of combat: get ready for the next pull. In a fight: spells
-- that need no target, for enemies right next to you.
local function noTarget()
	if S.inCombat then
		situation = "NO TARGET"
		if close(2) then add("ArcaneExplosion", "Enemies close - no target needed") end
		if close(1) then add("ConeOfCold", "Enemy close - no target needed") end
		return
	end
	situation = "READY UP"
	if ME.HasBuff("ArcaneIntellect") == false and ME.HasBuff("ArcaneBrilliance") == false then
		add("ArcaneIntellect", "Missing Intellect")
	end
	if not ME.Remembered("Armor") and ME.HasBuff("IceArmor") == false and ME.HasBuff("FrostArmor") == false
		and ME.HasBuff("MageArmor") == false then
		add(ME.FirstKnown("IceArmor", "FrostArmor", "MageArmor"), "Missing armor")
	end
	-- Ice Barrier also raises Frost damage, so it goes up before the pull.
	if ME.spec == "FROST" and not ME.Remembered("IceBarrier") and ME.HasBuff("IceBarrier") == false then
		add("IceBarrier", "Shield before the pull")
	end
end

---------------------------------------------------------------------------
-- Reactions
---------------------------------------------------------------------------
local function barrierDown()
	return not ME.Remembered("IceBarrier") and ME.HasBuff("IceBarrier") ~= true and ME.Ready("IceBarrier")
end

-- Counterspell: only casts it can stop, within its range. Heals and fears
-- come first, the target before the focus.
local function focusUsable()
	return ME.Bool(UnitExists("focus")) and ME.Bool(UnitCanAttack("player", "focus")) and not ME.Bool(UnitIsDead("focus"))
end
local function counterspellRange(unit)
	if unit == "target" then return ME.InRange("Counterspell") end
	local id = ME.Spell("Counterspell")
	local v = id and ME.Try(C_Spell.IsSpellInRange, id, unit)
	if v == nil or ME.issecret(v) then return nil end
	return v and true or false
end
local IMPORTANT = { heal = "Interrupt the heal!", control = "Interrupt the fear / sleep!" }
local function interrupt(r)
	if not r.counterspell or not ME.Ready("Counterspell") then return nil end
	local found = {}
	for _, unit in ipairs({ "target", "focus" }) do
		local ok = ME.Kickable(unit) and (unit == "target" and S.hasTarget or unit == "focus" and focusUsable())
		-- The focus may be your target too: one prompt is enough.
		if ok and unit == "focus" and ME.Bool(UnitIsUnit("focus", "target")) then ok = false end
		if ok and counterspellRange(unit) ~= false then
			local c = ME.CastInfo(unit)
			found[#found + 1] = { unit = unit, kind = c and c.kind }
		end
	end
	local function prompt(f)
		local text = IMPORTANT[f.kind]
		if f.unit == "focus" then
			return { key = "Counterspell", glow = true,
				reason = text and (text:gsub("!$", "") .. " on your FOCUS") or "Interrupt your FOCUS" }
		end
		return { key = "Counterspell", reason = text or "Interrupt!", glow = true }
	end
	for _, f in ipairs(found) do
		if IMPORTANT[f.kind] then return prompt(f) end
	end
	if found[1] then return prompt(found[1]) end
	return nil
end

-- Fire Ward / Frost Ward against a Fire or Frost spell on its way to you.
local function ward(r)
	if r.wards == false or not S.inCombat then return nil end
	local school = ME.IncomingSchool()
	local key = (school == "FIRE" and "FireWard") or (school == "FROST" and "FrostWard") or nil
	if not key or ME.Remembered(key) or not ME.Ready(key) then return nil end
	return { key = key, reason = (school == "FIRE" and "Fire" or "Frost") .. " spell coming - the ward soaks it up" }
end

-- A humanoid fleeing at low health: stop it before it brings friends.
local function flee(r)
	if r.flee == false or not S.inCombat or not ME.TargetFleeing() then return nil end
	if close(1) and ME.Ready("FrostNova") then return { key = "FrostNova", reason = "It is running away - root it", glow = true } end
	if close(1) and ME.Ready("ConeOfCold") then return { key = "ConeOfCold", reason = "It is running away - slow it", glow = true } end
	if not S.moving and ME.Ready("Frostbolt") and ME.InRange("Frostbolt") ~= false then
		return { key = "Frostbolt", reason = "It is running away - slow it", glow = true }
	end
	if ME.Known("Shoot") and ME.HasWand() and ME.Ready("Shoot") then
		return { key = "Shoot", reason = "It is running away - finish it with the wand", glow = true }
	end
	return nil
end

local function reaction()
	local r = ME.db.reaction
	if not r.enabled then return nil end
	-- Feared, charmed or asleep: Will of the Forsaken gets you out.
	if r.forsaken and ME.Ready("WillOfTheForsaken") then
		local c = ME.Controlled()
		if c == true then return { key = "WillOfTheForsaken", reason = "Break the fear / charm!", glow = true } end
		-- When the game hides the kind of loss of control it may be a stun or
		-- root, which Will of the Forsaken does not break: no prompt then.
	end
	local kick = interrupt(r)
	if kick then return kick end
	local w = ward(r)
	if w then return w end
	if not S.hasTarget then return nil end
	local run = flee(r)
	if run then return run end
	-- Dampen / Amplify Magic before the pull, chosen by the target.
	if not S.inCombat and r.magicWard then
		local ward = ME.MagicWardAdvice()
		if ward then return ward end
	end
	-- Ice Barrier also raises Frost damage, so keep it up from before the pull.
	if r.shields and barrierDown() and (S.inCombat or ME.spec == "FROST") then
		return { key = "IceBarrier", reason = ME.spec == "FROST" and "Shield + Frost damage" or "Shield" }
	end
	if not S.inCombat then return nil end
	if r.nova and S.aggro and close(1) and not ME.Proc("Frozen") and ME.Ready("FrostNova")
		and (ME.spec == "FROST" or S.enemies >= 2 or S.targetElite) then
		return { key = "FrostNova", reason = "Root, then step back" }
	end
	-- Cold Snap: a hard fight with Frost Nova and a defensive (Ice Barrier or
	-- Ice Block) both spent. Frost Nova alone is not worth the long cooldown.
	local defensiveSpent = (ME.Known("IceBarrier") and ME.OnCooldown("IceBarrier"))
		or (ME.Known("IceBlock") and ME.OnCooldown("IceBlock"))
	if r.shields and S.aggro and (S.targetElite or S.enemies >= 3) and ME.Ready("ColdSnap")
		and ME.OnCooldown("FrostNova") and defensiveSpent then
		return { key = "ColdSnap", reason = "Reset Frost cooldowns" }
	end
	-- Polymorph: re-sheep before the timer runs out, or sheep the add in the
	-- first seconds after a second enemy joins.
	if r.polymorph and ME.Ready("Polymorph") and not S.moving then
		local left = ME.SheepRemaining()
		if left == 0 and S.enemies >= 2 and GetTime() - S.sheepBrokeAt < 6 then
			return { key = "Polymorph", reason = "Sheep broke - click the Sheep button", glow = true }
		end
		if left > 0 and left < 6 and S.enemies >= 2 then
			return { key = "Polymorph", reason = ("Re-sheep (%ds left)"):format(math.ceil(left)) }
		end
		-- Only Beasts, Humanoids and Critters can be polymorphed.
		if left == 0 and S.enemies >= 2 and S.enemies <= 3 and GetTime() - S.addsAt < 8 and ME.SheepableAdd() then
			return { key = "Polymorph", reason = "Sheep the add (not your target)" }
		end
	end
	-- Hard and long fights: a mana gem as soon as the mana it gives is
	-- missing, before running dry, so the next one is ready sooner. The
	-- biggest first: of two orders that use as many it is never the worse.
	if r.gem and r.gemEarly ~= false and gemFight() then
		local gem, more = ME.ReadyManaGem()
		local need = gem and ME.GemMana(gem)
		if need and ME.ManaMissingAtLeast(need) == true then
			return { key = gem, reason = "None of it goes to waste now" .. (more > 0 and (" (%d more gem%s for later)"):format(more, more == 1 and "" or "s") or "") }
		end
	end
	if oom then
		if r.gem then
			local gem = ME.ReadyManaGem()
			if gem then return { key = gem, reason = "Out of mana - use gem" } end
		end
		if r.evocation and ME.Ready("Evocation") then
			return { key = "Evocation", reason = "Out of mana" }
		end
		-- (What follows costs mana, and Mana Shield drains it as well.)
		return nil
	end
	if r.shields and S.aggro and (S.targetElite or S.enemies >= 3) and not ME.Known("IceBarrier")
		and not ME.Remembered("ManaShield") and ME.HasBuff("ManaShield") ~= true and ME.Ready("ManaShield") then
		return { key = "ManaShield", reason = "Shield" }
	end
	-- Fighting a caster without Dampen Magic.
	if r.magicWard then
		local ward = ME.MagicWardAdvice()
		if ward and ward.key == "DampenMagic" then return ward end
	end
	return nil
end

-- Dampen Magic lowers magic damage taken (and healing received); Amplify
-- Magic raises both. Solo, Dampen is the one that helps, against casters.
-- In a group with a healer, Amplify helps against enemies that do not cast.
-- What Dampen / Amplify Magic should be on you for the current target:
--   want: "DampenMagic", "AmplifyMagic" or nil (neither helps)
--   have: the one that is up, or nil
--   reason: short explanation
local wardState = {}
function ME.MagicWardState()
	if not S.hasTarget or not (ME.Known("DampenMagic") or ME.Known("AmplifyMagic")) then return nil end
	local dHas, aHas = ME.HasBuff("DampenMagic"), ME.HasBuff("AmplifyMagic")
	local dampen = ME.Remembered("Dampen") or dHas == true
	local amplify = ME.Remembered("Amplify") or aHas == true
	local st = wardState -- reused: callers read it straight away
	st.want, st.reason = nil, nil
	st.have = (dampen and "DampenMagic") or (amplify and "AmplifyMagic") or nil
	-- Neither seen nor remembered, and the game will not say: unknown.
	st.unknown = not st.have and (dHas == nil or aHas == nil)
	if ME.TargetIsCaster() then
		st.want, st.reason = "DampenMagic", amplify and "Caster - swap Amplify for Dampen" or "Caster - less spell damage"
	elseif ME.HealerInGroup() then
		st.want, st.reason = "AmplifyMagic", "Melee enemy - stronger heals on you"
	else
		st.reason = "Melee enemy - no ward needed solo"
	end
	if st.want and not ME.Known(st.want) then st.want = nil end
	return st
end

-- A suggestion when the wanted ward is missing (nil otherwise).
function ME.MagicWardAdvice()
	local st = ME.MagicWardState()
	if not st or not st.want or st.have == st.want or st.unknown then return nil end
	if st.want == "AmplifyMagic" and st.have then return nil end -- keep an existing Dampen
	if not ME.Ready(st.want) then return nil end
	return { key = st.want, reason = st.reason }
end

-- Best emergency button for the low-health alert (shown via a health curve).
local function panic()
	-- Nothing else can be cast while feared, charmed or asleep.
	if ME.db.reaction.forsaken and ME.Ready("WillOfTheForsaken") and ME.Controlled() == true then return "WillOfTheForsaken" end
	if ME.Ready("IceBarrier") and not ME.Remembered("IceBarrier") then return "IceBarrier" end
	if ME.Ready("IceBlock") then return "IceBlock" end
	if ME.OnCooldown("IceBlock") and ME.Ready("ColdSnap") then return "ColdSnap" end
	if ME.Ready("FrostNova") and S.aggro and close(1) then return "FrostNova" end
	if ME.Ready("ManaShield") and not ME.Remembered("ManaShield") then return "ManaShield" end
	if ME.Ready("Blink") then return "Blink" end
	return ME.FirstKnown("IceBlock", "IceBarrier", "ManaShield", "FrostNova", "Blink")
end

---------------------------------------------------------------------------
-- Entry point
---------------------------------------------------------------------------
local result = { queue = {}, reaction = nil, panic = nil, situation = "", oom = false }

function Rotation:Build()
	ME.State:Refresh()
	out, oom, situation = outBuf, false, S.inCombat and "COMBAT" or ""
	for i = #out, 1, -1 do out[i] = nil end

	if S.hasTarget then
		-- Never suggest clipping a channel the player has just started.
		if S.channeling and ME.Known(S.channeling) then
			out[1] = entry(1, S.channeling, "Channelling - don't clip")
		end

		-- Optional: Blizzard's own assistant, on clients that offer it.
		local used = false
		if ME.db.hud.useBlizzardAssist and C_AssistedCombat and C_AssistedCombat.GetNextCastSpell then
			local id = ME.Try(C_AssistedCombat.GetNextCastSpell, false)
			local key = id and ME.KeyForSpell(id)
			if key then
				used = add(key, "Blizzard assistant")
			end
		end
		if not used then
			local list = LISTS[ME.spec] or apprentice
			list()
		end
	elseif ME.db.hud.onlyWithTarget == false then
		noTarget()
	end

	result.queue = out
	result.oom = oom
	result.situation = (oom and #out > 0 and out[1].key == "Shoot") and "OOM" or situation
	result.reaction = reaction()
	result.panic = panic()
	return result
end
