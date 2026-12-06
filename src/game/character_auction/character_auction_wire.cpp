/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (©) 2019–present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#include "game/character_auction/character_auction_wire.hpp"

#ifndef USE_PRECOMPILED_HEADERS
	#include <algorithm>
	#include <limits>
#endif

namespace {
	using Buffer = CharacterAuctionWire::Buffer;

	// Longest text sent in one field; far above anything the dialog shows.
	constexpr size_t MaximumTextLength = 1024;

	void putU8(Buffer &buffer, uint8_t value) {
		buffer.push_back(value);
	}

	void putU16(Buffer &buffer, uint16_t value) {
		buffer.push_back(static_cast<uint8_t>(value & 0xFF));
		buffer.push_back(static_cast<uint8_t>(value >> 8));
	}

	void putU32(Buffer &buffer, uint32_t value) {
		putU16(buffer, static_cast<uint16_t>(value & 0xFFFF));
		putU16(buffer, static_cast<uint16_t>(value >> 16));
	}

	void putString(Buffer &buffer, const std::string &text) {
		const auto length = std::min(text.size(), MaximumTextLength);
		putU16(buffer, static_cast<uint16_t>(length));
		buffer.insert(buffer.end(), text.begin(), text.begin() + static_cast<std::ptrdiff_t>(length));
	}

	template <typename Counter, typename Container>
	Counter boundedCount(const Container &container) {
		return static_cast<Counter>(std::min<size_t>(container.size(), std::numeric_limits<Counter>::max()));
	}
} // namespace

CharacterAuctionWire::Buffer CharacterAuctionWire::encodeBaseData(const CharacterAuctionBaseData &data) {
	Buffer buffer;
	putU8(buffer, static_cast<uint8_t>(CharacterAuctionDataType::BaseData));
	putString(buffer, data.name);
	putU16(buffer, data.level);
	putU8(buffer, data.vocation);

	putU16(buffer, data.lookType);
	if (data.lookType != 0) {
		putU8(buffer, data.lookHead);
		putU8(buffer, data.lookBody);
		putU8(buffer, data.lookLegs);
		putU8(buffer, data.lookFeet);
		putU8(buffer, data.lookAddons);
	} else {
		putU16(buffer, data.lookTypeEx);
	}

	putU8(buffer, data.worldType);
	putU32(buffer, data.minimumEnd);
	putU32(buffer, data.maximumEnd);
	putU16(buffer, data.minimumBid);

	const auto count = boundedCount<uint8_t>(data.conditions);
	putU8(buffer, count);
	for (uint8_t index = 0; index < count; ++index) {
		putString(buffer, data.conditions[index].text);
		putU8(buffer, data.conditions[index].fulfilled ? 0x01 : 0x00);
	}
	return buffer;
}

CharacterAuctionWire::Buffer CharacterAuctionWire::encodeItems(CharacterAuctionDataType type, const std::vector<CharacterAuctionItem> &items, const TierPredicate &hasTier) {
	Buffer buffer;
	putU8(buffer, static_cast<uint8_t>(type));

	const auto countOffset = buffer.size();
	putU16(buffer, 0);

	uint16_t count = 0;
	for (const auto &item : items) {
		if (count == std::numeric_limits<uint16_t>::max() || buffer.size() + 7 > MaximumItemBytes) {
			break;
		}

		putU16(buffer, item.itemId);
		if (hasTier && hasTier(item.itemId)) {
			putU8(buffer, item.tier);
		}
		putU32(buffer, item.amount);
		++count;
	}

	buffer[countOffset] = static_cast<uint8_t>(count & 0xFF);
	buffer[countOffset + 1] = static_cast<uint8_t>(count >> 8);
	return buffer;
}

CharacterAuctionWire::Buffer CharacterAuctionWire::encodeHighlights(const std::vector<CharacterAuctionHighlightGroup> &groups) {
	Buffer buffer;
	putU8(buffer, static_cast<uint8_t>(CharacterAuctionDataType::Highlights));

	const auto groupCount = boundedCount<uint8_t>(groups);
	putU8(buffer, groupCount);
	for (uint8_t groupIndex = 0; groupIndex < groupCount; ++groupIndex) {
		const auto &group = groups[groupIndex];
		putU8(buffer, static_cast<uint8_t>(group.category));
		putString(buffer, group.name);

		const auto entryCount = boundedCount<uint16_t>(group.entries);
		putU16(buffer, entryCount);
		for (uint16_t entryIndex = 0; entryIndex < entryCount; ++entryIndex) {
			putU16(buffer, group.entries[entryIndex].id);
			putString(buffer, group.entries[entryIndex].text);
		}
	}
	return buffer;
}

CharacterAuctionWire::Buffer CharacterAuctionWire::encodeSummary(uint32_t fee, const std::vector<std::string> &errors) {
	Buffer buffer;
	putU8(buffer, static_cast<uint8_t>(CharacterAuctionDataType::Summary));
	putU16(buffer, static_cast<uint16_t>(std::min<uint32_t>(fee, std::numeric_limits<uint16_t>::max())));

	const auto count = boundedCount<uint8_t>(errors);
	putU8(buffer, count);
	for (uint8_t index = 0; index < count; ++index) {
		putString(buffer, errors[index]);
	}
	return buffer;
}
