/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (©) 2019–present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#include <gtest/gtest.h>

#ifndef USE_PRECOMPILED_HEADERS
	#include <cstdint>
	#include <string>
	#include <vector>
#endif

#include "game/character_auction/character_auction_wire.hpp"

// The expected bytes follow the layout of packet 0x80 read from the 15.40 client.

namespace {
	using Bytes = std::vector<uint8_t>;

	bool hasTier(uint16_t itemId) {
		return itemId == 3366;
	}

	// Reads the payload back the way the client does.
	class Reader {
	public:
		explicit Reader(const Bytes &bytes) :
			m_bytes(bytes) { }

		uint8_t u8() {
			return m_position < m_bytes.size() ? m_bytes[m_position++] : failed();
		}
		uint16_t u16() {
			const uint16_t low = u8();
			return static_cast<uint16_t>(low | (static_cast<uint16_t>(u8()) << 8));
		}
		uint32_t u32() {
			const uint32_t low = u16();
			return low | (static_cast<uint32_t>(u16()) << 16);
		}
		std::string str() {
			std::string text;
			for (auto length = u16(); length > 0; --length) {
				text.push_back(static_cast<char>(u8()));
			}
			return text;
		}
		bool finishedCleanly() const {
			return !m_failed && m_position == m_bytes.size();
		}

	private:
		uint8_t failed() {
			m_failed = true;
			return 0;
		}

		const Bytes &m_bytes;
		size_t m_position = 0;
		bool m_failed = false;
	};
} // namespace

TEST(CharacterAuctionWireTest, BaseDataWithOutfit) {
	CharacterAuctionBaseData data;
	data.name = "Ab";
	data.level = 300;
	data.vocation = 11;
	data.lookType = 131;
	data.lookHead = 1;
	data.lookBody = 2;
	data.lookLegs = 3;
	data.lookFeet = 4;
	data.lookAddons = 3;
	data.lookTypeEx = 999; // not sent when there is a look type
	data.worldType = 1;
	data.minimumEnd = 0x01020304;
	data.maximumEnd = 0x0A0B0C0D;
	data.minimumBid = 57;
	data.conditions = { { "A", true }, { "B", false } };

	const Bytes expected = {
		0x00, // BaseData
		0x02, 0x00, 'A', 'b', // name
		0x2C, 0x01, // level 300
		0x0B, // vocation
		0x83, 0x00, 0x01, 0x02, 0x03, 0x04, 0x03, // outfit
		0x01, // world type
		0x04, 0x03, 0x02, 0x01, // minimum end
		0x0D, 0x0C, 0x0B, 0x0A, // maximum end
		0x39, 0x00, // minimum bid
		0x02, // conditions
		0x01, 0x00, 'A', 0x01,
		0x01, 0x00, 'B', 0x00
	};
	EXPECT_EQ(CharacterAuctionWire::encodeBaseData(data), expected);
}

TEST(CharacterAuctionWireTest, BaseDataWithItemOutfit) {
	CharacterAuctionBaseData data;
	data.lookTypeEx = 0x1234;
	data.lookHead = 9; // colours are not sent without a look type

	const Bytes expected = {
		0x00,
		0x00, 0x00, // empty name
		0x00, 0x00, // level
		0x00, // vocation
		0x00, 0x00, 0x34, 0x12, // look type 0, then the item
		0x00,
		0x00, 0x00, 0x00, 0x00,
		0x00, 0x00, 0x00, 0x00,
		0x00, 0x00,
		0x00
	};
	EXPECT_EQ(CharacterAuctionWire::encodeBaseData(data), expected);
}

TEST(CharacterAuctionWireTest, ItemsCarryTheTierOnlyWhenClassified) {
	const std::vector<CharacterAuctionItem> items = { { 3031, 0, 70000 }, { 3366, 2, 1 } };

	const Bytes expected = {
		0x01, // Items
		0x02, 0x00,
		0xD7, 0x0B, 0x70, 0x11, 0x01, 0x00, // 3031, no tier, 70000
		0x26, 0x0D, 0x02, 0x01, 0x00, 0x00, 0x00 // 3366, tier 2, 1
	};
	EXPECT_EQ(CharacterAuctionWire::encodeItems(CharacterAuctionDataType::Items, items, hasTier), expected);

	const auto store = CharacterAuctionWire::encodeItems(CharacterAuctionDataType::StoreItems, {}, hasTier);
	EXPECT_EQ(store, (Bytes { 0x02, 0x00, 0x00 }));
}

TEST(CharacterAuctionWireTest, ItemListIsCutToFitOneMessage) {
	std::vector<CharacterAuctionItem> items;
	for (uint32_t index = 0; index < 10000; ++index) {
		items.push_back({ static_cast<uint16_t>(index + 1), 0, 1 });
	}

	const auto payload = CharacterAuctionWire::encodeItems(CharacterAuctionDataType::Items, items, hasTier);
	EXPECT_TRUE(payload.size() <= CharacterAuctionWire::MaximumItemBytes);

	// The count written matches the entries that are really there.
	Reader reader(payload);
	EXPECT_EQ(reader.u8(), 1);
	const auto count = reader.u16();
	EXPECT_TRUE(count > 0 && count < 10000);
	for (uint16_t index = 0; index < count; ++index) {
		const auto itemId = reader.u16();
		if (hasTier(itemId)) {
			reader.u8();
		}
		reader.u32();
	}
	EXPECT_TRUE(reader.finishedCleanly());
}

TEST(CharacterAuctionWireTest, HighlightsAreGroupedByCategory) {
	const std::vector<CharacterAuctionHighlightGroup> groups = {
		{ CharacterAuctionHighlightCategory::Skills, "S", { { 0x0000, "a" }, { 0x0001, "bc" } } },
		{ CharacterAuctionHighlightCategory::Bosstiary, "B", { { 0x0D00, "d" } } },
	};

	const Bytes expected = {
		0x03, // Highlights
		0x02,
		0x00, 0x01, 0x00, 'S', 0x02, 0x00,
		0x00, 0x00, 0x01, 0x00, 'a',
		0x01, 0x00, 0x02, 0x00, 'b', 'c',
		0x0D, 0x01, 0x00, 'B', 0x01, 0x00,
		0x00, 0x0D, 0x01, 0x00, 'd'
	};
	EXPECT_EQ(CharacterAuctionWire::encodeHighlights(groups), expected);
	EXPECT_EQ(CharacterAuctionWire::encodeHighlights({}), (Bytes { 0x03, 0x00 }));
}

TEST(CharacterAuctionWireTest, SummaryCarriesFeeAndErrors) {
	EXPECT_EQ(CharacterAuctionWire::encodeSummary(50, {}), (Bytes { 0x04, 0x32, 0x00, 0x00 }));
	EXPECT_EQ(CharacterAuctionWire::encodeSummary(50, { "no" }), (Bytes { 0x04, 0x32, 0x00, 0x01, 0x02, 0x00, 'n', 'o' }));
	// A fee above 16 bits is clamped instead of wrapping to a small number.
	EXPECT_EQ(CharacterAuctionWire::encodeSummary(70000, {}), (Bytes { 0x04, 0xFF, 0xFF, 0x00 }));

	// More errors than the 8-bit counter holds: the counter and the entries still agree.
	const std::vector<std::string> many(300, "x");
	const auto payload = CharacterAuctionWire::encodeSummary(50, many);
	Reader reader(payload);
	EXPECT_EQ(reader.u8(), 4);
	EXPECT_EQ(reader.u16(), 50);
	const auto count = reader.u8();
	EXPECT_EQ(count, 255);
	for (uint8_t index = 0; index < count; ++index) {
		EXPECT_EQ(reader.str(), "x");
	}
	EXPECT_TRUE(reader.finishedCleanly());
}
