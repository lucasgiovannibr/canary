/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (c) 2019-present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#include "game/world_rules.hpp"

#include "game/game.hpp"
#include "utils/tools.hpp"

#ifndef USE_PRECOMPILED_HEADERS
	#include <string>
#endif

namespace WorldRules {
	std::optional<PvpWorldType_t> parseName(std::string_view name) {
		const auto lower = asLowerCaseString(std::string(name));
		if (lower == "optional-pvp" || lower == "no-pvp") {
			return PVP_WORLD_OPTIONAL;
		}
		if (lower == "open-pvp" || lower == "expert-pvp") {
			return PVP_WORLD_OPEN;
		}
		if (lower == "retro-open-pvp" || lower == "retro-pvp" || lower == "pvp") {
			return PVP_WORLD_RETRO_OPEN;
		}
		if (lower == "hardcore-pvp" || lower == "pvp-enforced") {
			return PVP_WORLD_HARDCORE;
		}
		if (lower == "retro-hardcore-pvp") {
			return PVP_WORLD_RETRO_HARDCORE;
		}
		return std::nullopt;
	}

	std::string_view configName(PvpWorldType_t type) {
		switch (type) {
			case PVP_WORLD_OPTIONAL:
				return "optional-pvp";
			case PVP_WORLD_OPEN:
				return "open-pvp";
			case PVP_WORLD_HARDCORE:
				return "hardcore-pvp";
			case PVP_WORLD_RETRO_HARDCORE:
				return "retro-hardcore-pvp";
			case PVP_WORLD_RETRO_OPEN:
			default:
				return "retro-open-pvp";
		}
	}

	std::string_view displayName(PvpWorldType_t type) {
		switch (type) {
			case PVP_WORLD_OPTIONAL:
				return "Optional PvP";
			case PVP_WORLD_OPEN:
				return "Open PvP";
			case PVP_WORLD_HARDCORE:
				return "Hardcore PvP";
			case PVP_WORLD_RETRO_HARDCORE:
				return "Retro Hardcore PvP";
			case PVP_WORLD_RETRO_OPEN:
			default:
				return "Retro Open PvP";
		}
	}

	std::string_view acceptedNames() {
		return "optional-pvp (no-pvp), open-pvp (expert-pvp), retro-open-pvp (retro-pvp, pvp), hardcore-pvp (pvp-enforced) and retro-hardcore-pvp";
	}

	WorldType_t legacyWorldType(PvpWorldType_t type) {
		switch (type) {
			case PVP_WORLD_OPTIONAL:
				return WORLD_TYPE_NO_PVP;
			case PVP_WORLD_HARDCORE:
			case PVP_WORLD_RETRO_HARDCORE:
				return WORLD_TYPE_PVP_ENFORCED;
			case PVP_WORLD_OPEN:
			case PVP_WORLD_RETRO_OPEN:
			default:
				return WORLD_TYPE_PVP;
		}
	}

	PvpWorldType_t current() {
		return g_game().getPvpWorldType();
	}

	bool hasSkulls(PvpWorldType_t type) {
		return type == PVP_WORLD_OPEN || type == PVP_WORLD_RETRO_OPEN;
	}
	bool hasSkulls() {
		return hasSkulls(current());
	}

	bool hasGreenPartySkull(PvpWorldType_t type) {
		return type == PVP_WORLD_RETRO_OPEN;
	}
	bool hasGreenPartySkull() {
		return hasGreenPartySkull(current());
	}

	bool whiteSkullOnlyByParalyse(PvpWorldType_t type) {
		return type == PVP_WORLD_RETRO_OPEN;
	}
	bool whiteSkullOnlyByParalyse() {
		return whiteSkullOnlyByParalyse(current());
	}

	bool isExpertModeAvailable(PvpWorldType_t type) {
		return type == PVP_WORLD_OPEN;
	}
	bool isExpertModeAvailable() {
		return isExpertModeAvailable(current());
	}

	PvpMode_t fixedPvpMode(PvpWorldType_t type) {
		return type == PVP_WORLD_HARDCORE || type == PVP_WORLD_RETRO_HARDCORE ? PVP_MODE_RED_FIST : PVP_MODE_DOVE;
	}
	PvpMode_t fixedPvpMode() {
		return fixedPvpMode(current());
	}

	bool pzBlockOnAnyAttack(PvpWorldType_t type) {
		return type == PVP_WORLD_HARDCORE || type == PVP_WORLD_RETRO_HARDCORE || type == PVP_WORLD_RETRO_OPEN;
	}
	bool pzBlockOnAnyAttack() {
		return pzBlockOnAnyAttack(current());
	}

	bool pzBlockOnFieldCreation(PvpWorldType_t type) {
		return type == PVP_WORLD_RETRO_OPEN;
	}
	bool pzBlockOnFieldCreation() {
		return pzBlockOnFieldCreation(current());
	}

	bool canWalkThroughPlayers(PvpWorldType_t type) {
		return type == PVP_WORLD_OPTIONAL || type == PVP_WORLD_OPEN;
	}
	bool canWalkThroughPlayers() {
		return canWalkThroughPlayers(current());
	}

	double blessingReductionPercent(PvpWorldType_t type) {
		return type == PVP_WORLD_RETRO_HARDCORE ? 6.31 : 8.0;
	}
	double blessingReductionPercent() {
		return blessingReductionPercent(current());
	}

	double deathPenaltyMultiplier(PvpWorldType_t type) {
		return type == PVP_WORLD_RETRO_HARDCORE ? 1.16 : 1.0;
	}
	double deathPenaltyMultiplier() {
		return deathPenaltyMultiplier(current());
	}

	bool isTwistOfFateAvailable(PvpWorldType_t type) {
		return type != PVP_WORLD_RETRO_OPEN && type != PVP_WORLD_RETRO_HARDCORE;
	}
	bool isTwistOfFateAvailable() {
		return isTwistOfFateAvailable(current());
	}

	bool isDeathRedemptionAvailable(PvpWorldType_t type) {
		return type != PVP_WORLD_RETRO_HARDCORE;
	}
	bool isDeathRedemptionAvailable() {
		return isDeathRedemptionAvailable(current());
	}

	bool isAdventurersBlessingAvailable(PvpWorldType_t type) {
		return type == PVP_WORLD_OPEN;
	}
	bool isAdventurersBlessingAvailable() {
		return isAdventurersBlessingAvailable(current());
	}

	bool hasFairFight(PvpWorldType_t type) {
		return type != PVP_WORLD_RETRO_OPEN && type != PVP_WORLD_RETRO_HARDCORE;
	}
	bool hasFairFight() {
		return hasFairFight(current());
	}

	bool usesFractionalUnjustified(PvpWorldType_t type) {
		return type == PVP_WORLD_OPEN;
	}
	bool usesFractionalUnjustified() {
		return usesFractionalUnjustified(current());
	}

	bool punishesOnlyTwoKillers(PvpWorldType_t type) {
		return type == PVP_WORLD_RETRO_OPEN;
	}
	bool punishesOnlyTwoKillers() {
		return punishesOnlyTwoKillers(current());
	}

	int64_t playerFieldDamageWindowMs(PvpWorldType_t type) {
		return type == PVP_WORLD_RETRO_OPEN || type == PVP_WORLD_RETRO_HARDCORE ? 5000 : 0;
	}
	int64_t playerFieldDamageWindowMs() {
		return playerFieldDamageWindowMs(current());
	}

	bool pvpOnlyInGuildWar(PvpWorldType_t type) {
		return type == PVP_WORLD_OPTIONAL;
	}
	bool pvpOnlyInGuildWar() {
		return pvpOnlyInGuildWar(current());
	}

	bool givesPlayerKillExperience(PvpWorldType_t type) {
		return type == PVP_WORLD_RETRO_HARDCORE;
	}
	bool givesPlayerKillExperience() {
		return givesPlayerKillExperience(current());
	}
} // namespace WorldRules
