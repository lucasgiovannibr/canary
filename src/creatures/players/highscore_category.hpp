/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (©) 2019–present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#pragma once

// What the player asked for in the Highscores window (0xB1): it goes back with the answer.
struct HighscoreSelection {
	std::string world; // empty: all game worlds; "OWN": the world of the player
	std::vector<uint8_t> worldTypes; // PvpWorldType_t; empty: any
	int8_t battlEye = -1; // -1: any
	bool ownRank = false;
};

struct HighscoreCategory {
	HighscoreCategory(std::string name, uint8_t id) :
		m_name(std::move(name)),
		m_id(id) { }

	std::string m_name;
	uint8_t m_id;
};
