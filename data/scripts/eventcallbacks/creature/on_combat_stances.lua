-- Effects of the stances of the 15.25/15.40 (spells in data/scripts/spells/support). The state of each stance is in
-- _G.ActiveStances[playerId][name], toggled by the spell. The damage is changed here, in the creatureOnCombat callback, which
-- runs after the critical hit was decided; so the critical parts are approximations (see the comments).
--
--   Master of Flames / Thunder / Decay: +4% base damage / +4% critical chance / +30% critical extra damage of the natural spells
--     of the element, and the next spell of another element is converted after a spell of the element is cast.
--     Lord of Destruction (Revelation perk of the sorcerer, stage 1/2/3, official planner 15.40) is added to these:
--     +2/3/4% fire damage, +2/3/4% critical chance and +15/25.5/30% critical extra damage (ASSUMED(15.40): additive).
--   Elemental Synthesis: 10% of the magic level as additional ice and earth magic level.
--   Divine Defiance: 6% of the distance fighting as holy and healing magic level (the 12% dodge is in the StanceDodge event).
--   Shared Conservation: +10% self healing; Heal Friend and Nature's Embrace heal a second party member for 30%.
--   Aura of Sapped Strength / Exposed Weakness: spells, runes and auto attacks apply -10% damage dealt / +8% damage received.
_G.ActiveStances = _G.ActiveStances or {}
_G.StanceSpellContext = _G.StanceSpellContext or {}

-- Rules of the stances (wiki, Stance Spells): a player has only one stance active at a time, except the sorcerers, that
-- have one elemental and one crippling stance. The stances share the "stance" group cooldown: after one is cast, all of them
-- wait for the cooldown of that stance. The wheel and the old spells are not part of these sets.
_G.StanceGroup = _G.StanceGroup or {}
StanceGroup.sets = {
	{ "Master of Decay", "Master of Flames", "Master of Thunder" }, -- elemental (sorcerer)
	{ "Aura of Sapped Strength", "Aura of Exposed Weakness" }, -- crippling (sorcerer)
	{ "Elemental Synthesis", "Shared Conservation" }, -- druid
	{ "Blood Rage", "Protector" }, -- knight
	{ "Sharpshooter", "Divine Defiance" }, -- paladin
}
-- The stances that are an attribute buff of the player: the state is the condition itself (it is lost on death), the
-- spell adds it and this file removes it.
StanceGroup.conditions = {
	["Blood Rage"] = AttrSubId_BloodRageProtector,
	["Protector"] = AttrSubId_BloodRageProtector,
	["Sharpshooter"] = AttrSubId_Sharpshooter,
}
StanceGroup.lastCast = StanceGroup.lastCast or {}

local function conditionActive(player, name)
	local subId = StanceGroup.conditions[name]
	return subId ~= nil and player:getCondition(CONDITION_ATTRIBUTES, CONDITIONID_COMBAT, subId) ~= nil
end

local function isActive(player, stances, name)
	if StanceGroup.conditions[name] then
		return conditionActive(player, name)
	end
	return stances[name] == true
end

local function deactivate(player, stances, name)
	stances[name] = nil
	local subId = StanceGroup.conditions[name]
	if subId and conditionActive(player, name) then
		player:removeCondition(CONDITION_ATTRIBUTES, CONDITIONID_COMBAT, subId)
	end
end

-- Casts a stance: checks the cooldown of the group, turns the others of its set off and toggles it.
-- Returns false (with the message) when it could not be cast, otherwise true and whether the stance is now active (the
-- spells of the stances that are buffs add their condition when it is).
function StanceGroup.toggle(player, name, cooldown)
	local playerId = player:getId()
	local now = systemTime()
	local last = StanceGroup.lastCast[playerId]
	if last and now - last.time < last.cooldown then
		player:sendCancelMessage("You are exhausted.")
		player:getPosition():sendMagicEffect(CONST_ME_POFF)
		return false
	end

	local stances = _G.ActiveStances[playerId] or {}
	_G.ActiveStances[playerId] = stances
	local activating = not isActive(player, stances, name)
	if activating then
		for _, set in ipairs(StanceGroup.sets) do
			for _, member in ipairs(set) do
				if member == name then
					for _, other in ipairs(set) do
						deactivate(player, stances, other)
					end
				end
			end
		end
		stances[name] = true
	else
		deactivate(player, stances, name)
	end
	StanceGroup.lastCast[playerId] = { time = now, cooldown = cooldown }
	player:sendTextMessage(MESSAGE_LOOK, name .. (activating and " activated." or " deactivated."))
	return true, activating
end

local MASTER_ELEMENT = {
	["Master of Flames"] = COMBAT_FIREDAMAGE,
	["Master of Thunder"] = COMBAT_ENERGYDAMAGE,
	["Master of Decay"] = COMBAT_DEATHDAMAGE,
}

local CONVERSION_WINDOW = 150 -- ms: the hits of one cast reach the targets one after the other
local AURA_SAP_SUBID = 77001
local AURA_EXPOSE_SUBID = 77002
local SECONDARY_HEAL_PERCENT = 30
local SELF_HEAL_BONUS = 10

-- Lord of Destruction: extra of each Master, by stage
local LORD_FLAMES = { 0.02, 0.03, 0.04 }
local LORD_THUNDER = { 2, 3, 4 }
local LORD_DECAY = { 0.15, 0.255, 0.30 }

local function lordStage(player)
	local stage = player:revelationStageWOD("Lord of Destruction")
	if type(stage) ~= "number" then
		return 0
	end
	return math.min(3, math.max(0, stage))
end

local converting = {} -- playerId -> { armed = element, convertedAt = ms, element = element }

local function active(player, name)
	local stances = _G.ActiveStances[player:getId()]
	return stances ~= nil and stances[name] == true
end

-- Share of the damage of a spell that depends on the magic level (the average of the new spells is level / 5 + magic level * power / 26).
local function magicLevelShare(player)
	local magic = player:getMagicLevel()
	local scaled = magic * 3.85
	local total = player:getLevel() / 5 + scaled
	return total > 0 and scaled / total or 0
end

local function criticalBonus(player)
	local base = 0.1
	local ok, value = pcall(function()
		return configManager.getFloat(configKeys.PLAYER_BASE_CRITICAL_DAMAGE)
	end)
	if ok and type(value) == "number" then
		base = value
	end
	return base + player:getSkillLevel(SKILL_CRITICAL_HIT_DAMAGE) / 10000
end

local function scale(damage, factor)
	for _, entry in ipairs({ damage.primary, damage.secondary }) do
		if entry and tonumber(entry.value) and entry.value ~= 0 then
			entry.value = math.floor(entry.value * factor)
		end
	end
end

-- The Masters: bonus of the natural spells of the element and conversion of the next spell of another element.
local function applyMasters(caster, damage)
	local type = damage.primary.type
	local state = converting[caster:getId()]
	if not state then
		state = {}
		converting[caster:getId()] = state
	end
	local now = systemTime()

	-- the next spell of another element becomes the element of the stance (all the hits of that cast)
	if state.element and now - state.convertedAt <= CONVERSION_WINDOW and type ~= state.element then
		damage.primary.type = state.element
		state.convertedAt = now
		return
	end
	if state.armed and type ~= state.armed and type ~= COMBAT_HEALING then
		damage.primary.type = state.armed
		state.element = state.armed
		state.convertedAt = now
		state.armed = nil
		return
	end

	for name, element in pairs(MASTER_ELEMENT) do
		if type == element and active(caster, name) then
			if name == "Master of Flames" then
				scale(damage, 1.04 + (lordStage(caster) > 0 and LORD_FLAMES[lordStage(caster)] or 0))
			elseif name == "Master of Thunder" then
				-- +4% critical chance: an extra roll that applies the critical bonus of the player
				if not damage.critical and math.random(100) <= 4 + (lordStage(caster) > 0 and LORD_THUNDER[lordStage(caster)] or 0) then
					damage.critical = true
					scale(damage, 1 + criticalBonus(caster))
				end
			elseif name == "Master of Decay" and damage.critical then
				-- +30% critical extra damage: only the extra part of the critical hit grows
				local bonus = criticalBonus(caster)
				scale(damage, (1 + bonus * (1.3 + (lordStage(caster) > 0 and LORD_DECAY[lordStage(caster)] or 0))) / (1 + bonus))
			end
			state.armed = element
		end
	end
end

-- Other party member with the lowest health that is not the original target of the heal.
local function secondaryHealTarget(caster, original)
	local party = caster:getParty()
	if not party then
		return nil
	end
	local members = party:getMembers()
	members[#members + 1] = party:getLeader()
	local best, bestRatio
	for _, member in ipairs(members) do
		if member ~= caster and member ~= original and member:getPosition():getDistance(caster:getPosition()) <= 7 then
			local ratio = member:getHealth() / math.max(1, member:getMaxHealth())
			if not bestRatio or ratio < bestRatio then
				best, bestRatio = member, ratio
			end
		end
	end
	return best
end

local function applyAuras(caster, target)
	if not target:isMonster() or target:getMaster() then
		return
	end
	if active(caster, "Aura of Sapped Strength") then
		local condition = Condition(CONDITION_ATTRIBUTES)
		condition:setParameter(CONDITION_PARAM_SUBID, AURA_SAP_SUBID)
		condition:setParameter(CONDITION_PARAM_TICKS, 16000)
		condition:setParameter(CONDITION_PARAM_BUFF_DAMAGEDEALT, 90)
		target:addCondition(condition)
	end
	if active(caster, "Aura of Exposed Weakness") then
		local condition = Condition(CONDITION_ATTRIBUTES)
		condition:setParameter(CONDITION_PARAM_SUBID, AURA_EXPOSE_SUBID)
		condition:setParameter(CONDITION_PARAM_TICKS, 16000)
		condition:setParameter(CONDITION_PARAM_BUFF_DAMAGERECEIVED, 108)
		target:addCondition(condition)
	end
end

local callback = EventCallback("StancesCreatureOnCombat")

function callback.creatureOnCombat(caster, target, damage)
	if not caster or not target or not damage or not caster:isPlayer() then
		return
	end
	local stances = _G.ActiveStances[caster:getId()]
	if not stances then
		return
	end
	local type = damage.primary.type
	local isSpell = damage.origin == ORIGIN_SPELL

	if type == COMBAT_HEALING then
		if not isSpell then
			return
		end
		local factor = 1
		if stances["Shared Conservation"] and caster == target then
			factor = factor + SELF_HEAL_BONUS / 100
		end
		if stances["Divine Defiance"] then
			local distance = caster:getSkillLevel(SKILL_DISTANCE)
			local total = caster:getLevel() / 5 + caster:getMagicLevel() * 3.85
			factor = factor + (total > 0 and (distance * 0.06 * 3.85) / total or 0)
		end
		if factor ~= 1 then
			scale(damage, factor)
		end
		-- Heal Friend and Nature's Embrace: a second party member receives 30% of the heal
		local context = _G.StanceSpellContext[caster:getId()]
		if stances["Shared Conservation"] and context and caster ~= target and target:isPlayer() then
			local secondary = secondaryHealTarget(caster, target)
			if secondary then
				secondary:addHealth(math.floor(damage.primary.value * SECONDARY_HEAL_PERCENT / 100))
				secondary:getPosition():sendMagicEffect(CONST_ME_MAGIC_BLUE)
			end
		end
		return
	end

	if isSpell then
		applyMasters(caster, damage)
		type = damage.primary.type

		local factor = 1
		local share = magicLevelShare(caster)
		if stances["Elemental Synthesis"] and (type == COMBAT_ICEDAMAGE or type == COMBAT_EARTHDAMAGE) then
			factor = factor + 0.10 * share
		end
		if stances["Divine Defiance"] and type == COMBAT_HOLYDAMAGE then
			local magic = math.max(1, caster:getMagicLevel())
			factor = factor + (caster:getSkillLevel(SKILL_DISTANCE) * 0.06 / magic) * share
		end
		if factor ~= 1 then
			scale(damage, factor)
		end
	end

	applyAuras(caster, target)
end

callback:register()

-- Divine Defiance: 12% dodge against enemies that are not adjacent.
local dodge = CreatureEvent("StanceDodge")

function dodge.onHealthChange(creature, attacker, primaryDamage, primaryType, secondaryDamage, secondaryType, origin)
	if attacker and creature:isPlayer() and primaryType ~= COMBAT_HEALING and _G.ActiveStances[creature:getId()] and _G.ActiveStances[creature:getId()]["Divine Defiance"] then
		if attacker:getPosition():getDistance(creature:getPosition()) > 1 and math.random(100) <= 12 then
			creature:getPosition():sendMagicEffect(CONST_ME_POFF)
			return 0, primaryType, 0, secondaryType
		end
	end
	return primaryDamage, primaryType, secondaryDamage, secondaryType
end

dodge:register()

-- Clears the stances of the player that logs out.
local logout = CreatureEvent("StanceLogout")

function logout.onLogout(player)
	for _, subId in pairs(StanceGroup.conditions) do
		player:removeCondition(CONDITION_ATTRIBUTES, CONDITIONID_COMBAT, subId)
	end
	_G.ActiveStances[player:getId()] = nil
	converting[player:getId()] = nil
	_G.StanceSpellContext[player:getId()] = nil
	StanceGroup.lastCast[player:getId()] = nil
	return true
end

logout:register()
