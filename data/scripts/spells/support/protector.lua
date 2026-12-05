-- Protector (15.25): a stance of the knight. Grants 30% shielding and reduces the damage taken and the damage done by 15%.
-- It lasts until it is switched off or replaced by the other stance (see StanceGroup in on_combat_stances.lua).
local combat = Combat()
combat:setParameter(COMBAT_PARAM_EFFECT, CONST_ME_MAGIC_GREEN)
combat:setParameter(COMBAT_PARAM_AGGRESSIVE, false)

local spell = Spell("instant")

function spell.onCastSpell(creature, variant)
	local ok, activating = StanceGroup.toggle(creature, "Protector", 2 * 1000)
	if not ok then
		return false
	end
	if activating then
		local condition = Condition(CONDITION_ATTRIBUTES)
		condition:setParameter(CONDITION_PARAM_SUBID, AttrSubId_BloodRageProtector)
		condition:setParameter(CONDITION_PARAM_TICKS, -1)
		condition:setParameter(CONDITION_PARAM_SKILL_SHIELDPERCENT, 130)
		condition:setParameter(CONDITION_PARAM_BUFF_DAMAGEDEALT, 85)
		condition:setParameter(CONDITION_PARAM_BUFF_DAMAGERECEIVED, 85)
		condition:setParameter(CONDITION_PARAM_BUFF_SPELL, true)
		creature:addCondition(condition)
	end
	return combat:execute(creature, variant)
end

spell:name("Protector")
spell:words("utamo tempo")
spell:group("support", "virtue") -- 11 is SPELLGROUP_STANCE in the official client (spells.json)
spell:vocation("knight;true", "elite knight;true")
spell:castSound(SOUND_EFFECT_TYPE_SPELL_PROTECTOR)
spell:id(132)
spell:cooldown(2 * 1000)
spell:groupCooldown(2 * 1000, 2 * 1000)
spell:level(20)
spell:mana(20)
spell:isSelfTarget(true)
spell:isAggressive(false)
spell:isPremium(true)

spell:register()
