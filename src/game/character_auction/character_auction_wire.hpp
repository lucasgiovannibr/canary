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

#ifndef USE_PRECOMPILED_HEADERS
	#include <cstdint>
	#include <functional>
	#include <string>
	#include <vector>
#endif

// Payload of packet 0x80 (CHARACTER_TRADE_CONFIGURATION) of the 15.40 client, without the opcode.
// The layout was read from the official client; it is kept apart from ProtocolGame so the bytes can be checked
// without a connection.

enum class CharacterAuctionDataType : uint8_t {
	BaseData = 0,
	Items = 1,
	StoreItems = 2,
	Highlights = 3,
	Summary = 4,
};

// Actions of packet 0x76 (CHARACTERTRADECONFIGURATIONACTION).
enum class CharacterAuctionAction : uint8_t {
	RequestConditions = 0,
	RequestItemsAndHighlights = 1,
	CheckConfiguration = 2,
	ConfirmConfiguration = 3,
};

struct CharacterAuctionBaseData {
	std::string name;
	uint16_t level = 0;
	uint8_t vocation = 0; // client id: value % 10 is the base vocation, 10 and above is promoted
	uint16_t lookType = 0;
	uint8_t lookHead = 0;
	uint8_t lookBody = 0;
	uint8_t lookLegs = 0;
	uint8_t lookFeet = 0;
	uint8_t lookAddons = 0;
	uint16_t lookTypeEx = 0; // only sent when lookType is 0
	uint8_t worldType = 0;
	uint32_t minimumEnd = 0;
	uint32_t maximumEnd = 0;
	uint16_t minimumBid = 0;
	std::vector<CharacterAuctionCondition> conditions;
};

namespace CharacterAuctionWire {
	using Buffer = std::vector<uint8_t>;
	// True when the item carries the optional tier byte (items with an upgrade classification).
	using TierPredicate = std::function<bool(uint16_t itemId)>;

	// An item list is cut so the packet always fits one network message.
	inline constexpr size_t MaximumItemBytes = 20000;

	[[nodiscard]] Buffer encodeBaseData(const CharacterAuctionBaseData &data);
	// `type` is Items or StoreItems.
	[[nodiscard]] Buffer encodeItems(CharacterAuctionDataType type, const std::vector<CharacterAuctionItem> &items, const TierPredicate &hasTier);
	[[nodiscard]] Buffer encodeHighlights(const std::vector<CharacterAuctionHighlightGroup> &groups);
	// A fee of 0 makes the client leave the confirmation page empty, so it is never sent as 0 by the callers.
	[[nodiscard]] Buffer encodeSummary(uint32_t fee, const std::vector<std::string> &errors);
} // namespace CharacterAuctionWire
