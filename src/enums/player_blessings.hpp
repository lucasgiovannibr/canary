/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (©) 2019–present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#pragma once

#ifndef USE_PRECOMPILED_HEADERS
	#include <cstdint>
#endif

enum class Blessings : uint8_t {
	TwistOfFate = 1,
	TheWisdomOfSolitude = 2,
	TheSparkOfThePhoenix = 3,
	TheFireOfTheSuns = 4,
	TheSpiritualShielding = 5,
	TheEmbraceOfTibia = 6,
	HearthOfTheMountain = 7,
	BloodOfTheMountain = 8
};

// How a blessing changed, in the history of the blessings window (0x9B). DEATH and REDEMPTION are shown as losses.
enum class BlessingHistory_t : uint8_t {
	Death = 0,
	Npc = 1,
	Charm = 2,
	Store = 3,
	Compensation = 4,
	Redemption = 5,
	Refund = 6
};

// u8 of the death window (0x28)
enum class DeathWindow_t : uint8_t {
	Regular = 0,
	PvpWithAdventurersBlessing = 1,
	NoPenaltyZone = 2
};
