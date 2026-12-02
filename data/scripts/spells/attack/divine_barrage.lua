-- Divine Barrage (15.25): hits the target and the area around it with holy damage, scales with magic level.
-- Base power 130, same area as the Diamond Arrow.
local SPELL_BASE_POWER = 130

local combat = Combat()
combat:setParameter(COMBAT_PARAM_TYPE, COMBAT_HOLYDAMAGE)
combat:setParameter(COMBAT_PARAM_EFFECT, CONST_ME_DIVINE_BARRAGE)
combat:setParameter(COMBAT_PARAM_DISTANCEEFFECT, CONST_ANI_SMALLHOLY)
combat:setArea(createCombatArea({
	{ 0, 1, 1, 1, 0 },
	{ 1, 1, 1, 1, 1 },
	{ 1, 1, 3, 1, 1 },
	{ 1, 1, 1, 1, 1 },
	{ 0, 1, 1, 1, 0 },
}))

-- The magic damage model of the new spells: an average of base power / 26 for each magic level.
function onGetFormulaValues(player, level, maglevel)
	local average = (level / 5) + maglevel * (SPELL_BASE_POWER / 26)
	return -(average * 0.9), -(average * 1.1)
end

combat:setCallback(CALLBACK_PARAM_LEVELMAGICVALUE, "onGetFormulaValues")

local spell = Spell("instant")

function spell.onCastSpell(creature, var)
	return combat:execute(creature, var)
end

spell:group("attack")
spell:id(299)
spell:name("Divine Barrage")
spell:words("exori dir san")
spell:castSound(SOUND_EFFECT_TYPE_SPELL_OR_RUNE)
spell:level(70)
spell:mana(175)
spell:isPremium(true)
spell:range(7)
spell:needTarget(true)
spell:blockWalls(true)
spell:cooldown(4 * 1000)
spell:groupCooldown(2 * 1000)

spell:vocation("paladin;true", "royal paladin;true")
spell:register()
