/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (©) 2019–present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#pragma once

#include "creatures/creatures_definitions.hpp"
#include "utils/utils_definitions.hpp"

// The stances (15.25) that change the numbers of the spells of the player. Exclusivity, cooldown and persistence are in
// data/scripts/eventcallbacks/creature/on_combat_stances.lua, which turns them on and off here.
//
// Master of Flames / Thunder / Decay: +4% base power / +4% critical chance / +30% critical extra damage for the spells of
// the element, and a spell of the element converts the next spell of another element. Only spells (never runes) of fire,
// energy and death take part.
// Elemental Synthesis: 10% of the magic level as additional ice and earth magic level.
// Divine Defiance: 6% of the distance fighting as additional holy and healing magic level.
class PlayerStances {
public:
	static constexpr int32_t MASTER_CRITICAL_CHANCE = 400; // 4%, in hundredths
	static constexpr int32_t MASTER_CRITICAL_DAMAGE = 3000; // 30%, in hundredths
	static constexpr double MASTER_BASE_POWER = 0.04;

	// Returns false when the name is not of a stance handled here.
	bool set(const std::string &name, bool active) {
		if (name == "Elemental Synthesis") {
			m_elementalSynthesis = active;
			return true;
		}
		if (name == "Divine Defiance") {
			m_divineDefiance = active;
			return true;
		}

		CombatType_t element = COMBAT_NONE;
		if (name == "Master of Flames") {
			element = COMBAT_FIREDAMAGE;
		} else if (name == "Master of Thunder") {
			element = COMBAT_ENERGYDAMAGE;
		} else if (name == "Master of Decay") {
			element = COMBAT_DEATHDAMAGE;
		} else {
			return false;
		}

		if (active) {
			m_element = element;
		} else if (m_element == element) {
			m_element = COMBAT_NONE;
		}
		// switching the stance drops the conversion that was waiting
		m_armed = COMBAT_NONE;
		return true;
	}

	static bool isStanceElement(CombatType_t type) {
		return type == COMBAT_FIREDAMAGE || type == COMBAT_ENERGYDAMAGE || type == COMBAT_DEATHDAMAGE;
	}

	bool isElement(CombatType_t type) const {
		return m_element != COMBAT_NONE && m_element == type;
	}

	// Called when the player casts a spell. All the hits of that cast, also the late ones (chains, echoes), share the
	// decision made by the first of them.
	void beginCast(const std::string &spellName) {
		m_pendingCast = spellName;
		m_converted.erase(spellName);
	}

	// Element that replaces the one of the spell, or COMBAT_NONE.
	CombatType_t resolveConversion(const std::string &spellName, CombatType_t type) {
		if (spellName.empty() || !isStanceElement(type)) {
			return COMBAT_NONE;
		}

		if (m_pendingCast == spellName) {
			m_pendingCast.clear();
			if (m_armed != COMBAT_NONE && type != m_armed) {
				// ASSUMED(15.40): a converted spell does not prepare another conversion
				m_converted[spellName] = m_armed;
				m_armed = COMBAT_NONE;
			} else if (isElement(type)) {
				m_armed = m_element;
			}
		}

		const auto it = m_converted.find(spellName);
		return it != m_converted.end() ? it->second : COMBAT_NONE;
	}

	int32_t getMagicLevelBonus(CombatType_t type, uint32_t magicLevel, uint32_t distanceSkill) const {
		// ASSUMED(15.40): rounded down
		if (m_elementalSynthesis && (type == COMBAT_ICEDAMAGE || type == COMBAT_EARTHDAMAGE)) {
			return static_cast<int32_t>(magicLevel * 10 / 100);
		}
		if (m_divineDefiance && (type == COMBAT_HOLYDAMAGE || type == COMBAT_HEALING)) {
			return static_cast<int32_t>(distanceSkill * 6 / 100);
		}
		return 0;
	}

	// The effects of the sorcerer spells have a version in the colour of each element of the stances (sprites of the 15.40
	// assets). ASSUMED(15.40): the pairs come from the drawings; the fire waves, the Death Echo and the death Lightning are
	// known. An effect without a version stays as it is.
	static uint16_t getConvertedEffect(uint16_t effect, CombatType_t element) {
		struct Versions {
			uint16_t original, fire, energy, death;
		};
		static constexpr Versions versions[] = {
			{ CONST_ME_HITBYFIRE, CONST_ME_HITBYFIRE, CONST_ME_FIRE_PURPLE, CONST_ME_FIRE_BLACK },
			{ CONST_ME_FIREATTACK, CONST_ME_FIREATTACK, CONST_ME_FIREATTACK_PURPLE, CONST_ME_FIREATTACK_BLACK },
			{ CONST_ME_FIREAREA, CONST_ME_FIREAREA, CONST_ME_FIREAREA_PURPLE, CONST_ME_FIREAREA_BLACK },
			{ CONST_ME_ENERGYAREA, CONST_ME_ENERGYAREA_ORANGE, CONST_ME_ENERGYAREA, CONST_ME_ENERGYAREA_BLACK },
			{ CONST_ME_ENERGYHIT, CONST_ME_YELLOWENERGY, CONST_ME_ENERGYHIT, CONST_ME_OUTBURST_WHITE },
			{ CONST_ME_BIGCLOUDS, CONST_ME_BIGCLOUDS_ORANGE, CONST_ME_BIGCLOUDS, CONST_ME_BIGCLOUDS_BLACK },
			{ CONST_ME_MORTAREA, CONST_ME_MORTAREA_ORANGE, CONST_ME_MORTAREA_PURPLE, CONST_ME_MORTAREA },
			{ CONST_ME_DEATH_ECHO, CONST_ME_DEATH_ECHO_ORANGE, CONST_ME_DEATH_ECHO_PURPLE, CONST_ME_DEATH_ECHO },
			{ CONST_ME_CHAIN_LIGHTNING_ENERGY, CONST_ME_ORANGE_ENERGY_SPARK, CONST_ME_CHAIN_LIGHTNING_ENERGY, CONST_ME_WHITE_ENERGY_SPARK },
		};
		for (const auto &version : versions) {
			if (version.original == effect) {
				switch (element) {
					case COMBAT_FIREDAMAGE:
						return version.fire;
					case COMBAT_ENERGYDAMAGE:
						return version.energy;
					case COMBAT_DEATHDAMAGE:
						return version.death;
					default:
						return effect;
				}
			}
		}
		return effect;
	}

	// ASSUMED(15.40): the missile is the one of the strikes of the new element
	static uint16_t getConvertedMissile(uint16_t missile, CombatType_t element) {
		if (missile != CONST_ANI_FIRE && missile != CONST_ANI_ENERGY && missile != CONST_ANI_DEATH) {
			return missile;
		}
		switch (element) {
			case COMBAT_FIREDAMAGE:
				return CONST_ANI_FIRE;
			case COMBAT_ENERGYDAMAGE:
				return CONST_ANI_ENERGY;
			case COMBAT_DEATHDAMAGE:
				return CONST_ANI_DEATH;
			default:
				return missile;
		}
	}

private:
	CombatType_t m_element = COMBAT_NONE;
	CombatType_t m_armed = COMBAT_NONE;
	std::string m_pendingCast;
	std::unordered_map<std::string, CombatType_t> m_converted;
	bool m_elementalSynthesis = false;
	bool m_divineDefiance = false;
};
