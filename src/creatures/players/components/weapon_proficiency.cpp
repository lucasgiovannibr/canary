/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (©) 2019-2024 OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#include <algorithm>
#include <cmath>
#include <limits>

// Player.hpp already includes the weapon
#include "creatures/players/player.hpp"
#include "game/game.hpp"
#include "creatures/monsters/monster.hpp"
#include "items/weapons/weapons.hpp"
#include "creatures/monsters/monsters.hpp"
#include "canary_server.hpp"

#include "config/configmanager.hpp"
#include "io/fileloader.hpp"
#include "io/io_bosstiary.hpp"
#include "utils/tools.hpp"
#include "utils/hash.hpp"
#include "utils/transparent_string_hash.hpp"
#include "kv/value_wrapper.hpp"

#include "kv/kv.hpp"

namespace AugmentType {
	constexpr uint8_t DAMAGE = 2;
	constexpr uint8_t HEAL = 3;
	constexpr uint8_t COOLDOWN = 6;
	constexpr uint8_t LIFE_LEECH = 14;
	constexpr uint8_t MANA_LEECH = 15;
	constexpr uint8_t CRITICAL_DAMAGE = 16;
	constexpr uint8_t CRITICAL_CHANCE = 17;
}

namespace {
	constexpr int32_t MIN_TRACKED_SKILL = static_cast<int32_t>(SKILL_FIRST);
	constexpr int32_t MAX_TRACKED_SKILL = static_cast<int32_t>(SKILL_MAGLEVEL);
	constexpr size_t MASTERY_EXPERIENCE_OFFSET = 2;

	[[nodiscard]] bool isTrackedWeaponProficiencySkill(skills_t skill) {
		const auto enumValue = static_cast<int32_t>(skill);
		return enumValue >= MIN_TRACKED_SKILL && enumValue <= MAX_TRACKED_SKILL;
	}

	uint32_t scaleWeaponProficiencyExperienceGain(uint32_t experience) {
		auto multiplier = g_configManager().getFloat(WEAPON_PROFICIENCY_GAIN_MULTIPLIER);
		if (multiplier < 0.0f) {
			multiplier = 0.0f;
		}

		const auto scaledExperience = static_cast<uint64_t>(std::llround(static_cast<double>(experience) * multiplier));
		return static_cast<uint32_t>(std::min<uint64_t>(scaledExperience, std::numeric_limits<uint32_t>::max()));
	}

	bool usesKnightProficiencyTable(const ItemType &itemType) {
		if (itemType.weaponType != WEAPON_SWORD && itemType.weaponType != WEAPON_AXE && itemType.weaponType != WEAPON_CLUB) {
			return false;
		}

		return asLowerCaseString(itemType.vocationString).find("knight") != std::string::npos;
	}

	size_t getMasteryExperienceTierCount(const Proficiency &proficiencyInfo, const std::vector<uint32_t> &experienceArray) {
		if (proficiencyInfo.maxLevel == 0 || experienceArray.empty()) {
			return 0;
		}

		const auto masteryLevels = static_cast<size_t>(proficiencyInfo.maxLevel) + MASTERY_EXPERIENCE_OFFSET;
		return std::min(experienceArray.size(), masteryLevels);
	}
}

// 15.40 Perk Shaping. The option id X of the official protocol (1..323) decides the perk. It was read from the
// official client (FUN_140f19a60), see docs/guia/16-proficiency-reshape.md in the OTClient project.
// Values at rank 0 and rank 10 come from the TibiaWiki "Perk Shaping Options" page (11/07/2026); the ranks in
// between are ASSUMED(15.40) to be linear (the client uses the same rule, keep both in step).
namespace {
	constexpr uint8_t SHAPED_MAX_RANK = 10;
	constexpr size_t SHAPED_MAX_PER_WEAPON = 2;
	constexpr uint64_t SHAPED_SHAPE_COST[SHAPED_MAX_PER_WEAPON] = { 250, 1000 }; // first and second modification
	constexpr uint64_t SHAPED_RESHAPE_COST = 250;
	// ASSUMED(15.40): the "small chance" of a higher rank in Reshape has no published value
	constexpr int32_t SHAPED_HIGHER_RANK_CHANCE = 5;
	// cost of going from the current rank (index) to the next one
	constexpr uint64_t SHAPED_REFINE_COST[SHAPED_MAX_RANK] = { 125, 200, 275, 350, 425, 500, 575, 650, 725, 800 };
	// ASSUMED(15.40): the orb is an item in the inventory (appearances.dat: "lunar ascension orb")
	constexpr uint16_t SHAPED_LUNAR_ASCENSION_ORB = 53695;
	constexpr uint32_t SHAPED_MAXIMISE_ORBS = 1;
	constexpr uint8_t SHAPED_OFFERS = 3;
	constexpr uint8_t SHAPED_MIN_LEVEL = 3; // proficiency level that allows the first modification (public rule of 15.40)

	struct ShapedOptionInfo {
		WeaponProficiencyBonus_t type = WeaponProficiencyBonus_t::ATTACK_DAMAGE;
		uint8_t augmentType = 0;
		uint16_t spellId = 0;
		uint16_t bestiaryId = 0;
		std::string_view bestiaryName;
		double_t first = 0;
		double_t last = 0;
		int8_t vocationIndex = -1; // Spell Augment only: 0 Knight, 1 Paladin, 2 Sorcerer, 3 Druid, 4 Monk
	};

	// Spell Augment: X = 1 + 50 * vocation + 10 * type + spell (spell 0..5), type in this order
	struct ShapedAugmentType {
		uint8_t augmentType;
		double_t first;
		double_t last;
	};
	constexpr ShapedAugmentType SHAPED_AUGMENT_TYPES[5] = {
		{ AugmentType::CRITICAL_CHANCE, 0.01, 0.03 },
		{ AugmentType::CRITICAL_DAMAGE, 0.05, 0.20 },
		{ AugmentType::DAMAGE, 0.01, 0.03 },
		{ AugmentType::MANA_LEECH, 0.01, 0.06 },
		{ AugmentType::LIFE_LEECH, 0.01, 0.12 },
	};

	// Official spell ids (spells.json of client.exe 15.40), the same ids data/scripts/spells registers.
	constexpr uint16_t SHAPED_AUGMENT_SPELLS[5][6] = {
		{ 80, 105, 106, 59, 316, 261 }, // Knight
		{ 124, 302, 303, 258, 57, 122 }, // Paladin
		{ 13, 24, 240, 260, 310, 23 }, // Sorcerer
		{ 43, 120, 263, 262, 317, 318 }, // Druid
		{ 289, 288, 294, 287, 301, 290 }, // Monk
	};
	constexpr uint16_t SHAPED_GREATER_FLURRY_OF_BLOWS = 289; // rank 10 base damage is 5%

	constexpr std::string_view SHAPED_BESTIARY_NAMES[21] = {
		"Amphibic", "Aquatic", "Bird", "Construct", "Demon", "Dragon", "Elemental", "Fey", "Giant", "Human",
		"Humanoid", "Lycanthrope", "Magical", "Mammal", "Plant", "Reptile", "Slime", "Undead", "Vermin",
		"Extra Dimensional", "Inkborn"
	};

	[[nodiscard]] std::optional<ShapedOptionInfo> describeShapedOption(uint16_t x) {
		using enum WeaponProficiencyBonus_t;
		ShapedOptionInfo info;
		if (x >= 1 && x <= 250) {
			const auto index = static_cast<uint16_t>(x - 1);
			const auto group = static_cast<uint16_t>(index / 10);
			const auto spellIndex = static_cast<uint16_t>(index % 10);
			const auto vocation = static_cast<uint16_t>(group / 5);
			const auto typeIndex = static_cast<uint16_t>(group % 5);
			if (spellIndex > 5) {
				return std::nullopt;
			}
			const auto &augment = SHAPED_AUGMENT_TYPES[typeIndex];
			info.type = SPELL_AUGMENT;
			info.augmentType = augment.augmentType;
			info.spellId = SHAPED_AUGMENT_SPELLS[vocation][spellIndex];
			info.first = augment.first;
			info.last = augment.last;
			if (info.spellId == SHAPED_GREATER_FLURRY_OF_BLOWS && augment.augmentType == AugmentType::DAMAGE) {
				info.last = 0.05;
			}
			info.vocationIndex = static_cast<int8_t>(vocation);
			return info;
		}
		if (x >= 251 && x <= 271) {
			const auto race = static_cast<uint16_t>(x - 250);
			info.type = WEAPON_PROFICIENCY_BESTIARY;
			info.bestiaryId = race;
			info.bestiaryName = SHAPED_BESTIARY_NAMES[race - 1];
			info.first = 0.005;
			info.last = 0.025;
			return info;
		}
		switch (x) {
			case 281:
				info.type = RUNE_CRITICAL_HIT_CHANCE;
				info.first = 0.005;
				info.last = 0.015;
				return info;
			case 282:
				info.type = AUTO_ATTACK_CRITICAL_HIT_CHANCE;
				info.first = 0.005;
				info.last = 0.025;
				return info;
			case 283:
				info.type = RUNE_CRITICAL_EXTRA_DAMAGE;
				info.first = 0.02;
				info.last = 0.15;
				return info;
			case 284:
				info.type = AUTO_ATTACK_CRITICAL_EXTRA_DAMAGE;
				info.first = 0.03;
				info.last = 0.20;
				return info;
			case 285:
				info.type = LIFE_GAIN_ON_HIT;
				info.first = 2;
				info.last = 12;
				return info;
			case 286:
				info.type = MANA_GAIN_ON_KILL;
				info.first = 4;
				info.last = 24;
				return info;
			case 287:
				info.type = LIFE_GAIN_ON_KILL;
				info.first = 10;
				info.last = 50;
				return info;
			case 291:
				info.type = HIGHEST_SKILL_AUTO_ATTACK;
				info.first = 0.02;
				info.last = 0.10;
				return info;
			case 292: // ASSUMED(15.40): 291, 292 and 293 are auto-attack, spell damage and spell healing
				info.type = HIGHEST_SKILL_SPELL_DAMAGE;
				info.first = 0.01;
				info.last = 0.08;
				return info;
			case 293:
				info.type = HIGHEST_SKILL_SPELL_HEALING;
				info.first = 0.02;
				info.last = 0.10;
				return info;
			case 321:
				info.type = ALPHA_STRIKE_EXTRA_DAMAGE;
				info.first = 0.02;
				info.last = 0.10;
				return info;
			case 322:
				info.type = OMEGA_STRIKE_EXTRA_DAMAGE;
				info.first = 0.005;
				info.last = 0.025;
				return info;
			case 323:
				info.type = ARMOR_PENETRATION;
				info.first = 0.04;
				info.last = 0.10;
				return info;
			default:
				return std::nullopt;
		}
	}

	[[nodiscard]] double_t shapedValueAtRank(const ShapedOptionInfo &info, uint8_t rank) {
		rank = std::min<uint8_t>(rank, SHAPED_MAX_RANK);
		const auto value = info.first + (info.last - info.first) * rank / SHAPED_MAX_RANK;
		return std::round(value * 1e6) / 1e6; // avoids 0.030000000000000002
	}

	// vocations named by the weapon (items.xml vocation attribute), bit per Spell Augment vocation index; 0 when it says none
	[[nodiscard]] uint8_t shapedVocationsFromText(const ItemType &itemType) {
		const auto text = asLowerCaseString(itemType.vocationString);
		uint8_t mask = 0;
		constexpr std::string_view names[5] = { "knight", "paladin", "sorcerer", "druid", "monk" };
		for (size_t i = 0; i < 5; ++i) {
			if (text.find(names[i]) != std::string::npos) {
				mask |= static_cast<uint8_t>(1U << i);
			}
		}
		return mask;
	}

	// vocation of a Spell Augment spell (the spells of the table above)
	[[nodiscard]] int8_t shapedVocationOfSpell(uint16_t spellId) {
		for (size_t vocation = 0; vocation < 5; ++vocation) {
			for (const auto id : SHAPED_AUGMENT_SPELLS[vocation]) {
				if (id == spellId) {
					return static_cast<int8_t>(vocation);
				}
			}
		}
		return -1;
	}

	[[nodiscard]] std::vector<ValueWrapper> serializeShapedPerks(const std::vector<ShapedPerk> &shaped) {
		std::vector<ValueWrapper> array;
		for (const auto &entry : shaped) {
			(void)array.emplace_back(ValueWrapper {
				{ "level", static_cast<IntType>(entry.level) },
				{ "index", static_cast<IntType>(entry.index) },
				{ "option", static_cast<IntType>(entry.option) },
				{ "rank", static_cast<IntType>(entry.rank) },
			});
		}
		return array;
	}

	[[nodiscard]] std::vector<ShapedPerk> deserializeShapedPerks(const ValueWrapper &val) {
		std::vector<ShapedPerk> shaped;
		for (const auto &item : val.get<ArrayType>()) {
			auto map = item.get<MapType>();
			auto getInt = [&](const std::string &key) -> int64_t {
				if (auto it = map.find(key); it != map.end()) {
					return it->second->get<IntType>();
				}
				return 0;
			};
			ShapedPerk entry;
			entry.level = static_cast<uint8_t>(getInt("level"));
			entry.index = static_cast<uint8_t>(getInt("index"));
			entry.option = static_cast<uint16_t>(getInt("option"));
			entry.rank = static_cast<uint8_t>(std::clamp<int64_t>(getInt("rank"), 0, SHAPED_MAX_RANK));
			if (describeShapedOption(entry.option).has_value()) {
				shaped.push_back(entry);
			}
		}
		return shaped;
	}
}

std::unordered_map<uint16_t, Proficiency> WeaponProficiency::proficiencies;

std::vector<uint32_t> WeaponProficiency::crossbowExperience = {
	600,
	8000,
	30000,
	150000,
	650000,
	2500000,
	10000000,
	20000000,
	30000000
};

std::vector<uint32_t> WeaponProficiency::knightExperience = {
	1250,
	20000,
	80000,
	300000,
	1500000,
	6000000,
	20000000,
	40000000,
	60000000
};

std::vector<uint32_t> WeaponProficiency::standardExperience = {
	1750,
	25000,
	100000,
	400000,
	2000000,
	8000000,
	30000000,
	60000000,
	90000000
};

WeaponProficiency::WeaponProficiency(Player &player) :
	m_player(player) { }

bool WeaponProficiency::isValidWeaponId(uint16_t weaponId) const {
	return weaponId > 0 && weaponId < Item::items.size();
}

static void registerPerks(const nlohmann::json &perksJson, ProficiencyLevel &proficiencyLevel) {
	using enum WeaponProficiencyBonus_t;

	uint8_t perkIndex = 0;
	const uint8_t maxPerks = g_configManager().getNumber(WEAPON_PROFICIENCY_MAX_PERKS_PER_LEVEL);
	for (const auto &perkJson : perksJson) {
		if (perkIndex >= maxPerks) {
			g_logger().error("{} - Proficiency level exceeded the maximum perks, skipping perk index above {}", __FUNCTION__, perkIndex + 1);
			break;
		}

		ProficiencyPerk proficiencyPerk;
		proficiencyPerk.type = perkJson["Type"].get<WeaponProficiencyBonus_t>();
		proficiencyPerk.value = perkJson["Value"].get<double_t>();

		uint64_t shiftedValue = 0;
		if (proficiencyPerk.type == SPECIALIZED_MAGIC_LEVEL) {
			shiftedValue = perkJson["DamageType"].get<uint64_t>();
		} else if (proficiencyPerk.type == ELEMENTAL_HIT_CHANCE || proficiencyPerk.type == ELEMENTAL_CRITICAL_EXTRA_DAMAGE || proficiencyPerk.type == ELEMENTAL_PIERCE || proficiencyPerk.type == HOMING_MISSILE) {
			shiftedValue = perkJson["ElementId"].get<uint64_t>();
		}

		if (shiftedValue > 0) {
			const auto unshiftedValue = undoShift(shiftedValue);
			proficiencyPerk.element = getCombatFromCipbiaElement(static_cast<Cipbia_Elementals_t>(unshiftedValue));
		}

		if (perkJson.contains("Multiplier")) {
			proficiencyPerk.multiplier = perkJson["Multiplier"].get<double_t>();
		}
		if (perkJson.contains("Probability")) {
			proficiencyPerk.probability = perkJson["Probability"].get<double_t>();
		}
		if (perkJson.contains("MissileId")) {
			proficiencyPerk.missileId = perkJson["MissileId"].get<uint8_t>();
		}
		if (perkJson.contains("Range")) {
			proficiencyPerk.range = perkJson["Range"].get<uint8_t>();
		}
		if (perkJson.contains("AugmentType")) {
			proficiencyPerk.augmentType = perkJson["AugmentType"].get<uint8_t>();
		}
		if (perkJson.contains("SpellId")) {
			proficiencyPerk.spellId = perkJson["SpellId"].get<uint16_t>();
		}
		if (perkJson.contains("SkillId")) {
			const auto skill = perkJson["SkillId"].get<uint8_t>();

			const auto skillOpt = magic_enum::enum_cast<CipbiaSkills_t>(skill);
			if (skillOpt.has_value()) {
				proficiencyPerk.skillId = getSkillsFromCipbiaSkill(skillOpt.value());
			} else {
				g_logger().error("{} - Invalid skill id {}, skipping skill register", __FUNCTION__, skill);
			}
		}
		if (perkJson.contains("BestiaryId")) {
			proficiencyPerk.bestiaryId = perkJson["BestiaryId"].get<uint16_t>();
		}
		if (perkJson.contains("BestiaryName")) {
			proficiencyPerk.bestiaryName = perkJson["BestiaryName"].get<std::string>();
		}

		proficiencyPerk.index = perkIndex;

		proficiencyLevel.perks.push_back(std::move(proficiencyPerk));
		perkIndex++;
	}
}

static void registerLevels(const nlohmann::json &levelsJson, Proficiency &proficiency) {
	uint8_t levelIndex = 0;
	const uint8_t maxLevels = g_configManager().getNumber(WEAPON_PROFICIENCY_MAX_LEVELS);
	for (const auto &levelJson : levelsJson) {
		if (levelIndex >= maxLevels) {
			g_logger().error("{} - Proficiency '{}' exceeded the maximum level, skipping levels above {}", __FUNCTION__, proficiency.id, levelIndex + 1);
			break;
		}

		ProficiencyLevel proficiencyLevel;
		registerPerks(levelJson["Perks"], proficiencyLevel);

		for (auto &perk : proficiencyLevel.perks) {
			perk.level = levelIndex;
		}

		proficiency.level.push_back(std::move(proficiencyLevel));
		levelIndex++;
	}

	proficiency.maxLevel = levelIndex;
}

[[nodiscard]] std::unordered_map<uint16_t, Proficiency> &WeaponProficiency::getProficiencies() {
	return proficiencies;
}

bool WeaponProficiency::loadFromJson(bool reload /* = false */) {
	g_logger().info("{}oading weapon proficiencies...", reload ? "Rel" : "L");

	if (reload) {
		proficiencies.clear();
	}

	auto coreFolder = g_configManager().getString(CORE_DIRECTORY);
	auto folder = fmt::format("{}/items/proficiencies.json", coreFolder);
	std::ifstream file(folder);
	if (!file.is_open()) {
		throw FailedToInitializeCanary(fmt::format("{} - Unable to open file '{}'", __FUNCTION__, folder));
	}

	nlohmann::json proficienciesJson;
	try {
		file >> proficienciesJson;
	} catch (const nlohmann::json::parse_error &e) {
		throw FailedToInitializeCanary(fmt::format("{} - JSON parsing error in file '{}': {}", __FUNCTION__, folder, e.what()));
	}

	try {
		for (const auto &proficiencyJson : proficienciesJson) {
			Proficiency proficiency;
			proficiency.id = proficiencyJson["ProficiencyId"].get<uint16_t>();

			registerLevels(proficiencyJson["Levels"], proficiency);

			proficiencies[proficiency.id] = std::move(proficiency);
		}
	} catch (const nlohmann::json::exception &e) {
		throw FailedToInitializeCanary(fmt::format("{} - JSON exception in file '{}': {}", __FUNCTION__, folder, e.what()));
	}

	g_logger().info("Weapon proficiencies loaded!");

	return true;
}

void WeaponProficiency::load() {
	proficiency.clear();

	auto wp_kv = m_player.kv()->scoped("weapon-proficiency");
	for (const auto &key : wp_kv->keys()) {
		int parsedId = 0;
		const auto* begin = key.data();
		const auto* end = key.data() + key.size();
		const auto [ptr, ec] = std::from_chars(begin, end, parsedId);
		if (ec == std::errc::result_out_of_range) {
			g_logger().error("{} - Out of range key '{}' in weapon-proficiency KV: parse overflow (player: {})", __FUNCTION__, key, m_player.getName());
			continue;
		}
		if (ec == std::errc::invalid_argument || ptr != end) {
			g_logger().error("{} - Invalid key '{}' in weapon-proficiency KV: parse failure (player: {})", __FUNCTION__, key, m_player.getName());
			continue;
		}
		if (parsedId <= 0 || parsedId > std::numeric_limits<uint16_t>::max()) {
			g_logger().warn("{} - Skipping out of range weapon proficiency key '{}' (player: {})", __FUNCTION__, key, m_player.getName());
			continue;
		}

		const auto weaponId = static_cast<uint16_t>(parsedId);
		if (!isValidWeaponId(weaponId) || Item::items[weaponId].proficiencyId == 0) {
			g_logger().warn("{} - Skipping invalid weapon proficiency data for weapon ID '{}' (player: {})", __FUNCTION__, parsedId, m_player.getName());
			continue;
		}

		auto kv_it = wp_kv->get(key);
		if (!kv_it.has_value()) {
			continue;
		}

		proficiency[weaponId] = deserialize(kv_it.value());
		normalizeStoredState(weaponId);
	}
}

void WeaponProficiency::save(uint16_t weaponId) const {
	if (auto it = proficiency.find(weaponId); it != proficiency.end()) {
		m_player.kv()->scoped("weapon-proficiency")->set(std::to_string(weaponId), serialize(it->second));
	}
}

bool WeaponProficiency::saveAll() const {
	auto wp_kv = m_player.kv()->scoped("weapon-proficiency");

	for (const auto &storedKey : wp_kv->keys()) {
		int parsedId = 0;
		const auto* begin = storedKey.data();
		const auto* end = storedKey.data() + storedKey.size();
		const auto [ptr, ec] = std::from_chars(begin, end, parsedId);
		if (ec == std::errc::invalid_argument || ec == std::errc::result_out_of_range || ptr != end || parsedId <= 0 || parsedId > std::numeric_limits<uint16_t>::max()) {
			wp_kv->remove(storedKey);
			continue;
		}

		const auto weaponId = static_cast<uint16_t>(parsedId);
		if (!proficiency.contains(weaponId)) {
			wp_kv->remove(storedKey);
		}
	}

	for (const auto &[weaponId, weaponData] : proficiency) {
		wp_kv->set(std::to_string(weaponId), serialize(weaponData));
	}

	return true;
}

std::vector<uint16_t> WeaponProficiency::getTrackedWeaponIds() const {
	std::vector<uint16_t> weaponIds;
	weaponIds.reserve(proficiency.size());

	for (const auto &[weaponId, _] : proficiency) {
		weaponIds.push_back(weaponId);
	}

	(void)std::ranges::sort(weaponIds);
	return weaponIds;
}

WeaponProficiencyData WeaponProficiency::deserialize(const ValueWrapper &val) {
	auto map = val.get<MapType>();
	if (map.empty()) {
		return {};
	}

	WeaponProficiencyData weaponData;
	if (auto expIt = map.find("experience"); expIt != map.end()) {
		const auto storedExperience = expIt->second->get<IntType>();
		if (storedExperience <= 0) {
			weaponData.experience = 0;
		} else if (storedExperience > std::numeric_limits<uint32_t>::max()) {
			weaponData.experience = std::numeric_limits<uint32_t>::max();
		} else {
			weaponData.experience = static_cast<uint32_t>(storedExperience);
		}
	}
	if (auto masteredIt = map.find("mastered"); masteredIt != map.end()) {
		weaponData.mastered = masteredIt->second->get<BooleanType>();
	}
	if (auto perksIt = map.find("perks"); perksIt != map.end()) {
		weaponData.perks = deserializePerks(perksIt->second->getVariant());
	}
	if (auto shapedIt = map.find("shaped"); shapedIt != map.end()) {
		weaponData.shaped = deserializeShapedPerks(shapedIt->second->getVariant());
	}

	return weaponData;
}

std::vector<ProficiencyPerk> WeaponProficiency::deserializePerks(const ValueWrapper &val) {
	auto array = val.get<ArrayType>();
	if (array.empty()) {
		return {};
	}

	std::vector<ProficiencyPerk> perks;

	for (const auto &item : array) {
		(void)perks.emplace_back(deserializePerk(item));
	}

	return perks;
}

ProficiencyPerk WeaponProficiency::deserializePerk(const ValueWrapper &val) {
	auto map = val.get<MapType>();
	if (map.empty()) {
		return {};
	}

	ProficiencyPerk perk;

	auto getInt = [&](const std::string &key) -> int64_t {
		if (auto it = map.find(key); it != map.end()) {
			return it->second->get<IntType>();
		}
		return 0;
	};

	perk.index = static_cast<uint8_t>(getInt("index"));
	perk.type = static_cast<WeaponProficiencyBonus_t>(getInt("type"));
	if (auto it = map.find("value"); it != map.end()) {
		perk.value = it->second->get<DoubleType>();
	}
	perk.level = static_cast<uint8_t>(getInt("level"));
	perk.augmentType = static_cast<uint8_t>(getInt("augmentType"));
	perk.bestiaryId = static_cast<uint16_t>(getInt("bestiaryId"));
	if (auto it = map.find("bestiaryName"); it != map.end()) {
		perk.bestiaryName = it->second->get<StringType>();
	}
	perk.element = static_cast<CombatType_t>(getInt("element"));
	perk.range = static_cast<uint8_t>(getInt("range"));
	perk.skillId = static_cast<skills_t>(getInt("skillId"));
	perk.spellId = static_cast<uint16_t>(getInt("spellId"));

	return perk;
}

ValueWrapper WeaponProficiency::serialize(const WeaponProficiencyData &weaponData) const {
	return {
		std::pair<const std::string, ValueWrapper> { "experience", ValueWrapper(static_cast<IntType>(weaponData.experience)) },
		std::pair<const std::string, ValueWrapper> { "mastered", ValueWrapper(weaponData.mastered) },
		std::pair<const std::string, ValueWrapper> { "perks", serializePerks(weaponData.perks) },
		std::pair<const std::string, ValueWrapper> { "shaped", serializeShapedPerks(weaponData.shaped) },
	};
}

ValueWrapper WeaponProficiency::serializePerk(const ProficiencyPerk &perk) const {
	return {
		{ "index", static_cast<IntType>(perk.index) },
		{ "type", static_cast<IntType>(perk.type) },
		{ "value", perk.value },
		{ "level", static_cast<IntType>(perk.level) },
		{ "augmentType", static_cast<IntType>(perk.augmentType) },
		{ "bestiaryId", static_cast<IntType>(perk.bestiaryId) },
		{ "bestiaryName", static_cast<StringType>(perk.bestiaryName) },
		{ "element", static_cast<IntType>(perk.element) },
		{ "range", static_cast<IntType>(perk.range) },
		{ "skillId", static_cast<IntType>(perk.skillId) },
		{ "spellId", static_cast<IntType>(perk.spellId) },
	};
}

std::vector<ValueWrapper> WeaponProficiency::serializePerks(const std::vector<ProficiencyPerk> &perks) const {
	std::vector<ValueWrapper> arrayWrapper;
	for (const auto &perk : perks) {
		(void)arrayWrapper.emplace_back(serializePerk(perk));
	}

	return arrayWrapper;
}

void WeaponProficiency::applyPerks(uint16_t weaponId, bool sendSkillUpdate /* = true */) {
	using enum WeaponProficiencyBonus_t;

	const auto &perks = getSelectedPerks(weaponId);
	for (const auto &selectedPerk : perks) {
		switch (selectedPerk.type) {
			case SPELL_AUGMENT: {
				WeaponProficiencySpells::Bonus augmentBonus;
				switch (selectedPerk.augmentType) {
					case AugmentType::DAMAGE:
						augmentBonus.increase.damage = selectedPerk.value;
						break;
					case AugmentType::HEAL:
						augmentBonus.increase.heal = selectedPerk.value;
						break;
					case AugmentType::COOLDOWN:
						augmentBonus.decrease.cooldown = static_cast<int32_t>(std::lround(std::abs(selectedPerk.value) * 1000.0));
						break;
					case AugmentType::LIFE_LEECH:
						augmentBonus.leech.life = selectedPerk.value;
						break;
					case AugmentType::MANA_LEECH:
						augmentBonus.leech.mana = selectedPerk.value;
						break;
					case AugmentType::CRITICAL_DAMAGE:
						augmentBonus.increase.criticalDamage = selectedPerk.value;
						break;
					case AugmentType::CRITICAL_CHANCE:
						augmentBonus.increase.criticalChance = selectedPerk.value;
						break;
					default:
						g_logger().error("[{}] - Unknown augment type {}", __FUNCTION__, selectedPerk.augmentType);
						continue;
				}
				addSpellBonus(selectedPerk.spellId, augmentBonus);
				break;
			}
			case SPECIALIZED_MAGIC_LEVEL:
				addSpecializedMagic(selectedPerk.element, selectedPerk.value);
				break;
			case AUTO_ATTACK_CRITICAL_EXTRA_DAMAGE:
			case AUTO_ATTACK_CRITICAL_HIT_CHANCE:
			case ELEMENTAL_HIT_CHANCE:
			case ELEMENTAL_CRITICAL_EXTRA_DAMAGE:
			case RUNE_CRITICAL_HIT_CHANCE:
			case RUNE_CRITICAL_EXTRA_DAMAGE:
			case CRITICAL_HIT_CHANCE:
			case CRITICAL_EXTRA_DAMAGE:
				applyCriticalBonus(selectedPerk);
				break;
			case HOMING_MISSILE:
				addHomingMissile({ selectedPerk.element, selectedPerk.multiplier, selectedPerk.probability, selectedPerk.missileId });
				break;
			case WEAPON_PROFICIENCY_BESTIARY:
				addBestiaryDamage(selectedPerk.bestiaryId, selectedPerk.value);
				break;
			case POWERFUL_FOE_BONUS:
				addPowerfulFoeDamage(selectedPerk.value);
				break;
			case SKILL_BONUS:
				addSkillBonus(selectedPerk.skillId, selectedPerk.value);
				break;
			case LIFE_LEECH:
			case MANA_LEECH:
				addSkillBonus(selectedPerk.type == LIFE_LEECH ? SKILL_LIFE_LEECH_AMOUNT : SKILL_MANA_LEECH_AMOUNT, selectedPerk.value * 10000);
				break;
			case PERFECT_SHOT_DAMAGE:
				setPerfectShotBonus(selectedPerk.range, selectedPerk.value);
				break;
			case SKILL_PERCENTAGE_AUTO_ATTACK:
			case SKILL_PERCENTAGE_SPELL_DAMAGE:
			case SKILL_PERCENTAGE_SPELL_HEALING:
				applySkillPercentageBonus(selectedPerk);
				break;
			default:
				addStat(selectedPerk.type, selectedPerk.value);
				break;
		}
	}

	if (sendSkillUpdate) {
		m_player.sendSkills();
	}
}

void WeaponProficiency::applyCriticalBonus(const ProficiencyPerk &perk) {
	using enum WeaponProficiencyBonus_t;
	WeaponProficiencyCriticalBonus criticalBonus;
	criticalBonus.chance = (perk.type == AUTO_ATTACK_CRITICAL_HIT_CHANCE || perk.type == ELEMENTAL_HIT_CHANCE || perk.type == RUNE_CRITICAL_HIT_CHANCE || perk.type == CRITICAL_HIT_CHANCE) ? perk.value : 0;
	criticalBonus.damage = (perk.type == AUTO_ATTACK_CRITICAL_EXTRA_DAMAGE || perk.type == ELEMENTAL_CRITICAL_EXTRA_DAMAGE || perk.type == RUNE_CRITICAL_EXTRA_DAMAGE || perk.type == CRITICAL_EXTRA_DAMAGE) ? perk.value : 0;

	switch (perk.type) {
		case AUTO_ATTACK_CRITICAL_EXTRA_DAMAGE:
		case AUTO_ATTACK_CRITICAL_HIT_CHANCE:
			addAutoAttackCritical(criticalBonus);
			break;
		case ELEMENTAL_HIT_CHANCE:
		case ELEMENTAL_CRITICAL_EXTRA_DAMAGE:
			addElementCritical(perk.element, criticalBonus);
			break;
		case RUNE_CRITICAL_HIT_CHANCE:
		case RUNE_CRITICAL_EXTRA_DAMAGE:
			addRunesCritical(criticalBonus);
			break;
		case CRITICAL_HIT_CHANCE:
		case CRITICAL_EXTRA_DAMAGE:
			addGeneralCritical(criticalBonus);
			break;
		default:
			break;
	}
}

void WeaponProficiency::applySkillPercentageBonus(const ProficiencyPerk &perk) {
	using enum WeaponProficiencyBonus_t;
	using enum SkillPercentage_t;
	SkillPercentage_t type;
	switch (perk.type) {
		case SKILL_PERCENTAGE_AUTO_ATTACK:
			type = AutoAttack;
			break;
		case SKILL_PERCENTAGE_SPELL_DAMAGE:
			type = SpellDamage;
			break;
		case SKILL_PERCENTAGE_SPELL_HEALING:
			type = SpellHealing;
			break;
		default:
			return;
	}
	addSkillPercentage(perk.skillId, type, perk.value);
}

std::vector<ProficiencyPerk> WeaponProficiency::getSelectedPerks(uint16_t weaponId) const {
	return collectValidSelectedPerks(weaponId);
}

void WeaponProficiency::clearSelectedPerks(uint16_t weaponId) {
	if (weaponId == 0) {
		return;
	}

	if (auto it = proficiency.find(weaponId); it != proficiency.end()) {
		it->second.perks.clear();
	}
}

void WeaponProficiency::setSelectedPerk(uint8_t level, uint8_t perkIndex, uint16_t weaponId /* = 0 */) {
	if (weaponId == 0) {
		weaponId = m_player.getWeaponId(true);
	}

	if (weaponId == 0) {
		g_logger().error("{} - Invalid weapon ID: {}", __FUNCTION__, weaponId);
		return;
	}

	if (!isValidWeaponId(weaponId)) {
		g_logger().error("{} - Weapon ID out of range: {}", __FUNCTION__, weaponId);
		return;
	}

	auto playerProficiencyIt = proficiency.find(weaponId);
	if (playerProficiencyIt == proficiency.end()) {
		g_logger().error("{} - No stored proficiency data for weapon ID: {}", __FUNCTION__, weaponId);
		return;
	}

	auto proficiencyId = Item::items[weaponId].proficiencyId;
	if (!proficiencies.contains(proficiencyId)) {
		g_logger().error("{} - Proficiency not found for weapon ID: {}", __FUNCTION__, weaponId);
		return;
	}

	const auto unlockedLevelCount = getUnlockedLevelCount(weaponId);
	if (level >= unlockedLevelCount) {
		g_logger().warn("{} - Attempt to select locked proficiency level {} for weapon ID: {}", __FUNCTION__, level, weaponId);
		return;
	}

	const auto &info = proficiencies.at(proficiencyId);
	if (level >= info.level.size()) {
		g_logger().error("{} - Proficiency level exceeds maximum size for weapon ID: {}", __FUNCTION__, weaponId);
		return;
	}
	const auto &selectedLevel = info.level.at(level);

	if (perkIndex >= selectedLevel.perks.size()) {
		g_logger().error("{} - Proficiency level {} exceeds maximum perks size for weapon ID: {}", __FUNCTION__, level, weaponId);
		return;
	}
	const auto &selectedPerk = selectedLevel.perks.at(perkIndex);

	const auto hasLevelSelected = std::ranges::any_of(playerProficiencyIt->second.perks, [level](const auto &perk) {
		return perk.level == level;
	});
	if (hasLevelSelected) {
		g_logger().warn("{} - Duplicate proficiency level {} selection ignored for weapon ID: {}", __FUNCTION__, level, weaponId);
		return;
	}

	playerProficiencyIt->second.perks.push_back(selectedPerk);
}

std::unordered_map<std::pair<uint16_t, uint8_t>, double, PairHash, PairEqual> WeaponProficiency::getActiveAugments(uint16_t weaponId) {
	std::unordered_map<std::pair<uint16_t, uint8_t>, double, PairHash, PairEqual> augments;

	weaponId = weaponId == 0 ? m_player.getWeaponId(true) : weaponId;

	// No weapon equipped is a normal state (the Cyclopedia asks for the augments of whoever opens it):
	// there are no augments, and nothing to report.
	if (weaponId == 0) {
		return augments;
	}

	const auto &perks = getSelectedPerks(weaponId);

	for (const auto &perk : perks) {
		if (perk.spellId && perk.augmentType) {
			const auto key = std::make_pair(perk.spellId, perk.augmentType);
			augments[key] += perk.value;
		}
	}

	return augments;
}

const std::vector<uint32_t> &WeaponProficiency::getExperienceArray(uint16_t weaponId) const {
	if (!isValidWeaponId(weaponId)) {
		g_logger().error("{} - Invalid weapon ID: {}", __FUNCTION__, weaponId);
		return standardExperience;
	}

	const auto &itemType = Item::items[weaponId];
	if (itemType.ammoType == AMMO_BOLT) {
		return crossbowExperience;
	}

	if (usesKnightProficiencyTable(itemType)) {
		return knightExperience;
	}

	return standardExperience;
}

uint32_t WeaponProficiency::nextLevelExperience(uint16_t weaponId) {
	if (!isValidWeaponId(weaponId)) {
		g_logger().error("{} - Invalid weapon ID: {}", __FUNCTION__, weaponId);
		return 0;
	}

	const auto &experienceArray = getExperienceArray(weaponId);
	if (experienceArray.empty()) {
		return 0;
	}

	auto prof_it = proficiencies.find(Item::items[weaponId].proficiencyId);
	if (prof_it == proficiencies.end()) {
		g_logger().error("{} - Proficiency not found for weapon ID: {}", __FUNCTION__, weaponId);
		return 0;
	}

	const auto &proficiencyInfo = prof_it->second;
	if (!proficiency.contains(weaponId)) {
		return experienceArray[0];
	}

	const auto &playerProficiency = proficiency.at(weaponId);
	const auto maxExpLevels = getMasteryExperienceTierCount(proficiencyInfo, experienceArray);
	for (size_t i = 0; i < maxExpLevels; ++i) {
		if (playerProficiency.experience >= experienceArray[i]) {
			continue;
		}

		return experienceArray[i] - playerProficiency.experience;
	}

	return 0;
}

uint32_t WeaponProficiency::getMaxExperience(uint16_t weaponId) const {
	if (!isValidWeaponId(weaponId)) {
		g_logger().error("{} - Invalid weapon ID: {}", __FUNCTION__, weaponId);
		return 0;
	}

	const auto &experienceArray = getExperienceArray(weaponId);
	auto prof_it = proficiencies.find(Item::items[weaponId].proficiencyId);
	if (prof_it == proficiencies.end()) {
		g_logger().error("{} - Proficiency not found for weapon ID: {}", __FUNCTION__, weaponId);
		return 0;
	}

	const auto &proficiencyInfo = prof_it->second;
	const auto masteryTierCount = getMasteryExperienceTierCount(proficiencyInfo, experienceArray);
	if (masteryTierCount > 0) {
		return experienceArray[masteryTierCount - 1];
	}
	return 0;
}

void WeaponProficiency::addExperience(uint32_t experience, uint16_t weaponId /* = 0 */) {
	weaponId = weaponId > 0 ? weaponId : m_player.getWeaponId(true);

	if (weaponId == 0) {
		return;
	}

	experience = scaleWeaponProficiencyExperienceGain(experience);

	// Anniversary Calendar (Lua, data/modules/scripts/anniversary_calendar): a percentage on the gain while the
	// temporary bonus runs
	if (const double boostPercent = m_player.getRewardMonthBonus("proficiency-xp"); boostPercent > 0) {
		experience = static_cast<uint32_t>(std::llround(experience * (1.0 + boostPercent / 100.0)));
	}
	if (experience == 0) {
		return;
	}

	// Daily reward streak: 1% chance per consecutive claim (up to 7%) of 100% additional experience
	const auto streak = m_player.kv()->scoped("daily-reward")->get("streak");
	if (streak) {
		const auto chance = std::clamp<int32_t>(static_cast<int32_t>(streak->getNumber()), 0, 7);
		if (chance > 0 && uniform_random(1, 100) <= chance) {
			experience = static_cast<uint32_t>(std::min<uint64_t>(uint64_t { experience } * 2, std::numeric_limits<uint32_t>::max()));
		}
	}

	// Validate that the item has a valid proficiency
	if (!isValidWeaponId(weaponId) || Item::items[weaponId].proficiencyId == 0) {
		g_logger().debug("{} - Weapon ID '{}' has no proficiency assigned", __FUNCTION__, weaponId);
		return;
	}

	if (nextLevelExperience(weaponId) <= 0) {
		return;
	}

	uint32_t maxExperience = getMaxExperience(weaponId);

	// The First of Many, A Well-Honed Arsenal and Arsenal of War: weapons with Mastery
	const auto grantMasteryAchievements = [this] {
		const auto mastered = std::ranges::count_if(proficiency, [](const auto &entry) { return entry.second.mastered; });
		constexpr std::array<std::pair<int, uint16_t>, 3> goals { { { 1, 564 }, { 10, 565 }, { 50, 566 } } };
		for (const auto &[weapons, achievementId] : goals) {
			if (mastered >= weapons) {
				m_player.achiev().add(achievementId);
			}
		}
	};

	// "Weapon Proficiency" info banner (0x75, 15.40), once per gain that unlocks a level
	const auto previousLevels = getUnlockedLevelCount(weaponId);
	const auto notifyLevel = [this, weaponId, previousLevels] {
		if (getUnlockedLevelCount(weaponId) > previousLevels) {
			m_player.sendGameEvent(GAME_EVENT_PROFICIENCY, weaponId, 0, Item::items[weaponId].name, 0);
		}
	};

	if (!proficiency.contains(weaponId)) {
		const auto [_, inserted] = proficiency.try_emplace(weaponId, std::min(experience, maxExperience));
		if (!inserted) {
			g_logger().warn("{} - Failed to create proficiency state for weapon ID '{}'", __FUNCTION__, weaponId);
			return;
		}
		if (maxExperience > 0 && experience >= maxExperience) {
			proficiency[weaponId].mastered = true;
			grantMasteryAchievements();
		}
		m_player.sendWeaponProficiency(weaponId);
		notifyLevel();

		return;
	}

	const uint64_t newExperience = static_cast<uint64_t>(proficiency[weaponId].experience) + experience;

	if (newExperience >= maxExperience) {
		proficiency[weaponId].mastered = true;
		proficiency[weaponId].experience = maxExperience;
		grantMasteryAchievements();
		m_player.sendWeaponProficiency(weaponId);
		notifyLevel();

		return;
	}

	proficiency[weaponId].experience = static_cast<uint32_t>(newExperience);

	m_player.sendWeaponProficiency(weaponId);
	notifyLevel();
}

uint32_t WeaponProficiency::getBosstiaryExperience(BosstiaryRarity_t rarity) const {
	using enum BosstiaryRarity_t;
	switch (rarity) {
		case RARITY_BANE:
			return 500;
		case RARITY_ARCHFOE:
			return 5000;
		case RARITY_NEMESIS:
			return 15000;
		default:
			return 0;
	}
}

uint32_t WeaponProficiency::getBestiaryExperience(uint8_t monsterStar) const {
	if (monsterStar > 5) { // Assuming 5 is max star
		monsterStar = 5;
	}
	double poly = -1.133 * std::pow(monsterStar, 5) + 14.083 * std::pow(monsterStar, 4) + -59.666 * std::pow(monsterStar, 3) + 102.916 * std::pow(monsterStar, 2) + -27.2 * monsterStar + 1.0;
	return static_cast<uint32_t>(std::max(0.0, poly));
}

uint32_t WeaponProficiency::getExperience(uint16_t weaponId /* = 0 */) const {
	weaponId = weaponId > 0 ? weaponId : m_player.getWeaponId(true);
	if (weaponId == 0) {
		return 0;
	}

	if (!proficiency.contains(weaponId)) {
		return 0;
	}

	return proficiency.at(weaponId).experience;
}

bool WeaponProficiency::isUpgradeAvailable(uint16_t weaponId /* = 0 */) const {
	weaponId = weaponId > 0 ? weaponId : m_player.getWeaponId(true);

	if (weaponId == 0) {
		g_logger().error("{} - Invalid weapon ID: {}", __FUNCTION__, weaponId);
		return false;
	}

	if (!isValidWeaponId(weaponId)) {
		g_logger().error("{} - Weapon ID out of range: {}", __FUNCTION__, weaponId);
		return false;
	}

	const auto &experienceArray = getExperienceArray(weaponId);

	auto proficiencyId = Item::items[weaponId].proficiencyId;

	if (!proficiency.contains(weaponId)) {
		return false;
	}

	if (!proficiencies.contains(proficiencyId)) {
		return false;
	}

	const auto &proficiencyInfo = proficiencies.at(proficiencyId);

	const auto &selectedPerks = getSelectedPerks(weaponId);
	const auto &playerProficiency = proficiency.at(weaponId);

	size_t limit = std::min(experienceArray.size(), static_cast<size_t>(proficiencyInfo.maxLevel));
	for (size_t i = 0; i < limit; ++i) {
		if (playerProficiency.experience < experienceArray[i]) {
			break;
		}

		if (selectedPerks.size() < i + 1) {
			return true;
		}
	}

	return false;
}

size_t WeaponProficiency::getUnlockedLevelCount(uint16_t weaponId) const {
	if (!isValidWeaponId(weaponId)) {
		return 0;
	}

	const auto playerProficiencyIt = proficiency.find(weaponId);
	if (playerProficiencyIt == proficiency.end()) {
		return 0;
	}

	const auto profIt = proficiencies.find(Item::items[weaponId].proficiencyId);
	if (profIt == proficiencies.end()) {
		return 0;
	}

	const auto &experienceArray = getExperienceArray(weaponId);
	const auto &proficiencyInfo = profIt->second;
	if (proficiencyInfo.maxLevel == 0) {
		return 0;
	}

	const size_t limit = std::min(experienceArray.size(), static_cast<size_t>(proficiencyInfo.maxLevel));
	size_t unlockedLevels = 0;
	for (size_t i = 0; i < limit; ++i) {
		if (playerProficiencyIt->second.experience < experienceArray[i]) {
			break;
		}

		++unlockedLevels;
	}

	return unlockedLevels;
}

std::vector<ProficiencyPerk> WeaponProficiency::collectValidSelectedPerks(uint16_t weaponId, bool applyShaped /* = true */) const {
	if (!isValidWeaponId(weaponId)) {
		return {};
	}

	const auto playerProficiencyIt = proficiency.find(weaponId);
	if (playerProficiencyIt == proficiency.end()) {
		return {};
	}

	const auto profIt = proficiencies.find(Item::items[weaponId].proficiencyId);
	if (profIt == proficiencies.end()) {
		return {};
	}

	const auto unlockedLevelCount = getUnlockedLevelCount(weaponId);
	if (unlockedLevelCount == 0) {
		return {};
	}

	const auto &storedPerks = playerProficiencyIt->second.perks;
	const auto &proficiencyInfo = profIt->second;
	std::vector<ProficiencyPerk> validPerks;
	validPerks.reserve(std::min(storedPerks.size(), unlockedLevelCount));
	std::vector<bool> usedLevels(proficiencyInfo.level.size(), false);

	for (const auto &storedPerk : storedPerks) {
		const auto level = static_cast<size_t>(storedPerk.level);
		const auto index = static_cast<size_t>(storedPerk.index);

		if (level >= unlockedLevelCount || level >= proficiencyInfo.level.size() || usedLevels[level]) {
			continue;
		}

		const auto &levelPerks = proficiencyInfo.level[level].perks;
		if (index >= levelPerks.size()) {
			continue;
		}

		// 15.40 Perk Shaping: a modified slot has the effect of its option instead of the original perk
		if (applyShaped) {
			const auto shapedIt = std::ranges::find_if(playerProficiencyIt->second.shaped, [&](const ShapedPerk &entry) {
				return entry.level == storedPerk.level && entry.index == storedPerk.index;
			});
			if (shapedIt != playerProficiencyIt->second.shaped.end()) {
				if (auto shapedPerk = buildShapedPerk(shapedIt->option, shapedIt->rank, storedPerk.level, storedPerk.index)) {
					validPerks.push_back(std::move(*shapedPerk));
					usedLevels[level] = true;
					continue;
				}
			}
		}

		validPerks.push_back(levelPerks[index]);
		usedLevels[level] = true;
	}

	(void)std::ranges::sort(validPerks, [](const auto &lhs, const auto &rhs) {
		if (lhs.level != rhs.level) {
			return lhs.level < rhs.level;
		}

		return lhs.index < rhs.index;
	});

	return validPerks;
}

void WeaponProficiency::normalizeStoredState(uint16_t weaponId) {
	if (!isValidWeaponId(weaponId)) {
		return;
	}

	const auto playerProficiencyIt = proficiency.find(weaponId);
	if (playerProficiencyIt == proficiency.end()) {
		return;
	}

	const auto maxExperience = getMaxExperience(weaponId);
	if (maxExperience > 0 && playerProficiencyIt->second.experience > maxExperience) {
		playerProficiencyIt->second.experience = maxExperience;
	}

	if (maxExperience > 0) {
		playerProficiencyIt->second.mastered = playerProficiencyIt->second.experience >= maxExperience;
	}

	playerProficiencyIt->second.perks = collectValidSelectedPerks(weaponId, false);
	dropUnselectedShapedPerks(weaponId);
}

void WeaponProficiency::addStat(WeaponProficiencyBonus_t type, double_t value) {
	auto enumValue = static_cast<uint8_t>(type);
	if (enumValue >= magic_enum::enum_count<WeaponProficiencyBonus_t>()) {
		g_logger().error("[{}]. Type {} is out of range, value {}. Error message: {}", __FUNCTION__, enumValue, value, "Enum value is out of range");
		return;
	}
	m_stats[enumValue] += value;
}

double_t WeaponProficiency::getStat(WeaponProficiencyBonus_t type) const {
	auto enumValue = static_cast<uint8_t>(type);
	try {
		return m_stats.at(enumValue);
	} catch (const std::out_of_range &e) {
		g_logger().error("[{}]. Instant type {}. Error message: {}", __FUNCTION__, enumValue, e.what());
	}
	return 0;
}

void WeaponProficiency::resetStats() {
	m_stats.fill(0);
}

void WeaponProficiency::addSkillPercentage(skills_t skill, SkillPercentage_t type, double_t value) {
	using enum SkillPercentage_t;
	auto &skillPercentage = m_skillPercentages[skill];
	skillPercentage.skill = skill;

	switch (type) {
		case AutoAttack:
			skillPercentage.autoAttack += value;
			break;
		case SpellDamage:
			skillPercentage.spellDamage += value;
			break;
		case SpellHealing:
			skillPercentage.spellHealing += value;
			break;
		default:
			break;
	}
}

const SkillPercentage &WeaponProficiency::getSkillPercentage(skills_t skill) const {
	static const SkillPercentage defaultSkillPercentage;
	if (auto it = m_skillPercentages.find(skill); it != m_skillPercentages.end()) {
		return it->second;
	}
	return defaultSkillPercentage;
}

void WeaponProficiency::addSpecializedMagic(CombatType_t type, uint16_t value) {
	auto enumValue = static_cast<uint8_t>(type);
	try {
		m_specializedMagic.at(enumValue) += value;
	} catch (const std::out_of_range &e) {
		g_logger().error("[{}]. Type {} is out of range, value {}. Error message: {}", __FUNCTION__, enumValue, value, e.what());
	}
}

uint16_t WeaponProficiency::getSpecializedMagic(CombatType_t type) const {
	auto enumValue = static_cast<uint8_t>(type);
	try {
		return m_specializedMagic.at(enumValue);
	} catch (const std::out_of_range &e) {
		g_logger().error("[{}]. Instant type {}. Error message: {}", __FUNCTION__, enumValue, e.what());
	}
	return 0;
}

void WeaponProficiency::resetSpecializedMagic() {
	m_specializedMagic.fill(0);
}

uint32_t WeaponProficiency::getSkillBonus(skills_t type) const {
	const auto enumValue = static_cast<int32_t>(type);
	if (!isTrackedWeaponProficiencySkill(type)) {
		g_logger().error("[{}]. Skill type {} is out of range.", __FUNCTION__, enumValue);
		return 0;
	}

	return m_skills[static_cast<size_t>(enumValue)];
}

void WeaponProficiency::addSkillBonus(skills_t type, uint32_t value) {
	const auto enumValue = static_cast<int32_t>(type);
	if (!isTrackedWeaponProficiencySkill(type)) {
		g_logger().error("[{}]. Type {} is out of range, value {}.", __FUNCTION__, enumValue, value);
		return;
	}

	m_skills[static_cast<size_t>(enumValue)] += value;
}

void WeaponProficiency::resetSkillBonuses() {
	m_skills.fill(0);
}

double_t WeaponProficiency::getPowerfulFoeDamage() const {
	return m_powerfulFoeDamage;
}

void WeaponProficiency::addPowerfulFoeDamage(double_t percent) {
	m_powerfulFoeDamage += percent;
}

void WeaponProficiency::resetPowerfulFoeDamage() {
	m_powerfulFoeDamage = 0;
}

const WeaponProficiencyCriticalBonus &WeaponProficiency::getAutoAttackCritical() const {
	return m_autoAttackCritical;
}

void WeaponProficiency::addAutoAttackCritical(const WeaponProficiencyCriticalBonus &bonus) {
	m_autoAttackCritical.chance += bonus.chance;
	m_autoAttackCritical.damage += bonus.damage;
}

const WeaponProficiencyCriticalBonus &WeaponProficiency::getRunesCritical() const {
	return m_runesCritical;
}

void WeaponProficiency::addRunesCritical(const WeaponProficiencyCriticalBonus &bonus) {
	m_runesCritical.chance += bonus.chance;
	m_runesCritical.damage += bonus.damage;
}

const WeaponProficiencyCriticalBonus &WeaponProficiency::getGeneralCritical() const {
	return m_generalCritical;
}

void WeaponProficiency::addGeneralCritical(const WeaponProficiencyCriticalBonus &bonus) {
	m_generalCritical.chance += bonus.chance;
	m_generalCritical.damage += bonus.damage;
}

WeaponProficiencyCriticalBonus WeaponProficiency::getElementCritical(CombatType_t type) const {
	if (type == COMBAT_NONE) {
		return {};
	}
	const auto enumValue = static_cast<uint8_t>(type);
	if (enumValue < m_elementCritical.size()) {
		return m_elementCritical[enumValue];
	}
	g_logger().error("[{}]. Element type {} is out of range.", __FUNCTION__, enumValue);
	return {};
}

void WeaponProficiency::addElementCritical(CombatType_t type, const WeaponProficiencyCriticalBonus &bonus) {
	if (type == COMBAT_NONE) {
		return;
	}

	const auto enumValue = static_cast<uint8_t>(type);
	if (enumValue >= m_elementCritical.size()) {
		g_logger().error("[{}]. Type {} is out of range.", __FUNCTION__, enumValue);
		return;
	}

	m_elementCritical[enumValue].chance += bonus.chance;
	m_elementCritical[enumValue].damage += bonus.damage;
}

uint32_t WeaponProficiency::getSpellBonus(uint16_t spellId, WeaponProficiencySpellBoost_t boost) const {
	using enum WeaponProficiencySpellBoost_t;

	auto it = m_spellsBonuses.find(spellId);
	if (it == m_spellsBonuses.end()) {
		return 0;
	}

	const auto &[leech, increase, decrease] = it->second;
	switch (boost) {
		case COOLDOWN:
			return decrease.cooldown;
		case MANA:
			return decrease.manaCost;
		case SECONDARY_GROUP_COOLDOWN:
			return decrease.secondaryGroupCooldown;
		case CRITICAL_CHANCE:
			return increase.criticalChance;
		case CRITICAL_DAMAGE:
			return increase.criticalDamage;
		case DAMAGE:
			return increase.damage;
		case DAMAGE_REDUCTION:
			return increase.damageReduction;
		case HEAL:
			return increase.heal;
		case LIFE_LEECH:
			return leech.life;
		case MANA_LEECH:
			return leech.mana;
		default:
			return 0;
	}
}

void WeaponProficiency::addSpellBonus(uint16_t spellId, const WeaponProficiencySpells::Bonus &bonus) {
	if (auto it = m_spellsBonuses.find(spellId); it != m_spellsBonuses.end()) {
		it->second.decrease.cooldown += bonus.decrease.cooldown;
		it->second.decrease.manaCost += bonus.decrease.manaCost;
		it->second.decrease.secondaryGroupCooldown += bonus.decrease.secondaryGroupCooldown;
		it->second.increase.additionalTarget += bonus.increase.additionalTarget;
		it->second.increase.area = it->second.increase.area || bonus.increase.area;
		it->second.increase.criticalChance += bonus.increase.criticalChance;
		it->second.increase.criticalDamage += bonus.increase.criticalDamage;
		it->second.increase.damage += bonus.increase.damage;
		it->second.increase.damageReduction += bonus.increase.damageReduction;
		it->second.increase.duration += bonus.increase.duration;
		it->second.increase.heal += bonus.increase.heal;
		it->second.leech.life += bonus.leech.life;
		it->second.leech.mana += bonus.leech.mana;
		return;
	}
	m_spellsBonuses[spellId] = bonus;
}

void WeaponProficiency::setPerfectShotBonus(uint8_t range, double_t damage) {
	m_perfectShot.range = range;
	m_perfectShot.damage += damage;
}

const WeaponProficiencyPerfectShotBonus &WeaponProficiency::getPerfectShotBonus() const {
	return m_perfectShot;
}

void WeaponProficiency::resetPerfectShotBonus() {
	m_perfectShot = {};
}

double_t WeaponProficiency::getBestiaryDamage(uint8_t race) const {
	if (auto it = m_bestiaryDamage.find(race); it != m_bestiaryDamage.end()) {
		return it->second;
	}

	return 0;
}

void WeaponProficiency::addBestiaryDamage(uint8_t race, double_t bonus) {
	if (auto it = m_bestiaryDamage.find(race); it != m_bestiaryDamage.end()) {
		it->second += bonus;
		return;
	}
	m_bestiaryDamage[race] = bonus;
}

void WeaponProficiency::resetBestiaryDamage() {
	m_bestiaryDamage.clear();
}

uint16_t WeaponProficiency::getSkillValueFromWeapon() const {
	const auto &weapon = m_player.getWeapon(true);
	if (!weapon) {
		return 0;
	}

	const auto weaponId = weapon->getID();
	if (!isValidWeaponId(weaponId)) {
		g_logger().error("{} - Invalid weapon ID: {}", __FUNCTION__, weaponId);
		return 0;
	}

	switch (Item::items[weaponId].type) {
		case ITEM_TYPE_SWORD:
			return m_player.getSkillLevel(SKILL_SWORD);
		case ITEM_TYPE_AXE:
			return m_player.getSkillLevel(SKILL_AXE);
		case ITEM_TYPE_CLUB:
			return m_player.getSkillLevel(SKILL_CLUB);
		case ITEM_TYPE_WAND:
			return m_player.getMagicLevel();
		case ITEM_TYPE_DISTANCE:
			return m_player.getSkillLevel(SKILL_DISTANCE);
		default:
			return 0;
	}
}

void WeaponProficiency::applyAutoAttackCritical(CombatDamage &damage) const {
	if (damage.origin == ORIGIN_FIST || damage.origin == ORIGIN_MELEE || damage.origin == ORIGIN_RANGED) {
		const auto &autoAttackCritical = getAutoAttackCritical();
		damage.criticalChance += autoAttackCritical.chance * 10000;
		damage.criticalDamage += autoAttackCritical.damage * 10000;
	}
}

void WeaponProficiency::applyRunesCritical(CombatDamage &damage, bool aggressive) const {
	if (!damage.runeSpellName.empty() && aggressive) {
		const auto &runesCritical = getRunesCritical();
		damage.criticalChance += runesCritical.chance * 10000;
		damage.criticalDamage += runesCritical.damage * 10000;
	}
}

void WeaponProficiency::applyElementCritical(CombatDamage &damage) const {
	if (damage.primary.type == COMBAT_NONE || damage.primary.type >= COMBAT_COUNT) {
		return;
	}

	const auto elementCritical = getElementCritical(damage.primary.type);
	if (elementCritical.chance > 0 || elementCritical.damage > 0) {
		damage.criticalChance += elementCritical.chance * 10000;
		damage.criticalDamage += elementCritical.damage * 10000;
	}
}

void WeaponProficiency::applyBestiaryDamage(CombatDamage &damage, const std::shared_ptr<Monster> &monster) const {
	if (!monster) {
		return;
	}
	const auto &monsterType = monster->getMonsterType();
	if (!monsterType) {
		return;
	}

	const auto race = magic_enum::enum_integer(monsterType->info.bestiaryRace);
	if (race > 0) {
		const auto bestiaryDamage = getBestiaryDamage(race);
		damage.primary.value *= 1 + bestiaryDamage;
		damage.secondary.value *= 1 + bestiaryDamage;
	}
}

void WeaponProficiency::applyPowerfulFoeDamage(CombatDamage &damage, const std::shared_ptr<Monster> &monster) const {
	using enum WeaponProficiencyBonus_t;
	if (!monster) {
		return;
	}

	const auto forgeStack = monster->getForgeStack();
	const auto mt = monster->getMonsterType();
	if (forgeStack > 0 || (mt && mt->isBoss())) {
		const auto bonusDamage = getPowerfulFoeDamage();
		damage.primary.value *= 1 + bonusDamage;
		damage.secondary.value *= 1 + bonusDamage;
	}
}

void WeaponProficiency::applySkillAutoAttackPercentage(CombatDamage &damage) const {
	using enum WeaponProficiencyBonus_t;

	if (damage.origin != ORIGIN_FIST && damage.origin != ORIGIN_MELEE && damage.origin != ORIGIN_RANGED) {
		return;
	}

	const auto &weapon = m_player.getWeapon(true);
	if (!weapon) {
		return;
	}

	for (const auto &[skill, skillPercentage] : m_skillPercentages) {
		if (skillPercentage.autoAttack <= 0) {
			continue;
		}

		const auto bonusDamage = m_player.getSkillLevel(skill) * skillPercentage.autoAttack;

		if (damage.primary.type != COMBAT_NONE) {
			damage.primary.value -= std::ceil(bonusDamage);
		}
		if (damage.secondary.type != COMBAT_NONE) {
			damage.secondary.value -= std::ceil(bonusDamage);
		}
	}

	// 15.40 (Rat Claws): a percentage of the highest combat skill
	if (const auto highestPercentage = getStat(HIGHEST_SKILL_AUTO_ATTACK); highestPercentage > 0) {
		uint16_t highestSkill = 0;
		for (const auto skill : { SKILL_FIST, SKILL_CLUB, SKILL_SWORD, SKILL_AXE, SKILL_DISTANCE }) {
			highestSkill = std::max<uint16_t>(highestSkill, m_player.getSkillLevel(skill));
		}
		const auto bonusDamage = highestSkill * highestPercentage;
		if (damage.primary.type != COMBAT_NONE) {
			damage.primary.value -= std::ceil(bonusDamage);
		}
		if (damage.secondary.type != COMBAT_NONE) {
			damage.secondary.value -= std::ceil(bonusDamage);
		}
	}
}

void WeaponProficiency::addHomingMissile(const WeaponProficiencyHomingMissile &missile) {
	if (missile.probability > 0 && missile.multiplier > 0) {
		m_homingMissiles.push_back(missile);
	}
}

void WeaponProficiency::resetHomingMissiles() {
	m_homingMissiles.clear();
}

void WeaponProficiency::tryHomingMissile(const std::shared_ptr<Creature> &target) const {
	if (m_homingMissiles.empty() || !target || target->isRemoved() || target->getHealth() <= 0 || target == m_player.getCreature()) {
		return;
	}

	for (const auto &missile : m_homingMissiles) {
		if (uniform_random(1, 10000) > static_cast<int32_t>(std::lround(missile.probability * 10000))) {
			continue;
		}

		CombatParams params;
		params.combatType = missile.element;
		params.origin = ORIGIN_WEAPON_PROFICIENCY;
		params.impactEffect = CONST_ME_NONE;

		CombatDamage damage;
		damage.origin = ORIGIN_WEAPON_PROFICIENCY;
		damage.primary.type = missile.element;
		damage.primary.value = -static_cast<int32_t>(std::lround(m_player.getLevel() * missile.multiplier));

		if (missile.missileId != 0) {
			g_game().addDistanceEffect(m_player.getPosition(), target->getPosition(), missile.missileId);
		}
		Combat::doCombatHealth(m_player.getCreature(), target, damage, params);
	}
}

void WeaponProficiency::applySkillSpellPercentage(CombatDamage &damage, bool healing) const {
	using enum WeaponProficiencyBonus_t;

	if (damage.instantSpellName.empty()) {
		return;
	}

	if (healing && damage.primary.type != COMBAT_HEALING) {
		return;
	}

	const auto &weapon = m_player.getWeapon(true);
	if (!weapon) {
		return;
	}

	for (const auto &[skill, skillPercentage] : m_skillPercentages) {
		const auto skillPercentageValue = healing ? skillPercentage.spellHealing : skillPercentage.spellDamage;
		if (skillPercentageValue <= 0) {
			continue;
		}

		const auto bonusDamage = std::ceil(m_player.getSkillLevel(skill) * skillPercentageValue);

		if (damage.primary.type != COMBAT_NONE) {
			damage.primary.value += (damage.primary.value < 0 ? -bonusDamage : bonusDamage);
		}
		if (damage.secondary.type != COMBAT_NONE) {
			damage.secondary.value += (damage.secondary.value < 0 ? -bonusDamage : bonusDamage);
		}
	}

	// 15.40 (Perk Shaping): a percentage of the highest combat skill. ASSUMED(15.40): magic level counts as a combat skill.
	if (const auto highestPercentage = getStat(healing ? HIGHEST_SKILL_SPELL_HEALING : HIGHEST_SKILL_SPELL_DAMAGE); highestPercentage > 0) {
		uint32_t highestSkill = m_player.getMagicLevel();
		for (const auto skill : { SKILL_FIST, SKILL_CLUB, SKILL_SWORD, SKILL_AXE, SKILL_DISTANCE }) {
			highestSkill = std::max<uint32_t>(highestSkill, m_player.getSkillLevel(skill));
		}
		const auto bonusDamage = std::ceil(highestSkill * highestPercentage);
		if (damage.primary.type != COMBAT_NONE) {
			damage.primary.value += (damage.primary.value < 0 ? -bonusDamage : bonusDamage);
		}
		if (damage.secondary.type != COMBAT_NONE) {
			damage.secondary.value += (damage.secondary.value < 0 ? -bonusDamage : bonusDamage);
		}
	}
}

void WeaponProficiency::applyOn(WeaponProficiencyHealth_t healthType, WeaponProficiencyGain_t gainType) const {
	using enum WeaponProficiencyBonus_t;

	WeaponProficiencyBonus_t statsType;
	if (healthType == WeaponProficiencyHealth_t::LIFE) {
		statsType = gainType == WeaponProficiencyGain_t::KILL ? LIFE_GAIN_ON_KILL : LIFE_GAIN_ON_HIT;
	} else {
		statsType = gainType == WeaponProficiencyGain_t::KILL ? MANA_GAIN_ON_KILL : MANA_GAIN_ON_HIT;
	}

	const auto statValue = getStat(statsType);
	if (statValue <= 0) {
		return;
	}

	CombatParams params;
	params.combatType = COMBAT_HEALING;

	CombatDamage damage;

	damage.origin = ORIGIN_WEAPON_PROFICIENCY;

	damage.primary.type = params.combatType;
	damage.primary.value = static_cast<int32_t>(statValue);

	const auto &playerCreature = m_player.getCreature();
	if (healthType == WeaponProficiencyHealth_t::LIFE) {
		Combat::doCombatHealth(nullptr, playerCreature, damage, params);
	} else {
		Combat::doCombatMana(nullptr, playerCreature, damage, params);
	}
}

void WeaponProficiency::applySpellAugment(CombatDamage &damage, uint16_t spellId) const {
	if (auto it = m_spellsBonuses.find(spellId); it != m_spellsBonuses.end()) {
		damage.damageMultiplier += static_cast<int32_t>(std::lround(it->second.increase.damage * 100));
		damage.healingMultiplier += static_cast<int32_t>(std::lround(it->second.increase.heal * 100));
		damage.criticalChance += it->second.increase.criticalChance * 10000;
		damage.criticalDamage += it->second.increase.criticalDamage * 10000;
		damage.lifeLeech += it->second.leech.life * 10000;
		damage.manaLeech += it->second.leech.mana * 10000;
	}
}

std::vector<std::pair<std::string, double>> WeaponProficiency::getActiveBestiariesDamage() const {
	using enum WeaponProficiencyBonus_t;
	std::unordered_map<std::string, double, TransparentStringHasher, std::equal_to<>> aggregatedBestiaries;

	const auto weaponId = m_player.getWeaponId(true);

	const auto &perks = getSelectedPerks(weaponId);
	for (const auto &perk : perks) {
		if (perk.type == WEAPON_PROFICIENCY_BESTIARY && !perk.bestiaryName.empty()) {
			aggregatedBestiaries[perk.bestiaryName] += perk.value;
		}
	}

	std::vector<std::pair<std::string, double>> bestiariesDamage;
	bestiariesDamage.reserve(aggregatedBestiaries.size());
	for (const auto &[name, value] : aggregatedBestiaries) {
		(void)bestiariesDamage.emplace_back(name, value);
	}

	(void)std::ranges::sort(bestiariesDamage, [](const auto &lhs, const auto &rhs) {
		return lhs.first < rhs.first;
	});

	return bestiariesDamage;
}

std::optional<std::pair<uint8_t, double>> WeaponProficiency::getActiveElementalCriticalType(WeaponProficiencyBonus_t criticalType) const {
	using enum WeaponProficiencyBonus_t;

	if (criticalType != ELEMENTAL_HIT_CHANCE && criticalType != ELEMENTAL_CRITICAL_EXTRA_DAMAGE) {
		return std::nullopt;
	}

	const auto weaponId = m_player.getWeaponId(true);

	const auto &perks = getSelectedPerks(weaponId);
	std::unordered_map<uint8_t, double> aggregatedByElement;
	std::vector<uint8_t> displayOrder;
	for (const auto &perk : perks) {
		if (perk.type != criticalType || perk.element == COMBAT_NONE) {
			continue;
		}

		const auto elementId = getCipbiaElement(perk.element);
		if (!aggregatedByElement.contains(elementId)) {
			displayOrder.push_back(elementId);
		}
		aggregatedByElement[elementId] += perk.value;
	}

	if (!displayOrder.empty()) {
		auto bestElementId = displayOrder.front();
		auto bestValue = aggregatedByElement[bestElementId];
		for (const auto elementId : displayOrder) {
			const auto value = aggregatedByElement[elementId];
			if (value > bestValue) {
				bestElementId = elementId;
				bestValue = value;
			}
		}
		return std::make_pair(bestElementId, bestValue);
	}

	return std::nullopt;
}

void WeaponProficiency::clearAllStats() {
	resetStats();
	resetSpecializedMagic();
	resetSkillBonuses();
	resetPowerfulFoeDamage();
	resetBestiaryDamage();

	m_skillPercentages.clear();
	m_autoAttackCritical.clear();
	m_runesCritical.clear();
	m_generalCritical.clear();
	m_elementCritical.fill({});
	m_spellsBonuses.clear();
	resetPerfectShotBonus();
	resetHomingMissiles();
}

// ---------------------------------------------------------------------------------------------------------------
// 15.40 Perk Shaping
// ---------------------------------------------------------------------------------------------------------------

std::optional<ProficiencyPerk> WeaponProficiency::buildShapedPerk(uint16_t option, uint8_t rank, uint8_t level, uint8_t index) {
	const auto info = describeShapedOption(option);
	if (!info) {
		return std::nullopt;
	}

	ProficiencyPerk perk;
	perk.level = level;
	perk.index = index;
	perk.type = info->type;
	perk.value = shapedValueAtRank(*info, rank);
	perk.augmentType = info->augmentType;
	perk.spellId = info->spellId;
	perk.bestiaryId = info->bestiaryId;
	perk.bestiaryName = std::string(info->bestiaryName);
	return perk;
}

std::vector<uint16_t> WeaponProficiency::getShapedOptionIds() {
	std::vector<uint16_t> ids;
	for (uint16_t x = 1; x <= 323; ++x) {
		if (describeShapedOption(x).has_value()) {
			ids.push_back(x);
		}
	}
	return ids;
}

const std::vector<ShapedPerk> &WeaponProficiency::getShapedPerks(uint16_t weaponId) const {
	static const std::vector<ShapedPerk> none;
	const auto it = proficiency.find(weaponId);
	return it == proficiency.end() ? none : it->second.shaped;
}

const ShapedPerk* WeaponProficiency::findShapedPerk(uint16_t weaponId, uint8_t level, uint8_t index) const {
	const auto it = proficiency.find(weaponId);
	if (it == proficiency.end()) {
		return nullptr;
	}
	for (const auto &entry : it->second.shaped) {
		if (entry.level == level && entry.index == index) {
			return &entry;
		}
	}
	return nullptr;
}

ShapedPerk* WeaponProficiency::findShapedPerkMutable(uint16_t weaponId, uint8_t level, uint8_t index) {
	return const_cast<ShapedPerk*>(std::as_const(*this).findShapedPerk(weaponId, level, index));
}

uint8_t WeaponProficiency::getShapedWeaponVocations(uint16_t weaponId) const {
	const auto &itemType = Item::items[weaponId];

	// 1) the vocations the weapon names itself
	if (const auto mask = shapedVocationsFromText(itemType); mask != 0) {
		return mask;
	}

	// 2) the vocations of the Spell Augment spells in the weapon's own proficiency (343 of the 667 weapons name no vocation)
	uint8_t mask = 0;
	if (const auto it = proficiencies.find(itemType.proficiencyId); it != proficiencies.end()) {
		for (const auto &level : it->second.level) {
			for (const auto &perk : level.perks) {
				if (perk.type == WeaponProficiencyBonus_t::SPELL_AUGMENT) {
					if (const auto vocation = shapedVocationOfSpell(perk.spellId); vocation >= 0) {
						mask |= static_cast<uint8_t>(1U << vocation);
					}
				}
			}
		}
	}
	if (mask != 0) {
		return mask;
	}

	// 3) ASSUMED(15.40): by weapon type
	switch (itemType.weaponType) {
		case WEAPON_SWORD:
		case WEAPON_AXE:
		case WEAPON_CLUB:
			return 1U << 0;
		case WEAPON_DISTANCE:
			return 1U << 1;
		case WEAPON_WAND:
			return (1U << 2) | (1U << 3);
		case WEAPON_FIST:
			return 1U << 4;
		default:
			return 0;
	}
}

bool WeaponProficiency::canShapeSlot(uint16_t weaponId, uint8_t level, uint8_t index) const {
	// official client text: "You can only adjust your perks while in a protection zone." (public rule of the 15.40 update)
	if (m_player.getZoneType() != ZONE_PROTECTION) {
		m_player.sendTextMessage(MESSAGE_FAILURE, "You can only adjust your perks while in a protection zone.");
		return false;
	}

	if (!isValidWeaponId(weaponId) || Item::items[weaponId].proficiencyId == 0) {
		m_player.sendTextMessage(MESSAGE_FAILURE, "This weapon has no proficiency.");
		return false;
	}

	const auto it = proficiency.find(weaponId);
	if (it == proficiency.end() || level >= getUnlockedLevelCount(weaponId)) {
		m_player.sendTextMessage(MESSAGE_FAILURE, "This proficiency level is not unlocked.");
		return false;
	}

	// only the saved perk of a level can be modified
	const auto selected = std::ranges::any_of(it->second.perks, [&](const ProficiencyPerk &perk) {
		return perk.level == level && perk.index == index;
	});
	if (!selected) {
		m_player.sendTextMessage(MESSAGE_FAILURE, "Select and save the perk before modifying it.");
		return false;
	}
	return true;
}

bool WeaponProficiency::chargeDust(uint64_t amount) {
	if (m_player.getForgeDusts() < amount) {
		m_player.sendTextMessage(MESSAGE_FAILURE, "Not enough dust available.");
		return false;
	}
	m_player.removeForgeDusts(amount);
	return true;
}

void WeaponProficiency::reapplyAfterShaping(uint16_t weaponId) {
	// the bonuses of the equipped weapon are recalculated with the new perk
	if (m_player.getWeaponId(true) == weaponId) {
		clearAllStats();
		applyPerks(weaponId);
	}
	save(weaponId);
}

void WeaponProficiency::dropUnselectedShapedPerks(uint16_t weaponId) {
	const auto it = proficiency.find(weaponId);
	if (it == proficiency.end()) {
		return;
	}

	// a modified slot only lives while its perk is the selected one of the level
	std::erase_if(it->second.shaped, [&](const ShapedPerk &entry) {
		const auto selected = std::ranges::any_of(it->second.perks, [&](const ProficiencyPerk &perk) {
			return perk.level == entry.level && perk.index == entry.index;
		});
		if (!selected) {
			m_reshapeOffers.erase(std::make_tuple(weaponId, entry.level, entry.index));
		}
		return !selected;
	});
}

WeaponProficiency::ShapeResult WeaponProficiency::shapePerk(uint16_t weaponId, uint8_t level, uint8_t index) {
	if (!canShapeSlot(weaponId, level, index)) {
		return ShapeResult::Failed;
	}
	auto &data = proficiency.at(weaponId);
	if (findShapedPerk(weaponId, level, index)) {
		m_player.sendTextMessage(MESSAGE_FAILURE, "This perk was already modified.");
		return ShapeResult::Failed;
	}
	if (data.shaped.size() >= SHAPED_MAX_PER_WEAPON) {
		m_player.sendTextMessage(MESSAGE_FAILURE, "You cannot modify more perks of this weapon.");
		return ShapeResult::Failed;
	}
	// official client text (weapon_proficiency_perk_level_3_not_unlocked): "Level %1 has not been unlocked yet."
	if (getUnlockedLevelCount(weaponId) < SHAPED_MIN_LEVEL) {
		m_player.sendTextMessage(MESSAGE_FAILURE, fmt::format("Level {} has not been unlocked yet.", SHAPED_MIN_LEVEL));
		return ShapeResult::Failed;
	}
	// the second modification needs the weapon mastery
	if (data.shaped.size() == 1 && !data.mastered) {
		m_player.sendTextMessage(MESSAGE_FAILURE, "You need the mastery of this weapon to modify a second perk.");
		return ShapeResult::Failed;
	}

	// options that fit the weapon and are not used by the other modified perk
	const auto vocations = getShapedWeaponVocations(weaponId);
	std::vector<uint16_t> candidates;
	for (const auto option : getShapedOptionIds()) {
		const auto info = describeShapedOption(option);
		if (info->vocationIndex >= 0 && (vocations & (1U << info->vocationIndex)) == 0) {
			continue;
		}
		const auto used = std::ranges::any_of(data.shaped, [option](const ShapedPerk &entry) {
			return entry.option == option;
		});
		if (!used) {
			candidates.push_back(option);
		}
	}
	if (candidates.empty()) {
		m_player.sendTextMessage(MESSAGE_FAILURE, "There is no option available for this weapon.");
		return ShapeResult::Failed;
	}

	if (!chargeDust(SHAPED_SHAPE_COST[data.shaped.size()])) {
		return ShapeResult::Failed;
	}

	// the first option is drawn at the lowest rank (Reshape offers a choice afterwards)
	const auto option = candidates[static_cast<size_t>(uniform_random(0, static_cast<int32_t>(candidates.size()) - 1))];
	data.shaped.push_back({ level, index, option, 0 });
	reapplyAfterShaping(weaponId);
	return ShapeResult::Ok;
}

WeaponProficiency::ShapeResult WeaponProficiency::refineShapedPerk(uint16_t weaponId, uint8_t level, uint8_t index) {
	auto* entry = findShapedPerkMutable(weaponId, level, index);
	if (!entry || !canShapeSlot(weaponId, level, index)) {
		return ShapeResult::Failed;
	}
	if (entry->rank >= SHAPED_MAX_RANK) {
		m_player.sendTextMessage(MESSAGE_FAILURE, "Maximum rank has been reached.");
		return ShapeResult::Failed;
	}
	if (!chargeDust(SHAPED_REFINE_COST[entry->rank])) {
		return ShapeResult::Failed;
	}

	++entry->rank;
	reapplyAfterShaping(weaponId);
	return ShapeResult::Ok;
}

WeaponProficiency::ShapeResult WeaponProficiency::maximiseShapedPerk(uint16_t weaponId, uint8_t level, uint8_t index) {
	auto* entry = findShapedPerkMutable(weaponId, level, index);
	if (!entry || !canShapeSlot(weaponId, level, index)) {
		return ShapeResult::Failed;
	}
	if (entry->rank >= SHAPED_MAX_RANK) {
		m_player.sendTextMessage(MESSAGE_FAILURE, "Maximum rank has been reached.");
		return ShapeResult::Failed;
	}
	// removeItemOfType only removes when the whole amount is found
	if (!m_player.removeItemOfType(SHAPED_LUNAR_ASCENSION_ORB, SHAPED_MAXIMISE_ORBS, -1, false)) {
		m_player.sendTextMessage(MESSAGE_FAILURE, "You need a Lunar Ascension Orb.");
		return ShapeResult::Failed;
	}

	entry->rank = SHAPED_MAX_RANK;
	reapplyAfterShaping(weaponId);
	return ShapeResult::Ok;
}

WeaponProficiency::ShapeResult WeaponProficiency::reshapePerk(uint16_t weaponId, uint8_t level, uint8_t index, std::vector<ShapedPerkOffer> &offers) {
	offers.clear();
	const auto* entry = findShapedPerk(weaponId, level, index);
	if (!entry || !canShapeSlot(weaponId, level, index)) {
		return ShapeResult::Failed;
	}

	// options that fit the weapon, other than the current one and the one of the other modified perk
	const auto &data = proficiency.at(weaponId);
	const auto vocations = getShapedWeaponVocations(weaponId);
	std::vector<uint16_t> candidates;
	for (const auto option : getShapedOptionIds()) {
		const auto info = describeShapedOption(option);
		if (info->vocationIndex >= 0 && (vocations & (1U << info->vocationIndex)) == 0) {
			continue;
		}
		const auto used = std::ranges::any_of(data.shaped, [option](const ShapedPerk &other) {
			return other.option == option;
		});
		if (!used) {
			candidates.push_back(option);
		}
	}
	if (candidates.size() < SHAPED_OFFERS) {
		m_player.sendTextMessage(MESSAGE_FAILURE, "There are not enough options available for this weapon.");
		return ShapeResult::Failed;
	}

	if (!chargeDust(SHAPED_RESHAPE_COST)) {
		return ShapeResult::Failed;
	}

	// 3 distinct options with the rank of the current perk; each has a small chance of coming one rank higher
	const auto currentRank = entry->rank;
	for (uint8_t i = 0; i < SHAPED_OFFERS; ++i) {
		const auto pick = static_cast<size_t>(uniform_random(0, static_cast<int32_t>(candidates.size()) - 1));
		const bool higherRank = currentRank < SHAPED_MAX_RANK && uniform_random(1, 100) <= SHAPED_HIGHER_RANK_CHANCE;
		offers.push_back({ candidates[pick], static_cast<uint8_t>(currentRank + (higherRank ? 1 : 0)) });
		candidates.erase(candidates.begin() + static_cast<std::ptrdiff_t>(pick));
	}
	m_reshapeOffers[std::make_tuple(weaponId, level, index)] = offers;
	return ShapeResult::Ok;
}

WeaponProficiency::ShapeResult WeaponProficiency::selectReshapeOption(uint16_t weaponId, uint8_t level, uint8_t index, uint8_t option) {
	auto* entry = findShapedPerkMutable(weaponId, level, index);
	const auto offersIt = m_reshapeOffers.find(std::make_tuple(weaponId, level, index));
	if (!entry || offersIt == m_reshapeOffers.end() || option >= offersIt->second.size() || !canShapeSlot(weaponId, level, index)) {
		return ShapeResult::Failed;
	}

	entry->option = offersIt->second[option].option;
	entry->rank = offersIt->second[option].rank;
	m_reshapeOffers.erase(offersIt);
	reapplyAfterShaping(weaponId);
	return ShapeResult::Ok;
}

WeaponProficiency::ShapeResult WeaponProficiency::clearShapedPerk(uint16_t weaponId, uint8_t level, uint8_t index) {
	if (m_player.getZoneType() != ZONE_PROTECTION) {
		m_player.sendTextMessage(MESSAGE_FAILURE, "You can only adjust your perks while in a protection zone.");
		return ShapeResult::Failed;
	}
	const auto it = proficiency.find(weaponId);
	if (it == proficiency.end() || !findShapedPerk(weaponId, level, index)) {
		return ShapeResult::Failed;
	}

	// free: the perk goes back to the original one and the refines are lost
	std::erase_if(it->second.shaped, [&](const ShapedPerk &entry) {
		return entry.level == level && entry.index == index;
	});
	m_reshapeOffers.erase(std::make_tuple(weaponId, level, index));
	reapplyAfterShaping(weaponId);
	return ShapeResult::Ok;
}
