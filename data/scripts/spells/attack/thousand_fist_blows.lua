-- Thousand Fist Blows (15.25): a builder spell that hits the target and the area around it with physical damage, scales
-- with the weapon and fist fighting. Base power 62. It has no aiming modes: it needs a target (the range is not confirmed).
local SPELL_BASE_POWER = 62

local combat = Combat()
combat:setParameter(COMBAT_PARAM_TYPE, COMBAT_PHYSICALDAMAGE)
combat:setParameter(COMBAT_PARAM_EFFECT, CONST_ME_THOUSAND_FIST_BLOWS)
combat:setArea(createCombatArea(AREA_CIRCLE3X3))

function onGetFormulaValues(player, skill, attack, factor)
	local damage = SPELL_BASE_POWER * (skill / 100) * (attack / 10) + player:calculateFlatDamageHealing()
	return -(damage - damage / 10), -(damage + damage / 10)
end

combat:setCallback(CALLBACK_PARAM_SKILLVALUE, "onGetFormulaValues")

local spell = Spell("instant")

function spell.onCastSpell(creature, var)
	return combat:execute(creature, var)
end

spell:group("attack")
spell:id(302)
spell:name("Thousand Fist Blows")
spell:words("exori mas amp pug")
spell:castSound(SOUND_EFFECT_TYPE_SPELL_OR_RUNE)
spell:level(120)
spell:mana(145)
spell:isAggressive(true)
spell:isPremium(true)
spell:needTarget(true)
spell:range(1)
spell:cooldown(8 * 1000)
spell:groupCooldown(2 * 1000)
spell:monkSpellType(MonkSpell_Builder)
spell:vocation("monk;true", "exalted monk;true")
spell:register()
