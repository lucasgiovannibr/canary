/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (©) 2019–present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#pragma once

#include "game/character_auction/character_auction_rules.hpp"
#include "game/character_auction/character_auction_wire.hpp"

#ifndef USE_PRECOMPILED_HEADERS
	#include <cstdint>
	#include <memory>
	#include <string>
	#include <vector>
#endif

class Player;

struct CharacterAuctionCreateResult {
	bool created = false;
	uint32_t auctionId = 0;
	std::vector<std::string> errors;
};

// What one run of the auction cycle did.
struct CharacterAuctionCycleResult {
	uint32_t started = 0;
	uint32_t closedWithoutBid = 0;
	uint32_t sold = 0;
	uint32_t awaitingPayment = 0;
	uint32_t annulled = 0;
	uint32_t failed = 0;
};

struct CharacterAuctionCancelResult {
	bool cancelled = false;
	bool feeRefunded = false;
	std::string error;
};

// Reads what the Character Auction needs from a player and stores a new auction.
// The rules themselves live in CharacterAuctionRules; this class only gathers the game state and writes to the database.
class CharacterAuction {
public:
	CharacterAuction() = default;

	// Non copyable
	CharacterAuction(const CharacterAuction &) = delete;
	CharacterAuction &operator=(const CharacterAuction &) = delete;

	static CharacterAuction &getInstance();

	[[nodiscard]] bool isEnabled() const;
	[[nodiscard]] CharacterAuctionSettings getSettings() const;

	// Start at the next server save and the range allowed for the end.
	[[nodiscard]] CharacterAuctionWindow getWindow(const CharacterAuctionSettings &settings) const;

	[[nodiscard]] CharacterAuctionSellerState collectSellerState(const std::shared_ptr<Player> &player, const CharacterAuctionSettings &settings) const;
	[[nodiscard]] std::vector<CharacterAuctionCondition> getConditions(const std::shared_ptr<Player> &player) const;

	// Everything of the first page of the dialog (type 0 of packet 0x80).
	[[nodiscard]] CharacterAuctionBaseData getBaseData(const std::shared_ptr<Player> &player) const;

	// Items of the character (inventory, depot, inbox and stash) and of its Store inbox, grouped by id and tier.
	[[nodiscard]] std::vector<CharacterAuctionItem> collectItems(const std::shared_ptr<Player> &player) const;
	[[nodiscard]] std::vector<CharacterAuctionItem> collectStoreItems(const std::shared_ptr<Player> &player) const;

	// Sales arguments the seller may pick, grouped by category; empty groups are left out.
	[[nodiscard]] std::vector<CharacterAuctionHighlightGroup> collectHighlights(const std::shared_ptr<Player> &player) const;

	// Errors of a configuration (action 2 of packet 0x76); empty means it can be confirmed.
	[[nodiscard]] std::vector<std::string> checkConfiguration(const std::shared_ptr<Player> &player, const CharacterAuctionRequest &request) const;

	// Validates again and stores the auction (action 3 of packet 0x76), reserving the fee.
	// Nothing is written when any error is returned.
	[[nodiscard]] CharacterAuctionCreateResult createAuction(const std::shared_ptr<Player> &player, const CharacterAuctionRequest &request) const;

	// True while the character has an auction that is pending, running or awaiting payment.
	[[nodiscard]] bool isPlayerOnAuction(uint32_t playerGuid) const;
	[[nodiscard]] bool accountHasActiveAuction(uint32_t accountId) const;

	// Coins of the account held by auctions (third value of packet 0xDF).
	[[nodiscard]] uint32_t getReservedCoins(uint32_t accountId) const;

	// Auction cycle (character_auction_cycle.cpp): starts the pending auctions, ends the ones that are over,
	// charges the winner, pays the seller, moves the character and annuls what was not paid in time.
	// Safe to run at any moment and more than once; it runs at startup and at the server save.
	CharacterAuctionCycleResult processAuctions() const;
	CharacterAuctionCycleResult processAuctions(int64_t now) const;

	// Cancels an auction that has no bid; the fee is only given back before the auction starts.
	CharacterAuctionCancelResult cancelAuction(uint32_t auctionId) const;
};

constexpr auto g_characterAuction = CharacterAuction::getInstance;
