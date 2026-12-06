/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (©) 2019–present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#include "game/character_auction/character_auction.hpp"

#include "account/account.hpp"
#include "config/configmanager.hpp"
#include "creatures/appearance/outfit/outfit.hpp"
#include "creatures/players/components/player_achievement.hpp"
#include "creatures/players/player.hpp"
#include "creatures/players/vocations/vocation.hpp"
#include "database/database.hpp"
#include "enums/account_coins.hpp"
#include "enums/account_errors.hpp"
#include "game/game.hpp"
#include "io/iomarket.hpp"
#include "items/tile.hpp"
#include "lib/di/container.hpp"
#include "map/house/house.hpp"
#include "utils/tools.hpp"

#ifndef USE_PRECOMPILED_HEADERS
	#include <algorithm>
	#include <cctype>
	#include <ctime>
	#include <limits>
	#include <map>
#endif

namespace {
	// Blessing 1 is the Twist of Fate; 2 to 8 are the seven regular ones.
	constexpr uint8_t TwistOfFate = 1;
	constexpr uint8_t LastBlessing = 8;
	constexpr size_t MaximumGroupEntries = 256; // the position inside the category is one byte of the id

	uint32_t positiveConfig(ConfigKey_t key, uint32_t fallback) {
		const auto value = g_configManager().getNumber(key);
		return value > 0 ? static_cast<uint32_t>(value) : fallback;
	}

	uint32_t saturatingAdd(uint32_t left, uint32_t right) {
		const auto maximum = std::numeric_limits<uint32_t>::max();
		return right > maximum - left ? maximum : left + right;
	}

	using ItemTotals = std::map<std::pair<uint16_t, uint8_t>, uint32_t>;

	void addItems(ItemTotals &totals, const ItemsTierCountList &items) {
		for (const auto &[key, amount] : items) {
			auto &total = totals[{ key.first, key.second }];
			total = saturatingAdd(total, amount);
		}
	}

	std::vector<CharacterAuctionItem> toItemList(const ItemTotals &totals) {
		std::vector<CharacterAuctionItem> items;
		items.reserve(totals.size());
		for (const auto &[key, amount] : totals) {
			if (key.first != 0 && amount > 0) {
				items.push_back({ key.first, key.second, amount });
			}
		}
		return items;
	}

	// Today's 00:00 in the server's local time, which is the clock the server save follows.
	int64_t localMidnight(std::time_t now) {
		std::tm local {};
#ifdef _WIN32
		localtime_s(&local, &now);
#else
		localtime_r(&now, &local);
#endif
		local.tm_hour = 0;
		local.tm_min = 0;
		local.tm_sec = 0;
		local.tm_isdst = -1;
		return static_cast<int64_t>(std::mktime(&local));
	}

	uint32_t serverSaveSecondOfDay() {
		const auto parts = vectorAtoi(explodeString(g_configManager().getString(GLOBAL_SERVER_SAVE_TIME), ":"));
		const auto part = [&parts](size_t index, int32_t limit) -> uint32_t {
			if (index >= parts.size()) {
				return 0;
			}
			return static_cast<uint32_t>(std::clamp(parts[index], 0, limit));
		};
		return part(0, 23) * 3600 + part(1, 59) * 60 + part(2, 59);
	}

	// Adds one sales argument to a group; the id carries the category and the position inside it.
	void addHighlight(CharacterAuctionHighlightGroup &group, std::string text) {
		if (group.entries.size() >= MaximumGroupEntries) {
			return;
		}
		const auto index = static_cast<uint8_t>(group.entries.size());
		group.entries.push_back({ CharacterAuctionRules::makeHighlightId(group.category, index), std::move(text) });
	}

	// "sword fighting" -> "Sword Fighting"
	std::string titleCase(std::string text) {
		bool startOfWord = true;
		for (auto &character : text) {
			if (character == ' ') {
				startOfWord = true;
			} else if (startOfWord) {
				character = static_cast<char>(std::toupper(static_cast<unsigned char>(character)));
				startOfWord = false;
			}
		}
		return text;
	}

	uint64_t coinsWorth(const ItemsTierCountList &items) {
		uint64_t worth = 0;
		for (const auto &[key, amount] : items) {
			if (key.first == ITEM_GOLD_COIN) {
				worth += amount;
			} else if (key.first == ITEM_PLATINUM_COIN) {
				worth += static_cast<uint64_t>(amount) * 100;
			} else if (key.first == ITEM_CRYSTAL_COIN) {
				worth += static_cast<uint64_t>(amount) * 10000;
			}
		}
		return worth;
	}

	std::string activeStatusList() {
		return fmt::format(
			"{}, {}, {}",
			static_cast<uint8_t>(CharacterAuctionStatus::Pending),
			static_cast<uint8_t>(CharacterAuctionStatus::Running),
			static_cast<uint8_t>(CharacterAuctionStatus::AwaitingPayment)
		);
	}
} // namespace

CharacterAuction &CharacterAuction::getInstance() {
	return inject<CharacterAuction>();
}

bool CharacterAuction::isEnabled() const {
	return g_configManager().getBoolean(CHARACTER_AUCTION_ENABLED);
}

CharacterAuctionSettings CharacterAuction::getSettings() const {
	const CharacterAuctionSettings defaults;

	CharacterAuctionSettings settings;
	settings.fee = positiveConfig(CHARACTER_AUCTION_FEE, defaults.fee);
	settings.commissionPercent = std::min<uint32_t>(positiveConfig(CHARACTER_AUCTION_COMMISSION_PERCENT, defaults.commissionPercent), 100);
	settings.minimumBid = positiveConfig(CHARACTER_AUCTION_MIN_BID, defaults.minimumBid);
	settings.minimumDays = positiveConfig(CHARACTER_AUCTION_MIN_DAYS, defaults.minimumDays);
	settings.maximumDays = std::max(settings.minimumDays, positiveConfig(CHARACTER_AUCTION_MAX_DAYS, defaults.maximumDays));
	settings.minimumLevel = positiveConfig(CHARACTER_AUCTION_MIN_LEVEL, defaults.minimumLevel);
	return settings;
}

CharacterAuctionWindow CharacterAuction::getWindow(const CharacterAuctionSettings &settings) const {
	const auto now = getTimeNow();
	const auto serverSave = CharacterAuctionRules::nextServerSave(static_cast<int64_t>(now), localMidnight(now), serverSaveSecondOfDay());
	return CharacterAuctionRules::computeWindow(settings, serverSave);
}

CharacterAuctionSellerState CharacterAuction::collectSellerState(const std::shared_ptr<Player> &player, const CharacterAuctionSettings &) const {
	CharacterAuctionSellerState state;
	if (!player) {
		return state;
	}

	const auto guid = player->getGUID();
	auto &database = g_database();

	state.level = player->getLevel();
	const auto ownedHouse = g_game().map.houses.getHouseByPlayerId(guid);
	state.ownsHouse = ownedHouse != nullptr;
	// Only the side that gives the house away is known here; that side already fails "may not own any houses".
	state.inHouseTransfer = ownedHouse && ownedHouse->getTransferStatus();
	state.bidsOnHouse = g_game().map.houses.getHouseByBidderName(player->getName()) != nullptr;
	state.inGuild = player->getGuild() != nullptr;
	state.hasGuildApplication = database.storeQuery(fmt::format("SELECT `player_id` FROM `guild_invites` WHERE `player_id` = {} LIMIT 1", guid)) != nullptr;
	state.marketOffers = IOMarket::getPlayerOfferCount(guid);

	if (const auto result = database.storeQuery(fmt::format("SELECT `deletion` FROM `players` WHERE `id` = {}", guid))) {
		state.scheduledForDeletion = result->getNumber<uint64_t>("deletion") != 0;
	}

	state.hasSkull = player->getSkull() != SKULL_NONE;

	const auto tile = player->getTile();
	state.inProtectionZone = tile && tile->hasFlag(TILESTATE_PROTECTIONZONE);
	state.hasLogoutBlock = player->isPzLocked() || player->hasCondition(CONDITION_INFIGHT);

	state.accountHasAuction = accountHasActiveAuction(player->getAccountId());

	if (const auto account = player->getAccount()) {
		const auto [coins, error] = account->getCoins(CoinType::Transferable);
		state.transferableCoins = error == AccountErrors_t::Ok ? coins : 0;
	}

	return state;
}

std::vector<CharacterAuctionCondition> CharacterAuction::getConditions(const std::shared_ptr<Player> &player) const {
	const auto settings = getSettings();
	auto conditions = CharacterAuctionRules::evaluateConditions(settings, collectSellerState(player, settings));
	if (!isEnabled()) {
		conditions.insert(conditions.begin(), { "The Character Auction is enabled on this game world.", false });
	}
	return conditions;
}

CharacterAuctionBaseData CharacterAuction::getBaseData(const std::shared_ptr<Player> &player) const {
	CharacterAuctionBaseData data;
	if (!player) {
		return data;
	}

	const auto settings = getSettings();
	const auto window = getWindow(settings);
	const auto outfit = player->getDefaultOutfit();
	const auto maximumU16 = static_cast<uint32_t>(std::numeric_limits<uint16_t>::max());

	data.name = player->getName();
	data.level = static_cast<uint16_t>(std::min(player->getLevel(), maximumU16));
	data.vocation = player->getVocation() ? player->getVocation()->getClientId() : 0;
	data.lookType = outfit.lookType;
	data.lookHead = outfit.lookHead;
	data.lookBody = outfit.lookBody;
	data.lookLegs = outfit.lookLegs;
	data.lookFeet = outfit.lookFeet;
	data.lookAddons = outfit.lookAddons;
	data.lookTypeEx = outfit.lookTypeEx;

	// ASSUMED(15.40): the numbers of the world type; the client only picks an icon and a text from it.
	switch (g_game().getWorldType()) {
		case WORLD_TYPE_NO_PVP:
			data.worldType = 1;
			break;
		case WORLD_TYPE_PVP_ENFORCED:
			data.worldType = 2;
			break;
		default:
			data.worldType = 0;
			break;
	}

	data.minimumEnd = window.minimumEnd;
	data.maximumEnd = window.maximumEnd;
	data.minimumBid = static_cast<uint16_t>(std::min(settings.minimumBid, maximumU16));
	data.conditions = getConditions(player);
	return data;
}

std::vector<CharacterAuctionItem> CharacterAuction::collectItems(const std::shared_ptr<Player> &player) const {
	if (!player) {
		return {};
	}

	ItemTotals totals;
	addItems(totals, player->getInventoryItemsId(true));
	addItems(totals, player->getDepotChestItemsId());
	addItems(totals, player->getDepotInboxItemsId());
	for (const auto &[itemId, amount] : player->getStashItems()) {
		auto &total = totals[{ itemId, 0 }];
		total = saturatingAdd(total, amount);
	}
	return toItemList(totals);
}

std::vector<CharacterAuctionItem> CharacterAuction::collectStoreItems(const std::shared_ptr<Player> &player) const {
	if (!player) {
		return {};
	}

	ItemTotals totals;
	addItems(totals, player->getStoreInboxItemsId());
	return toItemList(totals);
}

// The official client only draws the category icon and the text sent by the server.
// The wording of skills, gold, achievements, blessings and charm points is the one of prints of the official
// client (2021). ASSUMED(15.40): that it is unchanged in 15.40, the wording of the magic level line and of every
// other category, and which values are offered.
std::vector<CharacterAuctionHighlightGroup> CharacterAuction::collectHighlights(const std::shared_ptr<Player> &player) const {
	std::vector<CharacterAuctionHighlightGroup> groups;
	if (!player) {
		return groups;
	}

	using enum CharacterAuctionHighlightCategory;
	const auto addGroup = [&groups](CharacterAuctionHighlightGroup &&group) {
		if (!group.entries.empty()) {
			groups.push_back(std::move(group));
		}
	};

	CharacterAuctionHighlightGroup skills { Skills, "Skills", {} };
	if (const auto magicLevel = player->getBaseMagicLevel(); magicLevel > 0) {
		addHighlight(skills, fmt::format("{} Magic Level (Loyalty bonus not included)", magicLevel));
	}
	for (uint8_t skill = SKILL_FIST; skill <= SKILL_FISHING; ++skill) {
		// Every skill starts at 10; only trained ones are a sales argument.
		if (const auto value = player->getBaseSkill(skill); value > 10) {
			addHighlight(skills, fmt::format("{} {} (Loyalty bonus not included)", value, titleCase(getSkillName(skill))));
		}
	}
	addGroup(std::move(skills));

	CharacterAuctionHighlightGroup gold { Gold, "Gold", {} };
	if (const auto total = player->getBankBalance() + player->getMoney() + coinsWorth(player->getDepotChestItemsId()); total > 0) {
		addHighlight(gold, fmt::format("{} Gold total in bank, inventory and depot", total));
	}
	addGroup(std::move(gold));

	CharacterAuctionHighlightGroup achievements { Achievements, "Achievements", {} };
	const auto unlockedAchievements = player->achiev().getUnlockedAchievements();
	if (const auto points = player->achiev().getPoints(); points > 0 || !unlockedAchievements.empty()) {
		addHighlight(achievements, fmt::format("{} Achievement Points", points));
	}
	for (const auto &[achievementId, unlockedAt] : unlockedAchievements) {
		if (const auto achievement = g_game().getAchievementById(achievementId); !achievement.name.empty()) {
			addHighlight(achievements, fmt::format("Achievement \"{}\" accomplished", achievement.name));
		}
	}
	addGroup(std::move(achievements));

	CharacterAuctionHighlightGroup blessings { Blessings, "Blessings", {} };
	uint32_t blessingCount = 0;
	for (uint8_t blessing = TwistOfFate + 1; blessing <= LastBlessing; ++blessing) {
		if (player->hasBlessing(blessing)) {
			++blessingCount;
		}
	}
	addHighlight(blessings, fmt::format("Blessings active: {}/{}, Twist of Fate active: {}", blessingCount, LastBlessing - TwistOfFate, player->hasBlessing(TwistOfFate) ? "yes" : "no"));
	addGroup(std::move(blessings));

	CharacterAuctionHighlightGroup storeAssets { StoreAssets, "Store Assets", {} };
	if (const auto outfits = player->getOutfits().size(); outfits > 0) {
		addHighlight(storeAssets, fmt::format("{} outfits", formatNumber(outfits)));
	}
	addGroup(std::move(storeAssets));

	CharacterAuctionHighlightGroup bestiary { Bestiary, "Bestiary", {} };
	if (const auto totalCharmPoints = player->getMaxCharmPoints(); totalCharmPoints > 0) {
		addHighlight(bestiary, fmt::format("Total Charm Points {}, Unused Charm Points: {}", totalCharmPoints, player->getCharmPoints()));
	}
	addGroup(std::move(bestiary));

	CharacterAuctionHighlightGroup prey { PreyHuntingTasks, "Prey and Hunting Tasks", {} };
	if (const auto wildcards = player->getPreyCards(); wildcards > 0) {
		addHighlight(prey, fmt::format("{} prey wildcards", formatNumber(wildcards)));
	}
	if (const auto taskPoints = player->getTaskHuntingPoints(); taskPoints > 0) {
		addHighlight(prey, fmt::format("{} hunting task points", formatNumber(taskPoints)));
	}
	addGroup(std::move(prey));

	CharacterAuctionHighlightGroup exaltation { ExaltationSummary, "Exaltation Forge", {} };
	if (const auto dust = player->getForgeDusts(); dust > 0) {
		addHighlight(exaltation, fmt::format("{} dust", formatNumber(dust)));
	}
	addGroup(std::move(exaltation));

	CharacterAuctionHighlightGroup bosstiary { Bosstiary, "Bosstiary", {} };
	if (const auto bossPoints = player->getBossPoints(); bossPoints > 0) {
		addHighlight(bosstiary, fmt::format("{} boss points", formatNumber(bossPoints)));
	}
	addGroup(std::move(bosstiary));

	return groups;
}

std::vector<std::string> CharacterAuction::checkConfiguration(const std::shared_ptr<Player> &player, const CharacterAuctionRequest &request) const {
	if (!player) {
		return { "The character is not available." };
	}

	if (!isEnabled()) {
		return { "The Character Auction is currently disabled." };
	}

	const auto settings = getSettings();
	const auto state = collectSellerState(player, settings);

	// A condition that stopped being fulfilled after the dialog was opened blocks the confirmation too.
	std::vector<std::string> errors;
	for (const auto &condition : CharacterAuctionRules::evaluateConditions(settings, state)) {
		if (!condition.fulfilled) {
			errors.emplace_back("Condition not fulfilled: " + condition.text);
		}
	}

	auto requestErrors = CharacterAuctionRules::validateRequest(
		settings,
		getWindow(settings),
		request,
		collectItems(player),
		collectStoreItems(player),
		collectHighlights(player),
		// The missing fee is already reported by the conditions above.
		std::max(state.transferableCoins, settings.fee)
	);
	errors.insert(errors.end(), std::make_move_iterator(requestErrors.begin()), std::make_move_iterator(requestErrors.end()));
	return errors;
}

CharacterAuctionCreateResult CharacterAuction::createAuction(const std::shared_ptr<Player> &player, const CharacterAuctionRequest &request) const {
	CharacterAuctionCreateResult result;
	result.errors = checkConfiguration(player, request);
	if (!result.errors.empty()) {
		return result;
	}

	const auto account = player->getAccount();
	if (!account) {
		result.errors.emplace_back("Your account could not be loaded.");
		return result;
	}

	const auto settings = getSettings();
	const auto window = getWindow(settings);
	const auto items = collectItems(player);
	const auto storeItems = collectStoreItems(player);
	const auto highlights = collectHighlights(player);
	const auto accountId = account->getID();
	const auto playerGuid = player->getGUID();
	const auto now = static_cast<uint64_t>(getTimeNow());

	auto &database = g_database();
	uint32_t auctionId = 0;
	std::string failure;

	const bool stored = DBTransaction::executeWithinTransactionRollbackOnFailure([&]() {
		// The row stays locked until the commit, so two confirmations cannot spend the same coins.
		const auto coinsResult = database.storeQuery(fmt::format("SELECT `coins_transferable` FROM `accounts` WHERE `id` = {} FOR UPDATE", accountId));
		if (!coinsResult || coinsResult->getNumber<uint32_t>("coins_transferable") < settings.fee) {
			failure = "You do not have enough transferable Tibia Coins to pay the auction fee.";
			return false;
		}

		if (accountHasActiveAuction(accountId) || isPlayerOnAuction(playerGuid)) {
			failure = "Your account already has a character on auction.";
			return false;
		}

		if (!database.executeQuery(fmt::format(
				"UPDATE `accounts` SET `coins_transferable` = `coins_transferable` - {0}, `coins_reserved` = `coins_reserved` + {0} WHERE `id` = {1}",
				settings.fee, accountId
			))) {
			return false;
		}

		if (!database.executeQuery(fmt::format(
				"INSERT INTO `character_auctions` (`player_id`, `seller_account_id`, `status`, `start_bid`, `fee`, `commission_percent`, `created_at`, `start_at`, `end_at`) "
				"VALUES ({}, {}, {}, {}, {}, {}, {}, {}, {})",
				playerGuid, accountId, static_cast<uint8_t>(CharacterAuctionStatus::Pending), request.minimumBid, settings.fee, settings.commissionPercent, now, window.start, request.endTimestamp
			))) {
			return false;
		}

		auctionId = static_cast<uint32_t>(database.getLastInsertId());
		if (auctionId == 0) {
			return false;
		}

		uint8_t position = 0;
		const auto insertHighlight = [&](CharacterAuctionHighlightKind kind, uint16_t itemId, uint8_t tier, uint32_t amount, uint16_t highlightId, uint8_t category, const std::string &text) {
			return database.executeQuery(fmt::format(
				"INSERT INTO `character_auction_highlights` (`auction_id`, `kind`, `position`, `item_id`, `tier`, `amount`, `highlight_id`, `category`, `text`) "
				"VALUES ({}, {}, {}, {}, {}, {}, {}, {}, {})",
				auctionId, static_cast<uint8_t>(kind), position++, itemId, tier, amount, highlightId, category, database.escapeString(text)
			));
		};

		for (const auto &[itemId, tier] : request.items) {
			const auto* item = CharacterAuctionRules::findItem(items, itemId, tier);
			if (!item || !insertHighlight(CharacterAuctionHighlightKind::Item, itemId, tier, item->amount, 0, 0, {})) {
				return false;
			}
		}

		for (const auto &[itemId, tier] : request.storeItems) {
			const auto* item = CharacterAuctionRules::findItem(storeItems, itemId, tier);
			const auto category = static_cast<uint8_t>(CharacterAuctionHighlightCategory::StoreItems);
			if (!item || !insertHighlight(CharacterAuctionHighlightKind::StoreItem, itemId, tier, item->amount, 0, category, {})) {
				return false;
			}
		}

		for (const auto highlightId : request.highlights) {
			auto category = CharacterAuctionHighlightCategory::Skills;
			const auto* highlight = CharacterAuctionRules::findHighlight(highlights, highlightId, &category);
			if (!highlight || !insertHighlight(CharacterAuctionHighlightKind::Text, 0, 0, 0, highlightId, static_cast<uint8_t>(category), highlight->text)) {
				return false;
			}
		}

		return true;
	});

	if (!stored) {
		result.errors.emplace_back(failure.empty() ? "The auction could not be created. Please try again later." : failure);
		return result;
	}

	// The fee stays reserved: it is given back if the auction is cancelled before it starts.
	account->registerCoinTransaction(CoinTransactionType::Remove, CoinType::Transferable, settings.fee, fmt::format("Character Auction fee reserved ({})", player->getName()));

	g_logger().info("[CharacterAuction] auction {} created for player {} (account {}), start bid {}, ends at {}", auctionId, player->getName(), accountId, request.minimumBid, request.endTimestamp);

	result.created = true;
	result.auctionId = auctionId;
	return result;
}

bool CharacterAuction::isPlayerOnAuction(uint32_t playerGuid) const {
	return g_database().storeQuery(fmt::format(
			   "SELECT `id` FROM `character_auctions` WHERE `player_id` = {} AND `status` IN ({}) LIMIT 1",
			   playerGuid, activeStatusList()
		   ))
		!= nullptr;
}

uint32_t CharacterAuction::getReservedCoins(uint32_t accountId) const {
	const auto result = g_database().storeQuery(fmt::format("SELECT `coins_reserved` FROM `accounts` WHERE `id` = {}", accountId));
	return result ? result->getNumber<uint32_t>("coins_reserved") : 0;
}

bool CharacterAuction::accountHasActiveAuction(uint32_t accountId) const {
	return g_database().storeQuery(fmt::format(
			   "SELECT `id` FROM `character_auctions` WHERE `seller_account_id` = {} AND `status` IN ({}) LIMIT 1",
			   accountId, activeStatusList()
		   ))
		!= nullptr;
}
