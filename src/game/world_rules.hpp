/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (c) 2019-present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#pragma once

#include "creatures/creatures_definitions.hpp"
#include "game/game_definitions.hpp"

#ifndef USE_PRECOMPILED_HEADERS
	#include <optional>
	#include <string_view>
#endif

// Rules that change with the official world type (Optional, Open, Retro Open, Hardcore, Retro Hardcore).
// Sources: tibia.com manual 5.3 "Combat" and TibiaWiki/Fandom "Game_Worlds". Each function has an overload
// that takes the type, so it can be checked without a running game, and one that reads the current world.
namespace WorldRules {
	// Accepts the official names and the older Canary names (case is ignored).
	// optional-pvp|no-pvp, open-pvp|expert-pvp, retro-open-pvp|retro-pvp|pvp, hardcore-pvp|pvp-enforced, retro-hardcore-pvp.
	[[nodiscard]] std::optional<PvpWorldType_t> parseName(std::string_view name);
	[[nodiscard]] std::string_view configName(PvpWorldType_t type);
	[[nodiscard]] std::string_view displayName(PvpWorldType_t type);
	[[nodiscard]] std::string_view acceptedNames();
	[[nodiscard]] WorldType_t legacyWorldType(PvpWorldType_t type);

	[[nodiscard]] PvpWorldType_t current();

	// Skull system and unjustified points exist (Open and Retro Open).
	[[nodiscard]] bool hasSkulls(PvpWorldType_t type);
	[[nodiscard]] bool hasSkulls();

	// Party members see each other with a green skull (Retro Open only; removed from Open in 2013).
	[[nodiscard]] bool hasGreenPartySkull(PvpWorldType_t type);
	[[nodiscard]] bool hasGreenPartySkull();

	// White skull only by using Paralyse on an unmarked player (Retro Open); in Open any attack gives it.
	[[nodiscard]] bool whiteSkullOnlyByParalyse(PvpWorldType_t type);
	[[nodiscard]] bool whiteSkullOnlyByParalyse();

	// Expert Mode (dove, white hand, yellow hand, red fist), PvP frames and Join Aggression (Open only).
	[[nodiscard]] bool isExpertModeAvailable(PvpWorldType_t type);
	[[nodiscard]] bool isExpertModeAvailable();

	// PvP mode the world forces when Expert Mode is not available: red fist in Hardcore and Retro Hardcore,
	// dove elsewhere.
	[[nodiscard]] PvpMode_t fixedPvpMode(PvpWorldType_t type);
	[[nodiscard]] PvpMode_t fixedPvpMode();

	// Every attack gives a PZ block, also fighting back (Hardcore and Retro Hardcore: manual 5.3.12; Retro Open: tibia.com
	// support "Retro Open PvP Game World", "defending yourself by causing damage" gives PZ and logout block).
	[[nodiscard]] bool pzBlockOnAnyAttack(PvpWorldType_t type);
	[[nodiscard]] bool pzBlockOnAnyAttack();

	// Creating a field gives a PZ block besides the logout block (Retro Open: tibia.com support "Retro Open PvP Game
	// World", "creating a field spell leads to a protection zone block and a logout block").
	// ASSUMED(15.40): magic wall and wild growth count as fields here, as they already did for the logout block.
	[[nodiscard]] bool pzBlockOnFieldCreation(PvpWorldType_t type);
	[[nodiscard]] bool pzBlockOnFieldCreation();

	// Players can be walked through outside protection zones (Optional and Open).
	[[nodiscard]] bool canWalkThroughPlayers(PvpWorldType_t type);
	[[nodiscard]] bool canWalkThroughPlayers();

	// Experience reduction of each blessing, in percent: 8 in general, 6.31 in Retro Hardcore (tibia.com).
	[[nodiscard]] double blessingReductionPercent(PvpWorldType_t type);
	[[nodiscard]] double blessingReductionPercent();

	// Multiplier of the experience lost on death: 1.16 in Retro Hardcore ("16% harsher"), 1 elsewhere.
	[[nodiscard]] double deathPenaltyMultiplier(PvpWorldType_t type);
	[[nodiscard]] double deathPenaltyMultiplier();

	[[nodiscard]] bool isTwistOfFateAvailable(PvpWorldType_t type);
	[[nodiscard]] bool isTwistOfFateAvailable();

	[[nodiscard]] bool isDeathRedemptionAvailable(PvpWorldType_t type);
	[[nodiscard]] bool isDeathRedemptionAvailable();

	// Adventurer's Blessing (tibia.com manual): only characters of Open PvP worlds have it.
	[[nodiscard]] bool isAdventurersBlessingAvailable(PvpWorldType_t type);
	[[nodiscard]] bool isAdventurersBlessingAvailable();

	// Fair fight reduction of the death penalty (not in Retro Open nor Retro Hardcore).
	[[nodiscard]] bool hasFairFight(PvpWorldType_t type);
	[[nodiscard]] bool hasFairFight();

	// An unjustified kill is shared among everyone who caused damage in the last 5 minutes: a full kill each for up to 5,
	// then 5 kills split by damage (Open; tibia.com manual 5.3).
	[[nodiscard]] bool usesFractionalUnjustified(PvpWorldType_t type);
	[[nodiscard]] bool usesFractionalUnjustified();

	// Only two killers are punished per death, the one with most damage and the one with the last hit, each with a full
	// unjustified kill and the 15 minute PZ block (Retro Open; tibia.com support "Retro Open PvP Game World").
	[[nodiscard]] bool punishesOnlyTwoKillers(PvpWorldType_t type);
	[[nodiscard]] bool punishesOnlyTwoKillers();

	// A field made by a player hurts other players only for this many milliseconds after it is created
	// (5000 in Retro Open and Retro Hardcore); 0 = always.
	[[nodiscard]] int64_t playerFieldDamageWindowMs(PvpWorldType_t type);
	[[nodiscard]] int64_t playerFieldDamageWindowMs();

	// Players fight each other only in guild wars (Optional).
	[[nodiscard]] bool pvpOnlyInGuildWar(PvpWorldType_t type);
	[[nodiscard]] bool pvpOnlyInGuildWar();

	// Killing a player gives experience (Retro Hardcore).
	[[nodiscard]] bool givesPlayerKillExperience(PvpWorldType_t type);
	[[nodiscard]] bool givesPlayerKillExperience();
} // namespace WorldRules
