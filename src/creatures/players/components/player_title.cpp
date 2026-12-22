/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (©) 2019–present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

// Player.hpp already includes the title
#include "creatures/players/player.hpp"

#include "creatures/appearance/mounts/mounts.hpp"
#include "creatures/monsters/monsters.hpp"
#include "enums/account_group_type.hpp"
#include "game/game.hpp"
#include "io/io_bosstiary.hpp"
#include "kv/kv.hpp"
#include "enums/account_group_type.hpp"

PlayerTitle::PlayerTitle(Player &player) :
	m_player(player) { }

bool PlayerTitle::isTitleUnlocked(uint8_t id) const {
	if (id == 0) {
		return false;
	}

	if (auto it = std::ranges::find_if(m_titlesUnlocked, [id](auto title_it) {
			return title_it.first.m_id == id;
		});
	    it != m_titlesUnlocked.end()) {
		return true;
	}

	return false;
}

bool PlayerTitle::manage(bool canAdd, uint8_t id, uint32_t timestamp /* = 0*/) {
	const Title &title = g_game().getTitleById(id);
	if (title.m_id == 0) {
		return false;
	}

	if (!canAdd) {
		if (!title.m_permanent) {
			remove(title);
		}
		return false;
	}

	if (isTitleUnlocked(id)) {
		return false;
	}

	int toSaveTimeStamp = timestamp != 0 ? timestamp : (OTSYS_TIME() / 1000);
	getUnlockedKV()->set(title.m_maleName, toSaveTimeStamp);
	m_titlesUnlocked.emplace_back(title, toSaveTimeStamp);
	m_titlesUnlocked.shrink_to_fit();
	g_logger().debug("[{}] - Added title: {}", __FUNCTION__, title.m_maleName);

	return true;
}

void PlayerTitle::remove(const Title &title) {
	auto id = title.m_id;
	if (!isTitleUnlocked(id)) {
		return;
	}

	auto it = std::ranges::find_if(m_titlesUnlocked, [id](auto title_it) {
		return title_it.first.m_id == id;
	});

	if (it == m_titlesUnlocked.end()) {
		return;
	}

	getUnlockedKV()->remove(title.m_maleName);
	m_titlesUnlocked.erase(it);
	if (getCurrentTitle() == id) {
		setCurrentTitle(0);
	}
	m_titlesUnlocked.shrink_to_fit();
	g_logger().debug("[{}] - Removed title: {}", __FUNCTION__, title.m_maleName);
}

const std::vector<std::pair<Title, uint32_t>> &PlayerTitle::getUnlockedTitles() {
	return m_titlesUnlocked;
}

uint8_t PlayerTitle::getCurrentTitle() const {
	const auto title = m_player.kv()->scoped("titles")->get("current-title");
	return title ? static_cast<uint8_t>(title->getNumber()) : 0;
}

void PlayerTitle::setCurrentTitle(uint8_t id) const {
	m_player.kv()->scoped("titles")->set("current-title", id != 0 && isTitleUnlocked(id) ? id : 0);
}

std::string PlayerTitle::getCurrentTitleName() const {
	const auto currentTitle = getCurrentTitle();
	if (currentTitle == 0) {
		return "";
	}

	const auto &title = g_game().getTitleById(currentTitle);
	if (title.m_id == 0) {
		return "";
	}

	return getNameBySex(m_player.getSex(), title.m_maleName, title.m_femaleName);
}

const std::string &PlayerTitle::getNameBySex(PlayerSex_t sex, const std::string &male, const std::string &female) {
	return sex == PLAYERSEX_FEMALE && !female.empty() ? female : male;
}

void PlayerTitle::checkAndUpdateNewTitles() {
	Benchmark bm_checkTitles;
	// Before the checks: a temporary title is only taken away, and an old one only keeps its date, if it is known here.
	loadUnlockedTitles();
	for (const auto &title : g_game().getTitles()) {
		switch (title.m_type) {
			case CyclopediaTitle_t::NOTHING:
				break;
			case CyclopediaTitle_t::GOLD:
				manage(checkGold(title.m_amount), title.m_id);
				break;
			case CyclopediaTitle_t::MOUNTS:
				manage(checkMount(title.m_amount), title.m_id);
				break;
			case CyclopediaTitle_t::OUTFITS:
				manage(checkOutfit(title.m_amount), title.m_id);
				break;
			case CyclopediaTitle_t::LEVEL:
				manage(checkLevel(title.m_amount), title.m_id);
				break;
			case CyclopediaTitle_t::HIGHSCORES:
				manage(checkHighscore(title.m_skill), title.m_id);
				break;
			case CyclopediaTitle_t::BESTIARY:
				manage(checkBestiary(title.m_race), title.m_id);
				break;
			case CyclopediaTitle_t::BOSSTIARY:
				manage(checkBosstiary(title.m_race, title.m_amount), title.m_id);
				break;
			case CyclopediaTitle_t::DAILY_REWARD:
				manage(checkLoginStreak(title.m_amount), title.m_id);
				break;
			case CyclopediaTitle_t::TASK:
				manage(checkTask(title.m_amount), title.m_id);
				break;
			case CyclopediaTitle_t::MAP:
				// manage(checkMap(title.m_amount), title.m_id);
				break;
			case CyclopediaTitle_t::OTHERS:
				manage(checkOther(title.m_maleName), title.m_id);
				break;
		}
	}

	g_logger().debug("Checking and updating titles of player {} took {} milliseconds.", m_player.getName(), bm_checkTitles.duration());
}

void PlayerTitle::loadUnlockedTitles() {
	m_titlesUnlocked.clear();
	const auto &unlockedTitles = getUnlockedKV()->keys();
	g_logger().debug("[{}] - Loading unlocked titles: {}", __FUNCTION__, unlockedTitles.size());
	for (const auto &titleName : unlockedTitles) {
		const Title &title = g_game().getTitleByName(titleName);
		if (title.m_id == 0) {
			g_logger().error("[{}] - Title {} not found.", __FUNCTION__, titleName);
			continue;
		}

		m_titlesUnlocked.emplace_back(title, getUnlockedKV()->get(titleName)->getNumber());
	}
}

const std::shared_ptr<KV> &PlayerTitle::getUnlockedKV() {
	if (m_titleUnlockedKV == nullptr) {
		m_titleUnlockedKV = m_player.kv()->scoped("titles")->scoped("unlocked");
	}

	return m_titleUnlockedKV;
}

// Title Calculate Functions
bool PlayerTitle::checkGold(uint32_t amount) const {
	return m_player.getBankBalance() >= amount;
}

bool PlayerTitle::checkMount(uint32_t amount) const {
	uint32_t total = 0;
	for (const auto &mount : g_game().mounts->getMounts()) {
		if (m_player.hasMount(mount)) {
			total++;
		}
	}
	return total >= amount;
}

bool PlayerTitle::checkOutfit(uint32_t amount) const {
	return m_player.outfits.size() >= amount;
}

bool PlayerTitle::checkLevel(uint32_t amount) const {
	return m_player.getLevel() >= amount;
}

bool PlayerTitle::checkHighscore(uint8_t skill) const {
	Database &db = Database::getInstance();
	std::string query;
	std::string fieldCheck = "id";

	switch (static_cast<HighscoreCategories_t>(skill)) {
		case HighscoreCategories_t::CHARMS:
			query = fmt::format(
				"SELECT `pc`.`player_id`, `pc`.`charm_points`, `p`.`group_id` FROM `player_charms` pc JOIN `players` p ON `pc`.`player_id` = `p`.`id` WHERE `p`.`group_id` < {} ORDER BY `pc`.`charm_points` DESC LIMIT 1",
				static_cast<int>(GROUP_TYPE_GAMEMASTER)
			);
			fieldCheck = "player_id";
			break;
		case HighscoreCategories_t::DROME: {
			// Top 5 da rotacao anterior: o Lua grava o fim da rotacao seguinte (data/libs/systems/tibiadrome.lua).
			const auto championUntil = m_player.kv()->scoped("tibiadrome")->get("champion-until");
			return championUntil && championUntil->getNumber() > static_cast<double>(getTimeNow());
		}
		case HighscoreCategories_t::GOSHNAR:
			query = fmt::format(
				"SELECT `id` FROM `players` WHERE `group_id` < {} AND `goshnar_taint` > 0 ORDER BY `goshnar_taint` DESC LIMIT 1",
				static_cast<int>(GROUP_TYPE_GAMEMASTER)
			);
			break;
		default:
			std::string skillName = g_game().getSkillNameById(skill);
			query = fmt::format(
				"SELECT `id` FROM `players` "
				"WHERE `group_id` < {} AND `{}` > 10 "
				"ORDER BY `{}` DESC LIMIT 1",
				static_cast<int>(GROUP_TYPE_GAMEMASTER), skillName, skillName
			);
			break;
	}

	const DBResult_ptr result = db.storeQuery(query);
	if (!result) {
		return false;
	}

	auto resultValue = result->getNumber<uint32_t>(fieldCheck);
	g_logger().debug("top id: {}, player id: {}", resultValue, m_player.getGUID());

	return resultValue == m_player.getGUID();
}

bool PlayerTitle::checkBestiary(uint16_t race) const {
	// Every entry of the class has to be fully unlocked; class 0 = the whole Bestiary (Executioner).
	bool found = false;
	for (const auto &[raceId, monsterName] : g_game().getBestiaryList()) {
		const auto &mType = g_monsters().getMonsterType(monsterName);
		if (!mType || (race != 0 && mType->info.bestiaryRace != race)) {
			continue;
		}

		if (m_player.getBestiaryKillCount(raceId) < mType->info.bestiaryToUnlock) {
			return false;
		}
		found = true;
	}
	return found;
}

bool PlayerTitle::checkBosstiary(uint16_t rarity, uint32_t amount) const {
	// ASSUMED(15.40): a boss is unlocked from its first level (Prowess), the one that lets it be put in a boss slot.
	// BOSS_INVALID = bosses of every rarity (Boss Executioner); amount 0 = all of them.
	const bool anyRarity = rarity == static_cast<uint16_t>(BosstiaryRarity_t::BOSS_INVALID);
	uint32_t unlocked = 0;
	bool found = false;
	for (const auto &[bossId, bossName] : g_ioBosstiary().getBosstiaryMap()) {
		const auto &mType = g_monsters().getMonsterType(bossName);
		if (!mType || (!anyRarity && static_cast<uint16_t>(mType->info.bosstiaryRace) != rarity)) {
			continue;
		}

		const auto &stages = g_ioBosstiary().getBossRaceKillStages(mType->info.bosstiaryRace);
		if (stages.empty()) {
			continue;
		}

		found = true;
		if (m_player.getBestiaryKillCount(bossId) >= stages.front().kills) {
			if (amount > 0 && ++unlocked >= amount) {
				return true;
			}
		} else if (amount == 0) {
			return false;
		}
	}
	return amount == 0 && found;
}

bool PlayerTitle::checkLoginStreak(uint32_t amount) const {
	const auto streakKV = m_player.kv()->scoped("daily-reward")->get("streak");
	return streakKV && streakKV.has_value() && static_cast<uint32_t>(streakKV->getNumber()) >= amount;
}

bool PlayerTitle::checkTask(uint32_t amount) const {
	return m_player.getInvestedTaskHuntingPoints() >= amount;
}

bool PlayerTitle::checkMap(uint32_t) const {
	// todo cyclopledia
	return false;
}

bool PlayerTitle::checkOther(const std::string &name) const {
	if (name == "Guild Leader") {
		const auto &rank = m_player.getGuildRank();
		return rank && rank->level == 3;
	} else if (name == "Proconsul of Iksupan") {
		// Win Ancient Aucar Outfits complete so fight with Atab and be teleported to the arena.
		// Not granted: Atab and his arena are not in the datapack.
	} else if (name == "Admirer of the Crown") {
		// Complete the Royal Costume Outfits.
		return m_player.canWear(1457, 3) && m_player.canWear(1456, 3);
	} else if (name == "Big Spender") {
		// Unlocked the full Golden Outfit.
		return m_player.canWear(1211, 3) && m_player.canWear(1210, 3);
	} else if (name == "Challenger of the Iks") {
		// Defeat Ahau while equipping a Broken Iks Headpiece, a Broken Iks Cuirass, some Broken Iks Faulds and Broken Iks Sandals
		// The equipment only matters at the kill: granted by data/libs/systems/title_rules.lua.
	} else if (name == "Royal Bounacean Advisor") {
		// Complete the Galthen and the Lost Queen quest line
		// Win Royal Bounacean Outfit
		return m_player.canWear(1437, 3) && m_player.canWear(1436, 3);
	} else if (name == "Aeternal") {
		// Tied to the age of the character. Not granted: the required age is not published (players report 10 and 20 years)
		// and the characters have no creation date here.
	} else if (name == "Robinson Crusoe") {
		// Visit Schrödinger's Island. Not granted: the island is not in the map.
	} else if (name == "Chompmeister") {
		// Complete all Jean Pierre's dishes in Hot Cuisine Quest. Granted by the datapack (TitleRules.setQuests).
	} else if (name == "Bringer of Rain") {
		// Clear wave 100 in the Tibiadrome.
		const auto maxWave = m_player.kv()->scoped("tibiadrome")->get("max-wave");
		return maxWave && maxWave->getNumber() >= 100;
	} else if (name == "Beastly") {
		// Reached 2000 charm points
		return m_player.getCharmPoints() >= 2000;
	} else if (name == "Midnight Hunter") {
		// Kill a certain amount of Midnight Panthers.
		// (The exact number is yet to be confirmed but is at least 21 and at most 28 panthers.)
		return m_player.getBestiaryKillCount(698) >= 25;
	} else if (name == "Ratinator") {
		// Kill 10,000 Cave Rats.
		return m_player.getBestiaryKillCount(56) >= 10000;
	} else if (name == "Doomsday Nemesis") {
		// Kill Gaz'haragoth one time.
		return m_player.getBestiaryKillCount(1003) >= 1;
	} else if (name == "Hero of Bounac") {
		// Complete The Order of the Lion Quest: Drume is its last fight.
		return m_player.getBestiaryKillCount(1957) >= 1;
	} else if (name == "King of Demon") {
		// Defeat Morshabaal 5 times.
		return m_player.getBestiaryKillCount(2118) >= 5;
	} else if (name == "Planegazer") {
		// Kill Planestrider in Opticording Sphere Quest. Not granted: the quest is not in the datapack.
	} else if (name == "Time Traveller") {
		// Travel in time in the 25 Years of Tibia Quest. Not granted: the quest is not in the datapack.
	} else if (name == "Truly Boss") {
		return m_player.getBossPoints() >= 15000;
	}
	return false;
}
