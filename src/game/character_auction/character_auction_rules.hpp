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
	#include <string>
	#include <utility>
	#include <vector>
#endif

// Rules of the Character Auction (Char Bazaar) that do not depend on the game state.
// Everything here works on plain values, so it can be validated without a player or a database.

enum class CharacterAuctionStatus : uint8_t {
	Pending = 0, // created, starts at the next server save
	Running = 1,
	AwaitingPayment = 2,
	Finished = 3,
	Cancelled = 4,
	Annulled = 5, // the winner did not pay
};

// Values read from the 15.40 client (CHARACTERTRADE_HIGHLIGHT_CATEGORY_*); the value is also the icon index.
enum class CharacterAuctionHighlightCategory : uint8_t {
	Skills = 0,
	Gold = 1,
	Achievements = 2,
	Blessings = 3,
	StoreItems = 4,
	StoreAssets = 5,
	Quests = 6,
	Bestiary = 7,
	CyclopediaMap = 8,
	PreyHuntingTasks = 9,
	DailyRewardStreak = 10,
	CharacterWorldTransfer = 11,
	ExaltationSummary = 12,
	Bosstiary = 13,
	PromotionPointsBonus = 14,
};

// Kind of a row of `character_auction_highlights`.
enum class CharacterAuctionHighlightKind : uint8_t {
	Item = 0,
	StoreItem = 1,
	Text = 2,
};

struct CharacterAuctionSettings {
	uint32_t fee = 50;
	uint32_t commissionPercent = 12;
	uint32_t minimumBid = 57;
	uint32_t minimumDays = 1;
	uint32_t maximumDays = 28;
	uint32_t minimumLevel = 8;
};

// What the conditions page needs to know about the seller.
struct CharacterAuctionSellerState {
	uint32_t level = 0;
	bool ownsHouse = false;
	bool bidsOnHouse = false;
	bool inHouseTransfer = false;
	bool inGuild = false;
	bool hasGuildApplication = false;
	uint32_t marketOffers = 0;
	bool scheduledForDeletion = false;
	bool hasSkull = false;
	bool inProtectionZone = false;
	bool hasLogoutBlock = false;
	bool accountHasAuction = false;
	uint32_t transferableCoins = 0;
};

struct CharacterAuctionCondition {
	std::string text;
	bool fulfilled = false;
};

struct CharacterAuctionItem {
	uint16_t itemId = 0;
	uint8_t tier = 0;
	uint32_t amount = 0;
};

struct CharacterAuctionTextHighlight {
	uint16_t id = 0;
	std::string text;
};

struct CharacterAuctionHighlightGroup {
	CharacterAuctionHighlightCategory category = CharacterAuctionHighlightCategory::Skills;
	std::string name;
	std::vector<CharacterAuctionTextHighlight> entries;
};

// Auction start and the range allowed for its end, in Unix seconds.
struct CharacterAuctionWindow {
	uint32_t start = 0;
	uint32_t minimumEnd = 0;
	uint32_t maximumEnd = 0;
};

// Configuration sent by the client with actions 2 (check) and 3 (confirm) of packet 0x76.
struct CharacterAuctionRequest {
	uint32_t minimumBid = 0;
	uint32_t endTimestamp = 0;
	std::vector<std::pair<uint16_t, uint8_t>> items; // item id, tier
	std::vector<std::pair<uint16_t, uint8_t>> storeItems; // item id, tier
	std::vector<uint16_t> highlights;
};

// What the auction cycle needs to know about a stored auction.
struct CharacterAuctionSnapshot {
	CharacterAuctionStatus status = CharacterAuctionStatus::Pending;
	int64_t startAt = 0;
	int64_t endAt = 0;
	int64_t paymentDueAt = 0;
	bool hasBidder = false;
};

// Step the cycle takes for an auction at a given moment.
enum class CharacterAuctionTransition : uint8_t {
	None = 0,
	Start, // pending -> running
	CloseWithoutBid, // running -> finished, nothing sold
	CloseWithWinner, // running -> finished (paid) or awaiting payment
	RetryPayment, // awaiting payment and still inside the deadline
	Annul, // awaiting payment and the deadline is over
};

// Coins moved when the winner's payment is tried.
struct CharacterAuctionSettlement {
	bool paid = false;
	uint32_t reserveUsed = 0; // part of the winner's reserve that pays the price
	uint32_t reserveRefund = 0; // part of the reserve above the price, given back
	uint32_t charge = 0; // taken from the winner's transferable coins
	uint32_t commission = 0;
	uint32_t sellerPayout = 0;
};

struct CharacterAuctionCancelOutcome {
	bool allowed = false;
	bool refundFee = false;
};

namespace CharacterAuctionRules {
	// Days the winner has to pay when the coins were missing at the end of the auction.
	inline constexpr uint32_t PaymentDays = 7;

	// One step at a time: an auction that is both due to start and to end is started first.
	[[nodiscard]] CharacterAuctionTransition nextTransition(const CharacterAuctionSnapshot &auction, int64_t now);

	// The reserve of the winner pays first; the rest comes from the transferable coins.
	// Nothing is charged when the coins are not enough (paid = false).
	[[nodiscard]] CharacterAuctionSettlement settle(uint32_t commissionPercent, uint32_t price, uint32_t winnerReserve, uint32_t winnerTransferable);

	// Before the start the fee is given back; running without a bid the fee is lost; with a bid it cannot be cancelled.
	[[nodiscard]] CharacterAuctionCancelOutcome cancelOutcome(CharacterAuctionStatus status, bool hasBidder);

	[[nodiscard]] bool isActive(CharacterAuctionStatus status);

	// Limits of the official dialog (cMAXIMUM_ITEMS_COUNT and cMAXIMUM_HIGHLIGHT_COUNT).
	// Store items picked as a sales argument share the highlight limit.
	inline constexpr uint8_t MaximumItems = 4;
	inline constexpr uint8_t MaximumHighlights = 5;
	inline constexpr uint32_t SecondsPerDay = 24 * 60 * 60;
	// ASSUMED(15.40): upper bound of the starting price; the official limit is not known.
	inline constexpr uint32_t MaximumStartBid = 999'999'999;

	[[nodiscard]] std::vector<CharacterAuctionCondition> evaluateConditions(const CharacterAuctionSettings &settings, const CharacterAuctionSellerState &state);
	[[nodiscard]] bool allConditionsFulfilled(const std::vector<CharacterAuctionCondition> &conditions);

	// First server save strictly after `now`. `localMidnight` is today's 00:00 in server time (Unix seconds).
	[[nodiscard]] int64_t nextServerSave(int64_t now, int64_t localMidnight, uint32_t serverSaveSecondOfDay);

	// The auction starts at the next server save; its end must lie minimumDays..maximumDays after the start.
	[[nodiscard]] CharacterAuctionWindow computeWindow(const CharacterAuctionSettings &settings, int64_t serverSave);

	// Highlight ids are 16 bits on the wire: the category in the high byte, a per-category index in the low byte.
	[[nodiscard]] uint16_t makeHighlightId(CharacterAuctionHighlightCategory category, uint8_t index);
	[[nodiscard]] const CharacterAuctionTextHighlight* findHighlight(const std::vector<CharacterAuctionHighlightGroup> &groups, uint16_t id, CharacterAuctionHighlightCategory* category = nullptr);
	[[nodiscard]] const CharacterAuctionItem* findItem(const std::vector<CharacterAuctionItem> &items, uint16_t itemId, uint8_t tier);

	// Errors of a configuration; empty means it can be confirmed.
	[[nodiscard]] std::vector<std::string> validateRequest(
		const CharacterAuctionSettings &settings,
		const CharacterAuctionWindow &window,
		const CharacterAuctionRequest &request,
		const std::vector<CharacterAuctionItem> &availableItems,
		const std::vector<CharacterAuctionItem> &availableStoreItems,
		const std::vector<CharacterAuctionHighlightGroup> &availableHighlights,
		uint32_t transferableCoins
	);

	// Commission kept from the selling price, rounded down (in the seller's favour).
	[[nodiscard]] uint32_t commission(const CharacterAuctionSettings &settings, uint32_t price);
	[[nodiscard]] uint32_t sellerPayout(const CharacterAuctionSettings &settings, uint32_t price);
} // namespace CharacterAuctionRules
